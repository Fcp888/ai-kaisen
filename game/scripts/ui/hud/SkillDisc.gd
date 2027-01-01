extends Control
## 右下角技能盘。冷却、缺蓝、封禁与领域就绪分别使用数字弧、警示字、红封和金色呼吸环。

const HudStyle = preload("res://scripts/ui/hud/HudStyle.gd")
const HudCharTheme = preload("res://scripts/ui/hud/HudCharTheme.gd")

const TAU_F: float = 6.28318530718
const READY_DURATION := 0.26
const MP_WARNING := Color("#FFB379")
const COOLDOWN_INK := Color("#90C9FF")

var diameter: float = 68.0
var slot_id: String = "Q"
var is_melee: bool = false
var is_ult: bool = false
var accent: Color = Color(0.4, 0.85, 1.0)
var accent2: Color = Color(0.4, 0.85, 1.0)
var char_id: String = ""
var _theme: Dictionary = HudCharTheme.of("")

var style: StyleBoxFlat = null
var pill_style: StyleBoxFlat = null
var pill_gold_style: StyleBoxFlat = null
var pill_silence_style: StyleBoxFlat = null
var title: Label = null
var sub: Label = null
var key_label: Label = null

var skill_name: String = ""
var ready_name: String = ""
var key_text: String = ""
var base_cd: float = 3.0
var cd_value: float = 0.0
var ready_left := 0.0
var ready_enabled := true
var cd_total: float = 3.0
var ult_ratio: float = 0.0
var ult_full: bool = false
var critical_ult := false
var silenced: bool = false
var mp_enough: bool = true
var attack_flash: float = 0.0
var melee_active: bool = false
var melee_step: int = 0
var anim_time: float = 0.0

var _label_sig: String = ""

func _init(d: float = 68.0, acc: Color = Color(0.4, 0.85, 1.0), acc2: Color = Color(0.4, 0.85, 1.0), bg: Color = Color(0.05, 0.14, 0.22, 0.93)) -> void:
	diameter = d
	accent = acc
	accent2 = acc2
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = false
	custom_minimum_size = Vector2(d, d)
	size = Vector2(d, d)

	style = HudStyle.frame(bg, accent, 2, 999)
	style.anti_aliasing = true
	style.shadow_size = 0

	pill_style = _make_pill_style(Color(0.025, 0.04, 0.075, 0.95), Color(accent.r, accent.g, accent.b, 0.85))
	pill_gold_style = _make_pill_style(Color(0.05, 0.07, 0.06, 0.95), Color(0.88, 0.73, 0.35, 0.92))
	pill_silence_style = _make_pill_style(Color(0.20, 0.03, 0.06, 0.95), Color(0.96, 0.32, 0.34, 0.88))

	title = _make_label(14, 2)
	sub = _make_label(22, 3)
	key_label = _make_label(11, 0)
	key_label.add_theme_color_override("font_color", Color(0.90, 0.96, 1.0))
	add_child(title)
	add_child(sub)
	add_child(key_label)
	resized.connect(_layout_labels)
	_layout_labels()

func _make_pill_style(bg: Color, border: Color) -> StyleBoxFlat:
	var sb := HudStyle.frame(bg, border, 1, 999)
	sb.anti_aliasing = true
	sb.shadow_size = 0
	return sb

func _make_label(fs: int, outline: int) -> Label:
	var lb := Label.new()
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", fs)
	lb.add_theme_color_override("font_color", Color(0.94, 0.98, 1.0))
	lb.add_theme_color_override("font_outline_color", Color(0.01, 0.02, 0.045, 0.95))
	lb.add_theme_constant_override("outline_size", outline)
	lb.text = ""
	return lb

func _pill_rect() -> Rect2:
	var c := size * 0.5
	var r := diameter * 0.5
	var pw := 78.0 if is_melee else 52.0
	var ph := 20.0 if is_melee else 16.0
	var yc := (r - 5.0) if is_melee else (r - 2.0)
	return Rect2(c.x - pw * 0.5, c.y + yc - ph * 0.5, pw, ph)

func _layout_labels() -> void:
	if title == null or sub == null or key_label == null:
		return
	var c := size * 0.5
	if is_melee:
		title.position = Vector2(c.x - 44.0, c.y - 27.0)
		title.size = Vector2(88.0, 44.0)
	elif is_ult:
		title.position = Vector2(c.x - 30.0, c.y - 24.5)
		title.size = Vector2(60.0, 17.0)
	else:
		title.position = Vector2(c.x - 31.0, c.y - 26.0)
		title.size = Vector2(62.0, 44.0)
	sub.position = Vector2(c.x - 31.0, c.y - 23.0)
	sub.size = Vector2(maxf(diameter - 6.0, 62.0), 44.0)
	var pr := _pill_rect()
	key_label.position = pr.position
	key_label.size = pr.size

func _cd_text(cd: float) -> String:
	var v := maxf(cd, 0.1)
	if v >= 10.0:
		return str(int(ceil(v)))
	return "%.1f" % v

func sync_now() -> void:
	_layout_labels()
	_label_sig = ""
	_apply_labels()

func apply_char_theme(id: String) -> void:
	var norm: String = id.strip_edges().to_lower()
	if char_id == norm and not _theme.is_empty():
		return
	char_id = norm
	_theme = HudCharTheme.of(char_id)
	var border: Color = _theme["border"]
	var sec: Color = _theme["secondary"]
	var hi: Color = _theme["highlight"]
	var bg: Color = _theme["disc_bg"]
	var ult_c: Color = _theme["ult_ring"]
	if is_melee:
		accent = border
		accent2 = sec
		bg = bg.darkened(0.08)
	elif is_ult:
		accent = ult_c
		accent2 = hi
		bg = bg.darkened(0.16)
	elif slot_id == "E":
		accent = border.lerp(sec, 0.35)
		accent2 = sec
	elif slot_id == "R":
		accent = sec
		accent2 = border
		bg = bg.darkened(0.06)
	else:
		accent = border
		accent2 = sec
	if style != null:
		style.bg_color = bg
		style.border_color = accent
	if pill_style != null:
		pill_style.border_color = Color(accent.r, accent.g, accent.b, 0.85)
	if pill_gold_style != null:
		pill_gold_style.border_color = Color(sec.r, sec.g, sec.b, 0.92)
	_label_sig = ""
	_apply_labels()
	queue_redraw()

func is_ready() -> bool:
	return ready_enabled and not is_melee and not silenced and mp_enough and cd_value <= 0.0 and (not is_ult or ult_full)

func ult_halo_strength() -> float:
	if not is_ult or not is_ready():
		return 0.0
	var period := 0.84 if critical_ult else 1.6
	return 0.54 - 0.28 * cos(anim_time * TAU_F / period)

func update_cooldown(cd: float, delta: float, allow_flash: bool) -> void:
	var was_cooling := cd_value > 0.0
	cd_value = maxf(cd, 0.0) if is_finite(cd) else 0.0
	var can_flash := allow_flash and is_finite(cd) and is_ready()
	if can_flash and was_cooling:
		ready_left = READY_DURATION
		pivot_offset = size * 0.5
	elif ready_left > 0.0:
		ready_left = maxf(0.0, ready_left - maxf(delta, 0.0)) if can_flash else 0.0
	else:
		return
	var remaining := ready_left / READY_DURATION
	scale = Vector2.ONE * (1.0 + 0.085 * remaining * remaining)

func tick_visuals() -> void:
	_apply_labels()
	queue_redraw()

func _apply_labels() -> void:
	if title == null or sub == null or key_label == null:
		return
	var mode := "ready"
	var cd_txt := ""
	var pct_txt := ""
	if silenced:
		mode = "silence"
	elif is_melee:
		mode = "melee"
	elif is_ult:
		if is_ready():
			mode = "ult_ready"
		elif cd_value > 0.0 and ult_full:
			mode = "cd"
			cd_txt = _cd_text(cd_value)
		else:
			mode = "ult_charge"
			pct_txt = "已满" if ult_full else "%d%%" % clampi(int(floor(ult_ratio * 100.0)), 0, 99)
	elif cd_value > 0.0:
		mode = "cd"
		cd_txt = _cd_text(cd_value)

	var flashing := ready_left > 0.0 and is_ready()
	var display_name := ready_name if flashing and not ready_name.is_empty() else skill_name
	var sig := "%s|%s|%s|%s|%s|%d|%d" % [mode, cd_txt, pct_txt, display_name, key_text, int(mp_enough), int(flashing)]
	if sig == _label_sig:
		return
	_label_sig = sig

	key_label.text = key_text
	key_label.modulate.a = 0.68 if not mp_enough and mode == "ready" else 0.98

	match mode:
		"melee":
			title.visible = true
			title.text = "普攻"
			title.add_theme_font_size_override("font_size", 25)
			title.add_theme_color_override("font_color", Color(0.88, 1.0, 0.95))
			title.add_theme_constant_override("outline_size", 3)
			title.position.y = size.y * 0.5 - 27.0
			sub.visible = false
		"ready":
			title.visible = true
			title.text = display_name
			title.add_theme_font_size_override("font_size", 14 if display_name.length() > 3 else 15)
			var ncol := accent.lightened(0.55).lerp(Color(1.0, 1.0, 1.0), 0.30)
			if flashing:
				ncol = Color("#FFE693")
			elif not mp_enough:
				ncol = Color("#94ADCC")
			title.add_theme_color_override("font_color", ncol)
			title.add_theme_constant_override("outline_size", 2)
			title.position.y = size.y * 0.5 - 26.0
			sub.visible = not mp_enough
			if not mp_enough:
				title.text = skill_name.replace("\n", "")
				title.add_theme_font_size_override("font_size", 10 if title.text.length() > 4 else 12)
				title.position.y = size.y * 0.5 - 34.0
				sub.text = "缺蓝"
				sub.add_theme_font_size_override("font_size", 13)
				sub.add_theme_color_override("font_color", MP_WARNING)
				sub.add_theme_constant_override("outline_size", 2)
				sub.position = Vector2(size.x * 0.5 - sub.size.x * 0.5, size.y * 0.5 - 15.0)
		"cd":
			title.visible = false
			sub.visible = true
			sub.text = cd_txt
			sub.add_theme_font_size_override("font_size", 22)
			sub.add_theme_color_override("font_color", COOLDOWN_INK.lightened(0.60))
			sub.add_theme_constant_override("outline_size", 3)
			sub.position = Vector2(size.x * 0.5 - sub.size.x * 0.5, size.y * 0.5 - 23.0)
		"ult_charge":
			title.visible = true
			title.text = "领域"
			title.add_theme_font_size_override("font_size", 11)
			title.add_theme_color_override("font_color", Color(0.86, 0.73, 0.42))
			title.add_theme_constant_override("outline_size", 2)
			title.position.y = size.y * 0.5 - 24.5
			sub.visible = true
			sub.text = pct_txt
			sub.add_theme_font_size_override("font_size", 20)
			sub.add_theme_color_override("font_color", Color(1.0, 0.86, 0.52))
			sub.add_theme_constant_override("outline_size", 3)
			sub.position = Vector2(size.x * 0.5 - sub.size.x * 0.5, size.y * 0.5 - 3.5)
		"ult_ready":
			title.visible = false
			sub.visible = true
			sub.text = "领域!"
			sub.add_theme_font_size_override("font_size", 21)
			sub.add_theme_color_override("font_color", Color(1.0, 0.96, 0.78))
			sub.add_theme_constant_override("outline_size", 4)
			sub.position = Vector2(size.x * 0.5 - sub.size.x * 0.5, size.y * 0.5 - 19.0)
		"silence":
			title.visible = false
			sub.visible = true
			sub.text = "封"
			sub.add_theme_font_size_override("font_size", 28)
			sub.add_theme_color_override("font_color", Color(1.0, 0.89, 0.85))
			sub.add_theme_constant_override("outline_size", 4)
			sub.position = Vector2(size.x * 0.5 - sub.size.x * 0.5, size.y * 0.5 - 24.0)

func _draw() -> void:
	if style == null or pill_style == null:
		return
	var c := size * 0.5
	var d := diameter
	var r := d * 0.5
	var rect := Rect2(Vector2.ZERO, Vector2(d, d))

	# 1) 深色锐利外托底 + StyleBoxFlat(999) 主圆盘
	draw_circle(c, r + 3.2, Color(0.01, 0.018, 0.03, 0.92), true, -1.0, true)
	draw_style_box(style, rect)

	# 2) 主题双环与方位刻度（按角色皮肤着色）
	var sec_col: Color = _theme["secondary"]
	var hi_col: Color = _theme["highlight"]
	var pip_col: Color = _theme["pip_color"]
	if is_melee:
		var flash := clampf(attack_flash, 0.0, 1.0)
		if flash > 0.01:
			draw_circle(c, r - 2.5, Color(accent.r, accent.g, accent.b, 0.34 * flash), true, -1.0, true)
		var ring_c := accent2.lerp(hi_col, flash)
		draw_arc(c, r + 2.6, 0.0, TAU_F, 128, Color(ring_c.r, ring_c.g, ring_c.b, 0.94), 2.2, true)
		draw_arc(c, r - 5.5, 0.0, TAU_F, 96, Color(accent2.r, accent2.g, accent2.b, 0.48 + 0.36 * flash), 1.2, true)
		for a0 in [-168.0, -78.0, 12.0, 102.0]:
			var start_a := deg_to_rad(float(a0))
			draw_arc(c, r + 2.6, start_a, start_a + deg_to_rad(24.0), 12, Color(hi_col.r, hi_col.g, hi_col.b, 0.80), 2.8, true)
		if flash > 0.01:
			draw_arc(c, r + 4.5 + (1.0 - flash) * 9.0, 0.0, TAU_F, 96, Color(hi_col.r, hi_col.g, hi_col.b, 0.82 * flash), 2.0, true)
		var pip_y := c.y - r * 0.62
		var lit_n := melee_step if melee_active else 0
		for i in range(4):
			var px := c.x - 15.0 + float(i) * 10.0
			var pts := PackedVector2Array([
				Vector2(px, pip_y - 3.0), Vector2(px + 3.0, pip_y),
				Vector2(px, pip_y + 3.0), Vector2(px - 3.0, pip_y)
			])
			var pcol := Color(pip_col.r, pip_col.g, pip_col.b, 0.96) if i < lit_n else Color(accent.r, accent.g, accent.b, 0.36)
			draw_colored_polygon(pts, pcol)
	elif is_ult:
		draw_arc(c, r + 2.5, 0.0, TAU_F, 112, Color(accent.r * 0.32, accent.g * 0.32, accent.b * 0.32, 0.95), 4.4, true)
		draw_arc(c, r - 5.5, 0.0, TAU_F, 96, Color(sec_col.r, sec_col.g, sec_col.b, 0.48), 1.2, true)
	elif slot_id == "E":
		draw_arc(c, r + 2.0, 0.0, TAU_F, 96, Color(accent.r, accent.g, accent.b, 0.36), 1.2, true)
		draw_arc(c, r + 2.0, deg_to_rad(-162.0), deg_to_rad(-18.0), 56, accent2, 2.8, true)
		draw_arc(c, r + 2.0, deg_to_rad(18.0), deg_to_rad(162.0), 56, accent, 2.4, true)
	elif slot_id == "R":
		draw_arc(c, r + 2.0, 0.0, TAU_F, 96, Color(accent.r, accent.g, accent.b, 0.45), 1.2, true)
		draw_arc(c, r + 2.0, deg_to_rad(-155.0), deg_to_rad(-105.0), 20, accent2, 2.6, true)
		draw_arc(c, r + 2.0, deg_to_rad(-75.0), deg_to_rad(-25.0), 20, accent2, 2.6, true)
		draw_arc(c, r + 2.0, deg_to_rad(25.0), deg_to_rad(155.0), 48, Color(accent.r, accent.g, accent.b, 0.88), 2.0, true)
	else:
		draw_arc(c, r + 2.0, 0.0, TAU_F, 96, Color(accent.r, accent.g, accent.b, 0.36), 1.2, true)
		draw_arc(c, r + 2.0, deg_to_rad(-210.0), deg_to_rad(-130.0), 28, accent, 2.4, true)
		draw_arc(c, r + 2.0, deg_to_rad(30.0), deg_to_rad(110.0), 28, accent, 2.4, true)

	if not silenced:
		draw_arc(c, r - 3.5, deg_to_rad(-218.0), deg_to_rad(-142.0), 24, Color(hi_col.r, hi_col.g, hi_col.b, 0.16), 1.4, true)
		HudCharTheme.draw_disc_ornaments(self, _theme, c, r, is_ult, is_melee)

	# 3) 状态遮罩 / 充能弧 / 冷却弧
	if not is_melee:
		if silenced:
			draw_circle(c, r - 1.0, Color(0.44, 0.04, 0.08, 0.82), true, -1.0, true)
			draw_arc(c, r - 3.0, 0.0, TAU_F, 96, Color(1.0, 0.28, 0.30, 0.96), 2.4, true)
			draw_arc(c, r - 8.5, 0.0, TAU_F, 96, Color(1.0, 0.62, 0.52, 0.34), 1.0, true)
		elif is_ult:
			var halo := ult_halo_strength()
			if halo > 0.0:
				draw_circle(c, r - 2.0, Color(0.36, 0.25, 0.07, 0.94), true, -1.0, true)
				draw_arc(c, r - 5.5, 0.0, TAU_F, 96, Color(1.0, 0.86, 0.42, 0.75), 1.4, true)
				draw_arc(c, r + 2.5, 0.0, TAU_F, 128, Color(1.0, 0.85, 0.40, 0.98), 3.2, true)
				var ring_gold := Color("#FF8055") if critical_ult else Color("#FFD467")
				draw_arc(c, r + 5.0, 0.0, TAU_F, 96, Color(ring_gold, 0.21 * halo), 7.0, true)
				draw_arc(c, r + 5.0 + 3.5 * halo, 0.0, TAU_F, 96, Color(ring_gold, halo), 1.7, true)
				var spin := fposmod(anim_time * 34.0, 360.0)
				for k in range(4):
					var a_start := deg_to_rad(spin + float(k) * 90.0 - 8.0)
					draw_arc(c, r - 1.5, a_start, a_start + deg_to_rad(16.0), 10, Color(hi_col.r, hi_col.g, hi_col.b, 0.92), 2.2, true)
			else:
				var ratio := clampf(ult_ratio, 0.0, 1.0)
				draw_circle(c, r - 2.0, Color(0.02, 0.018, 0.03, 0.40 * (1.0 - ratio)), true, -1.0, true)
				draw_arc(c, r + 2.5, 0.0, TAU_F, 112, Color(0.28, 0.22, 0.10, 0.96), 4.2, true)
				if ratio > 0.004:
					var end_a := -PI * 0.5 + TAU_F * ratio
					draw_arc(c, r + 2.5, -PI * 0.5, end_a, maxi(16, int(112.0 * ratio)), Color(1.0, 0.80, 0.32, 0.98), 4.0, true)
					var tip := c + Vector2(cos(end_a), sin(end_a)) * (r + 2.5)
					draw_circle(tip, 2.2, Color(1.0, 0.95, 0.76, 1.0), true, -1.0, true)
				if cd_value > 0.0:
					var fcdr := clampf(cd_value / maxf(cd_total, 0.1), 0.0, 1.0)
					draw_arc(c, r - 5.5, -PI * 0.5, -PI * 0.5 + TAU_F * fcdr, maxi(12, int(72.0 * fcdr)), Color(0.45, 0.80, 1.0, 0.70), 1.8, true)
		elif cd_value > 0.0:
			var cdr := clampf(cd_value / maxf(cd_total, 0.1), 0.0, 1.0)
			draw_circle(c, r - 1.5, Color(0.015, 0.025, 0.05, 0.56), true, -1.0, true)
			if cdr > 0.01 and cdr < 0.995:
				var segs := maxi(8, int(64.0 * cdr))
				var poly := PackedVector2Array()
				poly.append(c)
				var a_end := -PI * 0.5 + TAU_F * cdr
				for s in range(segs + 1):
					var a := lerpf(-PI * 0.5, a_end, float(s) / float(segs))
					poly.append(c + Vector2(cos(a), sin(a)) * (r - 1.5))
				draw_colored_polygon(poly, Color(0.01, 0.015, 0.03, 0.34))
			draw_arc(c, r - 4.5, -PI * 0.5, -PI * 0.5 + TAU_F * maxf(cdr, 0.02), maxi(12, int(84.0 * maxf(cdr, 0.05))), COOLDOWN_INK, 3.0, true)
			draw_arc(c, r + 1.5, 0.0, TAU_F, 96, Color(accent.r, accent.g, accent.b, 0.42), 1.2, true)
		elif not mp_enough:
			draw_circle(c, r - 2.0, Color("#2C1D22DC"), true, -1.0, true)
			for start in [-2.45, 0.69]:
				draw_arc(c, r - 3.0, start, start + 1.76, 28, MP_WARNING, 2.0, true)

	if ready_left > 0.0 and is_ready():
		var strength := ready_left / READY_DURATION
		var radius := r + 3.0 + 9.0 * (1.0 - strength * strength)
		draw_arc(c, r - 3.0, 0.0, TAU_F, 80, Color(accent, 0.80 * strength), 3.0, true)
		draw_arc(c, radius, 0.0, TAU_F, 96, Color(accent.lightened(0.76), strength), 1.5 + 1.6 * strength, true)

	# 4) 底部小键位胶囊衬底（子 Label 在其上方绘制字样）
	var pr := _pill_rect()
	var chosen_pill := pill_style
	if silenced:
		chosen_pill = pill_silence_style
	elif is_ult:
		chosen_pill = pill_gold_style if is_ready() else pill_style
	elif is_melee:
		chosen_pill = pill_gold_style
	draw_style_box(chosen_pill, pr)
