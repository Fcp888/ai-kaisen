extends CanvasLayer
class_name HUD
## 动漫格斗风 HUD（专业打磨版）：双血条（延迟残影掉血）/蓝条/大招能量/双手人体工学键位徽章/
## 技能CD/准星/连击/状态警示/局域网Ping/结算弹窗/领域对顶拉锯条/领域状态徽章/低光污染全屏氛围暗角

signal rematch_pressed()
signal menu_pressed()

const ALLY_COLOR := Color("#45d6ff")
const ENEMY_COLOR := Color("#ff697b")
const SLOT_COLORS := [Color("#66c9f3"), Color("#f78b78"), Color("#bb9af5"), Color("#6cd5ad")]
const LOCK_COLOR := Color("#ffda78")

class OverheadPlate:
	extends Control

	var fighter: FighterController
	var caption: String
	var accent: Color
	var health_px := -1

	func _init(f: FighterController, title: String, color: Color) -> void:
		fighter = f
		caption = title
		accent = color
		size = Vector2(74, 16)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		hide()

	func update_health() -> void:
		var width := roundi(70.0 * clampf(fighter.hp / maxf(fighter.max_hp, 1.0), 0.0, 1.0))
		if width != health_px:
			health_px = width
			queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.025, 0.04, 0.08, 0.88))
		var font := get_theme_default_font()
		draw_string_outline(font, Vector2(0, 10), caption, HORIZONTAL_ALIGNMENT_CENTER, 74, 10, 2, Color.BLACK)
		draw_string(font, Vector2(0, 10), caption, HORIZONTAL_ALIGNMENT_CENTER, 74, 10, accent.lightened(0.55))
		draw_rect(Rect2(2, 12, 70, 3), Color("#374156"))
		draw_rect(Rect2(2, 12, health_px, 3), accent)

class DomainClashBar:
	extends Control

	var balance_value: float = 0.0
	var left_color: Color = Color(0.14, 0.56, 1.0)
	var right_color: Color = Color(0.28, 0.84, 1.0)
	var title_label: Label = null
	var left_label: Label = null
	var right_label: Label = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		left_label = Label.new()
		left_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
		left_label.offset_left = 10.0; left_label.offset_right = 196.0
		left_label.offset_top = 1.0; left_label.offset_bottom = 20.0
		left_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		left_label.add_theme_font_size_override("font_size", 13)
		left_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
		left_label.add_theme_constant_override("outline_size", 3)
		add_child(left_label)

		right_label = Label.new()
		right_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		right_label.offset_left = -196.0; right_label.offset_right = -10.0
		right_label.offset_top = 1.0; right_label.offset_bottom = 20.0
		right_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_label.add_theme_font_size_override("font_size", 13)
		right_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
		right_label.add_theme_constant_override("outline_size", 3)
		add_child(right_label)

		title_label = Label.new()
		title_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		title_label.offset_left = -150.0; title_label.offset_right = 150.0
		title_label.offset_top = 0.0; title_label.offset_bottom = 20.0
		title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_label.add_theme_font_size_override("font_size", 14)
		title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.56))
		title_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
		title_label.add_theme_constant_override("outline_size", 3)
		add_child(title_label)

	func set_state(p1_txt: String, p2_txt: String, p1_col: Color, p2_col: Color, new_balance: float, time_left: float) -> void:
		balance_value = clampf(new_balance, -1.0, 1.0)
		left_color = p1_col
		right_color = p2_col
		left_label.text = p1_txt
		right_label.text = p2_txt
		left_label.add_theme_color_override("font_color", left_color.lightened(0.32))
		right_label.add_theme_color_override("font_color", right_color.lightened(0.32))
		title_label.text = "「阵法对顶 · %.1fs」" % maxf(time_left, 0.0)
		queue_redraw()

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w <= 2.0 or h <= 2.0:
			return

		# 暗墨底 + 细金框，纯色硬边填充，无阴影与 Glow
		var gold_frame := Color(0.88, 0.73, 0.34, 0.96)
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.022, 0.030, 0.052, 0.95), true)
		draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), gold_frame, false, 1.0, false)

		var track := Rect2(10.0, 23.0, w - 20.0, h - 28.0)
		draw_rect(track.grow(1.0), Color(0.55, 0.44, 0.20, 0.95), true)
		draw_rect(track, Color(0.04, 0.05, 0.08, 1.0), true)

		# balance=+1 时 P1 满条；balance=-1 时 P2 满条；0 为五五开
		var p1_ratio: float = (balance_value + 1.0) * 0.5
		var p1_w: float = track.size.x * p1_ratio
		if p1_w > 0.0:
			draw_rect(Rect2(track.position.x, track.position.y, p1_w, track.size.y), left_color, true)
		if track.size.x - p1_w > 0.0:
			draw_rect(Rect2(track.position.x + p1_w, track.position.y, track.size.x - p1_w, track.size.y), right_color, true)

		# 50% 中线刻度（暗金细线）与锋利的白色对撞刻线指针
		var mid_x: float = track.position.x + track.size.x * 0.5
		draw_line(Vector2(mid_x, track.position.y), Vector2(mid_x, track.end.y), Color(1.0, 0.88, 0.55, 0.35), 1.0, false)
		var px: float = track.position.x + p1_w
		draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(0.0, 0.0, 0.0, 0.95), 5.0, false)
		draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(1.0, 1.0, 1.0, 1.0), 2.0, false)

var p1: FighterController = null
var p2: FighterController = null
var all_fighters: Array[FighterController] = []
var _local_fighter: FighterController
var _plate_layer: Control
var _plates: Array[OverheadPlate] = []
var _stage_caption := ""
var extra_fighters: Array[FighterController] = []
var extra_cards_box: VBoxContainer = null
var extra_bars: Array[Dictionary] = []
var stamina_bar: ProgressBar = null

var p1_hp: ProgressBar
var p2_hp: ProgressBar
var p1_hp_ghost: ProgressBar   # P1 延迟残影掉血条（暖黄）
var p2_hp_ghost: ProgressBar   # P2 延迟残影掉血条（白红）
var p1_mp: ProgressBar
var p1_ult: ProgressBar
var p2_ult: ProgressBar
var p1_name: Label
var p2_name: Label
var timer_label: Label
var ping_label: Label
var combo_label: Label
var banner_label: Label
var banner_timer: float = 0.0
var skill_cards: Dictionary = {}
var result_panel: PanelContainer
var result_title: Label
var result_sub: Label
var melee_title_label: Label = null
var hint_line1: Label = null
var hint_line2: Label = null
var keybind_panel: KeybindPanel = null
var lock_badge: PanelContainer = null
var lock_badge_label: Label = null
var _is_locked_ui: bool = true

# 领域对顶拉锯条与当前生效领域徽章
var domain_clash_bar: DomainClashBar = null
var p1_domain_badge: PanelContainer = null
var p2_domain_badge: PanelContainer = null

# 延迟残影血条状态
var p1_ghost_val: float = -1.0
var p2_ghost_val: float = -1.0
var p1_ghost_delay: float = 0.0
var p2_ghost_delay: float = 0.0
const GHOST_DELAY: float = 0.35   # 残影延迟 0.35s 后丝滑追上

const SLOT_ACTIONS := {"Q": "skill_q", "E": "skill_e", "R": "skill_r", "F": "skill_f"}

# 全屏氛围暗角叠加层
var fx_rect: ColorRect = null
var fx_mat: ShaderMaterial = null
var fx_mode: int = 0            # 0=无 1=封禁 2=算力过载 3=大招闪光 4=按量计费 5=合规审查
var fx_intensity: float = 0.0
var fx_time: float = 0.0
var fx_flash_left: float = 0.0  # ult_flash 0.2s 自动衰减

var ui_time: float = 0.0

func _ready() -> void:
	_build_ui()
	keybind_panel = KeybindPanel.new()
	add_child(keybind_panel)
	KeybindManager.bindings_changed.connect(_refresh_keybind_labels)
	_refresh_keybind_labels()

func _make_bar(bg_col: Color, fill_col: Color, size: Vector2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = size
	bar.show_percentage = false
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = bg_col
	sb_bg.set_corner_radius_all(6)
	sb_bg.border_color = Color(1, 1, 1, 0.28)
	sb_bg.set_border_width_all(1)
	var sb_fg := StyleBoxFlat.new()
	sb_fg.bg_color = fill_col
	sb_fg.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("background", sb_bg)
	bar.add_theme_stylebox_override("fill", sb_fg)
	return bar

## 残影条（无主血条边框，置于主血条背后）
func _make_ghost_bar(fill_col: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = Color(0, 0, 0, 0)
	sb_bg.set_corner_radius_all(6)
	var sb_fg := StyleBoxFlat.new()
	sb_fg.bg_color = fill_col
	sb_fg.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("background", sb_bg)
	bar.add_theme_stylebox_override("fill", sb_fg)
	return bar

## 将主血条 + 残影条叠放为一个控件（残影在下层）
func _stack_hp_bar(ghost: ProgressBar, main: ProgressBar) -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, 26)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ghost.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(ghost)
	wrap.add_child(main)
	return wrap

func _make_domain_badge() -> PanelContainer:
	var badge := PanelContainer.new()
	badge.visible = false
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.10, 0.92)
	st.border_color = Color(0.88, 0.73, 0.34, 0.95)
	st.set_border_width_all(1)
	st.set_corner_radius_all(3)
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 1
	st.content_margin_bottom = 1
	badge.add_theme_stylebox_override("panel", st)
	var lb := Label.new()
	lb.name = "DomainText"
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_theme_font_size_override("font_size", 13)
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 3)
	badge.add_child(lb)
	return badge

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_plate_layer = Control.new()
	_plate_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plate_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_plate_layer)

	# 4 人混战 / 2v2 精简侧边小血条（仅 >2 人时显示）
	extra_cards_box = VBoxContainer.new()
	extra_cards_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	extra_cards_box.offset_left = -264; extra_cards_box.offset_right = -36
	extra_cards_box.offset_top = 118; extra_cards_box.offset_bottom = 234
	extra_cards_box.add_theme_constant_override("separation", 6)
	extra_cards_box.visible = false
	root.add_child(extra_cards_box)

	# 攀岩体力细条（满体力时自动隐藏）
	stamina_bar = _make_bar(Color(0.04, 0.06, 0.12, 0.78), Color(0.32, 0.94, 0.72), Vector2(220, 8))
	stamina_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	stamina_bar.offset_left = -110; stamina_bar.offset_right = 110
	stamina_bar.offset_top = -170; stamina_bar.offset_bottom = -162
	stamina_bar.max_value = 100.0; stamina_bar.value = 100.0
	stamina_bar.visible = false
	root.add_child(stamina_bar)

	# 顶部血条区
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 36; top.offset_right = -36; top.offset_top = 20; top.offset_bottom = 110
	top.add_theme_constant_override("separation", 24)
	root.add_child(top)

	# P1 信息（主血条立即缩短 + 暖黄残影延迟追上）
	var left_box := VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p1_name_row := HBoxContainer.new()
	p1_name_row.add_theme_constant_override("separation", 10)
	p1_name = Label.new()
	p1_name.add_theme_font_size_override("font_size", 22)
	p1_name.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	p1_name_row.add_child(p1_name)
	p1_domain_badge = _make_domain_badge()
	p1_name_row.add_child(p1_domain_badge)
	var p1_name_spacer := Control.new()
	p1_name_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p1_name_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_name_row.add_child(p1_name_spacer)
	left_box.add_child(p1_name_row)
	p1_hp_ghost = _make_ghost_bar(Color(1.0, 0.82, 0.35, 0.85))
	p1_hp = _make_bar(Color(0.08, 0.1, 0.16, 0.55), Color(0.22, 0.82, 1.0), Vector2(0, 26))
	left_box.add_child(_stack_hp_bar(p1_hp_ghost, p1_hp))
	var p1_sub := HBoxContainer.new()
	p1_mp = _make_bar(Color(0.06, 0.08, 0.14, 0.8), Color(0.32, 0.56, 1.0), Vector2(200, 12))
	p1_mp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_ult = _make_bar(Color(0.10, 0.06, 0.14, 0.8), Color(1.0, 0.78, 0.18), Vector2(180, 12))
	p1_ult.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_sub.add_child(p1_mp); p1_sub.add_child(p1_ult)
	left_box.add_child(p1_sub)
	top.add_child(left_box)

	# 中央计时徽章（金边深色徽章：计时 + 角斗场状态/局域网 Ping，在任何特效下都清晰！）
	var mid_panel := PanelContainer.new()
	mid_panel.custom_minimum_size = Vector2(192 if NetworkManager.is_lan_active() else 156, 66)
	mid_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var mp_st := StyleBoxFlat.new()
	mp_st.bg_color = Color(0.04, 0.06, 0.12, 0.86)
	mp_st.border_color = Color(1.0, 0.84, 0.35, 0.65)
	mp_st.set_border_width_all(2); mp_st.set_corner_radius_all(12)
	mp_st.shadow_color = Color(0, 0, 0, 0.5)
	mp_st.shadow_size = 4
	mid_panel.add_theme_stylebox_override("panel", mp_st)
	var mid := VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 0)
	timer_label = Label.new()
	timer_label.text = "00:00"
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_size_override("font_size", 28)
	timer_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.80))
	mid.add_child(timer_label)
	ping_label = Label.new()
	ping_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ping_label.add_theme_font_size_override("font_size", 12)
	ping_label.add_theme_color_override("font_color", Color(0.65, 0.92, 1.0))
	mid.add_child(ping_label)
	mid_panel.add_child(mid)
	top.add_child(mid_panel)

	# P2 信息（主血条立即缩短 + 白红残影延迟追上）
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p2_name_row := HBoxContainer.new()
	p2_name_row.add_theme_constant_override("separation", 10)
	var p2_name_spacer := Control.new()
	p2_name_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p2_name_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p2_name_row.add_child(p2_name_spacer)
	p2_domain_badge = _make_domain_badge()
	p2_name_row.add_child(p2_domain_badge)
	p2_name = Label.new()
	p2_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_name.add_theme_font_size_override("font_size", 22)
	p2_name.add_theme_color_override("font_color", Color(1.0, 0.94, 0.94))
	p2_name_row.add_child(p2_name)
	right_box.add_child(p2_name_row)
	p2_hp_ghost = _make_ghost_bar(Color(1.0, 0.60, 0.50, 0.85))
	p2_hp_ghost.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	p2_hp = _make_bar(Color(0.08, 0.1, 0.16, 0.55), Color(1.0, 0.34, 0.38), Vector2(0, 26))
	p2_hp.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	right_box.add_child(_stack_hp_bar(p2_hp_ghost, p2_hp))
	p2_ult = _make_bar(Color(0.10, 0.06, 0.14, 0.8), Color(1.0, 0.65, 0.20), Vector2(0, 12))
	p2_ult.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	right_box.add_child(p2_ult)
	top.add_child(right_box)

	# 阵法对顶拉锯条：居中偏上，计时器正下方（top: 98..140px）
	domain_clash_bar = DomainClashBar.new()
	domain_clash_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	domain_clash_bar.offset_left = -320.0; domain_clash_bar.offset_right = 320.0
	domain_clash_bar.offset_top = 98.0; domain_clash_bar.offset_bottom = 140.0
	domain_clash_bar.visible = false
	root.add_child(domain_clash_bar)

	# 连击计数器
	combo_label = Label.new()
	combo_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	combo_label.offset_left = 48; combo_label.offset_top = -120; combo_label.offset_right = 320
	combo_label.add_theme_font_size_override("font_size", 46)
	combo_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.22))
	combo_label.text = ""
	root.add_child(combo_label)

	# 屏幕中央大字横幅（FIGHT! / 领域展开 / K.O.!）
	banner_label = Label.new()
	banner_label.set_anchors_preset(Control.PRESET_CENTER)
	banner_label.offset_left = -450; banner_label.offset_right = 450; banner_label.offset_top = -120; banner_label.offset_bottom = -20
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.add_theme_font_size_override("font_size", 58)
	banner_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	banner_label.add_theme_constant_override("outline_size", 10)
	banner_label.text = ""
	root.add_child(banner_label)

	# 底部技能栏（双手舒适键位徽章 + 操作速查）
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 36; bottom.offset_right = -36; bottom.offset_bottom = -16; bottom.offset_top = -148
	bottom.add_theme_constant_override("separation", 9)
	bottom.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(bottom)

	var skill_row := HBoxContainer.new()
	skill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	skill_row.add_theme_constant_override("separation", 12)
	bottom.add_child(skill_row)

	# 普攻徽章（动态显示当前键位，默认小键盘4 / 左键 / J）
	var melee_card := PanelContainer.new()
	melee_card.custom_minimum_size = Vector2(168, 72)
	var melee_st := StyleBoxFlat.new()
	melee_st.bg_color = Color(0.08, 0.14, 0.16, 0.88)
	melee_st.border_color = Color(0.45, 0.90, 0.80, 0.75)
	melee_st.set_border_width_all(2)
	melee_st.set_corner_radius_all(10)
	melee_card.add_theme_stylebox_override("panel", melee_st)
	var melee_vb := VBoxContainer.new()
	melee_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	melee_title_label = Label.new()
	melee_title_label.text = "[%s] 体术4连击" % KeybindManager.format_action_compact("attack", 3)
	melee_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	melee_title_label.add_theme_font_size_override("font_size", 15)
	var melee_sub := Label.new()
	melee_sub.text = "近身连段"
	melee_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	melee_sub.add_theme_font_size_override("font_size", 13)
	melee_sub.add_theme_color_override("font_color", Color(0.75, 0.95, 0.88))
	melee_vb.add_child(melee_title_label); melee_vb.add_child(melee_sub)
	melee_card.add_child(melee_vb)
	skill_row.add_child(melee_card)

	# Q / E / R / F 技能徽章（动态读取自定义键位）
	for slot in ["Q", "E", "R", "F"]:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(210 if slot == "F" else 174, 72)
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.10, 0.12, 0.20, 0.86) if slot != "F" else Color(0.18, 0.08, 0.22, 0.90)
		st.border_color = Color(0.45, 0.78, 1.0, 0.75) if slot != "F" else Color(1.0, 0.82, 0.25, 0.95)
		st.set_border_width_all(2)
		st.set_corner_radius_all(10)
		card.add_theme_stylebox_override("panel", st)
		var vb := VBoxContainer.new()
		vb.alignment = BoxContainer.ALIGNMENT_CENTER
		var k_lb := Label.new()
		k_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		k_lb.add_theme_font_size_override("font_size", 15)
		var cd_lb := Label.new()
		cd_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cd_lb.add_theme_font_size_override("font_size", 14)
		cd_lb.add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
		vb.add_child(k_lb); vb.add_child(cd_lb)
		card.add_child(vb)
		skill_row.add_child(card)
		skill_cards[slot] = {"panel": card, "style": st, "title": k_lb, "sub": cd_lb}

	# 底部操作提示条（动态显示当前键位）
	var hint_bg := PanelContainer.new()
	var hst := StyleBoxFlat.new()
	hst.bg_color = Color(0.04, 0.06, 0.12, 0.78)
	hst.set_corner_radius_all(8)
	hst.content_margin_left = 14; hst.content_margin_right = 14
	hst.content_margin_top = 4; hst.content_margin_bottom = 4
	hint_bg.add_theme_stylebox_override("panel", hst)
	hint_bg.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var hint_vb := VBoxContainer.new()
	hint_vb.add_theme_constant_override("separation", 1)
	hint_line1 = Label.new()
	hint_line1.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_line1.add_theme_font_size_override("font_size", 11)
	hint_line1.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0, 0.95))
	hint_line2 = Label.new()
	hint_line2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_line2.add_theme_font_size_override("font_size", 11)
	hint_line2.add_theme_color_override("font_color", Color(0.72, 0.82, 0.95, 0.85))
	hint_vb.add_child(hint_line1); hint_vb.add_child(hint_line2)
	hint_bg.add_child(hint_vb)
	bottom.add_child(hint_bg)

	# 右下角：锁敌模式切换指示徽章 + 快捷「键位设置」按钮
	lock_badge = PanelContainer.new()
	lock_badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	lock_badge.offset_left = -212; lock_badge.offset_top = -92; lock_badge.offset_right = -24; lock_badge.offset_bottom = -60
	lock_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbs := StyleBoxFlat.new()
	lbs.bg_color = Color(0.14, 0.10, 0.03, 0.90)
	lbs.border_color = Color(1.0, 0.84, 0.30, 0.92)
	lbs.set_border_width_all(1); lbs.set_corner_radius_all(6)
	lock_badge.add_theme_stylebox_override("panel", lbs)
	lock_badge_label = Label.new()
	lock_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lock_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lock_badge_label.add_theme_font_size_override("font_size", 13)
	lock_badge.add_child(lock_badge_label)
	root.add_child(lock_badge)

	var kb_btn := Button.new()
	kb_btn.text = "键位设置"
	kb_btn.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	kb_btn.offset_left = -126; kb_btn.offset_top = -54; kb_btn.offset_right = -24; kb_btn.offset_bottom = -18
	kb_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var kbs := StyleBoxFlat.new()
	kbs.bg_color = Color(0.06, 0.10, 0.18, 0.88)
	kbs.border_color = Color(0.45, 0.80, 1.0, 0.72)
	kbs.set_border_width_all(1); kbs.set_corner_radius_all(8)
	kb_btn.add_theme_stylebox_override("normal", kbs)
	kb_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		if keybind_panel:
			keybind_panel.open_panel()
	)
	root.add_child(kb_btn)

	# 胜负结算弹窗
	result_panel = PanelContainer.new()
	result_panel.set_anchors_preset(Control.PRESET_CENTER)
	result_panel.offset_left = -260; result_panel.offset_right = 260; result_panel.offset_top = -130; result_panel.offset_bottom = 130
	var rp_st := StyleBoxFlat.new()
	rp_st.bg_color = Color(0.05, 0.07, 0.14, 0.94)
	rp_st.border_color = Color(0.45, 0.82, 1.0, 0.9)
	rp_st.set_border_width_all(3); rp_st.set_corner_radius_all(16)
	result_panel.add_theme_stylebox_override("panel", rp_st)
	result_panel.visible = false
	root.add_child(result_panel)

	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_theme_constant_override("separation", 18)
	result_title = Label.new()
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_title.add_theme_font_size_override("font_size", 44)
	result_sub = Label.new()
	result_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_sub.add_theme_font_size_override("font_size", 20)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	var b_re := Button.new(); b_re.text = "再来一局"; b_re.custom_minimum_size = Vector2(160, 48)
	b_re.pressed.connect(func(): AudioManager.play("ui_click"); rematch_pressed.emit())
	var b_menu := Button.new(); b_menu.text = "返回大厅"; b_menu.custom_minimum_size = Vector2(160, 48)
	b_menu.pressed.connect(func(): AudioManager.play("ui_click"); menu_pressed.emit())
	btn_row.add_child(b_re); btn_row.add_child(b_menu)
	rv.add_child(result_title); rv.add_child(result_sub); rv.add_child(btn_row)
	result_panel.add_child(rv)

	# 全屏氛围暗角叠加层（低光污染：封禁 / 算力过载 / 大招闪光 / 按量计费 / 合规审查）
	var fx_sh := Shader.new()
	fx_sh.code = """
shader_type canvas_item;
uniform int u_mode = 0;
uniform float u_intensity = 0.0;
uniform float u_time = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

void fragment() {
	vec2 c = UV - 0.5;
	float vig = smoothstep(0.30, 0.82, length(c * vec2(1.28, 1.0)));
	vec2 edge_d2 = min(UV, vec2(1.0) - UV);
	float edge_d = min(edge_d2.x, edge_d2.y);
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (u_mode == 1) {
		// 封禁：克制的猩红警戒边闪烁
		float pulse = 0.65 + 0.35 * sin(u_time * 8.0);
		col = vec3(1.0, 0.08, 0.12);
		a = vig * 0.34 * pulse * u_intensity;
	} else if (u_mode == 2) {
		// 算力过载：低亮度青紫边缘脉冲 + 极轻扫描线，不白屏不糊眼
		float pulse = 0.65 + 0.35 * sin(u_time * 5.5);
		vec3 edge = mix(vec3(0.20, 0.85, 1.0), vec3(0.75, 0.35, 1.0), 0.5 + 0.5 * sin(u_time * 2.5));
		float scan = 0.5 + 0.5 * sin(UV.y * 420.0 + u_time * 14.0);
		col = edge;
		a = (vig * 0.28 * pulse + scan * 0.010 * vig) * u_intensity;
	} else if (u_mode == 3) {
		// 大招释放瞬间：最大 alpha 限制为 0.28，保留大阵线条锐度
		float ang = atan(c.y, c.x);
		float seg = floor((ang / 6.28318 + 0.5) * 40.0);
		float rnd = hash(vec2(seg, 1.0));
		float lines = step(0.45, rnd) * pow(max(0.0, sin(ang * 40.0)), 3.0);
		col = vec3(1.0, 0.96, 0.82);
		a = vig * lines * 0.28 * u_intensity;
	} else if (u_mode == 4) {
		// 按量计费：深青与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(u_time * 5.5);
		vec3 gold = vec3(0.88, 0.72, 0.30);
		vec3 teal = vec3(0.10, 0.76, 0.70);
		col = mix(gold, teal, inner_line);
		a = (outer_line * 0.50 + inner_line * 0.40 + vig * 0.055) * pulse * u_intensity;
	} else if (u_mode == 5) {
		// 合规审查：暗红与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(u_time * 6.5);
		vec3 gold = vec3(0.86, 0.68, 0.28);
		vec3 crimson = vec3(0.84, 0.12, 0.18);
		col = mix(gold, crimson, inner_line);
		a = (outer_line * 0.52 + inner_line * 0.42 + vig * 0.06) * pulse * u_intensity;
	}
	COLOR = vec4(col, clamp(a, 0.0, 0.56));
}
"""
	fx_mat = ShaderMaterial.new()
	fx_mat.shader = fx_sh
	fx_rect = ColorRect.new()
	fx_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_rect.material = fx_mat
	fx_rect.visible = false
	add_child(fx_rect)

func set_stage_label(stage_name: String, fmt_label: String) -> void:
	_stage_caption = "%s · %s" % [stage_name, fmt_label]
	_refresh_stage_caption()

func _refresh_stage_caption() -> void:
	var suffix := " · LAN %dms" % NetworkManager.current_ping_ms if NetworkManager.is_lan_active() else ""
	ping_label.text = _stage_caption + suffix

func _fighter_color(f: FighterController) -> Color:
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		return ALLY_COLOR if GameState.are_allies(_local_fighter.team_id, f.team_id, GameState.match_format) else ENEMY_COLOR
	return SLOT_COLORS[f.fighter_slot % SLOT_COLORS.size()]

func _fighter_title(f: FighterController) -> String:
	var info := GameState.get_char(f.char_id)
	if all_fighters.size() <= 2:
		return info["name"]
	var team := ""
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		team = " · 蓝队" if f.team_id == 0 else " · 红队"
	return "P%d %s%s" % [f.fighter_slot + 1, info["short"], team]

func _bind_top_bar(f: FighterController, label: Label, hp: ProgressBar) -> void:
	label.text = _fighter_title(f)
	var color := _fighter_color(f)
	if all_fighters.size() <= 2:
		color = Color(0.22, 0.82, 1.0) if f == p1 else Color(1.0, 0.34, 0.38)
	label.add_theme_color_override("font_color", color.lightened(0.6))
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.09, 0.85))
	label.add_theme_constant_override("outline_size", 3)
	var fill := hp.get_theme_stylebox("fill") as StyleBoxFlat
	fill.bg_color = color

func _on_combo_changed(count: int) -> void:
	combo_label.text = ("%d COMBO!" % count) if count >= 2 else ""

func bind_fighters(fp1: FighterController, fp2: FighterController) -> void:
	bind_all_fighters([fp1, fp2])

func bind_all_fighters(roster: Array[FighterController]) -> void:
	if is_instance_valid(_local_fighter) and _local_fighter.combo_changed.is_connected(_on_combo_changed):
		_local_fighter.combo_changed.disconnect(_on_combo_changed)
	all_fighters = roster.duplicate()
	extra_fighters.clear()
	extra_bars.clear()
	_plates.clear()
	for box in [_plate_layer, extra_cards_box]:
		for child in box.get_children():
			child.hide()
			child.queue_free()
	_plate_layer.visible = all_fighters.size() > 2
	extra_cards_box.visible = all_fighters.size() > 2
	if all_fighters.size() < 2:
		p1 = null
		p2 = null
		_local_fighter = null
		return

	# 联机槽位以房主为准。只调整 HUD 副本，让本地玩家的蓝条和技能始终对应。
	_local_fighter = all_fighters[0]
	for f in all_fighters:
		if is_instance_valid(f) and f.is_local_player:
			_local_fighter = f
			break
	if all_fighters.size() > 2 and _local_fighter != all_fighters[0]:
		all_fighters[all_fighters.find(_local_fighter)] = all_fighters[0]
		all_fighters[0] = _local_fighter
	p1 = all_fighters[0]
	p2 = all_fighters[1]
	p1_ghost_val = -1.0; p2_ghost_val = -1.0
	p1_ghost_delay = 0.0; p2_ghost_delay = 0.0
	_bind_top_bar(p1, p1_name, p1_hp)
	_bind_top_bar(p2, p2_name, p2_hp)
	clear_domain_badges()
	domain_clash_bar.hide()
	_local_fighter.combo_changed.connect(_on_combo_changed)
	_refresh_keybind_labels()

	if all_fighters.size() <= 2:
		return
	for f in all_fighters:
		if not is_instance_valid(f) or f.is_local_player:
			continue
		var prefix := "P%d" % (f.fighter_slot + 1)
		if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
			prefix = "友" if f.team_id == _local_fighter.team_id else "敌"
		var plate := OverheadPlate.new(f, "%s·%s" % [prefix, GameState.get_char(f.char_id)["short"]], _fighter_color(f))
		_plate_layer.add_child(plate)
		_plates.append(plate)
		if f != p1 and f != p2:
			_add_extra_card(f)

func _add_extra_card(f: FighterController) -> void:
	extra_fighters.append(f)
	var color := _fighter_color(f)
	var card := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.13, 0.89)
	st.border_color = color
	st.set_border_width_all(1); st.set_corner_radius_all(6)
	st.content_margin_left = 8; st.content_margin_right = 8
	st.content_margin_top = 4; st.content_margin_bottom = 4
	card.add_theme_stylebox_override("panel", st)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	var lb := Label.new()
	lb.text = _fighter_title(f)
	lb.add_theme_font_size_override("font_size", 12)
	lb.add_theme_color_override("font_color", color.lightened(0.5))
	var bar := _make_bar(Color(0.08, 0.10, 0.16, 0.8), color, Vector2(0, 8))
	vb.add_child(lb); vb.add_child(bar)
	card.add_child(vb)
	extra_cards_box.add_child(card)
	extra_bars.append({"fighter": f, "bar": bar, "label": lb, "style": st, "color": color})

func _update_plates() -> void:
	var cam := get_viewport().get_camera_3d()
	_plate_layer.visible = cam != null and not result_panel.visible
	if not _plate_layer.visible:
		return
	var occupied: Array[Rect2] = []
	for plate in _plates:
		var f := plate.fighter
		if not is_instance_valid(f) or f.is_dead or f.is_local_player:
			plate.hide()
			continue
		var anchor := f.global_position + Vector3.UP * 2.35
		if cam.is_position_behind(anchor):
			plate.hide()
			continue
		var point := cam.unproject_position(anchor)
		if not _plate_layer.get_rect().has_point(point):
			plate.hide()
			continue
		var rect := Rect2((point - plate.size * Vector2(0.5, 1.0)).round(), plate.size)
		rect.position.x = clampf(rect.position.x, 0, _plate_layer.size.x - plate.size.x)
		# 同一视线上最多三张名牌，依次向上错开。
		for i in range(occupied.size()):
			for other in occupied:
				if rect.intersects(other):
					rect.position.y = other.position.y - plate.size.y - 2
		occupied.append(rect)
		plate.position = rect.position
		plate.update_health()
		plate.show()

func _refresh_keybind_labels() -> void:
	if melee_title_label:
		melee_title_label.text = "[%s] 体术4连击" % KeybindManager.format_action_compact("attack", 3)
	var me := _local_fighter
	if me and is_instance_valid(me):
		var mc := GameState.get_char(me.char_id)
		for slot in ["Q", "E", "R", "F"]:
			if skill_cards.has(slot):
				skill_cards[slot]["title"].text = "[%s] %s" % [KeybindManager.format_action_compact(SLOT_ACTIONS[slot], 3), mc["skills"][slot]["name"]]
	if hint_line1:
		hint_line1.text = "移动 %s%s%s%s  ·  跳/蹬墙 %s  ·  闪避 %s  ·  锁敌 %s  ·  切换 G/小+  ·  视角 Alt+鼠标" % [
			KeybindManager.format_action_compact("move_forward", 1),
			KeybindManager.format_action_compact("move_left", 1),
			KeybindManager.format_action_compact("move_back", 1),
			KeybindManager.format_action_compact("move_right", 1),
			KeybindManager.format_action_compact("jump", 1),
			KeybindManager.format_action_compact("dodge", 2),
			KeybindManager.format_action_compact("lock_toggle", 2),
		]
	_refresh_lock_badge_text()
	if hint_line2:
		hint_line2.text = "普攻 %s  ·  技能 %s   %s   %s  ·  领域 %s" % [
			KeybindManager.format_action_compact("attack", 3),
			KeybindManager.format_action_compact("skill_q", 3),
			KeybindManager.format_action_compact("skill_e", 3),
			KeybindManager.format_action_compact("skill_r", 3),
			KeybindManager.format_action_compact("skill_f", 3),
		]

## 残影血条驱动：主血条立即缩短，残影延迟 GHOST_DELAY 后丝滑追上
func _update_ghost_bar(fighter: FighterController, ghost: ProgressBar, ghost_val: float, delay_acc: float, delta: float) -> Vector2:
	if fighter == null or not is_instance_valid(fighter):
		return Vector2(ghost_val, delay_acc)
	if ghost_val < 0.0:
		ghost_val = fighter.hp
	if fighter.hp > ghost_val:
		# 回血立即追上，无残影
		ghost_val = fighter.hp
		delay_acc = 0.0
	elif fighter.hp < ghost_val - 0.01:
		delay_acc += delta
		if delay_acc >= GHOST_DELAY:
			ghost_val = maxf(fighter.hp, ghost_val - fighter.max_hp * 1.9 * delta)
	ghost.max_value = fighter.max_hp
	ghost.value = ghost_val
	ghost.visible = ghost_val > fighter.hp + 0.01
	return Vector2(ghost_val, delay_acc)

func _process(delta: float) -> void:
	ui_time += delta
	if p1 and is_instance_valid(p1):
		p1_hp.max_value = p1.max_hp; p1_hp.value = p1.hp
		p1_mp.max_value = p1.max_mp; p1_mp.value = p1.mp
		p1_ult.max_value = p1.max_ult; p1_ult.value = p1.ult
		var r1 := _update_ghost_bar(p1, p1_hp_ghost, p1_ghost_val, p1_ghost_delay, delta)
		p1_ghost_val = r1.x; p1_ghost_delay = r1.y
	if p2 and is_instance_valid(p2):
		p2_hp.max_value = p2.max_hp; p2_hp.value = p2.hp
		p2_ult.max_value = p2.max_ult; p2_ult.value = p2.ult
		var r2 := _update_ghost_bar(p2, p2_hp_ghost, p2_ghost_val, p2_ghost_delay, delta)
		p2_ghost_val = r2.x; p2_ghost_delay = r2.y

	var me := _local_fighter
	if not _plates.is_empty():
		_update_plates()
	if stamina_bar != null:
		var show_st := (me != null and is_instance_valid(me) and me.parkour != null and me.parkour.stamina < 99.0)
		stamina_bar.visible = show_st
		if show_st:
			stamina_bar.value = me.parkour.stamina
	for eb in extra_bars:
		var ef: FighterController = eb["fighter"]
		var ebar: ProgressBar = eb["bar"]
		if ef != null and is_instance_valid(ef):
			ebar.max_value = ef.max_hp
			ebar.value = ef.hp
			var targeted := _is_locked_ui and is_instance_valid(me) and me.opponent == ef and not ef.is_dead
			eb["style"].border_color = LOCK_COLOR if targeted else eb["color"]
	if me and is_instance_valid(me):
		for slot in ["Q", "E", "R", "F"]:
			var cd: float = me.cooldowns.get(slot, 0.0)
			var card: Dictionary = skill_cards[slot]
			if me.silence_timer > 0.0:
				card["sub"].text = "【已封禁】"
				card["style"].bg_color = Color(0.42, 0.06, 0.08, 0.92)
			elif slot == "F" and me.ult < 100.0:
				card["sub"].text = "能量 %d%%" % int(me.ult)
				card["style"].bg_color = Color(0.12, 0.10, 0.16, 0.78)
				card["style"].border_color = Color(1.0, 0.82, 0.25, 0.95)
			elif cd > 0.0:
				card["sub"].text = "冷却 %.1fs" % cd
				card["style"].bg_color = Color(0.08, 0.08, 0.12, 0.72)
			else:
				card["sub"].text = "★ 大招就绪 ★" if slot == "F" else "就绪"
				card["style"].bg_color = Color(0.32, 0.18, 0.05, 0.95) if slot == "F" else Color(0.10, 0.22, 0.34, 0.90)
		# 大招能量满：金光边框呼吸脉冲！
		var f_card: Dictionary = skill_cards["F"]
		if me.silence_timer <= 0.0 and me.ult >= 100.0:
			var pulse := 0.65 + 0.35 * sin(ui_time * 6.0)
			f_card["style"].border_color = Color(1.0, 0.86, 0.30, pulse)
		else:
			f_card["style"].border_color = Color(1.0, 0.82, 0.25, 0.95)

	if banner_timer > 0.0:
		banner_timer -= delta
		if banner_timer <= 0.0:
			banner_label.text = ""

	# 全屏氛围暗角驱动
	if fx_mode != 0:
		fx_time += delta
		if fx_mode == 3:
			# 大招速度线闪烁：0.2s 柔和衰减
			fx_flash_left -= delta
			fx_intensity = clampf(fx_flash_left / 0.2, 0.0, 1.0)
			if fx_flash_left <= 0.0:
				fx_mode = 0
				fx_intensity = 0.0
		fx_mat.set_shader_parameter("u_mode", fx_mode)
		fx_mat.set_shader_parameter("u_intensity", fx_intensity)
		fx_mat.set_shader_parameter("u_time", fx_time)
		fx_rect.visible = fx_mode != 0 and fx_intensity > 0.001
	else:
		fx_rect.visible = false

func update_timer(sec: float) -> void:
	if NetworkManager.is_lan_active():
		_refresh_stage_caption()
	var m := int(sec) / 60
	var s := int(sec) % 60
	timer_label.text = "%02d:%02d" % [m, s]

func show_banner(txt: String, col: Color, dur: float) -> void:
	banner_label.text = txt
	banner_label.add_theme_color_override("font_color", col)
	banner_timer = dur

func show_result(title: String, sub: String) -> void:
	result_title.text = title
	result_sub.text = sub
	result_panel.visible = true

func set_lock_mode(is_locked: bool) -> void:
	_is_locked_ui = is_locked
	_refresh_lock_badge_text()

func _refresh_lock_badge_text() -> void:
	if lock_badge == null or lock_badge_label == null:
		return
	var k_txt := KeybindManager.format_action_compact("lock_toggle", 2)
	var st: StyleBoxFlat = lock_badge.get_theme_stylebox("panel") as StyleBoxFlat
	if _is_locked_ui:
		lock_badge_label.text = "[%s] 已锁定对手" % k_txt
		lock_badge_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
		if st != null:
			st.bg_color = Color(0.14, 0.10, 0.03, 0.92)
			st.border_color = Color(1.0, 0.84, 0.30, 0.92)
	else:
		lock_badge_label.text = "[%s] 自由朝向" % k_txt
		lock_badge_label.add_theme_color_override("font_color", Color(0.62, 0.94, 1.0))
		if st != null:
			st.bg_color = Color(0.04, 0.11, 0.16, 0.92)
			st.border_color = Color(0.35, 0.85, 1.0, 0.92)

## 阵法对顶拉锯条：
##   active=false 时隐藏；balance 范围 -1.0..+1.0（+1 为 P1 拉满，-1 为 P2 拉满，0 五五开）
func update_domain_clash(active: bool, p1_name_txt: String, p2_name_txt: String, p1_col: Color, p2_col: Color, balance: float, time_left: float) -> void:
	if domain_clash_bar == null:
		return
	domain_clash_bar.visible = active
	if active:
		domain_clash_bar.set_state(p1_name_txt, p2_name_txt, p1_col, p2_col, balance, time_left)

func clear_domain_badges() -> void:
	p1_domain_badge.hide()
	p2_domain_badge.hide()

## 按真实槽位匹配顶部两名角色，兼容联机视角和重新排序的 HUD。
func set_domain_badge(slot: int, text: String, col: Color) -> void:
	var badge: PanelContainer
	if is_instance_valid(p1) and p1.fighter_slot == slot:
		badge = p1_domain_badge
	elif is_instance_valid(p2) and p2.fighter_slot == slot:
		badge = p2_domain_badge
	else:
		return
	if text.is_empty():
		badge.visible = false
		return
	var st: StyleBoxFlat = badge.get_theme_stylebox("panel") as StyleBoxFlat
	if st != null:
		st.bg_color = Color(col.r * 0.16, col.g * 0.16, col.b * 0.16, 0.94)
		st.border_color = Color(col.r, col.g, col.b, 0.95)
	var lb := badge.get_node_or_null("DomainText") as Label
	if lb != null:
		lb.text = text
		lb.add_theme_color_override("font_color", col.lightened(0.45))
	badge.visible = true

## 全屏氛围暗角（供主场景调用，均为低光污染边缘效果）：
##   "ban"       被封禁沉默时屏幕四周淡淡猩红警戒边闪烁
##   "overload"  算力碾压信息过载时低亮度青紫边缘脉冲 + 极轻扫描线
##   "ult_flash" 大招释放瞬间 0.2s 边缘速度线闪烁（最大 alpha 0.28，自动衰减）
##   "billing"   按量计费：深青金双层细框边缘脉动
##   "audit"     合规审查：暗红金双层细框边缘脉动
##   "none"      关闭
func set_screen_fx(fx_type: String, intensity: float = 1.0) -> void:
	match fx_type:
		"ban":
			fx_mode = 1
			fx_intensity = clampf(intensity, 0.0, 1.0)
		"overload":
			fx_mode = 2
			fx_intensity = clampf(intensity, 0.0, 1.0)
		"ult_flash":
			fx_mode = 3
			fx_intensity = clampf(intensity, 0.0, 1.0)
			fx_flash_left = 0.2
		"billing":
			fx_mode = 4
			fx_intensity = clampf(intensity, 0.0, 1.0)
		"audit":
			fx_mode = 5
			fx_intensity = clampf(intensity, 0.0, 1.0)
		_:
			fx_mode = 0
			fx_intensity = 0.0
	fx_rect.visible = fx_mode != 0 and fx_intensity > 0.001
