extends Control
## 多人战中的头顶名牌，独立追踪残影血量及封禁、过载标记。

const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")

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

const LOW_HP_RATIO := 0.28

var _last_hp: float = -1.0
var _ghost_delay: float = 0.0
var _cur_ratio: float = 0.0
var _ghost_ratio: float = 0.0
var _drawn_health_px: int = -1
var _drawn_ghost_px: int = -1
var _drawn_badge: String = ""
var _drawn_low_hp: bool = false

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
	if _sync_state(delta) and visible:
		queue_redraw()

func _badge_char() -> String:
	if fighter == null or not is_instance_valid(fighter):
		return ""
	if fighter.silence_timer > 0.0:
		return "封"
	if fighter.overload_timer > 0.0:
		return "载"
	return ""

func _sync_state(delta: float) -> bool:
	if fighter == null or not is_instance_valid(fighter) or not fighter.is_inside_tree() or fighter.is_dead or fighter.hp <= 0.0:
		_last_hp = 0.0
		ghost_value = 0.0
		_ghost_delay = 0.0
		_cur_ratio = 0.0
		_ghost_ratio = 0.0
		health_px = 0
		ghost_px = 0
		status_badge = ""
		if visible:
			hide()
		return false
	var mx := HudMeters.meter_max(fighter.max_hp)
	var hp := HudMeters.meter_value(fighter.hp, fighter.max_hp)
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
		if ghost_value - hp <= 0.01:
			ghost_value = hp
	ghost_value = clampf(maxf(ghost_value, hp), 0.0, mx)

	_cur_ratio = clampf(hp / mx, 0.0, 1.0)
	_ghost_ratio = clampf(ghost_value / mx, 0.0, 1.0)
	health_px = roundi(BAR_W * _cur_ratio)
	ghost_px = roundi(BAR_W * _ghost_ratio)
	status_badge = _badge_char()
	var low_hp := _cur_ratio > 0.0008 and _cur_ratio < LOW_HP_RATIO
	return health_px != _drawn_health_px or ghost_px != _drawn_ghost_px \
		or status_badge != _drawn_badge or low_hp != _drawn_low_hp

func update_health() -> void:
	if _sync_state(0.0):
		queue_redraw()

func _draw() -> void:
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 8.0:
		return
	var font := get_theme_default_font()
	var low_hp := _cur_ratio > 0.0008 and _cur_ratio < LOW_HP_RATIO
	_drawn_health_px = health_px
	_drawn_ghost_px = ghost_px
	_drawn_badge = status_badge
	_drawn_low_hp = low_hp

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

	# 4) 底部血条：深墨槽 + 延迟白色掉血残影 + 双层高光主血条（低血转猩红便于 4P 混战集火）
	var cur_w := BAR_W * _cur_ratio
	var ghost_w := maxf(cur_w, BAR_W * _ghost_ratio)
	draw_rect(Rect2(BAR_X, BAR_Y, BAR_W, BAR_H), Color(0.035, 0.045, 0.072, 0.98))
	if ghost_w > cur_w + 0.05:
		draw_rect(Rect2(BAR_X, BAR_Y, ghost_w, BAR_H), Color(1.0, 1.0, 1.0, 0.96))
	if cur_w > 0.05:
		var bar_col := accent.lerp(Color(1.0, 0.18, 0.22), 0.72) if low_hp else accent
		draw_rect(Rect2(BAR_X, BAR_Y, cur_w, BAR_H), bar_col.darkened(0.14))
		draw_rect(Rect2(BAR_X, BAR_Y, cur_w, 1.6), bar_col.lightened(0.42))
