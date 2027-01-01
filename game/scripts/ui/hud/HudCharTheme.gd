extends RefCounted
## 四角色 HUD 主题皮肤单一真源：集中定义边框色、副光色、高光倾向与角饰几何绘制。

const DEFAULT_THEME: Dictionary = {
	"id": "", "corner_style": "default",
	"border": Color(0.62, 0.49, 0.22, 0.96), "secondary": Color(0.88, 0.74, 0.36, 0.94),
	"highlight": Color(1.0, 0.96, 0.84, 1.0), "trough_tint": Color(0.040, 0.050, 0.078, 0.98),
	"disc_bg": Color(0.05, 0.14, 0.22, 0.93), "ult_ring": Color(0.96, 0.78, 0.34, 0.98),
	"pip_color": Color(1.0, 0.79, 0.35, 1.0), "readout_bg": Color(0.047, 0.090, 0.157, 0.90),
	"readout_jump": Color("#A2DFFF"), "readout_dash": Color("#74F4D0"),
}

const CHAR_THEMES: Dictionary = {
	"whale": {
		"id": "whale", "corner_style": "wave_arc",
		"border": Color("#2BC4F6"), "secondary": Color("#8BEBFF"), "highlight": Color("#C6F6FF"),
		"trough_tint": Color(0.032, 0.056, 0.095, 0.98), "disc_bg": Color(0.04, 0.13, 0.21, 0.94),
		"ult_ring": Color("#4DE2FF"), "pip_color": Color("#6EE8FF"),
		"readout_bg": Color(0.035, 0.085, 0.155, 0.90),
		"readout_jump": Color("#9BEBFF"), "readout_dash": Color("#59F2D8"),
	},
	"claude": {
		"id": "claude", "corner_style": "edict_bevel",
		"border": Color("#D84A3E"), "secondary": Color("#F4B858"), "highlight": Color("#FFD79A"),
		"trough_tint": Color(0.075, 0.036, 0.042, 0.98), "disc_bg": Color(0.16, 0.055, 0.065, 0.94),
		"ult_ring": Color("#FF8A4C"), "pip_color": Color("#FFB85C"),
		"readout_bg": Color(0.125, 0.045, 0.055, 0.90),
		"readout_jump": Color("#FFC98A"), "readout_dash": Color("#FF8068"),
	},
	"chatgpt": {
		"id": "chatgpt", "corner_style": "jade_twin",
		"border": Color("#E6EEF8"), "secondary": Color("#3FE0A8"), "highlight": Color("#FFF8E3"),
		"trough_tint": Color(0.045, 0.062, 0.075, 0.98), "disc_bg": Color(0.07, 0.115, 0.125, 0.94),
		"ult_ring": Color("#5CECC0"), "pip_color": Color("#6CF2C4"),
		"readout_bg": Color(0.055, 0.095, 0.105, 0.90),
		"readout_jump": Color("#EBF5FF"), "readout_dash": Color("#5CF0BA"),
	},
	"gemini": {
		"id": "gemini", "corner_style": "twin_star",
		"border": Color("#B678FF"), "secondary": Color("#52F2FF"), "highlight": Color("#E8D6FF"),
		"trough_tint": Color(0.058, 0.042, 0.105, 0.98), "disc_bg": Color(0.10, 0.065, 0.19, 0.94),
		"ult_ring": Color("#7AEBFF"), "pip_color": Color("#9CE8FF"),
		"readout_bg": Color(0.08, 0.055, 0.145, 0.90),
		"readout_jump": Color("#CFA4FF"), "readout_dash": Color("#63F5FF"),
	},
}

static func of(char_id: String) -> Dictionary:
	var key: String = char_id.strip_edges().to_lower()
	return CHAR_THEMES[key] if CHAR_THEMES.has(key) else DEFAULT_THEME

static func _diamond(cx: float, cy: float, rx: float, ry: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(cx, cy - ry), Vector2(cx + rx, cy), Vector2(cx, cy + ry), Vector2(cx - rx, cy),
	])

static func _star_poly(center: Vector2, outer_r: float, inner_r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in range(8):
		var ang: float = float(i) * PI * 0.25
		var rad: float = outer_r if (i % 2 == 0) else inner_r
		pts.append(center + Vector2(cos(ang) * rad, sin(ang) * rad))
	return pts

## 血条 30% 斩杀标与两端角色角饰（纯几何绘制，不改变控件尺寸）。
static func draw_bar_ornaments(canvas: CanvasItem, theme: Dictionary, pip_x: float, end_a: Vector2, end_b: Vector2, mirror: bool) -> void:
	var style_name: String = str(theme.get("corner_style", "default"))
	var border: Color = theme["border"]
	var sec: Color = theme["secondary"]
	var pip: Color = theme["pip_color"]
	var ends: Array[Vector2] = [end_a, end_b]
	match style_name:
		"wave_arc":
			canvas.draw_colored_polygon(_diamond(pip_x, 4.0, 3.4, 3.6), pip)
			for i in range(2):
				var p: Vector2 = ends[i]
				var inward: float = 1.0 if (i == 0) != mirror else -1.0
				var a0: float = -PI * 0.92 if inward > 0.0 else -PI * 0.42
				canvas.draw_arc(p + Vector2(4.0 * inward, 3.2), 4.2, a0, a0 + PI * 0.56, 10, Color(sec, 0.92), 1.4, true)
		"edict_bevel":
			canvas.draw_colored_polygon(_diamond(pip_x, 4.0, 4.0, 3.6), sec)
			canvas.draw_colored_polygon(_diamond(pip_x, 4.0, 2.0, 2.0), border)
			for i in range(2):
				var p: Vector2 = ends[i]
				var inward: float = 1.0 if (i == 0) != mirror else -1.0
				canvas.draw_polyline(PackedVector2Array([p + Vector2(0.0, 5.0), p, p + Vector2(6.5 * inward, 0.0)]), Color(sec, 0.96), 1.5, true)
		"jade_twin":
			canvas.draw_colored_polygon(_diamond(pip_x, 4.0, 3.6, 3.5), border)
			canvas.draw_circle(Vector2(pip_x, 4.0), 1.6, sec, true, -1.0, true)
			for i in range(2):
				var p: Vector2 = ends[i]
				var inward: float = 1.0 if (i == 0) != mirror else -1.0
				canvas.draw_line(p, p + Vector2(7.0 * inward, 0.0), Color(border, 0.95), 1.3, true)
				canvas.draw_line(p + Vector2(1.0 * inward, 2.2), p + Vector2(6.0 * inward, 2.2), Color(sec, 0.90), 1.1, true)
		"twin_star":
			canvas.draw_colored_polygon(_star_poly(Vector2(pip_x, 4.0), 4.2, 1.5), sec)
			for i in range(2):
				var p: Vector2 = ends[i]
				var inward: float = 1.0 if (i == 0) != mirror else -1.0
				canvas.draw_colored_polygon(_star_poly(p + Vector2(3.2 * inward, 1.6), 2.8, 1.0), border)
				canvas.draw_colored_polygon(_star_poly(p + Vector2(7.6 * inward, 4.2), 2.0, 0.7), sec)
		_:
			canvas.draw_colored_polygon(_diamond(pip_x, 4.0, 3.5, 3.5), pip)
			for i in range(2):
				var p: Vector2 = ends[i]
				var inward: float = 1.0 if (i == 0) != mirror else -1.0
				canvas.draw_line(p, p + Vector2(5.0 * inward, 0.0), Color(0.54, 0.39, 0.16, 0.95), 1.0)

## 技能圆盘外环角色角标（纯细线抗锯齿绘制，不改动热区或尺寸）。
static func draw_disc_ornaments(canvas: CanvasItem, theme: Dictionary, c: Vector2, r: float, is_ult: bool, is_melee: bool) -> void:
	var style_name: String = str(theme.get("corner_style", "default"))
	var border: Color = theme["border"]
	var sec: Color = theme["secondary"]
	var outer: float = r + (3.6 if (is_ult or is_melee) else 2.8)
	match style_name:
		"wave_arc":
			for deg: float in [-145.0, -35.0]:
				var a: float = deg_to_rad(deg)
				canvas.draw_arc(c, outer + 1.4, a - 0.24, a + 0.24, 12, Color(sec, 0.88), 1.6, true)
			canvas.draw_circle(c + Vector2(cos(deg_to_rad(-118.0)), sin(deg_to_rad(-118.0))) * (outer + 1.8), 1.7, sec, true, -1.0, true)
			canvas.draw_circle(c + Vector2(cos(deg_to_rad(-62.0)), sin(deg_to_rad(-62.0))) * (outer + 1.8), 1.4, border, true, -1.0, true)
		"edict_bevel":
			for deg: float in [-135.0, -45.0, 45.0, 135.0]:
				var a: float = deg_to_rad(deg)
				var rad_v: Vector2 = Vector2(cos(a), sin(a))
				var tan_v: Vector2 = Vector2(-sin(a), cos(a))
				var p: Vector2 = c + rad_v * (outer + 0.8)
				canvas.draw_colored_polygon(PackedVector2Array([
					p + rad_v * 2.8, p + tan_v * 2.4, p - rad_v * 1.6, p - tan_v * 2.4,
				]), sec if (deg < 0.0) else border)
		"jade_twin":
			canvas.draw_arc(c, outer + 1.6, deg_to_rad(-160.0), deg_to_rad(-20.0), 28, Color(border, 0.72), 1.1, true)
			canvas.draw_arc(c, outer - 0.4, deg_to_rad(-152.0), deg_to_rad(-28.0), 24, Color(sec, 0.88), 1.1, true)
			canvas.draw_circle(c + Vector2(0.0, -(outer + 1.6)), 1.9, sec, true, -1.0, true)
		"twin_star":
			var p_a: Vector2 = c + Vector2(cos(deg_to_rad(-42.0)), sin(deg_to_rad(-42.0))) * (outer + 1.4)
			var p_b: Vector2 = c + Vector2(cos(deg_to_rad(-138.0)), sin(deg_to_rad(-138.0))) * (outer + 1.4)
			canvas.draw_colored_polygon(_star_poly(p_a, 3.6, 1.2), sec)
			canvas.draw_colored_polygon(_star_poly(p_b, 2.8, 1.0), border)
			canvas.draw_circle(p_a + Vector2(4.2, -3.2), 1.2, border, true, -1.0, true)
