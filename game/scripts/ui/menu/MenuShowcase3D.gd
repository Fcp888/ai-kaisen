extends RefCounted
## 展示台和铭牌。灯光、镜头、转台仍直接挂在场景根节点上，帧更新由 MainMenu 驱动。

signal preview_changed

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")

# 轮播待机动作状态机
const SHOWCASE_BLEND := 0.32
const SHOWCASE_HOP_TIME := 0.60
const ENTRY_TIME := 0.34
const ENTRY_YAW := 0.30
const ENTRY_SCALE_DROP := 0.055
const SPIN_DRAG := 5.6
const ENTRY_MAX_SPEED := 5.6
const DETAIL_INTERVAL := 1.0 / 30.0
const CAMERA_SETTLE_SQ := 0.00000064
const ANGLE_EPS := 0.00025
const SPELL_ENTER := "cc0/cc0_spell_enter"
const SPELL_SHOOT := "cc0/cc0_spell_shoot"
const DOMAIN_RAISE := "cc0/cc0_domain_raise"
const NINJA_JUMP := "cc0/cc0_ninja_jump"
const SLOW_CLIPS := [SPELL_ENTER, SPELL_SHOOT, "Melee_1", "Jump_Rise", "Jump_Land"]
const SHOWCASE_FALLBACKS := {
	SPELL_ENTER: "Skill_Q",
	SPELL_SHOOT: "Cast_Forward",
	DOMAIN_RAISE: "Domain_Pose",
	NINJA_JUMP: "Jump_Rise",
}
const SHOWCASE_NAMES := {
	"Idle": "待机呼吸",
	"Victory": "登场致意",
	SPELL_ENTER: "施法起手",
	SPELL_SHOOT: "术式释放",
	DOMAIN_RAISE: "领域起势",
	NINJA_JUMP: "凌空跃起",
	"Jump_Rise": "凌空跃起",
	"Jump_Land": "轻盈落地",
	"Cast_Forward": "向前施法",
	"Melee_1": "体术起手",
	"Melee_2": "连段展示",
	"Melee_3": "重击变招",
	"Melee_4": "终结招式",
	"Skill_Q": "技能1 演示",
	"Skill_E": "技能2 演示",
	"Skill_R": "技能3 演示",
	"Domain_Pose": "领域结印",
}
const SHOWCASE_REEL: Array[String] = [
	"Domain_Pose", "Melee_1", "Skill_Q", "Jump_Rise", "Skill_R", "Melee_2", "Victory", "Melee_3",
]

var _stage_root: Node3D
var rim: DirectionalLight3D
var ring_mat: StandardMaterial3D
var _gold_ring_mesh: MeshInstance3D
var _rune_ring_mesh: MeshInstance3D
var accent_tween: Tween
var camera: Camera3D = null
var turntable: Node3D = null
var preview_node: Node3D = null
var preview_ap: AnimationPlayer = null
var _preview_char_id: String = ""
var menu_sky_mat: ShaderMaterial = null
var ped_mat: StandardMaterial3D = null
var rune_mat: StandardMaterial3D = null
var dust_mat: StandardMaterial3D = null
var menu_time: float = 0.0

var cam_target_pos: Vector3 = Vector3(-0.22, 1.32, 3.22)
var cam_target_look: Vector3 = Vector3(0.45, 0.96, 0.0)
var cam_cur_pos: Vector3 = Vector3(-0.22, 1.32, 3.22)
var cam_cur_look: Vector3 = Vector3(0.45, 0.96, 0.0)

var _entry_left := 0.0
var _turn_left := 0.0
var _turn_duration := ENTRY_TIME
var _turn_offset := 0.0
var _idle_turn_accum := 0.0
var _detail_accum := 0.0
var _detail_due := true
var _camera_accum := 0.0
var _last_camera_pos := Vector3.ZERO
var _last_camera_look := Vector3.ZERO
var _last_drag_yaw := 0.0
var is_dragging_stage: bool = false:
	set(value):
		if value and not is_dragging_stage and is_instance_valid(turntable):
			_last_drag_yaw = turntable.rotation.y
			# 手指接管转向，模型缩放和灯光仍能自然收尾。
			_turn_left = 0.0
			_idle_turn_accum = 0.0
		is_dragging_stage = value
var drag_vel: float = 0.0
var drag_idle_cooldown: float = 0.0
var world_env: WorldEnvironment = null

var showcase_idx: int = 0
var showcase_idle_left: float = 3.8
var showcase_clip_left: float = 0.0
var showcase_active_clip: String = "Idle"

# 舞台铭牌
var stage_plaque: PanelContainer
var stage_name_label: Label = null
var stage_tag_label: Label = null
var stage_anim_label: Label = null
var stage_pose_btn: Button
var stage_accent_bar: ColorRect = null

func _init(stage_root: Node3D) -> void:
	_stage_root = stage_root

# ====================== 3D 展示台 ======================
func build_stage() -> void:
	if not is_instance_valid(_stage_root) or _stage_root.is_queued_for_deletion() or is_instance_valid(turntable):
		return
	if not _stage_root.tree_exiting.is_connected(_on_stage_exit):
		_stage_root.tree_exiting.connect(_on_stage_exit)
	_build_environment()
	_build_lights_and_camera()
	_build_turntable()
	_build_dust()

func _build_environment() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	menu_sky_mat = ShaderMaterial.new()
	var sh := Shader.new()
	sh.code = """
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
	menu_sky_mat.shader = sh
	sky.sky_material = menu_sky_mat
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_energy = 0.74
	e.tonemap_mode = Environment.TONE_MAPPER_ACES
	e.glow_enabled = true; e.glow_intensity = 0.42; e.glow_strength = 0.70; e.glow_bloom = 0.04
	env.environment = e
	world_env = env
	_stage_root.add_child(env)

func _build_lights_and_camera() -> void:
	var sun := DirectionalLight3D.new()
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
	camera.look_at_from_position(cam_cur_pos, cam_cur_look, Vector3.UP)
	_last_camera_pos = cam_cur_pos
	_last_camera_look = cam_cur_look

func _build_turntable() -> void:
	turntable = Node3D.new()
	turntable.position = Vector3(1.12, 0.0, 0.0)
	_stage_root.add_child(turntable)

	var base_ped := MeshInstance3D.new()
	var base_cyl := CylinderMesh.new()
	base_cyl.top_radius = 1.26; base_cyl.bottom_radius = 1.48; base_cyl.height = 0.16; base_cyl.radial_segments = 48
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = Color(0.05, 0.07, 0.13)
	bmat.roughness = 0.28; bmat.metallic = 0.68
	base_ped.mesh = base_cyl; base_ped.position.y = -0.14; base_ped.material_override = bmat
	turntable.add_child(base_ped)

	var ped := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.04; cyl.bottom_radius = 1.14; cyl.height = 0.10; cyl.radial_segments = 48
	ped_mat = StandardMaterial3D.new()
	ped_mat.albedo_color = Color(0.08, 0.11, 0.20)
	ped_mat.roughness = 0.22; ped_mat.metallic = 0.75
	ped_mat.emission_enabled = true; ped_mat.emission = Color(0.18, 0.45, 0.92)
	ped_mat.emission_energy_multiplier = 0.35
	ped.mesh = cyl; ped.position.y = -0.05; ped.material_override = ped_mat
	turntable.add_child(ped)

	var gold_ring := MeshInstance3D.new()
	var gtm := TorusMesh.new()
	gtm.inner_radius = 1.03; gtm.outer_radius = 1.09; gtm.rings = 64; gtm.ring_segments = 12
	ring_mat = StandardMaterial3D.new()
	ring_mat.albedo_color = Color(0.95, 0.78, 0.34); ring_mat.metallic = 0.92; ring_mat.roughness = 0.25
	ring_mat.emission_enabled = true; ring_mat.emission_energy_multiplier = 0.52
	gold_ring.mesh = gtm; gold_ring.position.y = -0.01; gold_ring.material_override = ring_mat
	_gold_ring_mesh = gold_ring
	turntable.add_child(gold_ring)

	var rune_ring := MeshInstance3D.new()
	var rtm := TorusMesh.new()
	rtm.inner_radius = 1.33; rtm.outer_radius = 1.37; rtm.rings = 64; rtm.ring_segments = 8
	rune_mat = StandardMaterial3D.new()
	rune_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rune_mat.albedo_color = Color(0.42, 0.84, 1.0)
	rune_ring.mesh = rtm; rune_ring.position.y = -0.06; rune_ring.material_override = rune_mat
	_rune_ring_mesh = rune_ring
	turntable.add_child(rune_ring)

func _build_dust() -> void:
	var dust := GPUParticles3D.new()
	dust.amount = 52; dust.lifetime = 5.5; dust.preprocess = 5.5
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_radius = 1.35; pm.emission_ring_inner_radius = 0.88; pm.emission_ring_height = 0.2
	pm.direction = Vector3(0, 1, 0); pm.spread = 20.0; pm.gravity = Vector3(0, 0.08, 0)
	pm.initial_velocity_min = 0.14; pm.initial_velocity_max = 0.42
	pm.scale_min = 0.022; pm.scale_max = 0.052
	pm.color = Color(0.75, 0.88, 1.0)
	dust.process_material = pm
	var dm := SphereMesh.new(); dm.radius = 0.028; dm.height = 0.056
	dust_mat = StandardMaterial3D.new()
	dust_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dust_mat.albedo_color = Color(0.85, 0.92, 1.0)
	dm.material = dust_mat; dust.draw_pass_1 = dm
	dust.position = Vector3(0.0, 0.05, 0.0)
	turntable.add_child(dust)

func set_glow_enabled(enabled: bool) -> void:
	if is_instance_valid(world_env) and world_env.environment != null and world_env.environment.glow_enabled != enabled:
		world_env.environment.glow_enabled = enabled

func build_plaque(root: Control) -> void:
	if not is_instance_valid(root) or root.is_queued_for_deletion() or is_instance_valid(stage_plaque):
		return
	var plaque := PanelContainer.new()
	stage_plaque = plaque
	plaque.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	plaque.offset_left = -430; plaque.offset_right = -36; plaque.offset_top = -140; plaque.offset_bottom = -28
	plaque.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.04, 0.05, 0.12, 0.72), Color(0.92, 0.76, 0.34, 0.45), 1, 10))
	root.add_child(plaque)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 0)
	plaque.add_child(hb)

	stage_accent_bar = ColorRect.new()
	stage_accent_bar.custom_minimum_size = Vector2(5, 0)
	stage_accent_bar.color = Color(0.28, 0.88, 0.78)
	hb.add_child(stage_accent_bar)

	var mg := MarginContainer.new()
	mg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mg.add_theme_constant_override("margin_left", 16); mg.add_theme_constant_override("margin_right", 14)
	mg.add_theme_constant_override("margin_top", 10); mg.add_theme_constant_override("margin_bottom", 10)
	hb.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	mg.add_child(vb)

	var top_r := HBoxContainer.new()
	stage_name_label = Label.new()
	stage_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_name_label.add_theme_font_size_override("font_size", 21)
	stage_name_label.add_theme_color_override("font_color", Color(0.97, 0.98, 1.0))
	top_r.add_child(stage_name_label)
	var pose_btn := Button.new()
	stage_pose_btn = pose_btn
	pose_btn.text = "切换动作"
	pose_btn.custom_minimum_size = Vector2(88, 40)
	pose_btn.add_theme_font_size_override("font_size", 13)
	pose_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.56))
	MenuStyle.style_button(pose_btn, Color(0.14, 0.11, 0.04, 0.86), Color(0.26, 0.20, 0.06, 0.96), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.88, 0.45, 1.0), 6)
	pose_btn.pressed.connect(on_stage_action_pressed)
	top_r.add_child(pose_btn)
	vb.add_child(top_r)

	stage_tag_label = Label.new()
	stage_tag_label.add_theme_font_size_override("font_size", 13)
	stage_tag_label.add_theme_color_override("font_color", Color(0.66, 0.86, 1.0))
	vb.add_child(stage_tag_label)

	var bot_r := HBoxContainer.new()
	stage_anim_label = Label.new()
	stage_anim_label.text = "动作：待机呼吸"
	stage_anim_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage_anim_label.clip_text = true
	stage_anim_label.add_theme_font_size_override("font_size", 12)
	stage_anim_label.add_theme_color_override("font_color", Color(0.95, 0.80, 0.42))
	bot_r.add_child(stage_anim_label)
	var drag_hint := Label.new()
	drag_hint.text = "轻点换动作 · 拖动旋转 360°"
	drag_hint.add_theme_font_size_override("font_size", 12)
	drag_hint.add_theme_color_override("font_color", Color(0.68, 0.74, 0.84, 0.80))
	bot_r.add_child(drag_hint)
	vb.add_child(bot_r)

func _stop_accent() -> void:
	if accent_tween and accent_tween.is_valid():
		accent_tween.kill()
	accent_tween = null

func tint_showcase(tint: Color) -> void:
	if not is_instance_valid(_stage_root) or not _stage_root.is_inside_tree() or _stage_root.is_queued_for_deletion() \
			or not is_instance_valid(rim) or not (ring_mat and rune_mat and ped_mat):
		return
	_stop_accent()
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
	var expanded := Vector3(peak, 1.0, peak)
	accent_tween.tween_property(mesh, "scale", expanded, 0.08)
	accent_tween.tween_property(mesh, "scale", Vector3.ONE, duration).from(expanded).set_delay(0.08) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func clear_preview() -> void:
	_release_preview()
	_stop_accent()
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

func _release_preview() -> void:
	_entry_left = 0.0
	_turn_left = 0.0
	_turn_duration = ENTRY_TIME
	_turn_offset = 0.0
	_idle_turn_accum = 0.0
	is_dragging_stage = false
	_last_drag_yaw = 0.0
	drag_vel = 0.0
	drag_idle_cooldown = 0.0
	if is_instance_valid(preview_ap) and not preview_ap.is_queued_for_deletion():
		preview_ap.clear_queue()
		preview_ap.stop(true)
	preview_ap = null
	if is_instance_valid(preview_node) and not preview_node.is_queued_for_deletion():
		preview_node.hide()
		preview_node.queue_free()
	preview_node = null
	_preview_char_id = ""
	showcase_idx = 0
	showcase_idle_left = 3.8
	showcase_active_clip = "Idle"
	showcase_clip_left = 0.0
	if is_instance_valid(stage_pose_btn):
		stage_pose_btn.disabled = true

func _on_stage_exit() -> void:
	# MainMenu 允许同一个实例再次挂树。只清临时对象，舞台和铭牌继续由根节点持有。
	if preview_node != null or preview_ap != null or accent_tween != null or is_dragging_stage or drag_idle_cooldown > 0.0:
		clear_preview()
	menu_time = 0.0
	_detail_accum = 0.0
	_detail_due = true
	_camera_accum = 0.0

func load_preview_model(char_id: String, path: String) -> void:
	_release_preview()
	if not _turntable_live():
		return
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	var sc := load(path) as PackedScene
	var inst: Node = sc.instantiate() if sc != null and sc.can_instantiate() else null
	if inst == null:
		return
	preview_node = Node3D.new()
	turntable.add_child(preview_node)
	preview_node.add_child(inst)
	_preview_char_id = char_id
	preview_ap = find_ap(inst)
	if not showcase_ready():
		preview_ap = null
		return
	Cc0Anims.install_on(preview_ap)
	# 只在当前播放器循环，避免改写与战斗角色共享的原生 Animation。
	preview_ap.animation_set_next("Idle", "Idle")
	play_showcase("Idle")
	preview_ap.advance(0.0)
	if is_instance_valid(stage_pose_btn):
		stage_pose_btn.disabled = false

func showcase_color(char_id: String, fallback: Color) -> Color:
	var data: Variant = GameState.CHARACTERS.get(char_id, {}).get("showcase_color")
	if data is Color:
		return data
	if data is String and String(data).is_valid_html_color():
		return Color(data)
	return fallback

func refresh_preview(char_id: String, quiet_idle: bool = false) -> void:
	if not _turntable_live():
		return
	is_dragging_stage = false
	drag_idle_cooldown = 0.0
	drag_vel = 0.0
	showcase_idx = 0
	var info := GameState.get_char(char_id)
	var col: Color = info.get("color", Color(0.4, 0.8, 1.0))
	var acc: Color = info.get("accent", col)
	# 重复点当前角色只重播致意，不重新实例化模型和动作库。
	if char_id != _preview_char_id or not showcase_ready():
		load_preview_model(char_id, str(info.get("model", "")))
		var front := stage_front_yaw()
		if not quiet_idle and is_instance_valid(preview_node):
			# 从当下的真实角度接力，包括上次未转完的亮相和拖拽惯性。大角度按限速延长回正。
			_turn_offset = angle_difference(front, turntable.rotation.y)
			_turn_duration = maxf(ENTRY_TIME, 1.5 * absf(_turn_offset) / ENTRY_MAX_SPEED)
			_turn_left = _turn_duration
			_entry_left = ENTRY_TIME
			preview_node.scale = Vector3.ONE * (1.0 - ENTRY_SCALE_DROP)
		else:
			turntable.rotation.y = front
	elif quiet_idle:
		_turn_left = 0.0
		_entry_left = 0.0
		preview_node.scale = Vector3.ONE
	tint_showcase(showcase_color(char_id, acc))
	if dust_mat:
		dust_mat.albedo_color = acc.lightened(0.35)
	var ready_to_play: bool = showcase_ready()
	if is_instance_valid(stage_pose_btn):
		stage_pose_btn.disabled = not ready_to_play
	if ready_to_play:
		if not quiet_idle:
			trigger_showcase_clip("Victory" if preview_ap.has_animation("Victory") else SPELL_ENTER)
		else:
			if showcase_active_clip != "Idle":
				play_showcase("Idle")
			showcase_idle_left = 3.6
	elif is_instance_valid(stage_anim_label):
		stage_anim_label.text = "动作：暂无预览"

	preview_changed.emit()
	if is_instance_valid(stage_name_label):
		stage_name_label.text = str(info["name"])
	if is_instance_valid(stage_tag_label):
		var sig_name := str(info["skills"]["E"]["name"])
		stage_tag_label.text = "领域：%s  ·  招牌：%s" % [str(info["domain"]["name"]), sig_name]
	if is_instance_valid(stage_accent_bar):
		stage_accent_bar.color = acc

func find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var f: AnimationPlayer = find_ap(c)
		if f != null:
			return f
	return null

func stage_front_yaw() -> float:
	# 展示模型的正面为 +Z，镜头在转台左前方。
	if not is_instance_valid(turntable):
		return 0.0
	var to_camera := cam_cur_pos - turntable.position
	if not to_camera.is_finite() or Vector2(to_camera.x, to_camera.z).length_squared() < 0.000001:
		return 0.0
	return atan2(to_camera.x, to_camera.z)

func _turntable_live() -> bool:
	return is_instance_valid(turntable) and turntable.is_inside_tree() and not turntable.is_queued_for_deletion()

func on_stage_action_pressed() -> void:
	if not showcase_ready():
		return
	AudioManager.play("ui_click", -2.0)
	trigger_showcase_clip()

# 供 QA 与玩家按钮手动触发下一段展示动作
func trigger_showcase_clip(clip_name: String = "") -> void:
	if not showcase_ready():
		return
	var target: String = clip_name
	if target == "":
		target = SHOWCASE_REEL[showcase_idx % SHOWCASE_REEL.size()]
		showcase_idx += 1
	if not preview_ap.has_animation(target):
		target = str(SHOWCASE_FALLBACKS.get(target, "Idle"))
	play_showcase(target if preview_ap.has_animation(target) else "Idle")

func showcase_ready() -> bool:
	return (is_instance_valid(preview_node) and not preview_node.is_queued_for_deletion()
		and is_instance_valid(preview_ap) and preview_ap.is_inside_tree()
		and not preview_ap.is_queued_for_deletion() and preview_ap.has_animation("Idle"))

func play_showcase(clip_name: String) -> void:
	if not showcase_ready() or not preview_ap.has_animation(clip_name):
		return
	var anim := preview_ap.get_animation(clip_name)
	if anim == null:
		return
	# 施法两段各只有 0.5 秒，稍放慢给手势留出时间。亮相只走一遍。
	var speed := 1.0
	if clip_name in SLOW_CLIPS:
		speed = 0.80
	elif clip_name == "Victory":
		speed = 1.15
	# 短动作的淡入、淡出各最多占三成，给起跳和落地留出完整姿态。
	var duration := anim.length / speed
	var fade := minf(SHOWCASE_BLEND, duration * 0.30)
	var blend := fade
	if showcase_active_clip != "Idle":
		# 按上一段的剩余时间收尾。掉帧越过片尾时只保留短过渡。
		var remaining := 0.0
		var playing_speed := preview_ap.get_playing_speed()
		if playing_speed > 0.0:
			remaining = (preview_ap.current_animation_length - preview_ap.current_animation_position) / playing_speed
		blend = minf(blend, maxf(0.08, remaining))
	var replay := preview_ap.current_animation == clip_name
	preview_ap.play(clip_name, blend, speed)
	if replay and clip_name != "Idle":
		preview_ap.seek(0.0)
	showcase_active_clip = clip_name
	if clip_name == "Idle":
		showcase_clip_left = 0.0
		showcase_idle_left = 3.6 + 0.4 * (showcase_idx % 3)
	else:
		showcase_clip_left = duration - fade
		if clip_name == NINJA_JUMP:
			showcase_clip_left = minf(showcase_clip_left, SHOWCASE_HOP_TIME)
	if is_instance_valid(stage_anim_label):
		stage_anim_label.text = "动作：%s" % str(SHOWCASE_NAMES.get(clip_name, clip_name))

func update_showcase(delta: float, modal_open: bool) -> void:
	if not is_finite(delta) or delta <= 0.0 or not is_instance_valid(preview_ap):
		return
	if showcase_active_clip == "Idle":
		if is_dragging_stage or drag_idle_cooldown > 0.0 or modal_open:
			return
		showcase_idle_left -= delta
		if showcase_idle_left <= 0.0:
			trigger_showcase_clip()
		return

	# 只根据当前动作接续。中途点其他动作时，旧动作没有延迟回调抢回播放权。
	showcase_clip_left -= delta
	if showcase_clip_left > 0.0 and preview_ap.is_playing():
		return
	if showcase_active_clip == SPELL_ENTER and preview_ap.has_animation(SPELL_SHOOT):
		play_showcase(SPELL_SHOOT)
	elif (showcase_active_clip == NINJA_JUMP or showcase_active_clip == "Jump_Rise") and preview_ap.has_animation("Jump_Land"):
		play_showcase("Jump_Land")
	else:
		play_showcase("Idle")

func advance_clock(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0:
		return
	# 触控和联机计时逐帧走。只有微光、星空和重心摆动共用低频刷新节拍。
	menu_time += delta
	_detail_accum += delta
	_detail_due = _detail_accum >= DETAIL_INTERVAL
	if _detail_due:
		_detail_accum = fmod(_detail_accum, DETAIL_INTERVAL)
		if menu_sky_mat:
			menu_sky_mat.set_shader_parameter(&"u_time", menu_time)
	if accent_tween != null and not accent_tween.is_valid():
		accent_tween = null
	if not _detail_due and _entry_left <= 0.0 and accent_tween == null:
		return
	if is_instance_valid(rim):
		# 只调能量，颜色仍交给换人补间。深色角色适度补光，浅色皮肤不过曝。
		var luminance := rim.light_color.get_luminance()
		var breathe := sin(menu_time * TAU / 3.8 - 0.4)
		var energy := 0.84 - 0.12 * luminance + 0.052 * breathe + 0.14 * (_entry_left / ENTRY_TIME)
		if absf(energy - rim.light_energy) >= 0.002:
			rim.light_energy = energy

func update_camera(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not is_instance_valid(camera) or not camera.is_inside_tree() \
			or not cam_target_pos.is_finite() or not cam_target_look.is_finite():
		return
	# 页面切换逐帧跟随，进入呼吸范围后累积实际时间，避免降低刷新频率拖慢收敛。
	_camera_accum += delta
	if _camera_accum < DETAIL_INTERVAL and cam_cur_pos.distance_squared_to(cam_target_pos) < 0.0025 \
			and cam_cur_look.distance_squared_to(cam_target_look) < CAMERA_SETTLE_SQ:
		return
	delta = _camera_accum
	_camera_accum = 0.0
	var breathe := Vector3(sin(menu_time * 0.55) * 0.04, cos(menu_time * 0.42) * 0.025, 0.0)
	cam_cur_pos = cam_cur_pos.lerp(cam_target_pos + breathe, 1.0 - exp(-delta * 5.2)) if cam_cur_pos.is_finite() else cam_target_pos
	cam_cur_look = cam_cur_look.lerp(cam_target_look, 1.0 - exp(-delta * 6.0)) if cam_cur_look.is_finite() else cam_target_look
	if cam_cur_pos.distance_squared_to(_last_camera_pos) < CAMERA_SETTLE_SQ \
			and cam_cur_look.distance_squared_to(_last_camera_look) < CAMERA_SETTLE_SQ:
		return
	var view := cam_cur_look - cam_cur_pos
	if not is_finite(view.length_squared()) or Vector2(view.x, view.z).length_squared() < 0.000001:
		return
	camera.global_transform = Transform3D(Basis.looking_at(view, Vector3.UP), cam_cur_pos)
	_last_camera_pos = cam_cur_pos
	_last_camera_look = cam_cur_look

## 轻微越过正面后停稳，终点角速度为零。只动转台及模型外层，不改骨架或动画资源。
static func _entry_weight(left: float) -> float:
	var u := smoothstep(0.0, ENTRY_TIME, left) if is_finite(left) else 0.0
	return u * u * (2.4 * u - 1.4)

func update_turntable(delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0 or not _turntable_live():
		return
	var entering := _entry_left > 0.0
	if entering:
		_entry_left = maxf(0.0, _entry_left - delta)
	# 轻微移重心，脚底仍贴着台面。腾跃原片只有收腿姿势，补一段原地小跳。
	var breath := sin(menu_time * TAU / 3.2) if _detail_due else 0.0
	if is_instance_valid(preview_node):
		if entering:
			preview_node.scale = Vector3.ONE * (1.0 - ENTRY_SCALE_DROP * _entry_weight(_entry_left))
		if _detail_due and absf(preview_node.rotation.z - 0.005 * breath) >= ANGLE_EPS:
			preview_node.rotation.z = 0.005 * breath
		if showcase_active_clip == NINJA_JUMP:
			var t := clampf(showcase_clip_left / SHOWCASE_HOP_TIME, 0.0, 1.0)
			preview_node.position.y = 0.16 * 4.0 * t * (1.0 - t)
		elif preview_node.position.y != 0.0:
			preview_node.position.y = move_toward(preview_node.position.y, 0.0, delta * 1.1)
	if _detail_due and ped_mat:
		var energy := 0.35 + 0.035 * breath
		if absf(energy - ped_mat.emission_energy_multiplier) >= 0.0015:
			ped_mat.emission_energy_multiplier = energy

	if is_dragging_stage:
		# 触摸设备偶尔只上报位置。用帧间实际转角补足速度，停指后快速消除余速。
		var moved := angle_difference(_last_drag_yaw, turntable.rotation.y)
		_last_drag_yaw = turntable.rotation.y
		if absf(moved) > 0.0001 and delta > 0.0:
			var sample := clampf(moved / delta, -4.5, 4.5)
			drag_vel = lerpf(drag_vel, sample, 1.0 - exp(-delta * 42.0))
		else:
			drag_vel *= exp(-delta * 22.0)
		return
	if _turn_left > 0.0:
		_turn_left = maxf(0.0, _turn_left - delta)
		var weight := smoothstep(0.0, _turn_duration, _turn_left)
		# 已接近正面时保留亮相的小摆动。大角度只走最短弧，起止角速度均为零。
		var flourish := maxf(0.0, ENTRY_YAW - absf(_turn_offset)) * 4.0 * weight * (1.0 - weight)
		var target := stage_front_yaw() + _turn_offset * weight + flourish
		turntable.rotation.y += angle_difference(turntable.rotation.y, target)
		return
	if drag_idle_cooldown > 0.0:
		drag_idle_cooldown = maxf(0.0, drag_idle_cooldown - delta)
	if absf(drag_vel) > 0.002:
		var decay := exp(-delta * SPIN_DRAG)
		turntable.rotation.y += drag_vel * (1.0 - decay) / SPIN_DRAG
		drag_vel *= decay
		if absf(drag_vel) <= 0.002:
			drag_vel = 0.0
	elif drag_idle_cooldown <= 0.0:
		# 放手后留出观察时间，再缓慢回正。待机只小幅摆转，亮相始终面向镜头。
		var idle := showcase_active_clip == "Idle"
		var target := stage_front_yaw() + (0.24 * sin(menu_time * 0.48) if idle else 0.0)
		var gap := angle_difference(turntable.rotation.y, target)
		if idle and absf(gap) < 0.12 and not _detail_due and _idle_turn_accum + delta < DETAIL_INTERVAL:
			_idle_turn_accum += delta
			return
		delta += _idle_turn_accum
		_idle_turn_accum = 0.0
		if absf(gap) >= ANGLE_EPS:
			var follow := 1.0 - exp(-delta * (1.6 if idle else 7.0))
			turntable.rotation.y += clampf(gap * follow, -delta * 1.8, delta * 1.8)
