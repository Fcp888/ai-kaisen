extends RefCounted
## 顶栏的装配结果只在构建时使用。节点归场景树，信号和长期引用归 HUD。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const CombatHealthBar = preload("res://scripts/ui/hud/CombatHealthBar.gd")
const SlantedMeterBar = preload("res://scripts/ui/hud/SlantedMeterBar.gd")
const FighterHeader = preload("res://scripts/ui/hud/FighterHeader.gd")
const DomainClashBar = preload("res://scripts/ui/hud/DomainClashBar.gd")

var top_container: HBoxContainer
var mid_panel: PanelContainer
var left_header: FighterHeader
var right_header: FighterHeader
var p1_hp: CombatHealthBar
var p2_hp: CombatHealthBar
var p1_hp_ghost: ProgressBar
var p2_hp_ghost: ProgressBar
var p1_mp: SlantedMeterBar
var p1_ult: SlantedMeterBar
var p2_ult: SlantedMeterBar
var timer_label: Label
var ping_label: Label
var settings_btn: Button
var help_btn: Button
var touch_mute_btn: Button
var domain_clash_bar: DomainClashBar

func build(root: Control, settings_text: String, help_text: String, ping_color: Color) -> void:
	var top := HBoxContainer.new()
	top_container = top
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 36; top.offset_right = -36; top.offset_top = 20; top.offset_bottom = 110
	top.add_theme_constant_override("separation", 24)
	root.add_child(top)
	_build_left(top)
	_build_clock(top, ping_color)
	_build_right(top, settings_text, help_text)
	# 阵法对顶拉锯条：居中偏上，计时器正下方（top: 98..140px）
	domain_clash_bar = DomainClashBar.new()
	domain_clash_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	domain_clash_bar.offset_left = -320.0; domain_clash_bar.offset_right = 320.0
	domain_clash_bar.offset_top = 98.0; domain_clash_bar.offset_bottom = 140.0
	domain_clash_bar.visible = false
	root.add_child(domain_clash_bar)

func _build_left(top: HBoxContainer) -> void:
	# P1 信息（主血条立即缩短 + 暖黄残影延迟追上）
	var left_box := VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_header = FighterHeader.new(false, _make_domain_badge(), _make_status_badge())
	left_header.title.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	left_header.title.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	left_header.title.add_theme_constant_override("outline_size", 3)
	left_box.add_child(left_header)
	# 兼容字段：旧残影条隐藏保留（真实残影由 CombatHealthBar 内部三层残影精确绘制）
	p1_hp_ghost = HudMeters.make_ghost_bar(Color(1.0, 0.82, 0.35, 0.85))
	p1_hp_ghost.visible = false
	p1_hp = _make_combat_hp(Color(0.22, 0.82, 1.0), false)
	left_box.add_child(_stack_hp_bar(p1_hp_ghost, p1_hp))
	var p1_sub := HBoxContainer.new()
	p1_sub.add_theme_constant_override("separation", 6)
	p1_mp = _make_slanted_meter(Color(0.32, 0.56, 1.0), false, false)
	p1_ult = _make_slanted_meter(Color(1.0, 0.78, 0.18), false, true)
	p1_sub.add_child(p1_mp); p1_sub.add_child(p1_ult)
	left_box.add_child(p1_sub)
	top.add_child(left_box)

func _build_clock(top: HBoxContainer, ping_color: Color) -> void:
	# 中央计时徽章（金边深色玻璃徽章：计时 + 角斗场状态/局域网 Ping，在任何特效下都清晰！）
	mid_panel = PanelContainer.new()
	mid_panel.custom_minimum_size = Vector2(192 if NetworkManager.is_lan_active() else 156, 66)
	mid_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var mp_st := HudStyle.frame(Color(0.032, 0.050, 0.105, 0.90), Color(0.95, 0.80, 0.36, 0.78), 2, 12)
	mp_st.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	mp_st.shadow_size = 5
	mid_panel.add_theme_stylebox_override("panel", mp_st)
	var mid := VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 0)
	timer_label = HudStyle.centered_label(28)
	timer_label.text = "00:00"
	timer_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.82))
	timer_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.90))
	timer_label.add_theme_constant_override("outline_size", 3)
	mid.add_child(timer_label)
	ping_label = HudStyle.centered_label(12)
	ping_label.add_theme_color_override("font_color", ping_color)
	ping_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.86))
	ping_label.add_theme_constant_override("outline_size", 2)
	mid.add_child(ping_label)
	mid_panel.add_child(mid)
	top.add_child(mid_panel)

func _build_right(top: HBoxContainer, settings_text: String, help_text: String) -> void:
	# P2 信息（主血条立即缩短 + 白红残影延迟追上）
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p2_name_row := HBoxContainer.new()
	p2_name_row.add_theme_constant_override("separation", 10)
	right_header = FighterHeader.new(true, _make_domain_badge(), _make_status_badge())
	right_header.title.add_theme_color_override("font_color", Color(1.0, 0.94, 0.94))
	right_header.title.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	right_header.title.add_theme_constant_override("outline_size", 3)
	p2_name_row.add_child(right_header)
	var p2_btn_gap := Control.new()
	p2_btn_gap.custom_minimum_size = Vector2(12, 0)
	p2_btn_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p2_name_row.add_child(p2_btn_gap)
	# 同一行由容器分配宽度，领域徽章出现时仍保留按钮位置。
	settings_btn = HudStyle.action_button(settings_text)
	p2_name_row.add_child(settings_btn)
	help_btn = HudStyle.action_button(help_text)
	p2_name_row.add_child(help_btn)
	touch_mute_btn = HudStyle.action_button("")
	touch_mute_btn.name = "TouchMuteButton"
	touch_mute_btn.custom_minimum_size = Vector2(44, 42)
	touch_mute_btn.visible = false
	p2_name_row.add_child(touch_mute_btn)
	right_box.add_child(p2_name_row)
	p2_hp_ghost = HudMeters.make_ghost_bar(Color(1.0, 0.60, 0.50, 0.85))
	p2_hp_ghost.visible = false
	p2_hp = _make_combat_hp(Color(1.0, 0.34, 0.38), true)
	right_box.add_child(_stack_hp_bar(p2_hp_ghost, p2_hp))
	p2_ult = _make_slanted_meter(Color(1.0, 0.65, 0.20), true, true)
	right_box.add_child(p2_ult)
	top.add_child(right_box)

static func _make_combat_hp(fill_col: Color, right_side: bool) -> CombatHealthBar:
	var bar := CombatHealthBar.new()
	bar.is_right_side = right_side
	bar.custom_minimum_size = Vector2(0, 28)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar._init_styles(fill_col)
	return bar

static func _make_slanted_meter(fill_col: Color, right_side: bool, sweep_enabled: bool) -> SlantedMeterBar:
	var bar := SlantedMeterBar.new()
	bar.is_right_side = right_side
	bar.sweep_enabled = sweep_enabled
	# 最小宽度由同列的 FighterHeader 保证，避免 P1 两条副槽在窄屏联机时强占 366px。
	bar.custom_minimum_size = Vector2(0, 13)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar._init_styles(fill_col)
	return bar

## 将主血条 + 残影条叠放为一个控件（残影在下层）
static func _stack_hp_bar(ghost: ProgressBar, main: ProgressBar) -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, 28)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ghost.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(ghost)
	wrap.add_child(main)
	return wrap

static func _make_domain_badge() -> PanelContainer:
	var badge := PanelContainer.new()
	badge.visible = false
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var st := HudStyle.frame(Color(0.035, 0.055, 0.105, 0.93), Color(0.90, 0.75, 0.36, 0.95), 1, 4, 6, 1)
	st.shadow_color = Color(0.0, 0.0, 0.0, 0.36)
	st.shadow_size = 2
	badge.add_theme_stylebox_override("panel", st)
	var lb := Label.new()
	lb.name = "DomainText"
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.clip_text = true
	lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 13)
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 3)
	badge.add_child(lb)
	badge.set_meta("_badge_label", lb)
	return badge

static func _make_status_badge() -> PanelContainer:
	var badge := _make_domain_badge()
	var label := badge.get_node("DomainText") as Label
	label.name = "StatusText"
	label.add_theme_font_size_override("font_size", 12)
	var style := badge.get_theme_stylebox("panel") as StyleBoxFlat
	style.content_margin_left = 5
	style.content_margin_right = 5
	badge.set_meta("_badge_label", label)
	return badge

static func set_header_text(label: Label, value: String) -> void:
	if not is_instance_valid(label) or label.text == value:
		return
	label.text = value
	# clip_text 允许缩窄，文字变化未必会改变最小宽度。
	var header := label.get_parent()
	if header is PanelContainer:
		header = header.get_parent()
	if header is FighterHeader:
		header.queue_sort()

static func update_status_badge(badge: PanelContainer, fighter: FighterController) -> void:
	if not is_instance_valid(badge):
		return
	if not is_instance_valid(fighter) or fighter.is_dead or fighter.hp <= 0.0:
		if badge.visible:
			badge.hide()
		return
	var silence := fighter.silence_timer > 0.05
	var overload := fighter.overload_timer > 0.05
	var shield := fighter.shield_timer > 0.05
	if not (silence or overload or shield):
		if badge.visible:
			badge.hide()
		return
	var text := ""
	if silence:
		text = "封禁 %.1fs" % fighter.silence_timer
	if overload:
		text = ("过载 %.1fs" % fighter.overload_timer) if text.is_empty() else ("%s · 过载 %.1fs" % [text, fighter.overload_timer])
	if shield:
		text = ("护盾 %.1fs" % fighter.shield_timer) if text.is_empty() else ("%s · 护盾 %.1fs" % [text, fighter.shield_timer])
	var accent := Color("#8EF5DA")
	if silence:
		accent = Color("#FF697B")
	elif overload:
		accent = Color("#52D6FF")
	var label: Label = badge.get_meta("_badge_label", null) as Label
	if not is_instance_valid(label):
		label = badge.get_node_or_null("StatusText") as Label
	if label == null:
		if badge.visible:
			badge.hide()
		return
	set_header_text(label, text)
	var style := badge.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null and style.border_color != accent:
		style.border_color = accent
		label.add_theme_color_override("font_color", accent)
	if not badge.visible:
		badge.show()

## ArenaMain 同时传入结界类型和长描述。对顶时只有领域名，原样保留。
static func _compact_domain_text(text: String) -> String:
	match text:
		"已脱离封闭结界范围":
			return "结界外"
		"已脱离开放领域范围":
			return "领域外"
	if text.begins_with("【") and text.ends_with("】阵主"):
		return "阵主"
	# 圈内提示只留实际效果，例如「算力碾压 · 过载缓速」。
	return text.get_slice(" · ", 1) if text.contains(" · ") else text

static func update_domain_badge(badge: PanelContainer, text: String, col: Color, time_left: float, barrier_tag: String) -> void:
	if not is_instance_valid(badge):
		return
	var lb: Label = badge.get_meta("_badge_label", null) as Label
	if not is_instance_valid(lb):
		lb = badge.get_node_or_null("DomainText") as Label
	if text.is_empty() or lb == null:
		if badge.visible:
			badge.visible = false
		return
	var urgent := time_left > 0.0 and time_left <= 1.25
	var st: StyleBoxFlat = badge.get_theme_stylebox("panel") as StyleBoxFlat
	if st != null:
		var bg := Color(col.r * 0.16, col.g * 0.16, col.b * 0.16, 0.94)
		var border := Color("#FFB84D") if urgent else Color(col.r, col.g, col.b, 0.95)
		if st.bg_color != bg:
			st.bg_color = bg
		if st.border_color != border:
			st.border_color = border
	var display := text
	if not barrier_tag.is_empty():
		display = "[%s] %s" % [barrier_tag, _compact_domain_text(text)]
	if time_left >= 0.0:
		display += " · %.1fs" % maxf(0.0, time_left)
	set_header_text(lb, display)
	var font_color := Color("#FFE3A3") if urgent else col.lightened(0.58)
	if lb.get_theme_color("font_color") != font_color:
		lb.add_theme_color_override("font_color", font_color)
	if not badge.visible:
		badge.visible = true
