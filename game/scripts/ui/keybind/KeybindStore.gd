extends RefCounted
## 键位面板预设切换、冲突检测、改绑提交、重置与安全区适配逻辑。

static func apply_safe_area(panel: Variant) -> void:
	if panel._safe_center == null or not panel.is_inside_tree():
		return
	var win_sz: Vector2i = DisplayServer.window_get_size()
	var safe: Rect2i = DisplayServer.get_display_safe_area()
	var vp_sz: Vector2 = panel.get_viewport().get_visible_rect().size
	var inset_l: float = 0.0
	var inset_t: float = 0.0
	var inset_r: float = 0.0
	var inset_b: float = 0.0
	if win_sz.x > 0 and win_sz.y > 0 and safe.size.x > 0 and safe.size.y > 0 and vp_sz.x > 0.0 and vp_sz.y > 0.0:
		var sx: float = vp_sz.x / float(win_sz.x)
		var sy: float = vp_sz.y / float(win_sz.y)
		inset_l = maxf(0.0, float(safe.position.x) * sx)
		inset_t = maxf(0.0, float(safe.position.y) * sy)
		inset_r = maxf(0.0, float(win_sz.x - (safe.position.x + safe.size.x)) * sx)
		inset_b = maxf(0.0, float(win_sz.y - (safe.position.y + safe.size.y)) * sy)
	panel._safe_center.offset_left = inset_l
	panel._safe_center.offset_top = inset_t
	panel._safe_center.offset_right = -inset_r
	panel._safe_center.offset_bottom = -inset_b
	if panel._card_panel != null and vp_sz.x > 100.0 and vp_sz.y > 100.0:
		var avail_w: float = maxf(0.0, vp_sz.x - inset_l - inset_r - 36.0)
		var avail_h: float = maxf(420.0, vp_sz.y - inset_t - inset_b - 28.0)
		panel._card_panel.custom_minimum_size = Vector2(minf(920.0, avail_w), minf(650.0, avail_h))

static func keyboard_specs(specs: Array) -> Array:
	var keys: Array = specs.filter(func(spec: Variant) -> bool: return str(spec).begins_with("key:"))
	keys.sort()
	return keys

static func refresh_preset(panel: Variant) -> void:
	var numpad: bool = true
	var laptop: bool = true
	# 恢复默认会同时装入小键盘和备用字母键，单独比对整套默认配置。
	var defaults: bool = true
	var combat_actions: Array[String] = panel.COMBAT_ACTIONS
	var numpad_keys: Array[int] = panel.NUMPAD
	var laptop_keys: Array[int] = panel.LAPTOP
	for i: int in combat_actions.size():
		var action: String = combat_actions[i]
		var keys: Array = keyboard_specs(KeybindManager.get_specs(action))
		numpad = numpad and keys == ["key:%d" % numpad_keys[i]]
		laptop = laptop and keys == ["key:%d" % laptop_keys[i]]
		defaults = defaults and keys == keyboard_specs(KeybindManager.DEFAULT_BINDINGS[action])
	panel._preset_buttons[0].set_pressed_no_signal(numpad)
	panel._preset_buttons[1].set_pressed_no_signal(laptop)
	var layout: String = "自定义"
	if defaults:
		layout = "默认（含备用键）"
	elif numpad:
		layout = "小键盘预设"
	elif laptop:
		layout = "笔记本/全键预设"
	panel._preset_label.text = "当前方案：" + layout

static func apply_preset(panel: Variant, laptop: bool) -> void:
	if not panel.visible or not panel.is_inside_tree():
		return
	panel._cancel_listen()
	var combat_actions: Array[String] = panel.COMBAT_ACTIONS
	var keys: Array[int] = panel.LAPTOP if laptop else panel.NUMPAD
	var title: String = "笔记本/全键预设" if laptop else "小键盘预设"
	var pending: Dictionary = KeybindManager.current_bindings.duplicate(true)
	var claimed: Array[String] = []
	for i: int in combat_actions.size():
		var action: String = combat_actions[i]
		var specs: Array[String] = ["key:%d" % keys[i]]
		claimed.append(specs[0])
		for spec_var: Variant in KeybindManager.get_specs(action):
			var spec: String = str(spec_var)
			if spec.begins_with("mouse:"):
				specs.append(spec)
		pending[action] = specs
	# 和单键改绑一样迁移冲突，一次保存整套。重复键会导致下次读档整份回退。
	var moved: Array[String] = []
	for item: Dictionary in KeybindManager.ACTION_META:
		var action: String = str(item.id)
		if action in combat_actions:
			continue
		var specs: Array = KeybindManager.get_specs(action)
		for spec: String in claimed:
			if spec in specs:
				specs.erase(spec)
				moved.append("%s 的 %s" % [item.label, KeybindManager.format_spec_compact(spec)])
		pending[action] = specs
	if pending == KeybindManager.current_bindings:
		refresh_preset(panel) # toggle_mode 的重复点击需恢复选中态。
		panel.status_label.text = "正在使用%s，键位未变。" % title
		return
	KeybindManager.current_bindings = pending
	KeybindManager.save_bindings()
	KeybindManager.apply_all()
	panel.status_label.text = "已应用%s，保留原有鼠标键。" % title
	if not moved.is_empty():
		panel.status_label.text += "已转移" + "、".join(moved) + "。"
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui("confirm" if moved.is_empty() else "error")

static func on_reset_all(panel: Variant) -> void:
	if not panel.visible:
		return
	AudioManager.play("ui_click")
	if not panel.listening_action.is_empty():
		panel._abort_listen()
		return
	if KeybindManager.current_bindings == KeybindManager.DEFAULT_BINDINGS:
		panel.status_label.text = "所有动作已是默认键位。"
		return
	KeybindManager.reset_all()
	panel.status_label.text = "已恢复全部默认键位，含小键盘和备用键。"

static func reset_action(panel: Variant, action: String) -> void:
	if not panel.visible or not KeybindManager.DEFAULT_BINDINGS.has(action):
		return
	panel._cancel_listen()
	var defaults: Array = KeybindManager.DEFAULT_BINDINGS[action]
	var label: String = KeybindManager.get_action_label(action)
	var moved: Array[String] = []
	for item: Dictionary in KeybindManager.ACTION_META:
		var item_id: String = str(item.id)
		if item_id == action:
			continue
		for spec_var: Variant in KeybindManager.get_specs(item_id):
			var spec: String = str(spec_var)
			if spec in defaults:
				moved.append("%s 的 %s" % [item.label, KeybindManager.format_spec_compact(spec)])
	if moved.is_empty() and KeybindManager.get_specs(action) == defaults:
		panel.status_label.text = "「%s」已是默认键位。" % label
		return
	AudioManager.play("ui_click")
	KeybindManager.reset_action(action)
	panel.status_label.text = "已重置「%s」。" % label
	if not moved.is_empty():
		panel.status_label.text += "已转移" + "、".join(moved) + "。"

static func remove_binding(panel: Variant, action: String, idx: int) -> void:
	if not panel.visible:
		return
	panel._cancel_listen()
	var specs: Array = KeybindManager.get_specs(action)
	if idx < 0 or idx >= specs.size() or specs != panel._displayed_bindings.get(action):
		panel._rebuild_rows()
		return
	AudioManager.play("ui_click")
	KeybindManager.remove_binding_at(action, idx)
	panel.status_label.text = "已从「%s」删除 %s。" % [KeybindManager.get_action_label(action), KeybindManager.format_spec_full(str(specs[idx]))]

static func refresh_conflicts(panel: Variant) -> Dictionary:
	var owners: Dictionary = {}
	var unbound: Array[String] = []
	for item: Dictionary in KeybindManager.ACTION_META:
		var label: String = str(item.label).get_slice("（", 0)
		var specs: Array = KeybindManager.get_specs(str(item.id))
		if specs.is_empty():
			unbound.append(label)
		for spec_var: Variant in specs:
			var spec: String = str(spec_var)
			if not owners.has(spec):
				owners[spec] = []
			(owners[spec] as Array).append(label)
	var conflicts: Dictionary = {}
	var messages: Array[String] = []
	for spec_var: Variant in owners:
		var spec: String = str(spec_var)
		var owner_list: PackedStringArray = PackedStringArray(owners[spec])
		if owner_list.size() > 1:
			conflicts[spec] = "、".join(owner_list)
			messages.append("%s（%s）" % [KeybindManager.format_spec_compact(spec), conflicts[spec]])
	var lines: Array[String] = []
	if not messages.is_empty():
		lines.append("键位冲突 · " + " · ".join(messages))
	if not unbound.is_empty():
		lines.append("未绑定 · " + "、".join(unbound) + "，可点「+ 绑定」补上。")
	panel.conflict_label.visible = not lines.is_empty()
	panel.conflict_label.text = "\n".join(lines)
	panel.conflict_label.tooltip_text = panel.conflict_label.text
	return conflicts

static func commit_spec(panel: Variant, spec: String) -> void:
	var aid: String = panel.listening_action
	var idx: int = panel.listening_idx
	if not panel.visible or aid.is_empty() or spec.is_empty() or not panel._rows.has(aid):
		return
	var specs: Array = KeybindManager.get_specs(aid)
	if specs != panel._displayed_bindings.get(aid, []):
		panel._abort_listen()
		panel._rebuild_rows()
		return
	var a_lbl: String = KeybindManager.get_action_label(aid)
	var k_lbl: String = KeybindManager.format_spec_full(spec)
	panel._cancel_listen()
	if spec in specs and not panel._conflicts.has(spec):
		panel.status_label.text = "「%s」已绑定 %s，保留原有键位。" % [a_lbl, k_lbl]
		return
	if spec in specs:
		idx = specs.find(spec)
	var conflict: String = KeybindManager.set_binding_at(aid, idx, spec)
	if conflict != "":
		panel.status_label.text = "键位冲突 · %s 已从「%s」转给「%s」。" % [k_lbl, conflict, a_lbl]
	else:
		panel.status_label.text = "已将「%s」绑定为 %s。" % [a_lbl, k_lbl]
	if AudioManager.has_method("play_ui"):
		AudioManager.play_ui("error" if conflict != "" else "confirm")
