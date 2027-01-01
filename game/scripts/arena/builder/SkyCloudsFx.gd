extends RefCounted
## 舞台外环与台基下方纯程序化云海层（参考 gdq3d:Clouds2DDemo, MIT）。
## 零外部贴图、零 Timer/Tween，无头/低配/移动端自动跳过（0 GPU 开销）。

const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")
const CLOUD_SHADER: Shader = preload("res://shaders/sky_clouds.gdshader")

const NODE_NAME: String = "SkyCloudsFx"
const MAIN_LAYER_NAME: String = "CloudSeaMain"
const DEEP_LAYER_NAME: String = "CloudSeaDeep"
const MAIN_LAYER_Y: float = -6.5
const DEEP_LAYER_Y: float = -11.5


static func can_spawn(arena: ArenaBuilder) -> bool:
	if DisplayServer.get_name() == "headless":
		return false
	if OS.has_feature("mobile"):
		return false
	if arena != null and arena._decor_lightweight():
		return false
	return true


static func sync_stage(arena: ArenaBuilder, stage_mode: int) -> void:
	if arena == null:
		return
	var root: Node3D = arena.get_node_or_null(NODE_NAME) as Node3D
	if not can_spawn(arena):
		if root != null:
			root.visible = false
		return

	if root == null:
		root = _create_cloud_layers(arena)
	root.visible = true

	var span: float = maxf(arena.arena_radius * 8.5, 220.0)
	var preset: Dictionary = _theme_preset(stage_mode)
	var cloud_col: Color = preset["cloud"] as Color
	var tint_col: Color = preset["tint"] as Color
	var spd: float = float(preset["speed"])
	var opa: float = float(preset["opacity"])

	_apply_layer(root.get_node_or_null(MAIN_LAYER_NAME) as MeshInstance3D, span, cloud_col, tint_col, spd, opa)
	_apply_layer(
		root.get_node_or_null(DEEP_LAYER_NAME) as MeshInstance3D,
		span * 1.15,
		cloud_col.lerp(tint_col, 0.28),
		tint_col.darkened(0.14),
		spd * 0.65,
		opa * 0.72
	)


static func set_domain_dim(arena: ArenaBuilder, blend: float) -> void:
	if arena == null:
		return
	var root: Node3D = arena.get_node_or_null(NODE_NAME) as Node3D
	if root == null:
		return
	var dim: float = lerpf(1.0, 0.14, clampf(blend, 0.0, 1.0))
	for child: Node in root.get_children():
		var mi: MeshInstance3D = child as MeshInstance3D
		if mi == null:
			continue
		var mat: ShaderMaterial = mi.material_override as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("u_dim", dim)


static func _create_cloud_layers(arena: ArenaBuilder) -> Node3D:
	var root: Node3D = Node3D.new()
	root.name = NODE_NAME

	var main_mi: MeshInstance3D = _make_layer_mesh(MAIN_LAYER_NAME, MAIN_LAYER_Y, 5.2, 0.15, 0.34, 0.0)
	var deep_mi: MeshInstance3D = _make_layer_mesh(DEEP_LAYER_NAME, DEEP_LAYER_Y, 3.8, 0.10, 0.28, 0.55)
	root.add_child(main_mi)
	root.add_child(deep_mi)

	arena.add_child(root)
	return root


static func _make_layer_mesh(
	layer_name: String,
	y_pos: float,
	scale_val: float,
	inner_start: float,
	inner_end: float,
	yaw_rad: float
) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = layer_name
	mi.position = Vector3(0.0, y_pos, 0.0)
	mi.rotation.y = yaw_rad
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 24.0

	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2(220.0, 220.0)
	plane.subdivide_width = 1
	plane.subdivide_depth = 1
	mi.mesh = plane

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = CLOUD_SHADER
	mat.set_shader_parameter("cloud_scale", scale_val)
	mat.set_shader_parameter("inner_fade_start", inner_start)
	mat.set_shader_parameter("inner_fade_end", inner_end)
	mat.set_shader_parameter("outer_fade_start", 0.60)
	mat.set_shader_parameter("outer_fade_end", 0.98)
	mat.set_shader_parameter("u_dim", 1.0)
	mi.material_override = mat
	return mi


static func _apply_layer(
	mi: MeshInstance3D,
	span: float,
	cloud_col: Color,
	tint_col: Color,
	spd: float,
	opa: float
) -> void:
	if mi == null:
		return
	var plane: PlaneMesh = mi.mesh as PlaneMesh
	if plane != null:
		plane.size = Vector2(span, span)
	var mat: ShaderMaterial = mi.material_override as ShaderMaterial
	if mat == null:
		return
	mat.set_shader_parameter("cloud_color", Vector3(cloud_col.r, cloud_col.g, cloud_col.b))
	mat.set_shader_parameter("tint_color", Vector3(tint_col.r, tint_col.g, tint_col.b))
	mat.set_shader_parameter("speed", spd)
	mat.set_shader_parameter("opacity", opa)


static func _theme_preset(stage_mode: int) -> Dictionary:
	match stage_mode:
		StageThemes.SKY_ISLANDS:
			return {"cloud": Color(0.98, 0.97, 0.92), "tint": Color(0.56, 0.84, 0.86), "speed": 0.048, "opacity": 0.62}
		StageThemes.FROST_CITADEL:
			return {"cloud": Color(0.84, 0.95, 1.0), "tint": Color(0.34, 0.58, 0.82), "speed": 0.044, "opacity": 0.58}
		StageThemes.CYBER_TOWER:
			return {"cloud": Color(0.62, 0.52, 0.88), "tint": Color(0.18, 0.14, 0.36), "speed": 0.036, "opacity": 0.42}
		StageThemes.BAMBOO_VALLEY:
			return {"cloud": Color(0.86, 0.94, 0.88), "tint": Color(0.42, 0.64, 0.56), "speed": 0.032, "opacity": 0.46}
		_:
			return {"cloud": Color(0.94, 0.72, 0.82), "tint": Color(0.36, 0.24, 0.56), "speed": 0.040, "opacity": 0.54}
