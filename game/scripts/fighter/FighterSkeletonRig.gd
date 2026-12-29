extends RefCounted
class_name FighterSkeletonRig
## 只在 Skeleton3D 的动画后处理阶段叠加姿态，不参与移动、命中或动画播放。

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HEAD_WEIGHT := 0.62
const CHEST_WEIGHT := 0.24
const HALF_FOV := deg_to_rad(115.0)
const CONTACT_DISTANCE := 1.45 # 与 FighterAI.FACE_HUG 一致
const TELEPORT_DISTANCE := 1.5
const HIT_IMPULSE_DECAY := 11.0 # 受击骨骼脉冲的指数衰减速率（越大回弹越快）

var _skeleton: Skeleton3D
var _head_index := -1
var _chest_index := -1
var _screen: VisibleOnScreenNotifier3D
var _target: Node3D
var _head: LookAtModifier3D
var _chest: LookAtModifier3D
var _spring: SpringBoneSimulator3D
var _limits: SpringLimits
var _hit_mod: HitImpulseModifier
var _built := false
var _running := false
var _last_position := Vector3.ZERO
var _weight := 0.0
var _aim := Vector3.ZERO # 角色局部空间的方位角、高度、水平距离

# 叠加式受击骨骼脉冲（脊柱/胸/头）。方向由局部命中方向符号决定，受击结束后平滑衰减归零。
# pitch：胸椎后仰（前正后负）；roll：侧向偏胸（左正右负）；yaw：头/肩扭转。
var hit_pitch := 0.0
var hit_roll := 0.0
var hit_yaw := 0.0
var _hit_kind := ""
var _hit_dir_local := Vector3.ZERO
var _hit_decay_until := 0.0


func bind(model: Node3D) -> void:
	dispose()
	if DisplayServer.get_name() == "headless" or not is_instance_valid(model):
		return
	for node in model.find_children("*", "Skeleton3D", true, false):
		var candidate := node as Skeleton3D
		if candidate.get_bone_count() > 0:
			_skeleton = candidate
			break
	if _skeleton == null:
		return
	for i in _skeleton.get_bone_count():
		var key := String(_skeleton.get_bone_name(i)).to_lower().replace("_", "")
		match key:
			"head", "jbipchead", "mixamorighead", "頭":
				_head_index = i
			"chest", "jbipcchest", "mixamorigspine2", "上半身2", "上半身２":
				_chest_index = i
			"upperchest", "jbipcupperchest", "spine2", "上半身":
				if _chest_index < 0:
					_chest_index = i
	_screen = VisibleOnScreenNotifier3D.new()
	_screen.aabb = AABB(Vector3(-1.5, -0.5, -1.5), Vector3(3.0, 3.0, 3.0))
	model.add_child(_screen)


## 记录一次受击的叠加骨骼脉冲（只写数据，不要求骨架已绑定；headless 下也可供 QA 校验方向符号）。
## local_dir 为角色局部空间的命中方向（+Z 向后、+X 向右，与 FighterVisualPose 约定一致）。
func note_hit(kind: String, local_dir: Vector3, _heavy: bool = false) -> void:
	var prof: Dictionary = Feel.get_hit_kind_profile(kind)
	_hit_kind = kind
	_hit_dir_local = local_dir
	# 前后（z）驱动胸椎后仰，左右（x）驱动侧向偏胸与头肩扭转，符号明确可辨。
	hit_pitch = local_dir.z * float(prof["spine_pitch"])
	hit_roll = -local_dir.x * float(prof["spine_roll"])
	hit_yaw = local_dir.x * float(prof["spine_roll"]) * 0.5 + local_dir.x * float(prof["head_roll"]) * 0.5
	_hit_decay_until = clampf(float(prof["hitstun"]) * 0.9 + 0.08, 0.08, 0.6)


## 供 QA 与 FighterVisualPose 读取最近一次受击的方向性数据（不含节点引用）。
func get_last_hit_reaction() -> Dictionary:
	return {"kind": _hit_kind, "dir": _hit_dir_local, "pitch": hit_pitch, "roll": hit_roll, "yaw": hit_yaw}


func _advance_hit_impulse(dt: float) -> void:
	if _hit_decay_until <= 0.0:
		if not is_zero_approx(hit_pitch) or not is_zero_approx(hit_roll) or not is_zero_approx(hit_yaw):
			hit_pitch = 0.0
			hit_roll = 0.0
			hit_yaw = 0.0
		return
	_hit_decay_until = maxf(0.0, _hit_decay_until - dt)
	# 指数衰减保证单调平滑归零，不出现反向回弹或 NaN。
	var keep: float = exp(-HIT_IMPULSE_DECAY * dt)
	hit_pitch *= keep
	hit_roll *= keep
	hit_yaw *= keep


func tick(fighter: FighterController, dt: float) -> void:
	if not is_instance_valid(_skeleton) or not is_instance_valid(_screen):
		return
	# 快速换场/重置瞬间根位置可能尚未写入有效值：跳过本帧，避免把 NaN 传进视线与弹簧。
	if not fighter.global_position.is_finite():
		return
	var arena := fighter.arena_ref
	var low_perf := is_instance_valid(arena) and arena.has_method("_is_low_perf") and bool(arena.call("_is_low_perf"))
	if (low_perf or not _skeleton.is_visible_in_tree() or not _screen.is_on_screen()
			or fighter.is_dead or fighter.hp <= 0.0 or fighter.state_name in ["ko", "victory"]):
		if _running:
			reset_for_round()
		return
	if not _built:
		_build(fighter)
	if _running and fighter.global_position.distance_squared_to(_last_position) > TELEPORT_DISTANCE * TELEPORT_DISTANCE:
		reset_for_round()
	_last_position = fighter.global_position
	_advance_hit_impulse(dt)
	if not _running:
		_running = true
		if is_instance_valid(_spring):
			_limits.active = true
			_spring.active = true # 4.4.1 在重新激活时自动 reset()
	if is_instance_valid(_target):
		_update_gaze(fighter, dt)


func _build(fighter: FighterController) -> void:
	_built = true
	if _head_index >= 0 or _chest_index >= 0:
		_target = Node3D.new()
		_target.name = "GazeTarget"
		fighter.add_child(_target)
		# 父骨先算，头部在已转动的胸部上补足视线。
		if _chest_index >= 0:
			_chest = _make_look(fighter, _chest_index, 24.0, 12.0)
		if _head_index >= 0:
			_head = _make_look(fighter, _head_index, 55.0, 25.0)
	_build_springs()
	# 叠加式受击脉冲修饰器：在视线/弹簧之后叠加上一层胸椎/头部冲击偏移。
	if _head_index >= 0 or _chest_index >= 0:
		_hit_mod = HitImpulseModifier.new()
		_hit_mod.rig = self
		_hit_mod.chest = _chest_index
		_hit_mod.head = _head_index
		_hit_mod.active = true
		_skeleton.add_child(_hit_mod)


func _make_look(fighter: FighterController, index: int, yaw: float, pitch: float) -> LookAtModifier3D:
	var look := LookAtModifier3D.new()
	look.active = false
	look.influence = 0.0
	_skeleton.add_child(look)
	look.bone_name = _skeleton.get_bone_name(index)
	look.target_node = look.get_path_to(_target)
	# 本项目 GLB 导入后已绕 Y 翻转，角色 -Z 对应骨骼 +Z。换模时按静止基选轴。
	var axes := (_skeleton.global_basis * _skeleton.get_bone_global_rest(index).basis).orthonormalized().transposed()
	var forward := axes * -fighter.global_basis.z
	var up := axes * Vector3.UP
	var axis := forward.abs().max_axis_index()
	match axis:
		Vector3.AXIS_X:
			look.forward_axis = SkeletonModifier3D.BONE_AXIS_PLUS_X if forward.x > 0 else SkeletonModifier3D.BONE_AXIS_MINUS_X
		Vector3.AXIS_Y:
			look.forward_axis = SkeletonModifier3D.BONE_AXIS_PLUS_Y if forward.y > 0 else SkeletonModifier3D.BONE_AXIS_MINUS_Y
		_:
			look.forward_axis = SkeletonModifier3D.BONE_AXIS_PLUS_Z if forward.z > 0 else SkeletonModifier3D.BONE_AXIS_MINUS_Z
	up[axis] = 0.0
	look.primary_rotation_axis = up.abs().max_axis_index() as Vector3.Axis
	look.use_secondary_rotation = true
	look.use_angle_limitation = true
	look.symmetry_limitation = true
	# 对称模式传入弧度总宽度，引擎在每一侧使用一半。
	look.primary_limit_angle = deg_to_rad(yaw * 2.0)
	look.secondary_limit_angle = deg_to_rad(pitch * 2.0)
	look.primary_damp_threshold = 0.7
	look.secondary_damp_threshold = 0.7
	look.duration = 0.10
	return look


func _head_position(fallback: Vector3) -> Vector3:
	if is_instance_valid(_skeleton) and _skeleton.is_inside_tree() and _head_index >= 0 and _head_index < _skeleton.get_bone_count():
		var point := _skeleton.to_global(_skeleton.get_bone_global_pose(_head_index).origin)
		if point.is_finite():
			return point
	return fallback


func _resolve_gaze_enemy(fighter: FighterController) -> FighterController:
	if fighter.lock_on:
		return fighter.opponent
	if is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("get_soft_lock_target"):
		var soft: Variant = fighter.arena_ref.get_soft_lock_target(fighter)
		if soft is FighterController:
			return soft as FighterController
	return null


func _can_look(fighter: FighterController) -> bool:
	if fighter.state_name in ["down", "downed", "knockdown"]:
		return false
	if fighter.hitstun_timer > 0.0 and fighter.hitstun_duration > 0.3:
		return false
	if fighter.state_name == "cast" and fighter.cast_slot == "F":
		return false
	if fighter.state_name == "attack" and fighter.attack_step == 4:
		return false
	var foe := _resolve_gaze_enemy(fighter)
	if (not is_instance_valid(foe) or foe == fighter or foe.is_queued_for_deletion()
			or not foe.is_visible_in_tree() or foe.is_dead or foe.hp <= 0.0):
		return false
	var offset := foe.global_position - fighter.global_position
	offset.y = 0.0
	var distance := offset.length()
	if not is_finite(distance) or distance < 0.2:
		return false
	var direction := offset / distance
	if -fighter.global_basis.z.dot(direction) < cos(HALF_FOV):
		return false
	return distance <= CONTACT_DISTANCE or fighter.wish_dir.dot(direction) >= -0.45


func _update_gaze(fighter: FighterController, dt: float) -> void:
	var tracking := _can_look(fighter)
	if tracking:
		var foe := _resolve_gaze_enemy(fighter)
		var point := foe.global_position + Vector3.UP * 1.45
		# 对手骨架 rig 可能尚未构建或已 dispose：安全回退到胸口高度，绝不空引用。
		if foe._skeleton_rig != null:
			point = foe._skeleton_rig._head_position(point)
		var local := fighter.to_local(point)
		# 左右大角度切目标时，沿正前方转过去，避免直线插值穿过自己的头。
		var yaw := clampf(atan2(local.x, -local.z), -HALF_FOV, HALF_FOV)
		var goal := Vector3(yaw, local.y, maxf(0.45, Vector2(local.x, local.z).length()))
		_aim = goal if _weight == 0.0 else _aim.lerp(goal, 1.0 - exp(-12.0 * dt))
		_target.position = Vector3(sin(_aim.x) * _aim.z, _aim.y, -cos(_aim.x) * _aim.z)
	elif _weight == 0.0:
		return
	var rate := 10.0 if tracking else 20.0
	var weight := lerpf(_weight, 1.0 if tracking else 0.0, 1.0 - exp(-rate * dt))
	_set_weight(0.0 if not tracking and weight < 0.003 else weight)


func _set_weight(weight: float) -> void:
	_weight = weight
	if is_instance_valid(_chest):
		_chest.influence = weight * CHEST_WEIGHT
		_chest.active = weight > 0.0
	if is_instance_valid(_head):
		_head.influence = weight * HEAD_WEIGHT
		_head.active = weight > 0.0


# 4.4.1 的弹簧只有旋转轴约束。紧挨模拟器之前记录动画，模拟完成信号内限制增量。
# 只处理二级骨，Skeleton3D 蒙皮后会恢复原片，不向下一帧写回修正姿态。
class SpringLimits:
	extends SkeletonModifier3D

	var bones := PackedInt32Array()
	var angles := PackedFloat32Array()
	var animated: Array[Quaternion] = []

	func add_joint(index: int, max_angle: float) -> void:
		bones.append(index)
		angles.append(deg_to_rad(max_angle))
		animated.append(Quaternion.IDENTITY)

	func _process_modification() -> void:
		var skeleton := get_skeleton()
		for i in bones.size():
			animated[i] = skeleton.get_bone_pose_rotation(bones[i])

	func limit_swing() -> void:
		var skeleton := get_skeleton()
		for i in bones.size():
			var source := animated[i]
			var result := skeleton.get_bone_pose_rotation(bones[i])
			if not result.is_finite():
				# 模拟输出 NaN：回退到上一帧动画姿态；动画本身也 NaN 时回单位四元数，绝不写回 NaN。
				skeleton.set_bone_pose_rotation(bones[i], source if source.is_finite() else Quaternion.IDENTITY)
				continue
			if not source.is_finite():
				# 动画快照被污染而模拟结果有效：保留有效结果，不做 slerp 以免 NaN 扩散。
				continue
			var angle := source.angle_to(result)
			var blend := minf(0.45, angles[i] / maxf(angle, 0.0001))
			skeleton.set_bone_pose_rotation(bones[i], source.slerp(result, blend).normalized())


# 在动画后处理阶段把受击脉冲叠加到胸椎与头部。脉冲由 rig 每帧指数衰减，归零后零开销。
class HitImpulseModifier:
	extends SkeletonModifier3D

	var rig: FighterSkeletonRig = null
	var chest := -1
	var head := -1

	func _process_modification() -> void:
		var sk := get_skeleton()
		if sk == null or rig == null:
			return
		var pitch: float = rig.hit_pitch
		var roll: float = rig.hit_roll
		var yaw: float = rig.hit_yaw
		if is_zero_approx(pitch) and is_zero_approx(roll) and is_zero_approx(yaw):
			return
		if chest >= 0 and chest < sk.get_bone_count():
			sk.set_bone_pose_rotation(chest, _twist(sk.get_bone_pose_rotation(chest), pitch, roll, yaw))
		if head >= 0 and head < sk.get_bone_count() and head != chest:
			# 头在已偏转的胸椎上再补一记甩头，读感更脆。
			sk.set_bone_pose_rotation(head, _twist(sk.get_bone_pose_rotation(head), pitch * 0.5, roll, yaw * 0.6))

	func _twist(base: Quaternion, p: float, r: float, y: float) -> Quaternion:
		var impulse := Quaternion.from_euler(Vector3(p, y, r))
		return (base * impulse).normalized()


func _spring_kind(bone_name: String) -> String:
	var key := bone_name.to_snake_case().replace(".", "_").replace("-", "_").replace(" ", "_")
	if key == "end" or key.ends_with("_end") or key.ends_with("_tip") or key.ends_with("先端"):
		return "end"
	if "skirt" in key or "スカート" in key or "裙" in key:
		return "skirt"
	if ("hair" in key or "braid" in key or "ponytail" in key or "pony_tail" in key
			or "髪" in key or "辫" in key or "三つ編み" in key or "ポニーテール" in key):
		return "hair"
	if "ribbon" in key or "cape" in key or "リボン" in key or "マント" in key or "飘带" in key:
		return "cloth"
	if key.begins_with("wing") or "_wing" in key or "翼" in key or "羽根" in key:
		return "wing"
	if key.begins_with("tail") or "_tail" in key or "尻尾" in key or "しっぽ" in key or "尾巴" in key:
		return "tail"
	return ""


func _build_springs() -> void:
	var kinds := PackedStringArray()
	for i in _skeleton.get_bone_count():
		kinds.append(_spring_kind(_skeleton.get_bone_name(i)))
	for root in kinds.size():
		var kind := kinds[root]
		if kind.is_empty() or kind == "end":
			continue
		var parent := _skeleton.get_bone_parent(root)
		if parent >= 0 and kinds[parent] == kind and _skeleton.get_bone_children(parent).size() == 1:
			continue
		# 沿真实父子关系延伸。分叉点只作上一段末端，各分支从自己的根开始。
		var tip := root
		var children := _skeleton.get_bone_children(tip)
		while children.size() == 1:
			var child := children[0]
			if kinds[child] != kind and kinds[child] != "end":
				break
			if _skeleton.get_bone_rest(child).origin.length_squared() < 0.000001:
				break
			tip = child
			children = _skeleton.get_bone_children(tip)
			if kinds[tip] == "end":
				break
		var extend_tip := children.is_empty() and kinds[tip] != "end"
		# 仅为已知可沿本地 +Y 延伸的独立裙骨开单关节，跳过孤立装饰骨和分叉根。
		if tip == root and (not extend_tip or kind != "skirt"):
			continue
		_add_chain(root, tip, kind, extend_tip)


func _add_chain(root: int, tip: int, kind: String, extend_tip: bool) -> void:
	if _spring == null:
		_limits = SpringLimits.new()
		_limits.active = false
		_skeleton.add_child(_limits)
		_spring = SpringBoneSimulator3D.new()
		_spring.active = false
		_skeleton.add_child(_spring)
		_spring.modification_processed.connect(_limits.limit_swing)
	var slot := _spring.setting_count
	_spring.setting_count = slot + 1
	# 空的中心路径在 4.4.1 使用父 Skeleton3D 空间，隔离闪避位移、整体转身和根节点缩放。
	_spring.set_center_from(slot, SpringBoneSimulator3D.CENTER_FROM_NODE)
	_spring.set_root_bone(slot, root)
	_spring.set_end_bone(slot, tip)
	if extend_tip:
		_spring.set_extend_end_bone(slot, true)
		if root == tip:
			_spring.set_end_bone_direction(slot, SpringBoneSimulator3D.BONE_DIRECTION_PLUS_Y)
			_spring.set_end_bone_length(slot, 0.22)
			_spring.set_rotation_axis(slot, SpringBoneSimulator3D.ROTATION_AXIS_X)
		else:
			_spring.set_end_bone_direction(slot, SpringBoneSimulator3D.BONE_DIRECTION_FROM_PARENT)
			_spring.set_end_bone_length(slot, clampf(_skeleton.get_bone_rest(tip).origin.length(), 0.04, 0.24))
	var stiff := kind in ["skirt", "wing"]
	_spring.set_stiffness(slot, 3.6 if stiff else (2.2 if kind == "tail" else 1.65))
	_spring.set_drag(slot, 0.68 if stiff else 0.55)
	_spring.set_gravity(slot, 0.05 if stiff else 0.10)
	var max_angle := 8.0 if stiff else (15.0 if kind == "tail" else 12.0)
	for j in range(_spring.get_joint_count(slot) - (0 if extend_tip else 1)):
		_limits.add_joint(_spring.get_joint_bone(slot, j), max_angle)


func reset_for_round() -> void:
	_running = false
	_aim = Vector3.ZERO
	_set_weight(0.0)
	hit_pitch = 0.0
	hit_roll = 0.0
	hit_yaw = 0.0
	_hit_kind = ""
	_hit_dir_local = Vector3.ZERO
	_hit_decay_until = 0.0
	if is_instance_valid(_limits):
		_limits.active = false
	if is_instance_valid(_spring):
		_spring.active = false
		if _spring.is_inside_tree():
			_spring.reset()


func dispose() -> void:
	for node in [_head, _chest, _limits, _spring, _hit_mod, _target, _screen]:
		if is_instance_valid(node) and not node.is_queued_for_deletion():
			node.queue_free()
	_head = null
	_chest = null
	_limits = null
	_spring = null
	_hit_mod = null
	_target = null
	_screen = null
	_skeleton = null
	_head_index = -1
	_chest_index = -1
	_built = false
	_running = false
	_weight = 0.0
	hit_pitch = 0.0
	hit_roll = 0.0
	hit_yaw = 0.0
	_hit_kind = ""
	_hit_dir_local = Vector3.ZERO
	_hit_decay_until = 0.0
