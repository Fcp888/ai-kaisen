extends RefCounted
## 判定退场与胜负，处理 KO、局间清场和下一局开场。

const VictoryFireworksFx = preload("res://scripts/arena/main/VictoryFireworksFx.gd")
const INTRO_SECONDS := 1.6
const READY_SECONDS := 0.24
const KO_MSEC := 1100


static func on_fighter_defeated(arena: ArenaMain, loser: FighterController) -> void:
	if not arena._arena_live() or not ArenaMain._live(loser) \
			or not ArenaMain._live(arena.hud) or not ArenaMain._live(arena.p1) or arena.match_state in ["over", "ko"]:
		return
	# 联机局内仅房主裁决退场与胜负，并通过可靠 RPC 同步全房，杜绝 1v1 双赢与 4P AI 生死分裂。
	if (arena._lan_match or NetworkManager.is_lan_active() or GameState.mode == GameState.GameMode.LAN_CLIENT) \
			and not NetworkManager.is_hosting:
		return
	var alive: Array[FighterController] = []
	var alive_teams: Array[int] = []
	for f in arena.fighters:
		if ArenaMain._live(f) and not f.is_dead and f.hp > 0.0:
			alive.append(f)
			if f.team_id not in alive_teams:
				alive_teams.append(f.team_id)
	var finished := (alive_teams.size() <= 1) if GameState.match_format == GameState.MatchFormat.TEAM_2V2 else (alive.size() <= 1)
	var winner_slot := -1
	if finished and not alive.is_empty():
		winner_slot = alive[0].fighter_slot
		if alive[0].team_id == arena.p1.team_id:
			GameState.round_wins_p1 += 1
		else:
			GameState.round_wins_p2 += 1
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting and not arena.multiplayer.get_peers().is_empty():
		arena.rpc("_rpc_match_defeated", loser.fighter_slot, finished, winner_slot, GameState.round_wins_p1, GameState.round_wins_p2)
	_apply_defeat_outcome(arena, loser, finished, alive[0] if (finished and not alive.is_empty()) else null)


static func apply_authoritative_defeat(arena: ArenaMain, loser_slot: int, finished: bool, winner_slot: int, wins_p1: int, wins_p2: int) -> void:
	if NetworkManager.is_hosting or not arena._arena_live() or not ArenaMain._live(arena.hud) or arena.match_state in ["over", "ko"]:
		return
	var loser: FighterController = arena.get_fighter_by_slot(loser_slot)
	if ArenaMain._live(loser):
		# 可靠退场包可能迟于生命包。已有 KO 不重播，也不能让夹在中间的旧快照留下一条活血。
		if loser.hp != 0.0:
			loser.hp = 0.0
			loser.hp_changed.emit(0.0, loser.max_hp)
		if not loser.is_dead:
			loser._finish_ko(false)
		loser._update_visual_status(0.0)
	GameState.round_wins_p1 = wins_p1
	GameState.round_wins_p2 = wins_p2
	var winner: FighterController = arena.get_fighter_by_slot(winner_slot) if winner_slot >= 0 else null
	_apply_defeat_outcome(arena, loser, finished, winner)


static func _apply_defeat_outcome(arena: ArenaMain, loser: FighterController, finished: bool, winner: FighterController) -> void:
	if not finished:
		ArenaMain.Targeting.refresh_opponent(arena)
		if ArenaMain._live(loser):
			var loser_name := str(GameState.get_char(loser.char_id)["short"])
			arena.hud.show_banner("%s 退场！" % loser_name, Color(1.0, 0.45, 0.40), 1.1)
			if arena.hud != null and arena.hud.has_method("push_event"):
				arena.hud.push_event("%s 退场！" % loser_name, Color("#ff6b61"))
		return
	if ArenaMain._live(arena.settings_panel):
		arena.settings_panel.close_panel()
	arena._clear_local_virtual_move()
	arena._clear_spectate()
	arena._sync_first_person_model(null, false)
	ArenaMain.Targeting.reset_targeting(arena)
	arena.cam_user_yaw = 0.0
	arena._cam_mouse_idle_time = 0.0
	arena.hitstop_timer = 0.0
	if not ArenaMain._live(winner):
		arena.match_state = "over"
		arena._winner = null
		arena._ko_loser = null
		arena._clear_attacks()
		arena._update_domain_gameplay(0.0)
		_end_cinematic(arena)
		arena._show_match_result("平局", "", "平")
		return
	arena._winner = winner
	arena._ko_loser = loser
	if arena.hud != null and arena.hud.has_method("push_event") and ArenaMain._live(loser):
		arena.hud.push_event("%s 击倒 %s！" %
				[GameState.get_char(arena._winner.char_id)["short"], GameState.get_char(loser.char_id)["short"]], Color("#ff6b61"))
	arena._sync_score()
	arena.match_state = "ko"
	AudioManager.play_ko_impact()
	arena._ko_started = Time.get_ticks_msec()
	if arena._allows_global_slowmo():
		Engine.time_scale = 0.22
		AudioManager.set_ko_slowmo(true)
	arena._duck_bgm(true)
	arena.add_screen_shake(0.45)
	arena.trigger_fov_punch(-5.5)
	# KO 终结瞬间：轻微全屏冲击波 + 径向模糊（以倒地方屏幕 UV 为圆心）。
	if is_instance_valid(arena.screen_fx) and ArenaMain._live(loser):
		var ko_uv: Vector2 = arena._world_to_screen_uv(loser.global_position + Vector3.UP * 1.0)
		arena.screen_fx.trigger_shockwave(ko_uv, 0.55, 0.05, 0.025)
		arena.screen_fx.trigger_radial_blur(ko_uv, 0.045, 0.36)
	arena._fov_release_at = arena._ko_started + KO_MSEC - ArenaMain.FOV_RELEASE_MS
	if arena.hud.has_method("set_cinematic_ko"):
		arena.hud.set_cinematic_ko(true)
	for f in arena.fighters:
		if not ArenaMain._live(f):
			continue
		f._clear_orbit_orbs()
		if not f.is_dead:
			f.set_physics_process(false)
			f.stop_round_actions()
			f.invuln_timer = 10.0
	arena._clear_attacks()
	arena.hud.clear_domain_badges()
	arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)


static func _end_cinematic(arena: ArenaMain) -> void:
	arena._restore_normal_speed()
	arena._duck_bgm(false)
	if AudioManager.has_method("reset_combat_mix"):
		AudioManager.call("reset_combat_mix")
	arena._on_shake_changed(false)
	arena._push_time = 0
	arena._camera_recovery = 0.0
	arena._giant_cam_pull = 0.0
	arena._giant_cam_lift = 0.0
	arena._sync_first_person_model(null, false)
	if arena.hud.has_method("set_cinematic_ko"):
		arena.hud.set_cinematic_ko(false)


static func clear_attacks(arena: ArenaMain) -> void:
	# take_hit() 可在弹体自身的 _process 中同步触发 KO，不能在此 free() 正在执行的弹体。
	for child in arena.get_children():
		if child is Projectile and not child.is_queued_for_deletion():
			child.hide()
			child.queue_free()
	arena.rain_timers.clear()
	if ArenaMain._live(arena.domain_overlay):
		arena.domain_overlay.cancel_all()
	if ArenaMain._live(arena.domain_cutin):
		arena.domain_cutin.stop_cutin()
		arena.domain_cutin._stop_banner_only()
	arena._set_cutin_dim(false)


static func sync_score(arena: ArenaMain) -> void:
	if arena.hud.has_method("set_round_score"):
		arena.hud.set_round_score(GameState.round_wins_p1, GameState.round_wins_p2, arena._to_win)
	# 四人 HUD 不绘制计分圆点，队战比分放在场地栏。
	if arena._to_win > 1 and GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		var stage: Dictionary = GameState.STAGE_META.get(arena.arena_builder.current_stage_id, {})
		arena.hud.set_stage_label(stage.get("name", arena.arena_builder.current_stage_id),
				"2v2  %d : %d" % [GameState.round_wins_p1, GameState.round_wins_p2])


static func show_round_intro(arena: ArenaMain, number: int) -> void:
	if GameState.mode == GameState.GameMode.TRAINING:
		return
	if arena.match_state == "intro" and arena.intro_timer > READY_SECONDS:
		for f in arena.fighters:
			if not ArenaMain._live(f) or f.is_dead or f.hp <= 0.0 or f.state_name != "idle":
				continue
			# 与之后的 reset_for_new_round 一样，第一局也正对初始敌人。
			f.set_physics_process(false)
			if ArenaMain._live(f.opponent):
				var to_foe: Vector3 = f.opponent.global_position - f.global_position
				if to_foe.is_finite() and Vector2(to_foe.x, to_foe.z).length_squared() > 0.0001:
					f.rotation.y = atan2(-to_foe.x, -to_foe.z)
					f.prev_yaw = f.rotation.y
					f.net_target_yaw = f.rotation.y
			f._reset_visual_pose()
			FighterController.FighterAnimDriver.play_intro(f, arena.intro_timer - READY_SECONDS)
	var stage: Dictionary = GameState.STAGE_META.get(arena.arena_builder.current_stage_id, {})
	var subtitle: String = arena._format_label + " · " + ("第一局" if number == 1 else "第 %d 局" % number)
	if arena._to_win > 1 and maxi(GameState.round_wins_p1, GameState.round_wins_p2) == arena._to_win - 1:
		subtitle = "赛点局 · 一决胜负"
	arena.hud.show_stage_intro(stage.get("name", arena.arena_builder.current_stage_id), subtitle)


static func reset_field(arena: ArenaMain) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.arena_builder) or not ArenaMain._live(arena.hud):
		return
	arena._clear_spectate()
	arena._clear_attacks()
	arena._clear_round_fx()
	VictoryFireworksFx.clear(arena)
	ArenaMain.Targeting.reset_targeting(arena)
	if is_instance_valid(arena.screen_fx):
		arena.screen_fx.clear_all()
	arena._update_domain_gameplay(0.0)
	arena.clash_tick_timer = 0.0
	arena.gemini_node_timer = 0.0
	arena.claude_pulse_timer = 0.0
	_end_cinematic(arena)
	arena.cam_user_yaw = 0.0
	arena.cam_user_pitch = -0.22
	arena._cam_mouse_idle_time = 0.0
	arena._ko_started = 0
	arena._orbit_angle = 0.0
	# build_stage 将旧场地留到帧末删除，重建前即停收旧掩体的破坏信号。
	for prop in arena.arena_builder.destructibles:
		if is_instance_valid(prop) and prop.prop_broken.is_connected(arena._on_stage_prop_broken):
			prop.prop_broken.disconnect(arena._on_stage_prop_broken)
	arena.arena_builder.build_stage(arena.arena_builder.current_stage_id)
	arena._sync_stage_fireflies()
	arena._connect_stage_props()
	var spawns: Array[Vector3] = arena.arena_builder.get_spawn_points()
	if GameState.mode == GameState.GameMode.TRAINING:
		arena._apply_training_spot(spawns)
	var present: Array = arena.get_fighters()
	for f in present:
		f.set_physics_process(false)
		f.global_position = spawns[f.fighter_slot % spawns.size()]
		f.is_dead = false
		f.hp = f.max_hp
		f.domain_barrier_mode = GameState.get_slot_domain_barrier(f.fighter_slot)
	for f in present:
		f.opponent = arena._pick_initial_enemy(f)
		f.reset_for_new_round(f.global_position, f.opponent.global_position if f.opponent != null else Vector3.ZERO)
	for ai in arena.ai_controllers:
		if ArenaMain._live(ai):
			if GameState.mode != GameState.GameMode.TRAINING and ArenaMain._live(ai.fighter):
				var target_diff := GameState.get_slot_ai_difficulty(ai.fighter.fighter_slot)
				if ai.difficulty != target_diff:
					ai.difficulty = target_diff
			ai.reset_timers()
	arena._winner = null
	arena._ko_loser = null
	var local := arena.get_local_fighter()
	if ArenaMain._live(local):
		arena.free_cam_yaw = local.rotation.y
	arena._update_camera(0.0, true)


static func tick_ko(arena: ArenaMain) -> void:
	if arena.match_state != "ko":
		return
	var elapsed: int = Time.get_ticks_msec() - arena._ko_started
	if elapsed < KO_MSEC:
		if arena._allows_global_slowmo():
			Engine.time_scale = lerpf(0.22, 1.0, smoothstep(KO_MSEC - 150.0, float(KO_MSEC), float(elapsed)))
		return
	if maxi(GameState.round_wins_p1, GameState.round_wins_p2) < arena._to_win:
		arena.match_state = "intro"
		arena.intro_timer = INTRO_SECONDS
		arena._reset_field()
		var number := 1 + GameState.round_wins_p1 + GameState.round_wins_p2
		GameState.current_round_num = number
		var banner := "第 %d 回合" % number
		if number == 2 * arena._to_win - 1:
			banner += " · 决胜！"
		arena.hud.show_banner(banner, Color(1.0, 0.86, 0.25), 1.4)
		arena._show_round_intro(number)
		return
	arena.match_state = "over"
	_end_cinematic(arena)
	arena._clear_popups()
	arena._update_domain_gameplay(0.0)
	var winner: FighterController = arena._winner
	if not ArenaMain._live(winner) or not ArenaMain._live(arena.get_local_fighter()):
		return
	if ArenaMain._live(arena.camera):
		var offset := arena.camera.global_position - winner.global_position
		if offset.is_finite():
			arena._orbit_angle = atan2(offset.x, offset.z)
	if ArenaMain._live(arena.lock_reticle):
		arena.lock_reticle.hide()
	for f in arena.fighters:
		# 只采信房主指定的胜者和存活队友。客户端尚未退场的旧镜像不能一起庆祝。
		if not ArenaMain._live(f) or f.is_dead or f.hp <= 0.0 or f.state_name == "ko":
			continue
		if f == winner or GameState.are_allies(winner.team_id, f.team_id, GameState.match_format):
			f.play_victory()
			f._update_visual_status(0.0)
	var w_info: Dictionary = GameState.get_char(winner.char_id)
	var raw_col: Variant = w_info.get("color", Color(1.0, 0.86, 0.35))
	var w_accent: Color = raw_col if raw_col is Color else Color(str(raw_col))
	VictoryFireworksFx.trigger(arena, winner.global_position, w_accent, arena._is_low_perf())
	var me: FighterController = arena.get_local_fighter()
	var won := winner == me or GameState.are_allies(winner.team_id, me.team_id, GameState.match_format)
	var win_text := "VICTORY!" if won else "K.O. — 败北"
	var sub_txt: String = "%s 获胜！" % GameState.get_char(winner.char_id)["name"]
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		sub_txt = "队伍 %d 获胜！" % (winner.team_id + 1)
	if arena._to_win > 1:
		sub_txt += "  %d : %d" % [GameState.round_wins_p1, GameState.round_wins_p2]
	arena._show_match_result(win_text, sub_txt, "胜" if won else "负")


static func update_clock(arena: ArenaMain, delta: float) -> void:
	if not is_finite(delta) or delta < 0.0:
		return
	if arena.match_state == "intro":
		var was_flourish := arena.intro_timer > READY_SECONDS
		arena.intro_timer = maxf(0.0, arena.intro_timer - delta)
		if GameState.mode != GameState.GameMode.TRAINING and was_flourish:
			var p := 1.0 - (arena.intro_timer - READY_SECONDS) / (INTRO_SECONDS - READY_SECONDS)
			for f in arena.fighters:
				if not ArenaMain._live(f) or f.is_dead or f.state_name != "idle":
					continue
				FighterController.FighterVisualPose.intro_pose(f, clampf(p, 0.0, 1.0))
				if arena.intro_timer <= READY_SECONDS:
					# 提前恢复落地检测，避免在 FIGHT 首帧把地跳、地闪误算为空中配额。
					f._play_anim("Idle", 0.14)
					f.set_physics_process(true)
		if arena.intro_timer <= 0.0:
			arena.match_state = "fighting"
			arena._mouse_capture_armed = true
			for f in arena.fighters:
				if ArenaMain._live(f):
					f.set_physics_process(true)
			if GameState.mode != GameState.GameMode.TRAINING or arena.match_time == 0.0:
				AudioManager.play_round_start()
				arena.hud.show_banner("FIGHT!", Color(1.0, 0.86, 0.25), 0.9)
	elif arena.match_state == "fighting":
		arena.match_time += delta
		arena.hud.update_timer(arena.match_time)
