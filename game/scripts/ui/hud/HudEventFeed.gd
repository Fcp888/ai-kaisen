extends RefCounted
## 战报按毫秒时钟入场和过期，不受战斗慢动作影响。
const MAX_ROWS := 3
const LIFETIME_MS := 3400
const FADE_MS := 150.0

static func build(root: Control) -> Control:
	var feed := Control.new()
	feed.name = "BattleEventFeed"
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	feed.offset_left = -264
	feed.offset_right = -36
	root.add_child(feed)
	return feed

static func push(feed: Control, rows: Array[Label], times: Array[int], text: String, accent: Color) -> void:
	if rows.size() == MAX_ROWS:
		drop(rows, times)
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0.035, 0.055, 0.10, 0.84)
	pill.set_corner_radius_all(11)
	pill.corner_radius_top_left = 3
	pill.corner_radius_bottom_left = 3
	pill.border_width_left = 3
	pill.border_color = accent
	pill.content_margin_left = 11
	pill.content_margin_right = 11
	var row := Label.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_font_size_override("font_size", 12)
	row.add_theme_stylebox_override("normal", pill)
	row.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.text = text.strip_edges().replace("\n", " ").replace("\r", " ")
	feed.add_child(row)
	var width := minf(row.get_minimum_size().x, feed.size.x)
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.clip_text = true
	row.size = Vector2(width, 24)
	rows.append(row)
	times.append(Time.get_ticks_msec())

static func drop(rows: Array[Label], times: Array[int]) -> void:
	var row: Label = rows.pop_front()
	times.pop_front()
	if not is_instance_valid(row):
		return
	row.hide()
	row.queue_free()

static func update(feed: Control, rows: Array[Label], times: Array[int], extra_cards_box: VBoxContainer) -> void:
	var now := Time.get_ticks_msec()
	while not times.is_empty() and now - times[0] >= LIFETIME_MS:
		drop(rows, times)
	feed.position.y = extra_cards_box.get_rect().end.y + 8 if extra_cards_box.visible else 118.0
	var y := 0.0
	for i in rows.size():
		var row := rows[i]
		if not is_instance_valid(row):
			continue
		var age := now - times[i]
		var enter := smoothstep(0.0, FADE_MS, float(age))
		row.modulate.a = minf(enter, (LIFETIME_MS - age) / FADE_MS)
		row.position = Vector2(feed.size.x - row.size.x + 12 * (1.0 - enter), y)
		y += row.size.y + 4.0
	feed.size.y = maxf(0.0, y - 4.0)
