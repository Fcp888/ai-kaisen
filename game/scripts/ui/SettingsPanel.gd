extends CanvasLayer
class_name SettingsPanel
## 菜单与对战共用设置。暂停和场景切换由调用方管理。

signal restart_requested()
signal return_menu_requested()
signal sfx_mute_changed(muted: bool)
signal glow_changed(enabled: bool)
signal bgm_mute_changed(muted: bool)
signal closed()

const SettingsStorage = preload("res://scripts/ui/settings/SettingsStorage.gd")
const SettingsRowBuilder = preload("res://scripts/ui/settings/SettingsRowBuilder.gd")
const SAVE_PATH: String = SettingsStorage.SAVE_PATH
const CFG_SECTION: String = SettingsStorage.CFG_SECTION
const MIN_VOLUME_DB: float = SettingsStorage.MIN_VOLUME_DB
const MAX_VOLUME_DB: float = SettingsStorage.MAX_VOLUME_DB
const DEFAULT_BGM_VOLUME_DB: float = SettingsStorage.DEFAULT_BGM_VOLUME_DB
const FOOTER_TEXT_PC := "F1 帮助  ·  F2 训练重置  ·  F3 站位  ·  M 静音  ·  Esc 设置"
const FOOTER_TEXT_TOUCH := "触控模式：左摇杆移动 · 右滑调视角 · 点右下圆盘出招（即时保存）"
const OUTPUT_DEVICE_TIP := "点击循环切换：自动(耳机优先) → 跟随系统默认 → 各输出设备"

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
	SettingsRowBuilder.build_ui(self)
	load_settings()
	_bind_settings_signals()

func _bind_settings_signals() -> void:
	_apply_safe_area()
	var viewport: Viewport = get_viewport()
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
	var viewport: Viewport = get_viewport()
	if viewport != null and viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.disconnect(_apply_safe_area)

func _apply_safe_area() -> void:
	SettingsStorage.apply_safe_area(self)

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

func _on_button_hover(btn: Button) -> void:
	if not btn.disabled:
		_play_ui("hover")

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
	var viewport: Viewport = get_viewport()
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
		var viewport: Viewport = get_viewport()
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
	SettingsStorage.load_settings(self)

func save_settings() -> void:
	_save_settings_impl(false)

func _save_settings_impl(force: bool = false) -> void:
	SettingsStorage.save_settings_impl(self, force)

func restore_defaults() -> void:
	SettingsStorage.restore_defaults(self)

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
	var want_text: String = "开启" if enabled else "关闭"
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
	var pct: int = roundi(slider.ratio * 100.0)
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
	SettingsStorage.apply_perf_mode(self)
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
	var next_mode: int = (int(GameState.touch_control_mode) + 1) % 3
	GameState.set_touch_control_mode(next_mode)
	_sync_touch_mode_btn()
	_play_ui("confirm")
	save_settings()

func _on_touch_opacity_pressed() -> void:
	var next_lvl: int = (int(GameState.touch_opacity_level) + 1) % 3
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
	var next_scale: int = (GameState.touch_scale_level + 1) % 3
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
	var db: float = clampf(value, MIN_VOLUME_DB, MAX_VOLUME_DB)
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

func _sync_output_device_btn() -> void:
	if _output_device_btn == null:
		return
	# 与 AudioManager 的设备监听条件一致，保留原行高和键位，避免无效切换写进配置。
	_output_device_btn.disabled = _is_mobile or _is_headless or AudioServer.get_driver_name() == "Dummy"
	if _output_device_btn.disabled:
		_output_device_btn.text = "跟随系统，请在系统设置中切换" if _is_mobile else "当前环境不支持切换输出设备"
		_output_device_btn.tooltip_text = _output_device_btn.text
		return
	var label: String = AudioManager.get_output_device_label()
	_output_device_btn.tooltip_text = label + "\n" + OUTPUT_DEVICE_TIP
	_output_device_btn.text = "切换 ▸ %s" % label

func _on_output_device_pressed() -> void:
	if _output_device_btn == null or _output_device_btn.disabled:
		return
	AudioManager.cycle_output_device()
	_sync_output_device_btn()
	_play_ui("confirm")

func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	# 镜头设置叠在本层之上时，Esc 优先交给它关闭，本层保持打开。
	if _camera_panel_open():
		return
	var ke: InputEventKey = event as InputEventKey
	if ke.pressed and not ke.echo and (ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		close_panel()
