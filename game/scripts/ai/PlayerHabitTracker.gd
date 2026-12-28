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
const DECAYED_COUNTS := [
	"dodge_left_count", "dodge_right_count", "dodge_back_count",
	"engage_close_count", "engage_mid_count", "engage_long_count",
]
const OPENING_SLOTS := ["Q", "E", "R", "melee"]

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

static func _count(value: Variant) -> int:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value):
		return int(clampf(value, 0.0, MAX_COUNT))
	return 0

## 非负有限数值（允许浮点权重），非法输入回落到 fallback。
static func _weight(value: Variant, fallback: float = 0.0) -> float:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(value):
		return clampf(float(value), 0.0, float(MAX_COUNT))
	return fallback

## 温和的指数时间衰减：返回新字典，不修改入参。
## 只衰减生涯计数，matches_learned 不变；combo 直方图四舍五入保持整数（FighterAI 以 int 取峰值）。
## domain_count 与 hp_sum 同系数衰减，不变量 domain_hp_sum <= 100 * domain_count 天然保持。
static func apply_recency_decay(data: Dictionary, factor: float = RECENCY_DECAY) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	var f := clampf(_weight(factor, RECENCY_DECAY), 0.0, 1.0)
	if is_equal_approx(f, 1.0):
		return out
	for key in DECAYED_COUNTS:
		out[key] = _weight(out.get(key)) * f
	var hist: Variant = out.get("combo_len_hist")
	if hist is Array and hist.size() == 4:
		var decayed_hist: Array[int] = []
		for i in range(4):
			decayed_hist.append(int(roundf(_weight(hist[i]) * f)))
		out.combo_len_hist = decayed_hist
	var openings: Variant = out.get("opening_skill_hist")
	if openings is Dictionary:
		var decayed_open: Dictionary = {}
		for slot in OPENING_SLOTS:
			decayed_open[slot] = _weight(openings.get(slot)) * f
		out.opening_skill_hist = decayed_open
	out.domain_count = _weight(out.get("domain_count")) * f
	# 不足半次有效观测时归零，避免极小残权重仍激活下游 domain_count > 0 判断。
	if out.domain_count < 0.5:
		out.domain_count = 0.0
	out.domain_hp_sum = minf(_weight(out.get("domain_hp_sum")) * f, out.domain_count * 100.0)
	return out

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
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK or not json.data is Dictionary:
		return EMPTY.duplicate(true)
	return _sanitize(json.data)

static func _sanitize(raw: Dictionary) -> Dictionary:
	var data := EMPTY.duplicate(true)
	for key in data:
		# matches_learned 是局数，保持整数且不参与衰减；其余生涯计数允许浮点权重（指数衰减后不再是整数），兼容旧整型存档。
		if key == "matches_learned":
			data[key] = _count(raw.get(key))
		elif data[key] is int:
			data[key] = _weight(raw.get(key))
	var hist = raw.get("combo_len_hist")
	if hist is Array and hist.size() == 4:
		for i in range(4):
			data.combo_len_hist[i] = _count(hist[i])
	var openings = raw.get("opening_skill_hist")
	if openings is Dictionary:
		for key in data.opening_skill_hist:
			data.opening_skill_hist[key] = _weight(openings.get(key))
	var hp_sum = raw.get("domain_hp_sum")
	if typeof(hp_sum) in [TYPE_FLOAT, TYPE_INT] and is_finite(hp_sum) and hp_sum >= 0 and hp_sum <= 100.0 * data.domain_count:
		data.domain_hp_sum = float(hp_sum)
	else:
		data.domain_count = 0
	return data

## 返回领先距离段相对次高段的优势，正值拉距，负值压进。中距或并列保持原位。
## 分母 +4.0 做贝叶斯平滑，且总交手不足 3 次时不输出偏置，避免单局噪声压过底座。
static func spacing_bias(data: Dictionary) -> float:
	var close := _weight(data.get("engage_close_count"))
	var mid := _weight(data.get("engage_mid_count"))
	var far := _weight(data.get("engage_long_count"))
	var total := close + mid + far
	if total < 3.0:
		return 0.0
	var lead := maxf(close, far) - maxf(mid, minf(close, far))
	if _count(data.get("matches_learned")) < 1 or lead <= 0.0:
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
	var bias := spacing_bias(data)
	if bias > 0.0:
		return "倾向：爱贴身压制 · 镜影将拉开半步打反手"
	if bias < 0.0:
		return "倾向：偏爱远程牵制 · 镜影将压近抢先手"
	if data.engage_mid_count > maxf(data.engage_close_count, data.engage_long_count):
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
	if combos.max() > 0:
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
	var payload := JSON.stringify(_sanitize(data)).to_utf8_buffer()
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
	if GameState.mode != GameState.GameMode.VS_AI or not _player.is_local_player or _player.is_ai:
		return
	if not _player.arena_ref.is_match_running() or _player.is_dead:
		if _started:
			_finish()
		return
	if not _started:
		_match_generation = _generation
		_data = load_profile()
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
				_data.domain_hp_sum += clampf(_player.hp / float(_player.max_hp), 0.0, 1.0) * 100.0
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
	forward = forward.normalized()
	var lateral := _player.dodge_dir.dot(forward.cross(Vector3.UP))
	var depth := _player.dodge_dir.dot(forward)
	if absf(lateral) > absf(depth):
		var key := "dodge_right_count" if lateral > 0 else "dodge_left_count"
		_data[key] += 1
	elif depth < 0.0:
		_data.dodge_back_count += 1

func _flush_combo() -> void:
	if _length > 0:
		_data.combo_len_hist[_length - 1] += 1
		_length = 0

func _finish() -> void:
	_flush_combo()
	_data.matches_learned += 1
	# 已有足够样本后，写入前衰减既有历史，让近期打法主导镜影判断而不丢长期底座。
	if _data.matches_learned > DECAY_MIN_MATCHES:
		_data = apply_recency_decay(_data, RECENCY_DECAY)
	_started = false
	if _match_generation != _generation:
		return
	var err := _save(_data)
	if err != OK:
		push_warning("镜影档案写入失败 " + error_string(err))

func _exit_tree() -> void:
	if _started:
		_finish()
