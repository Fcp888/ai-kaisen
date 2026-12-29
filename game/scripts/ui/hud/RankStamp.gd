extends Control
## 战后评级大印章（S+ / S / A / B）：锐利切角暗金边框勋章 + 评级色大字 + 评语，
## 随结算卡弹出执行 1.55× → 1.0× 落章弹入动效（纯色硬边，无外发光）。

var rank_key: String = "A"
var epithet: String = ""
var accent: Color = Color(0.31, 0.90, 0.95)
var _row: HBoxContainer = null
var _pre: Label = null
var _rank: Label = null
var _epithet: Label = null

func _init() -> void:
	name = "ResultRankStamp"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(372, 46)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_row = HBoxContainer.new()
	_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_row.add_theme_constant_override("separation", 8)
	add_child(_row)
	_pre = _make_label("评价", 15, Color(0.88, 0.80, 0.62), 3)
	_row.add_child(_pre)
	_rank = _make_label("A", 31, accent, 5)
	_row.add_child(_rank)
	_epithet = _make_label("· 稳健交锋", 16, Color(0.95, 0.92, 0.84), 3)
	_row.add_child(_epithet)
	resized.connect(_layout_row)
	_layout_row()

## 手动将文字行按真实最小高度居中到勋章几何中心（避免大行高字体把评级字顶出勋章外框）
func _layout_row() -> void:
	if _row == null:
		return
	var row_w := maxf(size.x - 68.0, 0.0)
	var row_h := _row.get_combined_minimum_size().y
	_row.size = Vector2(row_w, row_h)
	_row.position = Vector2(34.0, (size.y - row_h) * 0.5)

func _make_label(txt: String, fs: int, col: Color, outline: int) -> Label:
	var lb := Label.new()
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.text = txt
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 本作默认中文字体行高约为字号 3 倍：纵向改为按最小高度收缩居中，避免大号评级字被行高顶出勋章
	lb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lb.add_theme_font_size_override("font_size", fs)
	lb.add_theme_color_override("font_color", col)
	lb.add_theme_color_override("font_outline_color", Color(0.02, 0.015, 0.01, 0.92))
	lb.add_theme_constant_override("outline_size", outline)
	return lb

func set_rank(key: String, ep: String, col: Color) -> void:
	rank_key = key
	epithet = ep
	accent = col
	if _rank != null:
		_rank.text = key
		_rank.add_theme_color_override("font_color", col)
	if _epithet != null:
		_epithet.text = "· %s" % ep
		_epithet.add_theme_color_override("font_color", col.lerp(Color(1.0, 0.97, 0.90), 0.55))
	queue_redraw()

func full_text() -> String:
	return "评价 %s · %s" % [rank_key, epithet]

func _chamfer(inset: float, cut: float) -> PackedVector2Array:
	var x0 := inset
	var y0 := inset
	var x1 := maxf(size.x - inset, x0)
	var y1 := maxf(size.y - inset, y0)
	var c := minf(cut, minf(x1 - x0, y1 - y0) * 0.5)
	return PackedVector2Array([
		Vector2(x0 + c, y0), Vector2(x1 - c, y0), Vector2(x1, y0 + c),
		Vector2(x1, y1 - c), Vector2(x1 - c, y1), Vector2(x0 + c, y1),
		Vector2(x0, y1 - c), Vector2(x0, y0 + c),
	])

func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array(pts)
	if pts.size() > 0:
		out.append(pts[0])
	return out

func _draw() -> void:
	if size.x < 16.0 or size.y < 10.0:
		return
	var outer := _chamfer(1.2, 11.0)
	var inner := _chamfer(4.6, 8.5)
	# 1) 暗墨底 + 评级色低透明度内衬（纯色硬边，无光晕）
	draw_colored_polygon(outer, Color(0.050, 0.042, 0.030, 0.96))
	draw_colored_polygon(inner, Color(accent.r, accent.g, accent.b, 0.11))
	# 2) 锐利暗金粗边框 + 评级色内发丝线
	draw_polyline(_closed(outer), Color(0.84, 0.68, 0.34, 0.98), 2.2, true)
	draw_polyline(_closed(inner), Color(accent.r, accent.g, accent.b, 0.66), 1.0, true)
	# 3) 左右锐利菱形饰钉 + 内侧暗金分隔短线
	var cy := size.y * 0.5
	for sx_v in [15.0, size.x - 15.0]:
		var sx := float(sx_v)
		var d := 4.2
		var diamond := PackedVector2Array([
			Vector2(sx, cy - d), Vector2(sx + d * 0.72, cy),
			Vector2(sx, cy + d), Vector2(sx - d * 0.72, cy),
		])
		draw_colored_polygon(diamond, accent)
		draw_polyline(_closed(diamond), Color(0.06, 0.045, 0.02, 0.90), 1.0, true)
	draw_line(Vector2(27.0, 5.0), Vector2(27.0, size.y - 5.0), Color(0.84, 0.68, 0.34, 0.36), 1.0, true)
	draw_line(Vector2(size.x - 27.0, 5.0), Vector2(size.x - 27.0, size.y - 5.0), Color(0.84, 0.68, 0.34, 0.36), 1.0, true)
