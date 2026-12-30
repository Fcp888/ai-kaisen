extends Node3D
class_name DomainOverlay
## 单人领域固定在施法点，对顶固定在双方中点。阵盘、穹顶和幕墙共用领域相对坐标。

const EXPAND_SECONDS := 0.42
const EXPIRY_SECONDS := 1.2
const SHATTER_SECONDS := 0.55
const SPARK_SECONDS := 0.50
const TICK_SECONDS := 0.45
const MERIDIANS := 12
const NODE_RADIUS := 25.0
const BASE_RADIUS := GameState.DOMAIN_RADIUS_OPEN
const LATITUDE_FRACTIONS := [0.22, 0.44, 0.64, 0.80]

var arena_ref: ArenaBuilder = null
var owner_fighter: Node = null
var challenger_fighter: Node = null
var center_pos: Vector3 = Vector3.ZERO
var is_active: bool = false
var clash_active: bool = false
var clash_balance: float = 0.0
var clash_duration_left: float = 0.0
var duration_left: float = 0.0
var total_duration: float = 6.0
var active_char_id: String = "chatgpt"
var challenger_char_id: String = ""
var active_radius: float = GameState.DOMAIN_RADIUS_OPEN
var is_closed_barrier: bool = true

var domain_title: String = ""
var challenger_title: String = ""
var expand: float = 0.0
var _elapsed := 0.0
var _activation_id := 0
var _tick_time := 0.0
var _shatter := -1.0
var _accent: Color
var _ink: Color
var _materials: Array[ShaderMaterial] = []
var _timed_materials: Array[ShaderMaterial] = []
var _last_expand := -1.0
var _last_split := INF
var _last_blend := -1.0
var _last_radius := -1.0
var _low_perf := false
var _next_quality_check := 0.0
var _floor_mat: ShaderMaterial
var _mote_mat: ShaderMaterial
var _floor_mesh: PlaneMesh
var _curtain: MeshInstance3D
var _curtain_mesh: QuadMesh
var _canopy: Node3D
var _expiry_ring: MeshInstance3D
var _expiry_mat: StandardMaterial3D
var _sparks: MultiMeshInstance3D
var _motes: MultiMeshInstance3D
var _pillars: MultiMeshInstance3D
var _meridians: MultiMeshInstance3D
var _lat_rings: MultiMeshInstance3D
var _open_beam: MeshInstance3D
var _barrier_sheen: MeshInstance3D
var _halo_nodes: Array[MeshInstance3D] = []
var _halo_base_radii: Array[float] = []
var _halo_base_heights: Array[float] = []

# ---- 第三批 MIT 领域着色器叠层（batch3，缺失时安全降级） ----
const MAGIC_DRAW_SECONDS := 0.95
const RIPPLE_SECONDS := 0.55
const SW_RING_SECONDS := 0.85
var _headless := false
var _magic_circle: MeshInstance3D = null
var _magic_mat: ShaderMaterial = null
var _magic_mesh: PlaneMesh = null
var _magic_draw_t: float = -1.0
var _shield: MeshInstance3D = null
var _shield_mat: ShaderMaterial = null
var _shield_mesh: SphereMesh = null
var _ripple_t: float = -1.0
var _sw_ring: MeshInstance3D = null
var _sw_mat: ShaderMaterial = null
var _sw_mesh: PlaneMesh = null
var _sw_t: float = -1.0
var _arcs: Array[MeshInstance3D] = []
var _arc_mats: Array[ShaderMaterial] = []

# 独立领域着色器（由原内联 GLSL 抽离至 res://shaders/domain_*.gdshader，预加载并全局共享缓存）。
const SHADER_GROUND: Shader = preload("res://shaders/domain_ground.gdshader")
const SHADER_HALO: Shader = preload("res://shaders/domain_halo.gdshader")
const SHADER_WIRE: Shader = preload("res://shaders/domain_wire.gdshader")
const SHADER_WALL: Shader = preload("res://shaders/domain_wall.gdshader")
const SHADER_MOTES: Shader = preload("res://shaders/domain_motes.gdshader")
const SHADER_BEAM: Shader = preload("res://shaders/domain_beam.gdshader")
const SHADER_SHEEN: Shader = preload("res://shaders/domain_sheen.gdshader")
const SHADER_SPARKS: Shader = preload("res://shaders/domain_sparks.gdshader")

func _build_motes() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.22, 0.36)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = 48
	for i in range(batch.instance_count):
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	_mote_mat = _material(SHADER_MOTES)
	_motes = MultiMeshInstance3D.new()
	_motes.name = "RisingMotes"
	_motes.multimesh = batch
	_motes.material_override = _mote_mat
	_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_canopy.add_child(_motes)


func _ready() -> void:
	_floor_mat = _material(SHADER_GROUND)
	_floor_mat.render_priority = -10
	var floor_disc := _disc("Formation", (active_radius + 1.0) * 2.0, 0.09, _floor_mat, self)
	_floor_mesh = floor_disc.mesh as PlaneMesh
	_canopy = Node3D.new()
	_canopy.name = "Canopy"
	add_child(_canopy)
	_halo(SHADER_HALO, 22.0, 11.5, 8, 0.095)
	_halo(SHADER_HALO, 16.0, 18.0, 6, -0.135)
	_build_cage()
	_build_barrier_sheen()
	_build_sparks()
	_build_curtain()
	_build_motes()
	_build_open_beam()
	_headless = DisplayServer.get_name() == "headless"
	_build_batch3_layers()
	if is_active:
		# 入树前已收到施法请求，此时才能按父节点变换定位并初始化材质。
		_begin(total_duration)
		return
	_apply_radius()
	visible = false
	set_process(false)


func _material(shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	if OS.has_feature("mobile"):
		# 移动端幕墙只有 96 段，所有图层必须按相同节距采样接缝。
		mat.set_shader_parameter("u_curtain_cells", 96.0)
	_materials.append(mat)
	return mat


func _disc(label: String, diameter: float, height: float, mat: ShaderMaterial, parent: Node3D) -> MeshInstance3D:
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * diameter
	var disc := MeshInstance3D.new()
	disc.name = label
	disc.mesh = plane
	disc.position.y = height
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(disc)
	return disc


func _halo(shader: Shader, radius: float, height: float, sides: int, speed: float) -> void:
	var mat := _material(shader)
	mat.set_shader_parameter("u_sides", float(sides))
	mat.set_shader_parameter("u_speed", speed)
	var disc := _disc("Halo%d" % sides, radius * 2.0, height, mat, _canopy)
	_halo_nodes.append(disc)
	_halo_base_radii.append(radius)
	_halo_base_heights.append(height)


func _wire_batch(mesh: Mesh, count: int, shader: Shader, pillar: bool, label: String) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = count
	for i in range(count):
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	var mat := _material(shader)
	mat.set_shader_parameter("u_pillar", pillar)
	var geometry := MultiMeshInstance3D.new()
	geometry.name = label
	geometry.multimesh = batch
	geometry.material_override = mat
	geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_canopy.add_child(geometry)
	return geometry


func _build_cage() -> void:
	var shader: Shader = SHADER_WIRE
	var lance := BoxMesh.new()
	lance.size = Vector3(0.08, 18.0, 0.08)
	var arc := TorusMesh.new()
	arc.outer_radius = NODE_RADIUS + 0.03
	arc.inner_radius = NODE_RADIUS - 0.03
	arc.rings = 128
	arc.ring_segments = 6
	# 复用穹顶经线的圆环，在阵柱间水平点亮。
	_expiry_ring = MeshInstance3D.new()
	_expiry_ring.name = "ExpiryRing"
	_expiry_ring.mesh = arc
	_expiry_ring.position.y = 1.6
	_expiry_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_expiry_mat = StandardMaterial3D.new()
	_expiry_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_expiry_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_expiry_ring.material_override = _expiry_mat
	_expiry_ring.visible = false
	_canopy.add_child(_expiry_ring)
	# 一次批绘阵柱、经线与封闭结界纬线环；开放式领域仅隐藏这组笼壁。
	_pillars = _wire_batch(lance, MERIDIANS, shader, true, "Pillars")
	_meridians = _wire_batch(arc, MERIDIANS, shader, false, "Meridians")
	_lat_rings = _wire_batch(arc, LATITUDE_FRACTIONS.size(), shader, false, "LatitudeRings")


func _cage_aabb() -> AABB:
	var extent := active_radius + 1.0
	return AABB(Vector3(-extent, 0.0, -extent), Vector3(extent * 2.0, active_radius + 2.0, extent * 2.0))


func _update_cage_transforms() -> void:
	var unit := active_radius / NODE_RADIUS
	if _pillars != null:
		var batch := _pillars.multimesh
		for i in range(MERIDIANS):
			var angle := TAU * i / MERIDIANS
			var basis := Basis.IDENTITY.scaled(Vector3.ONE * unit)
			var origin := Vector3(active_radius, 9.0 * unit + 0.09, 0.0).rotated(Vector3.UP, angle)
			batch.set_instance_transform(i, Transform3D(basis, origin))
		batch.custom_aabb = _cage_aabb()
	if _meridians != null:
		var batch := _meridians.multimesh
		for i in range(MERIDIANS):
			var angle := TAU * i / MERIDIANS
			var basis := (Basis(Vector3.UP, angle * 0.5) * Basis(Vector3.RIGHT, PI * 0.5)).scaled(Vector3.ONE * unit)
			batch.set_instance_transform(i, Transform3D(basis, Vector3(0.0, 0.09, 0.0)))
		batch.custom_aabb = _cage_aabb()
	if _lat_rings != null:
		var batch := _lat_rings.multimesh
		for i in range(LATITUDE_FRACTIONS.size()):
			var h: float = float(LATITUDE_FRACTIONS[i]) * active_radius
			var ring_radius: float = sqrt(maxf(0.0, active_radius * active_radius - h * h))
			var s: float = ring_radius / NODE_RADIUS
			var basis := Basis.IDENTITY.scaled(Vector3(s, 1.0, s))
			batch.set_instance_transform(i, Transform3D(basis, Vector3(0.0, h + 0.09, 0.0)))
		batch.custom_aabb = _cage_aabb()


func _apply_radius() -> void:
	# 破碎会隐藏各层，同半径重开也要恢复显隐和已收缩的倒计时环。
	_expiry_ring.scale = Vector3.ONE * (active_radius / NODE_RADIUS)
	_pillars.visible = is_closed_barrier
	_meridians.visible = is_closed_barrier
	_lat_rings.visible = is_closed_barrier
	_open_beam.visible = not is_closed_barrier
	_floor_mat.set_shader_parameter("u_closed_barrier", is_closed_barrier)
	if _shield != null:
		_shield.visible = is_closed_barrier and is_active
	if active_radius == _last_radius:
		return
	_last_radius = active_radius
	var factor := active_radius / BASE_RADIUS
	for mat in _materials:
		mat.set_shader_parameter("u_radius", active_radius)
	if _floor_mesh != null:
		_floor_mesh.size = Vector2.ONE * (active_radius + 1.0) * 2.0
	for i in range(_halo_nodes.size()):
		var node := _halo_nodes[i]
		var hr: float = _halo_base_radii[i] * factor
		var plane := node.mesh as PlaneMesh
		if plane != null:
			plane.size = Vector2.ONE * hr * 2.0
		node.position.y = _halo_base_heights[i] * factor
		var mat := node.material_override as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("u_radius", hr)
	_update_cage_transforms()
	if _curtain_mesh != null:
		_curtain_mesh.size = Vector2(active_radius * 2.0, 14.0)
	if _motes != null:
		# 位置由顶点着色器生成，剔除范围须覆盖整个阵盘。
		_motes.multimesh.custom_aabb = AABB(Vector3(-active_radius, 0.0, -active_radius), Vector3(active_radius * 2.0, 10.0, active_radius * 2.0))
	if _barrier_sheen != null:
		var sphere := _barrier_sheen.mesh as SphereMesh
		if sphere != null:
			sphere.radius = active_radius
			sphere.height = active_radius * 2.0
	# batch3 叠层尺寸同步：法阵 / 结界球 / 冲击环随 active_radius 缩放。
	if _magic_mesh != null:
		_magic_mesh.size = Vector2.ONE * active_radius * 2.0
	if _shield_mesh != null:
		_shield_mesh.radius = active_radius
		_shield_mesh.height = active_radius * 2.0
	if _shield_mat != null:
		_shield_mat.set_shader_parameter("mesh_radius", active_radius)
	if _sw_mesh != null:
		_sw_mesh.size = Vector2.ONE * active_radius * 2.05


func _apply_detail(low: bool) -> void:
	_low_perf = low
	_timed_materials.clear()
	_timed_materials.append(_floor_mat)
	_timed_materials.append(_mote_mat)
	_motes.visible = true
	var count := _motes.multimesh.instance_count
	_motes.multimesh.visible_instance_count = count >> 1 if low else -1
	_mote_mat.set_shader_parameter("u_lanes", count * (0.25 if low else 0.5))
	_sparks.multimesh.visible_instance_count = _sparks.multimesh.instance_count >> 1 if low else -1
	# 保留主阵图、外侧天盘、笼壁或阵眼。低配省掉第二层天盘和全屏叠绘的符文。
	for i in _halo_nodes.size():
		var halo := _halo_nodes[i]
		halo.visible = not low or i == 0
		if halo.visible:
			_timed_materials.append(halo.material_override as ShaderMaterial)
	_barrier_sheen.visible = is_closed_barrier and not low
	if _magic_circle != null:
		_magic_circle.visible = not low
		_magic_draw_t = -1.0
		if not low:
			var progress := 1.0 if clash_active else minf(1.0, _elapsed / MAGIC_DRAW_SECONDS)
			_magic_mat.set_shader_parameter("progress", progress)
			if progress < 1.0:
				_magic_draw_t = _elapsed
	if not is_closed_barrier:
		_timed_materials.append(_open_beam.material_override as ShaderMaterial)
	# 单人封闭领域的阵柱、经纬线和球壳只有对顶接缝用到时间。
	if clash_active:
		for layer in [_pillars, _meridians, _lat_rings, _curtain, _barrier_sheen]:
			if layer.visible:
				_timed_materials.append(layer.material_override as ShaderMaterial)
	if low:
		for arc in _arcs:
			arc.visible = false


func _build_sparks() -> void:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = SHADER_SPARKS
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = QuadMesh.new()
	batch.instance_count = 16
	_sparks = MultiMeshInstance3D.new()
	_sparks.name = "PerimeterShards"
	_sparks.multimesh = batch
	_sparks.material_override = mat
	_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sparks.visible = false
	add_child(_sparks)


func _update_sparks() -> void:
	if not is_instance_valid(_sparks):
		return
	var t := minf(_shatter * SHATTER_SECONDS / SPARK_SECONDS, 1.0)
	_sparks.visible = not _headless and t < 1.0
	if not _sparks.visible:
		return
	var mat := _sparks.material_override as ShaderMaterial
	mat.set_shader_parameter("opacity", 1.0 - smoothstep(0.12, 1.0, t))
	var batch := _sparks.multimesh
	var travel := t * (2.0 - t)
	var count := batch.visible_instance_count if _low_perf else batch.instance_count
	var center := _expiry_ring.position
	var radius := NODE_RADIUS * _expiry_ring.scale.x
	for i in count:
		var radial := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / count)
		var bias := float((i * 7) % 16) / 15.0
		var pos := center + radial * (radius + travel * (3.2 + bias * 2.0))
		pos.y += lerpf(-0.65, 0.45, bias) + 0.4 * travel
		var width := Vector3.UP.rotated(radial, 0.68 if i % 2 else -0.68)
		var length := (1.65 + bias) * (1.0 - 0.6 * t)
		var axes := Basis(radial * length, width * 0.19, radial.cross(width))
		batch.set_instance_transform(i, Transform3D(axes, pos))


func _build_curtain() -> void:
	_curtain_mesh = QuadMesh.new()
	_curtain_mesh.size = Vector2(active_radius * 2.0, 14.0)
	# 移动端 GPU 顶点减负：幕墙横向细分 191 → 95；桌面保持原精度零视觉退化。
	_curtain_mesh.subdivide_width = 95 if OS.has_feature("mobile") else 191
	_curtain = MeshInstance3D.new()
	_curtain.name = "Territory"
	_curtain.mesh = _curtain_mesh
	_curtain.position.y = 7.09
	_curtain.rotation.y = PI * 0.5
	_curtain.extra_cull_margin = 0.3
	_curtain.material_override = _material(SHADER_WALL)
	_curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_curtain.visible = false
	_canopy.add_child(_curtain)


func _build_open_beam() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.65
	mesh.bottom_radius = 1.45
	mesh.height = 17.0
	mesh.radial_segments = 24
	mesh.rings = 1
	mesh.cap_top = false
	mesh.cap_bottom = false
	_open_beam = MeshInstance3D.new()
	_open_beam.name = "OpenEyeBeam"
	_open_beam.mesh = mesh
	_open_beam.position.y = 8.5
	_open_beam.material_override = _material(SHADER_BEAM)
	_open_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_canopy.add_child(_open_beam)


func _build_barrier_sheen() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = active_radius
	sphere.height = active_radius * 2.0
	# 移动端 GPU 顶点减负：球体细分 48×24 → 28×14（约 −55% 顶点）；桌面保持原精度。
	sphere.radial_segments = 28 if OS.has_feature("mobile") else 48
	sphere.rings = 14 if OS.has_feature("mobile") else 24
	_barrier_sheen = MeshInstance3D.new()
	_barrier_sheen.name = "BarrierSheen"
	_barrier_sheen.mesh = sphere
	var mat: ShaderMaterial = _material(SHADER_SHEEN)
	# 先于经纬阵壁绘制，让阵柱/经线始终压在能量壳之上保持锐利。
	mat.render_priority = -1
	_barrier_sheen.material_override = mat
	_barrier_sheen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_barrier_sheen.visible = false
	_canopy.add_child(_barrier_sheen)


# ====================== 第三批 MIT 领域叠层 ======================

func _load_batch3_shader(path: String) -> Shader:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Shader


## 法阵 / 结界球 / 冲击环 / 双电弧。任一着色器缺失即跳过该层，不影响其余层与既有契约。
## 材质不入 _materials（batch3 无 u_* uniform），由本组函数独立驱动。
func _build_batch3_layers() -> void:
	var magic_shader := _load_batch3_shader("res://assets/vfx_shaders/batch3/magic_circle_draw.gdshader")
	if magic_shader != null:
		_magic_mesh = PlaneMesh.new()
		_magic_mesh.size = Vector2.ONE * active_radius * 2.0
		_magic_mat = ShaderMaterial.new()
		_magic_mat.shader = magic_shader
		# depth=0：角色站圈内绝不视觉穿地；backing=0.20 克制不过黑，保留原阵盘底图层次。
		# brightness=0.85：符文线条锐利通透，圆心白光不吃掉圈内角色脚底轮廓。
		_magic_mat.set_shader_parameter("depth", 0.0)
		_magic_mat.set_shader_parameter("backing", 0.20)
		_magic_mat.set_shader_parameter("brightness", 0.85)
		_magic_mat.set_shader_parameter("spin_speed", 0.5)
		_magic_mat.set_shader_parameter("progress", 0.0)
		_magic_mat.set_shader_parameter("fade_out", 0.0)
		_magic_circle = MeshInstance3D.new()
		_magic_circle.name = "RuneCircle"
		_magic_circle.mesh = _magic_mesh
		_magic_circle.position.y = 0.065
		_magic_circle.material_override = _magic_mat
		_magic_circle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_magic_circle.visible = false
		_canopy.add_child(_magic_circle)
	var shield_shader := _load_batch3_shader("res://assets/vfx_shaders/batch3/energy_shield_ripple.gdshader")
	if shield_shader != null:
		_shield_mesh = SphereMesh.new()
		_shield_mesh.radius = active_radius
		_shield_mesh.height = active_radius * 2.0
		# 移动端 GPU 顶点减负：结界球细分 48×24 → 28×14（约 −55% 顶点）；桌面保持原精度。
		_shield_mesh.radial_segments = 28 if OS.has_feature("mobile") else 48
		_shield_mesh.rings = 14 if OS.has_feature("mobile") else 24
		_shield_mat = ShaderMaterial.new()
		_shield_mat.shader = shield_shader
		# 防过曝红线：低填充 + 低强度 + 细蜂窝线。
		_shield_mat.set_shader_parameter("fill", 0.035)
		_shield_mat.set_shader_parameter("intensity", 0.85)
		_shield_mat.set_shader_parameter("rim_strength", 1.15)
		_shield_mat.set_shader_parameter("line_width", 0.18)
		_shield_mat.set_shader_parameter("hex_scale", 8.0)
		_shield_mat.set_shader_parameter("rim_power", 3.0)
		_shield_mat.set_shader_parameter("flow_speed", 0.6)
		_shield_mat.set_shader_parameter("hit_width", 0.3)
		_shield_mat.set_shader_parameter("hit_progress", 1.0)
		_shield_mat.set_shader_parameter("appear", 0.0)
		_shield_mat.set_shader_parameter("mesh_radius", active_radius)
		_shield = MeshInstance3D.new()
		_shield.name = "HexBarrier"
		_shield.mesh = _shield_mesh
		_shield.material_override = _shield_mat
		_shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_shield.visible = false
		_canopy.add_child(_shield)
	var ring_shader := _load_batch3_shader("res://assets/vfx_shaders/batch3/shockwave_ring.gdshader")
	if ring_shader != null:
		_sw_mesh = PlaneMesh.new()
		_sw_mesh.size = Vector2.ONE * active_radius * 2.05
		_sw_mat = ShaderMaterial.new()
		_sw_mat.shader = ring_shader
		_sw_mat.set_shader_parameter("intensity", 2.0)
		_sw_mat.set_shader_parameter("thickness", 0.12)
		_sw_mat.set_shader_parameter("trail", 0.5)
		_sw_mat.set_shader_parameter("streaks", 0.6)
		_sw_mat.set_shader_parameter("progress", 0.0)
		_sw_ring = MeshInstance3D.new()
		_sw_ring.name = "BlastRing"
		_sw_ring.mesh = _sw_mesh
		_sw_ring.position.y = 0.09
		_sw_ring.material_override = _sw_mat
		_sw_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_sw_ring.visible = false
		_canopy.add_child(_sw_ring)
	var arc_shader := _load_batch3_shader("res://assets/vfx_shaders/batch3/lightning_arc.gdshader")
	if arc_shader != null:
		for i in range(2):
			var quad := QuadMesh.new()
			quad.size = Vector2.ONE
			var mat := ShaderMaterial.new()
			mat.shader = arc_shader
			mat.set_shader_parameter("seed", 17.0 if i == 0 else 63.0)
			mat.set_shader_parameter("intensity", 1.8)
			mat.set_shader_parameter("jaggedness", 0.8)
			mat.set_shader_parameter("restrike_rate", 14.0)
			mat.set_shader_parameter("duty", 0.9)
			var arc := MeshInstance3D.new()
			arc.name = "ClashArc%d" % i
			arc.mesh = quad
			arc.material_override = mat
			arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			arc.visible = false
			_canopy.add_child(arc)
			_arcs.append(arc)
			_arc_mats.append(mat)


func _is_low_perf_mode() -> bool:
	if OS.has_feature("mobile"):
		return true
	var arena := get_parent()
	if arena != null and arena.has_method("_is_low_perf"):
		return bool(arena.call("_is_low_perf"))
	return false


## 封闭结界命中涟漪：世界坐标 → 结界球局部坐标并投影到球面。开放领域 / 无头 / 低配安全空操作。
func trigger_barrier_ripple(world_pos: Vector3) -> void:
	if not is_active or not is_closed_barrier or not is_inside_tree():
		return
	if _shield == null or _shield_mat == null or not _shield.is_visible_in_tree():
		return
	if _headless or _low_perf:
		return
	if not world_pos.is_finite():
		return
	var local: Vector3 = _shield.to_local(world_pos)
	var dir: Vector3 = local.normalized() if local.length_squared() > 0.0001 else Vector3.RIGHT
	_shield_mat.set_shader_parameter("hit_position", dir * active_radius)
	_shield_mat.set_shader_parameter("hit_reach", clampf(active_radius * 0.32, 1.8, 4.0))
	_shield_mat.set_shader_parameter("hit_progress", 0.0)
	_ripple_t = 0.0


func _trigger_sw_ring() -> void:
	if _sw_ring == null or _sw_mat == null:
		return
	_sw_t = 0.0
	_sw_mat.set_shader_parameter("progress", 0.0)
	_sw_mat.set_shader_parameter("ring_color", _accent.lightened(0.25))
	_sw_mat.set_shader_parameter("trail_color", _accent)
	_sw_mat.set_shader_parameter("seed", randf() * 100.0)
	_sw_ring.visible = true


func _advance_sw_ring(delta: float) -> void:
	if _sw_t < 0.0 or _sw_ring == null or _sw_mat == null:
		return
	_sw_t += delta
	var p := clampf(_sw_t / SW_RING_SECONDS, 0.0, 1.0)
	_sw_mat.set_shader_parameter("progress", p)
	if p >= 1.0:
		_sw_t = -1.0
		_sw_ring.visible = false


func _update_batch3(delta: float) -> void:
	if _magic_draw_t >= 0.0:
		_magic_draw_t = _elapsed
		var p := clampf(_magic_draw_t / MAGIC_DRAW_SECONDS, 0.0, 1.0)
		_magic_mat.set_shader_parameter("progress", p)
		if p >= 1.0:
			_magic_draw_t = -1.0
	if _ripple_t >= 0.0:
		_ripple_t += delta
		var hp := clampf(_ripple_t / RIPPLE_SECONDS, 0.0, 1.0)
		_shield_mat.set_shader_parameter("hit_progress", hp)
		if hp >= 1.0:
			_ripple_t = -1.0
	if _sw_t >= 0.0:
		_advance_sw_ring(delta)
	if clash_active and not _low_perf and not _headless and not _arcs.is_empty():
		_update_arcs()


## 对顶双电弧：局部 X 轴从 a 指向 b、缩放 X 为距离、位置放中点（着色器文档约定）。
func _update_arcs() -> void:
	# 两道电弧只差高度，共用一次端点读取和正交基计算。
	var a := owner_fighter as Node3D
	var b := challenger_fighter as Node3D
	var start := center_pos - Vector3.RIGHT * active_radius * 0.25
	var end := center_pos + Vector3.RIGHT * active_radius * 0.25
	if is_instance_valid(a) and a.is_inside_tree() and is_instance_valid(b) and b.is_inside_tree():
		start = a.global_position
		end = b.global_position
	var d := end - start
	var dist_sq := d.length_squared()
	if not is_finite(dist_sq) or dist_sq < 0.05 * 0.05:
		for arc in _arcs:
			arc.visible = false
		return
	var x := d.normalized()
	# 近竖直时改用 RIGHT 做正交化，避免弧面退化。
	var ref := Vector3.UP if absf(x.y) < 0.99 else Vector3.RIGHT
	var y := (ref - x * x.dot(ref)).normalized()
	var axes := Basis(d, y, x.cross(y))
	var midpoint := start * 0.5 + end * 0.5
	for i in range(_arcs.size()):
		var arc := _arcs[i]
		var lift := 1.4 if i == 0 else 2.2
		var pose := Transform3D(axes, midpoint + Vector3.UP * lift)
		if arc.global_transform != pose:
			arc.global_transform = pose
		if not arc.visible:
			arc.visible = true


func _reset_batch3() -> void:
	_magic_draw_t = -1.0
	_ripple_t = -1.0
	_sw_t = -1.0
	if _magic_circle != null:
		_magic_circle.visible = false
	if _magic_mat != null:
		_magic_mat.set_shader_parameter("progress", 0.0)
		_magic_mat.set_shader_parameter("fade_out", 0.0)
	if _shield != null:
		_shield.visible = false
	if _shield_mat != null:
		_shield_mat.set_shader_parameter("appear", 0.0)
		_shield_mat.set_shader_parameter("hit_progress", 1.0)
	if _sw_ring != null:
		_sw_ring.visible = false
	for arc in _arcs:
		arc.visible = false


func _fighter_id(fighter: Node) -> String:
	if is_instance_valid(fighter) and "char_id" in fighter:
		var id: String = str(fighter.get("char_id"))
		if GameState.CHARACTERS.has(id):
			return id
	return "chatgpt"


func _fighter_ground_position(fighter: Node) -> Vector3:
	if not is_instance_valid(fighter) or not (fighter is Node3D):
		return Vector3.INF
	var body := fighter as Node3D
	var pos := body.global_position if body.is_inside_tree() else body.position
	return Vector3(pos.x, 0.0, pos.z)


func activate(caster: Node, center: Vector3, duration: float = 6.0, char_id: String = "", radius_override: float = -1.0, closed_barrier: bool = true, caster_slot: int = -1) -> void:
	owner_fighter = caster
	challenger_fighter = null
	active_char_id = char_id if not char_id.is_empty() else _fighter_id(caster)
	challenger_char_id = ""
	center_pos = Vector3(center.x, 0.0, center.z)
	if not center_pos.is_finite():
		center_pos = _fighter_ground_position(caster)
	clash_active = false
	if is_finite(radius_override) and radius_override > 0.0:
		active_radius = clampf(radius_override, 4.0, GameState.ARENA_RADIUS_GIANT)
		is_closed_barrier = closed_barrier
	else:
		# 槽位缺省时沿用全局模式，显式开放时也按最终形态取半径。
		var slot := caster_slot
		if slot < 0 and is_instance_valid(caster) and "fighter_slot" in caster:
			slot = int(caster.get("fighter_slot"))
		is_closed_barrier = closed_barrier and GameState.is_closed_domain(slot)
		active_radius = GameState.get_domain_radius(is_closed_barrier)
	expand = 0.0
	_begin(duration)


func start_clash(defender: Node, challenger: Node, duration: float = 5.0) -> void:
	owner_fighter = defender
	challenger_fighter = challenger
	active_char_id = _fighter_id(defender)
	challenger_char_id = _fighter_id(challenger)
	var first := _fighter_ground_position(defender)
	var second := _fighter_ground_position(challenger)
	# 单方有效时取该方位置，双方都不可用时沿用原领域圆心。
	if first.is_finite() and second.is_finite():
		center_pos = first * 0.5 + second * 0.5
	elif first.is_finite() or second.is_finite():
		center_pos = first if first.is_finite() else second
	clash_active = true
	# 对顶时取标准较大半径（25.5m），双方阵图不穿模。
	active_radius = GameState.DOMAIN_RADIUS_OPEN
	is_closed_barrier = true
	expand = 1.0
	_begin(duration)


func _begin(duration: float) -> void:
	if not is_finite(duration) or duration <= 0.0:
		cancel_all()
		return
	_activation_id += 1
	_elapsed = 0.0
	var arena_radius := GameState.get_active_arena_radius()
	# 各舞台的实建半径不同，不能把外圈合法施法点拉回默认场地边缘。
	if is_instance_valid(arena_ref) and is_finite(arena_ref.arena_radius) and arena_ref.arena_radius > 0.0:
		arena_radius = arena_ref.arena_radius
	center_pos = center_pos.limit_length(arena_radius) if center_pos.is_finite() else Vector3.ZERO
	if is_inside_tree():
		global_position = center_pos
	else:
		position = center_pos
	is_active = true
	total_duration = duration
	duration_left = total_duration
	clash_duration_left = total_duration if clash_active else 0.0
	clash_balance = 0.0
	_tick_time = 0.0
	_shatter = -1.0
	# 碎裂 → 立即重开竞态：无论地面材质是否就绪，先无条件清掉上轮碎裂残留
	# （火花 / 法阵燃尽 / 结界球 / 冲击环 / 电弧及各计时器），随后再按本轮状态重建。
	if _sparks != null:
		_sparks.visible = false
	_reset_batch3()
	if _floor_mat == null:
		return
	_last_expand = -1.0
	_last_split = INF
	_last_blend = -1.0
	_next_quality_check = 0.25
	var a := GameState.get_domain(active_char_id)
	var b := GameState.get_domain(challenger_char_id) if clash_active else a
	domain_title = a["title"]
	challenger_title = b["title"] if clash_active else ""
	_accent = a["primary"]
	_ink = a["ink"]
	if clash_active:
		_accent = _accent.lerp(b["primary"], 0.5)
		_ink = _ink.lerp(b["ink"], 0.5)
	for mat in _materials:
		mat.set_shader_parameter("u_center", center_pos)
		mat.set_shader_parameter("u_primary_a", a["primary"])
		mat.set_shader_parameter("u_secondary_a", a["secondary"])
		mat.set_shader_parameter("u_primary_b", b["primary"])
		mat.set_shader_parameter("u_secondary_b", b["secondary"])
		mat.set_shader_parameter("u_clash", 1.0 if clash_active else 0.0)
	for mat in [_floor_mat, _mote_mat]:
		mat.set_shader_parameter("u_mode_a", a["mode"])
		mat.set_shader_parameter("u_mode_b", b["mode"])
	_floor_mat.set_shader_parameter("u_ink_a", a["ink"])
	_floor_mat.set_shader_parameter("u_ink_b", b["ink"])
	_floor_mat.set_shader_parameter("u_origin", Vector2.ZERO)
	_floor_mat.set_shader_parameter("u_shatter", -1.0)
	# batch3：法阵逐笔绘制（对顶立即成阵）、结界球配色、冲击环复位、电弧辉光色。
	if _magic_mat != null:
		_magic_mat.set_shader_parameter("color", a["primary"])
		_magic_mat.set_shader_parameter("lit_color", a["secondary"])
	if _shield_mat != null and is_closed_barrier:
		_shield_mat.set_shader_parameter("shield_color", a["primary"])
		_shield_mat.set_shader_parameter("hit_color", a["secondary"])
	if clash_active:
		for mat in _arc_mats:
			mat.set_shader_parameter("glow_color", _accent)
	_trigger_sw_ring()
	_apply_radius()
	_curtain.visible = clash_active
	_apply_detail(_is_low_perf_mode())
	_canopy.visible = true
	visible = true
	set_process(true)
	_update_visuals()


func add_clash_pressure(delta_balance: float) -> void:
	if not is_active or not clash_active or clash_duration_left <= 0.0 or not is_finite(delta_balance):
		return
	clash_balance = clampf(clash_balance + delta_balance, -1.0, 1.0)
	if absf(clash_balance) >= 0.99 and clash_duration_left > 0.2:
		clash_duration_left = 0.0
		duration_left = 0.0


func cancel_all() -> void:
	is_active = false
	clash_active = false
	clash_balance = 0.0
	duration_left = 0.0
	clash_duration_left = 0.0
	owner_fighter = null
	challenger_fighter = null
	challenger_char_id = ""
	challenger_title = ""
	domain_title = ""
	expand = 0.0
	_shatter = -1.0
	_elapsed = 0.0
	_tick_time = 0.0
	_reset_batch3()
	if _sparks != null:
		_sparks.visible = false
	if _expiry_ring != null:
		_expiry_ring.visible = false
	if _curtain != null:
		_curtain.visible = false
	if _floor_mat != null:
		_floor_mat.set_shader_parameter("u_shatter", -1.0)
		_floor_mat.set_shader_parameter("u_expiry", 0.0)
	if _canopy != null:
		_canopy.visible = false
	visible = false
	# 自然结束时等坍缩结算与碎裂动画都完成后再归零。
	position = Vector3.ZERO
	center_pos = Vector3.ZERO
	set_process(false)
	_sync_blend(0.0)


func _exit_tree() -> void:
	cancel_all()
	arena_ref = null


func _sync_blend(blend: float) -> void:
	# 一次广播会改写全场灯光、环境和道具。每轮首帧强制同步新配色。
	if blend == _last_blend or not is_instance_valid(arena_ref) or not arena_ref.is_inside_tree() or arena_ref.is_queued_for_deletion():
		return
	_last_blend = blend
	arena_ref.set_domain_blend(blend, _accent, _ink)


func _update_visuals() -> void:
	for mat in _timed_materials:
		mat.set_shader_parameter(&"u_time", _elapsed)
	if expand != _last_expand:
		_last_expand = expand
		for mat in _materials:
			mat.set_shader_parameter(&"u_expand", expand)
		if _shield_mat != null and is_closed_barrier:
			_shield_mat.set_shader_parameter(&"appear", expand)
		_sync_blend(smoothstep(0.0, 0.85, expand))
	if clash_balance != _last_split:
		_last_split = clash_balance
		var split_limit := 20.0 * (active_radius / BASE_RADIUS)
		var split_x := lerpf(-split_limit, split_limit, clampf(clash_balance * 0.5 + 0.5, 0.0, 1.0))
		_curtain.position.x = split_x
		for mat in _materials:
			mat.set_shader_parameter(&"u_split_x", split_x)
	if not clash_active and duration_left <= EXPIRY_SECONDS:
		var closing := EXPIRY_SECONDS - duration_left
		var radius_scale := lerpf(1.0, 0.91, smoothstep(0.0, EXPIRY_SECONDS, closing))
		_expiry_ring.scale = Vector3.ONE * (active_radius / NODE_RADIUS) * radius_scale
		if duration_left > 0.0:
			if not _expiry_ring.visible:
				_expiry_ring.visible = true
			var pulse := (0.55 + 0.25 * sin(_elapsed * 18.0)) * smoothstep(0.0, 0.12, closing)
			_expiry_mat.albedo_color = Color(0.95, 0.85, 0.58, pulse)
			_floor_mat.set_shader_parameter(&"u_expiry", pulse)
			return
	if _expiry_ring.visible:
		_expiry_ring.visible = false
		_floor_mat.set_shader_parameter(&"u_expiry", 0.0)


func _participants_valid() -> bool:
	if not is_instance_valid(owner_fighter) or owner_fighter.is_queued_for_deletion():
		return false
	return not clash_active or (is_instance_valid(challenger_fighter) and not challenger_fighter.is_queued_for_deletion())


func _process(delta: float) -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_finite(delta) or delta < 0.0:
		return
	if not is_active:
		if _shatter >= 0.0 and delta > 0.0:
			_shatter += delta / SHATTER_SECONDS
			if _shatter >= 1.0:
				cancel_all()
			else:
				if _floor_mat != null:
					_floor_mat.set_shader_parameter("u_shatter", _shatter)
				_update_sparks()
				# 碎裂阶段：法阵从边缘向内燃尽，冲击环继续扩散。
				if _magic_mat != null and not _low_perf:
					_magic_mat.set_shader_parameter("fade_out", clampf(_shatter, 0.0, 1.0))
				_advance_sw_ring(delta)
				var fade := 1.0 - smoothstep(0.0, 0.82, _shatter)
				_sync_blend(smoothstep(0.0, 0.85, expand) * fade)
		return
	if not _participants_valid():
		cancel_all()
		return
	if delta == 0.0 and duration_left > 0.000001:
		return

	_elapsed += delta
	if clash_active:
		clash_duration_left = maxf(0.0, clash_duration_left - delta)
		duration_left = clash_duration_left
	else:
		expand = minf(1.0, _elapsed / EXPAND_SECONDS)
		_tick_time += minf(delta, maxf(duration_left, 0.0))
		duration_left = maxf(0.0, duration_left - delta)
		var activation := _activation_id
		while _tick_time + 0.000001 >= TICK_SECONDS:
			_tick_time -= TICK_SECONDS
			var arena := get_parent()
			if arena and arena.has_method("apply_domain_tick"):
				arena.apply_domain_tick(owner_fighter, active_char_id)
				# 伤害回调中可能直接重开另一轮单人领域，旧帧不能继续推进新领域的特效。
				if not is_active or activation != _activation_id or is_queued_for_deletion():
					return
				if not _participants_valid():
					cancel_all()
					return
	if _elapsed >= _next_quality_check:
		_next_quality_check = _elapsed + 0.25
		var low := _is_low_perf_mode()
		if low != _low_perf:
			_apply_detail(low)
	_update_visuals()
	if _magic_draw_t >= 0.0 or _ripple_t >= 0.0 or _sw_t >= 0.0 or clash_active:
		_update_batch3(delta)
	if duration_left <= 0.000001:
		duration_left = 0.0
		clash_duration_left = 0.0
		_finish()


func _finish() -> void:
	if not is_active:
		return
	if not _participants_valid() or not is_instance_valid(_canopy):
		cancel_all()
		return
	duration_left = 0.0
	clash_duration_left = 0.0
	_ripple_t = -1.0
	_magic_draw_t = -1.0
	_expiry_ring.visible = false
	# 先退出判定，再回调。结算引发的伤害、重开或取消不能重复结算。
	var was_clash := clash_active
	is_active = false
	clash_active = false
	# 碎裂阶段仅保留法阵燃尽与冲击环可见，其余穹顶叠层隐藏；下一轮 _begin/_apply_radius 恢复。
	if _magic_circle != null or _sw_ring != null:
		_canopy.visible = true
		for child: Node in _canopy.get_children():
			if child is Node3D:
				(child as Node3D).visible = (child == _magic_circle and not _low_perf) or child == _sw_ring
	else:
		_canopy.visible = false
	_trigger_sw_ring()
	_shatter = 0.0
	if _sparks != null and _sparks.material_override is ShaderMaterial:
		(_sparks.material_override as ShaderMaterial).set_shader_parameter("pigment", _accent)
	_update_sparks()
	if _floor_mat != null:
		_floor_mat.set_shader_parameter("u_shatter", _shatter)
	AudioManager.play("impact_domain", 2.0, 0.04)
	var arena := get_parent()
	if was_clash:
		if arena and arena.has_method("apply_domain_clash_result"):
			arena.apply_domain_clash_result(owner_fighter, challenger_fighter, clash_balance)
	elif arena and arena.has_method("apply_domain_collapse"):
		arena.apply_domain_collapse(owner_fighter, active_char_id)
