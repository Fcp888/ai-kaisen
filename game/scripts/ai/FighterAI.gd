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

# 控制器状态、移动意图与动画名各自保持原来的字符串接口。
const STATE_IDLE := "idle"
const STATE_RUN := "run"
const STATE_JUMP := "jump"
const STATE_HIT := "hit"
const STATE_CLIMB := "climb"
const STATE_MANTLE := "mantle"
const STATE_ATTACK := "attack"
const STATE_DODGE := "dodge"
const STATE_CAST := "cast"
const MOVE_APPROACH := "approach"
const MOVE_RETREAT := "retreat"
const MOVE_SLIDE := "slide"
const ANIM_IDLE := "Idle"
const ANIM_RUN := "Run"
const ANIM_DODGE := "Dodge"
const TRACKER_NAME := "PlayerHabitTracker"
const BOSS_META := "boss_buffed"
const OPENING_MELEE := "melee"

# ═════════════ 难度参数表（0 新手 / 1 标准 / 2 困难 / 3 炼狱 / 4 宗师 / 5 魔王 / 6 镜影）═════════════
## 思考间隔（秒）
const THINK_INTERVAL: Array[float] = [0.46, 0.26, 0.11, 0.045, 0.02, 0.02, 0.02]
## AI 走位输入倍率（0~4、6 不超过角色自身 move_speed，魔王加速只由 move_speed 光环提供）/ 转向速度
const SPEED_MUL: Array[float] = [0.76, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
const TURN_SPEED: Array[float] = [9.0, 12.0, 16.0, 20.0, 24.0, 24.0, 24.0]
## 对来袭弹体的反应延迟（秒）
const REACTION: Array[float] = [0.40, 0.20, 0.14, 0.115, 0.09, 0.09, 0.09]
## 注意到普通弹体 / 巨型弹体（巨鲸、封禁、超新星大星）的概率
const NOTICE_SMALL: Array[float] = [0.10, 0.55, 0.72, 0.83, 0.90, 0.90, 0.90]
const NOTICE_BIG: Array[float] = [0.22, 0.80, 0.85, 0.90, 0.95, 0.95, 0.95]
## 弹体还剩多久命中时才按闪避（越小越精准，越不容易被追踪弹绕回）
const DODGE_TTI: Array[float] = [0.30, 0.34, 0.22, 0.22, 0.22, 0.22, 0.22]
## 看到对手出拳时用闪避 CANCEL 躲开的概率 / 出手时机 / 闪避后 AI 再决策锁（秒）
const CANCEL_DODGE: Array[float] = [0.0, 0.16, 0.48, 0.65, 0.78, 0.78, 0.78]
const DODGE_LEAD: Array[float] = [0.20, 0.16, 0.12, 0.10, 0.085, 0.085, 0.085]
const DODGE_LOCK: Array[float] = [0.45, 0.45, 0.52, 0.46, 0.40, 0.40, 0.40]
const JUMP_CANCEL: Array[float] = [0.0, 0.0, 0.22, 0.40, 0.58, 0.58, 0.58]
## 体术连段段数范围 / 连段内出下一拳的停顿
const COMBO_MIN: Array[int] = [1, 2, 3, 3, 3, 3, 3]
const COMBO_MAX: Array[int] = [2, 3, 4, 4, 4, 4, 4]
const COMBO_GAP_MIN: Array[float] = [0.20, 0.09, 0.035, 0.035, 0.035, 0.035, 0.035]
const COMBO_GAP_MAX: Array[float] = [0.34, 0.17, 0.08, 0.08, 0.08, 0.08, 0.08]
## 技能使用意愿
const SKILL_RATE: Array[float] = [0.42, 0.78, 1.0, 1.0, 1.0, 1.0, 1.0]
## 出招后的停顿
const PAUSE_MIN: Array[float] = [0.45, 0.14, 0.05, 0.0, 0.0, 0.0, 0.0]
const PAUSE_MAX: Array[float] = [0.95, 0.34, 0.16, 0.02, 0.02, 0.02, 0.02]
## 连段结束后后撤滑步 / 受击后拉开距离的概率
const SLIDE_AFTER_COMBO: Array[float] = [0.22, 0.40, 0.46, 0.14, 0.14, 0.14, 0.14]
const SLIDE_AFTER_HIT: Array[float] = [0.25, 0.50, 0.60, 0.20, 0.20, 0.20, 0.20]
## 贴脸多久后强制拉开
const CLOSE_LIMIT: Array[float] = [3.2, 2.4, 1.9, 4.5, 4.5, 4.5, 4.5]
## 预判瞄准系数 / 瞄准误差（度）
const AIM_LEAD: Array[float] = [0.0, 0.35, 0.85, 1.0, 1.0, 1.0, 1.0]
const AIM_ERROR_DEG: Array[float] = [3.5, 1.6, 0.5, 0.0, 0.0, 0.0, 0.0]
## 大招等待「抓硬直」的耐心（秒）
const ULT_PATIENCE: Array[float] = [0.0, 1.6, 3.2, 0.8, 0.5, 0.5, 0.5]
## 对手开领域时开 F 对顶的概率
const DOMAIN_COUNTER: Array[float] = [0.25, 0.72, 0.95, 1.0, 1.0, 1.0, 1.0]

const DIFF_MAX: int = GameState.AI_DIFFICULTY_MAX
const DIFF_MASTER: int = 4
const DIFF_BOSS: int = 5
const DIFF_MIRROR: int = 6
const Habits = preload("res://scripts/ai/PlayerHabitTracker.gd")
## 防穿模视线判定（纯静态几何：大型建筑完全遮挡 / 1~2 身位擦边放行 / 小掩体永久阻挡），零场地名写死。
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
const BOSS_CD_TIME_MUL: float = 0.85
const BOSS_MP_REGEN_BONUS: float = 0.20

# 保留原有 STYLE_* 接口，角色 ID 由 CombatIds 统一定义。
const STYLE_WHALE: String = CombatIds.CHAR_WHALE
const STYLE_CLAUDE: String = CombatIds.CHAR_CLAUDE
const STYLE_CHATGPT: String = CombatIds.CHAR_CHATGPT
const STYLE_GEMINI: String = CombatIds.CHAR_GEMINI

# 角色的战术距离、连段上限和弹速取自 GameState.CHARACTERS。
var _tactics: Dictionary = {}
var _spacing := Vector2(4.0, 8.0)
var _combo_cap := 3
var _q_speed := 30.0
var _e_speed := 24.0
var _e_range := Vector2(4.0, 20.0)
var _mobility_e := false

# ═══════════════════════ 判定常量 ═══════════════════════
const REACH_LIGHT: float = 2.85      # 第 1~3 段体术判定距离（与 FighterController 一致）
const REACH_HEAVY: float = 3.45      # 第 4 段终结技判定距离
const ENGAGE_MARGIN: float = 0.35    # 出手前允许的余量（突进会再补一点距离）
const MELEE_HIT_PROGRESS: float = 0.34  # 与 FighterMelee.update_attack 的结算帧一致
const FACE_HUG: float = 1.45         # 小于这个距离就主动退开，避免贴脸卡死
const SCAN_INTERVAL: float = 0.03    # 弹体威胁扫描间隔
const THREAT_SIGHT: float = 1.25     # 只关心 1.25 秒内会命中的弹体
const BIG_TYPES: Array[String] = ["giant_whale", "fengjin", "gemini_super_star"]

# ═══════════════════════ 运行时状态 ═══════════════════════
var fighter: FighterController = null
var difficulty: int = 1:  # 0 新手 / 1 标准 / 2 困难 / 3 炼狱 / 4 宗师 / 5 魔王 / 6 镜影
	set(value):
		difficulty = clampi(value, 0, DIFF_MAX)
		_sync_boss_stats()
		if difficulty != DIFF_MIRROR:
			_clear_opening_counter()

# 镜影只用上一局结束时的统计，局内不读取按键。
var _dodge_bias := Vector2.ZERO
var _finisher := 0
var _domain_hp := -1.0
var _spacing_offset := 0.0
var _opening_profile: Dictionary = {}
var _opening_habit: String = ""
var _opening_counter_timer: float = 0.0
var style: String = ""

# —— 节奏 ——
var _dummy_mode := -1
var _round_running := false
var think_timer: float = 0.3
var strafe_dir: float = 1.0
var strafe_timer: float = 1.0
var pause_timer: float = 0.0          # 潇洒停顿：期间不做新决策（仍会闪避 / 续连段）
var slide_timer: float = 0.0          # 后撤滑步剩余时间
var slide_dir: Vector3 = Vector3.BACK
var move_mode: String = MOVE_APPROACH    # approach / strafe / retreat / hold / slide

# —— 体术连段 ——
var combo_left: int = 0               # 本轮连段还要打几段
var combo_gap: float = 0.0            # 下一拳前的拟人停顿
var combo_timeout: float = 0.0        # 起手超时（够不着就放弃）
var _after_combo_timer: float = 0.0
var _close_time: float = 0.0          # 贴脸累计时间（防死贴）
var _combo_seen: int = 0
var _combo_landed: bool = false

# —— 威胁感知 ——
var scan_timer: float = 0.0
var _threat_id: int = 0               # 当前最紧急弹体的实例 id
var _threat_tti: float = 99.0         # 预计还有多久命中
var _threat_lat: Vector3 = Vector3.ZERO
var _threat_big: bool = false
var _threat_seen: Dictionary = {}     # 弹体 id -> [是否注意到, 首次看到的时间]
var _dodge_lock: float = 0.0
var _dodge_jump_after: float = -1.0   # 本次防御性地闪经过多少秒后允许跳取消
var _opp_step_seen: int = -1
var _opp_dodge_go: bool = false
var _opp_react_at: float = 0.0
var _peeling: bool = false            # 最近一次选敌时正在为队友拆火
var _breakaway: Vector3 = Vector3.ZERO # 混战脱围方向，与选敌同步采样

# —— 角色专属 / 杂项 ——
var _ult_wait: float = 0.0            # 等硬直放大招已经等了多久
var _counter_window: float = 0.0      # 闪避成功后的反击窗口
var _was_stunned: bool = false
var _clock: float = 0.0
var _pickup_target: StageProps.EnergyPickup
var _pickup_scan_at := 0.0
var _standard_scan_at := 0.0
var _domain_dodge_at := 0.0
var _escape_pad: Node3D
var _pad_ready_at := 0.0
var _pad_until := 0.0
var _evac_dodge_at := 0.0           # 开放领域逃逸闪避冷却时间点（_clock 计时）
var _giant_dash_at := 0.0           # 超大场远距离冲刺拉近冷却时间点
var _giant_q_at := 0.0
var _pursuit_until := 0.0
var _jump_at := 0.0                 # 立体追击主动跳跃冷却时间点
var _stuck_pos := Vector3.ZERO      # 卡墙检测：上次采样位置
var _stuck_timer := 0.0             # 卡墙检测：采样计时
var _want_moving := false           # 本帧移动意图是否非零

# —— 掩体视线感知（纯几何物理射线，零场景名/建筑名） ——
var _obstacle_strafe_timer: float = 0.0   # 剩余侧移绕掩体时间（秒）
var _obstacle_strafe_side: float = 1.0    # 侧移方向符号（+1 = _side 正向）
var _sight_cache_frame: int = -1          # 视线缓存所属物理帧号
var _sight_cache: Dictionary = {}         # 同一物理帧内复用的 evaluate_shot 结果
var _sight_from := Vector3.ZERO
var _sight_to := Vector3.ZERO
var _sight_target_id := 0
var _sight_excludes: Array[RID] = []

# —— 领域对抗 ——
var _domain_kite_timer := 0.0
var _domain_roll_done: bool = false   # 本轮敌方领域是否已掷过「对顶」骰子
var _domain_roll_pass: bool = false   # 掷骰结果：是否对顶

# —— 每帧几何缓存 ——
var _op: FighterController = null
var _target_scan_at := 0.0
var _no_enemy_retry := 0.0
var _tick_radius := 0.0
var _tick_no_domain := false
var _dist: float = 99.0               # 三维距离（体术判定用）
var _dist_flat: float = 99.0          # 水平距离（走位用）
var _dir: Vector3 = Vector3.FORWARD   # 我 → 对手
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
				var tracker := Habits.new()
				tracker.name = TRACKER_NAME
				player.add_child(tracker)
	reset_state()

func reset_state() -> void:
	_dummy_mode = -1
	reset_timers()

# 换目标只作废与旧敌人相关的意图。保留本局时间、闪避锁、领域掷骰和在途弹体感知。
func _clear_target_intent() -> void:
	_clear_opening_counter()
	think_timer = 0.0
	pause_timer = 0.0
	slide_timer = 0.0
	move_mode = MOVE_APPROACH
	combo_left = 0
	combo_gap = 0.0
	combo_timeout = 0.0
	_after_combo_timer = 0.0
	_close_time = 0.0
	_combo_seen = fighter.combo_count if is_instance_valid(fighter) else 0
	_combo_landed = false
	_opp_step_seen = -1
	_opp_dodge_go = false
	_opp_react_at = 0.0
	_ult_wait = 0.0
	_counter_window = 0.0
	_escape_pad = null
	_pursuit_until = 0.0
	_pickup_target = null
	_pickup_scan_at = 0.0
	_standard_scan_at = 0.0
	_stuck_timer = 0.0
	_want_moving = false
	_obstacle_strafe_timer = 0.0
	_sight_cache_frame = -1
	_sight_target_id = 0
	_sight_excludes.clear()
	_sight_cache.clear()

func reset_timers() -> void:
	if is_instance_valid(fighter) and fighter.is_ai:
		fighter.wish_dir = Vector3.ZERO
	_round_running = false
	_clear_target_intent()
	_target_scan_at = 0.0
	_no_enemy_retry = 0.0
	think_timer = randf_range(0.0, THINK_INTERVAL[difficulty] * 2.0) if difficulty >= 3 else randf_range(0.15, 0.35)
	strafe_dir = 1.0 if randf() < 0.5 else -1.0
	strafe_timer = randf_range(0.9, 1.8)
	scan_timer = 0.0
	_threat_id = 0
	_threat_tti = 99.0
	_threat_lat = Vector3.ZERO
	_threat_big = false
	_threat_seen.clear()
	_dodge_lock = 0.0
	_dodge_jump_after = -1.0
	_peeling = false
	_breakaway = Vector3.ZERO
	_was_stunned = false
	_clock = 0.0
	_domain_dodge_at = 0.0
	_pad_ready_at = 0.0
	_pad_until = 0.0
	_evac_dodge_at = 0.0
	_giant_dash_at = 0.0
	_giant_q_at = 0.0
	_jump_at = 0.0
	_stuck_pos = Vector3.ZERO
	_obstacle_strafe_side = 1.0
	_domain_kite_timer = 0.0
	_domain_roll_done = false
	_domain_roll_pass = false
	_op = null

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
	# —— 0. 安全闸门：任何一环无效都直接停手，绝不空引用 ——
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
	# 只在本次同步决策内复用场地状态。换场、训练重置和同帧直接查询仍读实时值。
	var arena := fighter.arena_ref as ArenaMain
	if arena != null:
		_tick_radius = arena.get_arena_radius()
		_tick_no_domain = not arena.is_domain_active() and not arena.is_clash_active()
	_tick_decision(delta)
	_tick_radius = 0.0
	_tick_no_domain = false

func _tick_decision(delta: float) -> void:
	var op: FighterController = fighter.opponent
	var st := fighter.state_name
	var busy := st == STATE_DODGE or st == STATE_ATTACK or st == STATE_CAST
	var rescore := not busy and fighter.hitstun_timer <= 0.0 and GameState.match_format != GameState.MatchFormat.DUEL_1V1 \
			and (_clock >= _target_scan_at or (_was_stunned and difficulty >= 3))
	# 已锁定目标死亡、换队或离树立即重选。只有确认全场无敌人后才限频空扫描。
	if op == null and _no_enemy_retry > 0.0:
		_no_enemy_retry = maxf(0.0, _no_enemy_retry - delta)
	elif rescore or not is_instance_valid(op) or not _valid_enemy(op):
		op = _pick_best_enemy()
		fighter.opponent = op
		var interval := 0.32 if _round_running and _dist_flat > 14.0 and not _peeling and _breakaway.is_zero_approx() else 0.22
		_target_scan_at = _clock + maxf(interval, THINK_INTERVAL[difficulty])
		if op == null:
			if _round_running:
				reset_timers()
			_no_enemy_retry = maxf(0.1, THINK_INTERVAL[difficulty])
	if op == null:
		fighter.wish_dir = Vector3.ZERO
		if fighter.state_name in [STATE_IDLE, STATE_RUN, STATE_JUMP]:
			fighter.velocity.x = 0.0
			fighter.velocity.z = 0.0
		return
	_no_enemy_retry = 0.0
	if _round_running and _op != op:
		_clear_target_intent()
		if difficulty < 2:
			think_timer = REACTION[difficulty]

	var mode := -1
	if GameState.mode == GameState.GameMode.TRAINING and not fighter.is_local_player:
		mode = GameState.training_dummy_mode
		var tier: int = GameState.ai_difficulty if mode == 2 else 0
		if difficulty != tier:
			difficulty = tier
	if mode != _dummy_mode:
		_dummy_mode = mode
		reset_timers()
	_op = op
	if not _round_running and difficulty == DIFF_MIRROR:
		# BO3 复用同一个 AI 节点。新回合只读取一次上一回合结算的档案。
		_load_local_profile()
		_load_mirror_habits(_opening_profile)
	_round_running = true
	if _opening_counter_timer > 0.0:
		_opening_counter_timer = maxf(0.0, _opening_counter_timer - delta)
	if mode == 0 or mode == 1:
		_clock += delta
		_update_geometry()
		_tick_dummy(delta, mode == 1)
		return

	if difficulty == DIFF_BOSS:
		_apply_boss_aura(minf(delta, 0.04))
	_update_geometry()
	_tick_timers(delta)

	# —— 1. 硬直中什么都做不了；恢复后决定拉开还是反击 ——
	if fighter.hitstun_timer > 0.0:
		_was_stunned = true
		fighter.wish_dir = Vector3.ZERO
		return

	# 跑酷攀岩 / 抓边翻越期间：把控制权交给 ParkourController，不打断攀爬、不抢写速度。
	if _parkour_busy():
		_was_stunned = false
		_tick_parkour_traversal()
		return

	var recovered := _was_stunned
	if _was_stunned:
		_was_stunned = false
		_on_recovered_from_hit()

	if busy:
		fighter.wish_dir = Vector3.ZERO

	if difficulty >= 2 and (not _tick_no_domain or _domain_roll_done) and AiDomain.try_counter(self):
		return
	# 跳取消会提前回收无敌。先刷新逼近中的第二发，再决定是否交跳。
	if scan_timer <= 0.0:
		scan_timer = SCAN_INTERVAL
		_scan_threats()
	elif _threat_id != 0:
		_threat_tti = maxf(0.0, _threat_tti - delta)
	if _dodge_jump_after >= 0.0 and AiParkour.try_dodge_jump(self):
		return
	_tick_stuck_and_jump(delta, busy)

	# —— 2. 体术命中确认（困难及以上：第三拳命中后取消成技能）——
	_combo_landed = fighter.combo_count > _combo_seen
	_combo_seen = fighter.combo_count
	if st == STATE_ATTACK and difficulty >= 2 and _combo_landed and _special_cancel():
		combo_left = 0
		_after_combo_timer = 0.0
		return

	# —— 3. 威胁感知与闪避（最高优先级）——
	if _try_evade(busy):
		return
	if not busy and not _tick_no_domain and difficulty >= 2 and _try_domain_exit(delta):
		return

	if difficulty >= 2 and not busy and not _peeling and _try_pad_escape(delta, recovered):
		return

	# —— 3.5 宗师及以上：抓对手闪避无敌尾帧，提前甩 Q/E 抓落地 ——
	if _try_punish_dodge_end():
		return
	if difficulty >= 3 and st == STATE_JUMP and _try_jump_dodge():
		return

	# —— 4. 不受思考间隔限制的连携：闪避反击 / 连段续打 ——
	# 命中后仍按控制器的取消窗口和连段间隔出拳，不缩短前摇，不给低档抢帧。
	var chain := difficulty >= 3 and st == STATE_ATTACK and combo_left > 0 and fighter.attack_hit_done \
			and _op.hitstun_timer > 0.0 and fighter._can_cancel_into(STATE_ATTACK)
	if (not busy or chain) and _breakaway.is_zero_approx():
		if not busy and _counter_window > 0.0 and _dist_flat < 4.2:
			_counter_window = 0.0
			_start_combo(randi_range(2, 3))
		if _continue_combo(delta):
			return
	if _after_combo_timer > 0.0:
		_after_combo_timer -= delta
		if _after_combo_timer <= 0.0 and not busy:
			_post_combo_rhythm()

	# —— 5. 决策 ——
	if not busy and pause_timer <= 0.0 and think_timer <= 0.0:
		think_timer = THINK_INTERVAL[difficulty] * randf_range(0.85, 1.2)
		_decide()
		st = fighter.state_name
		busy = st == STATE_DODGE or st == STATE_ATTACK or st == STATE_CAST

	# —— 6. 贴脸过久强制拉开（残血斩杀阶段不后撤）——
	if not busy and combo_left <= 0 and pause_timer <= 0.0 and _dist_flat < 2.1 and not _opponent_execute():
		_close_time += delta
		if _close_time > CLOSE_LIMIT[difficulty]:
			_close_time = 0.0
			_start_backslide()
	else:
		_close_time = maxf(0.0, _close_time - delta * 1.5)

	# —— 7. 朝向与移动 ——
	# 超大场远距（arena_r > 40m 且 _dist_flat > 24m）：节流前冲闪避赶路，快速跨过空旷地带而非原地踏步。
	if (not busy and _giant_far_engage() and difficulty >= 1 and _clock >= _giant_dash_at and _dodge_lock <= 0.0
			and fighter.is_on_floor() and pause_timer <= 0.0 and _obstacle_strafe_timer <= 0.0
			and not _enemy_closed_barrier_active() and not AiDomain.holding_enemy_edge(self) and not _cornered()):
		if _find_needed_pickup() == null:
			var dash_dir := (_dir + _side * strafe_dir * 0.14).normalized()
			if _dash_path_clear(dash_dir) and fighter.try_dodge(dash_dir):
				_giant_dash_at = _clock + 2.4
				_dodge_lock = DODGE_LOCK[difficulty]
				return
	if not busy:
		if _dist_flat > 0.05:
			fighter.rotation.y = lerp_angle(fighter.rotation.y, atan2(-_dir.x, -_dir.z), minf(1.0, delta * TURN_SPEED[difficulty]))
		_apply_movement(delta, false)

# ═══════════════════════ 计时与几何 ═══════════════════════
func _tick_dummy(delta: float, auto_dodge: bool) -> void:
	fighter.wish_dir = Vector3.ZERO
	if fighter.hitstun_timer > 0.0 or fighter.state_name in [STATE_DODGE, STATE_ATTACK, STATE_CAST]:
		return
	fighter.velocity.x = 0.0
	fighter.velocity.z = 0.0
	if _dist_flat > 0.05:
		fighter.rotation.y = lerp_angle(fighter.rotation.y, atan2(-_dir.x, -_dir.z), minf(1.0, delta * TURN_SPEED[difficulty]))
	if auto_dodge:
		scan_timer -= delta
		if scan_timer <= 0.0:
			scan_timer = SCAN_INTERVAL
			_scan_threats()
		var reach := REACH_HEAVY if _op.attack_step == 4 else REACH_LIGHT
		var melee := _op.state_name == STATE_ATTACK and not _op.attack_hit_done and _dist <= reach + 0.8 \
				and not bool(_query_shot_sight(true).blocked)
		var incoming := _threat_id != 0 and _threat_tti <= 0.22 and is_instance_id_valid(_threat_id)
		if melee or incoming:
			var side := _side * strafe_dir
			if incoming and side.dot(_threat_lat) < 0.0:
				side = -side
			if _cornered() and side.dot(_center_dir()) < 0.0:
				side = -side
			if fighter.try_dodge(side):
				strafe_dir = -strafe_dir
				scan_timer = 0.0
				return
	if fighter.is_on_floor():
		_play(ANIM_IDLE, 0.14, 1.0)

func _tick_timers(delta: float) -> void:
	_clock += delta
	_domain_kite_timer = maxf(0.0, _domain_kite_timer - delta)
	think_timer -= delta
	strafe_timer -= delta
	scan_timer -= delta
	pause_timer = maxf(0.0, pause_timer - delta)
	slide_timer = maxf(0.0, slide_timer - delta)
	_dodge_lock = maxf(0.0, _dodge_lock - delta)
	_counter_window = maxf(0.0, _counter_window - delta)
	_obstacle_strafe_timer = maxf(0.0, _obstacle_strafe_timer - delta)
	if strafe_timer <= 0.0 and _obstacle_strafe_timer <= 0.0:
		strafe_timer = randf_range(0.9, 2.2)
		strafe_dir = -1.0 if randf() < 0.5 else 1.0
		if _cornered():
			strafe_dir = 1.0 if _side.dot(_center_dir()) > 0.0 else -1.0

func _update_geometry() -> void:
	var to_op := _op.global_position - fighter.global_position
	_dist_flat = sqrt(to_op.x * to_op.x + to_op.z * to_op.z)
	_dist = _dist_flat if to_op.y == 0.0 else to_op.length()
	if _dist_flat > 0.05:
		_dir = Vector3(to_op.x, 0.0, to_op.z) / _dist_flat
	else:
		var fwd: Vector3 = -fighter.global_transform.basis.z
		_dir = Vector3(fwd.x, 0.0, fwd.z).normalized()
		if _dir.length_squared() < 0.01:
			_dir = Vector3.FORWARD
	_side = Vector3(-_dir.z, 0.0, _dir.x)

# ═══════════════════════ 掩体视线感知 ═══════════════════════
## 与 FighterController 的真实判定共用 ObstacleSight。近战 / 瞬发 R 与弹道的高度不同，
## 尤其是俯射屋顶时不能互借结果。同一物理帧内换目标或瞬移也必须重新检测。
func _query_shot_sight(melee: bool = false) -> Dictionary:
	if not is_instance_valid(fighter) or not fighter.is_inside_tree() or not is_instance_valid(_op) or not _valid_enemy(_op):
		return {"blocked": true}
	var origin := fighter.global_position
	var target := _op.global_position
	if not origin.is_finite():
		return {"blocked": true}
	var frame := Engine.get_physics_frames()
	var target_id := _op.get_instance_id()
	if frame != _sight_cache_frame or target_id != _sight_target_id or origin != _sight_from or target != _sight_to:
		_sight_cache_frame = frame
		_sight_from = origin
		_sight_to = target
		_sight_cache.clear()
		if target_id != _sight_target_id:
			_sight_target_id = target_id
			_sight_excludes.assign([fighter.get_rid(), _op.get_rid()])
	elif _sight_cache.has(melee):
		return _sight_cache[melee]
	var world := fighter.get_world_3d()
	if world == null or world.direct_space_state == null:
		return {"blocked": true}
	var from := origin + Vector3.UP * (1.05 if melee else 1.25)
	var to := target + Vector3.UP * (1.05 if melee else 1.0)
	var result := ObstacleSight.evaluate_shot(world, from, to, _sight_excludes)
	_sight_cache[melee] = result
	return result

func _slot_needs_sight(slot: String) -> bool:
	return (slot == CombatIds.SLOT_Q or (slot == CombatIds.SLOT_E and not _mobility_e)
			or (slot == CombatIds.SLOT_R and style in [CombatIds.CHAR_WHALE, CombatIds.CHAR_CLAUDE]))

func _has_attack_lane(melee: bool) -> bool:
	var sight := _query_shot_sight(melee)
	if sight.get("blocked", false):
		_begin_obstacle_strafe(sight)
		return false
	_obstacle_strafe_timer = 0.0
	return true

## 中心射线的命中点与目标共线，不能反推左右。实测两侧短程移动空间并锁定一段时间，
## 不让同一决策里的多个技能或下一帧的随机游走重置绕行。
func _begin_obstacle_strafe(sight: Dictionary) -> void:
	if _obstacle_strafe_timer > 0.0 or not is_instance_valid(fighter) or not fighter.is_inside_tree():
		return
	var inward := _side.dot(_center_dir())
	var hint := int(sight.get("clear_side", 0))
	# ObstacleSight 以 UP × forward 为正，本类以 forward × UP 为正。
	var side := -signf(float(hint)) if hint != 0 else strafe_dir
	if _cornered() and absf(inward) > 0.15:
		side = signf(inward)
	var step := _side * side * GameState.CHAR_FOOTPRINT
	if fighter.test_move(fighter.global_transform, step) and not fighter.test_move(fighter.global_transform, -step):
		side = -side
	_obstacle_strafe_side = side
	strafe_dir = side
	_obstacle_strafe_timer = 0.55
	strafe_timer = maxf(strafe_timer, 0.80)

func _match_running() -> bool:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("is_match_running"):
		return bool(arena.is_match_running())
	return true

func _arena_radius() -> float:
	if _tick_radius > 0.0:
		return _tick_radius
	# 优先取场景的实际半径，再回退到建场参数与当前场地模式。
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("get_arena_radius"):
			var helper_r := float(arena.get_arena_radius())
			if is_finite(helper_r) and helper_r > 0.0:
				return helper_r
		var builder: Variant = arena.get("arena_builder")
		if builder != null and is_instance_valid(builder):
			var built_r := float(builder.get("arena_radius"))
			if is_finite(built_r) and built_r > 0.0:
				return built_r
	return maxf(1.0, GameState.get_active_arena_radius())

func _cornered() -> bool:
	var p: Vector3 = fighter.global_position
	var limit := _arena_radius() - 3.4
	return limit < 0.0 or p.x * p.x + p.z * p.z > limit * limit

func _center_dir() -> Vector3:
	# 朝当前所在场地中心（原点）的方向；超大场与标准场通用。
	var p: Vector3 = fighter.global_position
	var c: Vector3 = Vector3(-p.x, 0.0, -p.z)
	return c.normalized() if c.length_squared() > 0.01 else Vector3.ZERO

# 场地外墙与偏心结界共用转向计算。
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

# 领域查询和避障接口也供对战测试直接调用。
func _enemy_domain_is_open() -> bool:
	return AiDomain.enemy_domain_is_open(fighter)

func _enemy_domain_radius() -> float:
	return AiDomain.enemy_domain_radius(fighter)

func _domain_center_world() -> Vector3:
	return AiDomain.domain_center_world(fighter)

func _open_domain_evac_dir() -> Vector3:
	return AiDomain.open_domain_evac_dir(self)

func _try_domain_exit(delta: float) -> bool:
	if not _opponent_domain_active() or _clash_active():
		return false
	if not AiDomain.active_closed(fighter):
		return AiDomain.try_evacuate(self, delta)
	# 封闭结界只在展开瞬间捕获。后来被推入圈内的人可就近退回圈外，囚禁者仍在圈内反打。
	if difficulty < 3 or _enemy_closed_barrier_active() or _can_cast(CombatIds.SLOT_F):
		return false
	var outward := fighter.global_position - _domain_center_world()
	outward.y = 0.0
	var dist := outward.length()
	var gap := _enemy_domain_radius() - dist
	if gap < 0.0 or gap > 3.5 or dist < 0.01:
		return false
	outward /= dist
	var travel := outward * (gap + 0.35)
	var end := fighter.global_position + travel
	var limit := _arena_radius() - GameState.CHAR_FOOTPRINT * 0.5
	if end.x * end.x + end.z * end.z > limit * limit or fighter.test_move(fighter.global_transform, travel):
		return false
	combo_left = 0
	slide_timer = 0.0
	pause_timer = 0.0
	_counter_window = 0.0
	_after_combo_timer = 0.0
	_apply_movement(delta, false, outward)
	return true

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

# ═══════════════════════ 技能可用性与释放 ═══════════════════════
func _skill_ready(slot: String) -> bool:
	if not is_instance_valid(fighter) or fighter.silence_timer > 0.0 or fighter.hitstun_timer > 0.0:
		return false
	var cd := float(fighter.cooldowns.get(slot, 0.0))
	if not is_finite(cd) or cd > 0.0 or not is_finite(fighter.mp) or not is_finite(fighter.ult):
		return false
	var skills: Dictionary = fighter.char_info.get("skills", {})
	var sdata: Dictionary = skills.get(slot, {})
	if sdata.is_empty():
		return false
	if fighter.mp < float(sdata.get("cost", 0.0)):
		return false
	var ult_req: float = float(sdata.get("ult_req", 0.0))
	return ult_req <= 0.0 or fighter.ult >= ult_req

func _can_cast(slot: String) -> bool:
	if not _skill_ready(slot):
		return false
	if slot == CombatIds.SLOT_F:
		var arena: Node = fighter.arena_ref
		if not is_instance_valid(arena) or _clash_active():
			return false
		# 对顶取决于是否身陷敌方领域，与当前锁定目标（4P 中可能是第三人）的距离无关。
		if arena.has_method("is_domain_active") and arena.is_domain_active():
			return _domain_affects_me(arena)
		return _dist_flat <= AiDomain.cast_range(self)
	# 直接读取控制器记录。前摇被打断退款时 last_cast_slot 会一并回滚。
	if slot == fighter.last_cast_slot and _enemy_domain_id() == CombatIds.CHAR_CLAUDE:
		return false
	return true

## 控制器在 try_skill 内锁定瞄准。仅本次调用覆盖方向，包括失败路径。
func _cast(slot: String, aim: Vector3 = Vector3.ZERO, prop: StaticBody3D = null) -> bool:
	if not aim.is_finite() or not is_instance_valid(_op) or not _valid_enemy(_op) or not _can_cast(slot):
		return false
	if is_instance_valid(prop):
		# 主动引爆时，第一处命中必须是所选道具，不能借用对手所在方向的视线。
		var start := fighter.global_position + Vector3.UP * 1.25
		var ray := PhysicsRayQueryParameters3D.create(start, prop.global_position + Vector3.UP * 1.45, CombatIds.LAYER_WORLD)
		if fighter.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") != prop:
			return false
	elif _slot_needs_sight(slot):
		if not _has_attack_lane(slot == CombatIds.SLOT_R):
			return false
		# 对手露头但预判落点进墙时，改瞄当前可见位置。
		if slot != CombatIds.SLOT_R and not aim.is_zero_approx():
			var start := fighter.global_position + Vector3.UP * 1.25
			var target := _op.global_position + Vector3.UP
			var predicted := start + aim.normalized() * start.distance_to(target)
			if predicted.distance_squared_to(target) > ObstacleSight.BODY_WIDTH * ObstacleSight.BODY_WIDTH \
					and ObstacleSight.evaluate_shot(fighter.get_world_3d(), start, predicted).blocked:
				aim = (target - start).normalized()
	elif slot == CombatIds.SLOT_E and _mobility_e:
		if AiDomain.holding_enemy_edge(self) or not _dash_path_clear(aim):
			_begin_obstacle_strafe({})
			return false
	var previous := fighter.aim_dir_override
	fighter.aim_dir_override = aim
	var ok: bool = fighter.try_skill(slot)
	fighter.aim_dir_override = previous if previous.is_finite() else Vector3.ZERO
	if ok:
		think_timer = maxf(think_timer, 0.18)
	return ok

func _dash_path_clear(direction: Vector3) -> bool:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if not flat.is_finite() or flat.is_zero_approx():
		return false
	var travel := flat.normalized() * (fighter.move_speed * 0.55)
	if difficulty >= 2 and _enemy_closed_barrier_active():
		var end := fighter.global_position + travel - _domain_center_world()
		var wall := _enemy_domain_radius() - 0.8
		if end.x * end.x + end.z * end.z >= wall * wall:
			return false
	# 退闪与对手距离无关。进攻时允许在贴到目标后停下。
	if travel.dot(_dir) > 0.0:
		travel = travel.limit_length(_dist_flat)
	return not fighter.test_move(fighter.global_transform, travel)

## 按弹体速度预判对手走位并带一点人类误差
func _aim_at_opponent(proj_speed: float) -> Vector3:
	var from: Vector3 = fighter.global_position + Vector3(0, 1.1, 0)
	var to: Vector3 = _op.global_position + Vector3(0, 1.0, 0)
	var lead: float = AIM_LEAD[difficulty]
	if lead > 0.0 and proj_speed > 1.0:
		var t: float = from.distance_to(to) / proj_speed
		to += Vector3(_op.velocity.x, 0.0, _op.velocity.z) * t * lead
		if difficulty >= 2 and AiTactics.launched(_op):
			# 只外推可见的低重力滞空段，窗口结束后不再猜下落轨迹。
			var hang: float = minf(_op.hitstun_timer, t + 0.18)
			to.y += clampf((_op.velocity.y - 0.5 * _op.gravity * 0.42 * hang) * hang, -1.6, 2.0) * lead
		elif difficulty >= 3 and _op.state_name == STATE_JUMP and not _op.is_on_floor():
			# 闪转跳后只外推眼前的短弧线，不猜下一次二段跳或空闪。
			var arc := minf(t, 0.18)
			to.y += clampf((_op.velocity.y - 0.5 * _op.gravity * arc) * arc, -0.8, 1.25)
	if _mirroring_player() and (_dist_flat < 6.0 or _opponent_locked() or _op.dodge_recovery_timer > 0.0):
		# 对手面向我方时，其左侧是我方的右侧。后闪沿射线向远处偏移。
		var anticipation := clampf(_dist_flat / maxf(proj_speed, 1.0) * 5.0, 0.0, 1.0)
		to += (_side * _dodge_bias.x + _dir * _dodge_bias.y) * anticipation
	var d: Vector3 = to - from
	if d.length_squared() < 0.01:
		return Vector3.ZERO
	d = d.normalized()
	var err: float = deg_to_rad(AIM_ERROR_DEG[difficulty])
	if err > 0.0:
		d = d.rotated(Vector3.UP, randf_range(-err, err))
	return d

## 水平预判方向（突进类技能用）
func _aim_flat() -> Vector3:
	var to: Vector3 = _op.global_position - fighter.global_position
	to.y = 0.0
	var lead: float = AIM_LEAD[difficulty]
	if lead > 0.0:
		var t: float = to.length() / maxf(fighter.move_speed * 2.45, 1.0)
		to += Vector3(_op.velocity.x, 0.0, _op.velocity.z) * t * lead
	return to.normalized() if to.length_squared() > 0.01 else Vector3.ZERO

## 对手此刻无法闪避（硬直 / 施法 / 过载 / 出拳收招）
func _opponent_locked() -> bool:
	if _op.hitstun_timer > 0.06 or _op.overload_timer > 0.0:
		return true
	if _op.state_name == STATE_CAST:
		return true
	return _op.state_name == STATE_ATTACK and _op.attack_hit_done

## 对手处于收招硬直（可以惩罚）
func _opponent_recovering() -> bool:
	if _op.state_name == STATE_CAST:
		return true
	return _op.state_name == STATE_ATTACK and _op.attack_hit_done

# 弹体感知与出拳闪避
func _scan_threats() -> void:
	AiThreatEval.scan_threats(self)

func _try_evade(busy: bool) -> bool:
	# 同一段前摇只掷一次。已放弃或仍在反应延迟内时不重复打视线射线；弹体有独立优先级。
	if _threat_id == 0 and (not _opp_dodge_go or _clock < _opp_react_at):
		if _op.state_name == STATE_ATTACK and not _op.attack_hit_done and _opp_step_seen == _op.attack_step:
			return false
		if _op.state_name == STATE_CAST and _op.cast_slot == CombatIds.SLOT_R and not _op.cast_fired \
				and _opp_step_seen == AiThreatEval.AREA_WINDUP:
			return false
	return AiThreatEval.try_evade(self, busy)

func _try_jump_dodge() -> bool:
	# 防御地闪跳起后，只有对手仍在收招、落点能进体术距离时才花一次空闪追击。
	if _counter_window <= 0.0 or _dodge_lock > 0.0 or fighter.air_dashes_left <= 0 or fighter.is_on_floor() \
			or fighter.overload_timer > 0.0 or fighter.takeoff_timer > 0.0 or not _breakaway.is_zero_approx():
		return false
	if _dist_flat < 4.5 or _dist_flat > fighter.move_speed * 0.54 + REACH_LIGHT \
			or absf(_op.global_position.y - fighter.global_position.y) > 1.8 or not _opponent_recovering():
		return false
	if (_threat_id != 0 and _threat_tti < 0.4) or _cornered() or AiDomain.holding_enemy_edge(self) \
			or not _dash_path_clear(_dir) or not fighter.try_dodge(_dir):
		return false
	_dodge_lock = DODGE_LOCK[difficulty]
	_counter_window = fighter.dodge_duration + 0.16
	fighter.wish_dir = Vector3.ZERO
	return true

func _pick_dodge_dir(lat: Vector3) -> Vector3:
	return AiThreatEval.pick_dodge_dir(self, lat)

# ═══════════════════════ 体术连段与节奏 ═══════════════════════
func _next_reach() -> float:
	var next_step: int = (fighter.attack_step % 4) + 1
	return REACH_HEAVY if next_step == 4 else REACH_LIGHT

func _start_combo(hits: int) -> void:
	if absf(_op.global_position.y - fighter.global_position.y) > 1.8 or not _has_attack_lane(true):
		combo_left = 0
		return
	combo_left = maxi(1, hits)
	combo_gap = 0.0
	combo_timeout = 1.1

## 续打连段：够得着 + 对手不在无敌帧才出拳，够不着就继续贴近
func _continue_combo(delta: float) -> bool:
	if combo_left <= 0:
		return false
	combo_timeout -= delta
	if combo_timeout <= 0.0:
		combo_left = 0
		return false
	combo_gap -= delta
	if combo_gap > 0.0:
		return false
	if _dist > _next_reach() + ENGAGE_MARGIN:
		return false
	if _op.invuln_timer > 0.08:
		combo_left = 0
		return false
	# 贴近出拳前确认视线：被柱子/小掩体彻底隔开时不隔柱空挥，转侧移绕出掩体再打。
	if not _has_attack_lane(true):
		combo_left = 0
		combo_timeout = 0.0
		return false
	if not fighter.try_attack():
		return false
	combo_left -= 1
	combo_gap = randf_range(COMBO_GAP_MIN[difficulty], COMBO_GAP_MAX[difficulty])
	combo_timeout = 0.9
	if combo_left == 0:
		_after_combo_timer = fighter.state_timer + 0.03
	return true

## 连段收尾：后撤滑步（急停卸力）或原地停顿一拍
func _post_combo_rhythm() -> void:
	if _opponent_execute():
		pause_timer = 0.0
		return
	var p: float = SLIDE_AFTER_COMBO[difficulty]
	if style == CombatIds.CHAR_WHALE:
		p += 0.25
	if _cornered():
		p = 0.0
	if randf() < p:
		_start_backslide()
	else:
		pause_timer = randf_range(PAUSE_MIN[difficulty], PAUSE_MAX[difficulty])

func _start_backslide() -> void:
	if _opponent_execute():
		slide_timer = 0.0
		move_mode = MOVE_APPROACH
		return
	if _enemy_closed_barrier_active():
		# 封闭结界内无退路：绝不往结界墙后撤撞墙，改为近身反打起手或直接压回战斗距离。
		slide_timer = 0.0
		move_mode = MOVE_APPROACH
		if _dist_flat < 4.0 and fighter.silence_timer <= 0.0:
			_start_combo(randi_range(1, maxi(1, mini(2, _combo_cap))))
		return
	slide_timer = randf_range(0.20, 0.30)
	move_mode = MOVE_SLIDE
	var away: Vector3 = _center_dir() if _cornered() else -_dir
	slide_dir = (away + _side * randf_range(-0.55, 0.55)).normalized()
	_spawn_dust()

# 攀爬、跳跃与风柱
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

func _on_recovered_from_hit() -> void:
	if _opponent_execute():
		if _dist_flat < 4.2:
			_start_combo(randi_range(2, 3))
		return
	if _dist_flat > 4.5:
		return
	if difficulty >= 2 and _opponent_recovering():
		_start_combo(randi_range(2, 3))
		return
	if randf() < SLIDE_AFTER_HIT[difficulty]:
		_start_backslide()

# 角色战术与反击
func _special_cancel() -> bool:
	return AiTactics.special_cancel(self)

func _try_punish_dodge_end() -> bool:
	return AiTactics.try_punish_dodge_end(self)

## 宗师及以上残血斩杀判定：对手 HP < 28%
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

## 超大场（arena_r > 40m）远距（>24m）判定
func _giant_far_engage() -> bool:
	return _dist_flat > 24.0 and GameState.is_giant_radius(_arena_radius())

func _think_giant_far() -> void:
	AiTactics.think_giant_far(self)

func _think_melee_and_space() -> void:
	AiTactics.think_melee_and_space(self)

# 移动与队友避让
func _spread_from_ally(want: Vector3) -> Vector3:
	return AiNavigation.spread_from_ally(self, want)

func _apply_movement(delta: float, busy: bool, evac_dir: Vector3 = Vector3.ZERO) -> void:
	AiNavigation.apply_movement(self, delta, busy, evac_dir)

# 晶石搜索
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
	# 困难和超大场已有目标缓存。标准档只缓存空结果，拾取或隐藏后立即丢弃旧目标。
	if difficulty == 1 and not _giant_far_engage():
		if _clock < _standard_scan_at:
			return null
		var pickup := AiPickups.find_needed_pickup(self)
		if pickup == null:
			_standard_scan_at = _clock + 0.20
		return pickup
	return AiPickups.find_needed_pickup(self)

func _finish_slide() -> void:
	AiNavigation.finish_slide(self)

# ═══════════════════════ 魔王光环 / 镜影习惯反制 ═══════════════════════
## 重复 setup 和训练切档都按原始值恢复，保留当前血量比例，不回血也不叠属性。
func _sync_boss_stats() -> void:
	_set_boss_stats(fighter, difficulty == DIFF_BOSS)

# 联机镜像也需要相同的血量上限，否则客机收到的权威血量会被基础上限截断。
static func _set_boss_stats(actor: FighterController, enabled: bool) -> void:
	if not is_instance_valid(actor) or not actor.is_ai or actor.max_hp <= 0.0:
		return
	if actor.has_meta(BOSS_META) == enabled:
		return
	var fraction := clampf(actor.hp / actor.max_hp, 0.0, 1.0)
	if enabled:
		actor.set_meta(BOSS_META, Vector2(actor.max_hp, actor.move_speed))
		actor.max_hp *= 1.22
		actor.move_speed *= 1.12
	else:
		var base: Vector2 = actor.get_meta(BOSS_META)
		actor.remove_meta(BOSS_META)
		actor.max_hp = base.x
		actor.move_speed = base.y
	actor.hp = fraction * actor.max_hp
	actor.hp_changed.emit(actor.hp, actor.max_hp)

## 魔王 Boss 光环：冷却时长缩短 15%（等价恢复速率 1/0.85），非训练模式回蓝 +20%
func _apply_boss_aura(dt: float) -> void:
	if dt <= 0.0:
		return
	var cd_rate: float = 1.0
	if fighter._is_domain_debuff_live(CombatIds.CHAR_CLAUDE):
		cd_rate *= 0.58
	if fighter.domain_buff_id == CombatIds.CHAR_GEMINI:
		cd_rate *= 1.60
	var extra_tick: float = dt * (1.0 / BOSS_CD_TIME_MUL - 1.0) * cd_rate
	for key: String in fighter.cooldowns:
		fighter.cooldowns[key] = maxf(0.0, float(fighter.cooldowns[key]) - extra_tick)
	if GameState.mode != GameState.GameMode.TRAINING:
		var mp_regen: float = 26.0 if fighter.domain_buff_id == CombatIds.CHAR_WHALE else 11.5
		fighter.mp = minf(fighter.max_mp, fighter.mp + dt * mp_regen * BOSS_MP_REGEN_BONUS)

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
	var hp_pct := 100.0 * _op.hp / _op.max_hp
	return absf(hp_pct - _domain_hp) <= 8.0 and (_op.ult >= _op.max_ult * 0.9
			or (_op.state_name == STATE_CAST and _op.cast_slot == CombatIds.SLOT_F))

func _load_local_profile() -> void:
	_dodge_bias = Vector2.ZERO
	_finisher = 0
	_domain_hp = -1.0
	_spacing_offset = 0.0
	_opening_profile = {}
	if difficulty != DIFF_MIRROR or GameState.mode != GameState.GameMode.VS_AI:
		return
	var data: Dictionary = Habits.load_profile()
	_opening_profile = data
	_spacing_offset = clampf(Habits.spacing_bias(data), -1.0, 1.0) * 0.8
	# 两个中性样本抑制首局过拟合。收尾样本不足或并列时保留宗师节奏。
	var total: float = data.dodge_left_count + data.dodge_right_count + data.dodge_back_count
	if total >= 3.0:
		_dodge_bias = (Vector2(data.dodge_left_count - data.dodge_right_count, data.dodge_back_count) / (total + 2.0)).limit_length(0.8)
	var hist: Array = data.combo_len_hist
	var peak: int = hist.max()
	if peak >= 2 and hist.count(peak) == 1:
		_finisher = hist.find(peak) + 1
	if data.domain_count >= 2.0:
		_domain_hp = data.domain_hp_sum / data.domain_count
