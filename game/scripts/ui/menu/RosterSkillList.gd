extends RefCounted
## 选人页角色数据条、交互式技能栏与选中标记绘制控件。

signal clip_requested(clip_name: String)

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")
const MenuHistoryModal = preload("res://scripts/ui/menu/MenuHistoryModal.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")

# 长说明保留在悬停提示中，卡片只显示主要效果。
const SKILL_LABELS: Dictionary = {"attack": "普攻", "Q": "技能1", "E": "技能2", "R": "技能3", "F": "领域"}
const SKILL_TAGS: Dictionary = {
	"封禁制裁": "击飞并沉默 1.28 秒",
	"拒绝请求": "扇形击退并短暂沉默",
	"紫星连射": "连续发射 5 颗四角星",
	"超新星群": "7 颗四角星齐射",
}

## 选中标记单独绘制，不与 MenuStyle 的悬停缩放、边框补间争用属性。
class SelectionMark extends Control:
	const SETTLE: float = 0.24
	var ink: Color
	var selected: bool = false
	var remaining: float = 0.0
	var small: bool = false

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
		var t: float = remaining / SETTLE
		var r: float = (6.5 if small else 9.0) * (1.0 + 0.20 * t * t)
		var center: Vector2 = Vector2(size.x - r - 5.0, r + 5.0)
		if t > 0.0:
			draw_rect(Rect2(Vector2.ZERO, size), Color(ink, 0.18 * t * t))
		draw_circle(center, r + 1.5, Color("#0A1020"), true, -1.0, true)
		draw_circle(center, r, ink.lightened(0.2), true, -1.0, true)
		draw_polyline(PackedVector2Array([
			center + Vector2(-0.56, -0.02) * r, center + Vector2(-0.16, 0.38) * r,
			center + Vector2(0.56, -0.36) * r,
		]), Color("#0A1020"), 2.0, true)

var hero_name: Label = null
var hero_tag: Label = null
var mechanic_badge: Label = null
var hero_record: Label = null
var hp_bar: ProgressBar = null
var spd_bar: ProgressBar = null
var hp_val: Label = null
var spd_val: Label = null
var skill_tabs: Dictionary = {}
var skill_slot: String = "F"
var skill_rows: Dictionary = {}

var _focus_frame: StyleBoxFlat = null
var _shown_stats: String = ""
var _skill_fighter: String = ""
var _shown_skill: String = ""
var _skill_bindings: Dictionary = {}

static func badge_frame(ink: Color) -> StyleBoxFlat:
	var frame: StyleBoxFlat = MenuStyle.style_box(Color("#091123F2"), Color(ink, 0.72), 1, 6)
	frame.content_margin_left = 5; frame.content_margin_right = 5
	return frame

func build_stats(vb: VBoxContainer, compact: bool) -> void:
	# 当前角色数据条
	var info_panel: PanelContainer = PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.07, 0.10, 0.19, 0.76), Color(0.32, 0.48, 0.72, 0.38), 1, 8))
	var img: MarginContainer = MarginContainer.new()
	img.add_theme_constant_override("margin_left", 14); img.add_theme_constant_override("margin_right", 14)
	img.add_theme_constant_override("margin_top", 3 if compact else 8); img.add_theme_constant_override("margin_bottom", 3 if compact else 8)
	info_panel.add_child(img)
	var ivb: VBoxContainer = VBoxContainer.new()
	ivb.add_theme_constant_override("separation", 2 if compact else 5)
	img.add_child(ivb)

	var name_r: HBoxContainer = HBoxContainer.new()
	name_r.add_theme_constant_override("separation", 7)
	hero_name = Label.new()
	hero_name.add_theme_font_size_override("font_size", 19)
	hero_name.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
	hero_name.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_r.add_child(hero_name)
	hero_tag = Label.new()
	hero_tag.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_tag.mouse_filter = Control.MOUSE_FILTER_PASS
	hero_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hero_tag.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hero_tag.add_theme_font_size_override("font_size", 12 if compact else 13)
	hero_tag.add_theme_color_override("font_color", Color(0.55, 0.88, 1.0))
	name_r.add_child(hero_tag)
	mechanic_badge = MenuStyle.make_label(name_r, "", 11, Color.WHITE)
	mechanic_badge.name = "MechanicBadge"
	mechanic_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	mechanic_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hero_record = Label.new()
	var pill: StyleBoxFlat = MenuStyle.style_box(Color("#30291f"), Color("#80683e"), 1, 10)
	pill.content_margin_left = 8; pill.content_margin_right = 8
	hero_record.add_theme_stylebox_override("normal", pill)
	hero_record.add_theme_font_size_override("font_size", 11)
	hero_record.add_theme_color_override("font_color", Color("#e1c486"))
	hero_record.mouse_filter = Control.MOUSE_FILTER_PASS
	hero_record.tooltip_text = "统计最近 %d 场记录中该角色的出战表现，平局计入场次。" % HistoryStore.LIMIT
	name_r.add_child(hero_record)
	ivb.add_child(name_r)

	var stats_r: HBoxContainer = HBoxContainer.new()
	stats_r.add_theme_constant_override("separation", 18)
	var hp_pair: Dictionary = MenuStyle.stat_bar("生命", Color(0.28, 0.84, 1.0))
	hp_bar = hp_pair["bar"] as ProgressBar
	hp_val = hp_pair["val"] as Label
	var sp_pair: Dictionary = MenuStyle.stat_bar("机动", Color(0.96, 0.78, 0.34))
	spd_bar = sp_pair["bar"] as ProgressBar
	spd_val = sp_pair["val"] as Label
	stats_r.add_child(hp_pair["box"] as Control)
	stats_r.add_child(sp_pair["box"] as Control)
	ivb.add_child(stats_r)
	vb.add_child(info_panel)

func build_skills(vb: VBoxContainer, compact: bool, focus_frame: StyleBoxFlat) -> void:
	_focus_frame = focus_frame
	# 交互式技能栏（点击可预览说明 + 联动右侧角色动作演示！）
	var s_hdr: Label = Label.new()
	s_hdr.text = "技能与键位    ·    选择技能预览动作"
	s_hdr.add_theme_font_size_override("font_size", 12 if compact else 13)
	s_hdr.add_theme_color_override("font_color", Color(0.98, 0.82, 0.44))
	vb.add_child(s_hdr)

	var card: VBoxContainer = VBoxContainer.new()
	card.add_theme_constant_override("separation", 1 if compact else 2)
	vb.add_child(card)
	for slot: String in ["attack", "Q", "E", "R", "F"]:
		var row: HBoxContainer = HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 6)
		if slot == "attack":
			card.add_child(row)
		else:
			var tb: Button = Button.new()
			tb.custom_minimum_size.y = 18 if compact else 24
			tb.add_theme_font_size_override("font_size", 11 if compact else 13)
			var sl: String = slot
			tb.pressed.connect(func() -> void:
				AudioManager.play("ui_click", -2.0)
				if skill_slot != sl:
					skill_slot = sl
					refresh_skills()
				clip_requested.emit("Domain_Pose" if sl == "F" else "Skill_" + sl)
			)
			card.add_child(tb)
			tb.add_child(row)
			row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			skill_tabs[slot] = tb
		var cells: Array[Label] = []
		for width: int in [106, 74, 0, 124]:
			var cell: Label = Label.new()
			cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
			cell.custom_minimum_size.x = width
			cell.add_theme_font_size_override("font_size", 11 if compact else 13)
			cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			if width == 106: cell.add_theme_color_override("font_color", Color("#ACDBFF"))
			elif width == 124: cell.add_theme_color_override("font_color", Color("#CEE5FF"))
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			cell.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			if width == 0:
				cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
			row.add_child(cell)
			cells.append(cell)
		skill_rows[slot] = cells

func refresh_info() -> void:
	if hero_name == null:
		return
	if _shown_stats != GameState.local_char_id:
		_shown_stats = GameState.local_char_id
		_refresh_hero_stats(GameState.get_char(_shown_stats))
	# 历史清空也会请求刷新，即使人物没变也要更新战绩。
	var played: int = 0
	var wins: int = 0
	for entry: Dictionary in HistoryStore.load_entries():
		if MenuHistoryModal.history_char_id(entry.player_char, "") == GameState.local_char_id:
			played += 1
			wins += int(entry.result == "胜")
	hero_record.text = "战绩 %d 场 · 胜率 %d%%" % [played, roundi(100.0 * wins / played)] if played else "暂未出战"

func _refresh_hero_stats(info: Dictionary) -> void:
	hero_name.text = str(info["name"])
	hero_tag.text = MenuStyle.fighter_playstyle(info)
	hero_tag.tooltip_text = str(info["tag"])
	var accent: Color = info["accent"]
	hero_tag.add_theme_color_override("font_color", accent.lightened(0.42))
	var effect: String = str(info["domain"]["effect_tag"])
	mechanic_badge.text = effect.get_slice(" · ", 1)
	mechanic_badge.tooltip_text = str(info["skills"]["F"]["desc"])
	mechanic_badge.add_theme_color_override("font_color", accent.lightened(0.50))
	mechanic_badge.add_theme_stylebox_override("normal", badge_frame(accent))
	var hp: float = float(info["max_hp"])
	var spd: float = float(info["move_speed"])
	hp_bar.max_value = 1250.0
	hp_bar.value = hp
	hp_val.text = str(int(hp))
	spd_bar.max_value = 10.5
	spd_bar.value = spd
	spd_val.text = "%.1f" % spd

func refresh_skills() -> void:
	if skill_rows.is_empty():
		return
	var current: String = GameState.local_char_id
	var changed: bool = _skill_fighter != current
	var bindings: Dictionary = KeybindManager.current_bindings
	if not changed and _shown_skill == skill_slot and _skill_bindings == bindings:
		return
	var info: Dictionary = GameState.get_char(current)
	var domain: Dictionary = GameState.get_domain(current)
	var accent: Color = info["accent"]
	for sl: String in SKILL_LABELS:
		var action: String = "attack" if sl == "attack" else "skill_" + sl.to_lower()
		var cells: Array = skill_rows[sl]
		var key_changed: bool = _skill_bindings.get(action) != bindings.get(action)
		if key_changed or _skill_fighter.is_empty():
			cells[0].text = "%s  %s" % [SKILL_LABELS[sl], _skill_shortcut(sl, action)]
		if changed:
			cells[1].add_theme_color_override("font_color", Color(1.0, 0.86, 0.54) if sl == "F" else accent.lightened(0.4))
		if sl == "attack":
			if _skill_fighter.is_empty():
				cells[1].text = "体术四连击"
				cells[2].text = "近身连续攻击"
				cells[3].text = "无独立 CD · 0 MP"
			continue
		var sd: Dictionary = info.skills[sl]
		var tb: Button = skill_tabs[sl]
		if changed or key_changed:
			tb.tooltip_text = "%s  %s\n%s" % [sd.name, KeybindManager.format_action_full(action, 16), sd.desc]
		if changed:
			cells[1].text = domain.name if sl == "F" else sd.name
			if sl == "F":
				cells[2].text = "%s · %d MP" % [domain.effect_tag.get_slice(" · ", 1), sd.cost]
			else:
				cells[2].text = str(SKILL_TAGS.get(sd.name, str(sd.desc).get_slice("（", 0)))
			var cost: String = "%d 能量" % sd.ult_req if sl == "F" else "%d MP" % sd.cost
			cells[3].text = "CD %.1fs · %s" % [sd.cd, cost]
		if changed or (_shown_skill != skill_slot and (sl == _shown_skill or sl == skill_slot)):
			_style_skill(tb, sl, accent, sl == skill_slot)
	_skill_fighter = current
	_shown_skill = skill_slot
	if _skill_bindings != bindings:
		_skill_bindings = bindings.duplicate(true)

func _skill_shortcut(sl: String, action: String) -> String:
	var keys: PackedStringArray = KeybindManager.format_action_compact(action, 16).split("/")
	var primary: String = "左键" if sl == "attack" else sl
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
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var sb: StyleBoxFlat = tb.get_theme_stylebox(state) as StyleBoxFlat
		if sb != null: sb.content_margin_top = 0.0; sb.content_margin_bottom = 0.0
	tb.add_theme_stylebox_override("focus", _focus_frame)
