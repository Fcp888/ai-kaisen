extends Node3D
## 竹谷的竹林、月门、浮萤和台体外框。

const DistantRidges = preload("res://scripts/arena/builder/DistantRidges.gd")

var _rng := RandomNumberGenerator.new()
var _batches := {}
var _tints := {}
var _lamp: StandardMaterial3D
var _leaf: StandardMaterial3D
var _reeds: MultiMesh
var _roots: Array[Transform3D] = []
var _frames := MultiMesh.new()
var _frame_count := 0
var _flies := MultiMesh.new()
var _fly_origins: Array[Vector3] = []
var _wind_time := 0.0

func setup(radius: float) -> void:
	_rng.seed = 7314
	_lamp = StageProps._material(Color(0.96, 0.68, 0.28), 0.0, 0.65, 0.55)
	var stone := StageProps._material(Color(0.24, 0.29, 0.23), 0.0, 0.92)
	var stalk := StageProps._material(Color(0.25, 0.48, 0.15), 0.0, 0.69)
	var nodes := StageProps._material(Color(0.51, 0.62, 0.24), 0.0, 0.82)
	var blades := StageProps._material(Color(0.34, 0.59, 0.19), 0.0, 0.82)
	var bark := StageProps._material(Color(0.25, 0.14, 0.08), 0.0, 0.91)
	var pine := StageProps._material(Color(0.09, 0.31, 0.19), 0.0, 0.88)
	var tips := StageProps._material(Color(0.17, 0.41, 0.21), 0.0, 0.86)
	var pool := _lantern_pool()
	for i in range(36):
		var angle := TAU * i / 36.0
		var out := Vector3.RIGHT.rotated(Vector3.UP, angle)
		var root := out * (radius + _rng.randf_range(2.6, 5.0)) - Vector3.UP * 0.6
		if i == 9:
			root.x += 6.0
		for j in range(_rng.randi_range(3, 5)):
			var base := root + out.cross(Vector3.UP) * (j - 2.0) * 0.56 + out * _rng.randf_range(-0.65, 0.65)
			var axis := Basis(Vector3.UP, _rng.randf_range(0, TAU)) * Basis(Vector3.FORWARD, _rng.randf_range(0.02, 0.19))
			var step := _rng.randf_range(0.84, 1.54)
			_put(stalk, base + axis.y * step * 5.0, axis, Vector3(0.13, step * 10.0, 0.13))
			for k in range(1, 11):
				var joint := base + axis.y * step * k
				_put(nodes, joint, axis, Vector3(0.155, 0.085, 0.155))
				if k in [6, 8, 10]:
					var yaw := _rng.randf_range(0, TAU)
					for l in range(7):
						var fan := Basis(Vector3.UP, yaw + l * 0.86) * Basis(Vector3.FORWARD, _rng.randf_range(0.85, 1.98))
						var length := _rng.randf_range(1.0, 2.35)
						_put(blades, joint + fan.y * length * 0.5, fan, Vector3(0.075, length, 0.24), 0.0)
		if i % 2 == 0:
			var foot := out.rotated(Vector3.UP, 0.09) * (radius + 5.2) - Vector3.UP
			var height := _rng.randf_range(7.0, 13.0)
			var trunk := Basis(Vector3.UP, angle + _rng.randf_range(-0.7, 0.7)) * Basis(Vector3.RIGHT, _rng.randf_range(-0.14, 0.14))
			_put(bark, foot + trunk.y * height * 0.48, trunk, Vector3(0.56, height * 0.96, 0.56), 0.42)
			for tier in range(4):
				var crown := foot + trunk.y * height * (0.48 + tier * 0.16)
				var width := height * (0.36 - tier * 0.063)
				for lobe in range(3):
					var plate := trunk * Basis(Vector3.UP, tier * 2.4 + lobe * TAU / 3.0)
					_put(tips if tier >= 2 else pine, crown + plate.x * width * 0.45, plate, Vector3(width, 1.3, width * 0.72), 0.36)
		if i % 3 == 0:
			var foot := out * (radius + 1.0)
			var glow := MeshInstance3D.new()
			glow.mesh = pool
			glow.position = foot + Vector3.UP * 0.03
			glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(glow)
			_put(stone, foot + Vector3.UP * 0.96, Basis.IDENTITY, Vector3(0.31, 1.92, 0.31))
			_put(stone, foot + Vector3.UP * 1.92, Basis.IDENTITY, Vector3(0.76, 0.24, 0.76))
			_put(_lamp, foot + Vector3.UP * 2.52, Basis.IDENTITY, Vector3(0.49, 0.96, 0.49))
			_put(stone, foot + Vector3.UP * 3.27, Basis.IDENTITY, Vector3(0.98, 0.57, 0.98), 0.22)
			_put(stone, foot + Vector3.UP * 3.68, Basis.IDENTITY, Vector3(0.17, 0.32, 0.17))
	_moon_gate(radius, stone)
	_flush()
	_drift(radius)
	var hills := DistantRidges.new()
	hills.setup(radius, false)
	add_child(hills)
	_build_fireflies(radius)
	_build_reeds(radius, blades)

func _frame_bar(wall: Transform3D, x: float, y: float, width: float, height: float, depth: float) -> Transform3D:
	return wall * Transform3D(Basis.from_scale(Vector3(width, height, depth)), Vector3(x, y, 0))

func build_platform_frames(platforms: Array, low_perf: bool) -> void:
	# 直接使用扩场后的台体尺寸。面中央留给抓点，四角留给攀爬导轨。
	var stone: Array[Transform3D] = []
	var timber: Array[Transform3D] = []
	var slats: Array[Transform3D] = []
	for pd in platforms:
		var pos: Vector3 = pd["pos"]
		var size: Vector3 = pd["size"]
		var bottom := -size.y * 0.5 + 0.29
		var top := size.y * 0.5 - 0.37
		var rail := lerpf(bottom, top, 0.38)
		for side in range(4):
			var face := Basis(Vector3.UP, side * PI * 0.5)
			var span := size.x if side % 2 == 0 else size.z
			var radius := (size.z if side % 2 == 0 else size.x) * 0.5
			var wall := Transform3D(face, pos + face.z * radius)
			stone.append(_frame_bar(wall, 0, bottom - 0.12, span - 0.36, 0.24, 0.14))
			timber.append(_frame_bar(wall, 0, top + 0.055, span - 0.36, 0.11, 0.14))
			var inner := 1.25
			var outer := span * 0.5 - 0.26
			var bays := ceili((outer - inner) / 0.85)
			for direction in [-1.0, 1.0]:
				for post in [inner, outer]:
					timber.append(_frame_bar(wall, direction * post, (bottom + top) * 0.5, 0.14, top - bottom, 0.12))
				timber.append(_frame_bar(wall, direction * (inner + outer) * 0.5, rail, outer - inner, 0.09, 0.10))
				for j in range(1, bays):
					var x := lerpf(inner, outer, float(j) / bays)
					slats.append(_frame_bar(wall, direction * x, (rail + top) * 0.5, 0.065, top - rail, 0.07))

	# 一批不投影的静态方条，细格栅排在末尾，切画质只改可见数量。
	var mat := StageProps._material(Color.WHITE, 0.0, 0.82)
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	_tints[mat] = mat.albedo_color
	_frame_count = stone.size() + timber.size()
	var parts := stone + timber + slats
	_frames.transform_format = MultiMesh.TRANSFORM_3D
	_frames.use_colors = true
	_frames.mesh = StageProps._box(Vector3.ONE)
	_frames.instance_count = parts.size()
	for i in range(parts.size()):
		_frames.set_instance_transform(i, parts[i])
		var tint := Color(0.38, 0.46, 0.42) if i < stone.size() else Color(0.50, 0.29, 0.14)
		_frames.set_instance_color(i, tint if i < _frame_count else Color(0.63, 0.43, 0.22))
	set_low_perf(low_perf)
	var frames := MultiMeshInstance3D.new()
	frames.name = "PlatformFrames"
	frames.multimesh = _frames
	frames.material_override = mat
	frames.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(frames)

func set_low_perf(enabled: bool) -> void:
	_frames.visible_instance_count = _frame_count if enabled else -1

func _build_fireflies(radius: float) -> void:
	var mote := SphereMesh.new()
	mote.radius = 0.055
	mote.height = 0.11
	mote.radial_segments = 5
	mote.rings = 2
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.90, 0.86, 0.34)
	_tints[mat] = mat.albedo_color
	mote.material = mat
	_flies.transform_format = MultiMesh.TRANSFORM_3D
	_flies.use_colors = true
	_flies.mesh = mote
	_flies.instance_count = 44
	var rng := RandomNumberGenerator.new()
	rng.seed = 9912
	for i in range(_flies.instance_count):
		var angle := TAU * (i + rng.randf()) / _flies.instance_count
		var pos := Vector3.RIGHT.rotated(Vector3.UP, angle) * (radius + rng.randf_range(1.0, 3.6))
		pos.y = rng.randf_range(0.75, 4.6)
		_fly_origins.append(pos)
	var swarm := MultiMeshInstance3D.new()
	swarm.name = "DuskFireflies"
	swarm.multimesh = _flies
	swarm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(swarm)

func _lantern_pool() -> PlaneMesh:
	var falloff := GradientTexture2D.new()
	falloff.fill = GradientTexture2D.FILL_RADIAL
	falloff.fill_from = Vector2(0.5, 0.5)
	falloff.fill_to = Vector2(1.0, 0.5)
	falloff.gradient = Gradient.new()
	falloff.gradient.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0)])
	falloff.gradient.add_point(0.58, Color(1, 1, 1, 0.24))
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.69, 0.25, 0.17)
	mat.albedo_texture = falloff
	_tints[mat] = mat.albedo_color
	var plane := PlaneMesh.new()
	plane.size = Vector2(4.6, 4.6)
	plane.material = mat
	return plane

func _moon_gate(radius: float, stone: StandardMaterial3D) -> void:
	var center := Vector3(0, 3.45, -(radius + 3.2))
	var arch := TorusMesh.new()
	arch.inner_radius = 3.65
	arch.outer_radius = 4.52
	arch.rings = 64
	arch.ring_segments = 8
	var gate := MeshInstance3D.new()
	gate.name = "MoonGate"
	gate.mesh = arch
	gate.material_override = stone
	gate.position = center
	gate.rotation.x = PI * 0.5
	add_child(gate)
	for side in [-1, 1]:
		var base := Vector3(3.08 * side, 0, center.z)
		_put(stone, base, Basis.IDENTITY, Vector3(1.35, 1.25, 1.05))
		_put(stone, base + Vector3.UP * 0.79, Basis.IDENTITY, Vector3(1.22, 0.36, 0.92), 0.78)

func _build_reeds(radius: float, mat: StandardMaterial3D) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(15):
		var axis := Basis(Vector3.UP, i * 2.4)
		var root := axis.x * _rng.randf_range(0.04, 0.36)
		var tip := root + axis.x * _rng.randf_range(0.1, 0.48) + Vector3.UP * _rng.randf_range(0.32, 0.91)
		var edge := axis.z * 0.055
		for point in [root - edge, tip, root + edge, root + edge, tip, root - edge]:
			st.add_vertex(point)
	st.generate_normals()
	_reeds = MultiMesh.new()
	_reeds.transform_format = MultiMesh.TRANSFORM_3D
	_reeds.mesh = st.commit()
	_reeds.instance_count = 108
	for i in range(_reeds.instance_count):
		var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 108.0)
		var pos := out * (radius + _rng.randf_range(0.1, 1.25))
		var axes := Basis(Vector3.UP, _rng.randf_range(0, TAU)).scaled(Vector3.ONE * _rng.randf_range(0.64, 1.24))
		_roots.append(Transform3D(axes, pos))
	var grass := MultiMeshInstance3D.new()
	grass.multimesh = _reeds
	grass.material_override = mat
	grass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(grass)
	_process(0.0)

func _process(delta: float) -> void:
	_wind_time += delta
	for i in range(_fly_origins.size()):
		var phase := _wind_time * (0.44 + 0.05 * (i % 5)) + i * 2.4
		var pos := _fly_origins[i] + Vector3(0.46 * cos(phase), 0.28 * sin(phase * 1.7), 0.38 * sin(phase))
		var pulse := 0.72 + 0.28 * sin(phase * 2.6)
		var tint := Color(0.72, 1.0, 0.58) if i % 3 == 0 else Color(1.0, 0.84, 0.46)
		_flies.set_instance_color(i, tint.darkened(1.0 - pulse))
		_flies.set_instance_transform(i, Transform3D(Basis.IDENTITY, pos))
	for i in range(_roots.size()):
		var pose := _roots[i]
		pose.basis = pose.basis.rotated(Vector3.FORWARD, 0.13 * sin(_wind_time * 1.48 + pose.origin.x * 0.72))
		_reeds.set_instance_transform(i, pose)

func _put(mat: StandardMaterial3D, pos: Vector3, axes: Basis, size: Vector3, taper: float = 1.0) -> void:
	var key := [mat, taper]
	if not _batches.has(key):
		_batches[key] = {"mat": mat, "taper": taper, "poses": []}
	_batches[key].poses.append(Transform3D(axes * Basis.from_scale(size), pos))

func _flush() -> void:
	for batch in _batches.values():
		var mat: StandardMaterial3D = batch.mat
		_tints[mat] = mat.albedo_color
		var group := MultiMeshInstance3D.new()
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = StageProps._cylinder(batch.taper, 1.0, 1.0, 7)
		multi.instance_count = batch.poses.size()
		for i in range(multi.instance_count):
			multi.set_instance_transform(i, batch.poses[i])
		group.multimesh = multi
		group.material_override = mat
		add_child(group)
	_batches.clear()

func _drift(radius: float = 27.5) -> void:
	var ext_scale: float = (radius / 27.5) if GameState.is_giant_radius(radius) else 1.0
	var leaves := GPUParticles3D.new()
	leaves.amount = 110
	leaves.lifetime = 12.0
	leaves.preprocess = 8.0
	leaves.position.y = 12.0
	leaves.visibility_aabb = AABB(Vector3(-32.0 * ext_scale, -17, -32.0 * ext_scale), Vector3(64.0 * ext_scale, 21, 64.0 * ext_scale))
	var wind := ParticleProcessMaterial.new()
	wind.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	wind.emission_box_extents = Vector3(23.0 * ext_scale, 2, 23.0 * ext_scale)
	wind.direction = Vector3(0.55, -1.0, 0.15)
	wind.spread = 18.0
	wind.initial_velocity_min = 0.85
	wind.initial_velocity_max = 1.35
	wind.gravity = Vector3(0, -0.06, 0)
	wind.angular_velocity_min = -125
	wind.angular_velocity_max = 125
	leaves.process_material = wind
	var blade := StageProps._cylinder(0.0, 0.055, 0.32, 4)
	_leaf = StageProps._material(Color(0.68, 0.94, 0.69, 0.44), 0.0, 0.76)
	blade.material = _leaf
	leaves.draw_pass_1 = blade
	add_child(leaves)

func set_domain_dim(blend: float) -> void:
	for mat in _tints:
		mat.albedo_color = _tints[mat].darkened(blend * 0.78)
	_lamp.emission_energy_multiplier = 0.55 * (1.0 - blend)
	_leaf.albedo_color.a = 0.44 * (1.0 - blend)
