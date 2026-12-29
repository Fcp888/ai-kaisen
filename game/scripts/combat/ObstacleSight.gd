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
const LARGE_SPAN := SMALL_COVER_SPAN
const LARGE_MIN_HEIGHT := 1.2
const DESTRUCTIBLE_GROUP := "destructible"


## 碰撞体世界尺寸（width_x, height_y, depth_z）= 形状原始尺寸 × CollisionShape3D 的全局缩放。
## 读不到碰撞形状时返回 Vector3.ZERO，调用方按"未知物体"处理（不阻挡）。
static func get_obstacle_footprint(collider: Object) -> Vector3:
	if not is_instance_valid(collider) or not collider is Node3D or collider.is_queued_for_deletion():
		return Vector3.ZERO
	var body := collider as Node3D
	var shapes: Array[CollisionShape3D] = []
	_collect_collision_shapes(body, shapes, 0)
	if shapes.is_empty():
		return Vector3.ZERO
	var total: Vector3 = Vector3.ZERO
	for cs in shapes:
		if cs.shape == null or not cs.is_inside_tree() or cs.is_queued_for_deletion():
			continue
		var local: Vector3 = _shape_size(cs.shape)
		if local == Vector3.ZERO:
			continue
		var s: Vector3 = cs.global_basis.get_scale()
		var size := Vector3(absf(local.x * s.x), absf(local.y * s.y), absf(local.z * s.z))
		total = Vector3(maxf(total.x, size.x), maxf(total.y, size.y), maxf(total.z, size.z))
	return total


## 主地板必须宽而薄。超大场的平台单边可超过 22m，朝上的法线也可能属于柱顶。
static func is_ground_or_floor(collider: Object, _hit_normal: Vector3) -> bool:
	return _is_floor_footprint(get_obstacle_footprint(collider))


static func is_small_cover(collider: Object) -> bool:
	return _small_cover(collider, get_obstacle_footprint(collider))


static func _small_cover(collider: Object, fp: Vector3) -> bool:
	if is_instance_valid(collider) and collider is Node and collider.is_in_group(DESTRUCTIBLE_GROUP):
		return true
	var span := maxf(fp.x, fp.z)
	return span > 0.01 and span <= SMALL_COVER_SPAN and minf(fp.x, fp.z) <= SMALL_COVER_THIN


static func is_large_structure(collider: Object) -> bool:
	var fp := get_obstacle_footprint(collider)
	return _large_footprint(fp) and not _small_cover(collider, fp)


static func _large_footprint(fp: Vector3) -> bool:
	return maxf(fp.x, fp.z) > LARGE_SPAN and fp.y >= LARGE_MIN_HEIGHT and not _is_floor_footprint(fp)


## 出生点沿真实枪口连线回拉。墙距小于半个身位时最多退到胸口，绝不越墙。
static func clamp_spawn(world: World3D, origin: Vector3, muzzle: Vector3, excludes: Array[RID]) -> Vector3:
	if not muzzle.is_finite():
		return origin
	var hit := _ray(world, origin, muzzle, excludes)
	if hit.is_empty():
		return muzzle
	var contact: Vector3 = hit.position
	return contact.move_toward(origin, BODY_WIDTH * 0.5)


## 宽限只授予第一栋建筑。原射线上还有第二道实体时，不能拿偏移线替代真实弹道。
static func evaluate_shot(world: World3D, from_pos: Vector3, target_pos: Vector3, exclude_rids: Array = []) -> Dictionary:
	var empty_rids: Array[RID] = []
	var excludes := _to_rid_array(exclude_rids)
	var hit := _obstacle(world, from_pos, target_pos, excludes)
	if hit.is_empty():
		return _result(false, false, empty_rids, 0, Vector3.ZERO, false)
	var hit_pos: Vector3 = hit.position
	var rid: RID = hit.rid
	if hit.small_cover or not hit.large or not rid.is_valid():
		return _result(true, false, empty_rids, 0, hit_pos, hit.small_cover)

	excludes.append(rid)
	var behind := _obstacle(world, from_pos, target_pos, excludes)
	excludes.pop_back()
	if not behind.is_empty():
		return _result(true, false, empty_rids, 0, hit_pos, behind.small_cover)
	var side := _clear_side(world, from_pos, target_pos, hit.normal, excludes)
	if side == 0:
		return _result(true, false, empty_rids, 0, hit_pos, false)
	var grace: Array[RID] = [rid]
	return _result(false, true, grace, side, hit_pos, false)


static func has_melee_los(world: World3D, from_pos: Vector3, target_pos: Vector3, exclude_rids: Array = []) -> bool:
	if not from_pos.is_finite() or not target_pos.is_finite():
		return false
	return not bool(evaluate_shot(world, from_pos, target_pos, exclude_rids).blocked)


## 沿真实飞行段复核宽限。散射、追踪拐弯后不能凭旧 RID 横穿楼心，也不能豁免小掩体。
static func blocking_hit(world: World3D, a: Vector3, b: Vector3, grace_rids: Array[RID] = []) -> Dictionary:
	var excludes: Array[RID] = []
	var hit := _obstacle(world, a, b, excludes)
	if hit.is_empty() or not grace_rids.has(hit.rid) or not hit.large or hit.small_cover:
		return hit
	if _clear_side(world, a, b, hit.normal, excludes) == 0:
		return hit
	excludes.append(hit.rid)
	return _obstacle(world, a, b, excludes)


static func _clear_side(world: World3D, a: Vector3, b: Vector3, normal: Vector3, excludes: Array[RID]) -> int:
	var flat := Vector3(b.x - a.x, 0.0, b.z - a.z)
	var steep_roof_block := normal.y > FLOOR_NORMAL_Y and (a.y - b.y > LARGE_MIN_HEIGHT or a.y - b.y > flat.length())
	if steep_roof_block or flat.length_squared() < 0.000001:
		return 0
	var right := Vector3.UP.cross(flat.normalized())
	# 平移整条射线，长墙近端与远端的最大宽限同为 1.8m。
	for distance: float in [GRACE_NEAR, GRACE_FAR]:
		for side: int in [-1, 1]:
			var shift := right * float(side) * distance
			if _obstacle(world, a + shift, b + shift, excludes).is_empty():
				return side
	return 0


static func _obstacle(world: World3D, a: Vector3, b: Vector3, excludes: Array[RID]) -> Dictionary:
	var hit := _ray(world, a, b, excludes)
	if hit.is_empty():
		return hit
	var collider: Object = hit.collider
	var fp := get_obstacle_footprint(collider)
	var small := _small_cover(collider, fp)
	if not small and (_is_floor_footprint(fp) or fp.is_zero_approx()):
		return {}
	hit["small_cover"] = small
	hit["large"] = _large_footprint(fp)
	return hit


static func _ray(world: World3D, from_pos: Vector3, to_pos: Vector3, excludes: Array[RID]) -> Dictionary:
	if world == null or not from_pos.is_finite() or not to_pos.is_finite() or from_pos.distance_squared_to(to_pos) < 0.00000001:
		return {}
	var space := world.direct_space_state
	if space == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos, 1, excludes)
	query.hit_from_inside = true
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
	return minf(fp.x, fp.z) > FLOOR_SPAN and fp.y < LARGE_MIN_HEIGHT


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
		if not child is CollisionObject3D:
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
