class_name SingleSlotCard
extends PanelContainer
## 单人模式单个参战槽位配置卡（0=本地玩家，1..3=AI）。
## 负责展示与修改该槽位的角色、独立 AI 难度、独立封闭/开放领域与重置按钮。

signal slot_char_selected(slot: int, char_id: String)
signal slot_difficulty_selected(slot: int, difficulty: int)
signal slot_barrier_toggled(slot: int, barrier_mode: int)
signal slot_reset_requested(slot: int)

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuCharCrest = preload("res://scripts/ui/menu/MenuCharCrest.gd")

const CLOSED_INK: Color = Color("#FFD484")
const OPEN_INK: Color = Color("#65EBC8")
const PLAYER_INK: Color = Color("#FFE08A")
const ALLY_INK: Color = Color("#6CC8FF")
const ENEMY_INK: Color = Color("#FF8B94")

# 与 MenuRosterPage / MenuLanPage 共用七档配色，避免循环 preload。
const DIFFICULTY_COLORS: Array[Color] = [
	Color("#75E3AB"), Color("#67D9F5"), Color("#97AEFF"), Color("#FFB481"),
	Color("#F9D16B"), Color("#FF7786"), Color("#D4A0FF"),
]

var slot_index: int = 0
var _compact: bool = false
var _focus_frame: StyleBoxFlat = null
var _syncing: bool = false
var _cached_char_id: String = ""

var _accent_bar: ColorRect = null
var _slot_tag: Label = null
var _portrait_rect: TextureRect = null
var _portrait_crest: Control = null
var _card_corner: Control = null
var char_option: OptionButton = null
var diff_option: OptionButton = null
var barrier_btn: Button = null
var reset_btn: Button = null

func _init(p_slot: int = 0, p_compact: bool = false, p_focus_frame: StyleBoxFlat = null) -> void:
	slot_index = clampi(p_slot, 0, 3)
	_compact = p_compact
	_focus_frame = p_focus_frame
	name = "SingleSlotCard_%d" % slot_index
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_build_ui()

static func _diff_color(level: int) -> Color:
	return DIFFICULTY_COLORS[clampi(level, 0, DIFFICULTY_COLORS.size() - 1)]

func _build_ui() -> void:
	var ctrl_h: int = 26 if _compact else 28
	var root_hb := HBoxContainer.new()
	root_hb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_hb.add_theme_constant_override("separation", 0)
	add_child(root_hb)

	_accent_bar = ColorRect.new()
	_accent_bar.name = "AccentBar"
	_accent_bar.custom_minimum_size = Vector2(4, 0)
	_accent_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_hb.add_child(_accent_bar)

	var mg := MarginContainer.new()
	mg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mg.add_theme_constant_override("margin_left", 8)
	mg.add_theme_constant_override("margin_right", 8)
	mg.add_theme_constant_override("margin_top", 4 if _compact else 5)
	mg.add_theme_constant_override("margin_bottom", 4 if _compact else 5)
	root_hb.add_child(mg)

	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	mg.add_child(row)

	_slot_tag = Label.new()
	_slot_tag.name = "SlotTag"
	_slot_tag.custom_minimum_size = Vector2(82, 0)
	_slot_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_slot_tag.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_slot_tag.add_theme_font_size_override("font_size", 11)
	row.add_child(_slot_tag)

	_portrait_rect = TextureRect.new()
	_portrait_rect.name = "PortraitIcon"
	_portrait_rect.custom_minimum_size = Vector2(ctrl_h, ctrl_h)
	_portrait_rect.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_portrait_rect)
	_portrait_crest = MenuCharCrest.attach_overlay(_portrait_rect, MenuCharCrest.MODE_PORTRAIT_BADGE, "PortraitCrest")

	char_option = OptionButton.new()
	char_option.name = "CharOption"
	char_option.custom_minimum_size = Vector2(92, ctrl_h)
	char_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	char_option.fit_to_longest_item = false
	char_option.clip_text = true
	char_option.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	char_option.add_theme_font_size_override("font_size", 12)
	char_option.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	for cid: String in GameState.CHAR_ORDER:
		var info: Dictionary = GameState.get_char(cid)
		char_option.add_item(str(info.get("short", cid)))
		var idx: int = char_option.item_count - 1
		char_option.set_item_metadata(idx, cid)
	var char_popup: PopupMenu = char_option.get_popup()
	if char_popup != null:
		char_popup.add_theme_font_size_override("font_size", 12)
	char_option.item_selected.connect(_on_char_item_selected)
	if _focus_frame != null:
		char_option.add_theme_stylebox_override("focus", _focus_frame)
	row.add_child(char_option)

	if slot_index > 0:
		diff_option = OptionButton.new()
		diff_option.name = "DiffOption"
		diff_option.custom_minimum_size = Vector2(82, ctrl_h)
		diff_option.fit_to_longest_item = false
		diff_option.clip_text = true
		diff_option.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		diff_option.add_theme_font_size_override("font_size", 12)
		diff_option.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		for lv: int in range(GameState.AI_DIFF_NAMES.size()):
			var d_name: String = GameState.get_ai_difficulty_name(lv)
			diff_option.add_item("%d·%s" % [lv + 1, d_name], lv)
		var diff_popup: PopupMenu = diff_option.get_popup()
		if diff_popup != null:
			diff_popup.add_theme_font_size_override("font_size", 12)
		diff_option.item_selected.connect(_on_diff_item_selected)
		if _focus_frame != null:
			diff_option.add_theme_stylebox_override("focus", _focus_frame)
		row.add_child(diff_option)

	barrier_btn = Button.new()
	barrier_btn.name = "BarrierBtn"
	barrier_btn.custom_minimum_size = Vector2(78, ctrl_h)
	barrier_btn.add_theme_font_size_override("font_size", 11)
	barrier_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	barrier_btn.pressed.connect(_on_barrier_pressed)
	if _focus_frame != null:
		barrier_btn.add_theme_stylebox_override("focus", _focus_frame)
	row.add_child(barrier_btn)

	if slot_index > 0:
		reset_btn = Button.new()
		reset_btn.name = "ResetBtn"
		reset_btn.text = "重置"
		reset_btn.custom_minimum_size = Vector2(44, ctrl_h)
		reset_btn.add_theme_font_size_override("font_size", 11)
		reset_btn.add_theme_color_override("font_color", Color("#ffdf98"))
		reset_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		reset_btn.tooltip_text = "恢复该槽位默认角色，并重新跟随全局 AI 难度与领域设置"
		MenuStyle.style_button(reset_btn, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), 6)
		if _focus_frame != null:
			reset_btn.add_theme_stylebox_override("focus", _focus_frame)
		reset_btn.pressed.connect(_on_reset_pressed)
		reset_btn.visible = false
		row.add_child(reset_btn)
	_card_corner = MenuCharCrest.attach_overlay(self, MenuCharCrest.MODE_CARD_CORNER, "CardCorner")

func refresh(fmt: GameState.MatchFormat, is_training: bool) -> void:
	var cfg: Dictionary = GameState.get_slot_config(slot_index)
	var cid: String = str(cfg.get("char_id", GameState.CHAR_ORDER[0]))
	var diff: int = int(cfg.get("ai_difficulty", GameState.ai_difficulty))
	var barrier: int = int(cfg.get("barrier_mode", GameState.domain_barrier_mode))
	var is_char_custom: bool = bool(cfg.get("is_char_custom", false))
	var is_diff_custom: bool = bool(cfg.get("is_diff_custom", false))
	var is_barrier_custom: bool = bool(cfg.get("is_barrier_custom", false))
	var any_custom: bool = is_char_custom or is_diff_custom or is_barrier_custom

	var team_info: Dictionary = _resolve_role_tag(fmt)
	var role_ink: Color = team_info["ink"]
	var bg_col: Color = team_info["bg"]
	_slot_tag.text = str(team_info["label"])
	_slot_tag.add_theme_color_override("font_color", role_ink)
	_slot_tag.tooltip_text = str(team_info["tip"])

	var emphasized: bool = any_custom and slot_index > 0
	add_theme_stylebox_override("panel", MenuCharCrest.card_panel_style(cid, bg_col, role_ink, emphasized))

	var info: Dictionary = GameState.get_char(cid)
	var accent: Color = MenuCharCrest.accent_color(cid)
	_accent_bar.color = accent
	if _cached_char_id != cid:
		_cached_char_id = cid
		_portrait_rect.texture = MenuStyle.load_portrait(cid)
	if is_instance_valid(_portrait_crest):
		_portrait_crest.call("set_crest", cid, is_char_custom and slot_index > 0)
	if is_instance_valid(_card_corner):
		_card_corner.call("set_crest", cid, emphasized)

	_syncing = true
	var char_idx: int = GameState.CHAR_ORDER.find(cid)
	if char_idx >= 0 and char_option.selected != char_idx:
		char_option.select(char_idx)
	_style_char_option(accent, is_char_custom and slot_index > 0)
	var mech_hint: String = MenuCharCrest.mechanic_hint(cid)
	char_option.tooltip_text = "P%d 角色：%s%s%s" % [
		slot_index + 1,
		str(info.get("name", cid)),
		"（已单独指定）" if is_char_custom and slot_index > 0 else "",
		"\n" + mech_hint if not mech_hint.is_empty() else "",
	]

	if diff_option != null:
		diff_option.visible = not is_training
		if diff_option.visible:
			var clamped_diff: int = clampi(diff, 0, GameState.AI_DIFFICULTY_MAX)
			if diff_option.selected != clamped_diff:
				diff_option.select(clamped_diff)
			_style_diff_option(clamped_diff, is_diff_custom)
			diff_option.tooltip_text = "P%d 独立 AI 难度：%s%s" % [
				slot_index + 1,
				GameState.get_ai_difficulty_name(clamped_diff),
				"（已单独覆盖）" if is_diff_custom else "（跟随全局默认）",
			]
	_syncing = false

	_refresh_barrier_btn(barrier, is_barrier_custom)
	if reset_btn != null:
		if not any_custom and reset_btn.has_focus() and is_instance_valid(barrier_btn):
			barrier_btn.grab_focus()
		reset_btn.visible = any_custom

func get_focusable_buttons() -> Array[Button]:
	var list: Array[Button] = []
	if char_option != null and char_option.visible:
		list.append(char_option)
	if diff_option != null and diff_option.visible:
		list.append(diff_option)
	if barrier_btn != null and barrier_btn.visible:
		list.append(barrier_btn)
	if reset_btn != null and reset_btn.visible:
		list.append(reset_btn)
	return list

func _resolve_role_tag(fmt: GameState.MatchFormat) -> Dictionary:
	var is_2v2: bool = (fmt == GameState.MatchFormat.TEAM_2V2)
	if slot_index == 0:
		return {
			"label": "P1 · 队1 (你)" if is_2v2 else "P1 · 你",
			"ink": PLAYER_INK,
			"bg": Color(0.11, 0.12, 0.20, 0.92),
			"tip": "本地玩家槽位（与顶部选角联动，支持独立选择领域类型）",
		}
	if is_2v2 and slot_index == 1:
		return {
			"label": "P2 · 友军 AI",
			"ink": ALLY_INK,
			"bg": Color(0.07, 0.12, 0.22, 0.92),
			"tip": "队1 友军 AI（可独立设置角色、7 档强度与领域类型）",
		}
	var enemy_label: String = "P%d · 敌方 AI" % (slot_index + 1)
	var enemy_bg: Color = Color(0.16, 0.08, 0.12, 0.92) if is_2v2 else Color(0.08, 0.10, 0.19, 0.90)
	return {
		"label": enemy_label,
		"ink": ENEMY_INK,
		"bg": enemy_bg,
		"tip": "敌方 AI（可独立设置角色、7 档强度与领域类型）",
	}

func _style_char_option(accent: Color, customized: bool) -> void:
	var bg: Color = Color(accent.r * 0.18, accent.g * 0.18, accent.b * 0.18, 0.92) if customized else Color(0.09, 0.12, 0.22, 0.92)
	var hover_bg: Color = Color(accent.r * 0.26, accent.g * 0.26, accent.b * 0.26, 0.98)
	var border: Color = accent if customized else Color(accent, 0.45)
	MenuStyle.style_button(char_option, bg, hover_bg, border, accent.lightened(0.25), 6)
	char_option.add_theme_color_override("font_color", accent.lightened(0.36))
	if _focus_frame != null:
		char_option.add_theme_stylebox_override("focus", _focus_frame)

func _style_diff_option(level: int, customized: bool) -> void:
	var ink: Color = _diff_color(level)
	var bg: Color = ink.darkened(0.72) if customized else Color("#10182C")
	var border: Color = ink if customized else Color(ink, 0.42)
	MenuStyle.style_button(diff_option, bg, ink.darkened(0.58), border, ink.lightened(0.25), 6)
	diff_option.add_theme_color_override("font_color", ink.lightened(0.35) if customized else ink)
	if _focus_frame != null:
		diff_option.add_theme_stylebox_override("focus", _focus_frame)

func _refresh_barrier_btn(barrier: int, customized: bool) -> void:
	var is_open: bool = (barrier == GameState.DomainBarrierMode.OPEN)
	var ink: Color = OPEN_INK if is_open else CLOSED_INK
	var radius: int = 12 if is_open else 4
	var bg: Color = Color(0.08, 0.24, 0.22, 0.94) if is_open else Color(0.22, 0.16, 0.08, 0.94)
	var hover_bg: Color = Color(0.12, 0.34, 0.30, 1.0) if is_open else Color(0.32, 0.24, 0.11, 1.0)
	var border: Color = ink if customized else Color(ink, 0.65)
	barrier_btn.text = GameState.get_domain_barrier_name(barrier)
	MenuStyle.style_button(barrier_btn, bg, hover_bg, border, ink.lightened(0.25), radius)
	barrier_btn.add_theme_color_override("font_color", ink.lightened(0.22))
	if _focus_frame != null:
		barrier_btn.add_theme_stylebox_override("focus", _focus_frame)
	var radius_m: float = GameState.get_domain_radius(barrier)
	var status: String = "已单独设置" if customized else "跟随全局默认"
	var next_name: String = GameState.get_domain_barrier_name(
		GameState.DomainBarrierMode.CLOSED if is_open else GameState.DomainBarrierMode.OPEN
	)
	barrier_btn.tooltip_text = "P%d 领域：%s (%.1fm · %s)\n点击切换为%s" % [
		slot_index + 1, barrier_btn.text, radius_m, status, next_name,
	]

func _on_char_item_selected(index: int) -> void:
	if _syncing:
		return
	var meta: Variant = char_option.get_item_metadata(index)
	if not (meta is String):
		return
	var cid: String = str(meta)
	AudioManager.play("ui_click", -2.0)
	slot_char_selected.emit(slot_index, cid)

func _on_diff_item_selected(index: int) -> void:
	if _syncing:
		return
	var lv: int = diff_option.get_item_id(index)
	AudioManager.play("ui_click", -2.0)
	slot_difficulty_selected.emit(slot_index, lv)

func _on_barrier_pressed() -> void:
	AudioManager.play("ui_click", -2.0)
	var cur: int = GameState.get_slot_domain_barrier(slot_index)
	var next_mode: int = GameState.DomainBarrierMode.CLOSED if cur == GameState.DomainBarrierMode.OPEN else GameState.DomainBarrierMode.OPEN
	slot_barrier_toggled.emit(slot_index, next_mode)

func _on_reset_pressed() -> void:
	AudioManager.play("ui_click", -2.0)
	slot_reset_requested.emit(slot_index)
