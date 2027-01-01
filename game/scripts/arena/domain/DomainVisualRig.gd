extends RefCounted
## 领域核心几何与着色器叠层（阵盘、天盘、封闭结界笼、幕墙、升腾微粒、开放阵眼光柱、倒计时环）。

const EXPIRY_SECONDS: float = 1.2
const MERIDIANS: int = 12
const NODE_RADIUS: float = 25.0
const BASE_RADIUS: float = GameState.DOMAIN_RADIUS_OPEN
const LATITUDE_FRACTIONS: Array[float] = [0.22, 0.44, 0.64, 0.80]

# 独立领域着色器（由原内联 GLSL 抽离至 res://shaders/domain_*.gdshader，预加载并全局共享缓存）。
const SHADER_GROUND: Shader = preload("res://shaders/domain_ground.gdshader")
const SHADER_HALO: Shader = preload("res://shaders/domain_halo.gdshader")
const SHADER_WIRE: Shader = preload("res://shaders/domain_wire.gdshader")
const SHADER_WALL: Shader = preload("res://shaders/domain_wall.gdshader")
const SHADER_MOTES: Shader = preload("res://shaders/domain_motes.gdshader")
const SHADER_BEAM: Shader = preload("res://shaders/domain_beam.gdshader")
const SHADER_SHEEN: Shader = preload("res://shaders/domain_sheen.gdshader")
const PortalAccent = preload("res://scripts/arena/domain/DomainPortalAccent.gd")
const RelicFx = preload("res://scripts/arena/domain/DomainRelicFx.gd")

var materials: Array[ShaderMaterial] = []
var timed_materials: Array[ShaderMaterial] = []
var last_expand: float = -1.0
var last_split: float = INF
var last_radius: float = -1.0
var floor_mat: ShaderMaterial = null
var mote_mat: ShaderMaterial = null
var floor_mesh: PlaneMesh = null
var curtain: MeshInstance3D = null
var curtain_mesh: QuadMesh = null
var canopy: Node3D = null
var expiry_ring: MeshInstance3D = null
var expiry_mat: StandardMaterial3D = null
var motes: MultiMeshInstance3D = null
var pillars: MultiMeshInstance3D = null
var meridians: MultiMeshInstance3D = null
var lat_rings: MultiMeshInstance3D = null
var open_beam: MeshInstance3D = null
var barrier_sheen: MeshInstance3D = null
var portal_accent: MeshInstance3D = null
var relic_fx: Node3D = null
var _low_perf: bool = false
var _portal_accent_color: Color = PortalAccent.CLAUDE_ORANGE_RED
var halo_nodes: Array[MeshInstance3D] = []
var halo_base_radii: Array[float] = []
var halo_base_heights: Array[float] = []

func is_ready() -> bool:
	return floor_mat != null

func build(root: Node3D, initial_radius: float) -> void:
	floor_mat = _material(SHADER_GROUND)
	floor_mat.render_priority = -10
	var floor_disc: MeshInstance3D = _disc("Formation", (initial_radius + 1.0) * 2.0, 0.09, floor_mat, root)
	floor_mesh = floor_disc.mesh as PlaneMesh
	canopy = Node3D.new()
	canopy.name = "Canopy"
	root.add_child(canopy)
	_halo(SHADER_HALO, 22.0, 11.5, 8, 0.095)
	_halo(SHADER_HALO, 16.0, 18.0, 6, -0.135)
	_build_cage()
	_build_barrier_sheen(initial_radius)
	_build_curtain(initial_radius)
	_build_motes()
	_build_open_beam()
	relic_fx = RelicFx.create(canopy)

func _material(shader: Shader) -> ShaderMaterial:
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = shader
	if OS.has_feature("mobile"):
		# 移动端幕墙只有 96 段，所有图层必须按相同节距采样接缝。
		mat.set_shader_parameter("u_curtain_cells", 96.0)
	materials.append(mat)
	return mat

func _disc(label: String, diameter: float, height: float, mat: ShaderMaterial, parent: Node3D) -> MeshInstance3D:
	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2.ONE * diameter
	var disc: MeshInstance3D = MeshInstance3D.new()
	disc.name = label
	disc.mesh = plane
	disc.position.y = height
	disc.material_override = mat
	disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(disc)
	return disc

func _halo(shader: Shader, radius: float, height: float, sides: int, speed: float) -> void:
	var mat: ShaderMaterial = _material(shader)
	mat.set_shader_parameter("u_sides", float(sides))
	mat.set_shader_parameter("u_speed", speed)
	var disc: MeshInstance3D = _disc("Halo%d" % sides, radius * 2.0, height, mat, canopy)
	halo_nodes.append(disc)
	halo_base_radii.append(radius)
	halo_base_heights.append(height)

func _wire_batch(mesh: Mesh, count: int, shader: Shader, pillar: bool, label: String) -> MultiMeshInstance3D:
	var batch: MultiMesh = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = mesh
	batch.instance_count = count
	for i: int in range(count):
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	var mat: ShaderMaterial = _material(shader)
	mat.set_shader_parameter("u_pillar", pillar)
	var geometry: MultiMeshInstance3D = MultiMeshInstance3D.new()
	geometry.name = label
	geometry.multimesh = batch
	geometry.material_override = mat
	geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	canopy.add_child(geometry)
	return geometry

func _build_cage() -> void:
	var shader: Shader = SHADER_WIRE
	var lance: BoxMesh = BoxMesh.new()
	lance.size = Vector3(0.08, 18.0, 0.08)
	var arc: TorusMesh = TorusMesh.new()
	arc.outer_radius = NODE_RADIUS + 0.03
	arc.inner_radius = NODE_RADIUS - 0.03
	arc.rings = 128
	arc.ring_segments = 6
	# 复用穹顶经线的圆环，在阵柱间水平点亮。
	expiry_ring = MeshInstance3D.new()
	expiry_ring.name = "ExpiryRing"
	expiry_ring.mesh = arc
	expiry_ring.position.y = 1.6
	expiry_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	expiry_mat = StandardMaterial3D.new()
	expiry_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	expiry_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	expiry_ring.material_override = expiry_mat
	expiry_ring.visible = false
	canopy.add_child(expiry_ring)
	# 一次批绘阵柱、经线与封闭结界纬线环；开放式领域仅隐藏这组笼壁。
	pillars = _wire_batch(lance, MERIDIANS, shader, true, "Pillars")
	meridians = _wire_batch(arc, MERIDIANS, shader, false, "Meridians")
	lat_rings = _wire_batch(arc, LATITUDE_FRACTIONS.size(), shader, false, "LatitudeRings")

func _build_motes() -> void:
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.22, 0.36)
	var batch: MultiMesh = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = 48
	for i: int in range(batch.instance_count):
		batch.set_instance_transform(i, Transform3D.IDENTITY)
	mote_mat = _material(SHADER_MOTES)
	motes = MultiMeshInstance3D.new()
	motes.name = "RisingMotes"
	motes.multimesh = batch
	motes.material_override = mote_mat
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	canopy.add_child(motes)

func _build_curtain(initial_radius: float) -> void:
	curtain_mesh = QuadMesh.new()
	curtain_mesh.size = Vector2(initial_radius * 2.0, 14.0)
	# 移动端 GPU 顶点减负：幕墙横向细分 191 → 95；桌面保持原精度零视觉退化。
	curtain_mesh.subdivide_width = 95 if OS.has_feature("mobile") else 191
	curtain = MeshInstance3D.new()
	curtain.name = "Territory"
	curtain.mesh = curtain_mesh
	curtain.position.y = 7.09
	curtain.rotation.y = PI * 0.5
	curtain.extra_cull_margin = 0.3
	curtain.material_override = _material(SHADER_WALL)
	curtain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	curtain.visible = false
	canopy.add_child(curtain)

func _build_open_beam() -> void:
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = 0.65
	mesh.bottom_radius = 1.45
	mesh.height = 17.0
	mesh.radial_segments = 24
	mesh.rings = 1
	mesh.cap_top = false
	mesh.cap_bottom = false
	open_beam = MeshInstance3D.new()
	open_beam.name = "OpenEyeBeam"
	open_beam.mesh = mesh
	open_beam.position.y = 8.5
	open_beam.material_override = _material(SHADER_BEAM)
	open_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	canopy.add_child(open_beam)

func _build_barrier_sheen(initial_radius: float) -> void:
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = initial_radius
	sphere.height = initial_radius * 2.0
	# 移动端 GPU 顶点减负：球体细分 48×24 → 28×14（约 −55% 顶点）；桌面保持原精度。
	sphere.radial_segments = 28 if OS.has_feature("mobile") else 48
	sphere.rings = 14 if OS.has_feature("mobile") else 24
	barrier_sheen = MeshInstance3D.new()
	barrier_sheen.name = "BarrierSheen"
	barrier_sheen.mesh = sphere
	var mat: ShaderMaterial = _material(SHADER_SHEEN)
	# 先于经纬阵壁绘制，让阵柱/经线始终压在能量壳之上保持锐利。
	mat.render_priority = -1
	barrier_sheen.material_override = mat
	barrier_sheen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	barrier_sheen.visible = false
	canopy.add_child(barrier_sheen)

func _cage_aabb(active_radius: float) -> AABB:
	var extent: float = active_radius + 1.0
	return AABB(Vector3(-extent, 0.0, -extent), Vector3(extent * 2.0, active_radius + 2.0, extent * 2.0))

func _update_cage_transforms(active_radius: float) -> void:
	var unit: float = active_radius / NODE_RADIUS
	if pillars != null:
		var batch: MultiMesh = pillars.multimesh
		for i: int in range(MERIDIANS):
			var angle: float = TAU * i / MERIDIANS
			var basis: Basis = Basis.IDENTITY.scaled(Vector3.ONE * unit)
			var origin: Vector3 = Vector3(active_radius, 9.0 * unit + 0.09, 0.0).rotated(Vector3.UP, angle)
			batch.set_instance_transform(i, Transform3D(basis, origin))
		batch.custom_aabb = _cage_aabb(active_radius)
	if meridians != null:
		var batch: MultiMesh = meridians.multimesh
		for i: int in range(MERIDIANS):
			var angle: float = TAU * i / MERIDIANS
			var basis: Basis = (Basis(Vector3.UP, angle * 0.5) * Basis(Vector3.RIGHT, PI * 0.5)).scaled(Vector3.ONE * unit)
			batch.set_instance_transform(i, Transform3D(basis, Vector3(0.0, 0.09, 0.0)))
		batch.custom_aabb = _cage_aabb(active_radius)
	if lat_rings != null:
		var batch: MultiMesh = lat_rings.multimesh
		for i: int in range(LATITUDE_FRACTIONS.size()):
			var h: float = float(LATITUDE_FRACTIONS[i]) * active_radius
			var ring_radius: float = sqrt(maxf(0.0, active_radius * active_radius - h * h))
			var s: float = ring_radius / NODE_RADIUS
			var basis: Basis = Basis.IDENTITY.scaled(Vector3(s, 1.0, s))
			batch.set_instance_transform(i, Transform3D(basis, Vector3(0.0, h + 0.09, 0.0)))
		batch.custom_aabb = _cage_aabb(active_radius)

func apply_radius(active_radius: float, is_closed_barrier: bool) -> bool:
	# 破碎会隐藏各层，同半径重开也要恢复显隐和已收缩的倒计时环。
	expiry_ring.scale = Vector3.ONE * (active_radius / NODE_RADIUS)
	pillars.visible = is_closed_barrier
	meridians.visible = is_closed_barrier
	lat_rings.visible = is_closed_barrier
	open_beam.visible = not is_closed_barrier
	floor_mat.set_shader_parameter("u_closed_barrier", is_closed_barrier)
	if active_radius == last_radius:
		return false
	last_radius = active_radius
	var factor: float = active_radius / BASE_RADIUS
	for mat: ShaderMaterial in materials:
		mat.set_shader_parameter("u_radius", active_radius)
	if floor_mesh != null:
		floor_mesh.size = Vector2.ONE * (active_radius + 1.0) * 2.0
	for i: int in range(halo_nodes.size()):
		var node: MeshInstance3D = halo_nodes[i]
		var hr: float = halo_base_radii[i] * factor
		var plane: PlaneMesh = node.mesh as PlaneMesh
		if plane != null:
			plane.size = Vector2.ONE * hr * 2.0
		node.position.y = halo_base_heights[i] * factor
		var mat: ShaderMaterial = node.material_override as ShaderMaterial
		if mat != null:
			mat.set_shader_parameter("u_radius", hr)
	_update_cage_transforms(active_radius)
	if curtain_mesh != null:
		curtain_mesh.size = Vector2(active_radius * 2.0, 14.0)
	if motes != null:
		# 位置由顶点着色器生成，剔除范围须覆盖整个阵盘。
		motes.multimesh.custom_aabb = AABB(Vector3(-active_radius, 0.0, -active_radius), Vector3(active_radius * 2.0, 10.0, active_radius * 2.0))
	if barrier_sheen != null:
		var sphere: SphereMesh = barrier_sheen.mesh as SphereMesh
		if sphere != null:
			sphere.radius = active_radius
			sphere.height = active_radius * 2.0
	return true

func apply_detail(low: bool, is_closed_barrier: bool, clash_active: bool) -> void:
	_low_perf = low
	timed_materials.clear()
	timed_materials.append(floor_mat)
	timed_materials.append(mote_mat)
	motes.visible = true
	var count: int = motes.multimesh.instance_count
	motes.multimesh.visible_instance_count = count >> 1 if low else -1
	mote_mat.set_shader_parameter("u_lanes", count * (0.25 if low else 0.5))
	# 保留主阵图、外侧天盘、笼壁或阵眼。低配省掉第二层天盘和全屏叠绘的符文。
	for i: int in halo_nodes.size():
		var halo: MeshInstance3D = halo_nodes[i]
		halo.visible = not low or i == 0
		if halo.visible:
			timed_materials.append(halo.material_override as ShaderMaterial)
	barrier_sheen.visible = is_closed_barrier and not low
	if not is_closed_barrier:
		timed_materials.append(open_beam.material_override as ShaderMaterial)
	# 单人封闭领域的阵柱、经纬线和球壳只有对顶接缝用到时间。
	if clash_active:
		var clash_layers: Array[GeometryInstance3D] = [pillars, meridians, lat_rings, curtain, barrier_sheen]
		for layer: GeometryInstance3D in clash_layers:
			if layer.visible:
				timed_materials.append(layer.material_override as ShaderMaterial)
	if low:
		PortalAccent.clear(portal_accent)
		portal_accent = null
	elif portal_accent == null and canopy != null:
		portal_accent = PortalAccent.attach(canopy, maxf(last_radius, BASE_RADIUS), _portal_accent_color, low)
	if portal_accent != null:
		PortalAccent.update_accent(portal_accent, maxf(last_radius, BASE_RADIUS), _portal_accent_color, 1.0)

func apply_palette(center_pos: Vector3, domain_a: Dictionary, domain_b: Dictionary, clash_active: bool) -> void:
	last_expand = -1.0
	last_split = INF
	for mat: ShaderMaterial in materials:
		mat.set_shader_parameter("u_center", center_pos)
		mat.set_shader_parameter("u_primary_a", domain_a["primary"])
		mat.set_shader_parameter("u_secondary_a", domain_a["secondary"])
		mat.set_shader_parameter("u_primary_b", domain_b["primary"])
		mat.set_shader_parameter("u_secondary_b", domain_b["secondary"])
		mat.set_shader_parameter("u_clash", 1.0 if clash_active else 0.0)
	var mode_mats: Array[ShaderMaterial] = [floor_mat, mote_mat]
	for mat: ShaderMaterial in mode_mats:
		mat.set_shader_parameter("u_mode_a", domain_a["mode"])
		mat.set_shader_parameter("u_mode_b", domain_b["mode"])
	floor_mat.set_shader_parameter("u_ink_a", domain_a["ink"])
	floor_mat.set_shader_parameter("u_ink_b", domain_b["ink"])
	floor_mat.set_shader_parameter("u_origin", Vector2.ZERO)
	floor_mat.set_shader_parameter("u_shatter", -1.0)
	_portal_accent_color = PortalAccent.resolve_domain_accent(domain_a, domain_b, clash_active)

func update_visuals(elapsed: float, expand: float, clash_balance: float, active_radius: float, clash_active: bool, duration_left: float) -> bool:
	for mat: ShaderMaterial in timed_materials:
		mat.set_shader_parameter(&"u_time", elapsed)
	var expand_changed: bool = false
	if expand != last_expand:
		last_expand = expand
		expand_changed = true
		for mat: ShaderMaterial in materials:
			mat.set_shader_parameter(&"u_expand", expand)
	if clash_balance != last_split:
		last_split = clash_balance
		var split_limit: float = 20.0 * (active_radius / BASE_RADIUS)
		var split_x: float = lerpf(-split_limit, split_limit, clampf(clash_balance * 0.5 + 0.5, 0.0, 1.0))
		curtain.position.x = split_x
		for mat: ShaderMaterial in materials:
			mat.set_shader_parameter(&"u_split_x", split_x)
	if portal_accent != null:
		var portal_fade: float = smoothstep(0.0, 0.85, expand)
		if not clash_active and duration_left <= EXPIRY_SECONDS:
			portal_fade *= clampf(duration_left / EXPIRY_SECONDS, 0.0, 1.0)
		PortalAccent.update_accent(portal_accent, active_radius, _portal_accent_color, portal_fade)
	if relic_fx != null:
		RelicFx.sync(relic_fx, expand > 0.15 and (clash_active or duration_left > 0.0), _portal_accent_color, elapsed, _low_perf)
	if not clash_active and duration_left <= EXPIRY_SECONDS:
		var closing: float = EXPIRY_SECONDS - duration_left
		var radius_scale: float = lerpf(1.0, 0.91, smoothstep(0.0, EXPIRY_SECONDS, closing))
		expiry_ring.scale = Vector3.ONE * (active_radius / NODE_RADIUS) * radius_scale
		if duration_left > 0.0:
			if not expiry_ring.visible:
				expiry_ring.visible = true
			var pulse: float = (0.55 + 0.25 * sin(elapsed * 18.0)) * smoothstep(0.0, 0.12, closing)
			expiry_mat.albedo_color = Color(0.95, 0.85, 0.58, pulse)
			floor_mat.set_shader_parameter(&"u_expiry", pulse)
			return expand_changed
	if expiry_ring.visible:
		expiry_ring.visible = false
		floor_mat.set_shader_parameter(&"u_expiry", 0.0)
	return expand_changed

func get_expiry_center() -> Vector3:
	return expiry_ring.position

func get_expiry_radius() -> float:
	return NODE_RADIUS * expiry_ring.scale.x

func enter_shatter(shatter: float, low_perf: bool, keep_magic: Node3D, keep_sw_ring: Node3D) -> void:
	expiry_ring.visible = false
	PortalAccent.clear(portal_accent)
	portal_accent = null
	# 碎裂阶段仅保留法阵燃尽与冲击环可见，其余穹顶叠层隐藏；下一轮 _begin/_apply_radius 恢复。
	if keep_magic != null or keep_sw_ring != null:
		canopy.visible = true
		for child: Node in canopy.get_children():
			if child is Node3D:
				(child as Node3D).visible = (child == keep_magic and not low_perf) or child == keep_sw_ring
	else:
		canopy.visible = false
	if floor_mat != null:
		floor_mat.set_shader_parameter("u_shatter", shatter)

func update_shatter(shatter: float) -> void:
	if floor_mat != null:
		floor_mat.set_shader_parameter("u_shatter", shatter)

func reset_all() -> void:
	PortalAccent.clear(portal_accent)
	portal_accent = null
	if relic_fx != null:
		RelicFx.sync(relic_fx, false, _portal_accent_color, 0.0, _low_perf)
	if expiry_ring != null:
		expiry_ring.visible = false
	if curtain != null:
		curtain.visible = false
	if floor_mat != null:
		floor_mat.set_shader_parameter("u_shatter", -1.0)
		floor_mat.set_shader_parameter("u_expiry", 0.0)
	if canopy != null:
		canopy.visible = false
