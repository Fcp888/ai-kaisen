extends RefCounted
## 战报按毫秒时钟入场和过期，不受战斗慢动作影响。
const MAX_ROWS: int = 3
const LIFETIME_MS: int = 3400
const LIFETIME_T2_MS: int = 4000
const FADE_MS: float = 150.0
const FADE_IN_T2_MS: float = 110.0
const EXIT_FADE_MS: float = 240.0
const DEDUPE_MS: int = 550
const HIGHLIGHT_PROTECT_MS: int = 1200
const MAX_STYLE_CACHE: int = 24

static var _pill_cache: Dictionary = {}

static func build(root: Control) -> Control:
	var feed: Control = Control.new()
	feed.name = "BattleEventFeed"
	feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	feed.offset_left = -272
	feed.offset_right = -36
	root.add_child(feed)
	return feed

## 分级战报高亮：2=KO/黑闪/领域/对顶高光，1=完美闪避/破盾/反击，0=常规战报。
static func _event_tier(clean_text: String) -> int:
	var upper: String = clean_text.to_upper()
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
	var key: String = "%d_%08x" % [tier, accent.to_rgba32()]
	var cached: StyleBoxFlat = _pill_cache.get(key) as StyleBoxFlat
	if cached != null:
		return cached
	if _pill_cache.size() >= MAX_STYLE_CACHE:
		_pill_cache.clear()
	var pill: StyleBoxFlat = StyleBoxFlat.new()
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
		pill.border_color = Color(accent.r, accent.g, accent.b, 0.82)
		pill.shadow_color = Color(0.0, 0.0, 0.0, 0.44)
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

static func _drop_at(rows: Array[Label], times: Array[int], idx: int) -> void:
	if idx < 0 or idx >= rows.size():
		return
	var row: Label = rows[idx]
	rows.remove_at(idx)
	times.remove_at(idx)
	if not is_instance_valid(row):
		return
	row.hide()
	row.queue_free()

## 满行淘汰：优先腾出最旧的低级战报；新鲜的 KO/黑闪/领域高光不会被普通战报挤掉。
static func _evict_for_tier(rows: Array[Label], times: Array[int], new_tier: int, now: int) -> bool:
	var victim: int = -1
	for i: int in range(rows.size()):
		var row: Label = rows[i]
		var r_tier: int = int(row.get_meta(&"tier", 0)) if is_instance_valid(row) else -1
		if r_tier < new_tier:
			victim = i
			break
	if victim >= 0:
		_drop_at(rows, times, victim)
		return true
	if new_tier == 0 and not rows.is_empty():
		var oldest: Label = rows[0]
		var oldest_tier: int = int(oldest.get_meta(&"tier", 0)) if is_instance_valid(oldest) else 0
		if oldest_tier >= 2 and now - times[0] < HIGHLIGHT_PROTECT_MS:
			return false
	drop(rows, times)
	return true

static func push(feed: Control, rows: Array[Label], times: Array[int], text: String, accent: Color) -> void:
	var clean: String = text.strip_edges().replace("\n", " ").replace("\r", " ")
	if clean.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	# 四人混战防刷屏：全队列窗口内相同战报直接续期，交错触发也不会重复占行。
	for i: int in range(rows.size() - 1, -1, -1):
		var existing: Label = rows[i]
		if is_instance_valid(existing) and existing.text == clean and now - times[i] <= DEDUPE_MS:
			times[i] = now
			return
	var tier: int = _event_tier(clean)
	while rows.size() >= MAX_ROWS:
		if not _evict_for_tier(rows, times, tier, now):
			return
	var row: Label = Label.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_font_size_override("font_size", 13 if tier == 2 else 12)
	row.add_theme_stylebox_override("normal", _get_pill_style(tier, accent))
	row.add_theme_color_override("font_color", accent.lightened(0.62) if tier == 2 else (Color("#eef8ff") if tier == 1 else Color("#dce8f8")))
	row.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.88))
	row.add_theme_constant_override("outline_size", 2)
	row.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.set_meta(&"tier", tier)
	row.set_meta(&"lifetime_ms", LIFETIME_T2_MS if tier == 2 else LIFETIME_MS)
	row.text = clean
	feed.add_child(row)
	var max_w: float = maxf(80.0, feed.size.x)
	var width: float = minf(row.get_minimum_size().x, max_w)
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.clip_text = true
	row.size = Vector2(width, 26.0 if tier == 2 else 24.0)
	rows.append(row)
	times.append(now)

static func drop(rows: Array[Label], times: Array[int]) -> void:
	if rows.is_empty():
		return
	var row: Label = rows.pop_front()
	times.pop_front()
	if not is_instance_valid(row):
		return
	row.hide()
	row.queue_free()

static func update(feed: Control, rows: Array[Label], times: Array[int], extra_cards_box: VBoxContainer) -> void:
	var now: int = Time.get_ticks_msec()
	for i: int in range(rows.size() - 1, -1, -1):
		var r: Label = rows[i]
		var life_ms: int = int(r.get_meta(&"lifetime_ms", LIFETIME_MS)) if is_instance_valid(r) else LIFETIME_MS
		if not is_instance_valid(r) or now - times[i] >= life_ms:
			_drop_at(rows, times, i)
	var target_y: float = extra_cards_box.get_rect().end.y + 8.0 if extra_cards_box.visible else 118.0
	if not is_equal_approx(feed.position.y, target_y):
		feed.position.y = target_y
	if rows.is_empty():
		if not is_equal_approx(feed.size.y, 0.0):
			feed.size.y = 0.0
		return
	var y: float = 0.0
	for i: int in range(rows.size()):
		var row: Label = rows[i]
		var tier: int = int(row.get_meta(&"tier", 0))
		var life_ms: int = int(row.get_meta(&"lifetime_ms", LIFETIME_MS))
		var age: int = maxi(0, now - times[i])
		var enter_ms: float = FADE_IN_T2_MS if tier == 2 else FADE_MS
		var enter: float = smoothstep(0.0, enter_ms, float(age))
		var exit_alpha: float = smoothstep(0.0, EXIT_FADE_MS, float(life_ms - age))
		var alpha: float = minf(enter, exit_alpha)
		if not is_equal_approx(row.modulate.a, alpha):
			row.modulate.a = alpha
		var slide: float = 1.0 - enter
		var slide_px: float = 16.0 * slide * slide if tier == 2 else 12.0 * slide
		var next_pos: Vector2 = Vector2(feed.size.x - row.size.x + slide_px, y)
		if not row.position.is_equal_approx(next_pos):
			row.position = next_pos
		y += row.size.y + 4.0
	var next_h: float = maxf(0.0, y - 4.0)
	if not is_equal_approx(feed.size.y, next_h):
		feed.size.y = next_h
