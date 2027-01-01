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
const RosterControls = preload("res://scripts/ui/menu/MenuRosterControls.gd")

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
var _slot_toggle_btn: Button = null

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
	page.offset_top = 72.0 if safe.y < 777.0 else 80.0
	page.offset_bottom = -8.0 if safe.y < 777.0 else -28.0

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
	for side: String in ["margin_left", "margin_right"]:
		mg.add_theme_constant_override(side, 16)
	for side: String in ["margin_top", "margin_bottom"]:
		mg.add_theme_constant_override(side, 3 if compact else 12)
	page_roster.add_child(mg)
	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 2 if compact else 6)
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
	vb.add_theme_constant_override("separation", 0 if compact else 4)
	_roster_scroll.add_child(vb)

	RosterControls.build_header(vb, _roll_buttons, randomize_roster)
	RosterControls.build_fighters(vb, compact, _focus_frame, roster_char_cards, _select_fighter)
	_skills.build_stats(vb, compact)
	_skills.build_skills(vb, compact, _focus_frame)
	RosterControls.build_opponents(vb, _focus_frame, roster_enemy_cards, _select_opponent)
	_build_difficulty(vb, compact)
	_slot_panel.build_stages(vb, compact)
	_slot_panel.build_format_rules(vb, compact, _on_format_changed)
	_slot_panel.build_slot_cards(vb, compact, _focus_frame)
	roster_mode_cta = RosterControls.build_actions(stack, input_capsule, _action_buttons, start_roster_match, _open_keybinds)
	if compact:
		for btn: Variant in roster_char_cards.values():
			(btn as Button).custom_minimum_size.y = 86.0
		for btn: Variant in _options.roster_stage_btns.values() + _options.roster_fmt_btns.values() + _options.roster_bo_btns.values() + roster_diff_btns.values() + _slot_panel.rule_buttons:
			(btn as Button).custom_minimum_size.y = 22.0
		for btn: Button in _action_buttons:
			btn.custom_minimum_size.y = 38.0
		roster_diff_hint.add_theme_font_size_override("font_size", 11)
		_options.roster_stage_desc_label.add_theme_font_size_override("font_size", 10)
		_setup_compact_slot_toggle()

	refresh_enemy_cards()
	refresh_diff_btns()
	refresh_slot_cards()
	_slot_panel.bind_config_signal(true)
	page_roster.visibility_changed.connect(_on_roster_visibility_changed)
	page_roster.tree_entered.connect(_on_roster_tree_entered)
	page_roster.tree_exited.connect(_on_roster_tree_exited)
	_reset_scroll_top()
	_reset_scroll_top.call_deferred()

func _setup_compact_slot_toggle() -> void:
	slot_cards_list.visible = false
	_slot_toggle_btn = Button.new()
	_slot_toggle_btn.text = "▸ 展开"
	_slot_toggle_btn.custom_minimum_size = Vector2(56, 22)
	_slot_toggle_btn.add_theme_font_size_override("font_size", 11)
	_slot_toggle_btn.add_theme_color_override("font_color", Color("#ffdf98"))
	MenuStyle.style_button(_slot_toggle_btn, Color("#1a2236"), Color("#2a3754"), Color("#6d87b8"), Color("#ffda80"), 6)
	_slot_toggle_btn.pressed.connect(_toggle_slot_cards)
	var header: Control = slot_cards_title.get_parent() as Control
	header.add_child(_slot_toggle_btn)
	header.move_child(_slot_toggle_btn, 1)

func _toggle_slot_cards() -> void:
	AudioManager.play("ui_click", -2.0)
	slot_cards_list.visible = not slot_cards_list.visible
	_slot_toggle_btn.text = "▾ 收起" if slot_cards_list.visible else "▸ 展开"
	_sync_focus_navigation()

func _fit_page() -> void:
	if is_instance_valid(page_roster): fit_setup_page(page_roster)
func _reset_scroll_top() -> void:
	if is_instance_valid(_roster_scroll): _roster_scroll.scroll_vertical = 0
func _on_skill_clip_requested(clip_name: String) -> void: clip_requested.emit(clip_name)
func _on_slot_preview_requested(char_id: String) -> void: preview_requested.emit(char_id)
func _on_slot_config_changed_emit() -> void: config_changed.emit()
func _on_format_changed() -> void: refresh_slot_cards()

func _select_fighter(cid: String) -> void:
	AudioManager.play("ui_click")
	if GameState.local_char_id != cid:
		NetworkManager.send_char_choice(cid)
	# 重复选中仍可重播致意动作。
	preview_requested.emit(cid)

func _select_opponent(cid: String) -> void:
	if GameState.remote_char_id == cid:
		return
	AudioManager.play("ui_click", -2.0)
	GameState.remote_char_id = cid
	refresh_enemy_cards()

func _build_difficulty(vb: VBoxContainer, compact: bool) -> void:
	roster_diff_row = RosterControls.make_difficulty_row()
	for i: int in range(ROSTER_DIFF_NAMES.size()):
		var tip: String = "%d / %d · %s" % [i + 1, ROSTER_DIFF_NAMES.size(), ROSTER_DIFF_DESCS[i]]
		var button: Button = RosterControls.make_difficulty_button(
			ROSTER_DIFF_NAMES[i], tip, difficulty_color(i), compact, _focus_frame
		)
		button.pressed.connect(_select_difficulty.bind(i))
		roster_diff_row.add_child(button)
		roster_diff_btns[i] = button
	reset_habits = Button.new()
	reset_habits.text = "清空学习档案"
	reset_habits.add_theme_font_size_override("font_size", 11)
	reset_habits.visible = GameState.ai_difficulty == 6
	reset_habits.pressed.connect(_reset_habits)
	roster_diff_row.add_child(reset_habits)
	vb.add_child(roster_diff_row)
	roster_diff_hint = RosterControls.make_difficulty_hint()
	vb.add_child(roster_diff_hint)

func _select_difficulty(level: int) -> void:
	if GameState.ai_difficulty == level:
		return
	AudioManager.play("ui_click", -2.0)
	GameState.ai_difficulty = level
	refresh_diff_btns()

func _reset_habits() -> void:
	var err: Error = PlayerHabitTracker.reset_profile()
	if err == OK:
		_refresh_difficulty_hint(GameState.ai_difficulty)
	else:
		roster_diff_hint.text = "清空学习档案失败 · " + error_string(err)
		roster_diff_hint.tooltip_text = roster_diff_hint.text

func teardown() -> void: _slot_panel.bind_config_signal(false)
func _on_roster_tree_entered() -> void: _slot_panel.bind_config_signal(true)
func _on_roster_tree_exited() -> void: _slot_panel.bind_config_signal(false)

func _on_slot_config_changed(slot: int) -> void:
	if not is_instance_valid(page_roster):
		return
	refresh_slot_cards(slot)
	if slot == 0 or slot < 0:
		_options.refresh_domain_scale_btns()
		refresh_roster_cards()
	if slot == 1 or slot < 0:
		refresh_enemy_cards()

func refresh_slot_cards(changed_slot: int = -1) -> void: _slot_panel.refresh_slot_cards(roster_mode, changed_slot)

func _open_keybinds() -> void:
	AudioManager.play("ui_click")
	keybinds_requested.emit()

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
	RosterControls.refresh_fighters(roster_char_cards, current, _shown_fighter)
	_shown_fighter = current

func refresh_enemy_cards() -> void:
	var current: String = GameState.remote_char_id
	if current == _shown_opponent or roster_enemy_cards.is_empty():
		return
	RosterControls.refresh_opponents(roster_enemy_cards, current, _shown_opponent)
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
	RosterControls.style_difficulty(roster_diff_btns[level] as Button, difficulty_color(level), selected)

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
