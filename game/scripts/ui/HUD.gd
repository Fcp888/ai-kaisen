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
const HudInputWiring = preload("res://scripts/ui/hud/HudInputWiring.gd")
const HudResultFlow = preload("res://scripts/ui/hud/HudResultFlow.gd")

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
	var ko: int = -1
	var status: Vector3i = Vector3i.ZERO
	var domain_text: String = ""
	var domain_tag: String = ""
	var domain_color: Color = Color.WHITE
	var domain_tenths: int = -1
	var domain_urgent: bool = false

const TRAINING_SPOTS = HudUiBuilder.TRAINING_SPOTS
const DUMMY_NAMES = HudUiBuilder.DUMMY_NAMES
const VICTORY_QUOTES = HudOverlayBridge.VICTORY_QUOTES
const PING_COLOR = HudStageInfo.PING_COLOR
const SETTINGS_TEXT_PC = HudOverlayBridge.SETTINGS_TEXT_PC
const SETTINGS_TEXT_TOUCH = HudOverlayBridge.SETTINGS_TEXT_TOUCH
const HELP_TEXT_PC = HudOverlayBridge.HELP_TEXT_PC
const HELP_TEXT_TOUCH = HudOverlayBridge.HELP_TEXT_TOUCH
const RESULT_RANK_STYLES = HudOverlayBridge.RESULT_RANK_STYLES
const COMBO_RANK_COLORS = HudCombo.COMBO_RANK_COLORS
const HIT_DIRECTION_MAX = HudStatusSync.HIT_DIRECTION_MAX
const HIT_DIRECTION_DURATION = HudStatusSync.HIT_DIRECTION_DURATION
const ALLY_COLOR = HudRoster.ALLY_COLOR
const ENEMY_COLOR = HudRoster.ENEMY_COLOR
const SLOT_COLORS = HudRoster.SLOT_COLORS
const LOCK_COLOR = HudStyle.LOCK_COLOR
const STAMINA_MINT = HudMeters.STAMINA_MINT
const STAMINA_AMBER = HudMeters.STAMINA_AMBER
const STAMINA_CORAL = HudMeters.STAMINA_CORAL
const AIR_BORDER_FULL = HudHints.AIR_BORDER_FULL
const AIR_BORDER_DASH_ONLY = HudHints.AIR_BORDER_DASH_ONLY
const AIR_BORDER_EMPTY = HudHints.AIR_BORDER_EMPTY
const SLOT_ACTIONS = HudSkillFan.SLOT_ACTIONS

var _left_state: _HeaderState = _HeaderState.new()
var _right_state: _HeaderState = _HeaderState.new()
var _clock_second: int = -1
var _caption_ping: int = -1
var _touch_sync_pending: bool = false
var _touch_mode_applied: bool = false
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
var _cutin_dimmed: bool = false
var _modal_blocked: bool = false
var _pip_alpha: float = 1.0
var _cinematic: bool = false
var _wins: Vector2i = Vector2i.ZERO
var _goal: int = 1
var _pop: Vector2 = Vector2.ZERO
var _spot_button: Button
var _spot_index: int = 0
var _meter: TrainingMeter
var _lab: HudTrainingPanel
var _lab_body: VBoxContainer = null
var _lab_toggle_btn: Button = null
var _training_reset_btn: Button = null
var _frame_adv_label: Label = null
var last_frame_advantage: int = 0
var _previous_p2_stun: float = 0.0
var _lab_collapsed: bool = false
var _last_hit_damage: float = 0.0
var _lab_values: Array[Label] = []
var _training_peak_dps: float = 0.0
var _training_display: Vector4i = Vector4i(-1, -1, -1, -1)
var _hit_kind: String = ""
var _hit_display: Vector3i = Vector3i(-1, -1, -1)
var _dps_heading: Label
var _dummy_mode: int = 0
var settings_btn: Button
var _help_btn: Button = null
var _touch_mute_btn: Button = null
var _last_bgm_muted: bool = false
var _help_card: PanelContainer
var _tip_card: PanelContainer
var _tip_title: Label
var _tip_body: Label
var _help_keys: Label
var _skill_rows: Dictionary = {}
var _hover_slot: String = ""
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
var _urgency: float = 0.0
var _hit_directions: Array[Dictionary] = []
var p1: FighterController = null
var p2: FighterController = null
var all_fighters: Array[FighterController] = []
var _local_fighter: FighterController
var _minimap: MinimapRadar = null
var _minimap_should_show: bool = false
var _plate_layer: Control
var _plates: Array[OverheadPlate] = []
var _stage_caption: String = ""
var _alive_caption_sig: String = ""
var _alive_counts: Vector3i = Vector3i.ZERO
var _caption_scale: int = -1
var _caption_lan_active: bool = false
var extra_fighters: Array[FighterController] = []
var extra_cards_box: VBoxContainer = null
var extra_bars: Array[Dictionary] = []
var stamina_bar: ProgressBar = null
var _stamina_fill: StyleBoxFlat
var p1_hp: ProgressBar
var p2_hp: ProgressBar
var p1_hp_ghost: ProgressBar
var p2_hp_ghost: ProgressBar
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
var _lan_status: String = ""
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
var _peak_combo: int = 0
var _domain_count: int = 0
var _domain_fired: bool = false
var _duel_target: FighterController
var _last_hp: float = 0.0
var _duel_damage: float = 0.0
var _elapsed: float = 0.0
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
var _fan_dirty: bool = true
var _last_charge: float = -1.0
var _skills_cleared: bool = false
var domain_clash_bar: DomainClashBar = null
var p1_domain_badge: PanelContainer = null
var p2_domain_badge: PanelContainer = null
var p1_status_badge: PanelContainer = null
var p2_status_badge: PanelContainer = null
var p1_ghost_val: float = -1.0
var p2_ghost_val: float = -1.0
var p1_ghost_delay: float = 0.0
var p2_ghost_delay: float = 0.0
var fx_rect: ColorRect = null
var fx_mat: ShaderMaterial = null
var fx_mode: int = 0
var fx_intensity: float = 0.0
var fx_time: float = 0.0
var fx_flash_left: float = 0.0
var _fx_sent_mode: int = -1
var _fx_sent_intensity: float = -1.0
var ui_time: float = 0.0

# ====================== 生命周期、安全区与触控层 ======================

func _ready() -> void:
	HudInputWiring.setup_ready(self)
func _disconnect_fighters() -> void:
	HudInputWiring.disconnect_fighters(self)
func _exit_tree() -> void:
	HudInputWiring.teardown_exit_tree(self)
func _reset_header_states() -> void:
	_left_state = _HeaderState.new()
	_right_state = _HeaderState.new()
func _apply_safe_area() -> void:
	HudInputWiring.apply_safe_area(self)
func _fit_responsive_hud() -> void:
	HudUiBuilder.fit_responsive_hud(self)
func _fit_hud_modals() -> void:
	HudLayout.fit_modals(_modal_root, _help_card, result_panel)
func _layout_fan() -> void:
	HudInputWiring.layout_fan(self)
func _on_viewport_size_changed() -> void:
	_apply_safe_area()
func set_touch_controls_preview(enabled: bool) -> void:
	_apply_touch_mode(enabled)
func _on_touch_mode_changed(enabled: Variant = true) -> void:
	_apply_touch_mode(bool(enabled))
func _apply_touch_mode(enabled: bool) -> void:
	HudOverlayBridge.apply_touch_mode(self, enabled)
func _apply_touch_top_buttons(enabled: bool) -> void:
	HudOverlayBridge.apply_touch_top_buttons(self, enabled)
func _toggle_touch_mute() -> void:
	HudInputWiring.toggle_touch_mute(self)
func _refresh_touch_mute() -> void:
	HudInputWiring.refresh_touch_mute(self)
func _layout_minimap_for_mode() -> void:
	if _minimap != null:
		_minimap.layout_for_touch(_touch_mode_enabled)
func set_modal_blocked(blocked: bool) -> void:
	HudInputWiring.set_modal_blocked(self, blocked)
func _touch_blocked() -> bool:
	return HudInputWiring.touch_blocked(self)
func _refresh_touch_active() -> void:
	HudInputWiring.refresh_touch_active(self)
func _reset_touch_ult_ready() -> void:
	HudInputWiring.reset_touch_ult_ready(self)
func _queue_touch_skill_sync() -> void:
	HudInputWiring.queue_touch_skill_sync(self)
func _sync_touch_skill_rects() -> void:
	HudInputWiring.sync_touch_skill_rects(self)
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
	HudInputWiring.on_keybind_btn_pressed(self)
func _on_camera_settings_btn_pressed() -> void:
	HudInputWiring.on_camera_settings_btn_pressed(self)
func _on_dummy_btn_pressed() -> void:
	HudInputWiring.on_dummy_btn_pressed(self)
func _on_training_reset_pressed() -> void:
	HudInputWiring.on_training_reset_pressed(self)
func _on_rematch_pressed() -> void:
	HudResultFlow.on_rematch_pressed(self)
func _on_lobby_pressed() -> void:
	HudResultFlow.on_lobby_pressed(self)
func _on_result_visibility_changed() -> void:
	HudResultFlow.on_result_visibility_changed(self)

# ====================== 角色绑定、主循环与状态同步 ======================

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
	HudResultFlow.tick_process(self, delta)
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
	HudResultFlow.clear_training_hit_telemetry(self)

# ====================== 回合、过场、领域与舞台信息 ======================

func set_round_score(p1_w: int, p2_w: int, to_win: int) -> void:
	HudResultFlow.set_round_score(self, p1_w, p2_w, to_win)
func _draw_round_pips() -> void:
	HudUiBuilder.draw_round_pips(self)
func set_cutin_dim(active: bool) -> void:
	HudOverlayBridge.set_cutin_dim(self, active)
func _set_pip_alpha(alpha: float) -> void:
	_pip_alpha = alpha
	timer_label.queue_redraw()
func set_cinematic_ko(active: bool) -> void:
	HudResultFlow.set_cinematic_ko(self, active)
func _update_status_badges() -> void:
	HudStatusSync.update_status_badges(self)
func _sync_status(badge: PanelContainer, fighter: FighterController, state: _HeaderState) -> void:
	HudStatusSync.sync_status(badge, fighter, state)
func update_domain_clash(active: bool, p1_name_txt: String, p2_name_txt: String, p1_col: Color, p2_col: Color, balance: float, time_left: float) -> void:
	HudResultFlow.update_domain_clash(self, active, p1_name_txt, p2_name_txt, p1_col, p2_col, balance, time_left)
func clear_domain_badges() -> void:
	HudResultFlow.clear_domain_badges(self)
func set_domain_badge(slot: int, text: String, col: Color, time_left: float = -1.0, barrier_tag: String = "") -> void:
	HudStatusSync.set_domain_badge(self, slot, text, col, time_left, barrier_tag)
func set_lock_mode(is_locked: bool, target_name: String = "") -> void:
	HudResultFlow.set_lock_mode(self, is_locked, target_name)
func update_air_charges(jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int) -> void:
	if air_badge == null or air_badge_label == null:
		return
	HudHints.update_air_charges(air_badge_label, air_badge_style, jumps_left, max_jumps, air_dashes_left, max_air_dashes)
	_refresh_air_badge_visibility()
func _refresh_air_badge_visibility() -> void:
	if air_badge != null:
		air_badge.visible = not _cutin_dimmed and not _cinematic and (result_panel == null or not result_panel.visible)
func _refresh_lock_badge_text() -> void:
	HudHints.refresh_lock_badge(lock_badge, lock_badge_label, _is_locked_ui, _lock_target_name_ui)
func show_stage_intro(stage_name: String, subtitle: String) -> void:
	HudUiBuilder.show_stage_intro(self, stage_name, subtitle)
func _intro_barrier_text() -> String:
	return HudUiBuilder.intro_barrier_text(self)
func set_stage_label(stage_name: String, fmt_label: String) -> void:
	HudResultFlow.set_stage_label(self, stage_name, fmt_label)
func set_lan_status_badge(text: String, accent: Color = Color(0.75, 0.88, 1.0)) -> void:
	HudResultFlow.set_lan_status_badge(self, text, accent)
static func get_ping_quality_color(ping_ms: int) -> Color:
	return HudStageInfo.get_ping_quality_color(ping_ms)
func _update_alive_caption(force_refresh: bool = false) -> void:
	HudResultFlow.update_alive_caption(self, force_refresh)
func _refresh_stage_caption() -> void:
	HudResultFlow.refresh_stage_caption(self)
func set_spectator_hint(text: String) -> void:
	HudResultFlow.set_spectator_hint(self, text)
func _layout_spectator_hint() -> void:
	HudResultFlow.layout_spectator_hint(self)
func update_timer(sec: float) -> void:
	HudUiBuilder.update_timer(self, sec)

# ====================== 训练场控制、键位、帮助卡与结算 ======================

func push_training_frame(p1_state: int, p2_state: int, p1_label: String = "") -> void:
	HudUiBuilder.push_training_frame(self, p1_state, p2_state, p1_label)
func set_training_frame_advantage(adv_frames: int) -> void:
	HudResultFlow.set_training_frame_advantage(self, adv_frames)
func _reset_frame_advantage() -> void:
	HudResultFlow.reset_frame_advantage(self)
func clear_training_frames() -> void:
	_meter.clear()
	_reset_frame_advantage()
func set_training_spot(index: int) -> void:
	_spot_index = index
	_refresh_training_spot_text()
func _refresh_training_spot_text() -> void:
	HudResultFlow.refresh_training_spot_text(self)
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
func _format_disc_keys(action: String, max_items: int = 1) -> String:
	return HudSkillFan.format_disc_keys(action, max_items)
func _refresh_keybind_labels() -> void:
	HudOverlayBridge.refresh_keybind_labels(self)
func _request_settings() -> void:
	HudInputWiring.request_settings(self)
func _refresh_cards(info: Dictionary) -> void:
	HudHelpCards.refresh(_skill_rows, _bound_char_id, info, _help_keys, hint_line1)
	_hover_slot = ""
func help_card_visible() -> bool:
	return _help_card != null and _help_card.visible
func toggle_help_card() -> void:
	HudInputWiring.toggle_help_card(self)
func _unhandled_input(event: InputEvent) -> void:
	HudInputWiring.handle_unhandled_input(self, event)
func _update_hover() -> void:
	HudOverlayBridge.update_hover(self)
func _track_duel_hp(current: float, _maximum: float) -> void:
	HudResultFlow.track_duel_hp(self, current)
func _on_combo_changed(count: int) -> void:
	HudResultFlow.on_combo_changed(self, count)
func _reset_combo_damage_state() -> void:
	HudStatusSync.reset_combo_damage_state(self)
func _sync_combo_damage(count: int) -> void:
	HudStatusSync.sync_combo_damage(self, count)
func push_event(text: String, accent: Color = Color("#72dfff")) -> void:
	HudResultFlow.push_event(self, text, accent)
func _clear_events() -> void:
	HudResultFlow.clear_events(self)
func _update_events() -> void:
	HudEventFeed.update(_event_feed, _event_rows, _event_times, extra_cards_box)
func show_banner(txt: String, col: Color, dur: float) -> void:
	HudOverlayBridge.show_banner(self, txt, col, dur)
func _pop_banner(label: Label, previous: Tween) -> Tween:
	return HudResultFlow.pop_banner(label, previous)
func show_result(title: String, sub: String, stats: Dictionary = {}) -> void:
	HudOverlayBridge.show_result(self, title, sub, stats)
func _apply_result_rank(rank_key: String) -> void:
	HudResultFlow.apply_result_rank(self, rank_key)
func _animate_rank_stamp() -> void:
	HudResultFlow.animate_rank_stamp(self)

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
	HudResultFlow.update_minimap(self, arena_r, fighters, local_f, domain_info, pickups)
func _refresh_minimap_visibility() -> void:
	HudStatusSync.refresh_minimap_visibility(self)
