extends RefCounted
## 四角色战斗手感与物理重量单一真源（纯静态常量表，O(1) 查表，零热路径分配）。
## 覆盖：普攻节奏/突进/射程/顿帧倍率、移动加减速/重力/闪避曲线、受击体重/韧性/起身、根节点姿态与弹簧阻尼。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")

const _PROFILES: Dictionary = {
	CombatIds.CHAR_WHALE: {
		"id": CombatIds.CHAR_WHALE, "label": "深海重潮",
		"melee": {
			"durations": [0.45, 0.51, 0.58, 0.90], "lunges": [5.4, 7.2, 6.8, 8.6],
			"active_at": 0.25, "hit_at": 0.32, "lunge_end": 0.54, "chain_window": 0.78, "side_sway": 2.8,
			"reach": 3.15, "finisher_reach": 3.85, "destruct_offset": 1.70, "destruct_radius": 2.15,
			"damage": [45.0, 58.0, 72.0, 104.0], "finisher_up_vel": 5.2, "mp_gain": 7.5,
			"hitstop_mul": 1.22, "time_scale_mul": 0.78, "shake_mul": 1.16, "fov_mul": 1.12,
			"ring_mul": 1.20, "sfx_pitch_offset": -0.10, "kb_horiz_mul": 1.24, "kb_up_mul": 1.04,
		},
		"locomotion": {
			"speed_mul": 0.98, "accel": 32.0, "air_steer_accel": 20.0, "decel": 20.0,
			"brake_threshold": 3.8, "brake_duration": 0.32, "brake_decel_div": 0.26,
			"turn_speed": 13.0, "idle_turn_speed": 10.0, "landing_norm": 14.0, "domain_speed_mul": 1.10,
			"gravity_mul": 0.90, "air_attack_grav": 0.20, "air_dodge_grav": 0.10, "air_dodge_min_vy": -1.2,
			"dodge_speed_start": 2.48, "dodge_speed_end": 0.68, "dodge_recovery": 0.24, "dodge_exit_mul": 0.58,
		},
		"weight": {
			"mass": 1.12, "kb_resist": 0.90, "launch_resist": 0.90, "hit_friction": 20.5,
			"hitstun_mul": 1.00, "lie_time": 0.58, "getup_time": 0.21,
		},
		"pose": {
			"idle_rate": 0.94, "poise": Vector3(-0.036, -0.105, -0.025),
			"stride": Vector3(0.088, 1.06, 1.00), "hang": Vector3(-0.030, -0.115, -0.060),
			"guard": Vector3(-0.105, -0.110, -0.035), "intro": "Skill_R",
			"win": Vector3(0.062, -0.215, -0.055), "win_rate": 1.02,
			"spring_freq_mul": 0.86, "spring_damp_mul": 0.94, "attack_lean_mul": 1.12, "dodge_lean_mul": 0.94,
		},
	},
	CombatIds.CHAR_CLAUDE: {
		"id": CombatIds.CHAR_CLAUDE, "label": "律令剑尖",
		"melee": {
			"durations": [0.36, 0.42, 0.49, 0.78], "lunges": [5.2, 6.4, 6.0, 7.6],
			"active_at": 0.19, "hit_at": 0.28, "lunge_end": 0.46, "chain_window": 0.74, "side_sway": 1.7,
			"reach": 3.05, "finisher_reach": 3.60, "destruct_offset": 1.60, "destruct_radius": 1.80,
			"damage": [41.0, 53.0, 67.0, 96.0], "finisher_up_vel": 5.0, "mp_gain": 6.5,
			"hitstop_mul": 0.94, "time_scale_mul": 0.85, "shake_mul": 0.92, "fov_mul": 0.96,
			"ring_mul": 0.96, "sfx_pitch_offset": 0.06, "kb_horiz_mul": 0.94, "kb_up_mul": 0.78,
		},
		"locomotion": {
			"speed_mul": 1.00, "accel": 42.0, "air_steer_accel": 24.0, "decel": 31.0,
			"brake_threshold": 4.5, "brake_duration": 0.20, "brake_decel_div": 0.18,
			"turn_speed": 16.5, "idle_turn_speed": 13.0, "landing_norm": 15.5, "domain_speed_mul": 1.06,
			"gravity_mul": 0.98, "air_attack_grav": 0.22, "air_dodge_grav": 0.12, "air_dodge_min_vy": -1.2,
			"dodge_speed_start": 2.62, "dodge_speed_end": 0.72, "dodge_recovery": 0.17, "dodge_exit_mul": 0.60,
		},
		"weight": {
			"mass": 1.00, "kb_resist": 0.98, "launch_resist": 0.98, "hit_friction": 19.0,
			"hitstun_mul": 0.95, "lie_time": 0.52, "getup_time": 0.16,
		},
		"pose": {
			"idle_rate": 0.73, "poise": Vector3(0.002, 0.095, -0.020),
			"stride": Vector3(0.054, 0.78, 0.72), "hang": Vector3(0.054, 0.10, -0.035),
			"guard": Vector3(-0.032, -0.162, 0.025), "intro": "Domain_Pose",
			"win": Vector3(0.020, 0.205, -0.040), "win_rate": 0.74,
			"spring_freq_mul": 1.08, "spring_damp_mul": 1.12, "attack_lean_mul": 0.92, "dodge_lean_mul": 1.00,
		},
	},
	CombatIds.CHAR_CHATGPT: {
		"id": CombatIds.CHAR_CHATGPT, "label": "白龙重压",
		"melee": {
			"durations": [0.41, 0.47, 0.55, 0.88], "lunges": [7.4, 10.0, 9.2, 11.4],
			"active_at": 0.23, "hit_at": 0.32, "lunge_end": 0.54, "chain_window": 0.72, "side_sway": 2.0,
			"reach": 2.95, "finisher_reach": 3.65, "destruct_offset": 1.65, "destruct_radius": 2.00,
			"damage": [44.0, 56.0, 72.0, 106.0], "finisher_up_vel": 6.1, "mp_gain": 6.0,
			"hitstop_mul": 1.28, "time_scale_mul": 0.72, "shake_mul": 1.24, "fov_mul": 1.22,
			"ring_mul": 1.16, "sfx_pitch_offset": -0.07, "kb_horiz_mul": 1.18, "kb_up_mul": 1.12,
		},
		"locomotion": {
			"speed_mul": 1.02, "accel": 41.0, "air_steer_accel": 23.0, "decel": 24.0,
			"brake_threshold": 4.2, "brake_duration": 0.27, "brake_decel_div": 0.22,
			"turn_speed": 15.0, "idle_turn_speed": 11.5, "landing_norm": 13.8, "domain_speed_mul": 1.14,
			"gravity_mul": 1.06, "air_attack_grav": 0.24, "air_dodge_grav": 0.09, "air_dodge_min_vy": -0.9,
			"dodge_speed_start": 2.95, "dodge_speed_end": 0.82, "dodge_recovery": 0.20, "dodge_exit_mul": 0.68,
		},
		"weight": {
			"mass": 1.22, "kb_resist": 0.76, "launch_resist": 0.78, "hit_friction": 23.5,
			"hitstun_mul": 0.88, "lie_time": 0.55, "getup_time": 0.19,
		},
		"pose": {
			"idle_rate": 0.82, "poise": Vector3(0.012, -0.060, 0.012),
			"stride": Vector3(0.068, 0.93, 0.86), "hang": Vector3(0.035, -0.062, 0.018),
			"guard": Vector3(-0.047, 0.105, -0.018), "intro": "Skill_Q",
			"win": Vector3(0.042, -0.145, 0.023), "win_rate": 0.90,
			"spring_freq_mul": 1.02, "spring_damp_mul": 0.98, "attack_lean_mul": 1.16, "dodge_lean_mul": 1.14,
		},
	},
	CombatIds.CHAR_GEMINI: {
		"id": CombatIds.CHAR_GEMINI, "label": "双星游侠",
		"melee": {
			"durations": [0.34, 0.38, 0.44, 0.70], "lunges": [6.8, 8.8, 8.4, 9.6],
			"active_at": 0.18, "hit_at": 0.26, "lunge_end": 0.48, "chain_window": 0.68, "side_sway": 3.0,
			"reach": 2.75, "finisher_reach": 3.35, "destruct_offset": 1.45, "destruct_radius": 1.75,
			"damage": [38.0, 48.0, 62.0, 90.0], "finisher_up_vel": 6.9, "mp_gain": 6.0,
			"hitstop_mul": 0.76, "time_scale_mul": 1.25, "shake_mul": 0.82, "fov_mul": 0.88,
			"ring_mul": 0.92, "sfx_pitch_offset": 0.14, "kb_horiz_mul": 0.84, "kb_up_mul": 1.24,
		},
		"locomotion": {
			"speed_mul": 1.08, "accel": 50.0, "air_steer_accel": 29.0, "decel": 33.0,
			"brake_threshold": 5.0, "brake_duration": 0.17, "brake_decel_div": 0.16,
			"turn_speed": 19.0, "idle_turn_speed": 14.5, "landing_norm": 16.5, "domain_speed_mul": 1.26,
			"gravity_mul": 0.84, "air_attack_grav": 0.17, "air_dodge_grav": 0.08, "air_dodge_min_vy": -0.8,
			"dodge_speed_start": 3.15, "dodge_speed_end": 0.88, "dodge_recovery": 0.14, "dodge_exit_mul": 0.74,
		},
		"weight": {
			"mass": 0.84, "kb_resist": 1.16, "launch_resist": 1.14, "hit_friction": 15.5,
			"hitstun_mul": 1.06, "lie_time": 0.48, "getup_time": 0.14,
		},
		"pose": {
			"idle_rate": 1.09, "poise": Vector3(-0.022, 0.055, 0.032),
			"stride": Vector3(0.104, 1.22, 0.79), "hang": Vector3(-0.058, 0.155, 0.085),
			"guard": Vector3(-0.082, 0.185, 0.045), "intro": "Skill_E",
			"win": Vector3(-0.026, 0.092, 0.068), "win_rate": 1.12,
			"spring_freq_mul": 1.20, "spring_damp_mul": 0.88, "attack_lean_mul": 1.05, "dodge_lean_mul": 1.22,
		},
	},
}

static func normalize_id(char_id: String) -> String:
	var cid: String = char_id.strip_edges().to_lower()
	if cid == "deepseek":
		return CombatIds.CHAR_WHALE
	if _PROFILES.has(cid):
		return cid
	return CombatIds.CHAR_CHATGPT

static func of(char_id: String) -> Dictionary:
	var cid: String = normalize_id(char_id)
	var prof: Dictionary = _PROFILES[cid] as Dictionary
	return prof

static func melee_of(char_id: String) -> Dictionary:
	var prof: Dictionary = of(char_id)
	var melee: Dictionary = prof["melee"] as Dictionary
	return melee

static func locomotion_of(char_id: String) -> Dictionary:
	var prof: Dictionary = of(char_id)
	var loco: Dictionary = prof["locomotion"] as Dictionary
	return loco

static func weight_of(char_id: String) -> Dictionary:
	var prof: Dictionary = of(char_id)
	var weight: Dictionary = prof["weight"] as Dictionary
	return weight

static func pose_of(char_id: String) -> Dictionary:
	var prof: Dictionary = of(char_id)
	var pose: Dictionary = prof["pose"] as Dictionary
	return pose
