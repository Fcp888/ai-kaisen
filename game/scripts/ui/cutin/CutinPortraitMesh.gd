extends RefCounted
## 领域过场立绘斜切网格、文字/角标构建、SafeArea 安全区换算与角色配色/规则解析。

const PORTRAIT_COLS: int = 8
const PORTRAIT_ROWS: int = 10
const PORTRAIT_GOLD: Color = Color(0.82, 0.64, 0.32)

static func build_text_group(content: Control) -> Dictionary:
	var vb: VBoxContainer = VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 3)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(vb)

	var sub: Label = Label.new()
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_font_size_override("font_size", 15)
	sub.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	sub.add_theme_constant_override("outline_size", 3)
	vb.add_child(sub)

	var title: Label = Label.new()
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 42)
	title.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.05, 0.96))
	title.add_theme_constant_override("outline_size", 6)
	vb.add_child(title)

	var rule_row: HBoxContainer = HBoxContainer.new()
	rule_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rule_row.add_theme_constant_override("separation", 12)
	rule_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(rule_row)

	var mode_badge: PanelContainer = PanelContainer.new()
	mode_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mode_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mode_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var badge_style: StyleBoxFlat = _make_badge_style()
	mode_badge.add_theme_stylebox_override("panel", badge_style)
	rule_row.add_child(mode_badge)

	var mode_tag: Label = Label.new()
	mode_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mode_tag.add_theme_font_size_override("font_size", 15)
	mode_tag.add_theme_constant_override("outline_size", 3)
	mode_tag.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
	mode_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mode_badge.add_child(mode_tag)

	var rule: Label = Label.new()
	rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	rule.add_theme_font_size_override("font_size", 17)
	rule.add_theme_constant_override("outline_size", 3)
	rule.add_theme_color_override("font_outline_color", Color("#08101d"))
	rule_row.add_child(rule)

	return {
		"vb": vb,
		"sub": sub,
		"title": title,
		"rule_row": rule_row,
		"mode_badge": mode_badge,
		"badge_style": badge_style,
		"mode_tag": mode_tag,
		"rule": rule,
	}

static func _make_badge_style() -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 9.0
	style.content_margin_right = 9.0
	style.content_margin_top = 1.0
	style.content_margin_bottom = 1.0
	return style

static func apply_mode_badge(
	mode_badge: PanelContainer,
	mode_tag: Label,
	badge_style: StyleBoxFlat,
	closed: bool,
	clash_counter: bool
) -> StyleBoxFlat:
	if clash_counter:
		mode_tag.text = "【阵法对顶 · 争夺主权】"
		mode_tag.add_theme_color_override("font_color", Color("#ffe07a"))
	else:
		mode_tag.text = "【封闭结界 · 困敌】" if closed else "【开放领域 · 无壁】"
		mode_tag.add_theme_color_override("font_color", Color("#ffc466") if closed else Color("#64d8ff"))
	var style: StyleBoxFlat = badge_style
	if style == null:
		style = _make_badge_style()
		mode_badge.add_theme_stylebox_override("panel", style)
	if clash_counter:
		style.bg_color = Color(0.24, 0.15, 0.03, 0.80)
		style.border_color = Color(1.0, 0.82, 0.32, 0.90)
	else:
		style.bg_color = Color(0.22, 0.08, 0.03, 0.72) if closed else Color(0.03, 0.14, 0.24, 0.72)
		style.border_color = Color(1.0, 0.56, 0.24, 0.84) if closed else Color(0.32, 0.84, 1.0, 0.84)
	return style

static func build_portrait_nodes(parent: Control) -> Dictionary:
	# 角色立绘窗：整幅立绘按比例斜切映射到右侧（盖在色带右端之上，不遮文字、不裁头）。
	var root: Node2D = Node2D.new()
	parent.add_child(root)
	var poly: Polygon2D = Polygon2D.new()
	poly.antialiased = true
	root.add_child(poly)
	var line_a: Line2D = Line2D.new()
	line_a.antialiased = true
	line_a.width = 2.2
	line_a.default_color = Color(PORTRAIT_GOLD, 0.86)
	root.add_child(line_a)
	var line_b: Line2D = Line2D.new()
	line_b.antialiased = true
	line_b.width = 1.4
	line_b.default_color = Color(PORTRAIT_GOLD, 0.62)
	root.add_child(line_b)
	root.visible = false
	return {
		"root": root,
		"poly": poly,
		"line_a": line_a,
		"line_b": line_b,
	}

static func load_portrait_texture(c_info: Dictionary) -> Texture2D:
	var path: String = str(c_info.get("portrait", ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		return load(path) as Texture2D
	return null

## 使用 DisplayServer.get_display_safe_area() 与 DisplayServer.window_get_size() 换算为逻辑像素内缩
## （left/top/right/bottom）。PC 窗口恒为全 0；手机横屏刘海/挖孔/手势条下文字组自动落在安全视觉中心。
static func compute_safe_insets(
	host: CanvasLayer,
	debug_safe_insets: Vector4,
	is_headless: bool,
	is_mobile: bool
) -> Vector4:
	if debug_safe_insets.is_finite() and debug_safe_insets.x >= 0.0:
		return debug_safe_insets.max(Vector4.ZERO)
	if host.get_viewport() != host.get_tree().root or is_headless:
		return Vector4.ZERO
	if not is_mobile:
		return Vector4.ZERO
	var win_size: Vector2i = DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		return Vector4.ZERO
	var safe: Rect2i = Rect2i(DisplayServer.window_get_position(), win_size).intersection(DisplayServer.get_display_safe_area())
	if safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	var screen_idx: int = DisplayServer.window_get_current_screen()
	var screen_rect: Rect2i = Rect2i(Vector2i.ZERO, DisplayServer.screen_get_size(screen_idx))
	if screen_rect.size.x <= 0 or screen_rect.size.y <= 0 or safe == screen_rect:
		return Vector4.ZERO
	var win_pos: Vector2i = DisplayServer.window_get_position()
	var left_px: int = maxi(0, safe.position.x - win_pos.x)
	var top_px: int = maxi(0, safe.position.y - win_pos.y)
	var right_px: int = maxi(0, (win_pos.x + win_size.x) - (safe.position.x + safe.size.x))
	var bottom_px: int = maxi(0, (win_pos.y + win_size.y) - (safe.position.y + safe.size.y))
	var logical: Vector2 = Vector2(win_size)
	var vp: Viewport = host.get_viewport()
	if vp != null:
		var vis: Vector2 = vp.get_visible_rect().size
		if vis.x > 1.0 and vis.y > 1.0:
			logical = vis
	var sx: float = logical.x / float(win_size.x)
	var sy: float = logical.y / float(win_size.y)
	return Vector4(
		clampf(float(left_px) * sx, 0.0, logical.x * 0.2),
		clampf(float(top_px) * sy, 0.0, logical.y * 0.2),
		clampf(float(right_px) * sx, 0.0, logical.x * 0.2),
		clampf(float(bottom_px) * sy, 0.0, logical.y * 0.2))

## 立绘窗：宽高严格按原图比例（900×1100）缩放并完整映射，顶部仅做斜切剪切不裁切，头饰/头顶始终完整。
static func layout_portrait(
	root: Node2D,
	poly: Polygon2D,
	line_a: Line2D,
	line_b: Line2D,
	tex: Texture2D,
	pri: Color,
	sec: Color,
	last_key: String,
	w: float,
	h: float,
	content_right: float,
	safe_r: float,
	cy: float
) -> String:
	if root == null or poly == null:
		return last_key
	if tex == null:
		root.visible = false
		return last_key
	var tw: float = float(maxi(tex.get_width(), 1))
	var th: float = float(maxi(tex.get_height(), 1))
	var tex_aspect: float = tw / th
	var right_edge: float = w - safe_r - 24.0
	var left_limit: float = content_right + 30.0
	var avail_w: float = right_edge - left_limit
	var max_h: float = h - 88.0
	var panel_w: float = minf(avail_w, max_h * tex_aspect)
	if panel_w < 200.0:
		root.visible = false
		return ""
	var pkey: String = "%d:%d:%d:%d:%d:%d:%d:%d" % [
		tex.get_rid().get_id(), roundi(w), roundi(h), roundi(content_right),
		roundi(safe_r), roundi(cy), pri.to_rgba32(), sec.to_rgba32()]
	if root.visible and pkey == last_key:
		return last_key
	root.visible = true
	var panel_h: float = panel_w / tex_aspect
	var shear: float = clampf(panel_w * 0.075, 14.0, 34.0)
	# 顶边向右偏斜，宽屏时把超过 24px 留白的部分向内收，避免越过右侧刘海。
	var x0: float = right_edge - panel_w - maxf(shear - 24.0, 0.0)
	var y0: float = cy - panel_h * 0.5
	var y1: float = y0 + panel_h
	# 网格顶点（位置 / 像素 UV / 逐顶点配色）：左缘染主色压暗、右缘还原原色，底部渐隐入暗幕。
	var pts: PackedVector2Array = PackedVector2Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	var cols: PackedColorArray = PackedColorArray()
	var polys: Array = []
	var warm: Color = Color(1.0, 0.96, 0.90)
	var deep: Color = Color(0.34, 0.36, 0.50)
	for r: int in PORTRAIT_ROWS + 1:
		var v: float = float(r) / float(PORTRAIT_ROWS)
		var vv: float = v * v
		for c: int in PORTRAIT_COLS + 1:
			var u: float = float(c) / float(PORTRAIT_COLS)
			pts.append(Vector2(x0 + u * panel_w + (1.0 - v) * shear, y0 + v * panel_h))
			uvs.append(Vector2(u * tw, v * th))
			var tint: Color = pri.lerp(warm, clampf(u * 1.25, 0.0, 1.0))
			var shade: Color = tint.lerp(deep, vv * 0.55)
			var left_fade: float = smoothstep(0.0, 0.28, u)
			var top_fade: float = smoothstep(0.0, 0.12, v)
			var right_fade: float = smoothstep(0.0, 0.08, 1.0 - u)
			var alpha: float = lerpf(0.96, 0.0, vv) * left_fade * lerpf(0.45, 1.0, top_fade) * lerpf(0.55, 1.0, right_fade)
			cols.append(Color(shade.r, shade.g, shade.b, alpha))
	for r: int in PORTRAIT_ROWS:
		for c: int in PORTRAIT_COLS:
			var i0: int = r * (PORTRAIT_COLS + 1) + c
			polys.append(PackedInt32Array([i0, i0 + 1, i0 + PORTRAIT_COLS + 2, i0 + PORTRAIT_COLS + 1]))
	poly.polygon = pts
	poly.uv = uvs
	poly.vertex_colors = cols
	poly.polygons = polys
	poly.texture = tex
	poly.texture_scale = Vector2.ONE
	poly.texture_offset = Vector2.ZERO
	poly.antialiased = true
	# 立绘窗左侧暗金双线（与篆印双环同一套暗金语言）。
	if line_a != null:
		line_a.points = PackedVector2Array([Vector2(x0 + shear - 9.0, y0 + 2.0), Vector2(x0 - 9.0, y1 - 2.0)])
		line_a.default_color = Color(PORTRAIT_GOLD, 0.86)
	if line_b != null:
		line_b.points = PackedVector2Array([Vector2(x0 + shear - 17.0, y0 + panel_h * 0.10), Vector2(x0 - 17.0, y0 + panel_h * 0.62)])
		line_b.default_color = Color(sec.lerp(PORTRAIT_GOLD, 0.5), 0.70)
	return pkey

## 过场双色：统一读 GameState 领域数据的 cutin_accents（已注册角色，零本地写死表）；
## 缺失时回退角色主题色 / 领域 primary/secondary，最终优雅默认天蓝/暗金。
## 未知/自定义角色（如 kimi_custom）不在 CHARACTERS 注册表内，直接走安全兜底链。
static func resolve_palette(char_id: String, d_info: Dictionary) -> Array[Color]:
	if GameState.CHARACTERS.has(char_id):
		var accents: Variant = d_info.get("cutin_accents", null)
		if accents is Array and (accents as Array).size() >= 2:
			var pair: Array = accents
			var accented: Array[Color] = [as_color(pair[0], Color.SKY_BLUE), as_color(pair[1], Color.GOLD)]
			return accented
	var c: Dictionary = GameState.CHARACTERS.get(char_id, {})
	var pri: Color = as_color(c.get("cutin_primary", d_info.get("primary", Color.SKY_BLUE)), Color.SKY_BLUE)
	var sec: Color = as_color(c.get("cutin_secondary", d_info.get("secondary", Color.GOLD)), Color.GOLD)
	var fallback: Array[Color] = [pri, sec]
	return fallback

## 过场文案：已注册角色统一读 GameState 领域数据的 cutin_rule；缺失时回退角色 domain_rule
## 或领域 rule/effect_tag。未知/自定义角色走同一安全兜底，避免空白。
static func resolve_rule(char_id: String, d_info: Dictionary) -> String:
	if GameState.CHARACTERS.has(char_id):
		var rule: String = str(d_info.get("cutin_rule", ""))
		if not rule.is_empty():
			return rule
	var c: Dictionary = GameState.CHARACTERS.get(char_id, {})
	return str(c.get("domain_rule", d_info.get("rule", d_info.get("effect_tag", ""))))

static func as_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String and String(value).is_valid_html_color():
		return Color(value)
	return fallback
