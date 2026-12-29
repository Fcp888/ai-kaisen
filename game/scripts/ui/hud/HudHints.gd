extends RefCounted
## 左下角的键位提示、锁敌状态与空中资源。控件按原顺序挂到安全区。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")

## AirChargeBadge 外框三态：回满清透蓝 / 仅剩空闪柔和青金 / 全部耗尽琥珀警示。
const AIR_BORDER_FULL := Color(0.55, 0.88, 1.0, 0.52)
const AIR_BORDER_DASH_ONLY := Color(0.45, 0.92, 0.80, 0.70)
const AIR_BORDER_EMPTY := Color(1.0, 0.72, 0.28, 0.95)

var hint_bg: PanelContainer
var hint_line1: Label
var hint_line2: Label
var lock_badge: PanelContainer
var lock_badge_label: Label
var keybind_btn: Button
var camera_settings_btn: Button
var air_badge: PanelContainer
var air_badge_label: Label
var air_badge_style: StyleBoxFlat

func build(root: Control) -> void:
	_build_hints(root)
	_build_lock_badge(root)
	_build_keybind_button(root)
	_build_air_badge(root)
	_build_camera_settings_button(root)

func _build_hints(root: Control) -> void:
	# ── 左下角：低存在感精简操作提示条 + 正上方「锁敌徽章 / 键位设置」 ──
	# 全部移出屏幕正底部中央，绝不遮挡角色脚底；与右下角扇形技能盘相隔甚远。
	hint_bg = PanelContainer.new()
	hint_bg.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	hint_bg.offset_left = 24.0; hint_bg.offset_right = 520.0
	hint_bg.offset_top = -66.0; hint_bg.offset_bottom = -20.0
	hint_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hst := HudStyle.frame(Color(0.03, 0.05, 0.09, 0.56), Color(0.55, 0.72, 0.90, 0.14), 1, 6, 10, 3)
	hint_bg.add_theme_stylebox_override("panel", hst)
	var hint_vb := VBoxContainer.new()
	hint_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	hint_vb.add_theme_constant_override("separation", 2)
	hint_line1 = _hint_line(Color(0.80, 0.87, 0.95, 0.78), 0.55)
	hint_line2 = _hint_line(Color(0.68, 0.79, 0.91, 0.70), 0.50)
	hint_vb.add_child(hint_line1); hint_vb.add_child(hint_line2)
	hint_bg.add_child(hint_vb)
	root.add_child(hint_bg)

static func _hint_line(ink: Color, outline_alpha: float) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", ink)
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, outline_alpha))
	label.add_theme_constant_override("outline_size", 2)
	return label

func _build_lock_badge(root: Control) -> void:
	# 左下角提示条正上方：锁敌模式徽章 + 键位设置按钮（横向并排，互不相撞）
	lock_badge = PanelContainer.new()
	lock_badge.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	lock_badge.offset_left = 24; lock_badge.offset_top = -108; lock_badge.offset_right = 204; lock_badge.offset_bottom = -78
	lock_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	lock_badge.tooltip_text = "锁定视角：紧跟目标（滚轮 / G / 双击Tab 切人）；自由视角：鼠标自由转镜头，攻击与技能自动软锁镜头中对手（按住 Alt 呼出指针）"
	var lbs := HudStyle.frame(Color(0.14, 0.10, 0.03, 0.88), Color(1.0, 0.84, 0.30, 0.88), 1, 6, 8)
	lock_badge.add_theme_stylebox_override("panel", lbs)
	lock_badge_label = _badge_label(0.85)
	lock_badge_label.clip_text = true
	lock_badge_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lock_badge.add_child(lock_badge_label)
	root.add_child(lock_badge)

func _build_keybind_button(root: Control) -> void:
	keybind_btn = Button.new()
	keybind_btn.text = "键位设置"
	keybind_btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	keybind_btn.offset_left = 214; keybind_btn.offset_top = -108; keybind_btn.offset_right = 308; keybind_btn.offset_bottom = -78
	keybind_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	keybind_btn.focus_mode = Control.FOCUS_NONE
	keybind_btn.add_theme_font_size_override("font_size", 12)
	keybind_btn.add_theme_color_override("font_color", Color(0.80, 0.92, 1.0))
	keybind_btn.add_theme_color_override("font_hover_color", Color(0.92, 0.99, 1.0))
	keybind_btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.90, 0.60))
	var kbs := HudStyle.frame(Color(0.04, 0.09, 0.15, 0.88), Color(0.45, 0.80, 1.0, 0.72), 1, 6)
	var kbs_hover := kbs.duplicate() as StyleBoxFlat
	kbs_hover.bg_color = Color(0.08, 0.18, 0.28, 0.94)
	kbs_hover.border_color = Color(0.55, 0.90, 1.0, 0.96)
	var kbs_pressed := kbs.duplicate() as StyleBoxFlat
	kbs_pressed.bg_color = Color(0.06, 0.15, 0.22, 0.96)
	keybind_btn.add_theme_stylebox_override("normal", kbs)
	keybind_btn.add_theme_stylebox_override("hover", kbs_hover)
	keybind_btn.add_theme_stylebox_override("pressed", kbs_pressed)
	keybind_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	root.add_child(keybind_btn)

func _build_air_badge(root: Control) -> void:
	# ── 空中位移 / 连跳豆点徽章：键位按钮右侧安全空位（318..434, -108..-86，116×22）──
	# 与锁敌徽章(24..204)、键位按钮(214..308)、底部提示条(-66..-20)、左下雷达(x36..160, y≤-120)、
	# 中下体力条与右下技能轮盘均零矩形重叠；触控模式下左摇杆(中心≈128, 半径68)与左上雷达亦不相交。
	air_badge = PanelContainer.new()
	air_badge.name = "AirChargeBadge"
	air_badge.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	air_badge.offset_left = 318; air_badge.offset_top = -108; air_badge.offset_right = 434; air_badge.offset_bottom = -86
	air_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ab_st := HudStyle.frame(Color(0.03, 0.06, 0.11, 0.78), AIR_BORDER_FULL, 1, 11, 8, 0)
	air_badge.add_theme_stylebox_override("panel", ab_st)
	air_badge_style = ab_st
	air_badge_label = _badge_label(0.8)
	air_badge_label.add_theme_color_override("font_color", Color(0.80, 0.92, 1.0))
	air_badge.add_child(air_badge_label)
	root.add_child(air_badge)

func _build_camera_settings_button(root: Control) -> void:
	# ── 镜头设置快捷键钮：空中徽章右侧安全空位（444..538, -108..-78，94×30）──
	# 与锁敌徽章(24..204)、键位按钮(214..308)、空中徽章(318..434)、底部提示条(-66..-20)、
	# 左下雷达(x36..160, y≤-120) 均零矩形重叠；触控模式下与键位按钮一起自动隐藏。
	camera_settings_btn = Button.new()
	camera_settings_btn.name = "CameraSettingsHudButton"
	camera_settings_btn.text = "镜头设置"
	camera_settings_btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	camera_settings_btn.offset_left = 444; camera_settings_btn.offset_top = -108; camera_settings_btn.offset_right = 538; camera_settings_btn.offset_bottom = -78
	camera_settings_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	camera_settings_btn.focus_mode = Control.FOCUS_NONE
	camera_settings_btn.tooltip_text = "个性化镜头：人称 / 高度 / 距离 / 灵敏度 / Y 轴反转（F4 快捷开关，实时生效并保存）"
	camera_settings_btn.add_theme_font_size_override("font_size", 12)
	camera_settings_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.62))
	camera_settings_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.78))
	camera_settings_btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.84, 0.40))
	var cs := HudStyle.frame(Color(0.12, 0.09, 0.03, 0.88), Color(0.95, 0.78, 0.34, 0.72), 1, 6)
	var cs_hover := cs.duplicate() as StyleBoxFlat
	cs_hover.bg_color = Color(0.20, 0.15, 0.05, 0.94)
	cs_hover.border_color = Color(1.0, 0.88, 0.50, 0.96)
	var cs_pressed := cs.duplicate() as StyleBoxFlat
	cs_pressed.bg_color = Color(0.16, 0.12, 0.04, 0.96)
	camera_settings_btn.add_theme_stylebox_override("normal", cs)
	camera_settings_btn.add_theme_stylebox_override("hover", cs_hover)
	camera_settings_btn.add_theme_stylebox_override("pressed", cs_pressed)
	camera_settings_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	root.add_child(camera_settings_btn)

static func _badge_label(outline_alpha: float) -> Label:
	var label := HudStyle.centered_label(12)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, outline_alpha))
	label.add_theme_constant_override("outline_size", 2)
	return label

static func update_air_charges(air_label: Label, style: StyleBoxFlat, jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int) -> void:
	var mj: int = clampi(max_jumps, 0, 6)
	var jl: int = clampi(jumps_left, 0, mj)
	var md: int = clampi(max_air_dashes, 0, 6)
	var dl: int = clampi(air_dashes_left, 0, md)
	var jump_dots := ""
	for i in range(mj):
		jump_dots += "●" if i < jl else "○"
	var dash_dots := ""
	for i in range(md):
		dash_dots += "●" if i < dl else "○"
	air_label.text = ("连跳 %s  空闪 %s" % [jump_dots, dash_dots]) if md > 0 else ("连跳 %s" % jump_dots)
	air_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45) if jl == 0 else Color(0.80, 0.92, 1.0))
	# 外框三态：全部耗尽琥珀警示 / 仅剩空闪柔和青金 / 其余（含回满）清透蓝。文本格式保持不变。
	if style != null:
		var border := AIR_BORDER_FULL
		if jl == 0 and dl == 0:
			border = AIR_BORDER_EMPTY
		elif jl == 0:
			border = AIR_BORDER_DASH_ONLY
		style.border_color = border

static func refresh_lock_badge(badge: PanelContainer, label: Label, locked: bool, target_name: String = "") -> void:
	if badge == null or label == null:
		return
	var k_txt := KeybindManager.format_action_compact("lock_toggle", 2)
	var st: StyleBoxFlat = badge.get_theme_stylebox("panel") as StyleBoxFlat
	var clean_name := target_name.strip_edges()
	if locked:
		label.text = ("[%s] 锁定·%s" % [k_txt, clean_name]) if not clean_name.is_empty() else ("[%s] 已锁定对手" % k_txt)
		label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
		if st != null:
			st.bg_color = Color(0.14, 0.10, 0.03, 0.92)
			st.border_color = Color(1.0, 0.84, 0.30, 0.92)
	else:
		label.text = ("[%s] 自由·瞄准%s" % [k_txt, clean_name]) if not clean_name.is_empty() else ("[%s] 自由视角" % k_txt)
		label.add_theme_color_override("font_color", Color(0.62, 0.94, 1.0))
		if st != null:
			st.bg_color = Color(0.04, 0.11, 0.16, 0.92)
			st.border_color = Color(0.35, 0.85, 1.0, 0.92)

static func fit_hint_bg(panel: PanelContainer, first: Label, second: Label) -> void:
	if panel == null or first == null or second == null:
		return
	var tw := maxf(first.get_minimum_size().x, second.get_minimum_size().x)
	var w := clampf(tw + 24.0, 240.0, 552.0)
	panel.offset_left = 24.0
	panel.offset_right = 24.0 + w

static func refresh_key_labels(first: Label, second: Label) -> void:
	if first:
		first.text = "移动 %s%s%s%s · 跳 %s · 闪 %s · 锁 %s · 切人 滚轮/G/双击Tab · 鼠标转视角(Alt指针)" % [
			KeybindManager.format_action_compact("move_forward", 1),
			KeybindManager.format_action_compact("move_left", 1),
			KeybindManager.format_action_compact("move_back", 1),
			KeybindManager.format_action_compact("move_right", 1),
			KeybindManager.format_action_compact("jump", 1),
			KeybindManager.format_action_compact("dodge", 2),
			KeybindManager.format_action_compact("lock_toggle", 2),
		]
	if second:
		second.text = "普攻 %s · 技能 %s  %s  %s · 领域 %s" % [
			HudSkillFan.format_disc_keys("attack", 2),
			HudSkillFan.format_disc_keys("skill_q", 2),
			HudSkillFan.format_disc_keys("skill_e", 2),
			HudSkillFan.format_disc_keys("skill_r", 2),
			HudSkillFan.format_disc_keys("skill_f", 2),
		]
