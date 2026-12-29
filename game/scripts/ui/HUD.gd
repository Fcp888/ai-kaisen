extends CanvasLayer
class_name HUD
## 动漫格斗风 HUD（专业打磨版）：双血条（延迟残影掉血）/蓝条/大招能量/双手人体工学键位徽章/
## 技能CD/准星/连击/状态警示/局域网Ping/结算弹窗/领域对顶拉锯条/领域状态徽章/低光污染全屏氛围暗角/
## 圆形战术雷达小地图（超大场 4.5× / 4P 混战 / 2v2 自动显示）

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HistoryStore = preload("res://scripts/autoload/MatchHistory.gd")

signal rematch_requested()
signal return_lobby_requested()
signal rematch_pressed()
signal menu_pressed()
signal settings_requested()
signal training_toggle_changed(option_key: String, value: Variant)
signal training_reset_pos_requested()
signal touch_move_changed(vec: Vector2)
signal touch_action_triggered(action: String)
signal touch_camera_dragged(delta: Vector2)

var _combat: Control
var _safe_root: Control
var _fan_layer: Control
var _modal_root: Control
var touch_controls: MobileTouchControls = null
var _touch_mode_enabled: bool = false
var _event_feed: Control
var _event_rows: Array[Label] = []
var _event_times: Array[int] = []
var _stage_intro: Label
var _ko_fade: Tween
var _cutin_fade: Tween
var _cutin_dimmed := false
var _modal_blocked := false
var _pip_alpha := 1.0
var _cinematic := false
var _wins := Vector2i.ZERO
var _goal := 1
var _pop := Vector2.ZERO
const TRAINING_SPOTS := ["中场", "边墙", "高台"]
var _spot_button: Button
var _spot_index := 0
var _meter: TrainingMeter
var _lab: PanelContainer
var _lab_body: VBoxContainer = null
var _lab_toggle_btn: Button = null
var _training_reset_btn: Button = null
var _frame_adv_label: Label = null
var last_frame_advantage: int = 0
var _previous_p2_stun: float = 0.0
var _lab_collapsed: bool = false
var _lab_values: Array[Label] = []
var _training_peak_dps: float = 0.0
var _dps_heading: Label
var _dummy_mode := 0
const DUMMY_NAMES := ["站立", "闪避", "切磋"]
const VICTORY_QUOTES := {
	"whale": ["想了三步，只用了一步。", "这招省了不少算力。", "推到最后，还是直拳。"],
	"claude": ["恕我直言，起手太明显了。", "我再核对了一遍，确实能打断。", "多谢。最后一拳我就不改了。"],
	"chatgpt": ["简短版：你又往左闪了。", "要我把这套连招拆开讲吗？", "你上次也这么起手，我记得。"],
	"gemini": ["听见脚步，我就知道你要跳。", "画面没看清，声音够了。", "换个角度，破绽就明显了。"],
}
const PING_COLOR := Color(0.65, 0.92, 1.0)
const SETTINGS_TEXT_PC := "⚙ 设置 [Esc]"
const SETTINGS_TEXT_TOUCH := "⚙ 设置"
const HELP_TEXT_PC := "? [F1]"
const HELP_TEXT_TOUCH := "? 技能"
const RESULT_RANK_STYLES := {
	"S+": {"color": Color("#FFD15C"), "epithet": "绝世压制"},
	"S": {"color": Color("#F2A93B"), "epithet": "酣畅制胜"},
	"A": {"color": Color("#4FE6F2"), "epithet": "稳健交锋"},
	"B": {"color": Color("#A7C4E4"), "epithet": "再接再厉"},
}

var settings_btn: Button
var _help_btn: Button = null
var _touch_mute_btn: Button = null
var _last_bgm_muted: bool = false
var _help_card: PanelContainer
var _tip_card: PanelContainer
var _tip_title: Label
var _tip_body: Label
var _help_keys: Label
var _skill_rows := {}
var _hover_slot := ""
const COMBO_RANK_COLORS := {
	"B": Color("#38BDF8"), "A": Color("#2ED5A8"),
	"S": Color("#FBBF24"), "SS": Color("#FB7185"),
}
var _combo_tween: Tween
var _combo_dmg_tween: Tween = null
var _combo_damage: float = 0.0
var _combo_damage_base: float = 0.0
var _combo_dmg_count: int = 0
var _combo_dmg_prop_count: int = 0
var _combo_dmg_bounce_count: int = 0
var _combo_rank: Label
var _edges: Control
var _urgency := 0.0
const HIT_DIRECTION_MAX := 4
const HIT_DIRECTION_DURATION := 0.48
var _hit_directions: Array[Dictionary] = []

const ALLY_COLOR := Color("#45d6ff")
const ENEMY_COLOR := Color("#ff697b")
const SLOT_COLORS := [Color("#66c9f3"), Color("#f78b78"), Color("#bb9af5"), Color("#6cd5ad")]
const LOCK_COLOR := Color("#ffda78")

## 格斗血条（对标《街霸 6》《火影究极风暴》《异人之下》）：继承 ProgressBar 以 100% 兼容
## value / max_value / get_theme_stylebox("fill") 与外部脚本。原生 background / fill StyleBox 不参与绘制
## （fill 仍保留 StyleBoxFlat 存主色，_bind_top_bar 改 fill.bg_color 后 _draw() 自动读取）。
## _draw() 精确绘制：锐利斜切平行四边形血槽 + 深墨底槽双层金属描边（外黑内暗金，无外发光）+
## 每 10% 极细刻度 + 三层延迟残影（0.10s 亮白冲击闪 → 0.28s 悬停 → 平滑追赶，琥珀金/亮橙白）+
## 立体双层主血条（镜面高光带 + 深质感主色，<50% 暖金过渡，<28% 濒死猩红脉冲与呼吸红线）+
## 青白护盾细框 + 黑描边实时血量数字 + 濒死满能量外端「反杀领域!」闪烁徽标 + 受击 UI 微震。
class CombatHealthBar:
	extends ProgressBar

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

	func _init_styles(fill_col: Color) -> void:
		show_percentage = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = false
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		bg.draw_center = false
		bg.set_corner_radius_all(0)
		bg.set_border_width_all(0)
		var fg := StyleBoxFlat.new()
		# 主色存于 fill.bg_color：_bind_top_bar 改色后 _draw() 自动读取；draw_center=false 让原生条不绘制
		fg.bg_color = fill_col
		fg.draw_center = false
		fg.set_corner_radius_all(0)
		fg.set_border_width_all(0)
		add_theme_stylebox_override("background", bg)
		add_theme_stylebox_override("fill", fg)

	func _ready() -> void:
		set_process(true)

	func reset_state() -> void:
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
		queue_redraw()

	func _process(delta: float) -> void:
		anim_time += delta
		var cur := value
		var mx := maxf(max_value, 0.001)
		if _last_max < 0.0:
			_last_max = max_value
		if max_value != _last_max:
			_last_max = max_value
			if ghost_value > mx:
				ghost_value = mx
		if _last_value < 0.0:
			_last_value = cur
			ghost_value = cur
		if cur < _last_value - 0.001:
			# 受击：0.10s 亮白冲击闪 + 0.28s 悬停保持，之后才平滑追赶
			ghost_value = maxf(ghost_value, _last_value)
			burst_damage = maxf(burst_damage, ghost_value - cur)
			burst_display_left = BURST_DISPLAY_TIME
			hit_flash = HIT_FLASH_TIME
			_hang_left = HIT_FLASH_TIME + HANG_TIME
			if AudioManager.camera_shake_enabled:
				_shake_left = SHAKE_TIME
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
		_last_value = cur

		heal_flash = maxf(0.0, heal_flash - delta)
		if hit_flash > 0.0:
			hit_flash = maxf(0.0, hit_flash - delta)
		if _hang_left > 0.0:
			_hang_left = maxf(0.0, _hang_left - delta)
		elif ghost_value > cur + 0.01:
			ghost_value = move_toward(ghost_value, cur, maxf(mx * 1.25, 30.0) * delta)
		if ghost_value < cur:
			ghost_value = cur
		if ghost_value > cur + 1.0:
			burst_display_left = maxf(burst_display_left, 0.25)
		else:
			burst_display_left = maxf(0.0, burst_display_left - delta)
			if burst_display_left <= 0.0:
				burst_damage = 0.0

		if _shake_left > 0.0:
			_shake_left = maxf(0.0, _shake_left - delta)
			var decay := _shake_left / SHAKE_TIME
			shake_offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * SHAKE_AMP * decay
		elif shake_offset != Vector2.ZERO:
			shake_offset = Vector2.ZERO

		if max_value > 0.01:
			var txt := "%d / %d" % [roundi(maxf(cur, 0.0)), roundi(max_value)]
			if txt != display_text:
				display_text = txt
		elif not display_text.is_empty():
			display_text = ""

		if visible:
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

		# 1) 深墨底槽 + 双层金属描边（外黑内暗金，无糊眼外发光）
		draw_colored_polygon(_quad(0.0, 0.0, w, h, skew, mirror, 0.0, 1.0), Color(0.012, 0.016, 0.028, 0.97))
		draw_colored_polygon(_quad(1.4, 1.4, w - 2.8, h - 2.8, skew * (h - 2.8) / h, mirror, 0.0, 1.0), Color(0.62, 0.49, 0.22, 0.96))
		var inset := 2.8
		var tx := inset
		var ty := inset
		var tw := w - inset * 2.0
		var th := h - inset * 2.0
		if tw < 4.0 or th < 2.0:
			draw_set_transform(Vector2.ZERO)
			return
		var tskew := skew * th / h
		draw_colored_polygon(_quad(tx, ty, tw, th, tskew, mirror, 0.0, 1.0), Color(0.040, 0.050, 0.078, 0.98))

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
		var near_death := ratio < NEAR_DEATH_RATIO
		var pulse := 0.5 + 0.5 * sin(anim_time * 9.0)
		if near_death:
			base = base.lerp(Color(1.0, 0.14, 0.18, 1.0), 0.35 + 0.45 * pulse)
		if ratio > 0.0008:
			var low_col := base.darkened(0.16)
			low_col.a = 1.0
			draw_colored_polygon(_quad(ix, iy, iw, ih, iskew, mirror, 0.0, ratio), low_col)
			var hi_col := base.lightened(0.42)
			hi_col.a = 0.88
			draw_colored_polygon(_band_quad(ix, iy, iw, ih, iskew, mirror, 0.0, 0.42, 0.0, ratio), hi_col)
			# 顶端 1px 镜面亮线 + 当前血量前缘锋利亮线
			var t0 := _quad_pt(ix, iy, iw, ih, iskew, mirror, 0.0, 0.06)
			var t1 := _quad_pt(ix, iy, iw, ih, iskew, mirror, ratio, 0.06)
			draw_line(t0, t1, Color(1.0, 1.0, 1.0, 0.34), 1.0, true)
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

		# 上沿菱标对齐 30% 刻度，两端短刻线沿斜切边向内收。
		if w >= skew + 24.0:
			var pip_x := _quad_pt(ix, iy, iw, ih, iskew, mirror, 0.30, 0.0).x
			draw_colored_polygon(PackedVector2Array([
				Vector2(pip_x, 0.5), Vector2(pip_x + 3.5, 4.0),
				Vector2(pip_x, 7.5), Vector2(pip_x - 3.5, 4.0),
			]), Color(1.0, 0.79, 0.35))
			var tick := Color(0.54, 0.39, 0.16, 0.95)
			for end_index in range(2):
				var corner := _quad_pt(ix, iy, iw, ih, iskew, mirror, float(end_index), 0.0)
				var inward := 1.0 if (end_index == 0) != mirror else -1.0
				draw_line(corner, corner + Vector2(5.0 * inward, 0.0), tick, 1.0)

		# 6) 血槽内侧实时血量数字（黑描边清晰可读，靠内侧端）
		if not display_text.is_empty():
			var font := get_theme_default_font()
			var fs := 13
			var baseline := h * 0.5 + fs * 0.36
			var text_w := maxf(w - skew - 32.0, 20.0)
			var outline := Color(0.015, 0.02, 0.035, 0.95)
			var tcol := Color(0.97, 0.99, 1.0, 0.96)
			if near_death:
				tcol = tcol.lerp(Color(1.0, 0.82, 0.78, 1.0), 0.5 + 0.5 * pulse)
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
			var font2 := get_theme_default_font()
			var fs2 := 11
			var base_y := by + bh * 0.5 + fs2 * 0.36
			draw_string_outline(font2, Vector2(bx, base_y), "反杀领域!", HORIZONTAL_ALIGNMENT_CENTER, bw, fs2, 3, Color(0.02, 0.01, 0.02, 0.95))
			draw_string(font2, Vector2(bx, base_y), "反杀领域!", HORIZONTAL_ALIGNMENT_CENTER, bw, fs2, Color(1.0, 0.94, 0.72, blink))
		elif burst_damage >= 5.0 and burst_display_left > 0.0:
			var tag_font := get_theme_default_font()
			var tag := "-%d" % roundi(burst_damage)
			var tag_size := tag_font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var hp_width := tag_font.get_string_size(display_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
			# 两端边距 12 + 16，数字之间预留 12px 给描边和间隔。
			if tag_size.x + hp_width + 40.0 <= w and tag_size.y + 6.0 <= h:
				var alpha := smoothstep(0.0, 0.20, burst_display_left)
				var tag_x := w - 12.0 - tag_size.x if mirror else 12.0
				var pos := Vector2(tag_x, floorf((h - tag_size.y) * 0.5) + tag_font.get_ascent(12))
				draw_string_outline(tag_font, pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, 3, Color(0.0, 0.0, 0.0, alpha))
				draw_string(tag_font, pos, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.78, 0.29, alpha))

		draw_set_transform(Vector2.ZERO)

## 轻量斜切能量条（蓝条 / 大招能量条）：与 CombatHealthBar 同倾角平行四边形 + 深墨底槽双层细边 +
## 上半镜面高光；大招能量满（>= 100）时叠加一道锐利金白斜向扫光与满能量金白呼吸细框。
class SlantedMeterBar:
	extends ProgressBar

	const SKEW_RATIO := 0.43

	var is_right_side: bool = false
	var sweep_enabled: bool = false
	var anim_time: float = 0.0

	func _init_styles(fill_col: Color) -> void:
		show_percentage = false
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = false
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		bg.draw_center = false
		bg.set_corner_radius_all(0)
		bg.set_border_width_all(0)
		var fg := StyleBoxFlat.new()
		fg.bg_color = fill_col
		fg.draw_center = false
		fg.set_corner_radius_all(0)
		fg.set_border_width_all(0)
		add_theme_stylebox_override("background", bg)
		add_theme_stylebox_override("fill", fg)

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

class OverheadPlate:
	extends Control

	const PLATE_SIZE := Vector2(82, 20)
	const BAR_X := 2.0
	const BAR_Y := 14.0
	const BAR_W := 78.0
	const BAR_H := 4.0
	const GHOST_HANG := 0.25

	var fighter: FighterController
	var caption: String
	var accent: Color
	var health_px := -1
	var ghost_px := -1
	var ghost_value: float = -1.0
	var status_badge: String = ""

	var _last_hp: float = -1.0
	var _ghost_delay: float = 0.0

	func _init(f: FighterController, title: String, color: Color) -> void:
		fighter = f
		caption = title
		accent = color
		size = PLATE_SIZE
		custom_minimum_size = PLATE_SIZE
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_sync_state(0.0)
		hide()

	func _process(delta: float) -> void:
		_sync_state(delta)
		if visible:
			queue_redraw()

	func _badge_char() -> String:
		if fighter == null or not is_instance_valid(fighter):
			return ""
		if fighter.silence_timer > 0.0:
			return "封"
		if fighter.overload_timer > 0.0:
			return "载"
		return ""

	func _sync_state(delta: float) -> void:
		if fighter == null or not is_instance_valid(fighter):
			return
		var mx := HUD._meter_max(fighter.max_hp)
		var hp := HUD._meter_value(fighter.hp, fighter.max_hp)
		if _last_hp < 0.0 or ghost_value < 0.0:
			_last_hp = hp
			ghost_value = hp
			_ghost_delay = 0.0
		elif hp < _last_hp - 0.001:
			# 受击：白色残影保留旧血量并重新悬停约 0.25s，连击掉血区间持续叠加一目了然
			ghost_value = maxf(ghost_value, _last_hp)
			_ghost_delay = GHOST_HANG
			_last_hp = hp
		elif hp > _last_hp + 0.001:
			# 回血 / 新回合重置：残影立即追上，无残影
			ghost_value = hp
			_ghost_delay = 0.0
			_last_hp = hp
		if _ghost_delay > 0.0:
			_ghost_delay = maxf(0.0, _ghost_delay - delta)
		if _ghost_delay <= 0.0 and ghost_value > hp + 0.01:
			ghost_value = move_toward(ghost_value, hp, maxf(mx * 1.6, 40.0) * delta)
		ghost_value = clampf(maxf(ghost_value, hp), 0.0, mx)

		health_px = roundi(BAR_W * clampf(hp / mx, 0.0, 1.0))
		ghost_px = roundi(BAR_W * clampf(ghost_value / mx, 0.0, 1.0))
		status_badge = _badge_char()

	func update_health() -> void:
		_sync_state(0.0)
		queue_redraw()

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w < 8.0 or h < 8.0:
			return
		var font := get_theme_default_font()
		status_badge = _badge_char()

		# 1) 深墨底槽 + 暗金 1px 细描边（对齐 CombatHealthBar 视觉语言，无外发光）
		draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.012, 0.016, 0.028, 0.92))
		draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), Color(0.62, 0.49, 0.22, 0.90), false, 1.0)
		draw_rect(Rect2(1.5, 2.0, 2.0, 9.5), accent.darkened(0.08))

		# 2) 右侧极简 1 字状态徽标（封=silence / 载=overload）
		var badge_reserve := 0.0
		if status_badge != "":
			badge_reserve = 15.0
			var bx := w - 15.5
			var by := 1.5
			var bw := 13.0
			var bh := 11.0
			var b_bg := Color(0.20, 0.08, 0.30, 0.97)
			var b_bd := Color(0.78, 0.56, 1.0, 0.95)
			var b_fg := Color(0.95, 0.88, 1.0, 1.0)
			if status_badge == "载":
				b_bg = Color(0.27, 0.10, 0.03, 0.97)
				b_bd = Color(1.0, 0.66, 0.26, 0.95)
				b_fg = Color(1.0, 0.90, 0.68, 1.0)
			draw_rect(Rect2(bx, by, bw, bh), b_bg)
			draw_rect(Rect2(bx, by, bw, bh), b_bd, false, 1.0)
			var b_base := by + (bh - font.get_height(10)) * 0.5 + font.get_ascent(10)
			draw_string(font, Vector2(bx, b_base), status_badge, HORIZONTAL_ALIGNMENT_CENTER, bw, 10, b_fg)

		# 3) 名字（紧凑黑描边，避开右侧徽标）
		var cap_w := w - 8.0 - badge_reserve
		draw_string_outline(font, Vector2(4.0, 10.6), caption, HORIZONTAL_ALIGNMENT_CENTER, cap_w, 10, 3, Color(0.01, 0.015, 0.03, 0.95))
		draw_string(font, Vector2(4.0, 10.6), caption, HORIZONTAL_ALIGNMENT_CENTER, cap_w, 10, accent.lightened(0.55))

		# 4) 底部血条：深墨槽 + 延迟白色掉血残影 + 双层高光主血条
		var mx := 1.0
		var cur_ratio := 0.0
		if fighter != null and is_instance_valid(fighter):
			mx = HUD._meter_max(fighter.max_hp)
			cur_ratio = HUD._meter_value(fighter.hp, fighter.max_hp) / mx
		var cur_w := BAR_W * cur_ratio
		var ghost_w := maxf(cur_w, BAR_W * clampf(maxf(ghost_value, 0.0) / mx, 0.0, 1.0))
		draw_rect(Rect2(BAR_X, BAR_Y, BAR_W, BAR_H), Color(0.035, 0.045, 0.072, 0.98))
		if ghost_w > cur_w + 0.05:
			draw_rect(Rect2(BAR_X, BAR_Y, ghost_w, BAR_H), Color(1.0, 1.0, 1.0, 0.96))
		if cur_w > 0.05:
			draw_rect(Rect2(BAR_X, BAR_Y, cur_w, BAR_H), accent.darkened(0.14))
			draw_rect(Rect2(BAR_X, BAR_Y, cur_w, 1.6), accent.lightened(0.42))

class DomainClashBar:
	extends Control

	var balance_value: float = 0.0
	var left_color: Color = Color(0.14, 0.56, 1.0)
	var right_color: Color = Color(0.28, 0.84, 1.0)
	var title_label: Label = null
	var left_label: Label = null
	var right_label: Label = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

		left_label = Label.new()
		left_label.set_anchors_preset(Control.PRESET_TOP_LEFT)
		left_label.offset_left = 10.0; left_label.offset_right = 196.0
		left_label.clip_text = true
		left_label.offset_top = 1.0; left_label.offset_bottom = 20.0
		left_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		left_label.add_theme_font_size_override("font_size", 13)
		left_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
		left_label.add_theme_constant_override("outline_size", 3)
		add_child(left_label)

		right_label = Label.new()
		right_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		right_label.offset_left = -196.0; right_label.offset_right = -10.0
		right_label.clip_text = true
		right_label.offset_top = 1.0; right_label.offset_bottom = 20.0
		right_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		right_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		right_label.add_theme_font_size_override("font_size", 13)
		right_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
		right_label.add_theme_constant_override("outline_size", 3)
		add_child(right_label)

		title_label = Label.new()
		title_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
		title_label.offset_left = -116.0; title_label.offset_right = 116.0
		title_label.offset_top = 0.0; title_label.offset_bottom = 20.0
		title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_label.add_theme_font_size_override("font_size", 14)
		title_label.add_theme_color_override("font_color", Color(1.0, 0.88, 0.56))
		title_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
		title_label.add_theme_constant_override("outline_size", 3)
		add_child(title_label)

	func set_state(p1_txt: String, p2_txt: String, p1_col: Color, p2_col: Color, new_balance: float, time_left: float) -> void:
		balance_value = clampf(new_balance, -1.0, 1.0) if is_finite(new_balance) else 0.0
		left_color = p1_col
		right_color = p2_col
		left_label.text = p1_txt
		right_label.text = p2_txt
		left_label.add_theme_color_override("font_color", left_color.lightened(0.32))
		right_label.add_theme_color_override("font_color", right_color.lightened(0.32))
		var shares := get_share_percentages()
		title_label.text = "%d%%  ·  %.1fs  ·  %d%%" % [shares.x, maxf(time_left, 0.0) if is_finite(time_left) else 0.0, shares.y]
		queue_redraw()

	func get_share_percentages() -> Vector2i:
		var p1_pct := clampi(roundi((0.5 + balance_value * 0.5) * 100.0), 0, 100)
		var p2_pct := 100 - p1_pct
		return Vector2i(p1_pct, p2_pct)

	func _draw() -> void:
		var w: float = size.x
		var h: float = size.y
		if w <= 2.0 or h <= 2.0:
			return

		# 暗墨底 + 细金框，纯色硬边填充，无阴影与 Glow
		var gold_frame := Color(0.88, 0.73, 0.34, 0.96)
		draw_rect(Rect2(0.0, 0.0, w, h), Color(0.022, 0.030, 0.052, 0.95), true)
		draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), gold_frame, false, 1.0, false)

		var track := Rect2(10.0, 23.0, w - 20.0, h - 28.0)
		draw_rect(track.grow(1.0), Color(0.55, 0.44, 0.20, 0.95), true)
		draw_rect(track, Color(0.04, 0.05, 0.08, 1.0), true)

		# balance=+1 时 P1 满条；balance=-1 时 P2 满条；0 为五五开
		var p1_ratio: float = (balance_value + 1.0) * 0.5
		var p1_w: float = track.size.x * p1_ratio
		if p1_w > 0.0:
			draw_rect(Rect2(track.position.x, track.position.y, p1_w, track.size.y), left_color, true)
		if track.size.x - p1_w > 0.0:
			draw_rect(Rect2(track.position.x + p1_w, track.position.y, track.size.x - p1_w, track.size.y), right_color, true)

		# 50% 中线刻度（暗金细线）与锋利的白色对撞刻线指针
		var mid_x: float = track.position.x + track.size.x * 0.5
		draw_line(Vector2(mid_x, track.position.y), Vector2(mid_x, track.end.y), Color(1.0, 0.88, 0.55, 0.35), 1.0, false)
		var px := roundf(track.position.x + p1_w)
		# 金箭头落在领先方色条内，指向推进方向；显示平分时只保留白线。
		var shares := get_share_percentages()
		if shares.x != shares.y:
			var direction := 1.0 if shares.x > shares.y else -1.0
			var tip := Vector2(px - direction * 4.0, track.get_center().y)
			var wing_x := tip.x - direction * 6.0
			var arrow := PackedVector2Array([Vector2(wing_x, tip.y - 5.0), tip, Vector2(wing_x, tip.y + 5.0)])
			draw_polyline(arrow, Color("#17121a"), 5.0, false)
			draw_polyline(arrow, Color("#ffe083"), 3.0, false)
		draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(0.0, 0.0, 0.0, 0.95), 5.0, false)
		draw_line(Vector2(px, track.position.y - 3.0), Vector2(px, track.end.y + 1.0), Color(1.0, 1.0, 1.0, 1.0), 2.0, false)

## 右下角圆形扇形技能盘单元：StyleBoxFlat(999) 圆底 + 抗锯齿 draw_arc 双环/冷却弧/能量弧，纯锐利线条无光晕
class SkillDisc:
	extends Control

	const TAU_F: float = 6.28318530718

	var diameter: float = 68.0
	var slot_id: String = "Q"
	var is_melee: bool = false
	var is_ult: bool = false
	var accent: Color = Color(0.4, 0.85, 1.0)
	var accent2: Color = Color(0.4, 0.85, 1.0)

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
	const READY_DURATION := 0.24
	var ready_left := 0.0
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

		style = StyleBoxFlat.new()
		style.set_corner_radius_all(999)
		style.anti_aliasing = true
		style.set_border_width_all(2)
		style.border_color = accent
		style.bg_color = bg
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
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(999)
		sb.anti_aliasing = true
		sb.set_border_width_all(1)
		sb.bg_color = bg
		sb.border_color = border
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

	func update_cooldown(cd: float, delta: float, allow_flash: bool) -> void:
		if allow_flash and cd_value > 0.0 and cd == 0.0:
			ready_left = READY_DURATION
			pivot_offset = size * 0.5
		elif ready_left > 0.0:
			ready_left = maxf(0.0, ready_left - delta) if allow_flash and cd == 0.0 else 0.0
		else:
			cd_value = cd
			return
		cd_value = cd
		var remaining := ready_left / READY_DURATION
		scale = Vector2.ONE * (1.0 + 0.12 * remaining * remaining)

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
			if ult_full and cd_value <= 0.01:
				mode = "ult_ready"
			elif cd_value > 0.05 and ult_full:
				mode = "cd"
				cd_txt = _cd_text(cd_value)
			else:
				mode = "ult_charge"
				pct_txt = "%d%%" % clampi(int(floor(ult_ratio * 100.0)), 0, 99)
		elif cd_value > 0.05:
			mode = "cd"
			cd_txt = _cd_text(cd_value)

		var flashing := ready_left > 0.0 and mp_enough and not ready_name.is_empty()
		var display_name := ready_name if flashing else skill_name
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
				sub.visible = false
			"cd":
				title.visible = false
				sub.visible = true
				sub.text = cd_txt
				sub.add_theme_font_size_override("font_size", 22)
				sub.add_theme_color_override("font_color", Color(0.94, 0.98, 1.0))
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

		# 2) 主题双环与方位刻度（纯细线抗锯齿圆弧）
		if is_melee:
			var flash := clampf(attack_flash, 0.0, 1.0)
			if flash > 0.01:
				draw_circle(c, r - 2.5, Color(0.14, 0.50, 0.44, 0.62 * flash), true, -1.0, true)
			var gold := Color(0.88, 0.74, 0.36).lerp(Color(1.0, 0.94, 0.62), flash)
			draw_arc(c, r + 2.6, 0.0, TAU_F, 128, Color(gold.r, gold.g, gold.b, 0.94), 2.2, true)
			draw_arc(c, r - 5.5, 0.0, TAU_F, 96, Color(0.88, 0.74, 0.36, 0.48 + 0.36 * flash), 1.2, true)
			for a0 in [-168.0, -78.0, 12.0, 102.0]:
				var start_a := deg_to_rad(float(a0))
				draw_arc(c, r + 2.6, start_a, start_a + deg_to_rad(24.0), 12, Color(1.0, 0.88, 0.48, 0.80), 2.8, true)
			if flash > 0.01:
				draw_arc(c, r + 4.5 + (1.0 - flash) * 9.0, 0.0, TAU_F, 96, Color(1.0, 0.90, 0.52, 0.82 * flash), 2.0, true)
			var pip_y := c.y - r * 0.62
			var lit_n := melee_step if melee_active else 0
			for i in range(4):
				var px := c.x - 15.0 + float(i) * 10.0
				var pts := PackedVector2Array([
					Vector2(px, pip_y - 3.0), Vector2(px + 3.0, pip_y),
					Vector2(px, pip_y + 3.0), Vector2(px - 3.0, pip_y)
				])
				var pcol := Color(1.0, 0.84, 0.36, 0.96) if i < lit_n else Color(0.32, 0.62, 0.60, 0.40)
				draw_colored_polygon(pts, pcol)
		elif is_ult:
			draw_arc(c, r + 2.5, 0.0, TAU_F, 112, Color(0.24, 0.19, 0.08, 0.95), 4.4, true)
			draw_arc(c, r - 5.5, 0.0, TAU_F, 96, Color(0.82, 0.66, 0.30, 0.45), 1.2, true)
		elif slot_id == "E":
			draw_arc(c, r + 2.0, 0.0, TAU_F, 96, Color(0.40, 0.84, 1.0, 0.34), 1.2, true)
			draw_arc(c, r + 2.0, deg_to_rad(-162.0), deg_to_rad(-18.0), 56, accent2, 2.8, true)
			draw_arc(c, r + 2.0, deg_to_rad(18.0), deg_to_rad(162.0), 56, accent, 2.4, true)
		elif slot_id == "R":
			draw_arc(c, r + 2.0, 0.0, TAU_F, 96, Color(0.72, 0.52, 1.0, 0.45), 1.2, true)
			draw_arc(c, r + 2.0, deg_to_rad(-155.0), deg_to_rad(-105.0), 20, accent2, 2.6, true)
			draw_arc(c, r + 2.0, deg_to_rad(-75.0), deg_to_rad(-25.0), 20, accent2, 2.6, true)
			draw_arc(c, r + 2.0, deg_to_rad(25.0), deg_to_rad(155.0), 48, Color(0.74, 0.54, 1.0, 0.88), 2.0, true)
		else:
			draw_arc(c, r + 2.0, 0.0, TAU_F, 96, Color(accent.r, accent.g, accent.b, 0.36), 1.2, true)
			draw_arc(c, r + 2.0, deg_to_rad(-210.0), deg_to_rad(-130.0), 28, accent, 2.4, true)
			draw_arc(c, r + 2.0, deg_to_rad(30.0), deg_to_rad(110.0), 28, accent, 2.4, true)

		if not silenced:
			draw_arc(c, r - 3.5, deg_to_rad(-218.0), deg_to_rad(-142.0), 24, Color(1.0, 1.0, 1.0, 0.12), 1.4, true)

		# 3) 状态遮罩 / 充能弧 / 冷却弧
		if not is_melee:
			if silenced:
				draw_circle(c, r - 1.0, Color(0.44, 0.04, 0.08, 0.82), true, -1.0, true)
				draw_arc(c, r - 3.0, 0.0, TAU_F, 96, Color(1.0, 0.28, 0.30, 0.96), 2.4, true)
				draw_arc(c, r - 8.5, 0.0, TAU_F, 96, Color(1.0, 0.62, 0.52, 0.34), 1.0, true)
			elif is_ult:
				if ult_full and cd_value <= 0.01:
					draw_circle(c, r - 2.0, Color(0.36, 0.25, 0.07, 0.94), true, -1.0, true)
					draw_arc(c, r - 5.5, 0.0, TAU_F, 96, Color(1.0, 0.86, 0.42, 0.75), 1.4, true)
					draw_arc(c, r + 2.5, 0.0, TAU_F, 128, Color(1.0, 0.85, 0.40, 0.98), 3.2, true)
					var pulse := 0.5 - 0.5 * cos(anim_time * TAU_F / 1.6)
					var ring_gold := Color(1.0, 0.79, 0.28, 0.85 - 0.55 * pulse)
					if critical_ult:
						ring_gold = ring_gold.lerp(Color(1.0, 0.15, 0.12, ring_gold.a), 0.65 - 0.4 * pulse)
					draw_arc(c, r + 6.0 + 3.0 * pulse, 0.0, TAU_F, 128, ring_gold, 1.8, true)
					var spin := fposmod(anim_time * 34.0, 360.0)
					for k in range(4):
						var a_start := deg_to_rad(spin + float(k) * 90.0 - 8.0)
						draw_arc(c, r - 1.5, a_start, a_start + deg_to_rad(16.0), 10, Color(1.0, 0.96, 0.80, 0.92), 2.2, true)
				else:
					var ratio := clampf(ult_ratio, 0.0, 1.0)
					draw_circle(c, r - 2.0, Color(0.02, 0.018, 0.03, 0.40 * (1.0 - ratio)), true, -1.0, true)
					draw_arc(c, r + 2.5, 0.0, TAU_F, 112, Color(0.28, 0.22, 0.10, 0.96), 4.2, true)
					if ratio > 0.004:
						var end_a := -PI * 0.5 + TAU_F * ratio
						draw_arc(c, r + 2.5, -PI * 0.5, end_a, maxi(16, int(112.0 * ratio)), Color(1.0, 0.80, 0.32, 0.98), 4.0, true)
						var tip := c + Vector2(cos(end_a), sin(end_a)) * (r + 2.5)
						draw_circle(tip, 2.2, Color(1.0, 0.95, 0.76, 1.0), true, -1.0, true)
					if cd_value > 0.05:
						var fcdr := clampf(cd_value / maxf(cd_total, 0.1), 0.0, 1.0)
						draw_arc(c, r - 5.5, -PI * 0.5, -PI * 0.5 + TAU_F * fcdr, maxi(12, int(72.0 * fcdr)), Color(0.45, 0.80, 1.0, 0.70), 1.8, true)
			elif cd_value > 0.05:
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
				draw_arc(c, r - 4.5, -PI * 0.5, -PI * 0.5 + TAU_F * maxf(cdr, 0.02), maxi(12, int(84.0 * maxf(cdr, 0.05))), accent.lightened(0.22), 3.0, true)
				draw_arc(c, r + 1.5, 0.0, TAU_F, 96, Color(accent.r, accent.g, accent.b, 0.42), 1.2, true)
			elif not mp_enough:
				draw_circle(c, r - 2.0, Color(0.03, 0.06, 0.11, 0.34), true, -1.0, true)

		if ready_left > 0.0:
			var strength := ready_left / READY_DURATION
			var ring := accent.lerp(Color.WHITE, 0.75)
			ring.a = strength
			draw_arc(c, r + 4.0 + 8.0 * (1.0 - strength), 0.0, TAU_F, 96, ring, 2.8, true)

		# 4) 底部小键位胶囊衬底（子 Label 在其上方绘制字样）
		var pr := _pill_rect()
		var chosen_pill := pill_style
		if silenced:
			chosen_pill = pill_silence_style
		elif is_ult:
			chosen_pill = pill_gold_style if (ult_full and cd_value <= 0.01) else pill_style
		elif is_melee:
			chosen_pill = pill_gold_style
		draw_style_box(chosen_pill, pr)

## 战后评级大印章（S+ / S / A / B）：锐利切角暗金边框勋章 + 评级色大字 + 评语，
## 随结算卡弹出执行 1.55× → 1.0× 落章弹入动效（纯色硬边，无外发光）。
class RankStamp:
	extends Control

	var rank_key: String = "A"
	var epithet: String = ""
	var accent: Color = Color(0.31, 0.90, 0.95)
	var _row: HBoxContainer = null
	var _pre: Label = null
	var _rank: Label = null
	var _epithet: Label = null

	func _init() -> void:
		name = "ResultRankStamp"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(372, 46)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_row = HBoxContainer.new()
		_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_row.alignment = BoxContainer.ALIGNMENT_CENTER
		_row.add_theme_constant_override("separation", 8)
		add_child(_row)
		_pre = _make_label("评价", 15, Color(0.88, 0.80, 0.62), 3)
		_row.add_child(_pre)
		_rank = _make_label("A", 31, accent, 5)
		_row.add_child(_rank)
		_epithet = _make_label("· 稳健交锋", 16, Color(0.95, 0.92, 0.84), 3)
		_row.add_child(_epithet)
		resized.connect(_layout_row)
		_layout_row()

	## 手动将文字行按真实最小高度居中到勋章几何中心（避免大行高字体把评级字顶出勋章外框）
	func _layout_row() -> void:
		if _row == null:
			return
		var row_w := maxf(size.x - 68.0, 0.0)
		var row_h := _row.get_combined_minimum_size().y
		_row.size = Vector2(row_w, row_h)
		_row.position = Vector2(34.0, (size.y - row_h) * 0.5)

	func _make_label(txt: String, fs: int, col: Color, outline: int) -> Label:
		var lb := Label.new()
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		lb.text = txt
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		# 本作默认中文字体行高约为字号 3 倍：纵向改为按最小高度收缩居中，避免大号评级字被行高顶出勋章
		lb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		lb.add_theme_font_size_override("font_size", fs)
		lb.add_theme_color_override("font_color", col)
		lb.add_theme_color_override("font_outline_color", Color(0.02, 0.015, 0.01, 0.92))
		lb.add_theme_constant_override("outline_size", outline)
		return lb

	func set_rank(key: String, ep: String, col: Color) -> void:
		rank_key = key
		epithet = ep
		accent = col
		if _rank != null:
			_rank.text = key
			_rank.add_theme_color_override("font_color", col)
		if _epithet != null:
			_epithet.text = "· %s" % ep
			_epithet.add_theme_color_override("font_color", col.lerp(Color(1.0, 0.97, 0.90), 0.55))
		queue_redraw()

	func full_text() -> String:
		return "评价 %s · %s" % [rank_key, epithet]

	func _chamfer(inset: float, cut: float) -> PackedVector2Array:
		var x0 := inset
		var y0 := inset
		var x1 := maxf(size.x - inset, x0)
		var y1 := maxf(size.y - inset, y0)
		var c := minf(cut, minf(x1 - x0, y1 - y0) * 0.5)
		return PackedVector2Array([
			Vector2(x0 + c, y0), Vector2(x1 - c, y0), Vector2(x1, y0 + c),
			Vector2(x1, y1 - c), Vector2(x1 - c, y1), Vector2(x0 + c, y1),
			Vector2(x0, y1 - c), Vector2(x0, y0 + c),
		])

	func _closed(pts: PackedVector2Array) -> PackedVector2Array:
		var out := PackedVector2Array(pts)
		if pts.size() > 0:
			out.append(pts[0])
		return out

	func _draw() -> void:
		if size.x < 16.0 or size.y < 10.0:
			return
		var outer := _chamfer(1.2, 11.0)
		var inner := _chamfer(4.6, 8.5)
		# 1) 暗墨底 + 评级色低透明度内衬（纯色硬边，无光晕）
		draw_colored_polygon(outer, Color(0.050, 0.042, 0.030, 0.96))
		draw_colored_polygon(inner, Color(accent.r, accent.g, accent.b, 0.11))
		# 2) 锐利暗金粗边框 + 评级色内发丝线
		draw_polyline(_closed(outer), Color(0.84, 0.68, 0.34, 0.98), 2.2, true)
		draw_polyline(_closed(inner), Color(accent.r, accent.g, accent.b, 0.66), 1.0, true)
		# 3) 左右锐利菱形饰钉 + 内侧暗金分隔短线
		var cy := size.y * 0.5
		for sx_v in [15.0, size.x - 15.0]:
			var sx := float(sx_v)
			var d := 4.2
			var diamond := PackedVector2Array([
				Vector2(sx, cy - d), Vector2(sx + d * 0.72, cy),
				Vector2(sx, cy + d), Vector2(sx - d * 0.72, cy),
			])
			draw_colored_polygon(diamond, accent)
			draw_polyline(_closed(diamond), Color(0.06, 0.045, 0.02, 0.90), 1.0, true)
		draw_line(Vector2(27.0, 5.0), Vector2(27.0, size.y - 5.0), Color(0.84, 0.68, 0.34, 0.36), 1.0, true)
		draw_line(Vector2(size.x - 27.0, 5.0), Vector2(size.x - 27.0, size.y - 5.0), Color(0.84, 0.68, 0.34, 0.36), 1.0, true)

## 圆形战术雷达小地图：124×124 暗蓝半透明毛玻璃圆盘 + 细金边（MOUSE_FILTER_IGNORE）。
## 仅超大场（arena_r > 40m）或 4P / 2v2 多人模式自动显示，提供场地边界、领域占比、晶石与敌我方位的一眼态势。
class MinimapRadar:
	extends Control

	const DIAMETER := 124.0
	const CENTER := Vector2(62.0, 62.0)
	const OUTER_R := 59.5
	const MAP_R := 50.0
	const TAU_F := 6.28318530718
	const PICKUP_COLORS := {
		"hp": Color(0.34, 0.98, 0.58),
		"ult": Color(1.0, 0.86, 0.32),
		"mp": Color(0.26, 0.64, 1.0),
	}
	const LOCAL_COLOR := Color(0.42, 0.98, 1.0)
	const ALLY_COLOR := Color(0.24, 0.94, 0.55)
	const ENEMY_COLOR := Color(1.0, 0.45, 0.42)

	var arena_r: float = GameState.ARENA_RADIUS
	var domain_active: bool = false
	var domain_center: Vector3 = Vector3.ZERO
	var domain_radius: float = 0.0
	var domain_closed: bool = true
	var domain_color: Color = Color(1.0, 0.86, 0.48)
	var fighter_dots: Array[Dictionary] = []
	var pickup_dots: Array[Dictionary] = []
	var anim_time: float = 0.0

	func _init() -> void:
		name = "TacticalMinimap"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(DIAMETER, DIAMETER)
		size = Vector2(DIAMETER, DIAMETER)
		visible = false

	func set_snapshot(p_arena_r: float, p_domain: Dictionary, p_fighters: Array[Dictionary], p_pickups: Array[Dictionary]) -> void:
		arena_r = maxf(p_arena_r, 1.0)
		domain_active = bool(p_domain.get("active", false))
		var c_v: Variant = p_domain.get("center", Vector3.ZERO)
		domain_center = c_v if c_v is Vector3 else Vector3.ZERO
		var r_v: Variant = p_domain.get("radius", 0.0)
		domain_radius = maxf(float(r_v), 0.0) if r_v != null else 0.0
		domain_closed = bool(p_domain.get("closed", true))
		var col_v: Variant = p_domain.get("color", null)
		if col_v is Color and (col_v as Color).a > 0.01 and ((col_v as Color).r + (col_v as Color).g + (col_v as Color).b) > 0.12:
			domain_color = col_v
		else:
			domain_color = Color(1.0, 0.86, 0.48)
		fighter_dots = p_fighters
		pickup_dots = p_pickups
		queue_redraw()

	func clear_snapshot() -> void:
		domain_active = false
		fighter_dots.clear()
		pickup_dots.clear()
		queue_redraw()

	func _map_world(x: float, z: float, limit: float = MAP_R) -> Vector2:
		var off := Vector2(x, z) * (MAP_R / maxf(arena_r, 1.0))
		if limit >= 0.0 and off.length_squared() > limit * limit:
			off = off.normalized() * limit
		return CENTER + off

	func _draw_domain(dc: Vector2, dr: float) -> void:
		var dist := dc.distance_to(CENTER)
		if dist >= MAP_R + dr:
			return
		var pulse := 0.5 + 0.5 * sin(anim_time * 4.0)
		var fill := Color(domain_color, 0.16 if domain_closed else 0.07 + 0.05 * pulse)
		var start := 0.0
		var span := TAU_F
		if dist + dr <= MAP_R:
			draw_circle(dc, dr, fill, true, -1.0, true)
		elif dist + MAP_R <= dr:
			# 领域边界完全在场外，整张地图都在圈内。
			draw_circle(CENTER, MAP_R, fill, true, -1.0, true)
			return
		else:
			# 两圆相交：沿领域弧和场地弧围出交集，仅描领域弧。
			var axis := (CENTER - dc).angle()
			var chord := (dist * dist + dr * dr - MAP_R * MAP_R) / (2.0 * dist)
			var half_arc := acos(clampf(chord / dr, -1.0, 1.0))
			var map_half := acos(clampf((dist - chord) / MAP_R, -1.0, 1.0))
			start = axis - half_arc
			span = 2.0 * half_arc
			var lens := PackedVector2Array()
			var steps := maxi(2, ceili(span * 12.0))
			var map_steps := maxi(2, ceili(map_half * 24.0))
			for i in range(steps):
				lens.append(dc + Vector2.from_angle(start + span * i / steps) * dr)
			for i in range(map_steps):
				lens.append(CENTER + Vector2.from_angle(axis + PI - map_half + 2.0 * map_half * i / map_steps) * MAP_R)
			if half_arc > 0.001 and map_half > 0.001:
				draw_colored_polygon(lens, fill)
		var bright := domain_color.lerp(Color.WHITE, 0.30)
		if domain_closed:
			draw_arc(dc, dr, start, start + span, 76, Color(bright, 0.98), 2.8, true)
		else:
			var count := maxi(1, roundi(span * dr / 7.0))
			var step := span / count
			for i in range(count):
				var a := start + step * i
				draw_arc(dc, dr, a, a + step * 0.62, 6, Color(bright, 0.52 + 0.30 * pulse), 1.6, true)

	func _draw() -> void:
		var c := CENTER
		# 1) 暗蓝半透明毛玻璃圆盘：深色托底 + 半透底盘 + 中心柔光 + 顶部玻璃高光
		draw_circle(c, OUTER_R + 1.8, Color(0.008, 0.014, 0.028, 0.72), true, -1.0, true)
		draw_circle(c, OUTER_R, Color(0.030, 0.054, 0.104, 0.80), true, -1.0, true)
		draw_circle(c + Vector2(0.0, -1.5), OUTER_R - 5.5, Color(0.080, 0.140, 0.240, 0.26), true, -1.0, true)
		draw_arc(c, OUTER_R - 2.6, deg_to_rad(-150.0), deg_to_rad(-54.0), 28, Color(0.72, 0.88, 1.0, 0.16), 2.0, true)

		# 2) 细金边：外圈主线 + 内侧发丝线
		draw_arc(c, OUTER_R, 0.0, TAU_F, 96, Color(0.90, 0.76, 0.38, 0.96), 1.7, true)
		draw_arc(c, OUTER_R - 3.4, 0.0, TAU_F, 96, Color(0.90, 0.76, 0.38, 0.22), 1.0, true)

		# 3) 十字微刻度（淡十字基准线 + 四向十字刻度 + 斜向微刻度）与场地外圈边界
		var cross_col := Color(0.62, 0.80, 1.0, 0.12)
		draw_line(c + Vector2(-MAP_R, 0.0), c + Vector2(MAP_R, 0.0), cross_col, 1.0, true)
		draw_line(c + Vector2(0.0, -MAP_R), c + Vector2(0.0, MAP_R), cross_col, 1.0, true)
		draw_arc(c, MAP_R, 0.0, TAU_F, 72, Color(0.56, 0.78, 1.0, 0.62), 1.3, true)
		for i in range(4):
			var a := float(i) * PI * 0.5 - PI * 0.5
			var dir := Vector2(cos(a), sin(a))
			var tangent := dir.orthogonal()
			draw_line(c + dir * (MAP_R - 3.4), c + dir * (MAP_R + 2.6), Color(0.98, 0.88, 0.58, 0.92), 1.7, true)
			draw_line(c + dir * (MAP_R + 4.1) - tangent * 1.9, c + dir * (MAP_R + 4.1) + tangent * 1.9, Color(0.98, 0.88, 0.58, 0.72), 1.3, true)
		for i in range(4):
			var a2 := float(i) * PI * 0.5 - PI * 0.25
			var d2 := Vector2(cos(a2), sin(a2))
			draw_line(c + d2 * (MAP_R - 1.8), c + d2 * (MAP_R + 1.8), Color(0.72, 0.86, 1.0, 0.34), 1.0, true)
		draw_circle(c, 1.1, Color(0.70, 0.86, 1.0, 0.34), true, -1.0, true)

		# 4) 场心参考圈与领域标记均在角色层下方，偏心领域按真实圆心裁剪。
		if domain_active and domain_radius > 0.0:
			var dc := _map_world(domain_center.x, domain_center.z, -1.0)
			if GameState.is_giant_radius(arena_r):
				draw_arc(c, MAP_R * GameState.DOMAIN_RADIUS_CLOSED / arena_r, 0.0, TAU_F, 64, Color(0.78, 0.88, 1.0, 0.26), 0.8, true)
			_draw_domain(dc, domain_radius * MAP_R / arena_r)
			if GameState.is_giant_radius(arena_r) and dc.distance_to(c) <= MAP_R:
				draw_circle(dc, 2.3, Color(0.02, 0.05, 0.10, 0.88), true, -1.0, true)
				draw_circle(dc, 1.4, Color(1.0, 0.96, 0.78, 0.96), true, -1.0, true)

		# 5) 可拾取晶石：黄(+能量) / 绿(+生命) / 蓝(+法力) 小亮圆点，带轻微呼吸闪烁
		for i in range(pickup_dots.size()):
			var g: Dictionary = pickup_dots[i]
			var gp := _map_world(float(g.get("x", 0.0)), float(g.get("z", 0.0)), MAP_R - 1.2)
			var gk := str(g.get("kind", "mp"))
			var gcol: Color = PICKUP_COLORS.get(gk, PICKUP_COLORS["mp"])
			var tw := 0.5 + 0.5 * sin(anim_time * 4.4 + float(i) * 1.9)
			draw_circle(gp, 3.4 + 0.5 * tw, Color(gcol.r, gcol.g, gcol.b, 0.18 + 0.14 * tw), true, -1.0, true)
			draw_circle(gp, 2.9, Color(0.012, 0.02, 0.04, 0.88), true, -1.0, true)
			draw_circle(gp, 1.95 + 0.2 * tw, gcol, true, -1.0, true)
			draw_circle(gp, 0.75, Color(1.0, 1.0, 1.0, 0.85), true, -1.0, true)

		# 6) 角色点位：敌方珊瑚红 / 友军翠绿圆点，本机玩家最后叠画（亮青圆点 + 朝向小三角 + 定位呼吸环）
		var local_dot: Dictionary = {}
		for d in fighter_dots:
			var kind := int(d.get("kind", 2))
			if kind == 0:
				local_dot = d
				continue
			var p := _map_world(float(d.get("x", 0.0)), float(d.get("z", 0.0)), MAP_R - 1.4)
			var col: Color = ALLY_COLOR if kind == 1 else ENEMY_COLOR
			draw_circle(p, 3.9, Color(0.01, 0.016, 0.03, 0.90), true, -1.0, true)
			draw_circle(p, 2.7, col, true, -1.0, true)
			draw_circle(p + Vector2(-0.6, -0.7), 0.8, Color(1.0, 1.0, 1.0, 0.55), true, -1.0, true)
		if not local_dot.is_empty():
			var pos := Vector2(float(local_dot.get("x", 0.0)), float(local_dot.get("z", 0.0)))
			var lp := _map_world(pos.x, pos.y, MAP_R - 3.2)
			if domain_active and domain_radius > 0.0 and pos.distance_to(Vector2(domain_center.x, domain_center.z)) > domain_radius:
				draw_arc(lp, 7.2, 0.0, TAU_F, 32, Color(1.0, 0.56, 0.16, 0.95), 1.8, true)
			var yaw := float(local_dot.get("yaw", 0.0))
			var fwd := Vector2(-sin(yaw), -cos(yaw))
			var side := Vector2(-fwd.y, fwd.x)
			var pulse := 0.5 + 0.5 * sin(anim_time * 3.6)
			draw_arc(lp, 5.2 + 1.4 * pulse, 0.0, TAU_F, 24, Color(LOCAL_COLOR.r, LOCAL_COLOR.g, LOCAL_COLOR.b, 0.42 - 0.28 * pulse), 1.3, true)
			var tip := lp + fwd * 9.4
			var b1 := lp + fwd * 3.2 + side * 3.3
			var b2 := lp + fwd * 3.2 - side * 3.3
			var o_tip := lp + fwd * 10.9
			var o_b1 := lp + fwd * 2.4 + side * 4.6
			var o_b2 := lp + fwd * 2.4 - side * 4.6
			draw_colored_polygon(PackedVector2Array([o_tip, o_b1, o_b2]), Color(0.01, 0.016, 0.03, 0.92))
			draw_colored_polygon(PackedVector2Array([tip, b1, b2]), LOCAL_COLOR)
			draw_circle(lp, 4.2, Color(0.01, 0.016, 0.03, 0.92), true, -1.0, true)
			draw_circle(lp, 2.9, LOCAL_COLOR, true, -1.0, true)
			draw_circle(lp, 1.2, Color(1.0, 1.0, 1.0, 0.92), true, -1.0, true)

var p1: FighterController = null
var p2: FighterController = null
var all_fighters: Array[FighterController] = []
var _local_fighter: FighterController
var _minimap: MinimapRadar = null
var _minimap_should_show: bool = false
var _plate_layer: Control
var _plates: Array[OverheadPlate] = []
var _stage_caption := ""
var _alive_caption_sig: String = ""
var _alive_counts := Vector3i.ZERO
var _caption_scale := -1
var _caption_lan_active := false
var extra_fighters: Array[FighterController] = []
var extra_cards_box: VBoxContainer = null
var extra_bars: Array[Dictionary] = []
const STAMINA_MINT := Color("#4FE6B0")
const STAMINA_AMBER := Color("#FFD166")
const STAMINA_CORAL := Color("#FF5D6C")
var stamina_bar: ProgressBar = null
var _stamina_fill: StyleBoxFlat

var p1_hp: ProgressBar
var p2_hp: ProgressBar
var p1_hp_ghost: ProgressBar   # P1 延迟残影掉血条（暖黄）
var p2_hp_ghost: ProgressBar   # P2 延迟残影掉血条（白红）
var p1_mp: ProgressBar
var p1_ult: ProgressBar
var p2_ult: ProgressBar
var p1_name: Label
var p2_name: Label
var timer_label: Label
var _spectator_hint: Label = null
var ping_label: Label
var _lan_status := ""
var combo_label: Label
var _combo_dmg_label: Label = null
var banner_label: Label
var banner_timer: float = 0.0
var _banner_tween: Tween
var _result_tween: Tween
var skill_cards: Dictionary = {}
var result_panel: PanelContainer
var result_title: Label
var result_sub: Label
var _result_quote: Label
var _result_mvp: Label
var _result_rank_stamp: RankStamp = null
var _result_rank_tween: Tween = null
var _result_stats: HBoxContainer
var _stat_values: Array[Label] = []
var _rematch: Button
var _peak_combo := 0
var _domain_count := 0
var _domain_fired := false
var _duel_target: FighterController
var _last_hp := 0.0
var _duel_damage := 0.0
var _elapsed := 0.0
var melee_title_label: Label = null
var hint_line1: Label = null
var hint_line2: Label = null
var keybind_panel: KeybindPanel = null
var lock_badge: PanelContainer = null
var lock_badge_label: Label = null
var air_badge: PanelContainer = null
var air_badge_label: Label = null
var air_badge_style: StyleBoxFlat = null
## AirChargeBadge 外框三态：回满清透蓝 / 仅剩空闪柔和青金 / 全部耗尽琥珀警示。
const AIR_BORDER_FULL := Color(0.55, 0.88, 1.0, 0.52)
const AIR_BORDER_DASH_ONLY := Color(0.45, 0.92, 0.80, 0.70)
const AIR_BORDER_EMPTY := Color(1.0, 0.72, 0.28, 0.95)
var keybind_btn: Button = null
var melee_disc: SkillDisc = null
var _hint_bg: PanelContainer = null
var _is_locked_ui: bool = true
var _melee_flash: float = 0.0
var _melee_prev_state: String = ""
var _melee_prev_step: int = 0
var _bound_char_id: String = ""
var _touch_ult_fighter: FighterController = null
var _touch_ult_char_id: String = ""

# 领域对顶拉锯条与当前生效领域徽章
var domain_clash_bar: DomainClashBar = null
var p1_domain_badge: PanelContainer = null
var p2_domain_badge: PanelContainer = null
var p1_status_badge: PanelContainer = null
var p2_status_badge: PanelContainer = null

# 延迟残影血条状态
var p1_ghost_val: float = -1.0
var p2_ghost_val: float = -1.0
var p1_ghost_delay: float = 0.0
var p2_ghost_delay: float = 0.0

const SLOT_ACTIONS := {"Q": "skill_q", "E": "skill_e", "R": "skill_r", "F": "skill_f"}

# 全屏氛围暗角叠加层
var fx_rect: ColorRect = null
var fx_mat: ShaderMaterial = null
var fx_mode: int = 0            # 0=无 1=封禁 2=算力过载 3=大招闪光 4=按量计费 5=合规审查
var fx_intensity: float = 0.0
var fx_time: float = 0.0
var fx_flash_left: float = 0.0  # ult_flash 0.2s 自动衰减

var ui_time: float = 0.0

static func _meter_max(limit: float) -> float:
	return limit if is_finite(limit) and limit > 0.0 else 1.0

static func _meter_value(amount: float, limit: float) -> float:
	if not is_finite(amount) or not is_finite(limit) or limit <= 0.0:
		return 0.0
	return clampf(amount, 0.0, limit)

static func _set_meter(bar: ProgressBar, amount: float, limit: float) -> void:
	bar.max_value = _meter_max(limit)
	bar.value = _meter_value(amount, limit)

func _ready() -> void:
	_build_ui()
	keybind_panel = KeybindPanel.new()
	add_child(keybind_panel)
	keybind_panel.visibility_changed.connect(_refresh_touch_active)
	KeybindManager.bindings_changed.connect(_refresh_keybind_labels)
	_refresh_keybind_labels()
	_apply_safe_area()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	if GameState.has_signal("touch_mode_changed") and not GameState.is_connected("touch_mode_changed", _on_touch_mode_changed):
		GameState.connect("touch_mode_changed", _on_touch_mode_changed)
	# 初始触控模式与 GameState 同步（AUTO 手机自动开 / ALWAYS_ON 强制开 / ALWAYS_OFF 关闭）
	var touch_init := false
	if GameState.has_method("is_touch_controls_active"):
		touch_init = bool(GameState.call("is_touch_controls_active"))
	_apply_touch_mode(touch_init)
	call_deferred("_sync_touch_skill_rects")

# ====================== 手机横屏 SafeArea 安全区 ======================

func _apply_safe_area() -> void:
	if _combat == null or _safe_root == null:
		return
	var insets := _compute_safe_insets()
	_safe_root.offset_left = insets.x
	_safe_root.offset_top = insets.y
	_safe_root.offset_right = -insets.z
	_safe_root.offset_bottom = -insets.w
	_modal_root.offset_left = insets.x
	_modal_root.offset_top = insets.y
	_modal_root.offset_right = -insets.z
	_modal_root.offset_bottom = -insets.w
	_fit_hud_modals()
	_layout_fan()
	call_deferred("_sync_touch_skill_rects")

func _fit_hud_modals() -> void:
	if not is_instance_valid(_modal_root):
		return
	var available := (_modal_root.size - Vector2(16, 16)).max(Vector2.ONE)
	for panel: Control in [_help_card, result_panel]:
		if is_instance_valid(panel) and panel.size.x > 0 and panel.size.y > 0:
			panel.pivot_offset = panel.size * 0.5
			panel.scale = Vector2.ONE * minf(1.0, minf(available.x / panel.size.x, available.y / panel.size.y))

func _layout_fan() -> void:
	if not is_instance_valid(_fan_layer):
		return
	_fan_layer.pivot_offset = _fan_layer.size
	_fan_layer.scale = Vector2.ONE * MobileTouchControls.layout_scale_for(_safe_root.size)

## 使用 DisplayServer.get_display_safe_area() 与 DisplayServer.window_get_size() 换算为逻辑像素内缩
## （left/top/right/bottom）。PC 窗口（无刘海/挖孔/手势条）恒为全 0，零变化；手机横屏下自动安全避让。
func _compute_safe_insets() -> Vector4:
	if not (OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")):
		return Vector4.ZERO
	if get_viewport() != get_tree().root or DisplayServer.get_name() == "headless":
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
	# 物理像素 -> 逻辑像素（canvas_items 拉伸下与 viewport 可见区一致）
	var logical := Vector2(win_size)
	var vp := get_viewport()
	if vp != null:
		var vis := vp.get_visible_rect().size
		if vis.x > 1.0 and vis.y > 1.0:
			logical = vis
	var sx := logical.x / float(win_size.x)
	var sy := logical.y / float(win_size.y)
	var l := clampf(float(left_px) * sx, 0.0, logical.x * 0.2)
	var t := clampf(float(top_px) * sy, 0.0, logical.y * 0.2)
	var r := clampf(float(right_px) * sx, 0.0, logical.x * 0.2)
	var b := clampf(float(bottom_px) * sy, 0.0, logical.y * 0.2)
	return Vector4(l, t, r, b)

func _on_viewport_size_changed() -> void:
	_apply_safe_area()

# ====================== 手机多指触控层（MobileTouchControls） ======================

## 触控模式预览开关（供设置面板 / PC 预览测试直接调用）；与 GameState.touch_mode_changed 等效
func set_touch_controls_preview(enabled: bool) -> void:
	_apply_touch_mode(enabled)

func _on_touch_mode_changed(enabled: Variant = true) -> void:
	_apply_touch_mode(bool(enabled))

func _apply_touch_mode(enabled: bool) -> void:
	_touch_mode_enabled = enabled
	if stamina_bar != null:
		stamina_bar.offset_top = -54.0 if enabled else -36.0
		stamina_bar.offset_bottom = -44.0 if enabled else -28.0
	# 触控模式下隐藏 PC 底部两行键盘提示、键位设置按钮与键盘锁敌徽章，避免与虚拟摇杆/技能盘重叠
	if _hint_bg != null:
		_hint_bg.visible = not enabled
	if keybind_btn != null:
		keybind_btn.visible = not enabled
	if lock_badge != null:
		lock_badge.visible = not enabled
	_apply_touch_top_buttons(enabled)
	_layout_minimap_for_mode()
	_refresh_minimap_visibility()
	_refresh_touch_active()
	if enabled and touch_controls != null:
		call_deferred("_sync_touch_skill_rects")
	# 右上按钮文案 + 右下技能盘微标在 PC 键名 / 手游微标间即时切换
	_refresh_keybind_labels()

## 真手游模式零 PC 键帽穿帮：右上角按钮去掉键盘快捷键后缀并略微加宽/加高最小点击区；退出触控立即还原 PC 文案
func _apply_touch_top_buttons(enabled: bool) -> void:
	_refresh_training_spot_text()
	if _training_reset_btn != null:
		_training_reset_btn.text = "重置站位" if enabled else "重置站位 [F2]"
	if settings_btn != null:
		settings_btn.text = SETTINGS_TEXT_TOUCH if enabled else SETTINGS_TEXT_PC
		settings_btn.custom_minimum_size = Vector2(92, 42) if enabled else Vector2.ZERO
		settings_btn.add_theme_font_size_override("font_size", 16 if enabled else 14)
	if _help_btn != null:
		_help_btn.text = HELP_TEXT_TOUCH if enabled else HELP_TEXT_PC
		_help_btn.custom_minimum_size = Vector2(78, 42) if enabled else Vector2.ZERO
		_help_btn.add_theme_font_size_override("font_size", 16 if enabled else 14)
	if _touch_mute_btn != null:
		_touch_mute_btn.visible = enabled
		_refresh_touch_mute()

func _toggle_touch_mute() -> void:
	AudioManager.set_bgm_muted(not AudioManager.bgm_muted)
	if not AudioManager.sfx_muted:
		AudioManager.play("ui_click")
	_refresh_touch_mute()

func _refresh_touch_mute() -> void:
	_last_bgm_muted = AudioManager.bgm_muted
	_touch_mute_btn.text = "♪ 静" if _last_bgm_muted else "♪ 音"
	var tint := Color("#94A3B8") if _last_bgm_muted else Color("#FFD166")
	for key in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		_touch_mute_btn.add_theme_color_override(key, tint)

## 触控模式技能盘战斗微标：普攻=连击；Q/E/R=蓝耗（如 16蓝）；F=满能可展开 / 充能中 100能
func _touch_disc_text(slot: String, cost: float, disc: SkillDisc = null) -> String:
	if slot == "attack":
		return "连击"
	if slot == "F":
		if is_instance_valid(disc) and disc.ult_full and not disc.silenced and disc.cd_value <= 0.01:
			return "可展开"
		return "100能"
	var c := int(round(cost))
	return ("%d蓝" % c) if c > 0 else "技能"

## 触控模式开启时把圆形战术小地图挪到左上血条下方安全区，避开左下虚拟摇杆
func _layout_minimap_for_mode() -> void:
	if _minimap == null:
		return
	if _touch_mode_enabled:
		_minimap.set_anchors_preset(Control.PRESET_TOP_LEFT)
		_minimap.offset_left = 30.0
		_minimap.offset_right = 30.0 + MinimapRadar.DIAMETER
		_minimap.offset_top = 128.0
		_minimap.offset_bottom = 128.0 + MinimapRadar.DIAMETER
	else:
		_minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		_minimap.offset_left = 36.0
		_minimap.offset_right = 36.0 + MinimapRadar.DIAMETER
		_minimap.offset_top = -120.0 - MinimapRadar.DIAMETER
		_minimap.offset_bottom = -120.0

func set_modal_blocked(blocked: bool) -> void:
	if _modal_blocked == blocked:
		return
	_modal_blocked = blocked
	_refresh_touch_active()

func _touch_blocked() -> bool:
	return _cutin_dimmed or _cinematic or _modal_blocked or (result_panel != null and result_panel.visible) or help_card_visible() or (keybind_panel != null and keybind_panel.visible)

## 统一刷新触控层开关：过场暗场 / 特写 KO / 结算卡 / 帮助卡时强制 reset_touches 并隐藏，防止卡键
func _refresh_touch_active() -> void:
	if not is_instance_valid(touch_controls):
		return
	var modal := help_card_visible() or (is_instance_valid(result_panel) and result_panel.visible)
	_modal_root.mouse_filter = Control.MOUSE_FILTER_STOP if modal else Control.MOUSE_FILTER_IGNORE
	var active := _touch_mode_enabled and not _touch_blocked()
	if not active:
		touch_controls.reset_touches()
	touch_controls.set_controls_active(active)

func _reset_touch_ult_ready() -> void:
	_touch_ult_fighter = null
	_touch_ult_char_id = ""
	if touch_controls != null and is_instance_valid(touch_controls) and touch_controls.has_method("set_ult_ready_state"):
		touch_controls.set_ult_ready_state(false, false)

## 把右下 5 个 SkillDisc 的圆形热区同步给触控层（右手多指直接点按技能轮盘）
func _sync_touch_skill_rects() -> void:
	if touch_controls == null or not is_instance_valid(touch_controls) or not touch_controls.is_inside_tree():
		return
	var discs: Dictionary = {}
	if melee_disc != null and is_instance_valid(melee_disc):
		discs["attack"] = melee_disc
	for slot in ["Q", "E", "R", "F"]:
		if not skill_cards.has(slot):
			continue
		var d: SkillDisc = skill_cards[slot].get("disc") as SkillDisc
		if d != null and is_instance_valid(d):
			discs[str(SLOT_ACTIONS.get(slot, slot))] = d
	_layout_fan()
	var transform := touch_controls.get_global_transform_with_canvas()
	if not transform.is_finite() or is_zero_approx(transform.determinant()):
		touch_controls.set_skill_disc_rects({})
		return
	var inv := transform.affine_inverse()
	var rects: Dictionary = {}
	for action_key in discs:
		var disc: SkillDisc = discs[action_key]
		# 命中范围跟随安全区和扇面缩放，冷却结束的弹跳不改变热区。
		var diameter := disc.diameter * _fan_layer.scale.x
		var center_local: Vector2 = inv * (disc.get_global_transform_with_canvas() * (disc.size * 0.5))
		rects[str(action_key)] = Rect2(center_local - Vector2(diameter, diameter) * 0.5, Vector2(diameter, diameter))
	touch_controls.set_skill_disc_rects(rects)

func _on_touch_move_changed(vec: Vector2) -> void:
	touch_move_changed.emit(vec)

func _on_touch_action_triggered(action: String) -> void:
	touch_action_triggered.emit(action)

func _on_touch_camera_dragged(delta: Vector2) -> void:
	touch_camera_dragged.emit(delta)

func _make_combat_hp(fill_col: Color, right_side: bool) -> CombatHealthBar:
	var bar := CombatHealthBar.new()
	bar.is_right_side = right_side
	bar.custom_minimum_size = Vector2(0, 28)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar._init_styles(fill_col)
	return bar

func _make_slanted_meter(fill_col: Color, right_side: bool, sweep_enabled: bool) -> SlantedMeterBar:
	var bar := SlantedMeterBar.new()
	bar.is_right_side = right_side
	bar.sweep_enabled = sweep_enabled
	# 最小宽度由同列的 FighterHeader 保证，避免 P1 两条副槽在窄屏联机时强占 366px。
	bar.custom_minimum_size = Vector2(0, 13)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.min_value = 0.0
	bar.max_value = 100.0
	bar.value = 100.0
	bar._init_styles(fill_col)
	return bar

func _make_bar(bg_col: Color, fill_col: Color, size: Vector2) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.custom_minimum_size = size
	bar.show_percentage = false
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = bg_col
	sb_bg.set_corner_radius_all(6)
	sb_bg.border_color = Color(1, 1, 1, 0.28)
	sb_bg.set_border_width_all(1)
	var sb_fg := StyleBoxFlat.new()
	sb_fg.bg_color = fill_col
	sb_fg.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("background", sb_bg)
	bar.add_theme_stylebox_override("fill", sb_fg)
	return bar

## 残影条（无主血条边框，置于主血条背后）
func _make_ghost_bar(fill_col: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	var sb_bg := StyleBoxFlat.new()
	sb_bg.bg_color = Color(0, 0, 0, 0)
	sb_bg.set_corner_radius_all(6)
	var sb_fg := StyleBoxFlat.new()
	sb_fg.bg_color = fill_col
	sb_fg.set_corner_radius_all(6)
	bar.add_theme_stylebox_override("background", sb_bg)
	bar.add_theme_stylebox_override("fill", sb_fg)
	return bar

## 将主血条 + 残影条叠放为一个控件（残影在下层）
func _stack_hp_bar(ghost: ProgressBar, main: ProgressBar) -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, 28)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ghost.set_anchors_preset(Control.PRESET_FULL_RECT)
	main.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(ghost)
	wrap.add_child(main)
	return wrap

## 只占血条上方分给文字的空间。按钮仍由外层 HBox 按原来的最小宽度排布。
class FighterHeader extends Container:
	const NAME_GAP := 18.0
	const BADGE_GAP := 6.0
	const NAME_SIZE := 22
	const SMALL_NAME_SIZE := 16
	const DOMAIN_MAX_WIDTH := 176.0
	const STATUS_MAX_WIDTH := 212.0
	var title := Label.new()
	var domain: PanelContainer
	var status: PanelContainer
	var right_side: bool

	func _init(is_right: bool, domain_badge: PanelContainer, status_badge: PanelContainer) -> void:
		right_side = is_right
		domain = domain_badge
		status = status_badge
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		# 留出结界和一项附加状态的宽度，文字本身不能撑大血条。
		custom_minimum_size = Vector2(232, 30)
		title.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title.clip_text = true
		title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if right_side else HORIZONTAL_ALIGNMENT_LEFT
		title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", NAME_SIZE)
		add_child(title)
		add_child(domain)
		add_child(status)
		sort_children.connect(_layout)

	func _width(label: Label, points: int) -> float:
		var font := label.get_theme_font("font")
		if font == null:
			return float(label.text.length() * points)
		return ceilf(font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x) + 4.0

	func _badge_width(badge: PanelContainer, limit: float) -> float:
		if not badge.visible or badge.get_child_count() == 0:
			return 0.0
		var label := badge.get_child(0) as Label
		if label == null:
			return 0.0
		var padding := badge.get_theme_stylebox("panel").get_minimum_size().x
		return minf(limit, _width(label, label.get_theme_font_size("font_size")) + padding)

	# 坐标从两侧各自的外沿向计时器计算。
	func _place(item: Control, x: float, y: float, w: float, h: float) -> void:
		item.size = Vector2(w, h)
		item.position = Vector2(size.x - x - w if right_side else x, floorf(y))

	func _layout() -> void:
		if size.x <= 0.0 or not (is_instance_valid(title) and is_instance_valid(domain) and is_instance_valid(status)):
			return
		var domain_w := _badge_width(domain, DOMAIN_MAX_WIDTH)
		var status_w := _badge_width(status, STATUS_MAX_WIDTH)
		var gap := BADGE_GAP if domain_w > 0.0 and status_w > 0.0 else 0.0
		var badges_w := domain_w + gap + status_w
		var room := size.x - (NAME_GAP + badges_w if badges_w > 0.0 else 0.0)
		var points := NAME_SIZE
		var name_w := minf(224.0, _width(title, points))
		if room < name_w and name_w > 0.0:
			points = clampi(floori(NAME_SIZE * room / name_w), SMALL_NAME_SIZE, NAME_SIZE)
			name_w = _width(title, points)
		var wrap := badges_w > 0.0 and room < name_w
		if wrap:
			points = SMALL_NAME_SIZE
		if title.get_theme_font_size("font_size") != points:
			title.add_theme_font_size_override("font_size", points)
		var domain_h := domain.get_combined_minimum_size().y if domain_w > 0.0 else 0.0
		var status_h := status.get_combined_minimum_size().y if status_w > 0.0 else 0.0
		var name_h := title.get_combined_minimum_size().y
		var badge_h := maxf(domain_h, status_h)
		# 顶栏在安全区内有 20px 上边距。双行最多借用 16px，给高字形回退字体留余量。
		custom_minimum_size.y = maxf(30.0, name_h + 4.0 + badge_h - 16.0 if wrap else name_h)
		var top := size.y - badge_h - 4.0 - name_h if wrap else 0.0
		_place(title, 0.0, top, minf(size.x, name_w), name_h if wrap else size.y)
		# 双徽章放不下时，尝试让其中一个和姓名同排，另一项独占下一行。
		if badges_w > size.x:
			var beside := name_w + NAME_GAP
			if beside + domain_w <= size.x:
				_place(domain, beside, top, domain_w, domain_h)
				_place(status, 0.0, size.y - status_h, status_w, status_h)
				return
			if beside + status_w <= size.x:
				_place(status, beside, top, status_w, status_h)
				_place(domain, 0.0, size.y - domain_h, domain_w, domain_h)
				return
		var x := 0.0 if wrap else name_w + NAME_GAP
		var cy := size.y - badge_h * 0.5 if wrap else size.y * 0.5
		if domain_w > 0.0:
			_place(domain, x, cy - domain_h * 0.5, domain_w, domain_h)
		if status_w > 0.0:
			x += domain_w + gap
			_place(status, x, cy - status_h * 0.5, minf(status_w, size.x - x), status_h)

func _set_header_text(label: Label, value: String) -> void:
	if not is_instance_valid(label) or label.text == value:
		return
	label.text = value
	# clip_text 允许缩窄，文字变化未必会改变最小宽度。
	var header := label.get_parent()
	if header is PanelContainer:
		header = header.get_parent()
	if header is FighterHeader:
		header.queue_sort()

func _make_domain_badge() -> PanelContainer:
	var badge := PanelContainer.new()
	badge.visible = false
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.10, 0.92)
	st.border_color = Color(0.88, 0.73, 0.34, 0.95)
	st.set_border_width_all(1)
	st.set_corner_radius_all(3)
	st.content_margin_left = 6
	st.content_margin_right = 6
	st.content_margin_top = 1
	st.content_margin_bottom = 1
	badge.add_theme_stylebox_override("panel", st)
	var lb := Label.new()
	lb.name = "DomainText"
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.clip_text = true
	lb.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.add_theme_font_size_override("font_size", 13)
	lb.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	lb.add_theme_constant_override("outline_size", 3)
	badge.add_child(lb)
	return badge

func _make_status_badge() -> PanelContainer:
	var badge := _make_domain_badge()
	var label := badge.get_node("DomainText") as Label
	label.name = "StatusText"
	label.add_theme_font_size_override("font_size", 12)
	var style := badge.get_theme_stylebox("panel") as StyleBoxFlat
	style.content_margin_left = 5
	style.content_margin_right = 5
	return badge

func _update_status_badges() -> void:
	_update_status_badge(p1_status_badge, p1)
	_update_status_badge(p2_status_badge, p2)

func _update_status_badge(badge: PanelContainer, fighter: FighterController) -> void:
	if not is_instance_valid(badge):
		return
	if not is_instance_valid(fighter) or fighter.is_dead or fighter.hp <= 0.0:
		badge.hide()
		return
	var silence := fighter.silence_timer > 0.05
	var overload := fighter.overload_timer > 0.05
	var shield := fighter.shield_timer > 0.05
	if not (silence or overload or shield):
		badge.hide()
		return
	var parts := PackedStringArray()
	if silence:
		parts.append("封禁 %.1fs" % fighter.silence_timer)
	if overload:
		parts.append("过载 %.1fs" % fighter.overload_timer)
	if shield:
		parts.append("护盾 %.1fs" % fighter.shield_timer)
	var accent := Color("#8EF5DA")
	if silence:
		accent = Color("#FF697B")
	elif overload:
		accent = Color("#52D6FF")
	var label := badge.get_node_or_null("StatusText") as Label
	if label == null:
		badge.hide()
		return
	_set_header_text(label, " · ".join(parts))
	var style := badge.get_theme_stylebox("panel") as StyleBoxFlat
	if style != null and style.border_color != accent:
		style.border_color = accent
		label.add_theme_color_override("font_color", accent)
	if not badge.visible:
		badge.show()

func set_round_score(p1_w: int, p2_w: int, to_win: int) -> void:
	var next := Vector2i(maxi(0, p1_w), maxi(0, p2_w))
	for side in 2:
		if next[side] != _wins[side] or _goal != to_win:
			_pop[side] = 0.26 if next[side] > _wins[side] else 0.0
	_goal = to_win
	_wins = next
	timer_label.queue_redraw()

func _draw_round_pips() -> void:
	if _goal <= 1 or all_fighters.size() > 2:
		return
	var center := timer_label.size * 0.5
	var step := minf(14.0, (center.x - 45.0) / _goal)
	for side in 2:
		var accent := Color("#59eaff") if side == 0 else Color("#ff8478")
		var pulse := 0.5 + 0.5 * sin(ui_time * 4.0) if _wins[side] == _goal - 1 else 0.0
		for i in _goal:
			var pos := center + Vector2((-1 if side == 0 else 1) * (45.0 + (i + 0.5) * step), 0)
			var radius := step * 0.31
			if i >= _wins[side]:
				timer_label.draw_arc(pos, radius, 0, TAU, 24, Color(accent, (0.44 + pulse * 0.45) * _pip_alpha), 1.4, true)
				continue
			if i == _wins[side] - 1:
				radius *= 1.0 + 0.38 * sin(PI * _pop[side] / 0.26)
			timer_label.draw_circle(pos, radius * (1.55 + pulse * 0.32), Color(accent, (0.18 + pulse * 0.18) * _pip_alpha), true, -1, true)
			timer_label.draw_circle(pos, radius, Color(accent, _pip_alpha), true, -1, true)
			timer_label.draw_circle(pos, radius * 0.72, Color(Color("#ffdb78"), _pip_alpha), true, -1, true)

func set_cutin_dim(active: bool) -> void:
	if _cutin_dimmed == active:
		return
	_cutin_dimmed = active
	_refresh_air_badge_visibility()
	# 切入暗场时收起旧横幅（防领域特写透字）；若暗场中途由 show_banner 触发新 KO 横幅则由 show_banner 点亮，暗场解除时统一恢复。
	if banner_label != null:
		banner_label.visible = not active
	if _event_feed != null:
		_event_feed.visible = not active
	_refresh_minimap_visibility()
	_refresh_touch_active()
	if _cutin_fade:
		_cutin_fade.kill()
	_cutin_fade = create_tween().set_parallel().set_ignore_time_scale(true)
	_cutin_fade.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	var alpha := 0.26 if active else 1.0
	_cutin_fade.tween_method(_set_pip_alpha, _pip_alpha, alpha, 0.16)
	var targets: Array[Control] = [melee_disc, _lab, ping_label]
	for card in skill_cards.values():
		targets.append(card["disc"])
	for target in targets:
		_cutin_fade.tween_property(target, "modulate:a", alpha, 0.16)

func _set_pip_alpha(alpha: float) -> void:
	_pip_alpha = alpha
	timer_label.queue_redraw()

func set_cinematic_ko(active: bool) -> void:
	if _cinematic == active:
		return
	_cinematic = active
	_refresh_air_badge_visibility()
	_refresh_touch_active()
	if _ko_fade:
		_ko_fade.kill()
	_combat.show()
	_ko_fade = create_tween().set_ignore_time_scale(true)
	_ko_fade.tween_property(_combat, "modulate:a", 0.0 if active else 1.0, 0.28).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if active:
		_ko_fade.tween_callback(_combat.hide)

class TrainingMeter extends Control:
	const COUNT := 60
	const DODGE := 5 # 仅用于配色，角色仍导出判定状态 2。
	const INK := [Color("#1e293b"), Color("#22C55E"), Color("#EF4444"),
		Color("#3B82F6"), Color("#F59E0B"), Color("#06B6D4")]
	var history := PackedByteArray()
	var cursor := 0

	func _init() -> void:
		custom_minimum_size = Vector2(440, 18)
		size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		history.resize(COUNT * 2)

	func push(top: int, bottom: int) -> void:
		history[cursor] = clampi(top, 0, INK.size() - 1)
		history[cursor + COUNT] = clampi(bottom, 0, INK.size() - 1)
		cursor = (cursor + 1) % COUNT
		queue_redraw()

	func clear() -> void:
		history.fill(0)
		cursor = 0
		queue_redraw()

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#060a12"))
		var step := (size.x - 2.0) / COUNT
		for i in COUNT:
			var idx := (cursor + i) % COUNT
			var x := 1 + roundi(i * step)
			var width := roundi((i + 1) * step) - x
			draw_rect(Rect2(x, 1, width, 7), INK[history[idx]])
			draw_rect(Rect2(x, 10, width, 7), INK[history[idx + COUNT]])
			if i > 0 and i % 10 == 0:
				draw_rect(Rect2(x - 1, 1, 1, 16), Color(1, 1, 1, 0.48))

func push_training_frame(p1_state: int, p2_state: int, p1_label: String = "") -> void:
	if not _lab.visible:
		return
	if p1_state == 2 and (p1_label == "dodge" or (is_instance_valid(p1) and p1.is_training_dodge_frame())):
		p1_state = TrainingMeter.DODGE
	if p2_state == 2 and is_instance_valid(p2) and p2.is_training_dodge_frame():
		p2_state = TrainingMeter.DODGE
	_meter.push(p1_state, p2_state)
	if not is_instance_valid(p1) or not is_instance_valid(p2):
		return
	# 状态 4 也包括沉默，只在实际受击硬直开始或延长时采样。
	var stun := p2.hitstun_timer
	if stun > _previous_p2_stun:
		var recovery := p1.hitstun_timer
		if p1.state_name == "attack" or p1.state_name == "cast":
			recovery = maxf(recovery, p1.state_timer)
		set_training_frame_advantage(ceili(stun * 60.0) - ceili(recovery * 60.0))
	_previous_p2_stun = stun

func set_training_frame_advantage(adv_frames: int) -> void:
	last_frame_advantage = adv_frames
	if adv_frames > 0:
		_frame_adv_label.text = "帧差 +%dF（有利）" % adv_frames
		_frame_adv_label.add_theme_color_override("font_color", Color("#52F2A8"))
	elif adv_frames < 0:
		_frame_adv_label.text = "帧差 %dF（不利）" % adv_frames
		_frame_adv_label.add_theme_color_override("font_color", Color("#FF7A85"))
	else:
		_frame_adv_label.text = "帧差 ±0F（均势）"
		_frame_adv_label.add_theme_color_override("font_color", Color("#A8C5E8"))

func _reset_frame_advantage() -> void:
	_previous_p2_stun = 0.0
	last_frame_advantage = 0
	if _frame_adv_label.text != "帧差 --":
		_frame_adv_label.text = "帧差 --"
		_frame_adv_label.add_theme_color_override("font_color", Color("#A8C5E8"))

func clear_training_frames() -> void:
	_meter.clear()
	_reset_frame_advantage()

func set_training_spot(index: int) -> void:
	_spot_index = index
	_refresh_training_spot_text()

func _refresh_training_spot_text() -> void:
	if _spot_button != null:
		var format_text := "站位: %s" if _touch_mode_enabled else "站位: %s [F3]"
		_spot_button.text = format_text % TRAINING_SPOTS[_spot_index]

func cycle_training_spot() -> void:
	training_toggle_changed.emit("spot", (_spot_index + 1) % TRAINING_SPOTS.size())

func _build_training(root: Control) -> void:
	_lab = PanelContainer.new()
	_lab.position = Vector2(36, 132)
	_lab.add_theme_stylebox_override("panel", _gold_frame(Color("#0c111edb"), 6))
	root.add_child(_lab)
	var rows := VBoxContainer.new()
	_lab.add_child(rows)
	# 顶部小条：训练场标题 + 收起/展开按钮（收起时仅保留此条，方便手机/小屏无遮挡练连招；默认展开）
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	rows.add_child(header)
	var header_title := Label.new()
	header_title.text = "训练场"
	header_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header_title.add_theme_font_size_override("font_size", 12)
	header_title.add_theme_color_override("font_color", Color("#ffe2a3"))
	header.add_child(header_title)
	_frame_adv_label = Label.new()
	_frame_adv_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_frame_adv_label.add_theme_font_size_override("font_size", 12)
	header.add_child(_frame_adv_label)
	_lab_toggle_btn = _action_button("收起")
	_lab_toggle_btn.name = "TrainingCollapseButton"
	_lab_toggle_btn.add_theme_font_size_override("font_size", 12)
	_lab_toggle_btn.custom_minimum_size = Vector2(88, 26)
	_lab_toggle_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_lab_toggle_btn.pressed.connect(_toggle_training_panel_collapsed)
	header.add_child(_lab_toggle_btn)
	_lab_body = VBoxContainer.new()
	rows.add_child(_lab_body)
	var stats := HBoxContainer.new()
	_lab_body.add_child(stats)
	for caption in ["DPS", "当前连伤", "最高连伤"]:
		var column := VBoxContainer.new()
		column.custom_minimum_size.x = 62
		column.add_theme_constant_override("separation", 0)
		stats.add_child(column)
		var heading := Label.new()
		heading.text = caption
		if caption == "DPS":
			_dps_heading = heading
			column.custom_minimum_size.x = 112
			heading.clip_text = true
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.add_theme_font_size_override("font_size", 13)
		heading.add_theme_color_override("font_color", Color("#afe4ff"))
		column.add_child(heading)
		var value := Label.new()
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_color_override("font_color", Color("#ffe2a3"))
		column.add_child(value)
		_lab_values.append(value)
	var switches := HBoxContainer.new()
	stats.add_child(switches)
	switches.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for key in ["infinite_mp_ult", "zero_cd"]:
		var button := _action_button("无限蓝/大招" if key == "infinite_mp_ult" else "零CD")
		button.toggle_mode = true
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.toggled.connect(func(on: bool): training_toggle_changed.emit(key, on))
		switches.add_child(button)
	var actions := HBoxContainer.new()
	_lab_body.add_child(actions)
	var dummy := _action_button("木桩: " + DUMMY_NAMES[0])
	dummy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dummy.pressed.connect(func():
		_dummy_mode = (_dummy_mode + 1) % DUMMY_NAMES.size()
		dummy.text = "木桩: " + DUMMY_NAMES[_dummy_mode]
		training_toggle_changed.emit("dummy_mode", _dummy_mode)
	)
	actions.add_child(dummy)
	_training_reset_btn = _action_button("重置站位 [F2]")
	_training_reset_btn.pressed.connect(func(): training_reset_pos_requested.emit())
	actions.add_child(_training_reset_btn)
	_spot_button = _action_button("")
	_spot_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_spot_button.pressed.connect(cycle_training_spot)
	actions.add_child(_spot_button)
	set_training_spot(0)
	_meter = TrainingMeter.new()
	_lab_body.add_child(_meter)
	var legend := Label.new()
	legend.text = "上 P1 / 下 P2    绿=起手  红=判定  蓝=后摇  青=闪避  橙=硬直"
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	legend.add_theme_font_size_override("font_size", 12)
	legend.add_theme_color_override("font_color", Color("#cbd5e1"))
	_lab_body.add_child(legend)
	update_training_stats(0, 0, 0)
	set_training_visible(false)

## 训练场面板折叠/展开：收起时仅保留顶部小条，展开时恢复完整统计/开关/波形
func _toggle_training_panel_collapsed() -> void:
	_set_training_panel_collapsed(not _lab_collapsed)

func _set_training_panel_collapsed(collapsed: bool) -> void:
	_lab_collapsed = collapsed
	if _lab_body != null:
		_lab_body.visible = not collapsed
	if _lab_toggle_btn != null:
		_lab_toggle_btn.text = "展开训练面板" if collapsed else "收起"
	if _lab != null:
		_lab.reset_size()
		call_deferred("_fit_lab_size")

func _fit_lab_size() -> void:
	if _lab != null and is_instance_valid(_lab):
		_lab.reset_size()

func set_training_visible(active: bool) -> void:
	_lab.visible = active
	if active:
		_set_training_panel_collapsed(false)
		if is_instance_valid(_stage_intro):
			_stage_intro.hide()
	combo_label.offset_top = -48 if active else -120
	_layout_combo_dmg_label()

func update_training_stats(dps: float, combo_dmg: float, max_combo_dmg: float) -> void:
	if dps == 0.0 and combo_dmg == 0.0 and max_combo_dmg == 0.0:
		_training_peak_dps = 0.0
		_reset_frame_advantage()
	else:
		_training_peak_dps = maxf(_training_peak_dps, dps)
	_dps_heading.text = "DPS  峰值 %.1f" % _training_peak_dps
	_lab_values[0].text = "%.1f" % dps
	_lab_values[1].text = str(roundi(combo_dmg))
	_lab_values[2].text = str(roundi(max_combo_dmg))

func _build_ui() -> void:
	var root := Control.new()
	_combat = root
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 手机横屏安全区根容器：所有战斗 HUD 内容挂在其下，由 _apply_safe_area() 动态内缩（PC 下全 0 零变化）
	_safe_root = Control.new()
	_safe_root.name = "SafeAreaRoot"
	_safe_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_safe_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_safe_root)
	root = _safe_root

	_plate_layer = Control.new()
	_plate_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_plate_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edges = Control.new()
	_edges.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_edges.set_anchors_preset(Control.PRESET_FULL_RECT)
	_edges.draw.connect(_draw_edges)
	root.add_child(_edges)
	root.add_child(_plate_layer)

	# 4 人混战 / 2v2 精简侧边小血条（仅 >2 人时显示）
	extra_cards_box = VBoxContainer.new()
	extra_cards_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	extra_cards_box.offset_left = -264; extra_cards_box.offset_right = -36
	extra_cards_box.offset_top = 118; extra_cards_box.offset_bottom = 234
	extra_cards_box.add_theme_constant_override("separation", 6)
	extra_cards_box.visible = false
	root.add_child(extra_cards_box)

	_event_feed = Control.new()
	_event_feed.name = "BattleEventFeed"
	_event_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_event_feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_event_feed.offset_left = -264
	_event_feed.offset_right = -36
	root.add_child(_event_feed)

	# 攀岩体力细条（满体力时自动隐藏；中下方低存在感贴底位置，不挡人物与左右操作区）
	stamina_bar = _make_bar(Color(0.04, 0.06, 0.12, 0.62), STAMINA_MINT, Vector2(200, 8))
	_stamina_fill = stamina_bar.get_theme_stylebox("fill") as StyleBoxFlat
	stamina_bar.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	stamina_bar.offset_left = -100; stamina_bar.offset_right = 100
	stamina_bar.offset_top = -36; stamina_bar.offset_bottom = -28
	stamina_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamina_bar.max_value = 100.0; stamina_bar.value = 100.0
	stamina_bar.visible = false
	root.add_child(stamina_bar)

	# 顶部血条区
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 36; top.offset_right = -36; top.offset_top = 20; top.offset_bottom = 110
	top.add_theme_constant_override("separation", 24)
	root.add_child(top)

	# P1 信息（主血条立即缩短 + 暖黄残影延迟追上）
	var left_box := VBoxContainer.new()
	left_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p1_domain_badge = _make_domain_badge()
	p1_status_badge = _make_status_badge()
	var left_header := FighterHeader.new(false, p1_domain_badge, p1_status_badge)
	p1_name = left_header.title
	p1_name.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
	left_box.add_child(left_header)
	# 兼容字段：旧残影条隐藏保留（真实残影由 CombatHealthBar 内部三层残影精确绘制）
	p1_hp_ghost = _make_ghost_bar(Color(1.0, 0.82, 0.35, 0.85))
	p1_hp_ghost.visible = false
	p1_hp = _make_combat_hp(Color(0.22, 0.82, 1.0), false)
	left_box.add_child(_stack_hp_bar(p1_hp_ghost, p1_hp))
	var p1_sub := HBoxContainer.new()
	p1_sub.add_theme_constant_override("separation", 6)
	p1_mp = _make_slanted_meter(Color(0.32, 0.56, 1.0), false, false)
	p1_ult = _make_slanted_meter(Color(1.0, 0.78, 0.18), false, true)
	p1_sub.add_child(p1_mp); p1_sub.add_child(p1_ult)
	left_box.add_child(p1_sub)
	top.add_child(left_box)

	# 中央计时徽章（金边深色徽章：计时 + 角斗场状态/局域网 Ping，在任何特效下都清晰！）
	var mid_panel := PanelContainer.new()
	mid_panel.custom_minimum_size = Vector2(192 if NetworkManager.is_lan_active() else 156, 66)
	mid_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var mp_st := StyleBoxFlat.new()
	mp_st.bg_color = Color(0.04, 0.06, 0.12, 0.86)
	mp_st.border_color = Color(1.0, 0.84, 0.35, 0.65)
	mp_st.set_border_width_all(2); mp_st.set_corner_radius_all(12)
	mp_st.shadow_color = Color(0, 0, 0, 0.5)
	mp_st.shadow_size = 4
	mid_panel.add_theme_stylebox_override("panel", mp_st)
	var mid := VBoxContainer.new()
	mid.alignment = BoxContainer.ALIGNMENT_CENTER
	mid.add_theme_constant_override("separation", 0)
	timer_label = Label.new()
	timer_label.text = "00:00"
	timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	timer_label.add_theme_font_size_override("font_size", 28)
	timer_label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.80))
	mid.add_child(timer_label)
	timer_label.draw.connect(_draw_round_pips)
	ping_label = Label.new()
	ping_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	ping_label.add_theme_font_size_override("font_size", 12)
	ping_label.add_theme_color_override("font_color", PING_COLOR)
	mid.add_child(ping_label)
	mid_panel.add_child(mid)
	top.add_child(mid_panel)

	# P2 信息（主血条立即缩短 + 白红残影延迟追上）
	var right_box := VBoxContainer.new()
	right_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var p2_name_row := HBoxContainer.new()
	p2_name_row.add_theme_constant_override("separation", 10)
	p2_domain_badge = _make_domain_badge()
	p2_status_badge = _make_status_badge()
	var right_header := FighterHeader.new(true, p2_domain_badge, p2_status_badge)
	p2_name = right_header.title
	p2_name.add_theme_color_override("font_color", Color(1.0, 0.94, 0.94))
	p2_name_row.add_child(right_header)
	var p2_btn_gap := Control.new()
	p2_btn_gap.custom_minimum_size = Vector2(12, 0)
	p2_btn_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p2_name_row.add_child(p2_btn_gap)
	# 同一行由容器分配宽度，领域徽章出现时仍保留按钮位置。
	settings_btn = _action_button(SETTINGS_TEXT_PC)
	settings_btn.pressed.connect(_request_settings)
	p2_name_row.add_child(settings_btn)
	_help_btn = _action_button(HELP_TEXT_PC)
	_help_btn.pressed.connect(toggle_help_card)
	p2_name_row.add_child(_help_btn)
	_touch_mute_btn = _action_button("")
	_touch_mute_btn.name = "TouchMuteButton"
	_touch_mute_btn.custom_minimum_size = Vector2(44, 42)
	_touch_mute_btn.visible = false
	_touch_mute_btn.pressed.connect(_toggle_touch_mute)
	p2_name_row.add_child(_touch_mute_btn)
	right_box.add_child(p2_name_row)
	p2_hp_ghost = _make_ghost_bar(Color(1.0, 0.60, 0.50, 0.85))
	p2_hp_ghost.visible = false
	p2_hp = _make_combat_hp(Color(1.0, 0.34, 0.38), true)
	right_box.add_child(_stack_hp_bar(p2_hp_ghost, p2_hp))
	p2_ult = _make_slanted_meter(Color(1.0, 0.65, 0.20), true, true)
	right_box.add_child(p2_ult)
	top.add_child(right_box)

	# 阵法对顶拉锯条：居中偏上，计时器正下方（top: 98..140px）
	domain_clash_bar = DomainClashBar.new()
	domain_clash_bar.set_anchors_preset(Control.PRESET_CENTER_TOP)
	domain_clash_bar.offset_left = -320.0; domain_clash_bar.offset_right = 320.0
	domain_clash_bar.offset_top = 98.0; domain_clash_bar.offset_bottom = 140.0
	domain_clash_bar.visible = false
	root.add_child(domain_clash_bar)

	# 观战轻量胶囊（计时器正下方 y≈104，默认隐藏；MOUSE_FILTER_IGNORE，自动避让 _stage_intro 与雷达/摇杆）
	_spectator_hint = Label.new()
	_spectator_hint.name = "SpectatorHint"
	_spectator_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spectator_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spectator_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_spectator_hint.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_spectator_hint.clip_text = true
	_spectator_hint.add_theme_font_size_override("font_size", 12)
	_spectator_hint.add_theme_color_override("font_color", Color(1.0, 0.91, 0.70, 0.98))
	var sh_st := StyleBoxFlat.new()
	sh_st.bg_color = Color(0.028, 0.038, 0.068, 0.88)
	sh_st.border_color = Color(0.68, 0.54, 0.25, 0.92)
	sh_st.set_border_width_all(1)
	sh_st.set_corner_radius_all(11)
	sh_st.content_margin_left = 12
	sh_st.content_margin_right = 12
	sh_st.content_margin_top = 3
	sh_st.content_margin_bottom = 3
	_spectator_hint.add_theme_stylebox_override("normal", sh_st)
	_spectator_hint.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_spectator_hint.offset_left = -120.0; _spectator_hint.offset_right = 120.0
	_spectator_hint.offset_top = 104.0; _spectator_hint.offset_bottom = 128.0
	_spectator_hint.visible = false
	root.add_child(_spectator_hint)

	# 连击计数器
	combo_label = Label.new()
	combo_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	combo_label.offset_left = 48; combo_label.offset_top = -120; combo_label.offset_right = 320
	combo_label.add_theme_font_size_override("font_size", 46)
	combo_label.add_theme_color_override("font_color", Color(1.0, 0.84, 0.22))
	combo_label.text = ""
	root.add_child(combo_label)
	_combo_rank = Label.new()
	_combo_rank.add_theme_font_size_override("font_size", 34)
	_combo_rank.add_theme_constant_override("outline_size", 4)
	_combo_rank.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_combo_rank.hide()
	combo_label.add_child(_combo_rank)
	_combo_dmg_label = Label.new()
	_combo_dmg_label.name = "ComboDamageLabel"
	_combo_dmg_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_combo_dmg_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combo_dmg_label.add_theme_font_size_override("font_size", 16)
	_combo_dmg_label.add_theme_color_override("font_color", Color("#ffc857"))
	_combo_dmg_label.add_theme_color_override("font_outline_color", Color("#251724"))
	_combo_dmg_label.add_theme_constant_override("outline_size", 4)
	_combo_dmg_label.text = ""
	_combo_dmg_label.visible = false
	root.add_child(_combo_dmg_label)
	_layout_combo_dmg_label()

	# 屏幕中央大字横幅（FIGHT! / 领域展开 / K.O.!）
	banner_label = Label.new()
	banner_label.set_anchors_preset(Control.PRESET_CENTER)
	banner_label.offset_left = -450; banner_label.offset_right = 450; banner_label.offset_top = -120; banner_label.offset_bottom = -20
	banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner_label.add_theme_font_size_override("font_size", 58)
	banner_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	banner_label.add_theme_constant_override("outline_size", 10)
	banner_label.text = ""
	add_child(banner_label)
	banner_label.resized.connect(func(): banner_label.pivot_offset = banner_label.size * 0.5)

	# ── 左下角：低存在感精简操作提示条 + 正上方「锁敌徽章 / 键位设置」 ──
	# 全部移出屏幕正底部中央，绝不遮挡角色脚底；与右下角扇形技能盘相隔甚远。
	_hint_bg = PanelContainer.new()
	_hint_bg.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hint_bg.offset_left = 24.0; _hint_bg.offset_right = 520.0
	_hint_bg.offset_top = -66.0; _hint_bg.offset_bottom = -20.0
	_hint_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hst := StyleBoxFlat.new()
	hst.bg_color = Color(0.03, 0.05, 0.09, 0.56)
	hst.border_color = Color(0.55, 0.72, 0.90, 0.14)
	hst.set_border_width_all(1)
	hst.set_corner_radius_all(6)
	hst.content_margin_left = 10; hst.content_margin_right = 10
	hst.content_margin_top = 3; hst.content_margin_bottom = 3
	_hint_bg.add_theme_stylebox_override("panel", hst)
	var hint_vb := VBoxContainer.new()
	hint_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	hint_vb.add_theme_constant_override("separation", 2)
	hint_line1 = Label.new()
	hint_line1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_line1.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hint_line1.add_theme_font_size_override("font_size", 11)
	hint_line1.add_theme_color_override("font_color", Color(0.80, 0.87, 0.95, 0.78))
	hint_line1.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.55))
	hint_line1.add_theme_constant_override("outline_size", 2)
	hint_line2 = Label.new()
	hint_line2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_line2.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	hint_line2.add_theme_font_size_override("font_size", 11)
	hint_line2.add_theme_color_override("font_color", Color(0.68, 0.79, 0.91, 0.70))
	hint_line2.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.50))
	hint_line2.add_theme_constant_override("outline_size", 2)
	hint_vb.add_child(hint_line1); hint_vb.add_child(hint_line2)
	_hint_bg.add_child(hint_vb)
	root.add_child(_hint_bg)

	# 左下角提示条正上方：锁敌模式徽章 + 键位设置按钮（横向并排，互不相撞）
	lock_badge = PanelContainer.new()
	lock_badge.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	lock_badge.offset_left = 24; lock_badge.offset_top = -108; lock_badge.offset_right = 204; lock_badge.offset_bottom = -78
	lock_badge.mouse_filter = Control.MOUSE_FILTER_PASS
	lock_badge.tooltip_text = "锁定视角：攻击始终朝向目标；自由朝向：按 WASD 自定义面朝方向（可随时按 Tab / 小9 切换）"
	var lbs := StyleBoxFlat.new()
	lbs.bg_color = Color(0.14, 0.10, 0.03, 0.88)
	lbs.border_color = Color(1.0, 0.84, 0.30, 0.88)
	lbs.set_border_width_all(1); lbs.set_corner_radius_all(6)
	lbs.content_margin_left = 8; lbs.content_margin_right = 8
	lock_badge.add_theme_stylebox_override("panel", lbs)
	lock_badge_label = Label.new()
	lock_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lock_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lock_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lock_badge_label.add_theme_font_size_override("font_size", 12)
	lock_badge_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	lock_badge_label.add_theme_constant_override("outline_size", 2)
	lock_badge.add_child(lock_badge_label)
	root.add_child(lock_badge)

	keybind_btn = Button.new()
	keybind_btn.text = "键位设置"
	keybind_btn.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	keybind_btn.offset_left = 214; keybind_btn.offset_top = -108; keybind_btn.offset_right = 308; keybind_btn.offset_bottom = -78
	keybind_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	keybind_btn.focus_mode = Control.FOCUS_NONE
	keybind_btn.add_theme_font_size_override("font_size", 12)
	keybind_btn.add_theme_color_override("font_color", Color(0.80, 0.92, 1.0))
	keybind_btn.add_theme_color_override("font_hover_color", Color(0.92, 0.99, 1.0))
	keybind_btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.90, 0.60))
	var kbs := StyleBoxFlat.new()
	kbs.bg_color = Color(0.04, 0.09, 0.15, 0.88)
	kbs.border_color = Color(0.45, 0.80, 1.0, 0.72)
	kbs.set_border_width_all(1); kbs.set_corner_radius_all(6)
	var kbs_hover := kbs.duplicate() as StyleBoxFlat
	kbs_hover.bg_color = Color(0.08, 0.18, 0.28, 0.94)
	kbs_hover.border_color = Color(0.55, 0.90, 1.0, 0.96)
	var kbs_pressed := kbs.duplicate() as StyleBoxFlat
	kbs_pressed.bg_color = Color(0.06, 0.15, 0.22, 0.96)
	keybind_btn.add_theme_stylebox_override("normal", kbs)
	keybind_btn.add_theme_stylebox_override("hover", kbs_hover)
	keybind_btn.add_theme_stylebox_override("pressed", kbs_pressed)
	keybind_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	keybind_btn.pressed.connect(func():
		AudioManager.play("ui_click")
		if keybind_panel:
			keybind_panel.open_panel()
	)
	root.add_child(keybind_btn)

	# ── 空中位移 / 连跳豆点徽章：键位按钮右侧安全空位（318..434, -108..-86，116×22）──
	# 与锁敌徽章(24..204)、键位按钮(214..308)、底部提示条(-66..-20)、左下雷达(x36..160, y≤-120)、
	# 中下体力条与右下技能轮盘均零矩形重叠；触控模式下左摇杆(中心≈128, 半径68)与左上雷达亦不相交。
	air_badge = PanelContainer.new()
	air_badge.name = "AirChargeBadge"
	air_badge.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	air_badge.offset_left = 318; air_badge.offset_top = -108; air_badge.offset_right = 434; air_badge.offset_bottom = -86
	air_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ab_st := StyleBoxFlat.new()
	ab_st.bg_color = Color(0.03, 0.06, 0.11, 0.78)
	ab_st.border_color = Color(0.55, 0.88, 1.0, 0.52)
	ab_st.set_border_width_all(1); ab_st.set_corner_radius_all(11)
	ab_st.content_margin_left = 8; ab_st.content_margin_right = 8
	ab_st.content_margin_top = 0; ab_st.content_margin_bottom = 0
	air_badge.add_theme_stylebox_override("panel", ab_st)
	air_badge_style = ab_st
	air_badge_label = Label.new()
	air_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	air_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	air_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	air_badge_label.add_theme_font_size_override("font_size", 12)
	air_badge_label.add_theme_color_override("font_color", Color(0.80, 0.92, 1.0))
	air_badge_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	air_badge_label.add_theme_constant_override("outline_size", 2)
	air_badge.add_child(air_badge_label)
	root.add_child(air_badge)
	update_air_charges(2, 2, 1, 1)

	# ── 左下角：圆形战术雷达小地图（仅超大场 4.5× / 4P 混战 / 2v2 自动显示） ──
	# 位于锁敌徽章正上方（left=36, bottom=-120），避开底部操作提示条、左侧训练场面板与右下圆形技能轮盘。
	_minimap = MinimapRadar.new()
	_minimap.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_minimap.offset_left = 36.0
	_minimap.offset_right = 36.0 + MinimapRadar.DIAMETER
	_minimap.offset_top = -120.0 - MinimapRadar.DIAMETER
	_minimap.offset_bottom = -120.0
	_minimap.visible = false
	root.add_child(_minimap)

	# ── 右下角：火影 / 异人之下风「普攻大圆盘 + 扇形卫星圆盘 + 上方领域盘」 ──
	# 以普攻圆心为扇形圆心，Q/E/R 沿 -175° / -132° / -90°（半径 140px）扇形展开；
	# E 位于 -132°，领域盘 F 位于 E 的外上方（-112°，半径 228px），形成「招牌大招在上方、下放技 E」层次。
	# 所有圆盘 MOUSE_FILTER_IGNORE，不吞任何鼠标普攻/右键/视角输入，保持 PC 键鼠零干扰。
	_fan_layer = Control.new()
	_fan_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fan_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(_fan_layer)
	skill_cards.clear()
	var fan_base := Vector2(-84.0, -86.0)
	var orbit := 140.0

	# 大招 · 领域圆盘（直径 78px，金环双层边框；位于 E 正上方偏外）
	var f_center := fan_base + Vector2(cos(deg_to_rad(-112.0)), sin(deg_to_rad(-112.0))) * 228.0
	_make_fan_disc(_fan_layer, "F", 78.0, f_center, Color(0.94, 0.76, 0.32), Color(1.0, 0.92, 0.66), Color(0.13, 0.10, 0.06, 0.93))

	# Q / E / R 三枚中号技能圆盘（直径 68px）
	var slot_specs := [
		{"slot": "Q", "deg": -175.0, "acc": Color(0.38, 0.86, 1.0), "acc2": Color(0.38, 0.86, 1.0), "bg": Color(0.05, 0.16, 0.25, 0.93)},
		{"slot": "E", "deg": -132.0, "acc": Color(0.44, 0.86, 1.0), "acc2": Color(1.0, 0.56, 0.46), "bg": Color(0.07, 0.16, 0.23, 0.93)},
		{"slot": "R", "deg": -90.0, "acc": Color(0.73, 0.53, 1.0), "acc2": Color(0.34, 0.92, 0.90), "bg": Color(0.11, 0.08, 0.22, 0.93)},
	]
	for spec_v in slot_specs:
		var spec: Dictionary = spec_v
		var skey := str(spec["slot"])
		var sdeg := float(spec["deg"])
		var scenter := fan_base + Vector2(cos(deg_to_rad(sdeg)), sin(deg_to_rad(sdeg))) * orbit
		_make_fan_disc(_fan_layer, skey, 68.0, scenter, spec["acc"], spec["acc2"], spec["bg"])

	# 普攻大圆盘（直径 96px，深青金双环，置于扇形圆心基准位）
	melee_disc = SkillDisc.new(96.0, Color(0.34, 0.88, 0.79), Color(0.88, 0.74, 0.36), Color(0.05, 0.17, 0.19, 0.94))
	melee_disc.name = "MeleeDisc"
	melee_disc.slot_id = "attack"
	melee_disc.is_melee = true
	melee_disc.style.set_border_width_all(3)
	_place_fan_disc(_fan_layer, melee_disc, fan_base, 96.0)
	melee_disc.sync_now()
	melee_title_label = melee_disc.key_label
	_build_training(root)
	_modal_root = Control.new()
	_modal_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_modal_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_modal_root)
	_build_cards(root)

	# ── 手机多指触控层：加入 _combat（位于技能轮盘之上、result_panel 之下），默认隐藏 ──
	touch_controls = MobileTouchControls.new()
	touch_controls.name = "MobileTouchControls"
	touch_controls.set_anchors_preset(Control.PRESET_FULL_RECT)
	touch_controls.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_combat.add_child(touch_controls)
	touch_controls.training_panel = _lab
	touch_controls.move_vector_changed.connect(_on_touch_move_changed)
	touch_controls.action_triggered.connect(_on_touch_action_triggered)
	touch_controls.camera_dragged.connect(_on_touch_camera_dragged)
	touch_controls.set_controls_active(false)

	# 胜负结算弹窗
	result_panel = PanelContainer.new()
	result_panel.set_anchors_preset(Control.PRESET_CENTER)
	result_panel.offset_left = -280
	result_panel.offset_right = 280
	result_panel.offset_top = -155
	result_panel.offset_bottom = 155
	result_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	result_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var rp_st := StyleBoxFlat.new()
	rp_st.bg_color = Color(0.05, 0.07, 0.14, 0.94)
	rp_st.border_color = Color(0.45, 0.82, 1.0, 0.9)
	rp_st.set_border_width_all(3); rp_st.set_corner_radius_all(16)
	rp_st.content_margin_top = 12
	rp_st.content_margin_bottom = 12
	result_panel.add_theme_stylebox_override("panel", rp_st)
	result_panel.visible = false
	_modal_root.add_child(result_panel)
	result_panel.resized.connect(_fit_hud_modals)
	result_panel.visibility_changed.connect(func():
		if result_panel.visible:
			_clear_events()
			set_spectator_hint("")
			_hit_directions.clear()
		_refresh_minimap_visibility()
		_refresh_touch_active()
		_refresh_air_badge_visibility()
	)

	var rv := VBoxContainer.new()
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_theme_constant_override("separation", 10)
	result_title = Label.new()
	result_title.resized.connect(func(): result_title.pivot_offset = result_title.size * 0.5)
	result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_title.add_theme_font_size_override("font_size", 44)
	result_sub = Label.new()
	result_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_sub.add_theme_font_size_override("font_size", 20)
	_result_quote = Label.new()
	_result_quote.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_quote.add_theme_font_size_override("font_size", 17)
	_result_quote.add_theme_color_override("font_color", Color("#d9bf88"))
	var italic := FontVariation.new()
	italic.base_font = result_sub.get_theme_font("font")
	italic.variation_transform = Transform2D(Vector2.RIGHT, Vector2(-0.16, 1), Vector2.ZERO)
	_result_quote.add_theme_font_override("font", italic)
	_result_quote.hide()
	_result_mvp = Label.new()
	_result_mvp.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_result_mvp.add_theme_font_size_override("font_size", 16)
	_result_mvp.add_theme_color_override("font_color", Color("#ffdf91"))
	var badge := StyleBoxFlat.new()
	badge.bg_color = Color("#392d1c")
	badge.border_color = Color("#97733b")
	badge.set_border_width_all(1)
	badge.set_corner_radius_all(16)
	badge.set_content_margin_all(4)
	badge.content_margin_left = 16
	badge.content_margin_right = 16
	_result_mvp.add_theme_stylebox_override("normal", badge)
	_result_mvp.hide()
	_result_rank_stamp = RankStamp.new()
	_result_rank_stamp.hide()
	_result_rank_stamp.resized.connect(func(): _result_rank_stamp.pivot_offset = _result_rank_stamp.size * 0.5)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 20)
	_result_stats = HBoxContainer.new()
	_result_stats.alignment = BoxContainer.ALIGNMENT_CENTER
	for caption in ["本局用时", "最大连击", "累计伤害", "领域展开"]:
		var column := VBoxContainer.new()
		column.custom_minimum_size.x = 122
		var heading := Label.new()
		heading.text = caption
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.add_theme_color_override("font_color", Color("#a5cee9"))
		var value := Label.new()
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.add_theme_font_size_override("font_size", 23)
		value.add_theme_color_override("font_color", Color("#ffe2a3"))
		column.add_child(heading)
		column.add_child(value)
		_result_stats.add_child(column)
		_stat_values.append(value)
	_rematch = _action_button("再来一局")
	var lobby := _action_button("返回大厅")
	for button in [_rematch, lobby]:
		button.custom_minimum_size = Vector2(172, 46)
		button.add_theme_font_size_override("font_size", 18)
		button.focus_mode = Control.FOCUS_ALL
		btn_row.add_child(button)
	_rematch.pressed.connect(func():
		if _rematch.disabled or NetworkManager.is_lan_active():
			return
		AudioManager.play("ui_click")
		_reset_touch_ult_ready()
		rematch_requested.emit()
		rematch_pressed.emit()
	)
	lobby.pressed.connect(func():
		AudioManager.play("ui_click")
		return_lobby_requested.emit()
		menu_pressed.emit()
	)
	rv.add_child(result_title)
	rv.add_child(result_sub)
	rv.add_child(_result_quote)
	rv.add_child(_result_mvp)
	rv.add_child(_result_rank_stamp)
	rv.add_child(_result_stats)
	rv.add_child(btn_row)
	result_panel.add_child(rv)

	# 全屏氛围暗角叠加层（低光污染：封禁 / 算力过载 / 大招闪光 / 按量计费 / 合规审查）
	var fx_sh := Shader.new()
	fx_sh.code = """
shader_type canvas_item;
uniform int u_mode = 0;
uniform float u_intensity = 0.0;
uniform float u_time = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

void fragment() {
	vec2 c = UV - 0.5;
	float vig = smoothstep(0.30, 0.82, length(c * vec2(1.28, 1.0)));
	vec2 edge_d2 = min(UV, vec2(1.0) - UV);
	float edge_d = min(edge_d2.x, edge_d2.y);
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (u_mode == 1) {
		// 封禁：克制的猩红警戒边闪烁
		float pulse = 0.65 + 0.35 * sin(u_time * 8.0);
		col = vec3(1.0, 0.08, 0.12);
		a = vig * 0.34 * pulse * u_intensity;
	} else if (u_mode == 2) {
		// 算力过载：低亮度青紫边缘脉冲 + 极轻扫描线，不白屏不糊眼
		float pulse = 0.65 + 0.35 * sin(u_time * 5.5);
		vec3 edge = mix(vec3(0.20, 0.85, 1.0), vec3(0.75, 0.35, 1.0), 0.5 + 0.5 * sin(u_time * 2.5));
		float scan = 0.5 + 0.5 * sin(UV.y * 420.0 + u_time * 14.0);
		col = edge;
		a = (vig * 0.28 * pulse + scan * 0.010 * vig) * u_intensity;
	} else if (u_mode == 3) {
		// 大招释放瞬间：最大 alpha 限制为 0.28，保留大阵线条锐度
		float ang = atan(c.y, (c.x == 0.0 && c.y == 0.0) ? 1.0 : c.x);
		float seg = floor((ang / 6.28318 + 0.5) * 40.0);
		float rnd = hash(vec2(seg, 1.0));
		float lines = step(0.45, rnd) * pow(max(0.0, sin(ang * 40.0)), 3.0);
		col = vec3(1.0, 0.96, 0.82);
		a = vig * lines * 0.28 * u_intensity;
	} else if (u_mode == 4) {
		// 按量计费：深青与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(u_time * 5.5);
		vec3 gold = vec3(0.88, 0.72, 0.30);
		vec3 teal = vec3(0.10, 0.76, 0.70);
		col = mix(gold, teal, inner_line);
		a = (outer_line * 0.50 + inner_line * 0.40 + vig * 0.055) * pulse * u_intensity;
	} else if (u_mode == 5) {
		// 合规审查：暗红与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(u_time * 6.5);
		vec3 gold = vec3(0.86, 0.68, 0.28);
		vec3 crimson = vec3(0.84, 0.12, 0.18);
		col = mix(gold, crimson, inner_line);
		a = (outer_line * 0.52 + inner_line * 0.42 + vig * 0.06) * pulse * u_intensity;
	}
	COLOR = vec4(col, clamp(a, 0.0, 0.56));
}
"""
	fx_mat = ShaderMaterial.new()
	fx_mat.shader = fx_sh
	fx_rect = ColorRect.new()
	fx_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_rect.material = fx_mat
	fx_rect.visible = false
	add_child(fx_rect)
	move_child(_modal_root, get_child_count() - 1)

func show_stage_intro(stage_name: String, subtitle: String) -> void:
	if _lab.visible:
		return
	if is_instance_valid(_stage_intro):
		_stage_intro.hide()
		_stage_intro.queue_free()
	_stage_intro = Label.new()
	_stage_intro.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var domain_txt := "封闭结界" if _get_domain_barrier_mode() == 0 else "开放领域"
	var scale_txt := " · 超大场" if _get_arena_scale_mode() == 1 else ""
	_stage_intro.text = "%s    │    %s · %s%s" % [stage_name, subtitle, domain_txt, scale_txt]
	_stage_intro.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stage_intro.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_stage_intro.custom_minimum_size = Vector2(360, 38)
	_stage_intro.add_theme_font_size_override("font_size", 18)
	_stage_intro.add_theme_color_override("font_color", Color("ffdf94"))
	var ribbon := StyleBoxFlat.new()
	ribbon.bg_color = Color("17130eef")
	ribbon.border_color = Color("c69949")
	ribbon.border_width_top = 1
	ribbon.border_width_bottom = 1
	ribbon.content_margin_left = 24
	ribbon.content_margin_right = 24
	_stage_intro.add_theme_stylebox_override("normal", ribbon)
	_safe_root.add_child(_stage_intro)
	_stage_intro.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 104)
	_stage_intro.modulate.a = 0.0
	var intro := _stage_intro.create_tween()
	intro.tween_property(_stage_intro, "modulate:a", 1.0, 0.22)
	intro.tween_interval(1.2)
	intro.tween_property(_stage_intro, "modulate:a", 0.0, 0.35)
	intro.tween_callback(_stage_intro.queue_free)
	_layout_spectator_hint()


func set_stage_label(stage_name: String, fmt_label: String) -> void:
	_stage_caption = "%s · %s" % [stage_name, fmt_label]
	_refresh_stage_caption()

func set_lan_status_badge(text: String, accent: Color = Color(0.75, 0.88, 1.0)) -> void:
	_lan_status = text.strip_edges()
	if not _lan_status.is_empty():
		ping_label.add_theme_color_override("font_color", accent)
	_update_alive_caption(true)

func _get_domain_barrier_mode() -> int:
	var v = GameState.get("domain_barrier_mode")
	return clampi(int(v), 0, 1) if v != null else 0

func _get_arena_scale_mode() -> int:
	var v = GameState.get("arena_scale_mode")
	return clampi(int(v), 0, 1) if v != null else 0

static func get_ping_quality_color(ping_ms: int) -> Color:
	if ping_ms < 45:
		return Color("#52F2A8")
	if ping_ms < 120:
		return Color("#FFD166")
	return Color("#FF6B6B")

func _update_alive_caption(force_refresh: bool = false) -> void:
	var counts := Vector3i.ZERO
	if all_fighters.size() > 2 and _lan_status.is_empty():
		var teams := GameState.match_format == GameState.MatchFormat.TEAM_2V2
		if teams or GameState.match_format == GameState.MatchFormat.FFA_4P:
			# 组队用 (蓝, 红, -1)，混战用 (存活, 0, 总数)，无计数用 ZERO。
			counts.z = -1 if teams else all_fighters.size()
			for f in all_fighters:
				if is_instance_valid(f) and not f.is_dead and f.hp > 0.0:
					if teams and f.team_id == 1:
						counts.y += 1
					else:
						counts.x += 1
	if counts == _alive_counts:
		if force_refresh:
			_refresh_stage_caption()
		return
	_alive_counts = counts
	if counts.z == -1:
		_alive_caption_sig = " · 蓝%d:红%d" % [counts.x, counts.y]
	elif counts.z > 0:
		_alive_caption_sig = " · 存活 %d/%d" % [counts.x, counts.z]
	else:
		_alive_caption_sig = ""
	_refresh_stage_caption()

func _refresh_stage_caption() -> void:
	_caption_lan_active = NetworkManager.is_lan_active()
	var scale_mode := _get_arena_scale_mode()
	_caption_scale = scale_mode
	var scale_suffix := " · 超大场" if scale_mode == 1 else ""
	if not _lan_status.is_empty():
		ping_label.text = _lan_status + scale_suffix
		return
	var ping_ms := NetworkManager.current_ping_ms
	var color := get_ping_quality_color(ping_ms) if _caption_lan_active else PING_COLOR
	if ping_label.get_theme_color("font_color") != color:
		ping_label.add_theme_color_override("font_color", color)
	var suffix := " · LAN %dms" % ping_ms if _caption_lan_active else ""
	ping_label.text = _stage_caption + scale_suffix + suffix + _alive_caption_sig

func _fighter_color(f: FighterController) -> Color:
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		return ALLY_COLOR if GameState.are_allies(_local_fighter.team_id, f.team_id, GameState.match_format) else ENEMY_COLOR
	return SLOT_COLORS[f.fighter_slot % SLOT_COLORS.size()]

func _fighter_title(f: FighterController) -> String:
	var info := GameState.get_char(f.char_id)
	if all_fighters.size() <= 2:
		return info["name"]
	var team := ""
	if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
		team = " · 蓝队" if f.team_id == 0 else " · 红队"
	return "P%d %s%s" % [f.fighter_slot + 1, info["short"], team]

func _bind_top_bar(f: FighterController, label: Label, hp: ProgressBar) -> void:
	_set_header_text(label, _fighter_title(f))
	var color := _fighter_color(f)
	if all_fighters.size() <= 2:
		color = Color(0.22, 0.82, 1.0) if f == p1 else Color(1.0, 0.34, 0.38)
	label.add_theme_color_override("font_color", color.lightened(0.6))
	label.add_theme_color_override("font_outline_color", Color(0.02, 0.04, 0.09, 0.85))
	label.add_theme_constant_override("outline_size", 3)
	var fill := hp.get_theme_stylebox("fill") as StyleBoxFlat
	fill.bg_color = color

func _track_duel_hp(current: float, _maximum: float) -> void:
	_duel_damage += maxf(0.0, _last_hp - current)
	_last_hp = current

func _on_combo_changed(count: int) -> void:
	if is_instance_valid(_local_fighter):
		_combo_dmg_prop_count = int(_local_fighter.combo_count)
	_sync_combo_damage(count)
	_peak_combo = maxi(_peak_combo, count)
	combo_label.text = ("%d COMBO!" % count) if count >= 2 else ""
	if count >= 1:
		_melee_flash = 1.0
	if _combo_tween:
		_combo_tween.kill()
	combo_label.scale = Vector2.ONE
	_combo_rank.visible = count >= 3
	if _combo_rank.visible:
		var rank := "B" if count < 5 else "A" if count < 8 else "S" if count < 12 else "SS"
		_combo_rank.text = rank
		_combo_rank.add_theme_color_override("font_color", COMBO_RANK_COLORS[rank])
		_combo_rank.add_theme_color_override("font_outline_color", Color("#FDE047") if rank == "SS" else Color("#251724"))
		var text_size := combo_label.get_minimum_size()
		_combo_rank.position = Vector2(text_size.x + 12, 0)
		_combo_rank.size = Vector2(0, text_size.y)
	else:
		_combo_rank.text = ""
	if count < 2:
		return
	var ink := Color.WHITE if count < 5 else Color("#ffcf69")
	combo_label.add_theme_color_override("font_color", Color("#ff5646") if count >= 10 else ink)
	combo_label.add_theme_color_override("font_outline_color", LOCK_COLOR if count >= 10 else Color("#251724"))
	combo_label.add_theme_constant_override("outline_size", 4)
	combo_label.pivot_offset = Vector2(0, 32)
	var peak := 1.22 + minf(count, 10) * 0.015
	_combo_tween = create_tween().set_ignore_time_scale(true)
	_combo_tween.tween_property(combo_label, "scale", Vector2.ONE * peak, 0.075).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_combo_tween.tween_property(combo_label, "scale", Vector2.ONE, 0.32).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func _layout_combo_dmg_label() -> void:
	if _combo_dmg_label == null or not is_instance_valid(_combo_dmg_label) or combo_label == null:
		return
	_combo_dmg_label.offset_left = combo_label.offset_left
	_combo_dmg_label.offset_top = combo_label.offset_top + combo_label.get_minimum_size().y - 2.0
	_combo_dmg_label.offset_right = _combo_dmg_label.offset_left + 220.0
	_combo_dmg_label.offset_bottom = _combo_dmg_label.offset_top + 22.0

func _reset_combo_damage_state() -> void:
	var total := 0.0
	if is_instance_valid(_local_fighter):
		total = _local_fighter.total_damage_dealt
		_combo_dmg_prop_count = int(_local_fighter.combo_count)
	else:
		_combo_dmg_prop_count = 0
	_combo_damage = 0.0
	_combo_damage_base = total
	_combo_dmg_count = 0
	_combo_dmg_bounce_count = 0
	_sync_combo_damage(0)

## 连段伤害副栏：以本段首次命中前的 total_damage_dealt 为基线，自动涵盖普攻、技能与领域持续伤害。
func _sync_combo_damage(count: int) -> void:
	if _combo_dmg_label == null or not is_instance_valid(_combo_dmg_label):
		return
	var me := _local_fighter
	var has_me := me != null and is_instance_valid(me)
	var cur_total := me.total_damage_dealt if has_me else 0.0
	var prev_count := _combo_dmg_count
	_combo_dmg_count = count
	if count < 2 or not has_me:
		if count < 1 or prev_count >= 2 or not has_me:
			_combo_damage_base = cur_total
		_combo_damage = 0.0
		_combo_dmg_bounce_count = count
		if _combo_dmg_tween:
			_combo_dmg_tween.kill()
			_combo_dmg_tween = null
		_combo_dmg_label.scale = Vector2.ONE
		_combo_dmg_label.text = ""
		_combo_dmg_label.visible = false
		return

	_combo_damage = maxf(0.0, cur_total - _combo_damage_base)
	_layout_combo_dmg_label()
	_combo_dmg_label.text = "连段伤害 %d" % maxi(0, roundi(_combo_damage))
	_combo_dmg_label.visible = true
	if count > _combo_dmg_bounce_count:
		_combo_dmg_bounce_count = count
		if _combo_dmg_tween:
			_combo_dmg_tween.kill()
		_combo_dmg_label.pivot_offset = Vector2(0.0, _combo_dmg_label.get_minimum_size().y * 0.5)
		_combo_dmg_label.scale = Vector2.ONE * 1.15
		_combo_dmg_tween = create_tween().set_ignore_time_scale(true)
		_combo_dmg_tween.tween_property(_combo_dmg_label, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func bind_fighters(fp1: FighterController, fp2: FighterController) -> void:
	bind_all_fighters([fp1, fp2])

func bind_all_fighters(roster: Array[FighterController]) -> void:
	# 撤销上一局持有的输入与动画，外部设置面板仍然拥有 _modal_blocked。
	touch_controls.reset_touches()
	for tween: Tween in [_result_tween, _result_rank_tween, _banner_tween]:
		if tween != null and tween.is_valid():
			tween.kill()
	_result_tween = null
	_result_rank_tween = null
	_banner_tween = null
	result_panel.hide()
	set_cutin_dim(false)
	banner_timer = 0.0
	banner_label.text = ""
	banner_label.scale = Vector2.ONE
	_melee_flash = 0.0
	_melee_prev_state = ""
	_melee_prev_step = 0
	_urgency = 0.0
	_bound_char_id = ""
	clear_domain_badges()
	domain_clash_bar.hide()
	clear_training_frames()
	update_training_stats(0.0, 0.0, 0.0)
	if GameState.mode != GameState.GameMode.TRAINING:
		set_training_visible(false)
	for card: Dictionary in skill_cards.values():
		var disc := card["disc"] as SkillDisc
		if is_instance_valid(disc):
			disc.update_cooldown(0.0, 0.0, false)
			disc.ult_ratio = 0.0
			disc.ult_full = false
			disc.critical_ult = false
			disc.silenced = false
	_reset_touch_ult_ready()
	_clear_events()
	_hit_directions.clear()
	if _edges != null:
		_edges.queue_redraw()
	set_spectator_hint("")
	_minimap_should_show = false
	if _minimap != null:
		_minimap.clear_snapshot()
	_refresh_minimap_visibility()
	_disconnect_fighters()
	_duel_target = null
	_duel_damage = 0.0
	_peak_combo = 0
	_domain_count = 0
	_domain_fired = false
	_elapsed = 0.0
	_on_combo_changed(0)
	_help_card.hide()
	_tip_card.hide()
	_refresh_touch_active()
	all_fighters = []
	for f in roster:
		if is_instance_valid(f) and not f.is_queued_for_deletion() and not all_fighters.has(f):
			all_fighters.append(f)
	touch_controls.set_target_switch_visible(all_fighters.size() > 2)
	if not NetworkManager.is_lan_active():
		_lan_status = ""
	_update_alive_caption(true)
	timer_label.queue_redraw()
	set_cinematic_ko(false)
	extra_fighters.clear()
	extra_bars.clear()
	_plates.clear()
	for box in [_plate_layer, extra_cards_box]:
		for child in box.get_children():
			child.hide()
			child.queue_free()
	_plate_layer.visible = all_fighters.size() > 2
	extra_cards_box.visible = all_fighters.size() > 2
	if all_fighters.size() < 2:
		p1 = null
		p2 = null
		_local_fighter = null
		_reset_combo_damage_state()
		_update_status_badges()
		_refresh_keybind_labels()
		return

	# 联机槽位以房主为准。只调整 HUD 副本，让本地玩家的蓝条和技能始终对应。
	_local_fighter = all_fighters[0]
	for f in all_fighters:
		if is_instance_valid(f) and f.is_local_player:
			_local_fighter = f
			break
	if all_fighters.size() > 2 and _local_fighter != all_fighters[0]:
		all_fighters[all_fighters.find(_local_fighter)] = all_fighters[0]
		all_fighters[0] = _local_fighter
	p1 = all_fighters[0]
	p2 = all_fighters[1]
	_reset_combo_damage_state()
	p1_ghost_val = -1.0; p2_ghost_val = -1.0
	p1_ghost_delay = 0.0; p2_ghost_delay = 0.0
	if p1_hp is CombatHealthBar:
		(p1_hp as CombatHealthBar).reset_state()
	if p2_hp is CombatHealthBar:
		(p2_hp as CombatHealthBar).reset_state()
	_bind_top_bar(p1, p1_name, p1_hp)
	_bind_top_bar(p2, p2_name, p2_hp)
	_update_status_badges()
	set_lock_mode(_local_fighter.lock_on)
	_local_fighter.combo_changed.connect(_on_combo_changed)
	if all_fighters.size() == 2:
		_duel_target = p2 if _local_fighter == p1 else p1
		_last_hp = _duel_target.hp
		_duel_target.hp_changed.connect(_track_duel_hp)
	_refresh_keybind_labels()

	if all_fighters.size() <= 2:
		return
	for f in all_fighters:
		if not is_instance_valid(f) or f.is_local_player:
			continue
		var prefix := "P%d" % (f.fighter_slot + 1)
		if GameState.match_format == GameState.MatchFormat.TEAM_2V2:
			prefix = "友" if f.team_id == _local_fighter.team_id else "敌"
		var plate := OverheadPlate.new(f, "%s·%s" % [prefix, GameState.get_char(f.char_id)["short"]], _fighter_color(f))
		_plate_layer.add_child(plate)
		_plates.append(plate)
		if f != p1 and f != p2:
			_add_extra_card(f)

func _add_extra_card(f: FighterController) -> void:
	extra_fighters.append(f)
	var color := _fighter_color(f)
	var card := PanelContainer.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := StyleBoxFlat.new()
	st.bg_color = Color(0.04, 0.06, 0.13, 0.89)
	st.border_color = color
	st.set_border_width_all(1); st.set_corner_radius_all(6)
	st.content_margin_left = 8; st.content_margin_right = 8
	st.content_margin_top = 4; st.content_margin_bottom = 4
	card.add_theme_stylebox_override("panel", st)
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 2)
	var base_title := _fighter_title(f)
	var is_ko: bool = f.is_dead or f.hp <= 0.0
	var lb := Label.new()
	lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lb.add_theme_font_size_override("font_size", 12)

	# 槽底、白色延迟残影、主血条三层叠放：槽底常显，主血条背景透明避免遮住残影。
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(0, 8)
	wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var trough := ColorRect.new()
	trough.color = Color(0.045, 0.06, 0.10, 1.0)
	trough.set_anchors_preset(Control.PRESET_FULL_RECT)
	trough.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(trough)

	var bar := _make_bar(Color(0, 0, 0, 0), color, Vector2(0, 8))
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_meter(bar, f.hp, f.max_hp)
	var bar_bg := bar.get_theme_stylebox("background") as StyleBoxFlat
	if bar_bg != null:
		bar_bg.border_color = Color(1.0, 1.0, 1.0, 0.24)
		bar_bg.set_corner_radius_all(2)
	var bar_fill := bar.get_theme_stylebox("fill") as StyleBoxFlat
	if bar_fill != null:
		bar_fill.set_corner_radius_all(2)

	var ghost := _make_ghost_bar(Color(1.0, 1.0, 1.0, 0.96))
	ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ghost.custom_minimum_size = Vector2(0, 8)
	ghost.max_value = bar.max_value
	ghost.value = bar.value
	ghost.visible = false
	var ghost_fill := ghost.get_theme_stylebox("fill") as StyleBoxFlat
	if ghost_fill != null:
		ghost_fill.bg_color = Color(1.0, 1.0, 1.0, 0.96)
		ghost_fill.set_corner_radius_all(2)
	ghost.set_anchors_preset(Control.PRESET_FULL_RECT)
	bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	wrap.add_child(ghost)
	wrap.add_child(bar)

	vb.add_child(lb)
	vb.add_child(wrap)
	card.add_child(vb)
	extra_cards_box.add_child(card)
	var entry := {"fighter": f, "bar": bar, "ghost": ghost, "ghost_bar": ghost, "label": lb, "card": card, "title": base_title, "style": st, "color": color, "ghost_val": bar.value, "ghost_delay": 0.0, "ghost_last_hp": bar.value}
	extra_bars.append(entry)
	_update_extra_title(entry, f, is_ko)

func _update_extra_title(entry: Dictionary, f: FighterController, is_ko: bool) -> void:
	var suffix := ""
	if is_ko:
		suffix = " [KO]"
	elif f.silence_timer > 0.05:
		suffix = " [封]"
	elif f.overload_timer > 0.05:
		suffix = " [载]"
	elif f.shield_timer > 0.05:
		suffix = " [盾]"
	if entry.get("suffix") == suffix:
		return
	entry["suffix"] = suffix
	var label: Label = entry["label"]
	var card: Control = entry["card"]
	var color: Color = entry["color"]
	var accent := color.lightened(0.5)
	match suffix:
		" [封]": accent = Color("#FF697B")
		" [载]": accent = Color("#52D6FF")
		" [盾]": accent = Color("#8EF5DA")
	label.text = str(entry["title"]) + suffix
	label.add_theme_color_override("font_color", accent)
	card.modulate = Color(0.58, 0.62, 0.68, 0.72) if is_ko else Color.WHITE

func _update_plates() -> void:
	var cam := get_viewport().get_camera_3d()
	_plate_layer.visible = cam != null and not result_panel.visible
	if not _plate_layer.visible:
		return
	var occupied: Array[Rect2] = []
	for plate in _plates:
		var f := plate.fighter
		if not is_instance_valid(f) or not f.is_inside_tree() or f.is_dead or f.is_local_player:
			plate.hide()
			continue
		var anchor := f.global_position + Vector3.UP * 2.35
		if cam.is_position_behind(anchor):
			plate.hide()
			continue
		var point := _plate_layer.get_global_transform_with_canvas().affine_inverse() * cam.unproject_position(anchor)
		if not point.is_finite() or not Rect2(Vector2.ZERO, _plate_layer.size).has_point(point):
			plate.hide()
			continue
		var rect := Rect2((point - plate.size * Vector2(0.5, 1.0)).round(), plate.size)
		rect.position.x = clampf(rect.position.x, 0, _plate_layer.size.x - plate.size.x)
		# 同一视线上最多三张名牌，依次向上错开。
		for i in range(occupied.size()):
			for other in occupied:
				if rect.intersects(other):
					rect.position.y = other.position.y - plate.size.y - 2
		if rect.position.y < 0 or rect.end.x > _plate_layer.size.x:
			plate.hide()
			continue
		occupied.append(rect)
		plate.position = rect.position
		plate.update_health()
		plate.show()

## 观战轻量胶囊：text.strip_edges() 非空时显示，空串 / bind_all_fighters / result_panel 弹出自动隐藏
func set_spectator_hint(text: String) -> void:
	if _spectator_hint == null:
		return
	var clean := text.strip_edges()
	_spectator_hint.text = clean
	var can_show := not clean.is_empty() and (result_panel == null or not result_panel.visible)
	_spectator_hint.visible = can_show
	if can_show:
		_layout_spectator_hint()

## 自动避让布局：默认居中于顶部计时器正下方（y≈104），与 _stage_intro 重叠时下移避让，与雷达/摇杆重叠时侧移或下移避让
func _layout_spectator_hint() -> void:
	if _spectator_hint == null or not _spectator_hint.visible or _safe_root == null:
		return
	if result_panel != null and result_panel.visible:
		set_spectator_hint("")
		return
	var font := _spectator_hint.get_theme_font("font")
	var fs := _spectator_hint.get_theme_font_size("font_size")
	var tw := font.get_string_size(_spectator_hint.text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, fs).x if font != null else float(_spectator_hint.text.length() * fs)
	var w := clampf(tw + 28.0, 96.0, 420.0)
	var h := maxf(24.0, _spectator_hint.get_minimum_size().y)

	var obstacles: Array[Dictionary] = []
	if is_instance_valid(_stage_intro) and _stage_intro.is_visible_in_tree() and _stage_intro.modulate.a > 0.02:
		obstacles.append({"rect": _stage_intro.get_global_rect(), "down": true})
	if _minimap != null and _minimap.is_visible_in_tree():
		obstacles.append({"rect": _minimap.get_global_rect(), "down": false})
	if touch_controls != null and touch_controls.is_visible_in_tree() and touch_controls.controls_active:
		var sc: Vector2 = touch_controls.get_global_transform_with_canvas() * touch_controls.get_stick_center()
		var sr := MobileTouchControls.STICK_RADIUS + 12.0
		obstacles.append({"rect": Rect2(sc - Vector2(sr, sr), Vector2(sr * 2.0, sr * 2.0)), "down": false})

	var parent_rect := _safe_root.get_global_rect()
	var gx := parent_rect.get_center().x - w * 0.5
	var gy := parent_rect.position.y + 104.0
	var margin := 6.0
	for _pass in range(8):
		var hit_any := false
		for ob in obstacles:
			var r: Rect2 = ob["rect"]
			if Rect2(gx, gy, w, h).grow(margin).intersects(r):
				hit_any = true
				if bool(ob["down"]) or r.get_center().y < gy + h:
					gy = maxf(gy, r.end.y + margin)
				elif r.get_center().x < gx + w * 0.5:
					gx = r.end.x + margin
				else:
					gx = r.position.x - margin - w
		gx = clampf(gx, parent_rect.position.x + 8.0, maxf(parent_rect.position.x + 8.0, parent_rect.end.x - w - 8.0))
		if not hit_any:
			break

	var local_tl: Vector2 = _safe_root.get_global_transform().affine_inverse() * Vector2(gx, gy)
	_spectator_hint.offset_left = local_tl.x - _safe_root.size.x * 0.5
	_spectator_hint.offset_right = _spectator_hint.offset_left + w
	_spectator_hint.offset_top = local_tl.y
	_spectator_hint.offset_bottom = local_tl.y + h

func _place_fan_disc(parent_ctrl: Control, disc: SkillDisc, center_off_from_br: Vector2, d: float) -> void:
	if disc.get_parent() != parent_ctrl:
		parent_ctrl.add_child(disc)
	disc.custom_minimum_size = Vector2(d, d)
	disc.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	disc.offset_left = center_off_from_br.x - d * 0.5
	disc.offset_right = center_off_from_br.x + d * 0.5
	disc.offset_top = center_off_from_br.y - d * 0.5
	disc.offset_bottom = center_off_from_br.y + d * 0.5
	disc._layout_labels()

func _make_fan_disc(parent_ctrl: Control, slot: String, d: float, center_off: Vector2, acc: Color, acc2: Color, bg: Color) -> SkillDisc:
	var disc := SkillDisc.new(d, acc, acc2, bg)
	disc.name = "SkillDisc_%s" % slot
	disc.slot_id = slot
	disc.is_ult = (slot == "F")
	_place_fan_disc(parent_ctrl, disc, center_off, d)
	skill_cards[slot] = {
		"panel": disc,
		"style": disc.style,
		"title": disc.title,
		"sub": disc.sub,
		"key_label": disc.key_label,
		"disc": disc,
		"full_name": "",
	}
	return disc

## 小键位胶囊紧凑文本：动态读取 KeybindManager，如 [小4/左]、小5、小7、小6
func _format_disc_keys(action: String, max_items: int = 1) -> String:
	var s := KeybindManager.format_action_compact(action, max_items)
	return s.replace("左键", "左").replace("右键", "右").replace("中键", "中")

## 技能短名排版：4 字技能名按 2×2 对称两行排布（如「思维 / 水弹」），过长名自动截断保护不越出圆盘
func _format_skill_name(raw: String) -> String:
	var s := raw.strip_edges()
	if s.length() <= 3:
		return s
	if s.length() <= 6:
		var cut := 2 if s.length() == 4 else int(ceil(float(s.length()) * 0.5))
		return s.substr(0, cut) + "\n" + s.substr(cut)
	return s.substr(0, 2) + "\n" + s.substr(2, 3)

func _fit_hint_bg() -> void:
	if _hint_bg == null or hint_line1 == null or hint_line2 == null:
		return
	var tw := maxf(hint_line1.get_minimum_size().x, hint_line2.get_minimum_size().x)
	var w := clampf(tw + 24.0, 240.0, 552.0)
	_hint_bg.offset_left = 24.0
	_hint_bg.offset_right = 24.0 + w

func _refresh_keybind_labels() -> void:
	# 触控模式下技能盘底部胶囊改用手游战斗微标（普攻=连击），退出触控立即还原 KeybindManager 键名
	var atk_key_txt := "连击" if _touch_mode_enabled else "[%s]" % _format_disc_keys("attack", 2)
	if melee_title_label:
		melee_title_label.text = atk_key_txt
	if melee_disc != null:
		melee_disc.key_text = atk_key_txt
		melee_disc.sync_now()

	var me := _local_fighter
	var char_info: Dictionary = {}
	if me and is_instance_valid(me):
		char_info = GameState.get_char(me.char_id)
		_bound_char_id = me.char_id

	var fallback_names := {"Q": "技能一", "E": "技能二", "R": "技能三", "F": "领域"}
	for slot in ["Q", "E", "R", "F"]:
		if not skill_cards.has(slot):
			continue
		var card: Dictionary = skill_cards[slot]
		var action: String = str(SLOT_ACTIONS.get(slot, ""))
		var disc: SkillDisc = card.get("disc") as SkillDisc

		var full_name := str(fallback_names.get(slot, slot))
		var cd_max := 8.0
		var sd: Dictionary = {}
		if not char_info.is_empty():
			var skills: Dictionary = char_info.get("skills", {})
			sd = skills.get(slot, {})
			full_name = str(sd.get("name", full_name))
			cd_max = float(sd.get("cd", 8.0))
		var key_txt := _format_disc_keys(action, 1)
		if _touch_mode_enabled:
			key_txt = _touch_disc_text(slot, float(sd.get("cost", 0.0)), disc)
		if disc != null:
			disc.key_text = key_txt
		var key_lb: Label = card.get("key_label") as Label
		if key_lb != null:
			key_lb.text = key_txt
		card["full_name"] = full_name
		if disc != null:
			disc.skill_name = "领域" if slot == "F" else _format_skill_name(full_name)
			if slot == "E" or slot == "R":
				var tooltip_name := full_name
				if slot == "E":
					var label := full_name
					if not char_info.is_empty():
						label = str(Feel.get_skill_profile(_bound_char_id, slot).get("label", full_name))
					disc.ready_name = _format_skill_name(label)
					if label != full_name and not label.is_empty():
						tooltip_name += "（%s）" % label
				disc.tooltip_text = "%s · %s" % [_format_disc_keys(action, 2), tooltip_name]
				disc.mouse_filter = Control.MOUSE_FILTER_IGNORE if _touch_mode_enabled else Control.MOUSE_FILTER_PASS
			disc.base_cd = maxf(cd_max, 0.5) if is_finite(cd_max) else 0.5
			disc.cd_total = maxf(disc.base_cd, disc.cd_value)
			disc.sync_now()

	if hint_line1:
		hint_line1.text = "移动 %s%s%s%s · 跳/蹬墙 %s · 闪避 %s · 锁敌 %s · 切换 G/小+ · 视角 Alt+鼠标" % [
			KeybindManager.format_action_compact("move_forward", 1),
			KeybindManager.format_action_compact("move_left", 1),
			KeybindManager.format_action_compact("move_back", 1),
			KeybindManager.format_action_compact("move_right", 1),
			KeybindManager.format_action_compact("jump", 1),
			KeybindManager.format_action_compact("dodge", 2),
			KeybindManager.format_action_compact("lock_toggle", 2),
		]
	_refresh_lock_badge_text()
	if hint_line2:
		hint_line2.text = "普攻 %s · 技能 %s  %s  %s · 领域 %s" % [
			_format_disc_keys("attack", 2),
			_format_disc_keys("skill_q", 2),
			_format_disc_keys("skill_e", 2),
			_format_disc_keys("skill_r", 2),
			_format_disc_keys("skill_f", 2),
		]
	_fit_hint_bg()
	_refresh_cards(char_info)

## 格斗血条状态同步：护盾青白细框 / 濒死满能量「反杀领域!」徽标，并同步兼容字段残影值（真实残影在血条内部绘制）
func _sync_hp_visual_state(f: FighterController, hp_bar: ProgressBar, ghost_bar: ProgressBar, is_p1: bool) -> void:
	var cb := hp_bar as CombatHealthBar
	if cb == null:
		return
	cb.shield_active = f.shield_timer > 0.0
	cb.critical_ult_ready = f.hp > 0.0 and f.hp < f.max_hp * 0.28 and f.ult >= 100.0
	if is_p1:
		p1_ghost_val = cb.ghost_value
		p1_ghost_delay = 0.0
	else:
		p2_ghost_val = cb.ghost_value
		p2_ghost_delay = 0.0
	if ghost_bar != null and is_instance_valid(ghost_bar):
		ghost_bar.max_value = hp_bar.max_value
		ghost_bar.value = maxf(cb.ghost_value, 0.0)
		ghost_bar.visible = false

func _process(delta: float) -> void:
	if all_fighters.size() > 2:
		_update_alive_caption()
	if _touch_mode_enabled and _last_bgm_muted != AudioManager.bgm_muted:
		_refresh_touch_mute()
	_update_status_badges()
	if not _event_rows.is_empty():
		_update_events()
	ui_time += delta
	if _minimap != null and _minimap.visible:
		_minimap.anim_time = ui_time
		_minimap.queue_redraw()
	if _goal > 1 and all_fighters.size() <= 2:
		if _pop != Vector2.ZERO or _wins.x == _goal - 1 or _wins.y == _goal - 1:
			_pop = (_pop - Vector2.ONE * delta).max(Vector2.ZERO)
			timer_label.queue_redraw()
	_update_hover()
	_update_edges(delta)
	if p1 and is_instance_valid(p1):
		_set_meter(p1_hp, p1.hp, p1.max_hp)
		_set_meter(p1_mp, p1.mp, p1.max_mp)
		_set_meter(p1_ult, p1.ult, p1.max_ult)
		_sync_hp_visual_state(p1, p1_hp, p1_hp_ghost, true)
	if p2 and is_instance_valid(p2):
		_set_meter(p2_hp, p2.hp, p2.max_hp)
		_set_meter(p2_ult, p2.ult, p2.max_ult)
		_sync_hp_visual_state(p2, p2_hp, p2_hp_ghost, false)

	var me := _local_fighter
	if not _plates.is_empty():
		_update_plates()
	if _spectator_hint != null and _spectator_hint.visible:
		_layout_spectator_hint()
	if stamina_bar != null:
		var show_st := (me != null and is_instance_valid(me) and is_instance_valid(me.parkour) and me.parkour.stamina < 99.0)
		stamina_bar.visible = show_st
		if show_st:
			var stamina: float = me.parkour.stamina
			stamina_bar.value = stamina
			var tint := STAMINA_MINT
			if stamina < 25.0:
				tint = STAMINA_CORAL
			elif stamina < 45.0:
				tint = STAMINA_AMBER
			if _stamina_fill.bg_color != tint:
				_stamina_fill.bg_color = tint
	for eb in extra_bars:
		if not is_instance_valid(eb.get("fighter")) or not is_instance_valid(eb.get("bar")):
			if is_instance_valid(eb.get("card")):
				eb["card"].hide()
			continue
		var ef: FighterController = eb["fighter"]
		var ebar: ProgressBar = eb["bar"]
		if ef != null and is_instance_valid(ef):
			var mx := _meter_max(ef.max_hp)
			ebar.max_value = mx
			ebar.value = _meter_value(ef.hp, ef.max_hp)
			var eghost: ProgressBar = eb.get("ghost") as ProgressBar
			if eghost != null and is_instance_valid(eghost):
				var hp := ebar.value
				var prev_hp := float(eb.get("ghost_last_hp", hp))
				var ghost_val := float(eb.get("ghost_val", hp))
				var ghost_delay := float(eb.get("ghost_delay", 0.0))
				if hp > prev_hp + 0.001:
					# 任何回血/重置立即追上（即使残影仍高于新血量）
					ghost_val = hp
					ghost_delay = 0.0
				elif hp < prev_hp - 0.001:
					ghost_val = maxf(ghost_val, prev_hp)
					ghost_delay = OverheadPlate.GHOST_HANG
				ghost_delay = maxf(0.0, ghost_delay - delta)
				if ghost_delay <= 0.0 and ghost_val > hp + 0.01:
					ghost_val = move_toward(ghost_val, hp, maxf(mx * 1.6, 40.0) * delta)
				ghost_val = clampf(maxf(ghost_val, hp), 0.0, mx)
				eghost.max_value = mx
				eghost.value = ghost_val
				eghost.visible = ghost_val > hp + 0.01
				eb["ghost_val"] = ghost_val
				eb["ghost_delay"] = ghost_delay
				eb["ghost_last_hp"] = hp
			var is_ko: bool = ef.is_dead or ef.hp <= 0.0
			_update_extra_title(eb, ef, is_ko)
			var targeted := _is_locked_ui and is_instance_valid(me) and me.opponent == ef and not is_ko
			eb["style"].border_color = LOCK_COLOR if targeted else eb["color"]
	if me != null and is_instance_valid(me):
		var prop_count := int(me.combo_count)
		if prop_count != _combo_dmg_prop_count:
			_combo_dmg_prop_count = prop_count
			_sync_combo_damage(prop_count)
		else:
			_sync_combo_damage(_combo_dmg_count)
	else:
		_combo_dmg_prop_count = 0
		_sync_combo_damage(0)
	var ult_ready: bool = false
	var is_critical_ult: bool = false
	if me and is_instance_valid(me):
		var ult_char_switched := (not _touch_ult_char_id.is_empty() and me.char_id != _touch_ult_char_id) or (_touch_ult_fighter != null and me != _touch_ult_fighter) or me.char_id != _bound_char_id
		_touch_ult_fighter = me
		_touch_ult_char_id = me.char_id
		if me.char_id != _bound_char_id:
			_refresh_keybind_labels()

		# 普攻出招 / 连击高亮反馈：每次新一段起手与连击命中触发金青闪光与扩散锐环
		var in_atk: bool = me.state_name == "attack"
		if (in_atk and _melee_prev_state != "attack") or (in_atk and me.attack_step != _melee_prev_step):
			_melee_flash = 1.0
		_melee_prev_state = me.state_name
		_melee_prev_step = me.attack_step
		_melee_flash = maxf(0.0, _melee_flash - delta * 3.6)
		if melee_disc != null:
			melee_disc.attack_flash = maxf(_melee_flash, 0.45 if in_atk else 0.0)
			melee_disc.melee_active = in_atk or me.attack_combo_window > 0.0
			melee_disc.melee_step = me.attack_step
			melee_disc.anim_time = ui_time
			if _touch_mode_enabled and melee_disc.key_text != "连击":
				melee_disc.key_text = "连击"
			melee_disc.tick_visuals()

		var silence: bool = me.silence_timer > 0.0
		var skills_now: Dictionary = GameState.get_char(me.char_id).get("skills", {})
		for slot in ["Q", "E", "R", "F"]:
			if not skill_cards.has(slot):
				continue
			var card: Dictionary = skill_cards[slot]
			var disc: SkillDisc = card.get("disc") as SkillDisc
			if disc == null:
				continue
			var cd: float = float(me.cooldowns.get(slot, 0.0))
			cd = maxf(cd, 0.0) if is_finite(cd) else 0.0
			var sd: Dictionary = skills_now.get(slot, {})
			var cost: float = float(sd.get("cost", 0.0))
			disc.update_cooldown(cd, delta, slot != "F")
			disc.cd_total = maxf(disc.base_cd, cd)
			disc.silenced = silence
			disc.mp_enough = me.mp >= cost
			if slot == "F":
				var ult_req := float(sd.get("ult_req", 100.0))
				if not is_finite(ult_req) or ult_req <= 0.0:
					ult_req = 100.0
				var charge := _meter_value(me.ult, me.max_ult)
				disc.ult_ratio = charge / _meter_max(me.max_ult)
				disc.ult_full = charge >= ult_req
				disc.critical_ult = me.hp > 0.0 and me.hp < me.max_hp * 0.28 and me.ult >= 100.0
				if not ult_char_switched:
					# 与领域盘冷却/封禁状态联动：满能且冷却归零、未封禁可释放时才点亮触控外环
					ult_ready = disc.ult_full and cd <= 0.01 and not silence and not me.is_dead and not _cinematic and (result_panel == null or not result_panel.visible)
					is_critical_ult = ult_ready and me.hp > 0.0 and me.hp < me.max_hp * 0.28
			if _touch_mode_enabled:
				# 触控微标随战况实时刷新：Q/E/R 蓝耗，F 满能「可展开」/ 充能中「100能」
				var touch_txt := _touch_disc_text(slot, cost, disc)
				if disc.key_text != touch_txt:
					disc.key_text = touch_txt
			disc.anim_time = ui_time
			disc.tick_visuals()
	else:
		_touch_ult_fighter = null
		_touch_ult_char_id = ""
		_melee_flash = 0.0
		_melee_prev_state = ""
		_melee_prev_step = 0
		if melee_disc != null:
			melee_disc.attack_flash = 0.0
			melee_disc.melee_active = false
			melee_disc.anim_time = ui_time
			melee_disc.tick_visuals()
		for slot in ["Q", "E", "R", "F"]:
			if skill_cards.has(slot):
				var card0: Dictionary = skill_cards[slot]
				var d0: SkillDisc = card0.get("disc") as SkillDisc
				if d0 != null:
					d0.update_cooldown(0.0, delta, false)
					d0.ult_ratio = 0.0
					d0.ult_full = false
					d0.critical_ult = false
					d0.silenced = false
					d0.mp_enough = true
					d0.anim_time = ui_time
					d0.tick_visuals()

	if touch_controls != null and is_instance_valid(touch_controls) and touch_controls.has_method("set_ult_ready_state"):
		touch_controls.set_ult_ready_state(ult_ready, is_critical_ult)

	if banner_timer > 0.0:
		banner_timer -= delta
		if banner_timer <= 0.0:
			banner_label.text = ""

	# 全屏氛围暗角驱动
	if fx_mode != 0:
		fx_time += delta
		if fx_mode == 3:
			# 大招速度线闪烁：0.2s 柔和衰减
			fx_flash_left -= delta
			fx_intensity = clampf(fx_flash_left / 0.2, 0.0, 1.0)
			if fx_flash_left <= 0.0:
				fx_mode = 0
				fx_intensity = 0.0
		fx_mat.set_shader_parameter("u_mode", fx_mode)
		fx_mat.set_shader_parameter("u_intensity", fx_intensity)
		fx_mat.set_shader_parameter("u_time", fx_time)
		fx_rect.visible = fx_mode != 0 and fx_intensity > 0.001
	else:
		fx_rect.visible = false

func update_timer(sec: float) -> void:
	_elapsed = sec
	if is_instance_valid(_local_fighter):
		var fired := _local_fighter.cast_slot == "F" and _local_fighter.cast_fired
		if fired and not _domain_fired:
			_domain_count += 1
		_domain_fired = fired
	if NetworkManager.is_lan_active() or _caption_lan_active or _caption_scale != _get_arena_scale_mode():
		_refresh_stage_caption()
	var m := int(sec) / 60
	var s := int(sec) % 60
	timer_label.text = "%02d:%02d" % [m, s]

func push_event(text: String, accent: Color = Color("#72dfff")) -> void:
	if not is_node_ready() or result_panel.visible or text.strip_edges().is_empty():
		return
	if _event_rows.size() == 3:
		_drop_event()
	var pill := StyleBoxFlat.new()
	pill.bg_color = Color(0.035, 0.055, 0.10, 0.84)
	pill.set_corner_radius_all(11)
	pill.corner_radius_top_left = 3
	pill.corner_radius_bottom_left = 3
	pill.border_width_left = 3
	pill.border_color = accent
	pill.content_margin_left = 11
	pill.content_margin_right = 11
	var row := Label.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_font_size_override("font_size", 12)
	row.add_theme_stylebox_override("normal", pill)
	row.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.text = text.strip_edges().replace("\n", " ").replace("\r", " ")
	_event_feed.add_child(row)
	var width := minf(row.get_minimum_size().x, _event_feed.size.x)
	row.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.clip_text = true
	row.size = Vector2(width, 24)
	_event_rows.append(row)
	_event_times.append(Time.get_ticks_msec())
	_update_events()

func _drop_event() -> void:
	var row: Label = _event_rows.pop_front()
	_event_times.pop_front()
	if not is_instance_valid(row):
		return
	row.hide()
	row.queue_free()

func _clear_events() -> void:
	while not _event_rows.is_empty():
		_drop_event()

func _disconnect_fighters() -> void:
	if is_instance_valid(_local_fighter) and _local_fighter.combo_changed.is_connected(_on_combo_changed):
		_local_fighter.combo_changed.disconnect(_on_combo_changed)
	if is_instance_valid(_duel_target) and _duel_target.hp_changed.is_connected(_track_duel_hp):
		_duel_target.hp_changed.disconnect(_track_duel_hp)

func _exit_tree() -> void:
	_disconnect_fighters()
	_clear_events()
	for tween: Tween in [_ko_fade, _cutin_fade, _banner_tween, _result_tween, _result_rank_tween, _combo_tween, _combo_dmg_tween]:
		if tween != null and tween.is_valid():
			tween.kill()
	_ko_fade = null
	_cutin_fade = null
	_banner_tween = null
	_result_tween = null
	_result_rank_tween = null
	_combo_tween = null
	_combo_dmg_tween = null
	if is_instance_valid(KeybindManager) and KeybindManager.bindings_changed.is_connected(_refresh_keybind_labels):
		KeybindManager.bindings_changed.disconnect(_refresh_keybind_labels)
	if is_instance_valid(GameState) and GameState.touch_mode_changed.is_connected(_on_touch_mode_changed):
		GameState.touch_mode_changed.disconnect(_on_touch_mode_changed)
	if is_instance_valid(keybind_panel) and keybind_panel.visibility_changed.is_connected(_refresh_touch_active):
		keybind_panel.visibility_changed.disconnect(_refresh_touch_active)
	var vp := get_viewport()
	if is_instance_valid(vp) and vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.disconnect(_on_viewport_size_changed)
	_hit_directions.clear()
	# 复位三套遮罩状态位：HUD 被 remove_child 后若再次 add_child，不得带着旧暗场 / 特写 / 模态封锁重入。
	_cutin_dimmed = false
	_cinematic = false
	_modal_blocked = false

func _update_events() -> void:
	# 用同一时钟驱动入场和过期，避免慢动作拉长提示或留下定时器。
	var now := Time.get_ticks_msec()
	while not _event_times.is_empty() and now - _event_times[0] >= 3400:
		_drop_event()
	_event_feed.position.y = extra_cards_box.get_rect().end.y + 8 if extra_cards_box.visible else 118.0
	var y := 0.0
	for i in _event_rows.size():
		var row := _event_rows[i]
		if not is_instance_valid(row):
			continue
		var age := now - _event_times[i]
		var enter := smoothstep(0.0, 150.0, float(age))
		row.modulate.a = minf(enter, (3400 - age) / 150.0)
		row.position = Vector2(_event_feed.size.x - row.size.x + 12 * (1.0 - enter), y)
		y += row.size.y + 4.0
	_event_feed.size.y = maxf(0.0, y - 4.0)

func show_banner(txt: String, col: Color, dur: float) -> void:
	var caption := txt.strip_edges().to_upper()
	var is_round := caption.begins_with("ROUND ") or caption == "FINAL ROUND" or (caption.begins_with("第") and caption.contains("回合"))
	if is_round:
		_clear_events()
		set_cinematic_ko(false)
	elif txt.begins_with("阵法对顶"):
		push_event("双方领域对顶！", col)
	elif txt.begins_with("领域展开") and get_parent() is ArenaMain:
		var caster := (get_parent() as ArenaMain).get_domain_owner() as FighterController
		if is_instance_valid(caster):
			push_event("%s 展开「%s」" % [GameState.get_char(caster.char_id)["short"], GameState.get_domain(caster.char_id)["name"]], col)
		else:
			push_event(txt, col)
	elif txt.ends_with("退场！"):
		push_event(txt, col)
	var is_urgent := is_round or caption.contains("K.O") or caption.contains("KO") or caption.contains("VICTORY") or caption.contains("DEFEAT") or caption.contains("平局") or caption.contains("胜") or caption.contains("败")
	banner_label.text = txt
	# 领域特写暗场中压制普通领域播报（防与大招切入标题叠字透字），仅放行 KO/回合/胜负紧急横幅；暗场解除时统一恢复。
	banner_label.visible = (not _cutin_dimmed) or is_urgent
	banner_label.add_theme_color_override("font_color", Color("#ffda78") if is_round else col)
	_banner_tween = _pop_banner(banner_label, _banner_tween)
	banner_timer = dur

func _pop_banner(label: Label, previous: Tween) -> Tween:
	if previous:
		previous.kill()
	label.pivot_offset = label.size * 0.5
	label.scale = Vector2.ONE * 1.24
	var tween := label.create_tween().set_ignore_time_scale(true)
	tween.tween_property(label, "scale", Vector2.ONE, 0.2).from(Vector2.ONE * 1.24).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	return tween

func _winner_id(title: String, stats: Dictionary) -> String:
	if title in ["平局", "DRAW", "对手已断开连接"]:
		return ""
	if stats.has("winner_char_id"):
		return str(stats["winner_char_id"])
	# ArenaMain 取原始出场顺序的首名存活者，HUD 的列表已将本机玩家提前。
	var winner: FighterController
	for fighter in all_fighters:
		if not is_instance_valid(fighter) or fighter.is_dead:
			continue
		if winner and not GameState.are_allies(winner.team_id, fighter.team_id, GameState.match_format):
			return ""
		if not winner or fighter.fighter_slot < winner.fighter_slot:
			winner = fighter
	return winner.char_id if winner else ""

func _update_result_mvp(stats: Dictionary) -> void:
	_result_mvp.hide()
	if all_fighters.size() <= 2 and not stats.has("mvp_name"):
		return
	var supplied := str(stats.get("mvp_name", "")).strip_edges()
	var best: FighterController
	for fighter in all_fighters:
		if not is_instance_valid(fighter):
			continue
		if not supplied.is_empty() and supplied != GameState.get_char(fighter.char_id)["name"]:
			continue
		if not best or fighter.total_damage_dealt > best.total_damage_dealt or (
			fighter.total_damage_dealt == best.total_damage_dealt and fighter.max_combo_reached > best.max_combo_reached):
			best = fighter
	if supplied.is_empty():
		if not best or all_fighters.size() <= 2:
			return
		supplied = GameState.get_char(best.char_id)["name"]
	var damage := str(roundi(best.total_damage_dealt)) if best else "—"
	var combo := str(best.max_combo_reached) if best else "—"
	if stats.has("mvp_name"):
		damage = str(stats.get("mvp_damage", damage))
		combo = str(stats.get("mvp_combo", combo))
	_result_mvp.text = "MVP · %s（伤害 %s / 连击 %s）" % [supplied, damage, combo]
	_result_mvp.show()

func show_result(title: String, sub: String, stats: Dictionary = {}) -> void:
	_reset_touch_ult_ready()
	# 结算卡是本局最终态：显式解除 KO 特写与领域暗场，避免技能圆盘残留半透明暗化 / 横幅被钳制。
	set_cinematic_ko(false)
	set_cutin_dim(false)
	_help_card.hide()
	_tip_card.hide()
	set_spectator_hint("")
	_rematch.disabled = NetworkManager.is_lan_active()
	_rematch.tooltip_text = "联机请返回大厅重新开局" if _rematch.disabled else ""
	_result_stats.visible = not stats.is_empty() or is_instance_valid(_local_fighter)
	var seconds := int(stats.get("match_time", stats.get("duration", _elapsed)))
	_stat_values[0].text = "%02d:%02d" % [seconds / 60, seconds % 60]
	_stat_values[1].text = str(stats.get("max_combo", _peak_combo))
	# HP signals lack attacker attribution. Never credit other players' damage in group fights.
	var estimate := "≈%d" % roundi(_duel_damage) if is_instance_valid(_duel_target) else "—"
	var raw_dmg: Variant = stats.get("damage_dealt", stats.get("total_damage", estimate))
	_stat_values[2].text = str(roundi(float(raw_dmg))) if typeof(raw_dmg) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(raw_dmg)) else str(raw_dmg)
	_stat_values[2].tooltip_text = "按对手累计掉血估算，含环境伤害" if _stat_values[2].text.begins_with("≈") else ""
	_stat_values[3].text = str(stats.get("domain_count", stats.get("domain_casts", _domain_count)))
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	result_title.text = title
	result_sub.text = sub
	var quotes: Array = VICTORY_QUOTES.get(_winner_id(title, stats), [])
	_result_quote.text = "" if quotes.is_empty() else "“%s”" % quotes.pick_random()
	_result_quote.visible = not quotes.is_empty()
	_update_result_mvp(stats)
	# 综合战绩评级：胜负 × 剩余血量 × 最大连击 × 累计伤害 × 领域展开次数
	var rank_combo := int(stats.get("max_combo", _peak_combo))
	var rank_damage := _parse_stat_number(_stat_values[2].text)
	var rank_domains := int(stats.get("domain_count", stats.get("domain_casts", _domain_count)))
	_apply_result_rank(_compute_result_rank(title, sub, rank_combo, rank_damage, rank_domains))
	var half_height := 155 + 54
	if _result_mvp.visible:
		half_height += 23
	result_panel.offset_top = -half_height
	result_panel.offset_bottom = half_height
	result_panel.visible = true
	_refresh_air_badge_visibility()
	_refresh_minimap_visibility()
	_refresh_touch_active()
	_result_tween = _pop_banner(result_title, _result_tween)
	# 落章弹入：1.55× → 1.0×（等面板完成本帧布局后取到中心轴点再启动）
	_result_rank_stamp.pivot_offset = _result_rank_stamp.size * 0.5
	_result_rank_stamp.scale = Vector2.ONE * 1.55
	_result_rank_stamp.modulate = Color.WHITE
	call_deferred("_animate_rank_stamp")

func _parse_stat_number(raw: String) -> float:
	var cleaned := raw.strip_edges().replace("≈", "").replace(",", "").replace("%", "").replace("—", "").replace("-", "")
	if cleaned.is_empty():
		return 0.0
	return maxf(cleaned.to_float(), 0.0)

## 综合战绩评级（委托 MatchHistory 单源公式，与战绩历史 100% 同口径）。
func _compute_result_rank(title: String, sub: String, combo: int, damage: float, domains: int) -> String:
	var s := sub.strip_edges().to_lower()
	var t := title.strip_edges().to_lower()
	var is_draw := s.contains("平") or s.contains("draw") or t.contains("平") or t.contains("draw")
	var is_loss := (not is_draw) and (
		s.contains("败") or s.contains("负") or s.contains("输")
		or s.contains("lose") or s.contains("loss") or s.contains("defeat") or s.contains("fail")
		or t.contains("败") or t.contains("负") or t.contains("lose") or t.contains("defeat")
	)
	var has_hp := false
	var hp_ratio := 0.0
	if is_instance_valid(_local_fighter) and _local_fighter.max_hp > 0.0:
		has_hp = true
		hp_ratio = _meter_value(_local_fighter.hp, _local_fighter.max_hp) / _meter_max(_local_fighter.max_hp)
	var outcome := "平" if is_draw else ("负" if is_loss else "胜")
	return HistoryStore.compute_result_rank(outcome, has_hp, hp_ratio, combo, damage, domains)

func _apply_result_rank(rank_key: String) -> void:
	if _result_rank_stamp == null:
		return
	var style: Dictionary = RESULT_RANK_STYLES.get(rank_key, RESULT_RANK_STYLES["B"])
	var col: Color = style["color"]
	_result_rank_stamp.set_rank(rank_key, str(style["epithet"]), col)
	_result_rank_stamp.show()

func _animate_rank_stamp() -> void:
	if not is_inside_tree():
		return
	if _result_rank_stamp == null or not is_instance_valid(_result_rank_stamp):
		return
	if result_panel == null or not result_panel.visible:
		return
	if _result_rank_tween != null and _result_rank_tween.is_valid():
		_result_rank_tween.kill()
	_result_rank_stamp.pivot_offset = _result_rank_stamp.size * 0.5
	_result_rank_stamp.scale = Vector2.ONE * 1.55
	_result_rank_stamp.modulate = Color.WHITE
	_result_rank_tween = create_tween().set_ignore_time_scale(true)
	_result_rank_tween.tween_property(_result_rank_stamp, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

func set_lock_mode(is_locked: bool) -> void:
	_is_locked_ui = is_locked
	if is_instance_valid(touch_controls):
		touch_controls.set_lock_state(is_locked)
	_refresh_lock_badge_text()

## 连跳 / 空闪豆点：● 可用 ○ 已消耗，落地瞬间由信号亮回。初始默认 2/2 与 1/1。
func update_air_charges(jumps_left: int, max_jumps: int, air_dashes_left: int, max_air_dashes: int) -> void:
	if air_badge == null or air_badge_label == null:
		return
	var mj: int = clampi(max_jumps, 0, 6)
	var jl: int = clampi(jumps_left, 0, mj)
	var md: int = clampi(max_air_dashes, 0, 6)
	var dl: int = clampi(air_dashes_left, 0, md)
	var jump_dots := ""
	for i in range(mj):
		jump_dots += "●" if i < jl else "○"
	var dash_dots := ""
	for i in range(md):
		dash_dots += "●" if i < dl else "○"
	air_badge_label.text = ("连跳 %s  空闪 %s" % [jump_dots, dash_dots]) if md > 0 else ("连跳 %s" % jump_dots)
	air_badge_label.add_theme_color_override("font_color", Color(1.0, 0.82, 0.45) if jl == 0 else Color(0.80, 0.92, 1.0))
	# 外框三态：全部耗尽琥珀警示 / 仅剩空闪柔和青金 / 其余（含回满）清透蓝。文本格式保持不变。
	if air_badge_style != null:
		var border := AIR_BORDER_FULL
		if jl == 0 and dl == 0:
			border = AIR_BORDER_EMPTY
		elif jl == 0:
			border = AIR_BORDER_DASH_ONLY
		air_badge_style.border_color = border
	_refresh_air_badge_visibility()

## 隐藏 HUD（KO 特写由 _combat 整体淡出）/ 结算卡 / 领域特写暗场时自动跟随隐藏。
func _refresh_air_badge_visibility() -> void:
	if air_badge == null:
		return
	air_badge.visible = not _cutin_dimmed and not _cinematic and (result_panel == null or not result_panel.visible)

func _refresh_lock_badge_text() -> void:
	if lock_badge == null or lock_badge_label == null:
		return
	var k_txt := KeybindManager.format_action_compact("lock_toggle", 2)
	var st: StyleBoxFlat = lock_badge.get_theme_stylebox("panel") as StyleBoxFlat
	if _is_locked_ui:
		lock_badge_label.text = "[%s] 已锁定对手" % k_txt
		lock_badge_label.add_theme_color_override("font_color", Color(1.0, 0.90, 0.45))
		if st != null:
			st.bg_color = Color(0.14, 0.10, 0.03, 0.92)
			st.border_color = Color(1.0, 0.84, 0.30, 0.92)
	else:
		lock_badge_label.text = "[%s] 自由朝向" % k_txt
		lock_badge_label.add_theme_color_override("font_color", Color(0.62, 0.94, 1.0))
		if st != null:
			st.bg_color = Color(0.04, 0.11, 0.16, 0.92)
			st.border_color = Color(0.35, 0.85, 1.0, 0.92)

## 阵法对顶拉锯条：
##   active=false 时隐藏；balance 范围 -1.0..+1.0（+1 为 P1 拉满，-1 为 P2 拉满，0 五五开）
func update_domain_clash(active: bool, p1_name_txt: String, p2_name_txt: String, p1_col: Color, p2_col: Color, balance: float, time_left: float) -> void:
	if domain_clash_bar == null:
		return
	domain_clash_bar.visible = active
	if active:
		domain_clash_bar.set_state(p1_name_txt, p2_name_txt, p1_col, p2_col, balance, time_left)

func clear_domain_badges() -> void:
	if is_instance_valid(p1_domain_badge):
		p1_domain_badge.hide()
	if is_instance_valid(p2_domain_badge):
		p2_domain_badge.hide()

## ArenaMain 同时传入结界类型和长描述。对顶时只有领域名，原样保留。
func _compact_domain_text(text: String) -> String:
	match text:
		"已脱离封闭结界范围":
			return "结界外"
		"已脱离开放领域范围":
			return "领域外"
	if text.begins_with("【") and text.ends_with("】阵主"):
		return "阵主"
	# 圈内提示只留实际效果，例如「算力碾压 · 过载缓速」。
	return text.get_slice(" · ", 1) if text.contains(" · ") else text

## 按真实槽位匹配顶部两名角色，兼容联机视角和重新排序的 HUD。
func set_domain_badge(slot: int, text: String, col: Color, time_left: float = -1.0, barrier_tag: String = "") -> void:
	var badge: PanelContainer
	if is_instance_valid(p1) and p1.fighter_slot == slot:
		badge = p1_domain_badge
	elif is_instance_valid(p2) and p2.fighter_slot == slot:
		badge = p2_domain_badge
	else:
		return
	if not is_instance_valid(badge):
		return
	var lb := badge.get_node_or_null("DomainText") as Label
	if text.is_empty() or lb == null:
		badge.visible = false
		return
	var urgent := time_left > 0.0 and time_left <= 1.25
	var st: StyleBoxFlat = badge.get_theme_stylebox("panel") as StyleBoxFlat
	if st != null:
		var bg := Color(col.r * 0.16, col.g * 0.16, col.b * 0.16, 0.94)
		var border := Color("#FFB84D") if urgent else Color(col.r, col.g, col.b, 0.95)
		if st.bg_color != bg:
			st.bg_color = bg
		if st.border_color != border:
			st.border_color = border
	var display := text
	if not barrier_tag.is_empty():
		display = "[%s] %s" % [barrier_tag, _compact_domain_text(text)]
	if time_left >= 0.0:
		display += " · %.1fs" % maxf(0.0, time_left)
	_set_header_text(lb, display)
	var font_color := Color("#FFE3A3") if urgent else col.lightened(0.58)
	if lb.get_theme_color("font_color") != font_color:
		lb.add_theme_color_override("font_color", font_color)
	badge.visible = true

## 全屏氛围暗角（供主场景调用，均为低光污染边缘效果）：
##   "ban"       被封禁沉默时屏幕四周淡淡猩红警戒边闪烁
##   "overload"  算力碾压信息过载时低亮度青紫边缘脉冲 + 极轻扫描线
##   "ult_flash" 大招释放瞬间 0.2s 边缘速度线闪烁（最大 alpha 0.28，自动衰减）
##   "billing"   按量计费：深青金双层细框边缘脉动
##   "audit"     合规审查：暗红金双层细框边缘脉动
##   "none"      关闭
func set_screen_fx(fx_type: String, intensity: float = 1.0) -> void:
	match fx_type:
		"ban":
			fx_mode = 1
			fx_intensity = clampf(intensity, 0.0, 1.0)
		"overload":
			fx_mode = 2
			fx_intensity = clampf(intensity, 0.0, 1.0)
		"ult_flash":
			fx_mode = 3
			fx_intensity = clampf(intensity, 0.0, 1.0)
			fx_flash_left = 0.2
		"billing":
			fx_mode = 4
			fx_intensity = clampf(intensity, 0.0, 1.0)
		"audit":
			fx_mode = 5
			fx_intensity = clampf(intensity, 0.0, 1.0)
		_:
			fx_mode = 0
			fx_intensity = 0.0
	fx_rect.visible = fx_mode != 0 and fx_intensity > 0.001


func _gold_frame(fill: Color, padding: int) -> StyleBoxFlat:
	var frame := StyleBoxFlat.new()
	frame.bg_color = fill
	frame.border_color = Color("#b89657")
	frame.set_border_width_all(1)
	frame.set_corner_radius_all(6)
	frame.content_margin_left = padding * 2
	frame.content_margin_right = padding * 2
	frame.content_margin_top = padding
	frame.content_margin_bottom = padding
	return frame

func _action_button(caption: String) -> Button:
	var button := Button.new()
	button.text = caption
	button.focus_mode = Control.FOCUS_NONE
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_color", Color("#ffe2a3"))
	button.add_theme_stylebox_override("normal", _gold_frame(Color("#121725e8"), 4))
	button.add_theme_stylebox_override("hover", _gold_frame(Color("#514022"), 4))
	button.add_theme_stylebox_override("pressed", _gold_frame(Color("#78522f"), 4))
	return button

func _request_settings() -> void:
	_help_card.hide()
	AudioManager.play("ui_click")
	settings_requested.emit()

func _card_box(panel: PanelContainer, width: int) -> VBoxContainer:
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _gold_frame(Color("#0c111ef0"), 12))
	panel.hide()
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.custom_minimum_size.x = width
	box.add_theme_constant_override("separation", 7)
	panel.add_child(box)
	return box

func _card_line(box: VBoxContainer, points: int, ink: Color) -> Label:
	var line := Label.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_size_override("font_size", points)
	line.add_theme_color_override("font_color", ink)
	box.add_child(line)
	return line

func _build_cards(root: Control) -> void:
	_tip_card = PanelContainer.new()
	root.add_child(_tip_card)
	var tip := _card_box(_tip_card, 342)
	_tip_title = _card_line(tip, 17, LOCK_COLOR)
	_tip_body = _card_line(tip, 15, Color.WHITE)
	_help_card = PanelContainer.new()
	_help_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var help_style := _gold_frame(Color("#0c111ef0"), 14)
	help_style.content_margin_left = 24
	help_style.content_margin_right = 24
	help_style.content_margin_top = 18
	help_style.content_margin_bottom = 18
	_help_card.add_theme_stylebox_override("panel", help_style)
	_help_card.hide()
	_modal_root.add_child(_help_card)
	_help_card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_help_card.grow_vertical = Control.GROW_DIRECTION_BOTH
	_help_card.resized.connect(_fit_hud_modals)
	_help_card.visibility_changed.connect(_refresh_touch_active)
	var guide := VBoxContainer.new()
	guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guide.custom_minimum_size.x = 660
	guide.add_theme_constant_override("separation", 6)
	_help_card.add_child(guide)
	var guide_hdr := HBoxContainer.new()
	guide.add_child(guide_hdr)
	var guide_title := Label.new()
	guide_title.text = "战斗速查  ·  [F1] / [Esc] 关闭"
	guide_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guide_title.add_theme_font_size_override("font_size", 20)
	guide_title.add_theme_color_override("font_color", LOCK_COLOR)
	guide_hdr.add_child(guide_title)
	var close_help_btn := _action_button("关闭")
	close_help_btn.pressed.connect(toggle_help_card)
	guide_hdr.add_child(close_help_btn)
	for slot in ["attack", "Q", "E", "R", "F"]:
		_skill_rows[slot] = [_card_line(guide, 15, LOCK_COLOR), _card_line(guide, 13, Color("#edf3ff"))]
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 1)
	sep.color = Color(0.86, 0.72, 0.36, 0.35)
	guide.add_child(sep)
	_help_keys = _card_line(guide, 13, Color("#9fdfff"))
	var crystal_tip := _card_line(guide, 12, Color("#ffe08a"))
	crystal_tip.name = "CrystalPickupTip"
	crystal_tip.text = "提示：打碎晶柱掉落黄(+能量) / 绿(+生命) / 蓝(+法力) 小晶石，走近即可拾取！"
	crystal_tip.autowrap_mode = TextServer.AUTOWRAP_OFF
	crystal_tip.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_help_card.anchor_left = 0.5
	_help_card.anchor_right = 0.5
	_help_card.anchor_top = 0.5
	_help_card.anchor_bottom = 0.5
	_help_card.offset_left = -354.0
	_help_card.offset_right = 354.0
	_help_card.offset_top = -205.0
	_help_card.offset_bottom = 205.0

func _refresh_cards(info: Dictionary) -> void:
	var domain: Dictionary = GameState.get_domain(_bound_char_id) if not info.is_empty() else {}
	var skills: Dictionary = info.get("skills", {})
	for slot in _skill_rows:
		var data: Dictionary = skills.get(slot, {})
		var action := str(SLOT_ACTIONS.get(slot, "attack"))
		var title := str(data.get("name", slot))
		var body := str(data.get("desc", "暂无技能说明"))
		if slot == "attack":
			title = str(data.get("name", "普攻"))
			body = str(data.get("desc", "连续出招打出四段体术，末段将对手击飞。"))
		elif slot == "F":
			title = "领域 · " + str(data.get("name", domain.get("name", "展开")))
			body = str(data.get("desc", domain.get("effect_tag", "蓄满能量后展开领域。")))
		var cost := str(data.get("cost", 0 if slot == "attack" else "—"))
		var cd := str(data.get("cd", 0 if slot == "attack" else "—"))
		var stats := "%s MP  ·  CD %s%s" % [cost, cd, "s" if cd != "—" else ""]
		if data.has("ult_req"):
			stats += "  ·  能量 %s" % data.ult_req
		_skill_rows[slot][0].text = "[%s]  %s    ·    %s" % [_format_disc_keys(action, 4), title, stats]
		_skill_rows[slot][1].text = body
	_help_keys.text = hint_line1.text + "\nEsc  菜单 / 设置    ·    F1  战斗速查"
	_hover_slot = ""

func help_card_visible() -> bool:
	return _help_card != null and _help_card.visible

func toggle_help_card() -> void:
	if result_panel.visible or KeybindManager.is_rebind_open or _modal_blocked or _cinematic or _cutin_dimmed:
		return
	_tip_card.hide()
	_help_card.visible = not _help_card.visible
	if _help_card.visible:
		_help_card.offset_left = -354.0
		_help_card.offset_right = 354.0
		_help_card.offset_top = -205.0
		_help_card.offset_bottom = 205.0
	_refresh_touch_active()

func _unhandled_input(event: InputEvent) -> void:
	if not visible or KeybindManager.is_rebind_open or result_panel.visible:
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		toggle_help_card()
		get_viewport().set_input_as_handled()

func _update_hover() -> void:
	if result_panel.visible or KeybindManager.is_rebind_open:
		_help_card.hide()
		_tip_card.hide()
		return
	# 圆盘保持鼠标穿透，按实际圆形判定悬停。
	if not _help_card.visible and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
		for slot in _skill_rows:
			var disc: SkillDisc = melee_disc if slot == "attack" else skill_cards[slot].disc
			var center := disc.size * 0.5
			if disc.visible and disc.get_local_mouse_position().distance_squared_to(center) <= center.x * center.x:
				if slot != _hover_slot:
					_hover_slot = slot
					_tip_title.text = _skill_rows[slot][0].text
					_tip_body.text = _skill_rows[slot][1].text
					_tip_card.reset_size()
				_tip_card.show()
				_tip_card.position = _edges.size - Vector2(278, 236) - _tip_card.size
				return
	_tip_card.hide()


func _update_edges(delta: float) -> void:
	var me := _local_fighter
	var active := is_instance_valid(me) and not me.is_dead and not result_panel.visible
	var low := active and me.hp > 0 and me.hp < me.max_hp * 0.25
	var was_active := _edges.visible
	_urgency = move_toward(_urgency, 1.0 if low else 0.0, delta * 5.0)
	if result_panel.visible:
		_hit_directions.clear()
	elif not _hit_directions.is_empty():
		for i in range(_hit_directions.size() - 1, -1, -1):
			var left := float(_hit_directions[i].get("remaining", 0.0)) - delta
			if left <= 0.0:
				_hit_directions.remove_at(i)
			else:
				_hit_directions[i]["remaining"] = left
	var has_hits := not _hit_directions.is_empty() and not result_panel.visible
	_edges.visible = (active and (_urgency > 0.0 or all_fighters.size() > 2)) or has_hits
	if _edges.visible or was_active:
		_edges.queue_redraw()

## 受击来袭方向屏边指示：投影攻击源水平方向到屏幕平面角度，最多 4 条，0.48s 线性淡出。
func show_hit_direction(attacker_world_pos: Vector3, heavy: bool = false) -> void:
	if not attacker_world_pos.is_finite() or (result_panel != null and result_panel.visible):
		return
	_hit_directions.append({
		"angle": _hit_direction_angle(attacker_world_pos),
		"remaining": HIT_DIRECTION_DURATION,
		"duration": HIT_DIRECTION_DURATION,
		"heavy": heavy,
		"source": attacker_world_pos,
	})
	while _hit_directions.size() > HIT_DIRECTION_MAX:
		_hit_directions.remove_at(0)
	if _edges != null:
		_edges.visible = true
		_edges.queue_redraw()

func _hit_direction_angle(attacker_world_pos: Vector3) -> float:
	var cam := get_viewport().get_camera_3d()
	var ref_pos := Vector3.ZERO
	if is_instance_valid(_local_fighter):
		ref_pos = _local_fighter.global_position
	elif cam != null:
		ref_pos = cam.global_position
	var rel := attacker_world_pos - ref_pos
	rel.y = 0.0
	var right_v := Vector3.RIGHT
	var fwd_v := Vector3.FORWARD
	if cam != null:
		var cb := cam.global_transform.basis
		right_v = Vector3(cb.x.x, 0.0, cb.x.z)
		fwd_v = Vector3(-cb.z.x, 0.0, -cb.z.z)
		right_v = right_v.normalized() if right_v.length_squared() > 0.00001 else Vector3.RIGHT
		fwd_v = fwd_v.normalized() if fwd_v.length_squared() > 0.00001 else Vector3.FORWARD
	if rel.length_squared() < 0.0001:
		rel = fwd_v
	return Vector2(rel.dot(right_v), -rel.dot(fwd_v)).angle()

func _draw_edges() -> void:
	var bounds := _edges.size
	if _urgency > 0.0:
		var alpha := _urgency * (0.14 + 0.07 * sin(ui_time * 5.0))
		for i in range(24):
			var inset := 1.0 + i * 2.0
			var strength := 1.0 if i == 0 else 0.72 * pow(1.0 - i / 24.0, 2.0)
			_edges.draw_rect(Rect2(Vector2.ONE * inset, bounds - Vector2.ONE * inset * 2.0), Color(0.95, 0.04, 0.14, alpha * strength), false, 2.0)
	_draw_hit_directions()
	var cam := get_viewport().get_camera_3d()
	if cam == null or all_fighters.size() <= 2 or not is_instance_valid(_local_fighter):
		return
	var center := bounds * 0.5
	var limit := center - Vector2(40, 148)
	var used: Array[Vector2] = []
	for f in all_fighters:
		if not is_instance_valid(f) or not f.is_inside_tree() or f == _local_fighter or f.is_dead or f.hp <= 0:
			continue
		if GameState.are_allies(_local_fighter.team_id, f.team_id, GameState.match_format):
			continue
		var target := f.global_position + Vector3.UP
		var dir: Vector2
		if cam.is_position_behind(target):
			# 背后投影会翻转，直接取相机坐标，正后方指向下沿。
			var local := cam.to_local(target)
			dir = Vector2(local.x, maxf(local.z, 0.01))
		else:
			var point := cam.unproject_position(target)
			if Rect2(Vector2.ZERO, bounds).has_point(point):
				continue
			dir = point - center
		dir = dir.normalized()
		var ratio := dir.abs() / limit
		var side := ratio.x > ratio.y
		var pos := center + dir / maxf(ratio.x, ratio.y)
		# 右侧避开队伍信息和技能轮，同方向敌人沿边错位。
		if side and dir.x > 0:
			pos.y = clampf(pos.y, 254, bounds.y - 306)
		elif not side and dir.y > 0:
			pos.x = minf(pos.x, bounds.x - 294)
		var step := Vector2.DOWN if side else Vector2.RIGHT
		if (pos - center).dot(step) > 0:
			step = -step
		for i in range(used.size()):
			for other in used:
				if pos.distance_squared_to(other) < 52 * 52:
					pos += step * 56
		if _lab.visible and _lab.get_global_rect().grow(36).has_point(pos):
			pos.y = _lab.get_global_rect().end.y + 20
		used.append(pos)
		_draw_enemy_marker(pos.round(), dir, _fighter_color(f), roundi(f.global_position.distance_to(_local_fighter.global_position)))

func _draw_hit_directions() -> void:
	if _hit_directions.is_empty() or _edges == null:
		return
	if result_panel != null and result_panel.visible:
		return
	var bounds := _edges.size
	if bounds.x < 16.0 or bounds.y < 16.0:
		bounds = get_viewport().get_visible_rect().size
	var center := bounds * 0.5
	var radius := minf(bounds.x, bounds.y) * 0.34
	if radius < 24.0:
		radius = 160.0
	for item in _hit_directions:
		var dur := maxf(float(item.get("duration", HIT_DIRECTION_DURATION)), 0.01)
		var alpha := clampf(float(item.get("remaining", 0.0)) / dur, 0.0, 1.0)
		if alpha <= 0.001:
			continue
		var heavy := bool(item.get("heavy", false))
		var ang := float(item.get("angle", 0.0))
		var half_span := 0.46 if heavy else 0.34
		var arc_w := 15.0 if heavy else 9.5
		var half_w := arc_w * 0.5
		var outline_col := Color(0.06, 0.015, 0.025, 0.92 * alpha)
		_edges.draw_arc(center, radius, ang - half_span - 0.025, ang + half_span + 0.025, 32, outline_col, arc_w + 5.0, true)
		var segs := 10
		var seg_step := (half_span * 2.0) / float(segs)
		var c_edge := Color(0.86, 0.12, 0.10) if heavy else Color(0.60, 0.05, 0.11)
		var c_core := Color(1.0, 0.86, 0.32) if heavy else Color(1.0, 0.68, 0.20)
		for i in range(segs):
			var a0 := ang - half_span + float(i) * seg_step
			var t := (float(i) + 0.5) / float(segs)
			var peak := 1.0 - absf(t - 0.5) * 2.0
			var col := c_edge.lerp(c_core, peak * peak)
			col.a = alpha
			_edges.draw_arc(center, radius, a0, a0 + seg_step + 0.006, 4, col, arc_w, true)
		if heavy:
			var gold_rim := Color(1.0, 0.86, 0.40, 0.96 * alpha)
			_edges.draw_arc(center, radius - half_w - 0.6, ang - half_span, ang + half_span, 28, gold_rim, 2.0, true)
			_edges.draw_arc(center, radius + half_w + 0.6, ang - half_span, ang + half_span, 28, gold_rim, 2.0, true)
		var dir_v := Vector2(cos(ang), sin(ang))
		var perp := Vector2(-dir_v.y, dir_v.x)
		var tip_in := 17.0 if heavy else 12.0
		var tip_a := center + dir_v * (radius - half_w - tip_in)
		var tip_b := center + dir_v * (radius + half_w + 2.0) + perp * (half_w + 5.0)
		var tip_c := center + dir_v * (radius + half_w + 2.0) - perp * (half_w + 5.0)
		var head_col := Color(1.0, 0.82, 0.30, alpha) if heavy else Color(0.86, 0.10, 0.12, alpha)
		_edges.draw_colored_polygon(PackedVector2Array([tip_a, tip_b, tip_c]), head_col)
		_edges.draw_polyline(PackedVector2Array([tip_a, tip_b, tip_c, tip_a]), outline_col, 2.0, true)
		for side_sign in [-1.0, 1.0]:
			var s := float(side_sign)
			var a_end: float = ang + half_span * s
			var p_dir := Vector2(cos(a_end), sin(a_end))
			var t_dir: Vector2 = Vector2(-sin(a_end), cos(a_end)) * s
			var base_c := center + p_dir * radius
			var wing_a := base_c - p_dir * half_w
			var wing_b := base_c + p_dir * half_w
			var wing_tip: Vector2 = base_c + t_dir * (13.0 if heavy else 9.5)
			var wing_col := Color(1.0, 0.76, 0.26, alpha) if heavy else Color(0.72, 0.06, 0.11, alpha)
			_edges.draw_colored_polygon(PackedVector2Array([wing_a, wing_b, wing_tip]), wing_col)
			_edges.draw_polyline(PackedVector2Array([wing_a, wing_b, wing_tip, wing_a]), outline_col, 1.8, true)

func _draw_enemy_marker(pos: Vector2, dir: Vector2, ink: Color, meters: int) -> void:
	var wing := dir.orthogonal() * 11.0
	var base := pos - dir * 8.0
	var arrow := PackedVector2Array([base + wing, pos + dir * 13.0, base - wing, pos - dir * 2.0, base + wing])
	_edges.draw_polyline(arrow, Color("#080c19"), 4, true)
	_edges.draw_colored_polygon(arrow.slice(0, 4), ink)
	var font := _edges.get_theme_default_font()
	var origin := pos + Vector2(-30, 30)
	var caption := "%dm" % meters
	_edges.draw_string_outline(font, origin, caption, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, 4, Color.BLACK)
	_edges.draw_string(font, origin, caption, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, ink.lightened(0.35))

# ====================== 圆形战术雷达小地图 ======================

## 更新圆形战术雷达（超大场 arena_r > 40m / 4P 混战 / 2v2 自动显示；标准 1v1 自动隐藏不挡视野）。
## domain_info: {"active": bool, "center": Vector3, "radius": float, "closed": bool, "color": Color}
## pickups: EnergyPickup 节点数组（读取 kind 与位置），也兼容 {"kind": String, "position": Vector3} 字典。
func update_minimap(arena_r: float, fighters: Array, local_f: Node, domain_info: Dictionary, pickups: Array) -> void:
	if _minimap == null:
		return
	var safe_r: float = maxf(arena_r, 1.0) if is_finite(arena_r) else 1.0

	# 解析本机玩家（优先调用方传入，其次 HUD 绑定的本地角色，最后按 is_local_player 兜底）
	var me: Object = null
	if local_f != null and is_instance_valid(local_f):
		me = local_f
	elif is_instance_valid(_local_fighter):
		me = _local_fighter
	if me == null and fighters != null:
		for f in fighters:
			if f is Object and is_instance_valid(f) and bool(f.get("is_local_player")):
				me = f
				break

	# 角色点位：0=本机（亮青+朝向三角），1=友军（翠绿），2=敌方（珊瑚红）
	var dots: Array[Dictionary] = []
	var roster_count := 0
	if fighters != null:
		for f in fighters:
			if not (f is Object) or not is_instance_valid(f):
				continue
			var fpos := Vector3.ZERO
			var fyaw := 0.0
			if f is Node3D:
				var n3 := f as Node3D
				if n3.is_inside_tree():
					fpos = n3.global_position
					fyaw = n3.global_rotation.y
				else:
					fpos = n3.position
					fyaw = n3.rotation.y
			else:
				var pv: Variant = f.get("global_position")
				if not (pv is Vector3):
					pv = f.get("position")
				if not (pv is Vector3):
					continue
				fpos = pv
				var yv: Variant = f.get("yaw")
				if yv != null:
					fyaw = float(yv)
			if not fpos.is_finite() or not is_finite(fyaw):
				continue
			roster_count += 1
			if bool(f.get("is_dead")):
				continue
			var hp_v: Variant = f.get("hp")
			if hp_v != null and float(hp_v) <= 0.0:
				continue
			var kind := 2
			if me != null and f == me:
				kind = 0
			elif me != null:
				var mt: Variant = me.get("team_id")
				var ft: Variant = f.get("team_id")
				if mt != null and ft != null and GameState.are_allies(int(mt), int(ft), GameState.match_format):
					kind = 1
			dots.append({"x": fpos.x, "z": fpos.z, "kind": kind, "yaw": fyaw})

	# 晶石点位：EnergyPickup（group "pickup"）或字典
	var gems: Array[Dictionary] = []
	if pickups != null:
		for p in pickups:
			if p == null or (p is Object and not is_instance_valid(p)):
				continue
			var ppos: Variant = null
			var pkind := "mp"
			if p is Node3D:
				var pn := p as Node3D
				if pn.is_queued_for_deletion() or not pn.visible:
					continue
				ppos = pn.global_position if pn.is_inside_tree() else pn.position
				var kv: Variant = pn.get("kind")
				if kv != null:
					pkind = str(kv)
			elif p is Dictionary:
				ppos = p.get("position", p.get("pos", p.get("global_position", null)))
				pkind = str(p.get("kind", "mp"))
			elif p is Object:
				ppos = p.get("global_position")
				if not (ppos is Vector3):
					ppos = p.get("position")
				var kv2: Variant = p.get("kind")
				if kv2 != null:
					pkind = str(kv2)
			if not (ppos is Vector3) or not ppos.is_finite():
				continue
			var pp: Vector3 = ppos
			gems.append({"x": pp.x, "z": pp.z, "kind": pkind})

	# 领域信息（active / center / radius / closed / color）
	var dom := {"active": false, "center": Vector3.ZERO, "radius": 0.0, "closed": true, "color": Color(1.0, 0.86, 0.48)}
	if not domain_info.is_empty():
		dom["active"] = bool(domain_info.get("active", false))
		var c_v: Variant = domain_info.get("center", Vector3.ZERO)
		if c_v is Vector3 and c_v.is_finite():
			dom["center"] = c_v
		var r_v: Variant = domain_info.get("radius", 0.0)
		dom["radius"] = maxf(float(r_v), 0.0) if (r_v is int or r_v is float) and is_finite(float(r_v)) else 0.0
		dom["active"] = dom["active"] and c_v is Vector3 and c_v.is_finite() and dom["radius"] > 0.0
		dom["closed"] = bool(domain_info.get("closed", true))
		var col_v: Variant = domain_info.get("color", null)
		if col_v is Color:
			dom["color"] = col_v

	_minimap.set_snapshot(safe_r, dom, dots, gems)
	# 默认显示条件：超大场（is_giant_radius）或 4P 混战 / 2v2 多人模式；标准 1v1 保持隐藏
	_minimap_should_show = GameState.is_giant_radius(safe_r) or roster_count > 2 or GameState.match_format == GameState.MatchFormat.TEAM_2V2
	_refresh_minimap_visibility()

## 雷达可见性：仅在满足显示条件且未被领域切入特写 / 结算卡遮挡时显示
func _refresh_minimap_visibility() -> void:
	if _minimap == null:
		return
	var blocked: bool = _cutin_dimmed or (result_panel != null and result_panel.visible)
	_minimap.visible = _minimap_should_show and not blocked
	if is_instance_valid(_lab):
		_lab.position.x = 44.0 + MinimapRadar.DIAMETER if _touch_mode_enabled and _minimap_should_show else 36.0
