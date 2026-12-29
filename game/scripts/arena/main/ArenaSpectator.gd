extends RefCounted
## 阵亡后优先观战存活队友，支持轮换目标和同步 HUD 提示。


static func can_spectate_local(arena: ArenaMain, me: FighterController) -> bool:
	return me != null and is_instance_valid(me) and me.is_dead and arena.fighters.size() > 2 and arena.match_state == "fighting"


static func target_is_alive(arena: ArenaMain) -> bool:
	return (ArenaMain._live(arena._spectate_target) and not arena._spectate_target.is_dead and arena._spectate_target.hp > 0.0
		and arena._spectate_target.global_position.is_finite())


static func push_hint(arena: ArenaMain, txt: String) -> void:
	if txt == arena._spectate_hint_text:
		return
	arena._spectate_hint_text = txt
	if arena.hud != null and is_instance_valid(arena.hud) and arena.hud.has_method("set_spectator_hint"):
		arena.hud.call("set_spectator_hint", txt)


static func clear_target(arena: ArenaMain) -> void:
	arena._spectate_target = null
	arena._push_spectator_hint("")


static func pick_initial_target(arena: ArenaMain, me: FighterController) -> FighterController:
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		# 2v2：第一个存活队友
		for cand in arena.fighters:
			if not ArenaMain._live(cand) or cand == me or cand.is_dead:
				continue
			if GameState.are_allies(me.team_id, cand.team_id, GameState.match_format):
				return cand
	# 4P：距离本地玩家最近的存活战斗者（2v2 队友也已退场时同样兜底到最近存活者）
	var best: FighterController = null
	var best_d: float = INF
	for cand in arena.fighters:
		if not ArenaMain._live(cand) or cand == me or cand.is_dead:
			continue
		var d := me.global_position.distance_to(cand.global_position)
		if d < best_d:
			best_d = d
			best = cand
	return best


static func update(arena: ArenaMain) -> void:
	var me: FighterController = arena.get_local_fighter()
	if not arena._can_spectate_local(me):
		arena._clear_spectate()
		return
	if not arena._is_spectate_target_alive() or arena._spectate_target == me:
		arena._spectate_target = arena._pick_initial_spectate_target(me)
	if not arena._is_spectate_target_alive():
		arena._clear_spectate()
		return
	var info: Dictionary = GameState.get_char(arena._spectate_target.char_id)
	var label_name := str(info.get("short", info.get("name", arena._spectate_target.char_id)))
	var hp_pct := roundi(clampf(arena._spectate_target.hp / maxf(arena._spectate_target.max_hp, 1.0), 0.0, 1.0) * 100.0)
	var switch_tip := "点「切」切换视角" if GameState.is_touch_controls_active() else "[G/Tab] 切换视角"
	arena._push_spectator_hint("观战中：%s (%d%%) · %s" % [label_name, hp_pct, switch_tip])


static func cycle_target(arena: ArenaMain) -> bool:
	var me: FighterController = arena.get_local_fighter()
	if not arena._can_spectate_local(me):
		return false
	var alive: Array[FighterController] = []
	for cand in arena.fighters:
		if ArenaMain._live(cand) and not cand.is_dead and cand != me:
			alive.append(cand)
	if alive.is_empty():
		arena._clear_spectate()
		return true
	var cur_idx := alive.find(arena._spectate_target)
	arena._spectate_target = alive[(cur_idx + 1) % alive.size()]
	arena._spectate_hint_text = ""  # 强制同帧同步最新观战目标提示
	arena._update_spectator_state()
	return true
