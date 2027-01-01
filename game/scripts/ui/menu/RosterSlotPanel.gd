extends RefCounted
## 选人页场地/赛制/规则区、多槽位独立配置面板（SingleSlotCard）与方向键焦点网格管理。

signal preview_requested(char_id: String)
signal config_changed
signal slot_synced(slot: int)
signal focus_sync_needed

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")
const SingleSlotCard = preload("res://scripts/ui/menu/SingleSlotCard.gd")
const MenuCharCrest = preload("res://scripts/ui/menu/MenuCharCrest.gd")

var _options: MenuMatchOptions
var bo_row: HBoxContainer = null
var rule_buttons: Array[Button] = []
var slot_cards_section: VBoxContainer = null
var slot_cards_title: Label = null
var slot_reset_all_btn: Button = null
var slot_cards_list: VBoxContainer = null
var slot_cards: Array[SingleSlotCard] = []
var _slot_crest_strip: HBoxContainer = null
var _slot_mini_crests: Array[Control] = []

var _focus_layout: Vector3i = Vector3i(-1, -1, -1)
var _focus_slots_key: String = ""

func _init(options: MenuMatchOptions) -> void:
	_options = options

func build_stages(vb: VBoxContainer, compact: bool) -> void:
	# 场地与赛制选择
	var stage_row: HBoxContainer = HBoxContainer.new()
	stage_row.add_theme_constant_override("separation", 4)
	var st_lbl: Label = Label.new()
	st_lbl.text = "场地："
	st_lbl.add_theme_font_size_override("font_size", 13)
	st_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	stage_row.add_child(st_lbl)
	for sid: String in GameState.get_stage_order():
		var sb: Button = MenuStyle.stage_button(sid, 28 if compact else 32)
		var s_id: String = sid
		sb.pressed.connect(func() -> void:
			if GameState.selected_stage_id == s_id:
				return
			AudioManager.play("ui_click", -2.0)
			GameState.selected_stage_id = s_id
			NetworkManager.set_match_config(GameState.selected_stage_id, int(GameState.match_format))
			config_changed.emit()
		)
		stage_row.add_child(sb)
		_options.roster_stage_btns[sid] = sb
	vb.add_child(stage_row)

func build_format_rules(vb: VBoxContainer, compact: bool, on_format_changed: Callable) -> void:
	var fmt_row: HBoxContainer = HBoxContainer.new()
	fmt_row.add_theme_constant_override("separation", 6)
	var fm_lbl: Label = Label.new()
	fm_lbl.text = "模式："
	fm_lbl.add_theme_font_size_override("font_size", 13)
	fm_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	fmt_row.add_child(fm_lbl)
	for pair: Array in MenuMatchOptions.FORMATS:
		var fb: Button = Button.new()
		fb.text = str(pair[1])
		fb.custom_minimum_size = Vector2(0, 28 if compact else 32)
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.add_theme_font_size_override("font_size", 12)
		var fid: int = int(pair[0])
		fb.pressed.connect(func() -> void:
			if GameState.match_format == fid:
				return
			AudioManager.play("ui_click", -2.0)
			GameState.match_format = fid as GameState.MatchFormat
			NetworkManager.set_match_config(GameState.selected_stage_id, fid)
			on_format_changed.call()
			config_changed.emit()
		)
		fmt_row.add_child(fb)
		_options.roster_fmt_btns[fid] = fb
	bo_row = HBoxContainer.new()
	bo_row.add_theme_constant_override("separation", 4)
	var bo_label: Label = fm_lbl.duplicate() as Label
	bo_label.text = "赛制："
	bo_row.add_child(bo_label)
	for bo: int in [1, 3]:
		var option: Button = Button.new()
		option.text = "一局决胜" if bo == 1 else "三局两胜"
		option.custom_minimum_size = Vector2(0, 28 if compact else 32)
		option.add_theme_font_size_override("font_size", 12)
		option.pressed.connect(func() -> void:
			if GameState.match_rounds_to_win == (2 if bo == 3 else 1):
				return
			AudioManager.play("ui_click", -2.0)
			GameState.set_best_of(bo)
			config_changed.emit()
		)
		bo_row.add_child(option)
		_options.roster_bo_btns[bo] = option
	fmt_row.add_child(bo_row)
	vb.add_child(fmt_row)

	var domain_scale_row: HBoxContainer = _options.build_domain_scale_switches(26 if compact else 28)
	vb.add_child(domain_scale_row)
	_bind_rule_buttons(domain_scale_row)

	_options.roster_stage_desc_label = Label.new()
	_options.roster_stage_desc_label.add_theme_font_size_override("font_size", 11)
	_options.roster_stage_desc_label.add_theme_color_override("font_color", Color(0.62, 0.76, 0.90, 0.88))
	_options.roster_stage_desc_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_options.roster_stage_desc_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_options.roster_stage_desc_label.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(_options.roster_stage_desc_label)

func _bind_rule_buttons(row: HBoxContainer) -> void:
	# 工厂负责节点和写入逻辑。在本页的按钮上拦截重复选择，不改联机页的发送路径。
	for button: Button in _options.domain_mode_btns + _options.arena_scale_btns:
		if button.get_parent() != row:
			continue
		rule_buttons.append(button)
		var value: int = int(button.get_meta("mode_value"))
		var domain: bool = button in _options.domain_mode_btns
		var setter: Callable = _options.set_domain_barrier_mode if domain else _options.set_arena_scale_mode
		var apply: Callable = setter.bind(value)
		if button.pressed.is_connected(apply):
			button.pressed.disconnect(apply)
			button.pressed.connect(_select_rule.bind(domain, value))

func _select_rule(domain: bool, value: int) -> void:
	if domain:
		if _options.get_domain_barrier_mode() != value or GameState.domain_barrier_mode != value or NetworkManager.is_lan_active():
			_options.set_domain_barrier_mode(value)
		elif not GameState.is_slot_barrier_customized(0):
			# 单机的本机固定为 P1。首次显式选中默认值也要记为自选，避免后续默认值覆盖。
			GameState.set_local_domain_barrier(value)
	elif _options.get_arena_scale_mode() != value:
		_options.set_arena_scale_mode(value)

func build_slot_cards(vb: VBoxContainer, compact: bool, focus_frame: StyleBoxFlat) -> void:
	slot_cards_section = VBoxContainer.new()
	slot_cards_section.name = "SingleSlotCardsSection"
	slot_cards_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_cards_section.add_theme_constant_override("separation", 3 if compact else 4)
	vb.add_child(slot_cards_section)

	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	slot_cards_section.add_child(header)

	slot_cards_title = Label.new()
	slot_cards_title.name = "SingleSlotCardsTitle"
	slot_cards_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_cards_title.clip_text = true
	slot_cards_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	slot_cards_title.add_theme_font_size_override("font_size", 13)
	slot_cards_title.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	header.add_child(slot_cards_title)

	_slot_crest_strip = HBoxContainer.new()
	_slot_crest_strip.name = "SlotCrestStrip"
	_slot_crest_strip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_slot_crest_strip.add_theme_constant_override("separation", 3)
	header.add_child(_slot_crest_strip)
	_slot_mini_crests.clear()
	for slot_i: int in range(GameState.DEFAULT_SLOT_CHARS.size()):
		var badge: Control = MenuCharCrest.create_mini_crest(16.0)
		badge.name = "SlotMiniCrest_%d" % slot_i
		_slot_crest_strip.add_child(badge)
		_slot_mini_crests.append(badge)

	slot_reset_all_btn = Button.new()
	slot_reset_all_btn.name = "ResetAllSlotsBtn"
	slot_reset_all_btn.text = "重置全部 AI"
	slot_reset_all_btn.custom_minimum_size = Vector2(78, 22)
	slot_reset_all_btn.add_theme_font_size_override("font_size", 11)
	slot_reset_all_btn.add_theme_color_override("font_color", Color("#ffdf98"))
	slot_reset_all_btn.tooltip_text = "将所有 AI 槽位恢复默认角色，并重新跟随全局难度与领域设置"
	slot_reset_all_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	MenuStyle.style_button(slot_reset_all_btn, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), 8)
	slot_reset_all_btn.add_theme_stylebox_override("focus", focus_frame)
	slot_reset_all_btn.pressed.connect(_on_reset_all_slots_pressed)
	slot_reset_all_btn.visible = false
	header.add_child(slot_reset_all_btn)

	slot_cards_list = VBoxContainer.new()
	slot_cards_list.name = "SingleSlotCardsList"
	slot_cards_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_cards_list.add_theme_constant_override("separation", 3 if compact else 4)
	slot_cards_section.add_child(slot_cards_list)

	slot_cards.clear()
	for slot: int in range(GameState.DEFAULT_SLOT_CHARS.size()):
		var card: SingleSlotCard = SingleSlotCard.new(slot, compact, focus_frame)
		card.slot_char_selected.connect(_on_slot_card_char_selected)
		card.slot_difficulty_selected.connect(_on_slot_card_diff_selected)
		card.slot_barrier_toggled.connect(_on_slot_card_barrier_toggled)
		card.slot_reset_requested.connect(_on_slot_card_reset_requested)
		slot_cards_list.add_child(card)
		slot_cards.append(card)

func bind_config_signal(enabled: bool) -> void:
	var connected: bool = GameState.slot_config_changed.is_connected(_on_slot_config_changed)
	if enabled and not connected:
		GameState.slot_config_changed.connect(_on_slot_config_changed)
	elif not enabled and connected:
		GameState.slot_config_changed.disconnect(_on_slot_config_changed)

func _on_slot_card_char_selected(slot: int, char_id: String) -> void:
	if slot == 0:
		if GameState.local_char_id != char_id:
			NetworkManager.send_char_choice(char_id)
		preview_requested.emit(char_id)
		return
	GameState.set_slot_char(slot, char_id, true)

func _on_slot_card_diff_selected(slot: int, difficulty: int) -> void:
	GameState.set_slot_ai_difficulty(slot, difficulty, true)

func _on_slot_card_barrier_toggled(slot: int, barrier_mode: int) -> void:
	GameState.set_slot_domain_barrier(slot, barrier_mode, true)

func _on_slot_card_reset_requested(slot: int) -> void:
	GameState.reset_slot_customization(slot)

func _on_reset_all_slots_pressed() -> void:
	AudioManager.play("ui_click", -2.0)
	for slot: int in range(1, GameState.DEFAULT_SLOT_CHARS.size()):
		GameState.reset_slot_customization(slot)

func _on_slot_config_changed(slot: int) -> void:
	slot_synced.emit(slot)

func refresh_slot_cards(roster_mode: GameState.GameMode, changed_slot: int = -1) -> void:
	if slot_cards.is_empty():
		return
	var expected: int = GameState.get_expected_fighter_count()
	var fmt: GameState.MatchFormat = GameState.match_format
	var is_tr: bool = (roster_mode == GameState.GameMode.TRAINING)
	var p1_cid: String = str(GameState.get_slot_config(0).get("char_id", GameState.CHAR_ORDER[0]))
	if is_instance_valid(slot_cards_title):
		slot_cards_title.text = "参战槽位配置（%d人 · 独立选角 / 强度 / 领域）" % expected
		slot_cards_title.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44).lerp(MenuCharCrest.secondary_color(p1_cid), 0.35))
	var any_ai_custom: bool = false
	for i: int in range(slot_cards.size()):
		var card: SingleSlotCard = slot_cards[i]
		if not is_instance_valid(card):
			continue
		var active: bool = i < expected
		if not active and card.visible:
			move_row_focus(card, _options.roster_fmt_btns.get(GameState.match_format) as Button)
		card.visible = active
		if i < _slot_mini_crests.size() and is_instance_valid(_slot_mini_crests[i]):
			var mini: Control = _slot_mini_crests[i]
			mini.visible = active
			if active:
				var s_cid: String = str(GameState.get_slot_config(i).get("char_id", GameState.CHAR_ORDER[0]))
				var s_name: String = str(GameState.get_char(s_cid).get("short", s_cid))
				mini.call("set_crest", s_cid, i == 0 or GameState.is_slot_char_customized(i))
				mini.tooltip_text = "P%d · %s" % [i + 1, s_name]
		if active:
			if changed_slot < 0 or changed_slot == i:
				card.refresh(fmt, is_tr)
			if i > 0 and (GameState.is_slot_char_customized(i) or GameState.is_slot_ai_difficulty_customized(i) or GameState.is_slot_barrier_customized(i)):
				any_ai_custom = true
	if is_instance_valid(slot_reset_all_btn):
		if not any_ai_custom and slot_reset_all_btn.has_focus():
			move_row_focus(slot_reset_all_btn, slot_cards[0].char_option)
		slot_reset_all_btn.visible = any_ai_custom
	focus_sync_needed.emit()

func refresh_bo_visibility(roster_mode: GameState.GameMode) -> void:
	refresh_slot_cards(roster_mode)
	if not is_instance_valid(bo_row):
		return
	var show_bo: bool = roster_mode != GameState.GameMode.TRAINING and GameState.match_format != GameState.MatchFormat.FFA_4P
	if bo_row.visible == show_bo:
		return
	if not show_bo:
		move_row_focus(bo_row, _options.roster_fmt_btns.get(GameState.match_format) as Button)
	bo_row.visible = show_bo
	focus_sync_needed.emit()

static func move_row_focus(row: Control, fallback: Button) -> void:
	if not row.is_visible_in_tree() or not is_instance_valid(fallback):
		return
	var focused: Control = row.get_viewport().gui_get_focus_owner()
	if focused != null and row.is_ancestor_of(focused):
		fallback.grab_focus()

func sync_focus_navigation(
	roll_buttons: Array[Button],
	char_cards: Dictionary,
	skill_tabs: Dictionary,
	enemy_cards: Dictionary,
	diff_row: Control,
	diff_btns: Dictionary,
	reset_habits: Button,
	action_buttons: Array[Button]
) -> void:
	if action_buttons.is_empty():
		return
	var layout: Vector3i = Vector3i(int(diff_row.visible), int(diff_row.visible and reset_habits.visible), int(bo_row.visible))
	var slot_rows: Array = []
	var key_parts: PackedStringArray = PackedStringArray()
	if is_instance_valid(slot_reset_all_btn) and slot_reset_all_btn.visible:
		slot_rows.append([slot_reset_all_btn])
		key_parts.append("R1")
	for card: SingleSlotCard in slot_cards:
		if is_instance_valid(card) and card.visible:
			var btns: Array[Button] = card.get_focusable_buttons()
			if not btns.is_empty():
				slot_rows.append(btns)
				key_parts.append("%d:%d" % [card.slot_index, btns.size()])
	var slots_key: String = ",".join(key_parts)
	if layout == _focus_layout and slots_key == _focus_slots_key:
		return
	_focus_layout = layout
	_focus_slots_key = slots_key
	# Tab 仍走场景树顺序。方向键按行移动，不跳到隐藏的难度/赛制或右侧转台。
	var rows: Array = [roll_buttons, char_cards.values()]
	for tab: Variant in skill_tabs.values():
		rows.append([tab])
	rows.append(enemy_cards.values())
	if layout.x:
		var levels: Array = diff_btns.values()
		if layout.y:
			levels.append(reset_habits)
		rows.append(levels)
	rows.append(_options.roster_stage_btns.values())
	var formats: Array = _options.roster_fmt_btns.values()
	if layout.z:
		formats.append_array(_options.roster_bo_btns.values())
	rows.append(formats)
	rows.append(rule_buttons)
	for srow: Variant in slot_rows:
		rows.append(srow)
	rows.append(action_buttons)
	for i: int in rows.size():
		var row: Array = rows[i]
		for col: int in row.size():
			var button: Button = row[col] as Button
			button.focus_mode = Control.FOCUS_ALL
			button.focus_neighbor_left = button.get_path_to(row[maxi(0, col - 1)] as Control)
			button.focus_neighbor_right = button.get_path_to(row[mini(row.size() - 1, col + 1)] as Control)
			if i > 0:
				button.focus_neighbor_top = _vertical_neighbor(button, col, row.size(), rows[i - 1] as Array)
			if i + 1 < rows.size():
				button.focus_neighbor_bottom = _vertical_neighbor(button, col, row.size(), rows[i + 1] as Array)

static func _vertical_neighbor(button: Button, column: int, width: int, targets: Array) -> NodePath:
	var index: int = mini(targets.size() - 1, floori((column + 0.5) * targets.size() / width))
	return button.get_path_to(targets[index] as Control)
