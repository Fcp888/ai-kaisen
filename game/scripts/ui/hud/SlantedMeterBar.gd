extends ProgressBar
## 轻量斜切能量条（蓝条 / 大招能量条）：与 CombatHealthBar 同倾角平行四边形 + 深墨底槽双层细边 +
## 上半镜面高光；大招能量满（>= 100）时叠加一道锐利金白斜向扫光与满能量金白呼吸细框。

const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const CombatHealthBar = preload("res://scripts/ui/hud/CombatHealthBar.gd")

const SKEW_RATIO := 0.43

var is_right_side: bool = false
var sweep_enabled: bool = false
var anim_time: float = 0.0

func _init_styles(fill_col: Color) -> void:
	HudMeters.init_custom_styles(self, fill_col)

func _ready() -> void:
	set_process(true)

func _process(delta: float) -> void:
	anim_time += delta
	if visible:
		queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 6.0 or h < 4.0:
		return
	var mx := maxf(max_value, 0.001)
	var ratio := clampf(clampf(value, 0.0, mx) / mx, 0.0, 1.0)
	var skew := h * SKEW_RATIO
	var mirror := is_right_side

	# 深墨底槽 + 外黑内暗金双层细边
	draw_colored_polygon(CombatHealthBar._quad(0.0, 0.0, w, h, skew, mirror, 0.0, 1.0), Color(0.012, 0.016, 0.028, 0.96))
	draw_colored_polygon(CombatHealthBar._quad(1.0, 1.0, w - 2.0, h - 2.0, skew * (h - 2.0) / h, mirror, 0.0, 1.0), Color(0.56, 0.44, 0.20, 0.92))
	var inset := 2.0
	var ix := inset
	var iy := inset
	var iw := w - inset * 2.0
	var ih := h - inset * 2.0
	if iw < 2.0 or ih < 1.0:
		return
	var iskew := skew * ih / h
	draw_colored_polygon(CombatHealthBar._quad(ix, iy, iw, ih, iskew, mirror, 0.0, 1.0), Color(0.035, 0.045, 0.072, 0.98))

	if ratio > 0.0008:
		var fill_sb := get_theme_stylebox("fill") as StyleBoxFlat
		var base := fill_sb.bg_color if fill_sb != null else Color(0.4, 0.8, 1.0)
		var low_col := base.darkened(0.18)
		low_col.a = 1.0
		draw_colored_polygon(CombatHealthBar._quad(ix, iy, iw, ih, iskew, mirror, 0.0, ratio), low_col)
		var hi_col := base.lightened(0.38)
		hi_col.a = 0.9
		draw_colored_polygon(CombatHealthBar._band_quad(ix, iy, iw, ih, iskew, mirror, 0.0, 0.44, 0.0, ratio), hi_col)
		var et := CombatHealthBar._quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 0.0)
		var eb := CombatHealthBar._quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 1.0)
		draw_line(et, eb, Color(1.0, 1.0, 1.0, 0.66), 1.2, true)

		# 大招能量满（>= 100）：锐利金白斜向扫光
		if sweep_enabled and value >= 100.0:
			var cycle := fposmod(anim_time * 0.85, 1.0)
			var band := 0.20
			var pos := lerpf(-band, 1.0, cycle)
			var a := clampf(pos, 0.0, ratio)
			var b := clampf(pos + band, 0.0, ratio)
			if b > a + 0.002:
				draw_colored_polygon(CombatHealthBar._quad(ix, iy, iw, ih, iskew, mirror, a, b), Color(1.0, 0.96, 0.80, 0.72))
				var st := CombatHealthBar._quad_pt(ix, iy, iw, ih, iskew, mirror, b, 0.0)
				var sb := CombatHealthBar._quad_pt(ix, iy, iw, ih, iskew, mirror, b, 1.0)
				draw_line(st, sb, Color(1.0, 1.0, 0.92, 0.90), 1.4, true)
			var pulse := 0.55 + 0.45 * sin(anim_time * 6.0)
			draw_polyline(CombatHealthBar._closed_poly(CombatHealthBar._quad(-0.8, -0.8, w + 1.6, h + 1.6, skew * (h + 1.6) / h, mirror, 0.0, 1.0)), Color(1.0, 0.93, 0.66, 0.35 + 0.45 * pulse), 1.2, true)
