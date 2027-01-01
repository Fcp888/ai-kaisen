extends RefCounted
## 四角色新机制只读状态探针：零耦合安全读取角色 meta 与基础状态，4P/无头/未挂载全兜底。

const WHALE_MAX_STACKS: int = 3
const WHALE_TTL_MS: int = 6000
const CHATGPT_AURA_SEC: float = 2.2
const GEMINI_MAX_STACKS: int = 3
const GEMINI_TTL_MS: int = 5500

const _M_WHALE_MARKS := &"_whale_bill_marks"
const _M_DRAGON_UNTIL := &"_chatgpt_dragon_aura_until_ms"
const _M_GEMINI_MARKS := &"_gemini_refract_marks"
const _M_GEMINI_SPEED := &"_gemini_speed_until_ms"

static func _alive(obj: Object) -> bool:
	if obj == null or not is_instance_valid(obj):
		return false
	if obj is Node and (obj as Node).is_queued_for_deletion():
		return false
	return true

static func _char_id_of(obj: Object) -> String:
	if not _alive(obj):
		return ""
	var v: Variant = obj.get("char_id")
	return str(v).strip_edges().to_lower() if v != null else ""

static func _read_marks_dict(target: Object, caster: Object, k_marks: StringName,
		max_stacks: int, ttl_ms: int) -> Dictionary:
	if not _alive(target) or not target.has_meta(k_marks):
		return {"stacks": 0, "max_stacks": max_stacks, "left_sec": 0.0, "ratio": 0.0}
	var raw: Variant = target.get_meta(k_marks)
	if not (raw is Dictionary):
		return {"stacks": 0, "max_stacks": max_stacks, "left_sec": 0.0, "ratio": 0.0}
	var marks: Dictionary = raw as Dictionary
	var now_ms: int = Time.get_ticks_msec()
	var best_stacks: int = 0
	var best_exp: int = 0
	var filter_id: int = caster.get_instance_id() if _alive(caster) else 0
	for k: Variant in marks.keys():
		if filter_id != 0 and int(k) != filter_id:
			continue
		var entry: Variant = marks[k]
		if not (entry is Dictionary):
			continue
		var d: Dictionary = entry as Dictionary
		var exp_ms: int = int(d.get("expire_ms", 0))
		var st_n: int = clampi(int(d.get("stacks", 0)), 0, max_stacks)
		if exp_ms > now_ms and st_n > best_stacks:
			best_stacks = st_n
			best_exp = exp_ms
	if best_stacks <= 0:
		return {"stacks": 0, "max_stacks": max_stacks, "left_sec": 0.0, "ratio": 0.0}
	var left_ms: int = maxi(0, best_exp - now_ms)
	return {
		"stacks": best_stacks,
		"max_stacks": max_stacks,
		"left_sec": float(left_ms) / 1000.0,
		"ratio": clampf(float(left_ms) / float(maxi(1, ttl_ms)), 0.0, 1.0),
	}

## 鲸鱼计费印记：caster 为 null 时读取目标身上任意有效层数。
static func whale_billing_state(target: Object, caster: Object = null) -> Dictionary:
	var st: Dictionary = _read_marks_dict(target, caster, _M_WHALE_MARKS, WHALE_MAX_STACKS, WHALE_TTL_MS)
	st["ready_settle"] = int(st["stacks"]) > 0
	return st

## 白龙娘龙翼充盈剩余秒数与归一化比例（0.0~1.0）。
static func chatgpt_aura_left(fighter: Object) -> float:
	if not _alive(fighter) or not fighter.has_meta(_M_DRAGON_UNTIL):
		return 0.0
	var until_ms: int = int(fighter.get_meta(_M_DRAGON_UNTIL, 0))
	var left_ms: int = until_ms - Time.get_ticks_msec()
	return maxf(0.0, float(left_ms) / 1000.0) if left_ms > 0 else 0.0

static func chatgpt_aura_ratio(fighter: Object) -> float:
	return clampf(chatgpt_aura_left(fighter) / CHATGPT_AURA_SEC, 0.0, 1.0)

## Gemini 双星折射层数与自身折射疾速状态。
static func gemini_speed_surge(fighter: Object) -> bool:
	if not _alive(fighter) or not fighter.has_meta(_M_GEMINI_SPEED):
		return false
	return int(fighter.get_meta(_M_GEMINI_SPEED, 0)) > Time.get_ticks_msec()

static func gemini_refract_state(target: Object, caster: Object = null) -> Dictionary:
	var st: Dictionary = _read_marks_dict(target, caster, _M_GEMINI_MARKS, GEMINI_MAX_STACKS, GEMINI_TTL_MS)
	st["near_burst"] = int(st["stacks"]) >= GEMINI_MAX_STACKS - 1
	st["speed_surge"] = gemini_speed_surge(caster if _alive(caster) else target)
	return st

## 克劳德审判破招窗口：目标处于沉默、施法或出招硬直。
static func claude_verdict_vulnerable(target: Object) -> bool:
	if not _alive(target):
		return false
	if bool(target.get("is_dead")):
		return false
	var sil_v: Variant = target.get("silence_timer")
	if sil_v != null and float(sil_v) > 0.0:
		return true
	var st_v: Variant = target.get("state_name")
	var st_name: String = str(st_v) if st_v != null else ""
	if st_name == "cast":
		return true
	if st_name == "attack":
		var atk_v: Variant = target.get("attack_duration")
		return atk_v != null and float(atk_v) > 0.0
	return false

static func claude_verdict_ready(caster: Object, target: Object) -> bool:
	if _alive(caster) and _char_id_of(caster) != "claude":
		return false
	return claude_verdict_vulnerable(target)

## 聚合探针：供头顶血条与雷达单次读取全部新机制状态。
static func probe_fighter(fighter: Object, viewer: Object = null) -> Dictionary:
	var cid: String = _char_id_of(fighter)
	if not _alive(fighter) or bool(fighter.get("is_dead")):
		return {
			"char_id": cid, "bill_stacks": 0, "bill_ratio": 0.0,
			"refract_stacks": 0, "refract_ratio": 0.0, "aura_ratio": 0.0,
			"speed_surge": false, "verdict_vuln": false, "high_mark": false,
		}
	var bill: Dictionary = whale_billing_state(fighter, null)
	var refr: Dictionary = gemini_refract_state(fighter, null)
	var aura_r: float = chatgpt_aura_ratio(fighter) if cid == "chatgpt" else 0.0
	var surge: bool = gemini_speed_surge(fighter) if cid == "gemini" else false
	var verdict: bool = false
	if _alive(viewer):
		verdict = claude_verdict_ready(viewer, fighter)
	else:
		var opp: Variant = fighter.get("opponent")
		if opp is Object and _char_id_of(opp as Object) == "claude":
			verdict = claude_verdict_vulnerable(fighter)
	var b_s: int = int(bill["stacks"])
	var r_s: int = int(refr["stacks"])
	return {
		"char_id": cid, "bill_stacks": b_s, "bill_ratio": float(bill["ratio"]),
		"refract_stacks": r_s, "refract_ratio": float(refr["ratio"]),
		"aura_ratio": aura_r, "speed_surge": surge,
		"verdict_vuln": verdict, "high_mark": b_s >= 2 or r_s >= 3,
	}

## 技能槽位联动查询：供技能盘/HUD 读取高亮等级与倒计时比例。
static func slot_synergy(me: Object, target: Object, slot: String) -> Dictionary:
	var empty: Dictionary = {"active": false, "level": 0, "ratio": 0.0, "tag": ""}
	if not _alive(me):
		return empty
	var cid: String = _char_id_of(me)
	var key: String = slot.strip_edges().to_upper()
	if cid == "whale" and key == "R":
		var bill: Dictionary = whale_billing_state(target, me)
		var bs: int = int(bill["stacks"])
		return {"active": bs > 0, "level": bs, "ratio": float(bill["ratio"]), "tag": "计" if bs > 0 else ""}
	if cid == "chatgpt" and key == "Q":
		var ar: float = chatgpt_aura_ratio(me)
		return {"active": ar > 0.0, "level": 1 if ar > 0.0 else 0, "ratio": ar, "tag": "翼" if ar > 0.0 else ""}
	if cid == "gemini" and (key == "Q" or key == "E"):
		var refr: Dictionary = gemini_refract_state(target, me)
		var rs: int = int(refr["stacks"])
		return {"active": rs >= 3, "level": rs, "ratio": float(refr["ratio"]), "tag": "折" if rs >= 3 else ""}
	if cid == "claude" and key == "R":
		var ready: bool = claude_verdict_vulnerable(target)
		return {"active": ready, "level": 1 if ready else 0, "ratio": 1.0 if ready else 0.0, "tag": "破" if ready else ""}
	return empty
