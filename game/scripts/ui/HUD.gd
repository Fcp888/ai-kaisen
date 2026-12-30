extends CanvasLayer
class_name HUD
## 负责战斗 HUD 的节点引用、角色绑定、输入、遮罩和动画生命周期。
## hud/ 中的控件只处理自身绘制，面板和静态辅助脚本都不反向加载 HUD。

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")

# 保留 HUD.SkillDisc 等原有类型名，调用方可继续构造、标注和转换类型。
const CombatHealthBar = preload("res://scripts/ui/hud/CombatHealthBar.gd")
const SlantedMeterBar = preload("res://scripts/ui/hud/SlantedMeterBar.gd")
const OverheadPlate = preload("res://scripts/ui/hud/OverheadPlate.gd")
const DomainClashBar = preload("res://scripts/ui/hud/DomainClashBar.gd")
const SkillDisc = preload("res://scripts/ui/hud/SkillDisc.gd")
const RankStamp = preload("res://scripts/ui/hud/RankStamp.gd")
const MinimapRadar = preload("res://scripts/ui/hud/MinimapRadar.gd")
const FighterHeader = preload("res://scripts/ui/hud/FighterHeader.gd")
const TrainingMeter = preload("res://scripts/ui/hud/TrainingMeter.gd")

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const HudTopBar = preload("res://scripts/ui/hud/HudTopBar.gd")
const HudLayout = preload("res://scripts/ui/hud/HudLayout.gd")
const HudHints = preload("res://scripts/ui/hud/HudHints.gd")
const HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")
const HudTrainingPanel = preload("res://scripts/ui/hud/HudTrainingPanel.gd")
const HudHelpCards = preload("res://scripts/ui/hud/HudHelpCards.gd")
const HudResultPanel = preload("res://scripts/ui/hud/HudResultPanel.gd")
const HudRoster = preload("res://scripts/ui/hud/HudRoster.gd")
const HudScreenEffects = preload("res://scripts/ui/hud/HudScreenEffects.gd")
const HudEventFeed = preload("res://scripts/ui/hud/HudEventFeed.gd")
const HudStageInfo = preload("res://scripts/ui/hud/HudStageInfo.gd")
const HudCombo = preload("res://scripts/ui/hud/HudCombo.gd")

signal rematch_requested()
signal return_lobby_requested()
signal rematch_pressed()
signal menu_pressed()
signal settings_requested()
signal training_toggle_changed(option_key: String, value: Variant)
signal training_reset_pos_requested()
signal touch_move_changed(vec: Vector2)
signal touch_action_triggered(action: String)
signal touch_camera_dragged(delta: Vector2)

## 只存显示状态。角色换位时重新采样，复活、护盾和结界切换仍由当前帧决定。
class _HeaderState:
	var ko := -1
	var status := Vector3i.ZERO
	var domain_text := ""
	var domain_tag := ""
	var domain_color := Color.WHITE
	var domain_tenths := -1
	var domain_urgent := false

var _left_state := _HeaderState.new()
var _right_state := _HeaderState.new()
var _clock_second := -1
var _caption_ping := -1
var _touch_sync_pending := false
var _touch_mode_applied := false

var _combat: Control
var _safe_root: Control
var _fan_layer: Control
var _modal_root: Control
var touch_controls: MobileTouchControls = null
var _touch_mode_enabled: bool = false
var _event_feed: Control
var _event_rows: Array[Label] = []
var _event_times: Array[int] = []
var _stage_intro: Label
var _ko_fade: Tween
var _cutin_fade: Tween
var _cutin_dimmed := false
var _modal_blocked := false
var _pip_alpha := 1.0
var _cinematic := false
var _wins := Vector2i.ZERO
var _goal := 1
var _pop := Vector2.ZERO

const TRAINING_SPOTS := ["中场", "边墙", "高台"]
var _spot_button: Button
var _spot_index := 0
var _meter: TrainingMeter
var _lab: HudTrainingPanel
var _lab_body: VBoxContainer = null
var _lab_toggle_btn: Button = null
var _training_reset_btn: Button = null
var _frame_adv_label: Label = null
var last_frame_advantage: int = 0
var _previous_p2_stun: float = 0.0
var _lab_collapsed: bool = false
var _last_hit_damage := 0.0
var _lab_values: Array[Label] = []
var _training_peak_dps: float = 0.0
var _training_display := Vector4i(-1, -1, -1, -1)
var _hit_kind := ""
var _hit_display := Vector3i(-1, -1, -1)
var _dps_heading: Label
var _dummy_mode := 0
const DUMMY_NAMES := ["站立", "闪避", "切磋"]

const VICTORY_QUOTES := {
	"whale": ["想了三步，只用了一步。", "这招省了不少算力。", "推到最后，还是直拳。"],
	"claude": ["恕我直言，起手太明显了。", "我再核对了一遍，确实能打断。", "多谢。最后一拳我就不改了。"],
	"chatgpt": ["简短版：你又往左闪了。", "要我把这套连招拆开讲吗？", "你上次也这么起手，我记得。"],
	"gemini": ["听见脚步，我就知道你要跳。", "画面没看清，声音够了。", "换个角度，破绽就明显了。"],
}
const PING_COLOR = HudStageInfo.PING_COLOR
const SETTINGS_TEXT_PC := "⚙ 设置 [Esc]"
const SETTINGS_TEXT_TOUCH := "⚙ 设置"
const HELP_TEXT_PC := "? [F1]"
const HELP_TEXT_TOUCH := "? 技能"
const RESULT_RANK_STYLES := {
	"S+": {"color": Color("#FFD15C"), "epithet": "绝世压制"},
	"S": {"color": Color("#F2A93B"), "epithet": "酣畅制胜"},
	"A": {"color": Color("#4FE6F2"), "epithet": "稳健交锋"},
	"B": {"color": Color("#A7C4E4"), "epithet": "再接再厉"},
}

var settings_btn: Button
var _help_btn: Button = null
var _touch_mute_btn: Button = null
var _last_bgm_muted: bool = false
var _help_card: PanelContainer
var _tip_card: PanelContainer
var _tip_title: Label
var _tip_body: Label
var _help_keys: Label
var _skill_rows := {}
var _hover_slot := ""

const COMBO_RANK_COLORS = HudCombo.COMBO_RANK_COLORS
var _combo_view: HudCombo = HudCombo.new()
var _combo_tween: Tween
var _combo_dmg_tween: Tween = null
var _combo_damage: float = 0.0
var _combo_damage_base: float = 0.0
var _combo_dmg_count: int = 0
var _combo_dmg_prop_count: int = 0
var _combo_dmg_bounce_count: int = 0
var _combo_rank: Label
var _edges: Control
var _urgency := 0.0
const HIT_DIRECTION_MAX := 4
const HIT_DIRECTION_DURATION := 0.48
var _hit_directions: Array[Dictionary] = []

const ALLY_COLOR = HudRoster.ALLY_COLOR
const ENEMY_COLOR = HudRoster.ENEMY_COLOR
const SLOT_COLORS = HudRoster.SLOT_COLORS
const LOCK_COLOR = HudStyle.LOCK_COLOR

var p1: FighterController = null
var p2: FighterController = null
var all_fighters: Array[FighterController] = []
var _local_fighter: FighterController
var _minimap: MinimapRadar = null
var _minimap_should_show: bool = false
var _plate_layer: Control
var _plates: Array[OverheadPlate] = []
var _stage_caption := ""
var _alive_caption_sig: String = ""
var _alive_counts := Vector3i.ZERO
var _caption_scale := -1
var _caption_lan_active := false
var extra_fighters: Array[FighterController] = []
var extra_cards_box: VBoxContainer = null
var extra_bars: Array[Dictionary] = []

const STAMINA_MINT = HudMeters.STAMINA_MINT
const STAMINA_AMBER = HudMeters.STAMINA_AMBER
const STAMINA_CORAL = HudMeters.STAMINA_CORAL
var stamina_bar: ProgressBar = null
var _stamina_fill: StyleBoxFlat

var p1_hp: ProgressBar
var p2_hp: ProgressBar
var p1_hp_ghost: ProgressBar   # P1 延迟残影掉血条（暖黄）
var p2_hp_ghost: ProgressBar   # P2 延迟残影掉血条（白红）
var p1_mp: ProgressBar
var p1_ult: ProgressBar
var p2_ult: ProgressBar
var p1_name: Label
var p2_name: Label
var _p1_base_title: String = ""
var _p2_base_title: String = ""
var _top_bar_box: HBoxContainer = null
var _top_mid_panel: PanelContainer = null
var timer_label: Label
var _spectator_hint: Label = null
var ping_label: Label
var _lan_status := ""
var combo_label: Label
var _combo_dmg_label: Label = null
var banner_label: Label
var banner_timer: float = 0.0
var _banner_color: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _banner_tween: Tween
var _result_tween: Tween
var skill_cards: Dictionary = {}
var result_panel: PanelContainer
var result_title: Label
var result_sub: Label
var _result_quote: Label
var _result_mvp: Label
var _result_rank_stamp: RankStamp = null
var _result_rank_tween: Tween = null
var _result_stats: HBoxContainer
var _stat_values: Array[Label] = []
var _rematch: Button
var _peak_combo := 0
var _domain_count := 0
var _domain_fired := false
var _duel_target: FighterController
var _last_hp := 0.0
var _duel_damage := 0.0
var _elapsed := 0.0
var melee_title_label: Label = null
var hint_line1: Label = null
var hint_line2: Label = null
var keybind_panel: KeybindPanel = null
var camera_settings_panel: CameraSettingsPanel = null
var lock_badge: PanelContainer = null
var lock_badge_label: Label = null
var air_badge: PanelContainer = null
var air_badge_label: Label = null
var air_badge_style: StyleBoxFlat = null

const AIR_BORDER_FULL = HudHints.AIR_BORDER_FULL
const AIR_BORDER_DASH_ONLY = HudHints.AIR_BORDER_DASH_ONLY
const AIR_BORDER_EMPTY = HudHints.AIR_BORDER_EMPTY

var keybind_btn: Button = null
var camera_settings_btn: Button = null
var melee_disc: SkillDisc = null
var _hint_bg: PanelContainer = null
var _is_locked_ui: bool = true
var _lock_target_name_ui: String = ""
var _melee_flash: float = 0.0
var _melee_prev_state: String = ""
var _melee_prev_step: int = 0
var _bound_char_id: String = ""
var _touch_ult_fighter: FighterController = null
var _touch_ult_char_id: String = ""
var _movement_readout: HudSkillFan.MovementReadout
var _skill_costs: Dictionary = {}
var _pending_skills: Dictionary = {}
var _fan_dirty := true
var _last_charge := -1.0
var _skills_cleared := false

# 领域对顶拉锯条与当前生效领域徽章
var domain_clash_bar: DomainClashBar = null
var p1_domain_badge: PanelContainer = null
var p2_domain_badge: PanelContainer = null
var p1_status_badge: PanelContainer = null
var p2_status_badge: PanelContainer = null

# 延迟残影血条状态
var p1_ghost_val: float = -1.0
var p2_ghost_val: float = -1.0
var p1_ghost_delay: float = 0.0
var p2_ghost_delay: float = 0.0

const SLOT_ACTIONS = HudSkillFan.SLOT_ACTIONS

# 全屏氛围暗角叠加层
var fx_rect: ColorRect = null
var fx_mat: ShaderMaterial = null
var fx_mode: int = 0            # 0=无 1=封禁 2=算力过载 3=大招闪光 4=按量计费 5=合规审查
var fx_intensity: float = 0.0
var fx_time: float = 0.0
var fx_flash_left: float = 0.0  # ult_flash 0.2s 自动衰减
var _fx_sent_mode := -1
var _fx_sent_intensity := -1.0

var ui_time: float = 0.0

func _ready() -> void:
	_build_ui()
	keybind_panel = KeybindPanel.new()
	add_child(keybind_panel)
	keybind_panel.visibility_changed.connect(_refresh_touch_active)
	camera_settings_panel = CameraSettingsPanel.new()
	add_child(camera_settings_panel)
	camera_settings_panel.visibility_changed.connect(_refresh_touch_active)
	KeybindManager.bindings_changed.connect(_refresh_keybind_labels)
	_apply_safe_area()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	if GameState.has_signal("touch_mode_changed") and not GameState.is_connected("touch_mode_changed", _on_touch_mode_changed):
		GameState.connect("touch_mode_changed", _on_touch_mode_changed)
	# 初始触控模式与 GameState 同步（AUTO 手机自动开 / ALWAYS_ON 强制开 / ALWAYS_OFF 关闭）
	var touch_init := false
	if GameState.has_method("is_touch_controls_active"):
		touch_init = bool(GameState.call("is_touch_controls_active"))
	_apply_touch_mode(touch_init)

func _disconnect_fighters() -> void:
	if is_instance_valid(_local_fighter) and _local_fighter.combo_changed.is_connected(_on_combo_changed):
		_local_fighter.combo_changed.disconnect(_on_combo_changed)
	if is_instance_valid(_duel_target) and _duel_target.hp_changed.is_connected(_track_duel_hp):
		_duel_target.hp_changed.disconnect(_track_duel_hp)

func _exit_tree() -> void:
	_disconnect_fighters()
	_clear_events()
	for tween: Tween in [_ko_fade, _cutin_fade, _banner_tween, _result_tween, _result_rank_tween, _combo_tween, _combo_dmg_tween]:
		if tween != null and tween.is_valid():
			tween.kill()
	_ko_fade = null
	_cutin_fade = null
	_banner_tween = null
	_result_tween = null
	_result_rank_tween = null
	_combo_tween = null
	_combo_dmg_tween = null
	if is_instance_valid(KeybindManager) and KeybindManager.bindings_changed.is_connected(_refresh_keybind_labels):
		KeybindManager.bindings_changed.disconnect(_refresh_keybind_labels)
	if is_instance_valid(GameState) and GameState.touch_mode_changed.is_connected(_on_touch_mode_changed):
		GameState.touch_mode_changed.disconnect(_on_touch_mode_changed)
	if is_instance_valid(keybind_panel) and keybind_panel.visibility_changed.is_connected(_refresh_touch_active):
		keybind_panel.visibility_changed.disconnect(_refresh_touch_active)
	if is_instance_valid(camera_settings_panel) and camera_settings_panel.visibility_changed.is_connected(_refresh_touch_active):
		camera_settings_panel.visibility_changed.disconnect(_refresh_touch_active)
	var vp := get_viewport()
	if is_instance_valid(vp) and vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.disconnect(_on_viewport_size_changed)
	_hit_directions.clear()
	_pending_skills.clear()
	_banner_color = Color(-1.0, -1.0, -1.0, -1.0)
	# 复位三套遮罩状态位：HUD 被 remove_child 后若再次 add_child，不得带着旧暗场 / 特写 / 模态封锁重入。
	_cutin_dimmed = false
	_cinematic = false
	_modal_blocked = false

# ====================== 手机横屏 SafeArea 安全区 ======================

func _apply_safe_area() -> void:
	if _combat == null or _safe_root == null:
		return
	var insets := HudLayout.safe_insets(self)
	for target: Control in [_safe_root, _modal_root]:
		target.offset_left = insets.x
		target.offset_top = insets.y
		target.offset_right = -insets.z
		target.offset_bottom = -insets.w
	_fit_responsive_hud()
	_fit_hud_modals()
	_layout_fan()
	_queue_touch_skill_sync()

## 窄屏/小屏安全适配：仅在逻辑宽度 < 1040px 时收紧顶栏边距与对顶条/横幅半宽，保持 1280/1600 桌面与 20:9 手机契约不变。
func _fit_responsive_hud() -> void:
	if _safe_root == null:
		return
	var safe_w := _safe_root.size.x
	if safe_w <= 1.0:
		return
	var narrow := safe_w < 1040.0
	if is_instance_valid(_top_bar_box):
		var pad := 16.0 if narrow else 36.0
		if not is_equal_approx(_top_bar_box.offset_left, pad):
			_top_bar_box.offset_left = pad
			_top_bar_box.offset_right = -pad
		var sep := 12 if narrow else 24
		if _top_bar_box.get_theme_constant("separation") != sep:
			_top_bar_box.add_theme_constant_override("separation", sep)
	if is_instance_valid(domain_clash_bar):
		var half_clash := minf(320.0, safe_w * 0.42)
		if not is_equal_approx(domain_clash_bar.offset_right, half_clash):
			domain_clash_bar.offset_left = -half_clash
			domain_clash_bar.offset_right = half_clash
	if is_instance_valid(banner_label):
		var half_banner := minf(450.0, safe_w * 0.46)
		if not is_equal_approx(banner_label.offset_right, half_banner):
			banner_label.offset_left = -half_banner
			banner_label.offset_right = half_banner

func _fit_hud_modals() -> void:
	HudLayout.fit_modals(_modal_root, _help_card, result_panel)

func _layout_fan() -> void:
	if not is_instance_valid(_fan_layer):
		return
	_fan_layer.pivot_offset = _fan_layer.size
	_fan_layer.scale = Vector2.ONE * MobileTouchControls.layout_scale_for(_safe_root.size)

func _on_viewport_size_changed() -> void:
	_apply_safe_area()

# ====================== 手机多指触控层（MobileTouchControls） ======================

## 触控模式预览开关（供设置面板 / PC 预览测试直接调用）；与 GameState.touch_mode_changed 等效
func set_touch_controls_preview(enabled: bool) -> void:
	_apply_touch_mode(enabled)

func _on_touch_mode_changed(enabled: Variant = true) -> void:
	_apply_touch_mode(bool(enabled))

func _apply_touch_mode(enabled: bool) -> void:
	if _touch_mode_applied and _touch_mode_enabled == enabled:
		return
	_touch_mode_applied = true
	_touch_mode_enabled = enabled
	if stamina_bar != null:
		stamina_bar.offset_top = -54.0 if enabled else -36.0
		stamina_bar.offset_bottom = -44.0 if enabled else -28.0
	# 触控模式下隐藏 PC 底部两行键盘提示、键位设置按钮与键盘锁敌徽章，避免与虚拟摇杆/技能盘重叠
	if _hint_bg != null:
		_hint_bg.visible = not enabled
	if keybind_btn != null:
		keybind_btn.visible = not enabled
	if camera_settings_btn != null:
		camera_settings_btn.visible = not enabled
	if lock_badge != null:
		lock_badge.visible = not enabled
	_apply_touch_top_buttons(enabled)
	_layout_minimap_for_mode()
	_refresh_minimap_visibility()
	_refresh_touch_active()
	if enabled and touch_controls != null:
		_queue_touch_skill_sync()
	# 右上按钮文案 + 右下技能盘微标在 PC 键名 / 手游微标间即时切换
	_refresh_keybind_labels()

## 真手游模式零 PC 键帽穿帮：右上角按钮去掉键盘快捷键后缀并略微加宽/加高最小点击区；退出触控立即还原 PC 文案
func _apply_touch_top_buttons(enabled: bool) -> void:
	_refresh_training_spot_text()
	if _training_reset_btn != null:
		_training_reset_btn.text = "重置站位" if enabled else "重置站位 [F2]"
	if settings_btn != null:
		settings_btn.text = SETTINGS_TEXT_TOUCH if enabled else SETTINGS_TEXT_PC
		settings_btn.custom_minimum_size = Vector2(92, 42) if enabled else Vector2.ZERO
		settings_btn.add_theme_font_size_override("font_size", 16 if enabled else 14)
	if _help_btn != null:
		_help_btn.text = HELP_TEXT_TOUCH if enabled else HELP_TEXT_PC
		_help_btn.custom_minimum_size = Vector2(78, 42) if enabled else Vector2.ZERO
		_help_btn.add_theme_font_size_override("font_size", 16 if enabled else 14)
	if _touch_mute_btn != null:
		_touch_mute_btn.visible = enabled
		_refresh_touch_mute()

func _toggle_touch_mute() -> void:
	AudioManager.set_bgm_muted(not AudioManager.bgm_muted)
	if not AudioManager.sfx_muted:
		AudioManager.play("ui_click")
	_refresh_touch_mute()

func _refresh_touch_mute() -> void:
	_last_bgm_muted = AudioManager.bgm_muted
	_touch_mute_btn.text = "♪ 静" if _last_bgm_muted else "♪ 音"
	var tint := Color("#94A3B8") if _last_bgm_muted else Color("#FFD166")
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		_touch_mute_btn.add_theme_color_override(key, tint)

## 触控模式开启时把圆形战术小地图挪到左上血条下方安全区，避开左下虚拟摇杆
func _layout_minimap_for_mode() -> void:
	if _minimap == null:
		return
	_minimap.layout_for_touch(_touch_mode_enabled)

func set_modal_blocked(blocked: bool) -> void:
	if _modal_blocked == blocked:
		return
	_modal_blocked = blocked
	_refresh_touch_active()

func _touch_blocked() -> bool:
	return _cutin_dimmed or _cinematic or _modal_blocked or (result_panel != null and result_panel.visible) or help_card_visible() or (keybind_panel != null and keybind_panel.visible) or (camera_settings_panel != null and camera_settings_panel.visible)

## 统一刷新触控层开关：过场暗场 / 特写 KO / 结算卡 / 帮助卡时强制 reset_touches 并隐藏，防止卡键
func _refresh_touch_active() -> void:
	if not is_instance_valid(touch_controls):
		return
	var modal := help_card_visible() or (is_instance_valid(result_panel) and result_panel.visible)
	_modal_root.mouse_filter = Control.MOUSE_FILTER_STOP if modal else Control.MOUSE_FILTER_IGNORE
	var active := _touch_mode_enabled and not _touch_blocked()
	if not active:
		touch_controls.reset_touches()
	touch_controls.set_controls_active(active)

func _reset_touch_ult_ready() -> void:
	_touch_ult_fighter = null
	_touch_ult_char_id = ""
	if touch_controls != null and is_instance_valid(touch_controls) and touch_controls.has_method("set_ult_ready_state"):
		touch_controls.set_ult_ready_state(false, false)

func _queue_touch_skill_sync() -> void:
	if not _touch_sync_pending:
		_touch_sync_pending = true
		call_deferred("_sync_touch_skill_rects")

## 把右下 5 个 SkillDisc 的圆形热区同步给触控层（右手多指直接点按技能轮盘）
func _sync_touch_skill_rects() -> void:
	_touch_sync_pending = false
	if touch_controls == null or not is_instance_valid(touch_controls) or not touch_controls.is_inside_tree():
		return
	_layout_fan()
	HudSkillFan.sync_touch_rects(touch_controls, _fan_layer, melee_disc, skill_cards)

func _on_touch_move_changed(vec: Vector2) -> void:
	touch_move_changed.emit(vec)

func _on_touch_action_triggered(action: String) -> void:
	touch_action_triggered.emit(action)

func _on_touch_camera_dragged(delta: Vector2) -> void:
	touch_camera_dragged.emit(delta)

func _build_ui() -> void:
	var root := Control.new()
	_combat = root
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 手机横屏安全区根容器：所有战斗 HUD 内容挂在其下，由 _apply_safe_area() 动态内缩（PC 下全 0 零变化）
	_safe_root = Control.new()
	_safe_root.name = "SafeAreaRoot"
	_safe_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_safe_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_safe_root)
	root = _safe_root

	_plate_layer = Control.new()
	_plate_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plate_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edges = Control.new()
	_edges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edges.set_anchors_preset(Control.PRESET_FULL_RECT)
	_edges.draw.connect(_draw_edges)
	root.add_child(_edges)
	root.add_child(_plate_layer)
	extra_cards_box = HudRoster.make_card_stack(root)
	_event_feed = HudEventFeed.build(root)
	stamina_bar = HudMeters.make_stamina_bar(root)
	_stamina_fill = stamina_bar.get_theme_stylebox("fill") as StyleBoxFlat
	_build_top_bar(root)
	_spectator_hint = HudLayout.make_spectator_hint(root)
	_build_combo_and_banner(root)
	_build_hints(root)

	_minimap = MinimapRadar.new()
	_minimap.layout_for_touch(false)
	root.add_child(_minimap)
	_fan_layer = Control.new()
	_fan_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fan_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_fan_layer)
	melee_disc = HudSkillFan.build(_fan_layer, skill_cards)
	melee_title_label = melee_disc.key_label
	_build_training(root)
	_modal_root = Control.new()
	_modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_modal_root)
	_build_cards(root)
	_build_touch_controls()
	_build_result_panel()

	fx_rect = HudScreenEffects.make_overlay()
	fx_mat = fx_rect.material as ShaderMaterial
	add_child(fx_rect)
	move_child(_modal_root, get_child_count() - 1)

func _build_top_bar(root: Control) -> void:
	var top := HudTopBar.new()
	top.build(root, SETTINGS_TEXT_PC, HELP_TEXT_PC, PING_COLOR)
	_top_bar_box = top.top_container
	_top_mid_panel = top.mid_panel
	p1_domain_badge = top.left_header.domain
	p1_status_badge = top.left_header.status
	p1_name = top.left_header.title
	p1_hp_ghost = top.p1_hp_ghost
	p1_hp = top.p1_hp
	p1_mp = top.p1_mp
	p1_ult = top.p1_ult
	timer_label = top.timer_label
	ping_label = top.ping_label
	timer_label.draw.connect(_draw_round_pips)
	p2_domain_badge = top.right_header.domain
	p2_status_badge = top.right_header.status
	p2_name = top.right_header.title
	p2_hp_ghost = top.p2_hp_ghost
	p2_hp = top.p2_hp
	p2_ult = top.p2_ult
	domain_clash_bar = top.domain_clash_bar
	settings_btn = top.settings_btn
	_help_btn = top.help_btn
	_touch_mute_btn = top.touch_mute_btn
	settings_btn.pressed.connect(_request_settings)
	_help_btn.pressed.connect(toggle_help_card)
	_touch_mute_btn.pressed.connect(_toggle_touch_mute)

func _build_combo_and_banner(root: Control) -> void:
	_combo_view.build(root)
	combo_label = _combo_view.label
	_combo_rank = _combo_view.rank
	_combo_dmg_label = _combo_view.damage_label

	# 屏幕中央大字横幅（FIGHT! / 领域展开 / K.O.!）
	banner_label = Label.new()
	banner_label.set_anchors_preset(Control.PRESET_CENTER)
	banner_label.offset_left = -450; banner_label.offset_right = 450; banner_label.offset_top = -120; banner_label.offset_bottom = -20
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.add_theme_font_size_override("font_size", 58)
	banner_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	banner_label.add_theme_constant_override("outline_size", 10)
	banner_label.text = ""
	add_child(banner_label)
	banner_label.resized.connect(func(): banner_label.pivot_offset = banner_label.size * 0.5)

func _build_hints(root: Control) -> void:
	var hints := HudHints.new()
	hints.build(root)
	_hint_bg = hints.hint_bg
	hint_line1 = hints.hint_line1
	hint_line2 = hints.hint_line2
	lock_badge = hints.lock_badge
	lock_badge_label = hints.lock_badge_label
	keybind_btn = hints.keybind_btn
	keybind_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		if keybind_panel:
			keybind_panel.open_panel()
	)
	camera_settings_btn = hints.camera_settings_btn
	camera_settings_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		if camera_settings_panel:
			camera_settings_panel.open_panel()
	)
	air_badge = hints.air_badge
	air_badge_label = hints.air_badge_label
	air_badge_style = hints.air_badge_style
	update_air_charges(2, 2, 1, 1)

func _build_training(root: Control) -> void:
	var panel := HudTrainingPanel.new()
	_lab = panel
	root.add_child(_lab)
	panel.build(_lab_values, DUMMY_NAMES[0], training_toggle_changed)
	_lab_body = panel.body
	_lab_toggle_btn = panel.toggle_button
	_frame_adv_label = panel.frame_adv_label
	_dps_heading = panel.dps_heading
	_training_reset_btn = panel.reset_button
	_spot_button = panel.spot_button
	_meter = panel.meter
	_lab_toggle_btn.pressed.connect(_toggle_training_panel_collapsed)
	var dummy := panel.dummy_button
	dummy.pressed.connect(func():
		_dummy_mode = (_dummy_mode + 1) % DUMMY_NAMES.size()
		dummy.text = "木桩: " + DUMMY_NAMES[_dummy_mode]
		training_toggle_changed.emit("dummy_mode", _dummy_mode)
	)
	_training_reset_btn.pressed.connect(func():
		clear_training_hit_telemetry()
		training_reset_pos_requested.emit()
	)
	_spot_button.pressed.connect(cycle_training_spot)
	set_training_spot(0)
	update_training_stats(0, 0, 0)
	set_training_visible(false)

func _build_cards(root: Control) -> void:
	var cards := HudHelpCards.new()
	cards.build(root, _modal_root, _skill_rows)
	_tip_card = cards.tip_card
	_tip_title = cards.tip_title
	_tip_body = cards.tip_body
	_help_card = cards.help_card
	_help_keys = cards.help_keys
	_help_card.resized.connect(_fit_hud_modals)
	_help_card.visibility_changed.connect(_refresh_touch_active)
	cards.close_button.pressed.connect(toggle_help_card)

func _build_touch_controls() -> void:
	# ── 手机多指触控层：加入 _combat（位于技能轮盘之上、result_panel 之下），默认隐藏 ──
	touch_controls = MobileTouchControls.new()
	touch_controls.name = "MobileTouchControls"
	touch_controls.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat.add_child(touch_controls)
	touch_controls.training_panel = _lab
	_movement_readout = skill_cards["Q"]["movement"]
	_movement_readout.touch = touch_controls
	touch_controls.move_vector_changed.connect(_on_touch_move_changed)
	touch_controls.action_triggered.connect(_on_touch_action_triggered)
	touch_controls.camera_dragged.connect(_on_touch_camera_dragged)
	touch_controls.set_controls_active(false)

func _build_result_panel() -> void:
	var panel := HudResultPanel.new()
	result_panel = panel
	_modal_root.add_child(result_panel)
	result_panel.resized.connect(_fit_hud_modals)
	result_panel.visibility_changed.connect(_on_result_visibility_changed)
	panel.build(_stat_values)
	result_title = panel.title_label
	result_sub = panel.subtitle_label
	_result_quote = panel.quote_label
	_result_mvp = panel.mvp_label
	_result_rank_stamp = panel.rank_stamp
	_result_stats = panel.stats_row
	_rematch = panel.rematch_button
	_rematch.pressed.connect(func():
		if _rematch.disabled or NetworkManager.is_lan_active():
			return
		AudioManager.play("ui_click")
		_reset_touch_ult_ready()
		rematch_requested.emit()
		rematch_pressed.emit()
	)
	panel.lobby_button.pressed.connect(func():
		AudioManager.play("ui_click")
		return_lobby_requested.emit()
		menu_pressed.emit()
	)

func _on_result_visibility_changed() -> void:
	if result_panel.visible:
		_clear_events()
		set_spectator_hint("")
		_hit_directions.clear()
	_refresh_minimap_visibility()
	_refresh_touch_active()
	_refresh_air_badge_visibility()

func bind_fighters(fp1: FighterController, fp2: FighterController) -> void:
	bind_all_fighters([fp1, fp2])

func bind_all_fighters(roster: Array[FighterController]) -> void:
	_reset_match_ui()
	all_fighters = []
	for f in roster:
		if is_instance_valid(f) and not f.is_queued_for_deletion() and not all_fighters.has(f):
			all_fighters.append(f)
	touch_controls.set_target_switch_visible(all_fighters.size() > 2)
	if not NetworkManager.is_lan_active():
		_lan_status = ""
	_update_alive_caption(true)
	timer_label.queue_redraw()
	set_cinematic_ko(false)
	extra_fighters.clear()
	extra_bars.clear()
	_plates.clear()
	for box in [_plate_layer, extra_cards_box]:
		for child in box.get_children():
			child.hide()
			child.queue_free()
	_plate_layer.visible = all_fighters.size() > 2
	extra_cards_box.visible = all_fighters.size() > 2
	if _combo_view != null:
		_combo_view.set_compact_mode(all_fighters.size() > 2)
	if all_fighters.size() < 2:
		p1 = null
		p2 = null
		_local_fighter = null
		_reset_combo_damage_state()
		_update_status_badges()
		_refresh_keybind_labels()
		return

	# 联机槽位以房主为准。只调整 HUD 副本，让本地玩家的蓝条和技能始终对应。
	_local_fighter = all_fighters[0]
	for f in all_fighters:
		if is_instance_valid(f) and f.is_local_player:
			_local_fighter = f
			break
	if all_fighters.size() > 2 and _local_fighter != all_fighters[0]:
		all_fighters[all_fighters.find(_local_fighter)] = all_fighters[0]
		all_fighters[0] = _local_fighter
	p1 = all_fighters[0]
	p2 = all_fighters[1]
	_reset_combo_damage_state()
	p1_ghost_val = -1.0; p2_ghost_val = -1.0
	p1_ghost_delay = 0.0; p2_ghost_delay = 0.0
	if p1_hp is CombatHealthBar:
		(p1_hp as CombatHealthBar).reset_state()
	if p2_hp is CombatHealthBar:
		(p2_hp as CombatHealthBar).reset_state()
	HudRoster.bind_top_bar(p1, p1_name, p1_hp, _local_fighter, p1, all_fighters.size())
	HudRoster.bind_top_bar(p2, p2_name, p2_hp, _local_fighter, p1, all_fighters.size())
	_p1_base_title = HudRoster.fighter_title(p1, all_fighters.size())
	_p2_base_title = HudRoster.fighter_title(p2, all_fighters.size())
	_update_status_badges()
	set_lock_mode(_local_fighter.lock_on)
	_local_fighter.combo_changed.connect(_on_combo_changed)
	if all_fighters.size() == 2:
		_duel_target = p2 if _local_fighter == p1 else p1
		_last_hp = _duel_target.hp
		_duel_target.hp_changed.connect(_track_duel_hp)
	_refresh_keybind_labels()
	if all_fighters.size() > 2:
		_bind_multiplayer_overlays()

func _reset_match_ui() -> void:
	# 撤销上一局持有的输入与动画，外部设置面板仍然拥有 _modal_blocked。
	_left_state = _HeaderState.new()
	_right_state = _HeaderState.new()
	_clock_second = -1
	_pending_skills.clear()
	touch_controls.reset_touches()
	for tween: Tween in [_result_tween, _result_rank_tween, _banner_tween]:
		if tween != null and tween.is_valid():
			tween.kill()
	_result_tween = null
	_result_rank_tween = null
	_banner_tween = null
	result_panel.hide()
	set_cutin_dim(false)
	banner_timer = 0.0
	banner_label.text = ""
	banner_label.scale = Vector2.ONE
	_banner_color = Color(-1.0, -1.0, -1.0, -1.0)
	_melee_flash = 0.0
	_melee_prev_state = ""
	_melee_prev_step = 0
	_urgency = 0.0
	_bound_char_id = ""
	clear_domain_badges()
	domain_clash_bar.hide()
	domain_clash_bar.reset_state()
	clear_training_frames()
	update_training_stats(0.0, 0.0, 0.0)
	clear_training_hit_telemetry()
	if GameState.mode != GameState.GameMode.TRAINING:
		set_training_visible(false)
	HudSkillFan.reset_cooldowns(skill_cards)
	_reset_touch_ult_ready()
	_clear_events()
	_hit_directions.clear()
	if _edges != null:
		_edges.queue_redraw()
	set_spectator_hint("")
	_minimap_should_show = false
	if _minimap != null:
		_minimap.clear_snapshot()
	_refresh_minimap_visibility()
	_disconnect_fighters()
	_duel_target = null
	_duel_damage = 0.0
	_peak_combo = 0
	_domain_count = 0
	_domain_fired = false
	_elapsed = 0.0
	_on_combo_changed(0)
	_help_card.hide()
	_tip_card.hide()
	_refresh_touch_active()

func _bind_multiplayer_overlays() -> void:
	for f in all_fighters:
		if not is_instance_valid(f) or f.is_local_player:
			continue
		var prefix := "P%d" % (f.fighter_slot + 1)
		if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
			prefix = "友" if f.team_id == _local_fighter.team_id else "敌"
		var color := HudRoster.fighter_color(f, _local_fighter)
		var plate := OverheadPlate.new(f, "%s·%s" % [prefix, GameState.get_char(f.char_id)["short"]], color)
		_plate_layer.add_child(plate)
		_plates.append(plate)
		if f != p1 and f != p2:
			extra_fighters.append(f)
			var title := HudRoster.fighter_title(f, all_fighters.size())
			extra_bars.append(HudRoster.add_extra_card(extra_cards_box, f, color, title))

func _update_extra_title(entry: Dictionary, f: FighterController, is_ko: bool) -> void:
	HudRoster.update_extra_title(entry, f, is_ko)

func _process(delta: float) -> void:
	if all_fighters.size() > 2:
		_update_alive_caption()
	if _touch_mode_enabled and _last_bgm_muted != AudioManager.bgm_muted:
		_refresh_touch_mute()
	_update_status_badges()
	if not _event_rows.is_empty():
		_update_events()
	ui_time += delta
	if _minimap != null and _minimap.visible:
		_minimap.anim_time = ui_time
		_minimap.queue_redraw()
	if _goal > 1 and all_fighters.size() <= 2:
		if _pop != Vector2.ZERO or _wins.x == _goal - 1 or _wins.y == _goal - 1:
			_pop = (_pop - Vector2.ONE * delta).max(Vector2.ZERO)
			timer_label.queue_redraw()
	_update_hover()
	_update_edges(delta)
	_update_bars(delta)
	_update_combo_damage()
	_update_skills(delta)
	_sync_combo_decay()
	_update_training_telemetry()
	if banner_timer > 0.0:
		banner_timer -= delta
		if banner_timer <= 0.0:
			banner_label.text = ""
	_update_screen_fx(delta)

func _valid_local_fighter() -> FighterController:
	return _local_fighter if is_instance_valid(_local_fighter) else null

## 复用 Range 实际显示值作缓存。先改上限再比较当前值，避免上限缩小时重复钳制。
func _sync_meter(bar: ProgressBar, amount: float, limit: float) -> bool:
	if bar.value == amount and bar.max_value == limit:
		return false
	var maximum := HudMeters.meter_max(limit)
	var changed := bar.max_value != maximum
	if changed:
		bar.max_value = maximum
	var next := HudMeters.meter_value(amount, limit)
	if bar.step > 0.0:
		next = clampf(snappedf(next, bar.step), 0.0, maximum)
	if bar.value != next:
		bar.value = next
		changed = true
	return changed

func _sync_resource_bar(bar: ProgressBar, amount: float, limit: float) -> void:
	var changed := _sync_meter(bar, amount, limit)
	var meter := bar as SlantedMeterBar
	if meter == null:
		return
	# 静止的斜槽保留绘制命令，只有满能扫光需要子控件逐帧重绘。
	var sweeping := meter.sweep_enabled and meter.value >= 100.0
	if meter.is_processing() != sweeping:
		meter.set_process(sweeping)
	if changed and not sweeping:
		meter.queue_redraw()

func _update_bars(delta: float) -> void:
	if is_instance_valid(p1):
		_sync_resource_bar(p1_mp, p1.mp, p1.max_mp)
		_sync_resource_bar(p1_ult, p1.ult, p1.max_ult)
		_sync_hp_visual_state(p1, p1_hp, p1_hp_ghost, true)
		var ko := int(p1.is_dead or p1.hp <= 0.0)
		if _left_state.ko != ko:
			_left_state.ko = ko
			HudRoster.sync_top_bar_ko(p1_name.get_parent() as Control, p1_name, [p1_hp, p1_mp, p1_ult], p1, _p1_base_title)
	if is_instance_valid(p2):
		_sync_resource_bar(p2_ult, p2.ult, p2.max_ult)
		_sync_hp_visual_state(p2, p2_hp, p2_hp_ghost, false)
		var ko := int(p2.is_dead or p2.hp <= 0.0)
		if _right_state.ko != ko:
			_right_state.ko = ko
			HudRoster.sync_top_bar_ko(p2_name.get_parent() as Control, p2_name, [p2_hp, p2_ult], p2, _p2_base_title)

	var me := _valid_local_fighter()
	if not _plates.is_empty():
		HudRoster.update_plates(_plate_layer, _plates, get_viewport().get_camera_3d(), result_panel.visible)
	if _spectator_hint != null and _spectator_hint.visible:
		_layout_spectator_hint()
	if stamina_bar != null:
		var has_stamina: bool = me != null and is_instance_valid(me.parkour)
		var stamina := me.parkour.stamina if has_stamina else 100.0
		if stamina_bar.visible != (stamina < 99.0) or (stamina_bar.visible and stamina_bar.value != stamina):
			HudMeters.update_stamina(stamina_bar, _stamina_fill, stamina)
	if not extra_bars.is_empty():
		HudRoster.update_extra_bars(extra_bars, me, _is_locked_ui, delta)

## 格斗血条状态同步：护盾青白细框 / 濒死满能量「反杀领域!」徽标，并同步兼容字段残影值（真实残影在血条内部绘制）
func _sync_hp_visual_state(f: FighterController, hp_bar: ProgressBar, ghost_bar: ProgressBar, is_p1: bool) -> void:
	var changed := _sync_meter(hp_bar, f.hp, f.max_hp)
	var cb := hp_bar as CombatHealthBar
	if cb == null:
		return
	var shield := f.shield_timer > 0.0
	var critical := f.hp > 0.0 and f.hp < f.max_hp * 0.28 and f.ult >= 100.0
	if cb.shield_active != shield or cb.critical_ult_ready != critical:
		cb.shield_active = shield
		cb.critical_ult_ready = critical
		changed = true
	# 掉血、复活、重绑先让子控件采样一帧。残影悬停和回血高光都要跑到收尾。
	var animating := changed or shield or cb.value < cb.max_value * CombatHealthBar.NEAR_DEATH_RATIO \
		or cb.ghost_value < 0.0 or cb.ghost_value > cb.value + 0.01 or cb.heal_flash > 0.0 \
		or cb.hit_flash > 0.0 or cb.burst_display_left > 0.0 or cb.shake_offset != Vector2.ZERO
	if cb.is_processing() != animating:
		cb.set_process(animating)
	if is_p1:
		p1_ghost_val = cb.ghost_value
	else:
		p2_ghost_val = cb.ghost_value
	if is_instance_valid(ghost_bar):
		_sync_meter(ghost_bar, maxf(cb.ghost_value, 0.0), cb.max_value)
		if ghost_bar.visible:
			ghost_bar.hide()

func _update_combo_damage() -> void:
	var me := _valid_local_fighter()
	if me == null:
		_combo_dmg_prop_count = 0
		if _combo_dmg_count != 0 or _combo_dmg_label.visible:
			_sync_combo_damage(0)
		return
	# 信号和属性可能分两帧到达。保留信号给出的段数，持续伤害另按累计值采样。
	if me.combo_count != _combo_dmg_prop_count:
		_combo_dmg_prop_count = me.combo_count
		_sync_combo_damage(me.combo_count)
	elif _combo_dmg_count == 0:
		_combo_damage_base = me.total_damage_dealt
	elif _combo_dmg_count >= 2 and _combo_damage != maxf(0.0, me.total_damage_dealt - _combo_damage_base):
		_sync_combo_damage(_combo_dmg_count)

## 扇面的冷却、就绪闪光、领域呼吸仍逐帧更新。静止的盘保留已有绘制命令。
func _update_skill_discs(me: FighterController, delta: float, can_show_ready: bool) -> bool:
	var live := can_show_ready and not me.is_dead and me.hp > 0.0
	var silenced := me.silence_timer > 0.0
	var charge := HudMeters.meter_value(me.ult, me.max_ult)
	_pending_skills.clear()
	for slot: String in SLOT_ACTIONS:
		var card: Dictionary = skill_cards[slot]
		var disc: SkillDisc = card["disc"]
		var cd := float(me.cooldowns.get(slot, 0.0))
		var enough := me.mp >= float(_skill_costs[slot])
		if _fan_dirty or disc.cd_value != cd or disc.ready_left > 0.0 \
				or disc.silenced != silenced or disc.mp_enough != enough or disc.ready_enabled != live \
				or (disc.is_ult and (disc.ult_full or charge != _last_charge)):
			_pending_skills[slot] = card
	_last_charge = charge
	_fan_dirty = false
	# HudSkillFan 在处理 Q 时已同步移动资源。未刷新 Q 时也要响应每一帧的跳闪取消窗口。
	if not _pending_skills.has("Q"):
		_sync_touch_movement_state()
	if _pending_skills.is_empty():
		return false
	return HudSkillFan.update_skills(_pending_skills, me, delta, ui_time, _touch_mode_enabled, can_show_ready)

func _update_skills(delta: float) -> void:
	var me := _valid_local_fighter()
	var ult_ready: bool = false
	var is_critical_ult: bool = false
	if me != null:
		_skills_cleared = false
		var ult_char_switched := (not _touch_ult_char_id.is_empty() and me.char_id != _touch_ult_char_id) or (_touch_ult_fighter != null and me != _touch_ult_fighter) or me.char_id != _bound_char_id
		_touch_ult_fighter = me
		_touch_ult_char_id = me.char_id
		if me.char_id != _bound_char_id:
			_refresh_keybind_labels()

		# 普攻出招 / 连击高亮反馈：每次新一段起手与连击命中触发金青闪光与扩散锐环
		var in_atk: bool = me.state_name == "attack"
		if in_atk and (_melee_prev_state != "attack" or me.attack_step != _melee_prev_step):
			_melee_flash = 1.0
		_melee_prev_state = me.state_name
		_melee_prev_step = me.attack_step
		_melee_flash = maxf(0.0, _melee_flash - delta * 3.6)
		if melee_disc != null:
			var flash := maxf(_melee_flash, 0.45 if in_atk else 0.0)
			var active := in_atk or me.attack_combo_window > 0.0
			if _fan_dirty or melee_disc.attack_flash != flash or melee_disc.melee_active != active or melee_disc.melee_step != me.attack_step:
				melee_disc.attack_flash = flash
				melee_disc.melee_active = active
				melee_disc.melee_step = me.attack_step
				melee_disc.anim_time = ui_time
				melee_disc.tick_visuals()
		var can_show_ready: bool = not ult_char_switched and not _cinematic and (result_panel == null or not result_panel.visible)
		ult_ready = _update_skill_discs(me, delta, can_show_ready)
		is_critical_ult = ult_ready and me.hp > 0.0 and me.hp < me.max_hp * 0.28
	else:
		if _skills_cleared:
			return
		_skills_cleared = true
		_fan_dirty = true
		_touch_ult_fighter = null
		_touch_ult_char_id = ""
		_melee_flash = 0.0
		_melee_prev_state = ""
		_melee_prev_step = 0
		if melee_disc != null:
			melee_disc.attack_flash = 0.0
			melee_disc.melee_active = false
			melee_disc.anim_time = ui_time
			melee_disc.tick_visuals()
		HudSkillFan.clear_visuals(skill_cards, delta, ui_time)

	if is_instance_valid(touch_controls):
		touch_controls.set_ult_ready_state(ult_ready, is_critical_ult)

## 每帧把本机角色的跳/闪资源与可用态同步给手机触控层（豆点与「空闪」字样只读真实状态）。
## 角色无效时回落安全默认：豆点归零、跳闪灰置、非滞空。
func _sync_touch_movement_state() -> void:
	if not is_instance_valid(_movement_readout) or not is_instance_valid(touch_controls):
		return
	_movement_readout.sync(_valid_local_fighter(), _touch_mode_enabled)
	if _movement_readout.visible:
		# 桌面预览也复用同一次判定。触控和阵亡清零已经由 MovementReadout 直接转发。
		touch_controls.set_movement_state(_movement_readout.jumps, _movement_readout.dashes,
			_movement_readout.can_jump, _movement_readout.can_dodge, _movement_readout.airborne)

## 连击衰减条每帧平滑走表：跟随 FighterVitals 的 combo_decay 倒计时；
## 角色无效或连击已断（<2）时归零隐藏，由 show_count/show_damage 在起手时重启窗口。
func _sync_combo_decay() -> void:
	if _combo_view == null:
		return
	var me := _valid_local_fighter()
	var decay := me.combo_decay if me != null and me.combo_count >= 2 else 0.0
	if decay > 0.0 or _combo_view.decay_bar.visible:
		_combo_view.sync_decay(decay, false)

## 训练场可见时把木桩最近一次受击类型/单次伤害/硬直浮空状态喂给面板；重置训练场与开新局时清空。
func _update_training_telemetry() -> void:
	if not is_instance_valid(_lab) or not _lab.visible:
		return
	if not is_instance_valid(p2):
		if not _hit_kind.is_empty():
			clear_training_hit_telemetry()
		return
	var stunned := p2.hitstun_timer > 0.0 or p2.state_name == "hit"
	var airborne := not p2.is_on_floor()
	var display := Vector3i(maxi(0, roundi(_last_hit_damage)), int(stunned), int(airborne))
	if _hit_kind == p2.last_hit_kind and _hit_display == display:
		return
	_hit_kind = p2.last_hit_kind
	_hit_display = display
	_lab.update_hit_telemetry(_hit_kind, _last_hit_damage, stunned, airborne)

func clear_training_hit_telemetry() -> void:
	_last_hit_damage = 0.0
	_hit_kind = ""
	_hit_display = Vector3i(-1, -1, -1)
	if is_instance_valid(_lab):
		_lab.clear_hit_telemetry()

func set_round_score(p1_w: int, p2_w: int, to_win: int) -> void:
	var next := Vector2i(maxi(0, p1_w), maxi(0, p2_w))
	if next == _wins and to_win == _goal:
		return
	for side in 2:
		if next[side] != _wins[side] or _goal != to_win:
			_pop[side] = 0.26 if next[side] > _wins[side] else 0.0
	_goal = to_win
	_wins = next
	timer_label.queue_redraw()

func _draw_round_pips() -> void:
	if _goal <= 1 or all_fighters.size() > 2:
		return
	var center := timer_label.size * 0.5
	var step := minf(14.0, (center.x - 45.0) / _goal)
	for side in 2:
		var accent := Color("#59eaff") if side == 0 else Color("#ff8478")
		var pulse := 0.5 + 0.5 * sin(ui_time * 4.0) if _wins[side] == _goal - 1 else 0.0
		for i in _goal:
			var pos := center + Vector2((-1 if side == 0 else 1) * (45.0 + (i + 0.5) * step), 0)
			var radius := step * 0.31
			if i >= _wins[side]:
				timer_label.draw_arc(pos, radius, 0, TAU, 24, Color(accent, (0.44 + pulse * 0.45) * _pip_alpha), 1.4, true)
				continue
			if i == _wins[side] - 1:
				radius *= 1.0 + 0.38 * sin(PI * _pop[side] / 0.26)
			timer_label.draw_circle(pos, radius * (1.55 + pulse * 0.32), Color(accent, (0.18 + pulse * 0.18) * _pip_alpha), true, -1, true)
			timer_label.draw_circle(pos, radius, Color(accent, _pip_alpha), true, -1, true)
			timer_label.draw_circle(pos, radius * 0.72, Color(Color("#ffdb78"), _pip_alpha), true, -1, true)

func set_cutin_dim(active: bool) -> void:
	if _cutin_dimmed == active:
		return
	_cutin_dimmed = active
	_refresh_air_badge_visibility()
	# 切入暗场时收起旧横幅（防领域特写透字）；若暗场中途由 show_banner 触发新 KO 横幅则由 show_banner 点亮，暗场解除时统一恢复。
	if banner_label != null:
		banner_label.visible = not active
	if _event_feed != null:
		_event_feed.visible = not active
	_refresh_minimap_visibility()
	_refresh_touch_active()
	if _cutin_fade:
		_cutin_fade.kill()
	_cutin_fade = create_tween().set_parallel().set_ignore_time_scale(true)
	_cutin_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var alpha := 0.26 if active else 1.0
	_cutin_fade.tween_method(_set_pip_alpha, _pip_alpha, alpha, 0.16)
	var targets: Array[Control] = [melee_disc, _lab, ping_label]
	for card in skill_cards.values():
		targets.append(card["disc"])
	for target in targets:
		_cutin_fade.tween_property(target, "modulate:a", alpha, 0.16)

func _set_pip_alpha(alpha: float) -> void:
	_pip_alpha = alpha
	timer_label.queue_redraw()

func set_cinematic_ko(active: bool) -> void:
	if _cinematic == active:
		return
	_cinematic = active
	_refresh_air_badge_visibility()
	_refresh_touch_active()
	if _ko_fade:
		_ko_fade.kill()
	_combat.show()
	_ko_fade = create_tween().set_ignore_time_scale(true)
	_ko_fade.tween_property(_combat, "modulate:a", 0.0 if active else 1.0, 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if active:
		_ko_fade.tween_callback(_combat.hide)

func _update_status_badges() -> void:
	_sync_status(p1_status_badge, p1, _left_state)
	_sync_status(p2_status_badge, p2, _right_state)

func _sync_status(badge: PanelContainer, fighter: FighterController, state: _HeaderState) -> void:
	var ticks := Vector3i.ZERO
	if is_instance_valid(fighter) and not fighter.is_dead and fighter.hp > 0.0:
		ticks = Vector3i(
			roundi(fighter.silence_timer * 10.0) if fighter.silence_timer > 0.05 else 0,
			roundi(fighter.overload_timer * 10.0) if fighter.overload_timer > 0.05 else 0,
			roundi(fighter.shield_timer * 10.0) if fighter.shield_timer > 0.05 else 0)
	if state.status == ticks and badge.visible == (ticks != Vector3i.ZERO):
		return
	state.status = ticks
	HudTopBar.update_status_badge(badge, fighter)

## 阵法对顶拉锯条：
##   active=false 时隐藏；balance 范围 -1.0..+1.0（+1 为 P1 拉满，-1 为 P2 拉满，0 五五开）
func update_domain_clash(active: bool, p1_name_txt: String, p2_name_txt: String, p1_col: Color, p2_col: Color, balance: float, time_left: float) -> void:
	if domain_clash_bar == null:
		return
	if domain_clash_bar.visible != active:
		domain_clash_bar.visible = active
	if active:
		domain_clash_bar.set_state(p1_name_txt, p2_name_txt, p1_col, p2_col, balance, time_left)

func clear_domain_badges() -> void:
	if is_instance_valid(p1_domain_badge) and p1_domain_badge.visible:
		p1_domain_badge.hide()
	if is_instance_valid(p2_domain_badge) and p2_domain_badge.visible:
		p2_domain_badge.hide()

## 按真实槽位匹配顶部两名角色，兼容联机视角和重新排序的 HUD。
func set_domain_badge(slot: int, text: String, col: Color, time_left: float = -1.0, barrier_tag: String = "") -> void:
	var badge: PanelContainer
	var state: _HeaderState
	if is_instance_valid(p1) and p1.fighter_slot == slot:
		badge = p1_domain_badge
		state = _left_state
	elif is_instance_valid(p2) and p2.fighter_slot == slot:
		badge = p2_domain_badge
		state = _right_state
	else:
		return
	# 1.25 秒的预警配色与 0.1 秒文本各自判断。清空后同一帧重开也要恢复可见性。
	var tenths := roundi(time_left * 10.0) if time_left >= 0.0 else -1
	var urgent := time_left > 0.0 and time_left <= 1.25
	if state.domain_text == text and state.domain_tag == barrier_tag and state.domain_color == col \
			and state.domain_tenths == tenths and state.domain_urgent == urgent and badge.visible == (not text.is_empty()):
		return
	state.domain_text = text
	state.domain_tag = barrier_tag
	state.domain_color = col
	state.domain_tenths = tenths
	state.domain_urgent = urgent
	HudTopBar.update_domain_badge(badge, text, col, time_left, barrier_tag)

func set_lock_mode(is_locked: bool, target_name: String = "") -> void:
	_is_locked_ui = is_locked
	_lock_target_name_ui = target_name
	if is_instance_valid(touch_controls):
		touch_controls.set_lock_state(is_locked)
	_refresh_lock_badge_text()

## 连跳 / 空闪豆点：● 可用 ○ 已消耗，落地瞬间由信号亮回。初始默认 2/2 与 1/1。
func update_air_charges(jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int) -> void:
	if air_badge == null or air_badge_label == null:
		return
	HudHints.update_air_charges(air_badge_label, air_badge_style, jumps_left, max_jumps, air_dashes_left, max_air_dashes)
	_refresh_air_badge_visibility()

## 隐藏 HUD（KO 特写由 _combat 整体淡出）/ 结算卡 / 领域特写暗场时自动跟随隐藏。
func _refresh_air_badge_visibility() -> void:
	if air_badge == null:
		return
	air_badge.visible = not _cutin_dimmed and not _cinematic and (result_panel == null or not result_panel.visible)

func _refresh_lock_badge_text() -> void:
	HudHints.refresh_lock_badge(lock_badge, lock_badge_label, _is_locked_ui, _lock_target_name_ui)

func show_stage_intro(stage_name: String, subtitle: String) -> void:
	if _lab.visible:
		return
	if is_instance_valid(_stage_intro):
		_stage_intro.hide()
		_stage_intro.queue_free()
	_stage_intro = HudStageInfo.show_intro(_safe_root, stage_name, subtitle, _intro_barrier_text())
	_layout_spectator_hint()

## 开场结界说明按场上角色实际槽位形态汇总：全封闭/全开放如实标注，混合局标「混合领域」，
## 不再写死读全局 GameState.domain_barrier_mode 而漏掉各释放者自己的封闭/开放选择。
func _intro_barrier_text() -> String:
	var closed := 0
	var open := 0
	for f in all_fighters:
		if is_instance_valid(f):
			if f.domain_barrier_mode == GameState.DomainBarrierMode.OPEN:
				open += 1
			else:
				closed += 1
	if closed > 0 and open > 0:
		return "混合领域"
	if open > 0:
		return "开放领域"
	if closed > 0:
		return "封闭结界"
	return "封闭结界" if GameState.domain_barrier_mode == GameState.DomainBarrierMode.CLOSED else "开放领域"

func set_stage_label(stage_name: String, fmt_label: String) -> void:
	var caption := "%s · %s" % [stage_name, fmt_label]
	if _stage_caption == caption:
		return
	_stage_caption = caption
	_refresh_stage_caption()

func set_lan_status_badge(text: String, accent: Color = Color(0.75, 0.88, 1.0)) -> void:
	var status := text.strip_edges()
	if not status.is_empty() and ping_label.get_theme_color("font_color") != accent:
		ping_label.add_theme_color_override("font_color", accent)
	if _lan_status == status:
		return
	_lan_status = status
	_update_alive_caption(true)

static func get_ping_quality_color(ping_ms: int) -> Color:
	return HudStageInfo.get_ping_quality_color(ping_ms)

func _update_alive_caption(force_refresh: bool = false) -> void:
	var counts := HudStageInfo.alive_counts(all_fighters, _lan_status)
	if counts == _alive_counts:
		if force_refresh:
			_refresh_stage_caption()
		return
	_alive_counts = counts
	_alive_caption_sig = HudStageInfo.alive_suffix(counts)
	_refresh_stage_caption()

func _refresh_stage_caption() -> void:
	_caption_lan_active = NetworkManager.is_lan_active()
	_caption_ping = NetworkManager.current_ping_ms
	_caption_scale = HudStageInfo.arena_scale_mode()
	HudStageInfo.refresh_caption(ping_label, _stage_caption, _alive_caption_sig, _lan_status, _caption_scale, _caption_lan_active)

## 观战轻量胶囊：text.strip_edges() 非空时显示，空串 / bind_all_fighters / result_panel 弹出自动隐藏
func set_spectator_hint(text: String) -> void:
	if _spectator_hint == null:
		return
	var clean := text.strip_edges()
	_spectator_hint.text = clean
	var can_show := not clean.is_empty() and (result_panel == null or not result_panel.visible)
	_spectator_hint.visible = can_show
	if can_show:
		_layout_spectator_hint()

## 自动避让布局：默认居中于顶部计时器正下方（y≈104），与 _stage_intro 重叠时下移避让，与雷达/摇杆重叠时侧移或下移避让
func _layout_spectator_hint() -> void:
	if _spectator_hint == null or not _spectator_hint.visible or _safe_root == null:
		return
	if result_panel != null and result_panel.visible:
		set_spectator_hint("")
		return
	# 介绍标签由动画回收，传给带类型的布局接口前先过滤已释放的引用。
	var intro: Label = _stage_intro if is_instance_valid(_stage_intro) else null
	HudLayout.layout_spectator_hint(_spectator_hint, _safe_root, intro, _minimap, touch_controls)

func update_timer(sec: float) -> void:
	_elapsed = sec
	if is_instance_valid(_local_fighter):
		var fired := _local_fighter.cast_slot == "F" and _local_fighter.cast_fired
		if fired and not _domain_fired:
			_domain_count += 1
		_domain_fired = fired
	var lan := NetworkManager.is_lan_active()
	if lan != _caption_lan_active or _caption_scale != HudStageInfo.arena_scale_mode() \
			or (lan and _lan_status.is_empty() and NetworkManager.current_ping_ms != _caption_ping):
		_refresh_stage_caption()
	# 同秒内仍统计领域释放边沿、同步网络状态，只有时钟文字按秒更新。
	var whole := int(sec)
	if _clock_second != whole:
		_clock_second = whole
		timer_label.text = "%02d:%02d" % [whole / 60, whole % 60]

func push_training_frame(p1_state: int, p2_state: int, p1_label: String = "") -> void:
	if not _lab.visible:
		return
	if p1_state == 2 and (p1_label == "dodge" or (is_instance_valid(p1) and p1.is_training_dodge_frame())):
		p1_state = TrainingMeter.DODGE
	if p2_state == 2 and is_instance_valid(p2) and p2.is_training_dodge_frame():
		p2_state = TrainingMeter.DODGE
	_meter.push(p1_state, p2_state)
	if not is_instance_valid(p1) or not is_instance_valid(p2):
		return
	# 状态 4 也包括沉默，只在实际受击硬直开始或延长时采样。
	var stun := p2.hitstun_timer
	if stun > _previous_p2_stun:
		var recovery := p1.hitstun_timer
		if p1.state_name == "attack" or p1.state_name == "cast":
			recovery = maxf(recovery, p1.state_timer)
		set_training_frame_advantage(ceili(stun * 60.0) - ceili(recovery * 60.0))
	_previous_p2_stun = stun

func set_training_frame_advantage(adv_frames: int) -> void:
	if last_frame_advantage == adv_frames and _frame_adv_label.text != "帧差 --":
		return
	last_frame_advantage = adv_frames
	HudTrainingPanel.show_advantage(_frame_adv_label, adv_frames)

func _reset_frame_advantage() -> void:
	_previous_p2_stun = 0.0
	last_frame_advantage = 0
	if _frame_adv_label.text != "帧差 --":
		_frame_adv_label.text = "帧差 --"
		_frame_adv_label.add_theme_color_override("font_color", Color("#A8C5E8"))

func clear_training_frames() -> void:
	_meter.clear()
	_reset_frame_advantage()

func set_training_spot(index: int) -> void:
	_spot_index = index
	_refresh_training_spot_text()

func _refresh_training_spot_text() -> void:
	if _spot_button != null:
		var format_text := "站位: %s" if _touch_mode_enabled else "站位: %s [F3]"
		_spot_button.text = format_text % TRAINING_SPOTS[_spot_index]

func cycle_training_spot() -> void:
	training_toggle_changed.emit("spot", (_spot_index + 1) % TRAINING_SPOTS.size())

## 训练场面板折叠/展开：收起时仅保留顶部小条，展开时恢复完整统计/开关/波形
func _toggle_training_panel_collapsed() -> void:
	_set_training_panel_collapsed(not _lab_collapsed)

func _set_training_panel_collapsed(collapsed: bool) -> void:
	_lab_collapsed = collapsed
	if _lab_body != null:
		_lab_body.visible = not collapsed
	if _lab_toggle_btn != null:
		_lab_toggle_btn.text = "展开训练面板" if collapsed else "收起"
	if _lab != null:
		_lab.reset_size()
		call_deferred("_fit_lab_size")

func _fit_lab_size() -> void:
	if _lab != null and is_instance_valid(_lab):
		_lab.reset_size()

func set_training_visible(active: bool) -> void:
	_lab.visible = active
	if active:
		_set_training_panel_collapsed(false)
		if is_instance_valid(_stage_intro):
			_stage_intro.hide()
	combo_label.offset_top = -48 if active else -120
	_combo_view.layout_damage()

func update_training_stats(dps: float, combo_dmg: float, max_combo_dmg: float) -> void:
	if dps == 0.0 and combo_dmg == 0.0 and max_combo_dmg == 0.0:
		_training_peak_dps = 0.0
		_reset_frame_advantage()
	else:
		_training_peak_dps = maxf(_training_peak_dps, dps)
	var next := Vector4i(roundi(_training_peak_dps * 10.0), roundi(dps * 10.0), roundi(combo_dmg), roundi(max_combo_dmg))
	if _training_display.x != next.x:
		_dps_heading.text = "DPS  峰值 %.1f" % _training_peak_dps
	if _training_display.y != next.y:
		_lab_values[0].text = "%.1f" % dps
	if _training_display.z != next.z:
		_lab_values[1].text = str(next.z)
	if _training_display.w != next.w:
		_lab_values[2].text = str(next.w)
	_training_display = next

## 小键位胶囊紧凑文本：动态读取 KeybindManager，如 [小4/左]、小5、小7、小6
func _format_disc_keys(action: String, max_items: int = 1) -> String:
	return HudSkillFan.format_disc_keys(action, max_items)

func _refresh_keybind_labels() -> void:
	_fan_dirty = true
	_skills_cleared = false
	# 触控模式下技能盘底部胶囊改用手游战斗微标（普攻=连击），退出触控立即还原 KeybindManager 键名
	var atk_key_txt := "连击" if _touch_mode_enabled else "[%s]" % _format_disc_keys("attack", 2)
	if melee_title_label:
		melee_title_label.text = atk_key_txt
	if melee_disc != null:
		melee_disc.key_text = atk_key_txt
		melee_disc.sync_now()

	var me := _local_fighter
	var char_info: Dictionary = {}
	if me and is_instance_valid(me):
		char_info = GameState.get_char(me.char_id)
		_bound_char_id = me.char_id
	var skills: Dictionary = char_info.get("skills", {})
	for slot: String in SLOT_ACTIONS:
		_skill_costs[slot] = float(skills.get(slot, {}).get("cost", 0.0))
	HudSkillFan.refresh_labels(skill_cards, char_info, _bound_char_id, _touch_mode_enabled)
	HudHints.refresh_key_labels(hint_line1, hint_line2)
	_refresh_lock_badge_text()
	HudHints.fit_hint_bg(_hint_bg, hint_line1, hint_line2)
	_refresh_cards(char_info)

func _request_settings() -> void:
	_help_card.hide()
	AudioManager.play("ui_click")
	settings_requested.emit()

func _refresh_cards(info: Dictionary) -> void:
	HudHelpCards.refresh(_skill_rows, _bound_char_id, info, _help_keys, hint_line1)
	_hover_slot = ""

func help_card_visible() -> bool:
	return _help_card != null and _help_card.visible

func toggle_help_card() -> void:
	if result_panel.visible or KeybindManager.is_rebind_open or _modal_blocked or _cinematic or _cutin_dimmed:
		return
	_tip_card.hide()
	_help_card.visible = not _help_card.visible
	if _help_card.visible:
		HudHelpCards.reset_rect(_help_card)
	_refresh_touch_active()

func _unhandled_input(event: InputEvent) -> void:
	if not visible or KeybindManager.is_rebind_open or result_panel.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		toggle_help_card()
		get_viewport().set_input_as_handled()

func _update_hover() -> void:
	if result_panel.visible or KeybindManager.is_rebind_open:
		if _help_card.visible:
			_help_card.hide()
		if _tip_card.visible:
			_tip_card.hide()
		return
	# 圆盘保持鼠标穿透，按实际圆形判定悬停。
	if not _touch_mode_enabled and not _help_card.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		for slot in _skill_rows:
			var disc: SkillDisc = melee_disc if slot == "attack" else skill_cards[slot].disc
			var center := disc.size * 0.5
			if disc.visible and disc.get_local_mouse_position().distance_squared_to(center) <= center.x * center.x:
				if slot != _hover_slot:
					_hover_slot = slot
					_tip_title.text = _skill_rows[slot][0].text
					_tip_body.text = _skill_rows[slot][1].text
					_tip_card.reset_size()
				if not _tip_card.visible:
					_tip_card.show()
				var pos := _edges.size - Vector2(278, 236) - _tip_card.size
				pos.x = clampf(pos.x, 8.0, maxf(8.0, _edges.size.x - _tip_card.size.x - 8.0))
				pos.y = clampf(pos.y, 8.0, maxf(8.0, _edges.size.y - _tip_card.size.y - 8.0))
				if _tip_card.position != pos:
					_tip_card.position = pos
				return
	if _tip_card.visible:
		_tip_card.hide()

func _track_duel_hp(current: float, _maximum: float) -> void:
	var damage := maxf(0.0, _last_hp - current)
	_duel_damage += damage
	if damage > 0.0:
		_last_hit_damage = damage
	_last_hp = current

func _on_combo_changed(count: int) -> void:
	if is_instance_valid(_local_fighter):
		_combo_dmg_prop_count = int(_local_fighter.combo_count)
	_sync_combo_damage(count)
	_peak_combo = maxi(_peak_combo, count)
	if count >= 1:
		_melee_flash = 1.0
	_combo_tween = _combo_view.show_count(self, count, _combo_tween)

func _reset_combo_damage_state() -> void:
	var total := 0.0
	if is_instance_valid(_local_fighter):
		total = _local_fighter.total_damage_dealt
		_combo_dmg_prop_count = int(_local_fighter.combo_count)
	else:
		_combo_dmg_prop_count = 0
	_combo_damage = 0.0
	_combo_damage_base = total
	_combo_dmg_count = 0
	_combo_dmg_bounce_count = 0
	_sync_combo_damage(0)

## 连段伤害副栏：以本段首次命中前的 total_damage_dealt 为基线，自动涵盖普攻、技能与领域持续伤害。
func _sync_combo_damage(count: int) -> void:
	if _combo_dmg_label == null or not is_instance_valid(_combo_dmg_label):
		return
	var me := _local_fighter
	var has_me := me != null and is_instance_valid(me)
	var cur_total := me.total_damage_dealt if has_me else 0.0
	var prev_count := _combo_dmg_count
	_combo_dmg_count = count
	if count < 2 or not has_me:
		if count < 1 or prev_count >= 2 or not has_me:
			_combo_damage_base = cur_total
		_combo_damage = 0.0
		_combo_dmg_bounce_count = count
		if _combo_dmg_tween != null or _combo_dmg_label.visible:
			_combo_view.hide_damage(_combo_dmg_tween)
			_combo_dmg_tween = null
		return

	var damage := maxf(0.0, cur_total - _combo_damage_base)
	var bounce: bool = count > _combo_dmg_bounce_count
	var refresh := bounce or not _combo_dmg_label.visible or roundi(_combo_damage) != roundi(damage)
	_combo_damage = damage
	if not refresh:
		return
	if bounce:
		_combo_dmg_bounce_count = count
	_combo_dmg_tween = _combo_view.show_damage(self, _combo_damage, bounce, _combo_dmg_tween)

func push_event(text: String, accent: Color = Color("#72dfff")) -> void:
	if not is_node_ready() or result_panel.visible or text.strip_edges().is_empty():
		return
	HudEventFeed.push(_event_feed, _event_rows, _event_times, text, accent)
	_update_events()

func _clear_events() -> void:
	while not _event_rows.is_empty():
		HudEventFeed.drop(_event_rows, _event_times)

func _update_events() -> void:
	HudEventFeed.update(_event_feed, _event_rows, _event_times, extra_cards_box)

func show_banner(txt: String, col: Color, dur: float) -> void:
	var caption := txt.strip_edges().to_upper()
	var is_round := caption.begins_with("ROUND ") or caption == "FINAL ROUND" or (caption.begins_with("第") and caption.contains("回合"))
	if is_round:
		_clear_events()
		set_cinematic_ko(false)
	elif txt.begins_with("阵法对顶"):
		push_event("双方领域对顶！", col)
	elif txt.begins_with("领域展开") and get_parent() is ArenaMain:
		var caster := (get_parent() as ArenaMain).get_domain_owner() as FighterController
		if is_instance_valid(caster):
			push_event("%s 展开「%s」" % [GameState.get_char(caster.char_id)["short"], GameState.get_domain(caster.char_id)["name"]], col)
		else:
			push_event(txt, col)
	elif txt.ends_with("退场！"):
		push_event(txt, col)
	var is_urgent := is_round or caption.contains("K.O") or caption.contains("KO") or caption.contains("VICTORY") or caption.contains("DEFEAT") or caption.contains("平局") or caption.contains("胜") or caption.contains("败")
	banner_label.text = txt
	# 领域特写暗场中压制普通领域播报（防与大招切入标题叠字透字），仅放行 KO/回合/胜负紧急横幅；暗场解除时统一恢复。
	banner_label.visible = (not _cutin_dimmed) or is_urgent
	var next_banner_col := Color("#ffda78") if is_round else col
	if _banner_color != next_banner_col:
		_banner_color = next_banner_col
		banner_label.add_theme_color_override("font_color", next_banner_col)
	_banner_tween = _pop_banner(banner_label, _banner_tween)
	banner_timer = dur

func _pop_banner(label: Label, previous: Tween) -> Tween:
	if previous:
		previous.kill()
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * 1.24
	var tween := label.create_tween().set_ignore_time_scale(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.2).from(Vector2.ONE * 1.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween

func show_result(title: String, sub: String, stats: Dictionary = {}) -> void:
	_reset_touch_ult_ready()
	# 结算卡是本局最终态：显式解除 KO 特写与领域暗场，避免技能圆盘残留半透明暗化 / 横幅被钳制。
	set_cinematic_ko(false)
	set_cutin_dim(false)
	_help_card.hide()
	_tip_card.hide()
	set_spectator_hint("")
	_rematch.disabled = NetworkManager.is_lan_active()
	_rematch.tooltip_text = "联机请返回大厅重新开局" if _rematch.disabled else ""
	_result_stats.visible = not stats.is_empty() or is_instance_valid(_local_fighter)
	# 多人战无法从 HP 信号确定攻击者，只有单挑才给出掉血估值。
	var estimate := "≈%d" % roundi(_duel_damage) if is_instance_valid(_duel_target) else "—"
	HudResultPanel.fill_stats(_stat_values, stats, _elapsed, _peak_combo, estimate, _domain_count)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	result_title.text = title
	result_sub.text = sub
	if result_panel is HudResultPanel:
		(result_panel as HudResultPanel).apply_outcome_theme(title, sub)
	var quotes: Array = VICTORY_QUOTES.get(HudResultPanel.winner_id(title, stats, all_fighters), [])
	_result_quote.text = "" if quotes.is_empty() else "“%s”" % quotes.pick_random()
	_result_quote.visible = not quotes.is_empty()
	HudResultPanel.update_mvp(_result_mvp, stats, all_fighters)
	# 综合战绩评级：胜负 × 剩余血量 × 最大连击 × 累计伤害 × 领域展开次数
	var rank_combo := int(stats.get("max_combo", _peak_combo))
	var rank_damage := HudResultPanel.parse_stat_number(_stat_values[2].text)
	var rank_domains := int(stats.get("domain_count", stats.get("domain_casts", _domain_count)))
	_apply_result_rank(HudResultPanel.compute_rank(title, sub, rank_combo, rank_damage, rank_domains, _valid_local_fighter()))
	var half_height := 155 + 54
	if _result_mvp.visible:
		half_height += 23
	result_panel.offset_top = -half_height
	result_panel.offset_bottom = half_height
	result_panel.visible = true
	call_deferred("_fit_hud_modals")
	_refresh_air_badge_visibility()
	_refresh_minimap_visibility()
	_refresh_touch_active()
	_result_tween = _pop_banner(result_title, _result_tween)
	# 落章弹入：1.55× → 1.0×（等面板完成本帧布局后取到中心轴点再启动）
	_result_rank_stamp.pivot_offset = _result_rank_stamp.size * 0.5
	_result_rank_stamp.scale = Vector2.ONE * 1.55
	_result_rank_stamp.modulate = Color.WHITE
	call_deferred("_animate_rank_stamp")

func _apply_result_rank(rank_key: String) -> void:
	if _result_rank_stamp == null:
		return
	var style: Dictionary = RESULT_RANK_STYLES.get(rank_key, RESULT_RANK_STYLES["B"])
	var col: Color = style["color"]
	_result_rank_stamp.set_rank(rank_key, str(style["epithet"]), col)
	_result_rank_stamp.show()

func _animate_rank_stamp() -> void:
	if not is_inside_tree():
		return
	if _result_rank_stamp == null or not is_instance_valid(_result_rank_stamp):
		return
	if result_panel == null or not result_panel.visible:
		return
	if _result_rank_tween != null and _result_rank_tween.is_valid():
		_result_rank_tween.kill()
	_result_rank_stamp.pivot_offset = _result_rank_stamp.size * 0.5
	_result_rank_stamp.scale = Vector2.ONE * 1.55
	_result_rank_stamp.modulate = Color.WHITE
	_result_rank_tween = create_tween().set_ignore_time_scale(true)
	_result_rank_tween.tween_property(_result_rank_stamp, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## 全屏氛围暗角（供主场景调用，均为低光污染边缘效果）：
##   "ban"       被封禁沉默时屏幕四周淡淡猩红警戒边闪烁
##   "overload"  算力碾压信息过载时低亮度青紫边缘脉冲 + 极轻扫描线
##   "ult_flash" 大招释放瞬间 0.2s 边缘速度线闪烁（最大 alpha 0.28，自动衰减）
##   "billing"   按量计费：深青金双层细框边缘脉动
##   "audit"     合规审查：暗红金双层细框边缘脉动
##   "none"      关闭
func set_screen_fx(fx_type: String, intensity: float = 1.0) -> void:
	var mode := HudScreenEffects.mode_for(fx_type)
	var strength := clampf(intensity, 0.0, 1.0) if mode != 0 else 0.0
	if mode == fx_mode and mode != 3 and strength == fx_intensity:
		return
	fx_mode = mode
	fx_intensity = strength
	if fx_mode == 3:
		fx_flash_left = 0.2
	var show_fx := fx_mode != 0 and fx_intensity > 0.001
	if fx_rect.visible != show_fx:
		fx_rect.visible = show_fx

func _update_screen_fx(delta: float) -> void:
	# 全屏氛围暗角驱动
	if fx_mode != 0:
		fx_time += delta
		if fx_mode == 3:
			# 大招速度线闪烁：0.2s 柔和衰减
			fx_flash_left -= delta
			fx_intensity = clampf(fx_flash_left / 0.2, 0.0, 1.0)
			if fx_flash_left <= 0.0:
				fx_mode = 0
				fx_intensity = 0.0
		if _fx_sent_mode != fx_mode:
			_fx_sent_mode = fx_mode
			fx_mat.set_shader_parameter("u_mode", fx_mode)
		if _fx_sent_intensity != fx_intensity:
			_fx_sent_intensity = fx_intensity
			fx_mat.set_shader_parameter("u_intensity", fx_intensity)
		fx_mat.set_shader_parameter("u_time", fx_time)
		var show_fx := fx_mode != 0 and fx_intensity > 0.001
		if fx_rect.visible != show_fx:
			fx_rect.visible = show_fx

func _update_edges(delta: float) -> void:
	var me := _local_fighter
	var active := is_instance_valid(me) and not me.is_dead and not result_panel.visible
	var low := active and me.hp > 0 and me.hp < me.max_hp * 0.25
	_urgency = move_toward(_urgency, 1.0 if low else 0.0, delta * 5.0)
	var show_warning: bool = active and (_urgency > 0.0 or all_fighters.size() > 2)
	HudScreenEffects.update_edges(_edges, _hit_directions, delta, show_warning, result_panel.visible)

## 受击来袭方向屏边指示：投影攻击源水平方向到屏幕平面角度，最多 4 条，0.48s 线性淡出。
func show_hit_direction(attacker_world_pos: Vector3, heavy: bool = false) -> void:
	if not attacker_world_pos.is_finite() or (result_panel != null and result_panel.visible):
		return
	_hit_directions.append({
		"angle": _hit_direction_angle(attacker_world_pos),
		"remaining": HIT_DIRECTION_DURATION,
		"duration": HIT_DIRECTION_DURATION,
		"heavy": heavy,
		"source": attacker_world_pos,
	})
	while _hit_directions.size() > HIT_DIRECTION_MAX:
		_hit_directions.remove_at(0)
	if _edges != null:
		_edges.visible = true
		_edges.queue_redraw()

func _hit_direction_angle(attacker_world_pos: Vector3) -> float:
	return HudScreenEffects.hit_direction_angle(attacker_world_pos, _valid_local_fighter(), get_viewport().get_camera_3d())

func _draw_edges() -> void:
	HudScreenEffects.draw_urgency(_edges, _urgency, ui_time)
	if not _hit_directions.is_empty() and _edges != null and (result_panel == null or not result_panel.visible):
		HudScreenEffects.draw_hit_directions(_edges, _hit_directions, HIT_DIRECTION_DURATION)
	if all_fighters.size() > 2 and is_instance_valid(_local_fighter):
		HudScreenEffects.draw_offscreen_enemies(_edges, all_fighters, _local_fighter, _lab)

# ====================== 圆形战术雷达小地图 ======================

## 更新圆形战术雷达（超大场 arena_r > 40m / 4P 混战 / 2v2 自动显示；标准 1v1 自动隐藏不挡视野）。
## domain_info: {"active": bool, "center": Vector3, "radius": float, "closed": bool, "color": Color}
## pickups: EnergyPickup 节点数组（读取 kind 与位置），也兼容 {"kind": String, "position": Vector3} 字典。
func update_minimap(arena_r: float, fighters: Array, local_f: Node, domain_info: Dictionary, pickups: Array) -> void:
	if _minimap == null:
		return
	_minimap_should_show = _minimap.update_from_arena(arena_r, fighters, local_f, _valid_local_fighter(), domain_info, pickups)
	_refresh_minimap_visibility()

## 雷达可见性：仅在满足显示条件且未被领域切入特写 / 结算卡遮挡时显示
func _refresh_minimap_visibility() -> void:
	if _minimap == null:
		return
	var blocked: bool = _cutin_dimmed or (result_panel != null and result_panel.visible)
	var show_radar := _minimap_should_show and not blocked
	if _minimap.visible != show_radar:
		_minimap.visible = show_radar
	if is_instance_valid(_lab):
		var lab_x := 44.0 + MinimapRadar.DIAMETER if _touch_mode_enabled and _minimap_should_show else 36.0
		if _lab.position.x != lab_x:
			_lab.position.x = lab_x
