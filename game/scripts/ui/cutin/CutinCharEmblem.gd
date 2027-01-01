extends RefCounted
## 四角色领域切入专属矢量印章与横幅动效配置（纯 _draw() 抗锯齿几何，零外部贴图）。

static func get_style(char_id: String) -> Dictionary:
	match char_id:
		"whale":
			return {
				"slope": 0.025, "title_color": Color("#d8f3ff"), "streak_deg": 22.0, "cross_streaks": false,
				"fade_dur": 0.10, "bar_scale_y0": 0.22, "bar_dur": 0.20, "bar_trans": Tween.TRANS_CUBIC,
				"seal_scale0": 1.16, "seal_rot0": -0.16, "seal_dur": 0.22, "seal_trans": Tween.TRANS_CUBIC,
				"portrait_dx": 52.0, "portrait_dur": 0.22, "portrait_trans": Tween.TRANS_CUBIC, "bracket_dur": 0.22,
			}
		"claude":
			return {
				"slope": 0.060, "title_color": Color("#ffe2c8"), "streak_deg": 40.0, "cross_streaks": false,
				"fade_dur": 0.06, "bar_scale_y0": 0.06, "bar_dur": 0.11, "bar_trans": Tween.TRANS_EXPO,
				"seal_scale0": 1.34, "seal_rot0": 0.0, "seal_dur": 0.13, "seal_trans": Tween.TRANS_EXPO,
				"portrait_dx": 28.0, "portrait_dur": 0.12, "portrait_trans": Tween.TRANS_EXPO, "bracket_dur": 0.14,
			}
		"chatgpt":
			return {
				"slope": 0.015, "title_color": Color("#fff7e0"), "streak_deg": 18.0, "cross_streaks": false,
				"fade_dur": 0.07, "bar_scale_y0": 0.08, "bar_dur": 0.15, "bar_trans": Tween.TRANS_BACK,
				"seal_scale0": 0.62, "seal_rot0": 0.0, "seal_dur": 0.18, "seal_trans": Tween.TRANS_BACK,
				"portrait_dx": 44.0, "portrait_dur": 0.16, "portrait_trans": Tween.TRANS_QUART, "bracket_dur": 0.17,
			}
		"gemini":
			return {
				"slope": 0.042, "title_color": Color("#f2e4ff"), "streak_deg": 32.0, "cross_streaks": true,
				"fade_dur": 0.06, "bar_scale_y0": 0.14, "bar_dur": 0.16, "bar_trans": Tween.TRANS_QUINT,
				"seal_scale0": 1.28, "seal_rot0": 0.28, "seal_dur": 0.19, "seal_trans": Tween.TRANS_BACK,
				"portrait_dx": -36.0, "portrait_dur": 0.15, "portrait_trans": Tween.TRANS_BACK, "bracket_dur": 0.19,
			}
		_:
			return {
				"slope": 0.040, "title_color": Color("#f1dfc3"), "streak_deg": 32.0, "cross_streaks": false,
				"fade_dur": 0.08, "bar_scale_y0": 0.12, "bar_dur": 0.15, "bar_trans": Tween.TRANS_BACK,
				"seal_scale0": 1.24, "seal_rot0": 0.0, "seal_dur": 0.19, "seal_trans": Tween.TRANS_BACK,
				"portrait_dx": 36.0, "portrait_dur": 0.17, "portrait_trans": Tween.TRANS_QUAD, "bracket_dur": 0.20,
			}

static func draw_seal(
	ci: CanvasItem, char_id: String, c: Vector2, r: float,
	pri: Color, sec: Color, accent: Color, is_closed: bool, is_clash: bool
) -> void:
	match char_id:
		"whale": _draw_whale(ci, c, r, pri, sec, is_closed, is_clash)
		"claude": _draw_claude(ci, c, r, pri, is_closed, is_clash)
		"chatgpt": _draw_chatgpt(ci, c, r, is_closed, is_clash)
		"gemini": _draw_gemini(ci, c, r, is_closed, is_clash)
		_: _draw_default(ci, c, r, accent, is_closed, is_clash)

static func _fill_stroke(ci: CanvasItem, pts: PackedVector2Array, fill: Color, stroke: Color, w: float) -> void:
	ci.draw_colored_polygon(pts, fill)
	var loop: PackedVector2Array = pts.duplicate()
	loop.append(pts[0])
	ci.draw_polyline(loop, stroke, w, true)

static func _draw_ring(ci: CanvasItem, c: Vector2, r: float, col: Color, w: float, closed: bool) -> void:
	if closed:
		ci.draw_arc(c, r, 0.0, TAU, 64, col, w, true)
		return
	for i: int in 8:
		ci.draw_arc(c, r, TAU * float(i) / 8.0 + 0.10, TAU * float(i + 1) / 8.0 - 0.10, 8, col, w, true)

static func _star4(c: Vector2, r_outer: float, r_inner: float) -> PackedVector2Array:
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in 8:
		var ang: float = float(i) * (PI * 0.25)
		pts.append(c + Vector2(cos(ang), sin(ang)) * (r_outer if i % 2 == 0 else r_inner))
	return pts

static func _draw_ellipse(ci: CanvasItem, c: Vector2, rx: float, ry: float, rot: float, col: Color, w: float, closed: bool) -> void:
	var cs: float = cos(rot)
	var sn: float = sin(rot)
	var pts: PackedVector2Array = PackedVector2Array()
	for i: int in 49:
		var t: float = TAU * float(i) / 48.0
		var lx: float = cos(t) * rx
		var ly: float = sin(t) * ry
		var p: Vector2 = c + Vector2(lx * cs - ly * sn, lx * sn + ly * cs)
		if closed or (i % 6) < 4:
			pts.append(p)
		elif pts.size() >= 2:
			ci.draw_polyline(pts, col, w, true)
			pts = PackedVector2Array()
	if pts.size() >= 2:
		ci.draw_polyline(pts, col, w, true)

## Whale：深海双环潮汐罗盘 + 浪弧/水滴纹章（青蓝微金）
static func _draw_whale(ci: CanvasItem, c: Vector2, r: float, pri: Color, sec: Color, is_closed: bool, is_clash: bool) -> void:
	var cyan: Color = Color("#ffe07a", 0.96) if is_clash else pri.lerp(Color("#38d6ff"), 0.55)
	var gold: Color = Color("#e8c878", 0.92)
	var foam: Color = Color("#c8f4ff", 0.94)
	_draw_ring(ci, c, r, cyan, 2.3, is_closed or is_clash)
	ci.draw_arc(c, r - 5.4, 0.0, TAU, 56, Color(gold, 0.85), 1.3, true)
	for i: int in 8:
		var ang: float = TAU * float(i) / 8.0
		var d: Vector2 = Vector2(cos(ang), sin(ang))
		if i % 2 == 0:
			var perp: Vector2 = Vector2(-d.y, d.x) * 2.4
			ci.draw_colored_polygon(PackedVector2Array([c + d * (r - 0.8), c + d * (r - 9.5) + perp, c + d * (r - 12.2), c + d * (r - 9.5) - perp]), gold)
		else:
			ci.draw_line(c + d * (r - 5.6), c + d * (r - 1.4), Color(cyan, 0.78), 1.4, true)
	ci.draw_arc(c + Vector2(0.0, 2.0), r * 0.52, PI * 0.12, PI * 0.88, 20, cyan, 2.0, true)
	ci.draw_arc(c + Vector2(0.0, 6.2), r * 0.36, PI * 0.18, PI * 0.82, 16, Color(foam, 0.82), 1.4, true)
	var drop: PackedVector2Array = PackedVector2Array([
		c + Vector2(0.0, -r * 0.38), c + Vector2(r * 0.21, r * 0.02), c + Vector2(r * 0.13, r * 0.20),
		c + Vector2(0.0, r * 0.25), c + Vector2(-r * 0.13, r * 0.20), c + Vector2(-r * 0.21, r * 0.02)])
	_fill_stroke(ci, drop, Color(sec.lerp(cyan, 0.65), 0.26), foam, 1.8)
	ci.draw_circle(c + Vector2(r * 0.34, -r * 0.28), 2.3, foam)
	ci.draw_circle(c + Vector2(r * 0.44, -r * 0.12), 1.5, gold)
	ci.draw_circle(c + Vector2(-r * 0.36, -r * 0.24), 1.6, Color(cyan, 0.85))

## Claude：八角赤金律令法印 + 天平/剑锋十字印（绯红炽金）
static func _draw_claude(ci: CanvasItem, c: Vector2, r: float, pri: Color, is_closed: bool, is_clash: bool) -> void:
	var crim: Color = Color("#ffe07a", 0.96) if is_clash else pri.lerp(Color("#ff4b3a"), 0.55)
	var gold: Color = Color("#f6c562", 0.96)
	var oct: PackedVector2Array = PackedVector2Array()
	var oct_in: PackedVector2Array = PackedVector2Array()
	for i: int in 9:
		var d: Vector2 = Vector2(cos(PI * 0.125 + float(i) * (TAU / 8.0)), sin(PI * 0.125 + float(i) * (TAU / 8.0)))
		oct.append(c + d * r)
		oct_in.append(c + d * (r - 5.2))
	if is_closed or is_clash:
		ci.draw_polyline(oct, crim, 2.4, true)
	else:
		for i: int in 8:
			ci.draw_line(oct[i].lerp(oct[i + 1], 0.14), oct[i].lerp(oct[i + 1], 0.86), crim, 2.2, true)
	ci.draw_polyline(oct_in, Color(gold, 0.82), 1.3, true)
	var by: float = c.y - r * 0.10
	var bw: float = r * 0.52
	ci.draw_line(Vector2(c.x - bw, by), Vector2(c.x + bw, by), gold, 2.0, true)
	for sx: float in [-1.0, 1.0]:
		var px: float = c.x + sx * bw
		ci.draw_polyline(PackedVector2Array([Vector2(px, by), Vector2(px - 6.0, by + 11.0), Vector2(px + 6.0, by + 11.0), Vector2(px, by)]), Color(crim, 0.88), 1.4, true)
	var blade: PackedVector2Array = PackedVector2Array([
		c + Vector2(0.0, -r * 0.62), c + Vector2(4.2, -r * 0.12), c + Vector2(2.6, r * 0.42),
		c + Vector2(0.0, r * 0.58), c + Vector2(-2.6, r * 0.42), c + Vector2(-4.2, -r * 0.12)])
	_fill_stroke(ci, blade, Color(crim, 0.28), gold, 1.8)
	ci.draw_line(c + Vector2(-9.0, -r * 0.28), c + Vector2(9.0, -r * 0.28), crim, 2.2, true)

## ChatGPT：圣白八芒龙翼日冕徽记 + 辐射星芒（纯白淡金/翠青边缘）
static func _draw_chatgpt(ci: CanvasItem, c: Vector2, r: float, is_closed: bool, is_clash: bool) -> void:
	var white: Color = Color("#fffdf6", 0.98)
	var gold: Color = Color("#ffe07a", 0.98) if is_clash else Color("#f4d88c", 0.94)
	var teal: Color = Color("#56e8d4", 0.88)
	_draw_ring(ci, c, r - 4.0, gold, 1.8, is_closed or is_clash)
	for i: int in 8:
		var d: Vector2 = Vector2(cos(TAU * float(i) / 8.0), sin(TAU * float(i) / 8.0))
		ci.draw_line(c + d * (r - 4.2), c + d * (r + (1.2 if i % 2 == 0 else -1.0)), white if i % 2 == 0 else teal, 2.0 if i % 2 == 0 else 1.5, true)
	for sx: float in [-1.0, 1.0]:
		var w1: PackedVector2Array = PackedVector2Array([c + Vector2(sx * 7.0, 7.0), c + Vector2(sx * r * 0.72, -r * 0.28), c + Vector2(sx * r * 0.56, 3.0)])
		_fill_stroke(ci, w1, Color(teal, 0.22), white, 1.7)
		ci.draw_polyline(PackedVector2Array([c + Vector2(sx * 6.0, 11.0), c + Vector2(sx * r * 0.56, r * 0.08), c + Vector2(sx * r * 0.34, r * 0.30)]), gold, 1.5, true)
	_fill_stroke(ci, _star4(c, r * 0.36, r * 0.14), Color(white, 0.30), white, 1.8)
	ci.draw_circle(c, 2.6, gold)

## Gemini：错位双子四角星棱镜徽章 + 轨线双环（紫青幻彩）
static func _draw_gemini(ci: CanvasItem, c: Vector2, r: float, is_closed: bool, is_clash: bool) -> void:
	var vio: Color = Color("#ffe07a", 0.96) if is_clash else Color("#b878ff", 0.95)
	var cyan: Color = Color("#54f0ff", 0.95)
	var star_w: Color = Color("#f6eeff", 0.98)
	_draw_ellipse(ci, c, r * 0.96, r * 0.44, 0.50, vio, 1.8, is_closed or is_clash)
	_draw_ellipse(ci, c, r * 0.96, r * 0.44, -0.50, cyan, 1.8, is_closed or is_clash)
	var c1: Vector2 = c + Vector2(-r * 0.16, -r * 0.13)
	var c2: Vector2 = c + Vector2(r * 0.18, r * 0.15)
	ci.draw_line(c1, c2, Color(star_w, 0.52), 1.2, true)
	_fill_stroke(ci, _star4(c1, r * 0.42, r * 0.11), Color(cyan, 0.30), star_w, 1.8)
	_fill_stroke(ci, _star4(c2, r * 0.32, r * 0.09), Color(vio, 0.34), cyan, 1.7)
	for ofs: Vector2 in [Vector2(r * 0.42, -r * 0.34), Vector2(-r * 0.42, r * 0.36)]:
		_fill_stroke(ci, _star4(c + ofs, 3.6, 1.2), Color(star_w, 0.35), star_w, 1.2)

## 兜底徽记（自定义/未知角色）
static func _draw_default(ci: CanvasItem, c: Vector2, r: float, accent: Color, is_closed: bool, is_clash: bool) -> void:
	var col: Color = Color("#ffe07a", 0.96) if is_clash else Color(0.85, 0.67, 0.34, 0.96).lerp(accent, 0.28)
	_draw_ring(ci, c, r, col, 2.2, is_closed or is_clash)
	ci.draw_arc(c, r - 6.0, 0.0, TAU, 48, Color(col, 0.72), 1.3, true)
	_fill_stroke(ci, _star4(c, r * 0.48, r * 0.20), Color(col, 0.18), col, 1.7)
	ci.draw_circle(c, 2.0, col)
