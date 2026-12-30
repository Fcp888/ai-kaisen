extends RefCounted
## 领域展开、对顶、持续效果与坍缩。实际圆心和倒计时由 DomainOverlay 提供。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const MultiFx = preload("res://scripts/arena/domain/MultiDomainClashFx.gd")


const CLAUDE_PORTAL_TINT: Dictionary = {
	"void_core": Color(0.94, 0.36, 0.16, 1.0), "void_mid": Color(0.45, 0.11, 0.05, 1.0), "void_edge": Color(0.06, 0.01, 0.01, 1.0),
	"swirl_core": Color(1.0, 0.88, 0.64, 1.0), "swirl_mid": Color(0.96, 0.44, 0.20, 1.0), "swirl_edge": Color(0.80, 0.16, 0.10, 1.0),
	"rim_core": Color(1.0, 0.90, 0.68, 1.0), "rim_mid": Color(0.95, 0.48, 0.24, 1.0), "rim_edge": Color(0.82, 0.18, 0.12, 1.0),
	"mote_color": Color(1.0, 0.56, 0.26, 1.0), "light_color": Color(0.96, 0.44, 0.22, 1.0),
}
const EMPTY_TINT: Dictionary = {}
const _OUT_BADGE_COL: Color = Color(0.62, 0.68, 0.76)


static func spawn_portal(arena: ArenaMain, caster: FighterController) -> void:
	var yaw := caster.global_rotation.y
	var caster_pos := caster.global_position + Vector3.BACK.rotated(Vector3.UP, yaw) * 1.2
	# 克劳德专属暖橙红漩涡（匹配建模 #E8824A / Color(0.94,0.32,0.28)）；其余角色保持默认紫。
	var tint: Dictionary = CLAUDE_PORTAL_TINT if caster.char_id == CombatIds.CHAR_CLAUDE else EMPTY_TINT
	VfxLib.spawn_arcane_portal(arena, caster_pos, yaw, 1.35, 1.8, arena._is_low_perf(), tint)


static func activate_domain(arena: ArenaMain, caster: FighterController, center: Vector3) -> bool:
	if not arena._arena_live() or not ArenaMain._live(caster) or not ArenaMain._live(arena.domain_overlay) or not ArenaMain._live(arena.hud):
		return false
	# 预检和生效相隔一个前摇，另一名角色可能已经开阵或发起对顶。
	if caster.is_dead or caster.hp <= 0.0 or not center.is_finite():
		return false
	var cid: String = caster.char_id
	var d_info: Dictionary = GameState.get_domain(cid)
	var d_col: Color = d_info.get("primary", Color(0.35, 0.85, 1.0))
	if arena.domain_overlay.clash_active:
		return _join_multi_clash(arena, caster, cid, d_col)
	if arena.domain_overlay.is_active and not arena._is_enemy_of(arena.domain_overlay.owner_fighter, caster):
		return false

	# 若对方已经展开单人领域 → 触发「阵法对顶 / 双领域对抗」！
	if arena.domain_overlay.is_active:
		return _start_clash(arena, caster, cid, d_col)

	# 按施法者槽位读取独立领域形态（单人未自定义时自动跟随全局 domain_barrier_mode，联机与多人局允许封闭与开放共存）。
	var closed: bool = true
	if GameState.has_method("is_closed_domain"):
		closed = bool(GameState.is_closed_domain(caster.fighter_slot))
	else:
		var mode_v: Variant = GameState.get("domain_barrier_mode")
		closed = int(mode_v) != 1 if mode_v != null else true
	var d_r: float = arena._game_state_domain_radius(closed)
	arena._active_domain_closed_cache = closed
	arena._active_domain_radius_cache = d_r
	arena._spawn_domain_portal(caster)

	if ArenaMain._live(arena.domain_cutin):
		arena.domain_cutin.try_play(cid)
		if arena.domain_cutin.has_method("is_playing_cutin") and arena.domain_cutin.is_playing_cutin():
			arena._clear_local_virtual_move()
	arena.domain_overlay.activate(caster, center, float(d_info.get("duration", 6.0)), cid, d_r, closed)
	arena._active_domain_radius_cache = arena.get_active_domain_radius()
	arena._active_domain_closed_cache = arena.is_domain_closed_barrier()
	var mode_tag: String = arena._domain_barrier_label(arena._active_domain_closed_cache)
	arena._domain_trapped_ids.clear(); arena._domain_wall_last_fx_frame.clear()
	arena.gemini_node_timer = 0.0; arena.claude_pulse_timer = 0.0

	if arena._active_domain_closed_cache: arena._capture_initial_domain_enemies(caster)
	var title_txt: String = str(d_info.get("title", "领域展开！"))
	arena.hud.show_banner("%s（%s）" % [title_txt, mode_tag], d_col, 1.6)
	if not title_txt.begins_with("领域展开") and arena.hud != null and arena.hud.has_method("push_event"):
		arena.hud.push_event("%s 展开「%s」（%s）" % [GameState.get_char(cid)["short"], str(d_info.get("name", "领域")), mode_tag], d_col)
	arena.add_screen_shake(0.45); arena.trigger_fov_punch(-4.5)
	if arena.hud.has_method("set_screen_fx"): arena.hud.set_screen_fx("ult_flash", 0.48)
	arena.spawn_shockwave(arena.get_active_domain_center() + Vector3(0, 0.22, 0), d_col, maxf(8.0, arena.get_active_domain_radius() - 0.5))
	if is_instance_valid(arena.screen_fx):
		var cast_uv: Vector2 = arena._world_to_screen_uv(caster.global_position + Vector3.UP * 1.2)
		arena.screen_fx.trigger_shockwave(cast_uv, 0.64, 0.058, 0.032); arena.screen_fx.trigger_radial_blur(cast_uv, 0.052, 0.46); arena.screen_fx.trigger_chromatic(5.5, 0.24)
	return arena.domain_overlay.is_active and arena.domain_overlay.owner_fighter == caster


static func get_clash_count(arena: ArenaMain) -> int:
	return arena.domain_overlay.clash_count if arena.is_clash_active() else 0
static func get_clash_participants(arena: ArenaMain) -> Array[Dictionary]:
	return arena.domain_overlay.clash_participants if arena.is_clash_active() else []
static func get_clash_instability(arena: ArenaMain) -> float:
	return arena.domain_overlay.clash_instability if arena.is_clash_active() else 0.0

static func report_clash_damage(arena: ArenaMain, attacker: Node, dmg: float) -> void:
	if not arena.is_clash_active() or not ArenaMain._live(attacker) or dmg <= 0.0:
		return
	if arena.domain_overlay.clash_count >= 3:
		arena.domain_overlay.add_multi_clash_pressure(attacker, dmg / 220.0)
		return
	var push: float = dmg / 160.0
	if attacker == arena.domain_overlay.owner_fighter:
		arena.domain_overlay.add_clash_pressure(push)
	elif attacker == arena.domain_overlay.challenger_fighter:
		arena.domain_overlay.add_clash_pressure(-push)


static func update(arena: ArenaMain, delta: float) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.hud):
		return
	var fighters := arena.get_fighters()
	# 重置双方领域 buff/debuff 标签
	for f in fighters:
		if f != null and is_instance_valid(f):
			f.domain_buff_id = ""
			f.domain_debuff_id = ""

	if not arena.is_domain_active():
		if not arena._domain_trapped_ids.is_empty() or not arena._domain_wall_last_fx_frame.is_empty() or not arena._domain_overload_ids.is_empty():
			arena._clear_domain_trap_state()
		arena._duck_bgm(false)
		if arena.hud.has_method("update_domain_clash"):
			arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
		arena.hud.clear_domain_badges()
		return
	arena._duck_bgm(true)

	var owner_f: FighterController = arena.domain_overlay.owner_fighter as FighterController
	var chal_f: FighterController = arena.domain_overlay.challenger_fighter as FighterController

	if arena.domain_overlay.clash_active:
		_update_clash(arena, owner_f, chal_f, delta)
		return

	# 单人领域：施法者本人及友方获得己方 buff（不受结界壁限制）；敌方 debuff 仅对当前水平距离 <= d_r 的圈内敌人生效。
	# 开放领域下 ChatGPT 过载若来源于本领域且目标已跑出圈外，立即解除剩余过载减速。
	if not arena._domain_overload_ids.is_empty():
		for tracked_id in arena._domain_overload_ids.keys():
			var iid := int(tracked_id)
			if not is_instance_id_valid(iid):
				arena._domain_overload_ids.erase(tracked_id)
				continue
			var obj := instance_from_id(iid)
			if not (obj is FighterController) or not is_instance_valid(obj) or (obj as FighterController).is_dead:
				arena._domain_overload_ids.erase(tracked_id)
				continue
			var f_ov := obj as FighterController
			if not arena.is_enemy_affected_by_domain(owner_f, f_ov):
				f_ov.overload_timer = 0.0
				arena._domain_overload_ids.erase(tracked_id)
	if arena.hud.has_method("update_domain_clash"):
		arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
	if ArenaMain._live(owner_f):
		var cid: String = arena.domain_overlay.active_char_id if arena.domain_overlay.active_char_id != "" else owner_f.char_id
		var dinfo: Dictionary = GameState.get_domain(cid)
		owner_f.domain_buff_id = cid
		var closed_now: bool = arena.is_domain_closed_barrier()
		var mode_tag: String = arena._domain_barrier_label(closed_now)
		var barrier_tag := "封闭" if closed_now else "开放"
		var time_left := arena.domain_overlay.duration_left
		var p_col: Color = dinfo.get("primary", Color.CYAN)
		var has_badge := arena.hud.has_method("set_domain_badge")
		var eff_tag := str(dinfo.get("effect_tag", ""))
		var out_badge_txt := "已脱离%s范围" % mode_tag
		var sec_col: Color = dinfo.get("secondary", Color.WHITE)

		# 遍历所有非友方存活角色（兼容 1v1 与 4P/2v2 多敌），只有站在领域半径 d_r 内才挂 debuff。
		var in_domain_enemies: Array[FighterController] = []
		for cand in fighters:
			var foe: FighterController = cand as FighterController
			if foe == null or not is_instance_valid(foe) or foe.is_dead or not arena._is_enemy_of(owner_f, foe):
				continue
			var in_domain: bool = arena.is_enemy_affected_by_domain(owner_f, foe)
			if in_domain:
				foe.domain_debuff_id = cid
				in_domain_enemies.append(foe)
			if has_badge:
				arena.hud.set_domain_badge(foe.fighter_slot, eff_tag if in_domain else out_badge_txt, sec_col if in_domain else _OUT_BADGE_COL, time_left, barrier_tag)
		if has_badge:
			arena.hud.set_domain_badge(owner_f.fighter_slot, "【%s·%s】阵主" % [str(dinfo.get("name", "")), mode_tag], p_col, time_left, barrier_tag)

		_tick_domain_attacks(arena, owner_f, cid, in_domain_enemies, delta)


static func apply_domain_tick(arena: ArenaMain, caster: Node, char_id: String) -> void:
	if not arena._arena_live() or not ArenaMain._live(caster):
		return
	# 阵法对顶中不触发单人领域持续扣费/过载 tick。
	if arena.domain_overlay != null and is_instance_valid(arena.domain_overlay) and arena.domain_overlay.clash_active:
		return
	var cid: String = char_id if char_id != "" else str(caster.get("char_id"))
	var dinfo: Dictionary = GameState.get_domain(cid)
	var pcol: Color = dinfo.get("primary", Color(0.45, 0.88, 1.0))
	for f in arena.get_fighters():
		# 必须先判定目标水平距离 <= d_r：跑出领域圈外立即不再吃到按量计费底费、ChatGPT 过载减速等持续效果。
		if f == null or not is_instance_valid(f) or f.is_dead or not arena.is_enemy_affected_by_domain(caster, f):
			continue
		match cid:
			CombatIds.CHAR_CHATGPT:
				f.apply_overload(0.60)
				arena._domain_overload_ids[f.get_instance_id()] = true
				f.show_combat_status("过载减速!", Color("#ffb536"))
				f.take_hit(28.0, Vector3(0, 0.4, 0), false, caster, 0.0)
				arena.spawn_fx_burst(f.global_position + Vector3(0, 1.2, 0), pcol, 4, 0.18, 0.3)
			CombatIds.CHAR_WHALE:
				# 按量计费：除了行动扣费外，每周期稳定计收底费（仅限圈内）
				if f.has_method("take_domain_drain"):
					f.take_domain_drain(11.0, 4.0)
				else:
					f.take_hit(11.0, Vector3.ZERO, false, caster, 0.0)
			CombatIds.CHAR_CLAUDE:
				f.take_hit(12.0, Vector3.ZERO, false, caster, 0.0)
			CombatIds.CHAR_GEMINI:
				pass  # Gemini 主要靠星阵周期落星精准轰炸


static func apply_domain_collapse(arena: ArenaMain, caster: Node, char_id: String) -> void:
	if not arena._arena_live() or not ArenaMain._live(caster) or not ArenaMain._live(arena.hud):
		return
	# 保留领域最后的中心与半径快照（DomainOverlay._finish 已将 is_active 置 false，但节点位置与 active_radius 仍在）。
	var center := arena.get_active_domain_center()
	var radius := arena.get_active_domain_radius()
	var cid: String = char_id if char_id != "" else str(caster.get("char_id"))
	var dinfo: Dictionary = GameState.get_domain(cid)
	var collapse_dmg: float = float(dinfo.get("collapse_dmg", 115.0))
	var title_txt: String = ArenaMain.DOMAIN_COLLAPSE_TITLES.get(cid, "星穹归寂！")
	arena.hud.show_banner(title_txt, dinfo.get("secondary", Color.WHITE), 1.0)
	arena.add_screen_shake(0.62)
	arena.spawn_shockwave(center + Vector3(0, 0.3, 0), dinfo.get("primary", Color.CYAN), radius)
	for f in arena.get_fighters():
		if f == null or not is_instance_valid(f) or f.is_dead or not arena._is_enemy_of(caster, f):
			continue
		# 收束/坍缩伤害同样要求目标在收束瞬间仍处于领域半径 d_r 内，开放领域跑出圈外即可规避。
		if arena._flat_distance(f.global_position, center) > radius:
			continue
		var away: Vector3 = f.global_position - center
		away.y = 0.0
		var push: Vector3 = (away.normalized() if away.length_squared() > 0.01 else Vector3.RIGHT) * 14.0 + Vector3(0, 7.0, 0)
		var sil := 1.0 if cid == CombatIds.CHAR_CLAUDE else 0.0
		f.take_hit(collapse_dmg, push, true, caster, sil)
	arena._clear_domain_trap_state()


static func apply_domain_clash_result(arena: ArenaMain, defender: Node, challenger: Node, balance: float) -> void:
	if not arena._arena_live() or not ArenaMain._live(arena.hud):
		return
	if arena.hud and arena.hud.has_method("update_domain_clash"):
		arena.hud.update_domain_clash(false, "", "", Color.WHITE, Color.WHITE, 0.0, 0.0)
	if ArenaMain._live(arena.domain_overlay) and int(arena.domain_overlay.last_clash_snapshot.get("count", 0)) >= 3:
		var snap: Dictionary = arena.domain_overlay.last_clash_snapshot.duplicate(true)
		arena.domain_overlay.last_clash_snapshot.clear(); _resolve_multi_clash(arena, snap); return
	arena.add_screen_shake(0.75)
	if is_instance_valid(arena.screen_fx):
		var break_uv: Vector2 = arena._world_to_screen_uv(arena.get_active_domain_center() + Vector3.UP * 0.8)
		arena.screen_fx.trigger_shockwave(break_uv, 0.65, 0.055, 0.038); arena.screen_fx.trigger_radial_blur(break_uv, 0.058, 0.42)
	if balance >= 0.15 and ArenaMain._live(defender) and ArenaMain._live(challenger):
		var d_win: Dictionary = GameState.get_domain(str(defender.get("char_id")))
		arena.hud.show_banner("阵法压制 · %s胜！" % str(d_win.get("name", "")), d_win.get("primary", Color.CYAN), 1.3)
		var diff: Vector3 = challenger.global_position - defender.global_position; diff.y = 0.0
		var push: Vector3 = (diff.normalized() if diff.length_squared() > 0.0001 else Vector3.RIGHT) * 16.0 + Vector3(0, 8.0, 0)
		challenger.take_hit(145.0, push, true, defender, 0.8 if str(defender.get("char_id")) == CombatIds.CHAR_CLAUDE else 0.0)
		arena.spawn_shockwave(challenger.global_position + Vector3(0, 0.3, 0), d_win.get("primary", Color.CYAN), 22.0)
	elif balance <= -0.15 and ArenaMain._live(defender) and ArenaMain._live(challenger):
		var c_win: Dictionary = GameState.get_domain(str(challenger.get("char_id")))
		arena.hud.show_banner("阵法反压 · %s胜！" % str(c_win.get("name", "")), c_win.get("primary", Color.RED), 1.3)
		var diff: Vector3 = defender.global_position - challenger.global_position; diff.y = 0.0
		var push: Vector3 = (diff.normalized() if diff.length_squared() > 0.0001 else Vector3.LEFT) * 16.0 + Vector3(0, 8.0, 0)
		defender.take_hit(145.0, push, true, challenger, 0.8 if str(challenger.get("char_id")) == CombatIds.CHAR_CLAUDE else 0.0)
		arena.spawn_shockwave(defender.global_position + Vector3(0, 0.3, 0), c_win.get("primary", Color.RED), 22.0)
	else:
		arena.hud.show_banner("双阵抵消 · 崩解！", Color(1.0, 0.92, 0.55), 1.2)
		var center: Vector3 = arena.get_active_domain_center()
		arena.spawn_shockwave(center + Vector3.UP * 0.3, Color(1.0, 0.92, 0.65), 24.0)
		for f in [defender, challenger]:
			if ArenaMain._live(f) and not f.is_dead:
				var away: Vector3 = f.global_position - center; away.y = 0.0
				if away.is_zero_approx(): away = Vector3.LEFT if f == defender else Vector3.RIGHT
				f.take_hit(70.0, away.normalized() * 12.0 + Vector3.UP * 6.0, true, null, 0.0)


static func _show_clash_banner(arena: ArenaMain, cnt: int) -> void:
	arena.hud.show_banner("四重领域对抗 · 四极湮灭!" if cnt >= 4 else ("三重领域对抗 · 三角共振!" if cnt == 3 else "阵法对顶 · 双领域展开！"), Color(1.0, 0.72, 0.35) if cnt >= 4 else (Color(1.0, 0.88, 0.48) if cnt == 3 else Color(1.0, 0.90, 0.45)), 1.6)

static func _start_clash(arena: ArenaMain, caster: FighterController, cid: String, d_col: Color) -> bool:
	arena._clear_domain_trap_state()
	if ArenaMain._live(arena.domain_cutin):
		arena.domain_cutin.try_play(cid, true)
		if arena.domain_cutin.has_method("is_playing_cutin") and arena.domain_cutin.is_playing_cutin():
			arena._clear_local_virtual_move()
	arena._spawn_domain_portal(caster)
	arena.domain_overlay.start_clash(arena.domain_overlay.owner_fighter, caster, 5.0)
	arena.clash_tick_timer = 0.0
	_show_clash_banner(arena, arena.domain_overlay.clash_count)
	arena.add_screen_shake(0.55); arena.trigger_fov_punch(-4.5)
	if arena.hud.has_method("set_screen_fx"): arena.hud.set_screen_fx("ult_flash", 0.55)
	arena.spawn_shockwave(arena.get_active_domain_center() + Vector3.UP * 0.25, Color(1.0, 0.92, 0.65), 24.0)
	arena.spawn_shockwave(caster.global_position + Vector3(0, 0.28, 0), d_col, 16.0)
	if is_instance_valid(arena.screen_fx):
		var owner_f: Node3D = arena.domain_overlay.owner_fighter as Node3D
		var mid: Vector3 = ((owner_f.global_position + caster.global_position) * 0.5 if ArenaMain._live(owner_f) else caster.global_position) + Vector3.UP * 1.2
		var clash_uv: Vector2 = arena._world_to_screen_uv(mid)
		arena.screen_fx.trigger_shockwave(clash_uv, 0.72, 0.072, 0.042); arena.screen_fx.trigger_radial_blur(clash_uv, 0.072, 0.58)
		arena.screen_fx.trigger_chromatic(9.5, 0.36); arena.screen_fx.trigger_glitch(0.24, 0.22)
	return arena.domain_overlay.clash_active

static func _join_multi_clash(arena: ArenaMain, caster: FighterController, cid: String, d_col: Color) -> bool:
	if arena.domain_overlay.clash_count >= MultiFx.MAX_PARTICIPANTS or arena.domain_overlay.clash_casters.has(caster):
		return false
	var has_enemy: bool = false
	for existing: Node in arena.domain_overlay.clash_casters:
		if ArenaMain._live(existing) and arena._is_enemy_of(existing, caster):
			has_enemy = true; break
	if not has_enemy or not arena.domain_overlay.join_clash(caster):
		return false
	arena._clear_domain_trap_state()
	if ArenaMain._live(arena.domain_cutin):
		arena.domain_cutin.try_play(cid, true)
		if arena.domain_cutin.has_method("is_playing_cutin") and arena.domain_cutin.is_playing_cutin():
			arena._clear_local_virtual_move()
	arena._spawn_domain_portal(caster)
	var cnt: int = arena.domain_overlay.clash_count
	_show_clash_banner(arena, cnt)
	arena.add_screen_shake(0.80 if cnt >= 4 else 0.66); arena.trigger_fov_punch(-5.2 if cnt >= 4 else -4.8)
	arena.spawn_shockwave(arena.get_active_domain_center() + Vector3.UP * 0.28, Color(1.0, 0.86, 0.52), 25.5)
	arena.spawn_shockwave(caster.global_position + Vector3(0.0, 0.28, 0.0), d_col, 17.5)
	if is_instance_valid(arena.screen_fx):
		var uv: Vector2 = arena._world_to_screen_uv(arena.get_active_domain_center() + Vector3.UP * 1.4)
		arena.screen_fx.trigger_shockwave(uv, 0.78, 0.08, 0.046); arena.screen_fx.trigger_chromatic(11.0 if cnt >= 4 else 9.5, 0.40); arena.screen_fx.trigger_glitch(0.30 if cnt >= 4 else 0.24, 0.26)
	return true

static func _resolve_multi_clash(arena: ArenaMain, snap: Dictionary) -> void:
	var count: int = int(snap.get("count", 0))
	var casters: Array = snap.get("casters", []) as Array
	var participants: Array[Dictionary] = []
	for p: Variant in (snap.get("participants", []) as Array):
		if p is Dictionary: participants.append(p as Dictionary)
	var center: Vector3 = arena.get_active_domain_center()
	var res: Dictionary = MultiFx.evaluate_resolution(participants, count)
	var win_idx: int = int(res.get("winner_idx", -1))
	var winner: FighterController = (casters[win_idx] as FighterController) if (win_idx >= 0 and win_idx < casters.size() and casters[win_idx] is FighterController) else null
	if is_instance_valid(arena.screen_fx):
		var uv: Vector2 = arena._world_to_screen_uv(center + Vector3.UP * 1.0)
		arena.screen_fx.trigger_shockwave(uv, 0.82, 0.085, 0.048); arena.screen_fx.trigger_radial_blur(uv, 0.075, 0.50); arena.screen_fx.trigger_chromatic(12.0, 0.42); arena.screen_fx.trigger_glitch(0.32, 0.28)
	if not bool(res.get("collapse", true)) and ArenaMain._live(winner) and not winner.is_dead:
		var w_info: Dictionary = GameState.get_domain(winner.char_id)
		var w_col: Color = w_info.get("primary", Color.CYAN) as Color
		arena.hud.show_banner("多重压制 · %s独霸领域！" % str(w_info.get("name", "")), w_col, 1.5); arena.add_screen_shake(0.82)
		arena.spawn_shockwave(center + Vector3.UP * 0.3, w_col, 25.5)
		for i: int in range(casters.size()):
			var f: FighterController = casters[i] as FighterController
			if f == null or f == winner or not ArenaMain._live(f) or f.is_dead: continue
			f.take_hit(135.0, MultiFx.radial_knockback_dir(f.global_position, winner.global_position, i, casters.size()) * 16.5 + Vector3(0.0, 8.2, 0.0), true, winner, 0.8 if winner.char_id == CombatIds.CHAR_CLAUDE else 0.0)
	else:
		arena.hud.show_banner("四重领域坍缩 · 四极湮灭！" if count >= 4 else "三重领域坍缩 · 结界崩毁！", Color(1.0, 0.78, 0.36), 1.6); arena.add_screen_shake(0.95)
		arena.spawn_shockwave(center + Vector3.UP * 0.35, Color(1.0, 0.90, 0.58), 26.5)
		for i: int in range(casters.size()):
			var f: FighterController = casters[i] as FighterController
			if f == null or not ArenaMain._live(f) or f.is_dead: continue
			arena.spawn_shockwave(f.global_position + Vector3.UP * 0.25, (participants[i].get("color", Color.WHITE) as Color) if i < participants.size() else Color.WHITE, 14.0)
			f.take_hit(95.0 if count >= 4 else 85.0, MultiFx.radial_knockback_dir(f.global_position, center, i, casters.size()) * 15.5 + Vector3(0.0, 7.5, 0.0), true, null, 0.0)
	arena._clear_domain_trap_state(); arena.hud.clear_domain_badges()
static func _update_clash(arena: ArenaMain, owner_f: FighterController, chal_f: FighterController, delta: float) -> void:
	arena._clear_domain_trap_state()
	if arena.domain_overlay.clash_count >= 3:
		_update_multi_clash(arena, delta); return
	if not ArenaMain._live(owner_f) or not ArenaMain._live(chal_f):
		if arena.hud: arena.hud.clear_domain_badges()
		return
	var d1: Dictionary = GameState.get_domain(owner_f.char_id)
	var d2: Dictionary = GameState.get_domain(chal_f.char_id)
	# 对峙期间双方各自获得本阵增益，交锋压制分界线！
	owner_f.domain_buff_id = owner_f.char_id
	chal_f.domain_buff_id = chal_f.char_id
	if arena.hud and arena.hud.has_method("update_domain_clash"):
		arena.hud.update_domain_clash(true, str(d1.get("name", "")), str(d2.get("name", "")), d1.get("primary", Color.CYAN), d2.get("primary", Color.RED), arena.domain_overlay.clash_balance, maxf(0.0, arena.domain_overlay.clash_duration_left))
	if arena.hud and arena.hud.has_method("set_domain_badge"):
		arena.hud.set_domain_badge(owner_f.fighter_slot, "【%s】" % str(d1.get("name", "")), d1.get("primary", Color.CYAN))
		arena.hud.set_domain_badge(chal_f.fighter_slot, "【%s】" % str(d2.get("name", "")), d2.get("primary", Color.RED))
	arena.clash_tick_timer += delta
	if arena.clash_tick_timer >= 0.35:
		arena.clash_tick_timer = 0.0
		var clash_half: float = 20.0 * (arena.get_active_domain_radius() / GameState.DOMAIN_RADIUS_OPEN)
		var split_x: float = lerpf(-clash_half, clash_half, clampf(arena.domain_overlay.clash_balance * 0.5 + 0.5, 0.0, 1.0))
		arena.spawn_fx_burst(arena.get_active_domain_center() + Vector3(split_x, 0.8, randf_range(-8.0, 8.0)), Color(1.0, 0.92, 0.62), 4, 0.16, 0.25)

static func _update_multi_clash(arena: ArenaMain, delta: float) -> void:
	var casters: Array[Node] = arena.domain_overlay.clash_casters
	var parts: Array[Dictionary] = arena.domain_overlay.clash_participants
	var has_badge: bool = arena.hud != null and arena.hud.has_method("set_domain_badge")
	for i: int in range(casters.size()):
		var f: FighterController = casters[i] as FighterController
		if f == null or not ArenaMain._live(f) or f.is_dead: continue
		f.domain_buff_id = f.char_id
		if has_badge and i < parts.size():
			arena.hud.set_domain_badge(f.fighter_slot, "【%s】" % str(parts[i].get("name", "")), parts[i].get("color", Color.CYAN) as Color)
	var bar: Node = arena.hud.get("domain_clash_bar") as Node if arena.hud != null else null
	if bar != null and is_instance_valid(bar) and bar.has_method("set_multi_state"):
		var t_left: float = maxf(0.0, arena.domain_overlay.clash_duration_left)
		bar.set("visible", true)
		bar.call("set_multi_state", parts, t_left, MultiFx.format_clash_title(arena.domain_overlay.clash_count, arena.domain_overlay.clash_instability, t_left))
	arena.clash_tick_timer += delta
	if arena.clash_tick_timer >= 0.26:
		arena.clash_tick_timer = 0.0
		var ang: float = randf() * TAU; var r: float = randf_range(0.6, 3.6)
		arena.spawn_fx_burst(arena.get_active_domain_center() + Vector3(cos(ang) * r, 1.5, sin(ang) * r), Color(1.0, 0.90, 0.56), 5, 0.18, 0.24)


static func _tick_domain_attacks(arena: ArenaMain, owner_f: FighterController, cid: String,
		in_domain_enemies: Array[FighterController], delta: float) -> void:
	# Gemini 阵法：对圈内全部存活敌方降下紫星（主锁定目标 2 颗、其余圈内敌方各 1 颗，1v1 保持 2 颗不变）。
	if cid == CombatIds.CHAR_GEMINI:
		if not in_domain_enemies.is_empty():
			arena.gemini_node_timer += delta
			if arena.gemini_node_timer >= 0.85:
				arena.gemini_node_timer = 0.0
				var primary_enemy: FighterController = owner_f.opponent if in_domain_enemies.has(owner_f.opponent) else in_domain_enemies[0]
				arena.spawn_star_rain(owner_f, primary_enemy.global_position, 2, ArenaMain.GEMINI_DOMAIN_STAR_DAMAGE)
				for extra_foe in in_domain_enemies:
					if extra_foe != primary_enemy:
						arena.spawn_star_rain(owner_f, extra_foe.global_position, 1, ArenaMain.GEMINI_DOMAIN_STAR_DAMAGE)
	# Claude 阵法：周期合规脉冲击退 + 短暂封技 0.45s，覆盖圈内全部存活敌方。
	elif cid == CombatIds.CHAR_CLAUDE:
		if not in_domain_enemies.is_empty():
			arena.claude_pulse_timer += delta
			if arena.claude_pulse_timer >= 1.8:
				arena.claude_pulse_timer = 0.0
				for foe in in_domain_enemies:
					foe.take_hit(23.0, Vector3(0, 1.0, 0), false, owner_f, 0.45)
					arena.spawn_shockwave(foe.global_position + Vector3(0, 0.15, 0), Color(0.92, 0.18, 0.24), 4.2)


static func update_status_fx(arena: ArenaMain) -> void:
	# 全屏氛围状态暗角反馈（克制不糊眼，保证阵法线条锐利可读）
	# 清理已离场/失效或过载计时结束的追踪项，避免字典残留。
	if not arena._domain_overload_ids.is_empty():
		for tracked_id in arena._domain_overload_ids.keys():
			var iid := int(tracked_id)
			if not is_instance_id_valid(iid):
				arena._domain_overload_ids.erase(tracked_id)
				continue
			var tracked_obj := instance_from_id(iid)
			if not (tracked_obj is FighterController) or (tracked_obj as FighterController).overload_timer <= 0.0:
				arena._domain_overload_ids.erase(tracked_id)
	if arena.hud and arena.hud.has_method("set_screen_fx"):
		var me: FighterController = arena.get_local_fighter()
		if me != null and is_instance_valid(me):
			if me.silence_timer > 0.0:
				arena.hud.set_screen_fx("ban", clampf(me.silence_timer * 0.45, 0.20, 0.72))
			elif me.overload_timer > 0.0:
				arena.hud.set_screen_fx("overload", 0.55)
			elif me.domain_debuff_id == CombatIds.CHAR_WHALE and arena.is_position_in_domain(me.global_position):
				arena.hud.set_screen_fx("billing", 0.65)
			elif me.domain_debuff_id == CombatIds.CHAR_CLAUDE and arena.is_position_in_domain(me.global_position):
				arena.hud.set_screen_fx("audit", 0.65)
			else:
				arena.hud.set_screen_fx("none", 0.0)
