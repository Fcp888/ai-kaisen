extends Node
## v0.11.0 领域双模式（封闭结界 / 开放领域）× 场地规模（标准 1× / 超大 4.5×）无头回归测试。
## 覆盖：GameState 配置与面积比、DomainOverlay 参数化表现、实战封闭困敌 vs 开放自由进出、
## EnergyPickup / UpdraftPad 物理层 collision_mask 断言。

const TIMEOUT_SEC := 90.0
var checks := 0
var failures := 0
var arena: ArenaMain = null
var _watchdog: Timer = null

func _ready() -> void:
	# 看门狗用挂在 self 下的子 Timer：随 QA 节点退出自动销毁，零 SceneTreeTimer 泄漏。
	_watchdog = Timer.new()
	_watchdog.one_shot = true
	_watchdog.ignore_time_scale = true
	_watchdog.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_watchdog)
	_watchdog.timeout.connect(_timeout)
	_watchdog.start(TIMEOUT_SEC)
	_run.call_deferred()

func _timeout() -> void:
	if _watchdog != null:
		_watchdog.stop()
	_check(false, "suite timed out after %.0fs" % TIMEOUT_SEC)
	_restore_defaults()
	await _free_arena()
	print("DOMAIN_MODES_QA=FAIL (checks=%d failures=%d timeout)" % [checks, failures])
	get_tree().quit(1)

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if ok:
		print("[DomainModesQA] PASS  %s" % label)
	else:
		failures += 1
		printerr("[DomainModesQA] FAIL  %s" % label)
	return ok

func _flat_radius(pos: Vector3) -> float:
	return Vector2(pos.x, pos.z).length()

func _run() -> void:
	await get_tree().process_frame
	_check_game_state()
	_check_state_transitions()
	_check_mirror_history()
	await _check_overlay_parameters()
	await _run_closed_case()
	await _free_arena()
	await _run_open_giant_case()
	await _free_arena()
	await _run_giant_offcenter_domain_case()
	await _free_arena()
	await _run_mixed_domain_case()
	await _free_arena()
	_restore_defaults()
	AudioManager.stop_all_audio()
	# 允许无头音频混音器释放已停止的 WAV 播放。
	var audio_deadline := Time.get_ticks_msec() + 500
	while Time.get_ticks_msec() < audio_deadline:
		await get_tree().process_frame
	if _watchdog != null:
		_watchdog.stop()
	print("DOMAIN_MODES_QA=%s (checks=%d failures=%d)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

func _restore_defaults() -> void:
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	GameState.mode = GameState.GameMode.VS_AI
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.selected_stage_id = "star_temple"
	GameState.reset_training_options()
	GameState.reset_round_scores()
	NetworkManager.close_connection()

# ---------------------------------------------------------------------------
# 1. GameState 配置与面积比
# ---------------------------------------------------------------------------
func _check_game_state() -> void:
	print("[DomainModesQA] ===== 1. GameState 配置与面积比 =====")
	_check(is_equal_approx(GameState.DOMAIN_RADIUS_CLOSED, 17.5), "GameState.DOMAIN_RADIUS_CLOSED = 17.5m")
	_check(is_equal_approx(GameState.DOMAIN_RADIUS_OPEN, 25.5), "GameState.DOMAIN_RADIUS_OPEN = 25.5m")
	# 标准场沿用既有 ARENA_RADIUS（25.5m，W1-A 约定保留旧常量不破坏），约 25m 档。
	_check(GameState.ARENA_RADIUS >= 25.0 and GameState.ARENA_RADIUS <= 25.5,
		"GameState.ARENA_RADIUS (STANDARD) = %.2fm（≈25m 档，沿用旧值兼容）" % GameState.ARENA_RADIUS)
	_check(is_equal_approx(GameState.ARENA_RADIUS_GIANT, 53.0), "GameState.ARENA_RADIUS_GIANT = 53.0m")

	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	var standard_r: float = GameState.get_active_arena_radius()
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	var giant_r: float = GameState.get_active_arena_radius()
	_check(standard_r >= 25.0 and standard_r <= 25.5, "get_active_arena_radius() STANDARD = %.2fm（≈25m 档）" % standard_r)
	_check(is_equal_approx(giant_r, 53.0), "get_active_arena_radius() GIANT = %.2fm" % giant_r)

	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var closed_r: float = GameState.get_domain_radius()
	var closed_flag: bool = GameState.is_closed_domain()
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	var open_r: float = GameState.get_domain_radius()
	var open_flag: bool = GameState.is_closed_domain()
	_check(is_equal_approx(closed_r, 17.5) and closed_flag, "domain_barrier_mode=CLOSED -> get_domain_radius()=%.2fm, is_closed_domain()=true" % closed_r)
	_check(is_equal_approx(open_r, 25.5) and not open_flag, "domain_barrier_mode=OPEN -> get_domain_radius()=%.2fm, is_closed_domain()=false" % open_r)
	_check(is_equal_approx(GameState.get_domain_radius(GameState.DomainBarrierMode.CLOSED), 17.5)
		and is_equal_approx(GameState.get_domain_radius(GameState.DomainBarrierMode.OPEN), 25.5),
		"get_domain_radius(mode) 显式参数 CLOSED=17.5 / OPEN=25.5")

	# 领域半径不随场地规模放大：GIANT 下仍为 17.5 / 25.5。
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	var giant_open_r: float = GameState.get_domain_radius()
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	var giant_closed_r: float = GameState.get_domain_radius()
	_check(is_equal_approx(giant_open_r, 25.5) and is_equal_approx(giant_closed_r, 17.5),
		"GIANT 场地中领域半径保持 OPEN=%.2fm / CLOSED=%.2fm（不随场地放大）" % [giant_open_r, giant_closed_r])

	var standard_area := standard_r * standard_r
	var giant_area := giant_r * giant_r
	var giant_ratio: float = giant_area / standard_area
	_check(giant_ratio >= 4.0 and giant_ratio <= 5.0, "GIANT / STANDARD 面积比 = %.2f× ∈ [4.0, 5.0]" % giant_ratio)

	var open_ratio: float = (giant_open_r * giant_open_r) / giant_area
	var closed_ratio: float = (giant_closed_r * giant_closed_r) / giant_area
	_check(open_ratio < 0.25, "GIANT 下 OPEN 领域面积 / 超大场面积 = %.3f < 0.25（约 1/4–1/5）" % open_ratio)
	_check(closed_ratio < 0.15, "GIANT 下 CLOSED 领域面积 / 超大场面积 = %.3f < 0.15" % closed_ratio)

# 独立实例不入树，不改大厅选项或读写用户设置。
func _check_state_transitions() -> void:
	var state := preload("res://scripts/autoload/GameState.gd").new()
	state.set_best_of(3)
	state.round_wins_p1 = 1
	state.current_round_num = 2
	state.reset_round_scores()
	_check(state.match_rounds_to_win == 2 and state.round_wins_p1 == 0 and state.current_round_num == 1, "BO3 重开保留胜局目标")
	state.round_wins_p2 = 1
	state.mode = GameState.GameMode.TRAINING
	state.training_dummy_mode = 99
	state.training_zero_cd = true
	state.training_infinite_mp = false
	state.ai_difficulty = 99
	_check(state.match_rounds_to_win == 1 and state.round_wins_p2 == 0 and state.training_dummy_mode == 2
		and state.ai_difficulty == FighterAI.DIFF_MAX, "训练切换清比分，难度与木桩模式限幅")
	state.mode = GameState.GameMode.LAN_CLIENT
	state.match_format = GameState.MatchFormat.TEAM_2V2
	state.slot_chars.clear()
	state.sync_lan_peers({1: {"slot": 0, "char": "whale"}, 9: {"slot": 2, "char": "gemini"},
		7: {"slot": 2, "char": "claude"}, 3: {"slot": -1}, 4: {"slot": 4}}, 7)
	var roster := state.get_match_roster()
	_check(state.training_dummy_mode == 0 and state.training_infinite_mp and not state.training_zero_cd
		and state.local_char_id == "claude" and roster[2].peer_id == 7 and roster[3].is_ai and roster[2].team == 1,
		"短选角数组和越界、重复 LAN 槽不污染队伍，退出训练复位")
	state.mode = GameState.GameMode.VS_AI
	roster = state.get_match_roster()
	_check(roster[0].peer_id == 1 and roster[0].char_id == "claude" and roster[1].char_id == "whale"
		and roster[2].is_ai and roster[3].is_ai, "断线保留本地选角，清除旧归属")
	var unknown := state.get_character_meta("custom")
	_check(unknown.id == "custom" and unknown.skills.has("F") and unknown.max_hp > 0.0
		and unknown.domain == state.get_domain("custom"), "自定义角色展示与战斗兜底一致")
	state.free()

func _check_mirror_history() -> void:
	var legacy := {"matches_learned": 200, "dodge_left_count": 999, "opening_skill_hist": {"Q": 200},
		"combo_len_hist": [999, 0, 0, 0], "domain_count": 200, "domain_hp_sum": 18000}
	var history := PlayerHabitTracker._sanitize(legacy)
	_check(history.schema_version == PlayerHabitTracker.SCHEMA_VERSION and history.dodge_left_count == 16.0
		and history.domain_count == 12.0 and history.domain_hp_sum == 1080.0, "镜影旧档限重，领域血量均值不变")
	var newer := {"schema_version": PlayerHabitTracker.SCHEMA_VERSION + 1, "matches_learned": 9, "opening_skill_hist": {"Q": 9}}
	_check(PlayerHabitTracker._sanitize(newer).matches_learned == 0 and PlayerHabitTracker.get_opening_slot(newer).is_empty(),
		"未知版本不生成伪倾向")
	var recent := {"matches_learned": 200, "dodge_right_count": 999, "opening_skill_hist": {"E": 999}, "combo_len_hist": [0, 0, 999, 0]}
	history = PlayerHabitTracker._merge_match(history, recent)
	_check(history.dodge_right_count == 4.0 and history.opening_skill_hist.E == 1.0 and history.combo_len_hist[2] == 4,
		"伪造累计局数不能绕过单局预算")
	for _i in range(2):
		history = PlayerHabitTracker._merge_match(history, recent)
	_check(history.dodge_right_count > history.dodge_left_count and PlayerHabitTracker.get_opening_slot(history) == "E"
		and history.combo_len_hist[2] > history.combo_len_hist[0] and history.matches_learned == 203,
		"持续换打法 3 局可反超饱和旧习惯")

# ---------------------------------------------------------------------------
# 2. DomainOverlay 参数化表现
# ---------------------------------------------------------------------------
func _check_overlay_parameters() -> void:
	print("[DomainModesQA] ===== 2. DomainOverlay 参数化表现 =====")
	var probe_root := Node3D.new()
	probe_root.name = "DomainOverlayProbe"
	add_child(probe_root)
	var overlay := DomainOverlay.new()
	overlay.name = "DomainOverlay"
	probe_root.add_child(overlay)
	var caster := Node.new()
	var challenger := Node.new()
	add_child(caster)
	add_child(challenger)

	# 2a) 封闭结界：17.5m + 阵壁可见
	overlay.activate(caster, Vector3.ZERO, 30.0, "whale", 17.5, true)
	var cage_nodes: Array[Node] = []
	for path in ["Canopy/Pillars", "Canopy/Meridians", "Canopy/LatitudeRings"]:
		var n := overlay.get_node_or_null(path) as Node3D
		if n != null:
			cage_nodes.append(n)
	var beam := overlay.get_node_or_null("Canopy/OpenEyeBeam") as Node3D
	_check(cage_nodes.size() == 3, "封闭结界阵壁节点齐全（Pillars/Meridians/LatitudeRings x%d）" % cage_nodes.size())
	_check(is_equal_approx(overlay.active_radius, 17.5), "activate(..., 17.5, true) -> active_radius=%.2fm ≈ 17.5" % overlay.active_radius)
	_check(overlay.is_closed_barrier, "activate(..., 17.5, true) -> is_closed_barrier == true")
	var all_cage_visible := cage_nodes.size() == 3
	for n in cage_nodes:
		if not (n as Node3D).is_visible_in_tree():
			all_cage_visible = false
	_check(all_cage_visible, "封闭结界下阵壁节点全部可见")
	_check(beam != null and not beam.is_visible_in_tree(), "封闭结界下开放领域中心光柱隐藏")

	# 2b) 开放领域：25.5m + 围壁圆柱笼隐藏
	overlay.activate(caster, Vector3.ZERO, 30.0, "whale", 25.5, false)
	_check(is_equal_approx(overlay.active_radius, 25.5), "activate(..., 25.5, false) -> active_radius=%.2fm ≈ 25.5" % overlay.active_radius)
	_check(not overlay.is_closed_barrier, "activate(..., 25.5, false) -> is_closed_barrier == false")
	var all_cage_hidden := cage_nodes.size() == 3
	for n in cage_nodes:
		if (n as Node3D).is_visible_in_tree():
			all_cage_hidden = false
	_check(all_cage_hidden, "开放领域下围壁圆柱笼（Pillars/Meridians/LatitudeRings）全部隐藏")
	_check(beam != null and beam.is_visible_in_tree(), "开放领域下中心阵眼光柱可见")

	# 2c) 阵法对顶：取标准较大半径 25.5m
	overlay.start_clash(caster, challenger, 5.0)
	_check(overlay.clash_active and is_equal_approx(overlay.active_radius, 25.5), "start_clash() -> active_radius=%.2fm ≈ 25.5（对顶不穿模）" % overlay.active_radius)

	overlay.cancel_all()
	caster.queue_free()
	challenger.queue_free()
	probe_root.queue_free()
	await get_tree().process_frame

# ---------------------------------------------------------------------------
# 3. 实战封闭困敌 vs 开放自由进出（加载 Arena.tscn）
# ---------------------------------------------------------------------------
func _spawn_arena(match_format: GameState.MatchFormat = GameState.MatchFormat.DUEL_1V1) -> bool:
	NetworkManager.close_connection()
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = match_format
	GameState.selected_stage_id = "star_temple"
	GameState.local_char_id = "whale"
	GameState.remote_char_id = "chatgpt"
	GameState.training_infinite_mp = false
	GameState.training_zero_cd = false
	GameState.training_dummy_mode = 0
	GameState.ai_difficulty = 1
	var ps := load("res://scenes/Arena.tscn") as PackedScene
	if ps == null:
		return false
	arena = ps.instantiate() as ArenaMain
	if arena == null:
		return false
	add_child(arena)
	await get_tree().process_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	if arena == null or not is_instance_valid(arena):
		return false
	if arena.arena_builder == null or arena.domain_overlay == null or arena.p1 == null or arena.p2 == null:
		return false
	arena.match_state = "fighting"
	arena.intro_timer = 0.0
	arena.p1.set_physics_process(true)
	arena.p2.set_physics_process(true)
	# 冻结 AI 决策，避免其主动走位干扰半径钳制观测；敌方角色仍保留 FighterController 物理步进。
	for ai in arena.ai_controllers:
		if ai != null and is_instance_valid(ai):
			ai.set_physics_process(false)
	return true

func _free_arena() -> void:
	if arena != null and is_instance_valid(arena):
		arena.queue_free()
	arena = null
	await get_tree().process_frame
	await get_tree().process_frame

func _run_closed_case() -> void:
	print("[DomainModesQA] ===== 3a. 实战封闭结界困敌（STANDARD + CLOSED） =====")
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	if not await _spawn_arena():
		_check(false, "加载 Arena.tscn（CLOSED 场景）")
		return
	var arena_r: float = arena.arena_builder.arena_radius
	_check(arena_r >= 24.0 and arena_r <= 30.0, "STANDARD 场地半径 arena_builder.arena_radius=%.2fm（约 25m）" % arena_r)
	var overlay := arena.domain_overlay
	var caster := arena.p1
	var enemy := arena.p2
	# 领域以世界原点为阵心展开；p1 / p2 出生点均在 17.5m 结界内。
	arena.activate_domain(caster, Vector3.ZERO)
	# 先让领域完成一帧登记（敌方此刻位于结界内），再把敌方移到圈外观察钳制。
	await get_tree().process_frame
	await get_tree().physics_frame
	_check(overlay.is_active, "CLOSED：arena.activate_domain() 后领域激活")
	_check(is_equal_approx(overlay.active_radius, GameState.DOMAIN_RADIUS_CLOSED), "CLOSED：overlay.active_radius=%.2fm == 17.5m" % overlay.active_radius)
	_check(overlay.is_closed_barrier, "CLOSED：overlay.is_closed_barrier == true")
	# 同步一次以消除 ArenaMain 和 DomainOverlay 的帧内更新顺序差异。
	arena._update_domain_gameplay(0.0)
	var badge := arena.hud.p1_domain_badge
	var label := badge.get_node("DomainText") as Label
	var initial_left := overlay.duration_left
	var initial_ok := badge.visible and label.text.begins_with("[封闭] ") and label.text.ends_with(" · %.1fs" % initial_left)

	# 取 135° 方向 r=20.0m 的空地（避开星海神殿外圈看台/晶柱/风柱），观察结界壁是否把敌方钳回。
	var probe_dir := Vector3(-1.0, 0.0, 1.0).normalized()
	enemy.velocity = Vector3.ZERO
	enemy.global_position = probe_dir * 20.0 + Vector3.UP * 0.15
	var before_r := _flat_radius(enemy.global_position)
	_check(absf(before_r - 20.0) < 0.05, "CLOSED：敌方已移至 r=%.2fm（结界半径 17.5m 之外）" % before_r)
	for _i in range(12):
		await get_tree().physics_frame
		await get_tree().process_frame
	var after_r := _flat_radius(enemy.global_position)
	print("[DomainModesQA] CLOSED 结界钳制：敌方 r %.2fm -> %.2fm" % [before_r, after_r])
	_check(after_r <= GameState.DOMAIN_RADIUS_CLOSED + 0.05, "CLOSED：敌方被结界壁物理钳制回 r=%.2fm（<= 17.5m）" % after_r)
	_check(not enemy.is_dead, "CLOSED：探测期间敌方存活")
	var seconds := label.text.get_slice(" · ", label.text.get_slice_count(" · ") - 1).trim_suffix("s")
	_check(initial_ok and badge.visible and label.text.begins_with("[封闭] ") and label.text.ends_with("s")
		and seconds.is_valid_float() and seconds.to_float() < ("%.1f" % initial_left).to_float()
		and seconds.to_float() >= overlay.duration_left - 0.051, "CLOSED：阵主徽章显示封闭标签和逐帧递减的秒数")
	await _check_closed_traversal(probe_dir)
	overlay.cancel_all()
	await get_tree().process_frame

func _check_closed_traversal(outward: Vector3) -> void:
	const WALL_R := 16.7
	var enemy := arena.p2
	var parkour := enemy.parkour
	var rim := arena.get_active_domain_center() + outward * WALL_R + Vector3.UP * 4.0
	# 在壁面放置真实碰撞体，验证越界回拉时会跳过被占用的落点。
	var obstacle := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	obstacle.add_child(collider)
	arena.add_child(obstacle)
	obstacle.global_position = rim + Vector3.UP
	await get_tree().physics_frame
	await get_tree().physics_frame
	var brain := arena.p2_ai
	enemy.global_position = rim
	var inward := brain._avoid_closed_wall(outward)
	_check(brain._enemy_closed_barrier_active() and inward.is_finite() and inward.dot(outward) < 0.0
		and brain._open_domain_evac_dir().is_zero_approx(), "CLOSED AI 于内壁转向，不触发出圈闪避")
	for mantle in [true, false]:
		var label := "CLOSED mantle" if mantle else "CLOSED climb"
		# 从压墙判定范围外起步，单独验证落点和下一物理帧的预测。
		enemy.global_position = rim - outward * 1.5
		enemy.velocity = Vector3.ZERO if mantle else outward * (1.6 / arena.get_physics_process_delta_time())
		parkour.grab_cooldown = 0.0
		parkour.is_mantling = mantle
		parkour.is_climbing = not mantle
		parkour.mantle_target = rim + outward * 2.0 if mantle else Vector3.ZERO
		arena._enforce_closed_domain_barrier()
		_check(not parkour.is_mantling and not parkour.is_climbing, label + " traversal cancelled")
		_check(parkour.grab_cooldown > 0.0, label + " regrab blocked")
		_check(_flat_radius(enemy.global_position - arena.get_active_domain_center()) <= WALL_R, label + " inside 16.7m")
		_check(enemy.velocity.dot(outward) < 0.0, label + " inward rebound")

	enemy.global_position = rim + outward * 1.5
	arena._enforce_closed_domain_barrier()
	var radius := _flat_radius(enemy.global_position - arena.get_active_domain_center())
	_check(radius < WALL_R - 0.1, "CLOSED blocked rim -> r=%.2fm" % radius)
	_check(not enemy.test_move(enemy.global_transform, Vector3.ZERO, null, 0.001, true), "CLOSED collision-free landing")
	obstacle.queue_free()

func _run_open_giant_case() -> void:
	print("[DomainModesQA] ===== 3b. 实战开放领域自由进出（GIANT + OPEN） =====")
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.OPEN
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	if not await _spawn_arena():
		_check(false, "加载 Arena.tscn（GIANT + OPEN 场景）")
		return
	var arena_r: float = arena.arena_builder.arena_radius
	_check(arena_r > 45.0, "GIANT：arena_builder.arena_radius=%.2fm（超大场，约 53m）" % arena_r)
	_check(is_equal_approx(GameState.get_active_arena_radius(), 53.0), "GIANT：get_active_arena_radius()=%.2fm == 53.0m" % GameState.get_active_arena_radius())
	var overlay := arena.domain_overlay
	var caster := arena.p1
	var enemy := arena.p2
	arena.activate_domain(caster, Vector3.ZERO)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check(overlay.is_active, "OPEN：arena.activate_domain() 后领域激活")
	_check(is_equal_approx(overlay.active_radius, GameState.DOMAIN_RADIUS_OPEN), "OPEN：overlay.active_radius=%.2fm == 25.5m（领域不随超大场放大）" % overlay.active_radius)
	_check(not overlay.is_closed_barrier, "OPEN：overlay.is_closed_barrier == false")
	arena._update_domain_gameplay(0.0)
	var badge := arena.hud.p1_domain_badge
	var label := badge.get_node("DomainText") as Label
	var open_ok := badge.visible and label.text.begins_with("[开放] ") and label.text.ends_with(" · %.1fs" % overlay.duration_left)
	arena.hud.set_domain_badge(caster.fighter_slot, "阵主", Color.CYAN, 0.8, "开放")
	var style := badge.get_theme_stylebox("panel") as StyleBoxFlat
	var warning_ok := badge.visible and style != null and style.border_color == Color("#FFB84D")
	arena.hud.set_domain_badge(caster.fighter_slot, "", Color.CYAN, 0.8, "开放")
	_check(open_ok and warning_ok and not badge.visible, "OPEN：阵主徽章显示开放标签，0.8s 金色预警，空文本隐藏")

	# 在空中采样，隔离场地建筑和地板对方向探测的影响。
	var brain := arena.p2_ai
	brain.difficulty = FighterAI.DIFF_MASTER
	brain._op = caster
	enemy.global_position = Vector3(24.0, 10.0, 0.0)
	brain._update_geometry()
	enemy.ult = enemy.max_ult
	_check(brain._can_cast("F") and brain._open_domain_evac_dir().is_zero_approx(), "OPEN 圈内可对顶时优先开 F")
	enemy.ult = 0.0
	_check(brain._open_domain_evac_dir().dot(Vector3.RIGHT) > 0.99, "OPEN 无大招时选最短出口")
	enemy.global_position = Vector3(GameState.DOMAIN_RADIUS_OPEN + 0.2, 10.0, 0.0)
	_check(brain._open_domain_evac_dir().is_zero_approx() and brain._guard_open_edge(Vector3.LEFT).x >= 0.0,
		"OPEN 越过边界后不立即回冲")
	enemy.velocity = Vector3.ZERO
	enemy.global_position = Vector3(32.0, 0.15, 0.0)
	var before_r := _flat_radius(enemy.global_position)
	_check(is_equal_approx(before_r, 32.0), "OPEN：敌方已放到 r=%.2fm（GIANT 超大场内、领域 25.5m 之外）" % before_r)
	for _i in range(12):
		await get_tree().physics_frame
		await get_tree().process_frame
	var after_r := _flat_radius(enemy.global_position)
	print("[DomainModesQA] OPEN 领域：敌方 r %.2fm -> %.2fm（场地半径 %.2fm）" % [before_r, after_r, arena_r])
	_check(after_r > GameState.DOMAIN_RADIUS_OPEN, "OPEN：敌方未被拉回圈内，仍待在 r=%.2fm（> 25.5m）" % after_r)
	_check(after_r >= 31.0, "OPEN：敌方位置未被内向钳制（r=%.2fm ≈ 32.0m）" % after_r)
	_check(after_r <= arena_r, "OPEN：敌方仍在超大场边界内（r=%.2fm <= %.2fm）" % [after_r, arena_r])
	overlay.cancel_all()
	enemy.global_position = Vector3(GameState.DOMAIN_RADIUS_OPEN + 0.2, 10.0, 0.0)
	_check(brain._guard_open_edge(Vector3.LEFT) == Vector3.LEFT, "OPEN 领域消失立即恢复追击")
	enemy.global_position = Vector3(32.0, 0.15, 0.0)
	await get_tree().process_frame

	print("[DomainModesQA] ===== 4. EnergyPickup / UpdraftPad 真实物理层断言 =====")
	await _check_props_physics_layer()

func _check_props_physics_layer() -> void:
	if arena == null or not is_instance_valid(arena) or arena.arena_builder == null:
		_check(false, "道具物理层检查需要已加载的 Arena")
		return
	# UpdraftPad：当前场地真实生成的风柱全部命中角色物理层（layer 2）。
	var pads := arena.arena_builder.get_updraft_pads()
	var pads_ok := not pads.is_empty()
	var pad_mask := -1
	for pad in pads:
		if pad == null or not is_instance_valid(pad) or not (pad is StageProps.UpdraftPad):
			pads_ok = false
			continue
		if pad_mask < 0:
			pad_mask = pad.collision_mask
		if (pad.collision_mask & 2) == 0 or not pad.monitoring:
			pads_ok = false
	_check(pads_ok, "UpdraftPad x%d：(collision_mask & 2) != 0（mask=%d, monitoring=true）" % [pads.size(), pad_mask])

	# EnergyPickup：击碎当前场地真实可破坏晶柱，检查掉落的悬浮小晶石。
	var pickup: StageProps.EnergyPickup = null
	var dests := arena.arena_builder.get_destructibles()
	if not dests.is_empty():
		var prop: StageProps.DestructibleProp = dests[0]
		if prop != null and is_instance_valid(prop) and not prop.is_broken:
			prop.take_prop_damage(999.0, prop.global_position)
			await get_tree().physics_frame
			await get_tree().process_frame
			for n in get_tree().get_nodes_in_group("pickup"):
				if n is StageProps.EnergyPickup and is_instance_valid(n) and arena.arena_builder.is_ancestor_of(n):
					pickup = n
					break
	_check(pickup != null, "EnergyPickup：击碎晶柱后真实掉落生成")
	if pickup != null:
		_check((pickup.collision_mask & 2) != 0 and pickup.monitoring,
			"EnergyPickup：(collision_mask & 2) != 0（mask=%d, monitoring=true）" % pickup.collision_mask)

func _run_giant_offcenter_domain_case() -> void:
	print("[DomainModesQA] ===== 5. 超大场偏心封闭结界与双领域对顶 =====")
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.arena_scale_mode = GameState.ArenaScaleMode.GIANT
	# 同一次展开同时观测圈内、圈外两名敌人，角色均随 Arena 释放。
	if not await _spawn_arena(GameState.MatchFormat.FFA_4P) or arena.fighters.size() < 3:
		_check(false, "加载 Arena.tscn（GIANT + CLOSED，至少两名敌人）")
		return
	const CAST_CENTER := Vector3(28.0, 0.0, 12.0)
	var overlay := arena.domain_overlay
	var caster := arena.p1
	var near_enemy := arena.p2
	var far_enemy := arena.fighters[2]
	caster.velocity = Vector3.ZERO
	near_enemy.velocity = Vector3.ZERO
	far_enemy.velocity = Vector3.ZERO
	caster.global_position = CAST_CENTER
	near_enemy.global_position = Vector3(34.0, 0.0, 12.0)
	far_enemy.global_position = Vector3.ZERO
	arena.activate_domain(caster, caster.global_position)
	_check(is_equal_approx(GameState.get_active_arena_radius(), 53.0) and arena.arena_builder.arena_radius > 50.0,
		"GIANT：配置半径 53m，实建半径 %.2fm 覆盖越界探测点" % arena.arena_builder.arena_radius)
	_check(overlay.is_active and overlay.is_closed_barrier and is_equal_approx(overlay.active_radius, 17.5),
		"GIANT：偏心封闭结界已展开，半径 17.5m")
	_check(_flat_radius(arena.get_active_domain_center() - CAST_CENTER) < 0.5,
		"GIANT：判定圆心 %s 距施法点 (28, 0, 12) < 0.5m" % arena.get_active_domain_center())
	_check(_flat_radius(overlay.global_position - CAST_CENTER) < 0.5,
		"GIANT：表现圆心 %s 距施法点 (28, 0, 12) < 0.5m" % overlay.global_position)
	_check(arena._domain_trapped_ids.has(near_enemy.get_instance_id()), "GIANT：距施法点 6m 的敌人被捕获")
	_check(not arena._domain_trapped_ids.has(far_enemy.get_instance_id()), "GIANT：场心敌人未被误捕")

	# 先让结界在初始站位生效，再越界。以施法点为基准，避免圆心偏移时自证通过。
	await get_tree().physics_frame
	await get_tree().process_frame
	_check(arena.is_domain_debuff_active_on(near_enemy), "GIANT：圈内敌人受到领域减益")
	near_enemy.velocity = Vector3.ZERO
	near_enemy.global_position = Vector3(50.0, 0.0, 12.0)
	var max_far_drift := _flat_radius(far_enemy.global_position)
	var far_debuffed := arena.is_domain_debuff_active_on(far_enemy)
	for _i in range(12):
		await get_tree().physics_frame
		await get_tree().process_frame
		max_far_drift = maxf(max_far_drift, _flat_radius(far_enemy.global_position))
		far_debuffed = far_debuffed or arena.is_domain_debuff_active_on(far_enemy)
	var after_r := _flat_radius(near_enemy.global_position - CAST_CENTER)
	_check(after_r <= 17.5, "GIANT：被捕敌人越界后距施法点 22m -> %.2fm（应 ≤ 17.5m）" % after_r)
	_check(max_far_drift < 0.5, "GIANT：场心敌人未被拉动，最大水平位移 %.3fm" % max_far_drift)
	_check(not far_debuffed, "GIANT：场心敌人始终不受领域减益")

	# 向场心移动，避开站在原点的敌人。
	caster.global_position = Vector3(8.0, 0.0, 4.0)
	await get_tree().physics_frame
	await get_tree().process_frame
	_check(_flat_radius(caster.global_position - CAST_CENTER) > 10.0
		and _flat_radius(arena.get_active_domain_center() - CAST_CENTER) < 0.5
		and _flat_radius(overlay.global_position - CAST_CENTER) < 0.5,
		"GIANT：施法者远离施法点后，判定与表现圆心仍固定在 (28, 0, 12)")

	# 由第二名施法者触发 ArenaMain 的 start_clash 分支，取双方当前位置的中点。
	const MIDPOINT := Vector3(30.0, 0.0, 0.0)
	caster.global_position = Vector3(24.0, 0.0, 0.0)
	near_enemy.global_position = Vector3(36.0, 0.0, 0.0)
	arena.activate_domain(near_enemy, near_enemy.global_position)
	await get_tree().process_frame
	_check(overlay.clash_active, "GIANT：双方展开领域触发 start_clash")
	_check(_flat_radius(arena.get_active_domain_center() - MIDPOINT) < 0.5
		and _flat_radius(overlay.global_position - MIDPOINT) < 0.5,
		"GIANT：对顶判定圆心 %s、表现圆心 %s 距中点 (30, 0, 0) < 0.5m"
		% [arena.get_active_domain_center(), overlay.global_position])
	overlay.cancel_all()
	_check_retarget()

func _check_retarget() -> void:
	# 复用即将清理的 4P 场景，同步步进木桩，不等死亡动画、不触发 KO 流程。
	var ai := arena.p2_ai
	var actor := arena.p2
	var other := arena.fighters[2]
	var last := arena.fighters[3]
	actor.opponent = arena.p1
	ai._physics_process(1.0 / 60.0)
	ai._clock = 5.0
	ai._giant_dash_at = 6.0
	ai.combo_left = 3
	arena.p1.hp = 0.0
	other.global_position = actor.global_position + Vector3.RIGHT * 4.0
	last.global_position = actor.global_position + Vector3.LEFT * 5.0
	ai._physics_process(1.0 / 60.0)
	_check(ai._op == other and actor.opponent == other and ai.combo_left == 0 and ai._clock > 5.0 and ai._giant_dash_at == 6.0,
		"4P 在死亡标记前换敌，清旧连段，保留本局计时")
	last.global_position = actor.global_position + Vector3.LEFT * 3.9
	_check(ai._pick_best_enemy() == other, "4P 近似同分目标不反复切换")
	GameState.match_format = GameState.MatchFormat.TEAM_2V2
	other.team_id = actor.team_id
	ai._physics_process(1.0 / 60.0)
	_check(ai._op == last and actor.opponent == last, "2v2 立即丢弃友方锁定")
	last.is_dead = true
	ai._physics_process(1.0 / 60.0)
	_check(ai._op == null and actor.opponent == null and actor.wish_dir.is_zero_approx(), "2v2 无敌人时清空目标与移动输入")

# ---------------------------------------------------------------------------
# 6. 混合局：同局内 slot 0 与 slot 1 独立选择封闭/开放，双形态共存互不污染
# ---------------------------------------------------------------------------
func _run_mixed_domain_case() -> void:
	print("[DomainModesQA] ===== 6. 混合局封闭/开放共存（slot 0 vs slot 1 独立形态） =====")
	GameState.arena_scale_mode = GameState.ArenaScaleMode.STANDARD
	# 全局默认 CLOSED，slot 1 显式覆盖为 OPEN —— 混合局的关键：全局模式不得干扰槽位独立选择。
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
	GameState.set_slot_domain_barrier(0, GameState.DomainBarrierMode.CLOSED, true)
	GameState.set_slot_domain_barrier(1, GameState.DomainBarrierMode.OPEN, true)
	if not await _spawn_arena():
		_check(false, "加载 Arena.tscn（混合领域场景）")
		return
	_check(GameState.get_slot_domain_barrier(0) == GameState.DomainBarrierMode.CLOSED
		and GameState.get_slot_domain_barrier(1) == GameState.DomainBarrierMode.OPEN,
		"混合局配置：slot0=CLOSED / slot1=OPEN 已生效且未被重置")
	var overlay := arena.domain_overlay
	var p1 := arena.p1
	var p2 := arena.p2
	_check(p1.fighter_slot == 0 and p2.fighter_slot == 1, "DUEL_1V1 槽位映射 p1=slot0 / p2=slot1")

	# 6a) slot 0（CLOSED）展开 → 封闭结界 17.5m，特写角标「封闭结界」
	arena.activate_domain(p1, p1.global_position)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check(overlay.is_active and overlay.owner_fighter == p1, "6a slot0 展开后领域激活且释放者为 p1")
	_check(is_equal_approx(overlay.active_radius, GameState.DOMAIN_RADIUS_CLOSED),
		"6a slot0(CLOSED) active_radius=%.2fm ≈ 17.5m" % overlay.active_radius)
	_check(overlay.is_closed_barrier and arena.is_domain_closed_barrier(), "6a slot0(CLOSED) is_closed_barrier == true（overlay + ArenaDomainBarrier 一致）")
	_check(arena.domain_cutin._banner_mode_tag.text == "【封闭结界 · 困敌】",
		"6a DomainCutin 角标显示封闭结界（实际=%s）" % arena.domain_cutin._banner_mode_tag.text)
	overlay.cancel_all()
	await get_tree().process_frame
	await get_tree().physics_frame

	# 6b) slot 1（OPEN）展开 → 开放领域 25.5m，特写角标「开放领域」
	arena.activate_domain(p2, p2.global_position)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check(overlay.is_active and overlay.owner_fighter == p2, "6b slot1 展开后领域激活且释放者为 p2")
	_check(is_equal_approx(overlay.active_radius, GameState.DOMAIN_RADIUS_OPEN),
		"6b slot1(OPEN) active_radius=%.2fm ≈ 25.5m" % overlay.active_radius)
	_check(not overlay.is_closed_barrier and not arena.is_domain_closed_barrier(), "6b slot1(OPEN) is_closed_barrier == false（overlay + ArenaDomainBarrier 一致）")
	_check(arena.domain_cutin._banner_mode_tag.text == "【开放领域 · 无壁】",
		"6b DomainCutin 角标显示开放领域（实际=%s）" % arena.domain_cutin._banner_mode_tag.text)
	_check(GameState.get_slot_domain_barrier(0) == GameState.DomainBarrierMode.CLOSED
		and GameState.get_slot_domain_barrier(1) == GameState.DomainBarrierMode.OPEN
		and GameState.domain_barrier_mode == GameState.DomainBarrierMode.CLOSED,
		"6b 两次展开后槽位与全局配置互不污染")
	overlay.cancel_all()
	await get_tree().process_frame
	await get_tree().physics_frame

	# 6c) 反向：slot 0 = OPEN、slot 1 = CLOSED，双形态独立生效
	GameState.set_slot_domain_barrier(0, GameState.DomainBarrierMode.OPEN, true)
	GameState.set_slot_domain_barrier(1, GameState.DomainBarrierMode.CLOSED, true)
	arena.activate_domain(p1, p1.global_position)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check(overlay.is_active and not overlay.is_closed_barrier
		and is_equal_approx(overlay.active_radius, GameState.DOMAIN_RADIUS_OPEN),
		"6c 反向 slot0(OPEN) → is_closed_barrier=false, r=%.2fm ≈ 25.5m" % overlay.active_radius)
	_check(arena.domain_cutin._banner_mode_tag.text == "【开放领域 · 无壁】",
		"6c DomainCutin 角标显示开放领域（实际=%s）" % arena.domain_cutin._banner_mode_tag.text)
	overlay.cancel_all()
	await get_tree().process_frame
	await get_tree().physics_frame
	arena.activate_domain(p2, p2.global_position)
	await get_tree().process_frame
	await get_tree().physics_frame
	_check(overlay.is_active and overlay.is_closed_barrier
		and is_equal_approx(overlay.active_radius, GameState.DOMAIN_RADIUS_CLOSED),
		"6c 反向 slot1(CLOSED) → is_closed_barrier=true, r=%.2fm ≈ 17.5m" % overlay.active_radius)
	_check(arena.domain_cutin._banner_mode_tag.text == "【封闭结界 · 困敌】",
		"6c DomainCutin 角标显示封闭结界（实际=%s）" % arena.domain_cutin._banner_mode_tag.text)
	_check(GameState.get_slot_domain_barrier(0) == GameState.DomainBarrierMode.OPEN
		and GameState.get_slot_domain_barrier(1) == GameState.DomainBarrierMode.CLOSED
		and GameState.domain_barrier_mode == GameState.DomainBarrierMode.CLOSED,
		"6c 反向后槽位独立选择保持，全局默认未被污染")
	overlay.cancel_all()
	await get_tree().process_frame
	# 恢复槽位定制与全局默认，避免污染其他用例。
	GameState.reset_slot_customizations()
	GameState.domain_barrier_mode = GameState.DomainBarrierMode.CLOSED
