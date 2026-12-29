extends RefCounted
## 战斗速查和悬浮提示共用技能说明，弹窗开关及输入拦截由 HUD 控制。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const HudSkillFan = preload("res://scripts/ui/hud/HudSkillFan.gd")

var tip_card: PanelContainer
var tip_title: Label
var tip_body: Label
var help_card: PanelContainer
var help_keys: Label
var close_button: Button

func build(root: Control, modal_root: Control, skill_rows: Dictionary) -> void:
	tip_card = PanelContainer.new()
	root.add_child(tip_card)
	var tip := _card_box(tip_card, 342)
	tip_title = _card_line(tip, 17, HudStyle.LOCK_COLOR)
	tip_body = _card_line(tip, 15, Color.WHITE)
	help_card = PanelContainer.new()
	help_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var help_style := HudStyle.gold_frame(Color("#0c111ef0"), 18, 24)
	help_card.add_theme_stylebox_override("panel", help_style)
	help_card.hide()
	modal_root.add_child(help_card)
	help_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	help_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	var guide := VBoxContainer.new()
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide.custom_minimum_size.x = 660
	guide.add_theme_constant_override("separation", 6)
	help_card.add_child(guide)
	var guide_hdr := HBoxContainer.new()
	guide.add_child(guide_hdr)
	var guide_title := Label.new()
	guide_title.text = "战斗速查  ·  [F1] / [Esc] 关闭"
	guide_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_title.add_theme_font_size_override("font_size", 20)
	guide_title.add_theme_color_override("font_color", HudStyle.LOCK_COLOR)
	guide_hdr.add_child(guide_title)
	close_button = HudStyle.action_button("关闭")
	guide_hdr.add_child(close_button)
	for slot in ["attack", "Q", "E", "R", "F"]:
		skill_rows[slot] = [_card_line(guide, 15, HudStyle.LOCK_COLOR), _card_line(guide, 13, Color("#edf3ff"))]
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(0.86, 0.72, 0.36, 0.35)
	guide.add_child(sep)
	help_keys = _card_line(guide, 13, Color("#9fdfff"))
	var crystal_tip := _card_line(guide, 12, Color("#ffe08a"))
	crystal_tip.name = "CrystalPickupTip"
	crystal_tip.text = "提示：打碎晶柱掉落黄(+能量) / 绿(+生命) / 蓝(+法力) 小晶石，走近即可拾取！"
	crystal_tip.autowrap_mode = TextServer.AUTOWRAP_OFF
	crystal_tip.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	help_card.anchor_left = 0.5
	help_card.anchor_right = 0.5
	help_card.anchor_top = 0.5
	help_card.anchor_bottom = 0.5
	reset_rect(help_card)

static func reset_rect(panel: PanelContainer) -> void:
	panel.offset_left = -354.0
	panel.offset_right = 354.0
	panel.offset_top = -205.0
	panel.offset_bottom = 205.0

static func _card_box(panel: PanelContainer, width: int) -> VBoxContainer:
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", HudStyle.gold_frame(Color("#0c111ef0"), 12))
	panel.hide()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size.x = width
	box.add_theme_constant_override("separation", 7)
	panel.add_child(box)
	return box

static func _card_line(box: VBoxContainer, points: int, ink: Color) -> Label:
	var line := Label.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_size_override("font_size", points)
	line.add_theme_color_override("font_color", ink)
	box.add_child(line)
	return line

static func refresh(skill_rows: Dictionary, bound_char_id: String, info: Dictionary, help_keys: Label, first_hint: Label) -> void:
	var domain: Dictionary = GameState.get_domain(bound_char_id) if not info.is_empty() else {}
	var skills: Dictionary = info.get("skills", {})
	for slot in skill_rows:
		var data: Dictionary = skills.get(slot, {})
		var action := str(HudSkillFan.SLOT_ACTIONS.get(slot, "attack"))
		var title := str(data.get("name", slot))
		var body := str(data.get("desc", "暂无技能说明"))
		if slot == "attack":
			title = str(data.get("name", "普攻"))
			body = str(data.get("desc", "连续出招打出四段体术，末段将对手击飞。"))
		elif slot == "F":
			title = "领域 · " + str(data.get("name", domain.get("name", "展开")))
			body = str(data.get("desc", domain.get("effect_tag", "蓄满能量后展开领域。")))
		var cost := str(data.get("cost", 0 if slot == "attack" else "—"))
		var cd := str(data.get("cd", 0 if slot == "attack" else "—"))
		var stats := "%s MP  ·  CD %s%s" % [cost, cd, "s" if cd != "—" else ""]
		if data.has("ult_req"):
			stats += "  ·  能量 %s" % data.ult_req
		skill_rows[slot][0].text = "[%s]  %s    ·    %s" % [HudSkillFan.format_disc_keys(action, 4), title, stats]
		skill_rows[slot][1].text = body
	help_keys.text = first_hint.text + "\nEsc  菜单 / 设置    ·    F1  战斗速查"
