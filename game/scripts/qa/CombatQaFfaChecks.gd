extends RefCounted

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const ArenaTargeting = preload("res://scripts/arena/main/ArenaTargeting.gd")
const ArenaPopups = preload("res://scripts/arena/main/ArenaPopups.gd")
const ArenaMatchFlow = preload("res://scripts/arena/main/ArenaMatchFlow.gd")
const FighterVisualPose = preload("res://scripts/fighter/modules/FighterVisualPose.gd")
const STEP: float = 1.0 / 60.0

static func _check(qa: Node, ok: bool, label: String) -> void:
	qa.call("_check", ok, label)

## 4P 混战切人（双击 Tab / 滚轮 / G）+ 鼠标自由镜头 + 镜头内软锁与技能自动锁定验收。
static func run_ffa_targeting_and_mouse_camera(qa: Node) -> void:
	var old_format: GameState.MatchFormat = GameState.match_format
	var old_mode: GameState.GameMode = GameState.mode
	var old_stage: String = GameState.selected_stage_id
	var old_slots: Array[String] = GameState.slot_chars.duplicate()
	GameState.match_format = GameState.MatchFormat.FFA_4P
	GameState.mode = GameState.GameMode.VS_AI
	GameState.selected_stage_id = "star_temple"
	GameState.slot_chars = ["whale", "claude", "chatgpt", "gemini"]
	var ffa: ArenaMain = ArenaMain.new()
	qa.get_tree().root.add_child(ffa)
	await qa.get_tree().process_frame
	_check_intro_choreography(qa, ffa)
	ffa.match_state = "fighting"
	for f: FighterController in ffa.fighters:
		f.set_physics_process(false)
	for ai: FighterAI in ffa.ai_controllers:
		ai.set_physics_process(false)

	var me: FighterController = ffa.get_local_fighter()
	var e1: FighterController = ffa.fighters[1]
	var e2: FighterController = ffa.fighters[2]
	var e3: FighterController = ffa.fighters[3]
	me.global_position = Vector3(0, 0.2, 0)
	e1.global_position = Vector3(0, 0.2, -12)   # 正北 (-Z)
	e2.global_position = Vector3(12, 0.2, 0)    # 正东 (+X)
	e3.global_position = Vector3(-12, 0.2, 0)   # 正西 (-X)
	me.opponent = e1
	me.set_lock_on(true, false)
	ffa._update_camera(0.0, true)

	# 1. 4P 混战快速双击 Tab：不能锁回同一人，必须切到其他存活对手。
	ffa.handle_local_lock_toggle(me)
	_check(qa, not me.lock_on, "4P FFA first Tab unlocks camera")
	ffa.handle_local_lock_toggle(me)
	_check(qa, me.lock_on and me.opponent != e1, "4P FFA rapid double-Tab switches to a different enemy")

	# 2. cycle_local_target 连续 3 次正向切换遍历全部 3 名对手，反向切换回到上一名。
	var visited: Dictionary = {}
	var start_opp: FighterController = me.opponent
	visited[start_opp.get_instance_id()] = true
	for _i: int in range(2):
		ffa.cycle_local_target(1)
		visited[me.opponent.get_instance_id()] = true
	_check(qa, visited.size() == 3, "4P FFA cycle_local_target visits all 3 enemies without getting stuck")
	var before_rev: FighterController = me.opponent
	ffa.cycle_local_target(-1)
	_check(qa, me.opponent != before_rev, "4P FFA reverse cycle switches target cleanly")

	# 3. 自由镜头 + 鼠标转向镜头后，技能与普攻自动软锁镜头中的对手（e2 位于正东 +X）。
	me.opponent = e1
	me.set_lock_on(true, false)
	ffa._update_camera(0.0, true)
	me.set_lock_on(false, false)
	ffa._update_camera(0.0, true)
	# 自由视角原本朝正北 (-Z，_camera_yaw=0)，鼠标右移让镜头转到朝正东 (+X，_camera_yaw=-PI/2)。
	var yaw_step: float = (PI * 0.5) / ffa.MOUSE_YAW_SENS
	ffa.apply_mouse_camera_delta(Vector2(yaw_step, -60.0))
	for _i: int in range(18):
		ffa._update_camera(STEP)
	var soft_e2: FighterController = ffa.get_soft_lock_target(me)
	_check(qa, soft_e2 == e2, "mouse panning free camera onto e2 soft-locks e2")
	_check(qa, ffa.lock_reticle.visible and not ffa._reticle_diamond.visible,
		"free camera soft-lock shows cyan inner reticle without hard-lock diamond")
	var aim_e2: Vector3 = me.get_aim_direction()
	var dir_to_e2: Vector3 = (e2.global_position - me.global_position).normalized()
	_check(qa, Vector2(aim_e2.x, aim_e2.z).normalized().dot(Vector2(dir_to_e2.x, dir_to_e2.z).normalized()) > 0.96,
		"free camera get_aim_direction auto-aims at in-camera soft-lock target e2")
	me.mp = me.max_mp
	me.cooldowns["Q"] = 0.0
	var cast_ok: bool = me.try_skill("Q")
	var facing_e2: Vector3 = -me.global_transform.basis.z
	_check(qa, cast_ok and Vector2(facing_e2.x, facing_e2.z).normalized().dot(Vector2(dir_to_e2.x, dir_to_e2.z).normalized()) > 0.95,
		"free camera try_skill auto-faces and locks onto in-camera enemy e2")
	me._refund_unfired_cast(false)
	me.state_name = "idle"
	me.state_timer = 0.0

	# 4. 自由视角转向正西 (-X) 看向 e3 后再按 Tab 锁定，直接锁定镜头中的 e3。
	ffa._last_unlock_ms = -100000
	ffa.free_cam_yaw = PI * 0.5
	ffa.cam_user_yaw = 0.0
	ffa._update_camera(0.0, true)
	_check(qa, ffa.get_soft_lock_target(me) == e3, "panning camera to e3 switches soft-lock to e3")
	ffa.handle_local_lock_toggle(me)
	_check(qa, me.lock_on and me.opponent == e3, "re-locking Tab locks onto enemy currently in camera view (e3)")

	# 5. 自由视角转向正南 (+Z，无敌人方向) 时无软锁，且技能沿镜头前向瞄准。
	me.set_lock_on(false, false)
	ffa.free_cam_yaw = PI
	ffa.cam_user_yaw = 0.0
	ffa._update_camera(0.0, true)
	_check(qa, ffa.get_soft_lock_target(me) == null and not ffa.lock_reticle.visible,
		"looking into empty direction clears soft-lock and hides reticle")
	var free_aim: Vector3 = me.get_aim_direction()
	var cam_aim: Vector3 = ffa.get_camera_aim_direction(me.global_position)
	_check(qa, free_aim.dot(cam_aim) > 0.98, "empty-view free camera aim follows camera forward direction")

	# 6. 硬锁状态下鼠标微调偏航与俯仰生效且受限，静置后平滑回中。
	me.set_lock_on(true, false)
	ffa._update_camera(0.0, true)
	ffa.apply_mouse_camera_delta(Vector2(180.0, -50.0))
	var yaw_offset: float = ffa.cam_user_yaw
	_check(qa, absf(yaw_offset) > 0.1 and absf(yaw_offset) <= ffa.LOCK_CAM_YAW_LIMIT + 0.001,
		"hard-lock mode allows bounded mouse yaw micro-orbit")
	for _i: int in range(180):
		ffa._update_camera(STEP)
	_check(qa, absf(ffa.cam_user_yaw) < absf(yaw_offset) * 0.25,
		"hard-lock mouse yaw offset eases back to center after stillness")

	_check_target_cycle(qa, ffa)
	_check_pose_profiles(qa, ffa)
	await _check_popup_lifecycle(qa, ffa)
	_check_round_outcomes(qa, ffa)
	ffa.queue_free()
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	GameState.match_format = old_format
	GameState.mode = old_mode
	GameState.selected_stage_id = old_stage
	GameState.slot_chars = old_slots

## 开场演出：4 角色姿态有限、不施法、不扣蓝、不吃输入；收势回待机；跨过倒计时进 fighting 且 4P 不慢放。
static func _check_intro_choreography(qa: Node, ffa: ArenaMain) -> void:
	var old_scale: float = Engine.time_scale
	Engine.time_scale = 1.0
	ffa.match_state = "intro"
	ffa.intro_timer = ArenaMatchFlow.INTRO_SECONDS
	ffa._show_round_intro(1)
	var mp_before: Dictionary = {}
	for f: FighterController in ffa.fighters:
		if ArenaMain._live(f):
			f.input_buffer.clear()
			mp_before[f.get_instance_id()] = f.mp
	# 推进数帧演出，让 intro_pose 真正落到 model_root。
	for _i: int in range(3):
		ArenaMatchFlow.update_clock(ffa, STEP)
	var finite_ok: bool = true
	var no_action_ok: bool = true
	for f: FighterController in ffa.fighters:
		if not ArenaMain._live(f):
			continue
		finite_ok = finite_ok and is_instance_valid(f.model_root) and f.model_root.transform.is_finite()
		no_action_ok = no_action_ok and f.state_name == "idle" and f.cast_slot.is_empty() \
			and not f.cast_fired and is_equal_approx(f.mp, float(mp_before.get(f.get_instance_id(), f.mp)))
	var me: FighterController = ffa.get_local_fighter()
	if ArenaMain._live(me):
		me.input_buffer.clear()
		me.trigger_virtual_action("attack")
		no_action_ok = no_action_ok and me.input_buffer.is_empty()
	_check(qa, finite_ok, "intro flourish drives finite pose on all four fighters")
	_check(qa, no_action_ok, "intro flourish never casts or deducts MP or eats input")
	# 跨过倒计时末帧进入 fighting。
	while ffa.match_state == "intro" and ffa.intro_timer > 0.0:
		ArenaMatchFlow.update_clock(ffa, STEP)
	_check(qa, ffa.match_state == "fighting", "intro countdown crosses into fighting state")
	_check(qa, is_equal_approx(Engine.time_scale, 1.0), "4P intro keeps global time scale at 1.0")
	var settle_ok: bool = true
	for f: FighterController in ffa.fighters:
		if ArenaMain._live(f) and not f.is_dead:
			settle_ok = settle_ok and f.state_name == "idle" and is_instance_valid(f.model_root) \
				and f.model_root.transform.is_finite()
	_check(qa, settle_ok, "intro settles every fighter back to idle with a finite pose")
	Engine.time_scale = old_scale

## 4P 环状切敌补充回归：环遍历 / 交叉跑位 / 准星脉冲归零 / 同方位排序确定性 / 远敌软锁优先 /
## 大幅转镜换硬锁 / 血量归零即换人 / 2v2 排除友军。
static func _check_target_cycle(qa: Node, ffa: ArenaMain) -> void:
	var me: FighterController = ffa.get_local_fighter()
	if not ArenaMain._live(me):
		return
	var enemies: Array[FighterController] = ffa._sorted_living_enemies(me)
	_check(qa, enemies.size() == 3, "4P FFA exposes all three living enemies")
	if enemies.size() < 3:
		return
	var saved: Dictionary = {}
	for f: FighterController in ffa.fighters:
		if ArenaMain._live(f):
			saved[f.get_instance_id()] = {
				"pos": f.global_position, "rot": f.rotation.y, "hp": f.hp, "dead": f.is_dead,
				"team": f.team_id, "opp": f.opponent,
			}
	var old_lock: bool = me.lock_on
	var old_opp: FighterController = me.opponent
	var old_yaw: float = ffa.cam_user_yaw
	var old_idle: float = ffa._cam_mouse_idle_time
	var old_cam_pos: Vector3 = ffa.camera.global_position
	var old_cam_xform: Transform3D = ffa.camera.global_transform

	var a: FighterController = enemies[0]
	var b: FighterController = enemies[1]
	var c: FighterController = enemies[2]

	# 1. 环状切敌遍历全部 3 名对手（含交叉跑位不卡同一人）。
	me.global_position = Vector3(0, 0.2, 0)
	a.global_position = Vector3(0, 0.2, -6)
	b.global_position = Vector3(6, 0.2, 0)
	c.global_position = Vector3(-6, 0.2, 0)
	ffa.remove_meta(ArenaTargeting.CYCLE_ORDER)
	me.opponent = a
	var visited: Dictionary = { a.get_instance_id(): true }
	for _i: int in range(3):
		ffa.cycle_local_target(1)
		visited[me.opponent.get_instance_id()] = true
	_check(qa, visited.size() == 3, "Tab cycle traverses all three enemies without sticking")
	var before_cross: FighterController = me.opponent
	var tmp: Vector3 = b.global_position
	b.global_position = c.global_position
	c.global_position = tmp
	ffa.cycle_local_target(1)
	_check(qa, me.opponent != before_cross, "crossed enemy positions still switch to a different target")

	# 2. 准星脉冲：切换打时间戳并放大，结束归零并清除时间戳。
	ffa._notify_target_switched(me.opponent)
	_check(qa, ffa.has_meta(ArenaTargeting.SWITCH_AT), "target switch stamps the reticle pulse timestamp")
	_check(qa, ffa._reticle_diamond.scale.x > 1.0 and ffa._reticle_ring.scale.x > 1.0,
		"target switch expands the reticle pulse")
	ArenaTargeting._pulse(ffa, ArenaTargeting.PULSE_MS)
	_check(qa, not ffa.has_meta(ArenaTargeting.SWITCH_AT), "reticle pulse clears its timestamp when finished")
	_check(qa, ffa._reticle_diamond.scale.is_equal_approx(Vector3.ONE)
		and ffa._reticle_ring.scale.is_equal_approx(Vector3.ONE),
		"reticle pulse returns both meshes to unit scale")

	# 3. 同方位排序确定性：同角度近者在前，重复排序结果一致。
	me.global_position = Vector3(0, 0.2, 0)
	a.global_position = Vector3(0, 0.2, -5)
	b.global_position = Vector3(0, 0.2, -9)
	c.global_position = Vector3(8, 0.2, 0)
	var s1: Array[FighterController] = ffa._sorted_living_enemies(me)
	var s2: Array[FighterController] = ffa._sorted_living_enemies(me)
	var deterministic: bool = s1.size() == s2.size()
	for i: int in mini(s1.size(), s2.size()):
		deterministic = deterministic and s1[i] == s2[i]
	var near_first: bool = s1.find(a) < s1.find(b)
	_check(qa, deterministic and near_first, "same-azimuth enemies sort deterministically with the nearer first")

	# 4. 镜头中心远敌软锁优先（近敌虽在锥内但更偏轴）。
	me.global_position = Vector3(0, 0.2, 0)
	a.global_position = Vector3(0, 0.2, -12)
	b.global_position = Vector3(5, 0.2, -8)
	c.global_position = Vector3(0, 0.2, 20)
	ffa.camera.global_position = Vector3(0, 4, 10)
	ffa.camera.look_at(Vector3(0, 1, -10), Vector3.UP)
	var center_pick: FighterController = ffa.find_camera_target(me, ArenaMain.SOFT_LOCK_CONE_DEG, ArenaMain.SOFT_LOCK_MAX_DIST)
	_check(qa, center_pick == a, "soft lock prefers the far enemy centered in camera over the near off-axis enemy")

	# 5. 大幅转镜换硬锁：硬锁下大幅偏航把准星带离当前目标时，重锁到镜头中心的敌人。
	me.set_lock_on(true, false)
	me.opponent = b
	a.global_position = Vector3(12, 0.2, 0)
	b.global_position = Vector3(0, 0.2, -12)
	c.global_position = Vector3(-12, 0.2, 0)
	ffa.cam_user_yaw = 0.6
	ffa._cam_mouse_idle_time = 0.0
	ffa.camera.global_position = Vector3(0, 4, 0)
	ffa.camera.look_at(Vector3(30, 0, 0), Vector3.UP)
	ArenaTargeting.refresh_opponent(ffa)
	_check(qa, me.opponent == a, "large camera turn hard-relocks onto the enemy centered in view")

	# 6. 血量归零立刻切走。
	me.set_lock_on(true, false)
	me.opponent = b
	b.hp = 0.0
	b.is_dead = true
	ArenaTargeting.refresh_opponent(ffa)
	_check(qa, me.opponent != b, "zero-HP opponent is dropped and retargeted immediately")

	# 7. 2v2 排除友军。
	var old_fmt: GameState.MatchFormat = GameState.match_format
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	me.team_id = 0
	a.team_id = 0
	b.team_id = 1
	c.team_id = 1
	b.is_dead = false
	b.hp = b.max_hp
	var foes: Array[FighterController] = ffa._living_enemies(me)
	var all_enemy: bool = foes.size() == 2
	for e: FighterController in foes:
		all_enemy = all_enemy and not GameState.are_allies(me.team_id, e.team_id, GameState.match_format)
	_check(qa, all_enemy, "2v2 target cycle excludes allied fighters")
	GameState.match_format = old_fmt

	# 还原场景与角色状态。
	me.lock_on = old_lock
	me.opponent = old_opp
	ffa.cam_user_yaw = old_yaw
	ffa._cam_mouse_idle_time = old_idle
	ffa.camera.global_position = old_cam_pos
	ffa.camera.global_transform = old_cam_xform
	for f: FighterController in ffa.fighters:
		if ArenaMain._live(f) and saved.has(f.get_instance_id()):
			var st: Dictionary = saved[f.get_instance_id()]
			f.global_position = st.pos
			f.rotation.y = st.rot
			f.hp = st.hp
			f.is_dead = st.dead
			f.team_id = st.team
			f.opponent = st.opp

## 4 角色风格档案差异 / 待机奔跑前倾与转向侧倾 / 着地压缩 / 胜利站姿均有限无 NaN，并安全复原角色状态。
static func _check_pose_profiles(qa: Node, ffa: ArenaMain) -> void:
	var chars: Array[String] = [CombatIds.CHAR_CHATGPT, CombatIds.CHAR_CLAUDE, CombatIds.CHAR_GEMINI, CombatIds.CHAR_WHALE]
	var seen: Dictionary = {}
	var data_finite: bool = true
	for cid: String in chars:
		var s: Dictionary = FighterVisualPose.style_for(cid)
		seen["%s|%s|%s|%s" % [s.poise, s.stride, s.win, s.guard]] = true
		for field: String in ["poise", "stride", "hang", "guard", "win"]:
			var v: Vector3 = s[field]
			data_finite = data_finite and v.is_finite()
		data_finite = data_finite and is_finite(float(s.idle_rate)) and is_finite(float(s.win_rate))
	_check(qa, seen.size() == 4, "four character pose profiles are distinct")
	_check(qa, data_finite, "pose profile constants are finite")
	_check(qa, FighterVisualPose.style_for("deepseek") == FighterVisualPose.style_for(CombatIds.CHAR_WHALE),
		"deepseek aliases the whale pose profile")
	_check(qa, FighterVisualPose.style_for("kimi_unknown") == FighterVisualPose.style_for(CombatIds.CHAR_CHATGPT),
		"unknown char falls back to the chatgpt pose profile")

	# 运行时：把每个角色依次驱动过待机 / 奔跑前倾+转向侧倾 / 着地压缩 / 胜利站姿，全程有限无 NaN。
	var saved: Array[Dictionary] = []
	var runtime_ok: bool = true
	for f: FighterController in ffa.fighters:
		if not ArenaMain._live(f):
			continue
		saved.append({
			"f": f, "pos": f.global_position, "rot": f.rotation.y, "state": f.state_name,
			"hp": f.hp, "dead": f.is_dead, "vel": f.velocity,
			"landing": f.landing_timer, "impact": f.landing_impact, "anim": f.anim_cur,
		})
		f.is_dead = false
		f.hp = f.max_hp
		f.brake_timer = 0.0
		f._coast_left = 0.0
		# 待机。
		f.state_name = "idle"
		f.velocity = Vector3.ZERO
		f.prev_flat_vel = Vector3.ZERO
		f.prev_yaw = f.rotation.y
		FighterVisualPose.measure_motion(f, STEP)
		FighterVisualPose.update_procedural_body_lean(f, STEP)
		runtime_ok = runtime_ok and is_instance_valid(f.model_root) and f.model_root.transform.is_finite()
		# 奔跑前倾 + 转向侧倾。
		f.state_name = "run"
		f.velocity = -f.global_transform.basis.z * f.move_speed
		f.prev_flat_vel = Vector3.ZERO
		f.prev_yaw = f.rotation.y
		FighterVisualPose.measure_motion(f, STEP)
		f.yaw_velocity = 1.2
		FighterVisualPose.update_procedural_body_lean(f, STEP)
		runtime_ok = runtime_ok and f.model_root.transform.is_finite()
		# 着地压缩缓冲。
		f.state_name = "idle"
		f.landing_timer = FighterController.LANDING_TIME
		f.landing_impact = 1.0
		FighterVisualPose.update_procedural_body_lean(f, STEP)
		runtime_ok = runtime_ok and f.model_root.transform.is_finite()
		# 胜利站姿。
		f.state_name = "victory"
		FighterVisualPose.victory_pose(f)
		runtime_ok = runtime_ok and f.model_root.transform.is_finite()
	_check(qa, runtime_ok, "procedural pose (idle/run/bank/landing/victory) stays finite for every fighter")
	var springs_ok: bool = true
	for f: FighterController in ffa.fighters:
		if not ArenaMain._live(f):
			continue
		springs_ok = springs_ok and is_finite(f.spring_pitch) and is_finite(f.spring_roll) \
			and is_finite(f.spring_yaw) and is_finite(f.spring_y) and is_finite(f.spring_stretch) \
			and is_finite(f._breath_phase)
	_check(qa, springs_ok, "pose spring state stays finite and NaN-free")

	# 安全复原角色状态，避免污染后续浮字与回合检查。
	for e: Dictionary in saved:
		var f: FighterController = e.f
		if not is_instance_valid(f):
			continue
		f._reset_visual_pose()
		f.global_position = e.pos
		f.rotation.y = e.rot
		f.state_name = e.state
		f.hp = e.hp
		f.is_dead = e.dead
		f.velocity = e.vel
		f.landing_timer = e.landing
		f.landing_impact = e.impact
		f.anim_cur = e.anim

## ArenaPopups 浮字生命周期：同目标防重叠、语义分层、清场零残留（不使用 create_timer）。
static func _check_popup_lifecycle(qa: Node, ffa: ArenaMain) -> void:
	var me: FighterController = ffa.get_local_fighter()
	if not ArenaMain._live(me):
		return
	me.flash_timer = 0.0
	ffa._clear_popups()

	# 同目标连击多条浮字 + 轻重语义：不叠在同一坐标。
	var origin: Vector3 = me.global_position + Vector3(0, 2.05, 0)
	ffa.spawn_damage_text(origin, 12, false, false)
	ffa.spawn_damage_text(origin, 34, false, false)
	ffa.spawn_damage_text(origin, 88, true, false)
	var me_id: int = me.get_instance_id()
	var same_target: Array = []
	for d: Dictionary in ffa.dmg_labels:
		if int(d.get("target_id", 0)) == me_id:
			same_target.append(d)
	var coords: Dictionary = {}
	for d: Dictionary in same_target:
		coords["%0.3f,%0.3f" % [float(d.lateral), float(d.lift)]] = true
	_check(qa, same_target.size() == 3 and coords.size() == same_target.size(),
		"same-target combo popups spread to distinct coordinates")

	# 不同语义类型（轻/重/挑飞/格挡/闪避/治疗/领域）层级区分。
	var status_pos: Vector3 = Vector3(0, 8, 0)
	ffa.spawn_status_text(status_pos, "挑空!", Color.WHITE)
	ffa.spawn_status_text(status_pos, "格挡!", Color.WHITE)
	ffa.spawn_status_text(status_pos, "完美闪避!", Color.WHITE)
	ffa.spawn_status_text(status_pos, "治疗 +50", Color.WHITE)
	ffa.spawn_status_text(status_pos, "阵法对顶!", Color.WHITE)
	var kinds: Dictionary = {}
	var prios: Dictionary = {}
	for d: Dictionary in ffa.dmg_labels:
		kinds[str(d.get("kind", ""))] = true
		prios[int(d.get("priority", 0))] = true
	var semantic_ok: bool = true
	for k: String in ["light", "heavy", "launch", "guard", "perfect", "heal", "clash"]:
		semantic_ok = semantic_ok and kinds.has(k)
	_check(qa, semantic_ok, "popup layering distinguishes light/heavy/launch/guard/dodge/heal/domain kinds")
	_check(qa, prios.size() >= 6, "popup kinds map to distinct render-priority layers")

	# 清场后零残留（不含 create_timer，只用 process_frame 等 queue_free 完成）。
	ffa._clear_popups()
	await qa.get_tree().process_frame
	await qa.get_tree().process_frame
	var leftover: int = 0
	for child: Node in ffa.get_children():
		if child is Label3D:
			leftover += 1
	_check(qa, ffa.dmg_labels.is_empty() and leftover == 0 and ffa._popup_slot_idx == 0
		and not ffa.has_meta(ArenaPopups.POOL) and not ffa.has_meta(ArenaPopups.CLASH_SHOWN),
		"popup clear leaves zero residue")

## ArenaMatchFlow 回合收口：退场 / KO / 平局 / KO_Death 不被迟到动画覆盖 / LAN 非房主忽略本地裁决，
## 以及 4P/LAN 下 time_scale 恒为 1.0；并还原 GameState.mode / match_format 等全局状态。
static func _check_round_outcomes(qa: Node, ffa: ArenaMain) -> void:
	var old_mode: GameState.GameMode = GameState.mode
	var old_format: GameState.MatchFormat = GameState.match_format
	var old_wins_p1: int = GameState.round_wins_p1
	var old_wins_p2: int = GameState.round_wins_p2
	var old_round_num: int = GameState.current_round_num
	var old_scale: float = Engine.time_scale
	var old_match_state: String = ffa.match_state
	var old_winner: FighterController = ffa._winner
	var old_ko_loser: FighterController = ffa._ko_loser
	Engine.time_scale = 1.0

	var fighters: Array[FighterController] = ffa.fighters
	if fighters.size() < 4:
		Engine.time_scale = old_scale
		return
	var me: FighterController = ffa.get_local_fighter()

	# 退场：只倒一人，对局继续，不进入 KO。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	ffa._winner = null
	fighters[1].is_dead = true
	fighters[1].hp = 0.0
	ffa._on_fighter_defeated(fighters[1])
	_check(qa, ffa.match_state == "fighting" and ffa._winner == null,
		"single 4P elimination keeps the match running (退场 not KO)")

	# KO：只剩一人存活，判定胜者并进入 ko，4P 不慢放。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	for i: int in range(1, fighters.size()):
		fighters[i].is_dead = true
		fighters[i].hp = 0.0
	ffa._on_fighter_defeated(fighters[1])
	_check(qa, ffa.match_state == "ko" and ffa._winner == me, "4P KO sets the last survivor as winner")
	_check(qa, is_equal_approx(Engine.time_scale, 1.0), "4P KO never slows global time scale")

	# 平局：全员倒地，进入 over 且无胜者。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	for f: FighterController in fighters:
		f.is_dead = true
		f.hp = 0.0
	ffa._on_fighter_defeated(fighters[0])
	_check(qa, ffa.match_state == "over" and ffa._winner == null, "all-down 4P draw closes into over with no winner")

	# KO_Death 不被迟到动画覆盖。
	var probe: FighterController = fighters[2]
	probe.is_dead = false
	probe.hp = probe.max_hp
	probe.state_name = "idle"
	probe.anim_cur = ""
	probe._finish_ko(false)
	var ko_clip: String = probe.anim_cur
	probe._play_anim("Idle", 0.1, 1.0)
	probe._play_anim("Run", 0.1, 1.0)
	probe._play_anim("Victory", 0.1, 1.0)
	_check(qa, probe.state_name == "ko" and probe.is_dead and probe.anim_cur == ko_clip,
		"KO_Death resists late Idle/Run/Victory animation override")

	# 权威联机护栏：LAN 非房主忽略本地裁决。
	_set_ffa_all_alive(ffa)
	ffa.match_state = "fighting"
	ffa._winner = null
	fighters[1].is_dead = true
	fighters[1].hp = 0.0
	GameState.mode = GameState.GameMode.LAN_CLIENT
	ffa._on_fighter_defeated(fighters[1])
	_check(qa, ffa.match_state == "fighting" and ffa._winner == null,
		"LAN non-host ignores the local defeat verdict")

	# 还原全局与场景状态，避免污染后续测试。
	GameState.match_format = old_format
	GameState.mode = old_mode
	GameState.round_wins_p1 = old_wins_p1
	GameState.round_wins_p2 = old_wins_p2
	GameState.current_round_num = old_round_num
	Engine.time_scale = old_scale
	ffa.match_state = old_match_state
	ffa._winner = old_winner
	ffa._ko_loser = old_ko_loser
	_set_ffa_all_alive(ffa)

static func _set_ffa_all_alive(ffa: ArenaMain) -> void:
	for f: FighterController in ffa.fighters:
		if ArenaMain._live(f):
			f.is_dead = false
			f.hp = f.max_hp
			f.state_name = "idle"
