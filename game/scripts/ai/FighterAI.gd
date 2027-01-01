extends Node
class_name FighterAI
## 多风格 AI 格斗决策器（Godot 4.4 · 全员领域大阵版）
## 七档难度：0 新手 / 1 标准 / 2 困难 / 3 炼狱 / 4 宗师（公平操作）/ 5 魔王（光环）/ 6 镜影（习惯反制）
## 主节点持有单局状态并按物理帧调度；modules/ 只提供同步静态函数，不缓存角色或场景。
## 公开接口：setup(fighter, difficulty)、reset_state()、reset_timers()

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")
const AiThreatEval = preload("res://scripts/ai/modules/AiThreatEval.gd")
const AiParkour = preload("res://scripts/ai/modules/AiParkour.gd")
const AiTactics = preload("res://scripts/ai/modules/AiTactics.gd")
const AiNavigation = preload("res://scripts/ai/modules/AiNavigation.gd")
const AiPickups = preload("res://scripts/ai/modules/AiPickups.gd")
const AiDecisionCore = preload("res://scripts/ai/modules/AiDecisionCore.gd")
const AiCombatEval = preload("res://scripts/ai/modules/AiCombatEval.gd")
const AiSetupHelper = preload("res://scripts/ai/modules/AiSetupHelper.gd")

# 控制器状态、移动意图与动画名各自保持原来的字符串接口。
const STATE_IDLE: String = "idle"
const STATE_RUN: String = "run"
const STATE_JUMP: String = "jump"
const STATE_HIT: String = "hit"
const STATE_CLIMB: String = "climb"
const STATE_MANTLE: String = "mantle"
const STATE_ATTACK: String = "attack"
const STATE_DODGE: String = "dodge"
const STATE_CAST: String = "cast"
const MOVE_APPROACH: String = "approach"
const MOVE_RETREAT: String = "retreat"
const MOVE_SLIDE: String = "slide"
const ANIM_IDLE: String = "Idle"
const ANIM_RUN: String = "Run"
const ANIM_DODGE: String = "Dodge"
const TRACKER_NAME: String = "PlayerHabitTracker"
const BOSS_META: String = "boss_buffed"
const OPENING_MELEE: String = "melee"

# ═════════════ 难度参数表（0 新手 / 1 标准 / 2 困难 / 3 炼狱 / 4 宗师 / 5 魔王 / 6 镜影）═════════════
const THINK_INTERVAL: Array[float] = [0.46, 0.26, 0.11, 0.045, 0.02, 0.02, 0.02]
const SPEED_MUL: Array[float] = [0.76, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
const TURN_SPEED: Array[float] = [9.0, 12.0, 16.0, 20.0, 24.0, 24.0, 24.0]
const REACTION: Array[float] = [0.40, 0.20, 0.14, 0.115, 0.09, 0.09, 0.09]
const NOTICE_SMALL: Array[float] = [0.10, 0.55, 0.72, 0.83, 0.90, 0.90, 0.90]
const NOTICE_BIG: Array[float] = [0.22, 0.80, 0.85, 0.90, 0.95, 0.95, 0.95]
const DODGE_TTI: Array[float] = [0.30, 0.34, 0.22, 0.22, 0.22, 0.22, 0.22]
const CANCEL_DODGE: Array[float] = [0.0, 0.16, 0.48, 0.65, 0.78, 0.78, 0.78]
const DODGE_LEAD: Array[float] = [0.20, 0.16, 0.12, 0.10, 0.085, 0.085, 0.085]
const DODGE_LOCK: Array[float] = [0.45, 0.45, 0.52, 0.46, 0.40, 0.40, 0.40]
const JUMP_CANCEL: Array[float] = [0.0, 0.0, 0.22, 0.40, 0.58, 0.58, 0.58]
const COMBO_MIN: Array[int] = [1, 2, 3, 3, 3, 3, 3]
const COMBO_MAX: Array[int] = [2, 3, 4, 4, 4, 4, 4]
const COMBO_GAP_MIN: Array[float] = [0.20, 0.09, 0.035, 0.035, 0.035, 0.035, 0.035]
const COMBO_GAP_MAX: Array[float] = [0.34, 0.17, 0.08, 0.08, 0.08, 0.08, 0.08]
const SKILL_RATE: Array[float] = [0.42, 0.78, 1.0, 1.0, 1.0, 1.0, 1.0]
const PAUSE_MIN: Array[float] = [0.45, 0.14, 0.05, 0.0, 0.0, 0.0, 0.0]
const PAUSE_MAX: Array[float] = [0.95, 0.34, 0.16, 0.02, 0.02, 0.02, 0.02]
const SLIDE_AFTER_COMBO: Array[float] = [0.22, 0.40, 0.46, 0.14, 0.14, 0.14, 0.14]
const SLIDE_AFTER_HIT: Array[float] = [0.25, 0.50, 0.60, 0.20, 0.20, 0.20, 0.20]
const CLOSE_LIMIT: Array[float] = [3.2, 2.4, 1.9, 4.5, 4.5, 4.5, 4.5]
const AIM_LEAD: Array[float] = [0.0, 0.35, 0.85, 1.0, 1.0, 1.0, 1.0]
const AIM_ERROR_DEG: Array[float] = [3.5, 1.6, 0.5, 0.0, 0.0, 0.0, 0.0]
const ULT_PATIENCE: Array[float] = [0.0, 1.6, 3.2, 0.8, 0.5, 0.5, 0.5]
const DOMAIN_COUNTER: Array[float] = [0.25, 0.72, 0.95, 1.0, 1.0, 1.0, 1.0]

const DIFF_MAX: int = GameState.AI_DIFFICULTY_MAX
const DIFF_MASTER: int = 4
const DIFF_BOSS: int = 5
const DIFF_MIRROR: int = 6
const Habits = preload("res://scripts/ai/PlayerHabitTracker.gd")
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
const BOSS_CD_TIME_MUL: float = 0.85
const BOSS_MP_REGEN_BONUS: float = 0.20

const STYLE_WHALE: String = CombatIds.CHAR_WHALE
const STYLE_CLAUDE: String = CombatIds.CHAR_CLAUDE
const STYLE_CHATGPT: String = CombatIds.CHAR_CHATGPT
const STYLE_GEMINI: String = CombatIds.CHAR_GEMINI

var _tactics: Dictionary = {}
var _spacing: Vector2 = Vector2(4.0, 8.0)
var _combo_cap: int = 3
var _q_speed: float = 30.0
var _e_speed: float = 24.0
var _e_range: Vector2 = Vector2(4.0, 20.0)
var _mobility_e: bool = false

# ═══════════════════════ 判定常量 ═══════════════════════
const REACH_LIGHT: float = 2.85
const REACH_HEAVY: float = 3.45
const ENGAGE_MARGIN: float = 0.35
const MELEE_HIT_PROGRESS: float = 0.34
const FACE_HUG: float = 1.45
const SCAN_INTERVAL: float = 0.03
const THREAT_SIGHT: float = 1.25
const BIG_TYPES: Array[String] = ["giant_whale", "fengjin", "gemini_super_star"]

# ═══════════════════════ 运行时状态 ═══════════════════════
var fighter: FighterController = null
var difficulty: int = 1:
	set(value):
		difficulty = clampi(value, 0, DIFF_MAX)
		_sync_boss_stats()
		if difficulty != DIFF_MIRROR:
			_clear_opening_counter()

var _dodge_bias: Vector2 = Vector2.ZERO
var _finisher: int = 0
var _domain_hp: float = -1.0
var _spacing_offset: float = 0.0
var _opening_profile: Dictionary = {}
var _opening_habit: String = ""
var _opening_counter_timer: float = 0.0
var style: String = ""

var _dummy_mode: int = -1
var _round_running: bool = false
var think_timer: float = 0.3
var strafe_dir: float = 1.0
var strafe_timer: float = 1.0
var pause_timer: float = 0.0
var slide_timer: float = 0.0
var slide_dir: Vector3 = Vector3.BACK
var move_mode: String = MOVE_APPROACH

var combo_left: int = 0
var combo_gap: float = 0.0
var combo_timeout: float = 0.0
var _after_combo_timer: float = 0.0
var _close_time: float = 0.0
var _combo_seen: int = 0
var _combo_landed: bool = false

var scan_timer: float = 0.0
var _threat_id: int = 0
var _threat_tti: float = 99.0
var _threat_lat: Vector3 = Vector3.ZERO
var _threat_big: bool = false
var _threat_seen: Dictionary = {}
var _dodge_lock: float = 0.0
var _dodge_jump_after: float = -1.0
var _opp_step_seen: int = -1
var _opp_dodge_go: bool = false
var _opp_react_at: float = 0.0
var _peeling: bool = false
var _breakaway: Vector3 = Vector3.ZERO

var _ult_wait: float = 0.0
var _counter_window: float = 0.0
var _was_stunned: bool = false
var _clock: float = 0.0
var _pickup_target: StageProps.EnergyPickup
var _pickup_scan_at: float = 0.0
var _standard_scan_at: float = 0.0
var _domain_dodge_at: float = 0.0
var _escape_pad: Node3D
var _pad_ready_at: float = 0.0
var _pad_until: float = 0.0
var _evac_dodge_at: float = 0.0
var _giant_dash_at: float = 0.0
var _giant_q_at: float = 0.0
var _pursuit_until: float = 0.0
var _jump_at: float = 0.0
var _stuck_pos: Vector3 = Vector3.ZERO
var _stuck_timer: float = 0.0
var _want_moving: bool = false

var _obstacle_strafe_timer: float = 0.0
var _obstacle_strafe_side: float = 1.0
var _sight_cache_frame: int = -1
var _sight_cache: Dictionary = {}
var _sight_from: Vector3 = Vector3.ZERO
var _sight_to: Vector3 = Vector3.ZERO
var _sight_target_id: int = 0
var _sight_excludes: Array[RID] = []

var _domain_kite_timer: float = 0.0
var _domain_roll_done: bool = false
var _domain_roll_pass: bool = false

var _op: FighterController = null
var _target_scan_at: float = 0.0
var _no_enemy_retry: float = 0.0
var _tick_radius: float = 0.0
var _tick_no_domain: bool = false
var _dist: float = 99.0
var _dist_flat: float = 99.0
var _dir: Vector3 = Vector3.FORWARD
var _side: Vector3 = Vector3.RIGHT

# ═══════════════════════ 公开接口与主循环 ═══════════════════════
func setup(f: FighterController, diff: int) -> void:
	AiSetupHelper.setup_fighter(self, f, diff)

func reset_state() -> void:
	_dummy_mode = -1
	reset_timers()

func reset_timers() -> void:
	AiDecisionCore.reset_timers(self)

func _physics_process(delta: float) -> void:
	AiSetupHelper.physics_tick(self, delta)

func _clear_target_intent() -> void:
	AiDecisionCore.clear_target_intent(self)
func _live_other(f: FighterController) -> bool:
	return AiSetupHelper.live_other(self, f)
func _valid_enemy(f: FighterController) -> bool:
	return AiSetupHelper.valid_enemy(self, f)
func _pick_best_enemy() -> FighterController:
	return AiThreatEval.pick_best_enemy(self)
func _tick_dummy(delta: float, auto_dodge: bool) -> void:
	AiDecisionCore.tick_dummy(self, delta, auto_dodge)
func _tick_timers(delta: float) -> void:
	AiDecisionCore.tick_timers(self, delta)
func _update_geometry() -> void:
	AiDecisionCore.update_geometry(self)

# ═══════════════════════ 掩体视线与场地几何 ═══════════════════════
func _query_shot_sight(melee: bool = false) -> Dictionary:
	return AiCombatEval.query_shot_sight(self, melee)
func _slot_needs_sight(slot: String) -> bool:
	return AiSetupHelper.slot_needs_sight(self, slot)
func _has_attack_lane(melee: bool) -> bool:
	return AiCombatEval.has_attack_lane(self, melee)
func _begin_obstacle_strafe(sight: Dictionary) -> void:
	AiCombatEval.begin_obstacle_strafe(self, sight)
func _arena_radius() -> float:
	return AiCombatEval.arena_radius(self)
func _cornered() -> bool:
	return AiSetupHelper.cornered(self)
func _center_dir() -> Vector3:
	return AiSetupHelper.center_dir(self)
func _steer_inside_circle(dir: Vector3, center: Vector3, radius: float) -> Vector3:
	return AiNavigation.steer_inside_circle(self, dir, center, radius)
func _steer_off_wall(dir: Vector3) -> Vector3:
	return AiNavigation.steer_off_wall(self, dir)
func _spawn_dust() -> void:
	AiSetupHelper.spawn_dust(self)
func _play(aname: String, blend: float, speed_s: float) -> void:
	fighter._play_anim(aname, blend, speed_s)

# ═══════════════════════ 领域查询与避障 ═══════════════════════
func _enemy_domain_is_open() -> bool:
	return AiDomain.enemy_domain_is_open(fighter)
func _enemy_domain_radius() -> float:
	return AiDomain.enemy_domain_radius(fighter)
func _domain_center_world() -> Vector3:
	return AiDomain.domain_center_world(fighter)
func _open_domain_evac_dir() -> Vector3:
	return AiDomain.open_domain_evac_dir(self)
func _try_domain_exit(delta: float) -> bool:
	return AiDecisionCore.try_domain_exit(self, delta)
func _guard_open_edge(want: Vector3) -> Vector3:
	return AiDomain.guard_open_edge(self, want)
func _ray_exit_circle_t(rel: Vector2, u: Vector2, target_r: float) -> float:
	return AiDomain.ray_exit_circle_t(rel, u, target_r)
func _enemy_closed_barrier_active() -> bool:
	return not _tick_no_domain and AiDomain.enemy_closed_barrier_active(fighter)
func _domain_affects_me(arena: Node) -> bool:
	return AiDomain.domain_affects_me(fighter, arena)
func _avoid_closed_wall(dir: Vector3) -> Vector3:
	return dir if _tick_no_domain else AiDomain.avoid_closed_wall(self, dir)
func _opponent_domain_active() -> bool:
	return not _tick_no_domain and AiDomain.opponent_domain_active(fighter)
func _enemy_domain_id() -> String:
	return "" if _tick_no_domain else AiDomain.enemy_domain_id(fighter)
func _clash_active() -> bool:
	return not _tick_no_domain and AiDomain.clash_active(fighter)

# ═══════════════════════ 技能、瞄准、闪避与连段 ═══════════════════════
func _skill_ready(slot: String) -> bool:
	return AiCombatEval.skill_ready(self, slot)
func _can_cast(slot: String) -> bool:
	return AiCombatEval.can_cast(self, slot)
func _cast(slot: String, aim: Vector3 = Vector3.ZERO, prop: StaticBody3D = null) -> bool:
	return AiCombatEval.cast(self, slot, aim, prop)
func _dash_path_clear(direction: Vector3) -> bool:
	return AiCombatEval.dash_path_clear(self, direction)
func _aim_at_opponent(proj_speed: float) -> Vector3:
	return AiCombatEval.aim_at_opponent(self, proj_speed)
func _aim_flat() -> Vector3:
	return AiCombatEval.aim_flat(self)
func _opponent_locked() -> bool:
	return AiSetupHelper.opponent_locked(self)
func _opponent_recovering() -> bool:
	return AiSetupHelper.opponent_recovering(self)
func _scan_threats() -> void:
	AiThreatEval.scan_threats(self)
func _try_evade(busy: bool) -> bool:
	return AiSetupHelper.try_evade(self, busy)
func _try_jump_dodge() -> bool:
	return AiCombatEval.try_jump_dodge(self)
func _next_reach() -> float:
	return AiSetupHelper.next_reach(self)
func _start_combo(hits: int) -> void:
	AiCombatEval.start_combo(self, hits)
func _continue_combo(delta: float) -> bool:
	return AiCombatEval.continue_combo(self, delta)
func _post_combo_rhythm() -> void:
	AiCombatEval.post_combo_rhythm(self)
func _start_backslide() -> void:
	AiCombatEval.start_backslide(self)
func _on_recovered_from_hit() -> void:
	AiCombatEval.on_recovered_from_hit(self)

# ═══════════════════════ 跑酷、战术、移动与晶石委托 ═══════════════════════
func _parkour_busy() -> bool:
	return AiParkour.is_busy(fighter)
func _tick_parkour_traversal() -> void:
	AiParkour.tick_parkour_traversal(self)
func _request_jump() -> bool:
	return AiParkour.request_jump(self)
func _tick_stuck_and_jump(delta: float, busy: bool) -> void:
	AiParkour.tick_stuck_and_jump(self, delta, busy)
func _high_target() -> bool:
	return AiParkour.high_target(self)
func _pursue_height() -> void:
	AiParkour.pursue_height(self)
func _try_pad_escape(delta: float, recovered: bool) -> bool:
	return AiParkour.try_pad_escape(self, delta, recovered)
func _special_cancel() -> bool:
	return AiTactics.special_cancel(self)
func _try_punish_dodge_end() -> bool:
	return AiTactics.try_punish_dodge_end(self)
func _opponent_execute() -> bool:
	return AiSetupHelper.opponent_execute(self)
func _decide() -> void:
	AiTactics.decide(self)
func _giant_far_engage() -> bool:
	return AiSetupHelper.giant_far_engage(self)
func _spread_from_ally(want: Vector3) -> Vector3:
	return AiNavigation.spread_from_ally(self, want)
func _apply_movement(delta: float, busy: bool, evac_dir: Vector3 = Vector3.ZERO) -> void:
	AiNavigation.apply_movement(self, delta, busy, evac_dir)
func _find_needed_pickup() -> Node3D:
	return AiSetupHelper.find_needed_pickup(self)

# ═══════════════════════ 魔王光环 / 镜影习惯反制 ═══════════════════════
func _sync_boss_stats() -> void:
	_set_boss_stats(fighter, difficulty == DIFF_BOSS)
static func _set_boss_stats(actor: FighterController, enabled: bool) -> void:
	AiCombatEval.set_boss_stats(actor, enabled)
func _apply_boss_aura(dt: float) -> void:
	AiCombatEval.apply_boss_aura(self, dt)
func _mirroring_player() -> bool:
	return AiSetupHelper.mirroring_player(self)
func _clear_opening_counter() -> void:
	AiSetupHelper.clear_opening_counter(self)
func _load_mirror_habits(data: Dictionary) -> void:
	AiSetupHelper.load_mirror_habits(self, data)
func _opening_counter_spacing_delta() -> float:
	return AiSetupHelper.opening_counter_spacing_delta(self)
func _opening_counter_strafe_boost() -> float:
	return AiSetupHelper.opening_counter_strafe_boost(self)
func _expect_domain() -> bool:
	return AiSetupHelper.expect_domain(self)
func _load_local_profile() -> void:
	AiCombatEval.load_local_profile(self)
