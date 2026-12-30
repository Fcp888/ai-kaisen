extends RefCounted
## 键位面板控件装配、样式工厂与按键行同步渲染。

static func build_ui(panel: Variant) -> void:
	var backdrop: ColorRect = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.08, 0.72)
	panel.backdrop = backdrop
	panel.add_child(backdrop)

	var center: CenterContainer = CenterContainer.new()
	panel._safe_center = center
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var card: PanelContainer = PanelContainer.new()
	panel._card_panel = card
	card.custom_minimum_size = Vector2(920, 650)
	var pst: StyleBoxFlat = StyleBoxFlat.new()
	pst.bg_color = Color(0.06, 0.08, 0.16, 0.96)
	pst.border_color = Color(0.45, 0.80, 1.0, 0.78)
	pst.set_border_width_all(2)
	pst.set_corner_radius_all(16)
	pst.shadow_color = Color(0, 0, 0, 0.55)
	pst.shadow_size = 12
	card.add_theme_stylebox_override("panel", pst)
	center.add_child(card)

	var mg: MarginContainer = MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 24)
	mg.add_theme_constant_override("margin_right", 24)
	mg.add_theme_constant_override("margin_top", 18)
	mg.add_theme_constant_override("margin_bottom", 18)
	card.add_child(mg)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	mg.add_child(vb)

	var header: HFlowContainer = HFlowContainer.new()
	header.add_theme_constant_override("h_separation", 12)
	vb.add_child(header)
	var title: Label = Label.new()
	title.text = "键位设置 · 自动保存"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	header.add_child(title)
	var preset_label: Label = Label.new()
	preset_label.custom_minimum_size.x = 164
	preset_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preset_label.add_theme_font_size_override("font_size", 14)
	preset_label.add_theme_color_override("font_color", Color("#afc1d5"))
	preset_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel._preset_label = preset_label
	header.add_child(preset_label)
	var active: StyleBoxFlat = StyleBoxFlat.new()
	active.bg_color = Color("#504021")
	active.border_color = Color("#ffdb83")
	active.set_border_width_all(2)
	active.set_corner_radius_all(15)
	for laptop: bool in [false, true]:
		var preset: Button = Button.new()
		preset.text = "笔记本/全键预设" if laptop else "小键盘预设"
		preset.custom_minimum_size = Vector2(176, 44)
		preset.toggle_mode = true
		preset.add_theme_stylebox_override("pressed", active)
		preset.add_theme_stylebox_override("hover_pressed", active)
		preset.add_theme_color_override("font_pressed_color", active.border_color)
		preset.add_theme_color_override("font_hover_pressed_color", active.border_color)
		panel._preset_buttons.append(preset)
		preset.tooltip_text = "普攻 J · 技1 Q · 技2 E · 技3 R · 领域 F · 锁敌 Tab" if laptop else "普攻 小4 · 技1 小5 · 技2 小7 · 技3 小6 · 领域 小8 · 锁敌 小9"
		preset.pressed.connect(panel._apply_preset.bind(laptop))
		header.add_child(preset)

	var note: Label = Label.new()
	panel._note_label = note
	note.text = note_base_text()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color(0.62, 0.88, 1.0))
	vb.add_child(note)

	var reset_hint: Label = Label.new()
	reset_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reset_hint.text = "快捷：F2 / Backspace 重置站位 · F3 切换站位 · M 一键静音（不占用笔记本技能 3 的 R 键）"
	reset_hint.add_theme_font_size_override("font_size", 13)
	reset_hint.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86))
	vb.add_child(reset_hint)

	var status_label: Label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 42
	status_label.max_lines_visible = 2
	status_label.text = "点击任意键位开始修改（监听时按 ESC 取消）。"
	status_label.add_theme_font_size_override("font_size", 14)
	status_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36))
	status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	panel.status_label = status_label
	vb.add_child(status_label)

	var conflict_label: Label = Label.new()
	conflict_label.add_theme_font_size_override("font_size", 15)
	conflict_label.add_theme_color_override("font_color", Color("#ffb945"))
	conflict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	conflict_label.max_lines_visible = 2
	conflict_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	conflict_label.mouse_filter = Control.MOUSE_FILTER_PASS
	panel.conflict_label = conflict_label
	vb.add_child(conflict_label)
	# 自动换行与省略号并用时，Label 的最小高度可能只有 1 像素。
	var line_height: float = conflict_label.get_theme_font("font").get_height(conflict_label.get_theme_font_size("font_size"))
	conflict_label.custom_minimum_size.y = 2.0 * ceilf(line_height) + float(conflict_label.get_theme_constant("line_spacing"))

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vb.add_child(scroll)

	var rows_box: VBoxContainer = VBoxContainer.new()
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_box.add_theme_constant_override("separation", 8)
	panel.rows_box = rows_box
	scroll.add_child(rows_box)

	var btn_row: HFlowContainer = HFlowContainer.new()
	panel._footer = btn_row
	btn_row.alignment = FlowContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("h_separation", 14)
	vb.add_child(btn_row)

	var b_reset_all: Button = Button.new()
	panel._reset_all = b_reset_all
	b_reset_all.text = "恢复全部默认"
	b_reset_all.custom_minimum_size = Vector2(150, 44)
	b_reset_all.pressed.connect(panel._on_reset_all)
	btn_row.add_child(b_reset_all)

	var b_close: Button = Button.new()
	panel._close_button = b_close
	b_close.text = "关闭（已自动保存）"
	b_close.custom_minimum_size = Vector2(180, 44)
	b_close.pressed.connect(panel.close_panel)
	btn_row.add_child(b_close)

	panel._key_style = make_key_style(Color(0.14, 0.22, 0.36, 0.95), Color(0.45, 0.78, 1.0, 0.65))
	panel._listening_style = make_key_style(Color("#604115"), Color("#FFDC62"))
	panel._conflict_style = make_key_style(Color("#563619"), Color("#FFB945"))

static func make_key_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	return style

static func note_base_text() -> String:
	return "预设调整普攻、技能、领域和锁敌，保留鼠标键。已占用的键会转给新动作。点 × 删除单个绑定。"

static func touch_keybind_hint() -> String:
	if GameState.has_method("is_touch_controls_active") and GameState.is_touch_controls_active():
		return "\n当前已启用触控按键；此处键位用于 PC / 外接键盘"
	return ""

static func build_row(panel: Variant, aid: String, label: String) -> void:
	var row_panel: PanelContainer = PanelContainer.new()
	var rs: StyleBoxFlat = StyleBoxFlat.new()
	rs.bg_color = Color(0.09, 0.12, 0.22, 0.88)
	rs.border_color = Color(0.32, 0.44, 0.66, 0.45)
	rs.set_border_width_all(1)
	rs.set_corner_radius_all(8)
	rs.content_margin_left = 12
	rs.content_margin_right = 12
	rs.content_margin_top = 8
	rs.content_margin_bottom = 8
	row_panel.add_theme_stylebox_override("panel", rs)

	var hb: HBoxContainer = HBoxContainer.new()
	hb.add_theme_constant_override("separation", 10)
	row_panel.add_child(hb)

	var name_lb: Label = Label.new()
	name_lb.text = label
	name_lb.custom_minimum_size = Vector2(185, 0)
	name_lb.add_theme_font_size_override("font_size", 15)
	name_lb.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0))
	hb.add_child(name_lb)

	var flow: HFlowContainer = HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	hb.add_child(flow)

	var empty: Label = Label.new()
	empty.text = "未绑定"
	empty.add_theme_font_size_override("font_size", 13)
	empty.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	flow.add_child(empty)

	var add_b: Button = Button.new()
	add_b.text = "+ 绑定"
	add_b.custom_minimum_size = Vector2(78, 44)
	add_b.add_theme_font_size_override("font_size", 13)
	add_b.tooltip_text = "为「%s」再绑定一个键" % label
	add_b.pressed.connect(panel._start_listen.bind(aid, -1))
	hb.add_child(add_b)

	var rst_b: Button = Button.new()
	rst_b.text = "重置"
	rst_b.custom_minimum_size = Vector2(56, 44)
	rst_b.add_theme_font_size_override("font_size", 13)
	rst_b.tooltip_text = "恢复「%s」的默认键位" % label
	rst_b.pressed.connect(panel._reset_action.bind(aid))
	hb.add_child(rst_b)

	panel.rows_box.add_child(row_panel)
	panel._rows[aid] = {"flow": flow, "empty": empty, "add": add_b, "keys": [], "deletes": []}

static func sync_row(panel: Variant, aid: String) -> void:
	var row: Dictionary = panel._rows[aid]
	var specs: Array = panel._displayed_bindings.get(aid, [])
	var keys: Array = row["keys"]
	var deletes: Array = row["deletes"]
	var flow: HFlowContainer = row["flow"]
	var empty_lbl: Label = row["empty"]
	var add_btn: Button = row["add"]
	empty_lbl.visible = specs.is_empty()
	while keys.size() > specs.size():
		var last: Button = keys.pop_back()
		var remove: Button = deletes.pop_back()
		if last.has_focus() or remove.has_focus():
			add_btn.grab_focus()
		var pill: Node = last.get_parent()
		pill.queue_free()
		flow.remove_child(pill)
	while keys.size() < specs.size():
		var idx: int = keys.size()
		var pill: HBoxContainer = HBoxContainer.new()
		pill.add_theme_constant_override("separation", 1)
		var key: Button = Button.new()
		key.custom_minimum_size = Vector2(74, 44)
		key.add_theme_font_size_override("font_size", 13)
		key.pressed.connect(panel._start_listen.bind(aid, idx))
		pill.add_child(key)
		keys.append(key)
		var remove: Button = Button.new()
		remove.text = "×"
		remove.custom_minimum_size = Vector2(44, 44)
		remove.add_theme_font_size_override("font_size", 13)
		remove.pressed.connect(panel._remove_binding.bind(aid, idx))
		pill.add_child(remove)
		deletes.append(remove)
		flow.add_child(pill)
	for idx: int in specs.size():
		refresh_key(panel, aid, idx)

static func refresh_key(panel: Variant, aid: String, idx: int) -> void:
	var row: Dictionary = panel._rows[aid]
	var listening: bool = panel.listening_action == aid and panel.listening_idx == idx
	if idx == -1:
		var add_btn: Button = row["add"]
		add_btn.text = "等待按键…" if listening else "+ 绑定"
		return
	var keys: Array = row["keys"]
	if idx < 0 or idx >= keys.size():
		return
	var key: Button = keys[idx]
	var spec: String = str(panel._displayed_bindings[aid][idx])
	var caption: String = KeybindManager.format_spec_full(spec)
	var conflict: bool = panel._conflicts.has(spec)
	key.text = "按下按键…" if listening else caption
	key.tooltip_text = "冲突 · " + str(panel._conflicts[spec]) if conflict else "替换 " + caption
	var delete_btn: Button = row["deletes"][idx]
	delete_btn.tooltip_text = "删除 " + caption
	var style: StyleBoxFlat = panel._conflict_style if conflict else panel._key_style
	key.add_theme_stylebox_override("normal", panel._listening_style if listening else style)
