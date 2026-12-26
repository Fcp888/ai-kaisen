extends CanvasLayer
class_name HUD
## 动漫格斗风 HUD（专业打磨版）：双血条（延迟残影掉血）/蓝条/大招能量/双手人体工学键位徽章/
## 技能CD/准星/连击/状态警示/局域网Ping/结算弹窗/全屏氛围暗角（封禁·算力过载·大招闪光）

signal rematch_pressed()
signal menu_pressed()

var p1: FighterController = null
var p2: FighterController = null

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
var fx_mode: int = 0            # 0=无 1=封禁猩红警戒 2=算力过载青紫脉冲+扫描线 3=大招速度线闪烁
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

	# P1 信息（主血条立即缩短 + 暖黄残影延迟追上）
	var left_box := VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_name = Label.new()
	p1_name.add_theme_font_size_override("font_size", 22)
	p1_name.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	left_box.add_child(p1_name)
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
	mid_panel.custom_minimum_size = Vector2(156, 66)
	var mp_st := StyleBoxFlat.new()
	mp_st.bg_color = Color(0.04, 0.06, 0.12, 0.86)
	mp_st.border_color = Color(1.0, 0.84, 0.35, 0.65)
	mp_st.set_border_width_all(2); mp_st.set_corner_radius_all(12)
	mp_st.shadow_color = Color(0, 0, 0, 0.5)
	mp_st.shadow_size = 4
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

	# P2 信息（主血条立即缩短 + 白红残影延迟追上）
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p2_name = Label.new()
	p2_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	p2_name.add_theme_font_size_override("font_size", 22)
	p2_name.add_theme_color_override("font_color", Color(1.0, 0.94, 0.94))
	right_box.add_child(p2_name)
	p2_hp_ghost = _make_ghost_bar(Color(1.0, 0.60, 0.50, 0.85))
	p2_hp_ghost.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	p2_hp = _make_bar(Color(0.08, 0.1, 0.16, 0.55), Color(1.0, 0.34, 0.38), Vector2(0, 26))
	p2_hp.fill_mode = ProgressBar.FILL_END_TO_BEGIN
	right_box.add_child(_stack_hp_bar(p2_hp_ghost, p2_hp))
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

	# 底部技能栏（双手舒适键位徽章 + 操作速查）
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 36; bottom.offset_right = -36; bottom.offset_bottom = -18; bottom.offset_top = -132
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
	hint_line1.add_theme_font_size_override("font_size", 12)
	hint_line1.add_theme_color_override("font_color", Color(0.88, 0.93, 1.0, 0.95))
	hint_line2 = Label.new()
	hint_line2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint_line2.add_theme_font_size_override("font_size", 12)
	hint_line2.add_theme_color_override("font_color", Color(0.72, 0.82, 0.95, 0.85))
	hint_vb.add_child(hint_line1); hint_vb.add_child(hint_line2)
	hint_bg.add_child(hint_vb)
	bottom.add_child(hint_bg)

	# 右下角快捷「键位」设置按钮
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

	# 全屏氛围暗角叠加层（封禁猩红警戒 / 算力过载青紫脉冲扫描线 / 大招速度线闪烁）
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
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (u_mode == 1) {
		// 封禁：四周淡淡猩红警戒边闪烁
		float pulse = 0.6 + 0.4 * sin(u_time * 9.0);
		col = vec3(1.0, 0.08, 0.12);
		a = vig * 0.55 * pulse * u_intensity;
	} else if (u_mode == 2) {
		// 算力过载：青紫脉冲色边 + 轻微扫描线
		float pulse = 0.6 + 0.4 * sin(u_time * 6.0);
		vec3 edge = mix(vec3(0.20, 0.85, 1.0), vec3(0.75, 0.35, 1.0), 0.5 + 0.5 * sin(u_time * 3.0));
		float scan = 0.5 + 0.5 * sin(UV.y * 420.0 + u_time * 14.0);
		col = edge;
		a = (vig * 0.50 * pulse + scan * 0.045 * vig) * u_intensity;
	} else if (u_mode == 3) {
		// 大招释放瞬间：柔和边缘速度线闪烁
		float ang = atan(c.y, c.x);
		float seg = floor((ang / 6.28318 + 0.5) * 40.0);
		float rnd = hash(vec2(seg, 1.0));
		float lines = step(0.45, rnd) * pow(max(0.0, sin(ang * 40.0)), 3.0);
		col = vec3(1.0, 0.96, 0.82);
		a = vig * lines * 0.5 * u_intensity;
	}
	COLOR = vec4(col, a);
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

func bind_fighters(fp1: FighterController, fp2: FighterController) -> void:
	p1 = fp1; p2 = fp2
	p1_ghost_val = -1.0; p2_ghost_val = -1.0
	p1_ghost_delay = 0.0; p2_ghost_delay = 0.0
	var c1 := GameState.get_char(p1.char_id)
	var c2 := GameState.get_char(p2.char_id)
	p1_name.text = c1["name"]
	p2_name.text = c2["name"]
	var me := p1 if p1.is_local_player else p2
	me.combo_changed.connect(func(c): combo_label.text = ("%d COMBO!" % c) if c >= 2 else "")
	_refresh_keybind_labels()

func _refresh_keybind_labels() -> void:
	if melee_title_label:
		melee_title_label.text = "[%s] 体术4连击" % KeybindManager.format_action_compact("attack", 3)
	var me := p1 if (p1 and p1.is_local_player) else p2
	if me and is_instance_valid(me):
		var mc := GameState.get_char(me.char_id)
		for slot in ["Q", "E", "R", "F"]:
			if skill_cards.has(slot):
				skill_cards[slot]["title"].text = "[%s] %s" % [KeybindManager.format_action_compact(SLOT_ACTIONS[slot], 3), mc["skills"][slot]["name"]]
	if hint_line1:
		hint_line1.text = "当前键位：移动 WASD/↑↓←→ · 跳 %s · 闪避 %s · 锁定 %s · Alt+鼠标 视角 · ESC 返回" % [
			KeybindManager.format_action_compact("jump", 1),
			KeybindManager.format_action_compact("dodge", 2),
			KeybindManager.format_action_compact("lock_toggle", 1),
		]
	if hint_line2:
		hint_line2.text = "普攻 [%s] · 技能1 [%s] · 技能2 [%s] · 技能3(原U) [%s] · 大招 [%s]（点右下「键位设置」随时自定义）" % [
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

## 全屏氛围暗角（供主场景调用）：
##   "ban"       被封禁沉默时屏幕四周淡淡猩红警戒边闪烁
##   "overload"  算力碾压信息过载时四周青紫脉冲色边 + 轻微扫描线
##   "ult_flash" 大招释放瞬间 0.2s 柔和边缘速度线闪烁（自动衰减）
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
		_:
			fx_mode = 0
			fx_intensity = 0.0
	fx_rect.visible = fx_mode != 0 and fx_intensity > 0.001
