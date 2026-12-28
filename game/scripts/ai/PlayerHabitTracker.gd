extends Node
class_name PlayerHabitTracker

## 每个本地真人一个记录器。只持久化累计次数和开领域时的血量百分比。
const PATH := "user://ai_profile.json"
const TEMP := PATH + ".tmp"
const MAX_BYTES := 65536
const MAX_COUNT := 2147483647
## 生涯累计永不衰减会让镜影被前期打法锁死；每局写入前按此系数温和衰减，近期 3–5 局主导判断。
const RECENCY_DECAY := 0.85
## 衰减只在积累到足够局数后启用，前几局保持原始学习速度。
const DECAY_MIN_MATCHES := 3
const EMPTY := {
	"dodge_left_count": 0, "dodge_right_count": 0, "dodge_back_count": 0,
	"engage_close_count": 0, "engage_mid_count": 0, "engage_long_count": 0,
	"combo_len_hist": [0, 0, 0, 0],
	"opening_skill_hist": {"Q": 0, "E": 0, "R": 0, "melee": 0},
	"domain_hp_sum": 0.0, "domain_count": 0, "matches_learned": 0,
}
## 需要按浮点权重衰减的生涯计数键；matches_learned 是局数不做衰减，combo 直方图保持整数。
const DODGES := ["dodge_left_count", "dodge_right_count", "dodge_back_count"]
const ENGAGES := ["engage_close_count", "engage_mid_count", "engage_long_count"]
const DECAYED_COUNTS := DODGES + ENGAGES
const OPENING_SLOTS := ["Q", "E", "R", "melee"]
## 每局按整组比例压缩，不截掉后半局的转向。0.85 衰减的长期等效局数上限为 1 / (1 - 0.85)。
const DODGES_PER_MATCH := 4.0
const ENGAGES_PER_MATCH := 12.0
const COMBOS_PER_BIN := 4
const DOMAINS_PER_MATCH := 3.0

static var _generation := 0
var _match_generation := 0
var _player: FighterController
var _data: Dictionary
var _started := false
var _opened := false
var _domain_recorded := false
var _previous := ""
var _step := 0
var _length := 0

## 超出存档范围的值视为损坏，不能把 1e30 变成二十亿条有效样本。
static func _weight(value: Variant, fallback: float = 0.0) -> float:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value) and value >= 0 and value <= MAX_COUNT:
		return float(value)
	return fallback

static func _count(value: Variant) -> int:
	return int(_weight(value))

static func _limit_group(data: Dictionary, keys: Array, budget: float) -> void:
	var total := 0.0
	for key in keys:
		total += data[key]
	if total > budget:
		for key in keys:
			data[key] *= budget / total

## 温和的指数时间衰减：返回新字典，不修改入参。
## 只衰减生涯计数，matches_learned 不变；combo 直方图四舍五入保持整数（FighterAI 以 int 取峰值）。
## domain_count 与 hp_sum 同系数衰减，不变量 domain_hp_sum <= 100 * domain_count 天然保持。
static func apply_recency_decay(data: Dictionary, factor: float = RECENCY_DECAY) -> Dictionary:
	# 即使不衰减也只复制白名单字段，避免深拷贝畸形嵌套数据或透传 NaN。
	var out := _sanitize(data)
	var f := clampf(factor, 0.0, 1.0) if is_finite(factor) else RECENCY_DECAY
	_decay_history(out, f)
	return out

static func _decay_history(out: Dictionary, f: float, recent_combos: Array = []) -> void:
	for key in DECAYED_COUNTS:
		out[key] *= f
	for i in range(4):
		var before: int = out.combo_len_hist[i]
		var after := roundi(before * f)
		# 1–3 次的旧峰值乘 0.85 后会舍入回原值。仅在本局未再出现且舍入停滞时消退一格。
		if before > 0 and after == before and f < 1.0 and recent_combos.size() == 4 and recent_combos[i] == 0:
			after -= 1
		out.combo_len_hist[i] = after
	for slot in OPENING_SLOTS:
		out.opening_skill_hist[slot] *= f
	out.domain_count *= f
	# 不足半次有效观测时归零，避免极小残权重仍激活下游 domain_count > 0 判断。
	if out.domain_count < 0.5:
		out.domain_count = 0.0
	out.domain_hp_sum = minf(out.domain_hp_sum * f, out.domain_count * 100.0)

static func load_profile() -> Dictionary:
	if not FileAccess.file_exists(PATH):
		return EMPTY.duplicate(true)
	var file := FileAccess.open(PATH, FileAccess.READ)
	if file == null:
		return EMPTY.duplicate(true)
	var size := file.get_length()
	if size < 2 or size > MAX_BYTES:
		file.close()
		return EMPTY.duplicate(true)
	var bytes := file.get_buffer(size)
	var err := file.get_error()
	file.close()
	if err != OK or bytes.size() != size or bytes.has(0):
		return EMPTY.duplicate(true)
	var source := bytes.get_string_from_utf8()
	var json := JSON.new()
	if source.to_utf8_buffer() != bytes or json.parse(source) != OK or not json.data is Dictionary:
		return EMPTY.duplicate(true)
	var profile := _sanitize(json.data)
	# FighterAI 也会直接读取闪避、连击和领域，局数损坏时不能把孤立样本交给它。
	return profile if profile.matches_learned > 0 else EMPTY.duplicate(true)

static func _sanitize(raw: Dictionary) -> Dictionary:
	var data := EMPTY.duplicate(true)
	data.matches_learned = _count(raw.get("matches_learned"))
	# 局内样本尚未计入局数，按一局处理。旧版无上限的累计档也只保留有限权重。
	var rounds := clampi(data.matches_learned, 1, ceili(1.0 / (1.0 - RECENCY_DECAY)))
	for key in DECAYED_COUNTS:
		data[key] = _weight(raw.get(key))
	_limit_group(data, DODGES, DODGES_PER_MATCH * rounds)
	_limit_group(data, ENGAGES, ENGAGES_PER_MATCH * rounds)
	var hist: Variant = raw.get("combo_len_hist")
	if hist is Array and hist.size() == 4:
		for i in range(4):
			data.combo_len_hist[i] = mini(_count(hist[i]), COMBOS_PER_BIN * rounds)
	var openings: Variant = raw.get("opening_skill_hist")
	if openings is Dictionary:
		for key in OPENING_SLOTS:
			data.opening_skill_hist[key] = _weight(openings.get(key))
		_limit_group(data.opening_skill_hist, OPENING_SLOTS, rounds)
	# 缺失或越界的总血量不能伪装成 0% 或 100% 开领域。成对丢弃，限重时保持均值。
	var count := _weight(raw.get("domain_count"))
	var hp_sum := _weight(raw.get("domain_hp_sum"), -1.0)
	if count >= 0.5 and hp_sum >= 0.0 and hp_sum <= 100.0 * count:
		data.domain_count = minf(count, DOMAINS_PER_MATCH * rounds)
		data.domain_hp_sum = minf(hp_sum * (data.domain_count / count), data.domain_count * 100.0)
	return data

## 返回领先距离段相对次高段的优势，正值拉距，负值压进。中距或并列保持原位。
## 分母 +4.0 做贝叶斯平滑，且总交手不足 3 次时不输出偏置，避免单局噪声压过底座。
static func spacing_bias(data: Dictionary) -> float:
	return _spacing_bias(_sanitize(data))

static func _spacing_bias(data: Dictionary) -> float:
	var close: float = data.engage_close_count
	var mid: float = data.engage_mid_count
	var far: float = data.engage_long_count
	var total := close + mid + far
	if total < 3.0:
		return 0.0
	var lead := maxf(close, far) - maxf(mid, minf(close, far))
	if data.matches_learned < 1 or lead <= 0.0:
		return 0.0
	return signf(close - far) * lead / (total + 4.0)

static func get_opening_tendency(data: Dictionary) -> String:
	const LABELS := {"melee": "体术突脸", "Q": "技能1试探", "E": "招牌技能", "R": "技能3控场"}
	var hist = data.get("opening_skill_hist")
	if not hist is Dictionary:
		return ""
	var counts: Array[float] = []
	for slot in LABELS:
		counts.append(_weight(hist.get(slot)))
	var peak: float = counts.max()
	# 单项至少两次时，总样本数也必然达标。
	if peak < 2.0 or counts.count(peak) != 1:
		return ""
	return LABELS.values()[counts.find(peak)]

static func get_counter_tip(data: Dictionary = load_profile()) -> String:
	data = _sanitize(data)
	if data.matches_learned < 1:
		return "样本不足：再打 1–2 局即可生成针对策略"
	var dodges: Array[float] = [data.dodge_left_count, data.dodge_right_count, data.dodge_back_count]
	var dodge_total: float = dodges[0] + dodges[1] + dodges[2]
	var peak: float = dodges.max()
	if peak >= 3.0 and peak * 2.0 > dodge_total:
		return "倾向：高频%s闪 · 镜影将提前封位" % ["左", "右", "后"][dodges.find(peak)]
	var bias := _spacing_bias(data)
	if bias > 0.0:
		return "倾向：爱贴身压制 · 镜影将拉开半步打反手"
	if bias < 0.0:
		return "倾向：偏爱远程牵制 · 镜影将压近抢先手"
	if data.engage_mid_count > maxf(data.engage_close_count, data.engage_long_count) \
			and data.engage_close_count + data.engage_mid_count + data.engage_long_count >= 3.0:
		return "倾向：偏爱中距试探 · 镜影将游走等你出手"
	# 低频闪避至少两次且总闪避三次以上才报倾向，单局一次随机闪避不足以定论。
	if peak >= 2.0 and dodge_total >= 3.0 and dodges.count(peak) == 1:
		return "倾向：闪避偏%s · 镜影将预判落点" % ["左", "右", "后"][dodges.find(peak)]
	var opening := get_opening_tendency(data)
	if not opening.is_empty():
		return "倾向：爱用%s抢先手 · 镜影将提前架招反打" % opening
	if data.domain_count >= 2:
		var avg_hp := float(data.domain_hp_sum) / float(data.domain_count)
		if avg_hp <= 42.0:
			return "倾向：残血反杀开领域 · 镜影将留大招对顶"
		if avg_hp >= 65.0:
			return "倾向：偏爱抢先开领域 · 镜影将蓄能抢后手"
	return "暂无明显倾向 · 镜影将见招拆招"

static func get_summary_text() -> String:
	var data := load_profile()
	if data.matches_learned == 0:
		return "镜影档案：尚未采集习惯（任意单机对战即可自动学习）"
	var dodges: Array[float] = [data.dodge_left_count, data.dodge_right_count, data.dodge_back_count]
	var peak: float = dodges.max()
	var dodge := "闪避暂无记录"
	if peak > 0.0:
		dodge = "闪避偏" + ["左", "右", "后"][dodges.find(peak)] if dodges.count(peak) == 1 else "闪避无明显偏向"
	var combos: Array = data.combo_len_hist
	var combo := "连击暂无记录"
	if combos.max() > 0 and combos.count(combos.max()) == 1:
		combo = "惯用%d连" % (combos.find(combos.max()) + 1)
	var domain := "领域线暂无记录"
	if data.domain_count > 0:
		domain = "领域线 %.0f%%" % (data.domain_hp_sum / data.domain_count)
	return "已学习 %d 局 · %s · %s · %s" % [data.matches_learned, dodge, combo, domain]

static func reset_profile() -> Error:
	for path in [TEMP, PATH]:
		if FileAccess.file_exists(path):
			var err := DirAccess.remove_absolute(path)
			if err != OK:
				return err
	_generation += 1 # 对局中清档时，退出场景也不能写回旧数据。
	return OK

static func _save(data: Dictionary) -> Error:
	var payload := JSON.stringify(_sanitize(data), "", true, true).to_utf8_buffer()
	var file := FileAccess.open(TEMP, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer(payload)
	var err := file.get_error()
	file.flush()
	if err == OK:
		err = file.get_error()
	file.close()
	# 关闭后回读，短写或刷盘失败时保留原档。
	if err == OK:
		var check := FileAccess.open(TEMP, FileAccess.READ)
		if check == null:
			err = FileAccess.get_open_error()
		else:
			if check.get_length() != payload.size() or check.get_buffer(payload.size()) != payload:
				err = ERR_FILE_CANT_WRITE
			check.close()
	if err == OK:
		err = DirAccess.rename_absolute(TEMP, PATH)
	if err != OK:
		DirAccess.remove_absolute(TEMP)
	return err

func _ready() -> void:
	_player = get_parent() as FighterController
	process_physics_priority = 1 # 在角色完成本帧输入后采样

func _physics_process(_delta: float) -> void:
	if GameState.mode != GameState.GameMode.VS_AI or not is_instance_valid(_player) or not _player.is_local_player or _player.is_ai:
		return
	if not is_instance_valid(_player.arena_ref) or not _player.arena_ref.is_match_running() or _player.is_dead:
		if _started:
			_finish()
		return
	if not _started:
		_match_generation = _generation
		_data = EMPTY.duplicate(true)
		_started = true
		_opened = false
		_previous = ""
	var state := _player.state_name
	if state == "attack":
		if _previous != state or _step != _player.attack_step:
			_step = _player.attack_step
			if _step == 1 or _length == 4:
				_flush_combo()
			_length += 1
			_open("melee")
	elif state == "cast":
		if _previous != state:
			_domain_recorded = false
			_flush_combo()
			_open(_player.cast_slot)
		if _player.cast_slot == "F" and _player.cast_fired and not _domain_recorded:
			_domain_recorded = true
			if is_finite(_player.hp) and is_finite(_player.max_hp) and _player.max_hp > 0.0 and _data.domain_count < MAX_COUNT:
				_data.domain_hp_sum += clampf(_player.hp, 0.0, _player.max_hp) / _player.max_hp * 100.0
				_data.domain_count += 1
	else:
		if state == "dodge" and _previous != state:
			# ChatGPT 的 E 也会进入 dodge，它属于技能位移。
			if not (_previous == "cast" and _player.cast_slot == "E"):
				_record_dodge()
		if _player.attack_combo_window <= 0.0 or state in ["dodge", "hit"]:
			_flush_combo()
	_previous = state

func _open(slot: String) -> void:
	if not _data.opening_skill_hist.has(slot):
		return
	# 每段普攻和 Q/E/R 起手各采一次，避免赶路和长施法重复计权。
	if is_instance_valid(_player.opponent) and not _player.opponent.is_dead:
		var offset := _player.opponent.global_position - _player.global_position
		var distance := Vector2(offset.x, offset.z).length()
		if is_finite(distance):
			if distance < 6.0:
				_data.engage_close_count += 1
			elif distance <= 15.0:
				_data.engage_mid_count += 1
			else:
				_data.engage_long_count += 1
	if not _opened:
		_data.opening_skill_hist[slot] += 1
		_opened = true

func _record_dodge() -> void:
	var forward := -_player.global_transform.basis.z
	if is_instance_valid(_player.opponent):
		forward = _player.opponent.global_position - _player.global_position
	forward.y = 0.0
	if not forward.is_finite() or not _player.dodge_dir.is_finite() or forward.is_zero_approx():
		return
	forward = forward.normalized()
	var lateral := _player.dodge_dir.dot(forward.cross(Vector3.UP))
	var depth := _player.dodge_dir.dot(forward)
	if not is_finite(lateral) or not is_finite(depth):
		return
	if absf(lateral) > absf(depth):
		var key := "dodge_right_count" if lateral > 0 else "dodge_left_count"
		_data[key] += 1
	elif depth < 0.0:
		_data.dodge_back_count += 1

func _flush_combo() -> void:
	if _length > 0 and _length <= 4:
		_data.combo_len_hist[_length - 1] += 1
	_length = 0

## 当前局单独限重，只有历史参与衰减。纯函数便于验证极端输入，不读写用户存档。
static func _merge_match(history: Dictionary, samples: Dictionary) -> Dictionary:
	var out := _sanitize(history)
	var recent := _sanitize(samples)
	if out.matches_learned >= DECAY_MIN_MATCHES:
		_decay_history(out, RECENCY_DECAY, recent.combo_len_hist)
	for key in DECAYED_COUNTS:
		out[key] += recent[key]
	for slot in OPENING_SLOTS:
		out.opening_skill_hist[slot] += recent.opening_skill_hist[slot]
	for i in range(4):
		out.combo_len_hist[i] += recent.combo_len_hist[i]
	out.domain_count += recent.domain_count
	out.domain_hp_sum = minf(out.domain_hp_sum + recent.domain_hp_sum, out.domain_count * 100.0)
	out.matches_learned = mini(out.matches_learned + 1, MAX_COUNT)
	return out

func _finish() -> void:
	_flush_combo()
	_started = false
	if _match_generation != _generation:
		return
	var err := _save(_merge_match(load_profile(), _data))
	if err != OK:
		push_warning("镜影档案写入失败 " + error_string(err))

func _exit_tree() -> void:
	if _started:
		_finish()
