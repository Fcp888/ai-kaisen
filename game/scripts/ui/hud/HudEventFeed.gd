extends RefCounted
## 战报按毫秒时钟入场和过期，不受战斗慢动作影响。
const MAX_ROWS := 3
const LIFETIME_MS := 3400
const FADE_MS := 150.0
const DEDUPE_MS := 450
const MAX_STYLE_CACHE := 24

static var _pill_cache: Dictionary = {}

static func build(root: Control) -> Control:
	var feed := Control.new()
	feed.name = "BattleEventFeed"
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	feed.offset_left = -272
	feed.offset_right = -36
	root.add_child(feed)
	return feed

## 分级战报高亮：2=KO/黑闪/领域/对顶高光，1=完美闪避/破盾/反击，0=常规战报。
static func _event_tier(clean_text: String) -> int:
	var upper := clean_text.to_upper()
	if clean_text.contains("黑闪") or upper.contains("BLACK FLASH") \
			or clean_text.contains("领域") or clean_text.contains("对顶") \
			or clean_text.contains("退场") or clean_text.contains("击倒") \
			or upper.contains("K.O") or upper.contains("KO"):
		return 2
	if clean_text.contains("完美闪避") or clean_text.contains("极限闪避") \
			or upper.contains("PERFECT DODGE") or clean_text.contains("破盾") \
			or clean_text.contains("反击") or clean_text.contains("封禁"):
		return 1
	return 0

static func _get_pill_style(tier: int, accent: Color) -> StyleBoxFlat:
	var key := "%d_%08x" % [tier, accent.to_rgba32()]
	var cached: StyleBoxFlat = _pill_cache.get(key)
	if cached != null:
		return cached
	if _pill_cache.size() >= MAX_STYLE_CACHE:
		_pill_cache.clear()
	var pill := StyleBoxFlat.new()
	pill.set_corner_radius_all(10)
	pill.corner_radius_top_left = 3
	pill.corner_radius_bottom_left = 3
	pill.content_margin_left = 11
	pill.content_margin_right = 11
	pill.content_margin_top = 2
	pill.content_margin_bottom = 2
	if tier == 2:
		pill.bg_color = Color(0.055, 0.048, 0.105, 0.92)
		pill.border_width_left = 4
		pill.border_width_top = 1
		pill.border_width_right = 1
		pill.border_width_bottom = 1
		pill.border_color = Color(accent.r, accent.g, accent.b, 0.78)
		pill.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
		pill.shadow_size = 3
	elif tier == 1:
		pill.bg_color = Color(0.038, 0.068, 0.125, 0.88)
		pill.border_width_left = 3
		pill.border_width_top = 1
		pill.border_width_right = 1
		pill.border_width_bottom = 1
		pill.border_color = Color(accent.r, accent.g, accent.b, 0.48)
	else:
		pill.bg_color = Color(0.032, 0.050, 0.095, 0.84)
		pill.border_width_left = 3
		pill.border_color = accent
	_pill_cache[key] = pill
	return pill

static func push(feed: Control, rows: Array[Label], times: Array[int], text: String, accent: Color) -> void:
	var clean := text.strip_edges().replace("\n", " ").replace("\r", " ")
	if clean.is_empty():
		return
	var now := Time.get_ticks_msec()
	# 四人混战防刷屏：短时间内相同战报直接续期，不挤掉其他关键事件。
	if not rows.is_empty():
		var last_idx := rows.size() - 1
		var last_row := rows[last_idx]
		if is_instance_valid(last_row) and last_row.text == clean and now - times[last_idx] <= DEDUPE_MS:
			times[last_idx] = now
			return
	while rows.size() >= MAX_ROWS:
		drop(rows, times)
	var tier := _event_tier(clean)
	var row := Label.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_font_size_override("font_size", 13 if tier == 2 else 12)
	row.add_theme_stylebox_override("normal", _get_pill_style(tier, accent))
	row.add_theme_color_override("font_color", accent.lightened(0.62) if tier == 2 else (Color("#eef8ff") if tier == 1 else Color("#dce8f8")))
	row.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	row.add_theme_constant_override("outline_size", 2)
	row.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.text = clean
	feed.add_child(row)
	var max_w := maxf(80.0, feed.size.x)
	var width := minf(row.get_minimum_size().x, max_w)
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.clip_text = true
	row.size = Vector2(width, 26.0 if tier == 2 else 24.0)
	rows.append(row)
	times.append(now)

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
	var target_y := extra_cards_box.get_rect().end.y + 8.0 if extra_cards_box.visible else 118.0
	if not is_equal_approx(feed.position.y, target_y):
		feed.position.y = target_y
	var y := 0.0
	for i in rows.size():
		var row := rows[i]
		if not is_instance_valid(row):
			continue
		var age := now - times[i]
		var enter := smoothstep(0.0, FADE_MS, float(age))
		var exit_alpha := clampf(float(LIFETIME_MS - age) / FADE_MS, 0.0, 1.0)
		var alpha := minf(enter, exit_alpha)
		if not is_equal_approx(row.modulate.a, alpha):
			row.modulate.a = alpha
		var next_pos := Vector2(feed.size.x - row.size.x + 12.0 * (1.0 - enter), y)
		if not row.position.is_equal_approx(next_pos):
			row.position = next_pos
		y += row.size.y + 4.0
	var next_h := maxf(0.0, y - 4.0)
	if not is_equal_approx(feed.size.y, next_h):
		feed.size.y = next_h
