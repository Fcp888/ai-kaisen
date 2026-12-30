extends RefCounted
## 竞技场设置面板、鼠标捕获、触控与快捷键路由、HUD/小地图同步、训练场入口与战绩结算。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")


static func toggle_in_match_settings(arena: ArenaMain) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.settings_panel) or not ArenaMain._live(arena.hud):
		return
	if arena.settings_panel.visible:
		arena.settings_panel.close_panel()
		return
	if arena.match_state == "ko" or arena.hud.result_panel.visible or KeybindManager.is_rebind_open:
		return
	if arena.hud.help_card_visible():
		arena.hud.toggle_help_card()
	var lan_live: bool = NetworkManager.is_lan_active()
	arena.settings_panel.set_in_match_mode(true, lan_live)
	arena._mouse_before_settings = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	arena._clear_local_virtual_move()
	if arena.hud != null and arena.hud.has_method("set_modal_blocked"):
		arena.hud.set_modal_blocked(true)
	if not lan_live:
		arena.get_tree().paused = true
	arena.settings_panel.open_panel()


static func toggle_camera_settings(arena: ArenaMain) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.hud) or not ArenaMain._live(arena.hud.camera_settings_panel):
		return
	var panel: CameraSettingsPanel = arena.hud.camera_settings_panel
	if panel.visible:
		panel.close_panel()
		return
	if arena.match_state in ["ko", "over"] or arena.hud.result_panel.visible or KeybindManager.is_rebind_open:
		return
	if ArenaMain._live(arena.settings_panel) and arena.settings_panel.visible:
		arena.settings_panel.close_panel()
	if arena.hud.help_card_visible():
		arena.hud.toggle_help_card()
	arena._clear_local_virtual_move()
	if not arena._is_headless:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	panel.open_panel()


static func can_capture_mouse_context(arena: ArenaMain) -> bool:
	if not arena._arena_live() or arena._is_headless:
		return false
	if arena._is_mobile or GameState.is_touch_controls_active():
		return false
	if arena.get_tree() == null or arena.get_tree().current_scene != arena:
		return false
	if arena.match_state != "fighting" or not arena._window_focused:
		return false
	if arena._touch_settings_or_keybind_open():
		return false
	if ArenaMain._live(arena.hud):
		if arena.hud.help_card_visible():
			return false
		if arena.hud.result_panel != null and arena.hud.result_panel.visible:
			return false
	if ArenaMain._live(arena.domain_cutin) and arena.domain_cutin.is_playing_cutin():
		return false
	return true


static func release_mouse_capture(arena: ArenaMain) -> void:
	if not arena._is_headless and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


static func sync_mouse_capture(arena: ArenaMain) -> void:
	if arena._is_headless or not arena._arena_live():
		return
	if arena.get_tree() == null or arena.get_tree().current_scene != arena:
		return
	if arena._mouse_capture_armed and arena._can_capture_mouse_context() and not Input.is_key_pressed(KEY_ALT):
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


static func on_settings_closed(arena: ArenaMain) -> void:
	if not arena._arena_live():
		return
	if ArenaMain._live(arena.hud) and arena.hud.has_method("set_modal_blocked"):
		arena.hud.set_modal_blocked(false)
	if not NetworkManager.is_lan_active():
		arena.get_tree().paused = false
	if arena._can_capture_mouse_context():
		arena._mouse_capture_armed = true
		arena._sync_mouse_capture()
	else:
		Input.mouse_mode = arena._mouse_before_settings


static func touch_settings_or_keybind_open(arena: ArenaMain) -> bool:
	if KeybindManager.is_rebind_open:
		return true
	if arena.settings_panel != null and is_instance_valid(arena.settings_panel) and arena.settings_panel.visible:
		return true
	if arena.hud != null and is_instance_valid(arena.hud):
		if ArenaMain._live(arena.hud.keybind_panel) and arena.hud.keybind_panel.visible:
			return true
		if ArenaMain._live(arena.hud.camera_settings_panel) and arena.hud.camera_settings_panel.visible:
			return true
	return false


static func touch_move_blocked(arena: ArenaMain) -> bool:
	if arena.match_state != "fighting" or arena._touch_settings_or_keybind_open():
		return true
	if arena.hud != null and is_instance_valid(arena.hud):
		if arena.hud.help_card_visible():
			return true
		if arena.hud.result_panel != null and arena.hud.result_panel.visible:
			return true
	return false


static func clear_local_virtual_move(arena: ArenaMain) -> void:
	var me: FighterController = arena.get_local_fighter()
	if me != null and is_instance_valid(me) and me.virtual_move_vec != Vector2.ZERO:
		me.set_virtual_move(Vector2.ZERO)


static func on_touch_move_changed(arena: ArenaMain, vec: Vector2) -> void:
	var me: FighterController = arena.get_local_fighter()
	if me == null or not is_instance_valid(me) or not me.has_method("set_virtual_move"):
		return
	me.set_virtual_move(Vector2.ZERO if arena._touch_move_blocked() else vec)


static func on_touch_action_triggered(arena: ArenaMain, action: String) -> void:
	if action == "camera_recenter":
		arena.cam_user_yaw = 0.0
		arena.cam_user_pitch = 0.0
		if is_instance_valid(AudioManager):
			AudioManager.play("ui_click", -10.0)
		return
	if action == "cycle_target":
		if not arena._cycle_spectate_target():
			arena.cycle_local_target()
		return
	if arena.match_state != "fighting":
		return
	var me: FighterController = arena.get_local_fighter()
	if me != null and is_instance_valid(me) and me.has_method("trigger_virtual_action"):
		me.trigger_virtual_action(action)


static func on_glow_changed(arena: ArenaMain, enabled: bool) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.arena_builder):
		return
	var world_env: WorldEnvironment = arena.arena_builder.world_env
	if ArenaMain._live(world_env) and world_env.environment:
		world_env.environment.glow_enabled = enabled


static func unhandled_input(arena: ArenaMain, event: InputEvent) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.hud) or not ArenaMain._live(arena.settings_panel) or arena.match_state == "ko":
		return
	if GameState.mode == GameState.GameMode.TRAINING and event is InputEventKey and event.pressed and not event.echo:
		if not KeybindManager.is_rebind_open and not arena.settings_panel.visible and not arena.hud.help_card_visible():
			if event.keycode == KEY_F3 or event.physical_keycode == KEY_F3:
				arena.get_viewport().set_input_as_handled()
				arena.hud.cycle_training_spot()
				return
			if event.keycode == KEY_F2 or event.physical_keycode == KEY_F2 or event.keycode == KEY_BACKSPACE:
				arena.get_viewport().set_input_as_handled()
				arena._reset_training()
				return
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE:
			arena.get_viewport().set_input_as_handled()
			if ArenaMain._live(arena.hud.camera_settings_panel) and arena.hud.camera_settings_panel.visible:
				arena.hud.camera_settings_panel.close_panel()
			elif ArenaMain._live(arena.hud.keybind_panel) and arena.hud.keybind_panel.visible:
				arena.hud.keybind_panel.close_panel()
			elif arena.hud.help_card_visible():
				arena.hud.toggle_help_card()
			elif arena.hud.result_panel.visible:
				arena._return_to_menu()
			else:
				arena._toggle_in_match_settings()
			return
		if event.keycode == KEY_F1 or event.physical_keycode == KEY_F1:
			if not arena.settings_panel.visible and arena.hud.has_method("toggle_help_card"):
				arena.hud.toggle_help_card()
				arena.get_viewport().set_input_as_handled()
			return
		if event.keycode == KEY_F4 or event.physical_keycode == KEY_F4:
			arena.get_viewport().set_input_as_handled()
			arena._toggle_camera_settings()
			return
	if KeybindManager.is_rebind_open or arena.settings_panel.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_M or event.physical_keycode == KEY_M):
		if AudioManager.has_method("toggle_mute_all"):
			var muted: bool = AudioManager.toggle_mute_all()
			if arena.hud != null and arena.hud.has_method("push_event"):
				arena.hud.push_event("已静音全部音频 [M]" if muted else "已恢复音频 [M]", Color("#f5b942") if muted else Color("#2ed5a8"))
			arena.get_viewport().set_input_as_handled()
			return
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN] and arena.match_state == "fighting":
			var now_w: int = Time.get_ticks_msec()
			if now_w - arena._last_wheel_switch_ms >= ArenaMain.WHEEL_SWITCH_DEBOUNCE_MSEC:
				arena._last_wheel_switch_ms = now_w
				if not arena._cycle_spectate_target():
					arena.cycle_local_target(-1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
			arena.get_viewport().set_input_as_handled()
			return
		if mb.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE] and not Input.is_key_pressed(KEY_ALT):
			if arena._can_capture_mouse_context() and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
				arena._mouse_capture_armed = true
				arena._sync_mouse_capture()
	if event is InputEventMouseMotion and event.relative.is_finite():
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			arena.apply_mouse_camera_delta(event.relative)
	if event is InputEventKey and event.pressed and not event.echo:
		var kc: Key = event.keycode
		var pkc: Key = event.physical_keycode
		var is_cycle_key: bool = kc in [KEY_G, KEY_KP_ADD] or pkc in [KEY_G, KEY_KP_ADD]
		var is_tab_key: bool = kc == KEY_TAB or pkc == KEY_TAB
		if is_cycle_key or (is_tab_key and arena._can_spectate_local(arena.get_local_fighter())):
			if arena._cycle_spectate_target():
				arena.get_viewport().set_input_as_handled()
			elif is_cycle_key:
				arena.cycle_local_target(1)


static func set_cutin_dim(arena: ArenaMain, playing: bool) -> void:
	if playing:
		arena._clear_local_virtual_move()
	if playing == arena._last_cutin_dim:
		return
	arena._last_cutin_dim = playing
	if arena.hud != null and arena.hud.has_method("set_cutin_dim"):
		arena.hud.call("set_cutin_dim", playing)


static func sync_stage_fireflies(arena: ArenaMain) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.arena_builder):
		return
	var stage_id: String = arena.arena_builder.current_stage_id
	var has_fireflies: bool = stage_id == CombatIds.STAGE_BAMBOO_VALLEY or stage_id == CombatIds.STAGE_STAR_TEMPLE
	var target: String = stage_id if has_fireflies and not arena._is_low_perf() else ""
	if target == arena._firefly_stage:
		return
	arena._firefly_stage = target
	if is_instance_valid(arena._stage_fireflies):
		arena._stage_fireflies.hide()
		arena._stage_fireflies.queue_free()
		arena._stage_fireflies = null
	if not target.is_empty():
		arena._stage_fireflies = VfxLib.spawn_stage_fireflies(arena, Vector3(0, 1.6, 0), 1.6, false)


static func sync_match_hud(arena: ArenaMain) -> void:
	var now: int = Time.get_ticks_msec()
	if NetworkManager.is_hosting or NetworkManager.is_client_connected:
		if now >= arena._next_lan_badge_ms:
			arena._next_lan_badge_ms = now + 500
			if arena.hud != null and arena.hud.has_method("set_lan_status_badge"):
				arena.hud.call("set_lan_status_badge", NetworkManager.get_status_badge_text())
		# 房主每 150ms 兜底向全房同步所有角色的权威血蓝/生死/状态，防止任何角色血条或状态漂移。
		if NetworkManager.is_lan_active() and NetworkManager.is_hosting and arena.match_state == "fighting" \
				and now >= arena._next_lan_vitals_ms and not arena.multiplayer.get_peers().is_empty():
			arena._next_lan_vitals_ms = now + 150
			for f: FighterController in arena.fighters:
				if ArenaMain._live(f):
					f.rpc("_rpc_apply_auth_vitals", f.hp, f.mp, f.ult, f.is_dead, f.silence_timer, f.overload_timer, "", Color.WHITE)
	# 战术雷达小地图：50ms（0.05s）节流同步；has_method + call 保护，兼容 HUD 并行接口。
	if now >= arena._next_minimap_ms:
		arena._next_minimap_ms = now + 50
		if arena.hud != null and arena.hud.has_method("update_minimap"):
			var arena_r: float = arena.get_arena_radius()
			var has_domain: bool = arena.domain_overlay != null and is_instance_valid(arena.domain_overlay)
			var dom_active: bool = has_domain and arena.domain_overlay.is_active
			var dom_col: Color = Color(0.35, 0.88, 1.0)
			if dom_active:
				var dom_cid: String = arena.domain_overlay.active_char_id
				if dom_cid == "" and arena.domain_overlay.owner_fighter != null and is_instance_valid(arena.domain_overlay.owner_fighter):
					dom_cid = str(arena.domain_overlay.owner_fighter.get("char_id"))
				if dom_cid != "":
					dom_col = GameState.get_domain(dom_cid).get("primary", dom_col)
			var domain_info: Dictionary = {
				"active": dom_active,
				"center": arena.get_active_domain_center() if dom_active else Vector3.ZERO,
				"radius": float(arena.domain_overlay.active_radius) if dom_active else GameState.DOMAIN_RADIUS_OPEN,
				"closed": bool(arena.domain_overlay.is_closed_barrier) if dom_active else true,
				"color": dom_col,
			}
			arena.hud.call("update_minimap", arena_r, arena.fighters, arena.get_local_fighter(), domain_info, arena.get_tree().get_nodes_in_group("pickup"))


static func setup_training(arena: ArenaMain) -> void:
	if arena.hud.has_method("set_training_visible"):
		arena.hud.set_training_visible(true)
	if arena.hud.has_signal("training_toggle_changed"):
		arena.hud.connect("training_toggle_changed", arena._training_option)
	if arena.hud.has_signal("training_reset_pos_requested"):
		arena.hud.connect("training_reset_pos_requested", arena._reset_training)
	# HUD 的按钮初始状态需要与跨场景保留的训练选项一致。
	if arena.hud.get("_lab") != null:
		arena.hud._dummy_mode = GameState.training_dummy_mode
		for button: Node in arena.hud._lab.find_children("*", "Button", true, false):
			var btn: Button = button as Button
			if btn == null:
				continue
			if btn.text == "无限蓝/大招":
				btn.set_pressed_no_signal(GameState.training_infinite_mp)
			elif btn.text == "零CD":
				btn.set_pressed_no_signal(GameState.training_zero_cd)
			elif btn.text.begins_with("木桩"):
				btn.text = "木桩: " + HUD.DUMMY_NAMES[arena.hud._dummy_mode]
	arena._dummy_hp = arena.p2.hp
	arena.p2.hp_changed.connect(arena._track_dummy_hp)


static func queue_match_history(arena: ArenaMain, me: FighterController, result: String) -> void:
	if arena._history_queued or result.is_empty() or arena.match_state != "over":
		return
	if Engine.is_editor_hint() or arena.get_tree().current_scene != arena or arena.scene_file_path != "res://scenes/Arena.tscn":
		return
	if GameState.mode not in [GameState.GameMode.VS_AI, GameState.GameMode.LAN_HOST, GameState.GameMode.LAN_CLIENT]:
		return
	var enemies: PackedStringArray = PackedStringArray()
	for f: FighterController in arena.fighters:
		if f != me and not GameState.are_allies(f.team_id, me.team_id, GameState.match_format):
			enemies.append(str(GameState.get_char(f.char_id)["name"]))
	var stage_id: String = arena.arena_builder.current_stage_id
	var diff: String = "局域网"
	if GameState.mode == GameState.GameMode.VS_AI:
		diff = arena._history_diff_label()
	var entry: Dictionary = {
		"result": result, "player_char": str(GameState.get_char(me.char_id)["name"]),
		"enemy_char": "、".join(enemies), "stage_name": str(GameState.STAGE_META.get(stage_id, {}).get("name", stage_id)),
		"format_label": arena._format_label, "diff_name": diff, "duration_sec": arena.match_time,
		"max_combo": me.max_combo_reached, "damage_dealt": me.total_damage_dealt, "domains": me.domains_cast_count,
		"rank": arena._compute_history_rank(me, result), "rule_tag": arena._history_rule_tag(),
	}
	arena._history_queued = true
	ArenaMain._save_match.call_deferred(entry)


static func compute_history_rank(me: FighterController, result: String) -> String:
	if not is_instance_valid(me):
		return ""
	var has_hp: bool = me.max_hp > 0.0
	var hp_ratio: float = clampf(me.hp / me.max_hp, 0.0, 1.0) if has_hp else 0.0
	return HistoryStore.compute_result_rank(result, has_hp, hp_ratio, me.max_combo_reached, float(roundi(me.total_damage_dealt)), me.domains_cast_count)


static func history_diff_label(arena: ArenaMain) -> String:
	var min_d: int = GameState.AI_DIFFICULTY_MAX
	var max_d: int = 0
	var found: bool = false
	for f: FighterController in arena.fighters:
		if ArenaMain._live(f) and f.is_ai:
			var d: int = GameState.get_slot_ai_difficulty(f.fighter_slot)
			min_d = mini(min_d, d)
			max_d = maxi(max_d, d)
			found = true
	if not found:
		return GameState.get_ai_difficulty_name(GameState.ai_difficulty)
	if min_d == max_d:
		return GameState.get_ai_difficulty_name(min_d)
	return "%s~%s" % [GameState.get_ai_difficulty_name(min_d), GameState.get_ai_difficulty_name(max_d)]


static func history_rule_tag(arena: ArenaMain) -> String:
	var has_closed: bool = false
	var has_open: bool = false
	for f: FighterController in arena.fighters:
		if ArenaMain._live(f):
			if GameState.get_slot_domain_barrier(f.fighter_slot) == GameState.DomainBarrierMode.OPEN:
				has_open = true
			else:
				has_closed = true
	var domain_tag: String = "封闭"
	if has_closed and has_open:
		domain_tag = "混合"
	elif has_open:
		domain_tag = "开放"
	elif not has_closed:
		domain_tag = "封闭" if GameState.domain_barrier_mode == GameState.DomainBarrierMode.CLOSED else "开放"
	var scale_tag: String = "1×" if GameState.arena_scale_mode == GameState.ArenaScaleMode.STANDARD else "4.5×"
	return domain_tag + "·" + scale_tag


static func save_match(entry: Dictionary) -> void:
	var err: Error = HistoryStore.record_match(entry)
	if err != OK:
		push_warning("战绩保存失败 %s" % error_string(err))


static func show_match_result(arena: ArenaMain, title: String, sub: String, result: String = "") -> void:
	arena._clear_spectate()
	arena._clear_local_virtual_move()
	arena._mouse_capture_armed = false
	arena._release_mouse_capture()
	var me: FighterController = arena.get_local_fighter()
	var stats: Dictionary = {"match_time": arena.match_time}
	if is_instance_valid(me):
		stats["max_combo"] = me.max_combo_reached
		stats["damage_dealt"] = roundi(me.total_damage_dealt)
		stats["domain_count"] = me.domains_cast_count
		arena._queue_match_history(me, result)
	stats["winner_char_id"] = arena._winner.char_id if result in ["胜", "负"] and is_instance_valid(arena._winner) else ""
	arena.hud.show_result(title, sub, stats)
