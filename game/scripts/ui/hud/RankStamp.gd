extends Control
## 战后评级大印章（S+ / S / A / B）：锐利切角暗金边框勋章 + 评级色大字 + 评语，
## 随结算卡弹出执行 1.55× → 1.0× 落章弹入动效（纯色硬边，无外发光）。

var rank_key: String = "A"
var epithet: String = ""
var accent: Color = Color(0.31, 0.90, 0.95)

func _init() -> void:
	name = "ResultRankStamp"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(372, 46)
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER

func set_rank(key: String, ep: String, col: Color) -> void:
	rank_key = key
	epithet = ep
	accent = col
	queue_redraw()

func full_text() -> String:
	return "评价 %s · %s" % [rank_key, epithet]

func _chamfer(inset: float, cut: float) -> PackedVector2Array:
	var x0: float = inset
	var y0: float = inset
	var x1: float = maxf(size.x - inset, x0)
	var y1: float = maxf(size.y - inset, y0)
	var c: float = minf(cut, minf(x1 - x0, y1 - y0) * 0.5)
	return PackedVector2Array([
		Vector2(x0 + c, y0), Vector2(x1 - c, y0), Vector2(x1, y0 + c),
		Vector2(x1, y1 - c), Vector2(x1 - c, y1), Vector2(x0 + c, y1),
		Vector2(x0, y1 - c), Vector2(x0, y0 + c),
	])

func _closed(pts: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array(pts)
	if pts.size() > 0:
		out.append(pts[0])
	return out

## 直接按字号视觉中线落笔，彻底绕开中文字体 3× 行高与非对称 ascent 导致的下偏/顶出。
func _draw_centered_segment(font: Font, x: float, cy: float, txt: String, fs: int, col: Color, outline: int, baseline_ratio: float) -> void:
	var pos: Vector2 = Vector2(x, cy + float(fs) * baseline_ratio)
	draw_string_outline(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, outline, Color(0.02, 0.015, 0.01, 0.92))
	draw_string(font, pos, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

func _draw() -> void:
	if size.x < 16.0 or size.y < 10.0:
		return
	var outer: PackedVector2Array = _chamfer(1.2, 11.0)
	var inner: PackedVector2Array = _chamfer(4.6, 8.5)
	# 1) 暗墨底 + 评级色低透明度内衬（纯色硬边，无光晕）
	draw_colored_polygon(outer, Color(0.050, 0.042, 0.030, 0.96))
	draw_colored_polygon(inner, Color(accent.r, accent.g, accent.b, 0.11))
	# 2) 锐利暗金粗边框 + 评级色内发丝线
	draw_polyline(_closed(outer), Color(0.84, 0.68, 0.34, 0.98), 2.2, true)
	draw_polyline(_closed(inner), Color(accent.r, accent.g, accent.b, 0.66), 1.0, true)
	# 3) 左右锐利菱形饰钉 + 内侧暗金分隔短线
	var cy: float = size.y * 0.5
	for sx_v: float in [15.0, size.x - 15.0]:
		var d: float = 4.2
		var diamond: PackedVector2Array = PackedVector2Array([
			Vector2(sx_v, cy - d), Vector2(sx_v + d * 0.72, cy),
			Vector2(sx_v, cy + d), Vector2(sx_v - d * 0.72, cy),
		])
		draw_colored_polygon(diamond, accent)
		draw_polyline(_closed(diamond), Color(0.06, 0.045, 0.02, 0.90), 1.0, true)
	draw_line(Vector2(27.0, 5.0), Vector2(27.0, size.y - 5.0), Color(0.84, 0.68, 0.34, 0.36), 1.0, true)
	draw_line(Vector2(size.x - 27.0, 5.0), Vector2(size.x - 27.0, size.y - 5.0), Color(0.84, 0.68, 0.34, 0.36), 1.0, true)
	# 4) 三段文字水平拼接居中 + 各自按视觉中线对齐到勋章几何中心 cy
	var font: Font = get_theme_default_font()
	if font == null:
		return
	var pre_txt: String = "评价"
	var ep_txt: String = "· %s" % (epithet if not epithet.is_empty() else "稳健交锋")
	var pre_w: float = font.get_string_size(pre_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var rank_w: float = font.get_string_size(rank_key, HORIZONTAL_ALIGNMENT_LEFT, -1, 31).x
	var ep_w: float = font.get_string_size(ep_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
	var gap: float = 8.0
	var total_w: float = pre_w + gap + rank_w + gap + ep_w
	var x: float = (size.x - total_w) * 0.5
	var ep_col: Color = accent.lerp(Color(1.0, 0.97, 0.90), 0.55)
	_draw_centered_segment(font, x, cy, pre_txt, 15, Color(0.88, 0.80, 0.62), 3, 0.35)
	_draw_centered_segment(font, x + pre_w + gap, cy, rank_key, 31, accent, 5, 0.36)
	_draw_centered_segment(font, x + pre_w + gap + rank_w + gap, cy, ep_txt, 16, ep_col, 3, 0.35)
