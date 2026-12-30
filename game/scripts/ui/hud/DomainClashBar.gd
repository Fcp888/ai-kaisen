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
var _urgent: bool = false
var _cached_layout_w: float = -1.0
var _cached_compact: bool = false
var _multi_mode: bool = false
var _multi_participants: Array[Dictionary] = []
var _multi_labels: Array[Label] = []
var _cached_multi_sig: String = ""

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
	left_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	left_label.add_theme_constant_override("shadow_offset_y", 1)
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
	right_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	right_label.add_theme_constant_override("shadow_offset_y", 1)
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
	title_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	title_label.add_theme_constant_override("shadow_offset_y", 1)
	add_child(title_label)

	for i: int in range(4):
		var seg_lbl: Label = Label.new()
		seg_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		seg_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		seg_lbl.clip_text = true
		seg_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		seg_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seg_lbl.add_theme_font_size_override("font_size", 11)
		seg_lbl.add_theme_color_override("font_color", Color(1.0, 0.99, 0.96))
		seg_lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.96))
		seg_lbl.add_theme_constant_override("outline_size", 3)
		seg_lbl.visible = false
		add_child(seg_lbl)
		_multi_labels.append(seg_lbl)

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_sync_responsive_layout()
	elif what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		_suppress_overlapping_intro()

func _suppress_overlapping_intro() -> void:
	if not is_inside_tree():
		return
	var node: Node = get_parent()
	for _step: int in range(4):
		if not is_instance_valid(node):
			return
		var raw_intro: Variant = node.get("_stage_intro")
		if raw_intro != null and is_instance_valid(raw_intro) and raw_intro is CanvasItem:
			var intro_item: CanvasItem = raw_intro as CanvasItem
			if intro_item.visible:
				intro_item.visible = false
			return
		node = node.get_parent()

static func resolve_clash_title(clash_count: int, title_text: String = "") -> String:
	if not title_text.is_empty() and not title_text.begins_with("阵法对顶"):
		return title_text
	if clash_count >= 4:
		return "四极湮灭！"
	return "三角共振！" if clash_count == 3 else (title_text if not title_text.is_empty() else "阵法对顶！")

func _sync_responsive_layout() -> void:
	var w: float = size.x
	if w <= 2.0 or is_equal_approx(w, _cached_layout_w):
		return
	var first_layout: bool = _cached_layout_w < 0.0
	_cached_layout_w = w
	var compact: bool = w < 520.0
	var side_margin: float = 8.0 if compact else 10.0
	var title_half: float = clampf(w * 0.21, 88.0, 116.0)
	var side_w: float = maxf(64.0, w * 0.5 - title_half - side_margin - 6.0)
	left_label.offset_left = side_margin
	left_label.offset_right = side_margin + side_w
	right_label.offset_left = -(side_margin + side_w)
	right_label.offset_right = -side_margin
	title_label.offset_left = -title_half if not _multi_mode else -clampf(w * 0.44, 120.0, 240.0)
	title_label.offset_right = title_half if not _multi_mode else clampf(w * 0.44, 120.0, 240.0)
	if first_layout or _cached_compact != compact:
		_cached_compact = compact
		var side_fs: int = 12 if compact else 13
		var title_fs: int = 13 if compact else 14
		left_label.add_theme_font_size_override("font_size", side_fs)
		right_label.add_theme_font_size_override("font_size", side_fs)
		title_label.add_theme_font_size_override("font_size", title_fs)
		var seg_fs: int = 10 if compact else 11
		for lbl: Label in _multi_labels:
			lbl.add_theme_font_size_override("font_size", seg_fs)
	if _multi_mode:
		_layout_multi_labels()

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
	_urgent = false
	_multi_mode = false
	_multi_participants.clear()
	_cached_multi_sig = ""
	if left_label != null:
		left_label.visible = true
	if right_label != null:
		right_label.visible = true
	for lbl: Label in _multi_labels:
		lbl.visible = false

func set_state(p1_txt: String, p2_txt: String, p1_col: Color, p2_col: Color, new_balance: float, time_left: float) -> void:
	var clamped_balance: float = clampf(new_balance, -1.0, 1.0) if is_finite(new_balance) else 0.0
	var safe_time: float = maxf(time_left, 0.0) if is_finite(time_left) else 0.0
	var tenths: int = roundi(safe_time * 10.0)
	var is_urgent: bool = safe_time > 0.0 and safe_time <= 1.2
	var needs_redraw: bool = false
	if _multi_mode:
		_multi_mode = false
		_multi_participants.clear()
		_cached_multi_sig = ""
		left_label.visible = true
		right_label.visible = true
		for lbl: Label in _multi_labels:
			lbl.visible = false
		_cached_layout_w = -1.0
		needs_redraw = true

	balance_value = clamped_balance
	left_color = p1_col
	right_color = p2_col
	_suppress_overlapping_intro()
	_sync_responsive_layout()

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
	if _urgent != is_urgent:
		_urgent = is_urgent
		needs_redraw = true

	var shares: Vector2i = get_share_percentages()
	if _cached_tenths != tenths or not is_finite(_cached_balance) or absf(_cached_balance - clamped_balance) > 0.002:
		_cached_tenths = tenths
		_cached_balance = clamped_balance
		_spark_phase = safe_time * 9.0
		needs_redraw = true
		var next_title: String = "%d%%  ·  %.1fs  ·  %d%%" % [shares.x, safe_time, shares.y]
		if _cached_title_txt != next_title:
			_cached_title_txt = next_title
			title_label.text = next_title
		var title_col: Color = Color(1.0, 0.90, 0.56)
		if is_urgent:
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

func set_multi_state(participants: Array, time_left: float, title_text: String) -> void:
	var safe_time: float = maxf(time_left, 0.0) if is_finite(time_left) else 0.0
	var tenths: int = roundi(safe_time * 10.0)
	var is_urgent: bool = safe_time > 0.0 and safe_time <= 1.4
	var norm: Array[Dictionary] = []
	var sum: float = 0.0
	for raw: Variant in participants:
		if not (raw is Dictionary) or norm.size() >= 4:
			continue
		var d: Dictionary = raw as Dictionary
		var s: float = float(d.get("share", 0.0))
		if not is_finite(s) or s < 0.0:
			s = 0.0
		sum += s
		norm.append({
			"name": str(d.get("name", "")),
			"color": d.get("color", Color(0.35, 0.82, 1.0)) as Color,
			"share": s,
		})
	var n: int = norm.size()
	if n == 0:
		return
	for i: int in range(n):
		norm[i]["share"] = (float(norm[i]["share"]) / sum) if sum > 0.0001 else (1.0 / float(n))

	var sig_parts: PackedStringArray = PackedStringArray([title_text, str(tenths), str(n)])
	for entry: Dictionary in norm:
		sig_parts.append("%s:%d" % [str(entry["name"]), roundi(float(entry["share"]) * 1000.0)])
	var next_sig: String = "|".join(sig_parts)
	var mode_changed: bool = not _multi_mode
	_multi_mode = true
	_multi_participants = norm
	_urgent = is_urgent
	_spark_phase = safe_time * 10.5
	left_label.visible = false
	right_label.visible = false
	if mode_changed:
		_cached_layout_w = -1.0
	_suppress_overlapping_intro()
	_sync_responsive_layout()

	var badge: String = resolve_clash_title(n, title_text)
	var next_title: String = "%s  ·  %.1fs" % [badge, safe_time]
	if _cached_title_txt != next_title:
		_cached_title_txt = next_title
		title_label.text = next_title
	var title_col: Color = Color("#FF8F5C") if (is_urgent or n >= 4) else Color(1.0, 0.90, 0.56)
	if _cached_title_col != title_col:
		_cached_title_col = title_col
		title_label.add_theme_color_override("font_color", title_col)
	_layout_multi_labels()
	if mode_changed or _cached_multi_sig != next_sig:
		_cached_multi_sig = next_sig
		queue_redraw()

func _layout_multi_labels() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 2.0 or h <= 2.0:
		return
	var track_x: float = 10.0
	var track_w: float = maxf(0.0, w - 20.0)
	var track_y: float = 22.0
	var track_h: float = maxf(12.0, h - 26.0)
	var cursor: float = track_x
	var n: int = _multi_participants.size()
	for i: int in range(_multi_labels.size()):
		var lbl: Label = _multi_labels[i]
		if i >= n:
			lbl.visible = false
			continue
		var share: float = float(_multi_participants[i]["share"])
		var seg_w: float = (track_x + track_w - cursor) if i == n - 1 else (track_w * share)
		var pct: int = clampi(roundi(share * 100.0), 0, 100)
		var cname: String = str(_multi_participants[i]["name"])
		lbl.position = Vector2(cursor + 2.0, track_y)
		lbl.size = Vector2(maxf(0.0, seg_w - 4.0), track_h)
		if seg_w >= 76.0:
			lbl.text = "%s %d%%" % [cname, pct]
			lbl.visible = true
		elif seg_w >= 36.0:
			lbl.text = "%d%%" % pct
			lbl.visible = true
		else:
			lbl.visible = false
		cursor += seg_w

func get_share_percentages() -> Vector2i:
	var p1_pct: int = clampi(roundi((0.5 + balance_value * 0.5) * 100.0), 0, 100)
	var p2_pct: int = 100 - p1_pct
	return Vector2i(p1_pct, p2_pct)

func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w <= 2.0 or h <= 2.0:
		return

	# 深墨玻璃底 + 金色边栏 + 临界 1.2s 热橙脉动
	var dominance: float = absf(balance_value)
	var lead_col: Color = left_color if balance_value >= 0.0 else right_color
	var gold_frame: Color = Color(0.92, 0.76, 0.36, 0.96).lerp(lead_col.lightened(0.28), dominance * 0.42)
	if _urgent:
		var warn_pulse: float = 0.5 + 0.5 * sin(_spark_phase * 1.6)
		gold_frame = gold_frame.lerp(Color(1.0, 0.54, 0.30, 0.98), 0.38 + 0.34 * warn_pulse)
	draw_rect(Rect2(0.0, 0.0, w, h), Color(0.022, 0.032, 0.062, 0.94), true)
	draw_line(Vector2(2.0, 1.5), Vector2(w - 2.0, 1.5), Color(1.0, 0.95, 0.80, 0.16), 1.0, false)
	draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), gold_frame, false, 1.0, false)
	# 左右金角装饰刻线
	draw_line(Vector2(1.0, 1.0), Vector2(12.0, 1.0), Color(1.0, 0.88, 0.52, 0.95), 2.0, false)
	draw_line(Vector2(w - 12.0, 1.0), Vector2(w - 1.0, 1.0), Color(1.0, 0.88, 0.52, 0.95), 2.0, false)

	var track: Rect2 = Rect2(10.0, 23.0, w - 20.0, h - 28.0)
	draw_rect(track.grow(1.0), Color(0.62, 0.50, 0.24, 0.92), true)
	draw_rect(track, Color(0.035, 0.048, 0.082, 1.0), true)

	if _multi_mode and not _multi_participants.is_empty():
		_draw_multi_track(track)
		return

	# balance=+1 时 P1 满条；balance=-1 时 P2 满条；0 为五五开；优势侧提亮，劣势侧略压暗强化拉锯张力
	var p1_ratio: float = (balance_value + 1.0) * 0.5
	var p1_w: float = track.size.x * p1_ratio
	var p2_w: float = track.size.x - p1_w
	var p1_fill: Color = left_color.lightened(dominance * 0.16) if balance_value >= 0.0 else left_color.darkened(dominance * 0.22)
	var p2_fill: Color = right_color.lightened(dominance * 0.16) if balance_value <= 0.0 else right_color.darkened(dominance * 0.22)
	var sheen_h: float = maxf(2.0, track.size.y * 0.36)
	var shade_h: float = maxf(2.0, track.size.y * 0.28)

	if p1_w > 0.0:
		draw_rect(Rect2(track.position.x, track.position.y, p1_w, track.size.y), p1_fill, true)
		draw_rect(Rect2(track.position.x, track.position.y, p1_w, sheen_h), Color(1.0, 1.0, 1.0, 0.20), true)
		draw_rect(Rect2(track.position.x, track.end.y - shade_h, p1_w, shade_h), Color(0.0, 0.0, 0.0, 0.22), true)
	if p2_w > 0.0:
		draw_rect(Rect2(track.position.x + p1_w, track.position.y, p2_w, track.size.y), p2_fill, true)
		draw_rect(Rect2(track.position.x + p1_w, track.position.y, p2_w, sheen_h), Color(1.0, 1.0, 1.0, 0.20), true)
		draw_rect(Rect2(track.position.x + p1_w, track.end.y - shade_h, p2_w, shade_h), Color(0.0, 0.0, 0.0, 0.22), true)

	# 交锋点两侧能量辉光过渡带（大幅领先时加强推压侧光带）
	var px: float = roundf(track.position.x + p1_w)
	var cy: float = track.get_center().y
	var glow_span: float = minf(26.0, track.size.x * 0.12)
	var dom_boost: float = 0.08 if dominance > 0.55 else 0.0
	if p1_w > 2.0:
		var g1: float = minf(glow_span, p1_w)
		var a1: float = 0.30 + (dom_boost if balance_value > 0.0 else 0.0)
		draw_rect(Rect2(px - g1, track.position.y, g1, track.size.y), Color(left_color.lightened(0.50), a1), true)
		draw_rect(Rect2(px - g1 * 0.45, track.position.y, g1 * 0.45, track.size.y), Color(1.0, 0.98, 0.92, 0.34), true)
	if p2_w > 2.0:
		var g2: float = minf(glow_span, p2_w)
		var a2: float = 0.30 + (dom_boost if balance_value < 0.0 else 0.0)
		draw_rect(Rect2(px, track.position.y, g2, track.size.y), Color(right_color.lightened(0.50), a2), true)
		draw_rect(Rect2(px, track.position.y, g2 * 0.45, track.size.y), Color(1.0, 0.98, 0.92, 0.34), true)

	# 25% / 50% / 75% 暗金刻度线，拉锯推进进度一目了然
	var q1_x: float = track.position.x + track.size.x * 0.25
	var mid_x: float = track.position.x + track.size.x * 0.5
	var q3_x: float = track.position.x + track.size.x * 0.75
	draw_line(Vector2(q1_x, track.position.y + 2.0), Vector2(q1_x, track.end.y - 2.0), Color(1.0, 0.90, 0.58, 0.24), 1.0, false)
	draw_line(Vector2(mid_x, track.position.y), Vector2(mid_x, track.end.y), Color(1.0, 0.90, 0.58, 0.48), 1.0, false)
	draw_line(Vector2(q3_x, track.position.y + 2.0), Vector2(q3_x, track.end.y - 2.0), Color(1.0, 0.90, 0.58, 0.24), 1.0, false)

	# 金箭头落在领先方色条内，指向推进方向；显示平分或领先侧极窄时不越界绘制。
	var shares: Vector2i = get_share_percentages()
	var lead_w: float = p1_w if shares.x > shares.y else p2_w
	if shares.x != shares.y and lead_w >= 14.0:
		var direction: float = 1.0 if shares.x > shares.y else -1.0
		var tip: Vector2 = Vector2(clampf(px - direction * 5.0, track.position.x + 7.0, track.end.x - 7.0), cy)
		var wing_x: float = clampf(tip.x - direction * 6.0, track.position.x + 2.0, track.end.x - 2.0)
		var arrow: PackedVector2Array = PackedVector2Array([Vector2(wing_x, tip.y - 5.0), tip, Vector2(wing_x, tip.y + 5.0)])
		draw_polyline(arrow, Color("#17121a"), 5.0, false)
		draw_polyline(arrow, Color("#ffe083"), 3.0, false)

	# 锋利的对撞刻线与中心交锋火花（随对顶倒计时与临界状态脉动）
	draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(0.0, 0.0, 0.0, 0.95), 5.0, false)
	draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(1.0, 1.0, 1.0, 1.0), 2.0, false)
	var pulse: float = (0.90 + 0.32 * sin(_spark_phase)) if _urgent else (0.85 + 0.25 * sin(_spark_phase))
	var rx: float = 5.5 * pulse
	var ry: float = (track.size.y * 0.55) * pulse
	var spark_outer: PackedVector2Array = PackedVector2Array([
		Vector2(px, cy - ry), Vector2(px + rx, cy),
		Vector2(px, cy + ry), Vector2(px - rx, cy),
	])
	draw_colored_polygon(spark_outer, Color(1.0, 0.92, 0.58, 0.88))
	var spark_core: PackedVector2Array = PackedVector2Array([
		Vector2(px, cy - ry * 0.55), Vector2(px + rx * 0.55, cy),
		Vector2(px, cy + ry * 0.55), Vector2(px - rx * 0.55, cy),
	])
	draw_colored_polygon(spark_core, Color(1.0, 0.98, 0.92, 0.98))

func _draw_multi_track(track: Rect2) -> void:
	var n: int = _multi_participants.size()
	var sheen_h: float = maxf(2.0, track.size.y * 0.36)
	var shade_h: float = maxf(2.0, track.size.y * 0.28)
	var cursor: float = track.position.x
	var dividers: PackedFloat32Array = PackedFloat32Array()
	for i: int in range(n):
		var share: float = float(_multi_participants[i]["share"])
		var col: Color = _multi_participants[i]["color"] as Color
		var seg_w: float = (track.end.x - cursor) if i == n - 1 else (track.size.x * share)
		if seg_w > 0.5:
			draw_rect(Rect2(cursor, track.position.y, seg_w, track.size.y), col, true)
			draw_rect(Rect2(cursor, track.position.y, seg_w, sheen_h), Color(1.0, 1.0, 1.0, 0.20), true)
			draw_rect(Rect2(cursor, track.end.y - shade_h, seg_w, shade_h), Color(0.0, 0.0, 0.0, 0.24), true)
		cursor += seg_w
		if i < n - 1:
			dividers.append(roundf(cursor))
	var cy: float = track.get_center().y
	var pulse: float = 0.88 + 0.30 * sin(_spark_phase)
	var rx: float = 4.5 * pulse
	var ry: float = (track.size.y * 0.52) * pulse
	for dx: float in dividers:
		draw_line(Vector2(dx, track.position.y - 2.0), Vector2(dx, track.end.y + 1.0), Color(0.0, 0.0, 0.0, 0.95), 4.0, false)
		draw_line(Vector2(dx, track.position.y - 2.0), Vector2(dx, track.end.y + 1.0), Color(1.0, 0.96, 0.82, 0.98), 1.8, false)
		var spark: PackedVector2Array = PackedVector2Array([
			Vector2(dx, cy - ry), Vector2(dx + rx, cy),
			Vector2(dx, cy + ry), Vector2(dx - rx, cy),
		])
		draw_colored_polygon(spark, Color(1.0, 0.92, 0.58, 0.90))
