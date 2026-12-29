extends Node3D
class_name MainMenu
## v0.8 精品 3D 大厅：极简导航主页 / 独立选人与技能难度页 / 独立局域网联机页 / 右侧轮播展示台

enum Page { HOME, ROSTER, LAN }

const FIGHTER_PLAYSTYLES := {
	"whale": "控场 · 强拉扯",
	"claude": "封技 · 反打型",
	"chatgpt": "突进 · 高韧性",
	"gemini": "高速 · 爆发型",
}
# 900×1100 原图的头顶均在 y≈83，按各自的脸部中线取景，保留头饰和肩部。
# 最窄的取景比例 720/264 仍宽于紧凑卡的 120/47，等比铺满时只裁左右。
const PORTRAIT_HEAD_REGIONS := {
	"whale": Rect2(43, 60, 720, 232),
	"claude": Rect2(90, 60, 720, 216),
	"chatgpt": Rect2(76, 60, 720, 252),
	"gemini": Rect2(85, 60, 720, 264),
}
# 分辨率无关的通用顶部头肩归一化裁剪（新角色缺失 portrait_crop_uv 时的兜底）。
const GENERIC_PORTRAIT_UV := Rect2(0.08, 0.055, 0.80, 0.23)
const PORTRAIT_BASE_SIZE := Vector2(900, 1100)
const STAGE_BGM_MOODS := {
	"star_temple": "星海回响",
	"sky_islands": "云海仙笛",
	"cyber_tower": "算力脉冲",
	"frost_citadel": "寒阁霜鸣",
	"bamboo_valley": "青竹晚风",
}
const STAGE_SHORT_TAGS := {
	"star_temple": "星晶掩体 · 星轨弹跳阵",
	"sky_islands": "高空浮桥 · 4风柱",
	"cyber_tower": "散热核心爆炸 · 重力跃迁台",
	"frost_citadel": "双层冰桥 · 寒风跃迁阵",
	"bamboo_valley": "竹谷栈桥 · 5座攀爬高台",
}
const LAN_SCAN_DOTS: Array[String] = [".", "..", "..."]

const ROSTER_DIFF_NAMES: Array[String] = ["新手", "标准", "困难", "炼狱", "宗师", "魔王", "镜影"]
const ROSTER_DIFF_DESCS: Array[String] = [
	"新手：慢反应、少闪避，适合练手（公平操作）",
	"标准：有来有回的基础强度（默认基准，公平操作）",
	"困难：流畅压制、较少发呆，思考更快（公平操作）",
	"炼狱：无作弊极致反应、第三拳取消技能与领域对顶",
	"宗师：零数值作弊读招压制，抓闪避落地与 28% 残血斩杀",
	"魔王：带+22%血/+12%速/减CD 与 +20% 回蓝的 Boss 数值加成",
	"镜影：单机对战仅在本机记录习惯，镜影据此反制",
]

var current_page: Page = Page.HOME
var roster_mode: GameState.GameMode = GameState.GameMode.VS_AI

# ---- 3D 展示台 ----
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const SHOWCASE_COLORS := {
	"whale": Color("#38B6FF"),
	"claude": Color("#E8824A"),
	"chatgpt": Color("#2ED5A8"),
	"gemini": Color("#9E7BFF"),
}
var rim: DirectionalLight3D
var ring_mat: StandardMaterial3D
var _gold_ring_mesh: MeshInstance3D
var _rune_ring_mesh: MeshInstance3D
var accent_tween: Tween
var camera: Camera3D = null
var turntable: Node3D = null
var preview_node: Node3D = null
var preview_ap: AnimationPlayer = null
var _preview_char_id := ""
var menu_sky_mat: ShaderMaterial = null
var ped_mat: StandardMaterial3D = null
var rune_mat: StandardMaterial3D = null
var dust_mat: StandardMaterial3D = null
var menu_time: float = 0.0

var cam_target_pos: Vector3 = Vector3(-0.22, 1.32, 3.22)
var cam_target_look: Vector3 = Vector3(0.45, 0.96, 0.0)
var cam_cur_pos: Vector3 = Vector3(-0.22, 1.32, 3.22)
var cam_cur_look: Vector3 = Vector3(0.45, 0.96, 0.0)

var is_dragging_stage: bool = false
var _stage_touch_finger: int = -1
## 场景切换防重入：change_scene_to_file 延迟到帧末生效，连点 / RPC 与按钮同帧触发时只放行首次。
var _scene_change_requested: bool = false
const STAGE_TAP_SLOP := 10.0
const STAGE_DRAG_YAW := 0.011
var _stage_press_pos := Vector2.ZERO
var _stage_tap_until := -1.0
var drag_last_x: float = 0.0
var drag_vel: float = 0.0
var drag_idle_cooldown: float = 0.0

# 轮播待机动作状态机
const SHOWCASE_BLEND := 0.32
const SHOWCASE_HOP_TIME := 0.60
const SPELL_ENTER := "cc0/cc0_spell_enter"
const SPELL_SHOOT := "cc0/cc0_spell_shoot"
const DOMAIN_RAISE := "cc0/cc0_domain_raise"
const NINJA_JUMP := "cc0/cc0_ninja_jump"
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
var showcase_idx: int = 0
var showcase_idle_left: float = 3.8
var showcase_clip_left: float = 0.0
var showcase_active_clip: String = "Idle"

# ---- UI 页面容器 ----
var ui_root: Control = null
var input_mode_buttons: Array[Button] = []
var top_bar: Control = null
var back_btn: Button = null
var page_badge_label: Label = null
var page_badge_panel: PanelContainer = null

var page_home: Control = null
var page_roster: Control = null
var page_lan: Control = null
var active_panel_tween: Tween = null

# HOME 元素
var home_cur_portrait: TextureRect = null
var home_cur_label: Label = null

# ROSTER 元素
var roster_mode_cta: Button = null
var roster_char_cards: Dictionary = {}
var roster_enemy_cards: Dictionary = {}
var roster_diff_btns: Dictionary = {}
var roster_diff_row: Control = null
var reset_habits: Button
var roster_diff_hint: Label = null
var roster_stage_btns: Dictionary = {}
var roster_fmt_btns: Dictionary = {}
var roster_bo_row: HBoxContainer
var roster_bo_btns: Dictionary = {}
var domain_mode_btns: Array[Button] = []
var arena_scale_btns: Array[Button] = []
var roster_stage_desc_label: Label = null
var lan_domain_scale_hint: Label = null
var lan_stage_btns: Dictionary = {}
var lan_fmt_btns: Dictionary = {}
var roster_hero_name: Label = null
var roster_hero_tag: Label = null
var roster_hero_record: Label = null
var roster_hp_bar: ProgressBar = null
var roster_spd_bar: ProgressBar = null
var roster_hp_val: Label = null
var roster_spd_val: Label = null
var roster_skill_tabs: Dictionary = {}
var roster_skill_slot: String = "F"
var roster_skill_rows: Dictionary = {}

# LAN 元素
var lan_char_cards: Dictionary = {}
var lan_ip_label: Label = null
var lan_room_input: LineEdit = null
var lan_ip_input: LineEdit = null
var lan_rooms_box: VBoxContainer = null
var lan_empty_label: Label = null
var _lan_scan_step: int = -1
var lan_matchup_label: Label = null
var lan_slots_grid: GridContainer = null
var lan_slot_cards: Array[PanelContainer] = []
var lan_slot_bars: Array[ColorRect] = []
var lan_slot_heads: Array[Label] = []
var lan_slot_owners: Array[Label] = []
var lan_slot_chars: Array[Label] = []
var lan_status_label: Label = null
var lan_start_btn: Button = null

# 舞台铭牌
var stage_plaque: PanelContainer
var stage_name_label: Label = null
var stage_tag_label: Label = null
var stage_anim_label: Label = null
var stage_pose_btn: Button
var stage_accent_bar: ColorRect = null

var keybind_panel: KeybindPanel = null
var settings_panel: SettingsPanel = null
var world_env: WorldEnvironment = null
var bgm_btn: Button = null
var settings_btn: Button = null
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")
var history_overlay: ColorRect
var history_btn: Button
var history_close: Button
var guide_overlay: ColorRect
var guide_btn: Button
var guide_close: Button

func _ready() -> void:
	AudioManager.play_bgm("menu", 0.6)
	_build_3d_stage()
	_build_ui()
	_apply_safe_area()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_apply_safe_area):
		vp.size_changed.connect(_apply_safe_area)
	keybind_panel = KeybindPanel.new()
	add_child(keybind_panel)
	settings_panel = SettingsPanel.new()
	add_child(settings_panel)
	keybind_panel.visibility_changed.connect(_cancel_stage_drag)
	settings_panel.visibility_changed.connect(_cancel_stage_drag)
	settings_panel.glow_changed.connect(_on_glow_changed)
	settings_panel.bgm_mute_changed.connect(func(_m): _refresh_bgm_button())
	_on_glow_changed(settings_panel.glow_enabled)
	_refresh_bgm_button()
	KeybindManager.bindings_changed.connect(_refresh_roster_skills)
	if GameState.has_signal("touch_mode_changed"):
		var touch_cb := Callable(self, "_on_touch_mode_changed")
		if not GameState.is_connected("touch_mode_changed", touch_cb):
			GameState.connect("touch_mode_changed", touch_cb)
	_on_touch_mode_changed()
	_refresh_preview(GameState.local_char_id, true)
	_switch_page(Page.HOME, false)

	NetworkManager.rooms_updated.connect(_on_rooms_updated)
	NetworkManager.peer_connected_game.connect(_on_peer_connected)
	NetworkManager.peer_disconnected_game.connect(_on_peer_disconnected)
	NetworkManager.connection_failed_game.connect(_on_conn_failed)
	NetworkManager.start_match_signal.connect(_on_start_match_rpc)
	NetworkManager.remote_char_selected.connect(_on_remote_char_selected)
	NetworkManager.match_config_changed.connect(_on_match_config_changed)
	NetworkManager.lobby_updated.connect(_on_lobby_updated)
	NetworkManager.ping_updated.connect(_on_ping_updated)

func _on_ping_updated(_ms: int) -> void:
	if current_page == Page.LAN:
		_refresh_lan_lobby()

func _on_match_config_changed(_stage_id: String, _fmt: int) -> void:
	_refresh_stage_fmt_btns()

func _on_lobby_updated(_peers: Dictionary, _stage_id: String, _fmt: int) -> void:
	_refresh_lan_lobby()

func _disconnect_if_connected(source: Signal, callback: Callable) -> void:
	if source.is_connected(callback):
		source.disconnect(callback)

## 统一进入 Arena：同一帧内连点 / 按钮与 RPC 同时触发时只执行一次 change_scene_to_file。
func _launch_arena() -> void:
	if _scene_change_requested:
		return
	_scene_change_requested = true
	# 触控拖拽与预览动画不再需要；场景切换前先停手，避免帧末前继续响应输入。
	_cancel_stage_drag()
	var err := get_tree().change_scene_to_file("res://scenes/Arena.tscn")
	if err != OK:
		_scene_change_requested = false

func _exit_tree() -> void:
	_cancel_stage_drag()
	_clear_preview()
	# 已装到角色上的动画是独立副本，清理源片段不会中断战斗播放器。
	Cc0Anims.clear_cache()
	if accent_tween != null and accent_tween.is_valid():
		accent_tween.kill()
	accent_tween = null
	if active_panel_tween != null and active_panel_tween.is_valid():
		active_panel_tween.kill()
	active_panel_tween = null

	var vp := get_viewport()
	if vp != null:
		_disconnect_if_connected(vp.size_changed, _apply_safe_area)
	_disconnect_if_connected(KeybindManager.bindings_changed, _refresh_roster_skills)
	_disconnect_if_connected(GameState.touch_mode_changed, _on_touch_mode_changed)
	_disconnect_if_connected(NetworkManager.rooms_updated, _on_rooms_updated)
	_disconnect_if_connected(NetworkManager.peer_connected_game, _on_peer_connected)
	_disconnect_if_connected(NetworkManager.peer_disconnected_game, _on_peer_disconnected)
	_disconnect_if_connected(NetworkManager.connection_failed_game, _on_conn_failed)
	_disconnect_if_connected(NetworkManager.start_match_signal, _on_start_match_rpc)
	_disconnect_if_connected(NetworkManager.remote_char_selected, _on_remote_char_selected)
	_disconnect_if_connected(NetworkManager.match_config_changed, _on_match_config_changed)
	_disconnect_if_connected(NetworkManager.lobby_updated, _on_lobby_updated)
	_disconnect_if_connected(NetworkManager.ping_updated, _on_ping_updated)

# 供 QA 与外部脚本切换页面：home / roster / training / lan
func show_page(page_name: String) -> void:
	match page_name.to_lower():
		"roster":
			roster_mode = GameState.GameMode.VS_AI
			_refresh_roster_mode_ui()
			_switch_page(Page.ROSTER, false)
		"training":
			roster_mode = GameState.GameMode.TRAINING
			_refresh_roster_mode_ui()
			_switch_page(Page.ROSTER, false)
		"lan":
			_switch_page(Page.LAN, false)
		_:
			_switch_page(Page.HOME, false)

# 供 QA 与玩家按钮手动触发下一段展示动作
func trigger_showcase_clip(clip_name: String = "") -> void:
	if not _showcase_ready():
		return
	var target := clip_name
	if target == "":
		target = SHOWCASE_REEL[showcase_idx % SHOWCASE_REEL.size()]
		showcase_idx += 1
	if not preview_ap.has_animation(target):
		target = str(SHOWCASE_FALLBACKS.get(target, "Idle"))
	_play_showcase(target if preview_ap.has_animation(target) else "Idle")

func _showcase_ready() -> bool:
	return (is_instance_valid(preview_node) and not preview_node.is_queued_for_deletion()
		and is_instance_valid(preview_ap) and preview_ap.is_inside_tree()
		and not preview_ap.is_queued_for_deletion() and preview_ap.has_animation("Idle"))

func _play_showcase(clip_name: String) -> void:
	if not _showcase_ready() or not preview_ap.has_animation(clip_name):
		return
	var anim := preview_ap.get_animation(clip_name)
	if anim == null:
		return
	# 施法两段各只有 0.5 秒，稍放慢给手势留出时间。亮相只走一遍。
	var speed := 1.0
	if clip_name in [SPELL_ENTER, SPELL_SHOOT, "Melee_1", "Jump_Rise", "Jump_Land"]:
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

func _update_showcase(delta: float) -> void:
	if not _showcase_ready():
		return
	if showcase_active_clip == "Idle":
		if (is_dragging_stage or drag_idle_cooldown > 0.0 or is_instance_valid(history_overlay)
				or (is_instance_valid(guide_overlay) and guide_overlay.visible)
				or (is_instance_valid(keybind_panel) and keybind_panel.visible)
				or (is_instance_valid(settings_panel) and settings_panel.visible)):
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
		_play_showcase(SPELL_SHOOT)
	elif showcase_active_clip in [NINJA_JUMP, "Jump_Rise"] and preview_ap.has_animation("Jump_Land"):
		_play_showcase("Jump_Land")
	else:
		_play_showcase("Idle")

# ====================== 3D 展示台 ======================
func _build_3d_stage() -> void:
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
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-30, 34, 0)
	sun.light_color = Color(1.0, 0.91, 0.78)
	sun.light_energy = 1.68
	add_child(sun)

	rim = DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-18, -148, 0)
	rim.light_color = Color(0.45, 0.78, 1.0)
	rim.light_energy = 0.78
	add_child(rim)

	camera = Camera3D.new()
	camera.fov = 52.0
	add_child(camera)
	camera.look_at_from_position(cam_cur_pos, cam_cur_look, Vector3.UP)

	turntable = Node3D.new()
	turntable.position = Vector3(1.12, 0.0, 0.0)
	add_child(turntable)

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

func _tint_showcase(tint: Color) -> void:
	if not is_inside_tree() or not is_instance_valid(rim) or not (ring_mat and rune_mat and ped_mat):
		return
	if accent_tween and accent_tween.is_valid():
		accent_tween.kill()
	accent_tween = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	accent_tween.tween_property(rim, "light_color", tint, 0.36)
	accent_tween.tween_property(ring_mat, "emission", tint, 0.36)
	accent_tween.tween_property(rune_mat, "albedo_color", tint.darkened(0.18), 0.36)
	accent_tween.tween_property(ped_mat, "emission", tint, 0.36)
	ring_mat.emission_energy_multiplier = 1.25
	accent_tween.tween_property(ring_mat, "emission_energy_multiplier", 0.52, 0.36)
	if is_instance_valid(_rune_ring_mesh):
		_rune_ring_mesh.scale = Vector3(1.09, 1.0, 1.09)
		accent_tween.tween_property(_rune_ring_mesh, "scale", Vector3.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if is_instance_valid(_gold_ring_mesh):
		_gold_ring_mesh.scale = Vector3(1.045, 1.0, 1.045)
		accent_tween.tween_property(_gold_ring_mesh, "scale", Vector3.ONE, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _clear_preview() -> void:
	if is_instance_valid(preview_ap):
		preview_ap.stop(true)
	preview_ap = null
	if is_instance_valid(preview_node) and not preview_node.is_queued_for_deletion():
		preview_node.hide()
		preview_node.queue_free()
	preview_node = null
	_preview_char_id = ""
	showcase_active_clip = "Idle"
	showcase_clip_left = 0.0

func _load_preview_model(char_id: String, path: String) -> void:
	_clear_preview()
	if path.is_empty() or not ResourceLoader.exists(path):
		return
	var sc := load(path) as PackedScene
	var inst := sc.instantiate() if sc != null and sc.can_instantiate() else null
	if inst == null:
		return
	preview_node = Node3D.new()
	turntable.add_child(preview_node)
	preview_node.add_child(inst)
	_preview_char_id = char_id
	preview_ap = _find_ap(inst)
	if not _showcase_ready():
		return
	Cc0Anims.install_on(preview_ap)
	# 只在当前播放器循环，避免改写与战斗角色共享的原生 Animation。
	preview_ap.animation_set_next("Idle", "Idle")
	_play_showcase("Idle")
	preview_ap.advance(0.0)

func _refresh_preview(char_id: String, quiet_idle: bool = false) -> void:
	if not is_instance_valid(turntable) or not turntable.is_inside_tree():
		return
	_cancel_stage_drag()
	drag_idle_cooldown = 0.0
	showcase_idx = 0
	var info := GameState.get_char(char_id)
	var col: Color = info.get("color", Color(0.4, 0.8, 1.0))
	var acc: Color = info.get("accent", col)
	_tint_showcase(_showcase_color(char_id, acc))
	if dust_mat:
		dust_mat.albedo_color = acc.lightened(0.35)

	# 重复点当前角色只重播致意，不重新实例化模型和动作库。
	if char_id != _preview_char_id or not _showcase_ready():
		_load_preview_model(char_id, str(info.get("model", "")))
		turntable.rotation.y = _stage_front_yaw() + (0.0 if quiet_idle else 0.28)
	var ready_to_play := _showcase_ready()
	if is_instance_valid(stage_pose_btn):
		stage_pose_btn.disabled = not ready_to_play
	if ready_to_play:
		if not quiet_idle:
			trigger_showcase_clip("Victory" if preview_ap.has_animation("Victory") else SPELL_ENTER)
		elif showcase_active_clip != "Idle":
			_play_showcase("Idle")
	elif is_instance_valid(stage_anim_label):
		stage_anim_label.text = "动作：暂无预览"

	_refresh_home_badge()
	_refresh_roster_cards()
	_refresh_roster_info()
	_refresh_roster_skills()
	_refresh_lan_cards()
	_refresh_lan_matchup()
	if stage_name_label:
		stage_name_label.text = str(info["name"])
	if stage_tag_label:
		var sig_name := str(info["skills"]["E"]["name"])
		stage_tag_label.text = "领域：%s  ·  招牌：%s" % [str(info["domain"]["name"]), sig_name]
	if stage_accent_bar:
		stage_accent_bar.color = acc

func _find_ap(n: Node) -> AnimationPlayer:
	if n is AnimationPlayer:
		return n
	for c in n.get_children():
		var f := _find_ap(c)
		if f != null:
			return f
	return null

func _stage_front_yaw() -> float:
	# 展示模型的正面为 +Z，镜头在转台左前方。
	var to_camera := cam_cur_pos - turntable.position
	return atan2(to_camera.x, to_camera.z)

func _update_turntable(delta: float) -> void:
	if not is_instance_valid(turntable):
		return
	# 轻微移重心，脚底仍贴着台面。腾跃原片只有收腿姿势，补一段原地小跳。
	var breath := sin(menu_time * TAU / 3.2)
	if is_instance_valid(preview_node):
		preview_node.rotation.z = 0.005 * breath
		if showcase_active_clip == NINJA_JUMP:
			var t := clampf(showcase_clip_left / SHOWCASE_HOP_TIME, 0.0, 1.0)
			preview_node.position.y = 0.16 * 4.0 * t * (1.0 - t)
		else:
			preview_node.position.y = move_toward(preview_node.position.y, 0.0, delta * 1.1)
	if ped_mat:
		ped_mat.emission_energy_multiplier = 0.35 + 0.035 * breath

	if is_dragging_stage:
		# 按住不动再松手时消掉上一次甩动的惯性。
		drag_vel *= exp(-delta * 16.0)
		return
	drag_idle_cooldown = maxf(0.0, drag_idle_cooldown - delta)
	if absf(drag_vel) > 0.002:
		var decay := exp(-delta * 6.5)
		turntable.rotation.y += drag_vel * (1.0 - decay) / 6.5
		drag_vel *= decay
	elif drag_idle_cooldown <= 0.0:
		# 放手后留出观察时间，再缓慢回正。待机只小幅摆转，亮相始终面向镜头。
		var idle := showcase_active_clip == "Idle"
		var target := _stage_front_yaw() + (0.24 * sin(menu_time * 0.48) if idle else 0.0)
		var follow := 1.0 - exp(-delta * (1.6 if idle else 7.0))
		var step := angle_difference(turntable.rotation.y, target) * follow
		turntable.rotation.y += clampf(step, -delta * 1.8, delta * 1.8)

func _process(delta: float) -> void:
	menu_time += delta
	if menu_sky_mat:
		menu_sky_mat.set_shader_parameter("u_time", menu_time)
	_update_lan_scan_dots()

	# 镜头平滑切换 + 呼吸微动
	var breathe := Vector3(sin(menu_time * 0.55) * 0.04, cos(menu_time * 0.42) * 0.025, 0.0)
	cam_cur_pos = cam_cur_pos.lerp(cam_target_pos + breathe, minf(1.0, delta * 5.2))
	cam_cur_look = cam_cur_look.lerp(cam_target_look, minf(1.0, delta * 6.0))
	if camera:
		camera.look_at_from_position(cam_cur_pos, cam_cur_look, Vector3.UP)

	_update_showcase(delta)
	_update_turntable(delta)

func _can_start_stage_drag(pos: Vector2) -> bool:
	if not is_inside_tree() or not is_instance_valid(turntable) or not turntable.is_inside_tree():
		return false
	# 窄屏上展示区与滚动面板可能共用横坐标，优先让按钮和滚动区接收手势。
	for panel in [page_home, page_roster, page_lan, top_bar, stage_plaque]:
		if is_instance_valid(panel) and panel.visible and panel.get_global_rect().has_point(pos):
			return false
	var bounds := get_viewport().get_visible_rect()
	return bounds.has_point(pos) and pos.x >= maxf(540.0, bounds.size.x * 0.44) and pos.y >= 72.0

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED,
			NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_PAUSED]:
		_cancel_stage_drag()

func _cancel_stage_drag() -> void:
	is_dragging_stage = false
	_stage_touch_finger = -1
	_stage_tap_until = -1.0
	drag_vel = 0.0

func _on_stage_action_pressed() -> void:
	if not _showcase_ready():
		return
	AudioManager.play("ui_click", -2.0)
	trigger_showcase_clip()

func _stage_pointer(pos: Vector2, finger: int, pressed: bool, canceled: bool) -> void:
	if not pos.is_finite():
		if is_dragging_stage and finger == _stage_touch_finger:
			_cancel_stage_drag()
		return
	if pressed and not canceled:
		if is_dragging_stage or not _can_start_stage_drag(pos):
			return
		is_dragging_stage = true
		_stage_touch_finger = finger
		_stage_press_pos = pos
		_stage_tap_until = menu_time + 0.42
		drag_last_x = pos.x
		drag_vel = 0.0
	elif not is_dragging_stage or finger != _stage_touch_finger:
		return
	elif canceled:
		_cancel_stage_drag()
	else:
		var tap := (menu_time <= _stage_tap_until and pos.distance_to(_stage_press_pos) <= STAGE_TAP_SLOP
			and _can_start_stage_drag(pos))
		is_dragging_stage = false
		_stage_touch_finger = -1
		_stage_tap_until = -1.0
		if tap:
			_on_stage_action_pressed()
		else:
			drag_idle_cooldown = 2.4
	get_viewport().set_input_as_handled()

func _update_stage_drag(pos: Vector2, finger: int, velocity_x: float) -> void:
	if not is_dragging_stage or finger != _stage_touch_finger or not is_instance_valid(turntable):
		return
	get_viewport().set_input_as_handled()
	if not pos.is_finite() or not is_finite(velocity_x):
		_cancel_stage_drag()
		return
	if _stage_tap_until >= 0.0 and pos.distance_to(_stage_press_pos) <= STAGE_TAP_SLOP:
		return
	_stage_tap_until = -1.0 # 拖回起点也不触发轻点
	turntable.rotation.y += (pos.x - drag_last_x) * STAGE_DRAG_YAW
	drag_last_x = pos.x
	drag_vel = clampf(velocity_x * STAGE_DRAG_YAW, -4.5, 4.5)

func _input(event: InputEvent) -> void:
	var escape: bool = event is InputEventKey and event.pressed and not event.echo and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE)
	if (is_instance_valid(keybind_panel) and keybind_panel.visible) or (is_instance_valid(settings_panel) and settings_panel.visible):
		_cancel_stage_drag()
		return
	if is_instance_valid(history_overlay):
		_cancel_stage_drag()
		if escape:
			_close_history()
			get_viewport().set_input_as_handled()
		return
	if guide_overlay != null and guide_overlay.visible:
		_cancel_stage_drag()
		if escape:
			_toggle_guide()
			get_viewport().set_input_as_handled()
		return
	if current_page == Page.ROSTER and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER] and not roster_mode_cta.disabled:
			var focus := get_viewport().gui_get_focus_owner()
			if focus is LineEdit or focus is TextEdit or focus is Button:
				return
			get_viewport().set_input_as_handled()
			_start_roster_match()
			return
	if escape:
		if current_page != Page.HOME:
			AudioManager.play("ui_click", -2.0)
			_switch_page(Page.HOME)
			get_viewport().set_input_as_handled()
			return
	# 只处理真实指针，模拟鼠标事件仍交给 Control 处理按钮。
	if event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	if event is InputEventScreenTouch:
		_stage_pointer(event.position, event.index, event.pressed, event.canceled)
	elif event is InputEventScreenDrag:
		_update_stage_drag(event.position, event.index, event.velocity.x)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_stage_pointer(event.position, -1, event.pressed, event.canceled)
	elif event is InputEventMouseMotion:
		_update_stage_drag(event.position, -1, event.velocity.x)

# ====================== UI 风格辅助 ======================
func _style_box(bg: Color, border: Color, bw: int = 1, radius: int = 10, left_accent: int = 0) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(bw)
	if left_accent > 0:
		st.border_width_left = left_accent
	st.set_corner_radius_all(radius)
	return st

func _style_button(btn: Button, bg: Color, hover_bg: Color, border: Color, hover_border: Color, radius: int = 8, left_bar: int = 0) -> void:
	var n := _style_box(bg, border, 1, radius, left_bar)
	var h := _style_box(hover_bg, hover_border, 2 if left_bar == 0 else 1, radius, left_bar)
	var p := _style_box(hover_bg.darkened(0.12), hover_border.lightened(0.15), 2, radius, left_bar)
	var d := _style_box(Color(0.06, 0.07, 0.11, 0.45), Color(0.22, 0.26, 0.34, 0.4), 1, radius, left_bar)
	btn.add_theme_stylebox_override("normal", n)
	btn.add_theme_stylebox_override("hover", h)
	btn.add_theme_stylebox_override("pressed", p)
	btn.add_theme_stylebox_override("focus", h)
	btn.add_theme_stylebox_override("disabled", d)

func _load_portrait(cid: String) -> Texture2D:
	var info := GameState.get_char(cid)
	var path := str(info.get("portrait", ""))
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	var source := load(path) as Texture2D
	if source == null:
		return source
	var size: Vector2 = source.get_size()
	if size.x <= 0.0 or size.y <= 0.0:
		return source
	# 分辨率无关归一化 UV 裁剪：优先角色数据 portrait_crop_uv；内置角色回退到等价像素区
	# （900×1100 下与原裁剪完全一致）；全新角色用通用顶部头肩默认。任意分辨率 PNG 自动居中露脸。
	var uid := str(info.get("id", cid))
	var uv: Rect2 = GENERIC_PORTRAIT_UV
	var data_uv: Variant = GameState.CHARACTERS.get(uid, {}).get("portrait_crop_uv")
	if data_uv is Rect2:
		uv = data_uv
	elif PORTRAIT_HEAD_REGIONS.has(uid):
		var px: Rect2 = PORTRAIT_HEAD_REGIONS[uid]
		uv = Rect2(px.position / PORTRAIT_BASE_SIZE, px.size / PORTRAIT_BASE_SIZE)
	var region := Rect2(uv.position * size, uv.size * size)
	# 安全 clamp 到纹理边界内，永不越界。
	region.position.x = clampf(region.position.x, 0.0, size.x)
	region.position.y = clampf(region.position.y, 0.0, size.y)
	region.size.x = clampf(region.size.x, 0.0, size.x - region.position.x)
	region.size.y = clampf(region.size.y, 0.0, size.y - region.position.y)
	var thumbnail := AtlasTexture.new()
	thumbnail.atlas = source
	thumbnail.region = region
	return thumbnail

# ---- 单一真源读取助手：优先 GameState（并行写入安全 .get 回退），常量表仅作内置默认。 ----

func _fighter_playstyle(info: Dictionary) -> String:
	var uid := str(info.get("id", ""))
	var fallback := str(FIGHTER_PLAYSTYLES.get(uid, info.get("tag", "均衡 · 全能型")))
	return str(GameState.CHARACTERS.get(uid, {}).get("playstyle", fallback))

func _showcase_color(char_id: String, fallback: Color) -> Color:
	var data: Variant = GameState.CHARACTERS.get(char_id, {}).get("showcase_color")
	if data is Color:
		return data
	if data is String and String(data).is_valid_html_color():
		return Color(data)
	return SHOWCASE_COLORS.get(char_id, fallback)

func _stage_bgm_mood(sid: String) -> String:
	return str(GameState.STAGE_META.get(sid, {}).get("bgm_mood", STAGE_BGM_MOODS.get(sid, "")))

func _stage_short_tag(sid: String, fallback: String = "") -> String:
	var default_tag := str(STAGE_SHORT_TAGS.get(sid, fallback))
	return str(GameState.STAGE_META.get(sid, {}).get("short_tag", default_tag))

# ====================== 构建全部 UI ======================
func _build_ui() -> void:
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(root)
	ui_root = root

	_build_top_bar(root)
	_build_stage_plaque(root)
	_build_page_home(root)
	_build_page_roster(root)
	_build_page_lan(root)
	_build_guide(root)
	_refresh_stage_fmt_btns()

# PC 窗口安全区内缩恒为 0；移动端按屏幕安全区与窗口交集换算到画布逻辑坐标。
func _apply_safe_area() -> void:
	if ui_root == null:
		return
	_cancel_stage_drag()
	var window_size := DisplayServer.window_get_size()
	var safe_area := DisplayServer.get_display_safe_area()
	var inset_left := 0.0
	var inset_top := 0.0
	var inset_right := 0.0
	var inset_bottom := 0.0
	var is_mobile_platform := OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	if is_mobile_platform and get_viewport() == get_tree().root and window_size.x > 0 and window_size.y > 0 and safe_area.size.x > 0 and safe_area.size.y > 0:
		var win_rect := Rect2i(DisplayServer.window_get_position(), window_size)
		var visible_safe := safe_area.intersection(win_rect)
		if visible_safe.size.x > 0 and visible_safe.size.y > 0:
			var view_size := get_viewport().get_visible_rect().size
			if view_size.x > 0.0 and view_size.y > 0.0:
				var sx := view_size.x / float(window_size.x)
				var sy := view_size.y / float(window_size.y)
				inset_left = maxf(0.0, float(visible_safe.position.x - win_rect.position.x)) * sx
				inset_top = maxf(0.0, float(visible_safe.position.y - win_rect.position.y)) * sy
				inset_right = maxf(0.0, float(win_rect.end.x - visible_safe.end.x)) * sx
				inset_bottom = maxf(0.0, float(win_rect.end.y - visible_safe.end.y)) * sy
	ui_root.offset_left = inset_left
	ui_root.offset_top = inset_top
	ui_root.offset_right = -inset_right
	ui_root.offset_bottom = -inset_bottom
	for overlay: ColorRect in [guide_overlay, history_overlay]:
		if is_instance_valid(overlay) and overlay.get_child_count() > 0:
			_fit_modal(overlay.get_child(0) as Control)

func _fit_modal(card: Control) -> void:
	if not is_instance_valid(card) or not is_instance_valid(ui_root) or card.size.x <= 0.0 or card.size.y <= 0.0:
		return
	var available := (ui_root.size - Vector2(16, 16)).max(Vector2.ONE)
	var ratio := minf(1.0, minf(available.x / card.size.x, available.y / card.size.y))
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2.ONE * ratio

func _make_input_mode_capsule(node_name: String) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.90, 0.56))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.90, 0.56))
	btn.tooltip_text = "点击打开设置，切换「手机触控按键」"
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_button(btn, Color(0.05, 0.10, 0.18, 0.90), Color(0.10, 0.20, 0.30, 0.96), Color(0.45, 0.80, 0.95, 0.50), Color(0.65, 0.90, 1.0, 0.95), 20)
	for st_name in ["normal", "hover", "pressed", "focus"]:
		var sb := btn.get_theme_stylebox(st_name) as StyleBoxFlat
		if sb != null:
			sb.content_margin_left = 14
			sb.content_margin_right = 14
	btn.pressed.connect(_open_input_mode_settings)
	input_mode_buttons.append(btn)
	_refresh_input_mode_capsules()
	return btn

func _open_input_mode_settings() -> void:
	AudioManager.play("ui_click", -1.5)
	_cancel_stage_drag()
	_refresh_input_mode_capsules()
	if settings_panel != null and settings_panel.has_method("open_panel"):
		settings_panel.open_panel()

func _on_touch_mode_changed(_active: bool = false) -> void:
	_refresh_input_mode_capsules()
	# 两页已有纵向滚动区，触控时扩展热区，切回键鼠时恢复原高度。
	var touch := _is_touch_input_active()
	for page in [page_roster, page_lan]:
		if not is_instance_valid(page):
			continue
		for node in page.find_children("*", "Button", true, false):
			var btn := node as Button
			if not btn.has_meta("desktop_height"):
				btn.set_meta("desktop_height", btn.custom_minimum_size.y)
			var height := float(btn.get_meta("desktop_height"))
			btn.custom_minimum_size.y = maxf(40.0, height) if touch else height
	if is_instance_valid(guide_close):
		guide_close.custom_minimum_size.y = 44 if touch else 0
		guide_close.text = _modal_close_text()
	if is_instance_valid(history_close):
		history_close.custom_minimum_size.y = 44 if touch else 34
		history_close.text = _modal_close_text()

func _modal_close_text() -> String:
	return "关闭" if GameState.is_touch_controls_active() else "关闭   Esc"

func _is_touch_input_active() -> bool:
	if GameState.has_method("is_touch_controls_active"):
		return bool(GameState.call("is_touch_controls_active"))
	var mode_value = GameState.get("touch_control_mode")
	return mode_value != null and int(mode_value) == 1

func _refresh_input_mode_capsules() -> void:
	var touch_active := _is_touch_input_active()
	for btn in input_mode_buttons:
		if not is_instance_valid(btn):
			continue
		btn.text = "输入：手机触控模式" if touch_active else "输入：键鼠模式（设置可开触控）"
		btn.add_theme_color_override("font_color", Color("#93f0c2") if touch_active else Color("#a9e4ff"))

func _build_top_bar(root: Control) -> void:
	top_bar = HBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_bar.offset_left = 44; top_bar.offset_top = 24; top_bar.offset_right = 640; top_bar.offset_bottom = 66
	top_bar.add_theme_constant_override("separation", 12)
	root.add_child(top_bar)

	back_btn = Button.new()
	back_btn.text = "← 返回主页"
	back_btn.custom_minimum_size = Vector2(118, 40)
	back_btn.add_theme_font_size_override("font_size", 14)
	back_btn.add_theme_color_override("font_color", Color(0.94, 0.90, 0.80))
	_style_button(back_btn, Color(0.05, 0.07, 0.14, 0.82), Color(0.14, 0.12, 0.08, 0.92), Color(0.88, 0.72, 0.34, 0.55), Color(1.0, 0.84, 0.38, 0.95), 6)
	back_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		_switch_page(Page.HOME)
	)
	top_bar.add_child(back_btn)

	page_badge_panel = PanelContainer.new()
	page_badge_panel.add_theme_stylebox_override("panel", _style_box(Color(0.05, 0.07, 0.14, 0.76), Color(0.92, 0.76, 0.34, 0.65), 1, 6, 3))
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 14); mg.add_theme_constant_override("margin_right", 14)
	mg.add_theme_constant_override("margin_top", 6); mg.add_theme_constant_override("margin_bottom", 6)
	page_badge_panel.add_child(mg)
	page_badge_label = Label.new()
	page_badge_label.add_theme_font_size_override("font_size", 14)
	page_badge_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.50))
	mg.add_child(page_badge_label)
	top_bar.add_child(page_badge_panel)

	bgm_btn = Button.new()
	bgm_btn.name = "BgmToggleButton"
	bgm_btn.text = "♪ BGM 开"
	bgm_btn.custom_minimum_size = Vector2(108, 40)
	bgm_btn.add_theme_font_size_override("font_size", 13)
	_style_button(bgm_btn, Color(0.05, 0.07, 0.14, 0.82), Color(0.14, 0.12, 0.08, 0.92), Color(0.88, 0.72, 0.34, 0.55), Color(1.0, 0.84, 0.38, 0.95), 6)
	bgm_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		AudioManager.toggle_bgm_mute()
		_refresh_bgm_button()
		if settings_panel != null:
			settings_panel.sync_bgm_from_audio(true)
	)
	top_bar.add_child(bgm_btn)

	settings_btn = Button.new()
	settings_btn.name = "SettingsButton"
	settings_btn.text = "设置"
	settings_btn.custom_minimum_size = Vector2(66, 40)
	settings_btn.add_theme_font_size_override("font_size", 13)
	settings_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.56))
	_style_button(settings_btn, Color(0.05, 0.07, 0.14, 0.82), Color(0.14, 0.12, 0.08, 0.92), Color(0.88, 0.72, 0.34, 0.55), Color(1.0, 0.84, 0.38, 0.95), 6)
	settings_btn.pressed.connect(func():
		AudioManager.play("ui_click", -1.5)
		if settings_panel != null:
			settings_panel.open_panel()
	)
	top_bar.add_child(settings_btn)
	guide_btn = Button.new()
	guide_btn.name = "GuideButton"
	guide_btn.text = "操作说明"
	guide_btn.custom_minimum_size = Vector2(88, 40)
	guide_btn.add_theme_font_size_override("font_size", 14)
	guide_btn.add_theme_color_override("font_color", Color("#aeeaff"))
	_style_button(guide_btn, Color("#102039"), Color("#173a56"), Color("#417491"), Color("#86dcff"), 6)
	guide_btn.pressed.connect(_toggle_guide)
	top_bar.add_child(guide_btn)
	history_btn = _history_button(top_bar, "战绩", 66, _open_history)
	history_btn.name = "HistoryButton"
	history_btn.custom_minimum_size.y = 40

func _history_button(parent: Control, caption: String, width: int, callback: Callable = Callable(), radius: int = 6) -> Button:
	var btn := Button.new()
	btn.text = caption
	btn.custom_minimum_size = Vector2(width, 34)
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color("#ffdf98"))
	_style_button(btn, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), radius)
	if callback.is_valid():
		btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn

func _close_history() -> void:
	if not is_instance_valid(history_overlay):
		return
	AudioManager.play("ui_click", -1.5)
	history_overlay.hide()
	history_overlay.queue_free()
	history_overlay = null
	history_close = null
	if is_instance_valid(history_btn) and history_btn.is_visible_in_tree():
		history_btn.grab_focus()

func _open_history() -> void:
	if is_instance_valid(history_overlay) or guide_overlay.visible or keybind_panel.visible or settings_panel.visible:
		return
	_cancel_stage_drag()
	AudioManager.play("ui_click", -1.5)
	history_overlay = ColorRect.new()
	history_overlay.name = "HistoryOverlay"
	history_overlay.color = Color("#030611cc")
	history_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	top_bar.get_parent().add_child(history_overlay)
	history_overlay.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_close_history()
	)
	var card := PanelContainer.new()
	history_overlay.add_child(card)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.resized.connect(_fit_modal.bind(card))
	var available := ui_root.size - Vector2(48, 44)
	card.custom_minimum_size = available.clamp(Vector2.ZERO, Vector2(960, 648))
	var frame := _style_box(Color("#101420"), Color("#ac8549"), 1, 16)
	frame.set_content_margin_all(18)
	card.add_theme_stylebox_override("panel", frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	card.add_child(body)
	var gold := Color("#ffdb83")
	var muted := Color("#adb7ca")
	var header := HBoxContainer.new()
	body.add_child(header)
	var stats := HistoryStore.get_career_summary()
	var title := "历史战绩 · 生涯统计"
	if stats.win_streak >= 2:
		title += " · %d连胜" % stats.win_streak
	var s_plus := int(stats.rank_counts.get("S+", 0))
	if s_plus > 0:
		title += " · S+×%d" % s_plus
	_guide_label(header, title, 24, gold).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	history_close = _history_button(header, _modal_close_text(), 108, _close_history)
	history_close.custom_minimum_size.y = 44 if _is_touch_input_active() else 34
	var summary := HBoxContainer.new()
	summary.add_theme_constant_override("separation", 10)
	body.add_child(summary)
	var titles := ["总场次", "胜场", "胜率", "最高连击", "单局最高伤害"]
	var values := [str(stats.total), str(stats.wins), "%.1f%%" % stats.win_rate, str(stats.best_combo), "%d" % roundi(stats.best_damage)]
	for i in titles.size():
		var tile := PanelContainer.new()
		tile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var style := _style_box(Color("#201f24"), Color("#59482f"), 1, 8)
		style.set_content_margin_all(6)
		tile.add_theme_stylebox_override("panel", style)
		summary.add_child(tile)
		var column := VBoxContainer.new()
		tile.add_child(column)
		_guide_label(column, titles[i], 14, muted).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_guide_label(column, values[i], 23, gold).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	var entries := HistoryStore.load_entries()
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 8)
	body.add_child(filters)
	var hint := _guide_label(filters, "", 15, muted)
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size.y = clampf(available.y - 300.0, 64.0, 320.0)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.focus_mode = Control.FOCUS_NONE
	body.add_child(scroll)
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	scroll.add_child(rows)
	for entry in entries:
		_history_row(rows, entry)
	var empty := _guide_label(rows, "暂无战绩", 18, muted)
	empty.custom_minimum_size.y = scroll.custom_minimum_size.y
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var group := ButtonGroup.new()
	var pills: Array[Button] = []
	for caption in ["全部", "1v1", "2v2", "4人"]:
		var pill := Button.new()
		pill.text = caption
		pill.custom_minimum_size = Vector2(62, 30)
		pill.toggle_mode = true
		pill.button_group = group
		pill.add_theme_font_size_override("font_size", 14)
		pill.add_theme_color_override("font_pressed_color", gold)
		_style_button(pill, Color("#191d29"), Color("#443421"), Color("#59482f"), gold, 15)
		pill.add_theme_stylebox_override("pressed", _style_box(Color("#504021"), gold, 2, 15))
		pill.add_theme_stylebox_override("hover_pressed", pill.get_theme_stylebox("pressed"))
		var focus := _style_box(Color.TRANSPARENT, gold, 1, 15)
		pill.add_theme_stylebox_override("focus", focus)
		filters.add_child(pill)
		pills.append(pill)
	var refresh := func(selected: BaseButton):
		var mode := (selected as Button).text
		var count := 0
		var wins := 0
		var damage := 0.0
		for i in entries.size():
			var tag := str(entries[i].format_label)
			var matches := mode == "全部" or mode == tag or (mode == "4人" and tag == "4P")
			rows.get_child(i).visible = matches and count < 10
			if matches:
				count += 1
				wins += int(entries[i].result == "胜")
				damage += float(entries[i].damage_dealt)
		empty.visible = count == 0
		hint.text = "最近对局  ·  本地保留 20 场  ·  匹配 %d 场 · 展示 %d 场" % [count, mini(count, 10)]
		if count > 0:
			hint.text += " · 筛选胜率 %d%% · 均伤 %d" % [roundi(100.0 * wins / count), roundi(damage / count)]
		scroll.scroll_vertical = 0
		rows.create_tween().tween_property(rows, "modulate:a", 1.0, 0.12).from(0.65)
	group.pressed.connect(refresh)
	var initial := pills[0]
	initial.set_pressed_no_signal(true)
	refresh.call(initial)

	var footer := HBoxContainer.new()
	body.add_child(footer)
	var notice := _guide_label(footer, "", 14, gold)
	notice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var copy := _history_button(footer, "复制战绩", 112)
	copy.disabled = DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	var copy_timer := Timer.new()
	copy_timer.one_shot = true
	copy.add_child(copy_timer)
	copy_timer.timeout.connect(func(): copy.text = "复制战绩")
	copy.pressed.connect(func():
		if copy.disabled:
			return
		var summary_text := HistoryStore.format_share_summary()
		DisplayServer.clipboard_set(summary_text)
		copy.text = "已复制 ✓" if DisplayServer.clipboard_get() == summary_text else "复制失败"
		copy_timer.start(1.6)
	)
	var clear := _history_button(footer, "清空战绩", 112, _request_clear_history.bind(notice))
	clear.disabled = stats.total == 0
	var controls: Array[Button] = [history_close]
	controls.append_array(pills)
	if not copy.disabled:
		controls.append(copy)
	if not clear.disabled:
		controls.append(clear)
	for i in controls.size():
		var btn := controls[i]
		btn.focus_next = btn.get_path_to(controls[(i + 1) % controls.size()])
		btn.focus_previous = btn.get_path_to(controls[i - 1])
		btn.focus_neighbor_left = btn.focus_previous
		btn.focus_neighbor_right = btn.focus_next
		btn.focus_neighbor_top = btn.focus_previous
		btn.focus_neighbor_bottom = btn.focus_next
	history_close.grab_focus()

func _request_clear_history(notice: Label) -> void:
	if notice.text.is_empty():
		notice.text = "再次点击「清空战绩」将删除全部记录和生涯统计。"
		return
	if HistoryStore.clear_history() != OK:
		notice.text = "清空失败，请检查本地存储后重试。"
		return
	_close_history()
	_open_history()

func _history_row(rows: Control, entry: Dictionary) -> void:
	var tint: Color = {"胜": Color("#81e4bc"), "负": Color("#ff958d"), "平": Color("#ffdb83")}[entry.result]
	var panel := PanelContainer.new()
	var style := _style_box(Color("#192032"), tint, 0, 6, 3)
	style.set_content_margin_all(10)
	panel.add_theme_stylebox_override("panel", style)
	rows.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	var ink := Color("#e8edf8")
	var muted := Color("#abb9d0")
	var result_col := VBoxContainer.new()
	result_col.add_theme_constant_override("separation", 2)
	result_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(result_col)
	var result_label := _guide_label(result_col, entry.result, 18, tint)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var raw_rank: Variant = entry.get("rank", "")
	var rank: String = raw_rank if raw_rank is String else ""
	var rank_colors := {
		"S+": Color("#FFD15C"),
		"S": Color("#F2A93B"),
		"A": Color("#4FE6F2"),
		"B": Color("#A7C4E4"),
	}
	if rank_colors.has(rank):
		var rank_col: Color = rank_colors[rank]
		var badge := PanelContainer.new()
		badge.name = "RankBadge"
		badge.custom_minimum_size = Vector2(38, 26)
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.tooltip_text = "本场评级 " + rank
		badge.set_meta("rank", rank)
		var badge_style := _style_box(Color("#192032").lerp(rank_col, 0.16), rank_col, 1, 6)
		badge_style.content_margin_left = 6.0
		badge_style.content_margin_right = 6.0
		badge_style.content_margin_top = 1.0
		badge_style.content_margin_bottom = 1.0
		badge.add_theme_stylebox_override("panel", badge_style)
		result_col.add_child(badge)
		var badge_label := Label.new()
		badge_label.name = "RankBadgeLabel"
		badge_label.text = rank
		badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge_label.add_theme_font_size_override("font_size", 14)
		badge_label.add_theme_color_override("font_color", rank_col)
		badge.add_child(badge_label)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var duel := _guide_label(info, "%s   VS   %s" % [entry.player_char, entry.enemy_char], 16, ink)
	var raw_rule_tag: Variant = entry.get("rule_tag", "")
	var rule_tag: String = raw_rule_tag.strip_edges() if raw_rule_tag is String else ""
	var stage_part := str(entry.get("stage_name", ""))
	if not rule_tag.is_empty():
		stage_part += " [%s]" % rule_tag
	var detail_text := "%s  ·  %s  ·  %s  ·  %s" % [
		str(entry.get("time_str", "")), stage_part, str(entry.get("format_label", "")), str(entry.get("diff_name", ""))
	]
	var detail := _guide_label(info, detail_text, 13, muted)
	duel.tooltip_text = duel.text
	detail.tooltip_text = detail_text
	for label in [duel, detail]:
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.clip_text = true
		label.max_lines_visible = 1
	var stats_col := VBoxContainer.new()
	stats_col.add_theme_constant_override("separation", 0)
	stats_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(stats_col)
	var seconds := int(entry.get("duration_sec", 0))
	_guide_label(stats_col, "%02d:%02d  ·  连击 %d" % [floori(seconds / 60.0), seconds % 60, int(entry.get("max_combo", 0))], 13, ink)
	_guide_label(stats_col, "伤害 %d  ·  领域 %d" % [roundi(float(entry.get("damage_dealt", 0.0))), int(entry.get("domains", 0))], 13, ink)

	var practice := _history_button(row, "练招", 56, _train_from_history.bind(entry), 22)
	practice.custom_minimum_size.y = 30
	practice.size_flags_vertical = Control.SIZE_SHRINK_CENTER

func _history_char_id(names: String, fallback: String) -> String:
	# 多人战绩用顿号分隔，单挑训练取首个可识别的对手。
	for display_name in names.split("、", false):
		for cid in GameState.CHAR_ORDER:
			var info := GameState.get_char(cid)
			if display_name.strip_edges() in [cid, info.name, info.short]:
				return cid
	return fallback

func _train_from_history(entry: Dictionary) -> void:
	_close_history()
	NetworkManager.close_connection()
	GameState.mode = GameState.GameMode.TRAINING
	GameState.match_format = GameState.MatchFormat.DUEL_1V1
	GameState.local_char_id = _history_char_id(entry.player_char, "whale")
	GameState.remote_char_id = _history_char_id(entry.enemy_char, "chatgpt")
	var stages := GameState.get_stage_order()
	GameState.selected_stage_id = stages[0]
	for sid in stages:
		if entry.stage_name in [sid, GameState.STAGE_META[sid].name]:
			GameState.selected_stage_id = sid
			break
	GameState.set_best_of(1)
	GameState.reset_round_scores()
	_launch_arena()

func _toggle_guide() -> void:
	if is_instance_valid(history_overlay) or keybind_panel.visible or settings_panel.visible:
		return
	AudioManager.play("ui_click", -1.5)
	_cancel_stage_drag()
	guide_overlay.visible = not guide_overlay.visible
	if guide_overlay.visible:
		guide_close.text = _modal_close_text()
		guide_close.grab_focus()
	else:
		guide_btn.grab_focus()

func _guide_label(parent: Control, caption: String, font_size: int, tint: Color) -> Label:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", tint)
	parent.add_child(label)
	return label

func _build_guide(root: Control) -> void:
	guide_overlay = ColorRect.new()
	guide_overlay.name = "GuideOverlay"
	guide_overlay.color = Color("#020615bc")
	guide_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide_overlay.hide()
	root.add_child(guide_overlay)
	guide_overlay.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_toggle_guide()
	)
	var card := PanelContainer.new()
	guide_overlay.add_child(card)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BOTH
	card.resized.connect(_fit_modal.bind(card))
	var frame := _style_box(Color("#0b1428"), Color("#487e9e"), 1, 16)
	frame.set_content_margin_all(20)
	card.add_theme_stylebox_override("panel", frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	card.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var gold := Color("#ffdb83")
	var ink := Color("#e5efff")
	var cyan := Color("#8edfff")
	_guide_label(header, "操作说明", 22, gold).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_close = Button.new()
	guide_close.text = _modal_close_text()
	guide_close.custom_minimum_size = Vector2(108, 44 if _is_touch_input_active() else 0)
	_style_button(guide_close, Color("#142540"), Color("#214060"), Color("#417491"), cyan)
	guide_close.pressed.connect(_toggle_guide)
	header.add_child(guide_close)
	for direction in ["next", "previous", "neighbor_left", "neighbor_right", "neighbor_top", "neighbor_bottom"]:
		guide_close.set("focus_" + direction, NodePath("."))

	_guide_label(body, "键位速查    ·    WASD 移动     空格 跳跃     Shift 闪避     F1 战斗速查", 17, cyan)
	var keys := GridContainer.new()
	keys.columns = 7
	keys.add_theme_constant_override("h_separation", 8)
	body.add_child(keys)
	for row in [
		["预设", "普攻", "技能 1", "技能 2", "技能 3", "领域", "切换锁定"],
		["小键盘", "4", "5", "7", "6", "8", "9"],
		["笔记本", "J", "Q", "E", "R", "F", "Tab"],
	]:
		for i in range(row.size()):
			var cell := _guide_label(keys, row[i], 16, gold if i == 0 else ink)
			cell.custom_minimum_size.x = 90
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(HSeparator.new())
	_guide_label(body, "4 人局域网    ·    三步开战", 18, cyan)
	_guide_label(body, "1    连接同一 WiFi，进入「局域网联机」。房主点「创建房间」。\n2    房主选 2v2 或 4 人混战。其他玩家在列表中点房间加入。\n3    各自选好角色，房主点「开始联机对战」。空位由 AI 补齐。", 15, ink)
	body.add_child(HSeparator.new())
	_guide_label(body, "对战与训练", 18, cyan)
	_guide_label(body, "三局两胜 Bo3　先赢两局获胜。\n训练场　　　 实时 DPS / 零 CD / 木桩 3 模式\n极限闪避 (+18 MP / +10 能量)　看准命中前一刻按 Shift。\n弹道对拼　　 迎着来弹发射，让双方弹道相撞。\n蹬墙跳　　　 攀墙时按空格反跳，离墙后还能再跳一次。\n散热核爆炸　 把对手引到核心旁，拉开距离再打破核心，小心误伤队友。\n双领域对顶　 对手开领域后跟着展开领域，抢在 5 秒内打出伤害，推进分界线。", 15, ink)


func _refresh_bgm_button() -> void:
	if bgm_btn == null:
		return
	var muted := AudioManager.bgm_muted
	bgm_btn.text = "♪ 静音" if muted else "♪ BGM 开"
	bgm_btn.add_theme_color_override("font_color", Color(0.72, 0.78, 0.88) if muted else Color(1.0, 0.90, 0.56))

func _on_glow_changed(enabled: bool) -> void:
	if world_env != null and world_env.environment != null:
		world_env.environment.glow_enabled = enabled

func _build_stage_plaque(root: Control) -> void:
	var plaque := PanelContainer.new()
	stage_plaque = plaque
	plaque.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	plaque.offset_left = -430; plaque.offset_right = -36; plaque.offset_top = -140; plaque.offset_bottom = -28
	plaque.add_theme_stylebox_override("panel", _style_box(Color(0.04, 0.05, 0.12, 0.72), Color(0.92, 0.76, 0.34, 0.45), 1, 10))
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
	_style_button(pose_btn, Color(0.14, 0.11, 0.04, 0.86), Color(0.26, 0.20, 0.06, 0.96), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.88, 0.45, 1.0), 6)
	pose_btn.pressed.connect(_on_stage_action_pressed)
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

# -------------------- PAGE 0: 极简导航主页 --------------------
func _build_page_home(root: Control) -> void:
	var compact_home := get_viewport().get_visible_rect().size.y < 777
	page_home = Control.new()
	page_home.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_home.offset_left = 54; page_home.offset_top = 74; page_home.offset_right = 474; page_home.offset_bottom = -34
	page_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(page_home)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.scroll_deadzone = 8
	page_home.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 12 if compact_home else 14)
	scroll.add_child(vb)

	# 标题区（留白玄墨，无厚重底框）
	var t_box := VBoxContainer.new()
	t_box.add_theme_constant_override("separation", 4)
	var title := Label.new()
	title.text = "AI 拟人乱斗"
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.12, 0.90))
	title.add_theme_constant_override("outline_size", 5)
	title.add_theme_color_override("font_shadow_color", Color(0.02, 0.04, 0.12, 0.85))
	title.add_theme_constant_override("shadow_offset_y", 4)
	t_box.add_child(title)

	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 10)
	var gold_line := ColorRect.new()
	gold_line.custom_minimum_size = Vector2(36, 3)
	gold_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gold_line.color = Color(0.95, 0.78, 0.34)
	sub_row.add_child(gold_line)
	var sub := Label.new()
	sub.text = "AI 咒术回战 · %s" % GameState.APP_VERSION
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	sub.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.08, 0.92))
	sub.add_theme_constant_override("outline_size", 4)
	sub_row.add_child(sub)
	t_box.add_child(sub_row)

	var slogan := Label.new()
	slogan.text = "%d 立体舞台 · 攀岩破掩体 · 2v2/4人混战 · 局域网联机" % GameState.STAGE_META.size()
	slogan.add_theme_font_size_override("font_size", 13)
	slogan.add_theme_color_override("font_color", Color(0.82, 0.92, 1.0))
	slogan.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.12, 0.88))
	slogan.add_theme_constant_override("outline_size", 3)
	t_box.add_child(slogan)
	vb.add_child(t_box)

	var gap := Control.new(); gap.custom_minimum_size = Vector2(0, 14); vb.add_child(gap)

	# 4 张精品斜切风格导航卡片
	vb.add_child(_make_nav_card("单人对战", "选择角色 / 挑战对手与七档难度 AI", Color(0.95, 0.78, 0.34), true, func():
		roster_mode = GameState.GameMode.VS_AI
		_refresh_roster_mode_ui()
		_switch_page(Page.ROSTER)
	))
	vb.add_child(_make_nav_card("训练场", "无限能量 · 自由连段与领域演练", Color(0.30, 0.84, 1.0), false, func():
		roster_mode = GameState.GameMode.TRAINING
		_refresh_roster_mode_ui()
		_switch_page(Page.ROSTER)
	))
	vb.add_child(_make_nav_card("局域网联机", "同 WiFi / 热点 · 建房、发现与直连", Color(0.38, 0.92, 0.66), false, func():
		_switch_page(Page.LAN)
	))
	vb.add_child(_make_nav_card("键位设置", "小键盘默认 · 键鼠全自定义自动保存", Color(0.76, 0.64, 1.0), false, func():
		if keybind_panel:
			keybind_panel.open_panel()
	))

	var home_tool_row := HBoxContainer.new()
	home_tool_row.add_theme_constant_override("separation", 10)
	vb.add_child(home_tool_row)
	var quit_btn := Button.new()
	quit_btn.text = "退出游戏"
	quit_btn.custom_minimum_size = Vector2(126, 40)
	quit_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit_btn.add_theme_font_size_override("font_size", 14)
	quit_btn.add_theme_color_override("font_color", Color(0.80, 0.84, 0.92))
	_style_button(quit_btn, Color(0.05, 0.06, 0.12, 0.55), Color(0.24, 0.08, 0.10, 0.85), Color(0.42, 0.48, 0.62, 0.40), Color(1.0, 0.42, 0.42, 0.85), 6)
	quit_btn.pressed.connect(func(): get_tree().quit())
	home_tool_row.add_child(quit_btn)
	var home_input_capsule := _make_input_mode_capsule("HomeInputModeCapsule")
	home_input_capsule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_tool_row.add_child(home_input_capsule)

	var sp := Control.new(); sp.size_flags_vertical = Control.SIZE_EXPAND_FILL; vb.add_child(sp)

	# 底部当前出战速览胶囊
	var cur_card := PanelContainer.new()
	cur_card.add_theme_stylebox_override("panel", _style_box(Color(0.04, 0.06, 0.13, 0.78), Color(0.95, 0.78, 0.34, 0.42), 1, 10, 3))
	var cmg := MarginContainer.new()
	cmg.add_theme_constant_override("margin_left", 10); cmg.add_theme_constant_override("margin_right", 14)
	cmg.add_theme_constant_override("margin_top", 8); cmg.add_theme_constant_override("margin_bottom", 8)
	cur_card.add_child(cmg)
	var chb := HBoxContainer.new()
	chb.add_theme_constant_override("separation", 12)
	cmg.add_child(chb)
	home_cur_portrait = TextureRect.new()
	home_cur_portrait.custom_minimum_size = Vector2(46, 46)
	home_cur_portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	home_cur_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	home_cur_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	chb.add_child(home_cur_portrait)
	home_cur_label = Label.new()
	home_cur_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_cur_label.add_theme_font_size_override("font_size", 14)
	home_cur_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	chb.add_child(home_cur_label)
	var quick_btn := Button.new()
	quick_btn.text = "速战"
	quick_btn.custom_minimum_size = Vector2(72, 40)
	quick_btn.add_theme_font_size_override("font_size", 14)
	quick_btn.add_theme_color_override("font_color", Color(0.10, 0.07, 0.01))
	_style_button(quick_btn, Color(0.95, 0.78, 0.32, 0.95), Color(1.0, 0.88, 0.46, 1.0), Color(1.0, 0.92, 0.62, 0.9), Color(1.0, 0.98, 0.85, 1.0), 6)
	quick_btn.pressed.connect(func():
		roster_mode = GameState.GameMode.VS_AI
		_start_roster_match()
	)
	chb.add_child(quick_btn)
	vb.add_child(cur_card)

func _make_nav_card(title_txt: String, desc_txt: String, accent: Color, primary: bool, on_click: Callable) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 74 if primary else 66)
	btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var bg := Color(0.10, 0.09, 0.06, 0.84) if primary else Color(0.05, 0.07, 0.14, 0.78)
	var hbg := Color(0.18, 0.15, 0.06, 0.94) if primary else Color(0.09, 0.12, 0.22, 0.92)
	_style_button(btn, bg, hbg, Color(accent.r, accent.g, accent.b, 0.55 if primary else 0.36), Color(accent.r, accent.g, accent.b, 0.98), 8, 5)

	var mg := MarginContainer.new()
	mg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mg.add_theme_constant_override("margin_left", 20); mg.add_theme_constant_override("margin_right", 16)
	mg.add_theme_constant_override("margin_top", 10); mg.add_theme_constant_override("margin_bottom", 10)
	btn.add_child(mg)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 2)
	mg.add_child(vb)

	var tl := Label.new()
	tl.text = title_txt
	tl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl.add_theme_font_size_override("font_size", 22 if primary else 19)
	tl.add_theme_color_override("font_color", Color(1.0, 0.90, 0.54) if primary else Color(0.95, 0.97, 1.0))
	vb.add_child(tl)

	var dl := Label.new()
	dl.text = desc_txt
	dl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dl.add_theme_font_size_override("font_size", 12)
	dl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94, 0.88))
	vb.add_child(dl)

	btn.pressed.connect(func():
		AudioManager.play("ui_click")
		on_click.call()
	)
	return btn

# -------------------- PAGE 1: 独立选人 · 技能 · 难度 --------------------
# 五字场地名按 12 px 排版，左右各留 6 px，两页共用同一行宽下限。
func _make_stage_button(sid: String, height: int) -> Button:
	var btn := Button.new()
	var stage: Dictionary = GameState.STAGE_META.get(sid, {})
	btn.text = stage.get("name", sid)
	btn.tooltip_text = "%s · %s\n♪ 专属配乐：%s" % [btn.text, stage.get("tag", ""), _stage_bgm_mood(sid)]
	btn.custom_minimum_size = Vector2(72, height)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_font_size_override("font_size", 12)
	return btn

# 并行接入期间通过 Object.get/set 安全访问 GameState 新字段，缺字段时回退默认值。
func _get_domain_barrier_mode() -> int:
	var v = GameState.get("domain_barrier_mode")
	return clampi(int(v), 0, 1) if v != null else 0

func _get_arena_scale_mode() -> int:
	var v = GameState.get("arena_scale_mode")
	return clampi(int(v), 0, 1) if v != null else 0

func _lan_config_locked() -> bool:
	return current_page == Page.LAN and NetworkManager.peer != null and not NetworkManager.is_hosting

func _set_domain_barrier_mode(value: int) -> void:
	if _lan_config_locked():
		return
	AudioManager.play("ui_click", -2.0)
	GameState.set("domain_barrier_mode", clampi(value, 0, 1))
	_refresh_domain_scale_btns()

func _set_arena_scale_mode(value: int) -> void:
	if _lan_config_locked():
		return
	AudioManager.play("ui_click", -2.0)
	GameState.set("arena_scale_mode", clampi(value, 0, 1))
	_refresh_domain_scale_btns()

func _build_domain_scale_switches(row_height: int = 28) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var d_lbl := Label.new()
	d_lbl.text = "领域"
	d_lbl.add_theme_font_size_override("font_size", 12)
	d_lbl.add_theme_color_override("font_color", Color("#e6c77a"))
	row.add_child(d_lbl)

	var domain_specs := [
		{"value": 0, "text": "封闭结界", "btn_name": "DomainClosedBtn", "tip": "半径约 17.5m，困住圈内敌方，圈外敌方不会被拉入。"},
		{"value": 1, "text": "开放领域", "btn_name": "DomainOpenBtn", "tip": "半径约 25.5m，无结界壁，双方可自由出入。"},
	]
	for spec in domain_specs:
		var btn := Button.new()
		btn.name = str(spec["btn_name"])
		btn.text = str(spec["text"])
		btn.tooltip_text = str(spec["tip"])
		btn.custom_minimum_size = Vector2(68, row_height)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 12)
		btn.set_meta("mode_value", int(spec["value"]))
		btn.set_meta("base_tip", str(spec["tip"]))
		btn.pressed.connect(_set_domain_barrier_mode.bind(int(spec["value"])))
		row.add_child(btn)
		domain_mode_btns.append(btn)

	var group_gap := Control.new()
	group_gap.custom_minimum_size = Vector2(8, 0)
	group_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(group_gap)

	var s_lbl := Label.new()
	s_lbl.text = "场地面积"
	s_lbl.add_theme_font_size_override("font_size", 12)
	s_lbl.add_theme_color_override("font_color", Color("#e6c77a"))
	row.add_child(s_lbl)

	var scale_specs := [
		{"value": 0, "text": "标准 1×", "btn_name": "ScaleStandardBtn", "tip": "标准 1×：场地半径 25.5m。领域以施法者展开时的位置为中心。"},
		{"value": 1, "text": "超大 4.5×", "btn_name": "ScaleLargeBtn", "tip": "超大 4.5×：场地半径 53m，面积约为标准场的 4.5 倍，领域半径不变。"},
	]
	for s_spec in scale_specs:
		var sbtn := Button.new()
		sbtn.name = str(s_spec["btn_name"])
		sbtn.text = str(s_spec["text"])
		sbtn.tooltip_text = str(s_spec["tip"])
		sbtn.custom_minimum_size = Vector2(72, row_height)
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.add_theme_font_size_override("font_size", 12)
		sbtn.set_meta("mode_value", int(s_spec["value"]))
		sbtn.set_meta("base_tip", str(s_spec["tip"]))
		sbtn.pressed.connect(_set_arena_scale_mode.bind(int(s_spec["value"])))
		row.add_child(sbtn)
		arena_scale_btns.append(sbtn)
	return row

func _style_domain_capsule(btn: Button, selected: bool) -> void:
	var radius := maxi(8, int(btn.custom_minimum_size.y * 0.5))
	if selected:
		_style_button(btn, Color(0.40, 0.30, 0.12, 0.98), Color(0.50, 0.38, 0.16, 1.0), Color(0.98, 0.80, 0.38, 1.0), Color(1.0, 0.90, 0.58, 1.0), radius)
		btn.add_theme_color_override("font_color", Color("#ffe7ad"))
	else:
		_style_button(btn, Color(0.12, 0.10, 0.07, 0.94), Color(0.22, 0.17, 0.09, 0.98), Color(0.50, 0.39, 0.20, 0.88), Color(0.88, 0.70, 0.34, 0.96), radius)
		btn.add_theme_color_override("font_color", Color(0.80, 0.73, 0.58))

func _refresh_domain_scale_btns() -> void:
	var d_mode := _get_domain_barrier_mode()
	for b in domain_mode_btns:
		if is_instance_valid(b):
			_style_domain_capsule(b, int(b.get_meta("mode_value", 0)) == d_mode)
	var s_mode := _get_arena_scale_mode()
	for b2 in arena_scale_btns:
		if is_instance_valid(b2):
			_style_domain_capsule(b2, int(b2.get_meta("mode_value", 0)) == s_mode)
	_update_domain_scale_hint()

func _domain_scale_combo_info() -> Dictionary:
	var d_mode := _get_domain_barrier_mode()
	var s_mode := _get_arena_scale_mode()
	var d_name := "封闭结界" if d_mode == 0 else "开放领域"
	var d_radius := GameState.get_domain_radius(d_mode)
	var s_name := "标准 1×" if s_mode == 0 else "超大 4.5×"
	var meaning := "困住圈内敌方" if d_mode == 0 else "双方可自由出入"
	var tip := "领域固定在施法点，场地变大时领域半径不变。"
	var tint := Color("#f0d286") if d_mode == 0 else Color("#93e5c5")
	if s_mode == 1:
		tip += "领域面积约为超大场的 1/9。" if d_mode == 0 else "领域面积约为超大场的 1/4。"
	return {
		"head": "%s %.1fm · %s" % [d_name, d_radius, s_name],
		"meaning": meaning,
		"tip": tip,
		"tint": tint,
	}

func _update_domain_scale_hint() -> void:
	var info := _domain_scale_combo_info()
	var full_line := "%s · %s · 领域以施法者为中心展开" % [info["head"], info["meaning"]]
	for group in [domain_mode_btns, arena_scale_btns]:
		for b in group:
			if is_instance_valid(b) and b.has_meta("base_tip"):
				b.tooltip_text = "%s\n当前组合：%s → %s\n%s" % [str(b.get_meta("base_tip")), info["head"], info["meaning"], info["tip"]]
	if roster_stage_desc_label != null:
		var tag := _stage_short_tag(GameState.selected_stage_id)
		roster_stage_desc_label.text = full_line + (" │ " + tag if tag != "" else "")
		var stage_desc := str(roster_stage_desc_label.get_meta("stage_desc", ""))
		roster_stage_desc_label.tooltip_text = (stage_desc + "\n" if stage_desc != "" else "") + full_line + "\n" + str(info["tip"])
		roster_stage_desc_label.add_theme_color_override("font_color", info["tint"])
	if lan_domain_scale_hint != null:
		lan_domain_scale_hint.text = full_line
		lan_domain_scale_hint.tooltip_text = str(info["tip"])
		lan_domain_scale_hint.add_theme_color_override("font_color", info["tint"])

func _pick_other(ids: Array, current: String) -> String:
	var choices := ids.duplicate()
	choices.erase(current)
	return current if choices.is_empty() else choices.pick_random()

func _randomize_roster(pair: bool) -> void:
	AudioManager.play("ui_click", -2.0)
	if pair:
		GameState.local_char_id = _pick_other(GameState.CHAR_ORDER, GameState.local_char_id)
		GameState.remote_char_id = _pick_other(GameState.CHAR_ORDER, GameState.remote_char_id)
		NetworkManager.send_char_choice(GameState.local_char_id)
		_refresh_preview(GameState.local_char_id)
		_refresh_enemy_cards()
	GameState.selected_stage_id = _pick_other(GameState.get_stage_order(), GameState.selected_stage_id)
	NetworkManager.set_match_config(GameState.selected_stage_id, int(GameState.match_format))
	_refresh_stage_fmt_btns()

func _start_roster_match() -> void:
	AudioManager.play("ui_click")
	GameState.mode = roster_mode
	if roster_mode == GameState.GameMode.TRAINING or GameState.match_format == GameState.MatchFormat.FFA_4P:
		GameState.set_best_of(1)
	GameState.reset_round_scores()
	_launch_arena()

func _build_page_roster(root: Control) -> void:
	# 标准布局最小高度 669，加上顶部 80 和底部 28。
	var compact := get_viewport().get_visible_rect().size.y < 777
	page_roster = PanelContainer.new()
	page_roster.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_roster.offset_left = 44; page_roster.offset_top = 80; page_roster.offset_right = 620; page_roster.offset_bottom = -28
	page_roster.add_theme_stylebox_override("panel", _style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.95, 0.78, 0.34, 0.45), 1, 12, 4))
	root.add_child(page_roster)

	var mg := MarginContainer.new()
	# 左右边框分别占 4px 和 1px，留出完整的 534px 内容区。
	mg.add_theme_constant_override("margin_left", 18); mg.add_theme_constant_override("margin_right", 19)
	mg.add_theme_constant_override("margin_top", 8 if compact else 12)
	mg.add_theme_constant_override("margin_bottom", 8 if compact else 12)
	page_roster.add_child(mg)

	var roster_scroll := ScrollContainer.new()
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	roster_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mg.add_child(roster_scroll)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2 if compact else 4)
	roster_scroll.add_child(vb)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	var sec1 := Label.new()
	sec1.text = "选择出战角色"
	sec1.add_theme_font_size_override("font_size", 14)
	sec1.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	sec1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sec1)
	for pair in [true, false]:
		var roll := Button.new()
		roll.text = "随机配对" if pair else "随机场地"
		roll.tooltip_text = "更换出战角色、对手和场地，保留难度与赛制" if pair else "只更换场地，保留双方角色"
		roll.custom_minimum_size = Vector2(72, 20)
		roll.add_theme_font_size_override("font_size", 11)
		roll.add_theme_color_override("font_color", Color("#ffdf98"))
		_style_button(roll, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), 10)
		roll.pressed.connect(_randomize_roster.bind(pair))
		header.add_child(roll)

	# 4 张带真实立绘缩略图的角色选择卡
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 10)
	for cid in GameState.CHAR_ORDER:
		var card := _make_portrait_card(cid, 120, 88 if compact else 110, true, func():
			AudioManager.play("ui_click")
			GameState.local_char_id = cid
			NetworkManager.send_char_choice(cid)
			_refresh_preview(cid, false)
		)
		crow.add_child(card)
		roster_char_cards[cid] = card
	vb.add_child(crow)

	# 当前角色数据条
	var info_panel := PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", _style_box(Color(0.07, 0.10, 0.19, 0.76), Color(0.32, 0.48, 0.72, 0.38), 1, 8))
	var img := MarginContainer.new()
	img.add_theme_constant_override("margin_left", 14); img.add_theme_constant_override("margin_right", 14)
	img.add_theme_constant_override("margin_top", 5 if compact else 8)
	img.add_theme_constant_override("margin_bottom", 5 if compact else 8)
	info_panel.add_child(img)
	var ivb := VBoxContainer.new()
	ivb.add_theme_constant_override("separation", 4 if compact else 5)
	img.add_child(ivb)

	var name_r := HBoxContainer.new()
	name_r.add_theme_constant_override("separation", 12)
	roster_hero_name = Label.new()
	roster_hero_name.add_theme_font_size_override("font_size", 19)
	roster_hero_name.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	roster_hero_name.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_r.add_child(roster_hero_name)
	roster_hero_tag = Label.new()
	roster_hero_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_hero_tag.mouse_filter = Control.MOUSE_FILTER_PASS
	roster_hero_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	roster_hero_tag.add_theme_font_size_override("font_size", 12 if compact else 13)
	roster_hero_tag.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
	name_r.add_child(roster_hero_tag)
	roster_hero_record = Label.new()
	var pill := _style_box(Color("#30291f"), Color("#80683e"), 1, 10)
	pill.content_margin_left = 8
	pill.content_margin_right = 8
	roster_hero_record.add_theme_stylebox_override("normal", pill)
	roster_hero_record.add_theme_font_size_override("font_size", 11)
	roster_hero_record.add_theme_color_override("font_color", Color("#e1c486"))
	roster_hero_record.mouse_filter = Control.MOUSE_FILTER_PASS
	roster_hero_record.tooltip_text = "统计最近 %d 场记录中该角色的出战表现，平局计入场次。" % HistoryStore.LIMIT
	name_r.add_child(roster_hero_record)
	ivb.add_child(name_r)

	var stats_r := HBoxContainer.new()
	stats_r.add_theme_constant_override("separation", 18)
	var hp_pair := _make_stat_bar("生命", Color(0.28, 0.84, 1.0))
	roster_hp_bar = hp_pair["bar"]; roster_hp_val = hp_pair["val"]
	var sp_pair := _make_stat_bar("机动", Color(0.96, 0.78, 0.34))
	roster_spd_bar = sp_pair["bar"]; roster_spd_val = sp_pair["val"]
	stats_r.add_child(hp_pair["box"]); stats_r.add_child(sp_pair["box"])
	ivb.add_child(stats_r)
	vb.add_child(info_panel)

	# 交互式技能栏（点击可预览说明 + 联动右侧角色动作演示！）
	var s_hdr := Label.new()
	s_hdr.text = "当前角色技能一览     ·     点击技能预览动作"
	s_hdr.add_theme_font_size_override("font_size", 13)
	s_hdr.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(s_hdr)

	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 2)
	vb.add_child(card)
	for slot in ["attack", "Q", "E", "R", "F"]:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		if slot == "attack":
			card.add_child(row)
		else:
			var tb := Button.new()
			tb.custom_minimum_size.y = 20 if compact else 24
			var sl: String = slot
			tb.pressed.connect(func():
				AudioManager.play("ui_click", -2.0)
				roster_skill_slot = sl
				_refresh_roster_skills()
				trigger_showcase_clip("Domain_Pose" if sl == "F" else "Skill_" + sl)
			)
			card.add_child(tb)
			tb.add_child(row)
			row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			roster_skill_tabs[slot] = tb
		var cells: Array[Label] = []
		for width in [106, 74, 0, 124]:
			var cell := Label.new()
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.custom_minimum_size.x = width
			cell.add_theme_font_size_override("font_size", 12 if compact else 13)
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			if width == 0:
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.add_child(cell)
			cells.append(cell)
		roster_skill_rows[slot] = cells

	# 对手头像小卡选择器
	var e_hdr := Label.new()
	e_hdr.text = "选择对手"
	e_hdr.add_theme_font_size_override("font_size", 13)
	e_hdr.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(e_hdr)

	var erow := HBoxContainer.new()
	erow.add_theme_constant_override("separation", 8)
	for cid in GameState.CHAR_ORDER:
		var ec := _make_mini_avatar_btn(cid, func():
			AudioManager.play("ui_click", -2.0)
			GameState.remote_char_id = cid
			_refresh_enemy_cards()
		)
		erow.add_child(ec)
		roster_enemy_cards[cid] = ec
	vb.add_child(erow)

	# 难度分段开关（新手 | 标准 | 困难 | 炼狱 | 宗师 | 魔王 | 镜影）
	roster_diff_row = HBoxContainer.new()
	roster_diff_row.add_theme_constant_override("separation", 4)
	var d_lbl := Label.new()
	d_lbl.text = "AI 难度："
	d_lbl.add_theme_font_size_override("font_size", 12)
	d_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	roster_diff_row.add_child(d_lbl)
	for i in range(ROSTER_DIFF_NAMES.size()):
		var db := Button.new()
		db.text = ROSTER_DIFF_NAMES[i]
		db.custom_minimum_size = Vector2(0, 26 if compact else 28)
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		db.add_theme_font_size_override("font_size", 11)
		var di := i
		db.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			GameState.ai_difficulty = di
			_refresh_diff_btns()
		)
		roster_diff_row.add_child(db)
		roster_diff_btns[i] = db
	reset_habits = Button.new()
	reset_habits.text = "清空学习档案"
	reset_habits.add_theme_font_size_override("font_size", 11)
	reset_habits.visible = GameState.ai_difficulty == 6
	reset_habits.pressed.connect(func():
		var err := PlayerHabitTracker.reset_profile()
		if err == OK:
			_refresh_diff_btns()
		else:
			roster_diff_hint.text = "清空失败 " + error_string(err)
	)
	roster_diff_row.add_child(reset_habits)
	vb.add_child(roster_diff_row)

	roster_diff_hint = Label.new()
	roster_diff_hint.add_theme_font_size_override("font_size", 10)
	roster_diff_hint.add_theme_color_override("font_color", Color(0.66, 0.80, 0.92, 0.95))
	roster_diff_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	roster_diff_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	roster_diff_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(roster_diff_hint)

	# 场地与赛制选择
	var stage_row := HBoxContainer.new()
	stage_row.add_theme_constant_override("separation", 4)
	var st_lbl := Label.new()
	st_lbl.text = "场地："
	st_lbl.add_theme_font_size_override("font_size", 13)
	st_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	stage_row.add_child(st_lbl)
	for sid in GameState.get_stage_order():
		var sb := _make_stage_button(sid, 28 if compact else 32)
		var s_id: String = sid
		sb.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			GameState.selected_stage_id = s_id
			NetworkManager.set_match_config(GameState.selected_stage_id, int(GameState.match_format))
			_refresh_stage_fmt_btns()
		)
		stage_row.add_child(sb)
		roster_stage_btns[sid] = sb
	vb.add_child(stage_row)

	var fmt_row := HBoxContainer.new()
	fmt_row.add_theme_constant_override("separation", 6)
	var fm_lbl := Label.new()
	fm_lbl.text = "模式："
	fm_lbl.add_theme_font_size_override("font_size", 13)
	fm_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	fmt_row.add_child(fm_lbl)
	var fmts := [[0, "1v1 单挑"], [2, "2v2 组队"], [1, "4人混战"]]
	for pair in fmts:
		var fb := Button.new()
		fb.text = str(pair[1])
		fb.custom_minimum_size = Vector2(0, 28 if compact else 32)
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.add_theme_font_size_override("font_size", 12)
		var fid: int = int(pair[0])
		fb.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			GameState.match_format = fid as GameState.MatchFormat
			NetworkManager.set_match_config(GameState.selected_stage_id, fid)
			_refresh_stage_fmt_btns()
		)
		fmt_row.add_child(fb)
		roster_fmt_btns[fid] = fb
	roster_bo_row = HBoxContainer.new()
	roster_bo_row.add_theme_constant_override("separation", 4)
	var bo_label := fm_lbl.duplicate() as Label
	bo_label.text = "赛制："
	roster_bo_row.add_child(bo_label)
	for bo in [1, 3]:
		var option := Button.new()
		option.text = "一局决胜" if bo == 1 else "三局两胜"
		option.custom_minimum_size = Vector2(0, 28 if compact else 32)
		option.add_theme_font_size_override("font_size", 12)
		option.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			GameState.set_best_of(bo)
			_refresh_stage_fmt_btns()
		)
		roster_bo_row.add_child(option)
		roster_bo_btns[bo] = option
	fmt_row.add_child(roster_bo_row)
	vb.add_child(fmt_row)

	var domain_scale_row := _build_domain_scale_switches(26 if compact else 28)
	vb.add_child(domain_scale_row)

	roster_stage_desc_label = Label.new()
	roster_stage_desc_label.add_theme_font_size_override("font_size", 11)
	roster_stage_desc_label.add_theme_color_override("font_color", Color(0.62, 0.76, 0.90, 0.88))
	roster_stage_desc_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	roster_stage_desc_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	roster_stage_desc_label.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(roster_stage_desc_label)

	var sp := Control.new(); sp.size_flags_vertical = Control.SIZE_EXPAND_FILL; vb.add_child(sp)

	# 底部主行动按钮
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	roster_mode_cta = Button.new()
	roster_mode_cta.custom_minimum_size = Vector2(0, 44)
	roster_mode_cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_mode_cta.add_theme_font_size_override("font_size", 18)
	roster_mode_cta.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
	_style_button(roster_mode_cta, Color(0.95, 0.78, 0.32, 0.96), Color(1.0, 0.88, 0.48, 1.0), Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.98, 0.85, 1.0), 8)
	roster_mode_cta.pressed.connect(_start_roster_match)
	act_row.add_child(roster_mode_cta)
	var kb_btn := Button.new()
	kb_btn.text = "键位"
	kb_btn.custom_minimum_size = Vector2(88, 44)
	kb_btn.add_theme_font_size_override("font_size", 15)
	_style_button(kb_btn, Color(0.09, 0.12, 0.22, 0.90), Color(0.16, 0.22, 0.36, 0.96), Color(0.45, 0.62, 0.90, 0.55), Color(0.70, 0.86, 1.0, 0.95), 8)
	kb_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		if keybind_panel:
			keybind_panel.open_panel()
	)
	act_row.add_child(kb_btn)
	act_row.add_child(_make_input_mode_capsule("RosterInputModeCapsule"))
	vb.add_child(act_row)

	_refresh_enemy_cards()
	_refresh_diff_btns()
	_refresh_roster_mode_ui()
	_refresh_stage_fmt_btns()

# -------------------- PAGE 2: 独立局域网联机界面 --------------------
func _refresh_lan_ip() -> String:
	var ips := GameState.get_lan_ips()
	while ips.has("127.0.0.1"):
		ips.erase("127.0.0.1")
	if ips.is_empty():
		lan_ip_label.text = "无 IP，请连接同一 Wi-Fi"
		lan_ip_label.tooltip_text = "请确认双方已连接同一局域网"
		return ""
	lan_ip_label.text = "IP：%s:%d" % [ips[0], GameState.DEFAULT_PORT]
	if ips.size() > 1:
		lan_ip_label.text += "（另有 %d 个）" % (ips.size() - 1)
	lan_ip_label.tooltip_text = "本机 IP：%s   端口：%d" % [", ".join(ips), GameState.DEFAULT_PORT]
	return ips[0]

func _build_page_lan(root: Control) -> void:
	var compact := get_viewport().get_visible_rect().size.y < 777
	page_lan = PanelContainer.new()
	page_lan.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_lan.offset_left = 44; page_lan.offset_top = 74 if compact else 80; page_lan.offset_right = 620; page_lan.offset_bottom = -20 if compact else -28
	page_lan.add_theme_stylebox_override("panel", _style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.38, 0.92, 0.66, 0.48), 1, 12, 4))
	root.add_child(page_lan)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 22); mg.add_theme_constant_override("margin_right", 22)
	mg.add_theme_constant_override("margin_top", 6 if compact else 12); mg.add_theme_constant_override("margin_bottom", 6 if compact else 12)
	page_lan.add_child(mg)

	var lan_scroll := ScrollContainer.new()
	lan_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lan_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	lan_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	mg.add_child(lan_scroll)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2 if compact else 5)
	lan_scroll.add_child(vb)

	# 顶部角色快切
	var my_hdr := Label.new()
	my_hdr.text = "我方出战角色"
	my_hdr.add_theme_font_size_override("font_size", 13)
	my_hdr.add_theme_color_override("font_color", Color(0.55, 0.96, 0.74))
	vb.add_child(my_hdr)
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 8)
	for cid in GameState.CHAR_ORDER:
		var mc := _make_mini_avatar_btn(cid, func():
			AudioManager.play("ui_click", -2.0)
			GameState.local_char_id = cid
			NetworkManager.send_char_choice(cid)
			_refresh_preview(cid, false)
		)
		crow.add_child(mc)
		lan_char_cards[cid] = mc
	vb.add_child(crow)

	# 本机 IP 胶囊 + 复制
	var ip_card := PanelContainer.new()
	ip_card.add_theme_stylebox_override("panel", _style_box(Color(0.05, 0.11, 0.10, 0.80), Color(0.38, 0.92, 0.66, 0.42), 1, 8))
	var ipmg := MarginContainer.new()
	ipmg.add_theme_constant_override("margin_left", 14); ipmg.add_theme_constant_override("margin_right", 10)
	ipmg.add_theme_constant_override("margin_top", 6 if compact else 8); ipmg.add_theme_constant_override("margin_bottom", 6 if compact else 8)
	ip_card.add_child(ipmg)
	var ipr := HBoxContainer.new()
	ipr.add_theme_constant_override("separation", 10)
	lan_ip_label = Label.new()
	lan_ip_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lan_ip_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_ip_label.add_theme_font_size_override("font_size", 13)
	lan_ip_label.add_theme_color_override("font_color", Color(0.76, 0.98, 0.86))
	ipr.add_child(lan_ip_label)
	var copy_btn := Button.new()
	copy_btn.text = "复制 IP"
	var copy_height := 44 if _is_touch_input_active() else 30
	copy_btn.custom_minimum_size = Vector2(82, copy_height)
	copy_btn.disabled = DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	copy_btn.add_theme_font_size_override("font_size", 12)
	_style_button(copy_btn, Color(0.08, 0.22, 0.16, 0.9), Color(0.12, 0.34, 0.24, 1.0), Color(0.38, 0.92, 0.66, 0.65), Color(0.65, 1.0, 0.82, 1.0), 6)
	copy_btn.pressed.connect(func():
		AudioManager.play("ui_click", -2.0)
		var first_ip := _refresh_lan_ip()
		if first_ip.is_empty():
			_set_lan_status(lan_ip_label.tooltip_text, true)
			return
		DisplayServer.clipboard_set(first_ip)
		_set_lan_status("已复制 IP：%s" % first_ip if DisplayServer.clipboard_get() == first_ip else "复制失败")
	)
	ipr.add_child(copy_btn)
	var invite_btn := Button.new()
	invite_btn.text = "复制邀请"
	invite_btn.custom_minimum_size = Vector2(100, copy_height)
	invite_btn.add_theme_font_size_override("font_size", 12)
	_style_button(invite_btn, Color("382a16"), Color("594222"), Color("967338"), Color("e6bd69"), 6)
	ipr.add_child(invite_btn)
	invite_btn.disabled = copy_btn.disabled
	var invite_timer := Timer.new()
	invite_timer.one_shot = true
	invite_btn.add_child(invite_timer)
	invite_timer.timeout.connect(func(): invite_btn.text = "复制邀请")
	invite_btn.pressed.connect(func():
		var first_ip := _refresh_lan_ip()
		if first_ip.is_empty():
			_set_lan_status(lan_ip_label.tooltip_text, true)
			return
		var stage := StageCatalog.get_stage(GameState.selected_stage_id)
		var format_btn: Button = lan_fmt_btns[GameState.match_format]
		var domain_txt := "封闭结界" if _get_domain_barrier_mode() == 0 else "开放领域"
		var scale_txt := "标准 1×" if _get_arena_scale_mode() == 0 else "超大 4.5×"
		var invite := "AI拟人乱斗 %s · 房间 %s · %s · %s · %s · IP: %s:%d（复制整段口令发给同学，对方在局域网联机点「粘贴识别」或粘贴进直连框即可加入）" % [GameState.APP_VERSION, stage.name, format_btn.text, domain_txt, scale_txt, first_ip, GameState.DEFAULT_PORT]
		DisplayServer.clipboard_set(invite)
		invite_btn.text = "已复制邀请 ✓" if DisplayServer.clipboard_get() == invite else "复制失败"
		invite_timer.start(1.6)
	)
	ipmg.add_child(ipr)
	vb.add_child(ip_card)

	# 创建房间
	var h_lbl := Label.new()
	h_lbl.text = "创建房间（作为房主）"
	h_lbl.add_theme_font_size_override("font_size", 13)
	h_lbl.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(h_lbl)
	var host_row := HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 10)
	lan_room_input = LineEdit.new()
	lan_room_input.placeholder_text = "房间名（默认 AI角斗场房间）"
	lan_room_input.custom_minimum_size = Vector2(0, 36 if compact else 40)
	lan_room_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var b_host := Button.new()
	b_host.text = "创建房间"
	b_host.custom_minimum_size = Vector2(126, 36 if compact else 40)
	_style_button(b_host, Color(0.08, 0.24, 0.18, 0.92), Color(0.12, 0.36, 0.26, 1.0), Color(0.38, 0.92, 0.66, 0.72), Color(0.68, 1.0, 0.84, 1.0), 8)
	b_host.pressed.connect(func():
		AudioManager.play("ui_click")
		var err := NetworkManager.start_host(lan_room_input.text)
		_set_lan_status("已开房，等待同学加入。端口 %d" % GameState.DEFAULT_PORT, false) if err == OK else _set_lan_status(NetworkManager.last_error_msg, true)
	)
	host_row.add_child(lan_room_input); host_row.add_child(b_host)
	vb.add_child(host_row)

	# 自动发现房间列表
	var s_lbl := Label.new()
	s_lbl.text = "同 WiFi / 手机热点直连，无需输 IP；搜不到时点下方折叠填入房主 IP"
	s_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s_lbl.add_theme_font_size_override("font_size", 13)
	s_lbl.add_theme_color_override("font_color", Color(0.72, 0.86, 0.96))
	var discovery_row := HBoxContainer.new()
	discovery_row.add_child(s_lbl)
	var refresh := Button.new()
	refresh.text = "刷新房间"
	refresh.custom_minimum_size = Vector2(88, 36 if compact else 40)
	refresh.add_theme_font_size_override("font_size", 13)
	refresh.pressed.connect(func():
		AudioManager.play("ui_click")
		NetworkManager.refresh_discovery()
	)
	discovery_row.add_child(refresh)
	vb.add_child(discovery_row)

	var list_panel := PanelContainer.new()
	list_panel.custom_minimum_size = Vector2(0, 64 if compact else 96)
	list_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_panel.add_theme_stylebox_override("panel", _style_box(Color(0.03, 0.05, 0.10, 0.72), Color(0.28, 0.44, 0.66, 0.42), 1, 8))
	var lmg := MarginContainer.new()
	lmg.add_theme_constant_override("margin_left", 10); lmg.add_theme_constant_override("margin_right", 10)
	lmg.add_theme_constant_override("margin_top", 8); lmg.add_theme_constant_override("margin_bottom", 8)
	list_panel.add_child(lmg)
	var scroll := ScrollContainer.new()
	lmg.add_child(scroll)
	lan_rooms_box = VBoxContainer.new()
	lan_rooms_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_rooms_box.add_theme_constant_override("separation", 6)
	scroll.add_child(lan_rooms_box)
	lan_empty_label = _make_lan_empty_label()
	lan_rooms_box.add_child(lan_empty_label)
	vb.add_child(list_panel)

	# 手动直连
	var manual := Button.new()
	manual.text = "＋  手动直连加入"
	manual.toggle_mode = true
	manual.add_theme_font_size_override("font_size", 13)
	vb.add_child(manual)
	var join_row := HBoxContainer.new()
	join_row.hide()
	manual.toggled.connect(func(open: bool):
		manual.text = "－  收起手动直连" if open else "＋  手动直连加入"
		join_row.visible = open
		if open:
			lan_ip_input.grab_focus()
	)
	join_row.add_theme_constant_override("separation", 6 if compact else 10)
	lan_ip_input = LineEdit.new()
	lan_ip_input.placeholder_text = "房主 IP / 邀请口令（如 192.168.1.25）"
	lan_ip_input.custom_minimum_size = Vector2(0, 36 if compact else 40)
	lan_ip_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var recent_ip := NetworkManager.load_recent_ip()
	if not recent_ip.is_empty():
		lan_ip_input.text = recent_ip
	lan_ip_input.text_submitted.connect(func(_submitted: String):
		_submit_manual_join()
	)
	var b_paste := Button.new()
	b_paste.name = "PasteInviteButton"
	b_paste.text = "粘贴识别"
	b_paste.tooltip_text = "读取剪贴板里的房主 IP 或整段邀请口令，自动提取 IP"
	b_paste.custom_minimum_size = Vector2(84, 36 if compact else 40)
	b_paste.add_theme_font_size_override("font_size", 12)
	b_paste.disabled = DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD)
	_style_button(b_paste, Color(0.10, 0.20, 0.20, 0.92), Color(0.14, 0.30, 0.28, 1.0), Color(0.38, 0.85, 0.72, 0.60), Color(0.60, 1.0, 0.86, 0.95), 8)
	b_paste.pressed.connect(func():
		AudioManager.play("ui_click", -2.0)
		_paste_invite_endpoint()
	)
	var b_join := Button.new()
	b_join.text = "直连加入"
	b_join.custom_minimum_size = Vector2(112 if compact else 126, 36 if compact else 40)
	_style_button(b_join, Color(0.10, 0.16, 0.30, 0.92), Color(0.16, 0.24, 0.44, 1.0), Color(0.45, 0.72, 1.0, 0.68), Color(0.72, 0.90, 1.0, 1.0), 8)
	b_join.pressed.connect(func():
		AudioManager.play("ui_click")
		_submit_manual_join()
	)
	join_row.add_child(lan_ip_input); join_row.add_child(b_paste); join_row.add_child(b_join)
	vb.add_child(join_row)

	# 局域网房间场地与赛制选择（主机同步广播）
	var lcfg_row := HBoxContainer.new()
	lcfg_row.add_theme_constant_override("separation", 4)
	for sid in GameState.get_stage_order():
		var lsb := _make_stage_button(sid, 26 if compact else 30)
		var s_id2: String = sid
		lsb.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			_set_lan_config(s_id2, int(GameState.match_format))
		)
		lcfg_row.add_child(lsb)
		lan_stage_btns[sid] = lsb
	vb.add_child(lcfg_row)
	var lfmt_row := HBoxContainer.new()
	lfmt_row.add_theme_constant_override("separation", 6)
	for pair2 in [[0, "1v1 单挑"], [2, "2v2 组队"], [1, "4人混战"]]:
		var lfb := Button.new()
		lfb.text = str(pair2[1])
		lfb.custom_minimum_size = Vector2(0, 26 if compact else 30)
		lfb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lfb.add_theme_font_size_override("font_size", 12)
		var fid2: int = int(pair2[0])
		lfb.pressed.connect(func():
			AudioManager.play("ui_click", -2.0)
			_set_lan_config(GameState.selected_stage_id, fid2)
		)
		lfmt_row.add_child(lfb)
		lan_fmt_btns[fid2] = lfb
	vb.add_child(lfmt_row)

	var lan_domain_scale_row := _build_domain_scale_switches(26 if compact else 28)
	vb.add_child(lan_domain_scale_row)

	lan_domain_scale_hint = Label.new()
	lan_domain_scale_hint.name = "DomainScaleHintLabel"
	lan_domain_scale_hint.add_theme_font_size_override("font_size", 11)
	lan_domain_scale_hint.add_theme_color_override("font_color", Color("#f0d286"))
	lan_domain_scale_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	lan_domain_scale_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lan_domain_scale_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(lan_domain_scale_hint)
	_refresh_domain_scale_btns()

	# 对阵状态、4 槽位大厅预览与开始按钮
	var status_card := PanelContainer.new()
	status_card.add_theme_stylebox_override("panel", _style_box(Color(0.06, 0.08, 0.16, 0.80), Color(0.95, 0.78, 0.34, 0.38), 1, 8))
	var smg := MarginContainer.new()
	smg.add_theme_constant_override("margin_left", 14); smg.add_theme_constant_override("margin_right", 14)
	smg.add_theme_constant_override("margin_top", 4 if compact else 6); smg.add_theme_constant_override("margin_bottom", 4 if compact else 6)
	status_card.add_child(smg)
	var svb := VBoxContainer.new()
	svb.add_theme_constant_override("separation", 3 if compact else 4)
	smg.add_child(svb)
	lan_matchup_label = Label.new()
	lan_matchup_label.add_theme_font_size_override("font_size", 13)
	lan_matchup_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	lan_matchup_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	svb.add_child(lan_matchup_label)

	lan_slots_grid = GridContainer.new()
	lan_slots_grid.columns = 4
	lan_slots_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_slots_grid.add_theme_constant_override("h_separation", 6)
	lan_slots_grid.add_theme_constant_override("v_separation", 4)
	lan_slots_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	svb.add_child(lan_slots_grid)
	lan_slot_cards.clear()
	lan_slot_bars.clear()
	lan_slot_heads.clear()
	lan_slot_owners.clear()
	lan_slot_chars.clear()
	for slot_idx in range(4):
		lan_slots_grid.add_child(_make_lan_slot_card(slot_idx, compact))

	lan_status_label = Label.new()
	lan_status_label.text = "准备就绪：建房或加入房间后即可开战。"
	lan_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	lan_status_label.add_theme_font_size_override("font_size", 12)
	lan_status_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.40))
	svb.add_child(lan_status_label)
	vb.add_child(status_card)

	lan_start_btn = Button.new()
	lan_start_btn.text = "开始联机对战"
	lan_start_btn.custom_minimum_size = Vector2(0, 36 if compact else 48)
	lan_start_btn.disabled = true
	lan_start_btn.add_theme_font_size_override("font_size", 17)
	lan_start_btn.add_theme_color_override("font_color", Color(0.06, 0.10, 0.06))
	_style_button(lan_start_btn, Color(0.38, 0.90, 0.62, 0.95), Color(0.54, 0.98, 0.74, 1.0), Color(0.75, 1.0, 0.88, 0.9), Color(0.95, 1.0, 0.96, 1.0), 8)
	lan_start_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		NetworkManager.host_start_match()
	)
	vb.add_child(lan_start_btn)
	_refresh_lan_lobby()

func _make_lan_slot_card(slot_idx: int, compact: bool = false) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_theme_stylebox_override("panel", _style_box(Color(0.08, 0.11, 0.20, 0.94), Color(0.32, 0.40, 0.56, 0.45), 1, 6))

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 5); mg.add_theme_constant_override("margin_right", 6)
	mg.add_theme_constant_override("margin_top", 1 if compact else 3); mg.add_theme_constant_override("margin_bottom", 1 if compact else 3)
	mg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(mg)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 6)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mg.add_child(hb)

	var bar := ColorRect.new()
	bar.custom_minimum_size = Vector2(3, 0)
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bar.color = Color(0.32, 0.84, 1.0)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(bar)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(vb)

	var head := Label.new()
	head.text = "P%d" % (slot_idx + 1)
	head.add_theme_font_size_override("font_size", 11)
	head.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(head)

	var owner_l := Label.new()
	owner_l.text = "AI 补位"
	owner_l.add_theme_font_size_override("font_size", 11)
	owner_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	owner_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(owner_l)

	var char_l := Label.new()
	char_l.text = "-"
	char_l.add_theme_font_size_override("font_size", 12)
	char_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	char_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(char_l)

	lan_slot_cards.append(card)
	lan_slot_bars.append(bar)
	lan_slot_heads.append(head)
	lan_slot_owners.append(owner_l)
	lan_slot_chars.append(char_l)
	return card

# -------------------- 卡片组件 --------------------
func _make_portrait_card(cid: String, w: int, h: int, show_tag: bool, on_click: Callable) -> Button:
	var info := GameState.get_char(cid)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(w, h)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.clip_contents = true
	_style_button(btn, Color(0.08, 0.10, 0.19, 0.92), Color(0.14, 0.17, 0.28, 0.98), Color(0.34, 0.42, 0.60, 0.55), Color(info["accent"].r, info["accent"].g, info["accent"].b, 0.95), 10)

	var bg_tex := TextureRect.new()
	bg_tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_tex.offset_left = 3; bg_tex.offset_top = 3; bg_tex.offset_right = -3; bg_tex.offset_bottom = -38 if show_tag else -28
	bg_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg_tex.texture = _load_portrait(cid)
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(bg_tex)

	var footer := ColorRect.new()
	footer.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_top = -38 if show_tag else -28
	footer.color = Color(0.04, 0.05, 0.12, 0.92)
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(footer)

	var accent_line := ColorRect.new()
	accent_line.name = "AccentLine"
	accent_line.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	accent_line.offset_top = -3
	accent_line.color = info["accent"]
	accent_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(accent_line)

	var fvb := VBoxContainer.new()
	fvb.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	fvb.offset_top = -36 if show_tag else -26; fvb.offset_bottom = -4
	fvb.alignment = BoxContainer.ALIGNMENT_CENTER
	fvb.add_theme_constant_override("separation", 0)
	fvb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var nm := Label.new()
	nm.text = str(info["short"])
	nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.add_theme_font_size_override("font_size", 14)
	nm.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fvb.add_child(nm)
	if show_tag:
		var tg := Label.new()
		tg.text = str(info["domain"]["name"])
		tg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tg.add_theme_font_size_override("font_size", 11)
		tg.add_theme_color_override("font_color", info["accent"].lightened(0.25))
		tg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fvb.add_child(tg)
	btn.add_child(fvb)

	btn.pivot_offset = Vector2(w, h) * 0.5
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	btn.resized.connect(func():
		if is_instance_valid(btn):
			btn.pivot_offset = btn.size * 0.5
	)
	btn.mouse_entered.connect(_animate_card_hover.bind(btn, cid, true))
	btn.mouse_exited.connect(_animate_card_hover.bind(btn, cid, false))

	btn.pressed.connect(on_click)
	return btn

func _card_rest_border_color(cid: String) -> Color:
	var info := GameState.get_char(cid)
	return info["accent"] if cid == GameState.local_char_id else Color(0.32, 0.40, 0.56, 0.50)

func _animate_card_hover(btn: Button, cid: String, hovered: bool) -> void:
	if not is_instance_valid(btn) or not btn.is_inside_tree():
		return
	if btn.has_meta("hover_tw"):
		var prev_tw: Tween = btn.get_meta("hover_tw") as Tween
		if prev_tw != null and prev_tw.is_valid():
			prev_tw.kill()

	btn.pivot_offset = btn.size * 0.5
	var target_scale := Vector2(1.035, 1.035) if hovered else Vector2.ONE
	var target_col := _card_rest_border_color(cid)
	if hovered:
		var accent: Color = GameState.get_char(cid)["accent"]
		target_col = accent.lightened(0.22)
		target_col.a = 1.0

	var n := btn.get_theme_stylebox("normal") as StyleBoxFlat
	var h := btn.get_theme_stylebox("hover") as StyleBoxFlat
	var p := btn.get_theme_stylebox("pressed") as StyleBoxFlat
	if hovered and h != null and n != null:
		h.border_color = n.border_color

	var tw := btn.create_tween().set_parallel(true).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tw.tween_property(btn, "scale", target_scale, 0.10)
	for st in [n, h, p]:
		if st is StyleBoxFlat:
			tw.tween_property(st, "border_color", target_col, 0.10)
	btn.set_meta("hover_tw", tw)

func _make_mini_avatar_btn(cid: String, on_click: Callable) -> Button:
	var info := GameState.get_char(cid)
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, 44)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_button(btn, Color(0.08, 0.10, 0.19, 0.88), Color(0.14, 0.18, 0.30, 0.96), Color(0.32, 0.40, 0.56, 0.55), info["accent"], 8)

	var hb := HBoxContainer.new()
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 8)
	var mg := MarginContainer.new()
	mg.set_anchors_preset(Control.PRESET_FULL_RECT)
	mg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mg.add_theme_constant_override("margin_left", 6); mg.add_theme_constant_override("margin_right", 6)
	mg.add_theme_constant_override("margin_top", 4); mg.add_theme_constant_override("margin_bottom", 4)
	mg.add_child(hb)
	btn.add_child(mg)

	var tr := TextureRect.new()
	tr.custom_minimum_size = Vector2(34, 34)
	tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture = _load_portrait(cid)
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(tr)

	var lb := Label.new()
	lb.text = str(info["short"])
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 13)
	lb.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(lb)

	btn.pressed.connect(on_click)
	return btn

func _make_stat_bar(title_txt: String, fill_col: Color) -> Dictionary:
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 2)
	var row := HBoxContainer.new()
	var lb := Label.new()
	lb.text = title_txt
	lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lb.add_theme_font_size_override("font_size", 12)
	lb.add_theme_color_override("font_color", Color(0.72, 0.80, 0.92))
	var vl := Label.new()
	vl.add_theme_font_size_override("font_size", 12)
	vl.add_theme_color_override("font_color", fill_col.lightened(0.2))
	row.add_child(lb); row.add_child(vl)
	box.add_child(row)
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 7)
	bar.add_theme_stylebox_override("background", _style_box(Color(0.03, 0.05, 0.10, 0.9), Color(0, 0, 0, 0), 0, 4))
	bar.add_theme_stylebox_override("fill", _style_box(fill_col, Color(0, 0, 0, 0), 0, 4))
	box.add_child(bar)
	return {"box": box, "bar": bar, "val": vl}

# ====================== 页面切换与状态刷新 ======================
func _switch_page(target: Page, animate: bool = true) -> void:
	if not is_inside_tree():
		return
	_cancel_stage_drag()
	# 快速返回或无动画切页时先归位，避免累积 24px 偏移或残留半透明。
	if active_panel_tween != null and active_panel_tween.is_valid():
		active_panel_tween.custom_step(1.0)
	active_panel_tween = null
	if current_page == Page.LAN and target != Page.LAN:
		if NetworkManager.peer != null or GameState.mode in [GameState.GameMode.LAN_CLIENT, GameState.GameMode.LAN_HOST]:
			NetworkManager.close_connection()
		_set_lan_status("准备就绪：建房或加入房间后即可开战。")
	current_page = target
	var is_home := target == Page.HOME
	var is_roster := target == Page.ROSTER
	var is_lan := target == Page.LAN

	back_btn.visible = not is_home
	page_badge_panel.visible = not is_home
	if is_roster:
		page_badge_label.text = "训练场 · 自由演练" if roster_mode == GameState.GameMode.TRAINING else "单人对战 · 战前整备"
		cam_target_pos = Vector3(-0.42, 1.38, 3.60)
		cam_target_look = Vector3(0.32, 0.94, 0.0)
	elif is_lan:
		page_badge_label.text = "局域网联机 · ENet"
		cam_target_pos = Vector3(-0.42, 1.38, 3.60)
		cam_target_look = Vector3(0.32, 0.94, 0.0)
	else:
		cam_target_pos = Vector3(-0.22, 1.30, 3.16)
		cam_target_look = Vector3(0.45, 0.96, 0.0)

	page_home.visible = is_home
	page_roster.visible = is_roster
	page_lan.visible = is_lan
	_refresh_stage_fmt_btns()
	if is_lan:
		_refresh_lan_ip()
		NetworkManager.refresh_discovery()
	if animate:
		var active_ctrl: Control = page_home if is_home else (page_roster if is_roster else page_lan)
		active_ctrl.modulate.a = 0.0
		var end_x := active_ctrl.position.x
		active_ctrl.position.x = end_x - 24.0
		active_panel_tween = create_tween().set_parallel(true)
		active_panel_tween.tween_property(active_ctrl, "modulate:a", 1.0, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		active_panel_tween.tween_property(active_ctrl, "position:x", end_x, 0.24).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _refresh_home_badge() -> void:
	if home_cur_label == null:
		return
	var info := GameState.get_char(GameState.local_char_id)
	home_cur_label.text = "当前出战：%s\n领域：%s" % [info["short"], info["domain"]["name"]]
	if home_cur_portrait:
		home_cur_portrait.texture = _load_portrait(GameState.local_char_id)

func _refresh_bo_visibility() -> void:
	if roster_bo_row:
		roster_bo_row.visible = roster_mode != GameState.GameMode.TRAINING and GameState.match_format != GameState.MatchFormat.FFA_4P

func _refresh_roster_mode_ui() -> void:
	_refresh_bo_visibility()
	var is_tr := roster_mode == GameState.GameMode.TRAINING
	if roster_diff_row:
		roster_diff_row.visible = not is_tr
	if roster_diff_hint:
		roster_diff_hint.visible = not is_tr
	if roster_mode_cta:
		roster_mode_cta.text = "进入训练场（无限蓝）" if is_tr else "进入角斗场开打"
	if current_page == Page.ROSTER and page_badge_label:
		page_badge_label.text = "训练场 · 自由演练" if is_tr else "单人对战 · 战前整备"

func _refresh_roster_cards() -> void:
	for cid in roster_char_cards.keys():
		var btn: Button = roster_char_cards[cid]
		var info := GameState.get_char(cid)
		var sel: bool = (cid == GameState.local_char_id)
		var st := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = info["accent"] if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(3 if sel else 1)

func _refresh_enemy_cards() -> void:
	for cid in roster_enemy_cards.keys():
		var btn: Button = roster_enemy_cards[cid]
		var sel: bool = (cid == GameState.remote_char_id)
		var st := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = Color(1.0, 0.42, 0.42, 0.98) if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(2 if sel else 1)
			st.bg_color = Color(0.24, 0.08, 0.10, 0.92) if sel else Color(0.08, 0.10, 0.19, 0.88)

func _refresh_diff_btns() -> void:
	if reset_habits:
		reset_habits.visible = GameState.ai_difficulty == 6
	for i in roster_diff_btns.keys():
		var btn: Button = roster_diff_btns[i]
		var idx: int = int(i)
		var sel: bool = (idx == GameState.ai_difficulty)
		if sel:
			if idx == 5:
				# 魔王：暗红底 + 金色警示描边
				_style_button(btn, Color(0.24, 0.04, 0.06, 0.96), Color(0.36, 0.07, 0.08, 1.0), Color(1.0, 0.76, 0.26, 1.0), Color(1.0, 0.90, 0.52, 1.0), 6)
				btn.add_theme_color_override("font_color", Color(1.0, 0.88, 0.52))
			elif idx == 6:
				# 镜影：暗紫青底 + 紫青描边
				_style_button(btn, Color(0.14, 0.08, 0.26, 0.96), Color(0.10, 0.25, 0.30, 1.0), Color(0.58, 0.70, 1.0, 1.0), Color(0.30, 0.94, 1.0, 1.0), 6)
				btn.add_theme_color_override("font_color", Color(0.76, 0.96, 1.0))
			else:
				_style_button(btn, Color(0.95, 0.78, 0.32, 0.92), Color(1.0, 0.86, 0.44, 1.0), Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.96, 0.78, 1.0), 6)
				btn.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
			if idx == 5 or idx == 6:
				var special_n := btn.get_theme_stylebox("normal") as StyleBoxFlat
				if special_n != null:
					special_n.set_border_width_all(2)
		else:
			_style_button(btn, Color(0.07, 0.09, 0.18, 0.86), Color(0.13, 0.17, 0.28, 0.95), Color(0.34, 0.42, 0.60, 0.50), Color(0.95, 0.78, 0.34, 0.80), 6)
			var unsel_col := Color(0.86, 0.90, 0.96)
			if idx == 5:
				unsel_col = Color(0.96, 0.72, 0.68)
			elif idx == 6:
				unsel_col = Color(0.76, 0.86, 1.0)
			btn.add_theme_color_override("font_color", unsel_col)
	if roster_diff_hint != null:
		var cur: int = clampi(GameState.ai_difficulty, 0, ROSTER_DIFF_DESCS.size() - 1)
		if cur == 6:
			roster_diff_hint.text = "%s  │  %s" % [PlayerHabitTracker.get_summary_text(), PlayerHabitTracker.get_counter_tip()]
		else:
			roster_diff_hint.text = ROSTER_DIFF_DESCS[cur]
		if cur == 5:
			roster_diff_hint.add_theme_color_override("font_color", Color(1.0, 0.74, 0.48, 0.96))
		elif cur == 6:
			roster_diff_hint.add_theme_color_override("font_color", Color(0.66, 0.92, 1.0, 0.96))
		else:
			roster_diff_hint.add_theme_color_override("font_color", Color(0.66, 0.80, 0.92, 0.95))

func _refresh_roster_info() -> void:
	if roster_hero_name == null:
		return
	var info := GameState.get_char(GameState.local_char_id)
	roster_hero_name.text = str(info["name"])
	roster_hero_tag.text = _fighter_playstyle(info)
	roster_hero_tag.tooltip_text = str(info["tag"])
	var played := 0
	var wins := 0
	for entry in HistoryStore.load_entries():
		if _history_char_id(entry.player_char, "") == GameState.local_char_id:
			played += 1
			wins += int(entry.result == "胜")
	roster_hero_record.text = "战绩 %d 场 · 胜率 %d%%" % [played, roundi(100.0 * wins / played)] if played else "暂未出战"
	var hp := float(info["max_hp"])
	var spd := float(info["move_speed"])
	roster_hp_bar.max_value = 1250.0; roster_hp_bar.value = hp
	roster_hp_val.text = str(int(hp))
	roster_spd_bar.max_value = 10.5; roster_spd_bar.value = spd
	roster_spd_val.text = "%.1f" % spd

# 长说明保留在悬停提示中，卡片只显示主要效果。
const SKILL_TAGS := {
	"封禁制裁": "击飞并沉默 1.28 秒",
	"拒绝请求": "扇形击退并短暂沉默",
	"紫星连射": "连续发射 5 颗四角星",
	"超新星群": "7 颗四角星齐射",
}

func _refresh_roster_skills() -> void:
	if roster_skill_rows.is_empty():
		return
	var info := GameState.get_char(GameState.local_char_id)
	var domain := GameState.get_domain(GameState.local_char_id)
	var sk: Dictionary = info["skills"]
	var labels := {"attack": "普攻", "Q": "技能1", "E": "技能2", "R": "技能3", "F": "领域"}
	for sl: String in labels:
		var action := "attack" if sl == "attack" else "skill_" + sl.to_lower()
		var keys := KeybindManager.format_action_compact(action, 16).split("/")
		var primary := "左键" if sl == "attack" else sl
		var shortcut := KeybindManager.format_action_compact(action, 2)
		if primary in keys and keys[0].begins_with("小"):
			shortcut = primary + "/" + keys[0]
		var cells: Array = roster_skill_rows[sl]
		cells[0].text = "%s  %s" % [labels[sl], shortcut]
		cells[0].add_theme_color_override("font_color", Color(0.65, 0.84, 1.0))
		cells[1].add_theme_color_override("font_color", Color(1.0, 0.86, 0.54) if sl == "F" else info["accent"].lightened(0.4))
		cells[3].add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
		if sl == "attack":
			cells[1].text = "体术四连击"
			cells[2].text = "近身连续攻击"
			cells[3].text = "无独立 CD · 0 MP"
			continue
		var sd: Dictionary = sk[sl]
		var tb: Button = roster_skill_tabs[sl]
		tb.tooltip_text = "%s  %s\n%s" % [sd.name, KeybindManager.format_action_full(action, 16), sd.desc]
		cells[1].text = domain.name if sl == "F" else sd.name
		cells[2].text = SKILL_TAGS.get(sd.name, str(sd.desc).get_slice("（", 0))
		if sl == "F":
			cells[2].text = "%s · %d MP" % [domain.effect_tag.get_slice(" · ", 1), sd.cost]
		var cost := "%d 能量" % sd.ult_req if sl == "F" else "%d MP" % sd.cost
		cells[3].text = "CD %.1fs · %s" % [sd.cd, cost]
		var sel: bool = (sl == roster_skill_slot)
		if sel:
			var col: Color = Color(0.95, 0.78, 0.34) if sl == "F" else info["accent"]
			_style_button(tb, Color(col.r * 0.25, col.g * 0.25, col.b * 0.25, 0.95), Color(col.r * 0.32, col.g * 0.32, col.b * 0.32, 1.0), col, col.lightened(0.25), 6)
			tb.add_theme_color_override("font_color", col.lightened(0.45))
		else:
			_style_button(tb, Color(0.07, 0.10, 0.19, 0.85), Color(0.13, 0.18, 0.30, 0.94), Color(0.30, 0.40, 0.56, 0.48), info["accent"], 6)
			tb.add_theme_color_override("font_color", Color(0.84, 0.90, 0.98))


func _refresh_stage_fmt_btns() -> void:
	for dic in [roster_stage_btns, lan_stage_btns]:
		for sid in dic.keys():
			var btn: Button = dic[sid]
			var sel: bool = (sid == GameState.selected_stage_id)
			var acc: Color = GameState.STAGE_META.get(sid, {}).get("accent", Color(0.42, 0.78, 1.0))
			if sel:
				_style_button(btn, Color(acc.r * 0.28, acc.g * 0.28, acc.b * 0.28, 0.94), Color(acc.r * 0.34, acc.g * 0.34, acc.b * 0.34, 1.0), acc, acc.lightened(0.25), 6)
				btn.add_theme_color_override("font_color", acc.lightened(0.45))
			else:
				_style_button(btn, Color(0.07, 0.09, 0.18, 0.86), Color(0.13, 0.17, 0.28, 0.95), Color(0.32, 0.40, 0.56, 0.48), acc, 6)
				btn.add_theme_color_override("font_color", Color(0.84, 0.90, 0.96))
	_refresh_bo_visibility()
	var selected_bo := 3 if GameState.match_rounds_to_win == 2 else 1
	for group in [[roster_fmt_btns, GameState.match_format], [lan_fmt_btns, GameState.match_format], [roster_bo_btns, selected_bo]]:
		var dic2: Dictionary = group[0]
		for fid in dic2.keys():
			var btn2: Button = dic2[fid]
			var sel2: bool = (int(fid) == int(group[1]))
			if sel2:
				_style_button(btn2, Color(0.95, 0.78, 0.32, 0.92), Color(1.0, 0.86, 0.44, 1.0), Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.96, 0.78, 1.0), 6)
				btn2.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
			else:
				_style_button(btn2, Color(0.07, 0.09, 0.18, 0.86), Color(0.13, 0.17, 0.28, 0.95), Color(0.32, 0.40, 0.56, 0.48), Color(0.95, 0.78, 0.34, 0.80), 6)
				btn2.add_theme_color_override("font_color", Color(0.84, 0.90, 0.96))
	if roster_stage_desc_label != null:
		var st_desc_info: Dictionary = StageCatalog.get_stage(GameState.selected_stage_id)
		roster_stage_desc_label.set_meta("stage_desc", str(st_desc_info.get("desc", "")))
		roster_stage_desc_label.text = _stage_short_tag(st_desc_info.id, str(st_desc_info.get("desc", "")))
	_refresh_domain_scale_btns()
	_refresh_lan_lobby()

func _refresh_lan_cards() -> void:
	for cid in lan_char_cards.keys():
		var btn: Button = lan_char_cards[cid]
		var info := GameState.get_char(cid)
		var sel: bool = (cid == GameState.local_char_id)
		var st := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = info["accent"] if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(2 if sel else 1)

func _refresh_lan_matchup() -> void:
	_refresh_lan_lobby()

func _compute_lan_slot_states(fmt: int, peers: Dictionary) -> Array[Dictionary]:
	var states: Array[Dictionary] = []
	var expected := 2 if fmt == GameState.MatchFormat.DUEL_1V1 else 4
	var in_room := not peers.is_empty()
	var local_id: int = multiplayer.get_unique_id() if (in_room and multiplayer.multiplayer_peer != null) else 1

	var slot_to_peer := {}
	for k in peers.keys():
		var e: Dictionary = peers[k]
		var s_idx := int(e.get("slot", -1))
		if s_idx >= 0 and s_idx < 4:
			slot_to_peer[s_idx] = int(k)

	# 与 NetworkManager.host_start_match() 一致的 AI 补位去重角色分配
	var remaining: Array = GameState.CHAR_ORDER.duplicate()
	for k2 in peers.keys():
		var used_c := str(peers[k2].get("char", ""))
		if used_c != "":
			remaining.erase(used_c)

	for s in range(4):
		var active := s < expected
		var team_txt := "单挑"
		var team_col := Color(1.0, 0.88, 0.50)
		if fmt == GameState.MatchFormat.TEAM_2V2:
			if s < 2:
				team_txt = "蓝队"
				team_col = Color(0.45, 0.80, 1.0)
			else:
				team_txt = "红队"
				team_col = Color(1.0, 0.50, 0.50)
		elif fmt == GameState.MatchFormat.FFA_4P:
			team_txt = "混战"
			team_col = Color(0.98, 0.82, 0.42)

		var cid: String = str(GameState.slot_chars[s]) if s < GameState.slot_chars.size() else "whale"
		var owner_txt := "AI 补位"
		var owner_col := Color(0.66, 0.73, 0.84)

		if not active:
			owner_txt = "单挑未启用"
			cid = ""
		elif in_room and slot_to_peer.has(s):
			var pid: int = int(slot_to_peer[s])
			if pid == local_id:
				owner_txt = "本机"
				owner_col = Color(0.52, 0.98, 0.72)
				cid = GameState.local_char_id
			else:
				owner_txt = "玩家#%d" % pid
				owner_col = Color(0.72, 0.88, 1.0)
				var ec := str(peers[pid].get("char", ""))
				cid = ec if (ec != "" and GameState.CHARACTERS.has(ec)) else cid
		else:
			# 空槽（AI 补位）或未开房预览阵容
			if not in_room and s == 0:
				owner_txt = "本机"
				owner_col = Color(0.52, 0.98, 0.72)
				cid = GameState.local_char_id
			if not remaining.has(cid):
				cid = str(remaining[0]) if not remaining.is_empty() else str(GameState.CHAR_ORDER[s % GameState.CHAR_ORDER.size()])
			remaining.erase(cid)

		states.append({
			"active": active, "team": team_txt, "team_col": team_col,
			"owner": owner_txt, "owner_col": owner_col, "char_id": cid,
			"peer_id": int(slot_to_peer.get(s, 0)),
		})
	return states

func _set_lan_config(stage_id: String, fmt: int) -> void:
	if _lan_config_locked():
		return
	if NetworkManager.is_hosting:
		# 由房主统一校验容量，拒绝降为单挑时不能提前改掉本地赛制。
		NetworkManager.set_match_config(stage_id, fmt)
		return
	GameState.selected_stage_id = stage_id
	GameState.match_format = fmt as GameState.MatchFormat
	_refresh_stage_fmt_btns()

func _refresh_lan_lobby() -> void:
	var fmt := int(GameState.match_format)
	var peers: Dictionary = NetworkManager.lobby_peers
	var locked := _lan_config_locked()
	for btn: Button in lan_stage_btns.values() + lan_fmt_btns.values() + domain_mode_btns + arena_scale_btns:
		btn.disabled = locked
	if lan_fmt_btns.has(GameState.MatchFormat.DUEL_1V1):
		lan_fmt_btns[GameState.MatchFormat.DUEL_1V1].disabled = locked or peers.size() > 2

	if lan_matchup_label != null:
		if fmt == GameState.MatchFormat.DUEL_1V1:
			var me := str(GameState.get_char(GameState.local_char_id)["short"])
			var has_foe := NetworkManager.is_lan_active() and NetworkManager.remote_peer_id != 0
			var foe := str(GameState.get_char(GameState.remote_char_id)["short"]) if has_foe else "等待加入"
			lan_matchup_label.text = "我方：%s   VS   对手：%s" % [me, foe]
		elif fmt == GameState.MatchFormat.TEAM_2V2:
			lan_matchup_label.text = "2v2 组队 · 蓝队 P1/P2  VS  红队 P3/P4（真人 %d/4）" % peers.size() if not peers.is_empty() else "2v2 组队 · 蓝队 P1/P2  VS  红队 P3/P4（未开房预览）"
		else:
			lan_matchup_label.text = "4人混战 · P1~P4 各自为战（真人 %d/4）" % peers.size() if not peers.is_empty() else "4人混战 · P1~P4 各自为战（未开房预览）"

	var states := _compute_lan_slot_states(fmt, peers)
	for s in range(mini(4, lan_slot_cards.size())):
		var st: Dictionary = states[s]
		var card: PanelContainer = lan_slot_cards[s]
		var bar: ColorRect = lan_slot_bars[s]
		var head: Label = lan_slot_heads[s]
		var owner_l: Label = lan_slot_owners[s]
		var char_l: Label = lan_slot_chars[s]
		var active: bool = st["active"]
		var team_col: Color = st["team_col"]

		if not active:
			card.add_theme_stylebox_override("panel", _style_box(Color(0.05, 0.06, 0.10, 0.62), Color(0.26, 0.30, 0.38, 0.38), 1, 6))
			bar.color = Color(0.34, 0.37, 0.44, 0.55)
			head.text = "P%d" % (s + 1)
			head.add_theme_color_override("font_color", Color(0.48, 0.52, 0.60))
			owner_l.text = "单挑未启用"
			owner_l.add_theme_color_override("font_color", Color(0.50, 0.54, 0.62))
			char_l.text = "—"
			char_l.add_theme_color_override("font_color", Color(0.42, 0.45, 0.52))
			continue

		var cid: String = st["char_id"]
		var info := GameState.get_char(cid)
		var acc: Color = info["accent"]
		var bg_col := Color(0.08, 0.11, 0.20, 0.94)
		if fmt == GameState.MatchFormat.TEAM_2V2:
			bg_col = Color(0.07, 0.13, 0.24, 0.94) if s < 2 else Color(0.19, 0.07, 0.11, 0.94)
		card.add_theme_stylebox_override("panel", _style_box(bg_col, Color(team_col.r, team_col.g, team_col.b, 0.48), 1, 6))
		bar.color = acc
		if fmt == GameState.MatchFormat.DUEL_1V1:
			head.text = "P%d" % (s + 1)
		else:
			head.text = "P%d · %s" % [s + 1, str(st["team"])]
		head.add_theme_color_override("font_color", team_col)
		owner_l.text = str(st["owner"])
		var pid: int = st["peer_id"]
		var ping_ms := 0
		if NetworkManager.is_hosting and s != 0 and pid > 1:
			ping_ms = int(NetworkManager.peer_pings.get(pid, 0))
		elif not NetworkManager.is_hosting and NetworkManager.is_client_connected and pid == 1:
			ping_ms = NetworkManager.current_ping_ms
		var owner_color: Color = st["owner_col"]
		if ping_ms > 0:
			owner_l.text += " · %dms" % ping_ms
			owner_color = HUD.get_ping_quality_color(ping_ms)
		owner_l.add_theme_color_override("font_color", owner_color)
		char_l.text = str(info["short"])
		char_l.add_theme_color_override("font_color", acc.lightened(0.12))

	if lan_start_btn != null:
		var duel := fmt == GameState.MatchFormat.DUEL_1V1
		if not NetworkManager.is_hosting:
			lan_start_btn.disabled = true
			lan_start_btn.text = "等待房主开战…" if NetworkManager.is_client_connected else "开始联机对战"
		elif peers.values().any(func(entry: Dictionary) -> bool: return entry.get("char", "") == ""):
			lan_start_btn.disabled = true
			lan_start_btn.text = "等待玩家选角…"
		elif duel and NetworkManager.remote_peer_id == 0:
			lan_start_btn.disabled = true
			lan_start_btn.text = "等待对手加入…"
		else:
			lan_start_btn.disabled = false
			lan_start_btn.text = "开始联机对战" if duel or peers.size() >= 4 else "开始联机对战 (AI自动补位)"

# ====================== 网络回调 ======================
func _set_lan_status(text: String, is_error: bool = false) -> void:
	if lan_status_label == null:
		return
	lan_status_label.text = text
	lan_status_label.add_theme_color_override("font_color", Color(1.0, 0.56, 0.46) if is_error else Color(1.0, 0.86, 0.40))

func _apply_invite_candidate(raw_text: String, source_tip: String) -> bool:
	if raw_text.strip_edges().is_empty():
		_set_lan_status("%s是空的：请先复制房主发来的 IP 或整段邀请口令。" % source_tip, true)
		return false
	var ep := NetworkManager.parse_invite_endpoint(raw_text)
	if not bool(ep.get("ok", false)):
		_set_lan_status("没能从%s识别出房主 IP。请复制如 192.168.1.25 的 IP，或房主发来的完整邀请口令。" % source_tip, true)
		return false
	var ip := str(ep["ip"])
	var port := int(ep["port"])
	lan_ip_input.text = ip if port == NetworkManager.DEFAULT_PORT else "%s:%d" % [ip, port]
	_set_lan_status("已识别房主 IP：%s，点加入即可" % ip)
	return true

func _paste_invite_endpoint() -> void:
	if lan_ip_input == null:
		return
	if DisplayServer.get_name() == "headless" or not DisplayServer.has_feature(DisplayServer.FEATURE_CLIPBOARD):
		_set_lan_status("当前环境不支持读取剪贴板，请手动按 Ctrl+V 把口令粘贴进输入框。", true)
		return
	_apply_invite_candidate(DisplayServer.clipboard_get(), "剪贴板")

func _submit_manual_join() -> void:
	if lan_ip_input == null:
		return
	var raw_text := lan_ip_input.text.strip_edges()
	if raw_text.is_empty():
		_set_lan_status("请先填入房主 IP，或直接粘贴房主发来的邀请口令，再点【直连加入】。", true)
		return
	var ep := NetworkManager.parse_invite_endpoint(raw_text)
	if bool(ep.get("ok", false)):
		var clean_ip := str(ep["ip"])
		var target_port := int(ep["port"])
		lan_ip_input.text = clean_ip if target_port == NetworkManager.DEFAULT_PORT else "%s:%d" % [clean_ip, target_port]
		_join_room(clean_ip, target_port)
	else:
		_join_room(raw_text, GameState.DEFAULT_PORT)

func _join_room(ip: String, port: int = GameState.DEFAULT_PORT) -> void:
	var target_ip := ip.strip_edges()
	if not target_ip.is_valid_ip_address():
		var ep := NetworkManager.parse_invite_endpoint(target_ip)
		if not bool(ep.get("ok", false)):
			_set_lan_status("IP 格式不正确：没识别到有效房主 IP。请填写如 192.168.1.25 的地址，或粘贴房主邀请口令。", true)
			return
		target_ip = str(ep["ip"])
		if port == GameState.DEFAULT_PORT and int(ep["port"]) != NetworkManager.DEFAULT_PORT:
			port = int(ep["port"])
	var err := NetworkManager.join_host(target_ip, port)
	if err == OK:
		_refresh_lan_lobby()
		lan_ip_input.text = target_ip if port == NetworkManager.DEFAULT_PORT else "%s:%d" % [target_ip, port]
		_set_lan_status("正在连接房主 %s:%d …" % [target_ip, port])
	else:
		_set_lan_status(NetworkManager.last_error_msg, true)

func _int_or(raw: Variant, fallback: int) -> int:
	if typeof(raw) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(raw)):
		return int(raw)
	return fallback

func _make_lan_empty_label() -> Label:
	var lbl := Label.new()
	lbl.text = "正在扫描同 WiFi / 热点下的房间 .\n（暂未发现时，可让房主报出 IP 在下方直连）"
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.58, 0.68, 0.80))
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return lbl

func _update_lan_scan_dots() -> void:
	if lan_empty_label == null or not is_instance_valid(lan_empty_label) or not lan_empty_label.is_visible_in_tree():
		return
	var step := int(floor(menu_time / 0.38)) % LAN_SCAN_DOTS.size()
	if step != _lan_scan_step:
		_lan_scan_step = step
		lan_empty_label.text = "正在扫描同 WiFi / 热点下的房间 %s\n（暂未发现时，可让房主报出 IP 在下方直连）" % LAN_SCAN_DOTS[step]
	lan_empty_label.modulate.a = lerpf(0.78, 1.0, 0.5 + 0.5 * sin(menu_time * 3.2))

func _on_rooms_updated(rooms: Array) -> void:
	if lan_rooms_box == null:
		return
	for c in lan_rooms_box.get_children():
		if c == lan_empty_label and rooms.is_empty():
			continue
		if c == lan_empty_label:
			lan_empty_label = null
		lan_rooms_box.remove_child(c)
		c.queue_free()
	var valid_rooms: Array[Dictionary] = []
	for r in rooms:
		# 畸形条目（非字典 / 缺 IP / 缺端口）单独跳过，不得让一条坏数据中断整批房间刷新。
		if typeof(r) != TYPE_DICTIONARY or not r.has("ip") or not r.has("port"):
			continue
		var rip_raw: Variant = r["ip"]
		var rport_raw: Variant = r["port"]
		if not rip_raw is String or not NetworkManager.valid_room_endpoint(rip_raw, rport_raw):
			continue
		valid_rooms.append(r)
	if valid_rooms.is_empty():
		if lan_empty_label == null or not is_instance_valid(lan_empty_label):
			lan_empty_label = _make_lan_empty_label()
		if lan_empty_label.get_parent() != lan_rooms_box:
			lan_rooms_box.add_child(lan_empty_label)
		lan_rooms_box.move_child(lan_empty_label, 0)
		_lan_scan_step = -1
		_update_lan_scan_dots()
		return
	for r in valid_rooms:
		var rip_raw: String = str(r["ip"])
		var rport_raw: int = int(r["port"])
		var b := Button.new()
		b.custom_minimum_size.y = 44
		b.clip_text = true
		b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		b.add_theme_font_size_override("font_size", 14)
		var stage: Dictionary = GameState.STAGE_META.get(r.get("stage", ""), {})
		var title := str(r.get("name", "")).replace("\n", " ").replace("\r", " ")
		var fmt := _int_or(r.get("format", GameState.MatchFormat.DUEL_1V1), GameState.MatchFormat.DUEL_1V1)
		var format_text := "1v1"
		if fmt == GameState.MatchFormat.TEAM_2V2:
			format_text = "2v2"
		elif fmt == GameState.MatchFormat.FFA_4P:
			format_text = "4P"
		var barrier := "开放" if _int_or(r.get("barrier", 0), 0) == GameState.DomainBarrierMode.OPEN else "封闭"
		var scale := "4.5×" if _int_or(r.get("scale", 0), 0) == GameState.ArenaScaleMode.GIANT else "1×"
		var capacity := 2 if fmt == GameState.MatchFormat.DUEL_1V1 else 4
		var details := "%s  %s  %s·%s  %d/%d人  %s" % [
			stage.get("name", "未知场地"), format_text, barrier, scale,
			_int_or(r.get("players", 1), 1), _int_or(r.get("max_players", capacity), capacity), rip_raw,
		]
		var short_title := title if title.length() <= 10 else title.left(9) + "…"
		b.text = "%s  %s" % [short_title, details]
		b.tooltip_text = "%s  %s:%d" % [title, details, rport_raw]
		_style_button(b, Color(0.08, 0.20, 0.16, 0.90), Color(0.12, 0.32, 0.24, 1.0), Color(0.38, 0.92, 0.66, 0.60), Color(0.70, 1.0, 0.85, 1.0), 6)
		var rip: String = rip_raw; var rport: int = int(rport_raw)
		b.pressed.connect(func():
			AudioManager.play("ui_click")
			_join_room(rip, rport)
		)
		lan_rooms_box.add_child(b)

func _on_remote_char_selected(cid: String) -> void:
	GameState.remote_char_id = cid
	_refresh_lan_matchup()
	if lan_status_label:
		lan_status_label.text = "对手已选：%s" % GameState.get_char(cid)["name"]

func _on_peer_connected(id: int) -> void:
	_refresh_lan_lobby()
	if NetworkManager.is_hosting:
		_set_lan_status("同学已连入！(ID %d) 点【开始联机对战】即可开打！" % id)
	else:
		if NetworkManager.last_join_ip.is_valid_ip_address():
			NetworkManager.save_recent_ip(NetworkManager.last_join_ip)
		_set_lan_status("已成功连入房主房间！等待房主点【开始联机对战】……")

func _on_peer_disconnected(id: int) -> void:
	_refresh_lan_lobby()
	if NetworkManager.is_hosting:
		_set_lan_status("有同学掉线离开（ID %d）。房间仍开着，可让 TA 重新加入，或直接开局由 AI 补位。" % id)
	elif id == 1 or not NetworkManager.is_client_connected:
		_set_lan_status("与房主的连接已断开：房主可能关闭了房间、切出后台或网络波动。可点上方房间或【手动直连加入】重连。", true)
	else:
		_set_lan_status("有玩家离开房间（ID %d），你与房主的连接仍正常。" % id)

func _on_conn_failed() -> void:
	_refresh_lan_lobby()
	if lan_start_btn != null:
		lan_start_btn.disabled = true
	var detail := NetworkManager.last_error_msg.strip_edges()
	if detail.is_empty():
		detail = "连接房主失败：请确认双方在同一 WiFi / 手机热点，且房主已创建房间。"
	_set_lan_status("连接失败：" + detail + "（可直接重试，或点上方【刷新房间】重新查找）", true)

func _on_start_match_rpc(_p1: String, _p2: String) -> void:
	if current_page == Page.LAN and NetworkManager.is_lan_active():
		GameState.reset_round_scores()
		_launch_arena()
