extends RefCounted
class_name StagePropBuilders
## 场地交互物件程序化网格、材质、拾取物外观、可破坏体几何与攀爬导轨构建器。


static func part(parent: Node3D, mesh: Mesh, mat: StandardMaterial3D, pos: Vector3) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = mat
	node.position = pos
	if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)
	return node


static func material(tint: Color, metal: float, rough: float, glow: float = 0.0) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.metallic = metal
	mat.roughness = rough
	if tint.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = Color(tint, 1.0)
		mat.emission_energy_multiplier = glow
	return mat


static func box(size: Vector3) -> BoxMesh:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	return mesh


static func cylinder(top: float, bottom: float, height: float, sides: int) -> CylinderMesh:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = sides
	return mesh


static func ring(inner: float, outer: float) -> TorusMesh:
	var mesh: TorusMesh = TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 48
	mesh.ring_segments = 6
	return mesh


static func sphere(radius: float) -> SphereMesh:
	var mesh: SphereMesh = SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return mesh


# 同材质的环形装饰只提交一批。局部变换随 _visual 受击摆动，碰撞柱始终静止。
static func radial_parts(parent: Node3D, mesh: Mesh, mat: StandardMaterial3D, count: int, offset: Vector3, phase: float = 0.0, axes: Basis = Basis.IDENTITY) -> void:
	var batch: MultiMesh = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = count
	var pose: Transform3D = Transform3D(axes, offset)
	for i: int in count:
		batch.set_instance_transform(i, pose.rotated(Vector3.UP, phase + TAU * i / count))
	var parts: MultiMeshInstance3D = MultiMeshInstance3D.new()
	parts.multimesh = batch
	parts.material_override = mat
	parent.add_child(parts)


# 单位半径的金属底座和深色风口。全场共用两层表面，缩放只作用于网格的 XZ。
static func make_updraft_base_mesh() -> ArrayMesh:
	var steel: SurfaceTool = SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	steel.append_from(cylinder(1.0, 1.09, 0.08, 32), 0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.035))
	var rim: TorusMesh = ring(0.86, 1.0)
	rim.rings = 32
	steel.append_from(rim, 0, Transform3D(Basis.from_scale(Vector3(1.0, 0.85, 1.0)), Vector3.UP * 0.075))
	var vane: BoxMesh = box(Vector3(1.72, 0.018, 0.07))
	for blade: int in range(2):
		var axes: Basis = Basis(Vector3.UP, PI * 0.25 + blade * PI * 0.5)
		steel.append_from(vane, 0, Transform3D(axes, Vector3.UP * 0.094))
	steel.append_from(cylinder(0.1, 0.14, 0.04, 12), 0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.11))
	steel.set_material(material(Color(0.28, 0.34, 0.41), 0.78, 0.32))
	var base: ArrayMesh = steel.commit()
	var pit: SurfaceTool = SurfaceTool.new()
	pit.begin(Mesh.PRIMITIVE_TRIANGLES)
	pit.append_from(cylinder(0.91, 0.91, 0.012, 32), 0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.077))
	pit.set_material(material(Color(0.025, 0.04, 0.065), 0.45, 0.58))
	return pit.commit(base)


static func make_ground_halo(low_perf: bool) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bands: Array[Vector2] = [Vector2(0.56, 0.86)]
	if not low_perf:
		bands.append(Vector2(0.45, 0.50))
	var segments: int = 20 if low_perf else 32
	var prev: Vector3 = Vector3.RIGHT
	for i: int in range(1, segments + 1):
		var angle: float = TAU * i / segments
		var dir: Vector3 = Vector3(cos(angle), 0.0, sin(angle))
		for band: Vector2 in bands:
			st.add_vertex(prev * band.x)
			st.add_vertex(prev * band.y)
			st.add_vertex(dir * band.y)
			st.add_vertex(dir * band.y)
			st.add_vertex(dir * band.x)
			st.add_vertex(prev * band.x)
		prev = dir
	st.index()
	return st.commit()


static func build_pickup_visuals(owner: Node3D, col: Color, pos_y: float, low_perf: bool) -> Dictionary:
	var gem: SphereMesh = sphere(0.42)
	gem.radial_segments = 4
	gem.rings = 1
	# 浮动仅作用于外观，拾取范围固定。
	var float_root: Node3D = Node3D.new()
	owner.add_child(float_root)
	var shell: StandardMaterial3D = material(Color(col, 0.62), 0.35, 0.14, 1.05)
	var orb: MeshInstance3D = part(float_root, gem, shell, Vector3.ZERO)
	orb.scale.y = 1.35
	var core_mat: StandardMaterial3D = material(col.lightened(0.78), 0.0, 0.2, 1.65)
	var core: MeshInstance3D = part(float_root, sphere(0.16), core_mat, Vector3.ZERO)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# 顶部下指浮标菱锥，与主体同步上下浮动，强化“悬浮可拾取”提示
	var marker: MeshInstance3D = part(float_root, cylinder(0.14, 0.0, 0.28, 4), core_mat, Vector3.UP * 0.80)
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo: StandardMaterial3D = material(Color(col, 0.62), 0.1, 0.22, 0.95)
	var orbit: TorusMesh = ring(0.57, 0.60)
	orbit.rings = 20 if low_perf else 32
	orbit.ring_segments = 4
	part(float_root, orbit, halo, Vector3.ZERO).rotation = Vector3(-0.52, 0.0, 0.29)
	var shaft: StandardMaterial3D = null
	if not low_perf:
		part(float_root, orbit, halo, Vector3.ZERO).rotation = Vector3(0.52, 0.0, 0.29)
		shaft = material(Color(col, 0.24), 0.0, 0.6, 0.85)
		shaft.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		part(owner, cylinder(0.03, 0.21, 3.6, 8), shaft, Vector3.UP * 1.02)
	# 地面双环合为一层，低配只保留外圈。高台上略高于台面镶边。
	var ground_local_y: float = maxf(0.05 - pos_y, -0.93)
	var ring_col: Color = Color(minf(col.r, 0.88), minf(col.g, 0.88), minf(col.b, 0.88), 0.42)
	var pickup_ring_mat: StandardMaterial3D = material(ring_col, 0.0, 1.0)
	pickup_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pickup_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pickup_ring: MeshInstance3D = part(owner, make_ground_halo(low_perf), pickup_ring_mat, Vector3.UP * ground_local_y)
	pickup_ring.name = "PickupHalo"
	return {
		"float_root": float_root,
		"orb": orb,
		"shell": shell,
		"core": core_mat,
		"halo": halo,
		"shaft": shaft,
		"pickup_ring": pickup_ring,
		"pickup_ring_mat": pickup_ring_mat,
	}


static func build_crystal(visual: Node3D, radius: float, height: float, frost: bool, bamboo: bool) -> Dictionary:
	var stone: StandardMaterial3D = material(Color(0.09, 0.12, 0.18), 0.18, 0.72)
	part(visual, cylinder(radius * 0.81, radius, height * 0.16, 8), stone, Vector3.UP * height * 0.08)
	part(visual, cylinder(radius * 0.86, radius * 0.86, height * 0.04, 8), stone, Vector3.UP * height * 0.17)
	var mat: StandardMaterial3D = material(Color(0.15, 0.55, 0.85, 0.63), 0.25, 0.18, 0.32)
	var accent: StandardMaterial3D = material(Color(0.55, 0.94, 1.0), 0.25, 0.18, 0.48)
	if frost:
		accent.albedo_color = Color(0.86, 1.0, 1.0)
		mat.roughness = 0.08
	elif bamboo:
		mat.albedo_color = Color(0.17, 0.56, 0.32, 0.76)
		accent.albedo_color = Color(0.68, 0.96, 0.54)
	var spire: CylinderMesh = cylinder(0.0 if frost else radius * 0.22, radius * 0.62, height * 0.83, 6)
	part(visual, spire, mat, Vector3.UP * height * 0.585)
	var prism: CylinderMesh = cylinder(radius * 0.05, radius * 0.24, height * 0.73, 5)
	part(visual, prism, accent, Vector3.UP * height * 0.55)
	var count: int = 5 if frost else 3
	for index: int in range(count):
		var angle: float = index * TAU / count
		var length: float = height * (0.32 + index * 0.075)
		var shard: CylinderMesh = cylinder(radius * 0.035, radius * 0.22, length, 5)
		var center: Vector3 = Vector3(0.0, height * 0.15 + length * 0.5, radius * 0.67).rotated(Vector3.UP, angle)
		part(visual, shard, accent if frost and index % 2 else mat, center).rotation = Vector3(atan2(radius * 0.46, length), angle, 0.0)
	return {"mat": mat, "accent": accent}


static func build_core(visual: Node3D, radius: float, height: float) -> Dictionary:
	var armor: StandardMaterial3D = material(Color(0.09, 0.11, 0.15), 0.78, 0.38)
	var steel: StandardMaterial3D = material(Color(0.43, 0.49, 0.55), 0.88, 0.42)
	var amber: StandardMaterial3D = material(Color(1.0, 0.65, 0.06), 0.32, 0.38)
	part(visual, cylinder(radius * 0.88, radius, height * 0.19, 8), armor, Vector3.UP * height * 0.095)
	var stripe: BoxMesh = box(Vector3(radius * 0.238, height * 0.078, radius * 0.1))
	var stripe_pos: Vector3 = Vector3(0.0, height * 0.14, radius * 0.905)
	radial_parts(visual, stripe, armor, 12, stripe_pos)
	radial_parts(visual, stripe, amber, 12, stripe_pos, TAU / 24.0)
	var mat: StandardMaterial3D = material(Color(0.15, 0.055, 0.045), 0.42, 0.21, 0.42)
	var plasma: CylinderMesh = cylinder(radius * 0.68, radius * 0.68, height * 0.68, 24)
	part(visual, plasma, mat, Vector3.UP * height * 0.52)
	var rib: BoxMesh = box(Vector3(radius * 0.19, height * 0.68, radius * 0.21))
	radial_parts(visual, rib, steel, 4, Vector3(0.0, height * 0.52, radius * 0.79), PI / 4.0)
	var fin: TorusMesh = ring(radius * 0.65, radius * 0.95)
	for index: int in range(3):
		part(visual, fin, armor, Vector3.UP * height * (0.32 + index * 0.19)).scale.y = 0.32
	part(visual, cylinder(radius * 0.81, radius, height * 0.12, 8), armor, Vector3.UP * height * 0.9)
	var accent: StandardMaterial3D = material(Color(0.91, 0.16, 0.025), 0.2, 0.16, 0.55)
	var dome: SphereMesh = sphere(radius * 0.19)
	dome.is_hemisphere = true
	dome.height = height * 0.04
	part(visual, dome, accent, Vector3.UP * height * 0.96)
	return {"mat": mat, "accent": accent}


# 可击碎机关/掩体识别件：外圈深色金属底座环（让出 y=0.04 地面提示圈）+ 横向护箍 + 交叉斜向护箍与裂纹亮缝
static func build_breakable_frame(visual: Node3D, radius: float, height: float, is_core: bool, accent: StandardMaterial3D) -> void:
	var dark_metal: StandardMaterial3D = material(Color(0.10, 0.11, 0.14), 0.78, 0.38)
	var trim_metal: StandardMaterial3D = material(Color(0.24, 0.26, 0.31), 0.86, 0.30)
	var warn_mat: StandardMaterial3D = material(Color(0.72, 0.52, 0.18), 0.42, 0.52, 0.12)

	var collar: TorusMesh = ring(radius * 1.15, radius * 1.26)
	collar.rings = 32
	collar.ring_segments = 8
	part(visual, collar, dark_metal, Vector3.UP * 0.07).scale.y = 1.15
	var cleat_mesh: BoxMesh = box(Vector3(radius * 0.13, 0.13, radius * 0.14))
	var stud_mesh: BoxMesh = box(Vector3(radius * 0.065, 0.025, radius * 0.085))
	radial_parts(visual, cleat_mesh, trim_metal, 8, Vector3(0.0, 0.075, radius * 1.21), PI / 8.0)
	radial_parts(visual, stud_mesh, warn_mat, 8, Vector3(0.0, 0.148, radius * 1.21), PI / 8.0)

	var y_lo: float = height * (0.32 if is_core else 0.34)
	var y_hi: float = height * (0.68 if is_core else 0.70)
	var rb: float = radius * (1.06 if is_core else 0.66)
	var rt: float = radius * (1.02 if is_core else 0.52)
	var hoop_lo: TorusMesh = ring(radius * (0.94 if is_core else 0.54), radius * (1.14 if is_core else 0.70))
	hoop_lo.rings = 24
	hoop_lo.ring_segments = 6
	part(visual, hoop_lo, dark_metal, Vector3.UP * y_lo).scale.y = 0.65
	var hoop_hi: TorusMesh = ring(radius * (0.90 if is_core else 0.40), radius * (1.10 if is_core else 0.56))
	hoop_hi.rings = 24
	hoop_hi.ring_segments = 6
	part(visual, hoop_hi, dark_metal, Vector3.UP * y_hi).scale.y = 0.65

	var strap_w: float = radius * 0.125
	var strap_d: float = radius * 0.085
	var crack_d: float = strap_d * 0.5 + 0.012
	var crack_offset: Vector3 = Vector3(0.0, 0.0, crack_d)
	for side: float in [-1.0, 1.0]:
		var a: Vector3 = Vector3(side * radius * 0.32, y_lo, rb)
		var b: Vector3 = Vector3(-side * radius * 0.22, y_hi, rt)
		_strap_between(visual, a, b, strap_w, strap_d, trim_metal if side < 0.0 else dark_metal)
		_strap_between(visual, a + crack_offset, b + crack_offset, strap_w * 0.26, 0.018, accent)


static func _strap_between(visual: Node3D, a: Vector3, b: Vector3, width: float, depth: float, mat: StandardMaterial3D) -> void:
	var dir: Vector3 = b - a
	var length: float = dir.length()
	if length < 0.01:
		return
	var y_axis: Vector3 = dir / length
	var ref: Vector3 = Vector3.FORWARD if absf(y_axis.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
	var x_axis: Vector3 = ref.cross(y_axis).normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis).normalized()
	var mesh: BoxMesh = box(Vector3(width, length, depth))
	radial_parts(visual, mesh, mat, 4, (a + b) * 0.5, 0.0, Basis(x_axis, y_axis, z_axis))


static func make_climb_material(accent: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = material(Color(accent.lightened(0.08), 0.78), 0.12, 0.48, 0.56)
	mat.vertex_color_use_as_albedo = true
	mat.disable_receive_shadows = true
	return mat


static func _climb_strip(st: SurfaceTool, face: Basis, center: Vector3, width: float, height: float, opacity: float, rise: float = 0.0) -> void:
	var c: Vector3 = face * center
	var x: Vector3 = (face.x * width + Vector3.UP * rise) * 0.5
	var y: Vector3 = Vector3.UP * height * 0.5
	st.set_color(Color(1.0, 1.0, 1.0, opacity))
	st.add_vertex(c - x - y)
	st.add_vertex(c - x + y)
	st.add_vertex(c + x + y)
	st.add_vertex(c + x + y)
	st.add_vertex(c + x - y)
	st.add_vertex(c - x - y)


static func climb_lip(theme: String) -> float:
	return 0.23 if theme == "jade" else (0.19 if theme == "marble" else 0.07)


static func build_climb_rails(visual_parent: Node3D, size: Vector3, mat: StandardMaterial3D, theme: String) -> void:
	# 灯带贴在各主题挑檐的外侧，避免被玉石或大理石檐口遮住。
	var lip: float = climb_lip(theme)
	var lip_y: float = size.y * 0.5 - 0.13
	# 四面导轨、抓点和台沿共用一个静态表面，亮度差写入顶点透明度。
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count: int = maxi(2, int(size.y / 0.85))
	for side: int in range(4):
		var face: Basis = Basis(Vector3.UP, side * PI * 0.5)
		st.set_normal(face.z)
		var span: float = size.x if side % 2 == 0 else size.z
		var wall: float = (size.z if side % 2 == 0 else size.x) * 0.5
		var ledge: Vector3 = Vector3(0.0, lip_y, wall + lip + 0.012)
		_climb_strip(st, face, ledge, span * 0.96, 0.16, 0.16)
		_climb_strip(st, face, ledge, span * 0.94, 0.073, 0.78)
		var width: float = minf(span * 0.52, 2.2)
		for direction: float in [-1.0, 1.0]:
			var edge: float = direction * (span * 0.5 - (0.32 if theme == "cyber" else 0.085))
			var rail: Vector3 = Vector3(edge, 0.0, wall + 0.014)
			_climb_strip(st, face, rail, 0.085, size.y * 0.96, 0.15)
			_climb_strip(st, face, rail, 0.035, size.y * 0.94, 0.66)
		for row: int in range(count):
			var elevation: float = size.y * ((row + 0.5) / count - 0.5)
			for index: int in range(-1, 2):
				# 最上一排两翼向上收拢，示意翻越方向。
				var rise: float = -index * 0.15 if row == count - 1 else 0.0
				var grip: Vector3 = Vector3(index * width * 0.35, elevation - absf(rise) * 0.5, wall + 0.014)
				_climb_strip(st, face, grip, width * 0.28, 0.045, 0.65 if row < count - 1 else 1.0, rise)
	st.index()
	part(visual_parent, st.commit(), mat, Vector3.ZERO).name = "ClimbRails"
