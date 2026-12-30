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
const HudStatusSync = preload("res://scripts/ui/hud/HudStatusSync.gd")
const HudOverlayBridge = preload("res://scripts/ui/hud/HudOverlayBridge.gd")
const HudUiBuilder = preload("res://scripts/ui/hud/HudUiBuilder.gd")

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

const TRAINING_SPOTS = HudUiBuilder.TRAINING_SPOTS
const DUMMY_NAMES = HudUiBuilder.DUMMY_NAMES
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

const VICTORY_QUOTES = HudOverlayBridge.VICTORY_QUOTES
const PING_COLOR = HudStageInfo.PING_COLOR
const SETTINGS_TEXT_PC = HudOverlayBridge.SETTINGS_TEXT_PC
const SETTINGS_TEXT_TOUCH = HudOverlayBridge.SETTINGS_TEXT_TOUCH
const HELP_TEXT_PC = HudOverlayBridge.HELP_TEXT_PC
const HELP_TEXT_TOUCH = HudOverlayBridge.HELP_TEXT_TOUCH
const RESULT_RANK_STYLES = HudOverlayBridge.RESULT_RANK_STYLES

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
const HIT_DIRECTION_MAX = HudStatusSync.HIT_DIRECTION_MAX
const HIT_DIRECTION_DURATION = HudStatusSync.HIT_DIRECTION_DURATION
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

func _reset_header_states() -> void:
	_left_state = _HeaderState.new()
	_right_state = _HeaderState.new()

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

func _fit_responsive_hud() -> void:
	HudUiBuilder.fit_responsive_hud(self)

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
	HudOverlayBridge.apply_touch_mode(self, enabled)

func _apply_touch_top_buttons(enabled: bool) -> void:
	HudOverlayBridge.apply_touch_top_buttons(self, enabled)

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

# ====================== UI 构建与按钮回调 ======================

func _build_ui() -> void:
	HudUiBuilder.build_ui(self)

func _on_banner_resized() -> void:
	if banner_label != null:
		banner_label.pivot_offset = banner_label.size * 0.5

func _on_keybind_btn_pressed() -> void:
	AudioManager.play("ui_click")
	if keybind_panel:
		keybind_panel.open_panel()

func _on_camera_settings_btn_pressed() -> void:
	AudioManager.play("ui_click")
	if camera_settings_panel:
		camera_settings_panel.open_panel()

func _on_dummy_btn_pressed() -> void:
	_dummy_mode = (_dummy_mode + 1) % DUMMY_NAMES.size()
	if is_instance_valid(_lab) and _lab.dummy_button != null:
		_lab.dummy_button.text = "木桩: " + DUMMY_NAMES[_dummy_mode]
	training_toggle_changed.emit("dummy_mode", _dummy_mode)

func _on_training_reset_pressed() -> void:
	clear_training_hit_telemetry()
	training_reset_pos_requested.emit()

func _on_rematch_pressed() -> void:
	if _rematch.disabled or NetworkManager.is_lan_active():
		return
	AudioManager.play("ui_click")
	_reset_touch_ult_ready()
	rematch_requested.emit()
	rematch_pressed.emit()

func _on_lobby_pressed() -> void:
	AudioManager.play("ui_click")
	return_lobby_requested.emit()
	menu_pressed.emit()

func _on_result_visibility_changed() -> void:
	if result_panel.visible:
		_clear_events()
		set_spectator_hint("")
		_hit_directions.clear()
	_refresh_minimap_visibility()
	_refresh_touch_active()
	_refresh_air_badge_visibility()

# ====================== 角色绑定与主循环 ======================

func bind_fighters(fp1: FighterController, fp2: FighterController) -> void:
	bind_all_fighters([fp1, fp2])

func bind_all_fighters(roster: Array[FighterController]) -> void:
	HudOverlayBridge.bind_all_fighters(self, roster)

func _reset_match_ui() -> void:
	HudOverlayBridge.reset_match_ui(self)

func _bind_multiplayer_overlays() -> void:
	HudOverlayBridge.bind_multiplayer_overlays(self)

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

func _sync_meter(bar: ProgressBar, amount: float, limit: float) -> bool:
	return HudStatusSync.sync_meter(bar, amount, limit)

func _sync_resource_bar(bar: ProgressBar, amount: float, limit: float) -> void:
	HudStatusSync.sync_resource_bar(bar, amount, limit)

func _update_bars(delta: float) -> void:
	HudStatusSync.update_bars(self, delta)

func _sync_hp_visual_state(f: FighterController, hp_bar: ProgressBar, ghost_bar: ProgressBar, is_p1: bool) -> void:
	HudStatusSync.sync_hp_visual_state(self, f, hp_bar, ghost_bar, is_p1)

func _update_combo_damage() -> void:
	HudStatusSync.update_combo_damage(self)

func _update_skill_discs(me: FighterController, delta: float, can_show_ready: bool) -> bool:
	return HudStatusSync.update_skill_discs(self, me, delta, can_show_ready)

func _update_skills(delta: float) -> void:
	HudStatusSync.update_skills(self, delta)

func _sync_touch_movement_state() -> void:
	HudStatusSync.sync_touch_movement_state(self)

func _sync_combo_decay() -> void:
	HudStatusSync.sync_combo_decay(self)

func _update_training_telemetry() -> void:
	HudUiBuilder.update_training_telemetry(self)

func clear_training_hit_telemetry() -> void:
	_last_hit_damage = 0.0
	_hit_kind = ""
	_hit_display = Vector3i(-1, -1, -1)
	if is_instance_valid(_lab):
		_lab.clear_hit_telemetry()

# ====================== 回合点、暗场与 KO 过场 ======================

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
	HudUiBuilder.draw_round_pips(self)

func set_cutin_dim(active: bool) -> void:
	HudOverlayBridge.set_cutin_dim(self, active)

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

# ====================== 状态、领域、锁敌与舞台信息 ======================

func _update_status_badges() -> void:
	HudStatusSync.update_status_badges(self)

func _sync_status(badge: PanelContainer, fighter: FighterController, state: _HeaderState) -> void:
	HudStatusSync.sync_status(badge, fighter, state)

## 阵法对顶拉锯条：active=false 时隐藏；balance 范围 -1.0..+1.0（+1 为 P1 拉满，-1 为 P2 拉满，0 五五开）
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

func set_domain_badge(slot: int, text: String, col: Color, time_left: float = -1.0, barrier_tag: String = "") -> void:
	HudStatusSync.set_domain_badge(self, slot, text, col, time_left, barrier_tag)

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
	HudUiBuilder.show_stage_intro(self, stage_name, subtitle)

func _intro_barrier_text() -> String:
	return HudUiBuilder.intro_barrier_text(self)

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

func _layout_spectator_hint() -> void:
	if _spectator_hint == null or not _spectator_hint.visible or _safe_root == null:
		return
	if result_panel != null and result_panel.visible:
		set_spectator_hint("")
		return
	var intro: Label = _stage_intro if is_instance_valid(_stage_intro) else null
	HudLayout.layout_spectator_hint(_spectator_hint, _safe_root, intro, _minimap, touch_controls)

func update_timer(sec: float) -> void:
	HudUiBuilder.update_timer(self, sec)

# ====================== 训练场控制与统计 ======================

func push_training_frame(p1_state: int, p2_state: int, p1_label: String = "") -> void:
	HudUiBuilder.push_training_frame(self, p1_state, p2_state, p1_label)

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

func _toggle_training_panel_collapsed() -> void:
	_set_training_panel_collapsed(not _lab_collapsed)

func _set_training_panel_collapsed(collapsed: bool) -> void:
	HudUiBuilder.set_training_panel_collapsed(self, collapsed)

func _fit_lab_size() -> void:
	if _lab != null and is_instance_valid(_lab):
		_lab.reset_size()

func set_training_visible(active: bool) -> void:
	HudUiBuilder.set_training_visible(self, active)

func update_training_stats(dps: float, combo_dmg: float, max_combo_dmg: float) -> void:
	HudUiBuilder.update_training_stats(self, dps, combo_dmg, max_combo_dmg)

# ====================== 键位、帮助卡、连击、横幅与结算 ======================

func _format_disc_keys(action: String, max_items: int = 1) -> String:
	return HudSkillFan.format_disc_keys(action, max_items)

func _refresh_keybind_labels() -> void:
	HudOverlayBridge.refresh_keybind_labels(self)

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
	HudOverlayBridge.update_hover(self)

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
	HudStatusSync.reset_combo_damage_state(self)

func _sync_combo_damage(count: int) -> void:
	HudStatusSync.sync_combo_damage(self, count)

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
	HudOverlayBridge.show_banner(self, txt, col, dur)

func _pop_banner(label: Label, previous: Tween) -> Tween:
	if previous:
		previous.kill()
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * 1.24
	var tween := label.create_tween().set_ignore_time_scale(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.2).from(Vector2.ONE * 1.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween

func show_result(title: String, sub: String, stats: Dictionary = {}) -> void:
	HudOverlayBridge.show_result(self, title, sub, stats)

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

# ====================== 全屏暗角、受击指示与战术雷达 ======================

func set_screen_fx(fx_type: String, intensity: float = 1.0) -> void:
	HudStatusSync.set_screen_fx(self, fx_type, intensity)

func _update_screen_fx(delta: float) -> void:
	HudStatusSync.update_screen_fx(self, delta)

func _update_edges(delta: float) -> void:
	HudStatusSync.update_edges(self, delta)

func show_hit_direction(attacker_world_pos: Vector3, heavy: bool = false) -> void:
	HudStatusSync.show_hit_direction(self, attacker_world_pos, heavy)

func _hit_direction_angle(attacker_world_pos: Vector3) -> float:
	return HudScreenEffects.hit_direction_angle(attacker_world_pos, _valid_local_fighter(), get_viewport().get_camera_3d())

func _draw_edges() -> void:
	HudStatusSync.draw_edges(self)

func update_minimap(arena_r: float, fighters: Array, local_f: Node, domain_info: Dictionary, pickups: Array) -> void:
	if _minimap == null:
		return
	_minimap_should_show = _minimap.update_from_arena(arena_r, fighters, local_f, _valid_local_fighter(), domain_info, pickups)
	_refresh_minimap_visibility()

func _refresh_minimap_visibility() -> void:
	HudStatusSync.refresh_minimap_visibility(self)
