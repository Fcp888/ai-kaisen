extends RefCounted
## 首页导航与当前出战角色速览。具体页面切换和开局由主菜单处理。

signal roster_requested(mode: GameState.GameMode)
signal lan_requested
signal keybinds_requested
signal quick_match_requested

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")

var page_home: Control = null
var home_cur_portrait: TextureRect = null
var home_cur_label: Label = null

func build(root: Control, input_capsule: Button) -> void:
	var compact_home := root.get_viewport().get_visible_rect().size.y < 777
	page_home = Control.new()
	page_home.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	page_home.offset_left = 54; page_home.offset_top = 74; page_home.offset_right = 474; page_home.offset_bottom = -34
	page_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(page_home)

	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.scroll_deadzone = 8
	page_home.add_child(scroll)
	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_theme_constant_override("separation", 12 if compact_home else 14)
	scroll.add_child(vb)

	_build_title(vb)
	_build_navigation(vb, input_capsule)
	_build_badge(vb)

func _build_title(vb: VBoxContainer) -> void:
	# 标题区（留白玄墨，无厚重底框）
	var t_box := VBoxContainer.new()
	t_box.add_theme_constant_override("separation", 4)
	var title := Label.new()
	title.text = "AI 拟人乱斗"
	title.add_theme_font_size_override("font_size", 52)
	title.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.12, 0.90))
	title.add_theme_constant_override("outline_size", 5)
	title.add_theme_color_override("font_shadow_color", Color(0.02, 0.04, 0.12, 0.85))
	title.add_theme_constant_override("shadow_offset_y", 4)
	t_box.add_child(title)

	var sub_row := HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 10)
	var gold_line := ColorRect.new()
	gold_line.custom_minimum_size = Vector2(36, 3)
	gold_line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gold_line.color = Color(0.95, 0.78, 0.34)
	sub_row.add_child(gold_line)
	var sub := Label.new()
	sub.text = "AI 咒术回战 · %s" % GameState.APP_VERSION
	sub.add_theme_font_size_override("font_size", 18)
	sub.add_theme_color_override("font_color", Color(1.0, 0.86, 0.42))
	sub.add_theme_color_override("font_outline_color", Color(0.04, 0.03, 0.08, 0.92))
	sub.add_theme_constant_override("outline_size", 4)
	sub_row.add_child(sub)
	t_box.add_child(sub_row)

	var slogan := Label.new()
	slogan.text = "%d 立体舞台 · 攀岩破掩体 · 2v2/4人混战 · 局域网联机" % GameState.STAGE_META.size()
	slogan.add_theme_font_size_override("font_size", 13)
	slogan.add_theme_color_override("font_color", Color(0.82, 0.92, 1.0))
	slogan.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.12, 0.88))
	slogan.add_theme_constant_override("outline_size", 3)
	t_box.add_child(slogan)
	vb.add_child(t_box)

	var gap := Control.new(); gap.custom_minimum_size = Vector2(0, 14); vb.add_child(gap)

func _build_navigation(vb: VBoxContainer, input_capsule: Button) -> void:
	# 4 张精品斜切风格导航卡片
	vb.add_child(MenuStyle.nav_card("单人对战", "选择角色 / 挑战对手与七档难度 AI", Color(0.95, 0.78, 0.34), true, func():
		roster_requested.emit(GameState.GameMode.VS_AI)
	))
	vb.add_child(MenuStyle.nav_card("训练场", "无限能量 · 自由连段与领域演练", Color(0.30, 0.84, 1.0), false, func():
		roster_requested.emit(GameState.GameMode.TRAINING)
	))
	vb.add_child(MenuStyle.nav_card("局域网联机", "同 WiFi / 热点 · 建房、发现与直连", Color(0.38, 0.92, 0.66), false, func():
		lan_requested.emit()
	))
	vb.add_child(MenuStyle.nav_card("键位设置", "小键盘默认 · 键鼠全自定义自动保存", Color(0.76, 0.64, 1.0), false, func():
		keybinds_requested.emit()
	))

	var home_tool_row := HBoxContainer.new()
	home_tool_row.add_theme_constant_override("separation", 10)
	vb.add_child(home_tool_row)
	var quit_btn := Button.new()
	quit_btn.text = "退出游戏"
	quit_btn.custom_minimum_size = Vector2(126, 40)
	quit_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	quit_btn.add_theme_font_size_override("font_size", 14)
	quit_btn.add_theme_color_override("font_color", Color(0.80, 0.84, 0.92))
	MenuStyle.style_button(quit_btn, Color(0.05, 0.06, 0.12, 0.55), Color(0.24, 0.08, 0.10, 0.85), Color(0.42, 0.48, 0.62, 0.40), Color(1.0, 0.42, 0.42, 0.85), 6)
	quit_btn.pressed.connect(func(): page_home.get_tree().quit())
	home_tool_row.add_child(quit_btn)
	input_capsule.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_tool_row.add_child(input_capsule)

	var sp := Control.new(); sp.size_flags_vertical = Control.SIZE_EXPAND_FILL; vb.add_child(sp)

func _build_badge(vb: VBoxContainer) -> void:
	# 底部当前出战速览胶囊
	var cur_card := PanelContainer.new()
	cur_card.add_theme_stylebox_override("panel", MenuStyle.style_box(Color(0.04, 0.06, 0.13, 0.78), Color(0.95, 0.78, 0.34, 0.42), 1, 10, 3))
	var cmg := MarginContainer.new()
	cmg.add_theme_constant_override("margin_left", 10); cmg.add_theme_constant_override("margin_right", 14)
	cmg.add_theme_constant_override("margin_top", 8); cmg.add_theme_constant_override("margin_bottom", 8)
	cur_card.add_child(cmg)
	var chb := HBoxContainer.new()
	chb.add_theme_constant_override("separation", 12)
	cmg.add_child(chb)
	home_cur_portrait = TextureRect.new()
	home_cur_portrait.custom_minimum_size = Vector2(46, 46)
	home_cur_portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	home_cur_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	home_cur_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	chb.add_child(home_cur_portrait)
	home_cur_label = Label.new()
	home_cur_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	home_cur_label.add_theme_font_size_override("font_size", 14)
	home_cur_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	chb.add_child(home_cur_label)
	var quick_btn := Button.new()
	quick_btn.text = "速战"
	quick_btn.custom_minimum_size = Vector2(72, 40)
	quick_btn.add_theme_font_size_override("font_size", 14)
	quick_btn.add_theme_color_override("font_color", Color(0.10, 0.07, 0.01))
	MenuStyle.style_button(quick_btn, Color(0.95, 0.78, 0.32, 0.95), Color(1.0, 0.88, 0.46, 1.0), Color(1.0, 0.92, 0.62, 0.9), Color(1.0, 0.98, 0.85, 1.0), 6)
	quick_btn.pressed.connect(func(): quick_match_requested.emit())
	chb.add_child(quick_btn)
	vb.add_child(cur_card)

func refresh_badge() -> void:
	if home_cur_label == null:
		return
	var info := GameState.get_char(GameState.local_char_id)
	home_cur_label.text = "当前出战：%s\n领域：%s" % [info["short"], info["domain"]["name"]]
	if home_cur_portrait:
		home_cur_portrait.texture = MenuStyle.load_portrait(GameState.local_char_id)
