extends Node3D
class_name ArenaBuilder
## 五座舞台共用场地、灯光和碰撞。换场只重建 stage_root 下的道具与装饰。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const AtmosphereDecor = preload("res://scripts/arena/builder/AtmosphereDecor.gd")
const DistantRidges = preload("res://scripts/arena/builder/DistantRidges.gd")
const BambooDecor = preload("res://scripts/arena/builder/BambooDecor.gd")
const FrostDecor = preload("res://scripts/arena/builder/FrostDecor.gd")
const ArenaShaders = preload("res://scripts/arena/builder/ArenaShaders.gd")
const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")
const StadiumDecor = preload("res://scripts/arena/builder/StadiumDecor.gd")
const RimDecor = preload("res://scripts/arena/builder/RimDecor.gd")
const StagePlatforms = preload("res://scripts/arena/builder/StagePlatforms.gd")
const StageGuides = preload("res://scripts/arena/builder/StageGuides.gd")

var arena_radius: float = GameState.ARENA_RADIUS
var current_stage_id: String = CombatIds.STAGE_STAR_TEMPLE
var stage_info: Dictionary = {}
var stage_root: Node3D = null
var jump_pads: Array[StageProps.UpdraftPad] = []
var destructibles: Array[StageProps.DestructibleProp] = []
var platform_bodies: Array[StaticBody3D] = []
var _floor_col_shape: CylinderShape3D = null
var _boundary_col_shapes: Array[CollisionShape3D] = []
var _boundary_box_shape: BoxShape3D = null
var _last_boundary_radius: float = -1.0
var _last_stadium_scale: float = -1.0
var _giant_halo_mat: StandardMaterial3D = null
var _updraft_base_mesh: Mesh = null
var _is_mobile: bool = false
var _arena_parent: Node = null
var _arena_has_low_perf: bool = false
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
var _stage_mode: int = StageThemes.STAR_TEMPLE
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
	_is_mobile = OS.has_feature("mobile")
	_arena_parent = get_parent()
	_arena_has_low_perf = _arena_parent != null and _arena_parent.has_method("_is_low_perf")
	_init_shared_assets()
	_build_environment()
	_build_floor()
	_build_boundary_wall()
	add_child(_stadium)
	StadiumDecor.build(self)
	_register_far_decor(_stadium)
	stage_root = Node3D.new()
	stage_root.name = "StagePropsRoot"
	add_child(stage_root)
	var init_stage: String = str(GameState.selected_stage_id) if GameState.get("selected_stage_id") != null else CombatIds.STAGE_STAR_TEMPLE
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

func _register_dim_mat(mat: StandardMaterial3D) -> void:
	if mat == null:
		return
	_stage_dim_mats.append({
		"mat": mat,
		"base_alpha": mat.albedo_color.a,
		"base_emit": mat.emission_energy_multiplier,
	})

# 冰城和竹谷的映射由项目体检直接核对，需与 StageThemes 和地板着色器同步。
func _stage_mode_for(stage_id: String) -> int:
	match stage_id:
		CombatIds.STAGE_SKY_ISLANDS:
			return StageThemes.SKY_ISLANDS
		CombatIds.STAGE_CYBER_TOWER:
			return StageThemes.CYBER_TOWER
		"frost_citadel":
			return 3
		"bamboo_valley":
			return 4
		_:
			return StageThemes.STAR_TEMPLE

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
	var core_kind := "cooling_core" if current_stage_id == CombatIds.STAGE_CYBER_TOWER else "crystal_pillar"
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

# 外墙碰撞环：48 段切向盒体碰撞，共享同一 BoxShape3D 随 arena_radius 同步外扩（位于限位半径之外，不影响角色原有限位手感）。
func _update_boundary_collision(radius: float) -> void:
	if _boundary_col_shapes.is_empty():
		var body := StaticBody3D.new()
		body.name = "BoundaryWallRing"
		body.collision_layer = CombatIds.LAYER_WORLD
		body.collision_mask = 0
		add_child(body)
		_boundary_box_shape = BoxShape3D.new()
		for i in range(48):
			var cs := CollisionShape3D.new()
			cs.shape = _boundary_box_shape
			body.add_child(cs)
			_boundary_col_shapes.append(cs)
	elif is_equal_approx(radius, _last_boundary_radius):
		return
	_last_boundary_radius = radius
	var ring_r: float = radius + 0.6
	var segs := float(_boundary_col_shapes.size())
	var seg_len: float = 2.0 * ring_r * tan(PI / segs) + 0.35
	if _boundary_box_shape != null:
		_boundary_box_shape.size = Vector3(seg_len, 6.0, 0.8)
	for i in range(_boundary_col_shapes.size()):
		var cs := _boundary_col_shapes[i]
		var ang: float = TAU * float(i) / segs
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
	var scale_unchanged := _last_stadium_scale >= 0.0 and is_equal_approx(s, _last_stadium_scale)
	var giant_star_ring := current_stage_id == CombatIds.STAGE_STAR_TEMPLE and s > 1.001
	if not scale_unchanged and _audience_mm != null:
		var count := mini(_audience_mm.instance_count, _audience_base_pos.size())
		for i in range(count):
			var bp: Vector3 = _audience_base_pos[i]
			_audience_mm.set_instance_transform(i, Transform3D(Basis(), Vector3(bp.x * s, bp.y, bp.z * s)))
	for c in _stadium.get_children():
		if c is MeshInstance3D and c.has_meta("base_pos"):
			var mi := c as MeshInstance3D
			var is_first_ring := not ring_ornaments.is_empty() and mi == ring_ornaments[0]
			if scale_unchanged and not is_first_ring:
				continue
			var bp: Vector3 = c.get_meta("base_pos")
			var bs: Vector3 = c.get_meta("base_scale")
			if mi.mesh is TorusMesh:
				var tm := mi.mesh as TorusMesh
				if is_first_ring and giant_star_ring:
					# 超大场灯带对齐场界，管径固定，避免俯视时把管径也放大 2.12 倍。
					tm.inner_radius = arena_radius - 0.13
					tm.outer_radius = arena_radius + 0.13
					var halo_col := Color(_ring_mats[0].albedo_color, 0.46)
					if _giant_halo_mat == null:
						_giant_halo_mat = StageProps._material(halo_col, 0.0, 0.82, 0.38)
						_giant_halo_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					else:
						_giant_halo_mat.albedo_color = halo_col
						_giant_halo_mat.emission = halo_col
						_giant_halo_mat.emission_energy_multiplier = 0.38
					mi.material_override = _giant_halo_mat
					_register_dim_mat(_giant_halo_mat)
				else:
					tm.inner_radius = float(c.get_meta("base_inner")) * s
					tm.outer_radius = float(c.get_meta("base_outer")) * s
				mi.position = bp
				mi.scale = bs
			else:
				mi.position = Vector3(bp.x * s, bp.y, bp.z * s)
				mi.scale = Vector3(bs.x * s, bs.y, bs.z) if mi.mesh is BoxMesh else bs
	if not scale_unchanged:
		_last_stadium_scale = s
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

func _ensure_cyber_skyline() -> void:
	if _cyber_skyline != null:
		return
	_cyber_skyline = StadiumDecor.make_cyber_skyline(_skyline_dim_mats)
	add_child(_cyber_skyline)
	_register_far_decor(_cyber_skyline)

func _get_star_orbit_material() -> ShaderMaterial:
	if current_stage_id != CombatIds.STAGE_STAR_TEMPLE:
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
		StageThemes.SKY_ISLANDS:
			_stone_mat.albedo_color = Color(0.24, 0.34, 0.33)
			_stone_mat.roughness = 0.46; _stone_mat.metallic = 0.16
			_stone_dark_mat.albedo_color = Color(0.11, 0.19, 0.20)
			_gold_mat.albedo_color = Color(0.84, 0.76, 0.52)
			_stage_fog_color = Color(0.24, 0.44, 0.46)
			_sun_base_color = Color(1.0, 0.96, 0.84)
			_rim_base_color = Color(0.38, 0.95, 0.78)
		StageThemes.CYBER_TOWER:
			_stone_mat.albedo_color = Color(0.09, 0.10, 0.16)
			_stone_mat.roughness = 0.30; _stone_mat.metallic = 0.78
			_stone_dark_mat.albedo_color = Color(0.045, 0.052, 0.092)
			_gold_mat.albedo_color = Color(0.46, 0.48, 0.62)
			_stage_fog_color = Color(0.065, 0.052, 0.14)
			_sun_base_color = Color(0.76, 0.86, 1.0)
			_rim_base_color = Color(0.76, 0.38, 1.0)
		StageThemes.BAMBOO_VALLEY:
			_stone_mat.albedo_color = Color(0.14, 0.21, 0.16)
			_stone_mat.roughness = 0.82
			_stone_mat.metallic = 0.08
			_stone_dark_mat.albedo_color = Color(0.08, 0.12, 0.09)
			_gold_mat.albedo_color = Color(0.72, 0.53, 0.22)
			_stage_fog_color = Color(0.24, 0.34, 0.25)
			_sun_base_color = Color(0.96, 0.82, 0.56)
			_rim_base_color = Color(0.48, 0.89, 0.68)
		StageThemes.FROST_CITADEL:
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
		var rc: Color = StageThemes.ring_color(stage_mode, accent, i)
		rm.albedo_color = rc
		rm.emission = rc
	if sun_light != null:
		sun_light.light_color = _sun_base_color
		sun_light.light_specular = 0.35 if stage_mode == StageThemes.FROST_CITADEL else 1.0
		sun_light.light_energy = StageThemes.sun_energy(stage_mode)
	if rim_light != null:
		rim_light.light_color = _rim_base_color
	if fill_light != null:
		fill_light.light_color = Color(0.60, 0.80, 1.0) if stage_mode == StageThemes.FROST_CITADEL else Color(1.0, 0.78, 0.52)
		fill_light.light_specular = 0.0 if stage_mode == StageThemes.FROST_CITADEL else 1.0
		fill_light.light_energy = 0.20 if stage_mode == StageThemes.FROST_CITADEL else 0.42
	if world_env != null and world_env.environment != null:
		world_env.environment.fog_light_color = _stage_fog_color
		world_env.environment.fog_density = StageThemes.fog_density(stage_mode)
	_ensure_cyber_skyline()
	var show_skyline := (stage_mode == StageThemes.CYBER_TOWER)
	_cyber_skyline.visible = show_skyline
	if show_skyline:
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
	_resize_arena(xy_scale)

	var accent: Color = stage_info.get("accent", Color(0.42, 0.78, 1.0))
	_stage_dim_mats.clear()
	_apply_stage_palette(_stage_mode, accent)
	_adapt_stadium_layout(xy_scale if GameState.is_giant_radius(arena_radius) else 1.0)

	_clear_stage_props()
	_build_stage_decor()
	StagePlatforms.build(self, accent)
	_build_jump_pads(accent)
	_build_destructibles()
	if GameState.is_giant_radius(arena_radius):
		StageGuides.build_giant_boundary_steles(self, accent)
		StageGuides.build_giant_ground_guides(self)
	set_domain_blend(_domain_blend)
	if AudioManager != null and AudioManager.has_method("play_bgm") and is_inside_tree():
		AudioManager.play_bgm(stage_id, 0.6)


func _resize_arena(xy_scale: float) -> void:
	_stadium.visible = _stage_mode != StageThemes.BAMBOO_VALLEY
	# 旧场地沿用原始看台尺寸，竹谷的石环与结界贴合实际边界；超大场全部贴合新边界。
	var match_boundary: bool = _stage_mode == StageThemes.BAMBOO_VALLEY or GameState.is_giant_radius(arena_radius)
	var visual_radius: float = arena_radius if match_boundary else GameState.ARENA_RADIUS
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


func _clear_stage_props() -> void:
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


func _build_stage_decor() -> void:
	if _stage_mode == StageThemes.BAMBOO_VALLEY:
		_bamboo_decor = BambooDecor.new()
		_bamboo_decor.name = "BambooDecor"
		_bamboo_decor.setup(arena_radius)
		stage_root.add_child(_bamboo_decor)
		_register_far_decor(_bamboo_decor)
	else:
		RimDecor.build_arches_and_pillars(self)
	if _stage_mode in [StageThemes.STAR_TEMPLE, StageThemes.SKY_ISLANDS, StageThemes.CYBER_TOWER]:
		_atmosphere = AtmosphereDecor.new()
		_atmosphere.setup(_stage_mode, arena_radius)
		stage_root.add_child(_atmosphere)
		_register_far_decor(_atmosphere)
	if _stage_mode == StageThemes.STAR_TEMPLE:
		RimDecor.build_banners(self)
	if _stage_mode == StageThemes.FROST_CITADEL:
		_frost_decor = FrostDecor.new()
		_frost_decor.name = "FrostDecor"
		_frost_decor.setup(arena_radius)
		_register_dim_mat(_frost_decor.rune_mat)
		stage_root.add_child(_frost_decor)
		_register_far_decor(_frost_decor)


func _build_jump_pads(accent: Color) -> void:
	var pads: Array = stage_info.get("jump_pads", [])
	if _updraft_base_mesh == null:
		_updraft_base_mesh = StageProps.UpdraftPad.make_base_mesh()
	for jp in pads:
		var pad := StageProps.UpdraftPad.new()
		stage_root.add_child(pad)
		pad.setup(jp["pos"], float(jp.get("radius", 1.65)), float(jp.get("launch_velocity", 16.5)), jp.get("color", accent), _updraft_base_mesh)
		jump_pads.append(pad)
	StageGuides.build_updraft_guides(self)


func _build_destructibles() -> void:
	var ds: Array = stage_info.get("destructibles", [])
	for d in ds:
		var prop := StageProps.DestructibleProp.new()
		stage_root.add_child(prop)
		prop.setup(d["pos"], float(d.get("radius", 1.0)), float(d.get("height", 3.4)), float(d.get("hp", 110.0)), str(d.get("kind", "crystal_pillar")), str(d.get("drop_kind", "mp")))
		destructibles.append(prop)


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
	sky_shader.code = ArenaShaders.SKY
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
uniform bool u_low_perf = false;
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
	int octaves = u_low_perf ? 2 : 4;
	for (int i = 0; i < octaves; i++) { v += a * noise(p); p = p * 2.03 + 13.1; a *= 0.5; }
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

	if (!u_low_perf) {
		float e = 0.06;
		float nx = noise(p * 2.6 + vec2(e, 0.0)) - noise(p * 2.6 - vec2(e, 0.0));
		float nz = noise(p * 2.6 + vec2(0.0, e)) - noise(p * 2.6 - vec2(0.0, e));
		vec3 wn = normalize(vec3(nx * 1.6, 1.0, nz * 1.6));
		NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	}

	ALBEDO = min(albedo, vec3(0.90));
	METALLIC = metal;
	ROUGHNESS = rough;
	EMISSION = emission;
}
"""
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = shader
	floor_mat.set_shader_parameter("arena_radius", arena_radius)
	floor_mat.set_shader_parameter("u_low_perf", _decor_lightweight())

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
	sh.code = ArenaShaders.BARRIER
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
		var base_e := StageThemes.sun_energy(_stage_mode)
		sun_light.light_energy = lerpf(base_e, 0.42, b)
		sun_light.light_specular = lerpf(0.35 if _stage_mode == StageThemes.FROST_CITADEL else 1.0, 0.06, b)
		sun_light.light_color = _sun_base_color.lerp(VOID_SUN.lerp(Color.WHITE, 0.65), b)
	if rim_light:
		rim_light.light_energy = lerpf(0.92, 0.85, b)
		rim_light.light_specular = lerpf(1.0, 0.045, b)
		var rim_tint := Color(0.80, 0.90, 1.0).lerp(accent_color, 0.30)
		rim_light.light_color = _rim_base_color.lerp(rim_tint, b)
	if fill_light:
		fill_light.light_energy = lerpf(0.20, 0.10, b) if _stage_mode == StageThemes.FROST_CITADEL else lerpf(0.42, 0.22, b)
	if world_env and world_env.environment:
		var env: Environment = world_env.environment
		env.ambient_light_sky_contribution = lerpf(1.0, 0.12, b)
		env.ambient_light_color = Color.BLACK.lerp(Color(0.84, 0.88, 1.0), b)
		env.ambient_light_energy = lerpf(0.50, 0.26, b)
		env.fog_light_color = _stage_fog_color.lerp(VOID_FOG.lerp(ink_color, 0.80), b)
		var base_fog := StageThemes.fog_density(_stage_mode)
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
		if _is_mobile:
			set_low_perf(true)
		else:
			if _arena_parent == null:
				_arena_parent = get_parent()
				_arena_has_low_perf = _arena_parent != null and _arena_parent.has_method("_is_low_perf")
			if _arena_has_low_perf:
				set_low_perf(bool(_arena_parent.call("_is_low_perf")))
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
func set_low_perf(enabled: bool) -> void:
	if enabled == _low_perf:
		return
	_low_perf = enabled
	var lw := _decor_lightweight()
	if _wind_mat != null:
		_wind_mat.set_shader_parameter("low_perf", enabled)
	if floor_mat != null:
		floor_mat.set_shader_parameter("u_low_perf", lw)
	if _bamboo_decor != null:
		_bamboo_decor.set_low_perf(enabled)
	_refresh_decor_shadow_policy()


func _decor_lightweight() -> bool:
	return _is_mobile or _low_perf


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
