extends RefCounted
## 单人和训练共用选人页。负责阵容、招式、难度和开局规则，跨页更新由信号通知主菜单。

signal preview_requested(char_id: String)
signal clip_requested(clip_name: String)
signal keybinds_requested
signal config_changed
signal launch_requested

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")
const SingleSlotCard = preload("res://scripts/ui/menu/SingleSlotCard.gd")
const RosterSkillList = preload("res://scripts/ui/menu/RosterSkillList.gd")
const RosterSlotPanel = preload("res://scripts/ui/menu/RosterSlotPanel.gd")

const ROSTER_DIFF_NAMES: Array[String] = ["新手", "标准", "困难", "炼狱", "宗师", "魔王", "镜影"]
# 与联机大厅共用七档配色。档名始终保留，不靠颜色辨认难度。
const DIFFICULTY_COLORS: Array[Color] = [
	Color("#75E3AB"), Color("#67D9F5"), Color("#97AEFF"), Color("#FFB481"),
	Color("#F9D16B"), Color("#FF7786"), Color("#D4A0FF"),
]

const ROSTER_DIFF_DESCS: Array[String] = [
	"新手：慢反应、少闪避，适合练手（公平操作）",
	"标准：有来有回的基础强度（默认基准，公平操作）",
	"困难：流畅压制、较少发呆，思考更快（公平操作）",
	"炼狱：无作弊极致反应、第三拳取消技能与领域对顶",
	"宗师：零数值作弊读招压制，抓闪避落地与 28% 残血斩杀",
	"魔王：带+22%血/+12%速/减CD 与 +20% 回蓝的 Boss 数值加成",
	"镜影：单机对战仅在本机记录习惯，镜影据此反制",
]

const SKILL_LABELS: Dictionary = RosterSkillList.SKILL_LABELS
const SKILL_TAGS: Dictionary = RosterSkillList.SKILL_TAGS
const SelectionMark = RosterSkillList.SelectionMark

var _options: MenuMatchOptions
var _skills: RosterSkillList = RosterSkillList.new()
var _slot_panel: RosterSlotPanel
var roster_mode: GameState.GameMode = GameState.GameMode.VS_AI
var page_roster: Control = null
var _roster_scroll: ScrollContainer = null
var roster_mode_cta: Button = null
var roster_char_cards: Dictionary = {}
var roster_enemy_cards: Dictionary = {}
var roster_diff_btns: Dictionary = {}
var roster_diff_row: Control = null
var reset_habits: Button = null
var roster_diff_hint: Label = null

var roster_bo_row: HBoxContainer:
	get: return _slot_panel.bo_row
	set(value): _slot_panel.bo_row = value
var roster_hero_name: Label:
	get: return _skills.hero_name
	set(value): _skills.hero_name = value
var roster_hero_tag: Label:
	get: return _skills.hero_tag
	set(value): _skills.hero_tag = value
var _mechanic_badge: Label:
	get: return _skills.mechanic_badge
	set(value): _skills.mechanic_badge = value
var roster_hero_record: Label:
	get: return _skills.hero_record
	set(value): _skills.hero_record = value
var roster_hp_bar: ProgressBar:
	get: return _skills.hp_bar
	set(value): _skills.hp_bar = value
var roster_spd_bar: ProgressBar:
	get: return _skills.spd_bar
	set(value): _skills.spd_bar = value
var roster_hp_val: Label:
	get: return _skills.hp_val
	set(value): _skills.hp_val = value
var roster_spd_val: Label:
	get: return _skills.spd_val
	set(value): _skills.spd_val = value
var roster_skill_tabs: Dictionary:
	get: return _skills.skill_tabs
	set(value): _skills.skill_tabs = value
var roster_skill_slot: String:
	get: return _skills.skill_slot
	set(value): _skills.skill_slot = value
var roster_skill_rows: Dictionary:
	get: return _skills.skill_rows
	set(value): _skills.skill_rows = value
var slot_cards_section: VBoxContainer:
	get: return _slot_panel.slot_cards_section
	set(value): _slot_panel.slot_cards_section = value
var slot_cards_title: Label:
	get: return _slot_panel.slot_cards_title
	set(value): _slot_panel.slot_cards_title = value
var slot_reset_all_btn: Button:
	get: return _slot_panel.slot_reset_all_btn
	set(value): _slot_panel.slot_reset_all_btn = value
var slot_cards_list: VBoxContainer:
	get: return _slot_panel.slot_cards_list
	set(value): _slot_panel.slot_cards_list = value
var slot_cards: Array[SingleSlotCard]:
	get: return _slot_panel.slot_cards
	set(value): _slot_panel.slot_cards = value

var _shown_fighter: String = ""
var _shown_opponent: String = ""
var _shown_difficulty: int = -1
var _roll_buttons: Array[Button] = []
var _action_buttons: Array[Button] = []
var _focus_frame: StyleBoxFlat = null

func _init(options: MenuMatchOptions) -> void:
	_options = options
	_slot_panel = RosterSlotPanel.new(options)
	_skills.clip_requested.connect(_on_skill_clip_requested)
	_slot_panel.preview_requested.connect(_on_slot_preview_requested)
	_slot_panel.config_changed.connect(_on_slot_config_changed_emit)
	_slot_panel.slot_synced.connect(_on_slot_config_changed)
	_slot_panel.focus_sync_needed.connect(_sync_focus_navigation)

static func difficulty_color(level: int) -> Color:
	return DIFFICULTY_COLORS[clampi(level, 0, DIFFICULTY_COLORS.size() - 1)]

## 两页共用安全区父节点。改变窗口尺寸时保留右侧转台的拖动空间。
static func fit_setup_page(page: Control) -> void:
	var safe: Vector2 = page.get_parent_control().size
	page.offset_right = 44.0 + clampf(roundf(safe.x * 0.48), 576.0, 680.0)
	page.offset_top = 74.0 if safe.y < 777.0 else 80.0
	page.offset_bottom = -20.0 if safe.y < 777.0 else -28.0

func build(root: Control, input_capsule: Button) -> void:
	if is_instance_valid(page_roster):
		return
	# 标准布局最小高度 669，加上顶部 80 和底部 28。
	var compact: bool = root.get_viewport().get_visible_rect().size.y < 777.0
	page_roster = PanelContainer.new()
	page_roster.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_roster.offset_left = 44
	page_roster.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.04, 0.06, 0.13, 0.84), Color(0.95, 0.78, 0.34, 0.45), 1, 12, 4))
	root.add_child(page_roster)
	if not root.resized.is_connected(_fit_page):
		root.resized.connect(_fit_page)
	_fit_page()
	_focus_frame = MenuStyle.style_box(Color.TRANSPARENT, Color("#F1F7FF"), 2, 6)
	_focus_frame.draw_center = false

	var mg: MarginContainer = MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 16)
	mg.add_theme_constant_override("margin_right", 16)
	mg.add_theme_constant_override("margin_top", 8 if compact else 12)
	mg.add_theme_constant_override("margin_bottom", 8 if compact else 12)
	page_roster.add_child(mg)

	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 6)
	mg.add_child(stack)
	_roster_scroll = ScrollContainer.new()
	_roster_scroll.follow_focus = true
	_roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_roster_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(_roster_scroll)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2 if compact else 4)
	_roster_scroll.add_child(vb)

	_build_fighters(vb, compact)
	_skills.build_stats(vb, compact)
	_skills.build_skills(vb, compact, _focus_frame)
	_build_opponents(vb)
	_build_difficulty(vb, compact)
	_slot_panel.build_stages(vb, compact)
	_slot_panel.build_format_rules(vb, compact, _on_format_changed)
	_slot_panel.build_slot_cards(vb, compact, _focus_frame)
	_build_actions(stack, input_capsule)

	refresh_enemy_cards()
	refresh_diff_btns()
	refresh_slot_cards()
	_slot_panel.bind_config_signal(true)
	page_roster.visibility_changed.connect(_on_roster_visibility_changed)
	page_roster.tree_entered.connect(_on_roster_tree_entered)
	page_roster.tree_exited.connect(_on_roster_tree_exited)
	_reset_scroll_top()
	_reset_scroll_top.call_deferred()

func _fit_page() -> void:
	if is_instance_valid(page_roster):
		fit_setup_page(page_roster)

func _reset_scroll_top() -> void:
	if is_instance_valid(_roster_scroll):
		_roster_scroll.scroll_vertical = 0

func _on_skill_clip_requested(clip_name: String) -> void:
	clip_requested.emit(clip_name)

func _on_slot_preview_requested(char_id: String) -> void:
	preview_requested.emit(char_id)

func _on_slot_config_changed_emit() -> void:
	config_changed.emit()

func _on_format_changed() -> void:
	refresh_slot_cards()

func _build_fighters(vb: VBoxContainer, compact: bool) -> void:
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	var sec1: Label = Label.new()
	sec1.text = "选择出战角色"
	sec1.add_theme_font_size_override("font_size", 14)
	sec1.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	sec1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sec1)
	for pair: bool in [true, false]:
		var roll: Button = Button.new()
		roll.text = "随机配对" if pair else "随机场地"
		roll.tooltip_text = "更换出战角色、对手和场地，保留难度与赛制" if pair else "只更换场地，保留双方角色"
		roll.custom_minimum_size = Vector2(72, 20)
		roll.add_theme_font_size_override("font_size", 11)
		roll.add_theme_color_override("font_color", Color("#ffdf98"))
		MenuStyle.style_button(roll, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), 10)
		roll.pressed.connect(randomize_roster.bind(pair))
		header.add_child(roll)
		_roll_buttons.append(roll)

	# 4 张带真实立绘缩略图的角色选择卡
	var crow: HBoxContainer = HBoxContainer.new()
	crow.add_theme_constant_override("separation", 10)
	for cid: String in GameState.CHAR_ORDER:
		var card: Button = MenuStyle.portrait_card(cid, 112, 94 if compact else 110, true, func() -> void:
			AudioManager.play("ui_click")
			if GameState.local_char_id != cid:
				NetworkManager.send_char_choice(cid)
			# 重复选中仍可重播致意动作。
			preview_requested.emit(cid)
		)
		var info: Dictionary = GameState.get_char(cid)
		var accent: Color = info["accent"]
		var role: String = MenuStyle.fighter_playstyle(info)
		card.tooltip_text = "%s · %s\n%s" % [info["name"], role, info["domain"]["effect_tag"]]
		var tag: Label = MenuStyle.make_label(card, role.get_slice(" · ", 0), 11, accent.lightened(0.44))
		tag.name = "RoleBadge"
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.position = Vector2(6, 6)
		tag.add_theme_stylebox_override("normal", RosterSkillList.badge_frame(accent))
		card.add_theme_stylebox_override("focus", _focus_frame)
		card.add_child(SelectionMark.new(accent, false))
		crow.add_child(card)
		roster_char_cards[cid] = card
	vb.add_child(crow)

func _build_opponents(vb: VBoxContainer) -> void:
	# 对手头像小卡选择器
	var e_hdr: Label = Label.new()
	e_hdr.text = "选择对手"
	e_hdr.add_theme_font_size_override("font_size", 13)
	e_hdr.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(e_hdr)

	var erow: HBoxContainer = HBoxContainer.new()
	erow.add_theme_constant_override("separation", 8)
	for cid: String in GameState.CHAR_ORDER:
		var ec: Button = MenuStyle.mini_avatar(cid, func() -> void:
			if GameState.remote_char_id == cid:
				return
			AudioManager.play("ui_click", -2.0)
			GameState.remote_char_id = cid
			refresh_enemy_cards()
		)
		ec.add_theme_stylebox_override("focus", _focus_frame)
		ec.add_child(SelectionMark.new(Color("#FF7B81"), true))
		ec.tooltip_text = "对手 · %s" % GameState.get_char(cid).name
		erow.add_child(ec)
		roster_enemy_cards[cid] = ec
	vb.add_child(erow)

func _build_difficulty(vb: VBoxContainer, compact: bool) -> void:
	# 难度分段开关（新手 | 标准 | 困难 | 炼狱 | 宗师 | 魔王 | 镜影）
	roster_diff_row = HBoxContainer.new()
	roster_diff_row.add_theme_constant_override("separation", 4)
	var d_lbl: Label = Label.new()
	d_lbl.text = "AI 难度："
	d_lbl.add_theme_font_size_override("font_size", 12)
	d_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	roster_diff_row.add_child(d_lbl)
	for i: int in range(ROSTER_DIFF_NAMES.size()):
		var db: Button = Button.new()
		db.text = ROSTER_DIFF_NAMES[i]
		db.custom_minimum_size = Vector2(0, 26 if compact else 28)
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		db.add_theme_font_size_override("font_size", 12)
		db.tooltip_text = "%d / %d · %s" % [i + 1, ROSTER_DIFF_NAMES.size(), ROSTER_DIFF_DESCS[i]]
		var ink: Color = difficulty_color(i)
		MenuStyle.style_button(db, Color("#10182C"), ink.darkened(0.61), Color(ink, 0.35), ink.lightened(0.24), 14)
		db.add_theme_stylebox_override("focus", _focus_frame)
		db.add_theme_color_override("font_color", ink)
		var di: int = i
		db.pressed.connect(func() -> void:
			if GameState.ai_difficulty == di:
				return
			AudioManager.play("ui_click", -2.0)
			GameState.ai_difficulty = di
			refresh_diff_btns()
		)
		roster_diff_row.add_child(db)
		roster_diff_btns[i] = db
	reset_habits = Button.new()
	reset_habits.text = "清空学习档案"
	reset_habits.add_theme_font_size_override("font_size", 11)
	reset_habits.visible = GameState.ai_difficulty == 6
	reset_habits.pressed.connect(func() -> void:
		var err: Error = PlayerHabitTracker.reset_profile()
		if err == OK:
			_refresh_difficulty_hint(GameState.ai_difficulty)
		else:
			roster_diff_hint.text = "清空学习档案失败 · " + error_string(err)
			roster_diff_hint.tooltip_text = roster_diff_hint.text
	)
	roster_diff_row.add_child(reset_habits)
	vb.add_child(roster_diff_row)

	roster_diff_hint = Label.new()
	roster_diff_hint.add_theme_font_size_override("font_size", 12)
	roster_diff_hint.add_theme_color_override("font_color", Color(0.66, 0.80, 0.92, 0.95))
	roster_diff_hint.autowrap_mode = TextServer.AUTOWRAP_OFF
	roster_diff_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	roster_diff_hint.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(roster_diff_hint)

func teardown() -> void:
	_slot_panel.bind_config_signal(false)

func _on_roster_tree_entered() -> void:
	_slot_panel.bind_config_signal(true)

func _on_roster_tree_exited() -> void:
	_slot_panel.bind_config_signal(false)

func _on_slot_config_changed(slot: int) -> void:
	if not is_instance_valid(page_roster):
		return
	refresh_slot_cards(slot)
	if slot == 0 or slot < 0:
		_options.refresh_domain_scale_btns()
		refresh_roster_cards()
	if slot == 1 or slot < 0:
		refresh_enemy_cards()

func refresh_slot_cards(changed_slot: int = -1) -> void:
	_slot_panel.refresh_slot_cards(roster_mode, changed_slot)

func _build_actions(vb: VBoxContainer, input_capsule: Button) -> void:
	# 底部主行动按钮
	var act_row: HBoxContainer = HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	roster_mode_cta = Button.new()
	roster_mode_cta.custom_minimum_size = Vector2(0, 44)
	roster_mode_cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_mode_cta.add_theme_font_size_override("font_size", 18)
	roster_mode_cta.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
	MenuStyle.style_button(roster_mode_cta, Color(0.95, 0.78, 0.32, 0.96), Color(1.0, 0.88, 0.48, 1.0), Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.98, 0.85, 1.0), 8)
	roster_mode_cta.pressed.connect(start_roster_match)
	act_row.add_child(roster_mode_cta)
	var kb_btn: Button = Button.new()
	kb_btn.text = "键位"
	kb_btn.custom_minimum_size = Vector2(88, 44)
	kb_btn.add_theme_font_size_override("font_size", 15)
	MenuStyle.style_button(kb_btn, Color(0.09, 0.12, 0.22, 0.90), Color(0.16, 0.22, 0.36, 0.96), Color(0.45, 0.62, 0.90, 0.55), Color(0.70, 0.86, 1.0, 0.95), 8)
	kb_btn.pressed.connect(func() -> void:
		AudioManager.play("ui_click")
		keybinds_requested.emit()
	)
	act_row.add_child(kb_btn)
	act_row.add_child(input_capsule)
	vb.add_child(act_row)
	_action_buttons.assign([roster_mode_cta, kb_btn, input_capsule])

func _on_roster_visibility_changed() -> void:
	if not page_roster.is_visible_in_tree():
		return
	refresh_roster_cards()
	refresh_enemy_cards()
	refresh_diff_btns()
	refresh_slot_cards()
	_reset_scroll_top()
	_focus_selected.call_deferred()

func _focus_selected() -> void:
	if not is_instance_valid(page_roster) or not page_roster.is_visible_in_tree():
		return
	if not MenuStyle.is_touch_input_active():
		if page_roster.get_viewport().gui_get_focus_owner() == null and roster_char_cards.has(GameState.local_char_id):
			var focus_card: Button = roster_char_cards[GameState.local_char_id] as Button
			focus_card.grab_focus()
	_reset_scroll_top()
	_reset_scroll_top.call_deferred()

func _sync_focus_navigation() -> void:
	_slot_panel.sync_focus_navigation(
		_roll_buttons, roster_char_cards, roster_skill_tabs, roster_enemy_cards,
		roster_diff_row, roster_diff_btns, reset_habits, _action_buttons
	)

func pick_other(ids: Array, current: String) -> String:
	var choices: Array = ids.duplicate()
	choices.erase(current)
	return current if choices.is_empty() else str(choices.pick_random())

func randomize_roster(pair: bool) -> void:
	AudioManager.play("ui_click", -2.0)
	if pair:
		GameState.local_char_id = pick_other(GameState.CHAR_ORDER, GameState.local_char_id)
		GameState.remote_char_id = pick_other(GameState.CHAR_ORDER, GameState.remote_char_id)
		NetworkManager.send_char_choice(GameState.local_char_id)
		preview_requested.emit(GameState.local_char_id)
		refresh_enemy_cards()
	GameState.selected_stage_id = pick_other(GameState.get_stage_order(), GameState.selected_stage_id)
	NetworkManager.set_match_config(GameState.selected_stage_id, int(GameState.match_format))
	config_changed.emit()

func start_roster_match() -> void:
	AudioManager.play("ui_click")
	GameState.mode = roster_mode
	if roster_mode == GameState.GameMode.TRAINING or GameState.match_format == GameState.MatchFormat.FFA_4P:
		GameState.set_best_of(1)
	GameState.reset_round_scores()
	launch_requested.emit()

func title_text() -> String:
	return "训练场 · 自由演练" if roster_mode == GameState.GameMode.TRAINING else "单人对战 · 战前整备"

func refresh_bo_visibility() -> void:
	_slot_panel.refresh_bo_visibility(roster_mode)

func refresh_roster_mode_ui() -> void:
	var is_tr: bool = roster_mode == GameState.GameMode.TRAINING
	if roster_diff_row and roster_diff_row.visible == is_tr:
		if is_tr:
			RosterSlotPanel.move_row_focus(roster_diff_row, roster_enemy_cards.get(GameState.remote_char_id) as Button)
		roster_diff_row.visible = not is_tr
	if roster_diff_hint:
		roster_diff_hint.visible = not is_tr
	if roster_mode_cta:
		roster_mode_cta.text = "进入训练场（无限蓝）" if is_tr else "进入角斗场开打"
	refresh_bo_visibility()
	refresh_slot_cards()
	_sync_focus_navigation()

func refresh_roster_cards() -> void:
	var current: String = GameState.local_char_id
	if current == _shown_fighter or roster_char_cards.is_empty():
		return
	for cid: String in roster_char_cards:
		if not _shown_fighter.is_empty() and cid != current and cid != _shown_fighter:
			continue
		var btn: Button = roster_char_cards[cid] as Button
		var info: Dictionary = GameState.get_char(cid)
		var sel: bool = (cid == current)
		var mark: SelectionMark = btn.get_node("SelectionMark") as SelectionMark
		mark.select(sel)
		var line: ColorRect = btn.get_node("AccentLine") as ColorRect
		line.modulate.a = 1.0 if sel else 0.36
		var st: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = info["accent"] if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(3 if sel else 1)
	_shown_fighter = current

func refresh_enemy_cards() -> void:
	var current: String = GameState.remote_char_id
	if current == _shown_opponent or roster_enemy_cards.is_empty():
		return
	for cid: String in roster_enemy_cards:
		if not _shown_opponent.is_empty() and cid != current and cid != _shown_opponent:
			continue
		var btn: Button = roster_enemy_cards[cid] as Button
		var sel: bool = (cid == current)
		var mark: SelectionMark = btn.get_node("SelectionMark") as SelectionMark
		mark.select(sel)
		var st: StyleBoxFlat = btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = Color(1.0, 0.42, 0.42, 0.98) if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(2 if sel else 1)
			st.bg_color = Color(0.24, 0.08, 0.10, 0.92) if sel else Color(0.08, 0.10, 0.19, 0.88)
	_shown_opponent = current

func refresh_diff_btns() -> void:
	var level: int = clampi(GameState.ai_difficulty, 0, ROSTER_DIFF_NAMES.size() - 1)
	if roster_diff_btns.is_empty() or level == _shown_difficulty:
		return
	if _shown_difficulty >= 0:
		_style_difficulty(_shown_difficulty, false)
	_style_difficulty(level, true)
	_shown_difficulty = level
	if reset_habits.has_focus() and level != 6:
		var focus_btn: Button = roster_diff_btns[level] as Button
		focus_btn.grab_focus()
	reset_habits.visible = level == 6
	_refresh_difficulty_hint(level)
	_sync_focus_navigation()

func _style_difficulty(level: int, selected: bool) -> void:
	var button: Button = roster_diff_btns[level] as Button
	var ink: Color = difficulty_color(level)
	var normal: StyleBoxFlat = button.get_theme_stylebox("normal") as StyleBoxFlat
	normal.bg_color = ink.darkened(0.71) if selected else Color("#10182C")
	normal.border_color = ink if selected else Color(ink, 0.35)
	normal.set_border_width_all(2 if selected else 1)
	button.add_theme_color_override("font_color", ink.lightened(0.4) if selected else ink)

func _refresh_difficulty_hint(level: int) -> void:
	var hint: String = ROSTER_DIFF_DESCS[level]
	var tint: Color = Color(0.74, 0.84, 0.96)
	if level == 6:
		hint = "%s\n%s" % [PlayerHabitTracker.get_summary_text(), PlayerHabitTracker.get_counter_tip()]
		tint = Color(0.66, 0.92, 1.0)
	elif level == 5:
		tint = Color(1.0, 0.78, 0.54)
	roster_diff_hint.text = hint
	roster_diff_hint.tooltip_text = hint
	roster_diff_hint.add_theme_color_override("font_color", tint)

func refresh_roster_info() -> void:
	_skills.refresh_info()

func refresh_roster_skills() -> void:
	_skills.refresh_skills()
