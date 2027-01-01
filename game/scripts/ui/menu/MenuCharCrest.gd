class_name MenuCharCrest
extends RefCounted
## 选人卡与 4P 槽位卡角色视觉签名：复用 HudCharTheme 色板，提供角标色、切角纹理与迷你矢量徽记。

const HudCharTheme = preload("res://scripts/ui/hud/HudCharTheme.gd")
const MODE_PORTRAIT_BADGE: int = 0
const MODE_CARD_CORNER: int = 1
const MODE_MINI_ICON: int = 2

const MECHANIC_HINTS: Dictionary = {
	"whale": "机制：Q 挂计费印记（最高3层）→ R 漩涡结算回蓝真伤",
	"claude": "机制：R 扇形消弹回蓝，命中沉默/施法目标触发审判破招",
	"chatgpt": "机制：E 突进获 2.2s 龙翼充盈，强化下发 Q 范围扩爆",
	"gemini": "机制：Q/E 叠满 3 层双星折射触发星辉爆裂与 2.2s 疾速",
}

static func theme_of(char_id: String) -> Dictionary:
	return HudCharTheme.of(char_id)
static func accent_color(char_id: String) -> Color:
	return theme_of(char_id)["border"] as Color
static func secondary_color(char_id: String) -> Color:
	return theme_of(char_id)["secondary"] as Color
static func mechanic_hint(char_id: String) -> String:
	return str(MECHANIC_HINTS.get(char_id.strip_edges().to_lower(), ""))

static func card_panel_style(char_id: String, bg_col: Color, role_ink: Color, emphasized: bool) -> StyleBoxFlat:
	var theme: Dictionary = theme_of(char_id)
	var c_border: Color = theme["border"] as Color
	var c_trough: Color = theme["trough_tint"] as Color
	var st: StyleBoxFlat = StyleBoxFlat.new()
	st.bg_color = bg_col.lerp(Color(c_trough.r, c_trough.g, c_trough.b, bg_col.a), 0.30)
	st.border_color = Color(role_ink.lerp(c_border, 0.56 if emphasized else 0.42), 0.86 if emphasized else 0.52)
	st.set_border_width_all(1)
	st.set_corner_radius_all(7)
	match str(theme.get("corner_style", "default")):
		"edict_bevel":
			st.corner_radius_top_right = 2
			st.corner_radius_bottom_left = 2
		"jade_twin":
			st.corner_radius_top_left = 9
			st.corner_radius_bottom_right = 9
		"twin_star":
			st.corner_radius_top_right = 10
	return st

static func attach_overlay(target: Control, mode: int, node_name: String) -> Control:
	var ov: CrestOverlay = CrestOverlay.new(mode)
	ov.name = node_name
	ov.set_anchors_preset(Control.PRESET_FULL_RECT)
	target.add_child(ov)
	return ov

static func create_mini_crest(px: float = 16.0) -> Control:
	var ov: CrestOverlay = CrestOverlay.new(MODE_MINI_ICON)
	ov.name = "CharMiniCrest"
	ov.custom_minimum_size = Vector2(px, px)
	ov.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ov.mouse_filter = Control.MOUSE_FILTER_PASS
	return ov

## 迷你矢量徽记：Whale 水滴潮环 / Claude 律令天平 / ChatGPT 圣白龙翼 / Gemini 虹彩双星。
static func draw_crest(canvas: CanvasItem, char_id: String, c: Vector2, r: float, alpha: float = 1.0) -> void:
	var theme: Dictionary = theme_of(char_id)
	var col_a: Color = Color(theme["border"] as Color, alpha)
	var col_b: Color = Color(theme["secondary"] as Color, alpha)
	match str(theme.get("corner_style", "default")):
		"wave_arc":
			canvas.draw_colored_polygon(PackedVector2Array([
				c + Vector2(0.0, -r * 0.85), c + Vector2(r * 0.56, r * 0.16),
				c + Vector2(0.0, r * 0.72), c + Vector2(-r * 0.56, r * 0.16),
			]), col_a)
			canvas.draw_arc(c + Vector2(0.0, r * 0.08), r * 0.96, deg_to_rad(25.0), deg_to_rad(155.0), 14, col_b, 1.25, true)
			canvas.draw_circle(c + Vector2(r * 0.58, -r * 0.45), maxf(1.0, r * 0.18), col_b, true, -1.0, true)
		"edict_bevel":
			canvas.draw_line(c + Vector2(0.0, -r * 0.78), c + Vector2(0.0, r * 0.78), col_b, 1.3, true)
			canvas.draw_line(c + Vector2(-r * 0.82, -r * 0.36), c + Vector2(r * 0.82, -r * 0.36), col_b, 1.3, true)
			for s: float in [-1.0, 1.0]:
				canvas.draw_colored_polygon(PackedVector2Array([
					c + Vector2(s * r * 0.82, -r * 0.22), c + Vector2(s * r * 0.44, r * 0.30), c + Vector2(s * r * 1.0, r * 0.30),
				]), col_a)
			canvas.draw_line(c + Vector2(-r * 0.42, r * 0.78), c + Vector2(r * 0.42, r * 0.78), col_b, 1.3, true)
		"jade_twin":
			for s: float in [-1.0, 1.0]:
				canvas.draw_colored_polygon(PackedVector2Array([
					c + Vector2(s * r * 0.10, r * 0.20), c + Vector2(s * r * 0.96, -r * 0.62),
					c + Vector2(s * r * 0.68, r * 0.12), c + Vector2(s * r * 0.30, r * 0.52),
				]), col_a)
			canvas.draw_circle(c + Vector2(0.0, -r * 0.08), maxf(1.3, r * 0.28), col_b, true, -1.0, true)
		"twin_star":
			canvas.draw_colored_polygon(_star4(c + Vector2(-r * 0.24, r * 0.12), r * 0.68, r * 0.23), col_a)
			canvas.draw_colored_polygon(_star4(c + Vector2(r * 0.46, -r * 0.38), r * 0.44, r * 0.15), col_b)
		_:
			canvas.draw_colored_polygon(_star4(c, r * 0.72, r * 0.38), col_a)

static func draw_corner_bevel(canvas: CanvasItem, rect: Rect2, char_id: String, emphasized: bool) -> void:
	if rect.size.x < 24.0 or rect.size.y < 16.0:
		return
	var theme: Dictionary = theme_of(char_id)
	var c_a: Color = Color(theme["border"] as Color, 0.42 if emphasized else 0.24)
	var c_b: Color = Color(theme["secondary"] as Color, 0.74 if emphasized else 0.46)
	var tr: Vector2 = Vector2(rect.size.x - 1.5, 1.5)
	canvas.draw_colored_polygon(PackedVector2Array([tr, tr + Vector2(-18.0, 0.0), tr + Vector2(0.0, 12.0)]), c_a)
	canvas.draw_line(tr + Vector2(-18.0, 0.5), tr + Vector2(-0.5, 12.0), c_b, 1.1, true)
	if str(theme.get("corner_style", "")) == "jade_twin":
		canvas.draw_line(tr + Vector2(-12.5, 0.5), tr + Vector2(-0.5, 8.2), c_b, 0.9, true)

static func _star4(center: Vector2, outer_r: float, inner_r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i: int in range(8):
		var ang: float = float(i) * PI * 0.25
		var rad: float = outer_r if (i % 2 == 0) else inner_r
		pts.append(center + Vector2(cos(ang) * rad, sin(ang) * rad))
	return pts

class CrestOverlay extends Control:
	var _mode: int = MODE_PORTRAIT_BADGE
	var _char_id: String = ""
	var _emphasized: bool = false
	func _init(p_mode: int = MODE_PORTRAIT_BADGE) -> void:
		_mode = p_mode
		mouse_filter = Control.MOUSE_FILTER_IGNORE
	func set_crest(p_char_id: String, p_emphasized: bool = false) -> void:
		if _char_id == p_char_id and _emphasized == p_emphasized:
			return
		_char_id = p_char_id
		_emphasized = p_emphasized
		queue_redraw()
	func _draw() -> void:
		if _char_id.is_empty():
			return
		var b_col: Color = MenuCharCrest.accent_color(_char_id)
		var bg: Color = MenuCharCrest.theme_of(_char_id)["trough_tint"] as Color
		if _mode == MODE_CARD_CORNER:
			MenuCharCrest.draw_corner_bevel(self, Rect2(Vector2.ZERO, size), _char_id, _emphasized)
		elif _mode == MODE_MINI_ICON:
			var r: float = minf(size.x, size.y) * 0.46
			var c: Vector2 = size * 0.5
			draw_circle(c, r, Color(bg.r, bg.g, bg.b, 0.92), true, -1.0, true)
			draw_arc(c, r, 0.0, TAU, 20, Color(b_col, 0.92 if _emphasized else 0.72), 1.1, true)
			MenuCharCrest.draw_crest(self, _char_id, c, r * 0.74, 0.96)
		else:
			draw_rect(Rect2(Vector2.ZERO, size).grow(-0.5), Color(b_col, 0.94 if _emphasized else 0.76), false, 1.2)
			var br: float = 5.4
			var bc: Vector2 = Vector2(size.x - br + 0.5, size.y - br + 0.5)
			draw_circle(bc, br, Color(bg.r, bg.g, bg.b, 0.94), true, -1.0, true)
			draw_arc(bc, br, 0.0, TAU, 16, Color(b_col, 0.95), 1.0, true)
			MenuCharCrest.draw_crest(self, _char_id, bc, br * 0.72, 0.98)
