extends RefCounted
## 弹体飞行动态视觉：速度流线、地面投影环、MultiMesh 尾迹与逐帧姿态动画。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Visuals = preload("res://scripts/projectiles/ProjectileVisuals.gd")

static var _ring_shader: Shader = null


static func clear_shader_cache() -> void:
	_ring_shader = null


static func build_speed_streaks(p: Projectile) -> void:
	# 弹体局部 +Z 指向后方，独立于 visual_root 的自旋。
	var flank: float = 3.7 if p.proj_type == "fengjin" else (2.95 if p.proj_type == "giant_whale" else 2.25)
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var side: float = -1.0 if i == 0 else 1.0
		var head := Vector3(side * flank, 0.32 if i == 0 else -0.18, -0.45)
		if i == 2:
			head += Vector3(0.24, 0.54, 0.85)
		var half_width := Vector3(0.045 * side, 0.055, 0.0)
		var shoulder: Vector3 = head + Vector3.BACK * 0.65
		var tail: Vector3 = head + Vector3.BACK * (flank * 2.1 - i * 0.65)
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
	if _ring_shader == null:
		_ring_shader = Shader.new()
		_ring_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled;
uniform vec4 base_color : source_color;
uniform vec4 rim_color : source_color;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float aa = max(fwidth(r) * 0.5, 0.001);
	float band = 1.0 - smoothstep(0.035 - aa, 0.035 + aa, abs(r - 0.92));
	ALBEDO = min(mix(base_color.rgb, rim_color.rgb, smoothstep(0.92, 0.95, r)), vec3(0.95));
	ALPHA = 0.36 * band * min(1.0, 0.035 / aa);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = _ring_shader
	mat.set_shader_parameter("base_color", p._primary)
	mat.set_shader_parameter("rim_color", p._primary if p.proj_type == "gemini_super_star" else p._accent)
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
	if p.proj_type.begins_with("gemini_"):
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
		slip.size = Vector3(0.64, 1.8, 0.24)
		p._wake.mesh = slip
	elif p._visual_id == CombatIds.CHAR_CHATGPT:
		var halo := TorusMesh.new()
		halo.rings = 12
		halo.ring_segments = 4
		halo.inner_radius = 0.78
		halo.outer_radius = 1.0
		p._wake.mesh = halo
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
	var whale: bool = p.proj_type == "giant_whale"
	var page: bool = p._visual_id == CombatIds.CHAR_CLAUDE
	var dragon: bool = p._visual_id == CombatIds.CHAR_CHATGPT
	var star: bool = p.proj_type.begins_with("gemini_")
	var spread: float = p.radius * 0.42
	var tail: float = p.radius * 0.68
	var ring_basis: Basis = Basis.IDENTITY
	if whale:
		spread = 1.24
		tail = 2.3
	elif page:
		spread = 1.95 if p.proj_type == "fengjin" else p.radius * 0.55
	elif dragon:
		spread = 0.08
		ring_basis = source.basis * Basis(Vector3.RIGHT, PI * 0.5)
	for i in range(visible_count):
		var t: float = fposmod(cycle - float(i) / count, 1.0)
		var angle: float = i * 2.4
		var particle: Vector4 = p._wake_seeds[i]
		var size: float = particle.z * (1.0 - t * 0.68)
		var col: Color = p._primary.lerp(p._accent, t)
		var origin: Vector3
		if vortex:
			var radial: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, angle + t * 5.6)
			origin = radial * p.radius * (1.0 - t) + Vector3.UP * (0.32 - t * 0.42)
		else:
			if whale:
				size *= 1.65
			elif page:
				col = p._primary if i % 3 else p._accent
			elif dragon:
				col = p._primary if i % 2 else p._accent
				size *= 1.1 + t * 1.8
			elif star:
				var pink := Color(0.95, 0.26, 0.7)
				col = p._primary.lerp(pink, t * 2.0) if t < 0.5 else pink.lerp(p._accent, t * 2.0 - 1.0)
				size *= 0.74 + 0.35 * sin(p.age * 27.0 + i)
			var drift: Vector3 = source.basis * Vector3(particle.x, particle.y, 0.0) * spread
			if t * duration <= delta or i >= p._previous_count:
				origin = source.origin - p.direction * (tail + p.speed * t * duration) + drift * particle.w
			else:
				origin = p._wake_origins[i]
			origin += (drift * 1.7 + Vector3.UP * 0.42) * delta
			p._wake_origins[i] = origin
		var axes: Basis = ring_basis if dragon else Basis(Vector3.BACK, angle + t * 4.0)
		p._wake.set_instance_transform(i, Transform3D(axes.scaled(Vector3.ONE * size), origin))
		p._wake.set_instance_color(i, Color(col, (1.0 - t) * 0.82))
	p._previous_count = visible_count


static func update_flight_pose(p: Projectile, delta: float) -> void:
	# 炫酷飞行姿态
	if p.proj_type == "gemini_star" or p.proj_type == "gemini_super_star":
		p.visual_root.rotation.z += delta * 16.0  # 更凌厉的自转
		if p.star_flare_mat:
			p.star_flare_mat.set_shader_parameter("u_time", p.age)
	elif p.proj_type == "fengjin":
		# 始终让「封禁」正面朝向当前相机 -> 发射者/对手/旁观者永远看到端正清晰的「封禁」二字！
		var cam: Camera3D = p.get_viewport().get_camera_3d()
		if p._node_available(cam):
			var cp: Vector3 = cam.global_position
			var root_pos: Vector3 = p.visual_root.global_position
			cp.y = root_pos.y
			if cp.distance_squared_to(root_pos) > 0.2:
				p.visual_root.look_at(cp, Vector3.UP)
				p.visual_root.rotate_y(PI)
		var s: float = 1.0 + sin(p.age * 16.0) * 0.035
		p.visual_root.scale = Vector3.ONE * s
		# 猩红电弧锁链光环高速旋转 + 跳跃闪烁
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
		# 巨鲸优雅上下起伏破浪飞行
		p.visual_root.position.y = sin(p.age * 6.5) * 0.24
		# 破浪水幕 Shader 时间推进
		if p.bow_shield_mat:
			p.bow_shield_mat.set_shader_parameter("u_time", p.age)
		# 尾流波纹环脉动扩张呼吸
		for i in range(p.whale_rings.size()):
			if not p._node_available(p.whale_rings[i]):
				continue
			var phase: float = fposmod(p.age * 1.65 + i * 0.5, 1.0)
			p.whale_rings[i].position.z = 1.1 + phase * 3.7
			p.whale_rings[i].scale = Vector3.ONE * (0.55 + phase * 0.66)
			p.whale_ring_mats[i].albedo_color.a = 0.44 * sin(phase * PI)
		p.visual_root.rotation.y = sin(p.age * 8.0) * 0.09
		p.visual_root.rotation.x = cos(p.age * 8.0) * 0.055
	elif p.proj_type in ["blade", "page", CombatIds.CHAR_CLAUDE]:
		# 新月能量刃绕飞行轴凌厉滚转
		p.visual_root.rotation.z += delta * 9.0
