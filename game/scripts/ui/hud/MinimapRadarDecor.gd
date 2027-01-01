extends RefCounted
## 战术雷达主题装饰与角色光点绘制子模块：承接外盘、领域与角色方向/色环绘制，控制 MinimapRadar 行数。

const HudCharTheme = preload("res://scripts/ui/hud/HudCharTheme.gd")

const TAU_F: float = 6.28318530718
const LOCAL_COLOR: Color = Color(0.42, 0.98, 1.0)
const ALLY_COLOR: Color = Color(0.24, 0.94, 0.55)
const ENEMY_COLOR: Color = Color(1.0, 0.45, 0.42)
const LOCK_INK: Color = Color("#FFDA78")
const DOT_EDGE: Color = Color("#06101EF2")
const BILL_RING: Color = Color("#FFD466")
const REFRACT_RING: Color = Color("#8CEAFF")

const _CARDINAL_DIRS: Array[Vector2] = [
	Vector2(0.0, -1.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(-1.0, 0.0),
]
const _DIAG_DIRS: Array[Vector2] = [
	Vector2(0.70710678, -0.70710678), Vector2(0.70710678, 0.70710678),
	Vector2(-0.70710678, 0.70710678), Vector2(-0.70710678, -0.70710678),
]

## 从指向场心的方向向两侧展开的可见半角。
static func ring_half_angle(distance: float, radius: float, map_r: float) -> float:
	if radius <= 0.0 or distance >= map_r + radius:
		return 0.0
	if distance + radius <= map_r:
		return PI
	if distance + map_r <= radius:
		return 0.0
	var cos_half: float = (distance * distance + radius * radius - map_r * map_r) / (2.0 * distance * radius)
	return acos(clampf(cos_half, -1.0, 1.0))

## 绘制毛玻璃圆盘、角色主题外环微饰与十字刻度（保持 124px 直径不变）。
static func draw_chassis(canvas: CanvasItem, c: Vector2, outer_r: float, map_r: float, local_char_id: String) -> void:
	var theme: Dictionary = HudCharTheme.of(local_char_id)
	var has_char: bool = str(theme.get("id", "")) != ""
	var border_col: Color = theme["border"] if has_char else Color(0.90, 0.76, 0.38, 0.96)
	var sec_col: Color = theme["secondary"] if has_char else Color(0.98, 0.88, 0.58, 0.92)

	canvas.draw_circle(c, outer_r + 1.8, Color(0.008, 0.014, 0.028, 0.72), true, -1.0, true)
	canvas.draw_circle(c, outer_r, Color(0.030, 0.054, 0.104, 0.80), true, -1.0, true)
	canvas.draw_circle(c + Vector2(0.0, -1.5), outer_r - 5.5, Color(0.080, 0.140, 0.240, 0.26), true, -1.0, true)
	canvas.draw_arc(c, outer_r - 2.6, deg_to_rad(-150.0), deg_to_rad(-54.0), 28, Color(0.72, 0.88, 1.0, 0.16), 2.0, true)

	canvas.draw_arc(c, outer_r, 0.0, TAU_F, 96, Color(border_col, 0.92), 1.7, true)
	canvas.draw_arc(c, outer_r - 3.4, 0.0, TAU_F, 96, Color(sec_col, 0.24), 1.0, true)
	if has_char:
		for i: int in range(4):
			var base_a: float = float(i) * PI * 0.5
			canvas.draw_arc(c, outer_r - 1.6, base_a - 0.14, base_a + 0.14, 8, Color(sec_col, 0.82), 1.3, true)

	var cross_col: Color = Color(0.62, 0.80, 1.0, 0.12)
	canvas.draw_line(c + Vector2(-map_r, 0.0), c + Vector2(map_r, 0.0), cross_col, 1.0, true)
	canvas.draw_line(c + Vector2(0.0, -map_r), c + Vector2(0.0, map_r), cross_col, 1.0, true)
	canvas.draw_arc(c, map_r, 0.0, TAU_F, 72, Color(0.56, 0.78, 1.0, 0.62), 1.3, true)
	for dir: Vector2 in _CARDINAL_DIRS:
		var tangent: Vector2 = dir.orthogonal()
		canvas.draw_line(c + dir * (map_r - 3.4), c + dir * (map_r + 2.6), Color(sec_col, 0.90), 1.6, true)
		canvas.draw_line(c + dir * (map_r + 4.1) - tangent * 1.9, c + dir * (map_r + 4.1) + tangent * 1.9, Color(sec_col, 0.70), 1.2, true)
	for d2: Vector2 in _DIAG_DIRS:
		canvas.draw_line(c + d2 * (map_r - 1.8), c + d2 * (map_r + 1.8), Color(0.72, 0.86, 1.0, 0.34), 1.0, true)
	canvas.draw_circle(c, 1.1, Color(0.70, 0.86, 1.0, 0.34), true, -1.0, true)

## 绘制封闭/开放领域覆盖层与裁剪弧。
static func draw_domain(canvas: CanvasItem, center: Vector2, map_r: float, dc: Vector2, dr: float,
		domain_color: Color, domain_closed: bool, anim_time: float) -> void:
	var dist: float = dc.distance_to(center)
	if dist >= map_r + dr:
		return
	var pulse: float = 0.5 + 0.5 * sin(anim_time * 4.0)
	var fill: Color = Color(domain_color, 0.16 if domain_closed else 0.07 + 0.05 * pulse)
	var axis: float = (center - dc).angle()
	var half_arc: float = ring_half_angle(dist, dr, map_r)
	var start: float = axis - half_arc
	var span: float = half_arc * 2.0
	if dist + dr <= map_r:
		canvas.draw_circle(dc, dr, fill, true, -1.0, true)
	elif dist + map_r <= dr:
		canvas.draw_circle(center, map_r, fill, true, -1.0, true)
		return
	else:
		var chord: float = (dist * dist + dr * dr - map_r * map_r) / (2.0 * dist)
		var map_half: float = acos(clampf((dist - chord) / map_r, -1.0, 1.0))
		var lens := PackedVector2Array()
		var steps: int = maxi(2, ceili(span * 12.0))
		var map_steps: int = maxi(2, ceili(map_half * 24.0))
		for i: int in range(steps):
			lens.append(dc + Vector2.from_angle(start + span * float(i) / float(steps)) * dr)
		for i: int in range(map_steps):
			lens.append(center + Vector2.from_angle(axis + PI - map_half + 2.0 * map_half * float(i) / float(map_steps)) * map_r)
		if half_arc > 0.001 and map_half > 0.001:
			canvas.draw_colored_polygon(lens, fill)
	var bright: Color = domain_color.lerp(Color.WHITE, 0.32)
	if domain_closed:
		canvas.draw_arc(dc, dr, start, start + span, 76, DOT_EDGE, 4.2, true)
		canvas.draw_arc(dc, dr, start, start + span, 76, Color(bright, 0.99), 2.4, true)
		if dr > 5.0:
			var inner_half: float = ring_half_angle(dist, dr - 2.8, map_r)
			if inner_half > 0.001:
				canvas.draw_arc(dc, dr - 2.8, axis - inner_half, axis + inner_half, 64, Color(1.0, 1.0, 1.0, 0.32), 1.0, true)
	else:
		var wave: float = 0.5 - 0.5 * cos(anim_time * TAU / 1.8)
		var wave_r: float = dr + (1.0 + 2.5 * wave) * (-1.0 if dr >= map_r and dist < 3.4 else 1.0)
		var wave_half: float = ring_half_angle(dist, wave_r, map_r)
		if wave_half > 0.001:
			canvas.draw_arc(dc, wave_r, axis - wave_half, axis + wave_half, 76, Color(bright, 0.52 - 0.36 * wave), 1.4, true)
		var count: int = maxi(1, roundi(span * dr / 7.5))
		var step: float = span / float(count)
		var dash_col: Color = Color(bright, 0.74 + 0.26 * pulse)
		for i: int in range(count):
			var a: float = start + step * float(i)
			var b: float = a + step * 0.54
			canvas.draw_arc(dc, dr, a, b, 5, DOT_EDGE, 3.4, true)
			canvas.draw_arc(dc, dr, a, b, 5, dash_col, 2.0, true)

static func _draw_facing_bevel(canvas: CanvasItem, p: Vector2, yaw: float, tip_dist: float, col: Color) -> void:
	var fwd: Vector2 = Vector2(-sin(yaw), -cos(yaw))
	var side: Vector2 = Vector2(-fwd.y, fwd.x)
	var outer := PackedVector2Array([
		p + fwd * (tip_dist + 1.3),
		p + fwd * (tip_dist - 2.2) + side * 2.7,
		p + fwd * (tip_dist - 2.2) - side * 2.7,
	])
	var inner := PackedVector2Array([
		p + fwd * tip_dist,
		p + fwd * (tip_dist - 1.9) + side * 1.7,
		p + fwd * (tip_dist - 1.9) - side * 1.7,
	])
	canvas.draw_colored_polygon(outer, DOT_EDGE)
	canvas.draw_colored_polygon(inner, col)

static func _draw_elevation(canvas: CanvasItem, marker: Vector2, direction: int, col: Color) -> void:
	var tip: Vector2 = Vector2.UP * float(direction)
	var fill_col: Color = col.lightened(0.54)
	for layer: int in range(2):
		var r: float = 4.6 if layer == 0 else 3.0
		var tri := PackedVector2Array([
			marker + tip * r,
			marker + Vector2.RIGHT * r - tip * r * 0.65,
			marker - Vector2.RIGHT * r - tip * r * 0.65,
		])
		canvas.draw_colored_polygon(tri, DOT_EDGE if layer == 0 else fill_col)

## 绘制友军/敌方光点：叠加角色专属色环、简明方向棱角与高危印记呼吸环。
static func draw_contact(canvas: CanvasItem, p: Vector2, dot: Dictionary, locked: bool,
		anim_time: float, elev_pos: Vector2) -> void:
	var ally: bool = int(dot.get("kind", 2)) == 1
	var col: Color = ALLY_COLOR if ally else ENEMY_COLOR
	var cid: String = str(dot.get("char_id", ""))
	var theme: Dictionary = HudCharTheme.of(cid)
	var has_char: bool = str(theme.get("id", "")) != ""
	var char_col: Color = theme["border"] if has_char else col
	var yaw: float = float(dot.get("yaw", 0.0))

	if is_finite(yaw):
		_draw_facing_bevel(canvas, p, yaw, 6.8 if not ally else 6.2, char_col if has_char else col.lightened(0.3))
	if ally:
		canvas.draw_circle(p, 4.8, DOT_EDGE, true, -1.0, true)
		if has_char:
			canvas.draw_arc(p, 4.7, 0.0, TAU_F, 20, Color(char_col, 0.92), 1.2, true)
		canvas.draw_line(p + Vector2.LEFT * 3.1, p + Vector2.RIGHT * 3.1, col, 2.2, true)
		canvas.draw_line(p + Vector2.UP * 3.1, p + Vector2.DOWN * 3.1, col, 2.2, true)
	else:
		for layer: int in range(2):
			var r: float = 5.3 if layer == 0 else 3.7
			var pts := PackedVector2Array([
				p + Vector2.UP * r, p + Vector2.RIGHT * r, p + Vector2.DOWN * r, p + Vector2.LEFT * r,
			])
			canvas.draw_colored_polygon(pts, DOT_EDGE if layer == 0 else col)
		if has_char:
			canvas.draw_arc(p, 5.2, 0.0, TAU_F, 20, Color(char_col, 0.90), 1.15, true)
			canvas.draw_circle(p, 1.5, char_col.lightened(0.25), true, -1.0, true)
		var mark_stacks: int = int(dot.get("mark_stacks", 0))
		if mark_stacks >= 2:
			var mpulse: float = 0.5 + 0.5 * sin(anim_time * 6.0)
			var mcol: Color = BILL_RING if str(dot.get("mark_kind", "")) == "bill" else REFRACT_RING
			canvas.draw_arc(p, 6.4 + 0.7 * mpulse, 0.0, TAU_F, 20, Color(mcol, 0.55 + 0.35 * mpulse), 1.15, true)
	if locked:
		var radius: float = 7.1 + 0.45 * sin(anim_time * 5.0)
		for i: int in range(4):
			var angle: float = (float(i) + 0.5) * PI * 0.5
			canvas.draw_arc(p, radius, angle - 0.50, angle + 0.50, 9, DOT_EDGE, 3.6, true)
			canvas.draw_arc(p, radius, angle - 0.50, angle + 0.50, 9, LOCK_INK, 1.8, true)
	var elevation: int = int(dot.get("elevation", 0))
	if elevation != 0:
		_draw_elevation(canvas, elev_pos, elevation, col)

## 绘制本机光点、专属色环与清晰朝向棱角。
static func draw_local_marker(canvas: CanvasItem, lp: Vector2, local_dot: Dictionary,
		out_of_domain: bool, anim_time: float) -> void:
	var cid: String = str(local_dot.get("char_id", ""))
	var theme: Dictionary = HudCharTheme.of(cid)
	var has_char: bool = str(theme.get("id", "")) != ""
	var ring_col: Color = theme["border"] if has_char else LOCAL_COLOR
	if out_of_domain:
		canvas.draw_arc(lp, 7.2, 0.0, TAU_F, 32, Color(1.0, 0.56, 0.16, 0.95), 1.8, true)
	var yaw: float = float(local_dot.get("yaw", 0.0))
	var fwd: Vector2 = Vector2(-sin(yaw), -cos(yaw))
	var side: Vector2 = Vector2(-fwd.y, fwd.x)
	var pulse: float = 0.5 + 0.5 * sin(anim_time * 3.6)
	canvas.draw_arc(lp, 5.2 + 1.4 * pulse, 0.0, TAU_F, 24, Color(ring_col.r, ring_col.g, ring_col.b, 0.44 - 0.28 * pulse), 1.3, true)
	var tri_bg := PackedVector2Array([lp + fwd * 10.9, lp + fwd * 2.4 + side * 4.6, lp + fwd * 2.4 - side * 4.6])
	var tri_fg := PackedVector2Array([lp + fwd * 9.4, lp + fwd * 3.2 + side * 3.3, lp + fwd * 3.2 - side * 3.3])
	canvas.draw_colored_polygon(tri_bg, Color(0.01, 0.016, 0.03, 0.92))
	canvas.draw_colored_polygon(tri_fg, LOCAL_COLOR)
	canvas.draw_circle(lp, 4.3, Color(0.01, 0.016, 0.03, 0.92), true, -1.0, true)
	if has_char:
		canvas.draw_arc(lp, 4.2, 0.0, TAU_F, 20, Color(ring_col, 0.95), 1.25, true)
	canvas.draw_circle(lp, 2.8, LOCAL_COLOR, true, -1.0, true)
	canvas.draw_circle(lp, 1.2, Color(1.0, 1.0, 1.0, 0.92), true, -1.0, true)
