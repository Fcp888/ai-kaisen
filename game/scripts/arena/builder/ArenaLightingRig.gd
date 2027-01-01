extends RefCounted
## 五座舞台共享材质、环境光与天空着色器、舞台调色板及无量空处领域光照过渡。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const ArenaShaders = preload("res://scripts/arena/builder/ArenaShaders.gd")
const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")
const SkyCloudsFx = preload("res://scripts/arena/builder/SkyCloudsFx.gd")

const STAR_SHADER: String = "res://assets/vfx_shaders/star_shader.gdshader"
const STAR_NOISE: String = "res://assets/vfx_shaders/face_noise_direction.png"


static func init_shared_assets(arena: ArenaBuilder) -> void:
	arena._stone_mat = StandardMaterial3D.new()
	arena._stone_mat.albedo_color = Color(0.13, 0.15, 0.23)
	arena._stone_mat.roughness = 0.58
	arena._stone_mat.metallic = 0.28

	arena._stone_dark_mat = StandardMaterial3D.new()
	arena._stone_dark_mat.albedo_color = Color(0.085, 0.095, 0.155)
	arena._stone_dark_mat.roughness = 0.66
	arena._stone_dark_mat.metallic = 0.18

	arena._gold_mat = StandardMaterial3D.new()
	arena._gold_mat.albedo_color = Color(0.72, 0.55, 0.26)
	arena._gold_mat.roughness = 0.32
	arena._gold_mat.metallic = 0.9

	arena._gem_cyan_mat = StandardMaterial3D.new()
	arena._gem_cyan_mat.albedo_color = Color(0.35, 0.80, 1.0)
	arena._gem_cyan_mat.emission_enabled = true
	arena._gem_cyan_mat.emission = Color(0.30, 0.72, 1.0)
	arena._gem_cyan_mat.emission_energy_multiplier = 2.8

	arena._gem_purple_mat = StandardMaterial3D.new()
	arena._gem_purple_mat.albedo_color = Color(0.75, 0.42, 1.0)
	arena._gem_purple_mat.emission_enabled = true
	arena._gem_purple_mat.emission = Color(0.70, 0.38, 1.0)
	arena._gem_purple_mat.emission_energy_multiplier = 2.6

	arena._flame_mat = StandardMaterial3D.new()
	arena._flame_mat.albedo_color = Color(1.0, 0.62, 0.22)
	arena._flame_mat.emission_enabled = true
	arena._flame_mat.emission = Color(1.0, 0.58, 0.18)
	arena._flame_mat.emission_energy_multiplier = 3.4

	arena._spark_mesh = SphereMesh.new()
	arena._spark_mesh.radius = 0.05
	arena._spark_mesh.height = 0.1
	arena._spark_mesh.radial_segments = 6
	arena._spark_mesh.rings = 3

	arena._spark_draw_mat = StandardMaterial3D.new()
	arena._spark_draw_mat.albedo_color = Color(1.0, 0.72, 0.32)
	arena._spark_draw_mat.emission_enabled = true
	arena._spark_draw_mat.emission = Color(1.0, 0.62, 0.22)
	arena._spark_draw_mat.emission_energy_multiplier = 2.6
	arena._spark_mesh.material = arena._spark_draw_mat


# 环境：动态星云极光黄昏天空 + 电影级三点光 + 克制后处理
static func build_environment(arena: ArenaBuilder) -> void:
	arena.world_env = WorldEnvironment.new()
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_SKY

	var sky: Sky = Sky.new()
	arena.sky_mat = ShaderMaterial.new()
	var sky_shader: Shader = Shader.new()
	sky_shader.code = ArenaShaders.SKY
	arena.sky_mat.shader = sky_shader
	sky.sky_material = arena.sky_mat
	env.sky = sky

	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.48

	# ACES + 克制的 bloom + SSAO 接地感 + 柔和远景雾
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.0
	env.glow_enabled = true
	env.glow_intensity = 0.44
	env.glow_strength = 0.78
	env.glow_bloom = 0.04
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.ssao_enabled = true
	env.ssao_radius = 2.2
	env.ssao_intensity = 2.6
	env.fog_enabled = true
	env.fog_light_color = ArenaBuilder.DAY_FOG
	env.fog_density = 0.0036
	env.fog_sky_affect = 0.35

	arena.world_env.environment = env
	arena.add_child(arena.world_env)

	# ---- 主光：暖金夕照（清晰长斜影，绝不过曝）----
	arena.sun_light = DirectionalLight3D.new()
	arena.sun_light.rotation_degrees = Vector3(-38.0, 28.0, 0.0)
	arena.sun_light.light_color = ArenaBuilder.WARM_SUN
	arena.sun_light.light_energy = 1.45
	arena.sun_light.shadow_enabled = true
	arena.sun_light.shadow_blur = 1.2
	arena.sun_light.directional_shadow_max_distance = 130.0
	arena.add_child(arena.sun_light)

	# ---- 冷青轮廓背光（凸显发丝与服饰边缘）----
	arena.rim_light = DirectionalLight3D.new()
	arena.rim_light.rotation_degrees = Vector3(-22.0, -152.0, 0.0)
	arena.rim_light.light_color = Color(0.46, 0.74, 1.0)
	arena.rim_light.light_energy = 0.92
	arena.add_child(arena.rim_light)

	# ---- 地面中央低饱和暖微补光 ----
	arena.fill_light = OmniLight3D.new()
	arena.fill_light.position = Vector3(0.0, 4.5, 0.0)
	arena.fill_light.light_color = Color(1.0, 0.78, 0.52)
	arena.fill_light.light_energy = 0.42
	arena.fill_light.omni_range = 36.0
	arena.fill_light.omni_attenuation = 1.6
	arena.add_child(arena.fill_light)


static func get_star_orbit_material(arena: ArenaBuilder) -> ShaderMaterial:
	if arena.current_stage_id != CombatIds.STAGE_STAR_TEMPLE:
		return null
	if arena._star_orbit_mat != null:
		return arena._star_orbit_mat
	if not ResourceLoader.exists(STAR_SHADER) or not ResourceLoader.exists(STAR_NOISE):
		return null
	var shader: Shader = load(STAR_SHADER) as Shader
	var noise: Texture2D = load(STAR_NOISE) as Texture2D
	if shader == null or noise == null:
		return null
	arena._star_orbit_mat = ShaderMaterial.new()
	arena._star_orbit_mat.shader = shader
	arena._star_orbit_mat.set_shader_parameter("albedo", Color(0.07, 0.05, 0.14))
	arena._star_orbit_mat.set_shader_parameter("noise_direction_sampler", noise)
	arena._star_orbit_mat.set_shader_parameter("shimmer_glow_intensity", 1.25)
	return arena._star_orbit_mat


static func apply_stage_palette(arena: ArenaBuilder, stage_mode: int, accent: Color) -> void:
	match stage_mode:
		StageThemes.SKY_ISLANDS:
			arena._stone_mat.albedo_color = Color(0.20, 0.30, 0.29)
			arena._stone_mat.roughness = 0.50
			arena._stone_mat.metallic = 0.14
			arena._stone_dark_mat.albedo_color = Color(0.09, 0.16, 0.17)
			arena._gold_mat.albedo_color = Color(0.88, 0.78, 0.50)
			arena._stage_fog_color = Color(0.20, 0.40, 0.44)
			arena._sun_base_color = Color(1.0, 0.95, 0.82)
			arena._rim_base_color = Color(0.36, 0.94, 0.80)
		StageThemes.CYBER_TOWER:
			arena._stone_mat.albedo_color = Color(0.075, 0.085, 0.14)
			arena._stone_mat.roughness = 0.34
			arena._stone_mat.metallic = 0.74
			arena._stone_dark_mat.albedo_color = Color(0.036, 0.042, 0.078)
			arena._gold_mat.albedo_color = Color(0.42, 0.52, 0.68)
			arena._stage_fog_color = Color(0.055, 0.045, 0.135)
			arena._sun_base_color = Color(0.74, 0.86, 1.0)
			arena._rim_base_color = Color(0.82, 0.36, 1.0)
		StageThemes.BAMBOO_VALLEY:
			arena._stone_mat.albedo_color = Color(0.115, 0.185, 0.14)
			arena._stone_mat.roughness = 0.80
			arena._stone_mat.metallic = 0.08
			arena._stone_dark_mat.albedo_color = Color(0.055, 0.095, 0.078)
			arena._gold_mat.albedo_color = Color(0.78, 0.58, 0.24)
			arena._stage_fog_color = Color(0.18, 0.30, 0.24)
			arena._sun_base_color = Color(1.0, 0.84, 0.52)
			arena._rim_base_color = Color(0.42, 0.86, 0.74)
		StageThemes.FROST_CITADEL:
			arena._stone_mat.albedo_color = Color(0.065, 0.135, 0.235)
			arena._stone_mat.roughness = 0.56
			arena._stone_mat.metallic = 0.30
			arena._stone_dark_mat.albedo_color = Color(0.032, 0.068, 0.13)
			arena._gold_mat.albedo_color = Color(0.54, 0.76, 0.90)
			arena._stage_fog_color = Color(0.08, 0.15, 0.25)
			arena._sun_base_color = Color(0.84, 0.92, 1.0)
			arena._rim_base_color = Color(0.38, 0.86, 1.0)
		_:
			arena._stone_mat.albedo_color = Color(0.11, 0.13, 0.21)
			arena._stone_mat.roughness = 0.58
			arena._stone_mat.metallic = 0.26
			arena._stone_dark_mat.albedo_color = Color(0.065, 0.075, 0.135)
			arena._gold_mat.albedo_color = Color(0.76, 0.58, 0.26)
			arena._stage_fog_color = ArenaBuilder.DAY_FOG
			arena._sun_base_color = ArenaBuilder.WARM_SUN
			arena._rim_base_color = Color(0.44, 0.78, 1.0)

	if arena.sky_mat != null:
		arena.sky_mat.set_shader_parameter("u_stage_mode", stage_mode)
	if arena.floor_mat != null:
		arena.floor_mat.set_shader_parameter("u_stage_mode", stage_mode)
	if arena.barrier_mat != null:
		arena.barrier_mat.set_shader_parameter("u_accent", Vector3(accent.r, accent.g, accent.b))
		arena.barrier_mat.set_shader_parameter("u_stage_mode", stage_mode)
	var orbit_mat: Material = get_star_orbit_material(arena)
	for i in range(arena._ring_mats.size()):
		var rm: StandardMaterial3D = arena._ring_mats[i]
		# 切场时也还原首条灯带，只有双层星轨共用 GDQuest4 星光。
		arena.ring_ornaments[i].material_override = orbit_mat if i > 0 and orbit_mat != null else rm
		var rc: Color = StageThemes.ring_color(stage_mode, accent, i)
		rm.albedo_color = rc
		rm.emission = rc
	if arena.sun_light != null:
		arena.sun_light.light_color = arena._sun_base_color
		arena.sun_light.light_specular = StageThemes.sun_specular(stage_mode)
		arena.sun_light.light_energy = StageThemes.sun_energy(stage_mode)
	if arena.rim_light != null:
		arena.rim_light.light_color = arena._rim_base_color
		arena.rim_light.light_energy = StageThemes.rim_energy(stage_mode)
		arena.rim_light.light_specular = StageThemes.rim_specular(stage_mode)
	if arena.fill_light != null:
		arena.fill_light.light_color = StageThemes.fill_color(stage_mode)
		arena.fill_light.light_specular = 0.0 if stage_mode == StageThemes.FROST_CITADEL else 0.65
		arena.fill_light.light_energy = StageThemes.fill_energy(stage_mode)
	if arena.world_env != null and arena.world_env.environment != null:
		arena.world_env.environment.ambient_light_energy = StageThemes.ambient_energy(stage_mode)
		arena.world_env.environment.fog_light_color = arena._stage_fog_color
		arena.world_env.environment.fog_density = StageThemes.fog_density(stage_mode)
	arena._ensure_cyber_skyline()
	var show_skyline: bool = (stage_mode == StageThemes.CYBER_TOWER)
	arena._cyber_skyline.visible = show_skyline
	if show_skyline:
		for sm: StandardMaterial3D in arena._skyline_dim_mats:
			arena._register_dim_mat(sm)
	SkyCloudsFx.sync_stage(arena, stage_mode)


# 对外契约：无量空处领域过渡（日光/雾气/地板/天空 → 黑洞星空）
static func set_domain_blend(arena: ArenaBuilder, blend: float, accent_color: Color, ink_color: Color) -> void:
	var b: float = clampf(blend, 0.0, 1.0)
	arena._domain_blend = b
	if arena._atmosphere != null:
		arena._atmosphere.set_domain_dim(b)
	if arena._frost_decor != null:
		arena._frost_decor.set_domain_dim(b)
	if arena._bamboo_decor != null:
		arena._bamboo_decor.set_domain_dim(b)
	SkyCloudsFx.set_domain_dim(arena, b)
	var dim_mul: float = lerpf(1.0, 0.10, b)
	if arena.floor_mat != null:
		arena.floor_mat.set_shader_parameter("u_domain", b)
	if arena.sky_mat != null:
		arena.sky_mat.set_shader_parameter("u_domain", b)
	if arena.sun_light != null:
		var base_e: float = StageThemes.sun_energy(arena._stage_mode)
		var base_spec: float = StageThemes.sun_specular(arena._stage_mode)
		arena.sun_light.light_energy = lerpf(base_e, 0.42, b)
		arena.sun_light.light_specular = lerpf(base_spec, 0.06, b)
		arena.sun_light.light_color = arena._sun_base_color.lerp(ArenaBuilder.VOID_SUN.lerp(Color.WHITE, 0.65), b)
	if arena.rim_light != null:
		var base_rim_e: float = StageThemes.rim_energy(arena._stage_mode)
		var base_rim_spec: float = StageThemes.rim_specular(arena._stage_mode)
		arena.rim_light.light_energy = lerpf(base_rim_e, 0.85, b)
		arena.rim_light.light_specular = lerpf(base_rim_spec, 0.045, b)
		var rim_tint: Color = Color(0.80, 0.90, 1.0).lerp(accent_color, 0.30)
		arena.rim_light.light_color = arena._rim_base_color.lerp(rim_tint, b)
	if arena.fill_light != null:
		var base_fill_e: float = StageThemes.fill_energy(arena._stage_mode)
		var void_fill_e: float = 0.10 if arena._stage_mode == StageThemes.FROST_CITADEL else 0.20
		arena.fill_light.light_energy = lerpf(base_fill_e, void_fill_e, b)
	if arena.world_env != null and arena.world_env.environment != null:
		var env: Environment = arena.world_env.environment
		env.ambient_light_sky_contribution = lerpf(1.0, 0.12, b)
		env.ambient_light_color = Color.BLACK.lerp(Color(0.84, 0.88, 1.0), b)
		env.ambient_light_energy = lerpf(StageThemes.ambient_energy(arena._stage_mode), 0.26, b)
		env.fog_light_color = arena._stage_fog_color.lerp(ArenaBuilder.VOID_FOG.lerp(ink_color, 0.80), b)
		var base_fog: float = StageThemes.fog_density(arena._stage_mode)
		env.fog_density = lerpf(base_fog, 0.0048, b)
		env.glow_intensity = lerpf(0.44, 0.16, b)
		env.glow_strength = lerpf(0.78, 0.32, b)
		env.glow_bloom = lerpf(0.04, 0.0, b)
	for entry: Dictionary in arena._stage_dim_mats:
		var m: StandardMaterial3D = entry.get("mat") as StandardMaterial3D
		if m == null:
			continue
		m.albedo_color.a = float(entry["base_alpha"]) * dim_mul
		if m.emission_enabled:
			m.emission_energy_multiplier = float(entry["base_emit"]) * dim_mul
	for pad: StageProps.UpdraftPad in arena.jump_pads:
		if is_instance_valid(pad) and not pad.is_queued_for_deletion() and pad.has_method("set_domain_dim"):
			pad.set_domain_dim(b)
	for prop: StageProps.DestructibleProp in arena.destructibles:
		if is_instance_valid(prop) and not prop.is_queued_for_deletion() and prop.has_method("set_domain_dim"):
			prop.set_domain_dim(b)
