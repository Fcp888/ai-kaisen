extends RefCounted
## 看台、星环、浮石和光尘只创建一次。赛博天际线也常驻，切场时由 ArenaBuilder 调整可见性与尺度。

const WindBannerFx = preload("res://scripts/arena/builder/WindBannerFx.gd")
const TOWER_COUNT := 26


static func build(arena: ArenaBuilder) -> void:
	_build_stands_and_audience(arena)
	_build_sky_rings_and_rocks(arena)
	_build_ambient_dust(arena)
	var banner_theme: Dictionary = {
		"primary": Color(0.14, 0.30, 0.66),
		"secondary": Color(0.40, 0.20, 0.64),
		"accent": Color(0.96, 0.78, 0.38),
	}
	WindBannerFx.attach(arena._stadium, arena.arena_radius, banner_theme, arena._decor_lightweight())


# 三层中空环形看台 + MultiMesh 观众灯海（270+ 呼吸灯火）
static func _build_stands_and_audience(arena: ArenaBuilder) -> void:
	var tier_data: Array[Vector2] = []  # x: 半径, y: 顶面高度
	for tier in range(3):
		var segs := 24 if OS.has_feature("mobile") else 32
		var r_tier: float = arena.arena_radius + 7.2 + float(tier) * 5.2
		var h_tier: float = 2.4 + float(tier) * 2.5
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.10 + tier * 0.02, 0.12 + tier * 0.02, 0.20 + tier * 0.025)
		sm.roughness = 0.66
		sm.metallic = 0.22
		var bm := BoxMesh.new()
		bm.size = Vector3(TAU * r_tier / float(segs) * 0.96, h_tier, 3.6)
		for i in range(segs):
			var ang: float = TAU * float(i) / float(segs)
			var blk := MeshInstance3D.new()
			blk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			blk.mesh = bm
			blk.position = Vector3(cos(ang) * r_tier, h_tier * 0.5 - 0.4, sin(ang) * r_tier)
			blk.rotation.y = -ang + PI * 0.5
			blk.material_override = sm
			arena._stadium.add_child(blk)
		tier_data.append(Vector2(r_tier - 0.6, h_tier - 0.15))

	# ---- 观众席灯海点阵（MultiMesh 高性能，暖金/星蓝呼吸闪烁）----
	var lamp_mesh := SphereMesh.new()
	lamp_mesh.radius = 0.11
	lamp_mesh.height = 0.22
	lamp_mesh.radial_segments = 6
	lamp_mesh.rings = 2

	var lamp_shader := Shader.new()
	lamp_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
varying float v_phase;
varying vec3 v_col;
void vertex() {
	v_phase = INSTANCE_CUSTOM.x;
	v_col = COLOR.rgb;
}
void fragment() {
	float pulse = 0.55 + 0.45 * sin(TIME * (1.1 + v_phase) + v_phase * 40.0);
	ALBEDO = v_col * (0.45 + pulse * 0.9);
}
"""
	var lamp_mat := ShaderMaterial.new()
	lamp_mat.shader = lamp_shader

	var per_tier := 56 if OS.has_feature("mobile") else 92
	var total: int = per_tier * tier_data.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = lamp_mesh
	mm.instance_count = total

	var idx := 0
	for tier in range(tier_data.size()):
		var lr: float = tier_data[tier].x
		var ly: float = tier_data[tier].y
		for j in range(per_tier):
			var ang2: float = TAU * float(j) / float(per_tier) + float(tier) * 0.11
			var pos := Vector3(cos(ang2) * lr, ly, sin(ang2) * lr)
			mm.set_instance_transform(idx, Transform3D(Basis(), pos))
			var warm: bool = (j + tier) % 3 != 0
			var c: Color = Color(1.0, 0.72, 0.38) if warm else Color(0.45, 0.72, 1.0)
			mm.set_instance_color(idx, c)
			mm.set_instance_custom_data(idx, Color(randf(), 0.0, 0.0, 0.0))
			idx += 1

	var mmi := MultiMeshInstance3D.new()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.multimesh = mm
	mmi.material_override = lamp_mat
	arena._stadium.add_child(mmi)


# 高空反向旋转双层星环 + 浮空碎石阵
static func _build_sky_rings_and_rocks(arena: ArenaBuilder) -> void:
	var mobile := OS.has_feature("mobile")
	# 高空环形灯光灯带
	var halo := MeshInstance3D.new()
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ht := TorusMesh.new()
	ht.inner_radius = arena.arena_radius + 5.5
	ht.outer_radius = arena.arena_radius + 6.1
	ht.rings = 64 if mobile else 96
	ht.ring_segments = 5 if mobile else 8
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.45, 0.65, 1.0)
	hmat.emission_enabled = true
	hmat.emission = Color(0.45, 0.68, 1.0)
	hmat.emission_energy_multiplier = 0.88
	halo.mesh = ht
	halo.position.y = 22.5
	halo.material_override = hmat
	arena._stadium.add_child(halo)
	arena.ring_ornaments.append(halo)
	arena._ring_mats.append(hmat)

	# 双层巨型星环（缓缓反向旋转）
	for i in range(2):
		var m := MeshInstance3D.new()
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var t := TorusMesh.new()
		t.inner_radius = 26.0 + float(i) * 10.0
		t.outer_radius = 26.3 + float(i) * 10.0
		t.rings = 64 if mobile else 96
		t.ring_segments = 5 if mobile else 8
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.55, 0.72, 1.0) if i == 0 else Color(0.85, 0.45, 1.0)
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 1.06
		m.mesh = t
		m.position.y = 26.0 + float(i) * 6.0
		m.rotation_degrees = Vector3(14.0 if i == 0 else -18.0, 0.0, 9.0 if i == 0 else -12.0)
		m.material_override = mat
		arena._stadium.add_child(m)
		arena.ring_ornaments.append(m)
		arena._ring_mats.append(mat)

	# 浮空发光古石碎块阵（28~42m，20+ 块缓慢升降旋转）
	var rock_runemat := StandardMaterial3D.new()
	rock_runemat.albedo_color = Color(0.14, 0.17, 0.26)
	rock_runemat.roughness = 0.55
	rock_runemat.metallic = 0.3
	rock_runemat.emission_enabled = true
	rock_runemat.emission = Color(0.25, 0.60, 0.95)
	rock_runemat.emission_energy_multiplier = 0.9

	var rock_count := 14 if mobile else 22
	for i in range(rock_count):
		var ang: float = TAU * float(i) / float(rock_count) + randf() * 0.25
		var rr: float = randf_range(34.0, 48.0)
		var ry: float = randf_range(8.0, 18.0)
		var rock := MeshInstance3D.new()
		rock.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var pm := PrismMesh.new()
		pm.size = Vector3(randf_range(0.55, 1.65), randf_range(0.7, 2.0), randf_range(0.55, 1.55))
		rock.mesh = pm
		rock.position = Vector3(cos(ang) * rr, ry, sin(ang) * rr)
		rock.rotation = Vector3(randf() * PI, randf() * PI, randf() * PI)
		rock.material_override = arena._stone_mat if i % 3 != 0 else rock_runemat
		arena._stadium.add_child(rock)
		arena.rocks.append(rock)
		arena.rock_base_y.append(ry)
		arena.rock_phase.append(randf() * TAU)
		arena.rock_speed.append(randf_range(0.05, 0.22) * (1.0 if i % 2 == 0 else -1.0))


# 全场柔和悬浮灵能光尘
static func _build_ambient_dust(arena: ArenaBuilder) -> void:
	var dust := GPUParticles3D.new()
	dust.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dust.amount = 96 if OS.has_feature("mobile") else 220
	dust.lifetime = 12.0
	dust.preprocess = 12.0
	dust.randomness = 0.8
	var pm := ParticleProcessMaterial.new()
	arena._ambient_dust_pm = pm
	arena._ambient_dust = dust
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30.0, 2.0, 30.0)
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 180.0
	pm.gravity = Vector3(0.0, 0.05, 0.0)
	pm.initial_velocity_min = 0.10
	pm.initial_velocity_max = 0.35
	pm.scale_min = 0.04
	pm.scale_max = 0.11
	pm.color = Color(0.78, 0.86, 1.0)
	dust.process_material = pm

	var dm := SphereMesh.new()
	dm.radius = 0.05
	dm.height = 0.1
	dm.radial_segments = 6
	dm.rings = 2
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.75, 0.85, 1.0)
	dmat.emission_enabled = true
	dmat.emission = Color(0.60, 0.75, 1.0)
	dmat.emission_energy_multiplier = 1.4
	dm.material = dmat
	dust.draw_pass_1 = dm
	dust.position.y = 7.0
	arena._stadium.add_child(dust)


# 常驻楼体由 ArenaBuilder 只缩放中心坐标。切场生成的窗面用完全相同的锚点与尺寸。
static func tower_pose(index: int, layout_scale: float = 1.0) -> Transform3D:
	var angle := TAU * index / TOWER_COUNT + sin(index * 2.1) * 0.06
	var distance := (45.0 + (index * 7) % 18) * layout_scale
	var width := 4.2 + (index * 5) % 6 * 0.9
	var depth := 4.2 + (index * 3) % 5 * 0.8
	var height := 18.0 + (index * 11) % 34
	var center := Vector3(cos(angle) * distance, height * 0.5 - 14.0, sin(angle) * distance)
	return Transform3D(Basis(Vector3.UP, -angle) * Basis.from_scale(Vector3(width, height, depth)), center)


static func make_cyber_skyline(dim_mats: Array[StandardMaterial3D]) -> Node3D:
	var skyline := Node3D.new()
	skyline.name = "CyberSkyline"
	var tower_mat := StandardMaterial3D.new()
	tower_mat.albedo_color = Color(0.035, 0.038, 0.075)
	tower_mat.roughness = 0.65
	tower_mat.metallic = 0.45
	var win_cyan := StandardMaterial3D.new()
	win_cyan.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	win_cyan.albedo_color = Color(0.24, 0.86, 1.0, 0.62)
	win_cyan.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var win_purple := StandardMaterial3D.new()
	win_purple.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	win_purple.albedo_color = Color(0.76, 0.34, 1.0, 0.58)
	win_purple.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dim_mats.append(win_cyan)
	dim_mats.append(win_purple)

	var box := BoxMesh.new()
	for i in range(TOWER_COUNT):
		var body := MeshInstance3D.new()
		body.transform = tower_pose(i)
		body.mesh = box
		body.material_override = tower_mat
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		skyline.add_child(body)
		# 屋顶信标继承楼体尺寸，灯带厚度恒为 0.26m。
		var roof := MeshInstance3D.new()
		roof.mesh = box
		roof.material_override = win_cyan if i % 2 == 0 else win_purple
		roof.position.y = 0.5
		roof.scale = Vector3(1.03, 0.26 / body.scale.y, 1.03)
		roof.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(roof)
	return skyline
