extends RefCounted
## 四角色领域高空几何圣物（悬停于 y = 10.1~11.9m，不遮挡地面视野）。
## 0=whale 双层深海潮汐星环+垂直水滴晶核；1=claude 赤金八芒律令法印十字盘+旋转审判框；
## 2=chatgpt 圣白黄金八芒龙翼日冕双环；3=gemini 虹彩紫青双子反向错位棱晶八面体。

const RELIC_SHADER: Shader = preload("res://shaders/impossible_cube.gdshader")
const BASE_HEIGHT: float = 11.0
const BOB_AMPLITUDE: float = 0.80
const RENDER_PRIORITY: int = 2
const GROUP_NAMES: Array[StringName] = [&"RelicWhale", &"RelicClaude", &"RelicChatgpt", &"RelicGemini"]

static func create(parent: Node3D) -> Node3D:
	if parent == null or not is_instance_valid(parent):
		return null
	var root: Node3D = Node3D.new()
	root.name = "DomainRelicFx"
	root.position = Vector3(0.0, BASE_HEIGHT, 0.0)
	root.visible = false
	root.add_child(_build_whale_group())
	root.add_child(_build_claude_group())
	root.add_child(_build_chatgpt_group())
	root.add_child(_build_gemini_group())
	parent.add_child(root)
	return root

static func sync(relic: Node3D, visible_on: bool, color: Color, t: float, low_perf: bool) -> void:
	sync_for_char(relic, visible_on, color, t, low_perf, "")

static func sync_for_char(relic: Node3D, visible_on: bool, color: Color, t: float, low_perf: bool, char_id: String = "") -> void:
	if relic == null or not is_instance_valid(relic):
		return
	if not visible_on or low_perf:
		relic.visible = false
		return
	var safe_t: float = t if is_finite(t) else 0.0
	var mode: int = _resolve_mode(relic, char_id, color)
	var bob_speed: float = [0.72, 0.62, 0.90, 1.28][mode]
	relic.visible = true
	relic.position = Vector3(0.0, BASE_HEIGHT + sin(safe_t * bob_speed) * BOB_AMPLITUDE, 0.0)
	for i: int in range(GROUP_NAMES.size()):
		var g: Node3D = relic.get_node_or_null(NodePath(GROUP_NAMES[i])) as Node3D
		if g != null:
			g.visible = (i == mode)
	var active: Node3D = relic.get_node_or_null(NodePath(GROUP_NAMES[mode])) as Node3D
	if active == null:
		return
	match mode:
		0: _animate_whale(active, color, safe_t)
		1: _animate_claude(active, color, safe_t)
		2: _animate_chatgpt(active, color, safe_t)
		_: _animate_gemini(active, color, safe_t)

static func _resolve_mode(relic: Node3D, char_id: String, color: Color) -> int:
	var cid: String = char_id.to_lower()
	if cid.is_empty():
		var cur: Node = relic.get_parent()
		for _step: int in range(3):
			if cur == null: break
			if "active_char_id" in cur:
				cid = str(cur.get("active_char_id")).to_lower()
				break
			cur = cur.get_parent()
	match cid:
		"whale": return 0
		"claude": return 1
		"chatgpt": return 2
		"gemini": return 3
	if color.r > 0.65 and color.r > color.b * 1.4: return 1
	if color.r > 0.80 and color.g > 0.82 and color.b > 0.84: return 2
	if color.r > 0.38 and color.b > 0.65: return 3
	if color.g > 0.72 and color.b > 0.75: return 2
	return 0

static func _build_whale_group() -> Node3D:
	var g: Node3D = _group(0)
	g.add_child(_mesh_node(&"OuterRing", _torus(2.35, 2.08, 36), _mat(0, false, 3.6, 0.70)))
	g.add_child(_mesh_node(&"InnerRing", _torus(1.62, 1.38, 32), _mat(0, false, 4.2, 0.85)))
	g.add_child(_mesh_node(&"DropCore", _bipyramid(8, 0.88, 1.50, 1.05, -0.22), _mat(0, true, 4.8, 0.92)))
	return g

static func _build_claude_group() -> Node3D:
	var g: Node3D = _group(1)
	g.add_child(_mesh_node(&"LawCross", _star_disc(2.15, 0.92, 0.28, 8, false), _mat(1, true, 4.8, 0.72)))
	g.add_child(_mesh_node(&"JudgeFrameA", _frame_mesh(2.65, 2.24, 0.26), _mat(1, false, 4.0, 0.65)))
	g.add_child(_mesh_node(&"JudgeFrameB", _frame_mesh(2.08, 1.74, 0.22), _mat(1, false, 4.4, 0.78)))
	return g

static func _build_chatgpt_group() -> Node3D:
	var g: Node3D = _group(2)
	g.add_child(_mesh_node(&"CoronaOuter", _torus(2.55, 2.28, 36), _mat(2, false, 4.4, 0.95)))
	g.add_child(_mesh_node(&"CoronaInner", _torus(1.85, 1.62, 32), _mat(2, false, 5.0, 1.10)))
	g.add_child(_mesh_node(&"WingCore", _star_disc(1.55, 0.72, 0.34, 8, true), _mat(2, true, 5.2, 1.15)))
	return g

static func _build_gemini_group() -> Node3D:
	var g: Node3D = _group(3)
	var cage: BoxMesh = BoxMesh.new()
	cage.size = Vector3.ONE * 2.95
	g.add_child(_mesh_node(&"OuterCage", cage, _mat(3, false, 4.6, 1.15)))
	var twin_a: MeshInstance3D = _mesh_node(&"TwinA", _bipyramid(4, 1.38, 1.82, 1.82, 0.0), _mat(3, true, 5.6, 1.35))
	twin_a.position = Vector3(-0.56, 0.24, 0.0)
	g.add_child(twin_a)
	var twin_b: MeshInstance3D = _mesh_node(&"TwinB", _bipyramid(4, 1.24, 1.58, 1.58, 0.0), _mat(3, true, 5.6, 1.45))
	twin_b.position = Vector3(0.56, -0.24, 0.0)
	g.add_child(twin_b)
	return g

static func _animate_whale(g: Node3D, color: Color, t: float) -> void:
	var e1: Color = color.lerp(Color(0.32, 0.90, 1.0), 0.35)
	var c1: Color = color.darkened(0.42)
	_pose(g, ^"OuterRing", Vector3(0.42 + 0.16 * sin(t * 0.7), t * 0.26, 0.18 * cos(t * 0.55)), 1.0, e1, c1, 0.95)
	_pose(g, ^"InnerRing", Vector3(-0.54 + 0.18 * cos(t * 0.65), -t * 0.34, 0.34), 1.0, e1.lightened(0.18), c1, 1.05)
	_pose(g, ^"DropCore", Vector3(0.0, t * 0.42, 0.06 * sin(t * 1.1)), 1.0 + 0.07 * sin(t * 1.35), Color(0.58, 0.96, 1.0), color.darkened(0.18), 1.18)

static func _animate_claude(g: Node3D, color: Color, t: float) -> void:
	var crimson: Color = Color(0.98, 0.30, 0.22).lerp(color, 0.30)
	var gold: Color = Color(1.0, 0.80, 0.34)
	_pose(g, ^"LawCross", Vector3(0.0, t * 0.24, t * 0.14), 1.0 + 0.03 * sin(t * 1.1), gold, crimson.darkened(0.22), 1.18)
	_pose(g, ^"JudgeFrameA", Vector3(0.14, t * 0.18, 0.0), 1.0, crimson.lightened(0.16), crimson.darkened(0.45), 0.96)
	_pose(g, ^"JudgeFrameB", Vector3(-0.18, -t * 0.22, PI * 0.25), 1.0, gold, crimson.darkened(0.32), 1.06)

static func _animate_chatgpt(g: Node3D, color: Color, t: float) -> void:
	var white_c: Color = Color(0.96, 0.98, 1.0).lerp(color, 0.16)
	var gold_c: Color = Color(1.0, 0.90, 0.54)
	_pose(g, ^"CoronaOuter", Vector3(0.34, t * 0.34, 0.12 * sin(t * 0.8)), 1.0, gold_c, white_c.darkened(0.25), 1.08)
	_pose(g, ^"CoronaInner", Vector3(-0.52, -t * 0.46, 0.62), 1.0, white_c, gold_c.darkened(0.22), 1.12)
	_pose(g, ^"WingCore", Vector3(0.0, t * 0.38, 0.08 * sin(t * 1.25)), 1.0 + 0.05 * sin(t * 1.8), white_c, gold_c.darkened(0.14), 1.26)

static func _animate_gemini(g: Node3D, color: Color, t: float) -> void:
	var violet: Color = Color(0.68, 0.42, 1.0).lerp(color, 0.35)
	var cyan: Color = Color(0.28, 0.94, 1.0)
	_pose(g, ^"OuterCage", Vector3(t * 0.38, t * 0.62, -t * 0.24), 1.0, violet.lightened(0.20), violet.darkened(0.38), 0.94)
	_pose(g, ^"TwinA", Vector3(t * 0.76, t * 1.12, t * 0.36), 1.0 + 0.06 * sin(t * 2.4), violet.lightened(0.28), Color(0.95, 0.38, 0.84).darkened(0.24), 1.20)
	_pose(g, ^"TwinB", Vector3(-t * 0.84, -t * 1.24, -t * 0.42), 1.0 + 0.06 * cos(t * 2.4), cyan, violet.darkened(0.28), 1.20)

static func _pose(g: Node3D, path: NodePath, rot: Vector3, s: float, edge_c: Color, core_c: Color, power: float) -> void:
	var node: MeshInstance3D = g.get_node_or_null(path) as MeshInstance3D
	if node == null: return
	node.rotation = rot
	node.scale = Vector3.ONE * s
	var m: ShaderMaterial = node.material_override as ShaderMaterial
	if m != null:
		m.set_shader_parameter(&"edge_color", Vector3(edge_c.r, edge_c.g, edge_c.b))
		m.set_shader_parameter(&"core_color", Vector3(core_c.r, core_c.g, core_c.b))
		m.set_shader_parameter(&"intensity", power)

static func _group(idx: int) -> Node3D:
	var g: Node3D = Node3D.new(); g.name = String(GROUP_NAMES[idx]); g.visible = false
	return g

static func _mat(mode: int, is_octa: bool, density: float, speed: float) -> ShaderMaterial:
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = RELIC_SHADER; m.render_priority = RENDER_PRIORITY
	m.set_shader_parameter(&"u_relic_mode", mode)
	m.set_shader_parameter(&"is_octahedron", 1.0 if is_octa else 0.0)
	m.set_shader_parameter(&"grid_density", density)
	m.set_shader_parameter(&"pulse_speed", speed)
	m.set_shader_parameter(&"intensity", 1.0)
	return m

static func _mesh_node(node_name: StringName, mesh: Mesh, mat: ShaderMaterial) -> MeshInstance3D:
	var n: MeshInstance3D = MeshInstance3D.new()
	n.name = String(node_name); n.mesh = mesh; n.material_override = mat
	n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return n

static func _torus(outer_r: float, inner_r: float, rings: int) -> TorusMesh:
	var t: TorusMesh = TorusMesh.new()
	t.outer_radius = outer_r; t.inner_radius = inner_r; t.rings = rings; t.ring_segments = 10
	return t

static func _bipyramid(sides: int, r: float, top_h: float, bot_h: float, waist_y: float) -> ArrayMesh:
	var v: PackedVector3Array = PackedVector3Array(); var n: PackedVector3Array = PackedVector3Array(); var u: PackedVector2Array = PackedVector2Array()
	var top: Vector3 = Vector3(0.0, top_h, 0.0); var bot: Vector3 = Vector3(0.0, -bot_h, 0.0)
	for i: int in range(sides):
		var a0: float = TAU * i / float(sides); var a1: float = TAU * ((i + 1) % sides) / float(sides)
		var p0: Vector3 = Vector3(cos(a0) * r, waist_y, sin(a0) * r); var p1: Vector3 = Vector3(cos(a1) * r, waist_y, sin(a1) * r)
		_tri(v, n, u, top, p0, p1); _tri(v, n, u, bot, p1, p0)
	return _finish_mesh(v, n, u)

static func _star_disc(outer_r: float, inner_r: float, thick: float, points: int, with_wings: bool) -> ArrayMesh:
	var v: PackedVector3Array = PackedVector3Array(); var n: PackedVector3Array = PackedVector3Array(); var u: PackedVector2Array = PackedVector2Array()
	var cf: Vector3 = Vector3(0.0, 0.0, thick); var cb: Vector3 = Vector3(0.0, 0.0, -thick)
	var count: int = points * 2
	for i: int in range(count):
		var a0: float = TAU * i / float(count); var a1: float = TAU * ((i + 1) % count) / float(count)
		var r0: float = outer_r if (i % 2 == 0) else inner_r; var r1: float = outer_r if ((i + 1) % 2 == 0) else inner_r
		var p0: Vector3 = Vector3(cos(a0) * r0, sin(a0) * r0, 0.0); var p1: Vector3 = Vector3(cos(a1) * r1, sin(a1) * r1, 0.0)
		_tri(v, n, u, cf, p0, p1); _tri(v, n, u, cb, p1, p0)
	if with_wings:
		for s: float in [-1.0, 1.0]:
			var root: Vector3 = Vector3(s * 0.75, 0.05, 0.0)
			_tri(v, n, u, root, Vector3(s * 3.10, 1.35, -0.25), Vector3(s * 2.55, 0.15, -0.18))
			_tri(v, n, u, root, Vector3(s * 2.55, 0.15, -0.18), Vector3(s * 1.95, -0.85, -0.12))
	return _finish_mesh(v, n, u)

static func _frame_mesh(o: float, inn: float, d: float) -> ArrayMesh:
	var v: PackedVector3Array = PackedVector3Array(); var n: PackedVector3Array = PackedVector3Array(); var u: PackedVector2Array = PackedVector2Array()
	var hz: float = d * 0.5
	var bars: Array[Array] = [[Vector2(-o, inn), Vector2(o, o)], [Vector2(-o, -o), Vector2(o, -inn)], [Vector2(-o, -inn), Vector2(-inn, inn)], [Vector2(inn, -inn), Vector2(o, inn)]]
	for b: Array in bars:
		var mn: Vector2 = b[0]; var mx: Vector2 = b[1]
		_quad(v, n, u, Vector3(mn.x, mn.y, hz), Vector3(mx.x, mn.y, hz), Vector3(mx.x, mx.y, hz), Vector3(mn.x, mx.y, hz))
		_quad(v, n, u, Vector3(mx.x, mn.y, -hz), Vector3(mn.x, mn.y, -hz), Vector3(mn.x, mx.y, -hz), Vector3(mx.x, mx.y, -hz))
	return _finish_mesh(v, n, u)

static func _tri(v: PackedVector3Array, n: PackedVector3Array, u: PackedVector2Array, a: Vector3, b: Vector3, c: Vector3) -> void:
	var fn: Vector3 = (b - a).cross(c - a).normalized()
	v.append(a); v.append(b); v.append(c); n.append(fn); n.append(fn); n.append(fn)
	u.append(Vector2(0.0, 0.0)); u.append(Vector2(1.0, 0.0)); u.append(Vector2(0.0, 1.0))

static func _quad(v: PackedVector3Array, n: PackedVector3Array, u: PackedVector2Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	var fn: Vector3 = (b - a).cross(c - a).normalized()
	v.append(a); v.append(b); v.append(c); v.append(a); v.append(c); v.append(d)
	for _i: int in range(6): n.append(fn)
	u.append(Vector2(0.0, 0.0)); u.append(Vector2(1.0, 0.0)); u.append(Vector2(1.0, 1.0))
	u.append(Vector2(0.0, 0.0)); u.append(Vector2(1.0, 1.0)); u.append(Vector2(0.0, 1.0))

static func _finish_mesh(v: PackedVector3Array, n: PackedVector3Array, u: PackedVector2Array) -> ArrayMesh:
	var arrays: Array = []; arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v; arrays[Mesh.ARRAY_NORMAL] = n; arrays[Mesh.ARRAY_TEX_UV] = u
	var m: ArrayMesh = ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
