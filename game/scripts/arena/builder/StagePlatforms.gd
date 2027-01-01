extends RefCounted
## 从扩场后的布局创建高台和栈桥。单次建场共享主题材质，切场时随旧节点一起释放。

const StageGuides = preload("res://scripts/arena/builder/StageGuides.gd")
const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")
const StageWaterFx = preload("res://scripts/arena/builder/StageWaterFx.gd")


static func build(arena: ArenaBuilder, accent: Color) -> void:
	var stage_materials: Dictionary = {}
	_build_platforms(arena, accent, stage_materials)
	_build_bridges(arena, accent, stage_materials)
	StageWaterFx.build_stage_water(arena)


static func _make_stage_mat(theme: String, accent: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	match theme:
		"bamboo":
			m.albedo_color = Color(0.20, 0.29, 0.21)
			m.roughness = 0.84
		"jade":
			m.albedo_color = Color(0.14, 0.32, 0.30)
			m.roughness = 0.52; m.metallic = 0.24
			m.emission_enabled = true; m.emission = accent * 0.18
			m.emission_energy_multiplier = 0.55
		"cyber":
			m.albedo_color = Color(0.07, 0.09, 0.15)
			m.roughness = 0.42; m.metallic = 0.66
			m.emission_enabled = true; m.emission = accent * 0.22
			m.emission_energy_multiplier = 0.50
		"frost":
			m.albedo_color = Color(0.055, 0.095, 0.155)
			m.roughness = 0.82; m.metallic = 0.10
			m.emission_enabled = true; m.emission = accent * 0.20
			m.emission_energy_multiplier = 0.22
		_:
			m.albedo_color = Color(0.13, 0.15, 0.24)
			m.roughness = 0.48; m.metallic = 0.32
	return m


# 局部 +Z 朝台外。两端按 45° 拼角，色带都在碰撞盒以内，斜视时不会出现重叠亮斑。
static func _edge_band(st: SurfaceTool, face: Transform3D, half: float, inset: float, width: float, tint: Color) -> void:
	var outer := Vector3(half - inset, 0, -inset)
	var inner := outer + Vector3(-width, 0, -width)
	var mirror := Vector3(-1, 1, 1)
	st.set_color(tint)
	for point: Vector3 in [outer, inner, inner * mirror, outer, inner * mirror, outer * mirror]:
		st.add_vertex(face * point)


static func _landing_trim(st: SurfaceTool, pos: Vector3, size: Vector3, accent: Color, metal: Color, unit: float) -> void:
	var top := pos + Vector3.UP * (size.y * 0.5 + 0.028)
	for side in range(4):
		var axis := Basis(Vector3.UP, side * PI * 0.5)
		var half := (size.x if side % 2 == 0 else size.z) * 0.5
		var wall := (size.z if side % 2 == 0 else size.x) * 0.5
		var face := Transform3D(axis, top + axis.z * wall)
		_edge_band(st, face, half, 0.06 * unit, 0.115 * unit, Color(accent.lightened(0.10), 0.85))
		_edge_band(st, face, half, 0.175 * unit, 0.075 * unit, Color(0.035, 0.06, 0.10, 0.86))
		# 四角短嵌条勾出落脚范围，中央的人字形与立面最上排抓点相接。
		st.set_color(Color(metal, 0.94))
		for sign_x: float in [-1.0, 1.0]:
			var tip := Vector3(0, 0, -0.58)
			var wing := Vector3(sign_x * 0.46, 0, -0.31)
			var step_in := Vector3.FORWARD * 0.115
			for point: Vector3 in [tip, wing, wing + step_in, tip, wing + step_in, tip + step_in]:
				st.add_vertex(face * (point * unit))
			var corner := Vector3(sign_x * (half - 0.42 * unit), 0, -0.30 * unit)
			var end := corner - Vector3.RIGHT * sign_x * minf(0.75 * unit, half * 0.32)
			for point: Vector3 in [corner, end, end + step_in * unit, corner, end + step_in * unit, corner + step_in * unit]:
				st.add_vertex(face * point)


# 可攀爬高台、浮空仙岛与机房天台。
static func _build_platforms(arena: ArenaBuilder, accent: Color, stage_materials: Dictionary) -> void:
	var climb_mat := StageProps.make_climb_material(accent)
	arena._register_dim_mat(climb_mat)
	var trim := SurfaceTool.new()
	trim.begin(Mesh.PRIMITIVE_TRIANGLES)
	var metal := StageThemes.inlay_color(arena._stage_mode)
	var unit := 1.45 if GameState.is_giant_radius(arena.arena_radius) else 1.0
	var has_trim := false
	var rock_m: StandardMaterial3D
	var steel_m: StandardMaterial3D
	var truss_m: StandardMaterial3D
	var plats: Array = arena.stage_info.get("platforms", [])
	if arena._bamboo_decor != null:
		arena._bamboo_decor.build_platform_frames(plats, arena._low_perf)
	for pd: Dictionary in plats:
		var pos: Vector3 = pd["pos"]
		var sz: Vector3 = pd["size"]
		var climb: bool = bool(pd.get("climbable", true))
		var th: String = str(pd.get("theme", "marble"))
		var sb := StaticBody3D.new()
		sb.position = pos
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		sb.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		if not stage_materials.has(th):
			stage_materials[th] = _make_stage_mat(th, accent)
		mi.material_override = stage_materials[th]
		sb.add_child(mi)
		# 挑檐收在实际落脚面下方，露出台面原材质，不再用整块半透明盖板。
		var lip := StageProps.climb_lip(th)
		var rim := StageProps._box(Vector3(sz.x + lip * 2.0, 0.22, sz.z + lip * 2.0))
		var cornice := StageProps._part(sb, rim, arena._stone_dark_mat, Vector3.UP * (sz.y * 0.5 - 0.13))
		cornice.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		if th == "jade":
			# 浮空仙岛倒锥岩底与玉石挑檐（限制高度并抬升底端，确保绝不穿出 y=0 地面）
			var bottom_clearance := maxf(0.08, pos.y - sz.y * 0.5)
			var skirt_h := minf(bottom_clearance * 0.88, minf(sz.y * 0.72, 2.2))
			if skirt_h > 0.25:
				var skirt := MeshInstance3D.new()
				var skm := CylinderMesh.new()
				var base_r := maxf(sz.x, sz.z) * 0.54
				skm.top_radius = base_r; skm.bottom_radius = 0.62; skm.height = skirt_h; skm.radial_segments = 7
				if rock_m == null:
					rock_m = StandardMaterial3D.new()
					rock_m.albedo_color = Color(0.11, 0.19, 0.20)
					rock_m.roughness = 0.72; rock_m.metallic = 0.10
				skirt.mesh = skm; skirt.material_override = rock_m
				skirt.position.y = -sz.y * 0.5 - skirt_h * 0.5 + 0.06
				sb.add_child(skirt)
		elif th == "cyber":
			# 机房天台四角钢构立柱与侧向散热桁架条
			if steel_m == null:
				steel_m = StandardMaterial3D.new()
				steel_m.albedo_color = Color(0.14, 0.16, 0.24)
				steel_m.metallic = 0.88; steel_m.roughness = 0.26
			for sx in [-1.0, 1.0]:
				for sz_s in [-1.0, 1.0]:
					var pil := MeshInstance3D.new()
					var pm := BoxMesh.new()
					pm.size = Vector3(0.32, sz.y - 0.06, 0.32)
					pil.mesh = pm; pil.material_override = steel_m
					pil.position = Vector3(sx * (sz.x * 0.5 - 0.08), 0.0, sz_s * (sz.z * 0.5 - 0.08))
					sb.add_child(pil)
			if truss_m == null:
				truss_m = StandardMaterial3D.new()
				truss_m.albedo_color = Color(0.20, 0.24, 0.34)
				truss_m.metallic = 0.82; truss_m.roughness = 0.32
			for ry in [-0.28, 0.24]:
				var band := MeshInstance3D.new()
				var trm := BoxMesh.new()
				trm.size = Vector3(sz.x + 0.10, 0.16, sz.z + 0.10)
				band.mesh = trm; band.material_override = truss_m
				band.position.y = sz.y * ry
				sb.add_child(band)

		if climb:
			StageProps.tag_climbable(sb, sb, sz, climb_mat, th)
			_landing_trim(trim, pos, sz, accent, metal, unit)
			has_trim = true
		arena.stage_root.add_child(sb)
		arena.platform_bodies.append(sb)
	if has_trim:
		# 全场收边共用一张索引网格，保留深度测试，角色和掩体会正常遮住它。
		trim.index()
		var edges := MeshInstance3D.new()
		edges.mesh = trim.commit()
		edges.material_override = StageGuides.make_inlay_material(arena, Color.WHITE)
		edges.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		StageGuides.attach_guide(arena.stage_root, edges, "LandingInlays")


# 跨岛栈桥。坡面可直接走上去，两侧保留低护栏。
static func _build_bridges(arena: ArenaBuilder, accent: Color, stage_materials: Dictionary) -> void:
	var brs: Array = arena.stage_info.get("bridges", [])
	for bd in brs:
		var p_from: Vector3 = bd["from"]
		var p_to: Vector3 = bd["to"]
		var w: float = float(bd.get("width", 2.8))
		var th: String = str(bd.get("theme", "jade"))
		var delta_v := p_to - p_from
		var blen := delta_v.length()
		var mid := (p_from + p_to) * 0.5
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(w, 0.36, blen)
		cs.shape = bs
		sb.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, 0.36, blen)
		mi.mesh = bm
		if th != "bamboo":
			if not stage_materials.has(th):
				stage_materials[th] = _make_stage_mat(th, accent)
			mi.material_override = stage_materials[th]
		sb.add_child(mi)
		var rail_m := StandardMaterial3D.new()
		rail_m.albedo_color = accent.darkened(0.28)
		rail_m.metallic = 0.65 if th == "cyber" else 0.25
		rail_m.roughness = 0.32
		rail_m.emission_enabled = true; rail_m.emission = accent * 0.28
		rail_m.emission_energy_multiplier = 0.38
		if th == "bamboo":
			mi.material_override = arena._stone_dark_mat
			rail_m.albedo_color = Color(0.29, 0.15, 0.06)
			rail_m.emission_enabled = false
			var boards := ceili(blen / 0.48)
			var pitch := blen / boards
			var plank := BoxMesh.new()
			plank.size = Vector3(w, 0.08, pitch - 0.026)
			var cedar := StageProps._material(Color(0.46, 0.27, 0.13), 0.0, 0.74)
			for index in range(boards):
				StageProps._part(sb, plank, cedar, Vector3(0, 0.15, (index + 0.5) * pitch - blen * 0.5))
		arena._register_dim_mat(rail_m)
		for side in [-1.0, 1.0]:
			var kerb := MeshInstance3D.new()
			var km := BoxMesh.new()
			km.size = Vector3(0.14, 0.22, blen)
			kerb.mesh = km; kerb.material_override = rail_m
			kerb.position = Vector3(side * (w * 0.5 - 0.07), 0.24, 0.0)
			sb.add_child(kerb)
		arena.stage_root.add_child(sb)
		sb.look_at_from_position(mid, p_to, Vector3.UP)
