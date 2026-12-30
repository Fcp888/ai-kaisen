extends RefCounted
## 主菜单顶栏、输入模式胶囊、触控热区适配与移动端安全区布局。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")

func build_top_bar(
		root: Control,
		on_back: Callable,
		on_bgm: Callable,
		on_settings: Callable,
		on_guide: Callable,
		on_history: Callable
) -> Dictionary:
	var top_bar := HBoxContainer.new()
	top_bar.set_anchors_preset(Control.PRESET_TOP_LEFT)
	top_bar.offset_left = 44
	top_bar.offset_top = 24
	top_bar.offset_right = 640
	top_bar.offset_bottom = 66
	top_bar.add_theme_constant_override("separation", 12)
	root.add_child(top_bar)

	var back_btn := Button.new()
	back_btn.text = "← 返回主页"
	back_btn.custom_minimum_size = Vector2(118, 40)
	back_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	back_btn.add_theme_font_size_override("font_size", 14)
	back_btn.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82))
	back_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	back_btn.add_theme_constant_override("outline_size", 2)
	MenuStyle.style_button(
		back_btn,
		Color(0.04, 0.06, 0.13, 0.88),
		Color(0.16, 0.13, 0.08, 0.94),
		Color(0.90, 0.74, 0.36, 0.62),
		Color(1.0, 0.86, 0.42, 0.98),
		6
	)
	back_btn.pressed.connect(on_back)
	top_bar.add_child(back_btn)

	var page_badge_panel := PanelContainer.new()
	page_badge_panel.add_theme_stylebox_override(
		"panel",
		MenuStyle.style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.94, 0.78, 0.36, 0.74), 1, 6, 3)
	)
	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 14)
	mg.add_theme_constant_override("margin_right", 14)
	mg.add_theme_constant_override("margin_top", 6)
	mg.add_theme_constant_override("margin_bottom", 6)
	page_badge_panel.add_child(mg)

	var page_badge_label := Label.new()
	page_badge_label.add_theme_font_size_override("font_size", 14)
	page_badge_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.54))
	page_badge_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	page_badge_label.add_theme_constant_override("outline_size", 2)
	mg.add_child(page_badge_label)
	top_bar.add_child(page_badge_panel)

	var bgm_btn := Button.new()
	bgm_btn.name = "BgmToggleButton"
	bgm_btn.text = "♪ BGM 开"
	bgm_btn.custom_minimum_size = Vector2(108, 40)
	bgm_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	bgm_btn.add_theme_font_size_override("font_size", 13)
	bgm_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	bgm_btn.add_theme_constant_override("outline_size", 2)
	MenuStyle.style_button(
		bgm_btn,
		Color(0.04, 0.06, 0.13, 0.88),
		Color(0.16, 0.13, 0.08, 0.94),
		Color(0.90, 0.74, 0.36, 0.62),
		Color(1.0, 0.86, 0.42, 0.98),
		6
	)
	bgm_btn.pressed.connect(on_bgm)
	top_bar.add_child(bgm_btn)

	var settings_btn := Button.new()
	settings_btn.name = "SettingsButton"
	settings_btn.text = "设置"
	settings_btn.custom_minimum_size = Vector2(66, 40)
	settings_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	settings_btn.add_theme_font_size_override("font_size", 13)
	settings_btn.add_theme_color_override("font_color", Color(1.0, 0.91, 0.58))
	settings_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	settings_btn.add_theme_constant_override("outline_size", 2)
	MenuStyle.style_button(
		settings_btn,
		Color(0.04, 0.06, 0.13, 0.88),
		Color(0.16, 0.13, 0.08, 0.94),
		Color(0.90, 0.74, 0.36, 0.62),
		Color(1.0, 0.86, 0.42, 0.98),
		6
	)
	settings_btn.pressed.connect(on_settings)
	top_bar.add_child(settings_btn)

	var guide_btn := Button.new()
	guide_btn.name = "GuideButton"
	guide_btn.text = "操作说明"
	guide_btn.custom_minimum_size = Vector2(88, 40)
	guide_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	guide_btn.add_theme_font_size_override("font_size", 14)
	guide_btn.add_theme_color_override("font_color", Color("#b8eeff"))
	guide_btn.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.82))
	guide_btn.add_theme_constant_override("outline_size", 2)
	MenuStyle.style_button(guide_btn, Color("#0d1d34ee"), Color("#163956f5"), Color("#4882a6"), Color("#8ae0ff"), 6)
	guide_btn.pressed.connect(on_guide)
	top_bar.add_child(guide_btn)

	var history_btn: Button = MenuStyle.history_button(top_bar, "战绩", 66, on_history)
	history_btn.name = "HistoryButton"
	history_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	history_btn.custom_minimum_size.y = 40

	return {
		"top_bar": top_bar,
		"back_btn": back_btn,
		"page_badge_panel": page_badge_panel,
		"page_badge_label": page_badge_label,
		"bgm_btn": bgm_btn,
		"settings_btn": settings_btn,
		"guide_btn": guide_btn,
		"history_btn": history_btn,
	}

func refresh_bgm_button(bgm_btn: Button) -> void:
	if bgm_btn == null:
		return
	var muted: bool = AudioManager.bgm_muted
	var caption: String = "♪ 静音" if muted else "♪ BGM 开"
	var ink: Color = Color(0.72, 0.78, 0.88) if muted else Color(1.0, 0.90, 0.56)
	if bgm_btn.text != caption:
		bgm_btn.text = caption
	if bgm_btn.get_theme_color("font_color") != ink:
		bgm_btn.add_theme_color_override("font_color", ink)

func make_input_mode_capsule(node_name: String, on_pressed: Callable, buttons_out: Array[Button]) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.custom_minimum_size = Vector2(0, 40)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 11)
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.90, 0.56))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.90, 0.56))
	btn.tooltip_text = "点击打开设置，切换「手机触控按键」"
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	MenuStyle.style_button(
		btn,
		Color(0.05, 0.10, 0.18, 0.90),
		Color(0.10, 0.20, 0.30, 0.96),
		Color(0.45, 0.80, 0.95, 0.50),
		Color(0.65, 0.90, 1.0, 0.95),
		20
	)
	for st_name: String in ["normal", "hover", "pressed", "focus"]:
		var sb := btn.get_theme_stylebox(st_name) as StyleBoxFlat
		if sb != null:
			sb.content_margin_left = 14
			sb.content_margin_right = 14
	btn.pressed.connect(on_pressed)
	buttons_out.append(btn)
	return btn

func refresh_input_mode_capsules(buttons: Array[Button]) -> void:
	var touch_active: bool = MenuStyle.is_touch_input_active()
	var caption: String = "输入：手机触控模式" if touch_active else "输入：键鼠模式（设置可开触控）"
	var ink: Color = Color("#93f0c2") if touch_active else Color("#a9e4ff")
	for btn: Button in buttons:
		if not is_instance_valid(btn):
			continue
		if btn.text != caption:
			btn.text = caption
		if btn.get_theme_color("font_color") != ink:
			btn.add_theme_color_override("font_color", ink)

func apply_touch_mode(
		touch: bool,
		buttons: Array[Button],
		pages: Array,
		guide_close: Button,
		history_close: Button
) -> void:
	refresh_input_mode_capsules(buttons)
	# 两页已有纵向滚动区，触控时扩展热区，切回键鼠时恢复原高度。
	for page in pages:
		if not is_instance_valid(page):
			continue
		for node in (page as Control).find_children("*", "Button", true, false):
			var btn := node as Button
			if btn == null:
				continue
			if not btn.has_meta("desktop_height"):
				btn.set_meta("desktop_height", btn.custom_minimum_size.y)
			var height: float = float(btn.get_meta("desktop_height"))
			var desired: float = maxf(40.0, height) if touch else height
			if btn.custom_minimum_size.y != desired:
				btn.custom_minimum_size.y = desired
	if is_instance_valid(guide_close):
		guide_close.custom_minimum_size.y = 44 if touch else 0
		guide_close.text = MenuStyle.modal_close_text()
	if is_instance_valid(history_close):
		history_close.custom_minimum_size.y = 44 if touch else 34
		history_close.text = MenuStyle.modal_close_text()

# PC 窗口安全区内缩恒为 0；移动端按屏幕安全区与窗口交集换算到画布逻辑坐标。
func apply_safe_area(menu: Node, ui_root: Control, top_bar: Control, overlays: Array[ColorRect]) -> void:
	if ui_root == null:
		return
	var window_size: Vector2i = DisplayServer.window_get_size()
	var safe_area: Rect2i = DisplayServer.get_display_safe_area()
	var inset_left: float = 0.0
	var inset_top: float = 0.0
	var inset_right: float = 0.0
	var inset_bottom: float = 0.0
	var is_mobile_platform: bool = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	var vp: Viewport = menu.get_viewport()
	if is_mobile_platform and vp == menu.get_tree().root and window_size.x > 0 and window_size.y > 0 and safe_area.size.x > 0 and safe_area.size.y > 0:
		var win_rect := Rect2i(DisplayServer.window_get_position(), window_size)
		var visible_safe: Rect2i = safe_area.intersection(win_rect)
		if visible_safe.size.x > 0 and visible_safe.size.y > 0:
			var view_size: Vector2 = vp.get_visible_rect().size
			if view_size.x > 0.0 and view_size.y > 0.0:
				var sx: float = view_size.x / float(window_size.x)
				var sy: float = view_size.y / float(window_size.y)
				inset_left = maxf(0.0, float(visible_safe.position.x - win_rect.position.x)) * sx
				inset_top = maxf(0.0, float(visible_safe.position.y - win_rect.position.y)) * sy
				inset_right = maxf(0.0, float(win_rect.end.x - visible_safe.end.x)) * sx
				inset_bottom = maxf(0.0, float(win_rect.end.y - visible_safe.end.y)) * sy
	if not is_equal_approx(ui_root.offset_left, inset_left):
		ui_root.offset_left = inset_left
	if not is_equal_approx(ui_root.offset_top, inset_top):
		ui_root.offset_top = inset_top
	if not is_equal_approx(ui_root.offset_right, -inset_right):
		ui_root.offset_right = -inset_right
	if not is_equal_approx(ui_root.offset_bottom, -inset_bottom):
		ui_root.offset_bottom = -inset_bottom
	if is_instance_valid(top_bar):
		var safe_w: float = ui_root.size.x
		var narrow: bool = safe_w > 1.0 and safe_w < 960.0
		var left_x: float = 20.0 if narrow else 44.0
		var right_x: float = minf(640.0, safe_w - 16.0) if safe_w > 1.0 else 640.0
		if not is_equal_approx(top_bar.offset_left, left_x):
			top_bar.offset_left = left_x
		if not is_equal_approx(top_bar.offset_right, right_x):
			top_bar.offset_right = right_x
		var sep: int = 8 if narrow else 12
		if top_bar.get_theme_constant("separation") != sep:
			top_bar.add_theme_constant_override("separation", sep)
	for overlay: ColorRect in overlays:
		if is_instance_valid(overlay) and overlay.get_child_count() > 0:
			fit_modal(overlay.get_child(0) as Control, ui_root)

func fit_modal(card: Control, ui_root: Control) -> void:
	if not is_instance_valid(card) or not is_instance_valid(ui_root) or card.size.x <= 0.0 or card.size.y <= 0.0:
		return
	var available: Vector2 = (ui_root.size - Vector2(16, 16)).max(Vector2.ONE)
	var ratio: float = minf(1.0, minf(available.x / card.size.x, available.y / card.size.y))
	card.pivot_offset = card.size * 0.5
	card.scale = Vector2.ONE * ratio
