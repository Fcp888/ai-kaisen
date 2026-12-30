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
var _close_button: Button
var _previous_focus: Control
var _rows := {}
var _displayed_bindings := {}
var _conflicts := {}
var _key_style: StyleBoxFlat
var _listening_style: StyleBoxFlat
var _conflict_style: StyleBoxFlat
var _listen_revision := 0
var _gate_held := false
static var _open_count := 0

var listening_action: String = ""
var listening_idx: int = -1
var listen_armed: bool = false

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 20
	visible = false
	set_process_input(false)
	if not is_instance_valid(backdrop):
		_build_ui()
	if not visibility_changed.is_connected(_on_panel_visibility_changed):
		visibility_changed.connect(_on_panel_visibility_changed)
	_apply_safe_area()
	if get_viewport() != null and not get_viewport().size_changed.is_connected(_apply_safe_area):
		get_viewport().size_changed.connect(_apply_safe_area)
	if not KeybindManager.bindings_changed.is_connected(_rebuild_rows):
		KeybindManager.bindings_changed.connect(_rebuild_rows)

func _exit_tree() -> void:
	_previous_focus = null
	if visible:
		visible = false
	else:
		_end_session()
	if is_instance_valid(KeybindManager) and KeybindManager.bindings_changed.is_connected(_rebuild_rows):
		KeybindManager.bindings_changed.disconnect(_rebuild_rows)
	var viewport := get_viewport()
	if is_instance_valid(viewport) and viewport.size_changed.is_connected(_apply_safe_area):
		viewport.size_changed.disconnect(_apply_safe_area)
	request_ready()

func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED:
			if not listening_action.is_empty():
				_abort_listen()

func _on_panel_visibility_changed() -> void:
	if not visible:
		_end_session()
		return
	if not is_inside_tree() or _gate_held:
		return
	_gate_held = true
	_open_count += 1
	KeybindManager.is_rebind_open = true
	set_process_input(true)
	_previous_focus = get_viewport().gui_get_focus_owner()
	_note_label.text = _note_base_text() + _touch_keybind_hint()
	_rebuild_rows()
	status_label.text = "选择要替换的按键，或点「+ 绑定」追加。Esc 取消监听，再按一次关闭。"
	# CanvasLayer 先发 visibility_changed，再向子控件传播显示状态。
	_focus_panel.call_deferred(_listen_revision)

func _focus_panel(revision: int) -> void:
	if revision == _listen_revision and visible and is_inside_tree() and _close_button.is_visible_in_tree():
		_close_button.grab_focus()

func _end_session() -> void:
	_cancel_listen()
	set_process_input(false)
	if not _gate_held:
		return
	_gate_held = false
	_open_count -= 1
	if is_instance_valid(KeybindManager):
		KeybindManager.is_rebind_open = _open_count > 0
	if is_instance_valid(_previous_focus) and _previous_focus.is_visible_in_tree():
		_previous_focus.grab_focus()
	_previous_focus = null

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
		preset.text = "笔记本/全键预设" if laptop else "小键盘预设"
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
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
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
	scroll.follow_focus = true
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
	b_reset_all.pressed.connect(_on_reset_all)
	btn_row.add_child(b_reset_all)

	var b_close := Button.new()
	_close_button = b_close
	b_close.text = "关闭（已自动保存）"
	b_close.custom_minimum_size = Vector2(180, 44)
	b_close.pressed.connect(close_panel)
	btn_row.add_child(b_close)

	_key_style = _make_key_style(Color(0.14, 0.22, 0.36, 0.95), Color(0.45, 0.78, 1.0, 0.65))
	_listening_style = _make_key_style(Color("#604115"), Color("#FFDC62"))
	_conflict_style = _make_key_style(Color("#563619"), Color("#FFB945"))

func _make_key_style(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	return style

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
	_preset_buttons[0].set_pressed_no_signal(numpad)
	_preset_buttons[1].set_pressed_no_signal(laptop)
	var layout := "自定义"
	if defaults:
		layout = "默认（含备用键）"
	elif numpad:
		layout = "小键盘预设"
	elif laptop:
		layout = "笔记本/全键预设"
	_preset_label.text = "当前方案：" + layout

func _note_base_text() -> String:
	return "预设调整普攻、技能、领域和锁敌，保留鼠标键。已占用的键会转给新动作。点 × 删除单个绑定。"

func _touch_keybind_hint() -> String:
	if GameState.has_method("is_touch_controls_active") and GameState.is_touch_controls_active():
		return "\n当前已启用触控按键；此处键位用于 PC / 外接键盘"
	return ""

func _apply_preset(laptop: bool) -> void:
	if not visible or not is_inside_tree():
		return
	_cancel_listen()
	var keys := LAPTOP if laptop else NUMPAD
	var title := "笔记本/全键预设" if laptop else "小键盘预设"
	var pending := KeybindManager.current_bindings.duplicate(true)
	var claimed: Array[String] = []
	for i in COMBAT_ACTIONS.size():
		var action: String = COMBAT_ACTIONS[i]
		var specs: Array[String] = ["key:%d" % keys[i]]
		claimed.append(specs[0])
		for spec in KeybindManager.get_specs(action):
			if spec.begins_with("mouse:"):
				specs.append(spec)
		pending[action] = specs
	# 和单键改绑一样迁移冲突，一次保存整套。重复键会导致下次读档整份回退。
	var moved: Array[String] = []
	for item in KeybindManager.ACTION_META:
		var action: String = item.id
		if action in COMBAT_ACTIONS:
			continue
		var specs := KeybindManager.get_specs(action)
		for spec in claimed:
			if spec in specs:
				specs.erase(spec)
				moved.append("%s 的 %s" % [item.label, KeybindManager.format_spec_compact(spec)])
		pending[action] = specs
	if pending == KeybindManager.current_bindings:
		_refresh_preset() # toggle_mode 的重复点击需恢复选中态。
		status_label.text = "正在使用%s，键位未变。" % title
		return
	KeybindManager.current_bindings = pending
	KeybindManager.save_bindings()
	KeybindManager.apply_all()
	status_label.text = "已应用%s，保留原有鼠标键。" % title
	if not moved.is_empty():
		status_label.text += "已转移" + "、".join(moved) + "。"
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui("confirm" if moved.is_empty() else "error")

func _on_reset_all() -> void:
	if not visible:
		return
	AudioManager.play("ui_click")
	if not listening_action.is_empty():
		_abort_listen()
		return
	if KeybindManager.current_bindings == KeybindManager.DEFAULT_BINDINGS:
		status_label.text = "所有动作已是默认键位。"
		return
	KeybindManager.reset_all()
	status_label.text = "已恢复全部默认键位，含小键盘和备用键。"

func _reset_action(action: String) -> void:
	if not visible or not KeybindManager.DEFAULT_BINDINGS.has(action):
		return
	_cancel_listen()
	var defaults: Array = KeybindManager.DEFAULT_BINDINGS[action]
	var label := KeybindManager.get_action_label(action)
	var moved: Array[String] = []
	for item in KeybindManager.ACTION_META:
		if item.id == action:
			continue
		for spec in KeybindManager.get_specs(item.id):
			if spec in defaults:
				moved.append("%s 的 %s" % [item.label, KeybindManager.format_spec_compact(spec)])
	if moved.is_empty() and KeybindManager.get_specs(action) == defaults:
		status_label.text = "「%s」已是默认键位。" % label
		return
	AudioManager.play("ui_click")
	KeybindManager.reset_action(action)
	status_label.text = "已重置「%s」。" % label
	if not moved.is_empty():
		status_label.text += "已转移" + "、".join(moved) + "。"

func _remove_binding(action: String, idx: int) -> void:
	if not visible:
		return
	_cancel_listen()
	var specs := KeybindManager.get_specs(action)
	if idx < 0 or idx >= specs.size() or specs != _displayed_bindings.get(action):
		_rebuild_rows()
		return
	AudioManager.play("ui_click")
	KeybindManager.remove_binding_at(action, idx)
	status_label.text = "已从「%s」删除 %s。" % [KeybindManager.get_action_label(action), KeybindManager.format_spec_full(specs[idx])]

func _refresh_conflicts() -> Dictionary:
	var owners := {}
	var unbound: Array[String] = []
	for item in KeybindManager.ACTION_META:
		var label := str(item.label).get_slice("（", 0)
		var specs := KeybindManager.get_specs(item.id)
		if specs.is_empty():
			unbound.append(label)
		for spec in specs:
			if not owners.has(spec):
				owners[spec] = []
			owners[spec].append(label)
	var conflicts := {}
	var messages: Array[String] = []
	for spec in owners:
		if owners[spec].size() > 1:
			conflicts[spec] = "、".join(owners[spec])
			messages.append("%s（%s）" % [KeybindManager.format_spec_compact(spec), conflicts[spec]])
	var lines: Array[String] = []
	if not messages.is_empty():
		lines.append("键位冲突 · " + " · ".join(messages))
	if not unbound.is_empty():
		lines.append("未绑定 · " + "、".join(unbound) + "，可点「+ 绑定」补上。")
	conflict_label.visible = not lines.is_empty()
	conflict_label.text = "\n".join(lines)
	conflict_label.tooltip_text = conflict_label.text
	return conflicts

func open_panel() -> void:
	if not visible and is_inside_tree():
		visible = true

func close_panel() -> void:
	var was_active := visible or not listening_action.is_empty() or listen_armed
	if visible and AudioManager.has_method("play_ui"):
		AudioManager.play_ui("cancel")
	if visible:
		visible = false
	else:
		_end_session()
	if was_active:
		closed.emit()

func _cancel_listen() -> void:
	var action := listening_action
	var idx := listening_idx
	_listen_revision += 1
	listening_action = ""
	listening_idx = -1
	listen_armed = false
	if action.is_empty():
		return
	if is_instance_valid(_reset_all):
		_reset_all.text = "恢复全部默认"
	if _rows.has(action):
		_refresh_key(action, idx)

func _abort_listen() -> void:
	_cancel_listen()
	status_label.text = "已取消修改，键位未变。"

func _start_listen(action: String, idx: int) -> void:
	if not visible or not is_inside_tree() or not _rows.has(action):
		return
	if listening_action == action and listening_idx == idx:
		return
	if idx < -1 or idx >= _displayed_bindings.get(action, []).size():
		return
	_cancel_listen()
	_reset_all.text = "取消监听"
	listening_action = action
	listening_idx = idx
	var target := "追加绑定" if idx == -1 else "替换 " + KeybindManager.format_spec_full(_displayed_bindings[action][idx])
	status_label.text = "「%s」%s · 按键盘或鼠标键，左键请点空白处。Esc 取消。" % [KeybindManager.get_action_label(action), target]
	_refresh_key(action, idx)
	_arm_listen.call_deferred(_listen_revision)

func _arm_listen(revision: int = -1) -> void:
	if (revision == -1 or revision == _listen_revision) and visible and is_inside_tree() and not listening_action.is_empty():
		listen_armed = true

func _input(event: InputEvent) -> void:
	if not visible or not is_inside_tree():
		return
	if event is InputEventKey and event.pressed and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		if event.echo:
			return
		if listening_action.is_empty():
			close_panel()
		else:
			_abort_listen()
		return
	if listening_action.is_empty() or not listen_armed:
		return
	if event is InputEventKey:
		var ke := event as InputEventKey
		if not ke.pressed:
			return
		get_viewport().set_input_as_handled()
		if ke.echo:
			return
		var spec := KeybindManager.event_to_spec(ke)
		if spec != "":
			_commit_spec(spec)
		else:
			status_label.text = "该按键无法绑定，请换一个键或按 Esc 取消。"
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		# 触摸模拟的点击交给 GUI，真实鼠标也要能点取消和关闭。
		if not mb.pressed or mb.canceled or mb.device == InputEvent.DEVICE_ID_EMULATION:
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			var hovered := get_viewport().gui_get_hovered_control()
			if _footer.get_global_rect().has_point(mb.position) or (hovered is BaseButton and _card_panel.is_ancestor_of(hovered)):
				return
		var spec := KeybindManager.event_to_spec(mb)
		if spec == "":
			return
		get_viewport().set_input_as_handled()
		_commit_spec(spec)

func _commit_spec(spec: String) -> void:
	var aid := listening_action
	var idx := listening_idx
	if not visible or aid.is_empty() or spec.is_empty() or not _rows.has(aid):
		return
	var specs := KeybindManager.get_specs(aid)
	if specs != _displayed_bindings.get(aid, []):
		_abort_listen()
		_rebuild_rows()
		return
	var a_lbl := KeybindManager.get_action_label(aid)
	var k_lbl := KeybindManager.format_spec_full(spec)
	_cancel_listen()
	if spec in specs and not _conflicts.has(spec):
		status_label.text = "「%s」已绑定 %s，保留原有键位。" % [a_lbl, k_lbl]
		return
	if spec in specs:
		idx = specs.find(spec)
	var conflict := KeybindManager.set_binding_at(aid, idx, spec)
	if conflict != "":
		status_label.text = "键位冲突 · %s 已从「%s」转给「%s」。" % [k_lbl, conflict, a_lbl]
	else:
		status_label.text = "已将「%s」绑定为 %s。" % [a_lbl, k_lbl]
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui("error" if conflict != "" else "confirm")

func _rebuild_rows() -> void:
	# 隐藏期间只保留订阅，打开时直接比对最终配置。管理器会原地删除冲突键，须深拷贝。
	if not visible or not is_inside_tree() or rows_box == null:
		return
	var current := KeybindManager.current_bindings
	if not _rows.is_empty() and current == _displayed_bindings:
		return
	if not listening_action.is_empty() and current.get(listening_action) != _displayed_bindings.get(listening_action):
		_abort_listen()
		status_label.text = "当前动作的键位已更新，请重新选择要修改的按键。"
	var previous := _displayed_bindings
	var old_conflicts := _conflicts
	_displayed_bindings = current.duplicate(true)
	_refresh_preset()
	_conflicts = _refresh_conflicts()
	for item in KeybindManager.ACTION_META:
		var aid: String = item.id
		if not _rows.has(aid):
			_build_row(aid, str(item.label))
		elif previous.get(aid) == current.get(aid) and old_conflicts == _conflicts:
			continue
		_sync_row(aid)

func _build_row(aid: String, label: String) -> void:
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
	name_lb.text = label
	name_lb.custom_minimum_size = Vector2(185, 0)
	name_lb.add_theme_font_size_override("font_size", 15)
	name_lb.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0))
	hb.add_child(name_lb)

	var flow := HFlowContainer.new()
	flow.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	flow.add_theme_constant_override("h_separation", 6)
	flow.add_theme_constant_override("v_separation", 6)
	hb.add_child(flow)

	var empty := Label.new()
	empty.text = "未绑定"
	empty.add_theme_font_size_override("font_size", 13)
	empty.add_theme_color_override("font_color", Color(1.0, 0.55, 0.45))
	flow.add_child(empty)

	var add_b := Button.new()
	add_b.text = "+ 绑定"
	add_b.custom_minimum_size = Vector2(78, 44)
	add_b.add_theme_font_size_override("font_size", 13)
	add_b.tooltip_text = "为「%s」再绑定一个键" % label
	add_b.pressed.connect(_start_listen.bind(aid, -1))
	hb.add_child(add_b)

	var rst_b := Button.new()
	rst_b.text = "重置"
	rst_b.custom_minimum_size = Vector2(56, 44)
	rst_b.add_theme_font_size_override("font_size", 13)
	rst_b.tooltip_text = "恢复「%s」的默认键位" % label
	rst_b.pressed.connect(_reset_action.bind(aid))
	hb.add_child(rst_b)

	rows_box.add_child(row_panel)
	_rows[aid] = {"flow": flow, "empty": empty, "add": add_b, "keys": [], "deletes": []}

func _sync_row(aid: String) -> void:
	var row: Dictionary = _rows[aid]
	var specs: Array = _displayed_bindings.get(aid, [])
	var keys: Array = row["keys"]
	var deletes: Array = row.deletes
	var flow: HFlowContainer = row.flow
	row.empty.visible = specs.is_empty()
	while keys.size() > specs.size():
		var last: Button = keys.pop_back()
		var remove: Button = deletes.pop_back()
		if last.has_focus() or remove.has_focus():
			row.add.grab_focus()
		var pill := last.get_parent()
		pill.queue_free()
		flow.remove_child(pill)
	while keys.size() < specs.size():
		var idx := keys.size()
		var pill := HBoxContainer.new()
		pill.add_theme_constant_override("separation", 1)
		var key := Button.new()
		key.custom_minimum_size = Vector2(74, 44)
		key.add_theme_font_size_override("font_size", 13)
		key.pressed.connect(_start_listen.bind(aid, idx))
		pill.add_child(key)
		keys.append(key)
		var remove := Button.new()
		remove.text = "×"
		remove.custom_minimum_size = Vector2(44, 44)
		remove.add_theme_font_size_override("font_size", 13)
		remove.pressed.connect(_remove_binding.bind(aid, idx))
		pill.add_child(remove)
		deletes.append(remove)
		flow.add_child(pill)
	for idx in specs.size():
		_refresh_key(aid, idx)

func _refresh_key(aid: String, idx: int) -> void:
	var row: Dictionary = _rows[aid]
	var listening := listening_action == aid and listening_idx == idx
	if idx == -1:
		row.add.text = "等待按键…" if listening else "+ 绑定"
		return
	var keys: Array = row["keys"]
	if idx < 0 or idx >= keys.size():
		return
	var key: Button = keys[idx]
	var spec: String = _displayed_bindings[aid][idx]
	var caption := KeybindManager.format_spec_full(spec)
	var conflict := _conflicts.has(spec)
	key.text = "按下按键…" if listening else caption
	key.tooltip_text = "冲突 · " + str(_conflicts[spec]) if conflict else "替换 " + caption
	row.deletes[idx].tooltip_text = "删除 " + caption
	var style := _conflict_style if conflict else _key_style
	key.add_theme_stylebox_override("normal", _listening_style if listening else style)
