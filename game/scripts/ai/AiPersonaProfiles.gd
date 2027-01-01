extends RefCounted
## 四角色专属 AI 战斗人格权重单一真源（热路径零字典构造，未知角色安全回退 DEFAULT_PROFILE）。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")

const PUNISH_E_Q: Array[String] = [CombatIds.SLOT_E, CombatIds.SLOT_Q]
const PUNISH_Q_E: Array[String] = [CombatIds.SLOT_Q, CombatIds.SLOT_E]

const DEFAULT_PROFILE: Dictionary = {
	"archetype": "balanced",
	"strafe_interval_mul": 1.0,
	"close_limit_mul": 1.0,
	"close_retreat_dist": 2.1,
	"dodge_forward_bias": 0.0,
	"cancel_dodge_mul": 1.0,
	"jump_cancel_mul": 1.0,
	"counter_window_mul": 1.0,
	"counter_melee_prob": 0.75,
	"execute_hp_ratio": 0.28,
	"execute_rush_melee": true,
	"punish_ranged_e_first": true,
	"punish_close_e_first": false,
	"low_hp_kite_ratio": 0.0,
	"domain_open_range": 18.0,
	"domain_max_wait": 1.0,
	"domain_wait_lock": false,
	"domain_counter_mul": 1.0,
	"domain_counter_hp_floor": 0.78,
	"ffa_pressure_radius": 9.0,
	"pickup_hp_thr": 0.58,
	"pickup_mp_thr": 0.38,
	"pickup_ult_thr": 0.95,
}

const PROFILES: Dictionary = {
	# 深海控场风筝手：中远拉扯、主动绕场、优先 R 漩涡接 Q、近身果断反推、非致命开放领域偏撤出拉扯
	CombatIds.CHAR_WHALE: {
		"archetype": "deep_sea_kiter",
		"strafe_interval_mul": 0.90,
		"close_limit_mul": 0.62,
		"close_retreat_dist": 2.85,
		"dodge_forward_bias": -0.35,
		"cancel_dodge_mul": 0.96,
		"jump_cancel_mul": 1.08,
		"counter_window_mul": 0.95,
		"counter_melee_prob": 0.25,
		"execute_hp_ratio": 0.24,
		"execute_rush_melee": false,
		"punish_ranged_e_first": true,
		"punish_close_e_first": false,
		"low_hp_kite_ratio": 0.34,
		"domain_open_range": 16.5,
		"domain_max_wait": 1.10,
		"domain_wait_lock": false,
		"domain_counter_mul": 0.72,
		"domain_counter_hp_floor": 0.72,
		"ffa_pressure_radius": 10.2,
		"pickup_hp_thr": 0.56,
		"pickup_mp_thr": 0.52,
		"pickup_ult_thr": 0.94,
	},
	# 优雅律令反制者：冷静中距游走、极高闪避反手与 E 封禁破招意愿、不瞎抢领域对顶（等失误/残血审判）
	CombatIds.CHAR_CLAUDE: {
		"archetype": "law_counter_master",
		"strafe_interval_mul": 1.28,
		"close_limit_mul": 1.05,
		"close_retreat_dist": 2.10,
		"dodge_forward_bias": 0.04,
		"cancel_dodge_mul": 1.12,
		"jump_cancel_mul": 0.72,
		"counter_window_mul": 1.25,
		"counter_melee_prob": 0.42,
		"execute_hp_ratio": 0.28,
		"execute_rush_melee": true,
		"punish_ranged_e_first": true,
		"punish_close_e_first": true,
		"low_hp_kite_ratio": 0.0,
		"domain_open_range": 14.0,
		"domain_max_wait": 1.50,
		"domain_wait_lock": true,
		"domain_counter_mul": 0.58,
		"domain_counter_hp_floor": 0.65,
		"ffa_pressure_radius": 9.0,
		"pickup_hp_thr": 0.58,
		"pickup_mp_thr": 0.42,
		"pickup_ult_thr": 0.95,
	},
	# 圣白龙翼压迫者：高侵略贴脸追击、积极 E 突进强开、抢球积极、领域充能好敢开敢对顶
	CombatIds.CHAR_CHATGPT: {
		"archetype": "dragon_wing_rusher",
		"strafe_interval_mul": 0.95,
		"close_limit_mul": 1.75,
		"close_retreat_dist": 1.65,
		"dodge_forward_bias": 0.38,
		"cancel_dodge_mul": 0.92,
		"jump_cancel_mul": 0.85,
		"counter_window_mul": 1.10,
		"counter_melee_prob": 0.94,
		"execute_hp_ratio": 0.34,
		"execute_rush_melee": true,
		"punish_ranged_e_first": false,
		"punish_close_e_first": false,
		"low_hp_kite_ratio": 0.0,
		"domain_open_range": 12.0,
		"domain_max_wait": 0.40,
		"domain_wait_lock": false,
		"domain_counter_mul": 1.15,
		"domain_counter_hp_floor": 0.85,
		"ffa_pressure_radius": 7.8,
		"pickup_hp_thr": 0.52,
		"pickup_mp_thr": 0.36,
		"pickup_ult_thr": 0.98,
	},
	# 高速双星穿插刺客：高频侧向迂回与空中跃击、极爱抢高台打星雨、低血时更灵动拉开拉扯反打
	CombatIds.CHAR_GEMINI: {
		"archetype": "twin_star_assassin",
		"strafe_interval_mul": 0.68,
		"close_limit_mul": 0.92,
		"close_retreat_dist": 2.15,
		"dodge_forward_bias": 0.14,
		"cancel_dodge_mul": 1.06,
		"jump_cancel_mul": 1.32,
		"counter_window_mul": 1.05,
		"counter_melee_prob": 0.56,
		"execute_hp_ratio": 0.28,
		"execute_rush_melee": true,
		"punish_ranged_e_first": true,
		"punish_close_e_first": false,
		"low_hp_kite_ratio": 0.44,
		"domain_open_range": 18.0,
		"domain_max_wait": 0.85,
		"domain_wait_lock": false,
		"domain_counter_mul": 0.82,
		"domain_counter_hp_floor": 0.74,
		"ffa_pressure_radius": 9.8,
		"pickup_hp_thr": 0.68,
		"pickup_mp_thr": 0.42,
		"pickup_ult_thr": 0.97,
	},
}


static func get_profile(style: String) -> Dictionary:
	return PROFILES.get(style, DEFAULT_PROFILE)


static func f(style: String, key: String, fallback: float) -> float:
	var p: Dictionary = PROFILES.get(style, DEFAULT_PROFILE)
	return float(p.get(key, fallback))


static func b(style: String, key: String, fallback: bool) -> bool:
	var p: Dictionary = PROFILES.get(style, DEFAULT_PROFILE)
	return bool(p.get(key, fallback))


static func punish_order(style: String, ranged: bool) -> Array[String]:
	var key: String = "punish_ranged_e_first" if ranged else "punish_close_e_first"
	return PUNISH_E_Q if b(style, key, ranged) else PUNISH_Q_E


static func is_low_hp_kite(ai: FighterAI) -> bool:
	var ratio: float = f(ai.style, "low_hp_kite_ratio", 0.0)
	if ratio <= 0.0 or not is_instance_valid(ai.fighter) or ai.fighter.max_hp <= 0.0:
		return false
	return ai.fighter.hp < ai.fighter.max_hp * ratio
