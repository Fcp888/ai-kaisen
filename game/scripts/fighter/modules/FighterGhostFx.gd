extends RefCounted
## 角色闪避残影池、完美闪避波纹与骨骼快照剪影。

const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

const GHOST_LIFE: float = 0.24
const GHOST_LIMIT: int = 3
const SKIP_BONE_KEYS: Dictionary = {"pelvis": true, "skirt": true, "tail": true, "clavicle": true}


class DodgeEcho extends MeshInstance3D:
	var capsule: CapsuleMesh
	var silhouette: MultiMeshInstance3D
	var edge: MeshInstance3D
	var age: float = 0.0
	var perfect: bool = false


static func _low_perf(fighter: FighterController) -> bool:
	return fighter.arena_ref is ArenaMain and (fighter.arena_ref as ArenaMain)._is_low_perf()


static func _perfect_wave(fighter: FighterController, ring: Variant) -> void:
	ring.perfect = true
	var low: bool = _low_perf(fighter)
	var axis: Vector3 = fighter.dodge_dir if not fighter.dodge_dir.is_zero_approx() else -fighter.global_basis.z
	var cyan: Color = Color("#32ebff")
	var gold: Color = Color("#ffdb70")
	var center: Vector3 = fighter.global_position + Vector3.UP * 0.92
	# Vitals 已有一层贴地环。这里的逆向撕裂环和升起的金边都归角色所有。
	ring.dodge_wave = VfxLib.spawn_pulse(ring as Node3D, "dodge", center, -axis, cyan, gold, 1.9, 0.28, 2.2, 0.8, low)
	if not low and is_instance_valid(ring.dodge_wave):
		VfxLib.spawn_pulse(ring.dodge_wave, "dodge", fighter.global_position + Vector3.UP * 0.18,
				Vector3.UP, gold, cyan, 2.1, 0.26, -2.5, 1.45)


# 快照只读骨骼局部姿态，一张 MultiMesh 画躯干和肢段，不复制 GLB、动画播放器或皮肤材质。
static func _freeze_pose(ghost: DodgeEcho, skeleton: Skeleton3D) -> void:
	var bones: int = skeleton.get_bone_count()
	if bones == 0:
		return
	if not is_instance_valid(ghost.silhouette):
		ghost.silhouette = MultiMeshInstance3D.new()
		ghost.silhouette.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ghost.silhouette.material_override = ghost.material_override
		var body: SphereMesh = SphereMesh.new()
		body.radial_segments = 8
		body.rings = 4
		var batch: MultiMesh = MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = body
		batch.instance_count = bones
		ghost.silhouette.multimesh = batch
		ghost.add_child(ghost.silhouette)
	var parts: MultiMesh = ghost.silhouette.multimesh
	if parts.instance_count != bones:
		parts.instance_count = bones
	var count: int = 0
	for i: int in bones:
		var parent_index: int = skeleton.get_bone_parent(i)
		if parent_index < 0:
			continue
		var key: String = String(skeleton.get_bone_name(i)).to_lower().get_slice(".", 0)
		if SKIP_BONE_KEYS.has(key):
			continue
		var start: Vector3 = skeleton.get_bone_global_pose(parent_index).origin
		var end: Vector3 = skeleton.get_bone_global_pose(i).origin
		var length_vec: Vector3 = end - start
		if not length_vec.is_finite() or length_vec.length_squared() < 0.00001:
			continue
		var size: float = 0.12
		match key:
			"head":
				size = 0.31
				start = end
				end += Vector3.UP * 0.16
				length_vec = end - start
			"spine", "chest", "neck":
				size = 0.34
			"shin", "foot", "thigh":
				size = 0.17
		var basis: Basis = Basis(Quaternion(Vector3.UP, length_vec.normalized()))
		basis *= Basis.from_scale(Vector3(size, length_vec.length() + size * 0.68, size))
		parts.set_instance_transform(count, Transform3D(basis, start.lerp(end, 0.5)))
		count += 1
	parts.visible_instance_count = count
	if count > 0:
		ghost.mesh = null
		ghost.silhouette.global_transform = skeleton.global_transform
		ghost.silhouette.show()


static func spawn_dodge_ghost(fighter: FighterController) -> void:
	if not fighter.is_inside_tree() or fighter.is_dead or fighter.is_queued_for_deletion():
		return
	if fighter._ghosts.is_empty():
		var cap: CapsuleMesh = CapsuleMesh.new()
		cap.radius = 0.42
		cap.height = 1.68
		cap.radial_segments = 12
		cap.rings = 4
		for i: int in GHOST_LIMIT:
			var ghost: DodgeEcho = DodgeEcho.new()
			ghost.capsule = cap
			ghost.top_level = true
			ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ghost.material_override = mat
			ghost.hide()
			fighter.add_child(ghost)
			fighter._ghosts.append(ghost)
	var echo: DodgeEcho = fighter._ghosts[fighter._ghost_next] as DodgeEcho
	fighter._ghost_next = (fighter._ghost_next + 1) % GHOST_LIMIT
	var tint: Color = fighter._character_color()
	echo.perfect = fighter._perfect_trail > 0.0
	echo.age = 0.0
	echo.mesh = echo.capsule
	if is_instance_valid(echo.silhouette):
		echo.silhouette.hide()
	if is_instance_valid(echo.edge):
		echo.edge.hide()
	var pose: Transform3D = (fighter.model_root.global_transform
			if is_instance_valid(fighter.model_root) else fighter.global_transform)
	echo.global_transform = pose.translated_local(Vector3.UP * 0.86)
	if echo.perfect:
		var ring: Variant = fighter._fighter_ring
		if is_instance_valid(ring) and not ring.perfect:
			_perfect_wave(fighter, ring)
		tint = Color("#30efff") if fighter.ghost_count % 2 == 0 else Color("#ffda65")
		var skeleton: Skeleton3D = fighter._skeleton_rig._skeleton
		if not _low_perf(fighter) and is_instance_valid(skeleton):
			_freeze_pose(echo, skeleton)
		if not is_instance_valid(echo.edge):
			echo.edge = VfxLib.attach_motif(echo, "dodge", Color("#78ffff"), Color("#ffdb70"), true)
		if is_instance_valid(echo.edge):
			echo.edge.scale = Vector3(0.57, 0.91, 0.6)
			echo.edge.rotation.z = float(fighter.ghost_count) * 0.47
			(echo.edge.material_override as StandardMaterial3D).albedo_color.a = 0.48
			echo.edge.show()
	(echo.material_override as StandardMaterial3D).albedo_color = Color(tint, 0.44 if echo.perfect else 0.32)
	echo.show()
	fighter.ghost_count += 1
	fighter.ghost_timer = GHOST_LIFE / GHOST_LIMIT


static func fade_ghosts(fighter: FighterController, delta: float, clear_status: Callable = Callable()) -> void:
	# 客机 _finish_ko(false) 不发 defeated。胜者也可能暂停物理帧，_process 仍在。
	var ring: Variant = fighter._fighter_ring
	if is_instance_valid(ring):
		var match_ended: bool = false
		if fighter.arena_ref is ArenaMain:
			var st: String = (fighter.arena_ref as ArenaMain).match_state
			match_ended = st == "ko" or st == "over"
		if fighter.is_dead or fighter.state_name == "victory" or match_ended:
			if not ring.closed and clear_status.is_valid():
				clear_status.call(fighter, true)
			return
		if fighter._perfect_trail <= 0.0:
			ring.perfect = false
	for node: MeshInstance3D in fighter._ghosts:
		var ghost: DodgeEcho = node as DodgeEcho
		if not is_instance_valid(ghost) or not ghost.visible:
			continue
		ghost.age += delta
		var left: float = clampf(1.0 - ghost.age / GHOST_LIFE, 0.0, 1.0)
		(ghost.material_override as StandardMaterial3D).albedo_color.a = left * (0.44 if ghost.perfect else 0.32)
		if ghost.perfect and is_instance_valid(ghost.edge):
			(ghost.edge.material_override as StandardMaterial3D).albedo_color.a = left * left * 0.48
			ghost.edge.rotation.z += delta * 3.5
		if left <= 0.0:
			ghost.hide()
