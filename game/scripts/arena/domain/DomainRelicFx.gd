extends RefCounted
## 领域上空悬停的「超空间棱晶圣物」（双层反向旋转嵌套立方体/八面体线框）。
## 零外部贴图、零计时器与补间节点、随领域主色自适应并悬停于 9.5m~12.5m 高空，绝不遮挡地面交战视野。

const RELIC_SHADER: Shader = preload("res://shaders/impossible_cube.gdshader")
const BASE_HEIGHT: float = 11.0
const BOB_AMPLITUDE: float = 0.85
const BOB_SPEED: float = 0.95
const OUTER_CUBE_SIZE: float = 3.1
const INNER_OCTA_RADIUS: float = 1.85
const RENDER_PRIORITY: int = 2
const OUTER_NODE_NAME: StringName = &"OuterCube"
const INNER_NODE_NAME: StringName = &"InnerOcta"


static func create(parent: Node3D) -> Node3D:
	if parent == null or not is_instance_valid(parent):
		return null

	var root: Node3D = Node3D.new()
	root.name = "DomainRelicFx"
	root.position = Vector3(0.0, BASE_HEIGHT, 0.0)
	root.visible = false

	var outer_mesh: BoxMesh = BoxMesh.new()
	outer_mesh.size = Vector3.ONE * OUTER_CUBE_SIZE
	var outer_mat: ShaderMaterial = _build_material(false, 4.4, 0.85)
	var outer_node: MeshInstance3D = _build_mesh_node(OUTER_NODE_NAME, outer_mesh, outer_mat)
	root.add_child(outer_node)

	var inner_mesh: ArrayMesh = _build_octahedron_mesh(INNER_OCTA_RADIUS)
	var inner_mat: ShaderMaterial = _build_material(true, 5.4, 1.15)
	var inner_node: MeshInstance3D = _build_mesh_node(INNER_NODE_NAME, inner_mesh, inner_mat)
	root.add_child(inner_node)

	parent.add_child(root)
	return root


static func sync(relic: Node3D, visible_on: bool, color: Color, t: float, low_perf: bool) -> void:
	if relic == null or not is_instance_valid(relic):
		return
	if not visible_on or low_perf:
		relic.visible = false
		return

	var safe_t: float = t if is_finite(t) else 0.0
	relic.visible = true
	relic.position = Vector3(0.0, BASE_HEIGHT + sin(safe_t * BOB_SPEED) * BOB_AMPLITUDE, 0.0)

	var edge_c: Color = color.lightened(0.24)
	var core_c: Color = color.darkened(0.35)
	var inner_edge_c: Color = color.lightened(0.42)
	var inner_core_c: Color = color.darkened(0.18)

	var outer_node: MeshInstance3D = relic.get_node_or_null(NodePath(OUTER_NODE_NAME)) as MeshInstance3D
	if outer_node != null:
		outer_node.rotation = Vector3(safe_t * 0.26, safe_t * 0.42, safe_t * 0.14)
		var outer_mat: ShaderMaterial = outer_node.material_override as ShaderMaterial
		if outer_mat != null:
			outer_mat.set_shader_parameter(&"edge_color", Vector3(edge_c.r, edge_c.g, edge_c.b))
			outer_mat.set_shader_parameter(&"core_color", Vector3(core_c.r, core_c.g, core_c.b))
			outer_mat.set_shader_parameter(&"intensity", 0.92)

	var inner_node: MeshInstance3D = relic.get_node_or_null(NodePath(INNER_NODE_NAME)) as MeshInstance3D
	if inner_node != null:
		inner_node.rotation = Vector3(-safe_t * 0.48, -safe_t * 0.72, safe_t * 0.30)
		var breath: float = 1.0 + 0.05 * sin(safe_t * 1.6)
		inner_node.scale = Vector3.ONE * breath
		var inner_mat: ShaderMaterial = inner_node.material_override as ShaderMaterial
		if inner_mat != null:
			inner_mat.set_shader_parameter(&"edge_color", Vector3(inner_edge_c.r, inner_edge_c.g, inner_edge_c.b))
			inner_mat.set_shader_parameter(&"core_color", Vector3(inner_core_c.r, inner_core_c.g, inner_core_c.b))
			inner_mat.set_shader_parameter(&"intensity", 1.12)


static func _build_material(is_octa: bool, density: float, speed: float) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = RELIC_SHADER
	mat.render_priority = RENDER_PRIORITY
	mat.set_shader_parameter(&"is_octahedron", 1.0 if is_octa else 0.0)
	mat.set_shader_parameter(&"grid_density", density)
	mat.set_shader_parameter(&"pulse_speed", speed)
	mat.set_shader_parameter(&"intensity", 1.0)
	return mat


static func _build_mesh_node(node_name: StringName, mesh: Mesh, mat: ShaderMaterial) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	node.name = String(node_name)
	node.mesh = mesh
	node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return node


static func _build_octahedron_mesh(radius: float) -> ArrayMesh:
	var top: Vector3 = Vector3(0.0, radius, 0.0)
	var bottom: Vector3 = Vector3(0.0, -radius, 0.0)
	var ring: Array[Vector3] = [
		Vector3(radius, 0.0, 0.0),
		Vector3(0.0, 0.0, radius),
		Vector3(-radius, 0.0, 0.0),
		Vector3(0.0, 0.0, -radius),
	]
	var verts: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var uvs: PackedVector2Array = PackedVector2Array()

	for i: int in range(4):
		var p1: Vector3 = ring[i]
		var p2: Vector3 = ring[(i + 1) % 4]
		_append_tri(verts, normals, uvs, top, p1, p2)
		_append_tri(verts, normals, uvs, bottom, p2, p1)

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs

	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _append_tri(
	verts: PackedVector3Array,
	normals: PackedVector3Array,
	uvs: PackedVector2Array,
	a: Vector3,
	b: Vector3,
	c: Vector3
) -> void:
	var n: Vector3 = (b - a).cross(c - a).normalized()
	verts.append(a)
	verts.append(b)
	verts.append(c)
	normals.append(n)
	normals.append(n)
	normals.append(n)
	uvs.append(Vector2(0.0, 0.0))
	uvs.append(Vector2(1.0, 0.0))
	uvs.append(Vector2(0.0, 1.0))
