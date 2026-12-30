extends RefCounted
## 镜头防穿墙球扫、起点验空、避障滞回、边界钳制、安全落位与震屏偏移。

const MOTION_KEY := &"_arena_camera_motion"
const ARM_APPROACH := 0.55
const ARM_HOLD := 0.075
const ARM_RELEASE_RATE := 5.5
const COVER_DISTANCE := 3.0
const PIVOT_DROPS := [0.0, 0.35, 0.7, 1.0]
const SETTLE_SQ := 0.000001


# 每台相机独立持有，不在静态表中保留角色、场景或物理空间。
class Motion:
	extends RefCounted
	var peak := 0.0
	var age := 0.0
	var frequency := 20.0
	var offset := 0.0
	var arm_limit := -1.0
	var target_id := 0
	var slew_time := 0.0
	var slew_sign := 0.0
	var first_person := false
	var lock_pitch := 0.0
	var hold_bearing := false
	var pivot_drop := 0.0
	var pivot_blocked := false
	var follow_origin := Vector3.ZERO
	var anchor_id := 0
	var desired_pos := Vector3.ZERO
	var desired_look := Vector3.ZERO


static func motion_for(camera: Camera3D) -> Motion:
	if not camera.has_meta(MOTION_KEY):
		camera.set_meta(MOTION_KEY, Motion.new())
	return camera.get_meta(MOTION_KEY) as Motion


static func clear_path(arena: ArenaMain, pivot: Vector3, endpoint: Vector3) -> Vector3:
	if not ArenaMain._live(arena):
		return pivot if pivot.is_finite() else Vector3.UP * 1.5
	if not pivot.is_finite():
		return arena.cam_current_pos if arena.cam_current_pos.is_finite() else Vector3.UP * 1.5
	var arm := endpoint - pivot
	var length := arm.length()
	if not is_finite(length) or length < 0.001:
		return pivot
	var world: World3D = arena.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	var probe: PhysicsShapeQueryParameters3D = arena._camera_probe
	if space == null or probe == null or probe.shape == null:
		return endpoint
	# 球扫覆盖近裁剪面，斜擦墙角时不能只保护镜头中心。正撞保留原 0.45m 余量。
	var extra := ArenaMain.CAMERA_MARGIN - ArenaMain.CAMERA_SKIN
	var travel := length + extra
	# 复用 ArenaMain 初始化的球体、查询参数和排除列表。引擎返回的结果只在本次调用中使用。
	probe.transform = Transform3D(Basis.IDENTITY, pivot)
	probe.motion = arm * (travel / length)
	var cast: PackedFloat32Array = space.cast_motion(probe)
	if cast.size() != 2 or not is_finite(cast[0]):
		return pivot
	if cast[0] >= 1.0:
		return endpoint
	return pivot + arm * (maxf(0.0, travel * cast[0] - extra) / length)


static func _pivot_free(space: PhysicsDirectSpaceState3D, probe: PhysicsShapeQueryParameters3D,
		point: Vector3) -> bool:
	probe.transform = Transform3D(Basis.IDENTITY, point)
	return space.intersect_shape(probe, 1).is_empty()


static func clear_pivot(arena: ArenaMain, pivot: Vector3, delta: float = 0.0) -> Vector3:
	# cast_motion 忽略起点已重叠的形状。檐下先降到胸口，离开时逐步升高，每个起点都验空。
	var motion := motion_for(arena.camera)
	motion.pivot_blocked = false
	var world: World3D = arena.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	var probe: PhysicsShapeQueryParameters3D = arena._camera_probe
	if space == null or probe == null or probe.shape == null:
		return pivot
	probe.motion = Vector3.ZERO
	var next_drop := move_toward(motion.pivot_drop, 0.0, 2.5 * delta)
	var raised := pivot - Vector3.UP * next_drop
	if _pivot_free(space, probe, raised):
		motion.pivot_drop = next_drop
		return raised
	if motion.pivot_drop > next_drop:
		var previous := pivot - Vector3.UP * motion.pivot_drop
		if _pivot_free(space, probe, previous):
			return previous
	for drop: float in PIVOT_DROPS:
		if drop <= motion.pivot_drop:
			continue
		var candidate := pivot - Vector3.UP * drop
		if _pivot_free(space, probe, candidate):
			motion.pivot_drop = drop
			return candidate
	# 全部重叠时保留上一帧机位，下一帧从头重试，避免从几何体内扫到墙后。
	motion.pivot_drop = 0.0
	motion.pivot_blocked = true
	return pivot


## 限制的是相对角色的臂长。墙角短暂离开探针时保持距离，确认畅通后才缓慢伸长。
static func resolve_obstruction(arena: ArenaMain, pivot: Vector3, desired: Vector3,
		delta: float = 0.0, initial: bool = false, first_person: bool = false) -> Vector3:
	if not ArenaMain._live(arena) or not ArenaMain._live(arena.camera):
		return pivot if pivot.is_finite() else Vector3.UP * 1.5
	var motion := motion_for(arena.camera)
	if initial or first_person or not is_finite(motion.arm_limit) or not is_finite(arena._camera_recovery):
		motion.arm_limit = -1.0
		arena._camera_recovery = 0.0
	var arm := desired - pivot
	var length := arm.length()
	if not is_finite(length):
		return clear_path(arena, pivot, pivot)
	if first_person or length < 0.001:
		return desired
	# 向前多探一段。接近墙面时用二次曲线衔接自由臂长与硬上限，始终落在安全侧。
	var probe_end := desired + arm * (ARM_APPROACH / length)
	var safe := clear_path(arena, pivot, probe_end)
	var blocked := safe != probe_end
	var under_cover := false
	if not blocked:
		if motion.arm_limit < 0.0:
			return desired
		safe = desired
	else:
		var gap := pivot.distance_to(safe) - length
		if gap > -ARM_APPROACH:
			var inset := ARM_APPROACH - gap
			safe = pivot.move_toward(desired, maxf(0.0, length - inset * inset / (4.0 * ARM_APPROACH)))
		# 斜向上撞到桥底时，在已通过的高度尝试平缓退后。仍要球扫，不能绕过立柱。
		if arm.y > 0.1 and pivot.distance_squared_to(safe) < COVER_DISTANCE * COVER_DISTANCE:
			var low := pivot + arm.limit_length(COVER_DISTANCE)
			low.y = safe.y
			var alternate := clear_path(arena, pivot, low)
			if pivot.distance_to(alternate) > pivot.distance_to(safe) + 0.05:
				safe = alternate
				under_cover = true
	var distance := pivot.distance_to(safe)
	if blocked and (motion.arm_limit < 0.0 or distance <= motion.arm_limit + 0.01):
		motion.arm_limit = distance if motion.arm_limit < 0.0 else minf(motion.arm_limit, distance)
		arena._camera_recovery = ARM_HOLD
	elif motion.arm_limit >= 0.0:
		var dt := clampf(delta, 0.0, 0.1) if is_finite(delta) else 0.0
		var release_dt := maxf(0.0, dt - arena._camera_recovery)
		arena._camera_recovery = maxf(0.0, arena._camera_recovery - dt)
		if distance > motion.arm_limit:
			motion.arm_limit = lerpf(motion.arm_limit, distance, 1.0 - exp(-ARM_RELEASE_RATE * release_dt))
		if not blocked and distance <= motion.arm_limit + 0.01 and arena._camera_recovery <= 0.0:
			motion.arm_limit = -1.0
	if motion.arm_limit >= 0.0:
		safe = pivot.move_toward(safe, motion.arm_limit)
		# 紧贴柱子时沿安全侧抬高镜头，二次球扫防止退入桥面。
		var lift := 1.4 - pivot.distance_to(safe)
		if lift > 0.0 and not under_cover:
			var lifted := clear_path(arena, pivot, safe + Vector3.UP * lift)
			if pivot.distance_squared_to(lifted) > pivot.distance_squared_to(safe):
				safe = lifted
	return safe


static func bounds(pos: Vector3, max_radius: float) -> Vector3:
	var flat := Vector2(pos.x, pos.z).limit_length(max_radius)
	return Vector3(flat.x, maxf(pos.y, 1.35), flat.y)


static func place_camera(arena: ArenaMain, pivot: Vector3, shake: Vector3, max_radius: float) -> void:
	place_checked(arena, pivot, shake, max_radius, Vector3.INF)


static func place_checked(arena: ArenaMain, pivot: Vector3, shake: Vector3, max_radius: float,
		checked: Vector3) -> void:
	if not ArenaMain._live(arena) or not ArenaMain._live(arena.camera) or not pivot.is_finite():
		return
	# 只有本帧、同一起点且终点完全相同时才能省略复扫。插值后的弦可能穿过墙角。
	var requested := arena._camera_bounds(arena.cam_current_pos, max_radius)
	var safe := requested if requested == checked else arena._clear_camera_path(pivot, requested)
	arena.cam_current_pos = safe
	if safe != requested:
		var motion := motion_for(arena.camera)
		var limit := pivot.distance_to(safe)
		if motion.arm_limit < 0.0 or limit < motion.arm_limit:
			motion.arm_limit = limit
			arena._camera_recovery = ARM_HOLD
	# 震屏只移动渲染机位。擦过柱边时舍弃会大幅拉近镜头的偏移，不能污染跟随臂长。
	if shake.is_finite() and shake != Vector3.ZERO:
		var shaken := arena._clear_camera_path(pivot, arena._camera_bounds(safe + shake, max_radius))
		if shaken.distance_squared_to(safe) <= shake.length_squared() + SETTLE_SQ:
			safe = shaken
	aim_camera(arena, safe, shake)


static func aim_camera(arena: ArenaMain, safe: Vector3, shake: Vector3) -> void:
	if not safe.is_finite():
		return
	var view := arena.cam_current_look - safe
	if shake.is_finite():
		view += shake * 0.35
	var view_sq := view.length_squared()
	# 直接用相对向量建基，远处也不会因给世界坐标补极小量而丢掉水平分量。
	if not is_finite(view_sq) or view_sq < SETTLE_SQ or Vector2(view.x, view.z).length_squared() < view_sq * 0.0001:
		var yaw := arena._camera_yaw if is_finite(arena._camera_yaw) else 0.0
		var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
		if not is_finite(view_sq) or view_sq < SETTLE_SQ:
			view = forward
		else:
			view = Vector3.UP * view.y + forward * (absf(view.y) * 0.015)
	var pose := Transform3D(Basis.looking_at(view, Vector3.UP), safe)
	if arena.camera.global_transform != pose:
		arena.camera.global_transform = pose


static func shake_offset(arena: ArenaMain, delta: float) -> Vector3:
	var shake_off := Vector3.ZERO
	if not AudioManager.camera_shake_enabled:
		arena.shake_amount = 0.0
	elif arena.shake_amount > 0.0:
		arena._shake_time += delta * 15.0
		shake_off = Vector3(
			arena._shake_noise.get_noise_2d(arena._shake_time, 0.0),
			arena._shake_noise.get_noise_2d(arena._shake_time, 37.0),
			arena._shake_noise.get_noise_2d(arena._shake_time, 73.0)
		) * arena.shake_amount * arena.shake_amount
		arena.shake_amount = maxf(0.0, arena.shake_amount - delta * 2.2)

	if AudioManager.camera_shake_enabled:
		shake_off += arena._push * arena._punch_remaining()
	return shake_off if shake_off.is_finite() else Vector3.ZERO
