extends CanvasLayer
class_name SettingsPanel
## 菜单与对战共用设置。暂停和场景切换由调用方管理。

signal restart_requested()
signal return_menu_requested()
signal sfx_mute_changed(muted: bool)
signal glow_changed(enabled: bool)
signal bgm_mute_changed(muted: bool)
signal closed()

const StateScript = preload("res://scripts/autoload/GameState.gd")
const SAVE_PATH: String = StateScript.SETTINGS_PATH
const CFG_SECTION: String = StateScript.SETTINGS_SECTION
const MIN_VOLUME_DB: float = -30.0
const MAX_VOLUME_DB: float = 0.0
const DEFAULT_BGM_VOLUME_DB: float = -10.0
const FOOTER_TEXT_PC := "F1 帮助  ·  F2 训练重置  ·  F3 站位  ·  M 静音  ·  Esc 设置"
const FOOTER_TEXT_TOUCH := "触控模式：左摇杆移动 · 右滑调视角 · 点右下圆盘出招（即时保存）"

var bgm_enabled: bool = true
var glow_enabled: bool = true
var perf_mode_enabled: bool = false

var in_match_mode: bool = false
var _lan_live: bool = false
var _badge: Label
var _close_btn: Button
var _restart_btn: Button
var _menu_btn: Button
var sfx_toggle: CheckButton
var sfx_slider: HSlider
var sfx_value_label: Label
var haptics_btn: Button
var camera_settings_btn: Button = null
var _camera_panel: CameraSettingsPanel = null
var shake_toggle: CheckButton
var perf_mode_toggle: CheckButton

var backdrop: ColorRect = null
var _safe_center: ScrollContainer = null
var bgm_toggle: CheckButton = null
var volume_slider: HSlider = null
var volume_value_label: Label = null
var glow_toggle: CheckButton = null
var touch_mode_btn: Button = null
var _footer_label: Label = null
var touch_opacity_btn: Button = null
var touch_scale_btn: Button = null
var touch_stick_mode_btn: Button = null
var _output_device_btn: Button = null
var _previous_focus: Control
var _is_mobile: bool = false
var _is_headless: bool = false
var _last_safe_inset: Vector4 = Vector4(INF, INF, INF, INF)
var _applied_perf_mode: int = -1
var _last_saved_snapshot: Dictionary = {}
var _dragging_bgm: bool = false
var _dragging_sfx: bool = false
const OUTPUT_DEVICE_TIP := "点击循环切换：自动(耳机优先) → 跟随系统默认 → 各输出设备"

func _enter_tree() -> void:
	# 同一实例重新挂树时不会再次执行 _ready。
	if is_instance_valid(backdrop):
		_bind_settings_signals()
		_sync_controls()

func _ready() -> void:
	if is_instance_valid(backdrop):
		return # request_ready() 重新入树时已由 _enter_tree 同步，复用原控件。
	_is_mobile = OS.has_feature("mobile")
	_is_headless = DisplayServer.get_name() == "headless"
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 30
	visible = false
	set_process(false)
	_build_ui()
	load_settings()
	_bind_settings_signals()

func _bind_settings_signals() -> void:
	_apply_safe_area()
	var viewport := get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.connect(_apply_safe_area)
	if not AudioManager.output_route_changed.is_connected(_sync_output_device_btn):
		AudioManager.output_route_changed.connect(_sync_output_device_btn)
	if not GameState.haptics_changed.is_connected(_sync_haptics_btn):
		GameState.haptics_changed.connect(_sync_haptics_btn)
	if not GameState.touch_mode_changed.is_connected(_on_touch_mode_changed):
		GameState.touch_mode_changed.connect(_on_touch_mode_changed)
	if GameState.has_signal("touch_prefs_changed") and not GameState.is_connected("touch_prefs_changed", _on_touch_prefs_changed):
		GameState.connect("touch_prefs_changed", _on_touch_prefs_changed)

func _exit_tree() -> void:
	set_process(false)
	_dragging_bgm = false
	_dragging_sfx = false
	_release_modal_focus(false)
	# 离树时收起内嵌镜头设置，重新挂树不得带着旧的打开状态重入。
	if _camera_panel != null and is_instance_valid(_camera_panel):
		_camera_panel.visible = false
	if AudioManager.output_route_changed.is_connected(_sync_output_device_btn):
		AudioManager.output_route_changed.disconnect(_sync_output_device_btn)
	if GameState.haptics_changed.is_connected(_sync_haptics_btn):
		GameState.haptics_changed.disconnect(_sync_haptics_btn)
	if GameState.touch_mode_changed.is_connected(_on_touch_mode_changed):
		GameState.touch_mode_changed.disconnect(_on_touch_mode_changed)
	# 与连接处对称：该信号是可选的，直接访问属性会在缺失时抛错。
	if GameState.has_signal("touch_prefs_changed") and GameState.is_connected("touch_prefs_changed", _on_touch_prefs_changed):
		GameState.disconnect("touch_prefs_changed", _on_touch_prefs_changed)
	var viewport := get_viewport()
	if viewport != null and viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.disconnect(_apply_safe_area)

func _build_ui() -> void:
	backdrop = ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.08, 0.68)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	# 安全区不足时允许双向滚动，保留按钮热区和居中布局。
	_safe_center = ScrollContainer.new()
	_safe_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_safe_center.follow_focus = true
	_safe_center.scroll_deadzone = 8
	backdrop.add_child(_safe_center)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_center.add_child(center)

	var panel := PanelContainer.new()
	panel.name = "SettingsCard"
	panel.custom_minimum_size = Vector2(580, 0)
	panel.add_theme_stylebox_override("panel", _box(Color(0.05, 0.07, 0.14, 0.96), Color(0.95, 0.78, 0.34, 0.86), 2, 14))
	center.add_child(panel)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 26)
	mg.add_theme_constant_override("margin_right", 26)
	mg.add_theme_constant_override("margin_top", 10)
	mg.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	mg.add_child(vb)

	var header := HBoxContainer.new()
	vb.add_child(header)
	header.add_child(_label("设置", 24, Color(1.0, 0.88, 0.50), true))
	_badge = _label("", 14, Color(0.64, 0.88, 1.0))
	header.add_child(_badge)
	vb.add_child(_label("音频与画面偏好 · 修改即时生效并自动保存", 12, Color(0.68, 0.84, 1.0, 0.86)))

	bgm_toggle = _make_toggle(vb, "背景音乐开关", "BgmToggle", _on_bgm_toggled)
	volume_slider = _make_slider(vb, "背景音乐音量", "BgmVolumeSlider", MAX_VOLUME_DB, _on_volume_changed)
	volume_slider.drag_started.connect(_on_bgm_drag_started)
	volume_slider.drag_ended.connect(_on_bgm_drag_ended)
	volume_value_label = _make_readout(volume_slider)
	sfx_toggle = _make_toggle(vb, "音效开关", "SfxToggle", _on_sfx_toggled)
	sfx_slider = _make_slider(vb, "音效音量", "SfxVolumeSlider", 6.0, _on_sfx_volume_changed)
	sfx_slider.drag_started.connect(_on_sfx_drag_started)
	sfx_slider.drag_ended.connect(_on_sfx_drag_ended)
	sfx_value_label = _make_readout(sfx_slider)
	_output_device_btn = _make_output_device_button(vb)
	glow_toggle = _make_toggle(vb, "辉光特效开关", "GlowToggle", _on_glow_toggled)
	shake_toggle = _make_toggle(vb, "镜头震动", "ShakeToggle", _on_shake_toggled)
	haptics_btn = _make_touch_sub_button(shake_toggle.get_parent() as Control, "HapticsButton", Vector2(130, 32), 14, "手机按键与战斗震动，不影响镜头震动")
	haptics_btn.pressed.connect(_on_haptics_pressed)
	# 与触觉震动同行紧凑入口：不新增行、不撑高 SettingsCard（ResponsiveLayoutQA 高度红线）。
	camera_settings_btn = _make_touch_sub_button(shake_toggle.get_parent() as Control, "CameraSettingsButton", Vector2(112, 32), 14, "人称 / 高度 / 距离 / 灵敏度 / Y 轴反转，实时生效并自动保存")
	camera_settings_btn.text = "镜头设置 ▸"
	camera_settings_btn.pressed.connect(_on_camera_settings_pressed)
	perf_mode_toggle = _make_toggle(vb, "流畅画质（核显推荐）", "PerfModeToggle", _on_perf_mode_toggled)
	touch_mode_btn = _make_touch_mode_button(vb)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	vb.add_child(actions)
	_make_button(actions, "ResetButton", "恢复默认", restore_defaults)
	_close_btn = _make_button(actions, "CloseButton", "关闭", close_panel, true)
	_restart_btn = _make_button(actions, "RestartButton", "重新开局", _request_restart)
	_menu_btn = _make_button(actions, "ReturnMenuButton", "返回大厅", _request_menu)
	_footer_label = _label(FOOTER_TEXT_PC, 12, Color(0.68, 0.78, 0.92, 0.82))
	_footer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(_footer_label)
	set_in_match_mode(in_match_mode, _lan_live)

func _apply_safe_area() -> void:
	if _safe_center == null or not is_inside_tree():
		return
	# 屏幕安全区是物理屏幕坐标。桌面窗口、无头和独立 SubViewport 不继承手机内缩。
	var inset := Vector4.ZERO
	var viewport := get_viewport()
	if _is_mobile and not _is_headless and viewport == get_tree().root:
		var window_rect := Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
		var safe := window_rect.intersection(DisplayServer.get_display_safe_area())
		if safe.has_area():
			var ratio := viewport.get_visible_rect().size / Vector2(window_rect.size)
			var start := Vector2(safe.position - window_rect.position) * ratio
			var end := Vector2(safe.end - window_rect.end) * ratio
			inset = Vector4(start.x, start.y, end.x, end.y)
	if inset == _last_safe_inset:
		return
	_last_safe_inset = inset
	_safe_center.offset_left = inset.x
	_safe_center.offset_top = inset.y
	_safe_center.offset_right = inset.z
	_safe_center.offset_bottom = inset.w

func set_in_match_mode(enabled: bool, is_lan_live: bool = false) -> void:
	in_match_mode = enabled
	_lan_live = enabled and is_lan_live
	if _badge == null:
		return
	_badge.visible = enabled
	_badge.text = "联机对战中（背景不暂停）" if _lan_live else "单机已暂停"
	_close_btn.text = "继续战斗" if enabled else "关闭"
	_restart_btn.visible = enabled
	_restart_btn.disabled = _lan_live
	_restart_btn.tooltip_text = "联机对战中无法单方面重新开局" if _lan_live else ""
	_menu_btn.visible = enabled

func _play_ui(kind: String) -> void:
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui(kind)

func _request_restart() -> void:
	if in_match_mode and not _lan_live:
		_close_with_sound("confirm")
		restart_requested.emit()

func _request_menu() -> void:
	if in_match_mode:
		close_panel()
		return_menu_requested.emit()

func _process(_delta: float) -> void:
	# 单机暂停时 AudioManager 不处理帧，仍允许设置页发现刚插入的耳机。
	if visible and get_tree().paused:
		AudioManager.poll_output_devices()

func _guard_modal_focus(owner: Control) -> void:
	if visible and is_instance_valid(owner) and not is_ancestor_of(owner):
		bgm_toggle.grab_focus()

func _release_modal_focus(restore: bool) -> void:
	var viewport := get_viewport()
	if viewport != null and viewport.gui_focus_changed.is_connected(_guard_modal_focus):
		viewport.gui_focus_changed.disconnect(_guard_modal_focus)
	if restore and is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree() and not _previous_focus.is_queued_for_deletion():
		_previous_focus.grab_focus()
	_previous_focus = null

func open_panel() -> void:
	_apply_safe_area()
	_sync_controls()
	if not visible:
		if _safe_center != null:
			_safe_center.scroll_horizontal = 0
			_safe_center.scroll_vertical = 0
		var viewport := get_viewport()
		_previous_focus = viewport.gui_get_focus_owner()
		visible = true
		set_process(true)
		if viewport != null and not viewport.gui_focus_changed.is_connected(_guard_modal_focus):
			viewport.gui_focus_changed.connect(_guard_modal_focus)
		bgm_toggle.grab_focus()
		_play_ui("confirm")

func close_panel() -> void:
	_close_with_sound("cancel")

func _close_with_sound(kind: String) -> void:
	if not visible:
		return
	# 先收起叠在上层的镜头设置，避免父层隐藏后子 CanvasLayer 残留为孤儿模态。
	if _camera_panel_open():
		_camera_panel.close_panel()
	_dragging_bgm = false
	_dragging_sfx = false
	_play_ui(kind)
	save_settings()
	visible = false
	set_process(false)
	_release_modal_focus(true)
	closed.emit()

func load_settings() -> void:
	bgm_enabled = not AudioManager.bgm_muted
	glow_enabled = true
	perf_mode_enabled = false
	var has_saved_touch_mode := false
	var touch_mode := int(GameState.touch_control_mode)
	var touch_opacity_lvl := 1
	var touch_scale_lvl := 1
	var touch_floating := false
	var volume_db := clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB)

	var cfg := GameState.load_settings_config()
	if cfg != null:
		GameState.load_haptics(cfg)
		GameState.load_camera_prefs(cfg)
		if cfg.has_section_key(CFG_SECTION, "bgm_muted"):
			bgm_enabled = not bool(cfg.get_value(CFG_SECTION, "bgm_muted"))
		elif cfg.has_section_key(CFG_SECTION, "bgm_enabled"):
			bgm_enabled = bool(cfg.get_value(CFG_SECTION, "bgm_enabled"))
		if cfg.has_section_key(CFG_SECTION, "bgm_volume_db"):
			volume_db = clampf(float(cfg.get_value(CFG_SECTION, "bgm_volume_db")), MIN_VOLUME_DB, MAX_VOLUME_DB)
		if cfg.has_section_key(CFG_SECTION, "glow_enabled"):
			glow_enabled = bool(cfg.get_value(CFG_SECTION, "glow_enabled"))
		perf_mode_enabled = bool(cfg.get_value(CFG_SECTION, "perf_mode_enabled", false))
		if cfg.has_section_key(CFG_SECTION, "touch_control_mode"):
			has_saved_touch_mode = true
			touch_mode = int(cfg.get_value(CFG_SECTION, "touch_control_mode", GameState.TouchControlMode.AUTO))
		touch_opacity_lvl = int(cfg.get_value(CFG_SECTION, "touch_opacity_level", 1))
		touch_scale_lvl = int(cfg.get_value(CFG_SECTION, "touch_scale_level", 1))
		touch_floating = bool(cfg.get_value(CFG_SECTION, "touch_floating_stick", false))

		AudioManager.set_sfx_muted(bool(cfg.get_value(CFG_SECTION, "sfx_muted", AudioManager.sfx_muted)))
		AudioManager.set_sfx_volume_db(float(cfg.get_value(CFG_SECTION, "sfx_volume_db", AudioManager.sfx_volume_db)))
		AudioManager.camera_shake_enabled = bool(cfg.get_value(CFG_SECTION, "camera_shake_enabled", AudioManager.camera_shake_enabled))

	AudioManager.set_bgm_muted(not bgm_enabled)
	AudioManager.set_bgm_volume_db(volume_db)
	if has_saved_touch_mode:
		GameState.set_touch_control_mode(touch_mode)
	if GameState.has_method("set_touch_prefs"):
		GameState.set_touch_prefs(touch_opacity_lvl, touch_floating, touch_scale_lvl)
	_apply_perf_mode()
	_sync_controls()
	if cfg != null:
		_last_saved_snapshot = _settings_snapshot()

func _settings_snapshot() -> Dictionary:
	return {
		"haptics_enabled": GameState.is_haptics_enabled(),
		"bgm_muted": AudioManager.bgm_muted,
		"bgm_volume_db": snappedf(clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB), 0.01),
		"glow_enabled": glow_enabled,
		"perf_mode_enabled": perf_mode_enabled,
		"touch_control_mode": int(GameState.touch_control_mode),
		"touch_opacity_level": int(GameState.touch_opacity_level),
		"touch_scale_level": int(GameState.touch_scale_level),
		"touch_floating_stick": bool(GameState.touch_floating_stick),
		"sfx_muted": AudioManager.sfx_muted,
		"sfx_volume_db": snappedf(AudioManager.sfx_volume_db, 0.01),
		"camera_shake_enabled": AudioManager.camera_shake_enabled,
		"camera_view_mode": int(GameState.camera_view_mode),
		"camera_height_level": int(GameState.camera_height_level),
		"camera_distance_level": int(GameState.camera_distance_level),
		"camera_sensitivity": snappedf(GameState.camera_sensitivity, 0.001),
		"camera_invert_y": bool(GameState.camera_invert_y),
		"output_device": str(AudioManager.output_device_pref),
	}

func save_settings() -> void:
	_save_settings_impl(false)

func _save_settings_impl(force: bool = false) -> void:
	bgm_enabled = not AudioManager.bgm_muted
	var snap := _settings_snapshot()
	if not force and not _last_saved_snapshot.is_empty() and snap == _last_saved_snapshot and FileAccess.file_exists(SAVE_PATH):
		return
	var cfg := GameState.load_settings_config()
	if cfg == null:
		return
	cfg.set_value(CFG_SECTION, "haptics_enabled", GameState.is_haptics_enabled())
	cfg.set_value(CFG_SECTION, "bgm_muted", AudioManager.bgm_muted)
	cfg.set_value(CFG_SECTION, "bgm_volume_db", clampf(AudioManager.bgm_volume_db, MIN_VOLUME_DB, MAX_VOLUME_DB))
	cfg.set_value(CFG_SECTION, "glow_enabled", glow_enabled)
	cfg.set_value(CFG_SECTION, "perf_mode_enabled", perf_mode_enabled)
	cfg.set_value(CFG_SECTION, "touch_control_mode", int(GameState.touch_control_mode))
	cfg.set_value(CFG_SECTION, "touch_opacity_level", int(GameState.touch_opacity_level))
	cfg.set_value(CFG_SECTION, "touch_scale_level", GameState.touch_scale_level)
	cfg.set_value(CFG_SECTION, "touch_floating_stick", bool(GameState.touch_floating_stick))
	cfg.set_value(CFG_SECTION, "sfx_muted", AudioManager.sfx_muted)
	cfg.set_value(CFG_SECTION, "sfx_volume_db", AudioManager.sfx_volume_db)
	cfg.set_value(CFG_SECTION, "camera_shake_enabled", AudioManager.camera_shake_enabled)
	GameState.save_camera_prefs(cfg)
	cfg.set_value(AudioManager.AUDIO_SETTINGS_SECTION, "output_device", AudioManager.output_device_pref)
	if cfg.save(SAVE_PATH) != OK:
		push_warning("设置保存失败")
	else:
		_last_saved_snapshot = snap

func restore_defaults() -> void:
	GameState.apply_haptics_enabled(true)
	bgm_enabled = true
	glow_enabled = true
	perf_mode_enabled = false
	GameState.set_touch_control_mode(GameState.TouchControlMode.AUTO)
	if GameState.has_method("set_touch_prefs"):
		GameState.set_touch_prefs(1, false, 1)
	GameState.reset_camera_prefs()
	_apply_perf_mode()
	AudioManager.set_sfx_muted(false)
	AudioManager.set_sfx_volume_db(0.0)
	AudioManager.camera_shake_enabled = true
	AudioManager.set_bgm_muted(false)
	AudioManager.set_bgm_volume_db(DEFAULT_BGM_VOLUME_DB)
	if AudioManager.output_device_pref != "Auto":
		AudioManager.set_output_device_pref("Auto", false) # 交给下方 save_settings 一次写入
	_sync_controls()
	save_settings()
	_play_ui("confirm")
	glow_changed.emit(glow_enabled)
	bgm_mute_changed.emit(AudioManager.bgm_muted)
	sfx_mute_changed.emit(AudioManager.sfx_muted)

func sync_bgm_from_audio(persist: bool = false) -> void:
	bgm_enabled = not AudioManager.bgm_muted
	if bgm_toggle != null:
		_sync_toggle(bgm_toggle, bgm_enabled)
		volume_slider.set_value_no_signal(AudioManager.bgm_volume_db)
		_update_volume_label(volume_slider, volume_value_label)
	if persist:
		save_settings()

func _sync_toggle(toggle: CheckButton, enabled: bool) -> void:
	if toggle.button_pressed != enabled:
		toggle.set_pressed_no_signal(enabled)
	var want_text := "开启" if enabled else "关闭"
	if toggle.text != want_text:
		toggle.text = want_text

func _sync_controls() -> void:
	sync_bgm_from_audio()
	_sync_touch_mode_btn()
	_sync_output_device_btn()
	if sfx_toggle == null:
		return
	_sync_toggle(sfx_toggle, not AudioManager.sfx_muted)
	_sync_toggle(glow_toggle, glow_enabled)
	_sync_haptics_btn(GameState.is_haptics_enabled())
	_sync_toggle(shake_toggle, AudioManager.camera_shake_enabled)
	_sync_toggle(perf_mode_toggle, perf_mode_enabled)
	sfx_slider.set_value_no_signal(AudioManager.sfx_volume_db)
	_update_volume_label(sfx_slider, sfx_value_label)

func _update_volume_label(slider: HSlider, readout: Label) -> void:
	var pct := roundi(slider.ratio * 100.0)
	readout.text = "%d%% · %.1f dB" % [pct, slider.value]

func _on_sfx_toggled(enabled: bool) -> void:
	if (not AudioManager.sfx_muted) == enabled:
		_sync_toggle(sfx_toggle, enabled)
		return
	AudioManager.set_sfx_muted(not enabled)
	_sync_toggle(sfx_toggle, enabled)
	_play_ui("confirm")
	save_settings()
	sfx_mute_changed.emit(not enabled)

func _on_sfx_drag_started() -> void:
	_dragging_sfx = true

func _on_sfx_volume_changed(value: float) -> void:
	AudioManager.set_sfx_volume_db(value)
	_update_volume_label(sfx_slider, sfx_value_label)
	if not _dragging_sfx:
		save_settings()

func _on_sfx_drag_ended(value_changed: bool) -> void:
	_dragging_sfx = false
	if value_changed:
		save_settings()
		if not AudioManager.sfx_muted:
			_play_ui("confirm")

func _on_shake_toggled(enabled: bool) -> void:
	if AudioManager.camera_shake_enabled == enabled:
		_sync_toggle(shake_toggle, enabled)
		return
	AudioManager.camera_shake_enabled = enabled
	_sync_toggle(shake_toggle, enabled)
	_play_ui("confirm")
	save_settings()

func _on_perf_mode_toggled(enabled: bool) -> void:
	if perf_mode_enabled == enabled:
		_sync_toggle(perf_mode_toggle, enabled)
		return
	perf_mode_enabled = enabled
	_apply_perf_mode()
	_sync_toggle(perf_mode_toggle, enabled)
	_play_ui("confirm")
	save_settings()

func _sync_haptics_btn(enabled: bool) -> void:
	haptics_btn.text = "触觉震动: 开" if enabled else "触觉震动: 关"

func _on_haptics_pressed() -> void:
	GameState.set_haptics_enabled(not GameState.is_haptics_enabled())
	_play_ui("confirm")

func _on_camera_settings_pressed() -> void:
	if _camera_panel == null or not is_instance_valid(_camera_panel):
		_camera_panel = CameraSettingsPanel.new()
		add_child(_camera_panel)
	_camera_panel.open_panel()
	_play_ui("confirm")

func _camera_panel_open() -> bool:
	return _camera_panel != null and is_instance_valid(_camera_panel) and _camera_panel.visible

func _on_touch_mode_pressed() -> void:
	var next_mode := (int(GameState.touch_control_mode) + 1) % 3
	GameState.set_touch_control_mode(next_mode)
	_sync_touch_mode_btn()
	_play_ui("confirm")
	save_settings()

func _on_touch_opacity_pressed() -> void:
	var next_lvl := (int(GameState.touch_opacity_level) + 1) % 3
	GameState.set_touch_prefs(next_lvl, GameState.touch_floating_stick)
	_sync_touch_mode_btn()
	_play_ui("confirm")
	save_settings()

func _on_touch_stick_mode_pressed() -> void:
	GameState.set_touch_prefs(int(GameState.touch_opacity_level), not GameState.touch_floating_stick)
	_sync_touch_mode_btn()
	_play_ui("confirm")
	save_settings()

func _on_touch_scale_pressed() -> void:
	var next_scale := (GameState.touch_scale_level + 1) % 3
	GameState.set_touch_prefs(GameState.touch_opacity_level, GameState.touch_floating_stick, next_scale)
	_sync_touch_mode_btn()
	_play_ui("click")
	save_settings()

func _on_touch_prefs_changed() -> void:
	_sync_touch_mode_btn()

func _on_touch_mode_changed(_active: bool) -> void:
	_sync_touch_mode_btn()

func _sync_touch_mode_btn() -> void:
	if _footer_label != null:
		_footer_label.text = FOOTER_TEXT_TOUCH if GameState.is_touch_controls_active() else FOOTER_TEXT_PC
	if touch_mode_btn != null:
		touch_mode_btn.text = GameState.get_touch_mode_label()
	if touch_opacity_btn != null and GameState.has_method("get_touch_opacity_label"):
		touch_opacity_btn.text = GameState.get_touch_opacity_label()
	if touch_scale_btn != null:
		touch_scale_btn.text = GameState.get_touch_scale_label()
	if touch_stick_mode_btn != null:
		touch_stick_mode_btn.text = "浮动" if GameState.touch_floating_stick else "固定"
		touch_stick_mode_btn.tooltip_text = "当前：随手浮现（左下半屏按哪儿底盘落哪儿，抬手回位）；点击切换固定" if GameState.touch_floating_stick else "当前：固定底盘（肌肉记忆稳）；点击切换随手浮现"

func _apply_perf_mode() -> void:
	if _is_headless or not is_inside_tree():
		return
	var target_state := 1 if perf_mode_enabled else 0
	if _applied_perf_mode == target_state:
		return
	_applied_perf_mode = target_state
	var viewport := get_viewport()
	viewport.scaling_3d_scale = 0.78 if perf_mode_enabled else 1.0
	# 主菜单和对战共用根视口，切换场景后仍按项目原画质恢复。
	var msaa := int(ProjectSettings.get_setting_with_override("rendering/anti_aliasing/quality/msaa_3d"))
	viewport.msaa_3d = Viewport.MSAA_DISABLED if perf_mode_enabled else msaa as Viewport.MSAA
	const FILTER := "rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality"
	if ProjectSettings.has_setting(FILTER):
		var quality := int(ProjectSettings.get_setting_with_override(FILTER))
		if perf_mode_enabled:
			quality = maxi(0, quality - 1)
		RenderingServer.directional_soft_shadow_filter_set_quality(quality as RenderingServer.ShadowQuality)

func _on_bgm_toggled(button_pressed: bool) -> void:
	if bgm_enabled == button_pressed and (not AudioManager.bgm_muted) == button_pressed:
		_sync_toggle(bgm_toggle, button_pressed)
		return
	bgm_enabled = button_pressed
	AudioManager.set_bgm_muted(not button_pressed)
	_play_ui("confirm")
	bgm_toggle.text = "开启" if button_pressed else "关闭"
	save_settings()
	bgm_mute_changed.emit(not button_pressed)

func _on_bgm_drag_started() -> void:
	_dragging_bgm = true

func _on_bgm_drag_ended(value_changed: bool) -> void:
	_dragging_bgm = false
	if value_changed:
		save_settings()

func _on_volume_changed(value: float) -> void:
	var db := clampf(value, MIN_VOLUME_DB, MAX_VOLUME_DB)
	AudioManager.set_bgm_volume_db(db)
	_update_volume_label(volume_slider, volume_value_label)
	if not _dragging_bgm:
		save_settings()

func _on_glow_toggled(button_pressed: bool) -> void:
	if glow_enabled == button_pressed:
		_sync_toggle(glow_toggle, button_pressed)
		return
	glow_enabled = button_pressed
	_play_ui("confirm")
	glow_toggle.text = "开启" if button_pressed else "关闭"
	save_settings()
	glow_changed.emit(glow_enabled)

func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	# 镜头设置叠在本层之上时，Esc 优先交给它关闭，本层保持打开。
	if _camera_panel_open():
		return
	var ke := event as InputEventKey
	if ke.pressed and not ke.echo and (ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		close_panel()

# ====================== 样式辅助 ======================
func _make_toggle(parent: Control, caption: String, id: String, callback: Callable) -> CheckButton:
	var row := _make_row(parent)
	row.add_child(_label(caption, 16, Color(0.95, 0.97, 1.0), true))
	var toggle := CheckButton.new()
	toggle.name = id
	toggle.custom_minimum_size = Vector2(112, 40)
	_style_check(toggle)
	toggle.toggled.connect(callback)
	row.add_child(toggle)
	return toggle

func _make_touch_mode_button(parent: Control) -> Button:
	var row := _make_row(parent)
	row.add_theme_constant_override("separation", 8)
	var title := _label("手机触控按键", 16, Color(0.95, 0.97, 1.0), true)
	title.custom_minimum_size.x = 96
	row.add_child(title)
	touch_mode_btn = _make_touch_sub_button(row, "TouchModeButton", Vector2(150, 32), 14, "点击循环切换：自动 → 始终开启 → 始终关闭")
	touch_mode_btn.pressed.connect(_on_touch_mode_pressed)
	touch_opacity_btn = _make_touch_sub_button(row, "TouchOpacityButton", Vector2(92, 32), 13, "触控按键不透明度：100% 清晰 → 80% 均衡 → 58% 轻透")
	touch_opacity_btn.pressed.connect(_on_touch_opacity_pressed)
	touch_stick_mode_btn = _make_touch_sub_button(row, "TouchStickModeButton", Vector2(52, 32), 13, "摇杆模式：固定底盘 ↔ 随手浮现")
	touch_stick_mode_btn.pressed.connect(_on_touch_stick_mode_pressed)
	touch_scale_btn = _make_touch_sub_button(row, "TouchScaleButton", Vector2(80, 32), 13, "摇杆与副按键大小：小 85% → 标准 100% → 大 115%")
	touch_scale_btn.pressed.connect(_on_touch_scale_pressed)
	return touch_mode_btn

func _make_output_device_button(parent: Control) -> Button:
	var row := _make_row(parent)
	var title := _label("音频输出", 16, Color(0.95, 0.97, 1.0), true)
	row.add_child(title)
	var btn := Button.new()
	btn.name = "OutputDeviceButton"
	# 触控友好：高度不低于 40px；宽度占满剩余空间，过长设备名自动省略号而不撑破面板。
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.clip_text = true
	btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(1.0, 0.88, 0.50))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.62))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.92, 0.62))
	_style_button(btn, Color(0.10, 0.14, 0.24), Color(0.16, 0.21, 0.33), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.84, 0.40))
	btn.tooltip_text = OUTPUT_DEVICE_TIP
	btn.mouse_entered.connect(func():
		if not btn.disabled:
			_play_ui("hover")
	)
	btn.pressed.connect(_on_output_device_pressed)
	row.add_child(btn)
	return btn

func _sync_output_device_btn() -> void:
	if _output_device_btn == null:
		return
	# 与 AudioManager 的设备监听条件一致，保留原行高和键位，避免无效切换写进配置。
	_output_device_btn.disabled = _is_mobile or _is_headless or AudioServer.get_driver_name() == "Dummy"
	if _output_device_btn.disabled:
		_output_device_btn.text = "跟随系统，请在系统设置中切换" if _is_mobile else "当前环境不支持切换输出设备"
		_output_device_btn.tooltip_text = _output_device_btn.text
		return
	var label := AudioManager.get_output_device_label()
	_output_device_btn.tooltip_text = label + "\n" + OUTPUT_DEVICE_TIP
	_output_device_btn.text = "切换 ▸ %s" % label

func _on_output_device_pressed() -> void:
	if _output_device_btn == null or _output_device_btn.disabled:
		return
	AudioManager.cycle_output_device()
	_sync_output_device_btn()
	_play_ui("confirm")

func _make_touch_sub_button(parent: Control, id: String, min_size: Vector2, font_size: int, tip: String) -> Button:
	var btn := Button.new()
	btn.name = id
	btn.custom_minimum_size = Vector2(min_size.x, maxf(min_size.y, 40.0))
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(1.0, 0.88, 0.50))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.62))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.92, 0.62))
	_style_button(btn, Color(0.10, 0.14, 0.24), Color(0.16, 0.21, 0.33), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.84, 0.40))
	btn.tooltip_text = tip
	btn.mouse_entered.connect(func():
		if not btn.disabled:
			_play_ui("hover")
	)
	parent.add_child(btn)
	return btn

func _make_slider(parent: Control, caption: String, id: String, maximum: float, callback: Callable) -> HSlider:
	var row := _make_row(parent)
	var title := _label(caption, 16, Color(0.95, 0.97, 1.0))
	title.custom_minimum_size.x = 100
	row.add_child(title)
	var slider := HSlider.new()
	slider.name = id
	slider.min_value = MIN_VOLUME_DB
	slider.max_value = maximum
	slider.step = 0.5
	slider.custom_minimum_size = Vector2(190, 40)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(callback)
	row.add_child(slider)
	return slider

func _make_readout(slider: HSlider) -> Label:
	var readout := _label("", 13, Color(1.0, 0.86, 0.44))
	readout.custom_minimum_size.x = 132
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.get_parent().add_child(readout)
	return readout

func _make_button(parent: Control, id: String, caption: String, callback: Callable, primary: bool = false) -> Button:
	var btn := Button.new()
	btn.name = id
	btn.text = caption
	btn.custom_minimum_size = Vector2(118, 44)
	btn.add_theme_font_size_override("font_size", 14)
	if primary:
		btn.add_theme_color_override("font_color", Color(0.10, 0.07, 0.02))
		btn.add_theme_color_override("font_hover_color", Color(0.10, 0.07, 0.02))
		_style_button(btn, Color(0.95, 0.78, 0.32), Color(1.0, 0.88, 0.48), Color(1.0, 0.92, 0.62), Color(1.0, 0.98, 0.85))
	else:
		btn.add_theme_color_override("font_color", Color(0.94, 0.90, 0.80))
		_style_button(btn, Color(0.08, 0.11, 0.20), Color(0.15, 0.18, 0.28), Color(0.95, 0.78, 0.34, 0.52), Color(1.0, 0.84, 0.40))
	btn.mouse_entered.connect(func():
		if not btn.disabled:
			_play_ui("hover")
	)
	btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn

func _make_row(parent: Control) -> HBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(Color(0.08, 0.11, 0.20, 0.88), Color(0.95, 0.78, 0.34, 0.24), 1, 8))
	parent.add_child(card)
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 14)
	mg.add_theme_constant_override("margin_right", 14)
	mg.add_theme_constant_override("margin_top", 4)
	mg.add_theme_constant_override("margin_bottom", 4)
	card.add_child(mg)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	mg.add_child(hb)
	return hb

func _label(txt: String, font_size: int, col: Color, expand: bool = false) -> Label:
	var lb := Label.new()
	lb.text = txt
	lb.add_theme_font_size_override("font_size", font_size)
	lb.add_theme_color_override("font_color", col)
	if expand:
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lb

func _style_check(btn: CheckButton) -> void:
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.88, 0.50))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.88, 0.50))

func _box(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(bw)
	st.set_corner_radius_all(radius)
	if bw >= 2:
		st.shadow_color = Color(0, 0, 0, 0.48)
		st.shadow_size = 12
	return st

func _style_button(btn: Button, bg: Color, hover_bg: Color, border: Color, hover_border: Color) -> void:
	btn.add_theme_stylebox_override("normal", _box(bg, border, 1, 8))
	btn.add_theme_stylebox_override("hover", _box(hover_bg, hover_border, 2, 8))
	btn.add_theme_stylebox_override("pressed", _box(hover_bg.darkened(0.12), hover_border, 2, 8))
	btn.add_theme_stylebox_override("focus", _box(hover_bg, hover_border, 2, 8))
