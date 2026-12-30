extends RefCounted
## 展示台 3D 场景搭建、主题光效补间与底部铭牌 UI 管理。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")

const SKY_SHADER_CODE: String = """
shader_type sky;
uniform float u_time = 0.0;
float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void sky() {
	vec3 dir = EYEDIR;
	float th = clamp(dir.y, 0.0, 1.0);
	vec3 col = mix(vec3(0.28, 0.14, 0.34), vec3(0.032, 0.050, 0.155), smoothstep(0.0, 0.55, th));
	col = mix(vec3(0.022, 0.028, 0.078), col, smoothstep(-0.20, 0.03, dir.y));
	float wave1 = sin(dir.x * 2.8 + u_time * 0.18) * cos(dir.z * 2.4 - u_time * 0.12);
	float wave2 = sin(dir.x * 5.2 - dir.z * 3.6 + u_time * 0.25) * 0.5;
	float aur = smoothstep(-0.25, 0.85, wave1 + wave2);
	float curtain = aur * smoothstep(0.02, 0.26, th) * (1.0 - smoothstep(0.42, 0.92, th));
	vec3 ac = mix(vec3(0.14, 0.78, 0.74), vec3(0.54, 0.28, 0.96), 0.5 + 0.5 * sin(dir.x * 1.8 - u_time * 0.10));
	col += ac * curtain * 0.34;
	vec2 sp = dir.xz / (abs(dir.y) + 0.65) * 48.0;
	vec2 cell = floor(sp); vec2 fr = fract(sp) - 0.5;
	float sv = hash21(cell);
	float star = (1.0 - smoothstep(0.0, 0.11, length(fr))) * step(0.84, sv);
	col += vec3(0.92, 0.95, 1.0) * star * (0.55 + 0.45 * sin(u_time * 2.2 + sv * 30.0)) * smoothstep(0.05, 0.35, th);
	COLOR = col;
}
"""

var _stage_root: Node3D
var rim: DirectionalLight3D = null
var ring_mat: StandardMaterial3D = null
var _gold_ring_mesh: MeshInstance3D = null
var _rune_ring_mesh: MeshInstance3D = null
var accent_tween: Tween = null
var camera: Camera3D = null
var turntable: Node3D = null
var world_env: WorldEnvironment = null
var menu_sky_mat: ShaderMaterial = null
var ped_mat: StandardMaterial3D = null
var rune_mat: StandardMaterial3D = null
var dust_mat: StandardMaterial3D = null

# 舞台铭牌
var stage_plaque: PanelContainer = null
var stage_name_label: Label = null
var stage_tag_label: Label = null
var stage_anim_label: Label = null
var stage_pose_btn: Button = null
var stage_accent_bar: ColorRect = null

func _init(stage_root: Node3D) -> void:
	_stage_root = stage_root

func build_stage(cam_pos: Vector3, cam_look: Vector3) -> void:
	_build_environment()
	_build_lights_and_camera(cam_pos, cam_look)
	_build_turntable()
	_build_dust()

func _build_environment() -> void:
	var env: WorldEnvironment = WorldEnvironment.new()
	var e: Environment = Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky: Sky = Sky.new()
	menu_sky_mat = ShaderMaterial.new()
	var sh: Shader = Shader.new()
	sh.code = SKY_SHADER_CODE
	menu_sky_mat.shader = sh
	sky.sky_material = menu_sky_mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.74
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.glow_enabled = true
	e.glow_intensity = 0.42
	e.glow_strength = 0.70
	e.glow_bloom = 0.04
	env.environment = e
	world_env = env
	_stage_root.add_child(env)

func _build_lights_and_camera(cam_pos: Vector3, cam_look: Vector3) -> void:
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 34, 0)
	sun.light_color = Color(1.0, 0.91, 0.78)
	sun.light_energy = 1.68
	_stage_root.add_child(sun)

	rim = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, -148, 0)
	rim.light_color = Color(0.45, 0.78, 1.0)
	rim.light_energy = 0.78
	_stage_root.add_child(rim)

	camera = Camera3D.new()
	camera.fov = 52.0
	_stage_root.add_child(camera)
	camera.look_at_from_position(cam_pos, cam_look, Vector3.UP)

func _build_turntable() -> void:
	turntable = Node3D.new()
	turntable.position = Vector3(1.12, 0.0, 0.0)
	_stage_root.add_child(turntable)

	var base_ped: MeshInstance3D = MeshInstance3D.new()
	var base_cyl: CylinderMesh = CylinderMesh.new()
	base_cyl.top_radius = 1.26
	base_cyl.bottom_radius = 1.48
	base_cyl.height = 0.16
	base_cyl.radial_segments = 48
	var bmat: StandardMaterial3D = StandardMaterial3D.new()
	bmat.albedo_color = Color(0.05, 0.07, 0.13)
	bmat.roughness = 0.28
	bmat.metallic = 0.68
	base_ped.mesh = base_cyl
	base_ped.position.y = -0.14
	base_ped.material_override = bmat
	turntable.add_child(base_ped)

	var ped: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = 1.04
	cyl.bottom_radius = 1.14
	cyl.height = 0.10
	cyl.radial_segments = 48
	ped_mat = StandardMaterial3D.new()
	ped_mat.albedo_color = Color(0.08, 0.11, 0.20)
	ped_mat.roughness = 0.22
	ped_mat.metallic = 0.75
	ped_mat.emission_enabled = true
	ped_mat.emission = Color(0.18, 0.45, 0.92)
	ped_mat.emission_energy_multiplier = 0.35
	ped.mesh = cyl
	ped.position.y = -0.05
	ped.material_override = ped_mat
	turntable.add_child(ped)

	var gold_ring: MeshInstance3D = MeshInstance3D.new()
	var gtm: TorusMesh = TorusMesh.new()
	gtm.inner_radius = 1.03
	gtm.outer_radius = 1.09
	gtm.rings = 64
	gtm.ring_segments = 12
	ring_mat = StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.95, 0.78, 0.34)
	ring_mat.metallic = 0.92
	ring_mat.roughness = 0.25
	ring_mat.emission_enabled = true
	ring_mat.emission_energy_multiplier = 0.52
	gold_ring.mesh = gtm
	gold_ring.position.y = -0.01
	gold_ring.material_override = ring_mat
	_gold_ring_mesh = gold_ring
	turntable.add_child(gold_ring)

	var rune_ring: MeshInstance3D = MeshInstance3D.new()
	var rtm: TorusMesh = TorusMesh.new()
	rtm.inner_radius = 1.33
	rtm.outer_radius = 1.37
	rtm.rings = 64
	rtm.ring_segments = 8
	rune_mat = StandardMaterial3D.new()
	rune_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rune_mat.albedo_color = Color(0.42, 0.84, 1.0)
	rune_ring.mesh = rtm
	rune_ring.position.y = -0.06
	rune_ring.material_override = rune_mat
	_rune_ring_mesh = rune_ring
	turntable.add_child(rune_ring)

func _build_dust() -> void:
	var dust: GPUParticles3D = GPUParticles3D.new()
	dust.amount = 52
	dust.lifetime = 5.5
	dust.preprocess = 5.5
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_radius = 1.35
	pm.emission_ring_inner_radius = 0.88
	pm.emission_ring_height = 0.2
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 20.0
	pm.gravity = Vector3(0, 0.08, 0)
	pm.initial_velocity_min = 0.14
	pm.initial_velocity_max = 0.42
	pm.scale_min = 0.022
	pm.scale_max = 0.052
	pm.color = Color(0.75, 0.88, 1.0)
	dust.process_material = pm
	var dm: SphereMesh = SphereMesh.new()
	dm.radius = 0.028
	dm.height = 0.056
	dust_mat = StandardMaterial3D.new()
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mat.albedo_color = Color(0.85, 0.92, 1.0)
	dm.material = dust_mat
	dust.draw_pass_1 = dm
	dust.position = Vector3(0.0, 0.05, 0.0)
	turntable.add_child(dust)

func set_glow_enabled(enabled: bool) -> void:
	if is_instance_valid(world_env) and world_env.environment != null and world_env.environment.glow_enabled != enabled:
		world_env.environment.glow_enabled = enabled

func build_plaque(root: Control, on_action_pressed: Callable) -> void:
	if not is_instance_valid(root) or root.is_queued_for_deletion() or is_instance_valid(stage_plaque):
		return
	var plaque: PanelContainer = PanelContainer.new()
	stage_plaque = plaque
	plaque.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	plaque.offset_left = -430
	plaque.offset_right = -36
	plaque.offset_top = -140
	plaque.offset_bottom = -28
	plaque.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.04, 0.05, 0.12, 0.72), Color(0.92, 0.76, 0.34, 0.45), 1, 10))
	root.add_child(plaque)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 0)
	plaque.add_child(hb)

	stage_accent_bar = ColorRect.new()
	stage_accent_bar.custom_minimum_size = Vector2(5, 0)
	stage_accent_bar.color = Color(0.28, 0.88, 0.78)
	hb.add_child(stage_accent_bar)

	var mg: MarginContainer = MarginContainer.new()
	mg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mg.add_theme_constant_override("margin_left", 16)
	mg.add_theme_constant_override("margin_right", 14)
	mg.add_theme_constant_override("margin_top", 10)
	mg.add_theme_constant_override("margin_bottom", 10)
	hb.add_child(mg)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	mg.add_child(vb)

	var top_r: HBoxContainer = HBoxContainer.new()
	stage_name_label = Label.new()
	stage_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_name_label.add_theme_font_size_override("font_size", 21)
	stage_name_label.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
	top_r.add_child(stage_name_label)
	var pose_btn: Button = Button.new()
	stage_pose_btn = pose_btn
	pose_btn.text = "切换动作"
	pose_btn.custom_minimum_size = Vector2(88, 40)
	pose_btn.add_theme_font_size_override("font_size", 13)
	pose_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.56))
	MenuStyle.style_button(pose_btn, Color(0.14, 0.11, 0.04, 0.86), Color(0.26, 0.20, 0.06, 0.96), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.88, 0.45, 1.0), 6)
	pose_btn.pressed.connect(on_action_pressed)
	top_r.add_child(pose_btn)
	vb.add_child(top_r)

	stage_tag_label = Label.new()
	stage_tag_label.add_theme_font_size_override("font_size", 13)
	stage_tag_label.add_theme_color_override("font_color", Color(0.66, 0.86, 1.0))
	vb.add_child(stage_tag_label)

	var bot_r: HBoxContainer = HBoxContainer.new()
	stage_anim_label = Label.new()
	stage_anim_label.text = "动作：待机呼吸"
	stage_anim_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_anim_label.clip_text = true
	stage_anim_label.add_theme_font_size_override("font_size", 12)
	stage_anim_label.add_theme_color_override("font_color", Color(0.95, 0.80, 0.42))
	bot_r.add_child(stage_anim_label)
	var drag_hint: Label = Label.new()
	drag_hint.text = "轻点换动作 · 拖动旋转 360°"
	drag_hint.add_theme_font_size_override("font_size", 12)
	drag_hint.add_theme_color_override("font_color", Color(0.68, 0.74, 0.84, 0.80))
	bot_r.add_child(drag_hint)
	vb.add_child(bot_r)

func stop_accent() -> void:
	if accent_tween and accent_tween.is_valid():
		accent_tween.kill()
	accent_tween = null

func prune_accent_tween() -> void:
	if accent_tween != null and not accent_tween.is_valid():
		accent_tween = null

func tint_showcase(tint: Color) -> void:
	if not is_instance_valid(_stage_root) or not _stage_root.is_inside_tree() or _stage_root.is_queued_for_deletion() \
			or not is_instance_valid(rim) or not (ring_mat and rune_mat and ped_mat):
		return
	stop_accent()
	accent_tween = _stage_root.create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	accent_tween.tween_property(rim, "light_color", tint, 0.36)
	accent_tween.tween_property(ring_mat, "emission", tint, 0.36)
	accent_tween.tween_property(rune_mat, "albedo_color", tint.darkened(0.18), 0.36)
	accent_tween.tween_property(ped_mat, "emission", tint, 0.36)
	# 连续点选从当前亮度、缩放接续，先短促亮起再回落，避免同帧跳到峰值。
	accent_tween.tween_property(ring_mat, "emission_energy_multiplier", 1.25, 0.08)
	accent_tween.tween_property(ring_mat, "emission_energy_multiplier", 0.52, 0.28).from(1.25).set_delay(0.08)
	if is_instance_valid(_rune_ring_mesh):
		_pulse_ring(_rune_ring_mesh, 1.09, 0.24)
	if is_instance_valid(_gold_ring_mesh):
		_pulse_ring(_gold_ring_mesh, 1.045, 0.20)

func _pulse_ring(mesh: MeshInstance3D, peak: float, duration: float) -> void:
	var expanded: Vector3 = Vector3(peak, 1.0, peak)
	accent_tween.tween_property(mesh, "scale", expanded, 0.08)
	accent_tween.tween_property(mesh, "scale", Vector3.ONE, duration).from(expanded).set_delay(0.08) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func reset_visuals() -> void:
	stop_accent()
	if is_instance_valid(_rune_ring_mesh):
		_rune_ring_mesh.scale = Vector3.ONE
	if is_instance_valid(_gold_ring_mesh):
		_gold_ring_mesh.scale = Vector3.ONE
	if ring_mat:
		ring_mat.emission_energy_multiplier = 0.52
	if ped_mat:
		ped_mat.emission_energy_multiplier = 0.35
	if is_instance_valid(rim):
		rim.light_energy = 0.78

func set_sky_time(menu_time: float) -> void:
	if menu_sky_mat:
		menu_sky_mat.set_shader_parameter(&"u_time", menu_time)

func update_rim_breath(menu_time: float, entry_ratio: float) -> void:
	if not is_instance_valid(rim):
		return
	# 只调能量，颜色仍交给换人补间。深色角色适度补光，浅色皮肤不过曝。
	var luminance: float = rim.light_color.get_luminance()
	var breathe: float = sin(menu_time * TAU / 3.8 - 0.4)
	var energy: float = 0.84 - 0.12 * luminance + 0.052 * breathe + 0.14 * entry_ratio
	if absf(energy - rim.light_energy) >= 0.002:
		rim.light_energy = energy

func update_pedestal_breath(breath: float) -> void:
	if ped_mat:
		var energy: float = 0.35 + 0.035 * breath
		if absf(energy - ped_mat.emission_energy_multiplier) >= 0.0015:
			ped_mat.emission_energy_multiplier = energy

func set_dust_color(color: Color) -> void:
	if dust_mat:
		dust_mat.albedo_color = color

func set_pose_button_enabled(enabled: bool) -> void:
	if is_instance_valid(stage_pose_btn):
		stage_pose_btn.disabled = not enabled

func set_anim_text(text: String) -> void:
	if is_instance_valid(stage_anim_label):
		stage_anim_label.text = text

func update_plaque_character(info: Dictionary, accent: Color) -> void:
	if is_instance_valid(stage_name_label):
		stage_name_label.text = str(info["name"])
	if is_instance_valid(stage_tag_label):
		var sig_name: String = str(info["skills"]["E"]["name"])
		stage_tag_label.text = "领域：%s  ·  招牌：%s" % [str(info["domain"]["name"]), sig_name]
	if is_instance_valid(stage_accent_bar):
		stage_accent_bar.color = accent
