extends CanvasLayer
class_name CameraSettingsPanel
## 个性化镜头设置：人称 / 高度 / 距离 / 灵敏度 / Y 轴反转。
## 黑金毛玻璃风格与 SettingsPanel 一致；所有操作实时生效并自动保存至 user://settings.cfg。
## 战斗内由 HUD 挂载（F4 / 左下角按钮），大厅与战斗设置页由 SettingsPanel 内嵌入口唤起。

signal closed()

const StateScript = preload("res://scripts/autoload/GameState.gd")
const SAVE_PATH: String = StateScript.SETTINGS_PATH
const CARD_MAX_HEIGHT: float = 520.0
const FOOTER_TEXT := "实时生效 · 自动保存 · 战斗内 F4 快捷开关 · Esc 关闭"

var backdrop: ColorRect = null
var _safe_center: ScrollContainer = null
var _card: PanelContainer = null
var view_btn: Button = null
var height_btn: Button = null
var dist_btn: Button = null
var sens_slider: HSlider = null
var sens_readout: Label = null
var invert_toggle: CheckButton = null
var _restore_btn: Button = null
var _close_btn: Button = null
var _previous_focus: Control = null

func _enter_tree() -> void:
	# 同一实例重新挂树时不会再次执行 _ready，复用原控件并重新接好监听。
	if is_instance_valid(backdrop):
		_bind_panel_signals()
		_sync_controls()

func _ready() -> void:
	if is_instance_valid(backdrop):
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 32
	visible = false
	_build_ui()
	_bind_panel_signals()
	_sync_controls()

func _bind_panel_signals() -> void:
	_apply_safe_area()
	var viewport := get_viewport()
	if viewport != null and not viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.connect(_apply_safe_area)
	if not GameState.camera_prefs_changed.is_connected(_sync_controls):
		GameState.camera_prefs_changed.connect(_sync_controls)

func _exit_tree() -> void:
	_release_modal_focus(false)
	if is_instance_valid(GameState) and GameState.camera_prefs_changed.is_connected(_sync_controls):
		GameState.camera_prefs_changed.disconnect(_sync_controls)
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

	_card = PanelContainer.new()
	_card.name = "CameraSettingsCard"
	_card.custom_minimum_size = Vector2(520, 0)
	_card.add_theme_stylebox_override("panel", _box(Color(0.05, 0.07, 0.14, 0.96), Color(0.95, 0.78, 0.34, 0.86), 2, 14))
	center.add_child(_card)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 24)
	mg.add_theme_constant_override("margin_right", 24)
	mg.add_theme_constant_override("margin_top", 8)
	mg.add_theme_constant_override("margin_bottom", 8)
	_card.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	mg.add_child(vb)

	var header := HBoxContainer.new()
	vb.add_child(header)
	header.add_child(_label("镜头设置", 24, Color(1.0, 0.88, 0.50), true))
	vb.add_child(_label("每位玩家独立的镜头手感 · 修改即时生效并自动保存", 12, Color(0.68, 0.84, 1.0, 0.86)))

	view_btn = _make_cycle_button(vb, "人称镜头", "CameraViewButton", Vector2(176, 40),
		"点击循环切换：第三人称（标准）→ 越肩近景 → 第一人称", _on_view_pressed)
	height_btn = _make_cycle_button(vb, "镜头高度", "CameraHeightButton", Vector2(130, 40),
		"点击循环切换：低视角 → 中视角 → 高视角", _on_height_pressed)
	dist_btn = _make_cycle_button(vb, "镜头距离", "CameraDistButton", Vector2(130, 40),
		"点击循环切换：近 → 中 → 远（第一人称下不生效）", _on_dist_pressed)

	var sens_row := _make_row(vb)
	var sens_title := _label("镜头灵敏度", 16, Color(0.95, 0.97, 1.0), true)
	sens_title.custom_minimum_size.x = 100
	sens_row.add_child(sens_title)
	sens_slider = HSlider.new()
	sens_slider.name = "CameraSensSlider"
	sens_slider.min_value = GameState.CAMERA_SENS_MIN
	sens_slider.max_value = GameState.CAMERA_SENS_MAX
	sens_slider.step = 0.05
	sens_slider.custom_minimum_size = Vector2(180, 40)
	sens_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sens_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sens_slider.value_changed.connect(_on_sens_changed)
	sens_row.add_child(sens_slider)
	sens_readout = _label("", 13, Color(1.0, 0.86, 0.44))
	sens_readout.custom_minimum_size.x = 118
	sens_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	sens_row.add_child(sens_readout)

	var invert_row := _make_row(vb)
	invert_row.add_child(_label("Y 轴俯仰方向", 16, Color(0.95, 0.97, 1.0), true))
	invert_toggle = CheckButton.new()
	invert_toggle.name = "CameraInvertYToggle"
	invert_toggle.custom_minimum_size = Vector2(128, 40)
	invert_toggle.add_theme_font_size_override("font_size", 14)
	invert_toggle.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	invert_toggle.add_theme_color_override("font_hover_color", Color(1.0, 0.88, 0.50))
	invert_toggle.add_theme_color_override("font_pressed_color", Color(1.0, 0.88, 0.50))
	invert_toggle.tooltip_text = "反转后：鼠标上移视角下俯、下移上仰（飞行摇杆习惯）"
	invert_toggle.toggled.connect(_on_invert_toggled)
	invert_row.add_child(invert_toggle)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	vb.add_child(actions)
	_restore_btn = _make_button(actions, "RestoreDefaultsButton", "恢复默认", restore_defaults)
	_restore_btn.custom_minimum_size = Vector2(118, 40)
	_close_btn = _make_button(actions, "CloseButton", "关闭 / 继续战斗", close_panel, true)
	_close_btn.custom_minimum_size = Vector2(160, 40)

	var footer := _label(FOOTER_TEXT, 12, Color(0.68, 0.78, 0.92, 0.82))
	footer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(footer)

func _apply_safe_area() -> void:
	if _safe_center == null or not is_inside_tree():
		return
	var inset := Vector4.ZERO
	var viewport := get_viewport()
	if OS.has_feature("mobile") and DisplayServer.get_name() != "headless" and viewport == get_tree().root:
		var window_rect := Rect2i(DisplayServer.window_get_position(), DisplayServer.window_get_size())
		var safe := window_rect.intersection(DisplayServer.get_display_safe_area())
		if safe.has_area():
			var ratio := viewport.get_visible_rect().size / Vector2(window_rect.size)
			var start := Vector2(safe.position - window_rect.position) * ratio
			var end := Vector2(safe.end - window_rect.end) * ratio
			inset = Vector4(start.x, start.y, end.x, end.y)
	_safe_center.offset_left = inset.x
	_safe_center.offset_top = inset.y
	_safe_center.offset_right = inset.z
	_safe_center.offset_bottom = inset.w

func _play_ui(kind: String) -> void:
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui(kind)

func _guard_modal_focus(owner: Control) -> void:
	if visible and is_instance_valid(owner) and not is_ancestor_of(owner):
		view_btn.grab_focus()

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
		_previous_focus = viewport.gui_get_focus_owner() if viewport != null else null
		visible = true
		if viewport != null and not viewport.gui_focus_changed.is_connected(_guard_modal_focus):
			viewport.gui_focus_changed.connect(_guard_modal_focus)
		view_btn.grab_focus()
		_play_ui("confirm")

func close_panel() -> void:
	if not visible:
		return
	_play_ui("cancel")
	visible = false
	_release_modal_focus(true)
	closed.emit()

func restore_defaults() -> void:
	GameState.reset_camera_prefs()
	var cfg := GameState.load_settings_config()
	if cfg != null:
		GameState.save_camera_prefs(cfg)
		if cfg.save(SAVE_PATH) != OK:
			push_warning("镜头设置保存失败")
	_sync_controls()
	_play_ui("confirm")

func _sync_controls() -> void:
	if view_btn == null:
		return
	view_btn.text = GameState.get_camera_view_label()
	height_btn.text = GameState.get_camera_height_label()
	var first_person: bool = GameState.camera_view_mode == GameState.CameraViewMode.FIRST_PERSON
	dist_btn.disabled = first_person
	dist_btn.text = "第一人称下不生效" if first_person else GameState.get_camera_distance_label()
	sens_slider.set_value_no_signal(GameState.camera_sensitivity)
	_update_sens_readout()
	invert_toggle.set_pressed_no_signal(GameState.camera_invert_y)
	invert_toggle.text = "反转 Y 轴" if GameState.camera_invert_y else "正常"

func _update_sens_readout() -> void:
	var sens := GameState.camera_sensitivity
	sens_readout.text = "%d%% · %.2fx" % [roundi(sens * 100.0), sens]

func _commit_prefs() -> void:
	GameState.set_camera_prefs(GameState.camera_view_mode, GameState.camera_height_level,
		GameState.camera_distance_level, GameState.camera_sensitivity, GameState.camera_invert_y)

func _on_view_pressed() -> void:
	var next_view := (GameState.camera_view_mode + 1) % 3
	GameState.set_camera_prefs(next_view, GameState.camera_height_level, GameState.camera_distance_level,
		GameState.camera_sensitivity, GameState.camera_invert_y)
	_sync_controls()
	_play_ui("confirm")

func _on_height_pressed() -> void:
	var next_h := (GameState.camera_height_level + 1) % 3
	GameState.set_camera_prefs(GameState.camera_view_mode, next_h, GameState.camera_distance_level,
		GameState.camera_sensitivity, GameState.camera_invert_y)
	_sync_controls()
	_play_ui("confirm")

func _on_dist_pressed() -> void:
	if dist_btn.disabled:
		return
	var next_d := (GameState.camera_distance_level + 1) % 3
	GameState.set_camera_prefs(GameState.camera_view_mode, GameState.camera_height_level, next_d,
		GameState.camera_sensitivity, GameState.camera_invert_y)
	_sync_controls()
	_play_ui("confirm")

func _on_sens_changed(value: float) -> void:
	GameState.set_camera_prefs(GameState.camera_view_mode, GameState.camera_height_level,
		GameState.camera_distance_level, value, GameState.camera_invert_y)
	_update_sens_readout()

func _on_invert_toggled(enabled: bool) -> void:
	GameState.set_camera_prefs(GameState.camera_view_mode, GameState.camera_height_level,
		GameState.camera_distance_level, GameState.camera_sensitivity, enabled)
	invert_toggle.text = "反转 Y 轴" if enabled else "正常"
	_play_ui("confirm")

func _input(event: InputEvent) -> void:
	if not visible or not (event is InputEventKey):
		return
	var ke := event as InputEventKey
	if ke.pressed and not ke.echo and (ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		close_panel()

# ====================== 样式辅助（与 SettingsPanel 黑金毛玻璃一致） ======================

func _make_cycle_button(parent: Control, caption: String, id: String, min_size: Vector2, tip: String, callback: Callable) -> Button:
	var row := _make_row(parent)
	row.add_child(_label(caption, 16, Color(0.95, 0.97, 1.0), true))
	var btn := Button.new()
	btn.name = id
	btn.custom_minimum_size = Vector2(min_size.x, maxf(min_size.y, 40.0))
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(1.0, 0.88, 0.50))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.62))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.92, 0.62))
	_style_button(btn, Color(0.10, 0.14, 0.24), Color(0.16, 0.21, 0.33), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.84, 0.40))
	btn.tooltip_text = tip
	btn.mouse_entered.connect(func():
		if not btn.disabled:
			_play_ui("hover")
	)
	btn.pressed.connect(callback)
	row.add_child(btn)
	return btn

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
	mg.add_theme_constant_override("margin_top", 2)
	mg.add_theme_constant_override("margin_bottom", 2)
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