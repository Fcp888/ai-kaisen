extends CanvasLayer
class_name SkillRangeDemoUi
## 技能范围优化体验 Demo 专用 HUD（隔离在 qa/，不依赖主游戏 HUD）。

signal mode_toggled()
signal domain_toggled()
signal character_selected(char_id: String)
signal distance_preset_selected(dist: float)
signal distance_slider_changed(dist: float)
signal skill_clicked(slot: String)
signal reset_requested()
signal exit_requested()

const CHAR_BUTTONS: Array = [
	["whale", "小鲸鲸"], ["chatgpt", "白龙娘"], ["claude", "Claude"], ["gemini", "Gemini"],
]
const DIST_PRESETS: Array = [
	[6.0, "1: 6m 近战"], [14.0, "2: 14m 中距"], [24.0, "3: 24m 临界"], [36.0, "4: 36m 超距"],
]
const SLOT_KEYS: Array[String] = ["Q", "E", "R", "F"]
const SLOT_COLORS: Dictionary = {
	"Q": Color(0.22, 0.85, 1.0), "E": Color(1.0, 0.62, 0.22),
	"R": Color(0.78, 0.39, 1.0), "F": Color(1.0, 0.84, 0.30),
}

var _dist_label: Label = null
var _lock_summary_label: Label = null
var _dist_slider: HSlider = null
var _slider_syncing: bool = false
var _mode_btn: Button = null
var _domain_btn: Button = null
var _char_btns: Dictionary = {}
var _slot_panels: Dictionary = {}
var _slot_titles: Dictionary = {}
var _slot_ranges: Dictionary = {}
var _slot_statuses: Dictionary = {}
var _toast_panel: PanelContainer = null
var _toast_label: Label = null
var _toast_timer: float = 0.0


func _ready() -> void:
	layer = 10
	var root: Control = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_build_top_bar(root)
	_build_side_panel(root)
	_build_toast(root)
	_build_bottom_skills(root)


func _process(delta: float) -> void:
	if _toast_timer > 0.0 and is_instance_valid(_toast_panel):
		_toast_timer = maxf(0.0, _toast_timer - delta)
		_toast_panel.modulate.a = clampf(_toast_timer / 0.35, 0.0, 1.0)
		if _toast_timer <= 0.0:
			_toast_panel.visible = false


func show_toast(text: String, accent: Color = Color(1.0, 0.92, 0.55), duration: float = 1.8) -> void:
	if not is_instance_valid(_toast_panel) or not is_instance_valid(_toast_label):
		return
	_toast_label.text = text
	_toast_label.add_theme_color_override("font_color", accent)
	_toast_timer = maxf(0.4, duration)
	_toast_panel.modulate.a = 1.0
	_toast_panel.visible = true


func update_state(
	char_id: String, char_name: String, dist: float, mode_b: bool,
	domain_closed: bool, domain_radius: float, slots_info: Dictionary, cds: Dictionary
) -> void:
	if is_instance_valid(_dist_label):
		_dist_label.text = "目标距离: %.1fm" % dist
		var d_col: Color = Color(0.42, 0.96, 0.62) if dist <= 16.0 else (
			Color(1.0, 0.84, 0.32) if dist <= 24.5 else Color(1.0, 0.44, 0.40))
		_dist_label.add_theme_color_override("font_color", d_col)
	if is_instance_valid(_dist_slider) and not _dist_slider.has_focus():
		_slider_syncing = true
		_dist_slider.value = clampf(dist, _dist_slider.min_value, _dist_slider.max_value)
		_slider_syncing = false
	if is_instance_valid(_mode_btn):
		_mode_btn.text = "模式 B：超距拦截（不进CD）" if mode_b else "模式 A（推荐）：超距自由直发"
		_apply_btn_accent(_mode_btn, Color(1.0, 0.46, 0.38) if mode_b else Color(0.28, 0.88, 0.72))
	if is_instance_valid(_domain_btn):
		_domain_btn.text = ("领域：封闭结界 %.1fm" if domain_closed else "领域：开放领域 %.1fm") % domain_radius
		_apply_btn_accent(_domain_btn, Color(1.0, 0.80, 0.28) if domain_closed else Color(0.36, 0.92, 1.0))
	for cid_key: Variant in _char_btns:
		var cid: String = str(cid_key)
		var btn: Button = _char_btns[cid] as Button
		if is_instance_valid(btn):
			_apply_btn_accent(btn, Color(0.34, 0.82, 1.0) if cid == char_id else Color(0.38, 0.42, 0.52))
	var any_locked: bool = false
	for slot: String in SLOT_KEYS:
		var info: Dictionary = slots_info.get(slot, {})
		var s_range: float = float(info.get("range", 0.0))
		var is_domain: bool = slot == "F"
		var locked: bool = is_domain or dist <= s_range
		if not is_domain and locked:
			any_locked = true
		_update_slot_pill(slot, str(info.get("name", slot)), s_range, is_domain, locked, float(cds.get(slot, 0.0)))
	if is_instance_valid(_lock_summary_label):
		_lock_summary_label.text = "%s | %s" % [char_name, "技能可锁定" if any_locked else "全技能超距未锁（领域 F 恒可放）"]
		_lock_summary_label.add_theme_color_override("font_color", Color(0.45, 0.94, 1.0) if any_locked else Color(1.0, 0.56, 0.42))


func _update_slot_pill(slot: String, s_name: String, s_range: float, is_domain: bool, locked: bool, cd_left: float) -> void:
	var t_lbl: Label = _slot_titles.get(slot) as Label
	var r_lbl: Label = _slot_ranges.get(slot) as Label
	var s_lbl: Label = _slot_statuses.get(slot) as Label
	var panel: PanelContainer = _slot_panels.get(slot) as PanelContainer
	if is_instance_valid(t_lbl):
		t_lbl.text = "[%s] %s" % [slot, s_name]
	if is_instance_valid(r_lbl):
		r_lbl.text = ("半径 %.1fm" if is_domain else "射程 %.1fm") % s_range
	if is_instance_valid(s_lbl):
		var txt: String = "领域恒可放" if is_domain else ("可锁定" if locked else "超距未锁")
		if cd_left > 0.05:
			txt += " · CD %.1fs" % cd_left
		s_lbl.text = txt
		var col: Color = Color(1.0, 0.86, 0.36) if is_domain else (Color(0.38, 0.96, 0.72) if locked else Color(1.0, 0.46, 0.42))
		s_lbl.add_theme_color_override("font_color", col)
	if is_instance_valid(panel):
		var border_c: Color = (SLOT_COLORS[slot] as Color) if (is_domain or locked) else Color(0.65, 0.28, 0.28, 0.85)
		var bg_c: Color = Color(0.08, 0.11, 0.18, 0.86) if (is_domain or locked) else Color(0.16, 0.08, 0.10, 0.82)
		panel.add_theme_stylebox_override("panel", _make_box(bg_c, border_c, 2, 8))


func _build_top_bar(root: Control) -> void:
	var bar: PanelContainer = _make_panel(root, Control.PRESET_TOP_WIDE, Rect2(14.0, 10.0, -14.0, 96.0),
		Color(0.06, 0.08, 0.14, 0.84), Color(0.30, 0.68, 0.96, 0.70), 2, 10)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	bar.add_child(vbox)
	var row1: HBoxContainer = HBoxContainer.new()
	row1.add_theme_constant_override("separation", 14)
	vbox.add_child(row1)
	row1.add_child(_make_label("技能范围 Demo（隔离体验版）", 17, Color(0.95, 0.97, 1.0)))
	_dist_label = _make_label("目标距离: 14.0m", 18, Color(0.42, 0.96, 0.62))
	row1.add_child(_dist_label)
	_lock_summary_label = _make_label("小鲸鲸 | 技能可锁定", 14, Color(0.45, 0.94, 1.0))
	_lock_summary_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row1.add_child(_lock_summary_label)
	var rst_btn: Button = _make_btn("重置", Color(0.46, 0.72, 1.0))
	rst_btn.pressed.connect(func() -> void: reset_requested.emit())
	row1.add_child(rst_btn)
	var esc_btn: Button = _make_btn("Esc 退出", Color(0.92, 0.40, 0.40))
	esc_btn.pressed.connect(func() -> void: exit_requested.emit())
	row1.add_child(esc_btn)

	var row2: HBoxContainer = HBoxContainer.new()
	row2.add_theme_constant_override("separation", 8)
	vbox.add_child(row2)
	row2.add_child(_make_label("目标距离滑杆:", 13, Color(0.82, 0.88, 0.96)))
	_dist_slider = HSlider.new()
	_dist_slider.min_value = 3.0
	_dist_slider.max_value = 44.0
	_dist_slider.step = 0.5
	_dist_slider.value = 14.0
	_dist_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_dist_slider.custom_minimum_size = Vector2(200.0, 24.0)
	_dist_slider.value_changed.connect(func(v: float) -> void:
		if not _slider_syncing:
			distance_slider_changed.emit(v))
	row2.add_child(_dist_slider)
	for item: Array in DIST_PRESETS:
		var d_val: float = float(item[0])
		var p_btn: Button = _make_btn(str(item[1]), Color(0.36, 0.62, 0.92))
		p_btn.pressed.connect(func() -> void: distance_preset_selected.emit(d_val))
		row2.add_child(p_btn)


func _build_side_panel(root: Control) -> void:
	var panel: PanelContainer = _make_panel(root, Control.PRESET_TOP_LEFT, Rect2(14.0, 108.0, 310.0, 358.0),
		Color(0.06, 0.08, 0.14, 0.80), Color(0.32, 0.48, 0.72, 0.65), 1, 10)
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 7)
	panel.add_child(vbox)
	_mode_btn = _make_btn("模式 A（推荐）：超距自由直发", Color(0.28, 0.88, 0.72))
	_mode_btn.pressed.connect(func() -> void: mode_toggled.emit())
	vbox.add_child(_mode_btn)
	_domain_btn = _make_btn("领域：封闭结界 17.5m", Color(1.0, 0.80, 0.28))
	_domain_btn.pressed.connect(func() -> void: domain_toggled.emit())
	vbox.add_child(_domain_btn)
	vbox.add_child(_make_label("切换体验角色 (Tab):", 13, Color(0.84, 0.88, 0.96)))
	var grid: GridContainer = GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	vbox.add_child(grid)
	for pair: Array in CHAR_BUTTONS:
		var cid: String = str(pair[0])
		var cbtn: Button = _make_btn(str(pair[1]), Color(0.38, 0.42, 0.52))
		cbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cbtn.pressed.connect(func() -> void: character_selected.emit(cid))
		grid.add_child(cbtn)
		_char_btns[cid] = cbtn
	var legend: Label = _make_label(
		"地面环: Q青 / E橙 / R紫 / F虚线领域\nWASD移动 · 空格跳 · 右键/方向键转镜\n滚轮缩放 · Q/E/R技能 · F领域 · 1-4距离",
		12, Color(0.76, 0.83, 0.94))
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(legend)


func _build_toast(root: Control) -> void:
	_toast_panel = _make_panel(root, Control.PRESET_CENTER_TOP, Rect2(-260.0, 108.0, 260.0, 152.0),
		Color(0.05, 0.07, 0.13, 0.90), Color(1.0, 0.84, 0.36, 0.85), 2, 10)
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_panel.visible = false
	_toast_label = _make_label("", 16, Color(1.0, 0.92, 0.55))
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_panel.add_child(_toast_label)


func _build_bottom_skills(root: Control) -> void:
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	hbox.offset_left = 120.0
	hbox.offset_top = -104.0
	hbox.offset_right = -120.0
	hbox.offset_bottom = -14.0
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 12)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(hbox)
	for slot: String in SLOT_KEYS:
		var panel: PanelContainer = PanelContainer.new()
		panel.custom_minimum_size = Vector2(185.0, 82.0)
		panel.add_theme_stylebox_override("panel", _make_box(Color(0.08, 0.11, 0.18, 0.86), SLOT_COLORS[slot] as Color, 2, 8))
		hbox.add_child(panel)
		_slot_panels[slot] = panel
		var btn: Button = Button.new()
		btn.flat = true
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var s_copy: String = slot
		btn.pressed.connect(func() -> void: skill_clicked.emit(s_copy))
		panel.add_child(btn)
		var vb: VBoxContainer = VBoxContainer.new()
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", 3)
		panel.add_child(vb)
		var t_lbl: Label = _make_label("[%s]" % slot, 15, SLOT_COLORS[slot] as Color)
		var r_lbl: Label = _make_label("射程 --", 12, Color(0.82, 0.88, 0.96))
		var st_lbl: Label = _make_label("可锁定", 13, Color(0.38, 0.96, 0.72))
		for l: Label in [t_lbl, r_lbl, st_lbl]:
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			l.mouse_filter = Control.MOUSE_FILTER_IGNORE
			vb.add_child(l)
		_slot_titles[slot] = t_lbl
		_slot_ranges[slot] = r_lbl
		_slot_statuses[slot] = st_lbl


func _make_panel(root: Control, preset: Control.LayoutPreset, rect: Rect2, bg: Color, border: Color, bw: int, rad: int) -> PanelContainer:
	var p: PanelContainer = PanelContainer.new()
	p.set_anchors_preset(preset)
	p.offset_left = rect.position.x
	p.offset_top = rect.position.y
	p.offset_right = rect.size.x
	p.offset_bottom = rect.size.y
	p.add_theme_stylebox_override("panel", _make_box(bg, border, bw, rad))
	root.add_child(p)
	return p


func _make_label(txt: String, size_px: int, col: Color) -> Label:
	var l: Label = Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", col)
	return l


func _make_btn(txt: String, accent: Color) -> Button:
	var b: Button = Button.new()
	b.text = txt
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 13)
	_apply_btn_accent(b, accent)
	return b


func _apply_btn_accent(b: Button, accent: Color) -> void:
	b.add_theme_stylebox_override("normal", _make_box(Color(0.10, 0.13, 0.21, 0.92), accent, 1, 6))
	b.add_theme_stylebox_override("hover", _make_box(Color(0.16, 0.22, 0.34, 0.96), accent.lightened(0.2), 2, 6))
	b.add_theme_stylebox_override("pressed", _make_box(Color(0.08, 0.10, 0.16, 0.96), accent, 2, 6))


func _make_box(bg: Color, border: Color, border_w: int, radius: int) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_w)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(7)
	return sb
