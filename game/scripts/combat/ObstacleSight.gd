extends RefCounted
class_name ObstacleSight
## 防穿模视线判定（纯静态几何分类，零舞台名 / 建筑名写死）。
## 契约对齐 FighterController.gd：
##   has_melee_los(world, from_pos, target_pos, exclude_rids) -> bool
##   evaluate_shot(world, from_pos, target_pos, exclude_rids) -> Dictionary
## 分类只读碰撞体真实尺寸（CollisionShape3D 的 Box/Cylinder/Sphere/Capsule/Convex × scale）：
##   地面/地板 -> 不阻挡；小掩体 -> 永久阻挡；大型建筑 -> 1~2 身位擦边放行，否则彻底阻挡。

const BODY_WIDTH := 0.90
const GRACE_NEAR := BODY_WIDTH
const GRACE_FAR := BODY_WIDTH * 2.0
const FLOOR_NORMAL_Y := 0.72
const FLOOR_SPAN := 22.0
const SMALL_COVER_SPAN := 4.2
const SMALL_COVER_THIN := 3.6
const LARGE_SPAN := 4.2
const LARGE_MIN_HEIGHT := 1.2
const DESTRUCTIBLE_GROUP := "destructible"


## 碰撞体世界尺寸（width_x, height_y, depth_z）= 形状原始尺寸 × CollisionShape3D 的全局缩放。
## 读不到碰撞形状时返回 Vector3.ZERO，调用方按"未知物体"处理（不阻挡）。
static func get_obstacle_footprint(collider: Object) -> Vector3:
	var body := collider as Node3D
	if body == null:
		return Vector3.ZERO
	var shapes: Array[CollisionShape3D] = []
	_collect_collision_shapes(body, shapes, 0)
	if shapes.is_empty():
		return Vector3.ZERO
	var total: Vector3 = Vector3.ZERO
	for cs in shapes:
		if cs.shape == null or not cs.is_inside_tree():
			continue
		var local: Vector3 = _shape_size(cs.shape)
		if local == Vector3.ZERO:
			continue
		var s: Vector3 = cs.global_basis.get_scale()
		var size := Vector3(absf(local.x * s.x), absf(local.y * s.y), absf(local.z * s.z))
		total = Vector3(maxf(total.x, size.x), maxf(total.y, size.y), maxf(total.z, size.z))
	return total


## 地面/地板：朝上的命中面，或跨度超过场地主地板量级的超大平面。
static func is_ground_or_floor(collider: Object, hit_normal: Vector3) -> bool:
	if hit_normal.y > FLOOR_NORMAL_Y:
		return true
	return _is_floor_footprint(get_obstacle_footprint(collider))


## 小型掩体/矮柱：可破坏组，或"非地面 + 一个身位量级"的柱状/箱状遮挡物。
## 命中即永久阻挡，绝不擦边放行。
static func is_small_cover(collider: Object) -> bool:
	var node := collider as Node
	if node != null and node.is_in_group(DESTRUCTIBLE_GROUP):
		return true
	var fp: Vector3 = get_obstacle_footprint(collider)
	if _is_floor_footprint(fp):
		return false
	var span: float = maxf(fp.x, fp.z)
	var thin: float = minf(fp.x, fp.z)
	if span <= 0.01:
		return false
	return span <= SMALL_COVER_SPAN and thin <= SMALL_COVER_THIN


## 大型建筑：非地面、非小掩体，且跨度超过 4.2m、高度不低于 1.2m。
static func is_large_structure(collider: Object) -> bool:
	var fp: Vector3 = get_obstacle_footprint(collider)
	if _is_floor_footprint(fp):
		return false
	if is_small_cover(collider):
		return false
	return maxf(fp.x, fp.z) > LARGE_SPAN and fp.y >= LARGE_MIN_HEIGHT


## 视线/弹道判定。返回字段固定为：
## blocked / edge_grace / grace_rids(Array[RID]) / clear_side / hit_pos / small_cover
static func evaluate_shot(world: World3D, from_pos: Vector3, target_pos: Vector3, exclude_rids: Array = []) -> Dictionary:
	var empty_rids: Array[RID] = []
	if world == null or _has_nan(from_pos) or _has_nan(target_pos):
		return _result(false, false, empty_rids, 0, Vector3.ZERO, false)
	if from_pos.distance_squared_to(target_pos) < 0.000001:
		return _result(false, false, empty_rids, 0, Vector3.ZERO, false)

	var excludes: Array[RID] = _to_rid_array(exclude_rids)
	var hit: Dictionary = _ray(world, from_pos, target_pos, excludes)
	if hit.is_empty():
		return _result(false, false, empty_rids, 0, Vector3.ZERO, false)

	var collider: Object = hit.get("collider", null)
	var normal_v: Variant = hit.get("normal", Vector3.UP)
	var normal: Vector3 = normal_v if normal_v is Vector3 else Vector3.UP
	var pos_v: Variant = hit.get("position", from_pos)
	var hit_pos: Vector3 = pos_v if pos_v is Vector3 else from_pos
	var rid_v: Variant = hit.get("rid", RID())
	var hit_rid: RID = rid_v if rid_v is RID else RID()

	var is_main_floor: bool = _is_floor_footprint(get_obstacle_footprint(collider))
	# 主场地地面永不阻挡；若是高台屋顶被由上向下打穿（目标藏在台下 >1.2m），按大型建筑规则走 1~2 身位擦边判定，绝不穿楼板直打。
	var steep_roof_block: bool = (not is_main_floor) and normal.y > FLOOR_NORMAL_Y and (from_pos.y - target_pos.y) > 1.2
	if is_ground_or_floor(collider, normal) and not steep_roof_block:
		return _result(false, false, empty_rids, 0, hit_pos, false)
	if is_small_cover(collider):
		return _result(true, false, empty_rids, 0, hit_pos, true)
	if not is_large_structure(collider):
		return _result(false, false, empty_rids, 0, hit_pos, false)

	return _evaluate_large_edge(world, from_pos, target_pos, hit_rid, hit_pos, excludes)


## 近战视线：被小掩体或大建筑彻底隔断时返回 false。
static func has_melee_los(world: World3D, from_pos: Vector3, target_pos: Vector3, exclude_rids: Array = []) -> bool:
	var result: Dictionary = evaluate_shot(world, from_pos, target_pos, exclude_rids)
	return not bool(result.get("blocked", false))


# ------------------------------------------------------------------ 内部实现

static func _evaluate_large_edge(world: World3D, from_pos: Vector3, target_pos: Vector3, hit_rid: RID, hit_pos: Vector3, excludes: Array[RID]) -> Dictionary:
	var empty_rids: Array[RID] = []
	if not hit_rid.is_valid():
		# 拿不到有效 RID 时无法安全放行，按彻底阻挡处理。
		return _result(true, false, empty_rids, 0, hit_pos, false)
	var flat := Vector3(target_pos.x - from_pos.x, 0.0, target_pos.z - from_pos.z)
	if flat.length_squared() < 0.000001:
		return _result(true, false, empty_rids, 0, hit_pos, false)
	var right := Vector3.UP.cross(flat.normalized()).normalized()
	if right.length_squared() < 0.000001:
		return _result(true, false, empty_rids, 0, hit_pos, false)

	var offsets: Array[float] = [GRACE_NEAR, GRACE_FAR]
	var sides: Array[int] = [-1, 1]
	for off in offsets:
		for side in sides:
			var shift: Vector3 = right * float(side) * off
			# 目标偏移线：目标侧横向让开 1~2 身位。
			var target_clear: bool = _line_clear(world, from_pos + shift * 0.4, target_pos + shift, hit_rid, excludes)
			# 施法侧偏移线：施法者侧横向让开 1~2 身位。
			var caster_clear: bool = _line_clear(world, from_pos + shift, target_pos, hit_rid, excludes)
			if target_clear or caster_clear:
				var grace: Array[RID] = [hit_rid]
				return _result(false, true, grace, side, hit_pos, false)
	return _result(true, false, empty_rids, 0, hit_pos, false)


## 偏移线是否畅通：未命中同一栋建筑，且未被小掩体或其它立墙挡住（地面不算遮挡）。
static func _line_clear(world: World3D, a: Vector3, b: Vector3, ignore_rid: RID, excludes: Array[RID]) -> bool:
	if a.distance_squared_to(b) < 0.000001:
		return false
	var hit: Dictionary = _ray(world, a, b, excludes)
	if hit.is_empty():
		return true
	var rid_v: Variant = hit.get("rid", RID())
	var rid: RID = rid_v if rid_v is RID else RID()
	if rid == ignore_rid:
		return false
	var collider: Object = hit.get("collider", null)
	var normal_v: Variant = hit.get("normal", Vector3.UP)
	var normal: Vector3 = normal_v if normal_v is Vector3 else Vector3.UP
	if is_ground_or_floor(collider, normal):
		return true
	if is_small_cover(collider) or is_large_structure(collider):
		return false
	return true


static func _ray(world: World3D, from_pos: Vector3, to_pos: Vector3, excludes: Array[RID]) -> Dictionary:
	if world == null:
		return {}
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos)
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false
	query.exclude = excludes
	return space.intersect_ray(query)


static func _result(blocked: bool, edge_grace: bool, rids: Array[RID], clear_side: int, hit_pos: Vector3, small_cover: bool) -> Dictionary:
	return {
		"blocked": blocked,
		"edge_grace": edge_grace,
		"grace_rids": rids,
		"clear_side": clear_side,
		"hit_pos": hit_pos,
		"small_cover": small_cover,
	}


static func _is_floor_footprint(fp: Vector3) -> bool:
	return maxf(fp.x, fp.z) > FLOOR_SPAN


static func _has_nan(v: Vector3) -> bool:
	return not v.is_finite()


static func _to_rid_array(src: Array) -> Array[RID]:
	var out: Array[RID] = []
	for item in src:
		if item is RID and (item as RID).is_valid() and not out.has(item):
			out.append(item)
	return out


static func _collect_collision_shapes(node: Node, out: Array[CollisionShape3D], depth: int) -> void:
	if node == null or depth > 3:
		return
	for child in node.get_children():
		var cs := child as CollisionShape3D
		if cs != null:
			if not cs.disabled:
				out.append(cs)
			continue
		_collect_collision_shapes(child, out, depth + 1)


static func _shape_size(shape: Shape3D) -> Vector3:
	if shape is BoxShape3D:
		return (shape as BoxShape3D).size
	if shape is CylinderShape3D:
		var cyl := shape as CylinderShape3D
		return Vector3(cyl.radius * 2.0, cyl.height, cyl.radius * 2.0)
	if shape is SphereShape3D:
		var r: float = (shape as SphereShape3D).radius * 2.0
		return Vector3(r, r, r)
	if shape is CapsuleShape3D:
		var cap := shape as CapsuleShape3D
		return Vector3(cap.radius * 2.0, cap.height, cap.radius * 2.0)
	if shape is ConvexPolygonShape3D:
		return _points_aabb((shape as ConvexPolygonShape3D).points)
	return Vector3.ZERO


static func _points_aabb(points: PackedVector3Array) -> Vector3:
	if points.is_empty():
		return Vector3.ZERO
	var lo: Vector3 = points[0]
	var hi: Vector3 = points[0]
	for p in points:
		lo = Vector3(minf(lo.x, p.x), minf(lo.y, p.y), minf(lo.z, p.z))
		hi = Vector3(maxf(hi.x, p.x), maxf(hi.y, p.y), maxf(hi.z, p.z))
	return hi - lo
