extends RefCounted
## 领域范围、敌我判定和封闭结界的物理约束。仅记录开阵瞬间圈内的敌人。


static func configured_radius(closed: bool) -> float:
	return GameState.DOMAIN_RADIUS_CLOSED if closed else GameState.DOMAIN_RADIUS_OPEN


static func get_active_domain_center(arena: ArenaMain) -> Vector3:
	# 坍缩回调时 is_active 已关闭，仍需读取节点保留的世界圆心。
	if arena.domain_overlay != null and is_instance_valid(arena.domain_overlay):
		return arena.domain_overlay.global_position if arena.domain_overlay.is_inside_tree() else arena.domain_overlay.position
	return Vector3.ZERO


static func get_active_domain_radius(arena: ArenaMain) -> float:
	if arena.domain_overlay != null and is_instance_valid(arena.domain_overlay):
		var ov_r: Variant = arena.domain_overlay.get("active_radius")
		if ov_r != null and float(ov_r) > 0.0:
			return float(ov_r)
	if arena._active_domain_radius_cache > 0.0:
		return arena._active_domain_radius_cache
	return arena._game_state_domain_radius(arena.is_domain_closed_barrier())


static func is_domain_closed_barrier(arena: ArenaMain, slot: int = -1) -> bool:
	if slot >= 0 and GameState.has_method("is_closed_domain"):
		return bool(GameState.is_closed_domain(slot))
	if arena.domain_overlay != null and is_instance_valid(arena.domain_overlay) and arena.domain_overlay.is_active:
		var ov_closed: Variant = arena.domain_overlay.get("is_closed_barrier")
		if ov_closed != null:
			return bool(ov_closed)
	# 混合局：领域已结束但释放者仍保留时（坍缩结算等），按释放者槽位读独立形态，而非全局默认。
	if arena.domain_overlay != null and is_instance_valid(arena.domain_overlay) \
			and arena.domain_overlay.owner_fighter != null and is_instance_valid(arena.domain_overlay.owner_fighter):
		var owner: Node = arena.domain_overlay.owner_fighter
		if "fighter_slot" in owner and GameState.has_method("is_closed_domain"):
			return bool(GameState.is_closed_domain(int(owner.get("fighter_slot"))))
	if GameState.has_method("is_closed_domain"):
		return bool(GameState.call("is_closed_domain"))
	var mode_v: Variant = GameState.get("domain_barrier_mode")
	return int(mode_v) != 1 if mode_v != null else arena._active_domain_closed_cache


static func barrier_label(closed: bool) -> String:
	return "封闭结界" if closed else "开放领域"


static func is_enemy_of(caster: Node, target: Node) -> bool:
	if not ArenaMain._live(caster) or not ArenaMain._live(target) or caster == target:
		return false
	if caster is FighterController and target is FighterController:
		return not GameState.are_allies((caster as FighterController).team_id, (target as FighterController).team_id, GameState.match_format)
	return true


static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


static func is_position_in_domain(arena: ArenaMain, pos: Vector3, include_grace: bool) -> bool:
	if not arena.is_domain_active():
		return false
	return arena._flat_distance(pos, arena.get_active_domain_center()) <= arena.get_active_domain_radius() + (0.5 if include_grace else 0.0)


# 领域负面效果只对「圈内敌方」生效；开放领域跑出 d_r 圈外立即不受负面效果，封闭结界被钳在圈内则持续生效。
static func is_enemy_affected_by_domain(arena: ArenaMain, caster: Node, target: Node) -> bool:
	if target == null or not is_instance_valid(target) or not arena._is_enemy_of(caster, target):
		return false
	if not arena.is_domain_active() or arena.domain_overlay.clash_active:
		return false
	var target_node := target as Node3D
	return target_node != null and arena.is_position_in_domain(target_node.global_position, false)


# 供角色控制器查询自身是否仍受当前领域负面效果影响（开放领域出圈后按量计费等立即停扣）。
static func is_domain_debuff_active_on(arena: ArenaMain, target: Node) -> bool:
	return arena.domain_overlay != null and is_instance_valid(arena.domain_overlay) \
			and arena.is_enemy_affected_by_domain(arena.domain_overlay.owner_fighter, target)


static func capture_initial_enemies(arena: ArenaMain, owner_f: FighterController) -> void:
	if owner_f == null or not is_instance_valid(owner_f):
		return
	var center := arena.get_active_domain_center()
	var catch_r := arena.get_active_domain_radius() + 0.5
	for f in arena.get_fighters():
		if f == null or not is_instance_valid(f) or f.is_dead or not arena._is_enemy_of(owner_f, f):
			continue
		if arena._flat_distance(f.global_position, center) <= catch_r:
			arena._domain_trapped_ids[f.get_instance_id()] = true


static func clear_trap_state(arena: ArenaMain) -> void:
	arena._domain_trapped_ids.clear()
	arena._domain_wall_last_fx_frame.clear()
	# 领域结束/取消时，清理由 ChatGPT 领域 tick 施加但尚未自然衰减完的过载（出圈或领域消失不应继续吃减速）。
	for tracked_id in arena._domain_overload_ids.keys():
		var obj := instance_from_id(int(tracked_id))
		if obj is FighterController and is_instance_valid(obj) and not obj.is_dead:
			(obj as FighterController).overload_timer = 0.0
	arena._domain_overload_ids.clear()


static func clear_position(f: FighterController, rim: Vector3, outward: Vector3, radius: float) -> Vector3:
	# 用角色实际碰撞体检查落点。略抬探测起点，避免把贴地接触当作嵌墙。
	var probe := f.global_transform
	for i in range(ceili(radius / 0.35)):
		var candidate := rim - outward * (i * 0.35)
		probe.origin = candidate + Vector3.UP * 0.01
		if not f.test_move(probe, Vector3.DOWN * 0.01, null, 0.001, true):
			return candidate
		if not f.test_move(probe, Vector3.ZERO, null, 0.001, true):
			return probe.origin
	return rim


static func enforce_closed_barrier(arena: ArenaMain) -> void:
	if arena.domain_overlay == null or not is_instance_valid(arena.domain_overlay) \
			or not arena.domain_overlay.is_active or arena.domain_overlay.clash_active:
		arena._clear_domain_trap_state()
		return
	if not arena.is_domain_closed_barrier():
		arena._clear_domain_trap_state()
		return
	var owner_f: FighterController = arena.domain_overlay.owner_fighter as FighterController
	if owner_f == null or not is_instance_valid(owner_f):
		return

	# 只限制展开瞬间被封的敌人。圈外敌人之后擦边或穿过结界都不补抓。
	var center := arena.get_active_domain_center()
	var wall_r := maxf(0.5, arena.get_active_domain_radius() - 0.8)
	var now_frame := Engine.get_physics_frames()
	for f in arena.get_fighters():
		if f == null or not is_instance_valid(f) or f.is_dead or not arena._is_enemy_of(owner_f, f):
			continue
		var id: int = f.get_instance_id()
		if not arena._domain_trapped_ids.has(id):
			continue
		var offset := Vector3(f.global_position.x - center.x, 0.0, f.global_position.z - center.z)
		var dist := offset.length()
		var outward: Vector3 = offset / dist if dist > 0.001 else Vector3.RIGHT
		var radial_v: float = f.velocity.x * outward.x + f.velocity.z * outward.z
		# 超过壁面立即钳制；若已被压回壁内边缘但仍持续向外推挤（dash/闪避速度），也给予壁面阻尼与节流波纹。
		var pressing_wall: bool = dist >= wall_r - 0.25 and radial_v > 2.0
		var parkour: ParkourController = f.parkour
		var traversing := is_instance_valid(parkour) and (parkour.is_climbing or parkour.is_mantling)
		var crossing := false
		if traversing:
			# 翻越直接插值坐标且速度为零，必须在首次插值前检查落点。
			var next_pos: Vector3 = parkour.mantle_target if parkour.is_mantling \
					else f.global_position + f.velocity * arena.get_physics_process_delta_time()
			crossing = Vector2(next_pos.x - center.x, next_pos.z - center.z).length_squared() > wall_r * wall_r
		if dist <= wall_r and not pressing_wall and not crossing:
			continue
		if traversing:
			parkour.cancel_traversal()
			f.velocity.y = minf(f.velocity.y, 0.0)

		# 水平钳制回 d_r - 0.8，消除向外径向速度并附加轻微向内弹性回推（纵向速度保留）。
		if dist > wall_r:
			var clamped: Vector3 = center + outward * wall_r
			clamped.y = f.global_position.y
			f.global_position = arena._domain_clear_position(f, clamped, outward, wall_r)
		if radial_v > 0.0:
			f.velocity -= outward * radial_v
		f.velocity -= outward * maxf(4.0 if traversing else 1.2, minf(radial_v * 0.25, ArenaMain.DOMAIN_WALL_REBOUND_SPEED))

		# 每 0.35s（21 物理帧）节流触发一次结界波纹与「结界封锁!」飘字。
		var last_fx: int = int(arena._domain_wall_last_fx_frame.get(id, -100000))
		if now_frame - last_fx >= ArenaMain.DOMAIN_WALL_FX_INTERVAL_FRAMES:
			arena._domain_wall_last_fx_frame[id] = now_frame
			var fx_pos: Vector3 = center + outward * wall_r
			arena.spawn_fx_burst(Vector3(fx_pos.x + outward.x * 0.6, f.global_position.y + 1.2, fx_pos.z + outward.z * 0.6),
					Color(0.45, 0.90, 1.0, 0.9), 8, 0.24, 0.36)
			arena.spawn_shockwave(Vector3(fx_pos.x, f.global_position.y + 0.2, fx_pos.z), Color(0.55, 0.92, 1.0), 2.6, 0.28)
			# 封闭结界弹回被困敌人：触发结界命中涟漪（has_method 探测，并行接入零竞态）。
			if arena.domain_overlay != null and arena.domain_overlay.has_method("trigger_barrier_ripple"):
				var push_pos := Vector3(fx_pos.x, f.global_position.y + 0.2, fx_pos.z)
				arena.domain_overlay.call("trigger_barrier_ripple", push_pos)
			arena.spawn_status_text(f.global_position, "结界封锁!", Color("#5ee7ff"))
