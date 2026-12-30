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
const ArenaLayoutBuilder = preload("res://scripts/arena/builder/ArenaLayoutBuilder.gd")
const ArenaLightingRig = preload("res://scripts/arena/builder/ArenaLightingRig.gd")
const STAGE_FLOOR_SHADER: Shader = preload("res://shaders/stage_floor.gdshader")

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
var _stadium: Node3D = Node3D.new()
var _disc_mesh: CylinderMesh
var _wall_mesh: CylinderMesh
var _rim_mesh: TorusMesh
var _cyber_skyline: Node3D = null
var _skyline_dim_mats: Array[StandardMaterial3D] = []
var _ring_mats: Array[StandardMaterial3D] = []
var _star_orbit_mat: ShaderMaterial
var _wind_mat: ShaderMaterial
var _low_perf: bool = false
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

const WARM_SUN: Color = Color(1.0, 0.82, 0.60)
const VOID_SUN: Color = Color(0.52, 0.48, 0.92)
const DAY_FOG: Color = Color(0.11, 0.10, 0.22)
const VOID_FOG: Color = Color(0.015, 0.012, 0.05)


func _ready() -> void:
	_is_mobile = OS.has_feature("mobile")
	_arena_parent = get_parent()
	_arena_has_low_perf = _arena_parent != null and _arena_parent.has_method("_is_low_perf")
	ArenaLightingRig.init_shared_assets(self)
	ArenaLightingRig.build_environment(self)
	ArenaLayoutBuilder.build_floor(self, STAGE_FLOOR_SHADER)
	ArenaLayoutBuilder.build_boundary_wall(self)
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
	for p: StageProps.UpdraftPad in jump_pads:
		if is_instance_valid(p) and not p.is_queued_for_deletion():
			alive.append(p)
	return alive


func get_destructibles() -> Array[StageProps.DestructibleProp]:
	var alive: Array[StageProps.DestructibleProp] = []
	for d: StageProps.DestructibleProp in destructibles:
		if is_instance_valid(d) and not d.is_queued_for_deletion() and not d.is_broken:
			alive.append(d)
	return alive


func query_hit_destructibles(pos: Vector3, radius: float, dmg: float) -> int:
	var hits: int = 0
	for d: StageProps.DestructibleProp in get_destructibles():
		var center: Vector3 = d.global_position + Vector3(0, d.prop_height * 0.5, 0)
		var flat_d: float = Vector2(pos.x - center.x, pos.z - center.z).length()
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
	var big: bool = false
	var mode_val: Variant = GameState.get("arena_scale_mode")
	if mode_val != null and int(mode_val) == 1:
		big = true
	elif GameState.has_method("get_active_arena_radius"):
		var active_r: Variant = GameState.call("get_active_arena_radius")
		if active_r != null and GameState.is_giant_radius(float(active_r)):
			big = true
	return base_r * GameState.get_giant_scale_ratio() if big else base_r


func _ensure_cyber_skyline() -> void:
	if _cyber_skyline != null:
		return
	_cyber_skyline = StadiumDecor.make_cyber_skyline(_skyline_dim_mats)
	add_child(_cyber_skyline)
	_register_far_decor(_cyber_skyline)


func build_stage(stage_id: String) -> void:
	current_stage_id = stage_id
	_stage_mode = _stage_mode_for(stage_id)
	stage_info = StageCatalog.get_stage(stage_id)
	var stage_base_r: float = float(stage_info.get("arena_radius", GameState.ARENA_RADIUS))
	arena_radius = _effective_radius(stage_base_r)
	var xy_scale: float = arena_radius / maxf(0.01, stage_base_r)
	if xy_scale > 1.001:
		ArenaLayoutBuilder.expand_stage_layout(self, xy_scale)
	ArenaLayoutBuilder.resize_arena(self, xy_scale)

	var accent: Color = stage_info.get("accent", Color(0.42, 0.78, 1.0)) as Color
	_stage_dim_mats.clear()
	ArenaLightingRig.apply_stage_palette(self, _stage_mode, accent)
	ArenaLayoutBuilder.adapt_stadium_layout(self, xy_scale if GameState.is_giant_radius(arena_radius) else 1.0)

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


func _clear_stage_props() -> void:
	if stage_root == null:
		stage_root = Node3D.new()
		stage_root.name = "StagePropsRoot"
		add_child(stage_root)
	ArenaLayoutBuilder.prune_stage_decor_tracking(self)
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
	for c: Node in stage_root.get_children():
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
	for jp: Dictionary in pads:
		var pad: StageProps.UpdraftPad = StageProps.UpdraftPad.new()
		stage_root.add_child(pad)
		pad.setup(jp["pos"], float(jp.get("radius", 1.65)), float(jp.get("launch_velocity", 16.5)), jp.get("color", accent), _updraft_base_mesh)
		jump_pads.append(pad)
	StageGuides.build_updraft_guides(self)


func _build_destructibles() -> void:
	var ds: Array = stage_info.get("destructibles", [])
	for d: Dictionary in ds:
		var prop: StageProps.DestructibleProp = StageProps.DestructibleProp.new()
		stage_root.add_child(prop)
		prop.setup(d["pos"], float(d.get("radius", 1.0)), float(d.get("height", 3.4)), float(d.get("hp", 110.0)), str(d.get("kind", "crystal_pillar")), str(d.get("drop_kind", "mp")))
		destructibles.append(prop)


func set_domain_blend(blend: float, accent_color: Color = Color(0.32, 0.78, 1.0), ink_color: Color = Color(0.02, 0.03, 0.08)) -> void:
	ArenaLightingRig.set_domain_blend(self, blend, accent_color, ink_color)


func _process(delta: float) -> void:
	time_acc += delta
	if _wind_mat != null:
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
	if floor_mat != null:
		floor_mat.set_shader_parameter("u_time", time_acc)
	if sky_mat != null:
		sky_mat.set_shader_parameter("u_time", time_acc)
	if barrier_mat != null:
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


# 远景装饰阴影策略（移动端 / 低配 GPU 减负）
func set_low_perf(enabled: bool) -> void:
	if enabled == _low_perf:
		return
	_low_perf = enabled
	var lw: bool = _decor_lightweight()
	if _wind_mat != null:
		_wind_mat.set_shader_parameter("low_perf", enabled)
	if floor_mat != null:
		floor_mat.set_shader_parameter("u_low_perf", lw)
	if _bamboo_decor != null:
		_bamboo_decor.set_low_perf(enabled)
	ArenaLayoutBuilder.refresh_decor_shadow_policy(self)


func _decor_lightweight() -> bool:
	return _is_mobile or _low_perf


## 注册纯远景装饰根节点，并按当前画质立即应用阴影策略。
func _register_far_decor(root: Node) -> void:
	if root == null:
		return
	_far_decor_roots.append(root)
	if _decor_lightweight():
		ArenaLayoutBuilder.set_decor_shadows_off(self, root)
