extends RefCounted
## 常驻的操作说明。开关请求交回主菜单，统一处理弹窗互斥和拖拽取消。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")

var guide_overlay: ColorRect
var guide_btn: Button
var guide_close: Button

func toggle() -> void:
	guide_overlay.visible = not guide_overlay.visible
	if guide_overlay.visible:
		guide_close.text = MenuStyle.modal_close_text()
		guide_close.grab_focus()
	else:
		guide_btn.grab_focus()

func build(root: Control, fit_card: Callable, toggle_guide: Callable) -> void:
	guide_overlay = ColorRect.new()
	guide_overlay.name = "GuideOverlay"
	guide_overlay.color = Color("#020615bc")
	guide_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	guide_overlay.hide()
	root.add_child(guide_overlay)
	guide_overlay.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			toggle_guide.call()
	)
	var card: PanelContainer = MenuStyle.modal_card(guide_overlay, fit_card)
	var frame := MenuStyle.style_box(Color("#0b1428"), Color("#487e9e"), 1, 16)
	frame.set_content_margin_all(20)
	card.add_theme_stylebox_override("panel", frame)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	card.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var gold := Color("#ffdb83")
	var ink := Color("#e5efff")
	var cyan := Color("#8edfff")
	MenuStyle.make_label(header, "操作说明", 22, gold).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_close = Button.new()
	guide_close.text = MenuStyle.modal_close_text()
	guide_close.custom_minimum_size = Vector2(108, 44 if MenuStyle.is_touch_input_active() else 0)
	MenuStyle.style_button(guide_close, Color("#142540"), Color("#214060"), Color("#417491"), cyan)
	guide_close.pressed.connect(toggle_guide)
	header.add_child(guide_close)
	for direction in ["next", "previous", "neighbor_left", "neighbor_right", "neighbor_top", "neighbor_bottom"]:
		guide_close.set("focus_" + direction, NodePath("."))

	MenuStyle.make_label(body, "键位速查    ·    WASD 移动     空格 跳跃     Shift 闪避     F1 战斗速查", 17, cyan)
	var keys := GridContainer.new()
	keys.columns = 7
	keys.add_theme_constant_override("h_separation", 8)
	body.add_child(keys)
	for row in [
		["预设", "普攻", "技能 1", "技能 2", "技能 3", "领域", "切换锁定"],
		["小键盘", "4", "5", "7", "6", "8", "9"],
		["笔记本", "J", "Q", "E", "R", "F", "Tab"],
	]:
		for i in range(row.size()):
			var cell := MenuStyle.make_label(keys, row[i], 16, gold if i == 0 else ink)
			cell.custom_minimum_size.x = 90
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(HSeparator.new())
	MenuStyle.make_label(body, "4 人局域网    ·    三步开战", 18, cyan)
	MenuStyle.make_label(body, "1    连接同一 WiFi，进入「局域网联机」。房主点「创建房间」。\n2    房主选 2v2 或 4 人混战。其他玩家在列表中点房间加入。\n3    各自选好角色，房主点「开始联机对战」。空位由 AI 补齐。", 15, ink)
	body.add_child(HSeparator.new())
	MenuStyle.make_label(body, "对战与训练", 18, cyan)
	MenuStyle.make_label(body, "三局两胜 Bo3　先赢两局获胜。\n训练场　　　 实时 DPS / 零 CD / 木桩 3 模式\n极限闪避 (+18 MP / +10 能量)　看准命中前一刻按 Shift。\n弹道对拼　　 迎着来弹发射，让双方弹道相撞。\n蹬墙跳　　　 攀墙时按空格反跳，离墙后还能再跳一次。\n散热核爆炸　 把对手引到核心旁，拉开距离再打破核心，小心误伤队友。\n双领域对顶　 对手开领域后跟着展开领域，抢在 5 秒内打出伤害，推进分界线。", 15, ink)
