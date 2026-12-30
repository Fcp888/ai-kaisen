extends RefCounted
## 设置面板控件装配与黑金毛玻璃样式工厂。

static func build_ui(panel: Variant) -> void:
	var backdrop := ColorRect.new()
	backdrop.name = "Backdrop"
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.08, 0.68)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.backdrop = backdrop
	panel.add_child(backdrop)

	# 安全区不足时允许双向滚动，保留按钮热区和居中布局。
	var safe_center := ScrollContainer.new()
	safe_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	safe_center.follow_focus = true
	safe_center.scroll_deadzone = 8
	panel._safe_center = safe_center
	backdrop.add_child(safe_center)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_center.add_child(center)

	var card := PanelContainer.new()
	card.name = "SettingsCard"
	card.custom_minimum_size = Vector2(580, 0)
	card.add_theme_stylebox_override("panel", make_box(Color(0.05, 0.07, 0.14, 0.96), Color(0.95, 0.78, 0.34, 0.86), 2, 14))
	center.add_child(card)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 26)
	mg.add_theme_constant_override("margin_right", 26)
	mg.add_theme_constant_override("margin_top", 10)
	mg.add_theme_constant_override("margin_bottom", 10)
	card.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	mg.add_child(vb)

	var header := HBoxContainer.new()
	vb.add_child(header)
	header.add_child(make_label("设置", 24, Color(1.0, 0.88, 0.50), true))
	panel._badge = make_label("", 14, Color(0.64, 0.88, 1.0))
	header.add_child(panel._badge)
	vb.add_child(make_label("音频与画面偏好 · 修改即时生效并自动保存", 12, Color(0.68, 0.84, 1.0, 0.86)))

	panel.bgm_toggle = make_toggle(vb, "背景音乐开关", "BgmToggle", panel._on_bgm_toggled)
	panel.volume_slider = make_slider(vb, "背景音乐音量", "BgmVolumeSlider", panel.MIN_VOLUME_DB, panel.MAX_VOLUME_DB, panel._on_volume_changed)
	panel.volume_slider.drag_started.connect(panel._on_bgm_drag_started)
	panel.volume_slider.drag_ended.connect(panel._on_bgm_drag_ended)
	panel.volume_value_label = make_readout(panel.volume_slider)

	panel.sfx_toggle = make_toggle(vb, "音效开关", "SfxToggle", panel._on_sfx_toggled)
	panel.sfx_slider = make_slider(vb, "音效音量", "SfxVolumeSlider", panel.MIN_VOLUME_DB, 6.0, panel._on_sfx_volume_changed)
	panel.sfx_slider.drag_started.connect(panel._on_sfx_drag_started)
	panel.sfx_slider.drag_ended.connect(panel._on_sfx_drag_ended)
	panel.sfx_value_label = make_readout(panel.sfx_slider)

	panel._output_device_btn = make_output_device_button(panel, vb)
	panel.glow_toggle = make_toggle(vb, "辉光特效开关", "GlowToggle", panel._on_glow_toggled)
	panel.shake_toggle = make_toggle(vb, "镜头震动", "ShakeToggle", panel._on_shake_toggled)
	var shake_row: Control = panel.shake_toggle.get_parent() as Control
	panel.haptics_btn = make_touch_sub_button(panel, shake_row, "HapticsButton", Vector2(130, 32), 14, "手机按键与战斗震动，不影响镜头震动")
	panel.haptics_btn.pressed.connect(panel._on_haptics_pressed)
	# 与触觉震动同行紧凑入口：不新增行、不撑高 SettingsCard（ResponsiveLayoutQA 高度红线）。
	panel.camera_settings_btn = make_touch_sub_button(panel, shake_row, "CameraSettingsButton", Vector2(112, 32), 14, "人称 / 高度 / 距离 / 灵敏度 / Y 轴反转，实时生效并自动保存")
	panel.camera_settings_btn.text = "镜头设置 ▸"
	panel.camera_settings_btn.pressed.connect(panel._on_camera_settings_pressed)

	panel.perf_mode_toggle = make_toggle(vb, "流畅画质（核显推荐）", "PerfModeToggle", panel._on_perf_mode_toggled)
	panel.touch_mode_btn = make_touch_mode_button(panel, vb)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	vb.add_child(actions)
	make_button(panel, actions, "ResetButton", "恢复默认", panel.restore_defaults)
	panel._close_btn = make_button(panel, actions, "CloseButton", "关闭", panel.close_panel, true)
	panel._restart_btn = make_button(panel, actions, "RestartButton", "重新开局", panel._request_restart)
	panel._menu_btn = make_button(panel, actions, "ReturnMenuButton", "返回大厅", panel._request_menu)
	panel._footer_label = make_label(panel.FOOTER_TEXT_PC, 12, Color(0.68, 0.78, 0.92, 0.82))
	panel._footer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(panel._footer_label)
	panel.set_in_match_mode(panel.in_match_mode, panel._lan_live)

static func make_toggle(parent: Control, caption: String, id: String, callback: Callable) -> CheckButton:
	var row: HBoxContainer = make_row(parent)
	row.add_child(make_label(caption, 16, Color(0.95, 0.97, 1.0), true))
	var toggle := CheckButton.new()
	toggle.name = id
	toggle.custom_minimum_size = Vector2(112, 40)
	style_check(toggle)
	toggle.toggled.connect(callback)
	row.add_child(toggle)
	return toggle

static func make_touch_mode_button(panel: Variant, parent: Control) -> Button:
	var row: HBoxContainer = make_row(parent)
	row.add_theme_constant_override("separation", 8)
	var title: Label = make_label("手机触控按键", 16, Color(0.95, 0.97, 1.0), true)
	title.custom_minimum_size.x = 96
	row.add_child(title)
	panel.touch_mode_btn = make_touch_sub_button(panel, row, "TouchModeButton", Vector2(150, 32), 14, "点击循环切换：自动 → 始终开启 → 始终关闭")
	panel.touch_mode_btn.pressed.connect(panel._on_touch_mode_pressed)
	panel.touch_opacity_btn = make_touch_sub_button(panel, row, "TouchOpacityButton", Vector2(92, 32), 13, "触控按键不透明度：100% 清晰 → 80% 均衡 → 58% 轻透")
	panel.touch_opacity_btn.pressed.connect(panel._on_touch_opacity_pressed)
	panel.touch_stick_mode_btn = make_touch_sub_button(panel, row, "TouchStickModeButton", Vector2(52, 32), 13, "摇杆模式：固定底盘 ↔ 随手浮现")
	panel.touch_stick_mode_btn.pressed.connect(panel._on_touch_stick_mode_pressed)
	panel.touch_scale_btn = make_touch_sub_button(panel, row, "TouchScaleButton", Vector2(80, 32), 13, "摇杆与副按键大小：小 85% → 标准 100% → 大 115%")
	panel.touch_scale_btn.pressed.connect(panel._on_touch_scale_pressed)
	return panel.touch_mode_btn

static func make_output_device_button(panel: Variant, parent: Control) -> Button:
	var row: HBoxContainer = make_row(parent)
	var title: Label = make_label("音频输出", 16, Color(0.95, 0.97, 1.0), true)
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
	style_button(btn, Color(0.10, 0.14, 0.24), Color(0.16, 0.21, 0.33), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.84, 0.40))
	btn.tooltip_text = panel.OUTPUT_DEVICE_TIP
	btn.mouse_entered.connect(panel._on_button_hover.bind(btn))
	btn.pressed.connect(panel._on_output_device_pressed)
	row.add_child(btn)
	return btn

static func make_touch_sub_button(panel: Variant, parent: Control, id: String, min_size: Vector2, font_size: int, tip: String) -> Button:
	var btn := Button.new()
	btn.name = id
	btn.custom_minimum_size = Vector2(min_size.x, maxf(min_size.y, 40.0))
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", Color(1.0, 0.88, 0.50))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.62))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.92, 0.62))
	style_button(btn, Color(0.10, 0.14, 0.24), Color(0.16, 0.21, 0.33), Color(0.95, 0.78, 0.34, 0.65), Color(1.0, 0.84, 0.40))
	btn.tooltip_text = tip
	btn.mouse_entered.connect(panel._on_button_hover.bind(btn))
	parent.add_child(btn)
	return btn

static func make_slider(parent: Control, caption: String, id: String, minimum: float, maximum: float, callback: Callable) -> HSlider:
	var row: HBoxContainer = make_row(parent)
	var title: Label = make_label(caption, 16, Color(0.95, 0.97, 1.0))
	title.custom_minimum_size.x = 100
	row.add_child(title)
	var slider := HSlider.new()
	slider.name = id
	slider.min_value = minimum
	slider.max_value = maximum
	slider.step = 0.5
	slider.custom_minimum_size = Vector2(190, 40)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.value_changed.connect(callback)
	row.add_child(slider)
	return slider

static func make_readout(slider: HSlider) -> Label:
	var readout: Label = make_label("", 13, Color(1.0, 0.86, 0.44))
	readout.custom_minimum_size.x = 132
	readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	slider.get_parent().add_child(readout)
	return readout

static func make_button(panel: Variant, parent: Control, id: String, caption: String, callback: Callable, primary: bool = false) -> Button:
	var btn := Button.new()
	btn.name = id
	btn.text = caption
	btn.custom_minimum_size = Vector2(118, 44)
	btn.add_theme_font_size_override("font_size", 14)
	if primary:
		btn.add_theme_color_override("font_color", Color(0.10, 0.07, 0.02))
		btn.add_theme_color_override("font_hover_color", Color(0.10, 0.07, 0.02))
		style_button(btn, Color(0.95, 0.78, 0.32), Color(1.0, 0.88, 0.48), Color(1.0, 0.92, 0.62), Color(1.0, 0.98, 0.85))
	else:
		btn.add_theme_color_override("font_color", Color(0.94, 0.90, 0.80))
		style_button(btn, Color(0.08, 0.11, 0.20), Color(0.15, 0.18, 0.28), Color(0.95, 0.78, 0.34, 0.52), Color(1.0, 0.84, 0.40))
	btn.mouse_entered.connect(panel._on_button_hover.bind(btn))
	btn.pressed.connect(callback)
	parent.add_child(btn)
	return btn

static func make_row(parent: Control) -> HBoxContainer:
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", make_box(Color(0.08, 0.11, 0.20, 0.88), Color(0.95, 0.78, 0.34, 0.24), 1, 8))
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

static func make_label(txt: String, font_size: int, col: Color, expand: bool = false) -> Label:
	var lb := Label.new()
	lb.text = txt
	lb.add_theme_font_size_override("font_size", font_size)
	lb.add_theme_color_override("font_color", col)
	if expand:
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return lb

static func style_check(btn: CheckButton) -> void:
	btn.add_theme_font_size_override("font_size", 14)
	btn.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 0.88, 0.50))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.88, 0.50))

static func make_box(bg: Color, border: Color, bw: int, radius: int) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(bw)
	st.set_corner_radius_all(radius)
	if bw >= 2:
		st.shadow_color = Color(0, 0, 0, 0.48)
		st.shadow_size = 12
	return st

static func style_button(btn: Button, bg: Color, hover_bg: Color, border: Color, hover_border: Color) -> void:
	btn.add_theme_stylebox_override("normal", make_box(bg, border, 1, 8))
	btn.add_theme_stylebox_override("hover", make_box(hover_bg, hover_border, 2, 8))
	btn.add_theme_stylebox_override("pressed", make_box(hover_bg.darkened(0.12), hover_border, 2, 8))
	btn.add_theme_stylebox_override("focus", make_box(hover_bg, hover_border, 2, 8))
