extends RefCounted
## 从扩场后的布局创建高台和栈桥。单次建场共享主题材质，切场时随旧节点一起释放。


static func build(arena: ArenaBuilder, accent: Color) -> void:
	var stage_materials: Dictionary = {}
	_build_platforms(arena, accent, stage_materials)
	_build_bridges(arena, accent, stage_materials)


static func _make_stage_mat(theme: String, accent: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	match theme:
		"bamboo":
			m.albedo_color = Color(0.17, 0.23, 0.18)
			m.roughness = 0.84
		"jade":
			m.albedo_color = Color(0.11, 0.24, 0.24)
			m.roughness = 0.36; m.metallic = 0.28
			m.emission_enabled = true; m.emission = accent * 0.18
			m.emission_energy_multiplier = 0.55
		"cyber":
			m.albedo_color = Color(0.07, 0.09, 0.15)
			m.roughness = 0.26; m.metallic = 0.78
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


# 可攀爬高台、浮空仙岛与机房天台。
static func _build_platforms(arena: ArenaBuilder, accent: Color, stage_materials: Dictionary) -> void:
	var climb_mat := StageProps.make_climb_material(accent)
	arena._register_dim_mat(climb_mat)
	var rock_m: StandardMaterial3D
	var steel_m: StandardMaterial3D
	var truss_m: StandardMaterial3D
	var plats: Array = arena.stage_info.get("platforms", [])
	if arena._bamboo_decor != null:
		arena._bamboo_decor.build_platform_frames(plats, arena._low_perf)
	for pd in plats:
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
		# 顶部细镶边（克制透明与发光，领域展开时同步压暗）
		var cap := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(sz.x + 0.14, 0.08, sz.z + 0.14)
		var cmat := StandardMaterial3D.new()
		cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cmat.albedo_color = Color(accent.r, accent.g, accent.b, 0.50)
		cap.mesh = cm; cap.material_override = cmat
		cap.position.y = sz.y * 0.5 + (-0.06 if th == "frost" else 0.01)
		if th == "frost":
			cmat.albedo_color = Color(0.38, 0.82, 0.96, 0.62)
			cmat.emission_enabled = true
			cmat.emission = Color(0.24, 0.74, 0.92)
			cmat.emission_energy_multiplier = 0.26
		elif th == "bamboo":
			cmat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			cmat.albedo_color = Color(0.29, 0.43, 0.17, 0.88)
			cm.size.y = 0.26
			cap.position.y = sz.y * 0.5 - 0.12
		sb.add_child(cap)
		arena._register_dim_mat(cmat)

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
			var cornice := MeshInstance3D.new()
			var cbm := BoxMesh.new()
			cbm.size = Vector3(sz.x + 0.46, 0.22, sz.z + 0.46)
			cornice.mesh = cbm; cornice.material_override = arena._stone_dark_mat
			cornice.position.y = sz.y * 0.5 - 0.10
			sb.add_child(cornice)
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
					pm.size = Vector3(0.32, sz.y + 0.08, 0.32)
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
		elif th not in ["frost", "bamboo"]:
			var cornice2 := MeshInstance3D.new()
			var cbm2 := BoxMesh.new()
			cbm2.size = Vector3(sz.x + 0.38, 0.22, sz.z + 0.38)
			cornice2.mesh = cbm2; cornice2.material_override = arena._stone_dark_mat
			cornice2.position.y = sz.y * 0.5 - 0.11
			sb.add_child(cornice2)

		if climb:
			StageProps.tag_climbable(sb, sb, sz, climb_mat, th)
		arena.stage_root.add_child(sb)
		arena.platform_bodies.append(sb)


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
