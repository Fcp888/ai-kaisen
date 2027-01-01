extends RefCounted
## 联机页的布局和控件样式。点击事件交回页面处理，房主权限和联机状态由页面统一读取。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")

static func make_page(compact: bool) -> PanelContainer:
	var page_lan: PanelContainer = PanelContainer.new()
	page_lan.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_lan.offset_left = 44
	page_lan.offset_top = 74 if compact else 80
	page_lan.offset_bottom = -20 if compact else -28
	page_lan.add_theme_stylebox_override("panel",
		MenuStyle.style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.38, 0.92, 0.66, 0.48), 1, 12, 4))
	return page_lan

static func build_stack(page_lan: Control, compact: bool) -> VBoxContainer:
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 6 if compact else 12)
	margin.add_theme_constant_override("margin_bottom", 6 if compact else 12)
	page_lan.add_child(margin)

	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 4)
	margin.add_child(stack)
	return stack

static func build_scroll(stack: VBoxContainer, compact: bool) -> VBoxContainer:
	var lan_scroll: ScrollContainer = ScrollContainer.new()
	lan_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lan_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	lan_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lan_scroll.follow_focus = true
	stack.add_child(lan_scroll)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2 if compact else 5)
	lan_scroll.add_child(vb)
	return vb

static func build_fighters(vb: VBoxContainer, lan_char_cards: Dictionary, on_select: Callable) -> void:
	# 顶部角色快切
	var header: Label = Label.new()
	header.text = "我方出战角色"
	header.add_theme_font_size_override("font_size", 13)
	header.add_theme_color_override("font_color", Color(0.55, 0.96, 0.74))
	vb.add_child(header)
	var fighter_row: HBoxContainer = HBoxContainer.new()
	fighter_row.add_theme_constant_override("separation", 8)
	for cid: String in GameState.CHAR_ORDER:
		var card: Button = MenuStyle.mini_avatar(cid, on_select.bind(cid))
		fighter_row.add_child(card)
		lan_char_cards[cid] = card
	vb.add_child(fighter_row)

static func refresh_fighters(lan_char_cards: Dictionary, selected: String, previous: String) -> void:
	for cid: String in lan_char_cards:
		if not previous.is_empty() and cid != selected and cid != previous:
			continue
		var btn: Button = lan_char_cards[cid]
		var info: Dictionary = GameState.get_char(cid)
		var is_selected: bool = (cid == selected)
		var style: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if style:
			style.border_color = info["accent"] if is_selected else Color(0.32, 0.40, 0.56, 0.50)
			style.set_border_width_all(2 if is_selected else 1)

static func build_host_controls(vb: VBoxContainer, compact: bool, on_create: Callable) -> LineEdit:
	# 创建房间
	var header: Label = Label.new()
	header.text = "创建房间（作为房主）"
	header.add_theme_font_size_override("font_size", 13)
	header.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(header)
	var host_row: HBoxContainer = HBoxContainer.new()
	host_row.add_theme_constant_override("separation", 10)
	var lan_room_input: LineEdit = LineEdit.new()
	lan_room_input.max_length = NetworkManager.ROOM_NAME_MAX
	lan_room_input.placeholder_text = "房间名（默认 AI角斗场房间）"
	lan_room_input.custom_minimum_size = Vector2(0, 36 if compact else 40)
	lan_room_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var host_button: Button = Button.new()
	host_button.text = "创建房间"
	host_button.custom_minimum_size = Vector2(126, 36 if compact else 40)
	MenuStyle.style_button(host_button, Color(0.08, 0.24, 0.18, 0.92), Color(0.12, 0.36, 0.26, 1.0),
		Color(0.38, 0.92, 0.66, 0.72), Color(0.68, 1.0, 0.84, 1.0), 8)
	host_button.pressed.connect(on_create)
	host_row.add_child(lan_room_input)
	host_row.add_child(host_button)
	vb.add_child(host_row)
	return lan_room_input

static func build_match_rules(vb: VBoxContainer, compact: bool, options: MenuMatchOptions,
		on_config: Callable, on_mode_selected: Callable, scale_buttons: Array[Button]) -> void:
	# 局域网房间场地与赛制选择（主机同步广播）
	var stage_row: HBoxContainer = HBoxContainer.new()
	stage_row.add_theme_constant_override("separation", 4)
	for sid: String in GameState.get_stage_order():
		var stage_button: Button = MenuStyle.stage_button(sid, 26 if compact else 30)
		var stage_id: String = sid
		stage_button.pressed.connect(func() -> void:
			AudioManager.play("ui_click", -2.0)
			on_config.call(stage_id, int(GameState.match_format))
		)
		stage_row.add_child(stage_button)
		options.lan_stage_btns[sid] = stage_button
	vb.add_child(stage_row)
	var format_row: HBoxContainer = HBoxContainer.new()
	format_row.add_theme_constant_override("separation", 6)
	for format_pair: Array in MenuMatchOptions.FORMATS:
		var format_button: Button = Button.new()
		format_button.text = str(format_pair[1])
		format_button.custom_minimum_size = Vector2(0, 26 if compact else 30)
		format_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		format_button.add_theme_font_size_override("font_size", 12)
		var format_id: int = int(format_pair[0])
		format_button.pressed.connect(func() -> void:
			AudioManager.play("ui_click", -2.0)
			on_config.call(GameState.selected_stage_id, format_id)
		)
		format_row.add_child(format_button)
		options.lan_fmt_btns[format_id] = format_button
	vb.add_child(format_row)

	var mode_row: HBoxContainer = options.build_domain_scale_switches(26 if compact else 28)
	vb.add_child(mode_row)
	# 预览阶段和客户端发出选择后不会立刻收到房主广播，先读本机槽位。
	for button: Button in options.domain_mode_btns:
		if button.get_parent() == mode_row and not button.pressed.is_connected(on_mode_selected):
			button.pressed.connect(on_mode_selected)
	for button: Button in options.arena_scale_btns:
		if button.get_parent() == mode_row:
			scale_buttons.append(button)
			if not button.pressed.is_connected(on_mode_selected):
				button.pressed.connect(on_mode_selected)

	options.lan_domain_scale_hint = Label.new()
	options.lan_domain_scale_hint.name = "DomainScaleHintLabel"
	options.lan_domain_scale_hint.add_theme_font_size_override("font_size", 11)
	options.lan_domain_scale_hint.add_theme_color_override("font_color", Color("#f0d286"))
	options.lan_domain_scale_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	options.lan_domain_scale_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	options.lan_domain_scale_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(options.lan_domain_scale_hint)

static func make_lobby(compact: bool, lan_matchup_label: Label, lan_slots_grid: GridContainer) -> PanelContainer:
	var status_card: PanelContainer = PanelContainer.new()
	status_card.add_theme_stylebox_override("panel",
		MenuStyle.style_box(Color(0.06, 0.08, 0.16, 0.80), Color(0.95, 0.78, 0.34, 0.38), 1, 8))
	var margin: MarginContainer = MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 8)
	margin.add_theme_constant_override("margin_right", 8)
	margin.add_theme_constant_override("margin_top", 4 if compact else 6)
	margin.add_theme_constant_override("margin_bottom", 4 if compact else 6)
	status_card.add_child(margin)
	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 3 if compact else 4)
	margin.add_child(content)
	lan_matchup_label.add_theme_font_size_override("font_size", 13)
	lan_matchup_label.add_theme_color_override("font_color", Color(0.94, 0.96, 1.0))
	lan_matchup_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	content.add_child(lan_matchup_label)

	lan_slots_grid.columns = 4
	lan_slots_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lan_slots_grid.add_theme_constant_override("h_separation", 6)
	lan_slots_grid.add_theme_constant_override("v_separation", 4)
	lan_slots_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(lan_slots_grid)
	return status_card

static func make_status_label() -> Label:
	var lan_status_label: Label = Label.new()
	lan_status_label.text = "准备就绪：建房或加入房间后即可开战。"
	lan_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lan_status_label.add_theme_font_size_override("font_size", 12)
	lan_status_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.40))
	return lan_status_label

static func build_start_button(vb: VBoxContainer, compact: bool, on_start: Callable) -> Button:
	var lan_start_btn: Button = Button.new()
	lan_start_btn.text = "开始联机对战"
	lan_start_btn.custom_minimum_size = Vector2(0, 36 if compact else 48)
	lan_start_btn.disabled = true
	lan_start_btn.add_theme_font_size_override("font_size", 17)
	lan_start_btn.add_theme_color_override("font_color", Color(0.06, 0.10, 0.06))
	MenuStyle.style_button(lan_start_btn, Color(0.38, 0.90, 0.62, 0.95), Color(0.54, 0.98, 0.74, 1.0),
		Color(0.75, 1.0, 0.88, 0.9), Color(0.95, 1.0, 0.96, 1.0), 8)
	lan_start_btn.pressed.connect(on_start)
	vb.add_child(lan_start_btn)
	return lan_start_btn
