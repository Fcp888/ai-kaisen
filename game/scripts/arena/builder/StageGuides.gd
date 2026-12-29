extends RefCounted
## 风柱箭头、超大场方位界碑和领域参考环。所有引导网格只作提示，无碰撞、无投影。

const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")


# 重开时旧场地已 queue_free，但本帧仍占用名称。只给待释放节点让名。
static func attach_guide(root: Node3D, guide: Node3D, label: String) -> void:
	var retired := root.get_node_or_null(NodePath(label))
	if retired != null and retired.is_queued_for_deletion():
		retired.name = "RetiredGuide_%d" % retired.get_instance_id()
	guide.name = label
	root.add_child(guide)


static func _add_guide_part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, label: String, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _flat_ring_strip(st: SurfaceTool, inner_r: float, outer_r: float, segs: int, arc_step: int = 0) -> void:
	for i in range(segs):
		if arc_step > 0 and (i + 1) % arc_step == 0:
			continue
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var p00 := d0 * inner_r
		var p01 := d0 * outer_r
		var p10 := d1 * inner_r
		var p11 := d1 * outer_r
		for v in [p00, p10, p11, p00, p11, p01]:
			st.add_vertex(v)


static func _flat_tick_quad(st: SurfaceTool, angle: float, r0: float, r1: float, half_w: float) -> void:
	var dir := Vector3(cos(angle), 0.0, sin(angle))
	var side := Vector3(-sin(angle), 0.0, cos(angle)) * half_w
	var a := dir * r0
	var b := dir * r1
	for v in [a - side, a + side, b + side, a - side, b + side, b - side]:
		st.add_vertex(v)


static func make_inlay_material(arena: ArenaBuilder, tint: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.albedo_color = tint
	arena._register_dim_mat(mat)
	return mat


static func build_giant_boundary_steles(arena: ArenaBuilder, accent: Color) -> void:
	if not GameState.is_giant_radius(arena.arena_radius) or arena.stage_root == null:
		return
	var root := Node3D.new()
	attach_guide(arena.stage_root, root, "OuterBoundarySteles")

	var ring_r: float = arena.arena_radius - 0.6
	var base_h := 4.2
	var cardinal_boost := 1.2

	# 纤细暗金柱身（略带舞台主题色倾向），顶冠/底座沿用舞台金箍材质。
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color(0.42, 0.33, 0.18).lerp(accent.darkened(0.55), 0.20)
	shaft_mat.metallic = 0.68
	shaft_mat.roughness = 0.40

	# 主题色内嵌细竖条（微亮，领域展开同步压暗）。
	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color(minf(accent.r, 0.78) * 0.72, minf(accent.g, 0.78) * 0.72, minf(accent.b, 0.78) * 0.72)
	strip_mat.emission_enabled = true
	strip_mat.emission = Color(minf(accent.r, 0.80), minf(accent.g, 0.80), minf(accent.b, 0.80))
	strip_mat.emission_energy_multiplier = 0.38
	arena._register_dim_mat(strip_mat)

	# 主方位晶环：微亮主题色，低发光能量防过曝，领域展开同步压暗。
	var crystal_col := Color(minf(accent.r, 0.80), minf(accent.g, 0.80), minf(accent.b, 0.80))
	var ring_glow_mat := StandardMaterial3D.new()
	ring_glow_mat.albedo_color = crystal_col
	ring_glow_mat.roughness = 0.26
	ring_glow_mat.metallic = 0.18
	ring_glow_mat.emission_enabled = true
	ring_glow_mat.emission = crystal_col
	ring_glow_mat.emission_energy_multiplier = 0.85
	arena._register_dim_mat(ring_glow_mat)

	var plinth_mesh := CylinderMesh.new()
	plinth_mesh.top_radius = 0.32
	plinth_mesh.bottom_radius = 0.36
	plinth_mesh.height = 0.18
	plinth_mesh.radial_segments = 8

	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.18
	shaft_mesh.bottom_radius = 0.18
	shaft_mesh.height = 1.0
	shaft_mesh.radial_segments = 8

	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = 0.22
	cap_mesh.bottom_radius = 0.19
	cap_mesh.height = 0.14
	cap_mesh.radial_segments = 8

	var strip_mesh := BoxMesh.new()
	strip_mesh.size = Vector3(0.04, 1.0, 0.05)

	var crystal_ring_mesh := TorusMesh.new()
	crystal_ring_mesh.inner_radius = 0.16
	crystal_ring_mesh.outer_radius = 0.29
	crystal_ring_mesh.rings = 16 if arena._decor_lightweight() else 24
	crystal_ring_mesh.ring_segments = 5

	for i in range(12):
		var is_cardinal: bool = (i % 3 == 0)
		var ang: float = TAU * float(i) / 12.0
		var h: float = base_h + (cardinal_boost if is_cardinal else 0.0)
		var holder := Node3D.new()
		holder.name = ("CardinalStele_%02d" if is_cardinal else "Stele_%02d") % i
		holder.position = Vector3(cos(ang) * ring_r, 0.0, sin(ang) * ring_r)
		holder.rotation.y = -ang
		root.add_child(holder)

		_add_guide_part(holder, plinth_mesh, arena._gold_mat, Vector3(0.0, 0.09, 0.0), "Plinth")
		var shaft_h: float = h - 0.32
		_add_guide_part(holder, shaft_mesh, shaft_mat, Vector3(0.0, 0.18 + shaft_h * 0.5, 0.0), "Shaft", Vector3(1.0, shaft_h, 1.0))
		_add_guide_part(holder, cap_mesh, arena._gold_mat, Vector3(0.0, h - 0.07, 0.0), "Cap")
		# 面向场心（局部 -X）的内嵌主题色细条，嵌入柱身不留缝隙。
		var strip_h: float = h - 0.95
		_add_guide_part(holder, strip_mesh, strip_mat, Vector3(-0.170, 0.45 + strip_h * 0.5, 0.0), "AccentStrip", Vector3(1.0, strip_h, 1.0))
		if is_cardinal:
			# 每 90° 主方位晶环嵌于加高柱冠下方（内径 0.16 嵌入 0.18 半径柱身）。
			_add_guide_part(holder, crystal_ring_mesh, ring_glow_mat, Vector3(0.0, h - 0.48, 0.0), "CrystalRing")


static func build_giant_ground_guides(arena: ArenaBuilder) -> void:
	if not GameState.is_giant_radius(arena.arena_radius) or arena.stage_root == null:
		return
	var root := Node3D.new()
	attach_guide(arena.stage_root, root, "GroundGuideRings")

	# 12 大刻对准场边界碑；四个正方向稍长，开放领域保留完整的无刻度线。
	var metal := StageThemes.inlay_color(arena._stage_mode)
	var ref_mat := make_inlay_material(arena, Color(Color(0.62, 0.51, 0.32).lerp(metal, 0.45), 0.22))
	var ref_radii: Array[float] = [GameState.DOMAIN_RADIUS_CLOSED, GameState.DOMAIN_RADIUS_OPEN, 35.0]
	var ref_names: Array[String] = ["ClosedDomainRefRing", "OpenDomainRefRing", "MidOuterRefRing"]
	var lightweight := arena._decor_lightweight()
	for idx in range(ref_radii.size()):
		var rr: float = ref_radii[idx]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var segments := (96 + idx * 24) if lightweight else (144 + idx * 48)
		var half_width := 0.055 if idx == 1 else 0.075
		st.set_color(Color(1, 1, 1, 0.72 if idx == 1 else 0.86))
		_flat_ring_strip(st, rr - half_width, rr + half_width, segments)
		if rr != GameState.DOMAIN_RADIUS_OPEN:
			var ticks_per_sector := 4 if idx == 0 else 8
			var ticks := 12 * ticks_per_sector
			for k in range(ticks):
				var major := k % ticks_per_sector == 0
				var cardinal := k % (3 * ticks_per_sector) == 0
				var angle := TAU * float(k) / float(ticks)
				var tip := 1.02 if cardinal else (0.80 if major else 0.43)
				st.set_color(Color(1, 1, 1, 1.0 if major else 0.65))
				_flat_tick_quad(st, angle, rr + 0.14, rr + tip, 0.095 if major else 0.05)
		# 地面 y=0，DomainOverlay 圆盘 y=0.09，刻度与环带留缝且共用网格。
		st.index()
		_add_guide_part(root, st.commit(), ref_mat, Vector3(0.0, 0.025, 0.0), ref_names[idx])


# 全场风柱共用一个透明表面。UV.x 区分底圈、升环、风带、双箭头和超大场地标。
static func build_updraft_guides(arena: ArenaBuilder) -> void:
	if arena.jump_pads.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var lightweight := arena._decor_lightweight()
	st.set_uv(Vector2.ZERO)
	_flat_ring_strip(st, 0.74, 0.84, 24 if lightweight else 36)
	for i in range(4):
		var axes := Basis(Vector3.UP, i * TAU / 4.0)
		st.add_vertex(axes * Vector3(-0.13, 0, 0.68))
		st.add_vertex(axes * Vector3(0.13, 0, 0.68))
		st.add_vertex(axes * Vector3(0, 0, 0.48))
	var rises := 2 if lightweight else 3
	for i in range(rises):
		st.set_uv(Vector2(1.0, float(i) / rises))
		_flat_ring_strip(st, 0.92, 1.0, 16 if lightweight else 24, 4 if lightweight else 6)
	for i in range(0 if lightweight else 4):
		var axes := Basis(Vector3.UP, i * TAU / 4.0)
		st.set_uv(Vector2(2.0, 0.0))
		st.add_vertex(axes * Vector3(-0.24, 0, 0.60))
		st.add_vertex(axes * Vector3(-0.13, 0, 0.60))
		st.set_uv(Vector2(2.0, 1.0))
		st.add_vertex(axes * Vector3(0.30, 1, 0.72))

	# 箭头下沿留一条深色衬线，浅色天空和冰面上也能读出朝向。
	for row in range(2):
		for side in [-1, 1]:
			var peak := Vector3(0, 0.12 + row * 0.48, 0)
			var end := peak + Vector3(side * 0.72, -0.38, 0)
			for band in range(2):
				st.set_uv(Vector2(3.0, band))
				var hi := Vector3.UP * (0.18 if band == 1 else 0.0)
				var lo := Vector3.DOWN * (0.0 if band == 1 else 0.10)
				for v in [peak + lo, end + lo, end + hi, peak + lo, end + hi, peak + hi]:
					st.add_vertex(v)

	if GameState.is_giant_radius(arena.arena_radius):
		st.set_uv(Vector2(4.0, 0.0))
		_flat_ring_strip(st, 1.18, 1.25, 24 if lightweight else 36, 6 if lightweight else 9)
		for k in range(4):
			_flat_tick_quad(st, TAU * k / 4.0, 1.32, 1.62, 0.055)
	st.index()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = st.commit()
	batch.instance_count = arena.jump_pads.size()
	for i in range(arena.jump_pads.size()):
		arena.jump_pads[i].bind_wind(batch, i)
	var guides := MultiMeshInstance3D.new()
	guides.multimesh = batch
	guides.extra_cull_margin = 6.0
	guides.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if arena._wind_mat == null:
		arena._wind_mat = _make_wind_material()
	arena._wind_mat.set_shader_parameter("low_perf", lightweight)
	var metal := StageThemes.inlay_color(arena._stage_mode)
	arena._wind_mat.set_shader_parameter("inlay", Vector3(metal.r, metal.g, metal.b))
	guides.material_override = arena._wind_mat
	attach_guide(arena.stage_root, guides, "UpdraftGuides")


static func _make_wind_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;
uniform bool low_perf = false;
uniform vec3 inlay = vec3(0.93, 0.70, 0.35);

void vertex() {
	float radius = INSTANCE_CUSTOM.x;
	float dim = INSTANCE_CUSTOM.y;
	float surge = INSTANCE_CUSTOM.z;
	float dist = length(MODELVIEW_MATRIX[3].xyz);
	float far_mix = smoothstep(14.0, 58.0, dist);
	float clear_view = smoothstep(2.8, 9.0, dist);
	float phase = u_time * 0.85 + float(INSTANCE_ID) * 0.37;
	vec3 tint = min(COLOR.rgb, vec3(0.94));
	float opacity = 0.0;
	if (UV.x < 0.5) {
		VERTEX.xz *= radius;
		VERTEX.y = 0.12;
		opacity = 0.72 + 0.09 * sin(phase * 3.0) + surge * 0.35;
	} else if (UV.x < 1.5) {
		float t = fract(phase + UV.y);
		// 断弧的缺口随风旋转，入场淡入、顶端消隐，避免循环瞬间整圈跳亮。
		float turn = phase * 0.82 + UV.y * 1.57;
		vec2 axis = vec2(cos(turn), sin(turn));
		VERTEX.xz = mat2(axis, vec2(-axis.y, axis.x)) * VERTEX.xz;
		VERTEX.y = 0.28 + t * (2.85 + far_mix) + (length(VERTEX.xz) - 0.96);
		VERTEX.xz *= radius * (0.76 + t * 0.20);
		float envelope = smoothstep(0.0, 0.13, t) * (1.0 - smoothstep(0.32, 1.0, t));
		opacity = envelope * (0.12 + clear_view * 0.23 + far_mix * 0.13 + surge);
	} else if (UV.x < 2.5) {
		// 低配将风带收成退化三角形，保留完整的弹跳提示。
		if (low_perf) {
			VERTEX = vec3(0.0);
		} else {
			float c = cos(phase);
			float s = sin(phase);
			VERTEX.xz = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xz * radius;
			VERTEX.y = 0.20 + UV.y * (2.8 + far_mix);
			opacity = (1.0 - UV.y) * 0.22 * clear_view;
		}
	} else if (UV.x < 3.5) {
		// 只旋转箭头朝向镜头。近景让出角色头顶，远景放大，始终接受场景深度遮挡。
		float lift = 2.84 + far_mix * 1.4 + 0.10 * sin(phase * 4.0);
		vec3 facing = INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y;
		VERTEX = vec3(0.0, lift, 0.0) + facing * (0.72 + far_mix * 1.08);
		tint = mix(vec3(0.022, 0.045, 0.082), mix(tint, vec3(1.0), 0.22), UV.y);
		opacity = clear_view * (0.58 + 0.31 * far_mix);
	} else {
		VERTEX.xz *= radius;
		VERTEX.y = 0.008;
		tint = mix(tint, inlay, 0.65);
		opacity = 0.21 + surge * 0.48;
	}
	COLOR = vec4(tint, opacity * dim);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	return mat
