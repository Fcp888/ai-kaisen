extends RefCounted
## 竞技场主循环调度、角色查询、焦点通知与特效回收辅助。


static func get_local_fighter(arena: ArenaMain) -> FighterController:
	if ArenaMain._live(arena._local_fighter) and arena._local_fighter.is_local_player:
		return arena._local_fighter
	for f: FighterController in arena.fighters:
		if ArenaMain._live(f) and f.is_local_player:
			arena._local_fighter = f
			return f
	arena._local_fighter = null
	return arena.p1 if ArenaMain._live(arena.p1) else null


static func get_fighters(arena: ArenaMain) -> Array:
	var out: Array = []
	for f: FighterController in arena.fighters:
		if ArenaMain._live(f):
			out.append(f)
	return out


static func get_fighter_by_slot(arena: ArenaMain, slot: int) -> FighterController:
	for f: FighterController in arena.fighters:
		if ArenaMain._live(f) and f.fighter_slot == slot:
			return f
	return null


static func on_air_charges_changed(arena: ArenaMain, jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int) -> void:
	if ArenaMain._live(arena.hud) and arena.hud.has_method("update_air_charges"):
		arena.hud.update_air_charges(jumps_left, max_jumps, air_dashes_left, max_air_dashes)


static func get_arena_radius(arena: ArenaMain) -> float:
	if arena.arena_builder != null and is_instance_valid(arena.arena_builder):
		var built_r: float = float(arena.arena_builder.arena_radius)
		if is_finite(built_r) and built_r > 0.0:
			return built_r
	if GameState.has_method("get_active_arena_radius"):
		return maxf(1.0, float(GameState.call("get_active_arena_radius")))
	return float(GameState.ARENA_RADIUS)


static func on_notification(arena: ArenaMain, what: int) -> void:
	if what == Node.NOTIFICATION_APPLICATION_FOCUS_OUT:
		arena._window_focused = false
		arena._mouse_capture_armed = false
		arena._release_mouse_capture()
	elif what == Node.NOTIFICATION_APPLICATION_FOCUS_IN:
		arena._window_focused = true


static func step_process(arena: ArenaMain, delta: float) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.hud) or not ArenaMain._live(arena.arena_builder):
		return
	arena._sync_stage_fireflies()
	arena._update_spectator_state()
	arena._update_fov()
	var playing_cutin: bool = ArenaMain._live(arena.domain_cutin) and arena.domain_cutin.is_playing_cutin()
	arena._set_cutin_dim(arena.match_state == "fighting" and playing_cutin)
	if arena._touch_move_blocked() or playing_cutin:
		arena._clear_local_virtual_move()
	arena._sync_match_hud()

	if arena.match_state == "ko":
		arena._tick_ko()
		if arena.match_state == "over":
			return
	elif arena.match_state == "over":
		if ArenaMain._live(arena._winner) and ArenaMain._live(arena.camera):
			arena._orbit_winner(delta)
		update_fx(arena, delta)
		return
	elif arena.hitstop_timer > 0.0 and arena._allows_global_slowmo():
		arena._tick_hitstop(delta)

	ArenaMain.MatchFlow.update_clock(arena, delta)
	arena._sync_mouse_capture()
	ArenaMain.Targeting.refresh_opponent(arena)
	arena._update_camera(delta)
	update_fx(arena, delta)
	if arena.match_state == "fighting":
		arena._update_rain(delta)
		arena._update_domain_gameplay(delta)
	if arena.match_state == "ko":
		return

	ArenaMain.DomainFlow.update_status_fx(arena)
	if GameState.mode == GameState.GameMode.TRAINING:
		ArenaMain.Training.tick(arena, delta)


static func step_physics(arena: ArenaMain) -> void:
	if not arena._arena_live() or arena.match_state != "fighting":
		return
	if arena.is_domain_active() and not arena.domain_overlay.clash_active and arena.is_domain_closed_barrier():
		arena._enforce_closed_domain_barrier()
	if GameState.mode == GameState.GameMode.TRAINING and ArenaMain._live(arena.hud) and ArenaMain._live(arena.p1) and ArenaMain._live(arena.p2):
		arena.hud.push_training_frame(arena.p1.get_training_frame_state(), arena.p2.get_training_frame_state())


static func update_fx(arena: ArenaMain, delta: float) -> void:
	if not arena._arena_live():
		return
	ArenaMain.CombatFx.update(arena, delta)
	ArenaMain.Popups.update(arena, delta)


static func retire_fx(arena: ArenaMain, node: Variant) -> void:
	if not is_instance_valid(node):
		return
	if node.get_parent() == null:
		node.free()
	elif not arena._exiting and node.get_parent() == arena and not node.is_queued_for_deletion():
		node.hide()
		node.queue_free()


static func clear_round_fx(arena: ArenaMain) -> void:
	arena._clear_popups()
	var buckets: Array[Array] = [arena.fx_particles, arena.shockwaves, arena.slash_arcs]
	for effects: Array in buckets:
		for effect: Dictionary in effects:
			retire_fx(arena, effect.get("node"))
		effects.clear()


static func duck_bgm(arena: ArenaMain, active: bool) -> void:
	if active != arena._bgm_ducked:
		arena._bgm_ducked = active
		if ArenaMain._live(AudioManager):
			AudioManager.set_bgm_duck(active)
