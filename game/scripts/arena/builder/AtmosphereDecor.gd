extends Node3D
## 星海、浮岛和赛博舞台的粒子、天际地标与环场动画。

const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")
const StadiumDecor = preload("res://scripts/arena/builder/StadiumDecor.gd")
const AmbientButterflies: GDScript = preload("res://scripts/arena/builder/AmbientButterflies.gd")

var tint := StandardMaterial3D.new()
var rings: StandardMaterial3D
var elapsed := 0.0
var opacity: float
var orbits: Array[Node3D] = []
var islets: Array[Node3D] = []
var base_heights: Array[float] = []
var landmark_colors := {}
var _atmosphere_mats: Array[ShaderMaterial] = []
var _butterflies: Node3D = null
var _mobile := OS.has_feature("mobile")
var _landmark_scale := 1.0
var _rim_radius := GameState.ARENA_RADIUS

func setup(mode: int, radius: float) -> void:
	_landmark_scale = GameState.get_giant_scale_ratio() if GameState.is_giant_radius(radius) else 1.0
	_rim_radius = radius if GameState.is_giant_radius(radius) else GameState.ARENA_RADIUS
	if mode == StageThemes.BAMBOO_VALLEY:
		name = "BambooAtmosphereDecor"
		set_process(false)
		_mount_butterflies(mode, radius)
		return
	name = ["StarDustDecor", "SkyMistDecor", "CyberRainDecor"][mode]
	set_process(mode != StageThemes.CYBER_TOWER)
	var rain := mode == StageThemes.CYBER_TOWER
	var particles := GPUParticles3D.new()
	particles.amount = (70 if rain else 48) if _mobile else (130 if rain else 90)
	particles.lifetime = 2.6 if rain else 12.0
	particles.preprocess = particles.lifetime
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bounds := Vector3(radius + 14.0, 20.0, radius + 14.0)
	particles.visibility_aabb = AABB(-bounds, bounds * 2.0)

	var drift := ParticleProcessMaterial.new()
	drift.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	drift.gravity = Vector3.ZERO
	drift.scale_min = 0.55
	drift.scale_max = 1.0
	var palette := GradientTexture1D.new()
	palette.gradient = Gradient.new()
	match mode:
		StageThemes.STAR_TEMPLE:
			particles.position.y = 5.0
			drift.emission_box_extents = Vector3(radius, 4.5, radius)
			drift.direction = Vector3(0.8, 0.3, 0.2).normalized()
			drift.spread = 35.0
			drift.initial_velocity_min = 0.14
			drift.initial_velocity_max = 0.32
			palette.gradient.colors = PackedColorArray([Color(0.96, 0.73, 0.32), Color(0.38, 0.9, 0.96)])
			palette.gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
			palette.gradient.set_offset(1, 0.5)
			_build_astrolabe()
		StageThemes.SKY_ISLANDS:
			particles.position.y = 0.5
			drift.emission_box_extents = Vector3(radius + 3, 0.7, radius + 3)
			drift.direction = Vector3.UP
			drift.spread = 16.0
			drift.initial_velocity_min = 0.55
			drift.initial_velocity_max = 0.95
			palette.gradient.colors = PackedColorArray([Color(0.12, 0.85, 0.48), Color(0.65, 0.96, 0.78)])
			_build_lanterns(radius)
			_build_islets()
		StageThemes.CYBER_TOWER:
			_build_billboards()
			_build_scan_windows(_landmark_scale)
			particles.position = Vector3(-3, 14, 0)
			drift.emission_box_extents = Vector3(radius + 4, 1, radius + 4)
			drift.direction = Vector3(0.36, -1.0, 0.12).normalized()
			drift.spread = 2.0
			drift.initial_velocity_min = 6.4
			drift.initial_velocity_max = 7.6
			drift.particle_flag_align_y = true
			palette.gradient.colors = PackedColorArray([Color(0.12, 0.9, 0.96), Color(0.74, 0.36, 0.96)])
	drift.color_initial_ramp = palette
	particles.process_material = drift

	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.025, 0.82, 0.025) if rain else Vector3.ONE * 0.085
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.vertex_color_use_as_albedo = true
	opacity = 0.24 if rain else 0.46
	mesh.material = tint
	particles.draw_pass_1 = mesh
	add_child(particles)
	_build_micro_atmosphere(mode)
	_mount_butterflies(mode, radius)

func _mount_butterflies(mode: int, radius: float) -> void:
	if not AmbientButterflies.can_spawn(mode, _mobile):
		return
	var swarm: Node3D = AmbientButterflies.new()
	swarm.call("setup", mode, radius, _mobile)
	_butterflies = swarm
	add_child(_butterflies)


# 26 栋楼只提交一批朝场内的窗面。纹理坐标表示楼层，扫描头和余辉在同一遍绘制。
func _build_scan_windows(layout_scale: float) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = StadiumDecor.TOWER_COUNT
	for i in range(batch.instance_count):
		var pose := StadiumDecor.tower_pose(i, layout_scale)
		var size := pose.basis.get_scale()
		var face := pose.basis.orthonormalized() * Basis(Vector3.UP, -PI * 0.5)
		var center := pose.origin + face.z * (size.x * 0.5 + 0.035)
		batch.set_instance_transform(i, Transform3D(face * Basis.from_scale(Vector3(size.z, size.y, 1)), center))
		batch.set_instance_custom_data(i, Color(fmod(i * 0.38197, 1.0), float(i % 2), roundf(size.y * 0.62), 1.0))
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform float u_dim = 1.0;
varying vec3 neon;
varying vec3 window_data;
void vertex() {
	float offset = INSTANCE_CUSTOM.x;
	neon = mix(vec3(0.045, 0.58, 0.84), vec3(0.56, 0.095, 0.85), INSTANCE_CUSTOM.y);
	window_data = vec3(fract(TIME * 0.085 + offset) * 1.3 - 0.15, offset, INSTANCE_CUSTOM.z);
}
void fragment() {
	vec2 grid = UV * vec2(7.0, window_data.z);
	vec2 cell = floor(grid);
	vec2 f = abs(fract(grid) - 0.5);
	float lit = step(0.52, fract(dot(cell, vec2(0.319, 0.671)) + window_data.y));
	float panes = (1.0 - smoothstep(0.24, 0.40, f.x)) * (1.0 - smoothstep(0.08, 0.23, f.y));
	float rail = 1.0 - smoothstep(0.007, 0.020, abs(abs(UV.x - 0.5) - 0.43));
	float trail = window_data.x - UV.y;
	float head = 1.0 - smoothstep(0.0, 0.012, abs(trail));
	float echo = smoothstep(-0.01, 0.0, trail) * (1.0 - smoothstep(0.0, 0.12, trail));
	ALBEDO = mix(neon, vec3(0.68, 0.84, 0.97), head * 0.42);
	ALPHA = u_dim * min(0.80, panes * (0.21 * lit + 0.42 * echo) + 0.43 * rail + 0.57 * head);
}
"""
	_add_layer("TowerScanWindows", batch, shader, 0.0)


func _add_layer(label: String, batch: MultiMesh, shader: Shader, margin: float) -> void:
	var layer := MultiMeshInstance3D.new()
	layer.name = label
	layer.multimesh = batch
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layer.extra_cull_margin = margin
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_atmosphere_mats.append(mat)
	layer.material_override = mat
	add_child(layer)


# 每场一批。局部 X 沿圆周，Z 朝外，顶点动画不逐帧回写实例。
func _build_micro_atmosphere(mode: int) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	var shader := Shader.new()
	var rim := _rim_radius
	match mode:
		StageThemes.STAR_TEMPLE:
			var fleck := BoxMesh.new()
			fleck.size = Vector3(0.19, 0.046, 0.048)
			batch.mesh = fleck
			batch.instance_count = 24 if _mobile else 40
			shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform float u_dim = 1.0;
varying float glow;
void vertex() {
	float phase = INSTANCE_CUSTOM.x + TIME * 0.23;
	VERTEX.x *= 1.4 + INSTANCE_CUSTOM.y * 1.5;
	VERTEX.x += 1.15 * sin(phase * 0.5);
	VERTEX.y += 0.42 * sin(phase);
	VERTEX.z += 0.38 * cos(phase);
	glow = (0.48 + 0.18 * cos(phase)) * u_dim;
}
void fragment() {
	ALBEDO = vec3(0.85, 0.47, 0.12);
	EMISSION = vec3(0.16, 0.075, 0.01);
	ALPHA = glow;
}
"""
		StageThemes.SKY_ISLANDS:
			# 一批交错的桥下云尾和岛腰云带。远层略倾斜，战斗低机位也能看到。
			var cloud := PlaneMesh.new()
			cloud.size = Vector2(16.0, 24.0)
			cloud.subdivide_width = 1 if _mobile else 3
			cloud.subdivide_depth = 1
			batch.mesh = cloud
			batch.instance_count = 10 if _mobile else 16
			shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_dim = 1.0;
varying float phase;
varying float warmth;
void vertex() {
	phase = INSTANCE_CUSTOM.x + TIME * 0.12;
	warmth = INSTANCE_CUSTOM.z;
	VERTEX.x += 2.0 * sin(phase);
	VERTEX.y += 0.26 * sin(phase + VERTEX.x * 0.5) - 0.025 * VERTEX.z;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y += 0.10 * sin(6.0 * p.x + phase);
	float veil = 1.0 - smoothstep(0.12, 0.81, dot(p, p));
	ALBEDO = mix(vec3(0.46, 0.72, 0.74), vec3(0.96, 0.79, 0.51), warmth * (0.72 + 0.28 * p.y));
	ALPHA = (0.17 + 0.03 * sin(phase)) * veil * u_dim;
}
"""
		StageThemes.CYBER_TOWER:
			var dash := BoxMesh.new()
			dash.size = Vector3(1.08, 0.085, 0.10)
			batch.mesh = dash
			batch.instance_count = 48 if _mobile else 96
			shader.code = """
shader_type spatial;
render_mode unshaded;
uniform float u_dim = 1.0;
varying vec3 guide;
varying float pulse;
void vertex() {
	guide = mix(vec3(0.03, 0.78, 0.90), vec3(0.90, 0.08, 0.62), INSTANCE_CUSTOM.y) * u_dim;
	pulse = 0.32 + 0.16 * sin(INSTANCE_CUSTOM.x - TIME * 2.1);
}
void fragment() {
	ALBEDO = guide * 0.52;
	EMISSION = guide * pulse;
}
"""
	for i in range(batch.instance_count):
		var angle := TAU * (i + 0.5) / batch.instance_count
		var phase := angle * 4.0
		var r := rim
		var y := 0.49
		var axes := Basis(Vector3.UP, PI * 0.5 - angle)
		var warmth := 0.0
		if mode == StageThemes.STAR_TEMPLE:
			phase = angle * 3.0
			r = (32.0 + 4.6 * (i % 2)) * _landmark_scale
			y = 9.3 + 3.4 * (i % 2) + 1.22 * sin(phase)
		elif mode == StageThemes.SKY_ISLANDS:
			phase = angle * 5.0
			warmth = clampf(0.48 + 0.55 * axes.z.dot(Vector3(0.45, 0, -0.78)), 0.0, 1.0)
			if i % 2 == 0:
				r += 3.5
				y = -1.8 + 0.42 * cos(angle * 6.0)
			else:
				r = 39.0 * _landmark_scale
				y = 9.2 + 1.3 * sin(phase)
				axes = axes * Basis(Vector3.RIGHT, -0.24) * Basis.from_scale(Vector3(1.6, 1, 0.75))
		var pos := Vector3(cos(angle) * r, y, sin(angle) * r)
		batch.set_instance_transform(i, Transform3D(axes, pos))
		batch.set_instance_custom_data(i, Color(phase, float(i % 8 >= 4), warmth, 1.0))

	var label: String = ["StarRibbon", "BridgeClouds", "RailGuides"][mode]
	_add_layer(label, batch, shader, 3.8 if mode != StageThemes.CYBER_TOWER else 0.0)

func _build_lanterns(radius: float) -> void:
	rings = StandardMaterial3D.new()
	rings.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rings.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var hoop := TorusMesh.new()
	hoop.inner_radius = 0.49
	hoop.outer_radius = 0.55
	hoop.rings = 16 if _mobile else 24
	hoop.ring_segments = 4
	hoop.material = rings
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = hoop
	batch.instance_count = 12
	for i in range(batch.instance_count):
		var angle := TAU * (i + 0.5) / batch.instance_count
		var pos := Vector3(cos(angle), 0, sin(angle)) * (radius + 3.5)
		pos.y = 3.8 + sin(angle * 3.0)
		batch.set_instance_transform(i, Transform3D(Basis.IDENTITY, pos))
	var lanterns := MultiMeshInstance3D.new()
	lanterns.name = "LanternRings"
	lanterns.multimesh = batch
	lanterns.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lanterns)

func _landmark_material(color: Color, energy := 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.albedo_color = color * Color(0.24, 0.24, 0.24) if energy > 0.0 else color
	mat.emission_enabled = energy > 0.0
	mat.emission = color
	mat.emission_energy_multiplier = energy
	landmark_colors[mat] = color
	return mat

func _bars(parent: Node3D, mat: StandardMaterial3D, parts: Array[Transform3D]) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = BoxMesh.new()
	batch.instance_count = parts.size()
	for i in parts.size():
		batch.set_instance_transform(i, parts[i])
	var bars := MultiMeshInstance3D.new()
	bars.multimesh = batch
	bars.material_override = mat
	bars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(bars)

func _build_astrolabe() -> void:
	var slate := _landmark_material(Color(0.17, 0.19, 0.29))
	var gold := _landmark_material(Color(1.0, 0.68, 0.25), 0.42)
	var cyan := _landmark_material(Color(0.18, 0.84, 0.96), 0.36)
	for i in 2:
		var orbit := Node3D.new()
		orbit.name = "Astrolabe%d" % i
		orbit.position.y = 10.1 + i * 3.8
		orbit.rotation.z = 0.043 if i == 0 else -0.04
		add_child(orbit)
		orbits.append(orbit)
		var radius := (33.0 + i * 5.0) * _landmark_scale
		var segments := 96 if _mobile else 144
		var step := TAU / segments
		var chord := 2.0 * radius * tan(step * 0.5)
		var stones: Array[Transform3D] = []
		var trim: Array[Transform3D] = []
		var marks: Array[Transform3D] = []
		for j in range(segments):
			# 两档精度仍保留五个不等长的刻字区间。
			var mark := floori(j * 144.0 / segments)
			if mark % 29 >= 19 + floori(mark / 29.0) % 5:
				continue
			var frame := Basis(Vector3.UP, step * (j + i * 11))
			var center := frame.z * radius
			stones.append(Transform3D(frame * Basis.from_scale(Vector3(chord * 0.97, 0.48, 0.58)), center))
			trim.append(Transform3D(frame * Basis.from_scale(Vector3(chord, 0.09, 0.65)), center + Vector3.UP * 0.26))
			var major := j % 5 == 0
			var tick := Vector3(0.42, 0.94, 0.12) if major else Vector3(0.09, 0.23, 0.1)
			var face := frame * Basis(Vector3.BACK, PI / 4.0) if major else frame
			marks.append(Transform3D(face * Basis.from_scale(tick), center - frame.z * 0.34))
		_bars(orbit, slate, stones)
		_bars(orbit, gold, trim)
		_bars(orbit, cyan if i == 0 else gold, marks)

func _piece(parent: Node3D, mesh: Mesh, mat: StandardMaterial3D, offset: Vector3, size: Vector3) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = mat
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.position = offset
	part.scale = size
	parent.add_child(part)

func _build_islets() -> void:
	var rock := _landmark_material(Color(0.12, 0.29, 0.32))
	var jade := _landmark_material(Color(0.23, 0.59, 0.46))
	var sunlit := _landmark_material(Color(0.56, 0.69, 0.44), 0.46)
	var amber := _landmark_material(Color(1.0, 0.64, 0.24), 0.8)
	var cliff := CylinderMesh.new()
	cliff.radial_segments = 7
	cliff.top_radius = 1.0
	cliff.bottom_radius = 0.12
	cliff.height = 1.0
	var dot_mesh := SphereMesh.new()
	dot_mesh.radial_segments = 6
	dot_mesh.rings = 2
	for i in 6:
		var island := Node3D.new()
		island.name = "JadeIslet%d" % i
		var angle := i * TAU / 6.0 + 0.27 + sin(i * 2.0) * 0.15
		island.rotation.y = angle
		island.position = island.basis.z * ((37.0 + (i * 7) % 11) * _landmark_scale)
		# 最高排看台约 7m，仙岛的上沿和两侧浮石要露出天际线。
		island.position.y = 10.6 + (i * 5) % 9
		base_heights.append(island.position.y)
		add_child(island)
		islets.append(island)
		var width := (2.8 + (i * 3) % 5 * 0.52) * sqrt(_landmark_scale)
		var depth := 4.5 + (i * 4) % 7
		_piece(island, cliff, rock, Vector3.DOWN * depth * 0.5, Vector3(width, depth, width * 0.74))
		_piece(island, cliff, sunlit, Vector3.ZERO, Vector3(width * 1.1, 0.72, width * 0.82))
		for side: float in [-1.0, 1.0]:
			var h: float = depth * (0.46 + side * 0.12)
			var ledge := Vector3(width * side * (1.5 if side > 0.0 else 0.80), -0.65 - side * 1.12, -0.54)
			_piece(island, cliff, rock, ledge + Vector3.DOWN * h * 0.5, Vector3(width * 0.48, h, 1.45))
			_piece(island, cliff, jade, ledge, Vector3(width * 0.54, 0.64, 1.62))
			if not _mobile:
				_piece(island, dot_mesh, amber, ledge + Vector3(0, 0.69, -1.1), Vector3(0.28, 0.38, 0.28))
		_piece(island, dot_mesh, amber, Vector3(0, 0.85, -width * 0.62), Vector3(0.38, 0.5, 0.38))

func _build_billboards() -> void:
	var cyan := _landmark_material(Color(0.04, 0.88, 1.0), 0.5)
	var pink := _landmark_material(Color(1.0, 0.09, 0.63), 0.48)
	for i in 3:
		var sign := Node3D.new()
		sign.name = "HoloRing%d" % i
		sign.rotation.y = PI + i * TAU / 3.0
		sign.position = sign.basis.z * ((35.0 + i * 3.0) * _landmark_scale)
		sign.position.y = 12.4 + i * 0.6
		add_child(sign)
		var rim: Array[Transform3D] = []
		var arrows: Array[Transform3D] = []
		for j in 32:
			var frame := Basis(Vector3.BACK, TAU * j / 32.0)
			rim.append(Transform3D(frame * Basis.from_scale(Vector3(0.61, 0.105, 0.1)), frame.y * 3.0))
			if j % 8 == 0:
				for side in [-1.0, 1.0]:
					var arm := frame * Basis(Vector3.BACK, side * 0.72)
					arrows.append(Transform3D(arm * Basis.from_scale(Vector3(0.94, 0.16, 0.12)), frame * Vector3(side * 0.33, 2.32, 0)))
		_bars(sign, pink if i == 1 else cyan, rim)
		_bars(sign, cyan if i == 1 else pink, arrows)

func _process(delta: float) -> void:
	elapsed += delta
	for i in orbits.size():
		orbits[i].rotate_y(delta * (0.019 if i == 0 else -0.013))
	if rings != null:
		position.y = 0.32 * sin(elapsed * 0.8)
		for i in islets.size():
			islets[i].position.y = base_heights[i] + 0.46 * sin(elapsed * 0.37 + i * 2.4)

func set_domain_dim(blend: float) -> void:
	var dim := lerpf(1.0, 0.1, blend)
	for mat in _atmosphere_mats:
		mat.set_shader_parameter("u_dim", dim)
	if _butterflies != null and is_instance_valid(_butterflies):
		_butterflies.call("set_domain_dim", dim)
	for mat: StandardMaterial3D in landmark_colors:
		var base: Color = landmark_colors[mat]
		var faded := base * Color(dim, dim, dim)
		mat.albedo_color = faded * Color(0.24, 0.24, 0.24) if mat.emission_enabled else faded
		if mat.emission_enabled:
			mat.emission = faded
	tint.albedo_color = Color(0.96, 0.96, 0.96, opacity * dim)
	if rings != null:
		rings.albedo_color = Color(0.32, 0.96, 0.71, 0.36 * dim)
