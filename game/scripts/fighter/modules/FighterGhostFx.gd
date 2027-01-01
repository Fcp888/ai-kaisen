extends RefCounted
## 角色闪避残影池、完美闪避波纹与四角色差异化骨骼快照剪影。

const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

const GHOST_LIFE: float = 0.24
const GHOST_LIMIT: int = 3
const SKIP_BONE_KEYS: Dictionary = {"pelvis": true, "skirt": true, "tail": true, "clavicle": true}


class DodgeEcho extends MeshInstance3D:
	var capsule: CapsuleMesh
	var silhouette: MultiMeshInstance3D
	var edge: MeshInstance3D
	var twin: MeshInstance3D
	var age: float = 0.0
	var perfect: bool = false
	var life: float = GHOST_LIFE
	var base_alpha: float = 0.32
	var edge_alpha: float = 0.48
	var edge_spin: float = 3.5
	var fade_exp: float = 1.0
	var drift_vel: Vector3 = Vector3.ZERO
	var scale_rate: Vector3 = Vector3.ZERO
	var twin_base_alpha: float = 0.0
	var twin_drift_x: float = 0.0
	var char_id: String = ""


static func _low_perf(fighter: FighterController) -> bool:
	return fighter.arena_ref is ArenaMain and (fighter.arena_ref as ArenaMain)._is_low_perf()


static func _ghost_profile(fighter: FighterController) -> Dictionary:
	var cid: String = fighter.char_id.strip_edges().to_lower()
	match cid:
		"whale":
			return {
				"id": "whale",
				"motif": "whale",
				"normal_col": Color("#0e6eff"),
				"perf_a": Color("#0c78ff"),
				"perf_b": Color("#4ef2ff"),
				"edge_a": Color("#38c6ff"),
				"edge_b": Color("#9cfaff"),
				"life": 0.28,
				"normal_alpha": 0.33,
				"perfect_alpha": 0.46,
				"edge_alpha": 0.50,
				"edge_spin": 2.4,
				"fade_exp": 1.15,
				"normal_scale": Vector3(0.92, 1.06, 1.24),
				"scale_rate": Vector3(-0.18, 0.22, 0.55),
				"up_drift": 0.20,
				"back_drift": 0.85,
				"edge_scale": Vector3(0.64, 0.96, 0.64),
				"twin": false,
			}
		"claude":
			return {
				"id": "claude",
				"motif": "claude",
				"normal_col": Color("#e8382c"),
				"perf_a": Color("#ff3e2e"),
				"perf_b": Color("#ffd362"),
				"edge_a": Color("#ff5038"),
				"edge_b": Color("#ffe07d"),
				"life": 0.21,
				"normal_alpha": 0.34,
				"perfect_alpha": 0.48,
				"edge_alpha": 0.54,
				"edge_spin": 4.4,
				"fade_exp": 1.45,
				"normal_scale": Vector3(0.84, 1.02, 0.72),
				"scale_rate": Vector3(-0.28, 0.38, -0.22),
				"up_drift": 0.62,
				"back_drift": 0.25,
				"edge_scale": Vector3(0.60, 0.92, 0.60),
				"twin": false,
			}
		"chatgpt":
			return {
				"id": "chatgpt",
				"motif": "chatgpt",
				"normal_col": Color("#e6f2ff"),
				"perf_a": Color("#f5faff"),
				"perf_b": Color("#ffde73"),
				"edge_a": Color("#ffffff"),
				"edge_b": Color("#ffd866"),
				"life": 0.26,
				"normal_alpha": 0.35,
				"perfect_alpha": 0.47,
				"edge_alpha": 0.52,
				"edge_spin": 2.9,
				"fade_exp": 0.85,
				"normal_scale": Vector3(1.06, 1.04, 0.92),
				"scale_rate": Vector3(0.32, 0.16, 0.12),
				"up_drift": 0.72,
				"back_drift": 0.20,
				"edge_scale": Vector3(0.66, 0.95, 0.66),
				"twin": false,
			}
		"gemini":
			return {
				"id": "gemini",
				"motif": "gemini",
				"normal_col": Color("#7a4bff"),
				"perf_a": Color("#7848ff"),
				"perf_b": Color("#30f0ff"),
				"edge_a": Color("#8b5cff"),
				"edge_b": Color("#ff8ae2"),
				"life": 0.22,
				"normal_alpha": 0.32,
				"perfect_alpha": 0.46,
				"edge_alpha": 0.54,
				"edge_spin": 5.2,
				"fade_exp": 1.35,
				"normal_scale": Vector3(0.94, 1.02, 0.94),
				"scale_rate": Vector3(0.24, -0.10, 0.24),
				"up_drift": 0.30,
				"back_drift": 0.35,
				"edge_scale": Vector3(0.62, 0.94, 0.62),
				"twin": true,
				"twin_col_a": Color("#34f2ff"),
				"twin_col_b": Color("#ff7ce0"),
			}
	var fallback: Color = fighter._character_color()
	return {
		"id": cid,
		"motif": "dodge",
		"normal_col": fallback,
		"perf_a": fallback,
		"perf_b": fallback.lightened(0.45),
		"edge_a": fallback.lightened(0.25),
		"edge_b": fallback.lightened(0.55),
		"life": GHOST_LIFE,
		"normal_alpha": 0.32,
		"perfect_alpha": 0.44,
		"edge_alpha": 0.48,
		"edge_spin": 3.5,
		"fade_exp": 1.0,
		"normal_scale": Vector3.ONE,
		"scale_rate": Vector3.ZERO,
		"up_drift": 0.0,
		"back_drift": 0.0,
		"edge_scale": Vector3(0.57, 0.91, 0.6),
		"twin": false,
	}


static func _build_pose_mesh(char_id: String) -> PrimitiveMesh:
	match char_id:
		"whale":
			var drop: CapsuleMesh = CapsuleMesh.new()
			drop.radius = 0.46
			drop.height = 1.45
			drop.radial_segments = 8
			drop.rings = 3
			return drop
		"claude":
			var page: BoxMesh = BoxMesh.new()
			page.size = Vector3(1.18, 1.02, 0.30)
			return page
		"chatgpt":
			var feather: CylinderMesh = CylinderMesh.new()
			feather.top_radius = 0.14
			feather.bottom_radius = 0.56
			feather.height = 1.15
			feather.radial_segments = 4
			feather.rings = 1
			return feather
		"gemini":
			var crystal: SphereMesh = SphereMesh.new()
			crystal.radius = 0.54
			crystal.height = 1.16
			crystal.radial_segments = 4
			crystal.rings = 2
			return crystal
	var body: SphereMesh = SphereMesh.new()
	body.radial_segments = 8
	body.rings = 4
	return body


static func _perfect_wave(fighter: FighterController, ring: Variant) -> void:
	ring.perfect = true
	var low: bool = _low_perf(fighter)
	var prof: Dictionary = _ghost_profile(fighter)
	var axis: Vector3 = fighter.dodge_dir if not fighter.dodge_dir.is_zero_approx() else -fighter.global_basis.z
	var col_a: Color = prof["perf_a"] as Color
	var col_b: Color = prof["perf_b"] as Color
	var motif: String = String(prof["motif"])
	var center: Vector3 = fighter.global_position + Vector3.UP * 0.92
	ring.dodge_wave = VfxLib.spawn_pulse(ring as Node3D, motif, center, -axis, col_a, col_b, 1.95, 0.28, 2.3, 0.82, low)
	if not low and is_instance_valid(ring.dodge_wave):
		VfxLib.spawn_pulse(ring.dodge_wave, motif, fighter.global_position + Vector3.UP * 0.18,
				Vector3.UP, col_b, col_a, 2.15, 0.26, -2.6, 1.48)


# 快照只读骨骼局部姿态，一张 MultiMesh 画躯干和肢段，不复制 GLB、动画播放器或皮肤材质。
static func _freeze_pose(ghost: DodgeEcho, skeleton: Skeleton3D, char_id: String) -> void:
	var bones: int = skeleton.get_bone_count()
	if bones == 0:
		return
	if not is_instance_valid(ghost.silhouette) or ghost.char_id != char_id:
		if is_instance_valid(ghost.silhouette):
			ghost.silhouette.queue_free()
		ghost.silhouette = MultiMeshInstance3D.new()
		ghost.silhouette.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ghost.silhouette.material_override = ghost.material_override
		var batch: MultiMesh = MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = _build_pose_mesh(char_id)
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
		var limb_scale: Vector3 = Vector3(size, length_vec.length() + size * 0.68, size)
		if char_id == "whale":
			limb_scale = Vector3(size * 0.92, length_vec.length() + size * 0.98, size * 1.18)
		elif char_id == "claude":
			basis *= Basis(Vector3.UP, float(count % 5) * 0.28)
			limb_scale = Vector3(size * 1.15, length_vec.length() + size * 0.62, size * 0.72)
		elif char_id == "chatgpt":
			limb_scale = Vector3(size * 1.10, length_vec.length() + size * 0.85, size * 1.10)
		basis *= Basis.from_scale(limb_scale)
		parts.set_instance_transform(count, Transform3D(basis, start.lerp(end, 0.5)))
		count += 1
	parts.visible_instance_count = count
	if count > 0:
		ghost.mesh = null
		ghost.silhouette.global_transform = skeleton.global_transform
		ghost.silhouette.show()


static func _setup_gemini_twin(echo: DodgeEcho, prof: Dictionary, is_even: bool) -> void:
	if not is_instance_valid(echo.twin):
		echo.twin = MeshInstance3D.new()
		echo.twin.mesh = echo.capsule
		echo.twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tmat: StandardMaterial3D = StandardMaterial3D.new()
		tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		echo.twin.material_override = tmat
		echo.add_child(echo.twin)
	var sign_x: float = 1.0 if is_even else -1.0
	var twin_col: Color = (prof["twin_col_a"] if is_even else prof["twin_col_b"]) as Color
	echo.twin_base_alpha = 0.34 if echo.perfect else 0.24
	echo.twin_drift_x = sign_x * 0.65
	echo.twin.position = Vector3(sign_x * 0.16, 0.02, -0.05)
	echo.twin.scale = Vector3(0.88, 0.96, 0.88)
	(echo.twin.material_override as StandardMaterial3D).albedo_color = Color(twin_col, echo.twin_base_alpha)
	echo.twin.show()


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
	var prof: Dictionary = _ghost_profile(fighter)
	var cid: String = String(prof["id"])
	var is_even: bool = fighter.ghost_count % 2 == 0
	var tint: Color = prof["normal_col"] as Color
	echo.perfect = fighter._perfect_trail > 0.0
	echo.age = 0.0
	echo.life = float(prof["life"])
	echo.fade_exp = float(prof["fade_exp"])
	echo.edge_spin = float(prof["edge_spin"])
	echo.edge_alpha = float(prof["edge_alpha"])
	echo.scale_rate = prof["scale_rate"] as Vector3
	echo.base_alpha = float(prof["perfect_alpha"]) if echo.perfect else float(prof["normal_alpha"])
	echo.mesh = echo.capsule
	var back_dir: Vector3 = -fighter.dodge_dir if not fighter.dodge_dir.is_zero_approx() else fighter.global_basis.z
	echo.drift_vel = Vector3.UP * float(prof["up_drift"]) + back_dir.normalized() * float(prof["back_drift"])
	if is_instance_valid(echo.silhouette):
		echo.silhouette.hide()
	if is_instance_valid(echo.edge):
		echo.edge.hide()
	if is_instance_valid(echo.twin):
		echo.twin.hide()
	var pose: Transform3D = (fighter.model_root.global_transform
			if is_instance_valid(fighter.model_root) else fighter.global_transform)
	echo.global_transform = pose.translated_local(Vector3.UP * 0.86)
	echo.scale = prof["normal_scale"] as Vector3
	if echo.perfect:
		var ring: Variant = fighter._fighter_ring
		if is_instance_valid(ring) and not ring.perfect:
			_perfect_wave(fighter, ring)
		tint = (prof["perf_a"] if is_even else prof["perf_b"]) as Color
		var skeleton: Skeleton3D = fighter._skeleton_rig._skeleton
		if not _low_perf(fighter) and is_instance_valid(skeleton):
			echo.scale = Vector3.ONE
			_freeze_pose(echo, skeleton, cid)
		if not is_instance_valid(echo.edge) or echo.char_id != cid:
			if is_instance_valid(echo.edge):
				echo.edge.queue_free()
			echo.edge = VfxLib.attach_motif(echo, String(prof["motif"]),
					prof["edge_a"] as Color, prof["edge_b"] as Color, true)
		if is_instance_valid(echo.edge):
			echo.edge.scale = prof["edge_scale"] as Vector3
			echo.edge.rotation.z = float(fighter.ghost_count) * 0.47
			(echo.edge.material_override as StandardMaterial3D).albedo_color.a = echo.edge_alpha
			echo.edge.show()
	if bool(prof["twin"]) and not _low_perf(fighter):
		_setup_gemini_twin(echo, prof, is_even)
	echo.char_id = cid
	(echo.material_override as StandardMaterial3D).albedo_color = Color(tint, echo.base_alpha)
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
		var life_dur: float = maxf(ghost.life, 0.05)
		var left: float = clampf(1.0 - ghost.age / life_dur, 0.0, 1.0)
		var fade_curve: float = pow(left, ghost.fade_exp)
		(ghost.material_override as StandardMaterial3D).albedo_color.a = fade_curve * ghost.base_alpha
		if not ghost.drift_vel.is_zero_approx():
			ghost.global_position += ghost.drift_vel * delta
		if not ghost.perfect and not ghost.scale_rate.is_zero_approx():
			ghost.scale = Vector3(
				maxf(ghost.scale.x + ghost.scale_rate.x * delta, 0.25),
				maxf(ghost.scale.y + ghost.scale_rate.y * delta, 0.25),
				maxf(ghost.scale.z + ghost.scale_rate.z * delta, 0.25)
			)
		if is_instance_valid(ghost.twin) and ghost.twin.visible:
			ghost.twin.position.x += ghost.twin_drift_x * delta
			(ghost.twin.material_override as StandardMaterial3D).albedo_color.a = fade_curve * ghost.twin_base_alpha
		if ghost.perfect and is_instance_valid(ghost.edge):
			(ghost.edge.material_override as StandardMaterial3D).albedo_color.a = left * left * ghost.edge_alpha
			ghost.edge.rotation.z += delta * ghost.edge_spin
		if left <= 0.0:
			ghost.hide()
