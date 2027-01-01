extends RefCounted
## 围绕场地布置牌楼、灯柱与星海战旗。远景在注册前就禁投影，切画质也不回开。

const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")
const StageGuides = preload("res://scripts/arena/builder/StageGuides.gd")
const StageFlameFx = preload("res://scripts/arena/builder/StageFlameFx.gd")


static func build_arches_and_pillars(arena: ArenaBuilder) -> void:
	var lamp: StandardMaterial3D = _make_rim_lamp_material(arena)
	_build_grand_arches(arena, lamp)
	_build_torch_pillars(arena, lamp)
	StageFlameFx.build_rim_flames(arena)
	if arena._stage_mode == StageThemes.STAR_TEMPLE:
		_build_pillar_halos(arena)


static func _rim_mesh() -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return part


# 单张 64² 径向衰减图、一次实例化绘制。贴近柱冠的暖晕和上方冷色星核相互分开。
static func _build_pillar_halos(arena: ArenaBuilder) -> void:
	var glow := GradientTexture2D.new()
	glow.width = 64
	glow.height = 64
	glow.fill = GradientTexture2D.FILL_RADIAL
	glow.fill_from = Vector2(0.5, 0.5)
	glow.fill_to = Vector2(1.0, 0.5)
	glow.gradient = Gradient.new()
	glow.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	glow.gradient.add_point(0.34, Color(1, 1, 1, 0.36))
	glow.gradient.add_point(0.78, Color(1, 1, 1, 0.045))
	var mat := StageGuides.make_inlay_material(arena, Color(1, 1, 1, 0.42))
	mat.albedo_texture = glow
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = arena.flames.size()
	for i in range(batch.instance_count):
		var pos := arena.pillars[i].transform * arena.flames[i].position
		var extent := 3.3 if i % 2 == 0 else 2.65
		batch.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * extent), pos))
		batch.set_instance_color(i, Color(1.0, 0.66, 0.28))
	var halos := MultiMeshInstance3D.new()
	halos.multimesh = batch
	halos.material_override = mat
	halos.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halos.extra_cull_margin = 2.0
	StageGuides.attach_guide(arena.stage_root, halos, "PillarHalos")
	arena._register_far_decor(halos)


# 东/南/西/北 四座巨型能量牌楼（高 ~16m，360° 方位感）
static func _build_grand_arches(arena: ArenaBuilder, lamp: StandardMaterial3D) -> void:
	var arch_r: float = arena.arena_radius + 5.2
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0
		var arch := Node3D.new()
		arch.position = Vector3(cos(ang) * arch_r, 0.0, sin(ang) * arch_r)
		# 局部 -Z 朝向场心，横梁沿切线，和战旗锚点一致。
		arch.rotation.y = PI * 0.5 - ang

		# 方底座
		var base := _rim_mesh()
		var base_m := BoxMesh.new()
		base_m.size = Vector3(9.2, 1.4, 3.2)
		base.mesh = base_m
		base.position.y = 0.7
		base.material_override = arena._stone_dark_mat
		arch.add_child(base)

		# 双立柱（八棱 + 金箍环）
		for side in [-1.0, 1.0]:
			var col_mesh := _rim_mesh()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.58
			cm.bottom_radius = 0.74
			cm.height = 11.6
			cm.radial_segments = 8
			col_mesh.mesh = cm
			col_mesh.position = Vector3(side * 3.4, 1.4 + 5.8, 0.0)
			col_mesh.material_override = arena._stone_mat
			arch.add_child(col_mesh)

			var band := _rim_mesh()
			var bm := CylinderMesh.new()
			bm.top_radius = 0.80
			bm.bottom_radius = 0.80
			bm.height = 0.42
			bm.radial_segments = 8
			band.mesh = bm
			band.position = Vector3(side * 3.4, 8.2, 0.0)
			band.material_override = arena._gold_mat
			arch.add_child(band)

			# 柱础
			var foot := _rim_mesh()
			var fm := BoxMesh.new()
			fm.size = Vector3(1.9, 0.8, 1.9)
			foot.mesh = fm
			foot.position = Vector3(side * 3.4, 1.8, 0.0)
			foot.material_override = arena._stone_dark_mat
			arch.add_child(foot)

		# 横梁
		var beam := _rim_mesh()
		var beam_m := BoxMesh.new()
		beam_m.size = Vector3(9.8, 1.7, 2.3)
		beam.mesh = beam_m
		beam.position.y = 13.85
		beam.material_override = arena._stone_mat
		arch.add_child(beam)

		# 顶部檐冠
		var crest := _rim_mesh()
		var crest_m := BoxMesh.new()
		crest_m.size = Vector3(7.2, 0.9, 1.7)
		crest.mesh = crest_m
		crest.position.y = 15.15
		crest.material_override = arena._stone_dark_mat
		arch.add_child(crest)

		# 梁上发光阵纹饰条（面向场内）
		var strip := _rim_mesh()
		var strip_m := BoxMesh.new()
		strip_m.size = Vector3(7.6, 0.16, 0.10)
		strip.mesh = strip_m
		strip.position = Vector3(0.0, 13.55, -1.18)
		strip.material_override = lamp
		arch.add_child(strip)

		# 中央悬浮阵纹宝石（青/紫交替）
		var gem := _rim_mesh()
		var gm := SphereMesh.new()
		gm.radius = 0.62
		gm.height = 1.5
		gm.radial_segments = 6
		gm.rings = 3
		gem.mesh = gm
		gem.position = Vector3(0.0, 12.2, -0.4)
		var use_lamp: bool = arena._stage_mode in [StageThemes.SKY_ISLANDS, StageThemes.FROST_CITADEL] or i % 2 == 0
		gem.material_override = lamp if use_lamp else arena._gem_purple_mat
		arch.add_child(gem)

		arena.stage_root.add_child(arch)
		arena._register_far_decor(arch)


# 16 根复合火炬石柱（底座台阶→八棱柱身→金箍环→火盆晶核→火焰+火星粒子）
static func _make_rim_lamp_material(arena: ArenaBuilder) -> StandardMaterial3D:
	if arena._stage_mode == StageThemes.STAR_TEMPLE:
		return arena._gem_cyan_mat
	var mat := StandardMaterial3D.new()
	match arena._stage_mode:
		StageThemes.SKY_ISLANDS:
			mat.albedo_color = Color(0.54, 0.96, 0.76)
			mat.emission_energy_multiplier = 0.68
		StageThemes.CYBER_TOWER:
			mat.albedo_color = Color(0.08, 0.90, 1.0)
			mat.emission_energy_multiplier = 1.35
		StageThemes.FROST_CITADEL:
			mat.albedo_color = Color(0.32, 0.78, 1.0)
			mat.emission_energy_multiplier = 0.52
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	arena._register_dim_mat(mat)
	return mat


static func _lamp_segment(parent: Node3D, mat: StandardMaterial3D, y: float, bottom: float, top: float, height: float) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 6
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	var part := _rim_mesh()
	part.mesh = mesh
	part.material_override = mat
	part.position.y = y
	parent.add_child(part)
	return part


static func _build_torch_pillars(arena: ArenaBuilder, lamp: StandardMaterial3D) -> void:
	var count := 16
	var r: float = arena.arena_radius + 3.0
	for i in range(count):
		var ang: float = TAU * float(i) / float(count)
		var h: float = 11.5 if i % 2 == 0 else 8.2
		if arena._stage_mode == StageThemes.FROST_CITADEL:
			h *= 0.56
		var holder := Node3D.new()
		holder.position = Vector3(cos(ang) * r, 0.0, sin(ang) * r)
		holder.rotation.y = -ang

		# 底座双台阶
		var step1 := _rim_mesh()
		var s1 := BoxMesh.new()
		s1.size = Vector3(2.0, 0.36, 2.0)
		step1.mesh = s1
		step1.position.y = 0.18
		step1.material_override = arena._stone_dark_mat
		holder.add_child(step1)

		var step2 := _rim_mesh()
		var s2 := BoxMesh.new()
		s2.size = Vector3(1.5, 0.36, 1.5)
		step2.mesh = s2
		step2.position.y = 0.52
		step2.material_override = arena._stone_mat
		holder.add_child(step2)

		# 八棱柱身
		var shaft := _rim_mesh()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.44
		sm.bottom_radius = 0.60
		sm.height = h
		sm.radial_segments = 8
		shaft.mesh = sm
		shaft.position.y = 0.70 + h * 0.5
		shaft.material_override = arena._stone_mat
		holder.add_child(shaft)

		# 柱腰金属箍环
		var band := _rim_mesh()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.66
		bm.bottom_radius = 0.66
		bm.height = 0.30
		bm.radial_segments = 8
		band.mesh = bm
		band.position.y = 0.70 + h * 0.62
		band.material_override = arena._gold_mat
		holder.add_child(band)

		# 顶部悬浮火盆
		var bowl := _rim_mesh()
		var bowl_m := CylinderMesh.new()
		bowl_m.top_radius = 0.62
		bowl_m.bottom_radius = 0.30
		bowl_m.height = 0.55
		bowl_m.radial_segments = 8
		bowl.mesh = bowl_m
		bowl.position.y = 0.70 + h + 0.42
		bowl.material_override = arena._gold_mat
		holder.add_child(bowl)
		arena.stage_root.add_child(holder)
		arena.pillars.append(holder)
		arena._register_far_decor(holder)

		var base_y := bowl.position.y + 0.275
		match arena._stage_mode:
			StageThemes.SKY_ISLANDS:
				_lamp_segment(holder, lamp, base_y + 0.48, 0.42, 0.51, 0.96)
				_lamp_segment(holder, arena._gold_mat, base_y + 1.08, 0.66, 0.20, 0.24)
				continue
			StageThemes.CYBER_TOWER:
				_lamp_segment(holder, lamp, base_y + 0.55, 0.23, 0.23, 1.10)
				_lamp_segment(holder, arena._gem_purple_mat, base_y + 1.25, 0.36, 0.36, 0.14)
				continue
			StageThemes.FROST_CITADEL:
				_lamp_segment(holder, lamp, base_y + 0.64, 0.34, 0.0, 1.28)
				for j in range(6):
					var angle := TAU * j / 6.0
					var petal := _lamp_segment(holder, lamp, base_y + 0.33, 0.22, 0.0, 0.92)
					petal.position += Vector3(sin(angle), 0.0, cos(angle)) * 0.42
					petal.rotation = Vector3(0.76, angle, 0.0)
				continue

		# 暖金跳动火焰光球
		var flame := _rim_mesh()
		var fm := SphereMesh.new()
		fm.radius = 0.36
		fm.height = 0.80
		fm.radial_segments = 8
		fm.rings = 4
		flame.mesh = fm
		flame.position.y = 0.70 + h + 0.88
		flame.material_override = arena._flame_mat
		holder.add_child(flame)
		arena.flames.append(flame)
		arena.flame_phase.append(randf() * TAU)

		# 高柱顶端再加一枚悬浮晶核
		if i % 2 == 0:
			var gem := _rim_mesh()
			var gm := SphereMesh.new()
			gm.radius = 0.42
			gm.height = 1.05
			gm.radial_segments = 6
			gm.rings = 3
			gem.mesh = gm
			gem.position.y = 0.70 + h + 1.85
			gem.material_override = arena._gem_cyan_mat if i % 4 == 0 else arena._gem_purple_mat
			holder.add_child(gem)

		# 向上飘浮的火星/灵光粒子
		var sparks := GPUParticles3D.new()
		sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sparks.amount = 8 if arena._decor_lightweight() else 16
		sparks.lifetime = 1.9
		sparks.randomness = 0.45
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 15.0
		pm.gravity = Vector3(0.0, 0.85, 0.0)
		pm.initial_velocity_min = 0.7
		pm.initial_velocity_max = 1.7
		pm.scale_min = 0.035
		pm.scale_max = 0.09
		pm.color = Color(1.0, 0.68, 0.28)
		sparks.process_material = pm
		sparks.draw_pass_1 = arena._spark_mesh
		sparks.position.y = 0.70 + h + 0.80
		holder.add_child(sparks)

		# 两盏远端火盆暖光（东西对角，克制数量防过曝）
		if i == 0 or i == 8:
			var ol := OmniLight3D.new()
			ol.light_color = Color(1.0, 0.70, 0.38)
			ol.light_energy = 0.85
			ol.omni_range = 10.0
			ol.omni_attenuation = 1.8
			ol.position.y = 0.70 + h + 0.9
			holder.add_child(ol)


# 飘动长条战旗（红/青/白/紫四阵营，顶点着色器波浪）
static func _make_banner_material(color: Color) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 banner_color : source_color = vec4(0.75, 0.18, 0.22, 1.0);
uniform vec4 accent_color : source_color = vec4(0.95, 0.80, 0.45, 1.0);
uniform float u_phase = 0.0;
varying float v_shade;

void vertex() {
	float amp = UV.y * UV.y;
	float w1 = sin(TIME * 1.7 + u_phase + UV.y * 4.5 + UV.x * 2.0);
	float w2 = sin(TIME * 2.9 + u_phase * 1.7 + UV.y * 8.0) * 0.35;
	VERTEX.z += (w1 * 0.28 + w2 * 0.12) * amp;
	VERTEX.x += sin(TIME * 1.1 + u_phase) * 0.06 * amp;
	v_shade = 0.82 + 0.18 * cos(TIME * 1.7 + u_phase + UV.y * 4.5 + UV.x * 2.0);
}

void fragment() {
	float border = step(UV.x, 0.07) + step(0.93, UV.x) + step(0.90, UV.y);
	vec2 c = UV - vec2(0.5, 0.36);
	float sigil = 1.0 - smoothstep(0.0, 0.030, abs(length(c * vec2(1.0, 1.45)) - 0.16));
	vec3 col = banner_color.rgb * v_shade;
	col = mix(col, accent_color.rgb, clamp(border * 0.85 + sigil, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.75;
	EMISSION = accent_color.rgb * sigil * 0.55;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("banner_color", color)
	mat.set_shader_parameter("u_phase", randf() * TAU)
	return mat


static func _spawn_banner(arena: ArenaBuilder, anchor: Vector3, face_ang: float, mat: ShaderMaterial) -> void:
	var b := _rim_mesh()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.35, 4.2)
	qm.subdivide_width = 2 if arena._decor_lightweight() else 4
	qm.subdivide_depth = 6 if arena._decor_lightweight() else 12
	b.mesh = qm
	b.position = anchor + Vector3(0.0, -2.16, 0.0)
	b.rotation.y = face_ang
	b.material_override = mat
	arena.stage_root.add_child(b)
	arena._register_far_decor(b)


static func build_banners(arena: ArenaBuilder) -> void:
	# DeepSeek 红 / Claude 青 / GPT 白 / Gemini 紫
	var faction_cols: Array[Color] = [
		Color(0.72, 0.14, 0.18),
		Color(0.10, 0.52, 0.58),
		Color(0.82, 0.82, 0.86),
		Color(0.42, 0.20, 0.68),
	]
	var mats: Array[ShaderMaterial] = []
	for c in faction_cols:
		mats.append(_make_banner_material(c))

	# 四座牌楼横梁两侧各挂一面（共 8 面）
	var arch_r: float = arena.arena_radius + 5.2
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0
		var tangent := Vector3(-sin(ang), 0.0, cos(ang))
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		for side in [-1.0, 1.0]:
			var anchor: Vector3 = radial * arch_r + tangent * side * 2.1 + Vector3(0.0, 13.0, 0.0) - radial * 1.3
			var mi: int = (i * 2 + (0 if side < 0.0 else 1)) % 4
			_spawn_banner(arena, anchor, -ang + PI * 0.5, mats[mi])

	# 主柱 1/5/9/13 号侧挂战旗（共 4 面，合计 12 面）
	var pr: float = arena.arena_radius + 3.0
	for k in range(4):
		var pi: int = k * 4 + 1
		var ang2: float = TAU * float(pi) / 16.0
		var anchor2 := Vector3(cos(ang2) * (pr - 0.8), 8.6, sin(ang2) * (pr - 0.8))
		_spawn_banner(arena, anchor2, -ang2 + PI * 0.5, mats[k])
