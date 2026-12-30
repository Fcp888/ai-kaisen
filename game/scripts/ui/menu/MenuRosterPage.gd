extends RefCounted
## 单人和训练共用选人页。负责阵容、招式、难度和开局规则，跨页更新由信号通知主菜单。

signal preview_requested(char_id: String)
signal clip_requested(clip_name: String)
signal keybinds_requested
signal config_changed
signal launch_requested

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuMatchOptions = preload("res://scripts/ui/menu/MenuMatchOptions.gd")
const MenuHistoryModal = preload("res://scripts/ui/menu/MenuHistoryModal.gd")
const SingleSlotCard = preload("res://scripts/ui/menu/SingleSlotCard.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")

const ROSTER_DIFF_NAMES: Array[String] = ["新手", "标准", "困难", "炼狱", "宗师", "魔王", "镜影"]
# 与联机大厅共用七档配色。档名始终保留，不靠颜色辨认难度。
const DIFFICULTY_COLORS := [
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

# 长说明保留在悬停提示中，卡片只显示主要效果。
const SKILL_LABELS := {"attack": "普攻", "Q": "技能1", "E": "技能2", "R": "技能3", "F": "领域"}
const SKILL_TAGS := {
	"封禁制裁": "击飞并沉默 1.28 秒",
	"拒绝请求": "扇形击退并短暂沉默",
	"紫星连射": "连续发射 5 颗四角星",
	"超新星群": "7 颗四角星齐射",
}

## 选中标记单独绘制，不与 MenuStyle 的悬停缩放、边框补间争用属性。
class SelectionMark extends Control:
	const SETTLE := 0.24
	var ink: Color
	var selected := false
	var remaining := 0.0
	var small := false

	func _init(tint: Color, mini: bool) -> void:
		name = "SelectionMark"
		ink = tint
		small = mini
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		set_process(false)

	func _ready() -> void:
		set_process(remaining > 0.0)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
			remaining = 0.0
			set_process(false)

	func select(active: bool) -> void:
		if active == selected:
			return
		selected = active
		remaining = SETTLE if selected and is_visible_in_tree() else 0.0
		set_process(remaining > 0.0)
		queue_redraw()

	func _process(delta: float) -> void:
		remaining = maxf(0.0, remaining - delta)
		if remaining == 0.0:
			set_process(false)
		queue_redraw()

	func _draw() -> void:
		if not selected:
			return
		var t := remaining / SETTLE
		var r := (6.5 if small else 9.0) * (1.0 + 0.20 * t * t)
		var center := Vector2(size.x - r - 5.0, r + 5.0)
		if t > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color(ink, 0.18 * t * t))
		draw_circle(center, r + 1.5, Color("#0A1020"), true, -1.0, true)
		draw_circle(center, r, ink.lightened(0.2), true, -1.0, true)
		draw_polyline(PackedVector2Array([
			center + Vector2(-0.56, -0.02) * r, center + Vector2(-0.16, 0.38) * r,
			center + Vector2(0.56, -0.36) * r,
		]), Color("#0A1020"), 2.0, true)

var _options: MenuMatchOptions
var roster_mode: GameState.GameMode = GameState.GameMode.VS_AI
var page_roster: Control = null
var roster_mode_cta: Button = null
var roster_char_cards: Dictionary = {}
var roster_enemy_cards: Dictionary = {}
var roster_diff_btns: Dictionary = {}
var roster_diff_row: Control = null
var reset_habits: Button
var roster_diff_hint: Label = null
var roster_bo_row: HBoxContainer
var roster_hero_name: Label = null
var roster_hero_tag: Label = null
var _mechanic_badge: Label
var roster_hero_record: Label = null
var roster_hp_bar: ProgressBar = null
var roster_spd_bar: ProgressBar = null
var roster_hp_val: Label = null
var roster_spd_val: Label = null
var roster_skill_tabs: Dictionary = {}
var roster_skill_slot: String = "F"
var roster_skill_rows: Dictionary = {}
var _shown_fighter := ""
var _shown_opponent := ""
var _shown_difficulty := -1
var _shown_stats := ""
var _skill_fighter := ""
var _shown_skill := ""
var _skill_bindings := {}
var _roll_buttons: Array[Button] = []
var _rule_buttons: Array[Button] = []
var _action_buttons: Array[Button] = []
var slot_cards_section: VBoxContainer = null
var slot_cards_title: Label = null
var slot_reset_all_btn: Button = null
var slot_cards_list: VBoxContainer = null
var slot_cards: Array[SingleSlotCard] = []
var _focus_layout := Vector3i(-1, -1, -1)
var _focus_slots_key: String = ""
var _focus_frame: StyleBoxFlat

func _init(options: MenuMatchOptions) -> void:
	_options = options

static func difficulty_color(level: int) -> Color:
	return DIFFICULTY_COLORS[clampi(level, 0, DIFFICULTY_COLORS.size() - 1)]

## 两页共用安全区父节点。改变窗口尺寸时保留右侧转台的拖动空间。
static func fit_setup_page(page: Control) -> void:
	var safe := page.get_parent_control().size
	page.offset_right = 44.0 + clampf(roundf(safe.x * 0.48), 576.0, 680.0)
	page.offset_top = 74.0 if safe.y < 777.0 else 80.0
	page.offset_bottom = -20.0 if safe.y < 777.0 else -28.0

func build(root: Control, input_capsule: Button) -> void:
	if is_instance_valid(page_roster):
		return
	# 标准布局最小高度 669，加上顶部 80 和底部 28。
	var compact := root.get_viewport().get_visible_rect().size.y < 777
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

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 16)
	mg.add_theme_constant_override("margin_right", 16)
	mg.add_theme_constant_override("margin_top", 8 if compact else 12)
	mg.add_theme_constant_override("margin_bottom", 8 if compact else 12)
	page_roster.add_child(mg)

	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 6)
	mg.add_child(stack)
	var roster_scroll := ScrollContainer.new()
	roster_scroll.follow_focus = true
	roster_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	roster_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	roster_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stack.add_child(roster_scroll)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 2 if compact else 4)
	roster_scroll.add_child(vb)

	_build_fighters(vb, compact)
	_build_stats(vb, compact)
	_build_skills(vb, compact)
	_build_opponents(vb)
	_build_difficulty(vb, compact)
	_build_stages(vb, compact)
	_build_format_rules(vb, compact)
	_build_slot_cards(vb, compact)
	_build_actions(stack, input_capsule)

	refresh_enemy_cards()
	refresh_diff_btns()
	refresh_slot_cards()
	_bind_slot_config_signal(true)
	page_roster.visibility_changed.connect(_on_roster_visibility_changed)
	page_roster.tree_entered.connect(_on_roster_tree_entered)
	page_roster.tree_exited.connect(_on_roster_tree_exited)

func _fit_page() -> void:
	if is_instance_valid(page_roster):
		fit_setup_page(page_roster)

func _build_fighters(vb: VBoxContainer, compact: bool) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	var sec1 := Label.new()
	sec1.text = "选择出战角色"
	sec1.add_theme_font_size_override("font_size", 14)
	sec1.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	sec1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(sec1)
	for pair in [true, false]:
		var roll := Button.new()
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
	var crow := HBoxContainer.new()
	crow.add_theme_constant_override("separation", 10)
	for cid in GameState.CHAR_ORDER:
		var card := MenuStyle.portrait_card(cid, 112, 94 if compact else 110, true, func():
			AudioManager.play("ui_click")
			if GameState.local_char_id != cid:
				NetworkManager.send_char_choice(cid)
			# 重复选中仍可重播致意动作。
			preview_requested.emit(cid)
		)
		var info := GameState.get_char(cid)
		var accent: Color = info["accent"]
		var role := MenuStyle.fighter_playstyle(info)
		card.tooltip_text = "%s · %s\n%s" % [info["name"], role, info["domain"]["effect_tag"]]
		var tag := MenuStyle.make_label(card, role.get_slice(" · ", 0), 11, accent.lightened(0.44))
		tag.name = "RoleBadge"
		tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tag.position = Vector2(6, 6)
		tag.add_theme_stylebox_override("normal", _badge_frame(accent))
		card.add_theme_stylebox_override("focus", _focus_frame)
		card.add_child(SelectionMark.new(accent, false))
		crow.add_child(card)
		roster_char_cards[cid] = card
	vb.add_child(crow)

static func _badge_frame(ink: Color) -> StyleBoxFlat:
	var frame := MenuStyle.style_box(Color("#091123F2"), Color(ink, 0.72), 1, 6)
	frame.content_margin_left = 5
	frame.content_margin_right = 5
	return frame

func _build_stats(vb: VBoxContainer, compact: bool) -> void:
	# 当前角色数据条
	var info_panel := PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.07, 0.10, 0.19, 0.76), Color(0.32, 0.48, 0.72, 0.38), 1, 8))
	var img := MarginContainer.new()
	img.add_theme_constant_override("margin_left", 14); img.add_theme_constant_override("margin_right", 14)
	img.add_theme_constant_override("margin_top", 5 if compact else 8)
	img.add_theme_constant_override("margin_bottom", 5 if compact else 8)
	info_panel.add_child(img)
	var ivb := VBoxContainer.new()
	ivb.add_theme_constant_override("separation", 4 if compact else 5)
	img.add_child(ivb)

	var name_r := HBoxContainer.new()
	name_r.add_theme_constant_override("separation", 7)
	roster_hero_name = Label.new()
	roster_hero_name.add_theme_font_size_override("font_size", 19)
	roster_hero_name.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	roster_hero_name.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_r.add_child(roster_hero_name)
	roster_hero_tag = Label.new()
	roster_hero_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_hero_tag.mouse_filter = Control.MOUSE_FILTER_PASS
	roster_hero_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	roster_hero_tag.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	roster_hero_tag.add_theme_font_size_override("font_size", 12 if compact else 13)
	roster_hero_tag.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
	name_r.add_child(roster_hero_tag)
	_mechanic_badge = MenuStyle.make_label(name_r, "", 11, Color.WHITE)
	_mechanic_badge.name = "MechanicBadge"
	_mechanic_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	_mechanic_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	roster_hero_record = Label.new()
	var pill := MenuStyle.style_box(Color("#30291f"), Color("#80683e"), 1, 10)
	pill.content_margin_left = 8
	pill.content_margin_right = 8
	roster_hero_record.add_theme_stylebox_override("normal", pill)
	roster_hero_record.add_theme_font_size_override("font_size", 11)
	roster_hero_record.add_theme_color_override("font_color", Color("#e1c486"))
	roster_hero_record.mouse_filter = Control.MOUSE_FILTER_PASS
	roster_hero_record.tooltip_text = "统计最近 %d 场记录中该角色的出战表现，平局计入场次。" % HistoryStore.LIMIT
	name_r.add_child(roster_hero_record)
	ivb.add_child(name_r)

	var stats_r := HBoxContainer.new()
	stats_r.add_theme_constant_override("separation", 18)
	var hp_pair := MenuStyle.stat_bar("生命", Color(0.28, 0.84, 1.0))
	roster_hp_bar = hp_pair["bar"]; roster_hp_val = hp_pair["val"]
	var sp_pair := MenuStyle.stat_bar("机动", Color(0.96, 0.78, 0.34))
	roster_spd_bar = sp_pair["bar"]; roster_spd_val = sp_pair["val"]
	stats_r.add_child(hp_pair["box"]); stats_r.add_child(sp_pair["box"])
	ivb.add_child(stats_r)
	vb.add_child(info_panel)

func _build_skills(vb: VBoxContainer, compact: bool) -> void:
	# 交互式技能栏（点击可预览说明 + 联动右侧角色动作演示！）
	var s_hdr := Label.new()
	s_hdr.text = "技能与键位    ·    选择技能预览动作"
	s_hdr.add_theme_font_size_override("font_size", 13)
	s_hdr.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(s_hdr)

	var card := VBoxContainer.new()
	card.add_theme_constant_override("separation", 2)
	vb.add_child(card)
	for slot in ["attack", "Q", "E", "R", "F"]:
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		if slot == "attack":
			card.add_child(row)
		else:
			var tb := Button.new()
			tb.custom_minimum_size.y = 20 if compact else 24
			var sl: String = slot
			tb.pressed.connect(func():
				AudioManager.play("ui_click", -2.0)
				if roster_skill_slot != sl:
					roster_skill_slot = sl
					refresh_roster_skills()
				clip_requested.emit("Domain_Pose" if sl == "F" else "Skill_" + sl)
			)
			card.add_child(tb)
			tb.add_child(row)
			row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			roster_skill_tabs[slot] = tb
		var cells: Array[Label] = []
		for width in [106, 74, 0, 124]:
			var cell := Label.new()
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.custom_minimum_size.x = width
			cell.add_theme_font_size_override("font_size", 12 if compact else 13)
			if width == 106:
				cell.add_theme_color_override("font_color", Color("#ACDBFF"))
			elif width == 124:
				cell.add_theme_color_override("font_color", Color("#CEE5FF"))
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			if width == 0:
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.add_child(cell)
			cells.append(cell)
		roster_skill_rows[slot] = cells

func _build_opponents(vb: VBoxContainer) -> void:
	# 对手头像小卡选择器
	var e_hdr := Label.new()
	e_hdr.text = "选择对手"
	e_hdr.add_theme_font_size_override("font_size", 13)
	e_hdr.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(e_hdr)

	var erow := HBoxContainer.new()
	erow.add_theme_constant_override("separation", 8)
	for cid in GameState.CHAR_ORDER:
		var ec := MenuStyle.mini_avatar(cid, func():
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
	var d_lbl := Label.new()
	d_lbl.text = "AI 难度："
	d_lbl.add_theme_font_size_override("font_size", 12)
	d_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	roster_diff_row.add_child(d_lbl)
	for i in range(ROSTER_DIFF_NAMES.size()):
		var db := Button.new()
		db.text = ROSTER_DIFF_NAMES[i]
		db.custom_minimum_size = Vector2(0, 26 if compact else 28)
		db.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		db.add_theme_font_size_override("font_size", 12)
		db.tooltip_text = "%d / %d · %s" % [i + 1, ROSTER_DIFF_NAMES.size(), ROSTER_DIFF_DESCS[i]]
		var ink := difficulty_color(i)
		MenuStyle.style_button(db, Color("#10182C"), ink.darkened(0.61), Color(ink, 0.35), ink.lightened(0.24), 14)
		db.add_theme_stylebox_override("focus", _focus_frame)
		db.add_theme_color_override("font_color", ink)
		var di: int = i
		db.pressed.connect(func():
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
	reset_habits.pressed.connect(func():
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

func _build_stages(vb: VBoxContainer, compact: bool) -> void:
	# 场地与赛制选择
	var stage_row := HBoxContainer.new()
	stage_row.add_theme_constant_override("separation", 4)
	var st_lbl := Label.new()
	st_lbl.text = "场地："
	st_lbl.add_theme_font_size_override("font_size", 13)
	st_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	stage_row.add_child(st_lbl)
	for sid in GameState.get_stage_order():
		var sb := MenuStyle.stage_button(sid, 28 if compact else 32)
		var s_id: String = sid
		sb.pressed.connect(func():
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

func _build_format_rules(vb: VBoxContainer, compact: bool) -> void:
	var fmt_row := HBoxContainer.new()
	fmt_row.add_theme_constant_override("separation", 6)
	var fm_lbl := Label.new()
	fm_lbl.text = "模式："
	fm_lbl.add_theme_font_size_override("font_size", 13)
	fm_lbl.add_theme_color_override("font_color", Color(0.85, 0.90, 0.96))
	fmt_row.add_child(fm_lbl)
	for pair in MenuMatchOptions.FORMATS:
		var fb := Button.new()
		fb.text = str(pair[1])
		fb.custom_minimum_size = Vector2(0, 28 if compact else 32)
		fb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		fb.add_theme_font_size_override("font_size", 12)
		var fid: int = int(pair[0])
		fb.pressed.connect(func():
			if GameState.match_format == fid:
				return
			AudioManager.play("ui_click", -2.0)
			GameState.match_format = fid as GameState.MatchFormat
			NetworkManager.set_match_config(GameState.selected_stage_id, fid)
			refresh_slot_cards()
			config_changed.emit()
		)
		fmt_row.add_child(fb)
		_options.roster_fmt_btns[fid] = fb
	roster_bo_row = HBoxContainer.new()
	roster_bo_row.add_theme_constant_override("separation", 4)
	var bo_label := fm_lbl.duplicate() as Label
	bo_label.text = "赛制："
	roster_bo_row.add_child(bo_label)
	for bo in [1, 3]:
		var option := Button.new()
		option.text = "一局决胜" if bo == 1 else "三局两胜"
		option.custom_minimum_size = Vector2(0, 28 if compact else 32)
		option.add_theme_font_size_override("font_size", 12)
		option.pressed.connect(func():
			if GameState.match_rounds_to_win == (2 if bo == 3 else 1):
				return
			AudioManager.play("ui_click", -2.0)
			GameState.set_best_of(bo)
			config_changed.emit()
		)
		roster_bo_row.add_child(option)
		_options.roster_bo_btns[bo] = option
	fmt_row.add_child(roster_bo_row)
	vb.add_child(fmt_row)

	var domain_scale_row := _options.build_domain_scale_switches(26 if compact else 28)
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
		_rule_buttons.append(button)
		var value := int(button.get_meta("mode_value"))
		var domain := button in _options.domain_mode_btns
		var setter := _options.set_domain_barrier_mode if domain else _options.set_arena_scale_mode
		var apply := setter.bind(value)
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

func _build_slot_cards(vb: VBoxContainer, compact: bool) -> void:
	slot_cards_section = VBoxContainer.new()
	slot_cards_section.name = "SingleSlotCardsSection"
	slot_cards_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_cards_section.add_theme_constant_override("separation", 3 if compact else 4)
	vb.add_child(slot_cards_section)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	slot_cards_section.add_child(header)

	slot_cards_title = Label.new()
	slot_cards_title.name = "SingleSlotCardsTitle"
	slot_cards_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot_cards_title.add_theme_font_size_override("font_size", 13)
	slot_cards_title.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	header.add_child(slot_cards_title)

	slot_reset_all_btn = Button.new()
	slot_reset_all_btn.name = "ResetAllSlotsBtn"
	slot_reset_all_btn.text = "重置全部 AI"
	slot_reset_all_btn.custom_minimum_size = Vector2(78, 22)
	slot_reset_all_btn.add_theme_font_size_override("font_size", 11)
	slot_reset_all_btn.add_theme_color_override("font_color", Color("#ffdf98"))
	slot_reset_all_btn.tooltip_text = "将所有 AI 槽位恢复默认角色，并重新跟随全局难度与领域设置"
	slot_reset_all_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	MenuStyle.style_button(slot_reset_all_btn, Color("#241f1c"), Color("#443421"), Color("#907043"), Color("#ffda80"), 8)
	slot_reset_all_btn.add_theme_stylebox_override("focus", _focus_frame)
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
		var card: SingleSlotCard = SingleSlotCard.new(slot, compact, _focus_frame)
		card.slot_char_selected.connect(_on_slot_card_char_selected)
		card.slot_difficulty_selected.connect(_on_slot_card_diff_selected)
		card.slot_barrier_toggled.connect(_on_slot_card_barrier_toggled)
		card.slot_reset_requested.connect(_on_slot_card_reset_requested)
		slot_cards_list.add_child(card)
		slot_cards.append(card)

func teardown() -> void:
	_bind_slot_config_signal(false)

func _bind_slot_config_signal(enabled: bool) -> void:
	var connected: bool = GameState.slot_config_changed.is_connected(_on_slot_config_changed)
	if enabled and not connected:
		GameState.slot_config_changed.connect(_on_slot_config_changed)
	elif not enabled and connected:
		GameState.slot_config_changed.disconnect(_on_slot_config_changed)

func _on_roster_tree_entered() -> void:
	_bind_slot_config_signal(true)

func _on_roster_tree_exited() -> void:
	_bind_slot_config_signal(false)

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
	if not is_instance_valid(page_roster):
		return
	refresh_slot_cards(slot)
	if slot == 0 or slot < 0:
		_options.refresh_domain_scale_btns()
		refresh_roster_cards()
	if slot == 1 or slot < 0:
		refresh_enemy_cards()

func refresh_slot_cards(changed_slot: int = -1) -> void:
	if slot_cards.is_empty():
		return
	var expected: int = GameState.get_expected_fighter_count()
	var fmt: GameState.MatchFormat = GameState.match_format
	var is_tr: bool = (roster_mode == GameState.GameMode.TRAINING)
	if is_instance_valid(slot_cards_title):
		slot_cards_title.text = "参战槽位配置（%d人 · 独立选角 / 强度 / 领域）" % expected
	var any_ai_custom: bool = false
	for i: int in range(slot_cards.size()):
		var card: SingleSlotCard = slot_cards[i]
		if not is_instance_valid(card):
			continue
		var active: bool = i < expected
		if not active and card.visible:
			_move_row_focus(card, _options.roster_fmt_btns.get(GameState.match_format))
		card.visible = active
		if active:
			if changed_slot < 0 or changed_slot == i:
				card.refresh(fmt, is_tr)
			if i > 0 and (GameState.is_slot_char_customized(i) or GameState.is_slot_ai_difficulty_customized(i) or GameState.is_slot_barrier_customized(i)):
				any_ai_custom = true
	if is_instance_valid(slot_reset_all_btn):
		if not any_ai_custom and slot_reset_all_btn.has_focus():
			_move_row_focus(slot_reset_all_btn, slot_cards[0].char_option)
		slot_reset_all_btn.visible = any_ai_custom
	_sync_focus_navigation()

func _build_actions(vb: VBoxContainer, input_capsule: Button) -> void:
	# 底部主行动按钮
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	roster_mode_cta = Button.new()
	roster_mode_cta.custom_minimum_size = Vector2(0, 44)
	roster_mode_cta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	roster_mode_cta.add_theme_font_size_override("font_size", 18)
	roster_mode_cta.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
	MenuStyle.style_button(roster_mode_cta, Color(0.95, 0.78, 0.32, 0.96), Color(1.0, 0.88, 0.48, 1.0), Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.98, 0.85, 1.0), 8)
	roster_mode_cta.pressed.connect(start_roster_match)
	act_row.add_child(roster_mode_cta)
	var kb_btn := Button.new()
	kb_btn.text = "键位"
	kb_btn.custom_minimum_size = Vector2(88, 44)
	kb_btn.add_theme_font_size_override("font_size", 15)
	MenuStyle.style_button(kb_btn, Color(0.09, 0.12, 0.22, 0.90), Color(0.16, 0.22, 0.36, 0.96), Color(0.45, 0.62, 0.90, 0.55), Color(0.70, 0.86, 1.0, 0.95), 8)
	kb_btn.pressed.connect(func():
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
	_focus_selected.call_deferred()

func _focus_selected() -> void:
	if not is_instance_valid(page_roster) or not page_roster.is_visible_in_tree() or MenuStyle.is_touch_input_active():
		return
	if page_roster.get_viewport().gui_get_focus_owner() == null and roster_char_cards.has(GameState.local_char_id):
		roster_char_cards[GameState.local_char_id].grab_focus()

func _sync_focus_navigation() -> void:
	if _action_buttons.is_empty():
		return
	var layout := Vector3i(int(roster_diff_row.visible), int(roster_diff_row.visible and reset_habits.visible), int(roster_bo_row.visible))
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
	var rows: Array = [_roll_buttons, roster_char_cards.values()]
	for tab in roster_skill_tabs.values():
		rows.append([tab])
	rows.append(roster_enemy_cards.values())
	if layout.x:
		var levels := roster_diff_btns.values()
		if layout.y:
			levels.append(reset_habits)
		rows.append(levels)
	rows.append(_options.roster_stage_btns.values())
	var formats := _options.roster_fmt_btns.values()
	if layout.z:
		formats.append_array(_options.roster_bo_btns.values())
	rows.append(formats)
	rows.append(_rule_buttons)
	for srow in slot_rows:
		rows.append(srow)
	rows.append(_action_buttons)
	for i in rows.size():
		var row: Array = rows[i]
		for col in row.size():
			var button: Button = row[col]
			button.focus_mode = Control.FOCUS_ALL
			button.focus_neighbor_left = button.get_path_to(row[maxi(0, col - 1)])
			button.focus_neighbor_right = button.get_path_to(row[mini(row.size() - 1, col + 1)])
			if i > 0:
				button.focus_neighbor_top = _vertical_neighbor(button, col, row.size(), rows[i - 1])
			if i + 1 < rows.size():
				button.focus_neighbor_bottom = _vertical_neighbor(button, col, row.size(), rows[i + 1])

func _vertical_neighbor(button: Button, column: int, width: int, targets: Array) -> NodePath:
	var index := mini(targets.size() - 1, floori((column + 0.5) * targets.size() / width))
	return button.get_path_to(targets[index])

func pick_other(ids: Array, current: String) -> String:
	var choices: Array = ids.duplicate()
	choices.erase(current)
	return current if choices.is_empty() else choices.pick_random()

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
	refresh_slot_cards()
	if not is_instance_valid(roster_bo_row):
		return
	var show_bo := roster_mode != GameState.GameMode.TRAINING and GameState.match_format != GameState.MatchFormat.FFA_4P
	if roster_bo_row.visible == show_bo:
		return
	if not show_bo:
		_move_row_focus(roster_bo_row, _options.roster_fmt_btns.get(GameState.match_format))
	roster_bo_row.visible = show_bo
	_sync_focus_navigation()

func _move_row_focus(row: Control, fallback: Button) -> void:
	if not row.is_visible_in_tree() or not is_instance_valid(fallback):
		return
	var focused := row.get_viewport().gui_get_focus_owner()
	if focused != null and row.is_ancestor_of(focused):
		fallback.grab_focus()

func refresh_roster_mode_ui() -> void:
	var is_tr := roster_mode == GameState.GameMode.TRAINING
	if roster_diff_row and roster_diff_row.visible == is_tr:
		if is_tr:
			_move_row_focus(roster_diff_row, roster_enemy_cards.get(GameState.remote_char_id))
		roster_diff_row.visible = not is_tr
	if roster_diff_hint:
		roster_diff_hint.visible = not is_tr
	if roster_mode_cta:
		roster_mode_cta.text = "进入训练场（无限蓝）" if is_tr else "进入角斗场开打"
	refresh_bo_visibility()
	refresh_slot_cards()
	_sync_focus_navigation()

func refresh_roster_cards() -> void:
	var current := GameState.local_char_id
	if current == _shown_fighter or roster_char_cards.is_empty():
		return
	for cid in roster_char_cards:
		if not _shown_fighter.is_empty() and cid != current and cid != _shown_fighter:
			continue
		var btn: Button = roster_char_cards[cid]
		var info := GameState.get_char(cid)
		var sel: bool = (cid == current)
		var mark := btn.get_node("SelectionMark") as SelectionMark
		mark.select(sel)
		var line := btn.get_node("AccentLine") as ColorRect
		line.modulate.a = 1.0 if sel else 0.36
		var st := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = info["accent"] if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(3 if sel else 1)
	_shown_fighter = current

func refresh_enemy_cards() -> void:
	var current := GameState.remote_char_id
	if current == _shown_opponent or roster_enemy_cards.is_empty():
		return
	for cid in roster_enemy_cards:
		if not _shown_opponent.is_empty() and cid != current and cid != _shown_opponent:
			continue
		var btn: Button = roster_enemy_cards[cid]
		var sel: bool = (cid == current)
		var mark := btn.get_node("SelectionMark") as SelectionMark
		mark.select(sel)
		var st := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if st:
			st.border_color = Color(1.0, 0.42, 0.42, 0.98) if sel else Color(0.32, 0.40, 0.56, 0.50)
			st.set_border_width_all(2 if sel else 1)
			st.bg_color = Color(0.24, 0.08, 0.10, 0.92) if sel else Color(0.08, 0.10, 0.19, 0.88)
	_shown_opponent = current

func refresh_diff_btns() -> void:
	var level := clampi(GameState.ai_difficulty, 0, ROSTER_DIFF_NAMES.size() - 1)
	if roster_diff_btns.is_empty() or level == _shown_difficulty:
		return
	if _shown_difficulty >= 0:
		_style_difficulty(_shown_difficulty, false)
	_style_difficulty(level, true)
	_shown_difficulty = level
	if reset_habits.has_focus() and level != 6:
		roster_diff_btns[level].grab_focus()
	reset_habits.visible = level == 6
	_refresh_difficulty_hint(level)
	_sync_focus_navigation()

func _style_difficulty(level: int, selected: bool) -> void:
	var button: Button = roster_diff_btns[level]
	var ink := difficulty_color(level)
	var normal := button.get_theme_stylebox("normal") as StyleBoxFlat
	normal.bg_color = ink.darkened(0.71) if selected else Color("#10182C")
	normal.border_color = ink if selected else Color(ink, 0.35)
	normal.set_border_width_all(2 if selected else 1)
	button.add_theme_color_override("font_color", ink.lightened(0.4) if selected else ink)

func _refresh_difficulty_hint(level: int) -> void:
	var hint := ROSTER_DIFF_DESCS[level]
	var tint := Color(0.74, 0.84, 0.96)
	if level == 6:
		hint = "%s\n%s" % [PlayerHabitTracker.get_summary_text(), PlayerHabitTracker.get_counter_tip()]
		tint = Color(0.66, 0.92, 1.0)
	elif level == 5:
		tint = Color(1.0, 0.78, 0.54)
	roster_diff_hint.text = hint
	roster_diff_hint.tooltip_text = hint
	roster_diff_hint.add_theme_color_override("font_color", tint)

func refresh_roster_info() -> void:
	if roster_hero_name == null:
		return
	if _shown_stats != GameState.local_char_id:
		_shown_stats = GameState.local_char_id
		_refresh_hero_stats(GameState.get_char(_shown_stats))
	# 历史清空也会请求刷新，即使人物没变也要更新战绩。
	var played := 0
	var wins := 0
	for entry in HistoryStore.load_entries():
		if MenuHistoryModal.history_char_id(entry.player_char, "") == GameState.local_char_id:
			played += 1
			wins += int(entry.result == "胜")
	roster_hero_record.text = "战绩 %d 场 · 胜率 %d%%" % [played, roundi(100.0 * wins / played)] if played else "暂未出战"

func _refresh_hero_stats(info: Dictionary) -> void:
	roster_hero_name.text = str(info["name"])
	roster_hero_tag.text = MenuStyle.fighter_playstyle(info)
	roster_hero_tag.tooltip_text = str(info["tag"])
	var accent: Color = info["accent"]
	roster_hero_tag.add_theme_color_override("font_color", accent.lightened(0.42))
	var effect := str(info["domain"]["effect_tag"])
	_mechanic_badge.text = effect.get_slice(" · ", 1)
	_mechanic_badge.tooltip_text = str(info["skills"]["F"]["desc"])
	_mechanic_badge.add_theme_color_override("font_color", accent.lightened(0.50))
	_mechanic_badge.add_theme_stylebox_override("normal", _badge_frame(accent))
	var hp := float(info["max_hp"])
	var spd := float(info["move_speed"])
	roster_hp_bar.max_value = 1250.0; roster_hp_bar.value = hp
	roster_hp_val.text = str(int(hp))
	roster_spd_bar.max_value = 10.5; roster_spd_bar.value = spd
	roster_spd_val.text = "%.1f" % spd

func refresh_roster_skills() -> void:
	if roster_skill_rows.is_empty():
		return
	var current := GameState.local_char_id
	var changed := _skill_fighter != current
	var bindings := KeybindManager.current_bindings
	if not changed and _shown_skill == roster_skill_slot and _skill_bindings == bindings:
		return
	var info := GameState.get_char(current)
	var domain := GameState.get_domain(current)
	for sl: String in SKILL_LABELS:
		var action := "attack" if sl == "attack" else "skill_" + sl.to_lower()
		var cells: Array = roster_skill_rows[sl]
		var key_changed: bool = _skill_bindings.get(action) != bindings.get(action)
		if key_changed or _skill_fighter.is_empty():
			cells[0].text = "%s  %s" % [SKILL_LABELS[sl], _skill_shortcut(sl, action)]
		if changed:
			cells[1].add_theme_color_override("font_color", Color(1.0, 0.86, 0.54) if sl == "F" else info.accent.lightened(0.4))
		if sl == "attack":
			if _skill_fighter.is_empty():
				cells[1].text = "体术四连击"
				cells[2].text = "近身连续攻击"
				cells[3].text = "无独立 CD · 0 MP"
			continue
		var sd: Dictionary = info.skills[sl]
		var tb: Button = roster_skill_tabs[sl]
		if changed or key_changed:
			tb.tooltip_text = "%s  %s\n%s" % [sd.name, KeybindManager.format_action_full(action, 16), sd.desc]
		if changed:
			cells[1].text = domain.name if sl == "F" else sd.name
			if sl == "F":
				cells[2].text = "%s · %d MP" % [domain.effect_tag.get_slice(" · ", 1), sd.cost]
			else:
				cells[2].text = SKILL_TAGS.get(sd.name, str(sd.desc).get_slice("（", 0))
			var cost: String = "%d 能量" % sd.ult_req if sl == "F" else "%d MP" % sd.cost
			cells[3].text = "CD %.1fs · %s" % [sd.cd, cost]
		if changed or (_shown_skill != roster_skill_slot and (sl == _shown_skill or sl == roster_skill_slot)):
			_style_skill(tb, sl, info.accent, sl == roster_skill_slot)
	_skill_fighter = current
	_shown_skill = roster_skill_slot
	if _skill_bindings != bindings:
		_skill_bindings = bindings.duplicate(true)

func _skill_shortcut(sl: String, action: String) -> String:
	var keys := KeybindManager.format_action_compact(action, 16).split("/")
	var primary := "左键" if sl == "attack" else sl
	if primary in keys and keys[0].begins_with("小"):
		return primary + "/" + keys[0]
	return KeybindManager.format_action_compact(action, 2)

func _style_skill(tb: Button, sl: String, accent: Color, selected: bool) -> void:
	if selected:
		var col: Color = Color(0.95, 0.78, 0.34) if sl == "F" else accent
		MenuStyle.style_button(tb, Color(col.r * 0.25, col.g * 0.25, col.b * 0.25, 0.95), Color(col.r * 0.32, col.g * 0.32, col.b * 0.32, 1.0), col, col.lightened(0.25), 6)
		tb.add_theme_color_override("font_color", col.lightened(0.45))
	else:
		MenuStyle.style_button(tb, Color(0.07, 0.10, 0.19, 0.85), Color(0.13, 0.18, 0.30, 0.94), Color(0.30, 0.40, 0.56, 0.48), accent, 6)
		tb.add_theme_color_override("font_color", Color(0.84, 0.90, 0.98))
	tb.add_theme_stylebox_override("focus", _focus_frame)
