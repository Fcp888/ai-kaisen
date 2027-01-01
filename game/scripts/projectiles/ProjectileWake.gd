extends RefCounted
## 弹体飞行动态视觉：速度流线、地面投影环、MultiMesh 尾迹与逐帧姿态动画。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Visuals = preload("res://scripts/projectiles/ProjectileVisuals.gd")
const RING_SHADER: Shader = preload("res://shaders/projectile_ground_ring.gdshader")


static func clear_shader_cache() -> void:
	pass


static func _char_mode(visual_id: String) -> int:
	match visual_id:
		CombatIds.CHAR_CLAUDE:
			return 1
		CombatIds.CHAR_CHATGPT:
			return 2
		CombatIds.CHAR_GEMINI:
			return 3
		_:
			return 0


static func build_speed_streaks(p: Projectile) -> void:
	# 弹体局部 +Z 指向后方，独立于 visual_root 的自旋；按角色分化流线排列。
	var flank: float = 3.7 if p.proj_type == "fengjin" else (2.95 if p.proj_type == "giant_whale" else 2.25)
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	var mode: int = _char_mode(p._visual_id)
	var streak_count: int = 3 if mode == 0 else 4
	for i in streak_count:
		var side: float = -1.0 if i % 2 == 0 else 1.0
		var head: Vector3
		var tail_len: float = flank * 2.1 - float(i) * 0.45
		if mode == 1:
			head = Vector3(side * flank * (0.95 if i < 2 else 0.72), 0.46 if i < 2 else -0.46, -0.35)
		elif mode == 2:
			var spread_x: float = flank * (0.85 if i < 2 else 1.25)
			head = Vector3(side * spread_x, 0.24 if i < 2 else -0.20, -0.55 + float(i / 2) * 0.45)
		elif mode == 3:
			head = Vector3(side * flank * (0.88 + float(i / 2) * 0.28), side * (0.38 if i < 2 else -0.32), -0.4 + float(i) * 0.28)
		else:
			head = Vector3(side * flank, 0.32 if i == 0 else -0.18, -0.45)
			if i == 2:
				head += Vector3(0.24, 0.54, 0.85)
		var half_width := Vector3(0.045 * side, 0.055, 0.0)
		var shoulder: Vector3 = head + Vector3.BACK * 0.65
		var tail: Vector3 = head + Vector3.BACK * tail_len
		for point: Vector3 in [head, shoulder - half_width, shoulder + half_width, tail, shoulder + half_width, shoulder - half_width]:
			mesh.surface_set_color(Color(1, 1, 1, 0.0 if point == tail or point == head else 1.0))
			mesh.surface_add_vertex(point)
	mesh.surface_end()
	var tint: Color = p._primary.lerp(p._accent, 0.62).clamp(Color.BLACK, Color(0.92, 0.92, 0.92))
	var streaks := Visuals.piece(p, mesh, Color(tint, 0.32))
	streaks.name = "SpeedStreaks"
	var mat := streaks.material_override as StandardMaterial3D
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED


static func build_ground_ring(p: Projectile) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = RING_SHADER
	mat.set_shader_parameter("base_color", p._primary)
	mat.set_shader_parameter("rim_color", p._primary if p.proj_type == "gemini_super_star" else p._accent)
	mat.set_shader_parameter("u_mode", _char_mode(p._visual_id))
	var plane := PlaneMesh.new()
	# Align the center of the stroke with the hit radius.
	plane.size = Vector2.ONE * (2.0 * p.radius / 0.92)
	p._ground_ring = MeshInstance3D.new()
	p._ground_ring.name = "GroundRing"
	p._ground_ring.top_level = true
	p._ground_ring.mesh = plane
	p._ground_ring.material_override = mat
	p._ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.add_child(p._ground_ring)
	sync_ground_ring(p)


static func sync_ground_ring(p: Projectile) -> void:
	if p._node_available(p._ground_ring):
		var pos: Vector3 = p.global_position
		pos.y = 0.06
		if p._ground_ring.global_position != pos:
			p._ground_ring.global_position = pos


# 单次绘制的微网格池。飞行尾迹保留世界坐标，漩涡水滴跟随中心。
static func build_wake(p: Projectile) -> void:
	if not p._low_perf and p._ripples.is_empty() and p._visual_id in CombatIds.ALL_CHARS:
		# 这层跟随局部飞行轴。后面的 MultiMesh 仍在世界坐标中保留追踪弹的弯曲航迹。
		p._trail_mark = VfxLib.attach_motif(p, p._visual_id, Color(p._primary, 0.62), Color(p._accent, 0.72))
		if p._trail_mark != null:
			p._trail_mark.position.z = p.radius * 1.2
			p._trail_mark.scale = Vector3.ONE * maxf(p.radius, 0.1)
			p._trail_mat = p._trail_mark.material_override as StandardMaterial3D
	var batch := MultiMeshInstance3D.new()
	batch.top_level = p._ripples.is_empty()
	p.add_child(batch)
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.95, 0.95, 0.95)
	batch.material_override = mat
	p._wake = MultiMesh.new()
	p._wake.transform_format = MultiMesh.TRANSFORM_3D
	p._wake.use_colors = true
	var large: bool = p.proj_type in Projectile.HEAVY_IMPACT_TYPES or not p._ripples.is_empty()
	p._wake.instance_count = (18 if p._low_perf else 36) if large else (8 if p._low_perf else 16)
	# XY 为局部扩散方向，ZW 为粒径和散布系数。弯曲尾迹仅需保留上一帧的世界位置。
	p._wake_origins.resize(p._wake.instance_count)
	for i in p._wake.instance_count:
		var angle: float = i * 2.4
		p._wake_seeds.append(Vector4(cos(angle), sin(angle), 0.125 + 0.055 * sin(i * 4.1), 0.72 + 0.28 * cos(i * 1.7)))
	if p.proj_type.begins_with("gemini_") or p._visual_id == CombatIds.CHAR_GEMINI:
		var star := SurfaceTool.new()
		star.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(8):
			star.add_vertex(Vector3.ZERO)
			for j: int in [i, i + 1]:
				star.add_vertex(Vector3.RIGHT.rotated(Vector3.BACK, j * PI / 4.0) * (1.0 if j % 2 == 0 else 0.24))
		p._wake.mesh = star.commit()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	elif p._visual_id == CombatIds.CHAR_CLAUDE:
		var slip := BoxMesh.new()
		slip.size = Vector3(0.84, 1.9, 0.06)
		p._wake.mesh = slip
	elif p._visual_id == CombatIds.CHAR_CHATGPT:
		var halo := TorusMesh.new()
		halo.rings = 14
		halo.ring_segments = 4
		halo.inner_radius = 0.78
		halo.outer_radius = 1.0
		p._wake.mesh = halo
	elif p._visual_id == CombatIds.CHAR_WHALE and p._ripples.is_empty():
		var water_ring := TorusMesh.new()
		water_ring.rings = 12
		water_ring.ring_segments = 4
		water_ring.inner_radius = 0.62
		water_ring.outer_radius = 1.0
		p._wake.mesh = water_ring
	else:
		var drop := SphereMesh.new()
		drop.radial_segments = 6
		drop.rings = 3
		p._wake.mesh = drop
	batch.multimesh = p._wake
	p._wake.visible_instance_count = 0


static func update_wake(p: Projectile, delta: float) -> void:
	# 只限装饰采样。用两次采样间的实际时长补齐位移，追踪、碰撞和地环仍逐帧更新。
	if p._low_perf:
		if p._previous_count > 0 and floori(p.age * 30.0) == floori(p._last_wake_age * 30.0):
			return
		delta = p.age - p._last_wake_age
		p._last_wake_age = p.age
	if p._node_available(p._trail_mark):
		var phase: float = fposmod(p.age * 3.8, 1.0)
		var extent: float = maxf(p.radius, 0.1)
		match p._visual_id:
			CombatIds.CHAR_WHALE:
				p._trail_mark.rotation.z = -p.age * 9.0
				extent *= 1.08 + 0.18 * sin(p.age * 14.0)
			CombatIds.CHAR_CLAUDE:
				p._trail_mark.rotation.z = 0.16 * sin(p.age * 12.0)
				extent *= 1.16
			CombatIds.CHAR_CHATGPT:
				p._trail_mark.position.z = extent * (0.55 + phase * 2.8)
				extent *= 0.62 + phase * 0.85
				if p._trail_mat != null:
					p._trail_mat.albedo_color.a = sin(phase * PI)
			CombatIds.CHAR_GEMINI:
				p._trail_mark.rotation.z = -p.age * 6.0
				extent *= 0.94 + 0.14 * sin(p.age * 19.0)
		p._trail_mark.scale = Vector3.ONE * extent
	var count: int = p._wake.instance_count
	var duration: float = 0.46 if count > 16 else 0.32
	var cycle: float = p.age / duration
	var vortex: bool = not p._ripples.is_empty()
	for i in range(p._ripples.size()):
		if p._node_available(p._ripples[i]):
			p._ripples[i].rotation.y = p.age * (2.4 + i) * (1.0 if i % 2 == 0 else -1.0)
	if p._node_available(p._seal):
		p._seal.rotation.z = 0.17 * sin(p.age * 3.2)
	if p._node_available(p._orbit):
		p._orbit.rotation.z = -p.age * 12.0
	var visible_count: int = count if vortex else mini(count, 1 + int(cycle * count))
	if visible_count != p._previous_count:
		p._wake.visible_instance_count = visible_count
	var source: Transform3D = p.global_transform
	var whale: bool = p._visual_id == CombatIds.CHAR_WHALE
	var giant_whale: bool = p.proj_type == "giant_whale"
	var page: bool = p._visual_id == CombatIds.CHAR_CLAUDE
	var dragon: bool = p._visual_id == CombatIds.CHAR_CHATGPT
	var star: bool = p.proj_type.begins_with("gemini_") or p._visual_id == CombatIds.CHAR_GEMINI
	var spread: float = p.radius * 0.42
	var tail: float = p.radius * 0.68
	var ring_basis: Basis = Basis.IDENTITY
	if giant_whale:
		spread = 1.24
		tail = 2.3
	elif whale:
		spread = p.radius * 0.56
	elif page:
		spread = 1.95 if p.proj_type == "fengjin" else p.radius * 0.64
	elif dragon:
		spread = 0.06
		ring_basis = source.basis * Basis(Vector3.RIGHT, PI * 0.5)
	elif star:
		spread = p.radius * 0.58
	for i in range(visible_count):
		var t: float = fposmod(cycle - float(i) / count, 1.0)
		var angle: float = i * 2.4
		var particle: Vector4 = p._wake_seeds[i]
		var size: float = particle.z * (1.0 - t * 0.68)
		var col: Color = p._primary.lerp(p._accent, t)
		var origin: Vector3
		var axes: Basis = Basis(Vector3.BACK, angle + t * 4.0)
		if vortex:
			var radial: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, angle + t * 5.6)
			origin = radial * p.radius * (1.0 - t) + Vector3.UP * (0.32 - t * 0.42)
		else:
			var drift_vec := Vector3(particle.x, particle.y, 0.0)
			if whale:
				var ripple_wave: float = 0.5 + 0.5 * sin(p.age * 16.0 + float(i) * 1.3)
				col = Color(0.06, 0.52, 0.94).lerp(p._accent, ripple_wave * 0.72)
				size *= (1.65 if giant_whale else 1.25) * (0.72 + t * 0.95)
				axes = source.basis * Basis(Vector3.BACK, angle + t * 6.5) * Basis(Vector3.RIGHT, 0.9 + t * 2.2)
			elif page:
				col = Color(0.98, 0.78, 0.34) if i % 3 == 0 else p._primary
				drift_vec = Vector3(signf(particle.x) * (0.65 + 0.35 * absf(particle.y)), particle.y * 0.45, 0.0)
				axes = Basis(Vector3.UP, angle + t * 9.5) * Basis(Vector3.RIGHT, t * 7.2)
			elif dragon:
				var outer_ring: bool = i % 2 == 0
				col = Color(0.98, 0.98, 1.0) if outer_ring else Color(1.0, 0.84, 0.36)
				size *= (1.45 if outer_ring else 0.92) * (0.95 + t * 1.95)
				axes = ring_basis
			elif star:
				var pink := Color(0.95, 0.26, 0.72)
				var cyan := Color(0.26, 0.94, 1.0)
				col = cyan.lerp(pink, t * 2.0) if t < 0.5 else pink.lerp(p._accent, t * 2.0 - 1.0)
				var hop: float = sin(p.age * 24.0 + float(i) * 1.9) * 0.38
				drift_vec = Vector3(particle.x + (0.45 if i % 2 == 0 else -0.45), particle.y + hop, 0.0)
				size *= 0.74 + 0.38 * sin(p.age * 27.0 + i)
			var drift: Vector3 = source.basis * drift_vec * spread
			if t * duration <= delta or i >= p._previous_count:
				origin = source.origin - p.direction * (tail + p.speed * t * duration) + drift * particle.w
			else:
				origin = p._wake_origins[i]
			var lift: float = 0.65 if page else (0.12 if dragon else 0.42)
			origin += (drift * (2.2 if page else 1.7) + Vector3.UP * lift) * delta
			p._wake_origins[i] = origin
		p._wake.set_instance_transform(i, Transform3D(axes.scaled(Vector3.ONE * size), origin))
		p._wake.set_instance_color(i, Color(col, (1.0 - t) * 0.82))
	p._previous_count = visible_count


static func update_flight_pose(p: Projectile, delta: float) -> void:
	# 炫酷飞行姿态（大招专属 + 四角色轻/中弹差异化自旋与律动）
	if p.proj_type == "gemini_star" or p.proj_type == "gemini_super_star":
		p.visual_root.rotation.z += delta * 16.0
		if p.star_flare_mat:
			p.star_flare_mat.set_shader_parameter("u_time", p.age)
	elif p.proj_type == "fengjin":
		var cam: Camera3D = p.get_viewport().get_camera_3d()
		if p._node_available(cam):
			var cp: Vector3 = cam.global_position
			var root_pos: Vector3 = p.visual_root.global_position
			cp.y = root_pos.y
			if cp.distance_squared_to(root_pos) > 0.2:
				p.visual_root.look_at(cp, Vector3.UP)
				p.visual_root.rotate_y(PI)
		p.visual_root.scale = Vector3.ONE * (1.0 + sin(p.age * 16.0) * 0.035)
		if p._node_available(p.fengjin_arc_root):
			p.fengjin_arc_root.rotation.z += delta * 4.2
			var flick: float = 0.7 + 0.3 * sin(p.age * 22.0) * sin(p.age * 7.3)
			p.fengjin_arc_root.scale = Vector3.ONE * (1.0 + 0.06 * sin(p.age * 12.0))
			for arc: MeshInstance3D in p._fengjin_arcs:
				if p._node_available(arc):
					var lit: bool = flick > 0.45 or int(p.age * 20.0 + arc.rotation.z) % 3 != 0
					if arc.visible != lit:
						arc.visible = lit
	elif p.proj_type == "giant_whale":
		p.visual_root.position.y = sin(p.age * 6.5) * 0.24
		if p.bow_shield_mat:
			p.bow_shield_mat.set_shader_parameter("u_time", p.age)
		for i in range(p.whale_rings.size()):
			if not p._node_available(p.whale_rings[i]):
				continue
			var phase: float = fposmod(p.age * 1.65 + i * 0.5, 1.0)
			p.whale_rings[i].position.z = 1.1 + phase * 3.7
			p.whale_rings[i].scale = Vector3.ONE * (0.55 + phase * 0.66)
			p.whale_ring_mats[i].albedo_color.a = 0.44 * sin(phase * PI)
		p.visual_root.rotation.y = sin(p.age * 8.0) * 0.09
		p.visual_root.rotation.x = cos(p.age * 8.0) * 0.055
	elif p.proj_type in ["blade", "page", CombatIds.CHAR_CLAUDE] or p._visual_id == CombatIds.CHAR_CLAUDE:
		p.visual_root.rotation.z += delta * 11.0
	elif p._visual_id == CombatIds.CHAR_CHATGPT:
		p.visual_root.rotation.z = sin(p.age * 9.0) * 0.14
	elif p._visual_id == CombatIds.CHAR_WHALE and p._ripples.is_empty():
		p.visual_root.rotation.z -= delta * 7.5
		var pulse: float = 1.0 + 0.06 * sin(p.age * 14.0)
		p.visual_root.scale = Vector3(pulse, pulse, 1.0 / pulse)
	elif p._visual_id == CombatIds.CHAR_GEMINI:
		p.visual_root.rotation.z += delta * 14.0
		if p.star_flare_mat:
			p.star_flare_mat.set_shader_parameter("u_time", p.age)
