extends ProgressBar
## 格斗血条（对标《街霸 6》《火影究极风暴》《异人之下》）：继承 ProgressBar 以 100% 兼容
## value / max_value / get_theme_stylebox("fill") 与外部脚本。原生 background / fill StyleBox 不参与绘制
## （fill 仍保留 StyleBoxFlat 存主色，_bind_top_bar 改 fill.bg_color 后 _draw() 自动读取）。
## _draw() 精确绘制：锐利斜切平行四边形血槽 + 深墨底槽双层金属描边（外黑内暗金，无外发光）+
## 每 10% 极细刻度 + 三层延迟残影（0.10s 亮白冲击闪 → 0.28s 悬停 → 平滑追赶，琥珀金/亮橙白）+
## 立体双层主血条（镜面高光带 + 深质感主色，<50% 暖金过渡，<28% 濒死猩红脉冲与呼吸红线）+
## 青白护盾细框 + 黑描边实时血量数字 + 濒死满能量外端「反杀领域!」闪烁徽标 + 受击 UI 微震。

const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const HudCharTheme = preload("res://scripts/ui/hud/HudCharTheme.gd")

const SKEW_PX := 12.0
const SKEW_RATIO := 0.43
const HIT_FLASH_TIME := 0.10
const HEAL_FLASH_TIME := 0.42
const BURST_DISPLAY_TIME := 0.65
const HANG_TIME := 0.28
const SHAKE_TIME := 0.12
const SHAKE_AMP := 3.0
const LOW_RATIO := 0.50
const NEAR_DEATH_RATIO := 0.28

var is_right_side: bool = false
var ghost_value: float = -1.0
var heal_flash: float = 0.0
var heal_from_value: float = -1.0
var burst_damage: float = 0.0
var burst_display_left: float = 0.0
var hit_flash: float = 0.0
var shake_offset: Vector2 = Vector2.ZERO
var shield_active: bool = false
var critical_ult_ready: bool = false
var display_text: String = ""

var anim_time: float = 0.0
var _hang_left: float = 0.0
var _shake_left: float = 0.0
var _last_value: float = -1.0
var _last_max: float = -1.0
var _last_shield: bool = false
var _last_critical: bool = false
var _last_fill_col: Color = Color(-1.0, -1.0, -1.0, -1.0)
var _needs_redraw: bool = true
var char_id: String = ""
var _explicit_char_id: String = ""
var _theme: Dictionary = HudCharTheme.of("")
var _hud_owner: Node = null

func _init_styles(fill_col: Color) -> void:
	HudMeters.init_custom_styles(self, fill_col)
	_needs_redraw = true

func set_char_theme(id: String) -> void:
	var norm: String = id.strip_edges().to_lower()
	_explicit_char_id = norm
	if char_id != norm:
		char_id = norm
		_theme = HudCharTheme.of(char_id)
		_needs_redraw = true
		if visible:
			queue_redraw()

func _sync_char_theme() -> bool:
	if not _explicit_char_id.is_empty():
		return false
	if not is_instance_valid(_hud_owner):
		var node: Node = get_parent()
		for _step in range(8):
			if node == null:
				break
			if node.get("p1") != null or node.get("p2") != null:
				_hud_owner = node
				break
			node = node.get_parent()
	if not is_instance_valid(_hud_owner):
		return false
	var fighter: Variant = _hud_owner.get("p2" if is_right_side else "p1")
	var next_id: String = ""
	if fighter is Object and is_instance_valid(fighter):
		next_id = str(fighter.get("char_id")).strip_edges().to_lower()
	if next_id == char_id:
		return false
	char_id = next_id
	_theme = HudCharTheme.of(char_id)
	return true

func _ready() -> void:
	_sync_char_theme()
	set_process(true)

func reset_state() -> void:
	_sync_char_theme()
	ghost_value = -1.0
	heal_flash = 0.0
	heal_from_value = -1.0
	burst_damage = 0.0
	burst_display_left = 0.0
	hit_flash = 0.0
	shake_offset = Vector2.ZERO
	_hang_left = 0.0
	_shake_left = 0.0
	_last_value = -1.0
	_last_max = -1.0
	shield_active = false
	critical_ult_ready = false
	_last_shield = false
	_last_critical = false
	_needs_redraw = true
	queue_redraw()

func _process(delta: float) -> void:
	var cur := value
	var mx := maxf(max_value, 0.001)
	var dirty := _needs_redraw
	if _last_max < 0.0:
		_last_max = max_value
		dirty = true
	if max_value != _last_max:
		_last_max = max_value
		if ghost_value > mx:
			ghost_value = mx
		dirty = true
	if _last_value < 0.0:
		_last_value = cur
		ghost_value = cur
		dirty = true
	if cur < _last_value - 0.001:
		# 受击：0.10s 亮白冲击闪 + 0.28s 悬停保持，之后才平滑追赶
		ghost_value = maxf(ghost_value, _last_value)
		burst_damage = maxf(burst_damage, ghost_value - cur)
		burst_display_left = BURST_DISPLAY_TIME
		hit_flash = HIT_FLASH_TIME
		_hang_left = HIT_FLASH_TIME + HANG_TIME
		if AudioManager.camera_shake_enabled:
			_shake_left = SHAKE_TIME
		dirty = true
	elif cur > _last_value + 0.001:
		# 连续回血保留起点，从零复活时不闪绿。
		if _last_value > 0.0:
			heal_from_value = minf(heal_from_value, _last_value) if heal_flash > 0.0 else _last_value
			heal_flash = HEAL_FLASH_TIME
		else:
			heal_flash = 0.0
		ghost_value = cur
		_hang_left = 0.0
		burst_damage = 0.0
		burst_display_left = 0.0
		dirty = true
	_last_value = cur

	if heal_flash > 0.0:
		heal_flash = maxf(0.0, heal_flash - delta)
		dirty = true
	if hit_flash > 0.0:
		hit_flash = maxf(0.0, hit_flash - delta)
		dirty = true
	if _hang_left > 0.0:
		_hang_left = maxf(0.0, _hang_left - delta)
		dirty = true
	elif ghost_value > cur + 0.01:
		ghost_value = move_toward(ghost_value, cur, maxf(mx * 1.25, 30.0) * delta)
		if ghost_value - cur <= 0.01:
			ghost_value = cur
		dirty = true
	if ghost_value < cur:
		ghost_value = cur
		dirty = true
	if ghost_value > cur + 1.0:
		burst_display_left = maxf(burst_display_left, 0.25)
	elif burst_display_left > 0.0:
		burst_display_left = maxf(0.0, burst_display_left - delta)
		if burst_display_left <= 0.0:
			burst_damage = 0.0
		dirty = true

	if _shake_left > 0.0:
		_shake_left = maxf(0.0, _shake_left - delta)
		var decay := _shake_left / SHAKE_TIME
		shake_offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * SHAKE_AMP * decay
		dirty = true
	elif shake_offset != Vector2.ZERO:
		shake_offset = Vector2.ZERO
		dirty = true

	if max_value > 0.01:
		var txt := "%d / %d" % [roundi(maxf(cur, 0.0)), roundi(max_value)]
		if txt != display_text:
			display_text = txt
			dirty = true
	elif not display_text.is_empty():
		display_text = ""
		dirty = true

	if shield_active != _last_shield or critical_ult_ready != _last_critical:
		_last_shield = shield_active
		_last_critical = critical_ult_ready
		dirty = true
	var fill_sb := get_theme_stylebox("fill") as StyleBoxFlat
	var fill_col := fill_sb.bg_color if fill_sb != null else Color(0.22, 0.82, 1.0)
	if fill_col != _last_fill_col:
		_last_fill_col = fill_col
		dirty = true
	if _sync_char_theme():
		dirty = true

	var ratio := clampf(cur / mx, 0.0, 1.0)
	var near_death := ratio > 0.0008 and ratio < NEAR_DEATH_RATIO
	var pulsing := near_death or shield_active
	if pulsing:
		anim_time += delta
		dirty = true

	if dirty and visible:
		_needs_redraw = false
		queue_redraw()

## 斜切平行四边形几何：ratio 沿扣血方向（0=血条锚定端，1=内侧端），t 为纵向比例（0=顶，1=底）。
static func _quad_pt(x0: float, y0: float, w: float, h: float, skew: float, mirror: bool, r: float, t: float) -> Vector2:
	var cw := maxf(w - skew, 0.0)
	var y := y0 + h * t
	if not mirror:
		return Vector2(x0 + skew * (1.0 - t) + cw * r, y)
	return Vector2(x0 + w - skew * t - cw * r, y)

static func _band_quad(x0: float, y0: float, w: float, h: float, skew: float, mirror: bool, t0: float, t1: float, ra: float, rb: float) -> PackedVector2Array:
	var cw := maxf(w - skew, 0.0)
	var yt := y0 + h * t0
	var yb := y0 + h * t1
	if not mirror:
		var lt := x0 + skew * (1.0 - t0)
		var lb := x0 + skew * (1.0 - t1)
		return PackedVector2Array([
			Vector2(lt + cw * ra, yt), Vector2(lt + cw * rb, yt),
			Vector2(lb + cw * rb, yb), Vector2(lb + cw * ra, yb),
		])
	var rt := x0 + w - skew * t0
	var rbx := x0 + w - skew * t1
	return PackedVector2Array([
		Vector2(rt - cw * ra, yt), Vector2(rt - cw * rb, yt),
		Vector2(rbx - cw * rb, yb), Vector2(rbx - cw * ra, yb),
	])

static func _quad(x0: float, y0: float, w: float, h: float, skew: float, mirror: bool, ra: float, rb: float) -> PackedVector2Array:
	return _band_quad(x0, y0, w, h, skew, mirror, 0.0, 1.0, ra, rb)

static func _closed_poly(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array(pts)
	if pts.size() > 0:
		out.append(pts[0])
	return out

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 6.0:
		return
	var mx := maxf(max_value, 0.001)
	var cur := clampf(value, 0.0, mx)
	var ratio := clampf(cur / mx, 0.0, 1.0)
	var ghost := clampf(maxf(ghost_value, cur) / mx, 0.0, 1.0)
	var flash := clampf(hit_flash / HIT_FLASH_TIME, 0.0, 1.0)
	var skew := minf(SKEW_PX, h * SKEW_RATIO)
	var mirror := is_right_side

	draw_set_transform(shake_offset)

	# 1) 深墨底槽 + 双层金属描边（角色主题边框，无糊眼外发光）
	var border_col: Color = _theme["border"]
	var sec_col: Color = _theme["secondary"]
	var hi_tint: Color = _theme["highlight"]
	var trough_col: Color = _theme["trough_tint"]
	var corner_style: String = str(_theme.get("corner_style", "default"))
	draw_colored_polygon(_quad(0.0, 0.0, w, h, skew, mirror, 0.0, 1.0), Color(0.012, 0.016, 0.028, 0.97))
	draw_colored_polygon(_quad(1.4, 1.4, w - 2.8, h - 2.8, skew * (h - 2.8) / h, mirror, 0.0, 1.0), Color(border_col.r, border_col.g, border_col.b, 0.96))
	if corner_style == "jade_twin":
		draw_polyline(_closed_poly(_quad(0.9, 0.9, w - 1.8, h - 1.8, skew * (h - 1.8) / h, mirror, 0.0, 1.0)), Color(sec_col, 0.88), 1.0, true)
	var inset := 2.8
	var tx := inset
	var ty := inset
	var tw := w - inset * 2.0
	var th := h - inset * 2.0
	if tw < 4.0 or th < 2.0:
		draw_set_transform(Vector2.ZERO)
		return
	var tskew := skew * th / h
	draw_colored_polygon(_quad(tx, ty, tw, th, tskew, mirror, 0.0, 1.0), trough_col)

	# 血槽内区（再内缩 1.2px 留出刻度呼吸空间）
	var ix := tx + 1.2
	var iy := ty + 1.2
	var iw := tw - 2.4
	var ih := th - 2.4
	var iskew := tskew * ih / th

	# 每 10% 一条极细刻度线（30% 斩杀线暖金稍亮，50% 半血线略亮）
	for i in range(1, 10):
		var tr := float(i) * 0.1
		var t_top := _quad_pt(ix, iy, iw, ih, iskew, mirror, tr, 0.0)
		var t_bot := _quad_pt(ix, iy, iw, ih, iskew, mirror, tr, 1.0)
		var tcol := Color(1.0, 1.0, 1.0, 0.13)
		if i == 3:
			tcol = Color(1.0, 0.78, 0.34, 0.36)
		elif i == 5:
			tcol = Color(1.0, 1.0, 1.0, 0.21)
		draw_line(t_top, t_bot, tcol, 1.0, true)

	# 2) 三层延迟残影：受击瞬间亮白冲击闪 -> 悬停 -> 琥珀金残影平滑追赶
	if ghost > ratio + 0.0008:
		var g_low := Color(1.0, 0.62, 0.14, 0.97).lerp(Color(1.0, 0.98, 0.90, 1.0), flash)
		var g_hi := Color(1.0, 0.86, 0.46, 0.96).lerp(Color(1.0, 1.0, 0.98, 1.0), flash)
		draw_colored_polygon(_quad(ix, iy, iw, ih, iskew, mirror, ratio, ghost), g_low)
		draw_colored_polygon(_band_quad(ix, iy, iw, ih, iskew, mirror, 0.0, 0.42, ratio, ghost), g_hi)
		var gh_top_a := _quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 0.0)
		var gh_top_b := _quad_pt(ix, iy, iw, ih, iskew, mirror, ghost, 0.0)
		draw_line(gh_top_a, gh_top_b, Color(1.0, 0.96, 0.78, 0.60 + 0.38 * flash), 1.2, true)
		# 残影前缘（ghost 边界）亮线
		var g_edge_top := _quad_pt(ix, iy, iw, ih, iskew, mirror, ghost, 0.0)
		var g_edge_bot := _quad_pt(ix, iy, iw, ih, iskew, mirror, ghost, 1.0)
		draw_line(g_edge_top, g_edge_bot, Color(1.0, 0.90, 0.56, 0.95), 2.0, true)

	# 3) 立体双层主血条：下半深质感主色 + 上半镜面高光带
	var fill_sb := get_theme_stylebox("fill") as StyleBoxFlat
	var base := fill_sb.bg_color if fill_sb != null else Color(0.22, 0.82, 1.0)
	if ratio < LOW_RATIO:
		var warm_t := clampf((LOW_RATIO - ratio) / LOW_RATIO, 0.0, 1.0)
		base = base.lerp(Color(1.0, 0.78, 0.28, base.a), warm_t * 0.45)
	var near_death := ratio > 0.0008 and ratio < NEAR_DEATH_RATIO
	var pulse := 0.5 + 0.5 * sin(anim_time * 9.0) if near_death else 0.0
	if near_death:
		base = base.lerp(Color(1.0, 0.14, 0.18, 1.0), 0.35 + 0.45 * pulse)
	if ratio > 0.0008:
		var low_col := base.darkened(0.16)
		low_col.a = 1.0
		draw_colored_polygon(_quad(ix, iy, iw, ih, iskew, mirror, 0.0, ratio), low_col)
		var hi_col := base.lightened(0.38).lerp(hi_tint, 0.26)
		hi_col.a = 0.88
		draw_colored_polygon(_band_quad(ix, iy, iw, ih, iskew, mirror, 0.0, 0.42, 0.0, ratio), hi_col)
		# 顶端 1px 镜面亮线 + 当前血量前缘锋利亮线
		var t0 := _quad_pt(ix, iy, iw, ih, iskew, mirror, 0.0, 0.06)
		var t1 := _quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 0.06)
		draw_line(t0, t1, Color(hi_tint.r, hi_tint.g, hi_tint.b, 0.42), 1.0, true)
		var edge_top := _quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 0.0)
		var edge_bot := _quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 1.0)
		draw_line(edge_top, edge_bot, Color(1.0, 1.0, 1.0, 0.78), 1.6, true)

	if heal_flash > 0.001:
		var hf := clampf(heal_flash / HEAL_FLASH_TIME, 0.0, 1.0)
		var h_from := clampf(heal_from_value / mx, 0.0, ratio)
		if ratio > h_from + 0.001:
			draw_colored_polygon(_quad(ix, iy, iw, ih, iskew, mirror, h_from, ratio), Color(0.28, 0.98, 0.68, 0.52 * hf))
			draw_colored_polygon(_band_quad(ix, iy, iw, ih, iskew, mirror, 0.0, 0.25, h_from, ratio), Color(0.75, 1.0, 0.90, 0.62 * hf))
			var mint_top := _quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 0.0)
			var mint_bot := _quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 1.0)
			draw_line(mint_top, mint_bot, Color(0.75, 1.0, 0.90, 0.92 * hf), 2.0)

	# 4) 濒死警示：边框呼吸红线
	if near_death:
		var red_a := 0.42 + 0.55 * pulse
		draw_polyline(_closed_poly(_quad(0.0, 0.0, w, h, skew, mirror, 0.0, 1.0)), Color(1.0, 0.16, 0.14, red_a), 2.0, true)
		draw_polyline(_closed_poly(_quad(-1.6, -1.6, w + 3.2, h + 3.2, skew * (h + 3.2) / h, mirror, 0.0, 1.0)), Color(1.0, 0.24, 0.18, red_a * 0.55), 1.2, true)

	# 5) 护盾：血槽外圈锐利青白细框
	if shield_active:
		var sp := 0.5 + 0.5 * sin(anim_time * 7.0)
		draw_polyline(_closed_poly(_quad(-2.4, -2.4, w + 4.8, h + 4.8, skew * (h + 4.8) / h, mirror, 0.0, 1.0)), Color(0.70, 0.97, 1.0, 0.78 + 0.20 * sp), 1.8, true)
		draw_polyline(_closed_poly(_quad(-1.0, -1.0, w + 2.0, h + 2.0, skew * (h + 2.0) / h, mirror, 0.0, 1.0)), Color(0.92, 1.0, 1.0, 0.42), 1.0, true)

	# 上沿 30% 斩杀标与两端角色角饰（按角色几何皮肤差异化绘制）。
	if w >= skew + 24.0:
		var pip_x := _quad_pt(ix, iy, iw, ih, iskew, mirror, 0.30, 0.0).x
		var end_a := _quad_pt(ix, iy, iw, ih, iskew, mirror, 0.0, 0.0)
		var end_b := _quad_pt(ix, iy, iw, ih, iskew, mirror, 1.0, 0.0)
		HudCharTheme.draw_bar_ornaments(self, _theme, pip_x, end_a, end_b, mirror)

	var font := get_theme_default_font()
	# 6) 血槽内侧实时血量数字（黑描边清晰可读，靠内侧端）
	if not display_text.is_empty():
		var fs := 13
		var baseline := h * 0.5 + fs * 0.36
		var text_w := maxf(w - skew - 32.0, 20.0)
		var outline := Color(0.01, 0.015, 0.03, 0.98)
		var tcol := Color(0.98, 0.99, 1.0, 1.0)
		if near_death:
			tcol = tcol.lerp(Color(1.0, 0.84, 0.80, 1.0), 0.5 + 0.5 * pulse)
		if not mirror:
			draw_string_outline(font, Vector2(w - 16.0 - text_w, baseline), display_text, HORIZONTAL_ALIGNMENT_RIGHT, text_w, fs, 4, outline)
			draw_string(font, Vector2(w - 16.0 - text_w, baseline), display_text, HORIZONTAL_ALIGNMENT_RIGHT, text_w, fs, tcol)
		else:
			draw_string_outline(font, Vector2(16.0, baseline), display_text, HORIZONTAL_ALIGNMENT_LEFT, text_w, fs, 4, outline)
			draw_string(font, Vector2(16.0, baseline), display_text, HORIZONTAL_ALIGNMENT_LEFT, text_w, fs, tcol)

	# 7) 濒死且满能量：外端闪烁「反杀领域!」小徽标
	if critical_ult_ready and near_death:
		var blink := 0.62 + 0.38 * sin(anim_time * 11.0)
		var bw := 76.0
		var bh := 17.0
		var bx := 12.0 if not mirror else w - 12.0 - bw
		var by := h * 0.5 - bh * 0.5
		var badge_poly := _quad(bx, by, bw, bh, 4.0, mirror, 0.0, 1.0)
		draw_colored_polygon(badge_poly, Color(0.30, 0.035, 0.05, 0.94))
		draw_polyline(_closed_poly(badge_poly), Color(1.0, 0.82, 0.34, blink), 1.4, true)
		var fs2 := 11
		var base_y := by + bh * 0.5 + fs2 * 0.36
		draw_string_outline(font, Vector2(bx, base_y), "反杀领域!", HORIZONTAL_ALIGNMENT_CENTER, bw, fs2, 3, Color(0.02, 0.01, 0.02, 0.95))
		draw_string(font, Vector2(bx, base_y), "反杀领域!", HORIZONTAL_ALIGNMENT_CENTER, bw, fs2, Color(1.0, 0.94, 0.72, blink))
	elif burst_damage >= 5.0 and burst_display_left > 0.0:
		var tag := "-%d" % roundi(burst_damage)
		var tag_size := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
		var hp_width := font.get_string_size(display_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
		# 两端边距 12 + 16，数字之间预留 12px 给描边和间隔。
		if tag_size.x + hp_width + 40.0 <= w and tag_size.y + 6.0 <= h:
			var alpha := smoothstep(0.0, 0.20, burst_display_left)
			var tag_x := w - 12.0 - tag_size.x if mirror else 12.0
			var pos := Vector2(tag_x, floorf((h - tag_size.y) * 0.5) + font.get_ascent(12))
			draw_string_outline(font, pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0.0, 0.0, 0.0, alpha))
			draw_string(font, pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.78, 0.29, alpha))

	draw_set_transform(Vector2.ZERO)
