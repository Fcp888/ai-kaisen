extends RefCounted
## 领域过场纯 _draw() 抗锯齿矢量层（全屏暗幕、斜切色带、角色专属矢量印章）与速度线/四角折线构建。

const CutinCharEmblem = preload("res://scripts/ui/cutin/CutinCharEmblem.gd")

static func create_veil() -> CutinVeil:
	var veil: CutinVeil = CutinVeil.new()
	veil.set_anchors_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return veil

static func create_ribbon(band_h: float, slope: float, ribbon_h: float, bleed: float) -> SlantRibbon:
	var bar: SlantRibbon = SlantRibbon.new()
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = 0.0
	bar.offset_right = 0.0
	bar.offset_top = -band_h * 0.5
	bar.offset_bottom = band_h * 0.5
	bar.slope = slope
	bar.ribbon_h = ribbon_h
	bar.bleed = bleed
	return bar

static func create_seal(seal_size: float) -> SealEmblem:
	var seal: SealEmblem = SealEmblem.new()
	seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	seal.size = Vector2(seal_size, seal_size)
	return seal

static func build_fx_and_brackets(
	banner_bar: Control,
	content: Control,
	band_h: float,
	strip_h: float,
	streak_count: int,
	speedlines: Array[ColorRect],
	brackets: Array[ColorRect]
) -> Control:
	# 速度线裁切槽：130px 高，始终落在斜切深墨底板内（斜带最小半高 110-36=74 > 65）。
	var fx_clip: Control = Control.new()
	fx_clip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	fx_clip.offset_left = 0.0
	fx_clip.offset_right = 0.0
	fx_clip.offset_top = (band_h - strip_h) * 0.5
	fx_clip.offset_bottom = (band_h + strip_h) * 0.5
	fx_clip.clip_contents = true
	fx_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_bar.add_child(fx_clip)

	# 先画斜线，让边框、角标、篆印和文字始终在上层。
	speedlines.clear()
	for i: int in streak_count:
		var streak: ColorRect = ColorRect.new()
		streak.mouse_filter = Control.MOUSE_FILTER_IGNORE
		streak.size = Vector2(3.4 if i % 3 == 0 else 1.8, 240.0)
		streak.rotation_degrees = 32.0
		fx_clip.add_child(streak)
		speedlines.append(streak)

	# 四角短折线围住「篆印 + 文字」整组，左右从中心向外展开。
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	banner_bar.add_child(content)
	brackets.clear()
	var lengths: Array[Vector2] = [Vector2(44.0, 2.0), Vector2(2.0, 16.0)]
	for _x: int in [-1, 1]:
		for _y: int in [-1, 1]:
			for length: Vector2 in lengths:
				var bar: ColorRect = ColorRect.new()
				bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
				content.add_child(bar)
				bar.size = length
				brackets.append(bar)
	return fx_clip

static func layout_brackets(
	brackets: Array[ColorRect],
	cx: float,
	band_h: float,
	bracket_hw: float,
	bracket_half_h: float
) -> void:
	for i: int in brackets.size():
		var bar: ColorRect = brackets[i]
		var side_x: float = -1.0 if i < 4 else 1.0
		var side_y: float = 1.0 if (i % 4) >= 2 else -1.0
		var corner_x: float = cx + side_x * bracket_hw
		var corner_y: float = band_h * 0.5 + side_y * bracket_half_h
		if i % 2 == 0:
			bar.size = Vector2(44.0, 2.0)
			bar.position = Vector2(corner_x if side_x < 0.0 else corner_x - bar.size.x, corner_y - 1.0)
		else:
			bar.size = Vector2(2.0, 16.0)
			bar.position = Vector2(corner_x - 1.0, corner_y if side_y < 0.0 else corner_y - bar.size.y)
		bar.pivot_offset = Vector2(bar.size.x if side_x < 0.0 else 0.0, 0.0)

static func apply_ribbon_theme(
	bar: SlantRibbon,
	seal: SealEmblem,
	pri: Color,
	sec: Color,
	closed_mode: bool,
	clash_counter: bool,
	char_id: String = ""
) -> void:
	var style: Dictionary = CutinCharEmblem.get_style(char_id)
	bar.char_id = char_id
	bar.slope = float(style["slope"])
	bar.pri = pri
	bar.sec = sec
	bar.is_closed_mode = closed_mode
	bar.is_clash_mode = clash_counter
	seal.char_id = char_id
	seal.pri = pri
	seal.sec = sec
	seal.is_closed_mode = closed_mode
	seal.is_clash_mode = clash_counter
	seal.accent = sec if clash_counter else (
		pri.lerp(Color(1.0, 0.62, 0.24), 0.35) if closed_mode else pri.lerp(Color(0.35, 0.88, 1.0), 0.45)
	)

# ====================== 纯 _draw() 抗锯齿矢量层 ======================

## 全屏暗幕：纵向渐变 + 左右贴边暗角。四边各外扩 4px，任何宽高比都不露底、不出现接缝。
class CutinVeil extends Control:
	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w <= 1.0 or h <= 1.0:
			return
		var cy: float = h * 0.5
		var top: Color = Color(0.010, 0.013, 0.034, 0.58)
		var mid: Color = Color(0.012, 0.016, 0.044, 0.78)
		var bot: Color = Color(0.008, 0.010, 0.026, 0.64)
		draw_polygon(
			PackedVector2Array([Vector2(-4.0, -4.0), Vector2(w + 4.0, -4.0), Vector2(w + 4.0, cy), Vector2(-4.0, cy)]),
			PackedColorArray([top, top, mid, mid]))
		draw_polygon(
			PackedVector2Array([Vector2(-4.0, cy), Vector2(w + 4.0, cy), Vector2(w + 4.0, h + 4.0), Vector2(-4.0, h + 4.0)]),
			PackedColorArray([mid, mid, bot, bot]))
		var side: Color = Color(0.004, 0.005, 0.014, 0.40)
		var clear: Color = Color(0.004, 0.005, 0.014, 0.0)
		var vw: float = clampf(w * 0.15, 110.0, 250.0)
		draw_polygon(
			PackedVector2Array([Vector2(-4.0, -4.0), Vector2(vw, -4.0), Vector2(vw, h + 4.0), Vector2(-4.0, h + 4.0)]),
			PackedColorArray([side, clear, clear, side]))
		draw_polygon(
			PackedVector2Array([Vector2(w - vw, -4.0), Vector2(w + 4.0, -4.0), Vector2(w + 4.0, h + 4.0), Vector2(w - vw, h + 4.0)]),
			PackedColorArray([clear, side, side, clear]))

## 斜切色带：主色氛围宽带 + 次色衬带 + 深墨斜切底板 + 上下双色斩线与外侧副线。
## 所有条带左右各外扩 bleed，并以逐顶点颜色在两端渐隐，超宽屏不会出现断头或露边。
class SlantRibbon extends Control:
	var char_id: String = ""
	var pri: Color = Color(0.30, 0.80, 1.0)
	var sec: Color = Color(0.90, 0.70, 0.30)
	var slope: float = 0.04
	var ribbon_h: float = 220.0
	var bleed: float = 96.0
	var is_closed_mode: bool = true
	var is_clash_mode: bool = false

	func _edge_y(x: float, offset: float) -> float:
		return size.y * 0.5 + offset + (x - size.x * 0.5) * slope

	func _strip(x0: float, x1: float, half_h: float, c_lt: Color, c_rt: Color, c_lb: Color, c_rb: Color) -> void:
		draw_polygon(
			PackedVector2Array([
				Vector2(x0, _edge_y(x0, -half_h)), Vector2(x1, _edge_y(x1, -half_h)),
				Vector2(x1, _edge_y(x1, half_h)), Vector2(x0, _edge_y(x0, half_h))]),
			PackedColorArray([c_lt, c_rt, c_rb, c_lb]))

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w <= 1.0 or h <= 1.0:
			return
		var cx: float = w * 0.5
		var x0: float = -bleed
		var x1: float = w + bleed
		var half: float = ribbon_h * 0.5
		# 封闭结界厚重压场，开放领域外扩透光，对顶切入双金加亮。
		var aura_extra: float = 54.0 if (is_closed_mode or is_clash_mode) else 72.0
		var aura_col: Color = pri if (is_closed_mode or is_clash_mode) else pri.lerp(Color(0.30, 0.86, 1.0), 0.24)
		# 1) 主色氛围斜切宽带（左右渐隐）
		var p_mid: Color = Color(aura_col, 0.22 if is_closed_mode else 0.26)
		var p_bot_mid: Color = Color(aura_col.darkened(0.30), 0.17 if is_closed_mode else 0.20)
		_strip(x0, cx, half + aura_extra, Color(aura_col, 0.0), p_mid, Color(aura_col.darkened(0.30), 0.0), p_bot_mid)
		_strip(cx, x1, half + aura_extra, p_mid, Color(aura_col, 0.0), p_bot_mid, Color(aura_col.darkened(0.30), 0.0))
		# 2) 次色细长衬带（更宽更淡）
		var s_mid: Color = Color(sec, 0.12 if is_closed_mode else 0.15)
		var s_bot_mid: Color = Color(sec, 0.10 if is_closed_mode else 0.12)
		_strip(x0, cx, half + 26.0, Color(sec, 0.0), s_mid, Color(sec, 0.0), s_bot_mid)
		_strip(cx, x1, half + 26.0, s_mid, Color(sec, 0.0), s_bot_mid, Color(sec, 0.0))
		# 3) 深墨斜切主底板（封闭更深沉压场，开放略透亮无壁感）
		var ink_top: Color = Color(0.012, 0.016, 0.042, 0.91 if is_closed_mode else 0.84)
		var ink_bot: Color = Color(0.008, 0.010, 0.028, 0.95 if is_closed_mode else 0.88)
		_strip(x0, x1, half, ink_top, ink_top, ink_bot, ink_bot)
		# 4) 上下双色斜切斩线 + 外侧细副线（抗锯齿）
		var top_line: Color = Color(pri.lightened(0.14), 0.96)
		var bot_line: Color = Color(sec.lightened(0.10), 0.96)
		var sub_top: Color = Color("#ffe07a", 0.82) if is_clash_mode else (Color(sec, 0.72) if is_closed_mode else Color(0.42, 0.88, 1.0, 0.72))
		var sub_bot: Color = Color("#ffe07a", 0.82) if is_clash_mode else (Color(pri, 0.72) if is_closed_mode else Color(sec, 0.68))
		draw_line(Vector2(x0, _edge_y(x0, -half)), Vector2(x1, _edge_y(x1, -half)), top_line, 3.0 if is_closed_mode else 2.4, true)
		draw_line(Vector2(x0, _edge_y(x0, half)), Vector2(x1, _edge_y(x1, half)), bot_line, 3.0 if is_closed_mode else 2.4, true)
		draw_line(Vector2(x0, _edge_y(x0, -half - 9.0)), Vector2(x1, _edge_y(x1, -half - 9.0)), sub_top, 1.5, true)
		draw_line(Vector2(x0, _edge_y(x0, half + 9.0)), Vector2(x1, _edge_y(x1, half + 9.0)), sub_bot, 1.5, true)
		if is_closed_mode and not is_clash_mode:
			# 封闭结界内侧收束细线，强化「有壁困敌」边界感。
			var inner_col: Color = Color(pri.lerp(Color(1.0, 0.72, 0.36), 0.45), 0.38)
			draw_line(Vector2(x0, _edge_y(x0, -half + 6.0)), Vector2(x1, _edge_y(x1, -half + 6.0)), inner_col, 1.1, true)
			draw_line(Vector2(x0, _edge_y(x0, half - 6.0)), Vector2(x1, _edge_y(x1, half - 6.0)), inner_col, 1.1, true)
		_draw_char_trim(x0, x1, half)

	func _draw_char_trim(x0: float, x1: float, half: float) -> void:
		match char_id:
			"whale":
				# 深海浪涌波纹饰边 + 潮汐水泡点
				var wave_col: Color = Color(pri.lerp(Color("#a8ecff"), 0.50), 0.52)
				var dot_col: Color = Color("#e8c878", 0.65)
				for side: float in [-1.0, 1.0]:
					var pts: PackedVector2Array = PackedVector2Array()
					var step: float = 28.0
					var x: float = x0
					while x <= x1:
						var y_wave: float = sin(x * 0.045 + side * 1.2) * 3.2
						pts.append(Vector2(x, _edge_y(x, side * (half + 15.0)) + y_wave))
						x += step
					if pts.size() >= 2:
						draw_polyline(pts, wave_col, 1.3, true)
					var bx: float = x0 + 48.0
					while bx < x1:
						draw_circle(Vector2(bx, _edge_y(bx, side * (half + 20.5))), 1.7, dot_col)
						bx += 136.0
			"claude":
				# 律令赤金斜切刻齿与双断裁决纹
				var notch_col: Color = Color(sec.lerp(Color("#ff6448"), 0.45), 0.68)
				var x: float = x0 + 36.0
				while x < x1:
					for side: float in [-1.0, 1.0]:
						var y_base: float = _edge_y(x, side * (half + 2.0))
						draw_line(Vector2(x, y_base), Vector2(x + 9.0, y_base + side * 7.5), notch_col, 1.6, true)
						draw_line(Vector2(x + 15.0, _edge_y(x + 15.0, side * (half + 14.0))), Vector2(x + 39.0, _edge_y(x + 39.0, side * (half + 14.0))), Color("#f6c562", 0.56), 1.4, true)
					x += 84.0
			"chatgpt":
				# 圣白双金威仪细线 + 翠青菱形星芒节
				var gold_line: Color = Color("#fff1c2", 0.62)
				var teal_pip: Color = Color("#56e8d4", 0.72)
				for side: float in [-1.0, 1.0]:
					draw_line(Vector2(x0, _edge_y(x0, side * (half + 15.5))), Vector2(x1, _edge_y(x1, side * (half + 15.5))), gold_line, 1.2, true)
					var px: float = x0 + 52.0
					while px < x1:
						var py: float = _edge_y(px, side * (half + 15.5))
						var dia: PackedVector2Array = PackedVector2Array([
							Vector2(px, py - 3.6), Vector2(px + 5.2, py), Vector2(px, py + 3.6), Vector2(px - 5.2, py)])
						draw_colored_polygon(dia, teal_pip)
						px += 120.0
			"gemini":
				# 双子错位紫青棱镜虚线段 + 微型星点
				var vio_col: Color = Color("#b878ff", 0.74)
				var cyan_col: Color = Color("#54f0ff", 0.74)
				var gx: float = x0 + 24.0
				var idx: int = 0
				while gx < x1:
					var col: Color = cyan_col if idx % 2 == 0 else vio_col
					var shift: float = 13.0 if idx % 2 == 0 else 18.5
					for side: float in [-1.0, 1.0]:
						draw_line(Vector2(gx, _edge_y(gx, side * (half + shift))), Vector2(gx + 34.0, _edge_y(gx + 34.0, side * (half + shift))), col, 1.6, true)
						draw_circle(Vector2(gx + 44.0, _edge_y(gx + 44.0, side * (half + shift))), 1.5, Color("#f6eeff", 0.78))
					gx += 64.0
					idx += 1

## 角色专属纯 _draw() 抗锯齿矢量印章（委托 CutinCharEmblem 绘制，无外发光/着色器）。
class SealEmblem extends Control:
	var char_id: String = ""
	var pri: Color = Color(0.30, 0.80, 1.0)
	var sec: Color = Color(0.90, 0.70, 0.30)
	var accent: Color = Color(0.85, 0.67, 0.34, 0.96)
	var is_closed_mode: bool = true
	var is_clash_mode: bool = false

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r_out: float = minf(size.x, size.y) * 0.5 - 2.5
		if r_out <= 8.0:
			return
		CutinCharEmblem.draw_seal(self, char_id, c, r_out, pri, sec, accent, is_closed_mode, is_clash_mode)
