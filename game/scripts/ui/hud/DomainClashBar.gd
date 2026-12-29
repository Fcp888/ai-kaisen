extends Control
## 领域对顶进度、双方占比和剩余时间。

var balance_value: float = 0.0
var left_color: Color = Color(0.14, 0.56, 1.0)
var right_color: Color = Color(0.28, 0.84, 1.0)
var title_label: Label = null
var left_label: Label = null
var right_label: Label = null

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	left_label = Label.new()
	left_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
	left_label.offset_left = 10.0; left_label.offset_right = 196.0
	left_label.clip_text = true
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

func set_state(p1_txt: String, p2_txt: String, p1_col: Color, p2_col: Color, new_balance: float, time_left: float) -> void:
	balance_value = clampf(new_balance, -1.0, 1.0) if is_finite(new_balance) else 0.0
	left_color = p1_col
	right_color = p2_col
	left_label.text = p1_txt
	right_label.text = p2_txt
	left_label.add_theme_color_override("font_color", left_color.lightened(0.32))
	right_label.add_theme_color_override("font_color", right_color.lightened(0.32))
	var shares := get_share_percentages()
	title_label.text = "%d%%  ·  %.1fs  ·  %d%%" % [shares.x, maxf(time_left, 0.0) if is_finite(time_left) else 0.0, shares.y]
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

	# 暗墨底 + 细金框，纯色硬边填充，无阴影与 Glow
	var gold_frame := Color(0.88, 0.73, 0.34, 0.96)
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.022, 0.030, 0.052, 0.95), true)
	draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), gold_frame, false, 1.0, false)

	var track := Rect2(10.0, 23.0, w - 20.0, h - 28.0)
	draw_rect(track.grow(1.0), Color(0.55, 0.44, 0.20, 0.95), true)
	draw_rect(track, Color(0.04, 0.05, 0.08, 1.0), true)

	# balance=+1 时 P1 满条；balance=-1 时 P2 满条；0 为五五开
	var p1_ratio: float = (balance_value + 1.0) * 0.5
	var p1_w: float = track.size.x * p1_ratio
	if p1_w > 0.0:
		draw_rect(Rect2(track.position.x, track.position.y, p1_w, track.size.y), left_color, true)
	if track.size.x - p1_w > 0.0:
		draw_rect(Rect2(track.position.x + p1_w, track.position.y, track.size.x - p1_w, track.size.y), right_color, true)

	# 50% 中线刻度（暗金细线）与锋利的白色对撞刻线指针
	var mid_x: float = track.position.x + track.size.x * 0.5
	draw_line(Vector2(mid_x, track.position.y), Vector2(mid_x, track.end.y), Color(1.0, 0.88, 0.55, 0.35), 1.0, false)
	var px := roundf(track.position.x + p1_w)
	# 金箭头落在领先方色条内，指向推进方向；显示平分时只保留白线。
	var shares := get_share_percentages()
	if shares.x != shares.y:
		var direction := 1.0 if shares.x > shares.y else -1.0
		var tip := Vector2(px - direction * 4.0, track.get_center().y)
		var wing_x := tip.x - direction * 6.0
		var arrow := PackedVector2Array([Vector2(wing_x, tip.y - 5.0), tip, Vector2(wing_x, tip.y + 5.0)])
		draw_polyline(arrow, Color("#17121a"), 5.0, false)
		draw_polyline(arrow, Color("#ffe083"), 3.0, false)
	draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(0.0, 0.0, 0.0, 0.95), 5.0, false)
	draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(1.0, 1.0, 1.0, 1.0), 2.0, false)
