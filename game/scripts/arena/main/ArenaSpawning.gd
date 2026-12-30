extends RefCounted
## 竞技场场景装配、角色/AI 生成、场景物件破坏、联机断线与退场资源清理。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const ScreenFxLayer = preload("res://scripts/combat/ScreenFxLayer.gd")
const Targeting = preload("res://scripts/arena/main/ArenaTargeting.gd")


static func ready(arena: ArenaMain) -> void:
	arena._is_headless = DisplayServer.get_name() == "headless"
	arena._is_mobile = OS.has_feature("mobile")
	# 断开连接时 NetworkManager 会先重置 mode，离场清理仍须遵守本局的联机限制。
	arena._lan_match = GameState.mode in [GameState.GameMode.LAN_HOST, GameState.GameMode.LAN_CLIENT]
	# 在角色（priority=0）物理步进之后执行结界壁钳制与训练帧采样，保证本帧位置不被二次推出。
	arena.process_physics_priority = 1
	GameState.reset_round_scores()
	if GameState.mode == GameState.GameMode.VS_AI and not NetworkManager.is_lan_active() and GameState.match_format != GameState.MatchFormat.FFA_4P:
		arena._to_win = maxi(1, GameState.match_rounds_to_win)
	Projectile.preload_props()
	arena.arena_builder = ArenaBuilder.new()
	arena.add_child(arena.arena_builder)

	arena.domain_overlay = DomainOverlay.new()
	arena.domain_overlay.arena_ref = arena.arena_builder
	arena.add_child(arena.domain_overlay)

	arena.camera = Camera3D.new()
	arena.camera.fov = arena.base_fov
	arena.camera.far = 220.0
	arena.add_child(arena.camera)

	arena._spawn_fighters()
	var fighter_rids: Array[RID] = []
	for f: FighterController in arena.fighters:
		fighter_rids.append(f.get_rid())
	var lens: SphereShape3D = SphereShape3D.new()
	lens.radius = ArenaMain.CAMERA_SKIN
	arena._camera_probe.shape = lens
	arena._camera_probe.exclude = fighter_rids
	arena._camera_probe.collision_mask = CombatIds.LAYER_WORLD
	arena._shake_noise.frequency = 1.0
	arena._shake_noise.fractal_type = FastNoiseLite.FRACTAL_NONE
	arena._create_lock_reticle()

	arena.hud = HUD.new()
	arena.add_child(arena.hud)
	arena.hud.bind_all_fighters(arena.fighters)
	if GameState.mode == GameState.GameMode.TRAINING:
		arena._setup_training()
	var stage: Dictionary = GameState.STAGE_META.get(arena.arena_builder.current_stage_id, {})
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		arena._format_label = "2v2"
	elif GameState.match_format == GameState.MatchFormat.FFA_4P:
		arena._format_label = "4P"
	elif GameState.mode == GameState.GameMode.TRAINING:
		arena._format_label = "训练"
	arena.hud.set_stage_label(str(stage.get("name", arena.arena_builder.current_stage_id)), arena._format_label)
	arena._sync_score()
	arena.domain_cutin = DomainCutin.new()
	arena.add_child(arena.domain_cutin)
	# 第三批全屏屏效层（layer=35，闲时 0 开销）；低配探针指向 SettingsPanel.perf_mode_enabled。
	arena.screen_fx = ScreenFxLayer.new()
	arena.screen_fx.low_perf_probe = arena._is_low_perf
	# 屏效按 delta / Engine.time_scale 计时。先消费本帧 delta，再由竞技场切换下一帧的倍率。
	arena.screen_fx.process_priority = arena.process_priority - 1
	arena.add_child(arena.screen_fx)
	arena._update_camera(0.0, true)
	if arena.hud.has_signal("rematch_requested"):
		arena.hud.connect("rematch_requested", arena._restart_match)
	elif arena.hud.has_signal("rematch_pressed"):
		arena.hud.connect("rematch_pressed", arena._restart_match)
	if arena.hud.has_signal("return_lobby_requested"):
		arena.hud.connect("return_lobby_requested", arena._return_to_menu)
	elif arena.hud.has_signal("menu_pressed"):
		arena.hud.connect("menu_pressed", arena._return_to_menu)
	# 触控摇杆 / 动作 / 右半屏视角（has_signal 守卫，兼容 HUD 并行接入顺序）
	if arena.hud.has_signal("touch_move_changed"):
		arena.hud.connect("touch_move_changed", arena._on_touch_move_changed)
	if arena.hud.has_signal("touch_action_triggered"):
		arena.hud.connect("touch_action_triggered", arena._on_touch_action_triggered)
	if arena.hud.has_signal("touch_camera_dragged"):
		arena.hud.connect("touch_camera_dragged", arena._on_touch_camera_dragged)
	# Route F1 through the arena so it respects the settings overlay in LAN.
	arena.hud.set_process_unhandled_input(false)
	arena.hud.settings_requested.connect(arena._toggle_in_match_settings)
	# SettingsPanel handles Esc in PROCESS_MODE_ALWAYS while combat is paused.
	arena.settings_panel = SettingsPanel.new()
	arena.hud.add_child(arena.settings_panel)
	arena.settings_panel.restart_requested.connect(arena._restart_match)
	arena.settings_panel.return_menu_requested.connect(arena._return_to_menu)
	arena.settings_panel.closed.connect(arena._on_settings_closed)
	arena.settings_panel.glow_changed.connect(arena._on_glow_changed)
	arena.settings_panel.shake_toggle.toggled.connect(arena._on_shake_changed)
	arena._on_glow_changed(arena.settings_panel.glow_enabled)
	arena._sync_stage_fireflies()
	if not arena._is_headless and not arena._is_low_perf():
		VfxLib.preload_combat_core()
	# 常规非训练局与训练首次进入：亮青 READY（0.65s）弹性横幅 -> intro 结束时金辉 FIGHT!。
	# 训练中途重置位置不再弹 READY/FIGHT!；QA 手动切 fighting 并清空 banner_label 后无任何回调重弹。
	arena.hud.show_banner("READY", Color(0.35, 0.88, 1.0), 0.65)
	arena._show_round_intro(1)
	AudioManager.play("buff", -2.0)

	NetworkManager.peer_disconnected_game.connect(arena._on_peer_left)
	NetworkManager.start_match_signal.connect(arena._on_lan_rematch_started)
	arena._setup_entry_fade()


static func setup_entry_fade(arena: ArenaMain) -> void:
	# 入场黑金淡入：0.26s 丝滑淡出后自毁；无头模式直接跳过，不影响任何无头 QA / 截图帧。
	if arena._is_headless:
		return
	var layer: CanvasLayer = CanvasLayer.new()
	layer.name = "EntryBlackGoldFade"
	layer.layer = 40
	arena.add_child(layer)

	var curtain: Control = Control.new()
	curtain.name = "Curtain"
	curtain.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(curtain)
	curtain.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var bg: ColorRect = ColorRect.new()
	bg.color = Color(0.028, 0.024, 0.018, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain.add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var gold_line: ColorRect = ColorRect.new()
	gold_line.anchor_left = 0.31
	gold_line.anchor_right = 0.69
	gold_line.anchor_top = 0.5
	gold_line.anchor_bottom = 0.5
	gold_line.offset_top = -1.0
	gold_line.offset_bottom = 1.0
	gold_line.color = Color(0.88, 0.70, 0.32, 0.85)
	gold_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	curtain.add_child(gold_line)

	curtain.modulate.a = 1.0
	arena._entry_fade = layer.create_tween()
	arena._entry_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	arena._entry_fade.tween_property(curtain, "modulate:a", 0.0, 0.26)
	arena._entry_fade.tween_callback(layer.queue_free)


static func spawn_fighters(arena: ArenaMain) -> void:
	arena.fighters.clear()
	arena.ai_controllers.clear()
	arena._local_fighter = null
	var is_lan: bool = NetworkManager.is_lan_active()
	var spawns: Array[Vector3] = arena.arena_builder.get_spawn_points()
	var roster: Array = GameState.get_match_roster()
	# 兼容单人直接切入训练场/VS_AI，确保 slot 0 为本地玩家、slot 1..N 为对手/队友
	if roster.is_empty():
		roster = [
			{"slot": 0, "char_id": GameState.get_slot_char(0), "team": 0, "peer_id": 1, "is_ai": false,
				"barrier_mode": GameState.get_slot_domain_barrier(0), "ai_difficulty": GameState.get_slot_ai_difficulty(0)},
			{"slot": 1, "char_id": GameState.get_slot_char(1), "team": 1, "peer_id": 0, "is_ai": true,
				"barrier_mode": GameState.get_slot_domain_barrier(1), "ai_difficulty": GameState.get_slot_ai_difficulty(1)},
		]
	var local_peer_id: int = arena.multiplayer.get_unique_id() if is_lan else 1
	for i: int in range(roster.size()):
		var entry: Dictionary = roster[i]
		var slot: int = int(entry.get("slot", i))
		var cid: String = str(entry.get("char_id", GameState.get_slot_char(slot)))
		var team: int = int(entry.get("team", slot))
		var peer_id: int = int(entry.get("peer_id", 0))
		var is_local: bool = (peer_id == local_peer_id) if is_lan else (slot == 0)
		var is_ai_slot: bool = (not is_local) and (not is_lan or peer_id == 0)
		if GameState.mode == GameState.GameMode.TRAINING and slot > 0:
			is_ai_slot = true

		var f: FighterController = FighterController.new()
		f.name = "Fighter_P%d" % (slot + 1)
		f.position = spawns[slot % spawns.size()]
		f.rotation.y = atan2(-f.position.x, -f.position.z)
		arena.add_child(f)
		f.setup_fighter(cid, slot, is_local, is_ai_slot, arena)
		f.owner_peer_id = peer_id
		f.domain_barrier_mode = int(entry.get("barrier_mode", GameState.get_slot_domain_barrier(slot)))
		f.net_target_pos = f.global_position
		f.net_target_yaw = f.rotation.y
		f.team_id = team
		f.defeated.connect(arena._on_fighter_defeated)
		f.hp_changed.connect(arena._on_fighter_hp_changed_direction.bind(f))
		# 空中位移次数信号（并行 agent 新增，has_signal + 4 参守卫，零竞态）：仅本地角色转发 HUD 豆点徽章。
		if is_local and f.has_signal("air_charges_changed"):
			for sig: Dictionary in f.get_signal_list():
				if str(sig.get("name", "")) == "air_charges_changed" and (sig.get("args", []) as Array).size() == 4:
					f.connect("air_charges_changed", arena._on_air_charges_changed)
					break
		arena._hp_watch_prev[f.get_instance_id()] = f.hp
		arena.fighters.append(f)
		if is_local:
			arena._local_fighter = f

		# 联机局内仅房主创建并驱动 AI，客机只同步房主的 AI 状态与招式；每个 AI 槽位采用独立难度。
		if is_ai_slot and (not is_lan or NetworkManager.is_hosting):
			var ai: FighterAI = FighterAI.new()
			arena.add_child(ai)
			var slot_diff: int = 0 if GameState.mode == GameState.GameMode.TRAINING else int(entry.get("ai_difficulty", GameState.get_slot_ai_difficulty(slot)))
			ai.setup(f, slot_diff)
			arena.ai_controllers.append(ai)

	arena.p1 = arena.fighters[0] if arena.fighters.size() > 0 else null
	arena.p2 = arena.fighters[1] if arena.fighters.size() > 1 else null
	arena.p2_ai = arena.ai_controllers[0] if arena.ai_controllers.size() > 0 else null

	for f: FighterController in arena.fighters:
		f.opponent = arena._pick_initial_enemy(f)

	arena._connect_stage_props()

	var me: FighterController = arena.get_local_fighter()
	var foe: FighterController = me.opponent if me != null else null
	if me and foe:
		var back: Vector3 = (me.global_position - foe.global_position).normalized()
		var cam_offset: Vector3 = back * 8.6 + Vector3(0, 4.2, 0)
		arena.free_cam_yaw = atan2(cam_offset.x, cam_offset.z)
		arena.cam_current_pos = me.global_position + cam_offset
		arena.cam_current_look = foe.global_position + Vector3(0, 1.3, 0)


static func connect_stage_props(arena: ArenaMain) -> void:
	for prop: StageProps.DestructibleProp in arena.arena_builder.get_destructibles():
		if not prop.prop_broken.is_connected(arena._on_stage_prop_broken):
			prop.prop_broken.connect(arena._on_stage_prop_broken)


static func on_stage_prop_broken(arena: ArenaMain, prop: Node3D, pos: Vector3, kind: String, _drop: String) -> void:
	if not arena._arena_live() or not ArenaMain._live(prop):
		return
	var is_core: bool = (kind == "cooling_core")
	arena.spawn_shockwave(pos + Vector3(0, 0.3, 0), Color(1.0, 0.44, 0.22) if is_core else Color(0.32, 0.88, 1.0), 8.5 if is_core else 5.2)
	arena.spawn_fx_burst(pos + Vector3(0, 1.2, 0), Color(1.0, 0.56, 0.24) if is_core else Color(0.42, 0.90, 1.0), 20, 0.45, 0.55)
	if is_core:
		arena.add_screen_shake(0.42)
		# 联机局内散热核心爆炸的过载/伤害由房主权威结算，客机只播特效，杜绝双端过载状态漂移。
		if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
			return
		for f: FighterController in arena.get_fighters():
			if f == null or not is_instance_valid(f) or f.is_dead:
				continue
			if f.global_position.distance_to(pos) <= 7.2 and f.invuln_timer <= 0.0:
				var away: Vector3 = f.global_position - pos
				away.y = 0.0
				away = away.normalized() if away.length_squared() > 0.01 else Vector3.RIGHT
				f.apply_overload(1.4)
				f.take_hit(65.0, away * 12.0 + Vector3(0, 4.5, 0), true, null, 0.0)


static func on_peer_left(arena: ArenaMain, _id: int) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.hud):
		return
	arena.match_state = "over"
	arena._clear_attacks()
	arena._clear_domain_trap_state()
	arena._clear_popups()
	if is_instance_valid(arena.screen_fx):
		arena.screen_fx.clear_all()
	for f: FighterController in arena.get_fighters():
		f._clear_orbit_orbs()
		f.stop_round_actions()
		f.set_physics_process(false)
	arena._clear_spectate()
	arena._clear_local_virtual_move()
	arena._sync_first_person_model(null, false)
	Targeting.reset_targeting(arena)
	if ArenaMain._live(arena.lock_reticle):
		arena.lock_reticle.hide()
	arena.hud.clear_domain_badges()
	if arena.hud.has_method("update_domain_clash"):
		arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
	arena._winner = null
	arena._ko_loser = null
	arena._restore_normal_speed()
	arena._duck_bgm(false)
	if ArenaMain._live(arena.settings_panel):
		arena.settings_panel.close_panel()
	arena._show_match_result("对手已断开连接", "点击返回大厅重新建房或单人开打")


static func on_lan_rematch_started(arena: ArenaMain, _p1_char: String, _p2_char: String) -> void:
	if not arena._arena_live() or not NetworkManager.is_lan_active() or NetworkManager.is_hosting:
		return
	arena._exiting = true
	arena._clear_attacks()
	arena._clear_spectate()
	arena._clear_local_virtual_move()
	arena._mouse_capture_armed = false
	arena._release_mouse_capture()
	arena.get_tree().paused = false
	arena._restore_normal_speed()
	arena.get_tree().reload_current_scene()


static func disconnect_match_signals(arena: ArenaMain) -> void:
	if is_instance_valid(NetworkManager):
		if NetworkManager.peer_disconnected_game.is_connected(arena._on_peer_left):
			NetworkManager.peer_disconnected_game.disconnect(arena._on_peer_left)
		if NetworkManager.start_match_signal.is_connected(arena._on_lan_rematch_started):
			NetworkManager.start_match_signal.disconnect(arena._on_lan_rematch_started)
	# 使用连接时的原始 Callable，包含 hp_changed.bind(f) 和 HUD 的兼容信号。
	# 只处理本场子树发往 Arena 的连接，保留外部观察者及子节点自己的清理逻辑。
	for link: Dictionary in arena.get_incoming_connections():
		var event: Signal = link["signal"]
		var source: Node = event.get_object() as Node
		var callback: Callable = link["callable"]
		if is_instance_valid(source) and arena.is_ancestor_of(source) and event.is_connected(callback):
			event.disconnect(callback)


static func exit_tree(arena: ArenaMain) -> void:
	arena._exiting = true
	arena._restore_normal_speed()
	arena._disconnect_match_signals()
	if arena._entry_fade != null and arena._entry_fade.is_valid():
		arena._entry_fade.kill()
	arena._entry_fade = null
	# 子节点已先离树。不要再触发领域结算、操作相机、重建 HUD 或逐个释放仍挂在父节点下的子树。
	# 弹体、独立命中特效和子 Timer 都由父节点递归销毁。
	arena.rain_timers.clear()
	arena._clear_round_fx()
	if is_instance_valid(arena.screen_fx):
		arena.screen_fx.clear_all()
	arena._domain_trapped_ids.clear()
	arena._domain_wall_last_fx_frame.clear()
	arena._domain_overload_ids.clear()
	arena._hp_watch_prev.clear()
	arena._winner = null
	arena._ko_loser = null
	arena._spectate_target = null
	arena.soft_lock_target = null
	arena._last_unlocked_target = null
	arena._reticle_mat = null
	# 第一人称隐藏的头模在退场前务必恢复，避免角色以隐形状态进入下一场景。
	if arena._fp_hidden_fighter != null and is_instance_valid(arena._fp_hidden_fighter) and is_instance_valid(arena._fp_hidden_fighter.model_root):
		arena._fp_hidden_fighter.model_root.visible = true
	arena._fp_hidden_fighter = null
	if not arena._is_headless:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	arena._camera_probe.exclude = []
	# 只兜底回收本场创建、已失去父节点的对象，已被重新挂载的节点归新父节点管理。
	var owned: Array = [arena.arena_builder, arena.domain_overlay, arena.domain_cutin, arena.screen_fx, arena.camera,
		arena.lock_reticle, arena._reticle_diamond, arena._reticle_ring, arena._stage_fireflies, arena.settings_panel, arena.hud]
	if is_instance_valid(arena.hud):
		owned.append(arena.hud.keybind_panel)
		owned.append(arena.hud.camera_settings_panel)
	owned.append_array(arena.fighters)
	owned.append_array(arena.ai_controllers)
	for node: Variant in owned:
		if is_instance_valid(node) and node.get_parent() == null and not node.is_inside_tree():
			node.free()
	arena.fighters.clear()
	arena.ai_controllers.clear()
	arena._local_fighter = null
	arena.p1 = null
	arena.p2 = null
	arena.p2_ai = null
	arena.camera = null
	arena.lock_reticle = null
	arena._reticle_diamond = null
	arena._reticle_ring = null
	arena._stage_fireflies = null
	arena.arena_builder = null
	arena.domain_overlay = null
	arena.domain_cutin = null
	arena.screen_fx = null
	arena.settings_panel = null
	arena.hud = null
	ArenaMain.clear_combat_caches()
	arena._duck_bgm(false)
	if arena.is_inside_tree():
		arena.get_tree().paused = false


static func restart_match(arena: ArenaMain) -> void:
	if not arena._arena_live():
		return
	arena._exiting = true
	arena._clear_attacks()
	arena._clear_spectate()
	arena._clear_local_virtual_move()
	arena._mouse_capture_armed = false
	arena._release_mouse_capture()
	arena.get_tree().paused = false
	arena._restore_normal_speed()
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting:
		NetworkManager.host_start_match()
	arena.get_tree().reload_current_scene()


static func return_to_menu(arena: ArenaMain) -> void:
	if not arena._arena_live():
		return
	arena._exiting = true
	arena._clear_attacks()
	arena._clear_spectate()
	arena._clear_local_virtual_move()
	arena._mouse_capture_armed = false
	arena._release_mouse_capture()
	arena.get_tree().paused = false
	NetworkManager.close_connection()
	arena._restore_normal_speed()
	arena.get_tree().change_scene_to_file("res://scenes/MainMenu.tscn")
