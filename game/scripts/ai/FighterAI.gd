extends Node
class_name FighterAI
## 多风格 AI 格斗决策器（Godot 4.4 · 全员领域大阵版）
##
## 【四套角色专属打法 · 新技能槽位】
##   小鲸鲸 whale   ：Q 思维水弹风筝；E 巨鲸冲击（4m~22m 抓硬直/中距压制主力投射）；
##                    R 深海漩涡拉人；F【领域】按量计费
##   Claude claude  ：Q 书页裁刃；E 封禁制裁（中远距抓硬直/打断施法）；
##                    R 拒绝请求（近中距防反击退）；F【领域】合规审查
##   白龙娘 chatgpt ：游击压制；R 多模态环起手 → E 龙翼突进贴身 → 体术 4 连击 → 后撤滑步；F【领域】算力碾压
##   Gemini gemini  ：Q 紫星五连射；E 超新星群（4m~18m 爆发齐射）；R 四角星雨封走位；F【领域】多模态星穹
##
## 【领域对抗】开阵看自己槽位，反制看场上实际圆心、半径与捕获名单。对顶期间抢攻推线。
##
## 【拟人节奏】完整 2~4 段体术连招、连段后停顿 / 急停后撤滑步、绝不贴脸卡死
## 【七档难度】0 新手 / 1 标准 / 2 困难 / 3 炼狱 / 4 宗师（0~4 公平操作，无属性光环）/
##             5 魔王（宗师脑子 + 明标 Boss 数值光环）/ 6 镜影（宗师脑子 + 本地习惯反制）
## 主节点持有单局状态并按物理帧调度。modules/ 只提供同步静态函数，不缓存角色或场景。
## arena_ref 允许只提供部分接口的场景，调用可选方法前仍检查其存在。
##
## 接口保持不变：setup(fighter, difficulty)

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AiDomain = preload("res://scripts/ai/modules/AiDomain.gd")
const AiThreatEval = preload("res://scripts/ai/modules/AiThreatEval.gd")
const AiParkour = preload("res://scripts/ai/modules/AiParkour.gd")
const AiTactics = preload("res://scripts/ai/modules/AiTactics.gd")
const AiNavigation = preload("res://scripts/ai/modules/AiNavigation.gd")
const AiPickups = preload("res://scripts/ai/modules/AiPickups.gd")
const AiDecisionCore = preload("res://scripts/ai/modules/AiDecisionCore.gd")
const AiCombatEval = preload("res://scripts/ai/modules/AiCombatEval.gd")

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

func setup(f: FighterController, diff: int) -> void:
	fighter = f
	difficulty = diff
	var info: Dictionary = GameState.get_char(f.char_id if is_instance_valid(f) else "")
	style = info.get("id", "")
	_tactics = info.get("ai", {})
	_spacing = _tactics.get("spacing", Vector2(4.0, 8.0))
	_combo_cap = clampi(int(_tactics.get("combo_cap", 3)), 1, 4)
	_q_speed = float(_tactics.get("q_speed", 30.0))
	_e_speed = float(_tactics.get("e_speed", 24.0))
	_e_range = _tactics.get("e_range", Vector2(4.0, 20.0))
	_mobility_e = bool(info.get("skills", {}).get(CombatIds.SLOT_E, {}).get("mobility_only", false))
	if is_instance_valid(f):
		if GameState.mode == GameState.GameMode.VS_AI and is_instance_valid(f.arena_ref) and f.arena_ref.has_method("get_local_fighter"):
			var player: FighterController = f.arena_ref.get_local_fighter()
			if is_instance_valid(player) and player.is_local_player and not player.is_ai and not player.has_node(TRACKER_NAME):
				var tracker: Node = Habits.new()
				tracker.name = TRACKER_NAME
				player.add_child(tracker)
	reset_state()

func reset_state() -> void:
	_dummy_mode = -1
	reset_timers()

func _clear_target_intent() -> void:
	AiDecisionCore.clear_target_intent(self)

func reset_timers() -> void:
	AiDecisionCore.reset_timers(self)

# ═══════════════════════ 主循环 ═══════════════════════
func _live_other(f: FighterController) -> bool:
	return is_instance_valid(f) and f != fighter and not f.is_queued_for_deletion() \
		and f.is_inside_tree() and not f.is_dead and is_finite(f.hp) and f.hp > 0.0 \
		and is_finite(f.max_hp) and f.max_hp > 0.0 and f.global_position.is_finite() and f.velocity.is_finite()

func _valid_enemy(f: FighterController) -> bool:
	return _live_other(f) and not GameState.are_allies(fighter.team_id, f.team_id, GameState.match_format)

func _pick_best_enemy() -> FighterController:
	return AiThreatEval.pick_best_enemy(self)

func _physics_process(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	if not is_instance_valid(fighter) or not fighter.is_ai or fighter.is_dead or fighter.is_queued_for_deletion() \
			or not fighter.is_inside_tree() or not is_finite(fighter.hp) or fighter.hp <= 0.0 \
			or not fighter.global_transform.is_finite() or not is_finite(fighter.move_speed) \
			or not is_instance_valid(fighter.arena_ref) or fighter.arena_ref.is_queued_for_deletion() or not _match_running():
		if _round_running:
			reset_timers()
		return
	if not fighter.velocity.is_finite():
		fighter.velocity = Vector3.ZERO
	var arena: ArenaMain = fighter.arena_ref as ArenaMain
	if arena != null:
		_tick_radius = arena.get_arena_radius()
		_tick_no_domain = not arena.is_domain_active() and not arena.is_clash_active()
	_tick_decision(delta)
	_tick_radius = 0.0
	_tick_no_domain = false

func _tick_decision(delta: float) -> void:
	AiDecisionCore.tick_decision(self, delta)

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
	return (slot == CombatIds.SLOT_Q or (slot == CombatIds.SLOT_E and not _mobility_e)
			or (slot == CombatIds.SLOT_R and style in [CombatIds.CHAR_WHALE, CombatIds.CHAR_CLAUDE]))

func _has_attack_lane(melee: bool) -> bool:
	return AiCombatEval.has_attack_lane(self, melee)

func _begin_obstacle_strafe(sight: Dictionary) -> void:
	AiCombatEval.begin_obstacle_strafe(self, sight)

func _match_running() -> bool:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("is_match_running"):
		return bool(arena.is_match_running())
	return true

func _arena_radius() -> float:
	return AiCombatEval.arena_radius(self)

func _cornered() -> bool:
	var p: Vector3 = fighter.global_position
	var limit: float = _arena_radius() - 3.4
	return limit < 0.0 or p.x * p.x + p.z * p.z > limit * limit

func _center_dir() -> Vector3:
	var p: Vector3 = fighter.global_position
	var c: Vector3 = Vector3(-p.x, 0.0, -p.z)
	return c.normalized() if c.length_squared() > 0.01 else Vector3.ZERO

func _steer_inside_circle(dir: Vector3, center: Vector3, radius: float) -> Vector3:
	return AiNavigation.steer_inside_circle(self, dir, center, radius)

func _steer_off_wall(dir: Vector3) -> Vector3:
	return AiNavigation.steer_off_wall(self, dir)

func _spawn_dust() -> void:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("spawn_dust_ring"):
		arena.spawn_dust_ring(fighter.global_position)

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

func _holding_open_edge() -> bool:
	return AiDomain.holding_open_edge(self)

func _guard_open_edge(want: Vector3) -> Vector3:
	return AiDomain.guard_open_edge(self, want)

func _ray_exit_circle_t(rel: Vector2, u: Vector2, target_r: float) -> float:
	return AiDomain.ray_exit_circle_t(rel, u, target_r)

func _enemy_closed_barrier_active() -> bool:
	return not _tick_no_domain and AiDomain.enemy_closed_barrier_active(fighter)

func _dist_to_domain_center() -> float:
	return AiDomain.dist_to_domain_center(fighter)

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
	if _op.hitstun_timer > 0.06 or _op.overload_timer > 0.0 or _op.state_name == STATE_CAST:
		return true
	return _op.state_name == STATE_ATTACK and _op.attack_hit_done

func _opponent_recovering() -> bool:
	return _op.state_name == STATE_CAST or (_op.state_name == STATE_ATTACK and _op.attack_hit_done)

func _scan_threats() -> void:
	AiThreatEval.scan_threats(self)

func _try_evade(busy: bool) -> bool:
	if _threat_id == 0 and (not _opp_dodge_go or _clock < _opp_react_at):
		if _op.state_name == STATE_ATTACK and not _op.attack_hit_done and _opp_step_seen == _op.attack_step:
			return false
		if _op.state_name == STATE_CAST and _op.cast_slot == CombatIds.SLOT_R and not _op.cast_fired \
				and _opp_step_seen == AiThreatEval.AREA_WINDUP:
			return false
	return AiThreatEval.try_evade(self, busy)

func _try_jump_dodge() -> bool:
	return AiCombatEval.try_jump_dodge(self)

func _pick_dodge_dir(lat: Vector3) -> Vector3:
	return AiThreatEval.pick_dodge_dir(self, lat)

func _next_reach() -> float:
	var next_step: int = (fighter.attack_step % 4) + 1
	return REACH_HEAVY if next_step == 4 else REACH_LIGHT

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
	return difficulty >= DIFF_MASTER and _breakaway.is_zero_approx() and is_instance_valid(_op) \
			and _op.max_hp > 0.0 and _op.hp < _op.max_hp * 0.28

func _think_execute() -> void:
	AiTactics.think_execute(self)

func _decide() -> void:
	AiTactics.decide(self)

func _try_detonate_cooling_core() -> bool:
	return AiTactics.try_detonate_cooling_core(self)

func _try_ultimate() -> bool:
	return AiTactics.try_ultimate(self)

func _think_silenced() -> void:
	AiTactics.think_silenced(self)

func _think_whale() -> void:
	AiTactics.think_whale(self)

func _claude_r_in_reach() -> bool:
	return AiTactics.claude_r_in_reach(self)

func _think_claude() -> void:
	AiTactics.think_claude(self)

func _think_chatgpt() -> void:
	AiTactics.think_chatgpt(self)

func _think_gemini() -> void:
	AiTactics.think_gemini(self)

func _giant_far_engage() -> bool:
	return _dist_flat > 24.0 and GameState.is_giant_radius(_arena_radius())

func _think_giant_far() -> void:
	AiTactics.think_giant_far(self)

func _think_melee_and_space() -> void:
	AiTactics.think_melee_and_space(self)

func _spread_from_ally(want: Vector3) -> Vector3:
	return AiNavigation.spread_from_ally(self, want)

func _apply_movement(delta: float, busy: bool, evac_dir: Vector3 = Vector3.ZERO) -> void:
	AiNavigation.apply_movement(self, delta, busy, evac_dir)

func _needs_pickup(kind: String) -> bool:
	return AiPickups.needs_pickup(fighter, kind)

func _pickup_in_range(p: StageProps.EnergyPickup) -> bool:
	return AiPickups.pickup_in_range(fighter, p)

func _seek_pickup() -> Node3D:
	return AiPickups.seek_pickup(self)

func _pickup_giant_far_ok(p: Node3D) -> bool:
	return AiPickups.pickup_giant_far_ok(self, p)

func _seek_giant_far_pickup() -> Node3D:
	return AiPickups.seek_giant_far_pickup(self)

func _find_needed_pickup() -> Node3D:
	if difficulty <= 0:
		return null
	if difficulty == 1 and not _giant_far_engage():
		if _clock < _standard_scan_at:
			return null
		var pickup: Node3D = AiPickups.find_needed_pickup(self)
		if pickup == null:
			_standard_scan_at = _clock + 0.20
		return pickup
	return AiPickups.find_needed_pickup(self)

func _finish_slide() -> void:
	AiNavigation.finish_slide(self)

# ═══════════════════════ 魔王光环 / 镜影习惯反制 ═══════════════════════
func _sync_boss_stats() -> void:
	_set_boss_stats(fighter, difficulty == DIFF_BOSS)

static func _set_boss_stats(actor: FighterController, enabled: bool) -> void:
	AiCombatEval.set_boss_stats(actor, enabled)

func _apply_boss_aura(dt: float) -> void:
	AiCombatEval.apply_boss_aura(self, dt)

func _mirroring_player() -> bool:
	return difficulty == DIFF_MIRROR and GameState.mode == GameState.GameMode.VS_AI \
		and is_instance_valid(_op) and _op.is_local_player and not _op.is_ai

func _clear_opening_counter() -> void:
	_opening_habit = ""
	_opening_counter_timer = 0.0

func _load_mirror_habits(data: Dictionary) -> void:
	_clear_opening_counter()
	if not _mirroring_player():
		return
	_opening_habit = Habits.get_opening_slot(data)
	if _opening_habit != "":
		_opening_counter_timer = 3.8

func _opening_counter_spacing_delta() -> float:
	if _opening_counter_timer <= 0.0 or not _mirroring_player():
		return 0.0
	match _opening_habit:
		OPENING_MELEE: return 1.5
		CombatIds.SLOT_R: return -1.8
	return 0.0

func _opening_counter_strafe_boost() -> float:
	if _opening_counter_timer > 0.0 and _mirroring_player() and _opening_habit in [CombatIds.SLOT_Q, CombatIds.SLOT_E]:
		return 0.45
	return 0.0

func _expect_domain() -> bool:
	if _domain_hp < 0.0 or not _mirroring_player() or _op.max_hp <= 0.0 or _opponent_domain_active():
		return false
	var hp_pct: float = 100.0 * _op.hp / _op.max_hp
	return absf(hp_pct - _domain_hp) <= 8.0 and (_op.ult >= _op.max_ult * 0.9
			or (_op.state_name == STATE_CAST and _op.cast_slot == CombatIds.SLOT_F))

func _load_local_profile() -> void:
	AiCombatEval.load_local_profile(self)
