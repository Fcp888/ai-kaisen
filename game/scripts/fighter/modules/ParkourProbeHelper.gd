extends RefCounted
## 跑酷射线探测、边角扇形保底、"climbable" 过滤与登墙/翻越轻特效纯函数集。


static func raycast(body: CharacterBody3D, from: Vector3, to: Vector3) -> Dictionary:
	if not is_instance_valid(body) or not body.is_inside_tree() or not from.is_finite() or not to.is_finite():
		return {}
	var world: World3D = body.get_world_3d()
	if world == null:
		return {}
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to)
	q.collision_mask = 1
	q.exclude = [body.get_rid()]
	q.collide_with_areas = false
	q.collide_with_bodies = true
	return world.direct_space_state.intersect_ray(q)


static func is_climbable(collider: Object) -> bool:
	if not is_instance_valid(collider):
		return false
	var wall: StaticBody3D = collider as StaticBody3D
	return is_instance_valid(wall) and not wall.is_queued_for_deletion() \
		and wall.is_in_group("climbable") and not wall.is_in_group("destructible")


static func _arena_radius(body: CharacterBody3D) -> float:
	if body.has_method("_effective_arena_radius"):
		return float(body.call("_effective_arena_radius"))
	return GameState.get_active_arena_radius()


static func is_valid_climb_hit(body: CharacterBody3D, hit: Dictionary, max_normal_y: float) -> bool:
	if hit.is_empty():
		return false
	var n: Vector3 = hit.get("normal", Vector3.UP)
	if not n.is_finite() or n.length_squared() < 0.000001 or absf(n.normalized().y) >= max_normal_y:
		return false
	if not is_climbable(hit.get("collider")):
		return false
	if is_instance_valid(body) and hit.has("position"):
		var hp: Vector3 = hit["position"]
		var radius: float = _arena_radius(body)
		var limit: float = maxf(1.0, radius - 0.5)
		if is_finite(radius) and (hp.x * hp.x + hp.z * hp.z) > limit * limit:
			return false
	return true


static func can_land_at(body: CharacterBody3D, top: Vector3, clearance: float) -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or not top.is_finite():
		return false
	var radius: float = _arena_radius(body)
	var limit: float = maxf(1.0, radius - GameState.CHAR_FOOTPRINT * 0.5)
	if not is_finite(radius) or Vector2(top.x, top.z).length_squared() > limit * limit:
		return false
	var landing: Transform3D = body.global_transform
	landing.origin = top + Vector3.UP * clearance
	return not body.test_move(landing, Vector3.ZERO, null, 0.001, true)


static func probe_ledge_top_dir(pc: ParkourController, normal: Vector3, wall_hit_pos: Vector3, probe_dir: Vector3) -> Dictionary:
	var body: CharacterBody3D = pc.body
	if not is_instance_valid(body) or not body.is_inside_tree() or not wall_hit_pos.is_finite():
		return {}
	var flat_n: Vector3 = Vector3(normal.x, 0.0, normal.z)
	if not flat_n.is_finite() or flat_n.length_squared() < 0.000001:
		return {}
	var into: Vector3 = (-flat_n).normalized()
	var head_from: Vector3 = body.global_position + Vector3(0.0, 1.98 + ParkourController.MANTLE_EXTRA_REACH, 0.0)
	var head_to: Vector3 = head_from + into * (ParkourController.WALL_CHECK_DIST + 0.35)
	if not raycast(body, head_from, head_to).is_empty():
		return {}
	var offsets: Array[Vector3] = [into * 0.58]
	if probe_dir.is_finite() and probe_dir.length_squared() > 0.000001:
		var pd: Vector3 = probe_dir.normalized()
		offsets.append(pd * 0.65)
		var diag: Vector3 = into + pd
		if diag.length_squared() > 0.000001:
			offsets.append(diag.normalized() * 0.62)
	for offset: Vector3 in offsets:
		var over_x: float = wall_hit_pos.x + offset.x
		var over_z: float = wall_hit_pos.z + offset.z
		var top_from: Vector3 = Vector3(over_x, body.global_position.y + 2.45 + ParkourController.MANTLE_EXTRA_REACH, over_z)
		var top_to: Vector3 = Vector3(over_x, body.global_position.y + ParkourController.EDGE_ASSIST_MIN_RISE * 0.5, over_z)
		var top_hit: Dictionary = raycast(body, top_from, top_to)
		if top_hit.is_empty() or not is_climbable(top_hit.get("collider")):
			continue
		var tn: Vector3 = top_hit.get("normal", Vector3.ZERO)
		if not tn.is_finite() or tn.y < 0.72 or not can_land_at(body, top_hit["position"], ParkourController.MANTLE_CLEARANCE):
			continue
		return top_hit
	return {}


static func probe_wall(pc: ParkourController, probe_dir: Vector3, min_facing: float = 0.30) -> Dictionary:
	if not probe_dir.is_finite() or probe_dir.length_squared() < 0.000001:
		return {}
	var body: CharacterBody3D = pc.body
	var base: Vector3 = probe_dir.normalized()
	var best: Dictionary = {}
	var best_facing: float = -1.0
	var heights: Array[float] = [ParkourController.PROBE_CHEST_HEIGHT, ParkourController.PROBE_ANKLE_HEIGHT]
	var angles: Array[float] = [0.0, ParkourController.PROBE_FAN_ANGLE, -ParkourController.PROBE_FAN_ANGLE]
	for height: float in heights:
		for angle: float in angles:
			var dir: Vector3 = base.rotated(Vector3.UP, angle)
			var origin: Vector3 = body.global_position + Vector3(0.0, height, 0.0)
			var hit: Dictionary = raycast(body, origin, origin + dir * ParkourController.WALL_CHECK_DIST)
			if not is_valid_climb_hit(body, hit, ParkourController.WALL_MAX_NORMAL_Y):
				continue
			var wn: Vector3 = (hit["normal"] as Vector3).normalized()
			var facing: float = base.dot(-wn)
			if facing < min_facing:
				continue
			var rank: float = facing + (0.30 if height >= ParkourController.PROBE_CHEST_HEIGHT else 0.0) - absf(angle) * 0.25
			if rank > best_facing:
				best_facing = rank
				best = hit
	return best


static func probe_wall_keep(pc: ParkourController, into: Vector3) -> Dictionary:
	var body: CharacterBody3D = pc.body
	var check_from: Vector3 = body.global_position + Vector3(0.0, ParkourController.PROBE_CHEST_HEIGHT, 0.0)
	var check_len: float = ParkourController.WALL_CHECK_DIST + 0.35
	var hit: Dictionary = raycast(body, check_from, check_from + into * check_len)
	if is_valid_climb_hit(body, hit, ParkourController.WALL_MAX_NORMAL_Y):
		return hit
	var fan_angles: Array[float] = [ParkourController.PROBE_FAN_ANGLE, -ParkourController.PROBE_FAN_ANGLE]
	for ang: float in fan_angles:
		var fan_hit: Dictionary = raycast(body, check_from, check_from + into.rotated(Vector3.UP, ang) * check_len)
		if is_valid_climb_hit(body, fan_hit, ParkourController.WALL_MAX_NORMAL_Y):
			return fan_hit
	return hit


static func probe_edge_assist(pc: ParkourController, probe_dir: Vector3) -> Dictionary:
	var body: CharacterBody3D = pc.body
	var feet: Vector3 = body.global_position
	var best: Dictionary = {}
	var best_rank: float = -INF
	var heights: Array[float] = [ParkourController.PROBE_ANKLE_HEIGHT, ParkourController.EDGE_ASSIST_MIN_RISE * 0.5]
	var angles: Array[float] = [0.0, ParkourController.PROBE_FAN_ANGLE, -ParkourController.PROBE_FAN_ANGLE]
	for height: float in heights:
		for angle: float in angles:
			var dir: Vector3 = probe_dir.rotated(Vector3.UP, angle)
			var origin: Vector3 = feet + Vector3(0.0, height, 0.0)
			var hit: Dictionary = raycast(body, origin, origin + dir * ParkourController.EDGE_ASSIST_DIST)
			if not is_valid_climb_hit(body, hit, ParkourController.WALL_MAX_NORMAL_Y):
				continue
			var wn: Vector3 = (hit["normal"] as Vector3).normalized()
			var facing: float = probe_dir.dot(-wn)
			if facing < 0.35:
				continue
			var rank: float = facing - absf(angle) * 0.25
			if rank <= best_rank:
				continue
			var ledge: Dictionary = probe_ledge_top_dir(pc, wn, hit["position"] as Vector3, probe_dir)
			if ledge.is_empty():
				continue
			var lp: Vector3 = ledge["position"]
			var rise: float = lp.y - feet.y
			if rise < ParkourController.EDGE_ASSIST_MIN_RISE or rise > ParkourController.EDGE_ASSIST_MAX_RISE:
				continue
			var head_from: Vector3 = Vector3(lp.x, lp.y + 0.02, lp.z)
			var head_to: Vector3 = Vector3(lp.x, lp.y + ParkourController.EDGE_ASSIST_HEADROOM, lp.z)
			if not raycast(body, head_from, head_to).is_empty():
				continue
			best_rank = rank
			best = {"ledge": lp, "normal": wn, "support": ledge["collider"]}
	return best


static func _fx_mesh(parent: Node3D, mesh: Mesh, tint: Color, tween: Tween, duration: float) -> MeshInstance3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = tint
	var instance: MeshInstance3D = MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(instance)
	tween.tween_property(material, "albedo_color:a", 0.0, duration)
	return instance


static func spawn_traversal_fx(pc: ParkourController, wall_jump: bool) -> void:
	var body: CharacterBody3D = pc.body
	if not is_instance_valid(body) or not body.is_inside_tree() or body.is_queued_for_deletion():
		return
	var parent: Node = body.get_parent()
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return
	var origin: Vector3 = pc.mantle_target + Vector3.UP * 0.04
	var normal: Vector3 = Vector3.UP
	if wall_jump:
		normal = pc.wall_normal
		var foot: Vector3 = body.global_position + Vector3.UP * 0.36
		origin = foot + normal * ((pc._wall_contact - foot).dot(normal) + 0.018)
	var fx: Node3D = Node3D.new()
	fx.top_level = true
	fx.transform = Transform3D(Basis(Quaternion(Vector3.UP, normal)), origin)
	parent.add_child(fx)
	var duration: float = 0.24 if wall_jump else 0.22
	var tween: Tween = fx.create_tween().set_parallel()
	var torus: TorusMesh = TorusMesh.new()
	torus.outer_radius = 0.30
	torus.inner_radius = 0.28
	torus.rings = 32
	torus.ring_segments = 6
	var tint: Color = Color(0.78, 0.85, 0.88, 0.74) if wall_jump else Color(0.72, 0.86, 0.88, 0.56)
	var ring: MeshInstance3D = _fx_mesh(fx, torus, tint, tween, duration)
	ring.scale = Vector3.ONE * 0.36
	var end_scale: float = 1.55 if wall_jump else 0.94
	tween.tween_property(ring, "scale", Vector3.ONE * end_scale, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	if wall_jump:
		var dust: SphereMesh = SphereMesh.new()
		dust.radial_segments = 8
		dust.rings = 4
		for i: int in range(3):
			var puff: MeshInstance3D = _fx_mesh(fx, dust, Color(0.86, 0.82, 0.75, 0.38), tween, duration)
			var spread: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, TAU * float(i) / 3.0)
			puff.position = spread * 0.08
			puff.scale = Vector3.ONE * (0.055 + float(i) * 0.012)
			var drift: Vector3 = spread * 0.21 + Vector3.UP * (0.32 - float(i) * 0.06)
			tween.tween_property(puff, "position", drift, duration)
			tween.tween_property(puff, "scale", puff.scale * 1.8, duration)
	tween.chain().tween_callback(fx.queue_free)
