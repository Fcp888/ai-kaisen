extends CanvasLayer
class_name KeybindPanel
## 通用自定义键位弹窗（大厅与战斗内共用；支持点击替换、添加多键、删除、冲突提示与恢复默认）

signal closed()

var backdrop: ColorRect = null
var _safe_center: CenterContainer = null
var _card_panel: PanelContainer = null
var rows_box: VBoxContainer = null
const COMBAT_ACTIONS := ["attack", "skill_q", "skill_e", "skill_r", "skill_f", "lock_toggle"]
const NUMPAD := [KEY_KP_4, KEY_KP_5, KEY_KP_7, KEY_KP_6, KEY_KP_8, KEY_KP_9]
const LAPTOP := [KEY_J, KEY_Q, KEY_E, KEY_R, KEY_F, KEY_TAB]

var conflict_label: Label
var status_label: Label = null
var _note_label: Label = null
var _preset_label: Label
var _preset_buttons: Array[Button] = []
var _footer: HFlowContainer
var _reset_all: Button

var listening_action: String = ""
var listening_idx: int = -1
var listen_armed: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	visible = false
	_build_ui()
	_apply_safe_area()
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_apply_safe_area):
		get_viewport().size_changed.connect(_apply_safe_area)
	KeybindManager.bindings_changed.connect(_rebuild_rows)

func _exit_tree() -> void:
	_cancel_listen()
	# 无条件归位：外部可能先隐藏再释放节点，此时 visible 已为 false，
	# 但 is_rebind_open 仍为 true，会让战斗输入门禁永久锁死。
	if is_instance_valid(KeybindManager):
		KeybindManager.is_rebind_open = false
	if is_instance_valid(KeybindManager) and KeybindManager.bindings_changed.is_connected(_rebuild_rows):
		KeybindManager.bindings_changed.disconnect(_rebuild_rows)
	var viewport := get_viewport()
	if is_instance_valid(viewport) and viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.disconnect(_apply_safe_area)

func _build_ui() -> void:
	backdrop = ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.02, 0.03, 0.08, 0.72)
	add_child(backdrop)

	var center := CenterContainer.new()
	_safe_center = center
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.add_child(center)

	var panel := PanelContainer.new()
	_card_panel = panel
	panel.custom_minimum_size = Vector2(920, 650)
	var pst := StyleBoxFlat.new()
	pst.bg_color = Color(0.06, 0.08, 0.16, 0.96)
	pst.border_color = Color(0.45, 0.80, 1.0, 0.78)
	pst.set_border_width_all(2)
	pst.set_corner_radius_all(16)
	pst.shadow_color = Color(0, 0, 0, 0.55)
	pst.shadow_size = 12
	panel.add_theme_stylebox_override("panel", pst)
	center.add_child(panel)

	var mg := MarginContainer.new()
	mg.add_theme_constant_override("margin_left", 24)
	mg.add_theme_constant_override("margin_right", 24)
	mg.add_theme_constant_override("margin_top", 18)
	mg.add_theme_constant_override("margin_bottom", 18)
	panel.add_child(mg)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 10)
	mg.add_child(vb)

	var header := HFlowContainer.new()
	header.add_theme_constant_override("h_separation", 12)
	vb.add_child(header)
	var title := Label.new()
	title.text = "键位设置 · 自动保存"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	header.add_child(title)
	_preset_label = Label.new()
	_preset_label.custom_minimum_size.x = 164
	_preset_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preset_label.add_theme_font_size_override("font_size", 14)
	_preset_label.add_theme_color_override("font_color", Color("#afc1d5"))
	_preset_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_child(_preset_label)
	var active := StyleBoxFlat.new()
	active.bg_color = Color("#504021")
	active.border_color = Color("#ffdb83")
	active.set_border_width_all(2)
	active.set_corner_radius_all(15)
	for laptop in [false, true]:
		var preset := Button.new()
		preset.text = "笔记本/全键预设" if laptop else "小键盘预设（默认）"
		preset.custom_minimum_size = Vector2(176, 44)
		preset.toggle_mode = true
		preset.add_theme_stylebox_override("pressed", active)
		preset.add_theme_stylebox_override("hover_pressed", active)
		preset.add_theme_color_override("font_pressed_color", active.border_color)
		preset.add_theme_color_override("font_hover_pressed_color", active.border_color)
		_preset_buttons.append(preset)
		preset.tooltip_text = "普攻 J · 技1 Q · 技2 E · 技3 R · 领域 F · 锁敌 Tab" if laptop else "普攻 小4 · 技1 小5 · 技2 小7 · 技3 小6 · 领域 小8 · 锁敌 小9"
		preset.pressed.connect(_apply_preset.bind(laptop))
		header.add_child(preset)

	var note := Label.new()
	_note_label = note
	note.text = _note_base_text()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD
	note.add_theme_font_size_override("font_size", 13)
	note.add_theme_color_override("font_color", Color(0.62, 0.88, 1.0))
	vb.add_child(note)

	var reset_hint := Label.new()
	reset_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reset_hint.text = "快捷：F2 / Backspace 重置站位 · F3 切换站位 · M 一键静音（不占用笔记本技能 3 的 R 键）"
	reset_hint.add_theme_font_size_override("font_size", 13)
	reset_hint.add_theme_color_override("font_color", Color(0.72, 0.79, 0.86))
	vb.add_child(reset_hint)

	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 42
	status_label.max_lines_visible = 2
	status_label.text = "点击任意键位开始修改（监听时按 ESC 取消）。"
	status_label.add_theme_font_size_override("font_size", 14)
	status_label.add_theme_color_override("font_color", Color(1.0, 0.86, 0.36))
	status_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vb.add_child(status_label)

	conflict_label = Label.new()
	conflict_label.add_theme_font_size_override("font_size", 15)
	conflict_label.add_theme_color_override("font_color", Color("#ffb945"))
	conflict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	conflict_label.max_lines_visible = 2
	conflict_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	conflict_label.mouse_filter = Control.MOUSE_FILTER_PASS
	vb.add_child(conflict_label)
	# 自动换行与省略号并用时，Label 的最小高度可能只有 1 像素。
	var line_height := conflict_label.get_theme_font("font").get_height(conflict_label.get_theme_font_size("font_size"))
	conflict_label.custom_minimum_size.y = 2 * ceilf(line_height) + conflict_label.get_theme_constant("line_spacing")

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	vb.add_child(scroll)

	rows_box = VBoxContainer.new()
	rows_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_box.add_theme_constant_override("separation", 8)
	scroll.add_child(rows_box)

	var btn_row := HFlowContainer.new()
	_footer = btn_row
	btn_row.alignment = FlowContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("h_separation", 14)
	vb.add_child(btn_row)

	var b_reset_all := Button.new()
	_reset_all = b_reset_all
	b_reset_all.text = "恢复全部默认"
	b_reset_all.custom_minimum_size = Vector2(150, 44)
	b_reset_all.pressed.connect(func():
		AudioManager.play("ui_click")
		if listening_action != "":
			_abort_listen()
			return
		KeybindManager.reset_all()
		status_label.text = "已恢复全部默认键位（含小键盘 4/5/6/7/8）。"
	)
	btn_row.add_child(b_reset_all)

	var b_close := Button.new()
	b_close.text = "关闭（已自动保存）"
	b_close.custom_minimum_size = Vector2(180, 44)
	b_close.pressed.connect(close_panel)
	btn_row.add_child(b_close)

	_rebuild_rows()

func _apply_safe_area() -> void:
	if _safe_center == null or not is_inside_tree():
		return
	var win_sz := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	var vp_sz := get_viewport().get_visible_rect().size
	var inset_l := 0.0
	var inset_t := 0.0
	var inset_r := 0.0
	var inset_b := 0.0
	if win_sz.x > 0 and win_sz.y > 0 and safe.size.x > 0 and safe.size.y > 0 and vp_sz.x > 0.0 and vp_sz.y > 0.0:
		var sx := vp_sz.x / float(win_sz.x)
		var sy := vp_sz.y / float(win_sz.y)
		inset_l = maxf(0.0, float(safe.position.x) * sx)
		inset_t = maxf(0.0, float(safe.position.y) * sy)
		inset_r = maxf(0.0, float(win_sz.x - (safe.position.x + safe.size.x)) * sx)
		inset_b = maxf(0.0, float(win_sz.y - (safe.position.y + safe.size.y)) * sy)
	_safe_center.offset_left = inset_l
	_safe_center.offset_top = inset_t
	_safe_center.offset_right = -inset_r
	_safe_center.offset_bottom = -inset_b
	if _card_panel != null and vp_sz.x > 100.0 and vp_sz.y > 100.0:
		var avail_w := maxf(0.0, vp_sz.x - inset_l - inset_r - 36.0)
		var avail_h := maxf(420.0, vp_sz.y - inset_t - inset_b - 28.0)
		_card_panel.custom_minimum_size = Vector2(minf(920.0, avail_w), minf(650.0, avail_h))

func _keyboard_specs(specs: Array) -> Array:
	var keys := specs.filter(func(spec): return spec.begins_with("key:"))
	keys.sort()
	return keys

func _refresh_preset() -> void:
	var numpad := true
	var laptop := true
	# 恢复默认会同时装入小键盘和备用字母键，单独比对整套默认配置。
	var defaults := true
	for i in COMBAT_ACTIONS.size():
		var action: String = COMBAT_ACTIONS[i]
		var keys := _keyboard_specs(KeybindManager.get_specs(action))
		numpad = numpad and keys == ["key:%d" % NUMPAD[i]]
		laptop = laptop and keys == ["key:%d" % LAPTOP[i]]
		defaults = defaults and keys == _keyboard_specs(KeybindManager.DEFAULT_BINDINGS[action])
	_preset_buttons[0].set_pressed_no_signal(numpad or defaults)
	_preset_buttons[1].set_pressed_no_signal(laptop)
	var layout := "自定义"
	if numpad or defaults:
		layout = "小键盘预设"
	elif laptop:
		layout = "笔记本/全键预设"
	_preset_label.text = "当前方案：" + layout
	if _note_label != null:
		_note_label.text = _note_base_text() + _touch_keybind_hint()

func _note_base_text() -> String:
	return "预设只替换普攻、技能、领域和锁敌的键盘按键，保留鼠标绑定。点击键位替换，× 删除，+ 绑定追加。"

func _touch_keybind_hint() -> String:
	if GameState.has_method("is_touch_controls_active") and GameState.is_touch_controls_active():
		return "\n当前已启用触控按键；此处键位用于 PC / 外接键盘"
	return ""

func _apply_preset(laptop: bool) -> void:
	_cancel_listen()
	var keys := LAPTOP if laptop else NUMPAD
	for i in COMBAT_ACTIONS.size():
		var action: String = COMBAT_ACTIONS[i]
		var specs: Array[String] = ["key:%d" % keys[i]]
		for spec in KeybindManager.get_specs(action):
			if spec.begins_with("mouse:"):
				specs.append(spec)
		KeybindManager.current_bindings[action] = specs
	KeybindManager.save_bindings()
	KeybindManager.apply_all()
	status_label.text = "已应用%s，保留原有鼠标绑定。" % ("笔记本/全键预设" if laptop else "小键盘预设")
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui("confirm")

func _refresh_conflicts() -> Dictionary:
	var owners := {}
	for item in KeybindManager.ACTION_META:
		for spec in KeybindManager.get_specs(item.id):
			if not owners.has(spec):
				owners[spec] = []
			owners[spec].append(str(item.label).get_slice("（", 0))
	var conflicts := {}
	var messages: Array[String] = []
	for spec in owners:
		if owners[spec].size() > 1:
			conflicts[spec] = true
			messages.append("%s（%s）" % [KeybindManager.format_spec_compact(spec), "、".join(owners[spec])])
	conflict_label.visible = not conflicts.is_empty()
	conflict_label.text = "⚠️ 检测到键位冲突：" + " · ".join(messages) if conflict_label.visible else ""
	conflict_label.tooltip_text = conflict_label.text
	return conflicts

func open_panel() -> void:
	_cancel_listen()
	_rebuild_rows()
	visible = true
	if _note_label != null:
		_note_label.text = _note_base_text() + _touch_keybind_hint()
	KeybindManager.is_rebind_open = true
	status_label.text = "点击任意键位开始修改（按 ESC 取消监听或关闭窗口）。"

func close_panel() -> void:
	# 已关闭时不再重复发信号；监听态仍需清理，所以先取消监听再判断。
	var was_active := visible or listening_action != "" or listen_armed
	_cancel_listen()
	if not was_active:
		if is_instance_valid(KeybindManager):
			KeybindManager.is_rebind_open = false
		return
	if visible and AudioManager.has_method("play_ui"):
		AudioManager.play_ui("cancel")
	visible = false
	if is_instance_valid(KeybindManager):
		KeybindManager.is_rebind_open = false
	closed.emit()

func _cancel_listen() -> void:
	listening_action = ""
	listening_idx = -1
	listen_armed = false
	if is_instance_valid(_reset_all):
		_reset_all.text = "恢复全部默认"

func _abort_listen() -> void:
	_cancel_listen()
	status_label.text = "已取消修改。"
	_rebuild_rows()

func _start_listen(action: String, idx: int) -> void:
	if not visible:
		return
	# 同一目标重复点击直接忽略，避免堆积多个 _arm_listen 延迟回调。
	if listening_action == action and listening_idx == idx:
		return
	_reset_all.text = "取消监听"
	listening_action = action
	listening_idx = idx
	listen_armed = false
	status_label.text = "请为「%s」按下键盘或鼠标键，按 ESC 或点击下方「取消监听」。" % KeybindManager.get_action_label(action)
	_rebuild_rows()
	call_deferred("_arm_listen")

func _arm_listen() -> void:
	if listening_action != "":
		listen_armed = true

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if listening_action == "":
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			close_panel()
		return
	if not listen_armed:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed:
			return
		get_viewport().set_input_as_handled()
		if ke.echo:
			return
		if ke.keycode == KEY_ESCAPE or ke.physical_keycode == KEY_ESCAPE:
			_abort_listen()
			return
		var spec := KeybindManager.event_to_spec(ke)
		if spec != "":
			_commit_spec(spec)
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# 触摸模拟的点击交给 GUI，真实鼠标也要能点取消和关闭。
		if not mb.pressed or mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT and _footer.get_global_rect().has_point(mb.position):
			return
		var spec := KeybindManager.event_to_spec(mb)
		if spec == "":
			return
		get_viewport().set_input_as_handled()
		_commit_spec(spec)

func _commit_spec(spec: String) -> void:
	var aid := listening_action
	var idx := listening_idx
	var a_lbl := KeybindManager.get_action_label(aid)
	var k_lbl := KeybindManager.format_spec_full(spec)
	_cancel_listen()
	if spec in KeybindManager.get_specs(aid):
		status_label.text = "「%s」已绑定 %s，保留原有键位。" % [a_lbl, k_lbl]
		_rebuild_rows()
		return
	var conflict := KeybindManager.set_binding_at(aid, idx, spec)
	if conflict != "":
		status_label.text = "⚠️ 检测到键位冲突：已将「%s」设为 %s，已从「%s」移除。" % [a_lbl, k_lbl, conflict]
	else:
		status_label.text = "已将「%s」绑定为 %s。" % [a_lbl, k_lbl]
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui("error" if conflict != "" else "confirm")

func _rebuild_rows() -> void:
	if rows_box == null:
		return
	_refresh_preset()
	var conflicts := _refresh_conflicts()
	for c in rows_box.get_children():
		c.queue_free()

	for item in KeybindManager.ACTION_META:
		var aid: String = str(item["id"])
		var row_panel := PanelContainer.new()
		var rs := StyleBoxFlat.new()
		rs.bg_color = Color(0.09, 0.12, 0.22, 0.88)
		rs.border_color = Color(0.32, 0.44, 0.66, 0.45)
		rs.set_border_width_all(1)
		rs.set_corner_radius_all(8)
		rs.content_margin_left = 12
		rs.content_margin_right = 12
		rs.content_margin_top = 8
		rs.content_margin_bottom = 8
		row_panel.add_theme_stylebox_override("panel", rs)

		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 10)
		row_panel.add_child(hb)

		var name_lb := Label.new()
		name_lb.text = str(item["label"])
		name_lb.custom_minimum_size = Vector2(185, 0)
		name_lb.add_theme_font_size_override("font_size", 15)
		name_lb.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0))
		hb.add_child(name_lb)

		var flow := HFlowContainer.new()
		flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		flow.add_theme_constant_override("h_separation", 6)
		flow.add_theme_constant_override("v_separation", 6)
		hb.add_child(flow)

		var specs := KeybindManager.get_specs(aid)
		if specs.is_empty():
			var empty_lb := Label.new()
			empty_lb.text = "（未绑定）"
			empty_lb.add_theme_font_size_override("font_size", 13)
			empty_lb.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
			flow.add_child(empty_lb)

		for i in range(specs.size()):
			var sp := specs[i]
			var pill := HBoxContainer.new()
			pill.add_theme_constant_override("separation", 1)
			var is_listening := (listening_action == aid and listening_idx == i)
			var kb := Button.new()
			kb.text = "按下按键…" if is_listening else KeybindManager.format_spec_full(sp)
			kb.custom_minimum_size = Vector2(74, 44)
			kb.add_theme_font_size_override("font_size", 13)
			var bs := StyleBoxFlat.new()
			bs.bg_color = Color(0.36, 0.24, 0.06, 0.96) if is_listening else Color(0.14, 0.22, 0.36, 0.95)
			bs.border_color = Color(1.0, 0.84, 0.28, 0.95) if is_listening else Color(0.45, 0.78, 1.0, 0.65)
			if conflicts.has(sp):
				bs.border_color = Color("#ffb945")
				bs.bg_color = Color("#563619")
			bs.set_border_width_all(1)
			bs.set_corner_radius_all(6)
			kb.add_theme_stylebox_override("normal", bs)
			var cap_idx := i
			kb.pressed.connect(func(): _start_listen(aid, cap_idx))
			pill.add_child(kb)

			var del_b := Button.new()
			del_b.text = "×"
			del_b.custom_minimum_size = Vector2(44, 44)
			del_b.add_theme_font_size_override("font_size", 13)
			del_b.pressed.connect(func():
				AudioManager.play("ui_click")
				_cancel_listen()
				KeybindManager.remove_binding_at(aid, cap_idx)
				status_label.text = "已从「%s」删除 %s。" % [KeybindManager.get_action_label(aid), KeybindManager.format_spec_full(sp)]
			)
			pill.add_child(del_b)
			flow.add_child(pill)

		var add_b := Button.new()
		add_b.text = "等待按键…" if (listening_action == aid and listening_idx == -1) else "+ 绑定"
		add_b.custom_minimum_size = Vector2(78, 44)
		add_b.add_theme_font_size_override("font_size", 13)
		add_b.pressed.connect(func(): _start_listen(aid, -1))
		hb.add_child(add_b)

		var rst_b := Button.new()
		rst_b.text = "重置"
		rst_b.custom_minimum_size = Vector2(56, 44)
		rst_b.add_theme_font_size_override("font_size", 13)
		rst_b.pressed.connect(func():
			AudioManager.play("ui_click")
			_cancel_listen()
			KeybindManager.reset_action(aid)
			status_label.text = "已重置「%s」为默认键位。" % KeybindManager.get_action_label(aid)
		)
		hb.add_child(rst_b)

		rows_box.add_child(row_panel)
