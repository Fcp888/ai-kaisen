extends Control
## 领域对顶进度、双方占比和剩余时间。

var balance_value: float = 0.0
var left_color: Color = Color(0.14, 0.56, 1.0)
var right_color: Color = Color(0.28, 0.84, 1.0)
var title_label: Label = null
var left_label: Label = null
var right_label: Label = null

var _cached_left_txt: String = ""
var _cached_right_txt: String = ""
var _cached_title_txt: String = ""
var _cached_left_col: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _cached_right_col: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _cached_title_col: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _cached_balance: float = NAN
var _cached_tenths: int = -1
var _spark_phase: float = 0.0

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	left_label = Label.new()
	left_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left_label.offset_left = 10.0; left_label.offset_right = 196.0
	left_label.clip_text = true
	left_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	left_label.offset_top = 1.0; left_label.offset_bottom = 20.0
	left_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left_label.add_theme_font_size_override("font_size", 13)
	left_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	left_label.add_theme_constant_override("outline_size", 3)
	add_child(left_label)

	right_label = Label.new()
	right_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right_label.offset_left = -196.0; right_label.offset_right = -10.0
	right_label.clip_text = true
	right_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	right_label.offset_top = 1.0; right_label.offset_bottom = 20.0
	right_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	right_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right_label.add_theme_font_size_override("font_size", 13)
	right_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	right_label.add_theme_constant_override("outline_size", 3)
	add_child(right_label)

	title_label = Label.new()
	title_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	title_label.offset_left = -116.0; title_label.offset_right = 116.0
	title_label.offset_top = 0.0; title_label.offset_bottom = 20.0
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_label.add_theme_font_size_override("font_size", 14)
	title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.56))
	title_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	title_label.add_theme_constant_override("outline_size", 3)
	add_child(title_label)

func reset_state() -> void:
	_cached_left_txt = ""
	_cached_right_txt = ""
	_cached_title_txt = ""
	_cached_left_col = Color(-1.0, -1.0, -1.0, -1.0)
	_cached_right_col = Color(-1.0, -1.0, -1.0, -1.0)
	_cached_title_col = Color(-1.0, -1.0, -1.0, -1.0)
	_cached_balance = NAN
	_cached_tenths = -1
	_spark_phase = 0.0

func set_state(p1_txt: String, p2_txt: String, p1_col: Color, p2_col: Color, new_balance: float, time_left: float) -> void:
	var clamped_balance := clampf(new_balance, -1.0, 1.0) if is_finite(new_balance) else 0.0
	var safe_time := maxf(time_left, 0.0) if is_finite(time_left) else 0.0
	var tenths := roundi(safe_time * 10.0)
	var needs_redraw := false

	balance_value = clamped_balance
	left_color = p1_col
	right_color = p2_col

	if _cached_left_txt != p1_txt:
		_cached_left_txt = p1_txt
		left_label.text = p1_txt
	if _cached_right_txt != p2_txt:
		_cached_right_txt = p2_txt
		right_label.text = p2_txt
	if _cached_left_col != p1_col:
		_cached_left_col = p1_col
		left_label.add_theme_color_override("font_color", p1_col.lightened(0.38))
		needs_redraw = true
	if _cached_right_col != p2_col:
		_cached_right_col = p2_col
		right_label.add_theme_color_override("font_color", p2_col.lightened(0.38))
		needs_redraw = true

	var shares := get_share_percentages()
	if _cached_tenths != tenths or not is_finite(_cached_balance) or absf(_cached_balance - clamped_balance) > 0.002:
		_cached_tenths = tenths
		_cached_balance = clamped_balance
		_spark_phase = safe_time * 9.0
		needs_redraw = true
		var next_title := "%d%%  ·  %.1fs  ·  %d%%" % [shares.x, safe_time, shares.y]
		if _cached_title_txt != next_title:
			_cached_title_txt = next_title
			title_label.text = next_title
		var title_col := Color(1.0, 0.90, 0.56)
		if safe_time > 0.0 and safe_time <= 1.2:
			title_col = Color("#FF9A6C")
		elif shares.x > shares.y + 4:
			title_col = p1_col.lightened(0.55)
		elif shares.y > shares.x + 4:
			title_col = p2_col.lightened(0.55)
		if _cached_title_col != title_col:
			_cached_title_col = title_col
			title_label.add_theme_color_override("font_color", title_col)

	if needs_redraw:
		queue_redraw()

func get_share_percentages() -> Vector2i:
	var p1_pct := clampi(roundi((0.5 + balance_value * 0.5) * 100.0), 0, 100)
	var p2_pct := 100 - p1_pct
	return Vector2i(p1_pct, p2_pct)

func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 2.0 or h <= 2.0:
		return

	# 深墨玻璃底 + 金色边栏 + 顶部微高光
	var dominance := absf(balance_value)
	var lead_col := left_color if balance_value >= 0.0 else right_color
	var gold_frame := Color(0.92, 0.76, 0.36, 0.96).lerp(lead_col.lightened(0.28), dominance * 0.42)
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.022, 0.032, 0.062, 0.94), true)
	draw_line(Vector2(2.0, 1.5), Vector2(w - 2.0, 1.5), Color(1.0, 0.95, 0.80, 0.16), 1.0, false)
	draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), gold_frame, false, 1.0, false)
	# 左右金角装饰刻线
	draw_line(Vector2(1.0, 1.0), Vector2(12.0, 1.0), Color(1.0, 0.88, 0.52, 0.95), 2.0, false)
	draw_line(Vector2(w - 12.0, 1.0), Vector2(w - 1.0, 1.0), Color(1.0, 0.88, 0.52, 0.95), 2.0, false)

	var track := Rect2(10.0, 23.0, w - 20.0, h - 28.0)
	draw_rect(track.grow(1.0), Color(0.62, 0.50, 0.24, 0.92), true)
	draw_rect(track, Color(0.035, 0.048, 0.082, 1.0), true)

	# balance=+1 时 P1 满条；balance=-1 时 P2 满条；0 为五五开；优势侧提亮，劣势侧略压暗强化拉锯张力
	var p1_ratio: float = (balance_value + 1.0) * 0.5
	var p1_w: float = track.size.x * p1_ratio
	var p2_w: float = track.size.x - p1_w
	var p1_fill := left_color.lightened(dominance * 0.16) if balance_value >= 0.0 else left_color.darkened(dominance * 0.22)
	var p2_fill := right_color.lightened(dominance * 0.16) if balance_value <= 0.0 else right_color.darkened(dominance * 0.22)
	var sheen_h := maxf(2.0, track.size.y * 0.36)
	var shade_h := maxf(2.0, track.size.y * 0.28)

	if p1_w > 0.0:
		draw_rect(Rect2(track.position.x, track.position.y, p1_w, track.size.y), p1_fill, true)
		draw_rect(Rect2(track.position.x, track.position.y, p1_w, sheen_h), Color(1.0, 1.0, 1.0, 0.20), true)
		draw_rect(Rect2(track.position.x, track.end.y - shade_h, p1_w, shade_h), Color(0.0, 0.0, 0.0, 0.22), true)
	if p2_w > 0.0:
		draw_rect(Rect2(track.position.x + p1_w, track.position.y, p2_w, track.size.y), p2_fill, true)
		draw_rect(Rect2(track.position.x + p1_w, track.position.y, p2_w, sheen_h), Color(1.0, 1.0, 1.0, 0.20), true)
		draw_rect(Rect2(track.position.x + p1_w, track.end.y - shade_h, p2_w, shade_h), Color(0.0, 0.0, 0.0, 0.22), true)

	# 交锋点两侧能量辉光过渡带
	var px := roundf(track.position.x + p1_w)
	var cy := track.get_center().y
	var glow_span := minf(26.0, track.size.x * 0.12)
	if p1_w > 2.0:
		var g1 := minf(glow_span, p1_w)
		draw_rect(Rect2(px - g1, track.position.y, g1, track.size.y), Color(left_color.lightened(0.50), 0.30), true)
		draw_rect(Rect2(px - g1 * 0.45, track.position.y, g1 * 0.45, track.size.y), Color(1.0, 0.98, 0.92, 0.34), true)
	if p2_w > 2.0:
		var g2 := minf(glow_span, p2_w)
		draw_rect(Rect2(px, track.position.y, g2, track.size.y), Color(right_color.lightened(0.50), 0.30), true)
		draw_rect(Rect2(px, track.position.y, g2 * 0.45, track.size.y), Color(1.0, 0.98, 0.92, 0.34), true)

	# 50% 中线刻度（暗金细线）
	var mid_x: float = track.position.x + track.size.x * 0.5
	draw_line(Vector2(mid_x, track.position.y), Vector2(mid_x, track.end.y), Color(1.0, 0.90, 0.58, 0.45), 1.0, false)

	# 金箭头落在领先方色条内，指向推进方向；显示平分时只保留白线与中央火花。
	var shares := get_share_percentages()
	if shares.x != shares.y:
		var direction := 1.0 if shares.x > shares.y else -1.0
		var tip := Vector2(px - direction * 5.0, cy)
		var wing_x := tip.x - direction * 6.0
		var arrow := PackedVector2Array([Vector2(wing_x, tip.y - 5.0), tip, Vector2(wing_x, tip.y + 5.0)])
		draw_polyline(arrow, Color("#17121a"), 5.0, false)
		draw_polyline(arrow, Color("#ffe083"), 3.0, false)

	# 锋利的对撞刻线与中心交锋火花（随对顶倒计时轻微脉动）
	draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(0.0, 0.0, 0.0, 0.95), 5.0, false)
	draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(1.0, 1.0, 1.0, 1.0), 2.0, false)
	var pulse := 0.85 + 0.25 * sin(_spark_phase)
	var rx := 5.5 * pulse
	var ry := (track.size.y * 0.55) * pulse
	var spark_outer := PackedVector2Array([
		Vector2(px, cy - ry), Vector2(px + rx, cy),
		Vector2(px, cy + ry), Vector2(px - rx, cy),
	])
	draw_colored_polygon(spark_outer, Color(1.0, 0.92, 0.58, 0.88))
	var spark_core := PackedVector2Array([
		Vector2(px, cy - ry * 0.55), Vector2(px + rx * 0.55, cy),
		Vector2(px, cy + ry * 0.55), Vector2(px - rx * 0.55, cy),
	])
	draw_colored_polygon(spark_core, Color(1.0, 1.0, 1.0, 0.98))
