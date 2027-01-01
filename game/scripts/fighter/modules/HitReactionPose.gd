extends RefCounted
## 解剖学受击姿态、腹击弯腰与倒地/躺地/起身曲线求解器。
## 只输出纯数值姿态与骨骼增量，不持有节点引用，不改碰撞体或物理状态。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const FeelProfiles = preload("res://scripts/fighter/CharacterFeelProfiles.gd")

const KEY_LIGHT: String = "light"
const KEY_GUT_FOLD: String = "gut_fold"
const KEY_KNOCKDOWN: String = "knockdown"
const KEY_GROUND_LIE: String = "ground_lie"
const KEY_GETUP: String = "getup"
const KEY_PROJECTILE: String = "projectile"
const KEY_SHOCKWAVE: String = "shockwave"
const KEY_LAUNCH: String = "launch"
const KEY_PULL: String = "pull"
const KEY_BEAM: String = "beam_tick"
const KEY_GUARD: String = "guard_shield"
const KEY_KO: String = "ko_blow"

const SUPPORTED_POSE_KEYS: PackedStringArray = [
	KEY_LIGHT, KEY_GUT_FOLD, KEY_KNOCKDOWN, KEY_GROUND_LIE, KEY_GETUP,
	KEY_PROJECTILE, KEY_SHOCKWAVE, KEY_LAUNCH, KEY_PULL, KEY_BEAM, KEY_GUARD, KEY_KO,
]

const KEY_ALIASES: Dictionary = {
	"light": KEY_LIGHT, "light_slash": KEY_LIGHT, "light_recoil": KEY_LIGHT, "upright_flinch": KEY_LIGHT,
	"punch": KEY_LIGHT, "jab": KEY_LIGHT, "hit_light": KEY_LIGHT,
	"gut_fold": KEY_GUT_FOLD, "heavy": KEY_GUT_FOLD, "body_blow": KEY_GUT_FOLD,
	"gut_punch": KEY_GUT_FOLD, "heavy_finisher": KEY_GUT_FOLD, "hit_gut": KEY_GUT_FOLD,
	"knockdown": KEY_KNOCKDOWN, "down": KEY_KNOCKDOWN, "downed": KEY_KNOCKDOWN,
	"ult_knockdown": KEY_KNOCKDOWN, "point_blank_ult": KEY_KNOCKDOWN, "combo_finisher": KEY_KNOCKDOWN,
	"ground_lie": KEY_GROUND_LIE, "grounded": KEY_GROUND_LIE, "lie": KEY_GROUND_LIE, "prone": KEY_GROUND_LIE,
	"getup": KEY_GETUP, "get_up": KEY_GETUP, "wakeup": KEY_GETUP, "wake_up": KEY_GETUP, "rise": KEY_GETUP,
	"projectile": KEY_PROJECTILE, "projectile_flinch": KEY_PROJECTILE, "ranged": KEY_PROJECTILE, "orb": KEY_PROJECTILE,
	"shockwave": KEY_SHOCKWAVE, "shockwave_blast": KEY_SHOCKWAVE, "blast": KEY_SHOCKWAVE, "aoe": KEY_SHOCKWAVE,
	"launch": KEY_LAUNCH, "launch_air": KEY_LAUNCH, "air_launch": KEY_LAUNCH, "uppercut": KEY_LAUNCH,
	"pull": KEY_PULL, "vortex": KEY_PULL, "vortex_pull": KEY_PULL, "vortex_tumble": KEY_PULL,
	"suction": KEY_PULL, "yank": KEY_PULL,
	"beam_tick": KEY_BEAM, "beam": KEY_BEAM, "beam_flinch": KEY_BEAM, "burn": KEY_BEAM,
	"guard_shield": KEY_GUARD, "guard": KEY_GUARD, "guard_brace": KEY_GUARD, "block": KEY_GUARD,
	"ko_blow": KEY_KO, "ko": KEY_KO,
}

const DOWNED_STATES: PackedStringArray = [
	"knockdown", "down", "downed", "ground_lie", "grounded", "getup", "get_up", "wakeup", "wake_up",
]

static func normalize_pose_key(raw_key: String) -> String:
	var k: String = raw_key.strip_edges().to_lower()
	return KEY_LIGHT if k.is_empty() else str(KEY_ALIASES.get(k, KEY_LIGHT))

static func is_downed_state(state_name: String) -> bool:
	return state_name.strip_edges().to_lower() in DOWNED_STATES

static func is_downed_fighter(fighter: FighterController) -> bool:
	return is_downed_state(fighter.state_name) or bool(fighter.get_meta(&"is_knockdown", false))

static func resolve_active_key(fighter: FighterController) -> String:
	if bool(fighter.get_meta(&"is_knockdown", false)):
		var phase: String = str(fighter.get_meta(&"knockdown_phase", ""))
		if phase == "ground":
			return KEY_GROUND_LIE
		if phase == "getup":
			return KEY_GETUP
		return KEY_KNOCKDOWN
	var st: String = fighter.state_name.strip_edges().to_lower()
	if st in ["knockdown", "down", "downed"]:
		return KEY_KNOCKDOWN
	if st in ["ground_lie", "grounded"]:
		return KEY_GROUND_LIE
	if st in ["getup", "get_up", "wakeup", "wake_up"]:
		return KEY_GETUP
	var meta_kind: String = str(fighter.get_meta(&"hit_reaction_kind", ""))
	if fighter.hitstun_timer <= 0.0 and st != "hit" and meta_kind.is_empty():
		return ""
	var raw_kind: String = meta_kind if not meta_kind.is_empty() else str(fighter.get_meta(&"hit_reaction_pose", ""))
	if raw_kind.is_empty():
		raw_kind = fighter.last_hit_kind
	if raw_kind.is_empty() and fighter._skeleton_rig != null:
		raw_kind = str(fighter._skeleton_rig.get("_hit_kind"))
	if raw_kind.is_empty():
		return KEY_GUT_FOLD if fighter.hitstun_duration > 0.30 else KEY_LIGHT
	return normalize_pose_key(raw_kind)

static func resolve_progress(fighter: FighterController, pose_key: String) -> float:
	var weight: Dictionary = FeelProfiles.weight_of(fighter.char_id)
	var lie_span: float = maxf(float(weight.get("lie_time", 0.55)), 0.05)
	var getup_span: float = maxf(float(weight.get("getup_time", 0.18)), 0.05)
	if bool(fighter.get_meta(&"is_knockdown", false)):
		var phase: String = str(fighter.get_meta(&"knockdown_phase", ""))
		if phase == "air":
			return clampf(float(fighter.get_meta(&"knockdown_air_elapsed", 0.0)) / 0.45, 0.0, 1.0)
		var rem: float = float(fighter.get_meta(&"knockdown_timer", 0.0))
		var span: float = getup_span if phase == "getup" else lie_span
		return 1.0 - clampf(rem / span, 0.0, 1.0)
	if pose_key in [KEY_KNOCKDOWN, KEY_GROUND_LIE, KEY_GETUP] and fighter.state_name != "hit":
		var fallback_dur: float = 0.42 if pose_key == KEY_KNOCKDOWN else (lie_span if pose_key == KEY_GROUND_LIE else getup_span)
		var total: float = maxf(fighter.hitstun_duration, fallback_dur)
		var left: float = fighter.state_timer if fighter.state_timer > 0.0 else fighter.hitstun_timer
		return clampf(1.0 - left / total, 0.0, 1.0) if left > 0.0 else 1.0
	return 1.0 - clampf(fighter.hitstun_timer / maxf(fighter.hitstun_duration, 0.01), 0.0, 1.0)


static func classify_rig_bone(bone_name: String) -> String:
	var key: String = bone_name.to_lower().replace("_", "").replace(".", "").replace("-", "").replace(" ", "")
	match key:
		"head", "jbipchead", "mixamorighead", "頭":
			return "head"
		"chest", "jbipcchest", "mixamorigspine2", "上半身2", "上半身２":
			return "chest"
		"upperchest", "jbipcupperchest", "spine2":
			return "upper_chest"
		"spine", "jbipcspine", "mixamorigspine", "mixamorigspine1", "spine1", "上半身":
			return "spine"
		"claviclel", "shoulderl", "leftshoulder", "jbiplshoulder", "mixamorigleftshoulder", "左肩":
			return "l_shoulder"
		"clavicler", "shoulderr", "rightshoulder", "jbiprshoulder", "mixamorigrightshoulder", "右肩":
			return "r_shoulder"
	return ""

## 扫描 Skeleton3D 返回 [head, chest, spine, l_shoulder, r_shoulder] 骨骼索引。
static func find_rig_bones(skeleton: Skeleton3D) -> PackedInt32Array:
	var res: PackedInt32Array = PackedInt32Array([-1, -1, -1, -1, -1])
	for i: int in skeleton.get_bone_count():
		match classify_rig_bone(String(skeleton.get_bone_name(i))):
			"head": res[0] = i
			"chest": res[1] = i
			"upper_chest":
				if res[1] < 0: res[1] = i
			"spine":
				if res[2] < 0: res[2] = i
			"l_shoulder": res[3] = i
			"r_shoulder": res[4] = i
	if res[1] < 0 and res[2] >= 0:
		res[1] = res[2]
	return res

## 在动画后处理阶段叠加脊柱/胸椎/肩部/头部受击形变（纯无状态数学，零节点分配）。
static func apply_hit_bones(sk: Skeleton3D, bones: PackedInt32Array, pitch: float, roll: float,
		yaw: float, fold: float, hunch: float, snap: float) -> void:
	if (is_zero_approx(pitch) and is_zero_approx(roll) and is_zero_approx(yaw)
			and is_zero_approx(fold) and is_zero_approx(hunch)):
		return
	var count: int = sk.get_bone_count()
	var head: int = bones[0]
	var chest: int = bones[1]
	var spine: int = bones[2]
	var l_sh: int = bones[3]
	var r_sh: int = bones[4]
	if spine >= 0 and spine < count and spine != chest and not is_zero_approx(fold):
		sk.set_bone_pose_rotation(spine, _twist(sk.get_bone_pose_rotation(spine), fold * 0.55, roll * 0.35, yaw * 0.30))
	if chest >= 0 and chest < count:
		var chest_fold: float = fold * (0.45 if spine >= 0 and spine != chest else 1.0)
		sk.set_bone_pose_rotation(chest, _twist(sk.get_bone_pose_rotation(chest), pitch + chest_fold, roll, yaw))
	if not is_zero_approx(hunch):
		if l_sh >= 0 and l_sh < count:
			sk.set_bone_pose_rotation(l_sh, _twist(sk.get_bone_pose_rotation(l_sh), hunch * 0.45, -hunch * 0.55, hunch * 0.70))
		if r_sh >= 0 and r_sh < count:
			sk.set_bone_pose_rotation(r_sh, _twist(sk.get_bone_pose_rotation(r_sh), hunch * 0.45, hunch * 0.55, -hunch * 0.70))
	if head >= 0 and head < count and head != chest:
		sk.set_bone_pose_rotation(head, _twist(sk.get_bone_pose_rotation(head), (pitch * 0.55 + fold * 0.22) * snap, roll * snap, yaw * 0.65 * snap))

static func _twist(base: Quaternion, p: float, r: float, y: float) -> Quaternion:
	return (base * Quaternion.from_euler(Vector3(p, y, r))).normalized()

# [chest_pitch_deg, head_pitch_deg, head_yaw_deg, head_roll_deg, wing_idle_deg, wing_action_deg, tail_sway_deg, tail_freq]
const _RIG_PERSONA: Dictionary = {
	CombatIds.CHAR_CHATGPT: [-5.0, -2.5, 0.0, 0.0, 12.0, 24.0, 0.0, 1.0],
	CombatIds.CHAR_CLAUDE: [-2.0, -1.5, 6.0, -4.0, 0.0, 0.0, 0.0, 1.0],
	CombatIds.CHAR_WHALE: [4.5, -2.5, 0.0, 0.0, 0.0, 0.0, 10.0, 1.6],
	CombatIds.CHAR_GEMINI: [-2.0, 1.5, -4.0, 7.0, 0.0, 0.0, 0.0, 1.0],
}

## 在动画后处理阶段叠加轻量角色姿态气场（展翼/摆尾/歪头/微昂首），零节点分配。
static func apply_persona_bones(sk: Skeleton3D, bones: PackedInt32Array, wing_bones: PackedInt32Array,
		tail_bones: PackedInt32Array, char_id: String, breath_phase: float, action_weight: float,
		state_name: String) -> void:
	if char_id.is_empty():
		return
	var cid: String = FeelProfiles.normalize_id(char_id)
	var cfg: Array = _RIG_PERSONA.get(cid, []) as Array
	if cfg.is_empty():
		return
	var count: int = sk.get_bone_count()
	var head: int = bones[0]
	var chest: int = bones[1]
	var breath: float = sin(breath_phase)
	var act: float = clampf(action_weight, 0.0, 1.0)
	if chest >= 0 and chest < count:
		var cp: float = deg_to_rad(float(cfg[0])) * (1.0 + 0.25 * act)
		var cy: float = deg_to_rad(8.0 * act) if cid == CombatIds.CHAR_GEMINI and state_name == "dodge" else 0.0
		if not is_zero_approx(cp) or not is_zero_approx(cy):
			sk.set_bone_pose_rotation(chest, _twist(sk.get_bone_pose_rotation(chest), cp, 0.0, cy))
	if head >= 0 and head < count and head != chest:
		var hp: float = deg_to_rad(float(cfg[1]) + breath * 1.2)
		var hy: float = deg_to_rad(float(cfg[2]))
		var hr: float = deg_to_rad(float(cfg[3]) + (breath * 3.0 if cid == CombatIds.CHAR_GEMINI else 0.0))
		sk.set_bone_pose_rotation(head, _twist(sk.get_bone_pose_rotation(head), hp, hr, hy))
	var wing_deg: float = lerpf(float(cfg[4]), float(cfg[5]), act)
	if not is_zero_approx(wing_deg) and not wing_bones.is_empty():
		var w_rad: float = deg_to_rad(wing_deg + breath * 2.0)
		for i: int in wing_bones.size():
			var b: int = wing_bones[i]
			if b < 0 or b >= count:
				continue
			var bn: String = String(sk.get_bone_name(b)).to_lower()
			var is_r: bool = bn.ends_with(".r") or bn.ends_with("_r") or "right" in bn or "右" in bn
			var is_l: bool = bn.ends_with(".l") or bn.ends_with("_l") or "left" in bn or "左" in bn
			var sgn: float = -1.0 if is_r or (not is_l and i % 2 == 1) else 1.0
			sk.set_bone_pose_rotation(b, _twist(sk.get_bone_pose_rotation(b), 0.0, sgn * w_rad, sgn * w_rad * 0.45))
	var tail_deg: float = float(cfg[6])
	if not is_zero_approx(tail_deg) and not tail_bones.is_empty():
		var freq: float = float(cfg[7]) * lerpf(1.0, 2.0, act)
		var amp: float = lerpf(1.0, 1.4, act)
		for i: int in tail_bones.size():
			var b: int = tail_bones[i]
			if b < 0 or b >= count:
				continue
			var sway: float = sin(breath_phase * freq - float(i) * 0.6) * deg_to_rad(tail_deg * (1.0 + 0.35 * float(i)) * amp)
			sk.set_bone_pose_rotation(b, _twist(sk.get_bone_pose_rotation(b), 0.0, sway * 0.35, sway))


# [spine_fold_deg, shoulder_hunch_deg, head_snap, hold_sec, decay_rate, min_dur, max_dur]
const BONE_PROFILES: Dictionary = {
	KEY_LIGHT: [0.0, 0.0, 1.38, 0.0, 12.5, 0.08, 0.65],
	KEY_GUT_FOLD: [42.0, 26.0, 0.78, 0.15, 7.5, 0.28, 0.75],
	KEY_KNOCKDOWN: [-14.0, -14.0, 1.15, 0.18, 5.5, 0.75, 0.75],
	KEY_SHOCKWAVE: [-22.0, -20.0, 1.25, 0.10, 8.0, 0.24, 0.70],
	KEY_LAUNCH: [-24.0, -14.0, 1.10, 0.12, 6.5, 0.65, 0.65],
	KEY_PULL: [18.0, 10.0, 1.20, 0.08, 8.5, 0.48, 0.48],
	KEY_PROJECTILE: [0.0, 0.0, 1.45, 0.0, 13.5, 0.08, 0.65],
	KEY_BEAM: [0.0, 0.0, 0.85, 0.0, 15.0, 0.08, 0.65],
	KEY_GUARD: [6.0, 8.0, 0.45, 0.0, 14.0, 0.08, 0.65],
	KEY_KO: [-20.0, -16.0, 1.30, 0.0, 6.0, 0.70, 0.70],
}

# [recoil_mul, fold_mul, hunch_mul, head_snap_mul, decay_mul, hold_add, kd_bounce_mul, getup_roll_deg]
const _HIT_VISUAL_DEFAULT: Array = [1.0, 1.0, 1.0, 1.0, 1.0, 0.0, 1.0, 26.0]
const _HIT_VISUALS: Dictionary = {
	CombatIds.CHAR_CHATGPT: [0.78, 0.72, 0.85, 0.78, 1.18, 0.0, 0.70, 18.0],
	CombatIds.CHAR_CLAUDE: [0.94, 0.92, 0.80, 0.94, 1.05, 0.0, 0.92, 16.0],
	CombatIds.CHAR_WHALE: [1.02, 0.96, 1.00, 0.92, 0.88, 0.03, 0.88, 24.0],
	CombatIds.CHAR_GEMINI: [1.22, 1.16, 1.10, 1.24, 1.04, 0.0, 1.35, 34.0],
}

static func _hit_visual_for(char_id: String) -> Array:
	if char_id.is_empty():
		return _HIT_VISUAL_DEFAULT
	return _HIT_VISUALS.get(FeelProfiles.normalize_id(char_id), _HIT_VISUAL_DEFAULT) as Array

## 计算骨架叠加受击脉冲参数。严格保留 hit_pitch/hit_roll/hit_yaw 方向符号契约（正面 z>0 为正）。
static func compute_bone_profile(raw_kind: String, local_dir: Vector3, prof: Dictionary,
		char_id: String = "") -> Dictionary:
	var pose_key: String = normalize_pose_key(raw_kind)
	var sp: float = float(prof.get("spine_pitch", 0.14))
	var sr: float = float(prof.get("spine_roll", 0.18))
	var hr: float = float(prof.get("head_roll", 0.30))
	var hitstun: float = float(prof.get("hitstun", 0.18))
	var cfg: Array = BONE_PROFILES.get(pose_key, BONE_PROFILES[KEY_LIGHT]) as Array
	var hv: Array = _hit_visual_for(char_id)
	var recoil_m: float = float(hv[0])
	var min_d: float = float(cfg[5])
	var max_d: float = float(cfg[6])
	var decay_until: float = min_d if is_equal_approx(min_d, max_d) else clampf(hitstun * 1.0 + 0.10, min_d, max_d)
	return {
		"pose_key": pose_key,
		"hit_pitch": local_dir.z * sp * recoil_m,
		"hit_roll": -local_dir.x * sr * recoil_m,
		"hit_yaw": (local_dir.x * sr * 0.5 + local_dir.x * hr * 0.5) * recoil_m,
		"spine_fold": deg_to_rad(float(cfg[0])) * float(hv[1]),
		"shoulder_hunch": deg_to_rad(float(cfg[1])) * float(hv[2]),
		"head_snap": float(cfg[2]) * float(hv[3]),
		"hold_time": float(cfg[3]) + float(hv[5]),
		"decay_rate": float(cfg[4]) * float(hv[4]),
		"decay_until": decay_until,
	}

## 计算根节点程序化受击姿态。model_root 本地 -Z 向前：负 pitch 前弯，正 pitch 后仰。
static func compute_body_pose(pose_key: String, local_hit: Vector3, progress: float,
		is_airborne: bool, breath_phase: float = 0.0, lean_scale: float = 1.0,
		single_phase_kd: bool = false, char_id: String = "") -> Dictionary:
	var p: float = clampf(progress, 0.0, 1.0)
	var hit_z: float = 1.0 if local_hit.is_zero_approx() else clampf(local_hit.z, -1.0, 1.0)
	var hit_x: float = clampf(local_hit.x, -1.0, 1.0)
	var back_sign: float = 1.0 if hit_z >= -0.15 else -1.0
	var side_sign: float = -1.0 if hit_x > 0.08 else (1.0 if hit_x < -0.08 else 1.0)
	var scale_clamped: float = clampf(lean_scale, 0.5, 2.2)
	var hv: Array = _hit_visual_for(char_id)
	var recoil_m: float = float(hv[0])
	var kd_bounce_m: float = float(hv[6])
	var getup_roll: float = float(hv[7])

	if pose_key == KEY_KNOCKDOWN and single_phase_kd:
		if p < 0.38:
			return _pose_knockdown(p / 0.38, back_sign, side_sign, kd_bounce_m)
		if p < 0.68:
			return _pose_ground_lie((p - 0.38) / 0.30, back_sign, side_sign, breath_phase)
		return _pose_getup((p - 0.68) / 0.32, back_sign, side_sign, getup_roll)

	match pose_key:
		KEY_KNOCKDOWN:
			return _pose_knockdown(p, back_sign, side_sign, kd_bounce_m)
		KEY_GROUND_LIE:
			return _pose_ground_lie(p, back_sign, side_sign, breath_phase)
		KEY_GETUP:
			return _pose_getup(p, back_sign, side_sign, getup_roll)
		KEY_GUT_FOLD:
			var snap: float = smoothstep(0.0, 0.11, p)
			var hold: float = 1.0 - smoothstep(0.56, 0.96, p)
			var fold: float = snap * hold
			var shock: float = 1.0 - smoothstep(0.0, 0.16, p)
			var pitch: float = -deg_to_rad(46.0) * float(hv[1]) * fold + hit_z * 0.09 * shock
			var roll: float = -hit_x * 0.16 * fold + side_sign * 0.045 * fold
			var yaw: float = hit_x * 0.22 * fold
			var off_y: float = -0.22 * recoil_m * fold
			var off_z: float = hit_z * 0.18 * (1.0 - smoothstep(0.20, 0.86, p))
			return _pack(Vector3(pitch, yaw, roll), Vector3(hit_x * 0.05 * fold, off_y, off_z),
					-0.052 * fold, 0.74, 26.0, 0.95, 0.42, -0.28, 0.32)
		KEY_SHOCKWAVE:
			var blast: float = smoothstep(0.0, 0.11, p) * (1.0 - smoothstep(0.32, 0.94, p))
			var lift: float = 0.060 * smoothstep(0.0, 0.18, p) * (1.0 - smoothstep(0.24, 0.72, p))
			var settle: float = -0.045 * smoothstep(0.52, 0.78, p) * (1.0 - smoothstep(0.80, 1.0, p))
			return _pack(Vector3(back_sign * deg_to_rad(32.0) * blast, hit_x * 0.14 * blast, -hit_x * 0.24 * blast),
					Vector3(hit_x * 0.08 * blast, lift + settle, back_sign * 0.24 * blast),
					-0.055 * blast, 0.70, 26.0, 0.76, 0.45, -0.12, 0.32)
		KEY_LAUNCH:
			var arch: float = 1.0 - smoothstep(0.10, 0.92, p)
			var tumble: float = sin(p * PI * 1.15) * (1.0 if is_airborne else 0.35)
			return _pack(Vector3(deg_to_rad(34.0) * arch + deg_to_rad(14.0) * tumble, side_sign * 0.28 * arch,
					side_sign * (0.26 * arch + 0.18 * tumble)),
					Vector3(0.0, 0.11 * arch, back_sign * 0.10 * arch),
					0.032 * smoothstep(0.0, 0.25, p) * (1.0 - smoothstep(0.35, 0.90, p)),
					0.76, 20.0, 0.88, 0.55, -0.10, 0.32)
		KEY_PULL:
			var yank: float = smoothstep(0.0, 0.14, p) * (1.0 - smoothstep(0.45, 0.95, p))
			var wobble: float = sin(p * PI * 2.5) * (1.0 - p)
			return _pack(Vector3(-deg_to_rad(24.0) * yank, (side_sign * 0.34 + wobble * 0.16) * yank,
					(side_sign * 0.28 + wobble * 0.12) * yank),
					Vector3(side_sign * 0.06 * wobble * yank, -0.055 * yank, -0.18 * yank),
					0.025 * yank, 0.72, 24.0, 0.65, 0.50, -0.12, 0.32)
		KEY_PROJECTILE:
			var flinch: float = 1.0 - smoothstep(0.05, 0.80, p)
			return _pack(Vector3(hit_z * 0.15 * flinch, (hit_x * 0.26 + side_sign * 0.10) * flinch,
					(-hit_x * 0.24 + side_sign * 0.08) * flinch),
					Vector3(hit_x * 0.06 * flinch, -0.014 * flinch, hit_z * 0.08 * flinch),
					-0.030 * flinch, 0.76, 28.0, 0.48, 0.40, -0.08, 0.32)
		KEY_BEAM:
			var fade: float = 1.0 - p
			var tremor: float = sin(p * PI * 4.0) * fade
			return _pack(Vector3(hit_z * 0.06 * fade, tremor * 0.04, tremor * 0.045),
					Vector3(0.0, 0.0, hit_z * 0.025 * fade), -0.015 * fade, 0.82, 28.0, 0.45, 0.34, -0.08, 0.32)
		KEY_GUARD:
			var brace: float = 1.0 - smoothstep(0.05, 0.85, p)
			return _pack(Vector3(hit_z * 0.06 * brace, -hit_x * 0.04 * brace, -hit_x * 0.05 * brace),
					Vector3(0.0, -0.035 * brace, hit_z * 0.045 * brace), -0.022 * brace, 0.84, 24.0, 0.45, 0.34, -0.08, 0.32)
		KEY_KO:
			var imp: float = 1.0 - smoothstep(0.06, 0.90, p)
			return _pack(Vector3(back_sign * deg_to_rad(38.0) * imp, hit_x * 0.25 * imp, -hit_x * 0.30 * imp),
					Vector3(0.0, 0.06 * imp, back_sign * 0.22 * imp), -0.055 * imp, 0.72, 22.0, 0.80, 0.45, -0.10, 0.32)
		_:
			# 轻击/普攻受击：清晰利落的整身后仰退步与甩头读感。
			var env: float = smoothstep(0.0, 0.10, p) * (1.0 - smoothstep(0.16, 0.88, p))
			var imp: float = 1.0 - smoothstep(0.04, 0.82, p)
			var recoil: float = 0.23 * scale_clamped * recoil_m * imp
			return _pack(Vector3(hit_z * recoil, hit_x * recoil * 0.75, -hit_x * recoil * 0.88),
					Vector3(hit_x * 0.06 * env, -0.026 * env, hit_z * 0.14 * clampf(scale_clamped, 0.7, 1.4) * env),
					-0.044 * imp, 0.76, 26.0, 0.52, 0.40, -0.10, 0.32)


static func _pose_knockdown(p: float, back_sign: float, side_sign: float, bounce_mul: float = 1.0) -> Dictionary:
	var fall_t: float = smoothstep(0.0, 0.68, p)
	var b_phase: float = clampf((p - 0.64) / 0.36, 0.0, 1.0)
	var bounce: float = sin(b_phase * PI) * smoothstep(0.60, 0.72, p) * (1.0 - smoothstep(0.84, 1.0, p)) * bounce_mul
	var pitch: float = back_sign * deg_to_rad(83.0) * fall_t - back_sign * deg_to_rad(6.0) * bounce
	var roll: float = side_sign * deg_to_rad(18.0) * fall_t
	var yaw: float = side_sign * 0.18 * fall_t
	var sin_p: float = sin(minf(absf(pitch), PI * 0.5))
	var off_y: float = 0.20 * sin_p + 0.045 * bounce
	var stretch: float = -0.048 * (1.0 - smoothstep(0.0, 0.35, p)) - 0.030 * bounce
	return _pack(Vector3(pitch, yaw, roll), Vector3(side_sign * 0.04 * fall_t, off_y, back_sign * 0.22 * fall_t),
			stretch, 0.80, 22.0, 1.60, 0.65, -0.10, 0.34)


static func _pose_ground_lie(p: float, back_sign: float, side_sign: float, breath_phase: float) -> Dictionary:
	var s_phase: float = clampf(p / 0.28, 0.0, 1.0)
	var settle: float = sin(s_phase * PI) * (1.0 - smoothstep(0.18, 0.32, p))
	var breathe: float = sin(breath_phase * 1.4) * 0.018
	var pitch: float = back_sign * deg_to_rad(83.0) - back_sign * deg_to_rad(4.5) * settle + breathe
	var roll: float = side_sign * deg_to_rad(18.0) + breathe * 0.5
	var off_y: float = 0.20 + 0.030 * settle + breathe * 0.25
	return _pack(Vector3(pitch, side_sign * 0.16, roll), Vector3(side_sign * 0.04, off_y, back_sign * 0.20),
			-0.018 * settle + breathe * 0.3, 0.88, 18.0, 1.60, 0.65, -0.10, 0.34)


static func _pose_getup(p: float, back_sign: float, side_sign: float, getup_roll_deg: float = 26.0) -> Dictionary:
	var push: float = smoothstep(0.28, 0.74, p)
	var stand: float = smoothstep(0.70, 1.0, p)
	var lie_pitch: float = back_sign * deg_to_rad(83.0)
	var pitch: float = lerpf(lerpf(lie_pitch, -deg_to_rad(16.0), push), 0.0, stand)
	var side_roll: float = side_sign * deg_to_rad(getup_roll_deg) * smoothstep(0.0, 0.24, p) * (1.0 - smoothstep(0.36, 0.78, p))
	var roll: float = lerpf(side_sign * deg_to_rad(18.0), 0.0, push) + side_roll
	var yaw: float = side_sign * 0.16 * (1.0 - push)
	var crouch_dip: float = -0.095 * smoothstep(0.34, 0.62, p) * (1.0 - smoothstep(0.68, 0.98, p))
	var clearance: float = 0.20 * sin(minf(absf(pitch), PI * 0.5)) * (1.0 - smoothstep(0.45, 0.75, p))
	var stretch: float = -0.038 * smoothstep(0.26, 0.54, p) * (1.0 - smoothstep(0.58, 0.85, p)) \
			+ 0.024 * smoothstep(0.58, 0.80, p) * (1.0 - smoothstep(0.84, 1.0, p))
	return _pack(Vector3(pitch, yaw, roll), Vector3(side_sign * 0.04 * (1.0 - push), clearance + crouch_dip,
			back_sign * 0.20 * (1.0 - push)), stretch, 0.82, 22.0, 1.60, 0.65, -0.16, 0.34)


static func _pack(angles: Vector3, offset: Vector3, stretch: float, damping: float, frequency: float,
		pitch_limit: float, roll_limit: float, y_min: float, y_max: float) -> Dictionary:
	return {
		"angles": angles, "offset": offset, "stretch": stretch,
		"damping": damping, "frequency": frequency,
		"pitch_limit": pitch_limit, "roll_limit": roll_limit, "y_min": y_min, "y_max": y_max,
	}
