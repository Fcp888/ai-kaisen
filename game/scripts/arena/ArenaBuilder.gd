extends Node3D
class_name ArenaBuilder
## 星海神殿 · 悬浮大圆形角斗场（1:30 宏伟比例，直径 51m / 半径 25.5m）
## 3A 级美术重做版：动态星云极光黄昏天穹 + 星阵大理石地板 + 分层宏伟建筑 + 电影级光影

var arena_radius: float = GameState.ARENA_RADIUS
var current_stage_id: String = "star_temple"
var stage_info: Dictionary = {}
var stage_root: Node3D = null
var jump_pads: Array[StageProps.UpdraftPad] = []
var destructibles: Array[StageProps.DestructibleProp] = []
var platform_bodies: Array[StaticBody3D] = []
var _floor_col_shape: CylinderShape3D = null
var _boundary_col_shapes: Array[CollisionShape3D] = []
var _ambient_dust: GPUParticles3D = null
var _ambient_dust_pm: ParticleProcessMaterial = null
var _audience_mm: MultiMesh = null
var _audience_base_pos: PackedVector3Array = PackedVector3Array()

# ---- 对外/内部引用 ----
var world_env: WorldEnvironment = null
var sun_light: DirectionalLight3D = null
var rim_light: DirectionalLight3D = null
var fill_light: OmniLight3D = null
var sky_mat: ShaderMaterial = null
var floor_mat: ShaderMaterial = null
var barrier_mat: ShaderMaterial = null
var _stage_dim_mats: Array[Dictionary] = []
var _stage_mode: int = 0
var _stage_fog_color: Color = DAY_FOG
var _sun_base_color: Color = WARM_SUN
var _rim_base_color: Color = Color(0.46, 0.74, 1.0)
var _domain_blend: float = 0.0
var _atmosphere: AtmosphereDecor
var _frost_decor: FrostDecor
var _bamboo_decor: BambooDecor
var _stadium := Node3D.new()
var _disc_mesh: CylinderMesh
var _wall_mesh: CylinderMesh
var _rim_mesh: TorusMesh
var _cyber_skyline: Node3D = null
var _skyline_dim_mats: Array[StandardMaterial3D] = []
var _ring_mats: Array[StandardMaterial3D] = []
var _star_orbit_mat: ShaderMaterial
var _wind_mat: ShaderMaterial
var _low_perf := false
# 远景装饰阴影策略：注册纯装饰根节点，移动/低配时关闭其阴影投射（主战场高台与角色不受影响），
# 切回桌面画质时按备份恢复各网面原始阴影模式（粒子/灯条等原本 OFF 的不会被误开）。
var _far_decor_roots: Array[Node] = []
var _decor_shadow_backup: Array[Dictionary] = []
var _arch_gems: Array[MeshInstance3D] = []

var pillars: Array[Node3D] = []
var ring_ornaments: Array[MeshInstance3D] = []
var flames: Array[MeshInstance3D] = []
var flame_phase: Array[float] = []
var rocks: Array[MeshInstance3D] = []
var rock_base_y: Array[float] = []
var rock_phase: Array[float] = []
var rock_speed: Array[float] = []

var time_acc: float = 0.0

# 共享材质（避免重复分配）
var _stone_mat: StandardMaterial3D = null
var _stone_dark_mat: StandardMaterial3D = null
var _gold_mat: StandardMaterial3D = null
var _gem_cyan_mat: StandardMaterial3D = null
var _gem_purple_mat: StandardMaterial3D = null
var _flame_mat: StandardMaterial3D = null
var _spark_mesh: SphereMesh = null
var _spark_draw_mat: StandardMaterial3D = null

const WARM_SUN := Color(1.0, 0.82, 0.60)
const VOID_SUN := Color(0.52, 0.48, 0.92)
const DAY_FOG := Color(0.11, 0.10, 0.22)
const VOID_FOG := Color(0.015, 0.012, 0.05)


func _ready() -> void:
	_init_shared_assets()
	_build_environment()
	_build_floor()
	_build_boundary_wall()
	add_child(_stadium)
	_build_stands_and_audience()
	_build_sky_rings_and_rocks()
	_build_ambient_dust()
	_register_far_decor(_stadium)
	stage_root = Node3D.new()
	stage_root.name = "StagePropsRoot"
	add_child(stage_root)
	var init_stage: String = str(GameState.selected_stage_id) if GameState.get("selected_stage_id") != null else "star_temple"
	build_stage(init_stage)

func get_stage_info() -> Dictionary:
	return stage_info

func get_spawn_points() -> Array[Vector3]:
	var out: Array[Vector3] = []
	var raw: Array = stage_info.get("spawns", [])
	for v in raw:
		out.append(v as Vector3)
	if out.is_empty():
		out = [Vector3(-6.8, 0.15, 0.0), Vector3(6.8, 0.15, 0.0), Vector3(0.0, 0.15, -7.8), Vector3(0.0, 0.15, 7.8)]
	return out

func get_updraft_pads() -> Array[StageProps.UpdraftPad]:
	var alive: Array[StageProps.UpdraftPad] = []
	for p in jump_pads:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			alive.append(p)
	return alive

func get_destructibles() -> Array[StageProps.DestructibleProp]:
	var alive: Array[StageProps.DestructibleProp] = []
	for d in destructibles:
		if is_instance_valid(d) and not d.is_queued_for_deletion() and not d.is_broken:
			alive.append(d)
	return alive

func query_hit_destructibles(pos: Vector3, radius: float, dmg: float) -> int:
	var hits := 0
	for d in get_destructibles():
		var center := d.global_position + Vector3(0, d.prop_height * 0.5, 0)
		var flat_d := Vector2(pos.x - center.x, pos.z - center.z).length()
		if flat_d <= radius + d.prop_radius and pos.y >= d.global_position.y - 0.8 and pos.y <= d.global_position.y + d.prop_height + 1.0:
			d.take_prop_damage(dmg, pos)
			hits += 1
	return hits

func _make_stage_mat(theme: String, accent: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	match theme:
		"bamboo":
			m.albedo_color = Color(0.17, 0.23, 0.18)
			m.roughness = 0.84
		"jade":
			m.albedo_color = Color(0.11, 0.24, 0.24)
			m.roughness = 0.36; m.metallic = 0.28
			m.emission_enabled = true; m.emission = accent * 0.18
			m.emission_energy_multiplier = 0.55
		"cyber":
			m.albedo_color = Color(0.07, 0.09, 0.15)
			m.roughness = 0.26; m.metallic = 0.78
			m.emission_enabled = true; m.emission = accent * 0.22
			m.emission_energy_multiplier = 0.50
		"frost":
			m.albedo_color = Color(0.055, 0.095, 0.155)
			m.roughness = 0.82; m.metallic = 0.10
			m.emission_enabled = true; m.emission = accent * 0.20
			m.emission_energy_multiplier = 0.22
		_:
			m.albedo_color = Color(0.13, 0.15, 0.24)
			m.roughness = 0.48; m.metallic = 0.32
	return m

func _register_dim_mat(mat: StandardMaterial3D) -> void:
	if mat == null:
		return
	_stage_dim_mats.append({
		"mat": mat,
		"base_alpha": mat.albedo_color.a,
		"base_emit": mat.emission_energy_multiplier,
	})

func _stage_mode_for(stage_id: String) -> int:
	match stage_id:
		"sky_islands":
			return 1
		"cyber_tower":
			return 2
		"frost_citadel":
			return 3
		"bamboo_valley":
			return 4
		_:
			return 0

# 超大场半径换算：比例统一取 GameState.get_giant_scale_ratio()（ARENA_RADIUS_GIANT / ARENA_RADIUS）；标准模式原样返回。
func _effective_radius(base_r: float) -> float:
	var big := false
	var mode_val = GameState.get("arena_scale_mode")
	if mode_val != null and int(mode_val) == 1:
		big = true
	elif GameState.has_method("get_active_arena_radius"):
		var active_r = GameState.call("get_active_arena_radius")
		if active_r != null and GameState.is_giant_radius(float(active_r)):
			big = true
	return base_r * GameState.get_giant_scale_ratio() if big else base_r

func _scale_xz(v: Vector3, k: float) -> Vector3:
	return Vector3(v.x * k, v.y, v.z * k)

# 超大场内部布局平面等比外扩（高度不变，保证高台顶面、跳板与掉落点相对关系一致），
# 并在外环 r≈0.62*R 对称补置 4 座弹跳风柱 + 4 根可破坏晶柱/散热核。
func _expand_stage_layout(k: float) -> void:
	var spawns: Array = stage_info.get("spawns", [])
	for i in range(spawns.size()):
		spawns[i] = _scale_xz(spawns[i] as Vector3, k)
	var plats: Array = stage_info.get("platforms", [])
	for pd in plats:
		pd["pos"] = _scale_xz(pd["pos"] as Vector3, k)
		var sz: Vector3 = pd["size"]
		pd["size"] = Vector3(sz.x * k, sz.y, sz.z * k)
	var brs: Array = stage_info.get("bridges", [])
	for bd in brs:
		bd["from"] = _scale_xz(bd["from"] as Vector3, k)
		bd["to"] = _scale_xz(bd["to"] as Vector3, k)
	var pads: Array = stage_info.get("jump_pads", [])
	for jp in pads:
		jp["pos"] = _scale_xz(jp["pos"] as Vector3, k)
	var ds: Array = stage_info.get("destructibles", [])
	for d in ds:
		d["pos"] = _scale_xz(d["pos"] as Vector3, k)

	var ring_r: float = arena_radius * 0.62
	var pad_col: Color = stage_info.get("accent", Color(0.42, 0.78, 1.0))
	if not pads.is_empty():
		pad_col = pads[0].get("color", pad_col)
	for i in range(4):
		var ang_pad := TAU * float(i) / 4.0 + deg_to_rad(67.5)
		pads.append({
			"pos": Vector3(cos(ang_pad) * ring_r, 0.05, sin(ang_pad) * ring_r),
			"radius": 1.75,
			"launch_velocity": 18.0,
			"color": pad_col,
		})
	stage_info["jump_pads"] = pads
	var core_kind := "cooling_core" if current_stage_id == "cyber_tower" else "crystal_pillar"
	var drops := ["mp", "ult", "hp", "mp"]
	for i in range(4):
		var ang_prop := TAU * float(i) / 4.0 + deg_to_rad(22.5)
		ds.append({
			"pos": Vector3(cos(ang_prop) * ring_r, 0.0, sin(ang_prop) * ring_r),
			"radius": 1.05,
			"height": 3.6,
			"hp": 110.0,
			"kind": core_kind,
			"drop_kind": str(drops[i]),
		})
	stage_info["destructibles"] = ds

# 外墙碰撞环：48 段切向盒体碰撞，随 arena_radius 同步外扩（位于限位半径之外，不影响角色原有限位手感）。
func _update_boundary_collision(radius: float) -> void:
	if _boundary_col_shapes.is_empty():
		var body := StaticBody3D.new()
		body.name = "BoundaryWallRing"
		body.collision_layer = 1
		body.collision_mask = 0
		add_child(body)
		for i in range(48):
			var cs := CollisionShape3D.new()
			cs.shape = BoxShape3D.new()
			body.add_child(cs)
			_boundary_col_shapes.append(cs)
	var ring_r: float = radius + 0.6
	var segs := float(_boundary_col_shapes.size())
	var seg_len: float = 2.0 * ring_r * tan(PI / segs) + 0.35
	for i in range(_boundary_col_shapes.size()):
		var cs := _boundary_col_shapes[i]
		var ang: float = TAU * float(i) / segs
		var box := cs.shape as BoxShape3D
		box.size = Vector3(seg_len, 6.0, 0.8)
		cs.position = Vector3(cos(ang) * ring_r, 3.0, sin(ang) * ring_r)
		cs.rotation = Vector3(0.0, -ang + PI * 0.5, 0.0)

# 看台/护栏环/高空星环/浮石/观众灯海/环境光尘/赛博远景天际线按 s 等比外扩；s=1 时精确还原标准布局。
func _adapt_stadium_layout(s: float) -> void:
	if _audience_base_pos.is_empty():
		for c in _stadium.get_children():
			if c is MultiMeshInstance3D and (c as MultiMeshInstance3D).multimesh != null:
				_audience_mm = (c as MultiMeshInstance3D).multimesh
				for i in range(_audience_mm.instance_count):
					_audience_base_pos.append(_audience_mm.get_instance_transform(i).origin)
			elif c is MeshInstance3D:
				c.set_meta("base_pos", c.position)
				c.set_meta("base_scale", c.scale)
				var mi := c as MeshInstance3D
				if mi.mesh is TorusMesh:
					var tm := mi.mesh as TorusMesh
					c.set_meta("base_inner", tm.inner_radius)
					c.set_meta("base_outer", tm.outer_radius)
	if _audience_mm != null:
		var count := mini(_audience_mm.instance_count, _audience_base_pos.size())
		for i in range(count):
			var bp: Vector3 = _audience_base_pos[i]
			_audience_mm.set_instance_transform(i, Transform3D(Basis(), Vector3(bp.x * s, bp.y, bp.z * s)))
	for c in _stadium.get_children():
		if c is MeshInstance3D and c.has_meta("base_pos"):
			var mi := c as MeshInstance3D
			var bp: Vector3 = c.get_meta("base_pos")
			var bs: Vector3 = c.get_meta("base_scale")
			if mi.mesh is TorusMesh:
				var tm := mi.mesh as TorusMesh
				if mi == ring_ornaments[0] and current_stage_id == "star_temple" and s > 1.001:
					# 超大场灯带对齐场界，管径固定，避免俯视时把管径也放大 2.12 倍。
					tm.inner_radius = arena_radius - 0.13
					tm.outer_radius = arena_radius + 0.13
					var halo := StageProps._material(Color(_ring_mats[0].albedo_color, 0.46), 0.0, 0.82, 0.38)
					halo.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					mi.material_override = halo
					_register_dim_mat(halo)
				else:
					tm.inner_radius = float(c.get_meta("base_inner")) * s
					tm.outer_radius = float(c.get_meta("base_outer")) * s
				mi.position = bp
				mi.scale = bs
			else:
				mi.position = Vector3(bp.x * s, bp.y, bp.z * s)
				mi.scale = Vector3(bs.x * s, bs.y, bs.z) if mi.mesh is BoxMesh else bs
	if _cyber_skyline != null:
		for h in _cyber_skyline.get_children():
			if h is Node3D:
				var n3 := h as Node3D
				if not n3.has_meta("base_pos"):
					n3.set_meta("base_pos", n3.position)
				var hp: Vector3 = n3.get_meta("base_pos")
				n3.position = Vector3(hp.x * s, hp.y, hp.z * s)
	if _ambient_dust_pm != null:
		_ambient_dust_pm.emission_box_extents = Vector3(30.0 * s, 2.0, 30.0 * s)
	if _ambient_dust != null:
		_ambient_dust.visibility_aabb = AABB(Vector3(-36.0 * s, -10.0, -36.0 * s), Vector3(72.0 * s, 24.0, 72.0 * s))

class AtmosphereDecor extends Node3D:
	var tint := StandardMaterial3D.new()
	var rings: StandardMaterial3D
	var elapsed := 0.0
	var opacity: float
	var orbits: Array[Node3D] = []
	var islets: Array[Node3D] = []
	var base_heights: Array[float] = []
	var landmark_colors := {}
	var _landmark_scale := 1.0
	var _rim_radius := GameState.ARENA_RADIUS

	func setup(mode: int, radius: float) -> void:
		_landmark_scale = (radius / GameState.ARENA_RADIUS) if GameState.is_giant_radius(radius) else 1.0
		_rim_radius = radius if GameState.is_giant_radius(radius) else GameState.ARENA_RADIUS
		name = ["StarDustDecor", "SkyMistDecor", "CyberRainDecor"][mode]
		set_process(mode != 2)
		var rain := mode == 2
		var particles := GPUParticles3D.new()
		particles.amount = 130 if rain else 90
		particles.lifetime = 2.6 if rain else 12.0
		particles.preprocess = particles.lifetime
		particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var bounds := Vector3(radius + 14.0, 20.0, radius + 14.0)
		particles.visibility_aabb = AABB(-bounds, bounds * 2.0)

		var drift := ParticleProcessMaterial.new()
		drift.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		drift.gravity = Vector3.ZERO
		drift.scale_min = 0.55
		drift.scale_max = 1.0
		var palette := GradientTexture1D.new()
		palette.gradient = Gradient.new()
		match mode:
			0:
				particles.position.y = 5.0
				drift.emission_box_extents = Vector3(radius, 4.5, radius)
				drift.direction = Vector3(0.8, 0.3, 0.2).normalized()
				drift.spread = 35.0
				drift.initial_velocity_min = 0.14
				drift.initial_velocity_max = 0.32
				palette.gradient.colors = PackedColorArray([Color(0.96, 0.73, 0.32), Color(0.38, 0.9, 0.96)])
				palette.gradient.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CONSTANT
				palette.gradient.set_offset(1, 0.5)
				_build_astrolabe()
			1:
				particles.position.y = 0.5
				drift.emission_box_extents = Vector3(radius + 3, 0.7, radius + 3)
				drift.direction = Vector3.UP
				drift.spread = 16.0
				drift.initial_velocity_min = 0.55
				drift.initial_velocity_max = 0.95
				palette.gradient.colors = PackedColorArray([Color(0.12, 0.85, 0.48), Color(0.65, 0.96, 0.78)])
				_build_lanterns(radius)
				_build_islets()
			2:
				_build_billboards()
				particles.position = Vector3(-3, 14, 0)
				drift.emission_box_extents = Vector3(radius + 4, 1, radius + 4)
				drift.direction = Vector3(0.36, -1.0, 0.12).normalized()
				drift.spread = 2.0
				drift.initial_velocity_min = 6.4
				drift.initial_velocity_max = 7.6
				drift.particle_flag_align_y = true
				palette.gradient.colors = PackedColorArray([Color(0.12, 0.9, 0.96), Color(0.74, 0.36, 0.96)])
		drift.color_initial_ramp = palette
		particles.process_material = drift

		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.025, 0.82, 0.025) if rain else Vector3.ONE * 0.085
		tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tint.vertex_color_use_as_albedo = true
		opacity = 0.24 if rain else 0.46
		mesh.material = tint
		particles.draw_pass_1 = mesh
		add_child(particles)
		_build_micro_atmosphere(mode)

	# 每场一批。局部 X 沿圆周，Z 朝外，顶点动画不逐帧回写实例。
	func _build_micro_atmosphere(mode: int) -> void:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_custom_data = true
		var shader := Shader.new()
		var rim := _rim_radius
		match mode:
			0:
				var fleck := BoxMesh.new()
				fleck.size = Vector3(0.19, 0.046, 0.048)
				batch.mesh = fleck
				batch.instance_count = 28
				shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never;
varying float glow;
void vertex() {
	float phase = INSTANCE_CUSTOM.x + TIME * 0.23;
	VERTEX.x += 1.15 * sin(phase * 0.5);
	VERTEX.y += 0.42 * sin(phase);
	VERTEX.z += 0.38 * cos(phase);
	glow = 0.50 + 0.18 * cos(phase);
}
void fragment() {
	ALBEDO = vec3(0.85, 0.47, 0.12);
	EMISSION = vec3(0.16, 0.075, 0.01);
	ALPHA = glow;
}
"""
			1:
				# 桥下的云尾伸出台沿，避免整片被实心场盘遮挡。
				var cloud := PlaneMesh.new()
				cloud.size = Vector2(16.0, 24.0)
				cloud.subdivide_width = 3
				cloud.subdivide_depth = 1
				batch.mesh = cloud
				batch.instance_count = 12
				shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
varying float phase;
void vertex() {
	phase = INSTANCE_CUSTOM.x + TIME * 0.12;
	VERTEX.x += 2.0 * sin(phase);
	VERTEX.y += 0.26 * sin(phase + VERTEX.x * 0.5) - 0.025 * VERTEX.z;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y += 0.10 * sin(6.0 * p.x + phase);
	float veil = 1.0 - smoothstep(0.12, 0.81, dot(p, p));
	ALBEDO = vec3(0.62, 0.87, 0.80);
	ALPHA = (0.13 + 0.03 * sin(phase)) * veil;
}
"""
			2:
				var dash := BoxMesh.new()
				dash.size = Vector3(1.08, 0.085, 0.10)
				batch.mesh = dash
				batch.instance_count = 96
				shader.code = """
shader_type spatial;
render_mode unshaded;
varying vec3 guide;
varying float pulse;
void vertex() {
	guide = mix(vec3(0.03, 0.78, 0.90), vec3(0.90, 0.08, 0.62), INSTANCE_CUSTOM.y);
	pulse = 0.32 + 0.16 * sin(INSTANCE_CUSTOM.x - TIME * 2.1);
}
void fragment() {
	ALBEDO = guide * 0.52;
	EMISSION = guide * pulse;
}
"""
		for i in range(batch.instance_count):
			var angle := TAU * (i + 0.5) / batch.instance_count
			var phase := angle * 4.0
			var r := rim
			var y := 0.49
			if mode == 0:
				phase = angle * 3.0
				r += 2.75 + 0.28 * cos(phase)
				y = 2.3 + 0.95 * sin(phase)
			elif mode == 1:
				phase = angle * 5.0
				r += 2.5
				y = -1.8 + 0.42 * cos(angle * 6.0 + PI * 0.5)
			var pos := Vector3(cos(angle) * r, y, sin(angle) * r)
			batch.set_instance_transform(i, Transform3D(Basis(Vector3.UP, PI * 0.5 - angle), pos))
			batch.set_instance_custom_data(i, Color(phase, float(i % 8 >= 4), 0.0, 1.0))

		var layer := MultiMeshInstance3D.new()
		layer.name = ["StarRibbon", "BridgeClouds", "RailGuides"][mode]
		layer.multimesh = batch
		layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		layer.extra_cull_margin = 2.5 if mode != 2 else 0.0
		var mat := ShaderMaterial.new()
		mat.shader = shader
		layer.material_override = mat
		add_child(layer)

	func _build_lanterns(radius: float) -> void:
		rings = StandardMaterial3D.new()
		rings.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rings.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var hoop := TorusMesh.new()
		hoop.inner_radius = 0.49
		hoop.outer_radius = 0.55
		hoop.rings = 24
		hoop.ring_segments = 6
		hoop.material = rings
		for i in range(12):
			var angle := TAU * (i + 0.5) / 12.0
			var ring := MeshInstance3D.new()
			ring.mesh = hoop
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			ring.position = Vector3(cos(angle), 0, sin(angle)) * (radius + 3.5)
			ring.position.y = 3.8 + sin(angle * 3.0)
			add_child(ring)

	func _landmark_material(color: Color, energy := 0.0) -> StandardMaterial3D:
		var mat := StandardMaterial3D.new()
		mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
		mat.albedo_color = color * Color(0.24, 0.24, 0.24) if energy > 0.0 else color
		mat.emission_enabled = energy > 0.0
		mat.emission = color
		mat.emission_energy_multiplier = energy
		landmark_colors[mat] = color
		return mat

	func _bars(parent: Node3D, mat: StandardMaterial3D, parts: Array[Transform3D]) -> void:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = BoxMesh.new()
		batch.instance_count = parts.size()
		for i in parts.size():
			batch.set_instance_transform(i, parts[i])
		var bars := MultiMeshInstance3D.new()
		bars.multimesh = batch
		bars.material_override = mat
		bars.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(bars)

	func _build_astrolabe() -> void:
		var slate := _landmark_material(Color(0.17, 0.19, 0.29))
		var gold := _landmark_material(Color(1.0, 0.68, 0.25), 0.42)
		var cyan := _landmark_material(Color(0.18, 0.84, 0.96), 0.36)
		for i in 2:
			var orbit := Node3D.new()
			orbit.name = "Astrolabe%d" % i
			orbit.position.y = 10.1 + i * 3.8
			orbit.rotation.z = 0.043 if i == 0 else -0.04
			add_child(orbit)
			orbits.append(orbit)
			var radius := (33.0 + i * 5.0) * _landmark_scale
			var step := TAU / 144.0
			var chord := 2.0 * radius * tan(step * 0.5)
			var stones: Array[Transform3D] = []
			var trim: Array[Transform3D] = []
			var marks: Array[Transform3D] = []
			for j in 144:
				# Unequal breaks between the five engraved sectors.
				if j % 29 >= 19 + floori(j / 29.0) % 5:
					continue
				var frame := Basis(Vector3.UP, step * (j + i * 11))
				var center := frame.z * radius
				stones.append(Transform3D(frame * Basis.from_scale(Vector3(chord * 0.97, 0.48, 0.58)), center))
				trim.append(Transform3D(frame * Basis.from_scale(Vector3(chord, 0.09, 0.65)), center + Vector3.UP * 0.26))
				var major := j % 5 == 0
				var tick := Vector3(0.42, 0.94, 0.12) if major else Vector3(0.09, 0.23, 0.1)
				var face := frame * Basis(Vector3.BACK, PI / 4.0) if major else frame
				marks.append(Transform3D(face * Basis.from_scale(tick), center - frame.z * 0.34))
			_bars(orbit, slate, stones)
			_bars(orbit, gold, trim)
			_bars(orbit, cyan if i == 0 else gold, marks)

	func _piece(parent: Node3D, mesh: Mesh, mat: StandardMaterial3D, offset: Vector3, size: Vector3) -> void:
		var part := MeshInstance3D.new()
		part.mesh = mesh
		part.material_override = mat
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.position = offset
		part.scale = size
		parent.add_child(part)

	func _build_islets() -> void:
		var rock := _landmark_material(Color(0.12, 0.29, 0.32))
		var jade := _landmark_material(Color(0.23, 0.59, 0.46))
		var amber := _landmark_material(Color(1.0, 0.64, 0.24), 0.8)
		var cliff := CylinderMesh.new()
		cliff.radial_segments = 7
		cliff.top_radius = 1.0
		cliff.bottom_radius = 0.12
		cliff.height = 1.0
		var dot_mesh := SphereMesh.new()
		dot_mesh.radial_segments = 8
		dot_mesh.rings = 4
		for i in 6:
			var island := Node3D.new()
			island.name = "JadeIslet%d" % i
			var angle := i * TAU / 6.0 + 0.27 + sin(i * 2.0) * 0.15
			island.rotation.y = angle
			island.position = island.basis.z * ((37.0 + (i * 7) % 11) * _landmark_scale)
			island.position.y = 2.5 + (i * 5) % 9
			base_heights.append(island.position.y)
			add_child(island)
			islets.append(island)
			var width := 2.6 + (i * 3) % 5 * 0.52
			var depth := 4.5 + (i * 4) % 7
			_piece(island, cliff, rock, Vector3.DOWN * depth * 0.5, Vector3(width, depth, width * 0.74))
			_piece(island, cliff, jade, Vector3.ZERO, Vector3(width * 1.1, 0.86, width * 0.82))
			for side in [-1.0, 1.0]:
				var h: float = depth * (0.46 + side * 0.12)
				var ledge := Vector3(width * side * 0.72, -0.42, -0.54)
				_piece(island, cliff, rock, ledge + Vector3.DOWN * h * 0.5, Vector3(width * 0.48, h, 1.45))
				_piece(island, cliff, jade, ledge, Vector3(width * 0.54, 0.64, 1.62))
				_piece(island, dot_mesh, amber, ledge + Vector3(0, 0.69, -1.1), Vector3(0.28, 0.38, 0.28))
			_piece(island, dot_mesh, amber, Vector3(0, 0.85, -width * 0.62), Vector3(0.38, 0.5, 0.38))

	func _build_billboards() -> void:
		var cyan := _landmark_material(Color(0.04, 0.88, 1.0), 0.5)
		var pink := _landmark_material(Color(1.0, 0.09, 0.63), 0.48)
		for i in 3:
			var sign := Node3D.new()
			sign.name = "HoloRing%d" % i
			sign.rotation.y = PI + i * TAU / 3.0
			sign.position = sign.basis.z * ((35.0 + i * 3.0) * _landmark_scale)
			sign.position.y = 12.4 + i * 0.6
			add_child(sign)
			var rim: Array[Transform3D] = []
			var arrows: Array[Transform3D] = []
			for j in 32:
				var frame := Basis(Vector3.BACK, TAU * j / 32.0)
				rim.append(Transform3D(frame * Basis.from_scale(Vector3(0.61, 0.105, 0.1)), frame.y * 3.0))
				if j % 8 == 0:
					for side in [-1.0, 1.0]:
						var arm := frame * Basis(Vector3.BACK, side * 0.72)
						arrows.append(Transform3D(arm * Basis.from_scale(Vector3(0.94, 0.16, 0.12)), frame * Vector3(side * 0.33, 2.32, 0)))
			_bars(sign, pink if i == 1 else cyan, rim)
			_bars(sign, cyan if i == 1 else pink, arrows)

	func _process(delta: float) -> void:
		elapsed += delta
		for i in orbits.size():
			orbits[i].rotate_y(delta * (0.019 if i == 0 else -0.013))
		if rings != null:
			position.y = 0.32 * sin(elapsed * 0.8)
			for i in islets.size():
				islets[i].position.y = base_heights[i] + 0.46 * sin(elapsed * 0.37 + i * 2.4)

	func set_domain_dim(blend: float) -> void:
		var dim := lerpf(1.0, 0.1, blend)
		for mat: StandardMaterial3D in landmark_colors:
			var base: Color = landmark_colors[mat]
			var faded := base * Color(dim, dim, dim)
			mat.albedo_color = faded * Color(0.24, 0.24, 0.24) if mat.emission_enabled else faded
			if mat.emission_enabled:
				mat.emission = faded
		tint.albedo_color = Color(0.96, 0.96, 0.96, opacity * dim)
		if rings != null:
			rings.albedo_color = Color(0.32, 0.96, 0.71, 0.36 * dim)

# ???????????????????????????
class DistantRidges extends MeshInstance3D:
	func setup(radius: float, frozen: bool) -> void:
		name = "IceSpires" if frozen else "JadeHills"
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var heights: Array[float] = [23.0, 32.0, 18.0, 28.0, 21.0, 35.0]
		var profile: Array[float] = [0.0, 0.28, 0.33, 0.71, 1.0, 0.62, 0.49, 0.16, 0.0]
		for i in range(6):
			var far_layer := i % 2 == 1
			var angle := TAU * i / 6.0 + 0.14 if frozen else (i - 2.5) * 0.35
			var axis := Basis(Vector3.UP, angle)
			var extra: float = maxf(0.0, radius - 40.0) * 2.4
			var center := -axis.z * (radius + (59.0 if far_layer else 36.0) + extra)
			var tint := Color(0.10, 0.19, 0.33) if frozen else Color(0.08, 0.24, 0.20)
			var haze := Color(0.29, 0.42, 0.55) if frozen else Color(0.36, 0.52, 0.45)
			if far_layer:
				tint = tint.lerp(haze, 0.42)
			var width := (24.0 if frozen else 33.0) * (1.0 + extra * 0.01)
			var steps := 8 if frozen else 24
			var prev := Vector3.ZERO
			var foot := Vector3.ZERO
			for j in range(steps + 1):
				var x := 2.0 * j / steps - 1.0
				var h: float = profile[j] if frozen else pow(1.0 - x * x, 2.0) * (0.92 + 0.08 * sin(8.0 * x + i))
				var base := center + axis.x * width * x - Vector3.UP * 18.0
				var peak := base + Vector3.UP * (8.0 + (10.0 + heights[i]) * h)
				peak += axis.x * h * 4.0 * sin(i * 2.4)
				if j > 0:
					for point in [foot, prev, peak, foot, peak, base]:
						st.set_color(haze if point.y < -17.0 else tint)
						st.add_vertex(point)
				prev = peak
				foot = base
		mesh = st.commit()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.vertex_color_use_as_albedo = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		material_override = mat

class BambooDecor extends Node3D:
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

	func setup(radius: float) -> void:
		_rng.seed = 7314
		_lamp = StageProps._material(Color(0.96, 0.68, 0.28), 0.0, 0.65, 0.55)
		var stone := StageProps._material(Color(0.24, 0.29, 0.23), 0.0, 0.92)
		var stalk := StageProps._material(Color(0.25, 0.48, 0.15), 0.0, 0.69)
		var nodes := StageProps._material(Color(0.51, 0.62, 0.24), 0.0, 0.82)
		var blades := StageProps._material(Color(0.34, 0.59, 0.19), 0.0, 0.82)
		var bark := StageProps._material(Color(0.25, 0.14, 0.08), 0.0, 0.91)
		var pine := StageProps._material(Color(0.09, 0.31, 0.19), 0.0, 0.88)
		var tips := StageProps._material(Color(0.17, 0.41, 0.21), 0.0, 0.86)
		var pool := _lantern_pool()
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
					_put(nodes, joint, axis, Vector3(0.155, 0.085, 0.155))
					if k in [6, 8, 10]:
						var yaw := _rng.randf_range(0, TAU)
						for l in range(7):
							var fan := Basis(Vector3.UP, yaw + l * 0.86) * Basis(Vector3.FORWARD, _rng.randf_range(0.85, 1.98))
							var length := _rng.randf_range(1.0, 2.35)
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
				var glow := MeshInstance3D.new()
				glow.mesh = pool
				glow.position = foot + Vector3.UP * 0.03
				glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(glow)
				_put(stone, foot + Vector3.UP * 0.96, Basis.IDENTITY, Vector3(0.31, 1.92, 0.31))
				_put(stone, foot + Vector3.UP * 1.92, Basis.IDENTITY, Vector3(0.76, 0.24, 0.76))
				_put(_lamp, foot + Vector3.UP * 2.52, Basis.IDENTITY, Vector3(0.49, 0.96, 0.49))
				_put(stone, foot + Vector3.UP * 3.27, Basis.IDENTITY, Vector3(0.98, 0.57, 0.98), 0.22)
				_put(stone, foot + Vector3.UP * 3.68, Basis.IDENTITY, Vector3(0.17, 0.32, 0.17))
		_moon_gate(radius, stone)
		_flush()
		_drift(radius)
		var hills := DistantRidges.new()
		hills.setup(radius, false)
		add_child(hills)
		_build_fireflies(radius)
		_build_reeds(radius, blades)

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
		_frames.visible_instance_count = _frame_count if enabled else -1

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
			var angle := TAU * (i + rng.randf()) / _flies.instance_count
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
		for i in range(15):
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
			var out := Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 108.0)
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
		for i in range(_fly_origins.size()):
			var phase := _wind_time * (0.44 + 0.05 * (i % 5)) + i * 2.4
			var pos := _fly_origins[i] + Vector3(0.46 * cos(phase), 0.28 * sin(phase * 1.7), 0.38 * sin(phase))
			var pulse := 0.72 + 0.28 * sin(phase * 2.6)
			var tint := Color(0.72, 1.0, 0.58) if i % 3 == 0 else Color(1.0, 0.84, 0.46)
			_flies.set_instance_color(i, tint.darkened(1.0 - pulse))
			_flies.set_instance_transform(i, Transform3D(Basis.IDENTITY, pos))
		for i in range(_roots.size()):
			var pose := _roots[i]
			pose.basis = pose.basis.rotated(Vector3.FORWARD, 0.13 * sin(_wind_time * 1.48 + pose.origin.x * 0.72))
			_reeds.set_instance_transform(i, pose)

	func _put(mat: StandardMaterial3D, pos: Vector3, axes: Basis, size: Vector3, taper: float = 1.0) -> void:
		var key := [mat, taper]
		if not _batches.has(key):
			_batches[key] = {"mat": mat, "taper": taper, "poses": []}
		_batches[key].poses.append(Transform3D(axes * Basis.from_scale(size), pos))

	func _flush() -> void:
		for batch in _batches.values():
			var mat: StandardMaterial3D = batch.mat
			_tints[mat] = mat.albedo_color
			var group := MultiMeshInstance3D.new()
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.mesh = StageProps._cylinder(batch.taper, 1.0, 1.0, 7)
			multi.instance_count = batch.poses.size()
			for i in range(multi.instance_count):
				multi.set_instance_transform(i, batch.poses[i])
			group.multimesh = multi
			group.material_override = mat
			add_child(group)
		_batches.clear()

	func _drift(radius: float = 27.5) -> void:
		var ext_scale: float = (radius / 27.5) if GameState.is_giant_radius(radius) else 1.0
		var leaves := GPUParticles3D.new()
		leaves.amount = 110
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
		for mat in _tints:
			mat.albedo_color = _tints[mat].darkened(blend * 0.78)
		_lamp.emission_energy_multiplier = 0.55 * (1.0 - blend)
		_leaf.albedo_color.a = 0.44 * (1.0 - blend)

class FrostDecor extends Node3D:
	var swords: Array[MeshInstance3D] = []
	var rings: Array[MeshInstance3D] = []
	var rune_mat := StandardMaterial3D.new()
	var _crystals: MultiMesh
	var _seeds: Array[Vector3] = []
	var ice := StandardMaterial3D.new()
	var sword_mat: StandardMaterial3D
	var snow := StandardMaterial3D.new()
	var elapsed := 0.0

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


func _ensure_cyber_skyline() -> void:
	if _cyber_skyline != null:
		return
	_cyber_skyline = Node3D.new()
	_cyber_skyline.name = "CyberSkyline"
	var tower_mat := StandardMaterial3D.new()
	tower_mat.albedo_color = Color(0.035, 0.038, 0.075)
	tower_mat.roughness = 0.65
	tower_mat.metallic = 0.45
	var win_cyan := StandardMaterial3D.new()
	win_cyan.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	win_cyan.albedo_color = Color(0.24, 0.86, 1.0, 0.62)
	win_cyan.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var win_purple := StandardMaterial3D.new()
	win_purple.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	win_purple.albedo_color = Color(0.76, 0.34, 1.0, 0.58)
	win_purple.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_skyline_dim_mats.append(win_cyan)
	_skyline_dim_mats.append(win_purple)

	var count := 26
	for i in range(count):
		var ang: float = TAU * float(i) / float(count) + sin(float(i) * 2.1) * 0.06
		var dist: float = 45.0 + float((i * 7) % 18)
		var tw: float = 4.2 + float((i * 5) % 6) * 0.9
		var td: float = 4.2 + float((i * 3) % 5) * 0.8
		var th: float = 18.0 + float((i * 11) % 34)
		var holder := Node3D.new()
		holder.position = Vector3(cos(ang) * dist, th * 0.5 - 14.0, sin(ang) * dist)
		holder.rotation.y = -ang
		var body := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(tw, th, td)
		body.mesh = bm
		body.material_override = tower_mat
		holder.add_child(body)
		# 面向场内的细霓虹窗带与楼顶信标线
		var wmat := win_cyan if i % 2 == 0 else win_purple
		for s in range(3):
			var strip := MeshInstance3D.new()
			var sm := BoxMesh.new()
			sm.size = Vector3(0.14, th * (0.28 + float((i + s) % 3) * 0.14), 0.12)
			strip.mesh = sm
			strip.material_override = wmat
			strip.position = Vector3(-tw * 0.5 - 0.05, th * (0.14 - float(s) * 0.16), float(s - 1) * td * 0.28)
			holder.add_child(strip)
		var roof := MeshInstance3D.new()
		var rm := BoxMesh.new()
		rm.size = Vector3(tw + 0.18, 0.26, td + 0.18)
		roof.mesh = rm
		roof.material_override = wmat
		roof.position.y = th * 0.5
		holder.add_child(roof)
		_cyber_skyline.add_child(holder)
	add_child(_cyber_skyline)
	_register_far_decor(_cyber_skyline)

func _get_star_orbit_material() -> ShaderMaterial:
	if current_stage_id != "star_temple":
		return null
	if _star_orbit_mat != null:
		return _star_orbit_mat
	const STAR_SHADER := "res://assets/vfx_shaders/star_shader.gdshader"
	const STAR_NOISE := "res://assets/vfx_shaders/face_noise_direction.png"
	if not ResourceLoader.exists(STAR_SHADER) or not ResourceLoader.exists(STAR_NOISE):
		return null
	var shader := load(STAR_SHADER) as Shader
	var noise := load(STAR_NOISE) as Texture2D
	if shader == null or noise == null:
		return null
	_star_orbit_mat = ShaderMaterial.new()
	_star_orbit_mat.shader = shader
	_star_orbit_mat.set_shader_parameter("albedo", Color(0.07, 0.05, 0.14))
	_star_orbit_mat.set_shader_parameter("noise_direction_sampler", noise)
	_star_orbit_mat.set_shader_parameter("shimmer_glow_intensity", 1.25)
	return _star_orbit_mat


func _apply_stage_palette(stage_mode: int, accent: Color) -> void:
	match stage_mode:
		1:
			_stone_mat.albedo_color = Color(0.24, 0.34, 0.33)
			_stone_mat.roughness = 0.46; _stone_mat.metallic = 0.16
			_stone_dark_mat.albedo_color = Color(0.11, 0.19, 0.20)
			_gold_mat.albedo_color = Color(0.84, 0.76, 0.52)
			_stage_fog_color = Color(0.24, 0.44, 0.46)
			_sun_base_color = Color(1.0, 0.96, 0.84)
			_rim_base_color = Color(0.38, 0.95, 0.78)
		2:
			_stone_mat.albedo_color = Color(0.09, 0.10, 0.16)
			_stone_mat.roughness = 0.30; _stone_mat.metallic = 0.78
			_stone_dark_mat.albedo_color = Color(0.045, 0.052, 0.092)
			_gold_mat.albedo_color = Color(0.46, 0.48, 0.62)
			_stage_fog_color = Color(0.065, 0.052, 0.14)
			_sun_base_color = Color(0.76, 0.86, 1.0)
			_rim_base_color = Color(0.76, 0.38, 1.0)
		4:
			_stone_mat.albedo_color = Color(0.14, 0.21, 0.16)
			_stone_mat.roughness = 0.82
			_stone_mat.metallic = 0.08
			_stone_dark_mat.albedo_color = Color(0.08, 0.12, 0.09)
			_gold_mat.albedo_color = Color(0.72, 0.53, 0.22)
			_stage_fog_color = Color(0.24, 0.34, 0.25)
			_sun_base_color = Color(0.96, 0.82, 0.56)
			_rim_base_color = Color(0.48, 0.89, 0.68)
		3:
			_stone_mat.albedo_color = Color(0.07, 0.15, 0.26)
			_stone_mat.roughness = 0.52; _stone_mat.metallic = 0.36
			_stone_dark_mat.albedo_color = Color(0.04, 0.08, 0.15)
			_gold_mat.albedo_color = Color(0.58, 0.76, 0.88)
			_stage_fog_color = Color(0.09, 0.16, 0.25)
			_sun_base_color = Color(0.86, 0.94, 1.0)
			_rim_base_color = Color(0.44, 0.82, 1.0)
		_:
			_stone_mat.albedo_color = Color(0.13, 0.15, 0.23)
			_stone_mat.roughness = 0.58; _stone_mat.metallic = 0.28
			_stone_dark_mat.albedo_color = Color(0.085, 0.095, 0.155)
			_gold_mat.albedo_color = Color(0.72, 0.55, 0.26)
			_stage_fog_color = DAY_FOG
			_sun_base_color = WARM_SUN
			_rim_base_color = Color(0.46, 0.74, 1.0)

	if sky_mat != null:
		sky_mat.set_shader_parameter("u_stage_mode", stage_mode)
	if floor_mat != null:
		floor_mat.set_shader_parameter("u_stage_mode", stage_mode)
	if barrier_mat != null:
		barrier_mat.set_shader_parameter("u_accent", Vector3(accent.r, accent.g, accent.b))
		barrier_mat.set_shader_parameter("u_stage_mode", stage_mode)
	var orbit_mat: Material = _get_star_orbit_material()
	for i in range(_ring_mats.size()):
		var rm: StandardMaterial3D = _ring_mats[i]
		# 切场时也还原首条灯带，只有双层星轨共用 GDQuest4 星光。
		ring_ornaments[i].material_override = orbit_mat if i > 0 and orbit_mat != null else rm
		var rc: Color = accent if i % 2 == 0 else (Color(0.95, 0.88, 0.62) if stage_mode == 1 else (Color(0.28, 0.86, 1.0) if stage_mode in [2, 3] else Color(0.85, 0.45, 1.0)))
		rm.albedo_color = rc
		rm.emission = rc
	if sun_light != null:
		sun_light.light_color = _sun_base_color
		sun_light.light_specular = 0.35 if stage_mode == 3 else 1.0
		sun_light.light_energy = 1.32 if stage_mode == 1 else (1.28 if stage_mode == 2 else (1.25 if stage_mode == 3 else 1.45))
	if rim_light != null:
		rim_light.light_color = _rim_base_color
	if fill_light != null:
		fill_light.light_color = Color(0.60, 0.80, 1.0) if stage_mode == 3 else Color(1.0, 0.78, 0.52)
		fill_light.light_specular = 0.0 if stage_mode == 3 else 1.0
		fill_light.light_energy = 0.20 if stage_mode == 3 else 0.42
	if world_env != null and world_env.environment != null:
		world_env.environment.fog_light_color = _stage_fog_color
		world_env.environment.fog_density = 0.0028 if stage_mode == 1 else (0.0040 if stage_mode == 2 else 0.0036)
	_ensure_cyber_skyline()
	_cyber_skyline.visible = (stage_mode == 2)
	for sm in _skyline_dim_mats:
		_register_dim_mat(sm)

func build_stage(stage_id: String) -> void:
	current_stage_id = stage_id
	_stage_mode = _stage_mode_for(stage_id)
	stage_info = StageCatalog.get_stage(stage_id)
	var stage_base_r: float = float(stage_info.get("arena_radius", GameState.ARENA_RADIUS))
	arena_radius = _effective_radius(stage_base_r)
	var xy_scale: float = arena_radius / maxf(0.01, stage_base_r)
	if xy_scale > 1.001:
		_expand_stage_layout(xy_scale)
	_stadium.visible = _stage_mode != 4
	# 旧场地沿用原始看台尺寸，竹谷的石环与结界贴合实际边界；超大场全部贴合新边界。
	var visual_radius := arena_radius if (_stage_mode == 4 or GameState.is_giant_radius(arena_radius)) else GameState.ARENA_RADIUS
	if _disc_mesh != null:
		_disc_mesh.top_radius = visual_radius + 1.0
		_disc_mesh.bottom_radius = visual_radius + 2.8
		_rim_mesh.inner_radius = visual_radius - 0.1
		_rim_mesh.outer_radius = visual_radius + 2.2
		_wall_mesh.top_radius = visual_radius
		_wall_mesh.bottom_radius = visual_radius
	if _floor_col_shape != null:
		_floor_col_shape.radius = arena_radius + 1.5
	if floor_mat != null:
		floor_mat.set_shader_parameter("arena_radius", arena_radius)
		floor_mat.set_shader_parameter("u_ring_scale", xy_scale)
	if barrier_mat != null:
		barrier_mat.set_shader_parameter("u_band_repeat", 24.0 * xy_scale)
	if fill_light != null:
		fill_light.omni_range = 36.0 * xy_scale
	if sun_light != null:
		sun_light.directional_shadow_max_distance = 130.0 if xy_scale <= 1.001 else 240.0
	_update_boundary_collision(arena_radius)

	var accent: Color = stage_info.get("accent", Color(0.42, 0.78, 1.0))
	_stage_dim_mats.clear()
	_apply_stage_palette(_stage_mode, accent)
	_adapt_stadium_layout(xy_scale if GameState.is_giant_radius(arena_radius) else 1.0)

	if stage_root == null:
		stage_root = Node3D.new()
		stage_root.name = "StagePropsRoot"
		add_child(stage_root)
	# BO3 切回合/训练重置反复重建：剔除即将随旧场地释放的装饰注册根与阴影备份，
	# 仅保留常驻看台/天际线，杜绝悬垂引用与备份数组无限增长。
	var kept_roots: Array[Node] = []
	for root in _far_decor_roots:
		if is_instance_valid(root) and not stage_root.is_ancestor_of(root):
			kept_roots.append(root)
	_far_decor_roots = kept_roots
	var kept_backup: Array[Dictionary] = []
	for entry in _decor_shadow_backup:
		var gi: GeometryInstance3D = entry["node"]
		if is_instance_valid(gi) and not stage_root.is_ancestor_of(gi):
			kept_backup.append(entry)
	_decor_shadow_backup = kept_backup
	if _atmosphere != null:
		stage_root.remove_child(_atmosphere)
		_atmosphere.queue_free()
		_atmosphere = null
	if _bamboo_decor != null:
		stage_root.remove_child(_bamboo_decor)
		_bamboo_decor.queue_free()
		_bamboo_decor = null
	if _frost_decor != null:
		stage_root.remove_child(_frost_decor)
		_frost_decor.queue_free()
		_frost_decor = null
	for c in stage_root.get_children():
		c.queue_free()
	jump_pads.clear()
	destructibles.clear()
	platform_bodies.clear()
	pillars.clear()
	flames.clear()
	flame_phase.clear()
	if _stage_mode == 4:
		_bamboo_decor = BambooDecor.new()
		_bamboo_decor.name = "BambooDecor"
		_bamboo_decor.setup(arena_radius)
		stage_root.add_child(_bamboo_decor)
		_register_far_decor(_bamboo_decor)
	else:
		var lamp := _make_rim_lamp_material()
		_build_grand_arches(lamp)
		_build_torch_pillars(lamp)
	if _stage_mode in [0, 1, 2]:
		_atmosphere = AtmosphereDecor.new()
		_atmosphere.setup(_stage_mode, arena_radius)
		stage_root.add_child(_atmosphere)
		_register_far_decor(_atmosphere)
	if _stage_mode == 0:
		_build_banners()
	if _stage_mode == 3:
		_frost_decor = FrostDecor.new()
		_frost_decor.name = "FrostDecor"
		_frost_decor.setup(arena_radius)
		_register_dim_mat(_frost_decor.rune_mat)
		stage_root.add_child(_frost_decor)
		_register_far_decor(_frost_decor)

	# 1) 可攀爬高台 / 浮空仙岛 / 机房天台
	var stage_materials := {}
	var climb_mat := StageProps.make_climb_material(accent)
	_register_dim_mat(climb_mat)
	var rock_m: StandardMaterial3D
	var steel_m: StandardMaterial3D
	var truss_m: StandardMaterial3D
	var plats: Array = stage_info.get("platforms", [])
	if _bamboo_decor != null:
		_bamboo_decor.build_platform_frames(plats, _low_perf)
	for pd in plats:
		var pos: Vector3 = pd["pos"]
		var sz: Vector3 = pd["size"]
		var climb: bool = bool(pd.get("climbable", true))
		var th: String = str(pd.get("theme", "marble"))
		var sb := StaticBody3D.new()
		sb.position = pos
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = sz
		cs.shape = bs
		sb.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = sz
		mi.mesh = bm
		if not stage_materials.has(th):
			stage_materials[th] = _make_stage_mat(th, accent)
		mi.material_override = stage_materials[th]
		sb.add_child(mi)
		# 顶部细镶边（克制透明与发光，领域展开时同步压暗）
		var cap := MeshInstance3D.new()
		var cm := BoxMesh.new()
		cm.size = Vector3(sz.x + 0.14, 0.08, sz.z + 0.14)
		var cmat := StandardMaterial3D.new()
		cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		cmat.albedo_color = Color(accent.r, accent.g, accent.b, 0.50)
		cap.mesh = cm; cap.material_override = cmat
		cap.position.y = sz.y * 0.5 + (-0.06 if th == "frost" else 0.01)
		if th == "frost":
			cmat.albedo_color = Color(0.38, 0.82, 0.96, 0.62)
			cmat.emission_enabled = true
			cmat.emission = Color(0.24, 0.74, 0.92)
			cmat.emission_energy_multiplier = 0.26
		elif th == "bamboo":
			cmat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
			cmat.albedo_color = Color(0.29, 0.43, 0.17, 0.88)
			cm.size.y = 0.26
			cap.position.y = sz.y * 0.5 - 0.12
		sb.add_child(cap)
		_register_dim_mat(cmat)

		if th == "jade":
			# 浮空仙岛倒锥岩底与玉石挑檐（限制高度并抬升底端，确保绝不穿出 y=0 地面）
			var bottom_clearance := maxf(0.08, pos.y - sz.y * 0.5)
			var skirt_h := minf(bottom_clearance * 0.88, minf(sz.y * 0.72, 2.2))
			if skirt_h > 0.25:
				var skirt := MeshInstance3D.new()
				var skm := CylinderMesh.new()
				var base_r := maxf(sz.x, sz.z) * 0.54
				skm.top_radius = base_r; skm.bottom_radius = 0.62; skm.height = skirt_h; skm.radial_segments = 7
				if rock_m == null:
					rock_m = StandardMaterial3D.new()
					rock_m.albedo_color = Color(0.11, 0.19, 0.20)
					rock_m.roughness = 0.72; rock_m.metallic = 0.10
				skirt.mesh = skm; skirt.material_override = rock_m
				skirt.position.y = -sz.y * 0.5 - skirt_h * 0.5 + 0.06
				sb.add_child(skirt)
			var cornice := MeshInstance3D.new()
			var cbm := BoxMesh.new()
			cbm.size = Vector3(sz.x + 0.46, 0.22, sz.z + 0.46)
			cornice.mesh = cbm; cornice.material_override = _stone_dark_mat
			cornice.position.y = sz.y * 0.5 - 0.10
			sb.add_child(cornice)
		elif th == "cyber":
			# 机房天台四角钢构立柱与侧向散热桁架条
			if steel_m == null:
				steel_m = StandardMaterial3D.new()
				steel_m.albedo_color = Color(0.14, 0.16, 0.24)
				steel_m.metallic = 0.88; steel_m.roughness = 0.26
			for sx in [-1.0, 1.0]:
				for sz_s in [-1.0, 1.0]:
					var pil := MeshInstance3D.new()
					var pm := BoxMesh.new()
					pm.size = Vector3(0.32, sz.y + 0.08, 0.32)
					pil.mesh = pm; pil.material_override = steel_m
					pil.position = Vector3(sx * (sz.x * 0.5 - 0.08), 0.0, sz_s * (sz.z * 0.5 - 0.08))
					sb.add_child(pil)
			if truss_m == null:
				truss_m = StandardMaterial3D.new()
				truss_m.albedo_color = Color(0.20, 0.24, 0.34)
				truss_m.metallic = 0.82; truss_m.roughness = 0.32
			for ry in [-0.28, 0.24]:
				var band := MeshInstance3D.new()
				var trm := BoxMesh.new()
				trm.size = Vector3(sz.x + 0.10, 0.16, sz.z + 0.10)
				band.mesh = trm; band.material_override = truss_m
				band.position.y = sz.y * ry
				sb.add_child(band)
		elif th not in ["frost", "bamboo"]:
			var cornice2 := MeshInstance3D.new()
			var cbm2 := BoxMesh.new()
			cbm2.size = Vector3(sz.x + 0.38, 0.22, sz.z + 0.38)
			cornice2.mesh = cbm2; cornice2.material_override = _stone_dark_mat
			cornice2.position.y = sz.y * 0.5 - 0.11
			sb.add_child(cornice2)

		if climb:
			StageProps.tag_climbable(sb, sb, sz, climb_mat, th)
		stage_root.add_child(sb)
		platform_bodies.append(sb)

	# 2) 跨岛玉石/合金栈桥（斜坡可直接走上去 + 两侧低护栏）
	var brs: Array = stage_info.get("bridges", [])
	for bd in brs:
		var p_from: Vector3 = bd["from"]
		var p_to: Vector3 = bd["to"]
		var w: float = float(bd.get("width", 2.8))
		var th: String = str(bd.get("theme", "jade"))
		var delta_v := p_to - p_from
		var blen := delta_v.length()
		var mid := (p_from + p_to) * 0.5
		var sb := StaticBody3D.new()
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(w, 0.36, blen)
		cs.shape = bs
		sb.add_child(cs)
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(w, 0.36, blen)
		mi.mesh = bm
		if th != "bamboo":
			if not stage_materials.has(th):
				stage_materials[th] = _make_stage_mat(th, accent)
			mi.material_override = stage_materials[th]
		sb.add_child(mi)
		var rail_m := StandardMaterial3D.new()
		rail_m.albedo_color = accent.darkened(0.28)
		rail_m.metallic = 0.65 if th == "cyber" else 0.25
		rail_m.roughness = 0.32
		rail_m.emission_enabled = true; rail_m.emission = accent * 0.28
		rail_m.emission_energy_multiplier = 0.38
		if th == "bamboo":
			mi.material_override = _stone_dark_mat
			rail_m.albedo_color = Color(0.29, 0.15, 0.06)
			rail_m.emission_enabled = false
			var boards := ceili(blen / 0.48)
			var pitch := blen / boards
			var plank := BoxMesh.new()
			plank.size = Vector3(w, 0.08, pitch - 0.026)
			var cedar := StageProps._material(Color(0.46, 0.27, 0.13), 0.0, 0.74)
			for index in range(boards):
				StageProps._part(sb, plank, cedar, Vector3(0, 0.15, (index + 0.5) * pitch - blen * 0.5))
		_register_dim_mat(rail_m)
		for side in [-1.0, 1.0]:
			var kerb := MeshInstance3D.new()
			var km := BoxMesh.new()
			km.size = Vector3(0.14, 0.22, blen)
			kerb.mesh = km; kerb.material_override = rail_m
			kerb.position = Vector3(side * (w * 0.5 - 0.07), 0.24, 0.0)
			sb.add_child(kerb)
		stage_root.add_child(sb)
		sb.look_at_from_position(mid, p_to, Vector3.UP)

	# 3) 上升灵气风柱 / 星轨弹跳阵
	var pads: Array = stage_info.get("jump_pads", [])
	var pad_base := StageProps.UpdraftPad.make_base_mesh()
	for jp in pads:
		var pad := StageProps.UpdraftPad.new()
		stage_root.add_child(pad)
		pad.setup(jp["pos"], float(jp.get("radius", 1.65)), float(jp.get("launch_velocity", 16.5)), jp.get("color", accent), pad_base)
		jump_pads.append(pad)
	_build_updraft_guides()

	# 4) 可破坏能量晶柱 / 爆炸散热核心
	var ds: Array = stage_info.get("destructibles", [])
	for d in ds:
		var prop := StageProps.DestructibleProp.new()
		stage_root.add_child(prop)
		prop.setup(d["pos"], float(d.get("radius", 1.0)), float(d.get("height", 3.4)), float(d.get("hp", 110.0)), str(d.get("kind", "crystal_pillar")), str(d.get("drop_kind", "mp")))
		destructibles.append(prop)
	# 5) 超大场专属视觉导引：外圈 12 座方位界碑细柱 + 地面领域参考细环
	if GameState.is_giant_radius(arena_radius):
		_build_giant_boundary_steles(accent)
		_build_giant_ground_guides()
	set_domain_blend(_domain_blend)
	if AudioManager != null and AudioManager.has_method("play_bgm") and is_inside_tree():
		AudioManager.play_bgm(stage_id, 0.6)


# ============================================================
# 共享资源
# ============================================================
func _init_shared_assets() -> void:
	_stone_mat = StandardMaterial3D.new()
	_stone_mat.albedo_color = Color(0.13, 0.15, 0.23)
	_stone_mat.roughness = 0.58
	_stone_mat.metallic = 0.28

	_stone_dark_mat = StandardMaterial3D.new()
	_stone_dark_mat.albedo_color = Color(0.085, 0.095, 0.155)
	_stone_dark_mat.roughness = 0.66
	_stone_dark_mat.metallic = 0.18

	_gold_mat = StandardMaterial3D.new()
	_gold_mat.albedo_color = Color(0.72, 0.55, 0.26)
	_gold_mat.roughness = 0.32
	_gold_mat.metallic = 0.9

	_gem_cyan_mat = StandardMaterial3D.new()
	_gem_cyan_mat.albedo_color = Color(0.35, 0.80, 1.0)
	_gem_cyan_mat.emission_enabled = true
	_gem_cyan_mat.emission = Color(0.30, 0.72, 1.0)
	_gem_cyan_mat.emission_energy_multiplier = 2.8

	_gem_purple_mat = StandardMaterial3D.new()
	_gem_purple_mat.albedo_color = Color(0.75, 0.42, 1.0)
	_gem_purple_mat.emission_enabled = true
	_gem_purple_mat.emission = Color(0.70, 0.38, 1.0)
	_gem_purple_mat.emission_energy_multiplier = 2.6

	_flame_mat = StandardMaterial3D.new()
	_flame_mat.albedo_color = Color(1.0, 0.62, 0.22)
	_flame_mat.emission_enabled = true
	_flame_mat.emission = Color(1.0, 0.58, 0.18)
	_flame_mat.emission_energy_multiplier = 3.4

	_spark_mesh = SphereMesh.new()
	_spark_mesh.radius = 0.05
	_spark_mesh.height = 0.1
	_spark_mesh.radial_segments = 6
	_spark_mesh.rings = 3

	_spark_draw_mat = StandardMaterial3D.new()
	_spark_draw_mat.albedo_color = Color(1.0, 0.72, 0.32)
	_spark_draw_mat.emission_enabled = true
	_spark_draw_mat.emission = Color(1.0, 0.62, 0.22)
	_spark_draw_mat.emission_energy_multiplier = 2.6
	_spark_mesh.material = _spark_draw_mat


# ============================================================
# 1. 环境：动态星云极光黄昏天空 + 电影级三点光 + 克制后处理
# ============================================================
func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY

	var sky := Sky.new()
	sky_mat = ShaderMaterial.new()
	var sky_shader := Shader.new()
	sky_shader.code = """
shader_type sky;
uniform float u_time = 0.0;
uniform float u_domain = 0.0;
uniform int u_stage_mode = 0;

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise2(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			   mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise2(p); p = p * 2.03 + 17.7; a *= 0.5; }
	return v;
}

void sky() {
	vec3 dir = EYEDIR;
	float h = clamp(dir.y, -1.0, 1.0);
	float th = clamp(h, 0.0, 1.0);

	vec2 sp = dir.xz / (abs(dir.y) + 0.62) * 55.0;
	vec2 cell = floor(sp);
	vec2 fr = fract(sp) - 0.5;
	float sh = hash21(cell);
	vec2 off = (vec2(hash21(cell + 11.3), hash21(cell + 27.7)) - 0.5) * 0.7;
	float star = (1.0 - smoothstep(0.0, 0.10, length(fr - off))) * step(0.80, sh);
	float tw = 0.45 + 0.55 * sin(u_time * (1.2 + sh * 3.2) + sh * 41.0);
	vec3 moon_dir = normalize(vec3(0.38, 0.62, -0.55));
	float mdot = clamp(dot(dir, moon_dir), -1.0, 1.0);
	float halo = pow(max(mdot, 0.0), 70.0) * 0.55 + pow(max(mdot, 0.0), 420.0) * 1.1;

	vec3 col = vec3(0.0);
	if (u_stage_mode == 1) {
		// ---- 浮空仙岛：青碧天穹 + 层叠云海 + 温润金辉 ----
		vec3 horizon_j = vec3(0.76, 0.88, 0.82);
		vec3 mid_j     = vec3(0.24, 0.58, 0.64);
		vec3 zenith_j  = vec3(0.07, 0.24, 0.40);
		col = mix(horizon_j, mid_j, smoothstep(0.0, 0.26, th));
		col = mix(col, zenith_j, smoothstep(0.18, 0.82, th));
		col = mix(vec3(0.14, 0.28, 0.30), col, smoothstep(-0.22, 0.02, h));
		vec2 cp = dir.xz / (abs(dir.y) + 0.36) * 2.2 + vec2(u_time * 0.018, -u_time * 0.008);
		float cloud_n = fbm(cp);
		float cloud_band = smoothstep(0.42, 0.78, cloud_n) * (1.0 - smoothstep(0.04, 0.42, abs(th - 0.14)));
		col = mix(col, vec3(0.92, 0.94, 0.88), cloud_band * 0.62);
		float sun_d = clamp(dot(dir, normalize(vec3(0.45, 0.38, -0.78))), 0.0, 1.0);
		col += vec3(1.0, 0.92, 0.74) * (pow(sun_d, 28.0) * 0.35 + pow(sun_d, 260.0) * 0.65);
		col = min(col, vec3(0.96));
	} else if (u_stage_mode == 2) {
		// ---- 霓虹算力塔：深靛赛博夜空 + 地平线紫青网格辉光 + 光柱 ----
		vec3 horizon_c2 = vec3(0.20, 0.10, 0.34);
		vec3 zenith_c2  = vec3(0.016, 0.020, 0.068);
		col = mix(horizon_c2, zenith_c2, smoothstep(0.0, 0.52, th));
		col = mix(vec3(0.014, 0.016, 0.042), col, smoothstep(-0.18, 0.02, h));
		float scan = (1.0 - smoothstep(0.0, 0.022, abs(fract(th * 20.0 - u_time * 0.08) - 0.5))) * (1.0 - smoothstep(0.0, 0.28, th));
		col += mix(vec3(0.24, 0.82, 1.0), vec3(0.76, 0.32, 1.0), 0.5 + 0.5 * sin(dir.x * 2.5)) * scan * 0.22;
		float azimuth = dot(dir.xz, dir.xz) > 0.0 ? atan(dir.z, dir.x) : 0.0;
		float beams = pow(max(0.0, sin(azimuth * 8.0 + 0.6)), 14.0) * (1.0 - smoothstep(0.02, 0.45, th));
		col += mix(vec3(0.18, 0.78, 1.0), vec3(0.72, 0.28, 1.0), 0.5 + 0.5 * cos(dir.x * 4.0)) * beams * 0.20;
		col += vec3(0.84, 0.90, 1.0) * star * tw * smoothstep(0.12, 0.42, th) * 0.95;
		col = min(col, vec3(0.95));
	} else if (u_stage_mode == 3) {
		// ---- 玄冰剑阁：寒夜冰穹 + 冰青剑光极光 + 高山雪雾 ----
		vec3 horizon_f = vec3(0.22, 0.38, 0.56);
		vec3 mid_f     = vec3(0.08, 0.19, 0.34);
		vec3 zenith_f  = vec3(0.018, 0.045, 0.115);
		col = mix(horizon_f, mid_f, smoothstep(0.0, 0.28, th));
		col = mix(col, zenith_f, smoothstep(0.18, 0.78, th));
		col = mix(vec3(0.08, 0.14, 0.22), col, smoothstep(-0.20, 0.02, h));
		float f_aur = smoothstep(-0.15, 0.85, sin(dir.x * 3.8 + u_time * 0.14) * cos(dir.z * 2.9 - u_time * 0.10));
		float f_curtain = f_aur * smoothstep(0.08, 0.32, th) * (1.0 - smoothstep(0.50, 0.94, th));
		col += mix(vec3(0.28, 0.88, 0.96), vec3(0.42, 0.44, 1.0), 0.5 + 0.5 * sin(dir.x * 2.2)) * f_curtain * 0.38;
		col += vec3(0.90, 0.96, 1.0) * star * tw * smoothstep(0.14, 0.45, th) * 0.90;
		float sun_f = clamp(dot(dir, normalize(vec3(-0.42, 0.42, -0.80))), 0.0, 1.0);
		col += vec3(0.84, 0.94, 1.0) * (pow(sun_f, 40.0) * 0.16 + pow(sun_f, 320.0) * 0.32);
		col = min(col, vec3(0.95));
	} else if (u_stage_mode == 4) {
		vec3 sun_dir = normalize(vec3(-0.48, 0.32, -0.82));
		float sun = clamp(dot(dir, sun_dir), 0.0, 1.0);
		float mist = fbm(dir.xz * 4.0 + h * 2.0);
		vec3 haze = mix(vec3(0.32, 0.56, 0.42), vec3(0.86, 0.68, 0.36), sun * sun);
		col = mix(haze, vec3(0.08, 0.29, 0.28), smoothstep(0.04, 0.48, h + mist * 0.09));
		col = mix(col, vec3(0.035, 0.09, 0.16), smoothstep(0.32, 0.88, h));
		col = mix(vec3(0.045, 0.12, 0.11), col, smoothstep(-0.12, 0.08, h));
		vec2 ray = vec2(dot(dir, normalize(cross(sun_dir, vec3(0.0, 1.0, 0.0)))), h - sun_dir.y);
		float shafts = pow(0.5 + 0.5 * sin(atan(ray.y, ray.x + 0.00001) * 19.0 + mist * 4.0), 6.0);
		col += vec3(0.96, 0.70, 0.30) * (pow(sun, 14.0) * (0.24 + shafts * 0.16) + smoothstep(0.998, 0.999, sun));
		col = min(col, vec3(0.96));
	} else {
		// ---- 星海神殿：黄昏星穹 + 蓝紫极光 + 星环皓月 ----
		vec3 horizon_c = vec3(0.98, 0.50, 0.20);
		vec3 dusk_c    = vec3(0.46, 0.19, 0.44);
		vec3 zenith_c  = vec3(0.040, 0.060, 0.185);
		col = mix(horizon_c, dusk_c, smoothstep(0.0, 0.20, th));
		col = mix(col, zenith_c, smoothstep(0.10, 0.62, th));
		col = mix(vec3(0.030, 0.024, 0.058), col, smoothstep(-0.18, 0.015, h));
		float aw1 = sin(dir.x * 2.9 + u_time * 0.16) * cos(dir.z * 2.5 - u_time * 0.11);
		float aw2 = sin(dir.x * 5.6 - dir.z * 3.8 + u_time * 0.22) * 0.45;
		float aur = smoothstep(-0.20, 0.88, aw1 + aw2);
		float curtain = aur * smoothstep(0.04, 0.30, th) * (1.0 - smoothstep(0.45, 0.96, th));
		float wave_band = 0.78 + 0.22 * sin(dir.x * 3.4 + u_time * 0.14);
		vec3 aurora_c = mix(vec3(0.16, 0.85, 0.68), vec3(0.46, 0.30, 0.96), 0.5 + 0.5 * sin(dir.z * 2.2 - u_time * 0.10));
		col += aurora_c * curtain * wave_band * 0.38;
		col += vec3(0.92, 0.95, 1.0) * star * tw * smoothstep(0.10, 0.38, th) * 1.15;
		float mang = acos(mdot);
		float moon_r = 0.105;
		float disc = 1.0 - smoothstep(moon_r * 0.90, moon_r, mang);
		vec3 mcross = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0)));
		vec3 mup = normalize(cross(mcross, moon_dir));
		vec2 muv = vec2(dot(dir, mcross), dot(dir, mup)) / moon_r;
		float mare = fbm(muv * 2.8 + 4.2);
		vec3 moon_col = mix(vec3(1.08, 1.00, 0.86), vec3(0.72, 0.70, 0.70), mare * 0.55);
		float ring_r = length(muv * vec2(1.0, 2.15));
		float ring_side = dot(normalize(muv + vec2(1e-4)), normalize(vec2(0.85, 0.30)));
		float ring1 = (1.0 - smoothstep(0.025, 0.10, abs(ring_r - 1.85))) * (1.0 - disc);
		float ring2 = (1.0 - smoothstep(0.020, 0.07, abs(ring_r - 2.55))) * (1.0 - disc);
		vec3 rings_col = vec3(0.85, 0.74, 1.00) * (ring1 * 0.85 + ring2 * 0.50) * (0.55 + 0.45 * ring_side);
		col += vec3(1.00, 0.90, 0.74) * halo * 0.85;
		col += rings_col;
		col = mix(col, moon_col * 1.65, disc);
	}

	// ---- 领域展开：统一压暗为深渊紫黑 ----
	vec3 abyss = col * 0.08 + vec3(0.020, 0.010, 0.048);
	abyss += vec3(0.50, 0.32, 0.95) * star * tw * 0.85;
	abyss += vec3(0.45, 0.25, 0.90) * halo * 0.35;
	col = mix(col, abyss, u_domain);

	COLOR = col;
}
"""
	sky_mat.shader = sky_shader
	sky.sky_material = sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.50

	# ACES + 克制的 bloom + SSAO 接地感 + 柔和远景雾
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.48
	env.glow_strength = 0.80
	env.glow_bloom = 0.05
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = true
	env.ssao_radius = 2.2
	env.ssao_intensity = 2.6
	env.fog_enabled = true
	env.fog_light_color = DAY_FOG
	env.fog_density = 0.0036
	env.fog_sky_affect = 0.35

	world_env.environment = env
	add_child(world_env)

	# ---- 主光：暖金夕照（清晰长斜影，绝不过曝）----
	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-38.0, 28.0, 0.0)
	sun_light.light_color = WARM_SUN
	sun_light.light_energy = 1.45
	sun_light.shadow_enabled = true
	sun_light.shadow_blur = 1.2
	sun_light.directional_shadow_max_distance = 130.0
	add_child(sun_light)

	# ---- 冷青轮廓背光（凸显发丝与服饰边缘）----
	rim_light = DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-22.0, -152.0, 0.0)
	rim_light.light_color = Color(0.46, 0.74, 1.0)
	rim_light.light_energy = 0.92
	add_child(rim_light)

	# ---- 地面中央低饱和暖微补光 ----
	fill_light = OmniLight3D.new()
	fill_light.position = Vector3(0.0, 4.5, 0.0)
	fill_light.light_color = Color(1.0, 0.78, 0.52)
	fill_light.light_energy = 0.42
	fill_light.omni_range = 36.0
	fill_light.omni_attenuation = 1.6
	add_child(fill_light)


# ============================================================
# 2. 世界坐标星阵大理石地板
# ============================================================
func _build_floor() -> void:
	# 物理碰撞地板（契约：StaticBody3D + CylinderShape3D，y=0 顶面，完全不变）
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = arena_radius + 1.5
	cyl.height = 1.0
	_floor_col_shape = cyl
	col.shape = cyl
	col.position.y = -0.5
	body.add_child(col)
	add_child(body)

	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode specular_schlick_ggx;
uniform float arena_radius = 25.5;
uniform float u_ring_scale = 1.0;
uniform float u_time = 0.0;
uniform float u_domain = 0.0;
uniform int u_stage_mode = 0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
			   mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise(p); p = p * 2.03 + 13.1; a *= 0.5; }
	return v;
}

void fragment() {
	vec2 p = wpos.xz;
	float r = length(p);
	float ang = r > 0.0 ? atan(p.y, p.x) : 0.0;
	float n1 = noise(p * 0.35);
	float n2 = noise(p * 2.3);
	float n3 = fbm(p * 0.13);

	vec3 albedo = vec3(0.0);
	vec3 emission = vec3(0.0);
	float metal = 0.2;
	float rough = 0.5;
	float edge = 1.0 - smoothstep(0.0, 0.34, abs(r - (arena_radius - 0.5)));
	vec3 edge_col = vec3(0.35, 0.75, 1.0);

	if (u_stage_mode == 1) {
		// ---- 浮空仙岛：青玉雕纹石台 + 同心云雷纹 + 温润灵脉裂隙 ----
		float tile_r = abs(fract(r * 0.28) - 0.5);
		float tile_a = abs(fract((ang + 3.14159) * 16.0 / 6.28318) - 0.5);
		float seam = (1.0 - smoothstep(0.0, 0.028, tile_r)) * 0.45
				   + (1.0 - smoothstep(0.0, 0.024, tile_a)) * smoothstep(2.8, 6.0, r) * 0.32;
		vec3 base = mix(vec3(0.11, 0.19, 0.19), vec3(0.19, 0.31, 0.28), n1 * 0.48 + n3 * 0.42 + n2 * 0.10);
		base -= vec3(seam * 0.036);
		float vein = 1.0 - smoothstep(0.0, 0.030, abs(fbm(p * 0.48 + 3.7) - 0.5));
		vec3 jade_vein = vec3(0.20, 0.78, 0.64) * vein * 0.24;
		float cr1 = 1.0 - smoothstep(0.0, 0.09, abs(r - 4.5 * u_ring_scale));
		float cr2 = 1.0 - smoothstep(0.0, 0.08, abs(r - 12.5 * u_ring_scale));
		float cr3 = 1.0 - smoothstep(0.0, 0.09, abs(r - 20.5 * u_ring_scale));
		float fret = (1.0 - smoothstep(0.0, 0.015, abs(sin(ang * 8.0)))) * smoothstep(4.6 * u_ring_scale, 5.4 * u_ring_scale, r) * (1.0 - smoothstep(20.0 * u_ring_scale, 21.0 * u_ring_scale, r)) * 0.36;
		vec3 inlay = vec3(0.76, 0.84, 0.66) * (cr1 + cr2 * 0.75 + cr3 * 0.8 + fret);
		edge_col = vec3(0.28, 0.90, 0.70);
		albedo = base + jade_vein * 0.6 + inlay * 0.35;
		emission = jade_vein * 0.42 + inlay * 0.22 + edge_col * edge * 0.38;
		metal = clamp(cr1 + cr2 + cr3, 0.0, 1.0) * 0.38 + 0.12;
		rough = mix(0.32, 0.56, n2);
	} else if (u_stage_mode == 2) {
		// ---- 霓虹算力塔：拉丝钛合金天台 + PCB 电路总线 + 散热格栅 ----
		vec2 gp = abs(fract(p * 0.45) - 0.5);
		float grid_line = 1.0 - smoothstep(0.0, 0.032, min(gp.x, gp.y));
		vec2 sp_cell = floor(p * 0.45);
		float ch = hash(sp_cell);
		vec3 base = mix(vec3(0.048, 0.056, 0.084), vec3(0.072, 0.082, 0.118), ch * 0.55 + n2 * 0.25);
		// PCB 纵横母线脉冲
		float bus_x = (1.0 - smoothstep(0.0, 0.035, abs(fract(p.x * 0.18) - 0.5))) * step(0.45, fract(p.y * 0.11 + ch));
		float bus_z = (1.0 - smoothstep(0.0, 0.035, abs(fract(p.y * 0.18) - 0.5))) * step(0.48, fract(p.x * 0.11 + ch));
		float pulse = 0.55 + 0.45 * sin(u_time * 2.1 + r * 0.35);
		vec3 pcb = mix(vec3(0.24, 0.80, 1.0), vec3(0.72, 0.32, 1.0), 0.5 + 0.5 * sin(ang * 2.0 + r * 0.1)) * (bus_x + bus_z) * pulse * 0.34;
		// 边缘黄黑警示斜纹带
		float hband = (1.0 - smoothstep(0.0, 0.55, abs(r - (arena_radius - 0.85))));
		float chevron = step(0.5, fract((ang * 14.0 + r * 0.8) * 1.2));
		vec3 hazard = vec3(0.88, 0.58, 0.14) * chevron * hband * 0.28;
		float ring_c = (1.0 - smoothstep(0.0, 0.09, abs(r - 5.2 * u_ring_scale))) + (1.0 - smoothstep(0.0, 0.08, abs(r - 13.8 * u_ring_scale))) * 0.7;
		edge_col = mix(vec3(0.66, 0.32, 1.0), vec3(0.24, 0.86, 1.0), 0.5 + 0.5 * sin(u_time * 1.5 + ang * 3.0));
		albedo = base + vec3(0.025, 0.035, 0.06) * grid_line + hazard;
		emission = pcb + vec3(0.32, 0.72, 1.0) * ring_c * 0.28 + edge_col * edge * 0.45;
		metal = 0.72 - grid_line * 0.18;
		rough = mix(0.24, 0.44, ch);
	} else if (u_stage_mode == 3) {
		// ---- 玄冰剑阁：寒玉冰面石板 + 冰裂纹 + 八方霜剑法阵 ----
		float tile_r = abs(fract(r * 0.30) - 0.5);
		float tile_a = abs(fract((ang + 3.14159) * 16.0 / 6.28318) - 0.5);
		float seam = (1.0 - smoothstep(0.0, 0.026, tile_r)) * 0.42
				   + (1.0 - smoothstep(0.0, 0.022, tile_a)) * smoothstep(2.6, 5.8, r) * 0.30;
		vec3 base = mix(vec3(0.055, 0.095, 0.150), vec3(0.115, 0.185, 0.265), n1 * 0.46 + n3 * 0.38 + n2 * 0.16);
		base -= vec3(seam * 0.032);
		float crack = 1.0 - smoothstep(0.0, 0.028, abs(fbm(p * 0.62 + 2.1) - 0.5));
		vec3 frost_vein = vec3(0.48, 0.88, 1.0) * crack * 0.28;
		float sr1 = 1.0 - smoothstep(0.0, 0.09, abs(r - 4.8 * u_ring_scale));
		float sr2 = 1.0 - smoothstep(0.0, 0.08, abs(r - 12.8 * u_ring_scale));
		float sr3 = 1.0 - smoothstep(0.0, 0.09, abs(r - 20.6 * u_ring_scale));
		float blade = (1.0 - smoothstep(0.0, 0.014, abs(sin(ang * 4.0)))) * smoothstep(4.8 * u_ring_scale, 5.6 * u_ring_scale, r) * (1.0 - smoothstep(19.8 * u_ring_scale, 20.8 * u_ring_scale, r)) * 0.38;
		vec3 inlay = vec3(0.76, 0.92, 1.0) * (sr1 + sr2 * 0.8 + sr3 * 0.85 + blade);
		edge_col = vec3(0.50, 0.90, 1.0);
		albedo = base + frost_vein * 0.55 + inlay * 0.34;
		emission = frost_vein * 0.40 + inlay * 0.28 + edge_col * edge * 0.44;
		metal = 0.46 + clamp(sr1 + sr2 + sr3, 0.0, 1.0) * 0.22;
		rough = mix(0.28, 0.50, n2);
	} else if (u_stage_mode == 4) {
		vec2 tile = p / vec2(2.4, 1.2);
		tile.x += mod(floor(tile.y), 2.0) * 0.5;
		vec2 joint = abs(fract(tile) - 0.5) * vec2(2.4, 1.2);
		float slab = smoothstep(0.012, 0.052, min(1.2 - joint.x, 0.6 - joint.y));
		float path = abs(mod(r + 3.5, 7.0) - 3.5);
		float gold = 1.0 - smoothstep(0.015, 0.055, abs(path - 1.15));
		float shade = smoothstep(0.40, 0.62, n1 * 0.5 + n2 * 0.32 + n3 * 0.18);
		vec3 moss = mix(vec3(0.075, 0.105, 0.08), vec3(0.12, 0.13, 0.11), 1.0 - smoothstep(0.96, 1.15, path));
		albedo = moss * (0.65 + 0.35 * slab) * (1.0 - 0.32 * shade);
		edge_col = vec3(0.36, 0.85, 0.49);
		emission = vec3(0.34, 0.21, 0.06) * gold + edge_col * edge * 0.35;
		metal = 0.06 + gold * 0.42;
		rough = 0.74 + n2 * 0.14;
	} else {
		// ---- 星海神殿：深曜石蓝灰大理石 + 暖金青铜罗盘法阵 ----
		float tile_r = abs(fract(r * 0.32) - 0.5);
		float tile_a = abs(fract((ang + 3.14159) * 20.0 / 6.28318) - 0.5);
		float seam = (1.0 - smoothstep(0.0, 0.030, tile_r)) * 0.50
				   + (1.0 - smoothstep(0.0, 0.022, tile_a)) * smoothstep(2.2, 5.5, r) * 0.35;
		vec3 base = mix(vec3(0.048, 0.060, 0.102), vec3(0.086, 0.100, 0.150),
						n1 * 0.50 + n3 * 0.45 + n2 * 0.12);
		base -= vec3(seam * 0.030);
		float vein = 1.0 - smoothstep(0.0, 0.035, abs(fbm(p * 0.55 + 7.3) - 0.5));
		vec3 lazuli = vec3(0.10, 0.34, 0.55) * vein * 0.32;
		float ring1 = 1.0 - smoothstep(0.0, 0.10, abs(r - 4.0 * u_ring_scale));
		float ring2 = 1.0 - smoothstep(0.0, 0.09, abs(r - 11.0 * u_ring_scale));
		float ring3 = 1.0 - smoothstep(0.0, 0.09, abs(r - 18.0 * u_ring_scale));
		float ring4 = 1.0 - smoothstep(0.0, 0.10, abs(r - 24.5 * u_ring_scale));
		float rings = ring1 + ring2 * 0.85 + ring3 * 0.85 + ring4;
		float spokes = (1.0 - smoothstep(0.0, 0.010, abs(sin(ang * 6.0))))
					 * smoothstep(4.2 * u_ring_scale, 5.0 * u_ring_scale, r) * (1.0 - smoothstep(24.2 * u_ring_scale, 24.9 * u_ring_scale, r)) * 0.55;
		float star_mask = 1.0 - smoothstep(3.92, 4.05, r);
		float star_r = 2.5 + 1.1 * abs(cos(ang * 4.0));
		float star_edge = (1.0 - smoothstep(0.0, 0.10, abs(r - star_r))) * star_mask;
		float star_core = 1.0 - smoothstep(0.0, 0.55, r);
		float rang = ang - u_time * 0.18;
		float rune_seg = floor(rang * 2.549);
		float runes = (1.0 - smoothstep(0.0, 0.06, abs(r - 1.55)))
					* step(0.45, fract(rang * 2.549))
					* (0.65 + 0.35 * sin(u_time * 2.2 + rune_seg * 1.7));
		float ring_inner = 1.0 - smoothstep(0.0, 0.05, abs(r - 0.85));
		vec3 gold = vec3(0.95, 0.72, 0.32);
		vec3 inlay = gold * (rings * 0.85 + spokes + star_edge + ring_inner * 0.9);
		vec3 rune_glow = vec3(1.00, 0.82, 0.45) * (runes * 1.35 + star_core * 0.35);
		edge_col = mix(vec3(0.35, 0.75, 1.0), vec3(0.78, 0.36, 1.0), 0.5 + 0.5 * sin(u_time * 1.6 + ang * 4.0));
		albedo = base + inlay * 0.55 + lazuli;
		emission = inlay * 0.90 + rune_glow + edge_col * edge * (0.90 + 0.45 * sin(u_time * 2.4)) + lazuli * 0.8;
		metal = clamp(rings + spokes + star_edge, 0.0, 1.0) * 0.80 + 0.15;
		rough = mix(0.34, 0.62, n2) - clamp(rings + spokes, 0.0, 1.0) * 0.18;
	}

	if (u_domain > 0.001) {
		vec3 void_base = mix(vec3(0.014, 0.018, 0.032), vec3(0.030, 0.038, 0.062), n1 * 0.55);
		vec3 void_em = edge_col * edge * 0.25;
		albedo = mix(albedo, void_base, u_domain);
		emission = mix(emission, void_em, u_domain);
	}

	float e = 0.06;
	float nx = noise(p * 2.6 + vec2(e, 0.0)) - noise(p * 2.6 - vec2(e, 0.0));
	float nz = noise(p * 2.6 + vec2(0.0, e)) - noise(p * 2.6 - vec2(0.0, e));
	vec3 wn = normalize(vec3(nx * 1.6, 1.0, nz * 1.6));
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);

	ALBEDO = min(albedo, vec3(0.90));
	METALLIC = metal;
	ROUGHNESS = rough;
	EMISSION = emission;
}
"""
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = shader
	floor_mat.set_shader_parameter("arena_radius", arena_radius)

	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = arena_radius + 1.0
	mesh.bottom_radius = arena_radius + 2.8
	mesh.height = 1.6
	mesh.radial_segments = 96
	_disc_mesh = mesh
	disc.mesh = mesh
	disc.position.y = -0.8
	disc.material_override = floor_mat
	add_child(disc)

	# 外圈石质平台阶梯
	var rim_mesh := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = arena_radius - 0.1
	torus.outer_radius = arena_radius + 2.2
	torus.rings = 72
	torus.ring_segments = 16
	_rim_mesh = torus
	rim_mesh.mesh = torus
	rim_mesh.scale.y = 0.55
	rim_mesh.position.y = 0.15
	rim_mesh.material_override = _stone_mat
	add_child(rim_mesh)


# ============================================================
# 边界能量墙（保留战斗范围提示）
# ============================================================
func _build_boundary_wall() -> void:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, blend_add, unshaded, depth_draw_never;
uniform float u_time = 0.0;
uniform vec3 u_accent = vec3(0.25, 0.68, 1.0);
uniform float u_band_repeat = 24.0;
uniform int u_stage_mode = 0;
void fragment() {
	float h = UV.y;
	float fade = pow(1.0 - h, 2.2) * 0.52;
	float band = 1.0 - smoothstep(0.0, 0.08, abs(fract(UV.x * u_band_repeat) - 0.5));
	float scan = 0.65 + 0.35 * sin(h * 26.0 - u_time * 3.0);
	vec3 top_col = (u_stage_mode == 1) ? vec3(0.84, 0.94, 0.72) : ((u_stage_mode == 2) ? vec3(0.76, 0.32, 1.0) : ((u_stage_mode == 3) ? vec3(0.56, 0.84, 1.0) : vec3(0.82, 0.35, 1.0)));
	if (u_stage_mode == 4) { top_col = vec3(0.92, 0.72, 0.34); }
	vec3 col = mix(u_accent, top_col, h);
	ALBEDO = min(col * (0.4 + 0.6 * band) * scan, vec3(0.90));
	ALPHA = clamp(fade * (0.36 + 0.56 * band), 0.0, 0.42);
}
"""
	barrier_mat = ShaderMaterial.new()
	barrier_mat.shader = sh

	var wall := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = arena_radius
	cyl.bottom_radius = arena_radius
	cyl.height = 5.5
	cyl.radial_segments = 96
	cyl.cap_top = false
	cyl.cap_bottom = false
	_wall_mesh = cyl
	wall.mesh = cyl
	wall.position.y = 2.75
	wall.material_override = barrier_mat
	add_child(wall)


# ============================================================
# 3a. 东/南/西/北 四座巨型能量牌楼（高 ~16m，360° 方位感）
# ============================================================
func _build_grand_arches(lamp: StandardMaterial3D) -> void:
	var arch_r: float = arena_radius + 5.2
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0
		var arch := Node3D.new()
		arch.position = Vector3(cos(ang) * arch_r, 0.0, sin(ang) * arch_r)
		arch.rotation.y = -ang

		# 方底座
		var base := MeshInstance3D.new()
		var base_m := BoxMesh.new()
		base_m.size = Vector3(9.2, 1.4, 3.2)
		base.mesh = base_m
		base.position.y = 0.7
		base.material_override = _stone_dark_mat
		arch.add_child(base)

		# 双立柱（八棱 + 金箍环）
		for side in [-1.0, 1.0]:
			var col_mesh := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.58
			cm.bottom_radius = 0.74
			cm.height = 11.6
			cm.radial_segments = 8
			col_mesh.mesh = cm
			col_mesh.position = Vector3(side * 3.4, 1.4 + 5.8, 0.0)
			col_mesh.material_override = _stone_mat
			arch.add_child(col_mesh)

			var band := MeshInstance3D.new()
			var bm := CylinderMesh.new()
			bm.top_radius = 0.80
			bm.bottom_radius = 0.80
			bm.height = 0.42
			bm.radial_segments = 8
			band.mesh = bm
			band.position = Vector3(side * 3.4, 8.2, 0.0)
			band.material_override = _gold_mat
			arch.add_child(band)

			# 柱础
			var foot := MeshInstance3D.new()
			var fm := BoxMesh.new()
			fm.size = Vector3(1.9, 0.8, 1.9)
			foot.mesh = fm
			foot.position = Vector3(side * 3.4, 1.8, 0.0)
			foot.material_override = _stone_dark_mat
			arch.add_child(foot)

		# 横梁
		var beam := MeshInstance3D.new()
		var beam_m := BoxMesh.new()
		beam_m.size = Vector3(9.8, 1.7, 2.3)
		beam.mesh = beam_m
		beam.position.y = 13.85
		beam.material_override = _stone_mat
		arch.add_child(beam)

		# 顶部檐冠
		var crest := MeshInstance3D.new()
		var crest_m := BoxMesh.new()
		crest_m.size = Vector3(7.2, 0.9, 1.7)
		crest.mesh = crest_m
		crest.position.y = 15.15
		crest.material_override = _stone_dark_mat
		arch.add_child(crest)

		# 梁上发光阵纹饰条（面向场内）
		var strip := MeshInstance3D.new()
		var strip_m := BoxMesh.new()
		strip_m.size = Vector3(7.6, 0.16, 0.10)
		strip.mesh = strip_m
		strip.position = Vector3(0.0, 13.55, -1.18)
		strip.material_override = lamp
		arch.add_child(strip)

		# 中央悬浮阵纹宝石（青/紫交替）
		var gem := MeshInstance3D.new()
		var gm := SphereMesh.new()
		gm.radius = 0.62
		gm.height = 1.5
		gm.radial_segments = 6
		gm.rings = 3
		gem.mesh = gm
		gem.position = Vector3(0.0, 12.2, -0.4)
		gem.material_override = lamp if _stage_mode in [1, 3] or i % 2 == 0 else _gem_purple_mat
		arch.add_child(gem)

		stage_root.add_child(arch)
		_register_far_decor(arch)


# ============================================================
# 3b. 16 根复合火炬石柱（底座台阶→八棱柱身→金箍环→火盆晶核→火焰+火星粒子）
# ============================================================
func _make_rim_lamp_material() -> StandardMaterial3D:
	if _stage_mode == 0:
		return _gem_cyan_mat
	var mat := StandardMaterial3D.new()
	match _stage_mode:
		1:
			mat.albedo_color = Color(0.54, 0.96, 0.76)
			mat.emission_energy_multiplier = 0.68
		2:
			mat.albedo_color = Color(0.08, 0.90, 1.0)
			mat.emission_energy_multiplier = 1.35
		3:
			mat.albedo_color = Color(0.32, 0.78, 1.0)
			mat.emission_energy_multiplier = 0.52
	mat.emission_enabled = true
	mat.emission = mat.albedo_color
	_register_dim_mat(mat)
	return mat


func _lamp_segment(parent: Node3D, mat: StandardMaterial3D, y: float, bottom: float, top: float, height: float) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.radial_segments = 6
	mesh.bottom_radius = bottom
	mesh.top_radius = top
	mesh.height = height
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = mat
	part.position.y = y
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part


func _build_torch_pillars(lamp: StandardMaterial3D) -> void:
	var count := 16
	var r: float = arena_radius + 3.0
	for i in range(count):
		var ang: float = TAU * float(i) / float(count)
		var h: float = 11.5 if i % 2 == 0 else 8.2
		if _stage_mode == 3:
			h *= 0.56
		var holder := Node3D.new()
		holder.position = Vector3(cos(ang) * r, 0.0, sin(ang) * r)
		holder.rotation.y = -ang

		# 底座双台阶
		var step1 := MeshInstance3D.new()
		var s1 := BoxMesh.new()
		s1.size = Vector3(2.0, 0.36, 2.0)
		step1.mesh = s1
		step1.position.y = 0.18
		step1.material_override = _stone_dark_mat
		holder.add_child(step1)

		var step2 := MeshInstance3D.new()
		var s2 := BoxMesh.new()
		s2.size = Vector3(1.5, 0.36, 1.5)
		step2.mesh = s2
		step2.position.y = 0.52
		step2.material_override = _stone_mat
		holder.add_child(step2)

		# 八棱柱身
		var shaft := MeshInstance3D.new()
		var sm := CylinderMesh.new()
		sm.top_radius = 0.44
		sm.bottom_radius = 0.60
		sm.height = h
		sm.radial_segments = 8
		shaft.mesh = sm
		shaft.position.y = 0.70 + h * 0.5
		shaft.material_override = _stone_mat
		holder.add_child(shaft)

		# 柱腰金属箍环
		var band := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = 0.66
		bm.bottom_radius = 0.66
		bm.height = 0.30
		bm.radial_segments = 8
		band.mesh = bm
		band.position.y = 0.70 + h * 0.62
		band.material_override = _gold_mat
		holder.add_child(band)

		# 顶部悬浮火盆
		var bowl := MeshInstance3D.new()
		var bowl_m := CylinderMesh.new()
		bowl_m.top_radius = 0.62
		bowl_m.bottom_radius = 0.30
		bowl_m.height = 0.55
		bowl_m.radial_segments = 8
		bowl.mesh = bowl_m
		bowl.position.y = 0.70 + h + 0.42
		bowl.material_override = _gold_mat
		holder.add_child(bowl)
		stage_root.add_child(holder)
		pillars.append(holder)
		_register_far_decor(holder)

		var base_y := bowl.position.y + 0.275
		match _stage_mode:
			1:
				_lamp_segment(holder, lamp, base_y + 0.48, 0.42, 0.51, 0.96)
				_lamp_segment(holder, _gold_mat, base_y + 1.08, 0.66, 0.20, 0.24)
				continue
			2:
				_lamp_segment(holder, lamp, base_y + 0.55, 0.23, 0.23, 1.10)
				_lamp_segment(holder, _gem_purple_mat, base_y + 1.25, 0.36, 0.36, 0.14)
				continue
			3:
				_lamp_segment(holder, lamp, base_y + 0.64, 0.34, 0.0, 1.28)
				for j in range(6):
					var angle := TAU * j / 6.0
					var petal := _lamp_segment(holder, lamp, base_y + 0.33, 0.22, 0.0, 0.92)
					petal.position += Vector3(sin(angle), 0.0, cos(angle)) * 0.42
					petal.rotation = Vector3(0.76, angle, 0.0)
				continue

		# 暖金跳动火焰光球
		var flame := MeshInstance3D.new()
		var fm := SphereMesh.new()
		fm.radius = 0.36
		fm.height = 0.80
		fm.radial_segments = 8
		fm.rings = 4
		flame.mesh = fm
		flame.position.y = 0.70 + h + 0.88
		flame.material_override = _flame_mat
		holder.add_child(flame)
		flames.append(flame)
		flame_phase.append(randf() * TAU)

		# 高柱顶端再加一枚悬浮晶核
		if i % 2 == 0:
			var gem := MeshInstance3D.new()
			var gm := SphereMesh.new()
			gm.radius = 0.42
			gm.height = 1.05
			gm.radial_segments = 6
			gm.rings = 3
			gem.mesh = gm
			gem.position.y = 0.70 + h + 1.85
			gem.material_override = _gem_cyan_mat if i % 4 == 0 else _gem_purple_mat
			holder.add_child(gem)

		# 向上飘浮的火星/灵光粒子
		var sparks := GPUParticles3D.new()
		sparks.amount = 22
		sparks.lifetime = 1.9
		sparks.randomness = 0.45
		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 1.0, 0.0)
		pm.spread = 15.0
		pm.gravity = Vector3(0.0, 0.85, 0.0)
		pm.initial_velocity_min = 0.7
		pm.initial_velocity_max = 1.7
		pm.scale_min = 0.035
		pm.scale_max = 0.09
		pm.color = Color(1.0, 0.68, 0.28)
		sparks.process_material = pm
		sparks.draw_pass_1 = _spark_mesh
		sparks.position.y = 0.70 + h + 0.80
		holder.add_child(sparks)

		# 两盏远端火盆暖光（东西对角，克制数量防过曝）
		if i == 0 or i == 8:
			var ol := OmniLight3D.new()
			ol.light_color = Color(1.0, 0.70, 0.38)
			ol.light_energy = 0.85
			ol.omni_range = 10.0
			ol.omni_attenuation = 1.8
			ol.position.y = 0.70 + h + 0.9
			holder.add_child(ol)


# ============================================================
# 3g. 超大场方位界碑细柱与地面同心/风柱导引细环（纯视觉、零碰撞、不投影）
# ============================================================
func _add_guide_part(parent: Node3D, mesh: Mesh, mat: Material, pos: Vector3, label: String, scl: Vector3 = Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = label
	mi.mesh = mesh
	mi.material_override = mat
	mi.position = pos
	mi.scale = scl
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _flat_ring_strip(st: SurfaceTool, inner_r: float, outer_r: float, segs: int) -> void:
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var p00 := d0 * inner_r
		var p01 := d0 * outer_r
		var p10 := d1 * inner_r
		var p11 := d1 * outer_r
		for v in [p00, p10, p11, p00, p11, p01]:
			st.add_vertex(v)


func _flat_tick_quad(st: SurfaceTool, angle: float, r0: float, r1: float, half_w: float) -> void:
	var dir := Vector3(cos(angle), 0.0, sin(angle))
	var side := Vector3(-sin(angle), 0.0, cos(angle)) * half_w
	var a := dir * r0
	var b := dir * r1
	for v in [a - side, a + side, b + side, a - side, b + side, b - side]:
		st.add_vertex(v)


func _make_ground_guide_material(tint: Color, alpha: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_color = Color(clampf(tint.r, 0.0, 0.80), clampf(tint.g, 0.0, 0.80), clampf(tint.b, 0.0, 0.80), clampf(alpha, 0.0, 0.22))
	_register_dim_mat(mat)
	return mat


func _build_giant_boundary_steles(accent: Color) -> void:
	if not GameState.is_giant_radius(arena_radius) or stage_root == null:
		return
	var root := Node3D.new()
	root.name = "OuterBoundarySteles"
	stage_root.add_child(root)

	var ring_r: float = arena_radius - 0.6
	var base_h := 4.2
	var cardinal_boost := 1.2

	# 纤细暗金柱身（略带舞台主题色倾向），顶冠/底座沿用舞台金箍材质。
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = Color(0.42, 0.33, 0.18).lerp(accent.darkened(0.55), 0.20)
	shaft_mat.metallic = 0.68
	shaft_mat.roughness = 0.40

	# 主题色内嵌细竖条（微亮，领域展开同步压暗）。
	var strip_mat := StandardMaterial3D.new()
	strip_mat.albedo_color = Color(minf(accent.r, 0.78) * 0.72, minf(accent.g, 0.78) * 0.72, minf(accent.b, 0.78) * 0.72)
	strip_mat.emission_enabled = true
	strip_mat.emission = Color(minf(accent.r, 0.80), minf(accent.g, 0.80), minf(accent.b, 0.80))
	strip_mat.emission_energy_multiplier = 0.38
	_register_dim_mat(strip_mat)

	# 主方位晶环：微亮主题色，低发光能量防过曝，领域展开同步压暗。
	var crystal_col := Color(minf(accent.r, 0.80), minf(accent.g, 0.80), minf(accent.b, 0.80))
	var ring_glow_mat := StandardMaterial3D.new()
	ring_glow_mat.albedo_color = crystal_col
	ring_glow_mat.roughness = 0.26
	ring_glow_mat.metallic = 0.18
	ring_glow_mat.emission_enabled = true
	ring_glow_mat.emission = crystal_col
	ring_glow_mat.emission_energy_multiplier = 0.85
	_register_dim_mat(ring_glow_mat)

	var plinth_mesh := CylinderMesh.new()
	plinth_mesh.top_radius = 0.32
	plinth_mesh.bottom_radius = 0.36
	plinth_mesh.height = 0.18
	plinth_mesh.radial_segments = 8

	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.18
	shaft_mesh.bottom_radius = 0.18
	shaft_mesh.height = 1.0
	shaft_mesh.radial_segments = 8

	var cap_mesh := CylinderMesh.new()
	cap_mesh.top_radius = 0.22
	cap_mesh.bottom_radius = 0.19
	cap_mesh.height = 0.14
	cap_mesh.radial_segments = 8

	var strip_mesh := BoxMesh.new()
	strip_mesh.size = Vector3(0.04, 1.0, 0.05)

	var crystal_ring_mesh := TorusMesh.new()
	crystal_ring_mesh.inner_radius = 0.16
	crystal_ring_mesh.outer_radius = 0.29
	crystal_ring_mesh.rings = 32
	crystal_ring_mesh.ring_segments = 8

	for i in range(12):
		var is_cardinal: bool = (i % 3 == 0)
		var ang: float = TAU * float(i) / 12.0
		var h: float = base_h + (cardinal_boost if is_cardinal else 0.0)
		var holder := Node3D.new()
		holder.name = ("CardinalStele_%02d" if is_cardinal else "Stele_%02d") % i
		holder.position = Vector3(cos(ang) * ring_r, 0.0, sin(ang) * ring_r)
		holder.rotation.y = -ang
		root.add_child(holder)

		_add_guide_part(holder, plinth_mesh, _gold_mat, Vector3(0.0, 0.09, 0.0), "Plinth")
		var shaft_h: float = h - 0.32
		_add_guide_part(holder, shaft_mesh, shaft_mat, Vector3(0.0, 0.18 + shaft_h * 0.5, 0.0), "Shaft", Vector3(1.0, shaft_h, 1.0))
		_add_guide_part(holder, cap_mesh, _gold_mat, Vector3(0.0, h - 0.07, 0.0), "Cap")
		# 面向场心（局部 -X）的内嵌主题色细条，嵌入柱身不留缝隙。
		var strip_h: float = h - 0.95
		_add_guide_part(holder, strip_mesh, strip_mat, Vector3(-0.170, 0.45 + strip_h * 0.5, 0.0), "AccentStrip", Vector3(1.0, strip_h, 1.0))
		if is_cardinal:
			# 每 90° 主方位晶环嵌于加高柱冠下方（内径 0.16 嵌入 0.18 半径柱身）。
			_add_guide_part(holder, crystal_ring_mesh, ring_glow_mat, Vector3(0.0, h - 0.48, 0.0), "CrystalRing")


func _build_giant_ground_guides() -> void:
	if not GameState.is_giant_radius(arena_radius) or stage_root == null:
		return
	var root := Node3D.new()
	root.name = "GroundGuideRings"
	stage_root.add_child(root)

	# 1) 封闭结界和中外环加刻度，保留开放领域的无刻度参考线。
	var dark_gold := Color(0.60, 0.47, 0.22, 1.0)
	var ref_mat := _make_ground_guide_material(dark_gold, 0.20)
	var ref_radii: Array[float] = [GameState.DOMAIN_RADIUS_CLOSED, GameState.DOMAIN_RADIUS_OPEN, 35.0]
	var ref_names: Array[String] = ["ClosedDomainRefRing", "OpenDomainRefRing", "MidOuterRefRing"]
	for idx in range(ref_radii.size()):
		var rr: float = ref_radii[idx]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		_flat_ring_strip(st, rr - 0.05, rr + 0.05, 192 if idx == 0 else 288)
		if rr != GameState.DOMAIN_RADIUS_OPEN:
			var ticks_per_sector := 4 if idx == 0 else 8
			var ticks := 12 * ticks_per_sector
			for k in range(ticks):
				var major := k % ticks_per_sector == 0
				var angle := TAU * float(k) / float(ticks)
				_flat_tick_quad(st, angle, rr + 0.10, rr + (0.78 if major else 0.40), 0.065 if major else 0.04)
		# 地面 y=0，DomainOverlay 圆盘 y=0.09，刻度与环带留缝且共用网格。
		_add_guide_part(root, st.commit(), ref_mat, Vector3(0.0, 0.025, 0.0), ref_names[idx])


# 全场风柱共用一个透明表面。UV.x 区分底圈、升环、风带、双箭头和超大场地标。
func _build_updraft_guides() -> void:
	if jump_pads.is_empty():
		return
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_uv(Vector2.ZERO)
	_flat_ring_strip(st, 0.74, 0.84, 40)
	for i in range(4):
		var axes := Basis(Vector3.UP, i * TAU / 4.0)
		st.add_vertex(axes * Vector3(-0.13, 0, 0.68))
		st.add_vertex(axes * Vector3(0.13, 0, 0.68))
		st.add_vertex(axes * Vector3(0, 0, 0.48))
	for i in range(3):
		st.set_uv(Vector2(1.0, i / 3.0))
		_flat_ring_strip(st, 0.92, 1.0, 28)
	for i in range(4):
		var axes := Basis(Vector3.UP, i * TAU / 4.0)
		st.set_uv(Vector2(2.0, 0.0))
		st.add_vertex(axes * Vector3(-0.24, 0, 0.60))
		st.add_vertex(axes * Vector3(-0.13, 0, 0.60))
		st.set_uv(Vector2(2.0, 1.0))
		st.add_vertex(axes * Vector3(0.30, 1, 0.72))

	# 箭头下沿留一条深色衬线，浅色天空和冰面上也能读出朝向。
	for row in range(2):
		for side in [-1, 1]:
			var peak := Vector3(0, 0.12 + row * 0.48, 0)
			var end := peak + Vector3(side * 0.72, -0.38, 0)
			for band in range(2):
				st.set_uv(Vector2(3.0, band))
				var hi := Vector3.UP * (0.18 if band == 1 else 0.0)
				var lo := Vector3.DOWN * (0.0 if band == 1 else 0.10)
				for v in [peak + lo, end + lo, end + hi, peak + lo, end + hi, peak + hi]:
					st.add_vertex(v)

	if GameState.is_giant_radius(arena_radius):
		st.set_uv(Vector2(4.0, 0.0))
		_flat_ring_strip(st, 1.24, 1.30, 40)
		for k in range(4):
			_flat_tick_quad(st, TAU * k / 4.0, 1.40, 1.78, 0.036)
	st.index()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = st.commit()
	batch.instance_count = jump_pads.size()
	for i in range(jump_pads.size()):
		jump_pads[i].bind_wind(batch, i)
	var guides := MultiMeshInstance3D.new()
	guides.name = "UpdraftGuides"
	guides.multimesh = batch
	guides.extra_cull_margin = 6.0
	guides.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _wind_mat == null:
		_wind_mat = _make_wind_material()
	guides.material_override = _wind_mat
	stage_root.add_child(guides)


func _make_wind_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;
uniform bool low_perf = false;

void vertex() {
	float radius = INSTANCE_CUSTOM.x;
	float dim = INSTANCE_CUSTOM.y;
	float surge = INSTANCE_CUSTOM.z;
	float dist = length(MODELVIEW_MATRIX[3].xyz);
	float far_mix = smoothstep(14.0, 58.0, dist);
	float phase = u_time * 0.85 + float(INSTANCE_ID) * 0.37;
	vec3 tint = min(COLOR.rgb, vec3(0.94));
	float opacity = 0.0;
	if (UV.x < 0.5) {
		VERTEX.xz *= radius;
		VERTEX.y = 0.12;
		opacity = 0.78 + 0.12 * sin(phase * 3.0);
	} else if (UV.x < 1.5) {
		float t = fract(phase + UV.y);
		// 微斜环带在低机位仍有厚度，远端升环与箭头相接。
		VERTEX.y = 0.28 + t * (2.85 + far_mix) + (length(VERTEX.xz) - 0.96);
		VERTEX.xz *= radius * (0.63 + t * 0.28);
		opacity = min(0.92, (1.0 - t) * (0.52 + 0.14 * far_mix) + surge);
	} else if (UV.x < 2.5) {
		// 低配将风带收成退化三角形，保留完整的弹跳提示。
		if (low_perf) {
			VERTEX = vec3(0.0);
		} else {
			float c = cos(phase);
			float s = sin(phase);
			VERTEX.xz = mat2(vec2(c, s), vec2(-s, c)) * VERTEX.xz * radius;
			VERTEX.y = 0.20 + UV.y * (2.8 + far_mix);
			opacity = (1.0 - UV.y) * 0.32;
		}
	} else if (UV.x < 3.5) {
		// 只旋转箭头朝向镜头。近景让出角色头顶，远景放大，始终接受场景深度遮挡。
		float lift = 2.84 + far_mix * 1.4 + 0.10 * sin(phase * 4.0);
		vec3 facing = INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y;
		VERTEX = vec3(0.0, lift, 0.0) + facing * (0.86 + far_mix * 0.96);
		tint = mix(vec3(0.022, 0.045, 0.082), mix(tint, vec3(1.0), 0.22), UV.y);
		opacity = smoothstep(3.0, 9.0, dist) * (0.64 + 0.30 * far_mix);
	} else {
		VERTEX.xz *= radius;
		VERTEX.y = -0.028;
		tint = mix(tint, vec3(0.60, 0.47, 0.22), 0.35);
		opacity = 0.22;
	}
	COLOR = vec4(tint, opacity * dim);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ALPHA = COLOR.a;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	return mat


# ============================================================
# 3c. 飘动长条战旗（红/青/白/紫四阵营，顶点着色器波浪）
# ============================================================
func _make_banner_material(color: Color) -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled;
uniform vec4 banner_color : source_color = vec4(0.75, 0.18, 0.22, 1.0);
uniform vec4 accent_color : source_color = vec4(0.95, 0.80, 0.45, 1.0);
uniform float u_phase = 0.0;
varying float v_shade;

void vertex() {
	float amp = UV.y * UV.y;
	float w1 = sin(TIME * 1.7 + u_phase + UV.y * 4.5 + UV.x * 2.0);
	float w2 = sin(TIME * 2.9 + u_phase * 1.7 + UV.y * 8.0) * 0.35;
	VERTEX.z += (w1 * 0.28 + w2 * 0.12) * amp;
	VERTEX.x += sin(TIME * 1.1 + u_phase) * 0.06 * amp;
	v_shade = 0.82 + 0.18 * cos(TIME * 1.7 + u_phase + UV.y * 4.5 + UV.x * 2.0);
}

void fragment() {
	float border = step(UV.x, 0.07) + step(0.93, UV.x) + step(0.90, UV.y);
	vec2 c = UV - vec2(0.5, 0.36);
	float sigil = 1.0 - smoothstep(0.0, 0.030, abs(length(c * vec2(1.0, 1.45)) - 0.16));
	vec3 col = banner_color.rgb * v_shade;
	col = mix(col, accent_color.rgb, clamp(border * 0.85 + sigil, 0.0, 1.0));
	ALBEDO = col;
	ROUGHNESS = 0.75;
	EMISSION = accent_color.rgb * sigil * 0.55;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = sh
	mat.set_shader_parameter("banner_color", color)
	mat.set_shader_parameter("u_phase", randf() * TAU)
	return mat


func _spawn_banner(anchor: Vector3, face_ang: float, mat: ShaderMaterial) -> void:
	var b := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(1.35, 4.2)
	qm.subdivide_width = 6
	qm.subdivide_depth = 16
	b.mesh = qm
	b.position = anchor + Vector3(0.0, -2.16, 0.0)
	b.rotation.y = face_ang
	b.material_override = mat
	stage_root.add_child(b)
	_register_far_decor(b)


func _build_banners() -> void:
	# DeepSeek 红 / Claude 青 / GPT 白 / Gemini 紫
	var faction_cols: Array[Color] = [
		Color(0.72, 0.14, 0.18),
		Color(0.10, 0.52, 0.58),
		Color(0.82, 0.82, 0.86),
		Color(0.42, 0.20, 0.68),
	]
	var mats: Array[ShaderMaterial] = []
	for c in faction_cols:
		mats.append(_make_banner_material(c))

	# 四座牌楼横梁两侧各挂一面（共 8 面）
	var arch_r: float = arena_radius + 5.2
	for i in range(4):
		var ang: float = TAU * float(i) / 4.0
		var tangent := Vector3(-sin(ang), 0.0, cos(ang))
		var radial := Vector3(cos(ang), 0.0, sin(ang))
		for side in [-1.0, 1.0]:
			var anchor: Vector3 = radial * arch_r + tangent * side * 2.1 + Vector3(0.0, 13.0, 0.0) - radial * 1.3
			var mi: int = (i * 2 + (0 if side < 0.0 else 1)) % 4
			_spawn_banner(anchor, -ang + PI * 0.5, mats[mi])

	# 主柱 1/5/9/13 号侧挂战旗（共 4 面，合计 12 面）
	var pr: float = arena_radius + 3.0
	for k in range(4):
		var pi: int = k * 4 + 1
		var ang2: float = TAU * float(pi) / 16.0
		var anchor2 := Vector3(cos(ang2) * (pr - 0.8), 8.6, sin(ang2) * (pr - 0.8))
		_spawn_banner(anchor2, -ang2 + PI * 0.5, mats[k])


# ============================================================
# 3d. 三层中空环形看台 + MultiMesh 观众灯海（270+ 呼吸灯火）
# ============================================================
func _build_stands_and_audience() -> void:
	var tier_data: Array[Vector2] = []  # x: 半径, y: 顶面高度
	for tier in range(3):
		var segs := 32
		var r_tier: float = arena_radius + 7.2 + float(tier) * 5.2
		var h_tier: float = 2.4 + float(tier) * 2.5
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.10 + tier * 0.02, 0.12 + tier * 0.02, 0.20 + tier * 0.025)
		sm.roughness = 0.66
		sm.metallic = 0.22
		var bm := BoxMesh.new()
		bm.size = Vector3(TAU * r_tier / float(segs) * 0.96, h_tier, 3.6)
		for i in range(segs):
			var ang: float = TAU * float(i) / float(segs)
			var blk := MeshInstance3D.new()
			blk.mesh = bm
			blk.position = Vector3(cos(ang) * r_tier, h_tier * 0.5 - 0.4, sin(ang) * r_tier)
			blk.rotation.y = -ang + PI * 0.5
			blk.material_override = sm
			_stadium.add_child(blk)
		tier_data.append(Vector2(r_tier - 0.6, h_tier - 0.15))

	# ---- 观众席灯海点阵（MultiMesh 高性能，暖金/星蓝呼吸闪烁）----
	var lamp_mesh := SphereMesh.new()
	lamp_mesh.radius = 0.11
	lamp_mesh.height = 0.22
	lamp_mesh.radial_segments = 6
	lamp_mesh.rings = 4

	var lamp_shader := Shader.new()
	lamp_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
varying float v_phase;
varying vec3 v_col;
void vertex() {
	v_phase = INSTANCE_CUSTOM.x;
	v_col = COLOR.rgb;
}
void fragment() {
	float pulse = 0.55 + 0.45 * sin(TIME * (1.1 + v_phase) + v_phase * 40.0);
	ALBEDO = v_col * (0.45 + pulse * 0.9);
}
"""
	var lamp_mat := ShaderMaterial.new()
	lamp_mat.shader = lamp_shader

	var per_tier := 92
	var total: int = per_tier * tier_data.size()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = lamp_mesh
	mm.instance_count = total

	var idx := 0
	for tier in range(tier_data.size()):
		var lr: float = tier_data[tier].x
		var ly: float = tier_data[tier].y
		for j in range(per_tier):
			var ang2: float = TAU * float(j) / float(per_tier) + float(tier) * 0.11
			var pos := Vector3(cos(ang2) * lr, ly, sin(ang2) * lr)
			mm.set_instance_transform(idx, Transform3D(Basis(), pos))
			var warm: bool = (j + tier) % 3 != 0
			var c: Color = Color(1.0, 0.72, 0.38) if warm else Color(0.45, 0.72, 1.0)
			mm.set_instance_color(idx, c)
			mm.set_instance_custom_data(idx, Color(randf(), 0.0, 0.0, 0.0))
			idx += 1

	var mmi := MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = lamp_mat
	_stadium.add_child(mmi)


# ============================================================
# 3e. 高空反向旋转双层星环 + 浮空碎石阵
# ============================================================
func _build_sky_rings_and_rocks() -> void:
	# 高空环形灯光灯带
	var halo := MeshInstance3D.new()
	var ht := TorusMesh.new()
	ht.inner_radius = arena_radius + 5.5
	ht.outer_radius = arena_radius + 6.1
	ht.rings = 96
	ht.ring_segments = 12
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.45, 0.65, 1.0)
	hmat.emission_enabled = true
	hmat.emission = Color(0.45, 0.68, 1.0)
	hmat.emission_energy_multiplier = 2.0
	halo.mesh = ht
	halo.position.y = 22.5
	halo.material_override = hmat
	_stadium.add_child(halo)
	ring_ornaments.append(halo)
	_ring_mats.append(hmat)

	# 双层巨型星环（缓缓反向旋转）
	for i in range(2):
		var m := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 26.0 + float(i) * 10.0
		t.outer_radius = 26.3 + float(i) * 10.0
		t.rings = 96
		t.ring_segments = 8
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.55, 0.72, 1.0) if i == 0 else Color(0.85, 0.45, 1.0)
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 2.2
		m.mesh = t
		m.position.y = 26.0 + float(i) * 6.0
		m.rotation_degrees = Vector3(14.0 if i == 0 else -18.0, 0.0, 9.0 if i == 0 else -12.0)
		m.material_override = mat
		_stadium.add_child(m)
		ring_ornaments.append(m)
		_ring_mats.append(mat)

	# 浮空发光古石碎块阵（28~42m，20+ 块缓慢升降旋转）
	var rock_runemat := StandardMaterial3D.new()
	rock_runemat.albedo_color = Color(0.14, 0.17, 0.26)
	rock_runemat.roughness = 0.55
	rock_runemat.metallic = 0.3
	rock_runemat.emission_enabled = true
	rock_runemat.emission = Color(0.25, 0.60, 0.95)
	rock_runemat.emission_energy_multiplier = 0.9

	var rock_count := 22
	for i in range(rock_count):
		var ang: float = TAU * float(i) / float(rock_count) + randf() * 0.25
		var rr: float = randf_range(34.0, 48.0)
		var ry: float = randf_range(8.0, 18.0)
		var rock := MeshInstance3D.new()
		var pm := PrismMesh.new()
		pm.size = Vector3(randf_range(0.55, 1.65), randf_range(0.7, 2.0), randf_range(0.55, 1.55))
		rock.mesh = pm
		rock.position = Vector3(cos(ang) * rr, ry, sin(ang) * rr)
		rock.rotation = Vector3(randf() * PI, randf() * PI, randf() * PI)
		rock.material_override = _stone_mat if i % 3 != 0 else rock_runemat
		_stadium.add_child(rock)
		rocks.append(rock)
		rock_base_y.append(ry)
		rock_phase.append(randf() * TAU)
		rock_speed.append(randf_range(0.05, 0.22) * (1.0 if i % 2 == 0 else -1.0))


# ============================================================
# 3f. 全场柔和悬浮灵能光尘
# ============================================================
func _build_ambient_dust() -> void:
	var dust := GPUParticles3D.new()
	dust.amount = 260
	dust.lifetime = 12.0
	dust.preprocess = 12.0
	dust.randomness = 0.8
	var pm := ParticleProcessMaterial.new()
	_ambient_dust_pm = pm
	_ambient_dust = dust
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30.0, 2.0, 30.0)
	pm.direction = Vector3(0.0, 1.0, 0.0)
	pm.spread = 180.0
	pm.gravity = Vector3(0.0, 0.05, 0.0)
	pm.initial_velocity_min = 0.10
	pm.initial_velocity_max = 0.35
	pm.scale_min = 0.04
	pm.scale_max = 0.11
	pm.color = Color(0.78, 0.86, 1.0)
	dust.process_material = pm

	var dm := SphereMesh.new()
	dm.radius = 0.05
	dm.height = 0.1
	dm.radial_segments = 6
	dm.rings = 3
	var dmat := StandardMaterial3D.new()
	dmat.albedo_color = Color(0.75, 0.85, 1.0)
	dmat.emission_enabled = true
	dmat.emission = Color(0.60, 0.75, 1.0)
	dmat.emission_energy_multiplier = 1.4
	dm.material = dmat
	dust.draw_pass_1 = dm
	dust.position.y = 7.0
	_stadium.add_child(dust)


# ============================================================
# 对外契约：无量空处领域过渡（日光/雾气/地板/天空 → 黑洞星空）
# ============================================================
func set_domain_blend(blend: float, accent_color: Color = Color(0.32, 0.78, 1.0), ink_color: Color = Color(0.02, 0.03, 0.08)) -> void:
	var b: float = clampf(blend, 0.0, 1.0)
	_domain_blend = b
	if _atmosphere != null:
		_atmosphere.set_domain_dim(b)
	if _frost_decor != null:
		_frost_decor.set_domain_dim(b)
	if _bamboo_decor != null:
		_bamboo_decor.set_domain_dim(b)
	var dim_mul := lerpf(1.0, 0.10, b)
	if floor_mat:
		floor_mat.set_shader_parameter("u_domain", b)
	if sky_mat:
		sky_mat.set_shader_parameter("u_domain", b)
	if sun_light:
		var base_e := 1.32 if _stage_mode == 1 else (1.28 if _stage_mode == 2 else (1.25 if _stage_mode == 3 else 1.45))
		sun_light.light_energy = lerpf(base_e, 0.42, b)
		sun_light.light_specular = lerpf(0.35 if _stage_mode == 3 else 1.0, 0.06, b)
		sun_light.light_color = _sun_base_color.lerp(VOID_SUN.lerp(Color.WHITE, 0.65), b)
	if rim_light:
		rim_light.light_energy = lerpf(0.92, 0.85, b)
		rim_light.light_specular = lerpf(1.0, 0.045, b)
		var rim_tint := Color(0.80, 0.90, 1.0).lerp(accent_color, 0.30)
		rim_light.light_color = _rim_base_color.lerp(rim_tint, b)
	if fill_light:
		fill_light.light_energy = lerpf(0.20, 0.10, b) if _stage_mode == 3 else lerpf(0.42, 0.22, b)
	if world_env and world_env.environment:
		var env: Environment = world_env.environment
		env.ambient_light_sky_contribution = lerpf(1.0, 0.12, b)
		env.ambient_light_color = Color.BLACK.lerp(Color(0.84, 0.88, 1.0), b)
		env.ambient_light_energy = lerpf(0.50, 0.26, b)
		env.fog_light_color = _stage_fog_color.lerp(VOID_FOG.lerp(ink_color, 0.80), b)
		var base_fog := 0.0028 if _stage_mode == 1 else (0.0040 if _stage_mode == 2 else 0.0036)
		env.fog_density = lerpf(base_fog, 0.0048, b)
		env.glow_intensity = lerpf(0.48, 0.16, b)
		env.glow_strength = lerpf(0.80, 0.32, b)
		env.glow_bloom = lerpf(0.05, 0.0, b)
	for entry in _stage_dim_mats:
		var m: StandardMaterial3D = entry.get("mat") as StandardMaterial3D
		if m == null:
			continue
		m.albedo_color.a = float(entry["base_alpha"]) * dim_mul
		if m.emission_enabled:
			m.emission_energy_multiplier = float(entry["base_emit"]) * dim_mul
	for pad in jump_pads:
		if is_instance_valid(pad) and not pad.is_queued_for_deletion() and pad.has_method("set_domain_dim"):
			pad.set_domain_dim(b)
	for prop in destructibles:
		if is_instance_valid(prop) and not prop.is_queued_for_deletion() and prop.has_method("set_domain_dim"):
			prop.set_domain_dim(b)


func _process(delta: float) -> void:
	time_acc += delta
	if _wind_mat:
		_wind_mat.set_shader_parameter("u_time", time_acc)
		# ArenaMain 在建场后才加载画质设置，对战中也可切换。
		var arena := get_parent()
		var low_perf := OS.has_feature("mobile") or (arena != null and arena.has_method("_is_low_perf") and bool(arena.call("_is_low_perf")))
		if low_perf != _low_perf:
			_low_perf = low_perf
			_wind_mat.set_shader_parameter("low_perf", low_perf)
			if _bamboo_decor != null:
				_bamboo_decor.set_low_perf(low_perf)
			_refresh_decor_shadow_policy()
	if floor_mat:
		floor_mat.set_shader_parameter("u_time", time_acc)
	if sky_mat:
		sky_mat.set_shader_parameter("u_time", time_acc)
	if barrier_mat:
		barrier_mat.set_shader_parameter("u_time", time_acc)

	# 星环反向缓旋
	for i in range(ring_ornaments.size()):
		ring_ornaments[i].rotation.y += delta * (0.08 if i % 2 == 0 else -0.06)

	# 火焰呼吸跳动
	for i in range(flames.size()):
		var s: float = 1.0 + 0.14 * sin(time_acc * 6.0 + flame_phase[i]) + 0.05 * sin(time_acc * 11.0 + flame_phase[i] * 2.0)
		flames[i].scale = Vector3(s, 1.0 + (s - 1.0) * 1.6, s)

	# 浮空碎石缓慢升降 + 自旋
	for i in range(rocks.size()):
		rocks[i].rotation.y += delta * rock_speed[i]
		var ny: float = rock_base_y[i] + sin(time_acc * 0.35 + rock_phase[i]) * 0.8
		rocks[i].position.y = ny


# ============================================================
# 远景装饰阴影策略（移动端 / 低配 GPU 减负）
# ============================================================
func _decor_lightweight() -> bool:
	return OS.has_feature("mobile") or _low_perf


## 注册纯远景装饰根节点，并按当前画质立即应用阴影策略。
func _register_far_decor(root: Node) -> void:
	if root == null:
		return
	_far_decor_roots.append(root)
	if _decor_lightweight():
		_set_decor_shadows_off(root)


## 递归关闭装饰网面阴影（含根节点自身）；原本已 OFF 的（粒子/灯条/导引）不记录备份，避免恢复时误开。
func _set_decor_shadows_off(root: Node) -> void:
	if not is_instance_valid(root):
		return
	if root is GeometryInstance3D:
		var self_gi := root as GeometryInstance3D
		if self_gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			_decor_shadow_backup.append({"node": self_gi, "mode": self_gi.cast_shadow})
			self_gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in root.get_children():
		_set_decor_shadows_off(child)


## 画质切换时刷新：低配关闭全部注册装饰阴影；桌面按备份逐网面恢复原始模式。
func _refresh_decor_shadow_policy() -> void:
	if _decor_lightweight():
		for root in _far_decor_roots:
			_set_decor_shadows_off(root)
	else:
		for entry in _decor_shadow_backup:
			var gi: GeometryInstance3D = entry["node"]
			if is_instance_valid(gi):
				gi.cast_shadow = int(entry["mode"])
		_decor_shadow_backup.clear()
