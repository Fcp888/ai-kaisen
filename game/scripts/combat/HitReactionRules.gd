class_name HitReactionRules
extends RefCounted
## 技能分层受击反应单一真源：按攻击类型、连段步数、技能槽位与命中距离映射后退、弯腰捂腹与贴脸倒地。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const CharacterFeelProfiles = preload("res://scripts/fighter/CharacterFeelProfiles.gd")

const REACT_LIGHT := "light_recoil"
const REACT_GUT_FOLD := "gut_fold"
const REACT_KNOCKDOWN := "knockdown"
const REACT_LAUNCH := "launch_air"
const REACT_PROJECTILE := "projectile_flinch"
const REACT_SHOCKWAVE := "shockwave_blast"
const REACT_BEAM := "beam_flinch"
const REACT_VORTEX := "vortex_pull"
const REACT_GUARD := "guard_brace"
const REACT_KO := "ko_blow"
const POSE_UPRIGHT := "upright_flinch"
const POSE_GUT_FOLD := "gut_fold"
const POSE_KNOCKDOWN := "knockdown"
const POSE_AIR_LAUNCH := "air_launch"
const POSE_VORTEX := "vortex_tumble"
const POSE_BEAM := "beam_flinch"
const POSE_GUARD := "guard_brace"
const KD_PHASE_NONE := ""
const KD_PHASE_AIR := "air"
const KD_PHASE_GROUND := "ground"
const KD_PHASE_GETUP := "getup"
# 安全附加在 FighterController 上的纯值元数据键（不持有节点引用，零 ObjectDB 泄漏）。
const META_REACTION_KIND := &"hit_reaction_kind"
const META_REACTION_POSE := &"hit_reaction_pose"
const META_REACTION_TIMER := &"hit_reaction_timer"
const META_IS_KNOCKDOWN := &"is_knockdown"
const META_KNOCKDOWN_PHASE := &"knockdown_phase"
const META_KNOCKDOWN_TIMER := &"knockdown_timer"
const META_KNOCKDOWN_AIR_ELAPSED := &"knockdown_air_elapsed"
const META_KNOCKDOWN_LIE_LEFT := &"knockdown_lie_left"
const META_GETUP_INVULN := &"getup_invuln"
const META_LAST_SKILL_SLOT := &"hit_last_skill_slot"
const META_LAST_SKILL_TAG := &"hit_last_skill_tag"
const META_LAST_PROJ_TYPE := &"hit_last_proj_type"
const POINT_BLANK_ULT_DIST := 5.5
const POINT_BLANK_COMBO_DIST := 2.75
const KNOCKDOWN_AIR_MAX := 0.45
const KNOCKDOWN_LIE_TIME := 0.55
const KNOCKDOWN_GETUP_TIME := 0.18
const KNOCKDOWN_GETUP_INVULN := 0.35
const _CLEAR_KEYS: Array[StringName] = [
	META_REACTION_KIND, META_REACTION_POSE, META_REACTION_TIMER, META_IS_KNOCKDOWN,
	META_KNOCKDOWN_PHASE, META_KNOCKDOWN_TIMER, META_KNOCKDOWN_AIR_ELAPSED, META_KNOCKDOWN_LIE_LEFT, META_GETUP_INVULN,
]
const _TAG_KEYS: Array[StringName] = [META_LAST_SKILL_SLOT, META_LAST_SKILL_TAG, META_LAST_PROJ_TYPE]

static func note_attacker_skill(attacker: Node, slot: String, tag: String = "", proj_type: String = "") -> void:
	if not is_instance_valid(attacker):
		return
	if not slot.is_empty():
		attacker.set_meta(META_LAST_SKILL_SLOT, slot)
	if not tag.is_empty():
		attacker.set_meta(META_LAST_SKILL_TAG, tag)
	if not proj_type.is_empty():
		attacker.set_meta(META_LAST_PROJ_TYPE, proj_type)

static func clear_state(fighter: Node, clear_attacker_tags: bool = false) -> void:
	if not is_instance_valid(fighter):
		return
	for key: StringName in _CLEAR_KEYS:
		if fighter.has_meta(key):
			fighter.remove_meta(key)
	if clear_attacker_tags:
		for tag_key: StringName in _TAG_KEYS:
			if fighter.has_meta(tag_key):
				fighter.remove_meta(tag_key)

static func melee_impulse(step: int, away_dir: Vector3, dist: float, target_on_floor: bool, attacker_id: String = "") -> Vector3:
	var dir: Vector3 = Vector3(away_dir.x, 0.0, away_dir.z)
	dir = dir.normalized() if dir.length_squared() > 0.0001 else Vector3.FORWARD
	var horiz: float = 13.0 if (target_on_floor and dist <= POINT_BLANK_COMBO_DIST) else 13.5
	var up: float = 4.6 if (target_on_floor and dist <= POINT_BLANK_COMBO_DIST) else 5.2
	if step == 1:
		horiz = 4.8
		up = 0.65
	elif step == 2:
		horiz = 5.6
		up = 0.85
	elif step == 3:
		horiz = 7.2
		up = 0.55
	if not attacker_id.is_empty():
		var melee: Dictionary = CharacterFeelProfiles.of(attacker_id)["melee"] as Dictionary
		horiz *= float(melee.get("kb_horiz_mul", 1.0))
		up *= float(melee.get("kb_up_mul", 1.0))
	return dir * horiz + Vector3.UP * up

static func default_projectile_hit_kind(proj_type: String, explicit_kind: String) -> String:
	if not explicit_kind.is_empty():
		return explicit_kind
	match proj_type.strip_edges().to_lower():
		"giant_whale", "fengjin":
			return Feel.HIT_KIND_SHOCKWAVE
		"gemini_super_star":
			return Feel.HIT_KIND_HEAVY
		"vortex":
			return Feel.HIT_KIND_BEAM
		_:
			return Feel.HIT_KIND_PROJECTILE

static func _make_rule(kind: String, pose: String, hitstun: float, min_horiz: float, max_horiz: float,
		min_up: float, max_up: float, recoil_scale: float = 1.0, is_kd: bool = false) -> Dictionary:
	return {
		"kind": kind, "pose": pose, "hitstun": hitstun, "min_horiz": min_horiz, "max_horiz": max_horiz,
		"min_up": min_up, "max_up": max_up, "recoil_scale": recoil_scale, "is_knockdown": is_kd,
		"lie_duration": KNOCKDOWN_LIE_TIME if is_kd else 0.0, "getup_duration": KNOCKDOWN_GETUP_TIME if is_kd else 0.0,
		"getup_invuln": KNOCKDOWN_GETUP_INVULN if is_kd else 0.0,
	}
static func _is_vortex_pull(impulse: Vector3, attacker: Node, victim: Node, skill_origin: String) -> bool:
	if skill_origin == "whale_R":
		return true
	if not (attacker is Node3D) or not (victim is Node3D) or attacker == victim:
		return false
	var flat_imp := Vector3(impulse.x, 0.0, impulse.z)
	var to_atk := (attacker as Node3D).global_position - (victim as Node3D).global_position
	to_atk.y = 0.0
	return flat_imp.length_squared() >= 1.0 and to_atk.length_squared() >= 0.04 and flat_imp.normalized().dot(to_atk.normalized()) > 0.35

static func _victim_weight(victim: FighterController) -> Dictionary:
	if is_instance_valid(victim):
		var prof: Dictionary = CharacterFeelProfiles.of(victim.char_id)
		var weight: Dictionary = prof["weight"] as Dictionary
		return weight
	return {}

## 统一解析单次命中的反应层级。绝不修改 hit_kind，确保所有既有 QA 断言兼容。
static func resolve_reaction(hit_kind: String, heavy: bool, amount: float, impulse: Vector3,
		attacker: Node, victim: FighterController, attacker_dist: float,
		shield_active: bool, is_on_floor: bool, will_die: bool, melee: Dictionary) -> Dictionary:
	if will_die or hit_kind == Feel.HIT_KIND_KO:
		return _make_rule(REACT_KO, "", 0.0, 0.0, 20.0, 0.0, 12.0)
	if shield_active or hit_kind == Feel.HIT_KIND_GUARD:
		return _make_rule(REACT_GUARD, POSE_GUARD, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0)
	var weight: Dictionary = _victim_weight(victim)
	var stun_mul: float = float(weight.get("hitstun_mul", 1.0))
	var base_stun: float = float(Feel.get_hit_kind_profile(hit_kind).get("hitstun", 0.18)) * stun_mul
	var step: int = int(melee.get("attack_step", 0))
	var skill_origin: String = str(melee.get("skill_origin", ""))
	var skill_slot: String = str(melee.get("skill_slot", ""))
	if skill_slot.is_empty() and is_instance_valid(attacker) and attacker.has_meta(META_LAST_SKILL_SLOT):
		skill_slot = str(attacker.get_meta(META_LAST_SKILL_SLOT, ""))
	var horiz: float = Vector2(impulse.x, impulse.z).length()
	var grounded_kd: bool = is_instance_valid(victim) and str(victim.get_meta(META_KNOCKDOWN_PHASE, KD_PHASE_NONE)) == KD_PHASE_GROUND
	if _is_vortex_pull(impulse, attacker, victim, skill_origin):
		return _make_rule(REACT_VORTEX, POSE_VORTEX, base_stun, 6.0, 14.0, 3.5, 6.5)
	var close_combo: bool = step >= 4 and attacker_dist <= POINT_BLANK_COMBO_DIST
	var ult_or_domain: bool = skill_slot == CombatIds.SLOT_F or skill_origin.contains("domain") or (heavy and amount >= 85.0 and horiz >= 9.0)
	var close_heavy_skill: bool = heavy and (skill_origin.ends_with("_E") or skill_origin.ends_with("_R") or (hit_kind == Feel.HIT_KIND_SHOCKWAVE and amount >= 65.0 and horiz >= 8.0))
	if is_on_floor and not grounded_kd and (close_combo or (attacker_dist <= POINT_BLANK_ULT_DIST and (ult_or_domain or close_heavy_skill))):
		var lie_dur: float = float(weight.get("lie_time", KNOCKDOWN_LIE_TIME))
		var getup_dur: float = float(weight.get("getup_time", KNOCKDOWN_GETUP_TIME))
		var kd_rule: Dictionary = _make_rule(REACT_KNOCKDOWN, POSE_KNOCKDOWN, lie_dur + getup_dur, 10.5, 18.0, 4.2, 6.2, 1.0, true)
		kd_rule["lie_duration"] = lie_dur
		kd_rule["getup_duration"] = getup_dur
		return kd_rule
	match hit_kind:
		Feel.HIT_KIND_LAUNCH:
			return _make_rule(REACT_LAUNCH, POSE_AIR_LAUNCH, base_stun, 0.0, 16.0, 5.0, 12.0)
		Feel.HIT_KIND_BEAM:
			return _make_rule(REACT_BEAM, POSE_BEAM, base_stun, 0.0, 2.2, 0.0, 0.8, 0.35)
		Feel.HIT_KIND_PROJECTILE:
			return _make_rule(REACT_PROJECTILE, POSE_UPRIGHT, base_stun, 3.2 if horiz >= 1.5 else 0.0, 14.0, 0.0, 4.5)
		Feel.HIT_KIND_SHOCKWAVE:
			return _make_rule(REACT_SHOCKWAVE, POSE_UPRIGHT, base_stun, 8.0 if horiz >= 4.0 else 0.0, 19.0, 0.0, 7.5)
		Feel.HIT_KIND_HEAVY:
			return _make_rule(REACT_GUT_FOLD, POSE_GUT_FOLD, base_stun, 5.5 if horiz >= 3.5 else 0.0, 10.5, 0.0, 1.6, 0.92)
		_:
			if step == 3:
				return _make_rule(REACT_GUT_FOLD, POSE_GUT_FOLD, 0.34 * stun_mul, 6.2, 9.5, 0.0, 1.2, 0.92)
			return _make_rule(REACT_LIGHT, POSE_UPRIGHT, base_stun, 4.6 if step == 1 else (5.4 if step == 2 else 0.0), 10.0, 0.0, 3.5)

static func shape_impulse(impulse: Vector3, flat_dir: Vector3, rule: Dictionary, attacker: Node, victim: FighterController) -> Vector3:
	var scale: float = float(rule.get("recoil_scale", 1.0))
	if not impulse.is_finite() or scale <= 0.0:
		return Vector3.ZERO
	var weight: Dictionary = _victim_weight(victim)
	var kb_resist: float = float(weight.get("kb_resist", 1.0))
	var launch_resist: float = float(weight.get("launch_resist", 1.0))
	var dir: Vector3 = flat_dir
	if dir.length_squared() < 0.0001 and attacker is Node3D and attacker != victim:
		var away: Vector3 = victim.global_position - (attacker as Node3D).global_position
		away.y = 0.0
		dir = away.normalized() if away.length_squared() > 0.0001 else Vector3.ZERO
	var horiz: float = Vector2(impulse.x, impulse.z).length() * scale * kb_resist
	var min_h: float = float(rule.get("min_horiz", 0.0)) * kb_resist
	var max_h: float = float(rule.get("max_horiz", 20.0))
	if dir.length_squared() >= 0.0001 and (min_h > 0.0 or horiz > max_h):
		horiz = clampf(maxf(horiz, min_h), 0.0, max_h)
	var vy: float = impulse.y * scale * (launch_resist if impulse.y > 0.0 else 1.0)
	var min_u: float = float(rule.get("min_up", 0.0)) * launch_resist
	var max_u: float = float(rule.get("max_up", 12.0))
	if min_u > 0.0 or vy > max_u:
		vy = clampf(maxf(vy, min_u), -12.0, max_u)
	return Vector3(dir.x * horiz, vy, dir.z * horiz)

static func _write_meta(fighter: FighterController, kind: String, pose: String, timer: float,
		is_kd: bool, phase: String, phase_t: float, lie_left: float, invuln: float) -> void:
	fighter.set_meta(META_REACTION_KIND, kind)
	fighter.set_meta(META_REACTION_POSE, pose)
	fighter.set_meta(META_REACTION_TIMER, timer)
	fighter.set_meta(META_IS_KNOCKDOWN, is_kd)
	fighter.set_meta(META_KNOCKDOWN_PHASE, phase)
	fighter.set_meta(META_KNOCKDOWN_TIMER, phase_t)
	fighter.set_meta(META_KNOCKDOWN_AIR_ELAPSED, 0.0)
	fighter.set_meta(META_KNOCKDOWN_LIE_LEFT, lie_left)
	fighter.set_meta(META_GETUP_INVULN, invuln)

static func record_reaction(fighter: FighterController, rule: Dictionary) -> void:
	var kind: String = str(rule.get("kind", REACT_LIGHT))
	if kind == REACT_KO:
		clear_state(fighter)
		return
	var timer: float = maxf(float(rule.get("hitstun", 0.0)), 0.14 if kind == REACT_GUARD else 0.0)
	_write_meta(fighter, kind, str(rule.get("pose", POSE_UPRIGHT)), timer, false, KD_PHASE_NONE, 0.0, 0.0, 0.0)

static func apply_knockdown(fighter: FighterController, rule: Dictionary, shaped_impulse: Vector3) -> void:
	var lie_dur: float = float(rule.get("lie_duration", KNOCKDOWN_LIE_TIME))
	var getup_dur: float = float(rule.get("getup_duration", KNOCKDOWN_GETUP_TIME))
	var starts_air: bool = shaped_impulse.y > 0.8
	var total_stun: float = (0.28 if starts_air else 0.0) + lie_dur + getup_dur
	fighter.hitstun_timer = total_stun
	fighter.hitstun_duration = total_stun
	fighter.state_timer = total_stun
	_write_meta(fighter, REACT_KNOCKDOWN, POSE_KNOCKDOWN, total_stun, true,
			KD_PHASE_AIR if starts_air else KD_PHASE_GROUND, KNOCKDOWN_AIR_MAX if starts_air else lie_dur,
			lie_dur, float(rule.get("getup_invuln", KNOCKDOWN_GETUP_INVULN)))

static func apply_pose_spring(fighter: FighterController, rule: Dictionary, _local_hit: Vector3) -> void:
	match str(rule.get("kind", "")):
		REACT_GUT_FOLD:
			fighter.spring_pitch_vel = minf(fighter.spring_pitch_vel, -2.35)
			fighter.spring_y_vel -= 0.42
			fighter.spring_stretch = minf(fighter.spring_stretch, -0.075)
			fighter.spring_stretch_vel = minf(fighter.spring_stretch_vel, -1.55)
		REACT_KNOCKDOWN:
			fighter.spring_pitch_vel += 3.2
			fighter.spring_y_vel += 0.35
			fighter.spring_stretch_vel = -1.8
		REACT_VORTEX:
			fighter.spring_yaw_vel += 2.6
			fighter.spring_y_vel += 0.22

static func tick_reaction(fighter: FighterController, dt: float) -> void:
	if fighter.is_dead or fighter.is_queued_for_deletion() or fighter.state_name in ["ko", "victory"]:
		clear_state(fighter)
		return
	if not fighter.has_meta(META_REACTION_KIND):
		return
	if not bool(fighter.get_meta(META_IS_KNOCKDOWN, false)):
		var left: float = maxf(0.0, float(fighter.get_meta(META_REACTION_TIMER, 0.0)) - dt)
		if left <= 0.0 or (fighter.hitstun_timer <= 0.0 and str(fighter.get_meta(META_REACTION_KIND, "")) != REACT_GUARD):
			clear_state(fighter)
		else:
			fighter.set_meta(META_REACTION_TIMER, left)
		return
	var phase: String = str(fighter.get_meta(META_KNOCKDOWN_PHASE, KD_PHASE_NONE))
	var phase_t: float = maxf(0.0, float(fighter.get_meta(META_KNOCKDOWN_TIMER, 0.0)) - dt)
	var lie_left: float = float(fighter.get_meta(META_KNOCKDOWN_LIE_LEFT, KNOCKDOWN_LIE_TIME))
	var getup_t: float = float(_victim_weight(fighter).get("getup_time", KNOCKDOWN_GETUP_TIME))
	if phase == KD_PHASE_AIR:
		var air_age: float = float(fighter.get_meta(META_KNOCKDOWN_AIR_ELAPSED, 0.0)) + dt
		fighter.set_meta(META_KNOCKDOWN_AIR_ELAPSED, air_age)
		if (air_age >= 0.06 and fighter.is_on_floor() and fighter.velocity.y <= 0.5) or phase_t <= 0.0:
			fighter.set_meta(META_KNOCKDOWN_PHASE, KD_PHASE_GROUND)
			fighter.set_meta(META_KNOCKDOWN_TIMER, lie_left)
			fighter.velocity.x *= 0.45
			fighter.velocity.z *= 0.45
			fighter.spring_y_vel -= 0.55
			fighter.spring_stretch_vel = -1.25
			fighter._spawn_dust(fighter.global_position + Vector3(0.0, 0.06, 0.0), fighter._character_accent(), 1.35)
		else:
			fighter.set_meta(META_KNOCKDOWN_TIMER, phase_t)
		fighter.hitstun_timer = maxf(fighter.hitstun_timer, lie_left + getup_t + 0.05)
	elif phase == KD_PHASE_GROUND:
		if phase_t <= 0.0:
			fighter.set_meta(META_KNOCKDOWN_PHASE, KD_PHASE_GETUP)
			fighter.set_meta(META_KNOCKDOWN_TIMER, getup_t)
			fighter.set_meta(META_KNOCKDOWN_LIE_LEFT, 0.0)
			fighter._dodge_invulnerable = false
			fighter.invuln_timer = maxf(fighter.invuln_timer, float(fighter.get_meta(META_GETUP_INVULN, KNOCKDOWN_GETUP_INVULN)))
			fighter.spring_y_vel += 0.85
			fighter.spring_pitch_vel += 0.55
			fighter.hitstun_timer = getup_t
		else:
			fighter.set_meta(META_KNOCKDOWN_TIMER, phase_t)
			fighter.set_meta(META_KNOCKDOWN_LIE_LEFT, phase_t)
			fighter.spring_y = lerpf(fighter.spring_y, -0.075, minf(1.0, dt * 10.0))
			fighter.hitstun_timer = maxf(fighter.hitstun_timer, phase_t + getup_t)
	elif phase == KD_PHASE_GETUP:
		if phase_t <= 0.0:
			fighter.hitstun_timer = 0.0
			clear_state(fighter)
			return
		fighter.set_meta(META_KNOCKDOWN_TIMER, phase_t)
		fighter.hitstun_timer = minf(fighter.hitstun_timer, phase_t)
	else:
		clear_state(fighter)
		return
	fighter.set_meta(META_REACTION_TIMER, fighter.hitstun_timer)
