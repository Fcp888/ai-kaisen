extends RefCounted
## 第三批 MIT 领域着色器叠层（法阵、六边形结界球、冲击环）、对顶双电弧与碎裂火花控制。
## 材质不入 DomainVisualRig.materials（batch3 无 u_* uniform），由本模块独立驱动。

const MAGIC_DRAW_SECONDS: float = 0.95
const RIPPLE_SECONDS: float = 0.55
const SW_RING_SECONDS: float = 0.85
const SHATTER_SECONDS: float = 0.55
const SPARK_SECONDS: float = 0.50

const SHADER_SPARKS: Shader = preload("res://shaders/domain_sparks.gdshader")
const MultiFx = preload("res://scripts/arena/domain/MultiDomainClashFx.gd")

var sparks: MultiMeshInstance3D = null
var magic_circle: MeshInstance3D = null
var magic_mat: ShaderMaterial = null
var magic_mesh: PlaneMesh = null
var magic_draw_t: float = -1.0
var shield: MeshInstance3D = null
var shield_mat: ShaderMaterial = null
var shield_mesh: SphereMesh = null
var ripple_t: float = -1.0
var sw_ring: MeshInstance3D = null
var sw_mat: ShaderMaterial = null
var sw_mesh: PlaneMesh = null
var sw_t: float = -1.0
var arcs: Array[MeshInstance3D] = []
var arc_mats: Array[ShaderMaterial] = []
var multi_fx: MultiFx = MultiFx.new()

func _load_shader(path: String) -> Shader:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Shader

func _build_sparks(root: Node3D) -> void:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = SHADER_SPARKS
	var batch: MultiMesh = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = QuadMesh.new()
	batch.instance_count = 16
	sparks = MultiMeshInstance3D.new()
	sparks.name = "PerimeterShards"
	sparks.multimesh = batch
	sparks.material_override = mat
	sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	sparks.visible = false
	root.add_child(sparks)

## 碎裂火花 + 法阵 / 结界球 / 冲击环 / 双电弧。任一着色器缺失即跳过该层，不影响其余层与既有契约。
func build(root: Node3D, canopy: Node3D, initial_radius: float) -> void:
	_build_sparks(root)
	var magic_shader: Shader = _load_shader("res://assets/vfx_shaders/batch3/magic_circle_draw.gdshader")
	if magic_shader != null:
		magic_mesh = PlaneMesh.new()
		magic_mesh.size = Vector2.ONE * initial_radius * 2.0
		magic_mat = ShaderMaterial.new()
		magic_mat.shader = magic_shader
		# depth=0：角色站圈内绝不视觉穿地；backing=0.20 克制不过黑，保留原阵盘底图层次。
		# brightness=0.85：符文线条锐利通透，圆心白光不吃掉圈内角色脚底轮廓。
		magic_mat.set_shader_parameter("depth", 0.0)
		magic_mat.set_shader_parameter("backing", 0.20)
		magic_mat.set_shader_parameter("brightness", 0.85)
		magic_mat.set_shader_parameter("spin_speed", 0.5)
		magic_mat.set_shader_parameter("progress", 0.0)
		magic_mat.set_shader_parameter("fade_out", 0.0)
		magic_circle = MeshInstance3D.new()
		magic_circle.name = "RuneCircle"
		magic_circle.mesh = magic_mesh
		magic_circle.position.y = 0.065
		magic_circle.material_override = magic_mat
		magic_circle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		magic_circle.visible = false
		canopy.add_child(magic_circle)
	var shield_shader: Shader = _load_shader("res://assets/vfx_shaders/batch3/energy_shield_ripple.gdshader")
	if shield_shader != null:
		shield_mesh = SphereMesh.new()
		shield_mesh.radius = initial_radius
		shield_mesh.height = initial_radius * 2.0
		# 移动端 GPU 顶点减负：结界球细分 48×24 → 28×14（约 −55% 顶点）；桌面保持原精度。
		shield_mesh.radial_segments = 28 if OS.has_feature("mobile") else 48
		shield_mesh.rings = 14 if OS.has_feature("mobile") else 24
		shield_mat = ShaderMaterial.new()
		shield_mat.shader = shield_shader
		# 防过曝红线：低填充 + 低强度 + 细蜂窝线。
		shield_mat.set_shader_parameter("fill", 0.035)
		shield_mat.set_shader_parameter("intensity", 0.85)
		shield_mat.set_shader_parameter("rim_strength", 1.15)
		shield_mat.set_shader_parameter("line_width", 0.18)
		shield_mat.set_shader_parameter("hex_scale", 8.0)
		shield_mat.set_shader_parameter("rim_power", 3.0)
		shield_mat.set_shader_parameter("flow_speed", 0.6)
		shield_mat.set_shader_parameter("hit_width", 0.3)
		shield_mat.set_shader_parameter("hit_progress", 1.0)
		shield_mat.set_shader_parameter("appear", 0.0)
		shield_mat.set_shader_parameter("mesh_radius", initial_radius)
		shield = MeshInstance3D.new()
		shield.name = "HexBarrier"
		shield.mesh = shield_mesh
		shield.material_override = shield_mat
		shield.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shield.visible = false
		canopy.add_child(shield)
	var ring_shader: Shader = _load_shader("res://assets/vfx_shaders/batch3/shockwave_ring.gdshader")
	if ring_shader != null:
		sw_mesh = PlaneMesh.new()
		sw_mesh.size = Vector2.ONE * initial_radius * 2.05
		sw_mat = ShaderMaterial.new()
		sw_mat.shader = ring_shader
		sw_mat.set_shader_parameter("intensity", 2.0)
		sw_mat.set_shader_parameter("thickness", 0.12)
		sw_mat.set_shader_parameter("trail", 0.5)
		sw_mat.set_shader_parameter("streaks", 0.6)
		sw_mat.set_shader_parameter("progress", 0.0)
		sw_ring = MeshInstance3D.new()
		sw_ring.name = "BlastRing"
		sw_ring.mesh = sw_mesh
		sw_ring.position.y = 0.09
		sw_ring.material_override = sw_mat
		sw_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sw_ring.visible = false
		canopy.add_child(sw_ring)
	var arc_shader: Shader = _load_shader("res://assets/vfx_shaders/batch3/lightning_arc.gdshader")
	if arc_shader != null:
		for i: int in range(2):
			var quad: QuadMesh = QuadMesh.new()
			quad.size = Vector2.ONE
			var mat: ShaderMaterial = ShaderMaterial.new()
			mat.shader = arc_shader
			mat.set_shader_parameter("seed", 17.0 if i == 0 else 63.0)
			mat.set_shader_parameter("intensity", 1.8)
			mat.set_shader_parameter("jaggedness", 0.8)
			mat.set_shader_parameter("restrike_rate", 14.0)
			mat.set_shader_parameter("duty", 0.9)
			var arc: MeshInstance3D = MeshInstance3D.new()
			arc.name = "ClashArc%d" % i
			arc.mesh = quad
			arc.material_override = mat
			arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			arc.visible = false
			canopy.add_child(arc)
			arcs.append(arc)
			arc_mats.append(mat)
	multi_fx.build(canopy, initial_radius)

func apply_radius(active_radius: float, is_closed_barrier: bool, is_active: bool, radius_changed: bool) -> void:
	if shield != null:
		shield.visible = is_closed_barrier and is_active
	multi_fx.apply_radius(active_radius)
	if not radius_changed:
		return
	# batch3 叠层尺寸同步：法阵 / 结界球 / 冲击环随 active_radius 缩放。
	if magic_mesh != null:
		magic_mesh.size = Vector2.ONE * active_radius * 2.0
	if shield_mesh != null:
		shield_mesh.radius = active_radius
		shield_mesh.height = active_radius * 2.0
	if shield_mat != null:
		shield_mat.set_shader_parameter("mesh_radius", active_radius)
	if sw_mesh != null:
		sw_mesh.size = Vector2.ONE * active_radius * 2.05

func apply_detail(low: bool, clash_active: bool, elapsed: float) -> void:
	if sparks != null:
		sparks.multimesh.visible_instance_count = sparks.multimesh.instance_count >> 1 if low else -1
	if magic_circle != null:
		magic_circle.visible = not low
		magic_draw_t = -1.0
		if not low:
			var progress: float = 1.0 if clash_active else minf(1.0, elapsed / MAGIC_DRAW_SECONDS)
			magic_mat.set_shader_parameter("progress", progress)
			if progress < 1.0:
				magic_draw_t = elapsed
	if low:
		for arc: MeshInstance3D in arcs:
			arc.visible = false
	multi_fx.apply_detail(low)

func apply_palette(domain_a: Dictionary, accent: Color, is_closed_barrier: bool, clash_active: bool) -> void:
	# batch3：法阵逐笔绘制（对顶立即成阵）、结界球配色、冲击环复位、电弧辉光色。
	if magic_mat != null:
		magic_mat.set_shader_parameter("color", domain_a["primary"])
		magic_mat.set_shader_parameter("lit_color", domain_a["secondary"])
	if shield_mat != null and is_closed_barrier:
		shield_mat.set_shader_parameter("shield_color", domain_a["primary"])
		shield_mat.set_shader_parameter("hit_color", domain_a["secondary"])
	if clash_active:
		for mat: ShaderMaterial in arc_mats:
			mat.set_shader_parameter("glow_color", accent)
	trigger_sw_ring(accent)

func set_shield_appear(expand: float, is_closed_barrier: bool) -> void:
	if shield_mat != null and is_closed_barrier:
		shield_mat.set_shader_parameter(&"appear", expand)

## 封闭结界命中涟漪：世界坐标 → 结界球局部坐标并投影到球面。开放领域 / 无头 / 低配安全空操作。
func trigger_barrier_ripple(world_pos: Vector3, active_radius: float, is_active: bool, is_closed_barrier: bool, inside_tree: bool, headless: bool, low_perf: bool) -> void:
	if not is_active or not is_closed_barrier or not inside_tree:
		return
	if shield == null or shield_mat == null or not shield.is_visible_in_tree():
		return
	if headless or low_perf:
		return
	if not world_pos.is_finite():
		return
	var local: Vector3 = shield.to_local(world_pos)
	var dir: Vector3 = local.normalized() if local.length_squared() > 0.0001 else Vector3.RIGHT
	shield_mat.set_shader_parameter("hit_position", dir * active_radius)
	shield_mat.set_shader_parameter("hit_reach", clampf(active_radius * 0.32, 1.8, 4.0))
	shield_mat.set_shader_parameter("hit_progress", 0.0)
	ripple_t = 0.0

func trigger_sw_ring(accent: Color) -> void:
	if sw_ring == null or sw_mat == null:
		return
	sw_t = 0.0
	sw_mat.set_shader_parameter("progress", 0.0)
	sw_mat.set_shader_parameter("ring_color", accent.lightened(0.25))
	sw_mat.set_shader_parameter("trail_color", accent)
	sw_mat.set_shader_parameter("seed", randf() * 100.0)
	sw_ring.visible = true

func advance_sw_ring(delta: float) -> void:
	if sw_t < 0.0 or sw_ring == null or sw_mat == null:
		return
	sw_t += delta
	var p: float = clampf(sw_t / SW_RING_SECONDS, 0.0, 1.0)
	sw_mat.set_shader_parameter("progress", p)
	if p >= 1.0:
		sw_t = -1.0
		sw_ring.visible = false

func has_active_updates(clash_active: bool) -> bool:
	return magic_draw_t >= 0.0 or ripple_t >= 0.0 or sw_t >= 0.0 or clash_active

func update(delta: float, elapsed: float, clash_active: bool, low_perf: bool, headless: bool, owner_fighter: Node, challenger_fighter: Node, center_pos: Vector3, active_radius: float) -> void:
	if magic_draw_t >= 0.0:
		magic_draw_t = elapsed
		var p: float = clampf(magic_draw_t / MAGIC_DRAW_SECONDS, 0.0, 1.0)
		magic_mat.set_shader_parameter("progress", p)
		if p >= 1.0:
			magic_draw_t = -1.0
	if ripple_t >= 0.0:
		ripple_t += delta
		var hp: float = clampf(ripple_t / RIPPLE_SECONDS, 0.0, 1.0)
		shield_mat.set_shader_parameter("hit_progress", hp)
		if hp >= 1.0:
			ripple_t = -1.0
	if sw_t >= 0.0:
		advance_sw_ring(delta)
	if clash_active and not low_perf and not headless and not arcs.is_empty() and multi_fx._active_count < 3:
		_update_arcs(owner_fighter, challenger_fighter, center_pos, active_radius)

func configure_multi_clash(clash_count: int, participants: Array[Dictionary], active_radius: float) -> void:
	multi_fx.configure(clash_count, participants, active_radius)
	if clash_count >= 3:
		for arc: MeshInstance3D in arcs:
			arc.visible = false

func update_multi(elapsed: float, clash_count: int, instability: float, time_left: float, low_perf: bool, headless: bool, casters: Array[Node], center_pos: Vector3) -> void:
	if clash_count >= 3:
		multi_fx.update(elapsed, instability, time_left, low_perf, headless, casters, center_pos)

## 对顶双电弧：局部 X 轴从 a 指向 b、缩放 X 为距离、位置放中点（着色器文档约定）。
func _update_arcs(owner_fighter: Node, challenger_fighter: Node, center_pos: Vector3, active_radius: float) -> void:
	# 两道电弧只差高度，共用一次端点读取和正交基计算。
	var a: Node3D = owner_fighter as Node3D
	var b: Node3D = challenger_fighter as Node3D
	var start: Vector3 = center_pos - Vector3.RIGHT * active_radius * 0.25
	var end: Vector3 = center_pos + Vector3.RIGHT * active_radius * 0.25
	if is_instance_valid(a) and a.is_inside_tree() and is_instance_valid(b) and b.is_inside_tree():
		start = a.global_position
		end = b.global_position
	var d: Vector3 = end - start
	var dist_sq: float = d.length_squared()
	if not is_finite(dist_sq) or dist_sq < 0.05 * 0.05:
		for arc: MeshInstance3D in arcs:
			arc.visible = false
		return
	var x: Vector3 = d.normalized()
	# 近竖直时改用 RIGHT 做正交化，避免弧面退化。
	var ref: Vector3 = Vector3.UP if absf(x.y) < 0.99 else Vector3.RIGHT
	var y: Vector3 = (ref - x * x.dot(ref)).normalized()
	var axes: Basis = Basis(d, y, x.cross(y))
	var midpoint: Vector3 = start * 0.5 + end * 0.5
	for i: int in range(arcs.size()):
		var arc: MeshInstance3D = arcs[i]
		var lift: float = 1.4 if i == 0 else 2.2
		var pose: Transform3D = Transform3D(axes, midpoint + Vector3.UP * lift)
		if arc.global_transform != pose:
			arc.global_transform = pose
		if not arc.visible:
			arc.visible = true

func update_sparks(shatter: float, headless: bool, low_perf: bool, center: Vector3, radius: float) -> void:
	if not is_instance_valid(sparks):
		return
	var t: float = minf(shatter * SHATTER_SECONDS / SPARK_SECONDS, 1.0)
	sparks.visible = not headless and t < 1.0
	if not sparks.visible:
		return
	var mat: ShaderMaterial = sparks.material_override as ShaderMaterial
	mat.set_shader_parameter("opacity", 1.0 - smoothstep(0.12, 1.0, t))
	var batch: MultiMesh = sparks.multimesh
	var travel: float = t * (2.0 - t)
	var count: int = batch.visible_instance_count if low_perf else batch.instance_count
	for i: int in count:
		var radial: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, TAU * i / count)
		var bias: float = float((i * 7) % 16) / 15.0
		var pos: Vector3 = center + radial * (radius + travel * (3.2 + bias * 2.0))
		pos.y += lerpf(-0.65, 0.45, bias) + 0.4 * travel
		var width: Vector3 = Vector3.UP.rotated(radial, 0.68 if i % 2 else -0.68)
		var length: float = (1.65 + bias) * (1.0 - 0.6 * t)
		var axes: Basis = Basis(radial * length, width * 0.19, radial.cross(width))
		batch.set_instance_transform(i, Transform3D(axes, pos))

func enter_shatter(accent: Color, shatter: float, headless: bool, low_perf: bool, center: Vector3, radius: float) -> void:
	ripple_t = -1.0
	magic_draw_t = -1.0
	trigger_sw_ring(accent)
	if sparks != null and sparks.material_override is ShaderMaterial:
		(sparks.material_override as ShaderMaterial).set_shader_parameter("pigment", accent)
	update_sparks(shatter, headless, low_perf, center, radius)
	multi_fx.enter_shatter()

func update_shatter(delta: float, shatter: float, headless: bool, low_perf: bool, center: Vector3, radius: float) -> void:
	update_sparks(shatter, headless, low_perf, center, radius)
	# 碎裂阶段：法阵从边缘向内燃尽，冲击环继续扩散。
	if magic_mat != null and not low_perf:
		magic_mat.set_shader_parameter("fade_out", clampf(shatter, 0.0, 1.0))
	advance_sw_ring(delta)
	multi_fx.update_shatter(shatter)

func reset() -> void:
	magic_draw_t = -1.0
	ripple_t = -1.0
	sw_t = -1.0
	if sparks != null:
		sparks.visible = false
	if magic_circle != null:
		magic_circle.visible = false
	if magic_mat != null:
		magic_mat.set_shader_parameter("progress", 0.0)
		magic_mat.set_shader_parameter("fade_out", 0.0)
	if shield != null:
		shield.visible = false
	if shield_mat != null:
		shield_mat.set_shader_parameter("appear", 0.0)
		shield_mat.set_shader_parameter("hit_progress", 1.0)
	if sw_ring != null:
		sw_ring.visible = false
	for arc: MeshInstance3D in arcs:
		arc.visible = false
	multi_fx.reset()
