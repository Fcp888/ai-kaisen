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
var dual_core_root: Node3D = null
var dual_inner_orb: MeshInstance3D = null
var dual_outer_orb: MeshInstance3D = null
var dual_core_ring: MeshInstance3D = null
var dual_inner_mat: StandardMaterial3D = null
var dual_outer_mat: StandardMaterial3D = null
var dual_ring_mat: StandardMaterial3D = null
var _color_a: Color = Color(0.28, 0.84, 1.0)
var _color_b: Color = Color(0.92, 0.42, 0.78)
var _dual_shatter: bool = false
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
			mat.set_shader_parameter("intensity", 2.35)
			mat.set_shader_parameter("core_width", 0.045)
			mat.set_shader_parameter("glow_width", 0.30)
			mat.set_shader_parameter("jaggedness", 0.85)
			mat.set_shader_parameter("restrike_rate", 16.0)
			mat.set_shader_parameter("duty", 0.94)
			var arc: MeshInstance3D = MeshInstance3D.new()
			arc.name = "ClashArc%d" % i
			arc.mesh = quad
			arc.material_override = mat
			arc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			arc.visible = false
			canopy.add_child(arc)
			arcs.append(arc)
			arc_mats.append(mat)
	_build_dual_core(canopy)
	multi_fx.build(canopy, initial_radius)

func _make_core_mat(col: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = col
	return mat

func _build_dual_core(canopy: Node3D) -> void:
	dual_core_root = Node3D.new(); dual_core_root.name = "DualClashCore"; dual_core_root.visible = false
	canopy.add_child(dual_core_root)
	var inner_mesh: SphereMesh = SphereMesh.new()
	inner_mesh.radius = 0.44; inner_mesh.height = 0.88; inner_mesh.radial_segments = 24; inner_mesh.rings = 14
	dual_inner_mat = _make_core_mat(Color(1.0, 0.96, 0.90, 0.82))
	dual_inner_orb = MeshInstance3D.new(); dual_inner_orb.name = "DualInnerCore"
	dual_inner_orb.mesh = inner_mesh; dual_inner_orb.material_override = dual_inner_mat
	dual_inner_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dual_core_root.add_child(dual_inner_orb)
	var outer_mesh: SphereMesh = SphereMesh.new()
	outer_mesh.radius = 0.82; outer_mesh.height = 1.64; outer_mesh.radial_segments = 24; outer_mesh.rings = 14
	dual_outer_mat = _make_core_mat(Color(0.55, 0.85, 1.0, 0.36))
	dual_outer_orb = MeshInstance3D.new(); dual_outer_orb.name = "DualOuterHalo"
	dual_outer_orb.mesh = outer_mesh; dual_outer_orb.material_override = dual_outer_mat
	dual_outer_orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dual_core_root.add_child(dual_outer_orb)
	var ring_mesh: TorusMesh = TorusMesh.new()
	ring_mesh.outer_radius = 1.24; ring_mesh.inner_radius = 1.12; ring_mesh.rings = 32; ring_mesh.ring_segments = 6
	dual_ring_mat = _make_core_mat(Color(0.95, 0.92, 0.84, 0.56))
	dual_core_ring = MeshInstance3D.new(); dual_core_ring.name = "DualClashRing"
	dual_core_ring.mesh = ring_mesh; dual_core_ring.material_override = dual_ring_mat
	dual_core_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dual_core_root.add_child(dual_core_ring)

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
		if dual_core_root != null:
			dual_core_root.visible = false
	multi_fx.apply_detail(low)

func _apply_dual_arc_colors() -> void:
	for i: int in range(arc_mats.size()):
		var c: Color = _color_a if i == 0 else _color_b
		var boosted: Color = Color.from_hsv(c.h, clampf(c.s * 1.2 + 0.08, 0.0, 1.0), clampf(c.v * 1.1, 0.0, 1.0), 1.0)
		arc_mats[i].set_shader_parameter("glow_color", boosted)
		arc_mats[i].set_shader_parameter("core_color", boosted.lightened(0.42))

func apply_palette(domain_a: Dictionary, accent: Color, is_closed_barrier: bool, clash_active: bool) -> void:
	var mode: int = int(domain_a.get("mode", 0))
	_color_a = domain_a.get("primary", accent) as Color
	_color_b = domain_a.get("secondary", accent) as Color
	if magic_mat != null:
		magic_mat.set_shader_parameter("color", _color_a)
		magic_mat.set_shader_parameter("lit_color", _color_b)
		magic_mat.set_shader_parameter("sign_count", 12 if mode == 0 else (16 if mode == 1 else (20 if mode == 2 else 24)))
		magic_mat.set_shader_parameter("spin_speed", 0.35 if mode == 0 else (-0.75 if mode == 1 else (0.65 if mode == 2 else 1.15)))
	if shield_mat != null and is_closed_barrier:
		shield_mat.set_shader_parameter("shield_color", _color_a)
		shield_mat.set_shader_parameter("hit_color", _color_b)
		shield_mat.set_shader_parameter("hex_scale", 6.0 if mode == 0 else (11.0 if mode == 1 else (7.5 if mode == 2 else 13.0)))
		shield_mat.set_shader_parameter("line_width", 0.14 if mode == 0 else (0.24 if mode == 1 else (0.16 if mode == 2 else 0.20)))
		shield_mat.set_shader_parameter("flow_speed", 0.90 if mode == 0 else (0.45 if mode == 1 else (1.15 if mode == 2 else 1.55)))
	if sw_mat != null:
		sw_mat.set_shader_parameter("streak_count", 32.0 if mode == 0 else (64.0 if mode == 1 else (48.0 if mode == 2 else 80.0)))
		sw_mat.set_shader_parameter("streaks", 0.45 if mode == 0 else (0.85 if mode == 1 else (0.72 if mode == 2 else 0.90)))
	if clash_active:
		_apply_dual_arc_colors()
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
		_update_arcs(elapsed, owner_fighter, challenger_fighter, center_pos, active_radius)
	elif dual_core_root != null and not _dual_shatter:
		dual_core_root.visible = false

func configure_multi_clash(clash_count: int, participants: Array[Dictionary], active_radius: float) -> void:
	multi_fx.configure(clash_count, participants, active_radius)
	if participants.size() >= 2:
		_color_a = participants[0].get("color", _color_a) as Color
		_color_b = participants[1].get("color", _color_b) as Color
		_apply_dual_arc_colors()
	if clash_count >= 3 or clash_count < 2:
		for arc: MeshInstance3D in arcs:
			arc.visible = false
		if dual_core_root != null:
			dual_core_root.visible = false

func update_multi(elapsed: float, clash_count: int, instability: float, time_left: float, low_perf: bool, headless: bool, casters: Array[Node], center_pos: Vector3) -> void:
	if clash_count >= 3:
		multi_fx.update(elapsed, instability, time_left, low_perf, headless, casters, center_pos)

func _orient_arc(arc: MeshInstance3D, from_pos: Vector3, to_pos: Vector3) -> void:
	var d: Vector3 = to_pos - from_pos
	var dist_sq: float = d.length_squared()
	if not is_finite(dist_sq) or dist_sq < 0.04:
		arc.visible = false
		return
	var x: Vector3 = d.normalized()
	var ref: Vector3 = Vector3.UP if absf(x.y) < 0.99 else Vector3.RIGHT
	var y: Vector3 = (ref - x * x.dot(ref)).normalized()
	arc.global_transform = Transform3D(Basis(d, y, x.cross(y)), (from_pos + to_pos) * 0.5)
	arc.visible = true

## 2 人领域对顶：施法者 A/B 各自阵营色电弧汇入中点双层柔光能量核，平滑融合双方色泽。
func _update_arcs(elapsed: float, owner_fighter: Node, challenger_fighter: Node, center_pos: Vector3, active_radius: float) -> void:
	var a: Node3D = owner_fighter as Node3D
	var b: Node3D = challenger_fighter as Node3D
	var start: Vector3 = center_pos - Vector3.RIGHT * active_radius * 0.25
	var end: Vector3 = center_pos + Vector3.RIGHT * active_radius * 0.25
	if is_instance_valid(a) and a.is_inside_tree() and is_instance_valid(b) and b.is_inside_tree():
		start = a.global_position
		end = b.global_position
	var core_world: Vector3 = (start + end) * 0.5 + Vector3.UP * 1.75
	if dual_core_root != null:
		dual_core_root.global_position = core_world
		dual_core_root.visible = true
		var blend: float = 0.5 + 0.5 * sin(elapsed * 2.4)
		var inner_c: Color = _color_a.lerp(_color_b, blend).lightened(0.42)
		var outer_c: Color = _color_b.lerp(_color_a, blend)
		dual_inner_orb.scale = Vector3.ONE * (1.0 + 0.14 * sin(elapsed * 7.8))
		dual_outer_orb.scale = Vector3.ONE * (1.06 + 0.18 * cos(elapsed * 5.2))
		dual_inner_mat.albedo_color = Color(inner_c.r, inner_c.g, inner_c.b, 0.80)
		dual_outer_mat.albedo_color = Color(outer_c.r, outer_c.g, outer_c.b, 0.36 + 0.08 * sin(elapsed * 6.0))
		dual_core_ring.rotation = Vector3(0.55 + 0.25 * sin(elapsed * 1.8), elapsed * 2.2, elapsed * 1.4)
		dual_ring_mat.albedo_color = Color(inner_c.r, inner_c.g, inner_c.b, 0.54)
	if arcs.size() >= 2:
		_orient_arc(arcs[0], start + Vector3.UP * 1.35, core_world)
		_orient_arc(arcs[1], end + Vector3.UP * 1.35, core_world)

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
	_dual_shatter = dual_core_root != null and dual_core_root.visible
	for arc: MeshInstance3D in arcs:
		arc.visible = false
	trigger_sw_ring(accent)
	if sparks != null and sparks.material_override is ShaderMaterial:
		(sparks.material_override as ShaderMaterial).set_shader_parameter("pigment", accent)
	update_sparks(shatter, headless, low_perf, center, radius)
	multi_fx.enter_shatter()

func update_shatter(delta: float, shatter: float, headless: bool, low_perf: bool, center: Vector3, radius: float) -> void:
	update_sparks(shatter, headless, low_perf, center, radius)
	if magic_mat != null and not low_perf:
		magic_mat.set_shader_parameter("fade_out", clampf(shatter, 0.0, 1.0))
	if _dual_shatter and dual_core_root != null:
		var s: float = clampf(shatter, 0.0, 1.0)
		var fade: float = 1.0 - smoothstep(0.0, 0.92, s)
		dual_inner_orb.scale = Vector3.ONE * (1.1 + s * 3.8)
		dual_outer_orb.scale = Vector3.ONE * (1.2 + s * 4.8)
		dual_inner_mat.albedo_color.a = fade * 0.80
		dual_outer_mat.albedo_color.a = fade * 0.42
		dual_ring_mat.albedo_color.a = fade * 0.54
	advance_sw_ring(delta)
	multi_fx.update_shatter(shatter)

func reset() -> void:
	magic_draw_t = -1.0; ripple_t = -1.0; sw_t = -1.0; _dual_shatter = false
	if sparks != null: sparks.visible = false
	if magic_circle != null: magic_circle.visible = false
	if magic_mat != null:
		magic_mat.set_shader_parameter("progress", 0.0)
		magic_mat.set_shader_parameter("fade_out", 0.0)
	if shield != null: shield.visible = false
	if shield_mat != null:
		shield_mat.set_shader_parameter("appear", 0.0)
		shield_mat.set_shader_parameter("hit_progress", 1.0)
	if sw_ring != null: sw_ring.visible = false
	for arc: MeshInstance3D in arcs: arc.visible = false
	if dual_core_root != null:
		dual_core_root.visible = false; dual_inner_orb.scale = Vector3.ONE; dual_outer_orb.scale = Vector3.ONE
	multi_fx.reset()
