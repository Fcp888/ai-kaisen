extends Node3D
class_name Projectile
## 统一技能弹体系统（电影感打磨版）：巨型蓝鲸破浪水幕、3D 立体「封禁」大字 + 猩红电弧锁链、
## Gemini 紫蓝渐变四角星 + 十字星芒、弯弧新月书页光刃、通用能量球

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
# 防穿模：实时扫掠判定（大建筑擦边放行 / 小掩体永久阻挡）。
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
const IMPACT_PALETTES := {
	"giant_whale": "whale", "water": "whale", "whale": "whale", "vortex": "whale", "whirlpool": "whale",
	"fengjin": "claude", "page": "claude", "blade": "claude", "claude": "claude",
	"gemini_super_star": "gemini", "gemini_star": "gemini",
	"dragon": "chatgpt", "chatgpt": "chatgpt",
}
const LIGHT_BOLTS := ["water", "page", "dragon", "gemini_star", "orb", "blade"]
const HEAVY_BOLTS := ["giant_whale", "fengjin"]
# 重击打击感判定专用（含超新星）：不参与弹体分组或对撞销毁判定，不影响原有对撞规则。
const HEAVY_IMPACT_TYPES := ["giant_whale", "fengjin", "gemini_super_star"]
var _heavy_bolt := false

var proj_type: String = "orb"
var owner_fighter: Node = null
var direction: Vector3 = Vector3.FORWARD
var speed: float = 22.0
var damage: float = 40.0
var radius: float = 0.65
var life_left: float = 3.0
var knockback: float = 6.0
var knockup: float = 1.5
var silence_duration: float = 0.0
var hit_targets: Array = []
var pierce: bool = false
var homing_target: Node = null
var homing_strength: float = 0.0
var visual_root: Node3D = null
var anim_player: AnimationPlayer = null
var age: float = 0.0
var trail_timer: float = 0.0
var tint_color: Color = Color(0.3, 0.8, 1.0)
var arena_ref: Node = null

# 防穿模状态：grace_rids 为允许平滑穿过的大型建筑 RID（1~2 身位擦边放行）。
var grace_rids: Array[RID] = []
var _prev_pos: Vector3 = Vector3.ZERO
var _has_prev_pos := false
var _sight_evaluated := false

# 打磨版附加节点引用
var whale_rings: Array[MeshInstance3D] = []     # 巨鲸两侧尾流波纹环（脉动扩张）
var whale_ring_mats: Array[StandardMaterial3D] = []
var bow_shield: MeshInstance3D = null           # 巨鲸头部破浪水幕锥形能量罩
var bow_shield_mat: ShaderMaterial = null
var fengjin_arc_root: Node3D = null             # 封禁四周跳跃的猩红电弧锁链光环容器
var star_flare_mat: ShaderMaterial = null       # Gemini 十字交叉星芒
var blade_trail_mats: Array[StandardMaterial3D] = []  # 新月刃渐变拖尾片

static var _whale_scene: PackedScene = null
static var _fengjin_scene: PackedScene = null
static var _star_scene: PackedScene = null
static var _last_clash_popup_ms: int = -10000

static var _ring_shader: Shader
static var _bow_shader: Shader
static var _flare_shader: Shader

static func clear_visual_cache() -> void:
	_whale_scene = null
	_fengjin_scene = null
	_star_scene = null
	_ring_shader = null
	_bow_shader = null
	_flare_shader = null
	_last_clash_popup_ms = -10000

static func preload_props() -> void:
	# 也支持不经过 ArenaMain 的独立弹体。根节点只订阅一次，回调不捕获弹体实例。
	if _whale_scene == null and _fengjin_scene == null and _star_scene == null:
		var tree := Engine.get_main_loop() as SceneTree
		if tree != null and is_instance_valid(tree.root) and not tree.root.tree_exiting.is_connected(clear_visual_cache):
			tree.root.tree_exiting.connect(clear_visual_cache, Object.CONNECT_ONE_SHOT)
	if _whale_scene == null and ResourceLoader.exists("res://assets/props/giant_whale.glb"):
		_whale_scene = load("res://assets/props/giant_whale.glb")
	if _fengjin_scene == null and ResourceLoader.exists("res://assets/props/fengjin_stamp.glb"):
		_fengjin_scene = load("res://assets/props/fengjin_stamp.glb")
	if _star_scene == null and ResourceLoader.exists("res://assets/props/gemini_star.glb"):
		_star_scene = load("res://assets/props/gemini_star.glb")

func _node_available(node: Variant) -> bool:
	return is_instance_valid(node) and not node.is_queued_for_deletion() and node.is_inside_tree()

func _exit_tree() -> void:
	# top_level 只改变坐标系，地环、尾迹与模型仍由弹体递归销毁。不要逐发清共享缓存。
	arena_ref = null
	owner_fighter = null
	homing_target = null
	hit_targets.clear()
	whale_rings.clear()
	whale_ring_mats.clear()
	blade_trail_mats.clear()
	_ripples.clear()
	_wake = null
	bow_shield_mat = null
	star_flare_mat = null
	visual_root = null
	anim_player = null
	bow_shield = null
	fengjin_arc_root = null
	_ground_ring = null
	_seal = null
	_orbit = null
	grace_rids.clear()

func _is_low_perf() -> bool:
	if not _node_available(arena_ref):
		return true
	if arena_ref.has_method("_is_low_perf"):
		return bool(arena_ref._is_low_perf())
	var panel: Variant = arena_ref.get("settings_panel")
	return is_instance_valid(panel) and panel.get("perf_mode_enabled") == true

func setup(params: Dictionary) -> void:
	if not _node_available(self):
		return
	owner_fighter = params.get("owner", null)
	arena_ref = params.get("arena", null)
	if _lost_context():
		queue_free()
		return
	preload_props()
	proj_type = str(params.get("type", "orb"))
	_heavy_bolt = proj_type in HEAVY_BOLTS
	if _heavy_bolt or proj_type in LIGHT_BOLTS:
		add_to_group("projectiles")
	direction = (params.get("dir", Vector3.FORWARD) as Vector3).normalized()
	speed = float(params.get("speed", 22.0))
	damage = float(params.get("damage", 40.0))
	radius = float(params.get("radius", 0.7))
	life_left = float(params.get("life", 2.8))
	if GameState.is_giant_radius(_get_arena_boundary_radius()):
		life_left *= 1.35  # 仅超大场温和放大寿命，标准场保持原值
	knockback = float(params.get("knockback", 7.0))
	knockup = float(params.get("knockup", 2.0))
	silence_duration = float(params.get("silence", 0.0))
	pierce = bool(params.get("pierce", false))
	var candidate: Variant = params.get("homing_target")
	homing_target = candidate if _node_available(candidate) else null
	homing_strength = float(params.get("homing_strength", 0.0))
	# 防穿模：调用方已评估过视线时直接沿用其 grace_rids，并跳过弹体自身的首次评估。
	if params.has("grace_rids"):
		_sight_evaluated = true
		var grace_src: Variant = params.get("grace_rids")
		if grace_src is Array:
			for item in grace_src:
				if item is RID:
					grace_rids.append(item)
	tint_color = params.get("color", Color(0.3, 0.8, 1.0))

	global_position = params.get("pos", Vector3.ZERO)
	visual_root = Node3D.new()
	add_child(visual_root)
	_primary = _safe_color(tint_color)
	_accent = _primary.lerp(Color(0.94, 0.88, 0.82), 0.52)
	match proj_type:
		"giant_whale", "water", "whale", "vortex", "whirlpool":
			_primary = Color(0.16, 0.68, 0.95)
			_accent = Color(0.55, 0.92, 0.95)
		"fengjin":
			_primary = Color(0.95, 0.1, 0.16)
			_accent = Color(0.95, 0.69, 0.18)
		"gemini_star", "gemini_super_star":
			_primary = Color(0.65, 0.32, 0.95)
			_accent = Color(0.24, 0.88, 0.95)
		"dragon", "chatgpt":
			_accent = Color(0.95, 0.49, 0.13)
	_build_visual()
	_build_wake()
	_orient_to_dir()
	if proj_type in ["giant_whale", "fengjin", "gemini_super_star"]:
		_build_ground_ring()
		_build_speed_streaks()

func _build_speed_streaks() -> void:
	# 弹体局部 +Z 指向后方，独立于 visual_root 的自旋。
	var flank := 3.7 if proj_type == "fengjin" else (2.95 if proj_type == "giant_whale" else 2.25)
	var mesh := ImmediateMesh.new()
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 3:
		var side := -1.0 if i == 0 else 1.0
		var head := Vector3(side * flank, 0.32 if i == 0 else -0.18, -0.45)
		if i == 2:
			head += Vector3(0.24, 0.54, 0.85)
		var half_width := Vector3(0.045 * side, 0.055, 0.0)
		var shoulder := head + Vector3.BACK * 0.65
		var tail := head + Vector3.BACK * (flank * 2.1 - i * 0.65)
		for point in [head, shoulder - half_width, shoulder + half_width, tail, shoulder + half_width, shoulder - half_width]:
			mesh.surface_set_color(Color(1, 1, 1, 0.0 if point == tail or point == head else 1.0))
			mesh.surface_add_vertex(point)
	mesh.surface_end()
	var tint := _primary.lerp(_accent, 0.62).clamp(Color.BLACK, Color(0.92, 0.92, 0.92))
	var streaks := _piece(self, mesh, Color(tint, 0.32))
	streaks.name = "SpeedStreaks"
	var mat := streaks.material_override as StandardMaterial3D
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

func _get_arena_boundary_radius() -> float:
	var limit_r: float = GameState.ARENA_RADIUS
	if GameState.has_method("get_active_arena_radius"):
		limit_r = float(GameState.call("get_active_arena_radius"))
	if _node_available(arena_ref) and _node_available(arena_ref.get("arena_builder")):
		limit_r = maxf(limit_r, float(arena_ref.arena_builder.arena_radius))
	return limit_r

func _orient_to_dir() -> void:
	if direction.length_squared() > 0.001:
		var up := Vector3.RIGHT if absf(direction.y) > 0.99999 else Vector3.UP
		look_at(global_position + direction, up)

## 生成一条弧形能量带网格（XY 平面，顶点色 alpha 两端渐隐），用于封禁电弧与新月刃
func _make_arc_band(r_in: float, r_out: float, arc_deg: float, segments: int, color: Color) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var start := -deg_to_rad(arc_deg) * 0.5
	var span := deg_to_rad(arc_deg)
	for i in range(segments):
		var t0 := float(i) / float(segments)
		var t1 := float(i + 1) / float(segments)
		var a0 := start + span * t0
		var a1 := start + span * t1
		var fade0 := sin(PI * t0)
		var fade1 := sin(PI * t1)
		var p0 := Vector3(cos(a0) * r_in, sin(a0) * r_in, 0.0)
		var p1 := Vector3(cos(a0) * r_out, sin(a0) * r_out, 0.0)
		var p2 := Vector3(cos(a1) * r_in, sin(a1) * r_in, 0.0)
		var p3 := Vector3(cos(a1) * r_out, sin(a1) * r_out, 0.0)
		verts.append_array([p0, p1, p2, p1, p3, p2])
		var c0 := Color(color.r, color.g, color.b, color.a * fade0)
		var c1 := Color(color.r, color.g, color.b, color.a * fade1)
		cols.append_array([c0, c0, c1, c0, c1, c1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.95, 0.95, 0.95, 1)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = mat
	return mi

var _ground_ring: MeshInstance3D
func _build_ground_ring() -> void:
	if _ring_shader == null:
		_ring_shader = Shader.new()
		_ring_shader.code = """
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled;
uniform vec4 base_color : source_color;
uniform vec4 rim_color : source_color;
void fragment() {
	float r = length(UV * 2.0 - 1.0);
	float aa = max(fwidth(r) * 0.5, 0.001);
	float band = 1.0 - smoothstep(0.035 - aa, 0.035 + aa, abs(r - 0.92));
	ALBEDO = min(mix(base_color.rgb, rim_color.rgb, smoothstep(0.92, 0.95, r)), vec3(0.95));
	ALPHA = 0.36 * band * min(1.0, 0.035 / aa);
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = _ring_shader
	mat.set_shader_parameter("base_color", _primary)
	mat.set_shader_parameter("rim_color", _primary if proj_type == "gemini_super_star" else _accent)
	var plane := PlaneMesh.new()
	# Align the center of the stroke with the hit radius.
	plane.size = Vector2.ONE * (2.0 * radius / 0.92)
	_ground_ring = MeshInstance3D.new()
	_ground_ring.name = "GroundRing"
	_ground_ring.top_level = true
	_ground_ring.mesh = plane
	_ground_ring.material_override = mat
	_ground_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_ground_ring)
	_sync_ground_ring()

func _sync_ground_ring() -> void:
	if _node_available(_ground_ring):
		_ground_ring.global_position = Vector3(global_position.x, 0.06, global_position.z)

var _wake: MultiMesh
var _seal: Node3D
var _orbit: Node3D
var _ripples: Array[Node3D] = []
var _accent: Color
var _primary: Color
var _prop_fx_ready := 0.0

func _safe_color(c: Color) -> Color:
	return Color(minf(c.r, 0.95), minf(c.g, 0.95), minf(c.b, 0.95), c.a)

func _piece(parent: Node3D, mesh: Mesh, color: Color, pos := Vector3.ZERO) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = _safe_color(color)
	var piece := MeshInstance3D.new()
	piece.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	piece.mesh = mesh
	piece.material_override = mat
	parent.add_child(piece)
	piece.position = pos
	return piece

func _ball(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 12
	sphere.rings = 6
	var ball := _piece(parent, sphere, color, pos)
	ball.scale = size
	return ball

func _build_bolt() -> void:
	var r := maxf(radius, 0.08)
	var core := _ball(visual_root, Vector3.FORWARD * r * 0.24, Vector3(0.78, 0.78, 2.1) * r, Color(_accent, 0.91))
	var mat := core.material_override as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = _primary
	mat.emission_energy_multiplier = 0.24
	var cone := CylinderMesh.new()
	cone.radial_segments = 16
	cone.top_radius = 0.0
	cone.bottom_radius = r * 0.62
	cone.height = r * 2.8
	cone.cap_bottom = false
	_piece(visual_root, cone, Color(_primary, 0.28), Vector3.BACK * r * 1.12).rotation.x = PI * 0.5
	for side in [-1.0, 1.0]:
		var x := float(side)
		if proj_type in ["dragon", "chatgpt"]:
			var flame := CylinderMesh.new()
			flame.radial_segments = 5
			flame.top_radius = 0.0
			flame.bottom_radius = r * 0.24
			flame.height = r * 2.2
			_piece(visual_root, flame, Color(_accent, 0.8), Vector3(x * 0.48, 0, 0.54) * r).rotation = Vector3(PI * 0.5, x * 0.45, 0)
		elif proj_type in ["water", "whale"]:
			_ball(visual_root, Vector3(x * 0.49, 0, 0.46) * r, Vector3(0.56, 0.56, 0.95) * r, Color(_primary, 0.78))

func _build_seal() -> void:
	_seal = Node3D.new()
	visual_root.add_child(_seal)
	_seal.position.z = -0.48
	for i in range(4):
		var horizontal := i < 2
		var sign_side := -1.0 if i % 2 == 0 else 1.0
		var bar := BoxMesh.new()
		bar.size = Vector3(5.86, 0.055, 0.04) if horizontal else Vector3(0.055, 3.7, 0.04)
		var offset := Vector3.UP * 1.85 if horizontal else Vector3.RIGHT * 2.93
		_piece(_seal, bar, Color(_accent, 0.46), offset * sign_side)

func _build_orbit() -> void:
	_orbit = Node3D.new()
	visual_root.add_child(_orbit)
	var ring := TorusMesh.new()
	ring.rings = 64
	ring.ring_segments = 6
	ring.inner_radius = 1.68
	ring.outer_radius = 1.72
	_piece(_orbit, ring, Color(_accent, 0.66)).rotation.x = 1.12
	for i in range(3):
		var pos := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 3.0).rotated(Vector3.RIGHT, 1.12)
		_ball(_orbit, pos * 1.7, Vector3.ONE * 0.15, Color(_accent, 0.9))

func _build_vortex() -> void:
	for i in range(3):
		var layer := Node3D.new()
		add_child(layer)
		layer.position.y = i * 0.1
		_ripples.append(layer)
		var r := radius * (1.0 - i * 0.25)
		for j in range(2):
			var arc := _make_arc_band(r * 0.89, r, 166.0, 28, Color(_primary.lerp(_accent, i * 0.45), 0.63))
			layer.add_child(arc)
			arc.rotation.x = PI * 0.5
			arc.rotate_y(j * PI)
	var low := _is_low_perf()
	if low:
		return
	# 预设竖直，圆心高 1.3。平铺后抵消圆心偏移，让外沿留在漩涡内。
	var portal_scale := clampf(radius / 1.5, 0.05, 0.65)
	var origin := Vector3(global_position.x, 0.04, global_position.z + 1.3 * portal_scale)
	var portal := VfxLib.spawn_arcane_portal(arena_ref, origin, 0.0, portal_scale, 1.2, low)
	if _node_available(portal):
		portal.rotate_object_local(Vector3.RIGHT, -PI * 0.5)

# 单次绘制的微网格池。飞行尾迹保留世界坐标，漩涡水滴跟随中心。
func _build_wake() -> void:
	var batch := MultiMeshInstance3D.new()
	batch.top_level = _ripples.is_empty()
	add_child(batch)
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.95, 0.95, 0.95)
	batch.material_override = mat
	_wake = MultiMesh.new()
	_wake.transform_format = MultiMesh.TRANSFORM_3D
	_wake.use_colors = true
	_wake.instance_count = 36 if proj_type in ["giant_whale", "fengjin", "gemini_super_star", "vortex", "whirlpool"] else 16
	if proj_type.begins_with("gemini_"):
		var star := SurfaceTool.new()
		star.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in range(8):
			star.add_vertex(Vector3.ZERO)
			for j in [i, i + 1]:
				star.add_vertex(Vector3.RIGHT.rotated(Vector3.BACK, j * PI / 4.0) * (1.0 if j % 2 == 0 else 0.24))
		_wake.mesh = star.commit()
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
	elif proj_type == "fengjin":
		var slip := BoxMesh.new()
		slip.size = Vector3(0.64, 1.8, 0.24)
		_wake.mesh = slip
	else:
		var drop := SphereMesh.new()
		drop.radial_segments = 6
		drop.rings = 3
		_wake.mesh = drop
	batch.multimesh = _wake
	_wake.visible_instance_count = 0

func _update_wake(delta: float) -> void:
	var duration := 0.46 if _wake.instance_count > 16 else 0.32
	var count := _wake.instance_count
	var vortex := not _ripples.is_empty()
	for i in range(_ripples.size()):
		if _node_available(_ripples[i]):
			_ripples[i].rotation.y = age * (2.4 + i) * (1.0 if i % 2 == 0 else -1.0)
	if _node_available(_seal):
		_seal.rotation.z = 0.17 * sin(age * 3.2)
	if _node_available(_orbit):
		_orbit.rotation.z = -age * 12.0
	var visible_count := count if vortex else mini(count, 1 + int(age / duration * count))
	_wake.visible_instance_count = visible_count
	for i in range(visible_count):
		var t := fposmod(age / duration - float(i) / count, 1.0)
		var angle := i * 2.4
		var size := (0.08 + 0.055 * sin(i * 4.1) + 0.045) * (1.0 - t * 0.68)
		var col := _primary.lerp(_accent, t)
		var pose := _wake.get_instance_transform(i)
		if vortex:
			var radial := Vector3.RIGHT.rotated(Vector3.UP, angle + t * 5.6)
			pose.origin = radial * radius * (1.0 - t) + Vector3.UP * (0.32 - t * 0.42)
		else:
			var spread := radius * 0.42
			var tail := radius * 0.68
			if proj_type == "giant_whale":
				spread = 1.24
				tail = 2.3
				size *= 1.65
			elif proj_type == "fengjin":
				spread = 1.95
				col = _primary if i % 3 else _accent
			elif proj_type.begins_with("gemini_"):
				var pink := Color(0.95, 0.26, 0.7)
				col = _primary.lerp(pink, t * 2.0) if t < 0.5 else pink.lerp(_accent, t * 2.0 - 1.0)
				size *= 0.74 + 0.35 * sin(age * 27.0 + i)
			var drift := global_basis * Vector3(cos(angle), sin(angle), 0.0)
			if t * duration <= delta or i >= _previous_count:
				pose.origin = global_position - direction * (tail + speed * t * duration) + drift * spread * (0.72 + 0.28 * cos(i * 1.7))
			pose.origin += (drift * spread * 1.7 + Vector3.UP * 0.42) * delta
		pose.basis = Basis(Vector3.BACK, angle + t * 4.0).scaled(Vector3.ONE * size)
		_wake.set_instance_transform(i, pose)
		_wake.set_instance_color(i, Color(col, (1.0 - t) * 0.82))
	_previous_count = visible_count

var _previous_count := 0

func _add_prop(scene: PackedScene) -> Node3D:
	if scene == null or not scene.can_instantiate():
		return null
	var instance := scene.instantiate()
	if not is_instance_valid(instance):
		return null
	# 先保留未转换的根节点，避免错误的资源类型在 as Node3D 后丢失唯一引用。
	if not instance is Node3D or not _node_available(visual_root):
		instance.free()
		return null
	visual_root.add_child(instance)
	if instance.get_parent() == null:
		instance.free()
		return null
	return instance as Node3D

func _build_visual() -> void:
	match proj_type:
		"giant_whale":
			# 招牌大招：2.8~3.2 倍人物大的发光蓝鲸 + swim_surge 游动摆尾 + 破浪水幕锥形罩 + 尾流波纹环!
			var w := _add_prop(_whale_scene)
			if w != null:
				w.scale = Vector3.ONE * 1.15  # 原模型已 5.0m 长 ≈ 2.94× 人物身高!
				w.rotation.y = PI  # 修正 glTF +Z 朝前匹配 look_at(-Z)!
				anim_player = _find_anim_player(w)
				if anim_player != null and anim_player.get_animation_list().size() > 0:
					# 优先播放 swim_surge 游动摆尾动画
					var pick: StringName = anim_player.get_animation_list()[0]
					for an in anim_player.get_animation_list():
						if String(an).to_lower().contains("swim"):
							pick = an
							break
					var a := anim_player.get_animation(pick)
					if a: a.loop_mode = Animation.LOOP_LINEAR
					anim_player.play(pick)
					anim_player.speed_scale = 2.1
			# 头部破浪水幕锥形半透明能量罩（Shader 流动水纹，朝向前方 -Z）
			if _bow_shader == null:
				_bow_shader = Shader.new()
				_bow_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;

void fragment() {
	float flow = sin(UV.y * 24.0 - u_time * 9.0 + sin(UV.x * 18.0 + u_time * 5.0) * 1.5) * 0.5 + 0.5;
	float flow2 = sin(UV.y * 11.0 - u_time * 6.0 + UV.x * 6.0) * 0.5 + 0.5;
	vec3 col = mix(vec3(0.30, 0.85, 1.0), vec3(0.88, 0.98, 1.0), flow * 0.7 + flow2 * 0.3);
	float a = (0.14 + flow * 0.22 + flow2 * 0.08) * (1.0 - UV.y * 0.45);
	ALBEDO = col * 0.95;
	ALPHA = a;
}
"""
			bow_shield_mat = ShaderMaterial.new()
			bow_shield_mat.shader = _bow_shader
			bow_shield = MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.12
			cone.bottom_radius = 1.75
			cone.height = 3.4
			cone.radial_segments = 32
			cone.cap_top = false
			cone.cap_bottom = false
			bow_shield.mesh = cone
			bow_shield.rotation_degrees.x = -90.0  # 锥尖朝向前方 -Z
			bow_shield.position = Vector3(0, 0, -2.9)
			bow_shield.material_override = bow_shield_mat
			visual_root.add_child(bow_shield)
			# 两侧尾流波纹环 ×2（脉动扩张的青白激浪能量环）
			for i in range(2):
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 1.65 + i * 0.5
				tm.outer_radius = 1.85 + i * 0.5
				var rmat := StandardMaterial3D.new()
				rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				rmat.albedo_color = Color(_primary.lerp(_accent, i * 0.6), 0.4)
				tm.rings = 48
				tm.ring_segments = 6
				ring.mesh = tm
				ring.rotation_degrees.x = 90.0
				ring.position.z = 1.0 + i * 1.4
				ring.material_override = rmat
				visual_root.add_child(ring)
				whale_rings.append(ring)
				whale_ring_mats.append(rmat)
			var light := OmniLight3D.new()
			light.light_color = Color(0.25, 0.82, 1.0)
			light.light_energy = 1.15
			light.omni_range = 10.5
			visual_root.add_child(light)

		"fengjin":
			# 招牌大招：与巨鲸同大的 3D 立体黑红钢印「封禁」双字 + 猩红警示光环 + 环绕电弧锁链!
			# 双面正读：去掉 PI 反转并移除中心红点，保证从发射者背后和对手迎面看都是端正的「封禁」!
			var fj := _add_prop(_fengjin_scene)
			if fj != null:
				fj.scale = Vector3.ONE * 1.02  # 5.3m 宽 × 3.05m 高 ≈ 2.6× 人物体量!
				fj.rotation.y = 0.0
			_build_seal()
			var halo := MeshInstance3D.new()
			var hm := TorusMesh.new()
			hm.inner_radius = 2.95
			hm.outer_radius = 3.16
			var hmat := StandardMaterial3D.new()
			hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hmat.albedo_color = Color(_primary, 0.48)
			halo.mesh = hm
			halo.rotation_degrees.x = 90.0
			halo.position.z = 0.0
			halo.material_override = hmat
			visual_root.add_child(halo)
			# 环绕四周跳跃的猩红警示电弧 / 锁链光环（4 条旋转能量短弧，XY 平面面向相机）
			fengjin_arc_root = Node3D.new()
			visual_root.add_child(fengjin_arc_root)
			for i in range(4):
				var arc := _make_arc_band(3.35, 3.62, 62.0, 10, Color(1.0, 0.14, 0.20, 0.9))
				arc.rotation.z = deg_to_rad(float(i) * 90.0 + 22.0)
				fengjin_arc_root.add_child(arc)
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.12, 0.16)
			light.light_energy = 1.1
			light.omni_range = 11.0
			visual_root.add_child(light)

		"gemini_star", "gemini_super_star":
			var is_big := proj_type == "gemini_super_star"
			if is_big:
				_build_orbit()
			var st := _add_prop(_star_scene)
			if st != null:
				st.scale = Vector3.ONE * (1.25 if is_big else 0.56)
			# 十字交叉柔和紫粉星芒片（billboard 始终朝相机，晶莹四芒星辉）
			if _flare_shader == null:
				_flare_shader = Shader.new()
				_flare_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;
uniform vec4 u_col : source_color = vec4(0.82, 0.48, 1.0, 1.0);

void vertex() {
	mat4 bb = mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	MODELVIEW_MATRIX[0].xyz *= sx;
	MODELVIEW_MATRIX[1].xyz *= sy;
}

void fragment() {
	vec2 c = UV - 0.5;
	float d = length(c);
	float core = exp(-d * 9.0);
	float flare = max(exp(-abs(c.x) * 26.0), exp(-abs(c.y) * 26.0)) * exp(-d * 4.5);
	float tw = 0.85 + 0.15 * sin(u_time * 10.0);
	float a = clamp((core * 1.1 + flare * 0.9) * tw, 0.0, 1.0);
	vec3 col = mix(u_col.rgb, vec3(1.0, 0.85, 1.0), core * 0.7);
	ALBEDO = col * 0.94;
	ALPHA = a * u_col.a * 0.82;
}
"""
			star_flare_mat = ShaderMaterial.new()
			star_flare_mat.shader = _flare_shader
			star_flare_mat.set_shader_parameter("u_col", Color(0.82, 0.48, 1.0) if is_big else Color(0.70, 0.55, 1.0))
			var flare := MeshInstance3D.new()
			var fpm := QuadMesh.new()
			fpm.size = Vector2(4.4, 4.4) if is_big else Vector2(2.0, 2.0)
			flare.mesh = fpm
			flare.material_override = star_flare_mat
			visual_root.add_child(flare)
			var glow := OmniLight3D.new()
			glow.light_color = Color(0.75, 0.42, 1.0)
			glow.light_energy = 1.1 if is_big else 0.55
			glow.omni_range = 7.0 if is_big else 3.5
			visual_root.add_child(glow)

		"blade", "page", "claude":
			_build_bolt()
			# Claude 书页光刃：弯弧新月能量刃造型（主刃弧 + 多片渐变拖尾弧片）
			var main_blade := _make_arc_band(0.55, 1.12, 150.0, 18, Color(tint_color.r, tint_color.g, tint_color.b, 0.98))
			visual_root.add_child(main_blade)
			# 刃口内侧亮白芯
			var core_blade := _make_arc_band(0.55, 0.78, 150.0, 18, Color(_accent, 0.9))
			core_blade.position.z = -0.02
			visual_root.add_child(core_blade)
			# 渐变拖尾弧片（错位跟随，层层衰减）
			for i in range(3):
				var fade := 0.5 - float(i) * 0.14
				var trail := _make_arc_band(0.55, 1.12, 150.0 - float(i) * 22.0, 14, Color(tint_color.r, tint_color.g, tint_color.b, fade))
				trail.position.z = 0.18 + float(i) * 0.22
				trail.rotation.z = deg_to_rad(10.0 + float(i) * 14.0)
				visual_root.add_child(trail)
				blade_trail_mats.append(trail.material_override as StandardMaterial3D)

		"vortex", "whirlpool":
			_build_vortex()
		_:
			_build_bolt()

func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var found := _find_anim_player(c)
		if found != null:
			return found
	return null

func _spawn_impact_rings(pos: Vector3) -> void:
	var parent := get_parent() as Node3D
	if not _node_available(parent):
		return
	var outer := Color(0.32, 0.83, 0.95)
	var end_tint := Color.TRANSPARENT
	match proj_type:
		"fengjin":
			outer = Color(0.95, 0.61, 0.12)
		"gemini_super_star":
			outer = Color(0.72, 0.36, 0.95)
			end_tint = Color(0.95, 0.78, 0.34)
		"giant_whale":
			pass
		_:
			StageProps.spawn_ring(parent, pos, Color(_primary, 0.84), 0.24, 1.32, 0.23)
			return
	var snap := outer.lerp(Color.WHITE, 0.82)
	StageProps.spawn_ring(parent, pos, Color(snap, 0.82), 0.42, 2.15, 0.22, Vector3(-0.48, 0, 0.19))
	StageProps.spawn_ring(parent, pos, Color(outer, 0.86), 0.68, 3.45, 0.28, Vector3(0.32, 0, -0.14), 0.0, end_tint)

func _resolve_clashes() -> void:
	if is_queued_for_deletion() or not is_inside_tree():
		return
	if not _node_available(owner_fighter) or get_tree().get_node_count_in_group("projectiles") < 2:
		return
	for node in get_tree().get_nodes_in_group("projectiles"):
		if not _node_available(node) or node == self:
			continue
		var other := node as Projectile
		if other == null or other.arena_ref != arena_ref:
			continue
		if _heavy_bolt and other._heavy_bolt:
			continue
		var reach := radius + other.radius
		if global_position.distance_squared_to(other.global_position) > reach * reach:
			continue
		var enemy := other.owner_fighter
		if not _node_available(enemy) or enemy == owner_fighter:
			continue
		if owner_fighter is FighterController and enemy is FighterController:
			if GameState.are_allies(owner_fighter.team_id, enemy.team_id, GameState.match_format):
				continue
		var contact := global_position.lerp(other.global_position, radius / maxf(reach, 0.001))
		var second := other._primary if other._primary != _primary else other._accent
		if _heavy_bolt or other._heavy_bolt:
			var heavy := self if _heavy_bolt else other
			heavy._impact(contact, false, true)
			heavy._request_hitstop(0.045)
		else:
			StageProps.spawn_ring(get_parent(), contact, Color(_primary, 0.86), 0.28, 1.85, 0.26)
			StageProps.spawn_ring(get_parent(), contact, Color(second, 0.86), 0.28, 1.65, 0.24, Vector3(PI / 2.0, 0, 0))
		if _node_available(arena_ref) and arena_ref.has_method("spawn_fx_burst"):
			arena_ref.spawn_fx_burst(contact, _primary, 8, 0.34, 0.22)
			arena_ref.spawn_fx_burst(contact, second.lightened(0.25), 6, 0.24, 0.16)
		if _node_available(AudioManager):
			AudioManager.play_projectile_clash()
		var now_ms := Time.get_ticks_msec()
		if now_ms - _last_clash_popup_ms >= 360 and _node_available(arena_ref) and arena_ref.has_method("spawn_status_text"):
			_last_clash_popup_ms = now_ms
			if _heavy_bolt or other._heavy_bolt:
				arena_ref.spawn_status_text(contact, "破弹!", Color("#FFD466"))
				if _node_available(AudioManager) and AudioManager.camera_shake_enabled and arena_ref.get("shake_amount") != null:
					arena_ref.shake_amount = maxf(float(arena_ref.shake_amount), 0.14)
			else:
				arena_ref.spawn_status_text(contact, "弹道对拼!", Color("#9AEBFF"))
		if not other._heavy_bolt:
			other.queue_free()
		if not _heavy_bolt:
			queue_free()
			return

func _lost_context() -> bool:
	if not is_same(owner_fighter, null) and not _node_available(owner_fighter):
		return true
	return not is_same(arena_ref, null) and not _node_available(arena_ref)

func _process(delta: float) -> void:
	if not _node_available(self):
		return
	if _lost_context() or not _node_available(visual_root) or _wake == null:
		queue_free()
		return
	age += delta
	life_left -= delta
	if life_left <= 0.0:
		_spawn_expire_burst()
		queue_free()
		return

	# 防穿模：调用方未提供 grace_rids 时，首帧自动补全一次视线评估（零遗漏）。
	if not _sight_evaluated:
		_auto_eval_sight()

	# 可选软追踪（目标倒地后停止拐弯鞭尸）
	if not _node_available(homing_target) or bool(homing_target.get("is_dead")):
		homing_target = null
	elif homing_strength > 0.0:
		var target_pos: Vector3 = homing_target.global_position + Vector3(0, 1.0, 0)
		var to_t := (target_pos - global_position).normalized()
		direction = direction.lerp(to_t, minf(1.0, homing_strength * delta)).normalized()
		_orient_to_dir()

	var prev: Vector3 = global_position
	_prev_pos = prev
	_has_prev_pos = true
	global_position += direction * speed * delta
	if _ground_ring != null:
		_sync_ground_ring()

	# 炫酷飞行姿态
	if proj_type == "gemini_star" or proj_type == "gemini_super_star":
		visual_root.rotation.z += delta * 16.0  # 更凌厉的自转
		if star_flare_mat:
			star_flare_mat.set_shader_parameter("u_time", age)
	elif proj_type == "fengjin":
		# 始终让「封禁」正面朝向当前相机 -> 发射者/对手/旁观者永远看到端正清晰的「封禁」二字！
		var cam := get_viewport().get_camera_3d()
		if _node_available(cam):
			var cp := Vector3(cam.global_position.x, visual_root.global_position.y, cam.global_position.z)
			if cp.distance_squared_to(visual_root.global_position) > 0.2:
				visual_root.look_at(cp, Vector3.UP)
				visual_root.rotate_y(PI)
		var s := 1.0 + sin(age * 16.0) * 0.035
		visual_root.scale = Vector3.ONE * s
		# 猩红电弧锁链光环高速旋转 + 跳跃闪烁
		if _node_available(fengjin_arc_root):
			fengjin_arc_root.rotation.z += delta * 4.2
			var flick := 0.7 + 0.3 * sin(age * 22.0) * sin(age * 7.3)
			fengjin_arc_root.scale = Vector3.ONE * (1.0 + 0.06 * sin(age * 12.0))
			for arc in fengjin_arc_root.get_children():
				var arc3d := arc as Node3D
				if _node_available(arc3d):
					arc3d.visible = flick > 0.45 or int(age * 20.0 + arc3d.rotation.z) % 3 != 0
	elif proj_type == "giant_whale":
		# 巨鲸优雅上下起伏破浪飞行
		visual_root.position.y = sin(age * 6.5) * 0.24
		# 破浪水幕 Shader 时间推进
		if bow_shield_mat:
			bow_shield_mat.set_shader_parameter("u_time", age)
		# 尾流波纹环脉动扩张呼吸
		for i in range(whale_rings.size()):
			if not _node_available(whale_rings[i]):
				continue
			var phase := fposmod(age * 1.65 + i * 0.5, 1.0)
			whale_rings[i].position.z = 1.1 + phase * 3.7
			whale_rings[i].scale = Vector3.ONE * (0.55 + phase * 0.66)
			whale_ring_mats[i].albedo_color.a = 0.44 * sin(phase * PI)
		visual_root.rotation.y = sin(age * 8.0) * 0.09
		visual_root.rotation.x = cos(age * 8.0) * 0.055
	elif proj_type in ["blade", "page", "claude"]:
		# 新月能量刃绕飞行轴凌厉滚转
		visual_root.rotation.z += delta * 9.0

	_update_wake(delta)

	# 边界检测（安全读取当前活动场地半径，并兼容具体舞台的 arena_builder 半径）
	var stage_r: float = _get_arena_boundary_radius()
	var flat_r := Vector2(global_position.x, global_position.z).length()
	if flat_r > stage_r + 2.5 or global_position.y < -4.0:
		_spawn_expire_burst()
		queue_free()
		return

	if is_in_group("projectiles"):
		_resolve_clashes()
		if is_queued_for_deletion():
			return

	# 可破坏掩体 / 散热核心命中判定
	if _node_available(arena_ref) and _node_available(arena_ref.get("arena_builder")) and arena_ref.arena_builder.has_method("query_hit_destructibles"):
		var hit_cnt: int = arena_ref.arena_builder.query_hit_destructibles(global_position, radius, damage)
		# 散热核心爆炸可同步触发 KO，_clear_attacks 已经把正在执行的弹体标记删除。
		if not _node_available(self) or _lost_context():
			return
		if hit_cnt > 0 and age >= _prop_fx_ready:
			_prop_fx_ready = age + 0.12
			_impact(global_position)
		if hit_cnt > 0 and not pierce:
			queue_free()
			return

	# 防穿模：prev -> 当前位置实时扫掠。被实体大墙或小掩体完全挡住时碰撞爆散，绝不穿墙。
	if _has_prev_pos:
		var sight_world: World3D = get_world_3d()
		if sight_world != null and _sweep_obstacle(sight_world, _prev_pos):
			return

	# 命中判定（支持 2v2 友伤免疫与 4 人混战）
	if _node_available(arena_ref) and arena_ref.has_method("get_fighters"):
		for f in arena_ref.get_fighters():
			if not _node_available(f) or f == owner_fighter or f in hit_targets:
				continue
			if owner_fighter is FighterController and f is FighterController:
				if GameState.are_allies((owner_fighter as FighterController).team_id, (f as FighterController).team_id, GameState.match_format):
					continue
			if f.is_dead or f.invuln_timer > 0.0:
				continue
			var f_center: Vector3 = f.global_position + Vector3(0, 0.95, 0)
			if global_position.distance_to(f_center) <= radius + 0.72:
				hit_targets.append(f)
				_on_hit(f)
				if not _node_available(self):
					return
				if not pierce or _lost_context():
					queue_free()
					return

# 防穿模：调用方未提供 grace_rids 时，首帧自动补全一次视线评估。
func _auto_eval_sight() -> void:
	_sight_evaluated = true
	var world: World3D = get_world_3d()
	if world == null:
		return
	var target: Node = homing_target
	if not _node_available(target):
		var opponent: Variant = null
		if _node_available(owner_fighter):
			opponent = owner_fighter.get("opponent")
		if _node_available(opponent):
			target = opponent
	if not _node_available(target):
		return
	var target_pos: Vector3 = target.global_position + Vector3(0, 1.0, 0)
	var exclude: Array[RID] = []
	if _node_available(owner_fighter) and owner_fighter.has_method("get_rid"):
		exclude.append(owner_fighter.get_rid())
	var result: Dictionary = ObstacleSight.evaluate_shot(world, global_position, target_pos, exclude)
	var rids: Variant = result.get("grace_rids", null)
	if rids is Array:
		for item in rids:
			if item is RID:
				grace_rids.append(item)


# 防穿模：prev -> 当前位置扫掠。命中实体大墙（未放行）或小掩体时碰撞爆散并返回 true。
func _sweep_obstacle(world: World3D, prev: Vector3) -> bool:
	if not _node_available(self) or is_queued_for_deletion():
		return false
	var delta_vec: Vector3 = global_position - prev
	if delta_vec.length_squared() < 0.00000001:
		return false
	var query := PhysicsRayQueryParameters3D.create(prev, global_position)
	query.collision_mask = 1
	query.collide_with_bodies = true
	query.collide_with_areas = false
	var exclude: Array[RID] = []
	for item in grace_rids:
		exclude.append(item)
	if _node_available(owner_fighter) and owner_fighter.has_method("get_rid"):
		exclude.append(owner_fighter.get_rid())
	query.exclude = exclude
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	if space == null:
		return false
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return false
	var collider: Object = hit.get("collider")
	var normal: Vector3 = hit.get("normal", Vector3.UP)
	# 垂直下砸时允许命中屋顶/地面；平飞时忽略平坦地面，避免空旷地带误伤。
	if ObstacleSight.is_ground_or_floor(collider, normal) and direction.y >= -0.35:
		return false
	if ObstacleSight.is_small_cover(collider) or ObstacleSight.is_large_structure(collider):
		var hit_pos: Vector3 = hit["position"]
		global_position = hit_pos
		_impact(hit_pos, false)
		queue_free()
		return true
	return false


func _impact(pos: Vector3, fighter_hit: bool = false, heavy_clash: bool = false) -> void:
	if not _node_available(self) or not _node_available(arena_ref):
		return
	var p := Feel.get_projectile_profile(proj_type)
	var id: String = IMPACT_PALETTES.get(proj_type, "default")
	var palette := Feel.get_accent_pair(id)
	var primary: Color = palette.rim if id == "chatgpt" else palette.primary
	var core: Color = palette.rim if id == "whale" else palette.core
	var hit_dir := Feel.safe_hit_dir(Vector3.ZERO, direction)
	var heavy := fighter_hit and proj_type in HEAVY_IMPACT_TYPES
	var skill := Feel.get_skill_profile(id, "E" if heavy else "Q")
	var low := _is_low_perf()
	var ring_count: int = skill.cast_ring_count if heavy and not low else 1
	# ArenaMain adds a white center and halves sparks in performance mode.
	var ring_scale: float = p.wave_size / (1.3 + 0.48 * ring_count)
	var spark_count: int = p.spark_count if fighter_hit else ceili(p.spark_count * 0.5)
	if arena_ref.has_method("spawn_combat_burst"):
		arena_ref.spawn_combat_burst(pos, hit_dir, primary, core, ring_scale, ring_count, spark_count, heavy and not low and skill.ground_ripple)
	elif is_inside_tree():
		_spawn_impact_rings(pos)
	if not _node_available(arena_ref):
		return
	if (fighter_hit or heavy_clash) and proj_type in ["giant_whale", "dragon", "fengjin"]:
		VfxLib.spawn_lightning_strike(arena_ref, pos, 0.72, low)
	if not fighter_hit:
		return
	if proj_type in ["gemini_star", "gemini_super_star"]:
		VfxLib.spawn_dark_orb_impact(arena_ref, pos, 0.72 if proj_type == "gemini_super_star" else 0.45, low)
	if arena_ref.has_method("trigger_camera_punch"):
		arena_ref.trigger_camera_punch(hit_dir, p.shake, skill.cast_fov_kick)
	elif arena_ref.has_method("add_screen_shake"):
		arena_ref.add_screen_shake(p.shake)
	_request_hitstop(p.hitstop)
	if proj_type == "fengjin" and not low:
		_spawn_fengjin_cross(pos)

func _on_hit(target: Node) -> void:
	if not _node_available(self) or not _node_available(target) or _lost_context():
		return
	var hit_pos: Vector3 = target.global_position
	var kb_dir := Vector3(direction.x, 0.0, direction.z).normalized()
	if kb_dir.length_squared() < 0.01:
		kb_dir = Vector3.FORWARD
	var hp_before: float = float(target.get("hp")) if target.get("hp") != null else -1.0
	target.take_hit(damage, kb_dir * knockback + Vector3(0, knockup, 0), proj_type in ["giant_whale", "fengjin", "gemini_super_star"], owner_fighter, silence_duration)
	if not _node_available(self) or not _node_available(arena_ref) or not _node_available(target):
		return
	var hp_after: Variant = target.get("hp")
	if hp_before >= 0.0 and hp_after != null and float(hp_after) >= hp_before:
		return
	match proj_type:
		"giant_whale":
			AudioManager.play("impact_whale", 3.0)
		"fengjin":
			AudioManager.play("impact_fengjin", 3.0)
		"gemini_super_star":
			AudioManager.play("hit_heavy", 1.5)
	var height := 1.2 if proj_type in HEAVY_BOLTS else 1.0
	_impact(hit_pos + Vector3.UP * height, true)

# 干净的命中止帧参数传递：单一 float 时长参数传给 trigger_hitstop，非战斗状态与训练场安全跳过。
func _request_hitstop(duration: float) -> void:
	if duration <= 0.0 or GameState.mode == GameState.GameMode.TRAINING:
		return
	if not _node_available(arena_ref) or not arena_ref.has_method("trigger_hitstop"):
		return
	if str(arena_ref.get("match_state")) != "fighting":
		return
	arena_ref.trigger_hitstop(float(duration))

## 封禁命中特效：面向相机的红色十字封条，瞬时展开后碎散
func _spawn_fengjin_cross(pos: Vector3) -> void:
	var parent := get_parent()
	if not _node_available(self) or not _node_available(parent):
		return
	var cross := Node3D.new()
	parent.add_child(cross)
	if not cross.is_inside_tree():
		cross.free()
		return
	cross.global_position = pos
	var bar_mats: Array[StandardMaterial3D] = []
	for i in range(2):
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(4.2, 0.7, 0.1)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(_primary, 0.86)
		bar.mesh = bm
		bar.material_override = mat
		bar.rotation.z = deg_to_rad(45.0 if i == 0 else -45.0)
		cross.add_child(bar)
		bar_mats.append(mat)
	# 面向当前相机，保证封条正面冲击感
	var cam := get_viewport().get_camera_3d()
	if _node_available(cam) and (cam.global_position - pos).cross(Vector3.UP).length_squared() > 0.000001:
		cross.look_at(cam.global_position, Vector3.UP)
	cross.scale = Vector3.ONE * 0.35
	# 十字命中特效比弹体活得久，Tween 仅绑定十字本身。提前离树时同时终止材质插值。
	var tw := cross.create_tween()
	cross.tree_exiting.connect(tw.kill, Object.CONNECT_ONE_SHOT)
	tw.set_parallel(true)
	tw.tween_property(cross, "scale", Vector3.ONE * 1.9, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for bm2 in bar_mats:
		tw.tween_property(bm2, "albedo_color:a", 0.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(cross.queue_free)

func _spawn_expire_burst() -> void:
	if not is_inside_tree():
		return
	if proj_type in HEAVY_BOLTS:
		_impact(global_position)
	else:
		_spawn_impact_rings(global_position)
