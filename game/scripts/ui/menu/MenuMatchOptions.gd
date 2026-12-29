extends RefCounted
## 单机和联机共用一套规则选项。两页的控件各自挂在原父节点下，选中态统一读取 GameState。

const MenuStyle = preload("res://scripts/ui/menu/MenuStyle.gd")

const FORMATS := [[0, "1v1 单挑"], [2, "2v2 组队"], [1, "4人混战"]]

var roster_stage_btns: Dictionary = {}
var roster_fmt_btns: Dictionary = {}
var roster_bo_btns: Dictionary = {}
var domain_mode_btns: Array[Button] = []
var arena_scale_btns: Array[Button] = []
var roster_stage_desc_label: Label = null
var lan_domain_scale_hint: Label = null
var lan_stage_btns: Dictionary = {}
var lan_fmt_btns: Dictionary = {}
var _lock_check: Callable

func _init(lock_check: Callable) -> void:
	_lock_check = lock_check

func is_locked() -> bool:
	return bool(_lock_check.call())

func get_domain_barrier_mode() -> int:
	if GameState.has_method("get_local_domain_barrier"):
		return clampi(int(GameState.get_local_domain_barrier()), 0, 1)
	var v: Variant = GameState.get("domain_barrier_mode")
	return clampi(int(v), 0, 1) if v != null else 0

func get_arena_scale_mode() -> int:
	var v: Variant = GameState.get("arena_scale_mode")
	return clampi(int(v), 0, 1) if v != null else 0

func set_domain_barrier_mode(value: int) -> void:
	# 每位玩家都可独立选择自己的封闭/开放领域，联机客机端也不再锁死！
	AudioManager.play("ui_click", -2.0)
	var clamped := clampi(value, 0, 1)
	if NetworkManager.is_lan_active():
		NetworkManager.send_barrier_choice(clamped)
	else:
		if GameState.has_method("set_local_domain_barrier"):
			GameState.set_local_domain_barrier(clamped)
		GameState.set("domain_barrier_mode", clamped)
	refresh_domain_scale_btns()

func set_arena_scale_mode(value: int) -> void:
	if is_locked():
		return
	AudioManager.play("ui_click", -2.0)
	GameState.set("arena_scale_mode", clampi(value, 0, 1))
	refresh_domain_scale_btns()

func build_domain_scale_switches(row_height: int = 28) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var d_lbl := Label.new()
	d_lbl.text = "我的领域"
	d_lbl.add_theme_font_size_override("font_size", 12)
	d_lbl.add_theme_color_override("font_color", Color("#e6c77a"))
	row.add_child(d_lbl)

	var domain_specs := [
		{"value": 0, "text": "封闭结界", "btn_name": "DomainClosedBtn", "tip": "仅对本人生效：半径约 17.5m，困住圈内敌方，同局允许与其他玩家开放领域共存。"},
		{"value": 1, "text": "开放领域", "btn_name": "DomainOpenBtn", "tip": "仅对本人生效：半径约 25.5m，无结界壁可自由进出，同局允许与封闭结界共存。"},
	]
	for spec in domain_specs:
		var btn := Button.new()
		btn.name = str(spec["btn_name"])
		btn.text = str(spec["text"])
		btn.tooltip_text = str(spec["tip"])
		btn.custom_minimum_size = Vector2(68, row_height)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 12)
		btn.set_meta("mode_value", int(spec["value"]))
		btn.set_meta("base_tip", str(spec["tip"]))
		btn.pressed.connect(set_domain_barrier_mode.bind(int(spec["value"])))
		row.add_child(btn)
		domain_mode_btns.append(btn)

	var group_gap := Control.new()
	group_gap.custom_minimum_size = Vector2(8, 0)
	group_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(group_gap)

	var s_lbl := Label.new()
	s_lbl.text = "场地面积"
	s_lbl.add_theme_font_size_override("font_size", 12)
	s_lbl.add_theme_color_override("font_color", Color("#e6c77a"))
	row.add_child(s_lbl)

	var scale_specs := [
		{"value": 0, "text": "标准 1×", "btn_name": "ScaleStandardBtn", "tip": "标准 1×：场地半径 25.5m。领域以施法者展开时的位置为中心。"},
		{"value": 1, "text": "超大 4.5×", "btn_name": "ScaleLargeBtn", "tip": "超大 4.5×：场地半径 53m，面积约为标准场的 4.5 倍，领域半径不变。"},
	]
	for s_spec in scale_specs:
		var sbtn := Button.new()
		sbtn.name = str(s_spec["btn_name"])
		sbtn.text = str(s_spec["text"])
		sbtn.tooltip_text = str(s_spec["tip"])
		sbtn.custom_minimum_size = Vector2(72, row_height)
		sbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sbtn.add_theme_font_size_override("font_size", 12)
		sbtn.set_meta("mode_value", int(s_spec["value"]))
		sbtn.set_meta("base_tip", str(s_spec["tip"]))
		sbtn.pressed.connect(set_arena_scale_mode.bind(int(s_spec["value"])))
		row.add_child(sbtn)
		arena_scale_btns.append(sbtn)
	return row

func refresh_domain_scale_btns() -> void:
	var d_mode := get_domain_barrier_mode()
	for b in domain_mode_btns:
		if is_instance_valid(b):
			MenuStyle.style_domain_capsule(b, int(b.get_meta("mode_value", 0)) == d_mode)
	var s_mode := get_arena_scale_mode()
	for b2 in arena_scale_btns:
		if is_instance_valid(b2):
			MenuStyle.style_domain_capsule(b2, int(b2.get_meta("mode_value", 0)) == s_mode)
	update_domain_scale_hint()

func domain_scale_combo_info() -> Dictionary:
	var d_mode := get_domain_barrier_mode()
	var s_mode := get_arena_scale_mode()
	var d_name := "封闭结界" if d_mode == 0 else "开放领域"
	var d_radius := GameState.get_domain_radius(d_mode)
	var s_name := "标准 1×" if s_mode == 0 else "超大 4.5×"
	var meaning := "困住圈内敌方（每人独立选）" if d_mode == 0 else "双方可自由出入（每人独立选）"
	var tip := "领域固定在施法点，场地变大时领域半径不变。"
	var tint := Color("#f0d286") if d_mode == 0 else Color("#93e5c5")
	if s_mode == 1:
		tip += "领域面积约为超大场的 1/9。" if d_mode == 0 else "领域面积约为超大场的 1/4。"
	return {
		"head": "%s %.1fm · %s" % [d_name, d_radius, s_name],
		"meaning": meaning,
		"tip": tip,
		"tint": tint,
	}

func update_domain_scale_hint() -> void:
	var info := domain_scale_combo_info()
	var full_line := "%s · %s · 领域以施法者为中心展开" % [info["head"], info["meaning"]]
	for group in [domain_mode_btns, arena_scale_btns]:
		for b in group:
			if is_instance_valid(b) and b.has_meta("base_tip"):
				b.tooltip_text = "%s\n当前组合：%s → %s\n%s" % [str(b.get_meta("base_tip")), info["head"], info["meaning"], info["tip"]]
	if roster_stage_desc_label != null:
		var tag := MenuStyle.stage_short_tag(GameState.selected_stage_id)
		roster_stage_desc_label.text = full_line + (" │ " + tag if tag != "" else "")
		var stage_desc := str(roster_stage_desc_label.get_meta("stage_desc", ""))
		roster_stage_desc_label.tooltip_text = (stage_desc + "\n" if stage_desc != "" else "") + full_line + "\n" + str(info["tip"])
		roster_stage_desc_label.add_theme_color_override("font_color", info["tint"])
	if lan_domain_scale_hint != null:
		lan_domain_scale_hint.text = full_line
		lan_domain_scale_hint.tooltip_text = str(info["tip"])
		lan_domain_scale_hint.add_theme_color_override("font_color", info["tint"])

func refresh_stage_buttons() -> void:
	for dic in [roster_stage_btns, lan_stage_btns]:
		for sid in dic.keys():
			var btn: Button = dic[sid]
			var sel: bool = (sid == GameState.selected_stage_id)
			var acc: Color = GameState.STAGE_META.get(sid, {}).get("accent", Color(0.42, 0.78, 1.0))
			if sel:
				MenuStyle.style_button(btn, Color(acc.r * 0.28, acc.g * 0.28, acc.b * 0.28, 0.94), Color(acc.r * 0.34, acc.g * 0.34, acc.b * 0.34, 1.0), acc, acc.lightened(0.25), 6)
				btn.add_theme_color_override("font_color", acc.lightened(0.45))
			else:
				MenuStyle.style_button(btn, Color(0.07, 0.09, 0.18, 0.86), Color(0.13, 0.17, 0.28, 0.95), Color(0.32, 0.40, 0.56, 0.48), acc, 6)
				btn.add_theme_color_override("font_color", Color(0.84, 0.90, 0.96))

func refresh_format_buttons() -> void:
	var selected_bo := 3 if GameState.match_rounds_to_win == 2 else 1
	for group in [[roster_fmt_btns, GameState.match_format], [lan_fmt_btns, GameState.match_format], [roster_bo_btns, selected_bo]]:
		var dic2: Dictionary = group[0]
		for fid in dic2.keys():
			var btn2: Button = dic2[fid]
			var sel2: bool = (int(fid) == int(group[1]))
			if sel2:
				MenuStyle.style_button(btn2, Color(0.95, 0.78, 0.32, 0.92), Color(1.0, 0.86, 0.44, 1.0), Color(1.0, 0.92, 0.62, 0.95), Color(1.0, 0.96, 0.78, 1.0), 6)
				btn2.add_theme_color_override("font_color", Color(0.08, 0.06, 0.02))
			else:
				MenuStyle.style_button(btn2, Color(0.07, 0.09, 0.18, 0.86), Color(0.13, 0.17, 0.28, 0.95), Color(0.32, 0.40, 0.56, 0.48), Color(0.95, 0.78, 0.34, 0.80), 6)
				btn2.add_theme_color_override("font_color", Color(0.84, 0.90, 0.96))
	if roster_stage_desc_label != null:
		var st_desc_info: Dictionary = StageCatalog.get_stage(GameState.selected_stage_id)
		roster_stage_desc_label.set_meta("stage_desc", str(st_desc_info.get("desc", "")))
		roster_stage_desc_label.text = MenuStyle.stage_short_tag(st_desc_info.id, str(st_desc_info.get("desc", "")))
	refresh_domain_scale_btns()
