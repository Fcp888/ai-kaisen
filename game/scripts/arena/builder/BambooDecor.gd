extends Node3D
## 竹谷的竹林、月门、浮萤和台体外框。

const DistantRidges = preload("res://scripts/arena/builder/DistantRidges.gd")
const StageFoliageFx: GDScript = preload("res://scripts/arena/builder/StageFoliageFx.gd")
const FlowerFieldFx: GDScript = preload("res://scripts/arena/builder/FlowerFieldFx.gd")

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
var _hills := DistantRidges.new()
var _rays := MultiMesh.new()
var _ray_mat := ShaderMaterial.new()
var _lightweight := OS.has_feature("mobile")
var _wind_foliage: Node3D = null
var _flower_field: RefCounted = null

func setup(radius: float) -> void:
	_rng.seed = 7314
	_lamp = StageProps._material(Color(0.96, 0.68, 0.28), 0.0, 0.65, 0.55)
	var stone := StageProps._material(Color(0.24, 0.29, 0.23), 0.0, 0.92)
	var stalk := StageProps._material(Color(0.21, 0.41, 0.22), 0.0, 0.69)
	var nodes := StageProps._material(Color(0.44, 0.56, 0.29), 0.0, 0.82)
	var blades := StageProps._material(Color(0.39, 0.62, 0.27), 0.0, 0.82)
	blades.vertex_color_use_as_albedo = true
	blades.cull_mode = BaseMaterial3D.CULL_DISABLED
	var bark := StageProps._material(Color(0.25, 0.14, 0.08), 0.0, 0.91)
	var pine := StageProps._material(Color(0.09, 0.31, 0.19), 0.0, 0.88)
	var tips := StageProps._material(Color(0.17, 0.41, 0.21), 0.0, 0.86)
	var pools := MultiMesh.new()
	pools.transform_format = MultiMesh.TRANSFORM_3D
	pools.mesh = _lantern_pool()
	pools.instance_count = 12
	var pool_index := 0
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
				if not _lightweight or k % 2 == 0:
					_put(nodes, joint, axis, Vector3(0.155, 0.085, 0.155))
				if k in [6, 8, 10]:
					var yaw := _rng.randf_range(0, TAU)
					for l in range(7):
						var fan := Basis(Vector3.UP, yaw + l * 0.86) * Basis(Vector3.FORWARD, _rng.randf_range(0.85, 1.98))
						var length := _rng.randf_range(1.0, 2.35)
						# 保持两档使用相同随机序列，低配只减少上传叶片。
						if not _lightweight or l % 2 == 0:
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
			pools.set_instance_transform(pool_index, Transform3D(Basis.IDENTITY, foot + Vector3.UP * 0.03))
			pool_index += 1
			_put(stone, foot + Vector3.UP * 0.96, Basis.IDENTITY, Vector3(0.31, 1.92, 0.31))
			_put(stone, foot + Vector3.UP * 1.92, Basis.IDENTITY, Vector3(0.76, 0.24, 0.76))
			_put(_lamp, foot + Vector3.UP * 2.52, Basis.IDENTITY, Vector3(0.49, 0.96, 0.49))
			_put(stone, foot + Vector3.UP * 3.27, Basis.IDENTITY, Vector3(0.98, 0.57, 0.98), 0.22)
			_put(stone, foot + Vector3.UP * 3.68, Basis.IDENTITY, Vector3(0.17, 0.32, 0.17))
	var glow := MultiMeshInstance3D.new()
	glow.name = "LanternPools"
	glow.multimesh = pools
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	_moon_gate(radius, stone)
	_flush()
	_drift(radius)
	_hills.setup(radius, false)
	add_child(_hills)
	_build_morning_rays(radius)
	_build_fireflies(radius)
	_build_reeds(radius, blades)
	var foliage: Node3D = StageFoliageFx.new() as Node3D
	if foliage != null and bool(foliage.call("setup", radius, _lightweight)):
		_wind_foliage = foliage
		add_child(_wind_foliage)
	elif foliage != null:
		foliage.queue_free()
	_flower_field = FlowerFieldFx.new() as RefCounted
	if _flower_field != null and not bool(_flower_field.call("attach", self, radius, _lightweight)):
		_flower_field = null


# 掠过外圈竹梢的斜光，局部 X 沿切线，始终在场界外。透明度在四条边上收零。
func _build_morning_rays(radius: float) -> void:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled;
uniform float u_dim = 1.0;
varying float strength;
void vertex() {
	float sway = sin(TIME * 0.21 + INSTANCE_CUSTOM.x);
	VERTEX.x *= 1.32 - VERTEX.y * 0.68;
	VERTEX.x += VERTEX.y * 1.55 + 0.07 * sway;
	strength = (0.075 + 0.012 * sway) * INSTANCE_CUSTOM.y * u_dim;
}
void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float edge = 1.0 - smoothstep(0.04, 1.0, p.x);
	ALBEDO = mix(vec3(0.96, 0.76, 0.35), vec3(0.74, 0.82, 0.50), UV.y);
	ALPHA = strength * edge * (1.0 - smoothstep(0.18, 1.0, p.y));
}
"""
	_ray_mat.shader = shader
	_rays.transform_format = MultiMesh.TRANSFORM_3D
	_rays.use_custom_data = true
	_rays.mesh = QuadMesh.new()
	_rays.instance_count = 10
	for i in range(_rays.instance_count):
		var angle := TAU * i / _rays.instance_count + 0.16 * sin(i * 1.8)
		var face := Basis(Vector3.UP, angle)
		var near_sun := face.z.dot(Vector3(-0.48, 0.0, -0.82))
		var pos := face.z * (radius + 3.7 + sin(i * 4.6)) + Vector3.UP * (8.8 + cos(angle * 3.0))
		var axes := face * Basis.from_scale(Vector3(1.35 + 0.55 * cos(i * 4.2), 12.5, 1))
		_rays.set_instance_transform(i, Transform3D(axes, pos))
		_rays.set_instance_custom_data(i, Color(angle, 0.65 + near_sun * 0.35, 0, 1))
	var rays := MultiMeshInstance3D.new()
	rays.name = "MorningRays"
	rays.multimesh = _rays
	rays.material_override = _ray_mat
	rays.extra_cull_margin = 3.0
	rays.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(rays)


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
	_lightweight = enabled or OS.has_feature("mobile")
	_frames.visible_instance_count = _frame_count if _lightweight else -1
	_rays.visible_instance_count = 0 if _lightweight else -1
	_flies.visible_instance_count = 22 if _lightweight else -1
	_reeds.visible_instance_count = 54 if _lightweight else -1
	if _wind_foliage != null and is_instance_valid(_wind_foliage):
		_wind_foliage.call("set_low_perf", _lightweight)
	if _flower_field != null:
		_flower_field.call("set_low_perf", _lightweight)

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
		var angle := TAU * (i * 2 + (1 if i >= 22 else 0) + rng.randf()) / _flies.instance_count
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
	gate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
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
	for i in range(8 if _lightweight else 15):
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
		var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i * 2 + (1 if i >= 54 else 0)) / 108.0)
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
	for i in range(22 if _lightweight else _fly_origins.size()):
		var phase := _wind_time * (0.44 + 0.05 * (i % 5)) + i * 2.4
		var pos := _fly_origins[i] + Vector3(0.46 * cos(phase), 0.28 * sin(phase * 1.7), 0.38 * sin(phase))
		var pulse := 0.72 + 0.28 * sin(phase * 2.6)
		var tint := Color(0.72, 1.0, 0.58) if i % 3 == 0 else Color(1.0, 0.84, 0.46)
		_flies.set_instance_color(i, tint.darkened(1.0 - pulse))
		_flies.set_instance_transform(i, Transform3D(Basis.IDENTITY, pos))
	for i in range(54 if _lightweight else _roots.size()):
		var pose := _roots[i]
		pose.basis = pose.basis.rotated(Vector3.FORWARD, 0.13 * sin(_wind_time * 1.48 + pose.origin.x * 0.72))
		_reeds.set_instance_transform(i, pose)

func _put(mat: StandardMaterial3D, pos: Vector3, axes: Basis, size: Vector3, taper: float = 1.0) -> void:
	var key := [mat, taper]
	if not _batches.has(key):
		_batches[key] = {"mat": mat, "taper": taper, "poses": []}
	_batches[key].poses.append(Transform3D(axes * Basis.from_scale(size), pos))

# 竹叶沿中脊折成四个三角面，叶尖染暖，替代每片带底盖的七棱锥。
func _blade_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var mid := Vector3(0.68, -0.16, 0)
	for side: float in [-1.0, 1.0]:
		var wing := Vector3(0, -0.18, side * 0.80)
		st.set_color(Color(0.34, 0.54, 0.47))
		st.add_vertex(Vector3.DOWN * 0.5)
		st.set_color(Color(0.67, 0.86, 0.62))
		for point: Vector3 in [wing, mid, mid, wing]:
			st.add_vertex(point)
		st.set_color(Color(1.0, 0.96, 0.58))
		st.add_vertex(Vector3.UP * 0.5)
	st.generate_normals()
	return st.commit()


func _flush() -> void:
	for batch: Dictionary in _batches.values():
		var mat: StandardMaterial3D = batch.mat
		var taper: float = batch.taper
		_tints[mat] = mat.albedo_color
		var group := MultiMeshInstance3D.new()
		var multi := MultiMesh.new()
		multi.transform_format = MultiMesh.TRANSFORM_3D
		multi.mesh = _blade_mesh() if is_zero_approx(taper) else StageProps._cylinder(taper, 1.0, 1.0, 5 if _lightweight else 7)
		multi.instance_count = batch.poses.size()
		for i in range(multi.instance_count):
			multi.set_instance_transform(i, batch.poses[i])
		group.multimesh = multi
		group.material_override = mat
		group.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(group)
	_batches.clear()

func _drift(radius: float = 27.5) -> void:
	var ext_scale: float = (radius / 27.5) if GameState.is_giant_radius(radius) else 1.0
	var leaves := GPUParticles3D.new()
	leaves.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	leaves.amount = 48 if _lightweight else 96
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
	_hills.set_domain_dim(blend)
	_ray_mat.set_shader_parameter("u_dim", lerpf(1.0, 0.1, blend))
	for mat in _tints:
		mat.albedo_color = _tints[mat].darkened(blend * 0.78)
	_lamp.emission_energy_multiplier = 0.55 * (1.0 - blend)
	_leaf.albedo_color.a = 0.44 * (1.0 - blend)
	if _wind_foliage != null and is_instance_valid(_wind_foliage):
		_wind_foliage.call("set_domain_dim", blend)
	if _flower_field != null:
		_flower_field.call("set_domain_dim", blend)
