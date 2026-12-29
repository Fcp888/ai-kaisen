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
## 【领域对抗 · 阵法对顶】检测对手领域展开后按难度概率开 F 对顶（25%/72%/95%/100%）；
##   对顶期间（is_clash_active）更积极抢攻压制推线；无法对顶时按敌方领域类型调整策略：
##   - 敌方「按量计费」：减少无意义绕圈乱跑（省血省蓝），倾向中距精准点射/抓时机反打
##   - 敌方「合规审查」：主动错开 Q/E/R，绝不连续两次释放同一槽位
##   - 敌方「算力碾压」：拉大距离避开近战连段，等待领域结束
##
## 【拟人节奏】完整 2~4 段体术连招、连段后停顿 / 急停后撤滑步、绝不贴脸卡死
## 【七档难度】0 新手 / 1 标准 / 2 困难 / 3 炼狱 / 4 宗师（0~4 公平操作，无属性光环）/
##             5 魔王（宗师脑子 + 明标 Boss 数值光环）/ 6 镜影（宗师脑子 + 本地习惯反制）
## 【安全】全程显式类型；opponent / arena / 弹体均做有效性检查；
##         不确定存在的方法一律先 has_method，不确定存在的属性一律走 Object.get()
##
## 接口保持不变：setup(fighter, difficulty)

# ═════════════ 难度参数表（0 新手 / 1 标准 / 2 困难 / 3 炼狱 / 4 宗师 / 5 魔王 / 6 镜影）═════════════
## 思考间隔（秒）
const THINK_INTERVAL: Array[float] = [0.46, 0.26, 0.11, 0.045, 0.02, 0.02, 0.02]
## AI 走位输入倍率（0~4、6 不超过角色自身 move_speed，魔王加速只由 move_speed 光环提供）/ 转向速度
const SPEED_MUL: Array[float] = [0.76, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0]
const TURN_SPEED: Array[float] = [9.0, 12.0, 16.0, 20.0, 24.0, 24.0, 24.0]
## 对来袭弹体的反应延迟（秒）
const REACTION: Array[float] = [0.40, 0.20, 0.06, 0.02, 0.02, 0.02, 0.02]
## 注意到普通弹体 / 巨型弹体（巨鲸、封禁、超新星大星）的概率
const NOTICE_SMALL: Array[float] = [0.10, 0.55, 0.92, 1.0, 1.0, 1.0, 1.0]
const NOTICE_BIG: Array[float] = [0.22, 0.80, 0.97, 1.0, 1.0, 1.0, 1.0]
## 弹体还剩多久命中时才按闪避（越小越精准，越不容易被追踪弹绕回）
const DODGE_TTI: Array[float] = [0.30, 0.34, 0.22, 0.22, 0.22, 0.22, 0.22]
## 看到对手出拳时用闪避 CANCEL 躲开的概率 / 出手时机 / 闪避后 AI 再决策锁（秒）
const CANCEL_DODGE: Array[float] = [0.0, 0.16, 0.55, 0.88, 0.96, 0.96, 0.96]
const DODGE_LEAD: Array[float] = [0.20, 0.16, 0.12, 0.12, 0.12, 0.12, 0.12]
const DODGE_LOCK: Array[float] = [0.45, 0.45, 0.45, 0.22, 0.14, 0.14, 0.14]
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

# ═══════════════════════ 角色风格表 ═══════════════════════
const STYLE_WHALE: String = "whale"
const STYLE_CLAUDE: String = "claude"
const STYLE_CHATGPT: String = "chatgpt"
const STYLE_GEMINI: String = "gemini"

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
const MELEE_HIT_AT: float = 0.22     # 对手出拳剩余 state_timer ≤ 0.22 时判定命中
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
var move_mode: String = "approach"    # approach / strafe / retreat / hold / slide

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
var _opp_step_seen: int = -1
var _opp_dodge_go: bool = false

# —— 角色专属 / 杂项 ——
var _ult_wait: float = 0.0            # 等硬直放大招已经等了多久
var _counter_window: float = 0.0      # 闪避成功后的反击窗口
var _was_stunned: bool = false
var _clock: float = 0.0
var _pickup_target: StageProps.EnergyPickup
var _pickup_scan_at := 0.0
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

# —— 领域对抗 ——
var _domain_kite_timer := 0.0
var _domain_roll_done: bool = false   # 本轮敌方领域是否已掷过「对顶」骰子
var _domain_roll_pass: bool = false   # 掷骰结果：是否对顶

# —— 每帧几何缓存 ——
var _op: FighterController = null
var _target_scan_at := 0.0
var _dist: float = 99.0               # 三维距离（体术判定用）
var _dist_flat: float = 99.0          # 水平距离（走位用）
var _dir: Vector3 = Vector3.FORWARD   # 我 → 对手
var _side: Vector3 = Vector3.RIGHT

func setup(f: FighterController, diff: int) -> void:
	fighter = f
	difficulty = diff
	var info := GameState.get_char(f.char_id if is_instance_valid(f) else "")
	style = info.get("id", "")
	_tactics = info.get("ai", {})
	_spacing = _tactics.get("spacing", Vector2(4.0, 8.0))
	_combo_cap = clampi(int(_tactics.get("combo_cap", 3)), 1, 4)
	_q_speed = float(_tactics.get("q_speed", 30.0))
	_e_speed = float(_tactics.get("e_speed", 24.0))
	_e_range = _tactics.get("e_range", Vector2(4.0, 20.0))
	_mobility_e = bool(info.get("skills", {}).get("E", {}).get("mobility_only", false))
	if is_instance_valid(f):
		if GameState.mode == GameState.GameMode.VS_AI and is_instance_valid(f.arena_ref) and f.arena_ref.has_method("get_local_fighter"):
			var player: FighterController = f.arena_ref.get_local_fighter()
			if is_instance_valid(player) and player.is_local_player and not player.is_ai and not player.has_node("PlayerHabitTracker"):
				var tracker := Habits.new()
				tracker.name = "PlayerHabitTracker"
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
	move_mode = "approach"
	combo_left = 0
	combo_gap = 0.0
	combo_timeout = 0.0
	_after_combo_timer = 0.0
	_close_time = 0.0
	_combo_seen = fighter.combo_count if is_instance_valid(fighter) else 0
	_combo_landed = false
	_opp_step_seen = -1
	_opp_dodge_go = false
	_ult_wait = 0.0
	_counter_window = 0.0
	_escape_pad = null
	_pursuit_until = 0.0
	_pickup_target = null
	_pickup_scan_at = 0.0
	_stuck_timer = 0.0
	_want_moving = false
	_obstacle_strafe_timer = 0.0
	_sight_cache_frame = -1
	_sight_cache.clear()

func reset_timers() -> void:
	if is_instance_valid(fighter) and fighter.is_ai:
		fighter.wish_dir = Vector3.ZERO
	_round_running = false
	_clear_target_intent()
	_target_scan_at = 0.0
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
	var arena: Node = fighter.arena_ref
	if not is_instance_valid(arena) or not arena.has_method("get_fighters"):
		return fighter.opponent if _valid_enemy(fighter.opponent) else null
	var best: FighterController = null
	var best_score := INF
	var trapped := _enemy_closed_barrier_active()
	var center := _domain_center_world() if trapped else Vector3.ZERO
	var radius := _enemy_domain_radius() if trapped else 0.0
	for cand in arena.get_fighters():
		if not is_instance_valid(cand):
			continue
		var f := cand as FighterController
		if not _valid_enemy(f):
			continue
		var score := fighter.global_position.distance_to(f.global_position) - (1.0 - clampf(f.hp / f.max_hp, 0.0, 1.0)) * 4.0
		# 接近同分时维持当前目标，避免每轮思考都重选；圈外敌人仍可作为最后目标。
		if f == fighter.opponent:
			score -= 1.25
		if trapped and Vector2(f.global_position.x - center.x, f.global_position.z - center.z).length() > radius:
			score += radius
		if score < best_score:
			best_score = score
			best = f
	return best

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
	var op: FighterController = fighter.opponent
	var rescore := GameState.get_expected_fighter_count() > 2 and _clock >= _target_scan_at \
			and fighter.state_name not in ["cast", "attack", "dodge"]
	if not is_instance_valid(op) or not _valid_enemy(op) or rescore:
		op = _pick_best_enemy()
		fighter.opponent = op
		_target_scan_at = _clock + maxf(0.22, THINK_INTERVAL[difficulty])
	if op == null:
		if _round_running:
			reset_timers()
		fighter.wish_dir = Vector3.ZERO
		if fighter.state_name in ["idle", "run", "jump"]:
			fighter.velocity.x = 0.0
			fighter.velocity.z = 0.0
		return
	if _round_running and _op != op:
		_clear_target_intent()

	var mode := -1
	if GameState.mode == GameState.GameMode.TRAINING and not fighter.is_local_player:
		mode = GameState.training_dummy_mode
		var tier := GameState.ai_difficulty if mode == 2 else 0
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

	var st: String = fighter.state_name
	var busy: bool = st == "dodge" or st == "attack" or st == "cast"
	if busy:
		fighter.wish_dir = Vector3.ZERO

	# 开放领域（无结界壁）且自身未开大：tier >= 3 优先沿最短逃逸方向闪避/跑出圈外规避持续负面效果。
	var evac_dir := _open_domain_evac_dir() if not busy and not _opponent_execute() else Vector3.ZERO
	if evac_dir.length_squared() > 0.001:
		combo_left = 0
		pause_timer = 0.0
		slide_timer = 0.0
		_after_combo_timer = 0.0
		_counter_window = 0.0
		_want_moving = true
		_stuck_timer = 0.0
		_stuck_pos = fighter.global_position
		fighter.wish_dir = Vector3.ZERO
		if _clock >= _evac_dodge_at and _dodge_lock <= 0.0 and _dash_path_clear(evac_dir):
			if fighter.try_dodge(evac_dir):
				_evac_dodge_at = _clock + 0.85
				_dodge_lock = maxf(DODGE_LOCK[difficulty], 0.50)
				return
		fighter.rotation.y = lerp_angle(fighter.rotation.y, atan2(-evac_dir.x, -evac_dir.z), minf(1.0, delta * TURN_SPEED[difficulty]))
		_apply_movement(delta, false, evac_dir)
		return

	_tick_stuck_and_jump(delta, busy)

	# —— 2. 体术命中确认（困难及以上：第三拳命中后取消成技能）——
	_combo_landed = fighter.combo_count > _combo_seen
	_combo_seen = fighter.combo_count
	if st == "attack" and difficulty >= 2 and _combo_landed and _special_cancel():
		combo_left = 0
		_after_combo_timer = 0.0
		return

	# —— 3. 威胁感知与闪避（最高优先级）——
	if scan_timer <= 0.0:
		scan_timer = SCAN_INTERVAL
		_scan_threats()
	if _try_evade(busy):
		return

	# 低血量时抢在常规思考和续段之前对顶，仍尊重受控、施法和闪避状态。
	if difficulty >= 2 and not busy and fighter.hp < fighter.max_hp * 0.78 and fighter.ult >= 100.0:
		if _domain_affects_me(fighter.arena_ref) and _can_cast("F") and _cast("F"):
			_ult_wait = 0.0
			combo_left = 0
			return

	if difficulty >= 2 and not busy and _try_pad_escape(delta, recovered):
		return

	# —— 3.5 宗师及以上：抓对手闪避无敌尾帧，提前甩 Q/E 抓落地 ——
	if _try_punish_dodge_end():
		return

	# —— 4. 不受思考间隔限制的连携：闪避反击 / 连段续打 ——
	if not busy:
		if _counter_window > 0.0 and _dist_flat < 4.2:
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
		busy = st == "dodge" or st == "attack" or st == "cast"

	# —— 6. 贴脸过久强制拉开（残血斩杀阶段不后撤）——
	if not busy and not _opponent_execute() and combo_left <= 0 and pause_timer <= 0.0 and _dist_flat < 2.1:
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
			and not _enemy_closed_barrier_active() and not _holding_open_edge() and not _cornered()):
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
	if fighter.hitstun_timer > 0.0 or fighter.state_name in ["dodge", "attack", "cast"]:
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
		var melee := _op.state_name == "attack" and not _op.attack_hit_done and _dist <= reach + 0.8 \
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
		_play("Idle", 0.14, 1.0)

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
	var me_pos: Vector3 = fighter.global_position
	var to_op: Vector3 = _op.global_position - me_pos
	_dist = to_op.length()
	_dist_flat = Vector2(to_op.x, to_op.z).length()
	if _dist_flat > 0.05:
		_dir = Vector3(to_op.x, 0.0, to_op.z) / _dist_flat
	else:
		var fwd: Vector3 = -fighter.global_transform.basis.z
		_dir = Vector3(fwd.x, 0.0, fwd.z).normalized()
		if _dir.length_squared() < 0.01:
			_dir = Vector3.FORWARD
	_side = _dir.cross(Vector3.UP).normalized()

# ═══════════════════════ 掩体视线感知 ═══════════════════════
## 与 FighterController 的真实判定共用 ObstacleSight。近战 / 瞬发 R 与弹道的高度不同，
## 尤其是俯射屋顶时不能互借结果。同一物理帧内换目标或瞬移也必须重新检测。
func _query_shot_sight(melee: bool = false) -> Dictionary:
	if not is_instance_valid(fighter) or not fighter.is_inside_tree() or not is_instance_valid(_op) or not _valid_enemy(_op):
		return {"blocked": true}
	var from := fighter.global_position + Vector3.UP * (1.05 if melee else 1.25)
	var to := _op.global_position + Vector3.UP * (1.05 if melee else 1.0)
	if not from.is_finite() or not to.is_finite():
		return {"blocked": true}
	var frame := Engine.get_physics_frames()
	if frame != _sight_cache_frame:
		_sight_cache_frame = frame
		_sight_cache.clear()
	var cached: Dictionary = _sight_cache.get(melee, {})
	if not cached.is_empty() and cached.id == _op.get_instance_id() and cached.start == from and cached.end == to:
		return cached.result
	var world := fighter.get_world_3d()
	if world == null or world.direct_space_state == null:
		return {"blocked": true}
	var result := ObstacleSight.evaluate_shot(world, from, to, [fighter.get_rid(), _op.get_rid()])
	_sight_cache[melee] = {"id": _op.get_instance_id(), "start": from, "end": to, "result": result}
	return result

func _slot_needs_sight(slot: String) -> bool:
	return slot == "Q" or (slot == "E" and not _mobility_e) or (slot == "R" and style in [STYLE_WHALE, STYLE_CLAUDE])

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
		return bool(arena.call("is_match_running"))
	return true

func _arena_radius() -> float:
	# 优先取实际构建舞台半径（超大场约 53m），再回退 GameState 动态半径接口与常量。
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("get_arena_radius"):
			var helper_r := float(arena.call("get_arena_radius"))
			if is_finite(helper_r) and helper_r > 0.0:
				return helper_r
		var builder: Variant = arena.get("arena_builder")
		if builder != null and is_instance_valid(builder):
			var built_r := float(builder.get("arena_radius"))
			if is_finite(built_r) and built_r > 0.0:
				return built_r
	if GameState.has_method("get_active_arena_radius"):
		return maxf(1.0, float(GameState.call("get_active_arena_radius")))
	return float(GameState.ARENA_RADIUS)

func _cornered() -> bool:
	var p: Vector3 = fighter.global_position
	return Vector2(p.x, p.z).length() > _arena_radius() - 3.4

func _center_dir() -> Vector3:
	# 朝当前所在场地中心（原点）的方向；超大场与标准场通用。
	var p: Vector3 = fighter.global_position
	var c: Vector3 = Vector3(-p.x, 0.0, -p.z)
	return c.normalized() if c.length_squared() > 0.01 else Vector3.ZERO

# 场地外墙和偏心结界共用软限速。逐渐把外向速度转为切向，避免越过单一阈值时来回翻向。
func _steer_inside_circle(dir: Vector3, center: Vector3, radius: float) -> Vector3:
	var flat := Vector3(dir.x, 0.0, dir.z).normalized()
	var rel := fighter.global_position - center
	rel.y = 0.0
	var dist := rel.length()
	var gap := radius - dist
	if gap >= 5.0 or dist < 0.01 or flat.is_zero_approx():
		return flat
	var radial := rel / dist
	var limit := clampf((gap - 2.0) / 3.0, -0.75, 1.0)
	if flat.dot(radial) <= limit:
		return flat
	var tangent := Vector3(-radial.z, 0.0, radial.x)
	var lateral := flat.dot(tangent)
	var side := signf(lateral) if absf(lateral) > 0.12 else strafe_dir
	return radial * limit + tangent * side * sqrt(maxf(0.0, 1.0 - limit * limit))

func _steer_off_wall(dir: Vector3) -> Vector3:
	return _steer_inside_circle(dir, Vector3.ZERO, _arena_radius() - GameState.CHAR_FOOTPRINT * 0.5)

func _spawn_dust() -> void:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("spawn_dust_ring"):
		arena.call("spawn_dust_ring", fighter.global_position)

func _play(aname: String, blend: float, speed_s: float) -> void:
	fighter._play_anim(aname, blend, speed_s)

# ═══════════════════════ 领域感知（阵法对顶）═══════════════════════
## 对手当前是否是领域主（领域展开中且领域主不是我）
## 敌方开放领域是否无壁可自由撤离；若无法确认 closed 状态则保守按封闭处理，不盲目外撤撞壁。
func _enemy_domain_is_open() -> bool:
	if _clash_active() or not _opponent_domain_active():
		return false
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("is_domain_closed_barrier"):
			return not bool(arena.call("is_domain_closed_barrier"))
		var ov: Variant = arena.get("domain_overlay")
		if ov != null and is_instance_valid(ov):
			var flag: Variant = ov.get("is_closed_barrier")
			if flag != null:
				return not bool(flag)
	if GameState.has_method("is_closed_domain"):
		return not bool(GameState.call("is_closed_domain"))
	return false

func _enemy_domain_radius() -> float:
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("get_active_domain_radius"):
			var active_r := float(arena.call("get_active_domain_radius"))
			if is_finite(active_r) and active_r > 0.0:
				return active_r
		var ov: Variant = arena.get("domain_overlay")
		if ov != null and is_instance_valid(ov):
			var r_v: Variant = ov.get("active_radius")
			if r_v != null and is_finite(float(r_v)) and float(r_v) > 0.0:
				return float(r_v)
	return GameState.get_domain_radius()

func _domain_center_world() -> Vector3:
	if fighter != null and is_instance_valid(fighter) and is_instance_valid(fighter.arena_ref):
		var arena: Node = fighter.arena_ref
		if arena.has_method("get_active_domain_center"):
			var center: Variant = arena.call("get_active_domain_center")
			if center is Vector3 and center.is_finite():
				return center
		var ov: Variant = arena.get("domain_overlay")
		if is_instance_valid(ov) and ov is Node3D and ov.is_inside_tree() and ov.global_position.is_finite():
			return (ov as Node3D).global_position
	return Vector3.ZERO

## 高阶 AI（tier >= 3）：敌方开放领域（not is_closed_barrier）且自身未开大时，沿领域圆外侧最短可行方向撤离。
## 能立即对顶或没有安全出口时原地应战。只在圈内计算路线，出圈后交给边缘走位。
func _open_domain_evac_dir() -> Vector3:
	if difficulty < 3 or not _enemy_domain_is_open() or not _domain_affects_me(fighter.arena_ref):
		return Vector3.ZERO
	if fighter.domain_buff_id != "" or (fighter.state_name == "cast" and fighter.cast_slot == "F"):
		return Vector3.ZERO
	# 能马上开 F 对顶时不逃（tier >= 3 对顶意愿 100%，交由 _decide 的对顶逻辑处理）。
	if _can_cast("F"):
		return Vector3.ZERO
	var center := _domain_center_world()
	var d_r := _enemy_domain_radius()
	var p := fighter.global_position
	var rel := Vector2(p.x - center.x, p.z - center.z)
	var dist_c := rel.length()
	var target_r := d_r + 1.25
	var max_r := maxf(2.0, _arena_radius() - 1.15)
	if Vector2(center.x, center.z).length() + max_r < target_r:
		return Vector3.ZERO
	var u0 := rel / dist_c if dist_c > 0.05 else Vector2(-_dir.x, -_dir.z).normalized()
	if u0.length_squared() < 0.01:
		u0 = Vector2.RIGHT
	var best_dir := Vector3.ZERO
	var best_score := INF
	for deg in [0.0, 14.0, -14.0, 28.0, -28.0, 42.0, -42.0, 58.0, -58.0, 75.0, -75.0, 95.0, -95.0]:
		var deg_f: float = float(deg)
		var u := u0.rotated(deg_to_rad(deg_f))
		var t_exit := _ray_exit_circle_t(rel, u, target_r)
		if t_exit <= 0.0:
			continue
		if (Vector2(p.x, p.z) + u * t_exit).length_squared() > max_r * max_r:
			continue
		var score := t_exit + absf(deg_f) * 0.012
		var direction := Vector3(u.x, 0.0, u.y)
		if score < best_score and not fighter.test_move(fighter.global_transform, direction * minf(1.8, t_exit)):
			best_score = score
			best_dir = direction
			if deg_f == 0.0:
				break
	return best_dir

## 圈外仍可射击。拦住向圈心的赶路冲刺和寻路，防止刚出圈就被 GIANT 追击拉回。
func _holding_open_edge() -> bool:
	if difficulty < 3 or _opponent_execute() or not _enemy_domain_is_open():
		return false
	var gap := _dist_to_domain_center() - _enemy_domain_radius()
	return gap > 0.0 and gap < 7.0

func _guard_open_edge(want: Vector3) -> Vector3:
	if not _holding_open_edge():
		return want
	var rel := fighter.global_position - _domain_center_world()
	rel.y = 0.0
	var gap := rel.length() - _enemy_domain_radius()
	if gap > 2.5:
		return want
	var out := rel.normalized()
	# 距离边界 1.25m 时径向速度为零，继续切向走位。靠近场地墙时允许停下。
	var minimum := clampf((1.25 - gap) * 0.8, -1.0, 0.6) * want.length()
	if _cornered() and out.dot(_center_dir()) < 0.0:
		minimum = minf(0.0, minimum)
	return (want + out * maxf(0.0, minimum - want.dot(out))).limit_length(want.length())

func _ray_exit_circle_t(rel: Vector2, u: Vector2, target_r: float) -> float:
	# 解 |rel + t*u|^2 = target_r^2 的正向远根（rel = p - center，u 为单位向量），即沿射线出圈的最短距离。
	var wu := rel.dot(u)
	var c_term := rel.length_squared() - target_r * target_r
	var disc := wu * wu - c_term
	if disc < 0.0:
		return -1.0
	return -wu + sqrt(disc)

## 实体墙只限制展开瞬间被捕获且仍在圈内的敌人。
func _enemy_closed_barrier_active() -> bool:
	var arena: Node = fighter.arena_ref
	if _clash_active() or not _opponent_domain_active() or _enemy_domain_is_open():
		return false
	# ArenaMain 未公开被困查询，旧场景没有名单时沿用圈内判定。
	var trapped: Variant = arena.get("_domain_trapped_ids") if is_instance_valid(arena) else null
	return trapped.has(fighter.get_instance_id()) if trapped is Dictionary else _domain_affects_me(arena)

func _dist_to_domain_center() -> float:
	if fighter == null or not is_instance_valid(fighter):
		return 0.0
	var center := _domain_center_world()
	var p := fighter.global_position
	return Vector2(p.x - center.x, p.z - center.z).length()

func _domain_affects_me(arena: Node) -> bool:
	if arena != null and is_instance_valid(arena) and arena.has_method("is_domain_debuff_active_on"):
		return bool(arena.call("is_domain_debuff_active_on", fighter))
	if _clash_active() or not _opponent_domain_active():
		return false
	if is_instance_valid(arena) and arena.has_method("is_position_in_domain"):
		return bool(arena.call("is_position_in_domain", fighter.global_position, false))
	return _dist_to_domain_center() <= _enemy_domain_radius()

func _avoid_closed_wall(dir: Vector3) -> Vector3:
	if dir.is_zero_approx() or not _enemy_closed_barrier_active():
		return dir
	return _steer_inside_circle(dir, _domain_center_world(), _enemy_domain_radius() - 0.8)

func _opponent_domain_active() -> bool:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena):
		if arena.has_method("is_domain_active") and arena.has_method("get_domain_owner"):
			if not bool(arena.call("is_domain_active")):
				return false
			var owner := arena.call("get_domain_owner") as FighterController
			return is_instance_valid(owner) and owner != fighter and not GameState.are_allies(owner.team_id, fighter.team_id, GameState.match_format)
	# 兜底：自己身上挂着领域 debuff，说明正身处敌方领域内
	return String(fighter.get("domain_debuff_id")) != ""

## 返回当前对「我」生效的敌方领域属主 char_id（whale/claude/chatgpt/gemini）；已逃出开放领域圈外或领域未波及我时返回 ""
func _enemy_domain_id() -> String:
	var arena: Node = fighter.arena_ref
	if not _domain_affects_me(arena):
		return ""
	if is_instance_valid(arena) and arena.has_method("get_domain_owner"):
		var owner := arena.call("get_domain_owner") as FighterController
		return owner.char_id if is_instance_valid(owner) and owner != fighter else ""
	# 兜底：debuff id 即施术者 char_id（domain_debuff_id 由 ArenaMain 按圈内范围实时刷新）
	var debuff: String = String(fighter.get("domain_debuff_id"))
	if debuff in [STYLE_WHALE, STYLE_CLAUDE, STYLE_CHATGPT, STYLE_GEMINI]:
		return debuff
	return ""

## 领域对顶（clash）是否正在进行
func _clash_active() -> bool:
	var arena: Node = fighter.arena_ref
	if arena != null and is_instance_valid(arena) and arena.has_method("is_clash_active"):
		return bool(arena.call("is_clash_active"))
	return false

# ═══════════════════════ 技能可用性与释放 ═══════════════════════
func _can_cast(slot: String) -> bool:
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
	if ult_req > 0.0 and fighter.ult < ult_req:
		return false
	if slot == "F":
		var arena := fighter.arena_ref
		if not is_instance_valid(arena) or _clash_active():
			return false
		# 对顶取决于是否身陷敌方领域，与当前锁定目标（4P 中可能是第三人）的距离无关。
		if arena.has_method("is_domain_active") and arena.call("is_domain_active"):
			return _domain_affects_me(arena)
		return _dist_flat <= minf(GameState.get_domain_radius(), float(_tactics.get("ult_range", 18.0)))
	# 直接读取控制器记录。前摇被打断退款时 last_cast_slot 会一并回滚。
	if slot == fighter.last_cast_slot and _enemy_domain_id() == STYLE_CLAUDE:
		return false
	return true

## 控制器在 try_skill 内锁定瞄准。仅本次调用覆盖方向，包括失败路径。
func _cast(slot: String, aim: Vector3 = Vector3.ZERO, prop: StaticBody3D = null) -> bool:
	if not aim.is_finite() or not is_instance_valid(_op) or not _valid_enemy(_op) or not _can_cast(slot):
		return false
	if is_instance_valid(prop):
		# 主动引爆时，第一处命中必须是所选道具，不能借用对手所在方向的视线。
		var start := fighter.global_position + Vector3.UP * 1.25
		var ray := PhysicsRayQueryParameters3D.create(start, prop.global_position + Vector3.UP * 1.45, 1)
		if fighter.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") != prop:
			return false
	elif _slot_needs_sight(slot):
		if not _has_attack_lane(slot == "R"):
			return false
		# 对手露头但预判落点进墙时，改瞄当前可见位置。
		if slot != "R" and not aim.is_zero_approx():
			var start := fighter.global_position + Vector3.UP * 1.25
			var target := _op.global_position + Vector3.UP
			var predicted := start + aim.normalized() * start.distance_to(target)
			if predicted.distance_to(target) > ObstacleSight.BODY_WIDTH \
					and ObstacleSight.evaluate_shot(fighter.get_world_3d(), start, predicted).blocked:
				aim = (target - start).normalized()
	elif slot == "E" and _mobility_e:
		if _holding_open_edge() or not _dash_path_clear(aim):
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
	return not fighter.test_move(fighter.global_transform, flat.normalized() * minf(_dist_flat, fighter.move_speed * 0.55))

## 按弹体速度预判对手走位并带一点人类误差
func _aim_at_opponent(proj_speed: float) -> Vector3:
	var from: Vector3 = fighter.global_position + Vector3(0, 1.1, 0)
	var to: Vector3 = _op.global_position + Vector3(0, 1.0, 0)
	var lead: float = AIM_LEAD[difficulty]
	if lead > 0.0 and proj_speed > 1.0:
		var t: float = from.distance_to(to) / proj_speed
		to += Vector3(_op.velocity.x, 0.0, _op.velocity.z) * t * lead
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
	if _op.state_name == "cast":
		return true
	return _op.state_name == "attack" and _op.attack_hit_done

## 对手处于收招硬直（可以惩罚）
func _opponent_recovering() -> bool:
	if _op.state_name == "cast":
		return true
	return _op.state_name == "attack" and _op.attack_hit_done

# ═══════════════════════ 威胁感知与闪避 ═══════════════════════
func _scan_threats() -> void:
	_threat_id = 0
	_threat_tti = 99.0
	var arena: Node = fighter.arena_ref
	if arena == null or not is_instance_valid(arena):
		return
	var me_c: Vector3 = fighter.global_position + Vector3(0, 0.95, 0)
	var seen_now: Dictionary = {}
	for child in arena.get_children():
		var proj: Projectile = child as Projectile
		if proj == null or proj.is_queued_for_deletion() or not is_instance_valid(proj.owner_fighter) \
				or proj.owner_fighter == fighter or proj.owner_fighter.is_queued_for_deletion():
			continue
		if proj.owner_fighter is FighterController and GameState.are_allies(fighter.team_id, (proj.owner_fighter as FighterController).team_id, GameState.match_format):
			continue
		if not proj.global_position.is_finite() or not proj.direction.is_finite() or not is_finite(proj.speed) \
				or proj.speed <= 0.0 or not is_finite(proj.radius):
			continue
		var to_me: Vector3 = me_c - proj.global_position
		var dirn: Vector3 = proj.direction
		var along: float = to_me.dot(dirn)
		if along <= 0.0:
			continue
		var spd: float = maxf(proj.speed, 1.0)
		var tti: float = along / spd
		if tti > THREAT_SIGHT:
			continue
		var lat: Vector3 = to_me - dirn * along
		var hit_r: float = proj.radius + 0.72 + 0.35
		if proj.homing_strength > 0.0:
			hit_r += 0.9
		if lat.length() > hit_r:
			continue
		var id: int = proj.get_instance_id()
		seen_now[id] = true
		var big: bool = proj.proj_type in BIG_TYPES
		if not _threat_seen.has(id):
			# 每颗弹体只掷一次骰子：是否注意到它（避免旧版每帧掷骰导致「必定闪避」）
			var p: float = NOTICE_BIG[difficulty] if big else NOTICE_SMALL[difficulty]
			_threat_seen[id] = [randf() < p, _clock]
		if tti < _threat_tti:
			_threat_tti = tti
			_threat_id = id
			_threat_big = big
			_threat_lat = lat.normalized() if lat.length() > 0.25 else Vector3.ZERO
	for k in _threat_seen.keys():
		if not seen_now.has(k):
			_threat_seen.erase(k)

func _try_evade(busy: bool) -> bool:
	if _dodge_lock > 0.0 or fighter.hitstun_timer > 0.0 or fighter.state_name == "dodge":
		return false

	# A. 弹体威胁（巨鲸 / 封禁 / 紫星 / 水弹 …）
	if _threat_id != 0 and _threat_seen.has(_threat_id) and is_instance_id_valid(_threat_id):
		var rec: Array = _threat_seen[_threat_id]
		var noticed: bool = bool(rec[0])
		var since: float = _clock - float(rec[1])
		# 困难及以上可从出招/施法中直接闪避 CANCEL；标准只在被巨型弹体锁定时才肯中断动作
		var can_cancel: bool = (not busy) or difficulty >= 2 or _threat_big
		var dodge_tti := DODGE_TTI[difficulty]
		if _opening_counter_strafe_boost() > 0.0 and _op.state_name == "cast" and _op.cast_slot in ["Q", "E"]:
			dodge_tti += 0.06
		if noticed and can_cancel and since >= REACTION[difficulty] and _threat_tti <= dodge_tti:
			if fighter.try_dodge(_pick_dodge_dir(_threat_lat)):
				_dodge_lock = DODGE_LOCK[difficulty]
				rec[0] = false
				_counter_window = 0.45 if difficulty >= 2 else 0.0
				return true

	# B. 对手体术威胁：看准第 3/4 段收招前摇再闪
	if _op.state_name == "attack" and not _op.attack_hit_done and _dist < REACH_HEAVY + 0.8 \
			and not _query_shot_sight(true).blocked:
		if _op.attack_step != _opp_step_seen:
			_opp_step_seen = _op.attack_step
			var p: float = CANCEL_DODGE[difficulty]
			if _op.attack_step < 3:
				p *= 0.5
			if _mirroring_player() and _finisher > 0:
				if _op.attack_step == _finisher:
					p = 0.99
				elif _op.attack_step < _finisher:
					p *= 0.35 # 留闪避给惯用收尾，沿用原有反击窗口
			_opp_dodge_go = randf() < p
		if _opp_dodge_go and ((not busy) or difficulty >= 2):
			var remain: float = _op.state_timer - MELEE_HIT_AT
			if remain <= DODGE_LEAD[difficulty]:
				var d: Vector3 = (-_dir + _side * strafe_dir * 0.7).normalized()
				if _cornered():
					d = (_side * strafe_dir + _center_dir() * 0.6).normalized()
				if fighter.try_dodge(d):
					_dodge_lock = DODGE_LOCK[difficulty]
					_opp_dodge_go = false
					_counter_window = 0.45 if difficulty >= 2 else 0.0
					return true
	else:
		_opp_step_seen = -1
	return false

## 选择闪避方向：优先垂直于弹道、远离弹道线；贴墙不往墙外闪，也不闪进对手怀里
func _pick_dodge_dir(lat: Vector3) -> Vector3:
	var d: Vector3 = lat
	if d.length_squared() < 0.04:
		d = _side * strafe_dir
	var outward: Vector3 = -_center_dir()
	if _cornered() and d.dot(outward) > 0.15:
		d = _side * (1.0 if _side.dot(outward) < 0.0 else -1.0)
	if d.dot(_dir) > 0.6:
		d = _side * (1.0 if d.dot(_side) >= 0.0 else -1.0)
	return d.normalized() if d.length_squared() > 0.01 else _side * strafe_dir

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
	if style == STYLE_WHALE:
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
		move_mode = "approach"
		return
	if _enemy_closed_barrier_active():
		# 封闭结界内无退路：绝不往结界墙后撤撞墙，改为近身反打起手或直接压回战斗距离。
		slide_timer = 0.0
		move_mode = "approach"
		if _dist_flat < 4.0 and fighter.silence_timer <= 0.0:
			_start_combo(randi_range(1, maxi(1, mini(2, _combo_cap))))
		return
	slide_timer = randf_range(0.20, 0.30)
	move_mode = "slide"
	var away: Vector3 = _center_dir() if _cornered() else -_dir
	slide_dir = (away + _side * randf_range(-0.55, 0.55)).normalized()
	_spawn_dust()

# —— 跑酷（攀岩/翻越）托管、主动跳跃与卡墙自救 ——
func _parkour_busy() -> bool:
	if fighter == null or not is_instance_valid(fighter):
		return false
	var pk := fighter.get("parkour") as Node
	if pk == null or not is_instance_valid(pk):
		return false
	return bool(pk.get("is_climbing")) or bool(pk.get("is_mantling"))

func _tick_parkour_traversal() -> void:
	combo_left = 0
	pause_timer = 0.0
	slide_timer = 0.0
	_want_moving = false
	_stuck_timer = 0.0
	_stuck_pos = fighter.global_position
	think_timer = maxf(think_timer, 0.10)
	var pk := fighter.get("parkour") as Node
	if pk != null and bool(pk.get("is_climbing")):
		var wn: Vector3 = pk.get("wall_normal")
		var into := Vector3(-wn.x, 0.0, -wn.z).normalized()
		var to_op := Vector3(_dir.x, 0.0, _dir.z).normalized()
		if into.length_squared() < 0.01:
			into = -to_op if to_op.length_squared() > 0.01 else Vector3.FORWARD
		# wish_dir 指向墙内（ParkourController 据此持续攀岩与横向微调），绝不朝外触发松手下墙。
		fighter.wish_dir = to_op if to_op.dot(into) > 0.45 else into
	else:
		fighter.wish_dir = Vector3.ZERO

func _request_jump() -> bool:
	if fighter == null or not is_instance_valid(fighter):
		return false
	if fighter.hitstun_timer > 0.0 or fighter.overload_timer > 0.0 or fighter.jumps_left <= 0 or _clock < _jump_at:
		return false
	if fighter.state_name not in ["idle", "run", "jump", "hit"]:
		return false
	var pk := fighter.get("parkour") as Node
	fighter._virtual_jump_pending = true
	if pk == null or not is_instance_valid(pk) or not bool(pk.call("is_busy")):
		fighter._buffer_action("jump", Vector3.ZERO)
	_jump_at = _clock + 0.7
	return true

func _tick_stuck_and_jump(delta: float, busy: bool) -> void:
	if busy or not _want_moving or not fighter.is_on_floor() or pause_timer > 0.0 or slide_timer > 0.0:
		_stuck_timer = 0.0
		return
	if _stuck_timer <= 0.0:
		_stuck_pos = fighter.global_position
	_stuck_timer += delta
	if _stuck_timer < 0.45:
		return
	_stuck_timer = 0.0
	var offset := fighter.global_position - _stuck_pos
	if Vector2(offset.x, offset.z).length() >= 0.6 or _clash_active():
		return
	# 只有实测无进展才尝试换边，避免站桩施法、原地连招或被击飞后误判。
	if _dist_flat < REACH_LIGHT and _obstacle_strafe_timer <= 0.0 and _dist <= REACH_LIGHT:
		return
	_pickup_target = null
	_pickup_scan_at = _clock + 1.5
	_obstacle_strafe_timer = 0.0
	strafe_dir = -strafe_dir
	_begin_obstacle_strafe({})
	if not _enemy_closed_barrier_active():
		_request_jump()

func _high_target() -> bool:
	return _op.global_position.y - fighter.global_position.y > 1.8 and (_op.is_on_floor() or _op.state_name in ["climb", "mantle"])

# 只追稳固高台，不追普通跳跃的瞬时高度。输入走控制器的跳跃缓冲和空闪配额。
func _pursue_height() -> void:
	if fighter.overload_timer > 0.0 or fighter.state_name not in ["idle", "run", "jump"]:
		return
	var rise := _op.global_position.y - fighter.global_position.y
	if fighter.is_on_floor():
		if rise > 1.8 and _request_jump():
			_jump_at = _clock + 0.28
		return
	if difficulty < 2 or fighter.state_name != "jump" or not _op.is_on_floor():
		return
	if rise > 0.85 and fighter.velocity.y <= 1.2 and fighter.velocity.y >= -4.0 and fighter.jumps_left > 0:
		_request_jump()
	elif rise >= -1.5 and rise <= 0.85 and _dist_flat > 4.5 and fighter.air_dashes_left > 0 \
			and _dodge_lock <= 0.0 and not _cornered() and _dash_path_clear(_dir):
		if fighter.try_dodge(_dir):
			_dodge_lock = DODGE_LOCK[difficulty]
			fighter.wish_dir = Vector3.ZERO

# 只锁定一次目标，保持当前朝向，风柱自动起跳后立即恢复常规移动。
func _try_pad_escape(delta: float, recovered: bool) -> bool:
	if not fighter.is_on_floor() or fighter.velocity.y > 0.0 or _clock >= _pad_until \
			or (is_instance_valid(_escape_pad) and (_escape_pad.is_queued_for_deletion() or not _escape_pad.is_inside_tree())):
		_escape_pad = null
	if not is_instance_valid(_escape_pad):
		if _clock < _pad_ready_at or not fighter.is_on_floor() or fighter.velocity.y > 0.0:
			return false
		if not is_instance_valid(fighter.arena_ref):
			return false
		var builder := fighter.arena_ref.get("arena_builder") as ArenaBuilder
		if not is_instance_valid(builder):
			return false
		var pos := fighter.global_position
		var low_recovery := recovered and fighter.hp < fighter.max_hp * 0.35
		var pursue := _high_target() and _dist_flat > 5.5
		if not low_recovery and not pursue and Vector2(pos.x, pos.z).length() <= _arena_radius() - 3.5:
			return false
		if _clash_active() or _opponent_domain_active() or _opponent_execute():
			return false
		var best_sq := 9.0 * 9.0 if pursue else 6.5 * 6.5
		for pad in builder.get_updraft_pads():
			if not is_instance_valid(pad) or pad.is_queued_for_deletion() or not pad.is_inside_tree():
				continue
			var offset := pad.global_position - pos
			var dist_sq := offset.length_squared()
			if pursue and (offset.dot(_dir) < 0.5 or sqrt(dist_sq) + pad.global_position.distance_to(_op.global_position) > _dist + 3.5):
				continue
			if absf(offset.y) <= 1.0 and dist_sq <= best_sq:
				best_sq = dist_sq
				_escape_pad = pad
		if not is_instance_valid(_escape_pad):
			return false
		_pad_ready_at = _clock + 4.5
		_pad_until = _clock + (1.35 if pursue else 1.0)
		combo_left = 0
		slide_timer = 0.0
		move_mode = "approach"
	elif _clash_active() or _opponent_domain_active() or _opponent_execute():
		_escape_pad = null
		return false

	var direction := _escape_pad.global_position - fighter.global_position
	direction.y = 0.0
	if direction.length_squared() < 0.25:
		_escape_pad = null
		return false
	var speed := fighter.move_speed * SPEED_MUL[difficulty]
	if fighter.overload_timer > 0.0:
		speed *= 0.32
	var target := direction.normalized() * speed
	fighter.wish_dir = direction.normalized()
	var blend := minf(1.0, delta * 14.0)
	fighter.velocity.x = lerpf(fighter.velocity.x, target.x, blend)
	fighter.velocity.z = lerpf(fighter.velocity.z, target.z, blend)
	_play("Run", 0.12, 1.3 * speed / maxf(fighter.move_speed, 1.0))
	return true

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

## 困难及以上：第三拳命中（对手重度硬直）后直接取消成技能；炼狱及以上允许截断第 4 拳直接取消
func _special_cancel() -> bool:
	if fighter.attack_step != 3 or (combo_left > 0 and difficulty < 3) or _dist > 4.6:
		return false
	match style:
		STYLE_CLAUDE:
			if _can_cast("R") and _claude_r_in_reach():
				return _cast("R")
		STYLE_WHALE, STYLE_GEMINI:
			if _can_cast("Q"):
				return _cast("Q", _aim_at_opponent(_q_speed))
		STYLE_CHATGPT:
			# 白龙娘 Q 为高伤追踪龙弹优先收尾；Q 冷却时可用龙翼突进 E 追击落点
			if _can_cast("Q"):
				return _cast("Q", _aim_at_opponent(_q_speed))
			if _can_cast("E") and _dist_flat >= 2.2 and _dist_flat <= 9.0:
				return _cast("E", _aim_flat())
	return false

## 宗师及以上：对手闪避 invuln_timer <= 0.14 时，预判其闪避落点甩 Q/E 抓落地
func _try_punish_dodge_end() -> bool:
	if difficulty < DIFF_MASTER or _op == null or not is_instance_valid(_op):
		return false
	if _op.state_name != "dodge" or _op.invuln_timer > 0.14:
		return false
	var my_st: String = fighter.state_name
	if fighter.hitstun_timer > 0.0 or fighter.silence_timer > 0.0 or my_st in ["dodge", "cast"]:
		return false
	if my_st == "attack" and not fighter.attack_hit_done:
		return false
	if _dist_flat < 0.8 or _dist_flat > 23.0:
		return false

	# 闪避剩余位移的平均速度约为当前速度的 0.75 倍，预估落点比瞄当前位置更能抓住收招
	var remain: float = clampf(minf(_op.state_timer, _op.invuln_timer), 0.0, 0.32)
	var flat_vel := Vector3(_op.velocity.x, 0.0, _op.velocity.z)
	var landing: Vector3 = _op.global_position + flat_vel * remain * 0.75 + Vector3(0.0, 1.0, 0.0)
	var from: Vector3 = fighter.global_position + Vector3(0.0, 1.1, 0.0)

	var order: Array[String] = ["E", "Q"] if _dist_flat >= 6.0 else ["Q", "E"]
	for slot in order:
		if slot == "E":
			if _mobility_e or not _can_cast("E"):
				continue
			if _dist_flat < _e_range.x or _dist_flat > _e_range.y:
				continue
		elif not _can_cast("Q"):
			continue
		if _cast(slot, (landing - from).normalized()):
			return true
	return false

## 宗师及以上残血斩杀判定：对手 HP < 28%
func _opponent_execute() -> bool:
	return difficulty >= DIFF_MASTER and _op != null and is_instance_valid(_op) and _op.max_hp > 0.0 and _op.hp < _op.max_hp * 0.28

## 残血斩杀：贴身连段 + 技能全速压制，不捡球绕路、不后撤
func _think_execute() -> void:
	if fighter.silence_timer > 0.0:
		if _dist_flat < 3.9:
			_start_combo(mini(COMBO_MAX[difficulty], _combo_cap))
		return
	if _dist_flat < 3.7 and absf(_op.global_position.y - fighter.global_position.y) < 1.8:
		_start_combo(mini(COMBO_MAX[difficulty], _combo_cap))
		return
	if not _mobility_e and _can_cast("E") and _dist_flat >= _e_range.x and _dist_flat <= _e_range.y:
		if _cast("E", _aim_at_opponent(_e_speed)):
			return
	if _can_cast("Q") and _dist_flat < 22.0:
		if _cast("Q", _aim_at_opponent(_q_speed)):
			return
	if _dist_flat < 4.5:
		_start_combo(mini(COMBO_MAX[difficulty], _combo_cap))

# ═══════════════════════ 决策 ═══════════════════════
func _decide() -> void:
	# —— 领域对抗 · 阵法对顶（最高优先）：对手开领域且自己 F 就绪时按难度掷骰对顶 ——
	var clashing := difficulty >= 2 and _clash_active()
	if not clashing and _domain_affects_me(fighter.arena_ref):
		if not _domain_roll_done:
			if difficulty >= 2 and (fighter.ult < 100.0 or not _can_cast("F")):
				_domain_kite_timer = 0.32
			_domain_roll_done = true
			_domain_roll_pass = randf() < DOMAIN_COUNTER[difficulty]
		if _domain_kite_timer > 0.0 and not _opponent_execute() and not _can_cast("F") and not _enemy_closed_barrier_active():
			return
		if _domain_roll_pass and _can_cast("F"):
			_ult_wait = 0.0
			if _cast("F"):
				return
	else:
		_domain_roll_done = false
		_domain_roll_pass = false
		_domain_kite_timer = 0.0

	if not clashing and _try_ultimate():
		return
	if _opponent_execute() and not _giant_far_engage():
		_think_execute()
		return
	if _try_detonate_cooling_core():
		return
	if fighter.silence_timer > 0.0:
		_think_silenced()
		return
	if not clashing and _giant_far_engage():
		_think_giant_far()
		return
	# 每次常规决策只额外尝试一次对空，未出手则沿用角色策略。
	if (not clashing and difficulty >= DIFF_MASTER and _dist_flat >= 7.0 and _dist_flat <= 18.0
			and _op.global_position.y - fighter.global_position.y > 2.8 and not _op.is_on_floor()
			and _can_cast("Q") and randf() < 0.20):
		if _cast("Q", _aim_at_opponent(_q_speed)):
			return
	match style:
		STYLE_WHALE:
			_think_whale()
		STYLE_CLAUDE:
			_think_claude()
		STYLE_CHATGPT:
			_think_chatgpt()
		STYLE_GEMINI:
			_think_gemini()
		_:
			_think_melee_and_space()

## v0.8：对手贴近存活散热核心且自身在安全距离外时，用 Q 瞄准核心中心引爆
func _try_detonate_cooling_core() -> bool:
	if difficulty < 1 or _op == null or not is_instance_valid(_op) or not _can_cast("Q"):
		return false
	var arena: Node = fighter.get("arena_ref") as Node
	var builder: Node = arena.get("arena_builder") as Node if (arena != null and is_instance_valid(arena)) else null
	if builder == null or not is_instance_valid(builder) or not builder.has_method("get_destructibles"):
		return false
	for d in builder.call("get_destructibles"):
		if not is_instance_valid(d) or not (d is StaticBody3D) or d.is_queued_for_deletion() or not d.is_inside_tree() \
				or String(d.get("prop_kind")) != "cooling_core" or bool(d.get("is_broken")):
			continue
		var cp: Vector3 = (d as Node3D).global_position
		if not cp.is_finite() or cp.distance_to(_op.global_position) >= 6.5 or cp.distance_to(fighter.global_position) <= 7.4:
			continue
		# 爆炸有友伤。沿用 ArenaMain 的 3D 爆炸半径，队友在范围内不主动引爆。
		var ally_at_risk := false
		if GameState.match_format == GameState.MatchFormat.TEAM_2V2 and arena.has_method("get_fighters"):
			for ally in arena.get_fighters():
				if is_instance_valid(ally) and _live_other(ally) and ally.team_id == fighter.team_id and cp.distance_to(ally.global_position) <= 7.2:
					ally_at_risk = true
					break
		var aim := cp + Vector3.UP * 0.20 - fighter.global_position
		if not ally_at_risk and _cast("Q", aim.normalized(), d as StaticBody3D):
			return true
	return false

## v0.3：全员 F 均为【领域展开】（自身为中心），无需预判瞄准
func _try_ultimate() -> bool:
	if not _can_cast("F"):
		_ult_wait = 0.0
		return false
	# 对手已开领域时，F 一律交给「阵法对顶」掷骰裁决，不在这里抢开
	if _opponent_domain_active():
		_ult_wait = 0.0
		return false
	if _expect_domain():
		return false
	var locked: bool = _opponent_locked()
	if locked or style == STYLE_CHATGPT or style == STYLE_GEMINI or _ult_wait >= ULT_PATIENCE[difficulty]:
		_ult_wait = 0.0
		return _cast("F")
	_ult_wait += THINK_INTERVAL[difficulty]
	return false

## 被封禁：只能靠体术周旋
func _think_silenced() -> void:
	if _dist_flat < 3.6 and randf() < 0.6:
		_start_combo(randi_range(1, 2))
		return
	if _dist_flat < 5.0 and difficulty >= 1 and randf() < 0.45:
		_start_backslide()

## 小鲸鲸 v0.3：中远距水弹风筝 + E 巨鲸冲击抓硬直/中距压制
func _think_whale() -> void:
	var rate: float = SKILL_RATE[difficulty]
	# 1) E 巨鲸冲击（4m~22m）：对手硬直/收招/施法时高意愿抓死，平时中距压制
	if _can_cast("E") and _dist_flat > _e_range.x and _dist_flat < _e_range.y:
		var p: float = (0.9 if _opponent_locked() or _opponent_recovering() else 0.45) * rate
		if randf() < p and _cast("E", _aim_at_opponent(_e_speed)):
			return
	# 2) 中远距思维水弹
	if _can_cast("Q") and _dist_flat > 4.2 and _dist_flat < 24.0 and randf() < 0.80 * rate:
		_cast("Q", _aim_at_opponent(_q_speed))
		return
	# 3) 深海漩涡：把跑远 / 起跳的对手拽回来（贴脸放等于白给）
	if _can_cast("R") and _dist_flat > 5.0 and _dist_flat < 18.0 and randf() < 0.55 * rate:
		_cast("R")
		return
	# 4) 被贴脸：水弹贴脸三连 / 短体术 / 拉开
	if _dist_flat < 3.2:
		if _can_cast("Q") and randf() < 0.55 * rate and _cast("Q", _aim_at_opponent(_q_speed)):
			return
		if randf() < 0.6:
			_start_combo(randi_range(1, 3))
			return
		if randf() < 0.5:
			_start_backslide()

## R 在 0.20s 前摇后按三维球判定。先排除高台隔层、无敌和正被击退出圈的目标。
func _claude_r_in_reach() -> bool:
	const RELEASE := 0.20
	var radius := float(_tactics.get("r_radius", 0.0))
	if _op.invuln_timer > RELEASE or _dist >= radius - 0.7:
		return false
	var predicted := _op.global_position + _op.velocity * RELEASE
	return fighter.global_position.distance_squared_to(predicted) < radius * radius

func _think_claude() -> void:
	var rate: float = SKILL_RATE[difficulty]
	# 沉默只取最长剩余时间。已有充足控制时先用短 CD 的 Q 施压，R 留给下一次近身。
	if difficulty >= 1 and _op.silence_timer > 0.35 and _op.invuln_timer <= 0.18 \
			and _dist > REACH_LIGHT and _dist < 22.0 and _can_cast("Q") and randf() < rate:
		if _cast("Q", _aim_at_opponent(_q_speed)):
			return
	# 1) E 封禁制裁（4m~16m）：对手收招/施法时高意愿打断，平时中距压制
	if _can_cast("E") and _dist_flat > _e_range.x and _dist_flat < _e_range.y and _op.invuln_timer <= 0.22:
		var p: float = (0.92 if _opponent_recovering() or _opponent_locked() else 0.38) * rate
		if randf() < p and _cast("E", _aim_at_opponent(_e_speed)):
			return
	# 2) 对手贴脸 / 硬直时接「拒绝请求」震开（判定半径 9.5m）
	if _can_cast("R") and _claude_r_in_reach():
		var closing: float = -_op.velocity.dot(_dir)
		var danger: bool = _op.state_name == "attack" or closing > 3.5
		var p2: float = (0.9 if _op.hitstun_timer > 0.05 or danger else 0.38) * rate
		if randf() < p2 and _cast("R"):
			return
	# 3) 中远距书页刃
	if _can_cast("Q") and _dist_flat > 3.8 and _dist_flat < 22.0 and randf() < 0.62 * rate:
		_cast("Q", _aim_at_opponent(_q_speed))
		return
	# 4) 抓对手收招硬直 → 体术惩罚
	if _dist_flat < 4.0 and _opponent_recovering():
		_start_combo(3)

## 白龙娘：游击压制 —— 多模态环起手 → 龙翼突进贴身 → 4 连击（保持原有逻辑）
func _think_chatgpt() -> void:
	var rate: float = SKILL_RATE[difficulty]
	# E 为约 5.5m 的无敌位移。跨层时优先跑酷，不消耗突进。
	var locked: bool = _opponent_locked()
	var escape_speed: float = maxf(0.0, _op.velocity.dot(_dir))
	var reach: float = _e_range.y - minf(1.6, escape_speed * 0.32)
	var can_surge := _dist_flat >= _e_range.x and _dist_flat <= reach and _op.invuln_timer <= 0.08 \
			and absf(_op.global_position.y - fighter.global_position.y) < 1.8 and _can_cast("E")
	if can_surge and locked and randf() < 0.92 * rate:
		if _cast("E", _aim_flat()):
			return
	# R 持续 5 秒，提前布环，贴身时优先连击。
	if _can_cast("R") and fighter.orbit_timer <= 0.0 and _dist_flat >= 3.6 and _dist_flat < 20.0 and randf() < 0.92 * rate:
		if _cast("R"):
			return
	if can_surge and not locked and randf() < 0.85 * rate:
		if _cast("E", _aim_flat()):
			return
	# 3) 贴身追击
	if _dist_flat < 3.9 and randf() < 0.90:
		_start_combo(4 if difficulty >= 1 else randi_range(2, 3))
		return
	# 4) 中远距追踪弹
	if _can_cast("Q") and _dist_flat >= 3.2 and _dist_flat < 22.0 and randf() < 0.72 * rate:
		_cast("Q", _aim_at_opponent(_q_speed))
		return
	_think_melee_and_space()

## Gemini v0.3：Q 紫星五连射 + E 超新星群中距爆发 + R 四角星雨封走位
func _think_gemini() -> void:
	var rate: float = SKILL_RATE[difficulty]
	# 超大开放场：用追踪弹覆盖重新接敌的 13~20m，给高位展开的 E 留出收束距离。
	var giant_open := GameState.is_giant_radius(_arena_radius()) and not GameState.is_closed_domain()
	var e_min := 7.0 if giant_open else _e_range.x
	var e_max := 20.0 if giant_open else _e_range.y
	if _can_cast("E") and _dist_flat > e_min and _dist_flat < e_max:
		var p: float = (0.88 if _opponent_locked() else 0.5) * rate
		if randf() < p and _cast("E", _aim_at_opponent(_e_speed)):
			return
	# 2) 紫星连射：越近扇形越集中，命中越多
	var q_max := 18.5 if giant_open else 13.0
	if _can_cast("Q") and _dist_flat > 1.4 and _dist_flat < q_max and randf() < 0.82 * rate:
		_cast("Q", _aim_at_opponent(_q_speed))
		return
	# 3) 四角星雨：对手被控 / 站桩 / 远距离时封走位
	if _can_cast("R") and _dist_flat > 4.0 and randf() < (0.75 if _opponent_locked() else 0.45) * rate:
		_cast("R")
		return
	# 4) 贴身短连段
	if _dist_flat < 3.4 and randf() < 0.75:
		_start_combo(randi_range(2, 3))
		return
	_think_melee_and_space()

## 超大场（arena_r > 40m）远距（>24m）判定
func _giant_far_engage() -> bool:
	return GameState.is_giant_radius(_arena_radius()) and _dist_flat > 24.0

## 超大场追击时穿插预判 Q，优先用位移拉近距离。
func _think_giant_far() -> void:
	pause_timer = 0.0
	if _dist_flat > 8.0:
		combo_left = 0
	if move_mode != "slide":
		move_mode = "approach"
	var rate: float = SKILL_RATE[difficulty]
	# 白龙娘 E 龙翼突进为前冲位移（约 5~7m），超大场远距直接用来缩短间距。
	if _mobility_e and difficulty >= 1 and _can_cast("E") and randf() < 0.75 * rate:
		if _cast("E", _aim_flat()):
			return
	var locked := _opponent_locked()
	if locked and difficulty >= 1:
		if not _mobility_e and _can_cast("E") and _dist_flat <= _e_range.y * 1.15:
			if _cast("E", _aim_at_opponent(_e_speed)):
				return
	if _dist_flat <= 48.0 and _clock >= _giant_q_at and _can_cast("Q"):
		if randf() < (0.75 if locked else 0.22) * rate:
			if _cast("Q", _aim_at_opponent(_q_speed)):
				_giant_q_at = _clock + 2.8

## 通用：近身起体术连段，否则交给距离带走位
func _think_melee_and_space() -> void:
	# 身处敌方「算力碾压」开放领域（仍在圈内受 debuff）：避免近战连段，交给走位拉距离等待领域结束；封闭结界逃不掉则反打。
	if _enemy_domain_id() == STYLE_CHATGPT and not _enemy_closed_barrier_active():
		return
	if _dist_flat < REACH_LIGHT + ENGAGE_MARGIN + 0.5 and absf(_op.global_position.y - fighter.global_position.y) < 1.8:
		var p: float = float(_tactics.get("melee_drive", 0.6)) * (0.75 if difficulty == 0 else 1.0)
		# 对顶期间（clash）地狱难度抢攻压制，近身意愿拉满
		if _clash_active() and difficulty >= 2:
			p = 1.0
		if fighter.hp < fighter.max_hp * 0.3:
			p += 0.15
		if randf() < p:
			var hi: int = mini(COMBO_MAX[difficulty], _combo_cap)
			var lo: int = mini(COMBO_MIN[difficulty], hi)
			_start_combo(randi_range(lo, hi))
			return
	# 简单难度偶尔发呆，给新手留破绽
	if difficulty == 0 and randf() < 0.20:
		pause_timer = randf_range(0.45, 0.9)

# ═══════════════════════ 移动 ═══════════════════════
func _spread_from_ally(want: Vector3) -> Vector3:
	if GameState.match_format != GameState.MatchFormat.TEAM_2V2 or not fighter.arena_ref.has_method("get_fighters"):
		return want
	for cand in fighter.arena_ref.get_fighters():
		var ally := cand as FighterController
		if not _live_other(ally) or ally.team_id != fighter.team_id:
			continue
		var gap := fighter.global_position - ally.global_position
		if gap.length_squared() >= 2.25:
			return want
		var lateral := gap.dot(_side)
		if absf(lateral) < 0.01:
			lateral = 1.0 if fighter.fighter_slot > ally.fighter_slot else -1.0
		return want + _side * signf(lateral) * want.length() * 0.28 * (1.0 - gap.length() / 1.5)
	return want

func _apply_movement(delta: float, busy: bool, evac_dir: Vector3 = Vector3.ZERO) -> void:
	if busy:
		_want_moving = false
		fighter.wish_dir = Vector3.ZERO
		return
	var spd: float = fighter.move_speed * SPEED_MUL[difficulty]
	if fighter.overload_timer > 0.0:
		spd *= 0.32
	var accel: float = 10.0
	var want: Vector3 = Vector3.ZERO
	var anim: String = "Idle"

	var enemy_domain: String = _enemy_domain_id()
	var closed_inside: bool = _enemy_closed_barrier_active()

	var executing: bool = _opponent_execute()
	if _high_target() and _dist_flat < 10.5:
		_pursuit_until = _clock + 0.65
	var pursuing := _clock < _pursuit_until and not closed_inside and evac_dir.is_zero_approx() \
			and slide_timer <= 0.0 and not _clash_active() and not _holding_open_edge() and _dist_flat < 12.0
	var spacing := (difficulty >= 3 and enemy_domain != "" and fighter.domain_buff_id == ""
			and fighter.ult < 100.0 and not _clash_active() and not closed_inside)
	var press := spacing and (_op.hp < _op.max_hp * 0.28 or fighter.hp * _op.max_hp > _op.hp * fighter.max_hp)
	var pk: Node3D = null
	if (not pursuing and not executing and not press and move_mode != "slide" and slide_timer <= 0.0
			and combo_left <= 0 and pause_timer <= 0.0 and (difficulty >= 2 or enemy_domain != STYLE_WHALE)):
		pk = _find_needed_pickup()
	if not evac_dir.is_zero_approx():
		want = evac_dir * spd
		accel = 20.0
		move_mode = "retreat"
		anim = "Run"
	elif _obstacle_strafe_timer > 0.0 and not pursuing:
		# 残血追杀也不能隔墙顶住。绕行一路保持同侧，恢复射界后由 _has_attack_lane 解锁。
		want = (_side * _obstacle_strafe_side * 0.85 + _dir * 0.25).normalized() * spd
		accel = 18.0
		anim = "Run"
	elif pursuing:
		# 高台下先靠近可攀爬面，避免距离带把角色推出抓边范围。
		want = (_dir + _side * strafe_dir * 0.12).normalized() * spd
		if _dist_flat < FACE_HUG:
			want = _side * strafe_dir * spd
		anim = "Run"
	elif _expect_domain() and not _cornered() and _dist_flat < 9.0 and combo_left <= 0 and slide_timer <= 0.0:
		want = (-_dir + _side * strafe_dir * 0.45).normalized() * spd
		anim = "Run"
	elif executing:
		slide_timer = 0.0
		move_mode = "approach"
		pause_timer = 0.0
		want = (_dir + _side * strafe_dir * 0.12).normalized() * spd
		accel = 24.0
		anim = "Run"
	elif not spacing and not closed_inside and _domain_kite_timer > 0.0 and enemy_domain != "" and not _clash_active() and move_mode != "slide" and combo_left <= 0:
		var retreat := _center_dir() if _cornered() else -_dir
		var pace := 0.45 if enemy_domain == STYLE_WHALE else 0.85
		want = (retreat * 0.65 + _side * strafe_dir).normalized() * spd * pace
		anim = "Run"
	elif pk != null:
		var to_pk: Vector3 = pk.global_position - fighter.global_position
		to_pk.y = 0.0
		if _dist_flat < FACE_HUG:
			want = (-_dir + _side * strafe_dir * 0.8).normalized() * spd * 0.9
		elif to_pk.length_squared() > 0.04:
			want = to_pk.normalized() * spd
		else:
			want = Vector3.ZERO
		anim = "Run"
	elif move_mode == "slide":
		if slide_timer <= 0.0:
			_finish_slide()
			return
		want = slide_dir * spd * 1.55
		accel = 24.0
		anim = "Dodge"
	elif combo_left > 0:
		want = (_dir + _side * strafe_dir * 0.12).normalized() * spd
		anim = "Run"
	elif pause_timer > 0.0 and not _giant_far_engage():
		want = Vector3.ZERO
	else:
		var bmin: float = _spacing.x
		var bmax: float = _spacing.y
		var weave := 0.0
		if _mirroring_player() and enemy_domain == "" and fighter.domain_buff_id == "":
			var offset := _spacing_offset + _opening_counter_spacing_delta()
			bmin += offset
			bmax += offset
			weave = _opening_counter_strafe_boost()
		if closed_inside:
			# 封闭结界内：无处可逃也不顶结界墙，主动向对手压进或贴身游斗反打。
			if _dist_flat > bmin + 1.5:
				want = (_dir + _side * strafe_dir * 0.22).normalized() * spd
			else:
				want = (_side * strafe_dir * 0.75 + _dir * clampf((_dist_flat - bmin) * 0.45, -0.35, 0.5)).normalized() * spd * 0.9
			accel = 14.0
		# 对顶期间（clash）：地狱难度放弃距离带，直接抢攻推线压制
		elif _clash_active() and difficulty >= 2:
			want = (_dir + _side * strafe_dir * 0.15).normalized() * spd
		elif spacing:
			# 血量占优或可收尾时斜向压进，否则在中距游走，受逼近才侧闪。
			var lateral := _side * strafe_dir
			if press:
				want = (_dir + lateral * 0.35).normalized() * spd
			else:
				var gap := maxf(7.0, bmin)
				var steer := lateral + _dir * clampf((_dist_flat - gap) * 0.45, -0.85, 1.0)
				if _cornered() and steer.dot(_center_dir()) < 0.0:
					steer = _center_dir() + lateral * 0.65
				if _dist_flat < 5.5 and _clock >= _domain_dodge_at and _dodge_lock <= 0.0 and -_op.velocity.dot(_dir) > 2.5:
					if fighter.try_dodge(steer.normalized()):
						_domain_dodge_at = _clock + 1.8
						_dodge_lock = DODGE_LOCK[difficulty]
						return
				want = steer.normalized() * spd * (0.45 if enemy_domain == STYLE_WHALE else 0.85)
		elif enemy_domain == STYLE_CHATGPT and _dist_flat < 9.0:
			# 身处敌方「算力碾压」：拉大距离避开近战连段，等待领域结束
			var away2: Vector3 = _center_dir() if _cornered() else -_dir
			want = (away2 + _side * strafe_dir * 0.45).normalized() * spd
		elif enemy_domain == STYLE_WHALE and not closed_inside:
			# 身处敌方「按量计费」：减少无意义乱跑绕圈（省血省蓝），稳守中距带
			var mid2: float = (bmin + bmax) * 0.5
			var radial2: float = clampf((_dist_flat - mid2) * 0.6, -0.8, 0.8)
			want = (_side * strafe_dir * 0.3 + _dir * radial2).normalized() * spd * 0.8
		elif _giant_far_engage():
			# 超大场 >24m 且未去捡晶石：果断直线拉近距离，减少横向蛇形导致的推进效率损失。
			want = (_dir + _side * strafe_dir * 0.12).normalized() * spd
			accel = 16.0
		elif _dist_flat > bmax:
			want = (_dir + _side * strafe_dir * (0.28 + weave)).normalized() * spd
		elif _dist_flat < bmin:
			var away: Vector3 = -_dir
			want = (away + _side * strafe_dir * (0.65 + weave)).normalized() * spd
		else:
			var mid: float = (bmin + bmax) * 0.5
			var radial: float = clampf((_dist_flat - mid) * 0.45, -0.6, 0.6)
			want = (_side * strafe_dir * (1.0 + weave) + _dir * radial).normalized() * spd * 0.85
		anim = "Run"
		# 绝不贴到对手身上（防卡死）
		if _dist_flat < FACE_HUG:
			want = (-_dir + _side * strafe_dir * 0.8).normalized() * spd * 0.9

	if want.length_squared() > 0.01 and not _clash_active():
		var want_len := want.length()
		if evac_dir.length_squared() > 0.001:
			want = evac_dir.normalized() * want_len
		else:
			if slide_timer <= 0.0:
				want = _spread_from_ally(want)
			want = _steer_off_wall(_avoid_closed_wall(want).normalized()) * want_len
			want = _guard_open_edge(want)
	if not want.is_finite():
		want = Vector3.ZERO
	_want_moving = want.length_squared() > 0.04
	fighter.velocity.x = lerpf(fighter.velocity.x, want.x, minf(1.0, delta * accel))
	fighter.velocity.z = lerpf(fighter.velocity.z, want.z, minf(1.0, delta * accel))
	# 写入 wish_dir 让 ParkourController 能探测可攀爬高台（立体舞台/超大场寻路追人）；逃逸/滑步/停滞时不抓墙。
	if (fighter.is_on_floor() or pursuing) and _want_moving and slide_timer <= 0.0 and evac_dir.length_squared() <= 0.001:
		var wflat := Vector3(want.x, 0.0, want.z)
		fighter.wish_dir = wflat.normalized() if wflat.length_squared() > 0.001 else Vector3.ZERO
	else:
		fighter.wish_dir = Vector3.ZERO
	if pursuing and _want_moving:
		_pursue_height()
	if fighter.is_on_floor():
		if anim == "Idle":
			_play("Idle", 0.14, 1.0)
		elif anim == "Dodge":
			_play("Dodge", 0.06, 1.2)
		else:
			_play("Run", 0.12, 1.3 * spd / maxf(fighter.move_speed, 1.0))

func _needs_pickup(kind: String) -> bool:
	match kind:
		"hp": return fighter.hp < fighter.max_hp * 0.58
		"mp": return fighter.mp < 38.0
		"ult": return fighter.ult < 95.0
	return false

func _pickup_in_range(p: StageProps.EnergyPickup) -> bool:
	if not is_instance_valid(p) or p.is_queued_for_deletion() or not p.is_visible_in_tree() or not _needs_pickup(p.kind):
		return false
	var offset := p.global_position - fighter.global_position
	return absf(offset.y) <= 2.0 and Vector2(offset.x, offset.z).length_squared() <= 14.0 * 14.0

## 困难以上只缓存最近目标，空扫描也限频。两次扫描间仍检查目标是否已被抢走。
func _seek_pickup() -> Node3D:
	if _dist_flat < 4.0 or _clash_active():
		return null
	if _clock < _pickup_scan_at:
		return _pickup_target if _pickup_in_range(_pickup_target) else null
	_pickup_scan_at = _clock + 0.35
	_pickup_target = null
	if not (_needs_pickup("hp") or _needs_pickup("mp") or _needs_pickup("ult")):
		return null
	var arena := fighter.arena_ref if is_instance_valid(fighter.arena_ref) else fighter.get_parent()
	if not is_instance_valid(arena) or not arena.is_inside_tree():
		return null
	var nearest := INF
	for node in arena.get_tree().get_nodes_in_group("pickup"):
		var orb := node as StageProps.EnergyPickup
		if not _pickup_in_range(orb) or not arena.is_ancestor_of(orb):
			continue
		var d := fighter.global_position.distance_squared_to(orb.global_position)
		if d < nearest:
			nearest = d
			_pickup_target = orb
	return _pickup_target

## 超大场远距（arena_r > 40m 且 >24m）：放宽晶石需求阈值并扩大到 26m 顺路半径，只拿不会大幅偏离对手路线的晶石。
func _pickup_giant_far_ok(p: Node3D) -> bool:
	if p == null or not is_instance_valid(p) or p.is_queued_for_deletion() or not p.is_visible_in_tree():
		return false
	var me := fighter.global_position
	var pp := p.global_position
	var flat_d := Vector2(pp.x - me.x, pp.z - me.z).length()
	if flat_d > 26.0 or absf(pp.y - me.y) > 4.5:
		return false
	var k := String(p.get("kind"))
	var need: bool = ((k == "hp" and fighter.hp < fighter.max_hp * 0.82)
		or (k == "mp" and fighter.mp < fighter.max_mp * 0.70)
		or (k == "ult" and fighter.ult < fighter.max_ult * 0.96))
	if not need:
		return false
	if _op != null and is_instance_valid(_op):
		var op_d := Vector2(pp.x - _op.global_position.x, pp.z - _op.global_position.z).length()
		var detour := (flat_d + op_d) - _dist_flat
		if detour > 20.0:
			return false
	return true

func _seek_giant_far_pickup() -> Node3D:
	if _clash_active():
		return null
	if _clock < _pickup_scan_at:
		return _pickup_target if _pickup_giant_far_ok(_pickup_target) else null
	_pickup_scan_at = _clock + 0.35
	_pickup_target = null
	var arena := fighter.arena_ref if is_instance_valid(fighter.arena_ref) else fighter.get_parent()
	if not is_instance_valid(arena) or not arena.is_inside_tree():
		return null
	var best_score := INF
	for node in get_tree().get_nodes_in_group("pickup"):
		var p := node as Node3D
		if not _pickup_giant_far_ok(p) or not arena.is_ancestor_of(p):
			continue
		var me := fighter.global_position
		var pp := p.global_position
		var flat_d := Vector2(pp.x - me.x, pp.z - me.z).length()
		var op_d := Vector2(pp.x - _op.global_position.x, pp.z - _op.global_position.z).length() if (_op != null and is_instance_valid(_op)) else flat_d
		var detour: float = maxf(0.0, (flat_d + op_d) - _dist_flat)
		var score := detour * 1.4 + flat_d * 0.6
		if score < best_score:
			best_score = score
			_pickup_target = p
	return _pickup_target

## 新手不抢球，标准保留原有的 8 米范围与资源阈值；超大场远距改用顺路晶石搜索。
func _find_needed_pickup() -> Node3D:
	if difficulty <= 0 or not is_inside_tree():
		return null
	if _giant_far_engage():
		return _seek_giant_far_pickup()
	if difficulty >= 2:
		return _seek_pickup()
	var me: Vector3 = fighter.global_position
	var best: Node3D = null
	var best_d: float = 8.0
	for n in get_tree().get_nodes_in_group("pickup"):
		var p: Node3D = n as Node3D
		if p == null or not is_instance_valid(p):
			continue
		var d: float = Vector2(p.global_position.x - me.x, p.global_position.z - me.z).length()
		var k: String = String(p.get("kind"))
		if d <= best_d and absf(p.global_position.y - me.y) <= 2.0 and ((k == "hp" and fighter.hp < fighter.max_hp * 0.72) or (k == "mp" and fighter.mp < fighter.max_mp * 0.55) or (k == "ult" and fighter.ult < fighter.max_ult * 0.90)):
			best = p
			best_d = d
	return best

## 急停：速度清零 + 刹车尘环 + 短暂停顿
func _finish_slide() -> void:
	fighter.velocity.x = 0.0
	fighter.velocity.z = 0.0
	move_mode = "approach"
	pause_timer = maxf(pause_timer, randf_range(0.10, 0.22))
	_spawn_dust()
	_play("Idle", 0.08, 1.0)

# ═══════════════════════ 魔王光环 / 镜影习惯反制 ═══════════════════════
## 重复 setup 和训练切档都按原始值恢复，保留当前血量比例，不回血也不叠属性。
func _sync_boss_stats() -> void:
	if not is_instance_valid(fighter) or not fighter.is_ai or fighter.max_hp <= 0.0:
		return
	var enabled := difficulty == DIFF_BOSS
	if fighter.has_meta("boss_buffed") == enabled:
		return
	var fraction := clampf(fighter.hp / fighter.max_hp, 0.0, 1.0)
	if enabled:
		fighter.set_meta("boss_buffed", Vector2(fighter.max_hp, fighter.move_speed))
		fighter.max_hp *= 1.22
		fighter.move_speed *= 1.12
	else:
		var base: Vector2 = fighter.get_meta("boss_buffed")
		fighter.remove_meta("boss_buffed")
		fighter.max_hp = base.x
		fighter.move_speed = base.y
	fighter.hp = fraction * fighter.max_hp
	fighter.hp_changed.emit(fighter.hp, fighter.max_hp)

## 魔王 Boss 光环：冷却时长缩短 15%（等价恢复速率 1/0.85），非训练模式回蓝 +20%
func _apply_boss_aura(dt: float) -> void:
	if dt <= 0.0:
		return
	var cd_rate: float = 1.0
	if fighter._is_domain_debuff_live(STYLE_CLAUDE):
		cd_rate *= 0.58
	if fighter.domain_buff_id == "gemini":
		cd_rate *= 1.60
	var extra_tick: float = dt * (1.0 / BOSS_CD_TIME_MUL - 1.0) * cd_rate
	for k in fighter.cooldowns.keys():
		var key: String = str(k)
		fighter.cooldowns[key] = maxf(0.0, float(fighter.cooldowns[key]) - extra_tick)
	if GameState.mode != GameState.GameMode.TRAINING:
		var mp_regen: float = 26.0 if fighter.domain_buff_id == "whale" else 11.5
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
		"melee": return 1.5
		"R": return -1.8
	return 0.0

func _opening_counter_strafe_boost() -> float:
	if _opening_counter_timer > 0.0 and _mirroring_player() and _opening_habit in ["Q", "E"]:
		return 0.45
	return 0.0

func _expect_domain() -> bool:
	if _domain_hp < 0.0 or not _mirroring_player() or _op.max_hp <= 0.0 or _opponent_domain_active():
		return false
	var hp_pct := 100.0 * _op.hp / _op.max_hp
	return absf(hp_pct - _domain_hp) <= 8.0 and (_op.ult >= _op.max_ult * 0.9 or (_op.state_name == "cast" and _op.cast_slot == "F"))

func _load_local_profile() -> void:
	_dodge_bias = Vector2.ZERO
	_finisher = 0
	_domain_hp = -1.0
	_spacing_offset = 0.0
	_opening_profile = {}
	if difficulty != DIFF_MIRROR or GameState.mode != GameState.GameMode.VS_AI:
		return
	var data := Habits.load_profile()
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
