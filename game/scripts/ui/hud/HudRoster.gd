extends RefCounted
## 多人编队的配色、侧边血条和世界坐标名牌。玩家绑定与信号连接留在 HUD。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const HudTopBar = preload("res://scripts/ui/hud/HudTopBar.gd")
const OverheadPlate = preload("res://scripts/ui/hud/OverheadPlate.gd")

const ALLY_COLOR := Color("#45d6ff")
const ENEMY_COLOR := Color("#ff697b")
const SLOT_COLORS := [Color("#66c9f3"), Color("#f78b78"), Color("#bb9af5"), Color("#6cd5ad")]

static func fighter_color(f: FighterController, local_fighter: FighterController) -> Color:
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		return ALLY_COLOR if GameState.are_allies(local_fighter.team_id, f.team_id, GameState.match_format) else ENEMY_COLOR
	return SLOT_COLORS[f.fighter_slot % SLOT_COLORS.size()]

static func fighter_title(f: FighterController, count: int) -> String:
	var info := GameState.get_char(f.char_id)
	if count <= 2:
		return info["name"]
	var team := ""
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		team = " · 蓝队" if f.team_id == 0 else " · 红队"
	return "P%d %s%s" % [f.fighter_slot + 1, info["short"], team]

static func bind_top_bar(f: FighterController, label: Label, hp: ProgressBar, local_fighter: FighterController, p1: FighterController, count: int) -> void:
	HudTopBar.set_header_text(label, fighter_title(f, count))
	var color := fighter_color(f, local_fighter)
	if count <= 2:
		color = Color(0.22, 0.82, 1.0) if f == p1 else Color(1.0, 0.34, 0.38)
	label.add_theme_color_override("font_color", color.lightened(0.6))
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.09, 0.85))
	label.add_theme_constant_override("outline_size", 3)
	var fill := hp.get_theme_stylebox("fill") as StyleBoxFlat
	fill.bg_color = color

## 顶部双血条 KO 置灰：与侧卡 update_extra_title 一致，阵亡角色姓名加 [KO] 并整体灰化，
## 复活/重绑（reset_field 不重绑 HUD）由逐帧同步自动还原。只在状态变化时写节点，避免每帧冗余赋值。
static func sync_top_bar_ko(header: Control, name_label: Label, bars: Array, f: FighterController, base_title: String) -> void:
	if not is_instance_valid(name_label):
		return
	var is_ko := is_instance_valid(f) and (f.is_dead or f.hp <= 0.0)
	var target := base_title + (" [KO]" if is_ko else "")
	if name_label.text != target:
		name_label.text = target
	var mod := Color(0.58, 0.62, 0.68, 0.72) if is_ko else Color.WHITE
	if is_instance_valid(header) and header.modulate != mod:
		header.modulate = mod
	for b: Control in bars:
		if is_instance_valid(b) and b.modulate != mod:
			b.modulate = mod

static func make_card_stack(root: Control) -> VBoxContainer:
	# 4 人混战 / 2v2 精简侧边小血条（仅 >2 人时显示）
	var extra_cards_box := VBoxContainer.new()
	extra_cards_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	extra_cards_box.offset_left = -264; extra_cards_box.offset_right = -36
	extra_cards_box.offset_top = 118; extra_cards_box.offset_bottom = 234
	extra_cards_box.add_theme_constant_override("separation", 6)
	extra_cards_box.visible = false
	root.add_child(extra_cards_box)
	return extra_cards_box

static func add_extra_card(extra_cards_box: VBoxContainer, f: FighterController, color: Color, base_title: String) -> Dictionary:
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := HudStyle.frame(Color(0.04, 0.06, 0.13, 0.89), color, 1, 6, 8, 4)
	card.add_theme_stylebox_override("panel", st)
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 2)
	var is_ko: bool = f.is_dead or f.hp <= 0.0
	var lb := Label.new()
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_theme_font_size_override("font_size", 12)

	# 槽底、白色延迟残影、主血条三层叠放：槽底常显，主血条背景透明避免遮住残影。
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, 8)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var trough := ColorRect.new()
	trough.color = Color(0.045, 0.06, 0.10, 1.0)
	trough.set_anchors_preset(Control.PRESET_FULL_RECT)
	trough.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(trough)

	var bar := HudMeters.make_bar(Color(0, 0, 0, 0), color, Vector2(0, 8), 2, 0.24)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	HudMeters.set_meter(bar, f.hp, f.max_hp)

	var ghost := HudMeters.make_ghost_bar(Color(1.0, 1.0, 1.0, 0.96), 2)
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.custom_minimum_size = Vector2(0, 8)
	ghost.max_value = bar.max_value
	ghost.value = bar.value
	ghost.visible = false
	ghost.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(ghost)
	wrap.add_child(bar)

	vb.add_child(lb)
	vb.add_child(wrap)
	card.add_child(vb)
	extra_cards_box.add_child(card)
	var entry := {
		"fighter": f, "bar": bar, "ghost": ghost, "ghost_bar": ghost, "label": lb,
		"card": card, "title": base_title, "style": st, "color": color,
		"ghost_val": bar.value, "ghost_delay": 0.0, "ghost_last_hp": bar.value,
	}
	update_extra_title(entry, f, is_ko)
	return entry

static func update_extra_title(entry: Dictionary, f: FighterController, is_ko: bool) -> void:
	var suffix := ""
	if is_ko:
		suffix = " [KO]"
	elif f.silence_timer > 0.05:
		suffix = " [封]"
	elif f.overload_timer > 0.05:
		suffix = " [载]"
	elif f.shield_timer > 0.05:
		suffix = " [盾]"
	if entry.get("suffix") == suffix:
		return
	entry["suffix"] = suffix
	var label: Label = entry["label"]
	var card: Control = entry["card"]
	var color: Color = entry["color"]
	var accent := color.lightened(0.5)
	match suffix:
		" [封]": accent = Color("#FF697B")
		" [载]": accent = Color("#52D6FF")
		" [盾]": accent = Color("#8EF5DA")
	label.text = str(entry["title"]) + suffix
	label.add_theme_color_override("font_color", accent)
	card.modulate = Color(0.58, 0.62, 0.68, 0.72) if is_ko else Color.WHITE

static func update_extra_bars(extra_bars: Array[Dictionary], me: FighterController, locked: bool, delta: float) -> void:
	for eb in extra_bars:
		if not is_instance_valid(eb.get("fighter")) or not is_instance_valid(eb.get("bar")):
			if is_instance_valid(eb.get("card")):
				eb["card"].hide()
			continue
		var ef: FighterController = eb["fighter"]
		var ebar: ProgressBar = eb["bar"]
		var mx := HudMeters.meter_max(ef.max_hp)
		ebar.max_value = mx
		ebar.value = HudMeters.meter_value(ef.hp, ef.max_hp)
		var eghost := eb.get("ghost") as ProgressBar
		if is_instance_valid(eghost):
			_update_ghost(eb, eghost, ebar.value, mx, delta)
		var is_ko: bool = ef.is_dead or ef.hp <= 0.0
		update_extra_title(eb, ef, is_ko)
		var targeted: bool = locked and is_instance_valid(me) and me.opponent == ef and not is_ko
		eb["style"].border_color = HudStyle.LOCK_COLOR if targeted else eb["color"]

static func _update_ghost(eb: Dictionary, eghost: ProgressBar, hp: float, mx: float, delta: float) -> void:
	var prev_hp := float(eb.get("ghost_last_hp", hp))
	var ghost_val := float(eb.get("ghost_val", hp))
	var ghost_delay := float(eb.get("ghost_delay", 0.0))
	if hp > prev_hp + 0.001:
		# 任何回血/重置立即追上（即使残影仍高于新血量）
		ghost_val = hp
		ghost_delay = 0.0
	elif hp < prev_hp - 0.001:
		ghost_val = maxf(ghost_val, prev_hp)
		ghost_delay = OverheadPlate.GHOST_HANG
	ghost_delay = maxf(0.0, ghost_delay - delta)
	if ghost_delay <= 0.0 and ghost_val > hp + 0.01:
		ghost_val = move_toward(ghost_val, hp, maxf(mx * 1.6, 40.0) * delta)
	ghost_val = clampf(maxf(ghost_val, hp), 0.0, mx)
	eghost.max_value = mx
	eghost.value = ghost_val
	eghost.visible = ghost_val > hp + 0.01
	eb["ghost_val"] = ghost_val
	eb["ghost_delay"] = ghost_delay
	eb["ghost_last_hp"] = hp

static func update_plates(layer: Control, plates: Array[OverheadPlate], cam: Camera3D, result_visible: bool) -> void:
	layer.visible = cam != null and not result_visible
	if not layer.visible:
		return
	var occupied: Array[Rect2] = []
	for plate in plates:
		var f := plate.fighter
		if not is_instance_valid(f) or not f.is_inside_tree() or f.is_dead or f.is_local_player:
			plate.hide()
			continue
		var anchor := f.global_position + Vector3.UP * 2.35
		if cam.is_position_behind(anchor):
			plate.hide()
			continue
		var point := layer.get_global_transform_with_canvas().affine_inverse() * cam.unproject_position(anchor)
		if not point.is_finite() or not Rect2(Vector2.ZERO, layer.size).has_point(point):
			plate.hide()
			continue
		var rect := Rect2((point - plate.size * Vector2(0.5, 1.0)).round(), plate.size)
		rect.position.x = clampf(rect.position.x, 0, layer.size.x - plate.size.x)
		# 同一视线上最多三张名牌，依次向上错开。
		for i in range(occupied.size()):
			for other in occupied:
				if rect.intersects(other):
					rect.position.y = other.position.y - plate.size.y - 2
		if rect.position.y < 0 or rect.end.x > layer.size.x:
			plate.hide()
			continue
		occupied.append(rect)
		plate.position = rect.position
		plate.update_health()
		plate.show()
