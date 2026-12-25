extends CanvasLayer
class_name HUD
## 动漫格斗风 HUD：双血条/蓝条/大招能量/技能CD/准星/连击/状态警示/局域网Ping/结算弹窗

signal rematch_pressed()
signal menu_pressed()

var p1: FighterController = null
var p2: FighterController = null

var p1_hp: ProgressBar
var p2_hp: ProgressBar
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

func _ready() -> void:
	_build_ui()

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

func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 顶部血条区
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 36; top.offset_right = -36; top.offset_top = 20; top.offset_bottom = 110
	top.add_theme_constant_override("separation", 24)
	root.add_child(top)

	# P1 信息
	var left_box := VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_name = Label.new()
	p1_name.add_theme_font_size_override("font_size", 22)
	p1_name.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	left_box.add_child(p1_name)
	p1_hp = _make_bar(Color(0.08, 0.1, 0.16, 0.85), Color(0.22, 0.82, 1.0), Vector2(0, 26))
	left_box.add_child(p1_hp)
	var p1_sub := HBoxContainer.new()
	p1_mp = _make_bar(Color(0.06, 0.08, 0.14, 0.8), Color(0.32, 0.56, 1.0), Vector2(200, 12))
	p1_mp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_ult = _make_bar(Color(0.10, 0.06, 0.14, 0.8), Color(1.0, 0.78, 0.18), Vector2(180, 12))
	p1_ult.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_sub.add_child(p1_mp); p1_sub.add_child(p1_ult)
	left_box.add_child(p1_sub)
	top.add_child(left_box)

	# 中央计时器与 Ping（深色半透明徽章框，在任何特效下都清晰！）
	var mid_panel := PanelContainer.new()
	mid_panel.custom_minimum_size = Vector2(142, 62)
	var mp_st := StyleBoxFlat.new()
	mp_st.bg_color = Color(0.04, 0.06, 0.12, 0.82)
	mp_st.border_color = Color(0.45, 0.78, 1.0, 0.55)
	mp_st.set_border_width_all(1); mp_st.set_corner_radius_all(10)
	mid_panel.add_theme_stylebox_override("panel", mp_st)
	var mid := VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	timer_label = Label.new()
	timer_label.text = "00:00"
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_size_override("font_size", 28)
	timer_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.80))
	mid.add_child(timer_label)
	ping_label = Label.new()
	ping_label.text = "单人模式"
	ping_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ping_label.add_theme_font_size_override("font_size", 13)
	ping_label.add_theme_color_override("font_color", Color(0.65, 0.92, 1.0))
	mid.add_child(ping_label)
	mid_panel.add_child(mid)
	top.add_child(mid_panel)

	# P2 信息
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p2_name = Label.new()
	p2_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_name.add_theme_font_size_override("font_size", 22)
	p2_name.add_theme_color_override("font_color", Color(1.0, 0.94, 0.94))
	right_box.add_child(p2_name)
	p2_hp = _make_bar(Color(0.08, 0.1, 0.16, 0.85), Color(1.0, 0.34, 0.38), Vector2(0, 26))
	p2_hp.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	right_box.add_child(p2_hp)
	p2_ult = _make_bar(Color(0.10, 0.06, 0.14, 0.8), Color(1.0, 0.65, 0.20), Vector2(0, 12))
	p2_ult.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	right_box.add_child(p2_ult)
	top.add_child(right_box)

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

	# 底部技能栏（Q / E / R / F + 操作速查）
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 36; bottom.offset_right = -36; bottom.offset_bottom = -18; bottom.offset_top = -132
	bottom.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(bottom)

	var skill_row := HBoxContainer.new()
	skill_row.alignment = BoxContainer.ALIGNMENT_CENTER
	skill_row.add_theme_constant_override("separation", 14)
	bottom.add_child(skill_row)

	for slot in ["Q", "E", "R", "F"]:
		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(180 if slot == "F" else 148, 72)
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
		k_lb.add_theme_font_size_override("font_size", 18)
		var cd_lb := Label.new()
		cd_lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cd_lb.add_theme_font_size_override("font_size", 14)
		cd_lb.add_theme_color_override("font_color", Color(0.75, 0.88, 1.0))
		vb.add_child(k_lb); vb.add_child(cd_lb)
		card.add_child(vb)
		skill_row.add_child(card)
		skill_cards[slot] = {"panel": card, "style": st, "title": k_lb, "sub": cd_lb}

	var hint_bg := PanelContainer.new()
	var hst := StyleBoxFlat.new()
	hst.bg_color = Color(0.04, 0.06, 0.12, 0.78)
	hst.set_corner_radius_all(8)
	hst.content_margin_left = 14; hst.content_margin_right = 14
	hst.content_margin_top = 4; hst.content_margin_bottom = 4
	hint_bg.add_theme_stylebox_override("panel", hst)
	hint_bg.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var hint := Label.new()
	hint.text = "WASD 移动 · 空格二段跳 · Shift 闪避无敌 · 左键/J 体术4连击 · Q/E/R/F 技能与大招 · Tab 切换锁定 · ESC 返回"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0, 0.95))
	hint_bg.add_child(hint)
	bottom.add_child(hint_bg)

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

func bind_fighters(fp1: FighterController, fp2: FighterController) -> void:
	p1 = fp1; p2 = fp2
	var c1 := GameState.get_char(p1.char_id)
	var c2 := GameState.get_char(p2.char_id)
	p1_name.text = c1["name"]
	p2_name.text = c2["name"]
	var me := p1 if p1.is_local_player else p2
	me.combo_changed.connect(func(c): combo_label.text = ("%d COMBO!" % c) if c >= 2 else "")
	var mc := GameState.get_char(me.char_id)
	for slot in ["Q", "E", "R", "F"]:
		skill_cards[slot]["title"].text = "[%s] %s" % [slot, mc["skills"][slot]["name"]]

func _process(delta: float) -> void:
	if p1 and is_instance_valid(p1):
		p1_hp.max_value = p1.max_hp; p1_hp.value = p1.hp
		p1_mp.max_value = p1.max_mp; p1_mp.value = p1.mp
		p1_ult.max_value = p1.max_ult; p1_ult.value = p1.ult
	if p2 and is_instance_valid(p2):
		p2_hp.max_value = p2.max_hp; p2_hp.value = p2.hp
		p2_ult.max_value = p2.max_ult; p2_ult.value = p2.ult

	var me := p1 if (p1 and p1.is_local_player) else p2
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
			elif cd > 0.0:
				card["sub"].text = "冷却 %.1fs" % cd
				card["style"].bg_color = Color(0.08, 0.08, 0.12, 0.72)
			else:
				card["sub"].text = "★ 大招就绪 ★" if slot == "F" else "就绪"
				card["style"].bg_color = Color(0.32, 0.18, 0.05, 0.95) if slot == "F" else Color(0.10, 0.22, 0.34, 0.90)

	if NetworkManager.is_lan_active():
		ping_label.text = "局域网 %d ms" % NetworkManager.current_ping_ms
	elif GameState.mode == GameState.GameMode.TRAINING:
		ping_label.text = "训练场（无限蓝）"
	else:
		ping_label.text = "1:30 角斗场"

	if banner_timer > 0.0:
		banner_timer -= delta
		if banner_timer <= 0.0:
			banner_label.text = ""

func update_timer(sec: float) -> void:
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
