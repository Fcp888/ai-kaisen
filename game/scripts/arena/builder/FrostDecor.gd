extends Node3D
## 冰城的悬剑、符环、冰崖与风雪。

const DistantRidges = preload("res://scripts/arena/builder/DistantRidges.gd")
const CrystalClusterFx: GDScript = preload("res://scripts/arena/builder/CrystalClusterFx.gd")

var swords: Array[MeshInstance3D] = []
var rings: Array[MeshInstance3D] = []
var rune_mat := StandardMaterial3D.new()
var _crystals: MultiMesh
var _seeds: Array[Vector3] = []
var ice := StandardMaterial3D.new()
var sword_mat: StandardMaterial3D
var snow := StandardMaterial3D.new()
var elapsed := 0.0
var _crystal_clusters: Node3D = null

func setup(radius: float) -> void:
	ice.vertex_color_use_as_albedo = true
	ice.roughness = 0.38
	ice.metallic_specular = 0.26
	ice.emission_enabled = true
	ice.emission = Color(0.09, 0.48, 0.51)
	ice.emission_operator = BaseMaterial3D.EMISSION_OP_MULTIPLY
	sword_mat = ice.duplicate() as StandardMaterial3D
	sword_mat.emission = Color(0.18, 0.84, 1.0)
	sword_mat.emission_energy_multiplier = 0.45
	var blade := _sword_mesh()
	var glyphs := _rune_mesh()
	rune_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rune_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rune_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	rune_mat.albedo_color = Color(0.58, 0.89, 0.97, 0.66)
	rune_mat.emission_enabled = true
	rune_mat.emission = Color(0.27, 0.67, 0.82)
	rune_mat.emission_energy_multiplier = 0.38
	for i in range(8):
		var angle := TAU * (i + 0.5) / 8.0
		var sword := _instance(blade, "Sword%d" % i)
		sword.material_override = sword_mat
		sword.position = Vector3(sin(angle), 0, cos(angle)) * (radius + 5.0 + 3.0 * (i % 2))
		sword.rotation.y = angle
		sword.scale = Vector3.ONE * (1.0 + 0.18 * (i % 2))
		swords.append(sword)
		var ring := _instance(glyphs, "RuneRing%d" % i)
		ring.material_override = rune_mat
		ring.scale = sword.scale
		rings.append(ring)
	_build_crystals(radius)
	_build_cliffs(radius)
	var peaks := DistantRidges.new()
	peaks.setup(radius, true)
	add_child(peaks)
	_build_frost_band(radius)
	_build_snow(radius)
	var clusters: Node3D = CrystalClusterFx.new() as Node3D
	if clusters != null and bool(clusters.call("setup", radius, OS.has_feature("mobile"))):
		_crystal_clusters = clusters
		add_child(_crystal_clusters)
	elif clusters != null:
		clusters.queue_free()
	_process(0.0)

func _instance(mesh: Mesh, label: String) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = label
	part.mesh = mesh
	part.material_override = ice
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(part)
	return part

# 菱形截面保留剑脊和两侧不同的切面色。
func _sword_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	var jade := Color(0.16, 0.74, 0.94)
	var edge := Color(0.58, 0.94, 1.0)
	var grip := Color(0.035, 0.075, 0.135)
	# 高度、半宽、半厚
	var sections: Array[Vector3] = [
		Vector3(0, 0, 0), Vector3(3.4, 0.67, 0.31), Vector3(12, 0.93, 0.46),
		Vector3(12.5, 3.0, 0.52), Vector3(13.1, 0.48, 0.42),
		Vector3(13.4, 0.26, 0.26), Vector3(16, 0.26, 0.26),
		Vector3(16.6, 0.62, 0.45), Vector3(17.7, 0, 0)]
	var colors := [edge, jade, grip, grip, jade, grip, jade, edge]
	var axes := [Vector3.RIGHT, Vector3.BACK, Vector3.LEFT, Vector3.FORWARD]
	for j in range(sections.size() - 1):
		for k in range(4):
			var tint: Color = colors[j]
			st.set_color(tint.darkened(0.28 if k % 2 else 0.0))
			var a: Vector3 = axes[k]
			var b: Vector3 = axes[(k + 1) % 4]
			var lo := sections[j]
			var hi := sections[j + 1]
			var bottom := Vector3.UP * lo.x
			var top := Vector3.UP * hi.x
			var lower := Vector3(lo.y, 0, lo.z)
			var upper := Vector3(hi.y, 0, hi.z)
			if lo.y > 0:
				st.add_vertex(bottom + a * lower)
				st.add_vertex(bottom + b * lower)
				st.add_vertex(top + a * upper)
			if hi.y > 0:
				st.add_vertex(top + a * upper)
				st.add_vertex(bottom + b * lower)
				st.add_vertex(top + b * upper)
	st.generate_normals()
	return st.commit()

func _stroke(st: SurfaceTool, a: Vector3, b: Vector3, width: float) -> void:
	var edge := (b - a).cross(Vector3.UP).normalized() * width * 0.5
	for point in [a - edge, a + edge, b + edge, b + edge, b - edge, a - edge]:
		st.add_vertex(point)

func _rune_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(96):
		var a := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 96.0)
		var b := Vector3.RIGHT.rotated(Vector3.UP, TAU * (i + 1) / 96.0)
		_stroke(st, a * 2.16, b * 2.16, 0.055)
		if i % 8 < 6:
			_stroke(st, a * 1.52, b * 1.52, 0.04)
		if i % 8 == 0:
			var mid := a * 1.84
			var wing := a.cross(Vector3.UP) * 0.14
			for side in [mid + wing, mid - wing]:
				_stroke(st, a * 1.61, side, 0.055)
				_stroke(st, side, a * 2.07, 0.055)
		elif i % 2 == 0:
			_stroke(st, a * 1.83, a * 2.01, 0.045)
	return st.commit()

func _build_crystals(radius: float) -> void:
	var gem := SphereMesh.new()
	gem.radial_segments = 4
	gem.rings = 1
	gem.radius = 0.072
	gem.height = 0.31
	_crystals = MultiMesh.new()
	_crystals.transform_format = MultiMesh.TRANSFORM_3D
	_crystals.mesh = gem
	_crystals.instance_count = 48
	for i in range(_crystals.instance_count):
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4)
		_seeds.append(out * (radius - 1.0) * sqrt((i + 0.5) / _crystals.instance_count))
	var gems := MultiMeshInstance3D.new()
	gems.name = "DriftingDiamonds"
	gems.multimesh = _crystals
	gems.material_override = rune_mat
	gems.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gems)

func _build_cliffs(radius: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	# 冰檐与深色岩壁共用一个网格。
	var profile := [Vector2(1, -1.3), Vector2(3, -2), Vector2(-2, -10),
		Vector2(1, -11), Vector2(-5, -23), Vector2(-2, -24), Vector2(-13, -50)]
	for i in range(64):
		var a := TAU * i / 64.0
		var b := TAU * (i + 1) / 64.0
		for j in range(profile.size() - 1):
			var tint := Color(0.62, 0.86, 0.93) if j % 2 == 0 else Color(0.16, 0.37, 0.53)
			st.set_color(tint.darkened(0.18 + 0.16 * sin(i * 13.7)))
			var p := _cliff_point(radius, a, profile[j])
			var q := _cliff_point(radius, b, profile[j])
			var u := _cliff_point(radius, a, profile[j + 1])
			var v := _cliff_point(radius, b, profile[j + 1])
			for point in [p, u, q, q, u, v]:
				st.add_vertex(point)
	st.generate_normals()
	_instance(st.commit(), "GlacialCliffs")

func _cliff_point(radius: float, angle: float, section: Vector2) -> Vector3:
	var ridge := sin(19 * angle) + 0.5 * cos(27 * angle)
	var r := radius + section.x + ridge * minf(1.4, -section.y * 0.14)
	return Vector3(cos(angle) * r, section.y * (1.0 + ridge * 0.09), sin(angle) * r)

func _build_frost_band(radius: float) -> void:
	var band := CylinderMesh.new()
	band.radial_segments = 96
	band.top_radius = radius + 2.6
	band.bottom_radius = band.top_radius
	band.cap_top = false
	band.cap_bottom = false
	band.height = 1.0
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never;
varying vec3 local_pos;
void vertex() {
	local_pos = VERTEX;
}
void fragment() {
	float a = atan(local_pos.z, local_pos.x);
	float wave = sin(7.0 * a - TIME * 0.23);
	float ripple = sin(13.0 * a + TIME * 0.17);
	float y = local_pos.y - 0.06 * wave - 0.035 * ripple;
	ALBEDO = vec3(0.15, 0.26, 0.39);
	ALPHA = (0.11 + 0.02 * wave + 0.01 * ripple) * (1.0 - smoothstep(0.04, 0.40, abs(y)));
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var mist := _instance(band, "FrostMist")
	mist.material_override = mat
	mist.position.y = -0.1

func _build_snow(radius: float) -> void:
	var flakes := GPUParticles3D.new()
	flakes.name = "Snowfall"
	flakes.amount = 140
	flakes.lifetime = 8.0
	flakes.preprocess = flakes.lifetime
	flakes.position = Vector3(-2.4, 10, -1.2)
	var extent := Vector3(radius + 6, 14, radius + 6)
	flakes.visibility_aabb = AABB(-extent, extent * 2)
	flakes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var drift := ParticleProcessMaterial.new()
	drift.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	drift.emission_box_extents = Vector3(radius, 0.3, radius)
	drift.direction = Vector3(0.6, -1.4, 0.3).normalized()
	drift.spread = 5.0
	drift.gravity = Vector3.ZERO
	drift.initial_velocity_min = 1.55
	drift.initial_velocity_max = 1.75
	drift.scale_min = 0.45
	drift.scale_max = 1.0
	flakes.process_material = drift
	snow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	snow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	snow.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	var flake := QuadMesh.new()
	flake.size = Vector2(0.065, 0.08)
	flake.material = snow
	flakes.draw_pass_1 = flake
	add_child(flakes)

func set_domain_dim(blend: float) -> void:
	var dim := lerpf(1.0, 0.10, blend)
	ice.albedo_color = Color(0.96, 0.96, 0.96) * dim
	ice.emission_energy_multiplier = 0.64 * dim
	sword_mat.albedo_color = ice.albedo_color
	sword_mat.emission_energy_multiplier = 0.45 * dim
	snow.albedo_color = Color(0.86, 0.94, 0.96, 0.38 * dim)
	if _crystal_clusters != null and is_instance_valid(_crystal_clusters):
		_crystal_clusters.call("set_domain_dim", blend)


func set_low_perf(enabled: bool) -> void:
	if _crystal_clusters != null and is_instance_valid(_crystal_clusters):
		_crystal_clusters.call("set_low_perf", enabled)

func _process(delta: float) -> void:
	elapsed += delta
	for i in range(swords.size()):
		var phase := elapsed * 0.56 + i * 2.4
		swords[i].position.y = 3.8 + 0.48 * sin(phase)
		swords[i].rotation.z = 0.055 * cos(phase * 0.83)
		rings[i].position = swords[i].position - Vector3.UP * 0.62
		rings[i].rotation.y = i * 0.37 + elapsed * (0.24 if i % 2 else -0.24)
	for i in range(_seeds.size()):
		var drift := elapsed * 0.42 + i * 1.73
		var pos := _seeds[i] + Vector3(0.68 * cos(drift), 0.76 + 0.46 * sin(drift * 1.7), 0.48 * sin(drift))
		var pulse := 0.54 + 0.46 * sin(elapsed * 2.2 + i * 3.83)
		var axes := Basis(Vector3.UP, drift * 2.0).scaled(Vector3.ONE * pulse)
		_crystals.set_instance_transform(i, Transform3D(axes, pos))
