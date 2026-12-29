extends RefCounted
## 舞台介绍、场地倍率、组队存活数和局域网延迟。

const PING_COLOR := Color(0.65, 0.92, 1.0)

static func _get_domain_barrier_mode() -> int:
	var v: Variant = GameState.get("domain_barrier_mode")
	return clampi(int(v), 0, 1) if v != null else 0

static func arena_scale_mode() -> int:
	var v: Variant = GameState.get("arena_scale_mode")
	return clampi(int(v), 0, 1) if v != null else 0

static func get_ping_quality_color(ping_ms: int) -> Color:
	if ping_ms < 45:
		return Color("#52F2A8")
	if ping_ms < 120:
		return Color("#FFD166")
	return Color("#FF6B6B")

static func show_intro(root: Control, stage_name: String, subtitle: String, domain_txt: String = "") -> Label:
	var intro_label := Label.new()
	intro_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 调用方（HUD）按场上角色实际槽位形态传入；未传时才回退全局默认，避免混合封闭/开放局误读。
	if domain_txt.is_empty():
		domain_txt = "封闭结界" if _get_domain_barrier_mode() == 0 else "开放领域"
	var scale_txt := " · 超大场" if arena_scale_mode() == 1 else ""
	intro_label.text = "%s    │    %s · %s%s" % [stage_name, subtitle, domain_txt, scale_txt]
	intro_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	intro_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	intro_label.custom_minimum_size = Vector2(360, 38)
	intro_label.add_theme_font_size_override("font_size", 18)
	intro_label.add_theme_color_override("font_color", Color("ffdf94"))
	var ribbon := StyleBoxFlat.new()
	ribbon.bg_color = Color("17130eef")
	ribbon.border_color = Color("c69949")
	ribbon.border_width_top = 1
	ribbon.border_width_bottom = 1
	ribbon.content_margin_left = 24
	ribbon.content_margin_right = 24
	intro_label.add_theme_stylebox_override("normal", ribbon)
	root.add_child(intro_label)
	intro_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 104)
	intro_label.modulate.a = 0.0
	var intro := intro_label.create_tween()
	intro.tween_property(intro_label, "modulate:a", 1.0, 0.22)
	intro.tween_interval(1.2)
	intro.tween_property(intro_label, "modulate:a", 0.0, 0.35)
	intro.tween_callback(intro_label.queue_free)
	return intro_label

static func alive_counts(all_fighters: Array[FighterController], lan_status: String) -> Vector3i:
	var counts := Vector3i.ZERO
	if all_fighters.size() > 2 and lan_status.is_empty():
		var teams := GameState.match_format == GameState.MatchFormat.TEAM_2V2
		if teams or GameState.match_format == GameState.MatchFormat.FFA_4P:
			# 组队用 (蓝, 红, -1)，混战用 (存活, 0, 总数)，无计数用 ZERO。
			counts.z = -1 if teams else all_fighters.size()
			for f in all_fighters:
				if is_instance_valid(f) and not f.is_dead and f.hp > 0.0:
					if teams and f.team_id == 1:
						counts.y += 1
					else:
						counts.x += 1
	return counts

static func alive_suffix(counts: Vector3i) -> String:
	if counts.z == -1:
		return " · 蓝%d:红%d" % [counts.x, counts.y]
	if counts.z > 0:
		return " · 存活 %d/%d" % [counts.x, counts.z]
	return ""

static func refresh_caption(ping_label: Label, stage_caption: String, suffix_alive: String, lan_status: String, scale_mode: int, lan_active: bool) -> void:
	var scale_suffix := " · 超大场" if scale_mode == 1 else ""
	if not lan_status.is_empty():
		ping_label.text = lan_status + scale_suffix
		return
	var ping_ms := NetworkManager.current_ping_ms
	var color := get_ping_quality_color(ping_ms) if lan_active else PING_COLOR
	if ping_label.get_theme_color("font_color") != color:
		ping_label.add_theme_color_override("font_color", color)
	var suffix := " · LAN %dms" % ping_ms if lan_active else ""
	ping_label.text = stage_caption + scale_suffix + suffix + suffix_alive
