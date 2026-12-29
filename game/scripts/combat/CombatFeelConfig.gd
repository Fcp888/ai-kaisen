class_name CombatFeelConfig
extends RefCounted

## 时间用秒，FOV 用度，sfx_db 为相对增益。击退反馈只影响表现。
## 查询返回独立副本。技能和普攻的 ring_scale 是倍率，投射物 wave_size 是世界单位。
## 联机只对攻受双方的动画应用 local_time_scale，按真实秒数 local_hitstop 恢复原速。
## 同一轮多弹命中取最长剩余时间，不累加。black_flash_crit 只标记重击表现，不改变伤害。
const MAX_LOCAL_HITSTOP := 0.12
const MIN_LOCAL_TIME_SCALE := 0.05
const BLACK_FLASH_SECONDS := 0.045
const BLACK_FLASH_CHROMATIC_SECONDS := 0.14
const CAMERA_PUNCH_MS := 135.0
const HEAVY_IMPACT_FOV := 3.2

const ACCENTS := {
	"default": {"primary": Color("#3286df"), "core": Color("#ffffff"), "rim": Color("#78faff")},
	"whale": {"primary": Color("#0754d9"), "core": Color("#f6ffff"), "rim": Color("#21daff")},
	"claude": {"primary": Color("#d60932"), "core": Color("#ffda78"), "rim": Color("#ff6421")},
	"chatgpt": {"primary": Color("#f5ffff"), "core": Color("#ffe5a0"), "rim": Color("#339fd7")},
	"gemini": {"primary": Color("#5632ed"), "core": Color("#ff74ec"), "rim": Color("#80dfff")},
}

const MELEE_PROFILES := {
	1: {
		"hitstop": 0.022, "shake": 0.09, "fov_kick": 0.55, "ring_scale": 0.92,
		"local_hitstop": 0.022, "local_time_scale": 0.28, "black_flash_crit": false,
		"ring_count": 1, "spark_count": 8, "flash_strength": 0.24, "flash_duration": 0.045,
		"sfx_pitch": 1.08, "sfx_db": 0.0, "knockback_feedback": 0.8,
	},
	2: {
		"hitstop": 0.027, "shake": 0.12, "fov_kick": 0.7, "ring_scale": 1.06,
		"local_hitstop": 0.027, "local_time_scale": 0.22, "black_flash_crit": false,
		"ring_count": 1, "spark_count": 11, "flash_strength": 0.31, "flash_duration": 0.052,
		"sfx_pitch": 1.12, "sfx_db": 0.5, "knockback_feedback": 0.9,
	},
	3: {
		"hitstop": 0.034, "shake": 0.17, "fov_kick": 1.05, "ring_scale": 1.22,
		"local_hitstop": 0.034, "local_time_scale": 0.16, "black_flash_crit": false,
		"ring_count": 1, "spark_count": 15, "flash_strength": 0.4, "flash_duration": 0.063,
		"sfx_pitch": 1.16, "sfx_db": 1, "knockback_feedback": 1.0,
	},
	4: {
		"hitstop": 0.078, "shake": 0.48, "fov_kick": 2.6, "ring_scale": 1.95,
		"local_hitstop": 0.078, "local_time_scale": 0.08, "black_flash_crit": true,
		"ring_count": 2, "spark_count": 32, "flash_strength": 0.85, "flash_duration": 0.115,
		"sfx_pitch": 0.87, "sfx_db": 2.5, "knockback_feedback": 1.8,
	},
}

const SKILL_PROFILES := {
	"default_ranged": {
		"cast_ring_scale": 1.0, "cast_ring_count": 1, "cast_spark_count": 6,
		"cast_shake": 0.035, "cast_fov_kick": 0.3, "cast_color": ACCENTS["default"]["primary"],
		"core_color": ACCENTS["default"]["core"], "hit_hitstop": 0.018, "hit_shake": 0.12,
		"local_hitstop": 0.018, "local_time_scale": 0.30, "black_flash_crit": false,
		"hit_ring_scale": 1.0, "hit_spark_count": 10, "flash_strength": 0.3,
		"ground_ripple": false, "label": "远击", "spark_style": "steel",
	},
	"whale_Q": {
		"cast_ring_scale": 1.12, "cast_ring_count": 1, "cast_spark_count": 9,
		"cast_shake": 0.06, "cast_fov_kick": 0.45, "cast_color": ACCENTS["whale"]["primary"],
		"core_color": ACCENTS["whale"]["core"], "hit_hitstop": 0.026, "hit_shake": 0.16,
		"local_hitstop": 0.026, "local_time_scale": 0.24, "black_flash_crit": false,
		"hit_ring_scale": 1.18, "hit_spark_count": 12, "flash_strength": 0.36,
		"ground_ripple": false, "label": "水箭",
	},
	"whale_E": {
		"cast_ring_scale": 2.35, "cast_ring_count": 2, "cast_spark_count": 34,
		"cast_shake": 0.26, "cast_fov_kick": 1.9, "cast_color": ACCENTS["whale"]["primary"],
		"core_color": ACCENTS["whale"]["core"], "hit_hitstop": 0.08, "hit_shake": 0.68,
		"local_hitstop": 0.08, "local_time_scale": 0.08, "black_flash_crit": true,
		"hit_ring_scale": 2.6, "hit_spark_count": 38, "flash_strength": 0.84,
		"ground_ripple": true, "label": "鲸潮破阵",
	},
	"whale_R": {
		"cast_ring_scale": 2.8, "cast_ring_count": 3, "cast_spark_count": 42,
		"cast_shake": 0.32, "cast_fov_kick": 2.5, "cast_color": ACCENTS["whale"]["primary"],
		"core_color": ACCENTS["whale"]["core"], "hit_hitstop": 0.09, "hit_shake": 0.78,
		"local_hitstop": 0.09, "local_time_scale": 0.08, "black_flash_crit": false,
		"hit_ring_scale": 3.1, "hit_spark_count": 48, "flash_strength": 0.92,
		"ground_ripple": true, "label": "深海漩涡",
	},
	"claude_Q": {
		"cast_ring_scale": 1.12, "cast_ring_count": 1, "cast_spark_count": 9,
		"cast_shake": 0.06, "cast_fov_kick": 0.45, "cast_color": ACCENTS["claude"]["primary"],
		"core_color": ACCENTS["claude"]["core"], "hit_hitstop": 0.026, "hit_shake": 0.16,
		"local_hitstop": 0.026, "local_time_scale": 0.24, "black_flash_crit": false,
		"hit_ring_scale": 1.18, "hit_spark_count": 12, "flash_strength": 0.36,
		"ground_ripple": false, "label": "飞页",
	},
	"claude_E": {
		"cast_ring_scale": 2.15, "cast_ring_count": 2, "cast_spark_count": 30,
		"cast_shake": 0.3, "cast_fov_kick": 2.1, "cast_color": ACCENTS["claude"]["primary"],
		"core_color": ACCENTS["claude"]["core"], "hit_hitstop": 0.088, "hit_shake": 0.74,
		"local_hitstop": 0.088, "local_time_scale": 0.08, "black_flash_crit": true,
		"hit_ring_scale": 2.45, "hit_spark_count": 34, "flash_strength": 0.88,
		"ground_ripple": true, "label": "赤印封禁",
	},
	"claude_R": {
		"cast_ring_scale": 2.8, "cast_ring_count": 3, "cast_spark_count": 42,
		"cast_shake": 0.32, "cast_fov_kick": 2.5, "cast_color": ACCENTS["claude"]["primary"],
		"core_color": ACCENTS["claude"]["core"], "hit_hitstop": 0.09, "hit_shake": 0.78,
		"local_hitstop": 0.09, "local_time_scale": 0.08, "black_flash_crit": false,
		"hit_ring_scale": 3.1, "hit_spark_count": 48, "flash_strength": 0.92,
		"ground_ripple": true, "label": "拒绝请求",
	},
	"chatgpt_Q": {
		"cast_ring_scale": 1.12, "cast_ring_count": 1, "cast_spark_count": 9,
		"cast_shake": 0.06, "cast_fov_kick": 0.45, "cast_color": ACCENTS["chatgpt"]["primary"],
		"core_color": ACCENTS["chatgpt"]["core"], "hit_hitstop": 0.026, "hit_shake": 0.16,
		"local_hitstop": 0.026, "local_time_scale": 0.24, "black_flash_crit": false,
		"hit_ring_scale": 1.18, "hit_spark_count": 12, "flash_strength": 0.36,
		"ground_ripple": false, "label": "龙息",
	},
	"chatgpt_E": {
		"cast_ring_scale": 2.55, "cast_ring_count": 2, "cast_spark_count": 28,
		"cast_shake": 0.23, "cast_fov_kick": 2.35, "cast_color": ACCENTS["chatgpt"]["primary"],
		"core_color": ACCENTS["chatgpt"]["core"], "hit_hitstop": 0.065, "hit_shake": 0.54,
		"local_hitstop": 0.065, "local_time_scale": 0.10, "black_flash_crit": true,
		"hit_ring_scale": 2.8, "hit_spark_count": 32, "flash_strength": 0.76,
		"ground_ripple": true, "label": "白翼音爆",
	},
	"chatgpt_R": {
		"cast_ring_scale": 2.8, "cast_ring_count": 3, "cast_spark_count": 42,
		"cast_shake": 0.32, "cast_fov_kick": 2.5, "cast_color": ACCENTS["chatgpt"]["primary"],
		"core_color": ACCENTS["chatgpt"]["core"], "hit_hitstop": 0.09, "hit_shake": 0.78,
		"local_hitstop": 0.09, "local_time_scale": 0.08, "black_flash_crit": false,
		"hit_ring_scale": 3.1, "hit_spark_count": 48, "flash_strength": 0.92,
		"ground_ripple": true, "label": "多模态环",
	},
	"gemini_Q": {
		"cast_ring_scale": 1.12, "cast_ring_count": 1, "cast_spark_count": 9,
		"cast_shake": 0.06, "cast_fov_kick": 0.45, "cast_color": ACCENTS["gemini"]["primary"],
		"core_color": ACCENTS["gemini"]["core"], "hit_hitstop": 0.026, "hit_shake": 0.16,
		"local_hitstop": 0.026, "local_time_scale": 0.24, "black_flash_crit": false,
		"hit_ring_scale": 1.18, "hit_spark_count": 12, "flash_strength": 0.36,
		"ground_ripple": false, "label": "星矢",
	},
	"gemini_E": {
		"cast_ring_scale": 2.25, "cast_ring_count": 3, "cast_spark_count": 40,
		"cast_shake": 0.24, "cast_fov_kick": 2.05, "cast_color": ACCENTS["gemini"]["primary"],
		"core_color": ACCENTS["gemini"]["core"], "hit_hitstop": 0.06, "hit_shake": 0.46,
		"local_hitstop": 0.06, "local_time_scale": 0.12, "black_flash_crit": true,
		"hit_ring_scale": 2.3, "hit_spark_count": 44, "flash_strength": 0.81,
		"ground_ripple": true, "label": "星穹新星",
	},
	"gemini_R": {
		"cast_ring_scale": 2.8, "cast_ring_count": 3, "cast_spark_count": 42,
		"cast_shake": 0.32, "cast_fov_kick": 2.5, "cast_color": ACCENTS["gemini"]["primary"],
		"core_color": ACCENTS["gemini"]["core"], "hit_hitstop": 0.09, "hit_shake": 0.78,
		"local_hitstop": 0.09, "local_time_scale": 0.08, "black_flash_crit": false,
		"hit_ring_scale": 3.1, "hit_spark_count": 48, "flash_strength": 0.92,
		"ground_ripple": true, "label": "四角星雨",
	},
	"domain_burst": {
		"cast_ring_scale": 3.4, "cast_ring_count": 3, "cast_spark_count": 48,
		"cast_shake": 0.4, "cast_fov_kick": 3.0, "cast_color": ACCENTS["default"]["primary"],
		"core_color": ACCENTS["default"]["core"], "hit_hitstop": 0.1, "hit_shake": 0.85,
		"local_hitstop": 0.1, "local_time_scale": 0.08, "black_flash_crit": true,
		"hit_ring_scale": 3.6, "hit_spark_count": 56, "flash_strength": 0.95,
		"ground_ripple": true, "label": "领域爆发",
	},
}

## 弹体的波纹尺寸、火花数与震屏强度由 Projectile._impact 读取。
const PROJECTILE_PROFILES := {
	"orb": {
		"hitstop": 0.018, "wave_size": 1.6, "spark_count": 10, "shake": 0.16,
		"local_hitstop": 0.018, "local_time_scale": 0.30, "black_flash_crit": false,
	},
	"water": {
		"hitstop": 0.023, "wave_size": 1.9, "spark_count": 13, "shake": 0.18,
		"local_hitstop": 0.023, "local_time_scale": 0.26, "black_flash_crit": false,
	},
	"whale": {
		"hitstop": 0.023, "wave_size": 1.9, "spark_count": 13, "shake": 0.18,
		"local_hitstop": 0.023, "local_time_scale": 0.26, "black_flash_crit": false,
	},
	"page": {
		"hitstop": 0.025, "wave_size": 1.8, "spark_count": 12, "shake": 0.2,
		"local_hitstop": 0.025, "local_time_scale": 0.24, "black_flash_crit": false,
	},
	"blade": {
		"hitstop": 0.025, "wave_size": 1.8, "spark_count": 12, "shake": 0.2,
		"local_hitstop": 0.025, "local_time_scale": 0.24, "black_flash_crit": false,
	},
	"claude": {
		"hitstop": 0.025, "wave_size": 1.8, "spark_count": 12, "shake": 0.2,
		"local_hitstop": 0.025, "local_time_scale": 0.24, "black_flash_crit": false,
	},
	"dragon": {
		"hitstop": 0.028, "wave_size": 2.2, "spark_count": 16, "shake": 0.23,
		"local_hitstop": 0.028, "local_time_scale": 0.20, "black_flash_crit": false,
	},
	"chatgpt": {
		"hitstop": 0.028, "wave_size": 2.2, "spark_count": 16, "shake": 0.23,
		"local_hitstop": 0.028, "local_time_scale": 0.20, "black_flash_crit": false,
	},
	"gemini_star": {
		"hitstop": 0.016, "wave_size": 1.7, "spark_count": 12, "shake": 0.13,
		"local_hitstop": 0.016, "local_time_scale": 0.36, "black_flash_crit": false,
	},
	"vortex": {
		"hitstop": 0.0, "wave_size": 2.5, "spark_count": 8, "shake": 0.08,
		"local_hitstop": 0.0, "local_time_scale": 1.0, "black_flash_crit": false,
	},
	"whirlpool": {
		"hitstop": 0.0, "wave_size": 2.5, "spark_count": 8, "shake": 0.08,
		"local_hitstop": 0.0, "local_time_scale": 1.0, "black_flash_crit": false,
	},
	"giant_whale": {
		"hitstop": 0.08, "wave_size": 8.5, "spark_count": 38, "shake": 0.68,
		"local_hitstop": 0.08, "local_time_scale": 0.08, "black_flash_crit": true,
	},
	"fengjin": {
		"hitstop": 0.088, "wave_size": 9.0, "spark_count": 34, "shake": 0.74,
		"local_hitstop": 0.088, "local_time_scale": 0.08, "black_flash_crit": true,
	},
	"gemini_super_star": {
		"hitstop": 0.06, "wave_size": 5.0, "spark_count": 44, "shake": 0.46,
		"local_hitstop": 0.06, "local_time_scale": 0.12, "black_flash_crit": true,
	},
}


# ---------------------------------------------------------------------------
# 多类型受击反馈（数据驱动，拒绝零散 if 堆砌）
# ---------------------------------------------------------------------------
const HIT_KIND_LIGHT := "light_slash"
const HIT_KIND_HEAVY := "heavy_finisher"
const HIT_KIND_LAUNCH := "launch_air"
const HIT_KIND_PROJECTILE := "projectile"
const HIT_KIND_BEAM := "beam_tick"
const HIT_KIND_SHOCKWAVE := "shockwave"
const HIT_KIND_GUARD := "guard_shield"
const HIT_KIND_KO := "ko_blow"

## 每类受击的姿态/弹簧/骨骼/视觉参数。
## hitstun 秒；pitch/roll/yaw 为局部空间弹簧冲量倍率（方向由 local_hit.z/.x 的符号决定）；
## spine_pitch/spine_roll/head_roll 为叠加骨骼脉冲幅度（弧度级）；anim 为空表示纯程序化、不重播命中片段（防连跳鬼畜）。
const HIT_PROFILES := {
	HIT_KIND_LIGHT: {
		"hitstun": 0.18, "anim": "Hit_Light", "anim_speed": 1.55, "lean": 1.0,
		"pitch": 1.8, "roll": 1.5, "yaw": 0.9, "stretch": -0.055, "stretch_vel": -0.8, "lift": 0.0,
		"spine_pitch": 0.12, "spine_roll": 0.18, "head_roll": 0.30,
		"flash_duration": 0.075, "flash_strength": 0.48, "dust": 0.65, "spark_heavy": false, "shake": 0.0,
	},
	HIT_KIND_HEAVY: {
		"hitstun": 0.42, "anim": "Hit_Heavy", "anim_speed": 1.35, "lean": 1.9,
		"pitch": 3.4, "roll": 2.0, "yaw": 1.2, "stretch": -0.095, "stretch_vel": -1.4, "lift": 0.02,
		"spine_pitch": 0.30, "spine_roll": 0.28, "head_roll": 0.55,
		"flash_duration": 0.115, "flash_strength": 0.85, "dust": 1.2, "spark_heavy": true, "shake": 0.10,
	},
	HIT_KIND_LAUNCH: {
		"hitstun": 0.50, "anim": "Hit_Heavy", "anim_speed": 0.9, "lean": 1.4,
		"pitch": 2.6, "roll": 0.6, "yaw": 0.4, "stretch": -0.06, "stretch_vel": -1.0, "lift": 0.12,
		"spine_pitch": 0.35, "spine_roll": 0.12, "head_roll": 0.24,
		"flash_duration": 0.09, "flash_strength": 0.7, "dust": 0.0, "spark_heavy": true, "shake": 0.06,
	},
	HIT_KIND_PROJECTILE: {
		"hitstun": 0.16, "anim": "Hit_Light", "anim_speed": 1.4, "lean": 0.7,
		"pitch": 1.1, "roll": 1.0, "yaw": 0.5, "stretch": -0.04, "stretch_vel": -0.6, "lift": 0.0,
		"spine_pitch": 0.08, "spine_roll": 0.12, "head_roll": 0.22,
		"flash_duration": 0.06, "flash_strength": 0.4, "dust": 0.0, "spark_heavy": false, "shake": 0.0,
	},
	HIT_KIND_BEAM: {
		"hitstun": 0.10, "anim": "", "anim_speed": 1.0, "lean": 0.3,
		"pitch": 0.3, "roll": 0.25, "yaw": 0.2, "stretch": -0.02, "stretch_vel": -0.3, "lift": 0.0,
		"spine_pitch": 0.03, "spine_roll": 0.05, "head_roll": 0.10,
		"flash_duration": 0.05, "flash_strength": 0.35, "dust": 0.0, "spark_heavy": false, "shake": 0.0,
	},
	HIT_KIND_SHOCKWAVE: {
		"hitstun": 0.45, "anim": "Hit_Heavy", "anim_speed": 1.2, "lean": 1.7,
		"pitch": 2.6, "roll": 1.8, "yaw": 1.0, "stretch": -0.11, "stretch_vel": -1.6, "lift": 0.06,
		"spine_pitch": 0.26, "spine_roll": 0.30, "head_roll": 0.60,
		"flash_duration": 0.10, "flash_strength": 0.8, "dust": 1.5, "spark_heavy": true, "shake": 0.16,
	},
	HIT_KIND_GUARD: {
		"hitstun": 0.0, "anim": "", "anim_speed": 1.0, "lean": 0.3,
		"pitch": 0.25, "roll": 0.15, "yaw": 0.1, "stretch": 0.0, "stretch_vel": -0.2, "lift": 0.0,
		"spine_pitch": 0.04, "spine_roll": 0.06, "head_roll": 0.08,
		"flash_duration": 0.11, "flash_strength": 0.0, "dust": 0.0, "spark_heavy": false, "shake": 0.0,
	},
	HIT_KIND_KO: {
		"hitstun": 0.0, "anim": "", "anim_speed": 1.0, "lean": 2.2,
		"pitch": 4.0, "roll": 2.2, "yaw": 1.4, "stretch": -0.12, "stretch_vel": -2.0, "lift": 0.10,
		"spine_pitch": 0.40, "spine_roll": 0.35, "head_roll": 0.70,
		"flash_duration": 0.13, "flash_strength": 0.95, "dust": 1.6, "spark_heavy": true, "shake": 0.22,
	},
}

## 超出该距离且非重击视为远程弹幕；重击竖直击退超过该值视为范围冲击波。
const HIT_MELEE_REACH := 3.6
const HIT_KNOCKUP_SHOCKWAVE := 4.0

static func get_hit_kind_profile(kind: String) -> Dictionary:
	return HIT_PROFILES.get(kind.strip_edges().to_lower(), HIT_PROFILES[HIT_KIND_LIGHT]).duplicate()

## 未显式指定 hit_kind 的旧调用兜底：按 heavy / knockup.y / 水平冲量 / 护盾 / 是否落地 / 致死 / 来源距离自动归类，
## 绝不退化为千篇一律的单一受击。
static func infer_hit_kind(explicit: String, heavy: bool, knockup_y: float, horizontal_impulse: float,
		shield_active: bool, is_on_floor: bool, will_die: bool, attacker_distance: float) -> String:
	if not explicit.is_empty() and HIT_PROFILES.has(explicit):
		# 护盾生效时无论原始类型都按格挡表现；空中被终结重击自动升级为挑空受击。
		if shield_active:
			return HIT_KIND_GUARD
		if explicit == HIT_KIND_HEAVY and not is_on_floor:
			return HIT_KIND_LAUNCH
		return explicit
	if will_die:
		return HIT_KIND_KO
	if shield_active:
		return HIT_KIND_GUARD
	if heavy:
		if knockup_y >= HIT_KNOCKUP_SHOCKWAVE:
			return HIT_KIND_SHOCKWAVE
		if not is_on_floor:
			return HIT_KIND_LAUNCH
		return HIT_KIND_HEAVY
	if horizontal_impulse < 1.0:
		return HIT_KIND_BEAM
	if attacker_distance > HIT_MELEE_REACH:
		return HIT_KIND_PROJECTILE
	return HIT_KIND_LIGHT


## 运行时扩展与内置常量分开。只收扁平值，避免静态表持有节点、资源或外部容器。
static var _characters: Dictionary = {}


## accent 必填 primary/core/rim 三色。skills 按 Q/E/R 提供差异字段，其余继承远击与角色配色。
## 同名扩展整份替换，校验失败保留旧版。内置角色和特殊键不可覆盖。
static func register_character_profile(char_id: String, accent: Dictionary, skills: Dictionary) -> void:
	var id := char_id.strip_edges().to_lower()
	if id.is_empty() or ACCENTS.has(id) or id in ["domain_burst", "default_ranged"]:
		push_warning("角色 ID 为空或已保留：" + id)
		return
	var palette: Dictionary = {}
	for field in ACCENTS["default"]:
		if not accent.get(field) is Color:
			push_warning("角色缺少有效配色：%s.%s" % [id, field])
			return
		palette[field] = accent[field]
	var profiles: Dictionary = {}
	for slot in skills:
		if slot not in ["Q", "E", "R"] or not skills[slot] is Dictionary:
			push_warning("技能应按 Q/E/R 提供字典：" + id)
			return
		var profile: Dictionary = SKILL_PROFILES["default_ranged"].duplicate()
		profile["cast_color"] = palette["primary"]
		profile["core_color"] = palette["core"]
		var overrides: Dictionary = skills[slot]
		for field in overrides:
			var value: Variant = overrides[field]
			if not profile.has(field) or typeof(value) != typeof(profile[field]):
				push_warning("技能字段或类型无效：%s.%s.%s" % [id, slot, field])
				return
			if (value is float and (not is_finite(value) or value < 0.0)) or (value is int and value < 0):
				push_warning("技能数值无效：%s.%s.%s" % [id, slot, field])
				return
			if (field == "local_hitstop" and (value < 0.0 or value > MAX_LOCAL_HITSTOP)) or (
					field == "local_time_scale" and (value < MIN_LOCAL_TIME_SCALE or value > 1.0)):
				push_warning("局部顿帧参数越界：%s.%s.%s" % [id, slot, field])
				return
			profile[field] = value
		profiles[slot] = profile
	_characters[id] = {"accent": palette, "skills": profiles}


static func unregister_character_profile(char_id: String) -> void:
	_characters.erase(char_id.strip_edges().to_lower())


static func register_character(char_id: String, accent: Dictionary, skills: Dictionary) -> void:
	register_character_profile(char_id, accent, skills)


static func unregister_character(char_id: String) -> void:
	unregister_character_profile(char_id)


static func get_melee_profile(step: int) -> Dictionary:
	return MELEE_PROFILES[clampi(step, 1, 4)].duplicate()


static func get_skill_profile(char_id: String, slot: String) -> Dictionary:
	var id := char_id.strip_edges().to_lower()
	var action := slot.strip_edges().to_upper()
	if action == "6" or action == "KP_6":
		action = "E"
	var key := id + "_" + action
	if action == "DOMAIN_BURST" or id == "domain_burst":
		key = "domain_burst"
	elif _characters.has(id) and _characters[id]["skills"].has(action):
		return _characters[id]["skills"][action].duplicate()
	var profile: Dictionary = SKILL_PROFILES.get(key, SKILL_PROFILES["default_ranged"]).duplicate()
	if key == "domain_burst" or not SKILL_PROFILES.has(key):
		var palette := get_accent_pair(id)
		profile["cast_color"] = palette["primary"]
		profile["core_color"] = palette["core"]
	return profile


static func get_projectile_profile(kind: String) -> Dictionary:
	return PROJECTILE_PROFILES.get(kind.strip_edges().to_lower(), PROJECTILE_PROFILES["orb"]).duplicate()


## 可直接传入三种查询结果。旧字典沿用原时长，无效值或持续伤害不压低动画速度。
static func get_local_hitstop_profile(profile: Dictionary) -> Dictionary:
	var seconds: Variant = profile.get("local_hitstop", profile.get("hitstop", profile.get("hit_hitstop", 0.0)))
	var scale: Variant = profile.get("local_time_scale", 0.20)
	if typeof(seconds) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(seconds)) \
			or typeof(scale) not in [TYPE_FLOAT, TYPE_INT] or not is_finite(float(scale)) \
			or float(seconds) <= 0.0:
		return {"local_hitstop": 0.0, "local_time_scale": 1.0, "black_flash_crit": false}
	var crit: Variant = profile.get("black_flash_crit", false)
	return {
		"local_hitstop": minf(float(seconds), MAX_LOCAL_HITSTOP),
		"local_time_scale": clampf(float(scale), MIN_LOCAL_TIME_SCALE, 1.0),
		"black_flash_crit": crit is bool and crit,
	}


static func get_accent_pair(char_id: String) -> Dictionary:
	var id := char_id.strip_edges().to_lower()
	if _characters.has(id):
		return _characters[id]["accent"].duplicate()
	return ACCENTS.get(id, ACCENTS["default"]).duplicate()


static func safe_hit_dir(from_pos: Vector3, to_pos: Vector3, fallback: Vector3 = Vector3.FORWARD) -> Vector3:
	var direction := to_pos - from_pos
	if not direction.is_finite() or direction.is_zero_approx():
		direction = fallback
	if not direction.is_finite() or direction.is_zero_approx():
		return Vector3.FORWARD
	# 先缩放再归一化，避免极大坐标的平方溢出。
	return (direction / direction.abs()[direction.abs().max_axis_index()]).normalized()
