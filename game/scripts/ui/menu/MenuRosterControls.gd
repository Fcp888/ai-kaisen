extends RefCounted
## 选人页的角色卡、难度控件和底部操作栏。页面负责处理选择与焦点切换。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const RosterSkillList = preload("res://scripts/ui/menu/RosterSkillList.gd")
const SelectionMark = RosterSkillList.SelectionMark

static func build_header(vb: VBoxContainer, roll_buttons: Array[Button], on_roll: Callable) -> void:
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	var title: Label = Label.new()
	title.text = "选择出战角色"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	for pair: bool in [true, false]:
		var roll: Button = Button.new()
		roll.text = "随机配对" if pair else "随机场地"
		roll.tooltip_text = "更换出战角色、对手和场地，保留难度与赛制" if pair else "只更换场地，保留双方角色"
		roll.custom_minimum_size = Vector2(72, 20)
		roll.add_theme_font_size_override("font_size", 11)
		roll.add_theme_color_override("font_color", Color("#ffdf98"))
		MenuStyle.style_button(roll, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), 10)
		roll.pressed.connect(on_roll.bind(pair))
		header.add_child(roll)
		roll_buttons.append(roll)

static func build_fighters(vb: VBoxContainer, compact: bool, focus_frame: StyleBoxFlat,
		cards: Dictionary, on_select: Callable) -> void:
	# 4 张带真实立绘缩略图的角色选择卡
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for cid: String in GameState.CHAR_ORDER:
		var card: Button = MenuStyle.portrait_card(cid, 112, 94 if compact else 110, true, on_select.bind(cid))
		var info: Dictionary = GameState.get_char(cid)
		var accent: Color = info["accent"]
		var role: String = MenuStyle.fighter_playstyle(info)
		card.tooltip_text = "%s · %s\n%s" % [info["name"], role, info["domain"]["effect_tag"]]
		var tag: Label = MenuStyle.make_label(card, role.get_slice(" · ", 0), 11, accent.lightened(0.44))
		tag.name = "RoleBadge"
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.position = Vector2(6, 6)
		tag.add_theme_stylebox_override("normal", RosterSkillList.badge_frame(accent))
		card.add_theme_stylebox_override("focus", focus_frame)
		card.add_child(SelectionMark.new(accent, false))
		row.add_child(card)
		cards[cid] = card
	vb.add_child(row)

static func refresh_fighters(cards: Dictionary, current: String, previous: String) -> void:
	for cid: String in cards:
		if not previous.is_empty() and cid != current and cid != previous:
			continue
		var card: Button = cards[cid] as Button
		var info: Dictionary = GameState.get_char(cid)
		var is_selected: bool = (cid == current)
		var mark: SelectionMark = card.get_node("SelectionMark") as SelectionMark
		mark.select(is_selected)
		var line: ColorRect = card.get_node("AccentLine") as ColorRect
		line.modulate.a = 1.0 if is_selected else 0.36
		var style: StyleBoxFlat = card.get_theme_stylebox("normal") as StyleBoxFlat
		if style:
			style.border_color = info["accent"] if is_selected else Color(0.32, 0.40, 0.56, 0.50)
			style.set_border_width_all(3 if is_selected else 1)

static func build_opponents(vb: VBoxContainer, focus_frame: StyleBoxFlat, cards: Dictionary, on_select: Callable) -> void:
	# 对手头像小卡选择器
	var header: Label = Label.new()
	header.text = "选择对手"
	header.add_theme_font_size_override("font_size", 13)
	header.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(header)

	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for cid: String in GameState.CHAR_ORDER:
		var card: Button = MenuStyle.mini_avatar(cid, on_select.bind(cid))
		card.add_theme_stylebox_override("focus", focus_frame)
		card.add_child(SelectionMark.new(Color("#FF7B81"), true))
		card.tooltip_text = "对手 · %s" % GameState.get_char(cid).name
		row.add_child(card)
		cards[cid] = card
	vb.add_child(row)

static func refresh_opponents(cards: Dictionary, current: String, previous: String) -> void:
	for cid: String in cards:
		if not previous.is_empty() and cid != current and cid != previous:
			continue
		var card: Button = cards[cid] as Button
		var is_selected: bool = (cid == current)
		var mark: SelectionMark = card.get_node("SelectionMark") as SelectionMark
		mark.select(is_selected)
		var style: StyleBoxFlat = card.get_theme_stylebox("normal") as StyleBoxFlat
		if style:
			style.border_color = Color(1.0, 0.42, 0.42, 0.98) if is_selected else Color(0.32, 0.40, 0.56, 0.50)
			style.set_border_width_all(2 if is_selected else 1)
			style.bg_color = Color(0.24, 0.08, 0.10, 0.92) if is_selected else Color(0.08, 0.10, 0.19, 0.88)

static func make_difficulty_row() -> HBoxContainer:
	# 难度分段开关（新手 | 标准 | 困难 | 炼狱 | 宗师 | 魔王 | 镜影）
	var roster_diff_row: HBoxContainer = HBoxContainer.new()
	roster_diff_row.add_theme_constant_override("separation", 4)
	var label: Label = Label.new()
	label.text = "AI 难度："
	label.add_theme_font_size_override("font_size", 12)
	label.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	roster_diff_row.add_child(label)
	return roster_diff_row

static func make_difficulty_button(caption: String, tip: String, ink: Color, compact: bool, focus_frame: StyleBoxFlat) -> Button:
	var button: Button = Button.new()
	button.text = caption
	button.custom_minimum_size = Vector2(0, 26 if compact else 28)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.add_theme_font_size_override("font_size", 12)
	button.tooltip_text = tip
	MenuStyle.style_button(button, Color("#10182C"), ink.darkened(0.61), Color(ink, 0.35), ink.lightened(0.24), 14)
	button.add_theme_stylebox_override("focus", focus_frame)
	button.add_theme_color_override("font_color", ink)
	return button

static func style_difficulty(button: Button, ink: Color, selected: bool) -> void:
	var normal: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
	normal.bg_color = ink.darkened(0.71) if selected else Color("#10182C")
	normal.border_color = ink if selected else Color(ink, 0.35)
	normal.set_border_width_all(2 if selected else 1)
	button.add_theme_color_override("font_color", ink.lightened(0.4) if selected else ink)

static func make_difficulty_hint() -> Label:
	var roster_diff_hint: Label = Label.new()
	roster_diff_hint.add_theme_font_size_override("font_size", 12)
	roster_diff_hint.add_theme_color_override("font_color", Color(0.66, 0.80, 0.92, 0.95))
	roster_diff_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	roster_diff_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	roster_diff_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	return roster_diff_hint

static func build_actions(vb: VBoxContainer, input_capsule: Button, action_buttons: Array[Button],
		on_start: Callable, on_keybinds: Callable) -> Button:
	# 底部主行动按钮
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	var roster_mode_cta: Button = Button.new()
	roster_mode_cta.custom_minimum_size = Vector2(0, 44)
	roster_mode_cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_mode_cta.add_theme_font_size_override("font_size", 18)
	roster_mode_cta.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
	MenuStyle.style_button(roster_mode_cta, Color(0.95, 0.78, 0.32, 0.96), Color(1.0, 0.88, 0.48, 1.0),
		Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.98, 0.85, 1.0), 8)
	roster_mode_cta.pressed.connect(on_start)
	row.add_child(roster_mode_cta)
	var keybinds_button: Button = Button.new()
	keybinds_button.text = "键位"
	keybinds_button.custom_minimum_size = Vector2(88, 44)
	keybinds_button.add_theme_font_size_override("font_size", 15)
	MenuStyle.style_button(keybinds_button, Color(0.09, 0.12, 0.22, 0.90), Color(0.16, 0.22, 0.36, 0.96),
		Color(0.45, 0.62, 0.90, 0.55), Color(0.70, 0.86, 1.0, 0.95), 8)
	keybinds_button.pressed.connect(on_keybinds)
	row.add_child(keybinds_button)
	row.add_child(input_capsule)
	vb.add_child(row)
	action_buttons.assign([roster_mode_cta, keybinds_button, input_capsule])
	return roster_mode_cta
