extends CanvasLayer
class_name DomainCutin
## 外挂领域展开动画/过场视频播放槽 + 国漫烫金文字过场（无外部 .ogv 时自动显示全面屏极速字幕斩入）。
## v0.11.6 全面屏适配：暗幕、斜切色带、8 道速度线与角色立绘按视口比例铺满 16:9 ~ 20:9（无两侧露边、立绘整幅不裁头），
## 文字组（大招名 / 角色名 / 封闭·开放领域副标）与双环暗金篆印统一对齐 SafeArea 安全中心。

signal finished(char_id: String)

const STREAK_OFFSETS := [0.0, 0.018, 0.17, 0.36, 0.39, 0.61, 0.78, 0.796]
const MAX_DURATION: float = 6.0
const BAND_H := 140.0
const STRIP_H := 130.0
const RIBBON_H := 220.0
const RIBBON_SLOPE := 0.04
const RIBBON_BLEED := 96.0
const SEAL_SIZE := 88.0
const SEAL_GAP := 16.0
const TEXT_BLOCK_W := 500.0
const BRACKET_PAD_X := 26.0
const BRACKET_HALF_H := 59.0
const PORTRAIT_COLS := 8
const PORTRAIT_ROWS := 10
const PORTRAIT_GOLD := Color(0.82, 0.64, 0.32)

var _player: VideoStreamPlayer = null
var _backdrop: ColorRect = null
var _skip_label: Label = null
var _banner_wrap: Control = null
var _cutin_canvas: _CutinVeil = null
var _banner_bar: _SlantRibbon = null
var _fx_clip: Control = null
var _content := Control.new()
var _banner_vb: VBoxContainer = null
var _seal: _SealEmblem = null
var _portrait_root: Node2D = null
var _portrait_poly: Polygon2D = null
var _portrait_line_a: Line2D = null
var _portrait_line_b: Line2D = null
var _portrait_tex: Texture2D = null
var _portrait_pri: Color = Color(0.35, 0.85, 1.0)
var _portrait_sec: Color = Color(0.90, 0.72, 0.30)
var _banner_sub: Label = null
var _banner_title: Label = null
var _banner_rule_row: HBoxContainer = null
var _banner_mode_badge: PanelContainer = null
var _banner_mode_tag: Label = null
var _banner_rule: Label = null
var _brackets: Array[ColorRect] = []
var _speedlines: Array[ColorRect] = []
var _banner_tween: Tween = null
var _active: bool = false
var _banner_active: bool = false
var _active_char: String = ""
var _elapsed: float = 0.0
var _badge_style: StyleBoxFlat = null
var _is_headless: bool = false
var _is_mobile: bool = false
var _last_portrait_key: String = ""
## 桌面 QA 模拟刘海/挖孔安全区（left/top/right/bottom 逻辑像素）；x < 0 时走真实 DisplayServer 换算。
var debug_safe_insets: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0)

func _ready() -> void:
	_is_headless = DisplayServer.get_name() == "headless"
	_is_mobile = OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")
	set_process(false)
	layer = 40
	visible = false
	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.02, 0.02, 0.05, 0.85)
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_player = VideoStreamPlayer.new()
	_player.set_anchors_preset(Control.PRESET_FULL_RECT)
	_player.expand = true
	_player.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_player.finished.connect(stop_cutin)
	add_child(_player)

	_skip_label = Label.new()
	_skip_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip_label.offset_left = -260
	_skip_label.offset_right = -24
	_skip_label.offset_top = -44
	_skip_label.offset_bottom = -16
	_skip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip_label.add_theme_font_size_override("font_size", 14)
	_skip_label.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.72))
	add_child(_skip_label)

	# 无外挂 .ogv 时使用的全面屏国漫烫金斩入（不阻挡鼠标/操作）
	_banner_wrap = Control.new()
	_banner_wrap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_banner_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_wrap.visible = false
	add_child(_banner_wrap)

	# 1) 全屏暗幕底纹：纵向渐变 + 两侧暗角，四边外扩，任何比例都贴满屏幕。
	_cutin_canvas = _CutinVeil.new()
	_cutin_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cutin_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_wrap.add_child(_cutin_canvas)

	# 2) 斜切色带 + 深墨底板 + 上下双色斩线：全宽左右外扩，20:9 超宽屏也不露边。
	_banner_bar = _SlantRibbon.new()
	_banner_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_banner_bar.offset_left = 0.0
	_banner_bar.offset_right = 0.0
	_banner_bar.offset_top = -BAND_H * 0.5
	_banner_bar.offset_bottom = BAND_H * 0.5
	_banner_bar.slope = RIBBON_SLOPE
	_banner_bar.ribbon_h = RIBBON_H
	_banner_bar.bleed = RIBBON_BLEED
	_banner_wrap.add_child(_banner_bar)

	# 速度线裁切槽：130px 高，始终落在斜切深墨底板内（斜带最小半高 110-36=74 > 65）。
	_fx_clip = Control.new()
	_fx_clip.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_fx_clip.offset_left = 0.0
	_fx_clip.offset_right = 0.0
	_fx_clip.offset_top = (BAND_H - STRIP_H) * 0.5
	_fx_clip.offset_bottom = (BAND_H + STRIP_H) * 0.5
	_fx_clip.clip_contents = true
	_fx_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_bar.add_child(_fx_clip)

	# 先画斜线，让边框、角标、篆印和文字始终在上层。
	for i in STREAK_OFFSETS.size():
		var streak := ColorRect.new()
		streak.mouse_filter = Control.MOUSE_FILTER_IGNORE
		streak.size = Vector2(3.4 if i % 3 == 0 else 1.8, 240.0)
		streak.rotation_degrees = 32.0
		_fx_clip.add_child(streak)
		_speedlines.append(streak)

	# 四角短折线围住「篆印 + 文字」整组，左右从中心向外展开。
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_bar.add_child(_content)
	for x in [-1, 1]:
		for y in [-1, 1]:
			for length in [Vector2(44, 2), Vector2(2, 16)]:
				var bar := ColorRect.new()
				bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
				_content.add_child(bar)
				bar.size = length
				_brackets.append(bar)

	# 双环暗金篆印：落在文字区左侧，纯 _draw() 抗锯齿矢量。
	_seal = _SealEmblem.new()
	_seal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_seal.size = Vector2(SEAL_SIZE, SEAL_SIZE)
	_content.add_child(_seal)

	_banner_vb = VBoxContainer.new()
	_banner_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_vb.add_theme_constant_override("separation", 3)
	_banner_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_content.add_child(_banner_vb)

	_banner_sub = Label.new()
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.add_theme_font_size_override("font_size", 15)
	_banner_sub.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.92))
	_banner_sub.add_theme_constant_override("outline_size", 3)
	_banner_vb.add_child(_banner_sub)

	_banner_title = Label.new()
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_title.add_theme_font_size_override("font_size", 42)
	_banner_title.add_theme_color_override("font_outline_color", Color(0.02, 0.02, 0.05, 0.96))
	_banner_title.add_theme_constant_override("outline_size", 6)
	_banner_vb.add_child(_banner_title)

	_banner_rule_row = HBoxContainer.new()
	_banner_rule_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_rule_row.add_theme_constant_override("separation", 12)
	_banner_rule_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_vb.add_child(_banner_rule_row)

	_banner_mode_badge = PanelContainer.new()
	_banner_mode_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_mode_badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_mode_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_badge_style = StyleBoxFlat.new()
	_badge_style.set_border_width_all(1)
	_badge_style.set_corner_radius_all(3)
	_badge_style.content_margin_left = 9.0
	_badge_style.content_margin_right = 9.0
	_badge_style.content_margin_top = 1.0
	_badge_style.content_margin_bottom = 1.0
	_banner_mode_badge.add_theme_stylebox_override("panel", _badge_style)
	_banner_rule_row.add_child(_banner_mode_badge)

	_banner_mode_tag = Label.new()
	_banner_mode_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_mode_tag.add_theme_font_size_override("font_size", 15)
	_banner_mode_tag.add_theme_constant_override("outline_size", 3)
	_banner_mode_tag.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
	_banner_mode_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_mode_badge.add_child(_banner_mode_tag)

	_banner_rule = Label.new()
	_banner_rule.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_rule.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_banner_rule.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_banner_rule.add_theme_font_size_override("font_size", 17)
	_banner_rule.add_theme_constant_override("outline_size", 3)
	_banner_rule.add_theme_color_override("font_outline_color", Color("#08101d"))
	_banner_rule_row.add_child(_banner_rule)

	# 3) 角色立绘窗：整幅立绘按比例斜切映射到右侧（盖在色带右端之上，不遮文字、不裁头）。
	_portrait_root = Node2D.new()
	_banner_wrap.add_child(_portrait_root)
	_portrait_poly = Polygon2D.new()
	_portrait_poly.antialiased = true
	_portrait_root.add_child(_portrait_poly)
	_portrait_line_a = Line2D.new()
	_portrait_line_a.antialiased = true
	_portrait_line_a.width = 2.2
	_portrait_line_a.default_color = Color(PORTRAIT_GOLD, 0.86)
	_portrait_root.add_child(_portrait_line_a)
	_portrait_line_b = Line2D.new()
	_portrait_line_b.antialiased = true
	_portrait_line_b.width = 1.4
	_portrait_line_b.default_color = Color(PORTRAIT_GOLD, 0.62)
	_portrait_root.add_child(_portrait_line_b)
	_portrait_root.visible = false

	_banner_wrap.resized.connect(_layout_banner)
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	call_deferred("_layout_banner")

func _exit_tree() -> void:
	_active = false
	_active_char = ""
	set_process(false)
	_stop_banner_only()
	if is_instance_valid(_player):
		_player.stop()
		_player.stream = null
	var vp := get_viewport()
	if vp != null and vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.disconnect(_on_viewport_size_changed)

# ====================== 全面屏布局 / SafeArea ======================

func _on_viewport_size_changed() -> void:
	_layout_banner()

## 使用 DisplayServer.get_display_safe_area() 与 DisplayServer.window_get_size() 换算为逻辑像素内缩
## （left/top/right/bottom）。PC 窗口恒为全 0；手机横屏刘海/挖孔/手势条下文字组自动落在安全视觉中心。
func _compute_safe_insets() -> Vector4:
	if debug_safe_insets.is_finite() and debug_safe_insets.x >= 0.0:
		return debug_safe_insets.max(Vector4.ZERO)
	if get_viewport() != get_tree().root or _is_headless:
		return Vector4.ZERO
	if not _is_mobile:
		return Vector4.ZERO
	var win_size := DisplayServer.window_get_size()
	if win_size.x <= 0 or win_size.y <= 0:
		return Vector4.ZERO
	var safe := Rect2i(DisplayServer.window_get_position(), win_size).intersection(DisplayServer.get_display_safe_area())
	if safe.size.x <= 0 or safe.size.y <= 0:
		return Vector4.ZERO
	var screen_idx := DisplayServer.window_get_current_screen()
	var screen_rect := Rect2i(Vector2i.ZERO, DisplayServer.screen_get_size(screen_idx))
	if screen_rect.size.x <= 0 or screen_rect.size.y <= 0 or safe == screen_rect:
		return Vector4.ZERO
	var win_pos := DisplayServer.window_get_position()
	var left_px := maxi(0, safe.position.x - win_pos.x)
	var top_px := maxi(0, safe.position.y - win_pos.y)
	var right_px := maxi(0, (win_pos.x + win_size.x) - (safe.position.x + safe.size.x))
	var bottom_px := maxi(0, (win_pos.y + win_size.y) - (safe.position.y + safe.size.y))
	var logical := Vector2(win_size)
	var vp := get_viewport()
	if vp != null:
		var vis := vp.get_visible_rect().size
		if vis.x > 1.0 and vis.y > 1.0:
			logical = vis
	var sx := logical.x / float(win_size.x)
	var sy := logical.y / float(win_size.y)
	return Vector4(
		clampf(float(left_px) * sx, 0.0, logical.x * 0.2),
		clampf(float(top_px) * sy, 0.0, logical.y * 0.2),
		clampf(float(right_px) * sx, 0.0, logical.x * 0.2),
		clampf(float(bottom_px) * sy, 0.0, logical.y * 0.2))

## 按当前视口逻辑尺寸 + SafeArea 重新排布：暗幕/斜切色带/立绘全屏铺满，文字组居中于安全区。
func _layout_banner() -> void:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(_banner_wrap) or not is_instance_valid(_banner_bar):
		return
	var w := _banner_wrap.size.x
	var h := _banner_wrap.size.y
	if w <= 1.0 or h <= 1.0:
		return
	var insets := _compute_safe_insets()
	var safe_l := insets.x
	var safe_t := insets.y
	var safe_r := insets.z
	var safe_b := insets.w
	var cx := safe_l + maxf(w - safe_l - safe_r, 1.0) * 0.5
	var cy := safe_t + maxf(h - safe_t - safe_b, 1.0) * 0.5
	# 斜切主带：左右贴满（anchors 0..1），垂直中心对齐安全中心。
	_banner_bar.offset_left = 0.0
	_banner_bar.offset_right = 0.0
	_banner_bar.offset_top = cy - BAND_H * 0.5
	_banner_bar.offset_bottom = cy + BAND_H * 0.5
	_banner_bar.pivot_offset = Vector2(0.0, BAND_H * 0.5)
	# 「篆印 + 文字」整组：在安全区内水平居中。
	var minimum := _banner_vb.get_combined_minimum_size()
	var text_w := maxf(TEXT_BLOCK_W, minimum.x)
	var text_h := maxf(BAND_H, minimum.y)
	var group_w := SEAL_SIZE + SEAL_GAP + text_w
	var safe_w := maxf(1.0, w - safe_l - safe_r - 12.0)
	var safe_h := maxf(1.0, h - safe_t - safe_b - 12.0)
	var fit := minf(1.0, minf(safe_w / (group_w + BRACKET_PAD_X * 2.0), safe_h / (text_h * 1.15)))
	_content.pivot_offset = Vector2(cx, BAND_H * 0.5)
	_content.scale = Vector2.ONE * fit
	var group_left := cx - group_w * 0.5
	var bracket_hw := group_w * 0.5 + BRACKET_PAD_X
	_seal.position = Vector2(group_left, BAND_H * 0.5 - SEAL_SIZE * 0.5)
	_seal.size = Vector2(SEAL_SIZE, SEAL_SIZE)
	_seal.pivot_offset = Vector2(SEAL_SIZE, SEAL_SIZE) * 0.5
	_banner_vb.position = Vector2(group_left + SEAL_SIZE + SEAL_GAP, (BAND_H - text_h) * 0.5)
	_banner_vb.size = Vector2(text_w, text_h)
	# 四角短折线：围住整组，留出等距呼吸区。
	for i in _brackets.size():
		var bar := _brackets[i]
		var side_x := -1.0 if i < 4 else 1.0
		var side_y := 1.0 if (i % 4) >= 2 else -1.0
		var corner_x := cx + side_x * bracket_hw
		var corner_y := BAND_H * 0.5 + side_y * BRACKET_HALF_H
		if i % 2 == 0:
			bar.size = Vector2(44.0, 2.0)
			bar.position = Vector2(corner_x if side_x < 0.0 else corner_x - bar.size.x, corner_y - 1.0)
		else:
			bar.size = Vector2(2.0, 16.0)
			bar.position = Vector2(corner_x - 1.0, corner_y if side_y < 0.0 else corner_y - bar.size.y)
		bar.pivot_offset = Vector2(bar.size.x if side_x < 0.0 else 0.0, 0.0)
	# 立绘窗贴右安全边；跳过提示同步避让。
	_layout_portrait(w, safe_h, cx + bracket_hw * fit, safe_r, cy)
	if _skip_label != null:
		_skip_label.pivot_offset = Vector2(236.0, 28.0)
		_skip_label.scale = Vector2.ONE * clampf((safe_w - 24.0) / 236.0, 0.01, 1.0)
		_skip_label.offset_left = -260.0 - safe_r
		_skip_label.offset_right = -24.0 - safe_r
		_skip_label.offset_top = -44.0 - safe_b
		_skip_label.offset_bottom = -16.0 - safe_b
	# 尺寸/配色变化后重绘纯矢量层。
	if _cutin_canvas != null:
		_cutin_canvas.queue_redraw()
	_banner_bar.queue_redraw()
	if _seal != null:
		_seal.queue_redraw()

func _load_portrait(c_info: Dictionary) -> void:
	_portrait_tex = null
	_last_portrait_key = ""
	var path := str(c_info.get("portrait", ""))
	if not path.is_empty() and ResourceLoader.exists(path):
		_portrait_tex = load(path) as Texture2D

## 立绘窗：宽高严格按原图比例（900×1100）缩放并完整映射，顶部仅做斜切剪切不裁切，头饰/头顶始终完整。
func _layout_portrait(w: float, h: float, content_right: float, safe_r: float, cy: float) -> void:
	if _portrait_root == null or _portrait_poly == null:
		return
	if _portrait_tex == null:
		_portrait_root.visible = false
		return
	var tw := float(maxi(_portrait_tex.get_width(), 1))
	var th := float(maxi(_portrait_tex.get_height(), 1))
	var tex_aspect := tw / th
	var right_edge := w - safe_r - 24.0
	var left_limit := content_right + 30.0
	var avail_w := right_edge - left_limit
	var max_h := h - 88.0
	var panel_w := minf(avail_w, max_h * tex_aspect)
	if panel_w < 200.0:
		_portrait_root.visible = false
		_last_portrait_key = ""
		return
	var pkey := "%d:%d:%d:%d:%d:%d:%d:%d" % [
		_portrait_tex.get_rid().get_id(), roundi(w), roundi(h), roundi(content_right),
		roundi(safe_r), roundi(cy), _portrait_pri.to_rgba32(), _portrait_sec.to_rgba32()]
	if _portrait_root.visible and pkey == _last_portrait_key:
		return
	_last_portrait_key = pkey
	_portrait_root.visible = true
	var panel_h := panel_w / tex_aspect
	var shear := clampf(panel_w * 0.075, 14.0, 34.0)
	# 顶边向右偏斜，宽屏时把超过 24px 留白的部分向内收，避免越过右侧刘海。
	var x0 := right_edge - panel_w - maxf(shear - 24.0, 0.0)
	var y0 := cy - panel_h * 0.5
	var y1 := y0 + panel_h
	# 网格顶点（位置 / 像素 UV / 逐顶点配色）：左缘染主色压暗、右缘还原原色，底部渐隐入暗幕。
	var pts := PackedVector2Array()
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	var polys: Array = []
	var warm := Color(1.0, 0.96, 0.90)
	var deep := Color(0.34, 0.36, 0.50)
	for r in PORTRAIT_ROWS + 1:
		var v := float(r) / float(PORTRAIT_ROWS)
		var vv := v * v
		for c in PORTRAIT_COLS + 1:
			var u := float(c) / float(PORTRAIT_COLS)
			pts.append(Vector2(x0 + u * panel_w + (1.0 - v) * shear, y0 + v * panel_h))
			uvs.append(Vector2(u * tw, v * th))
			var tint := _portrait_pri.lerp(warm, clampf(u * 1.25, 0.0, 1.0))
			var shade := tint.lerp(deep, vv * 0.55)
			var left_fade := smoothstep(0.0, 0.28, u)
			var top_fade := smoothstep(0.0, 0.12, v)
			var right_fade := smoothstep(0.0, 0.08, 1.0 - u)
			var alpha := lerpf(0.96, 0.0, vv) * left_fade * lerpf(0.45, 1.0, top_fade) * lerpf(0.55, 1.0, right_fade)
			cols.append(Color(shade.r, shade.g, shade.b, alpha))
	for r in PORTRAIT_ROWS:
		for c in PORTRAIT_COLS:
			var i0 := r * (PORTRAIT_COLS + 1) + c
			polys.append(PackedInt32Array([i0, i0 + 1, i0 + PORTRAIT_COLS + 2, i0 + PORTRAIT_COLS + 1]))
	_portrait_poly.polygon = pts
	_portrait_poly.uv = uvs
	_portrait_poly.vertex_colors = cols
	_portrait_poly.polygons = polys
	_portrait_poly.texture = _portrait_tex
	_portrait_poly.texture_scale = Vector2.ONE
	_portrait_poly.texture_offset = Vector2.ZERO
	_portrait_poly.antialiased = true
	# 立绘窗左侧暗金双线（与篆印双环同一套暗金语言）。
	if _portrait_line_a != null:
		_portrait_line_a.points = PackedVector2Array([Vector2(x0 + shear - 9.0, y0 + 2.0), Vector2(x0 - 9.0, y1 - 2.0)])
		_portrait_line_a.default_color = Color(PORTRAIT_GOLD, 0.86)
	if _portrait_line_b != null:
		_portrait_line_b.points = PackedVector2Array([Vector2(x0 + shear - 17.0, y0 + panel_h * 0.10), Vector2(x0 - 17.0, y0 + panel_h * 0.62)])
		_portrait_line_b.default_color = Color(_portrait_sec.lerp(PORTRAIT_GOLD, 0.5), 0.70)

## 过场双色：统一读 GameState 领域数据的 cutin_accents（已注册角色，零本地写死表）；
## 缺失时回退角色主题色 / 领域 primary/secondary，最终优雅默认天蓝/暗金。
## 未知/自定义角色（如 kimi_custom）不在 CHARACTERS 注册表内，直接走安全兜底链。
## 所有值安全强转为 Color，绝不崩溃或空白。
func _cutin_palette(char_id: String, d_info: Dictionary) -> Array:
	if GameState.CHARACTERS.has(char_id):
		var accents: Variant = d_info.get("cutin_accents", null)
		if accents is Array and (accents as Array).size() >= 2:
			var pair: Array = accents
			return [_as_color(pair[0], Color.SKY_BLUE), _as_color(pair[1], Color.GOLD)]
	var c: Dictionary = GameState.CHARACTERS.get(char_id, {})
	var pri: Color = _as_color(c.get("cutin_primary", d_info.get("primary", Color.SKY_BLUE)), Color.SKY_BLUE)
	var sec: Color = _as_color(c.get("cutin_secondary", d_info.get("secondary", Color.GOLD)), Color.GOLD)
	return [pri, sec]

## 过场文案：已注册角色统一读 GameState 领域数据的 cutin_rule；缺失时回退角色 domain_rule
## 或领域 rule/effect_tag。未知/自定义角色走同一安全兜底，避免空白。
func _cutin_rule(char_id: String, d_info: Dictionary) -> String:
	if GameState.CHARACTERS.has(char_id):
		var rule: String = str(d_info.get("cutin_rule", ""))
		if not rule.is_empty():
			return rule
	var c: Dictionary = GameState.CHARACTERS.get(char_id, {})
	return str(c.get("domain_rule", d_info.get("rule", d_info.get("effect_tag", ""))))

static func _as_color(value: Variant, fallback: Color) -> Color:
	if value is Color:
		return value
	if value is String and String(value).is_valid_html_color():
		return Color(value)
	return fallback

static func resolve_cutin_path(char_id: String) -> String:
	if char_id.is_empty() or not char_id.is_valid_filename() or char_id.contains(".."):
		return ""
	var fname := "%s_domain.ogv" % char_id
	var res_path := "res://assets/cutins/%s" % fname
	if ResourceLoader.exists(res_path):
		return res_path
	var user_path := "user://cutins/%s" % fname
	if FileAccess.file_exists(user_path):
		return user_path
	return ""

static func has_cutin(char_id: String) -> bool:
	return resolve_cutin_path(char_id) != ""

func try_play(char_id: String, clash_counter: bool = false, caster_slot: int = -1) -> bool:
	if not is_inside_tree() or is_queued_for_deletion() or not is_instance_valid(_player):
		return false
	stop_cutin()
	if not is_inside_tree() or is_queued_for_deletion() or is_playing_cutin():
		return false
	var path := resolve_cutin_path(char_id)
	if path == "":
		_play_banner_cutin(char_id, clash_counter, caster_slot)
		return false
	var stream: VideoStream = null
	if path.begins_with("res://"):
		stream = load(path) as VideoStream
	else:
		var ogv := VideoStreamTheora.new()
		ogv.file = path
		stream = ogv
	if stream == null:
		_play_banner_cutin(char_id, clash_counter, caster_slot)
		return false
	_layout_banner()
	_backdrop.visible = true
	_player.visible = true
	_skip_label.text = "轻触屏幕跳过动画" if GameState.is_touch_controls_active() else "按任意键 / 点击跳过动画"
	_skip_label.visible = true
	_player.stream = stream
	_active = true
	_active_char = char_id
	_elapsed = 0.0
	set_process(true)
	visible = true
	_player.play()
	return true

func _play_banner_sound(force_clash: bool = false) -> void:
	if _active or not is_instance_valid(AudioManager) or AudioManager.is_queued_for_deletion() or not AudioManager.has_method("play"):
		return
	var sound := "impact_domain" if force_clash else "skill_domain"
	for player in AudioManager.get_children():
		if player is AudioStreamPlayer and not player.is_queued_for_deletion() and player.playing and player.stream != null:
			if player.stream.resource_path == "res://assets/audio/%s.wav" % sound:
				return
	if force_clash:
		AudioManager.play("impact_domain", -1.5, 0.04)
		return
	AudioManager.play("skill_domain", -3.0)

func _move_speedlines(progress: float) -> void:
	if is_queued_for_deletion() or not is_instance_valid(_banner_bar):
		return
	# 速度线横穿整个视口宽度（20:9 超宽屏也一路滑到最右缘），首尾循环无缝。
	var span := _banner_bar.size.x + 280.0
	for i in _speedlines.size():
		var phase := fposmod(STREAK_OFFSETS[i] + progress, 1.0)
		if not is_instance_valid(_speedlines[i]):
			continue
		_speedlines[i].position = Vector2(phase * span, -44.0)

## 释放者形态回退链：显式槽位 → 开阵瞬间缓存（ArenaDomainFlow 在 try_play 前已按释放者槽位写入）
## → 当前领域释放者槽位 → 已激活结界的 is_closed_barrier → 全局默认。
## 混合局（同局内封闭/开放共存）角标不再被全局 domain_barrier_mode 误标。
func _is_closed_domain_mode(caster_slot: int = -1) -> bool:
	if caster_slot >= 0 and GameState.has_method("is_closed_domain"):
		return bool(GameState.is_closed_domain(caster_slot))
	var arena := get_parent()
	if arena != null and is_instance_valid(arena) and "_active_domain_closed_cache" in arena:
		return bool(arena.get("_active_domain_closed_cache"))
	var owner_slot := _current_domain_owner_slot(arena)
	if owner_slot >= 0 and GameState.has_method("is_closed_domain"):
		return bool(GameState.is_closed_domain(owner_slot))
	var barrier_closed: Variant = _active_barrier_closed(arena)
	if barrier_closed != null:
		return bool(barrier_closed)
	if GameState.has_method("is_closed_domain"):
		return bool(GameState.call("is_closed_domain"))
	var mode_v: Variant = GameState.get("domain_barrier_mode")
	return true if mode_v == null else int(mode_v) == 0

## 当前领域释放者的 fighter_slot；领域未激活或释放者失效时返回 -1。
func _current_domain_owner_slot(arena: Node) -> int:
	if arena == null or not is_instance_valid(arena) or not arena.has_method("get_domain_owner"):
		return -1
	var owner: Variant = arena.call("get_domain_owner")
	if owner == null or not is_instance_valid(owner) or not ("fighter_slot" in owner):
		return -1
	return int(owner.get("fighter_slot"))

## 已激活结界的 is_closed_barrier；领域未激活时返回 null 交由下一级回退。
func _active_barrier_closed(arena: Node) -> Variant:
	if arena == null or not is_instance_valid(arena) or not ("domain_overlay" in arena):
		return null
	var overlay: Variant = arena.get("domain_overlay")
	if overlay == null or not is_instance_valid(overlay) or not bool(overlay.get("is_active")):
		return null
	return overlay.get("is_closed_barrier")

func _apply_domain_mode_badge(clash_counter: bool = false, caster_slot: int = -1) -> bool:
	var closed := _is_closed_domain_mode(caster_slot)
	if clash_counter:
		_banner_mode_tag.text = "【阵法对顶 · 争夺主权】"
		_banner_mode_tag.add_theme_color_override("font_color", Color("#ffe07a"))
	else:
		_banner_mode_tag.text = "【封闭结界 · 困敌】" if closed else "【开放领域 · 无壁】"
		_banner_mode_tag.add_theme_color_override("font_color", Color("#ffc466") if closed else Color("#64d8ff"))
	if _badge_style == null:
		_badge_style = StyleBoxFlat.new()
		_badge_style.set_border_width_all(1)
		_badge_style.set_corner_radius_all(3)
		_badge_style.content_margin_left = 9.0
		_badge_style.content_margin_right = 9.0
		_badge_style.content_margin_top = 1.0
		_badge_style.content_margin_bottom = 1.0
		_banner_mode_badge.add_theme_stylebox_override("panel", _badge_style)
	if clash_counter:
		_badge_style.bg_color = Color(0.24, 0.15, 0.03, 0.80)
		_badge_style.border_color = Color(1.0, 0.82, 0.32, 0.90)
	else:
		_badge_style.bg_color = Color(0.22, 0.08, 0.03, 0.72) if closed else Color(0.03, 0.14, 0.24, 0.72)
		_badge_style.border_color = Color(1.0, 0.56, 0.24, 0.84) if closed else Color(0.32, 0.84, 1.0, 0.84)
	return closed

func _play_banner_cutin(char_id: String, clash_counter: bool = false, caster_slot: int = -1) -> void:
	if not is_inside_tree() or not is_instance_valid(_banner_wrap) or is_queued_for_deletion():
		return
	if _banner_active:
		_stop_banner_only()
	_play_banner_sound(clash_counter)
	var c_info: Dictionary = GameState.get_char(char_id)
	var d_info: Dictionary = GameState.get_domain(char_id)
	var palette: Array = _cutin_palette(char_id, d_info)
	var pri: Color = palette[0]
	var sec: Color = palette[1]
	var closed_mode := _apply_domain_mode_badge(clash_counter, caster_slot)
	_banner_rule.text = _cutin_rule(char_id, d_info)
	_banner_rule.visible = not _banner_rule.text.is_empty()
	_banner_rule.add_theme_color_override("font_color", sec.lerp(Color("#e4eafa"), 0.70))
	for i in _brackets.size():
		var bar := _brackets[i]
		bar.color = sec if i % 4 < 2 else pri
		bar.pivot_offset.x = bar.size.x if i < 4 else 0.0
		bar.scale.x = 0.0
	_banner_sub.text = ("领域反制 · 阵法对顶  ·  %s" if clash_counter else "领域展开  ·  %s") % str(c_info.get("short", char_id))
	_banner_sub.add_theme_color_override("font_color", sec.lightened(0.2))
	_banner_title.text = "「 %s 」" % str(d_info.get("name", "领域展开"))
	_banner_title.add_theme_color_override("font_color", Color("#f1dfc3"))
	_banner_bar.pri = pri
	_banner_bar.sec = sec
	_banner_bar.is_closed_mode = closed_mode
	_banner_bar.is_clash_mode = clash_counter
	_seal.is_closed_mode = closed_mode
	_seal.is_clash_mode = clash_counter
	_seal.accent = sec if clash_counter else (pri.lerp(Color(1.0, 0.62, 0.24), 0.35) if closed_mode else pri.lerp(Color(0.35, 0.88, 1.0), 0.45))
	for i in _speedlines.size():
		_speedlines[i].color = Color(pri if i % 2 == 0 else sec, 0.18 if i % 3 == 0 else 0.28)
	# 立绘与全屏布局（按当前视口比例 + SafeArea 实时换算，不写死 16:9 像素）。
	_portrait_pri = pri
	_portrait_sec = sec
	_banner_wrap.visible = true
	_load_portrait(c_info)
	_layout_banner()
	_move_speedlines(0.0)
	_backdrop.visible = false
	_player.visible = false
	_skip_label.visible = false
	_banner_active = true
	visible = true
	_banner_wrap.modulate.a = 0.0
	_banner_bar.scale = Vector2(1.0, 0.12)
	_banner_bar.pivot_offset = Vector2(0.0, BAND_H * 0.5)
	_seal.scale = Vector2(1.24, 1.24)
	_seal.pivot_offset = Vector2(SEAL_SIZE, SEAL_SIZE) * 0.5
	_portrait_root.position = Vector2(36.0, 0.0)
	_banner_tween = create_tween().set_ignore_time_scale(true)
	_banner_tween.set_parallel(true)
	_banner_tween.tween_property(_banner_wrap, "modulate:a", 1.0, 0.08).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner_bar, "scale:y", 1.0, 0.15).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_seal, "scale", Vector2.ONE, 0.19).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_portrait_root, "position", Vector2.ZERO, 0.17).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	for bar in _brackets:
		_banner_tween.tween_property(bar, "scale:x", 1.0, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 与角标展开并行，保留约 0.20 秒展开和 0.50 秒停留；
	# Godot 4 中 chain() 后不可再调 set_parallel(true)（否则会把淡出并回首组并行，瞬间压暗），
	# 应先 chain() 再对同组后续属性单独用 parallel()！
	_banner_tween.tween_method(_move_speedlines, 0.0, 1.0, 0.70)
	_banner_tween.set_parallel(false)
	_banner_tween.tween_property(_banner_wrap, "modulate:a", 0.0, 0.22).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_banner_tween.parallel().tween_property(_banner_bar, "scale:y", 0.08, 0.22).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_banner_tween.finished.connect(_stop_banner_only, CONNECT_ONE_SHOT)

func _stop_banner_only() -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	_banner_tween = null
	_banner_active = false
	_portrait_tex = null
	_last_portrait_key = ""
	if is_instance_valid(_portrait_poly):
		_portrait_poly.texture = null
	if is_instance_valid(_portrait_root):
		_portrait_root.position = Vector2.ZERO
		_portrait_root.hide()
	if is_instance_valid(_banner_bar):
		_banner_bar.scale = Vector2.ONE
	if is_instance_valid(_seal):
		_seal.scale = Vector2.ONE
	for bar in _brackets:
		if is_instance_valid(bar):
			bar.scale = Vector2.ONE
	if is_instance_valid(_banner_wrap):
		_banner_wrap.modulate.a = 1.0
		_banner_wrap.visible = false
	if not _active:
		visible = false

func stop_cutin() -> void:
	if _banner_active:
		_stop_banner_only()
	if not _active:
		return
	var done_char := _active_char
	_active = false
	_active_char = ""
	_elapsed = 0.0
	set_process(false)
	_backdrop.hide()
	_skip_label.hide()
	if is_instance_valid(_player):
		_player.hide()
		_player.stop()
		_player.stream = null
	visible = _banner_active
	finished.emit(done_char)

func is_playing_cutin() -> bool:
	return _active or _banner_active

func _process(delta: float) -> void:
	if not _active:
		return
	_elapsed += delta
	if _elapsed >= MAX_DURATION or not is_instance_valid(_player) or not _player.is_playing():
		stop_cutin()

func _input(event: InputEvent) -> void:
	if not _active:
		return
	# 视频保护期内也要消费按下事件，避免 Esc 穿透到暂停菜单。取消与模拟鼠标不算跳过。
	if not (event is InputEventKey or event is InputEventMouseButton or event is InputEventScreenTouch):
		return
	if not event.is_pressed() and not event.is_canceled():
		return
	get_viewport().set_input_as_handled()
	if _elapsed < 0.2 or event.is_canceled() or event.is_echo() or event.device == InputEvent.DEVICE_ID_EMULATION:
		return
	stop_cutin()

# ====================== 纯 _draw() 抗锯齿矢量层 ======================

## 全屏暗幕：纵向渐变 + 左右贴边暗角。四边各外扩 4px，任何宽高比都不露底、不出现接缝。
class _CutinVeil extends Control:
	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 1.0 or h <= 1.0:
			return
		var cy := h * 0.5
		var top := Color(0.010, 0.013, 0.034, 0.58)
		var mid := Color(0.012, 0.016, 0.044, 0.78)
		var bot := Color(0.008, 0.010, 0.026, 0.64)
		draw_polygon(
			PackedVector2Array([Vector2(-4.0, -4.0), Vector2(w + 4.0, -4.0), Vector2(w + 4.0, cy), Vector2(-4.0, cy)]),
			PackedColorArray([top, top, mid, mid]))
		draw_polygon(
			PackedVector2Array([Vector2(-4.0, cy), Vector2(w + 4.0, cy), Vector2(w + 4.0, h + 4.0), Vector2(-4.0, h + 4.0)]),
			PackedColorArray([mid, mid, bot, bot]))
		var side := Color(0.004, 0.005, 0.014, 0.40)
		var clear := Color(0.004, 0.005, 0.014, 0.0)
		var vw := clampf(w * 0.15, 110.0, 250.0)
		draw_polygon(
			PackedVector2Array([Vector2(-4.0, -4.0), Vector2(vw, -4.0), Vector2(vw, h + 4.0), Vector2(-4.0, h + 4.0)]),
			PackedColorArray([side, clear, clear, side]))
		draw_polygon(
			PackedVector2Array([Vector2(w - vw, -4.0), Vector2(w + 4.0, -4.0), Vector2(w + 4.0, h + 4.0), Vector2(w - vw, h + 4.0)]),
			PackedColorArray([clear, side, side, clear]))

## 斜切色带：主色氛围宽带 + 次色衬带 + 深墨斜切底板 + 上下双色斩线与外侧副线。
## 所有条带左右各外扩 bleed，并以逐顶点颜色在两端渐隐，超宽屏不会出现断头或露边。
class _SlantRibbon extends Control:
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
		var w := size.x
		var h := size.y
		if w <= 1.0 or h <= 1.0:
			return
		var cx := w * 0.5
		var x0 := -bleed
		var x1 := w + bleed
		var half := ribbon_h * 0.5
		# 封闭结界厚重压场，开放领域外扩透光，对顶切入双金加亮。
		var aura_extra := 54.0 if (is_closed_mode or is_clash_mode) else 72.0
		var aura_col := pri if (is_closed_mode or is_clash_mode) else pri.lerp(Color(0.30, 0.86, 1.0), 0.24)
		# 1) 主色氛围斜切宽带（左右渐隐）
		var p_mid := Color(aura_col, 0.22 if is_closed_mode else 0.26)
		var p_bot_mid := Color(aura_col.darkened(0.30), 0.17 if is_closed_mode else 0.20)
		_strip(x0, cx, half + aura_extra, Color(aura_col, 0.0), p_mid, Color(aura_col.darkened(0.30), 0.0), p_bot_mid)
		_strip(cx, x1, half + aura_extra, p_mid, Color(aura_col, 0.0), p_bot_mid, Color(aura_col.darkened(0.30), 0.0))
		# 2) 次色细长衬带（更宽更淡）
		var s_mid := Color(sec, 0.12 if is_closed_mode else 0.15)
		var s_bot_mid := Color(sec, 0.10 if is_closed_mode else 0.12)
		_strip(x0, cx, half + 26.0, Color(sec, 0.0), s_mid, Color(sec, 0.0), s_bot_mid)
		_strip(cx, x1, half + 26.0, s_mid, Color(sec, 0.0), s_bot_mid, Color(sec, 0.0))
		# 3) 深墨斜切主底板（封闭更深沉压场，开放略透亮无壁感）
		var ink_top := Color(0.012, 0.016, 0.042, 0.91 if is_closed_mode else 0.84)
		var ink_bot := Color(0.008, 0.010, 0.028, 0.95 if is_closed_mode else 0.88)
		_strip(x0, x1, half, ink_top, ink_top, ink_bot, ink_bot)
		# 4) 上下双色斜切斩线 + 外侧细副线（抗锯齿）
		var top_line := Color(pri.lightened(0.14), 0.96)
		var bot_line := Color(sec.lightened(0.10), 0.96)
		var sub_top := Color("#ffe07a", 0.82) if is_clash_mode else (Color(sec, 0.72) if is_closed_mode else Color(0.42, 0.88, 1.0, 0.72))
		var sub_bot := Color("#ffe07a", 0.82) if is_clash_mode else (Color(pri, 0.72) if is_closed_mode else Color(sec, 0.68))
		draw_line(Vector2(x0, _edge_y(x0, -half)), Vector2(x1, _edge_y(x1, -half)), top_line, 3.0 if is_closed_mode else 2.4, true)
		draw_line(Vector2(x0, _edge_y(x0, half)), Vector2(x1, _edge_y(x1, half)), bot_line, 3.0 if is_closed_mode else 2.4, true)
		draw_line(Vector2(x0, _edge_y(x0, -half - 9.0)), Vector2(x1, _edge_y(x1, -half - 9.0)), sub_top, 1.5, true)
		draw_line(Vector2(x0, _edge_y(x0, half + 9.0)), Vector2(x1, _edge_y(x1, half + 9.0)), sub_bot, 1.5, true)
		if is_closed_mode and not is_clash_mode:
			# 封闭结界内侧收束细线，强化「有壁困敌」边界感。
			var inner_col := Color(pri.lerp(Color(1.0, 0.72, 0.36), 0.45), 0.38)
			draw_line(Vector2(x0, _edge_y(x0, -half + 6.0)), Vector2(x1, _edge_y(x1, -half + 6.0)), inner_col, 1.1, true)
			draw_line(Vector2(x0, _edge_y(x0, half - 6.0)), Vector2(x1, _edge_y(x1, half - 6.0)), inner_col, 1.1, true)

## 极简几何双环暗金篆印：外环 + 内环 + 八方刻度 + 菱形阵眼 + 方印回纹。
## 纯 _draw() 抗锯齿矢量线条：无外发光、无模糊阴影、无着色器。
class _SealEmblem extends Control:
	var gold: Color = Color(0.85, 0.67, 0.34, 0.96)
	var gold_dim: Color = Color(0.66, 0.50, 0.24, 0.90)
	var accent: Color = Color(0.85, 0.67, 0.34, 0.96)
	var is_closed_mode: bool = true
	var is_clash_mode: bool = false

	func _draw() -> void:
		var c := size * 0.5
		var r_out := minf(size.x, size.y) * 0.5 - 2.5
		if r_out <= 8.0:
			return
		var r_in := r_out - 5.6
		var r_dia := r_in - 9.0
		var ring_col := Color("#ffe07a", 0.96) if is_clash_mode else gold.lerp(accent, 0.24)
		# 双环：封闭结界为闭合整环，开放领域外环为八段虚弧呼应「无壁」。
		if is_closed_mode or is_clash_mode:
			draw_arc(c, r_out, 0.0, TAU, 72, ring_col, 2.4, true)
		else:
			for seg in 8:
				var a0 := TAU * float(seg) / 8.0 + 0.09
				var a1 := TAU * float(seg + 1) / 8.0 - 0.09
				draw_arc(c, r_out, a0, a1, 10, ring_col, 2.2, true)
		draw_arc(c, r_in, 0.0, TAU, 72, gold_dim, 1.3, true)
		# 八方刻度：四正长刻线、四隅圆点
		for i in 8:
			var ang := TAU * float(i) / 8.0
			var dir := Vector2(cos(ang), sin(ang))
			if i % 2 == 0:
				draw_line(c + dir * (r_in + 0.4), c + dir * (r_out - 1.2), gold, 1.7, true)
			else:
				draw_circle(c + dir * ((r_in + r_out) * 0.5), 1.6, gold_dim)
		# 菱形阵眼 + 四正连线
		var dia := PackedVector2Array([
			c + Vector2(0.0, -r_dia), c + Vector2(r_dia, 0.0), c + Vector2(0.0, r_dia), c + Vector2(-r_dia, 0.0), c + Vector2(0.0, -r_dia)])
		draw_polyline(dia, gold_dim, 1.7, true)
		for i in 4:
			var ang := TAU * float(i) / 4.0
			var dir := Vector2(cos(ang), sin(ang))
			draw_line(c + dir * (r_dia + 1.2), c + dir * (r_in - 1.4), Color(gold_dim, 0.72), 1.2, true)
		# 方印回纹印心
		var sq := r_dia * 0.44
		var sq_pts := PackedVector2Array([
			c + Vector2(-sq, -sq), c + Vector2(sq, -sq), c + Vector2(sq, sq), c + Vector2(-sq, sq), c + Vector2(-sq, -sq)])
		draw_polyline(sq_pts, gold_dim, 1.5, true)
		var s1 := sq * 0.62
		var s2 := sq * 0.22
		var meander := PackedVector2Array([
			c + Vector2(-s1, -s1), c + Vector2(s1, -s1), c + Vector2(s1, s1), c + Vector2(-s1, s1),
			c + Vector2(-s1, -s2), c + Vector2(s2, -s2), c + Vector2(s2, s2), c + Vector2(-s2, s2)])
		draw_polyline(meander, gold, 1.7, true)
		draw_circle(c, 1.5, gold)
