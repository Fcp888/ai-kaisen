extends Control
## 多人战中的头顶名牌，独立追踪残影血量、角色主题细框及四角色机制状态指示。

const HudMeters = preload("res://scripts/ui/hud/HudMeters.gd")
const HudCharTheme = preload("res://scripts/ui/hud/HudCharTheme.gd")
const HudMechanicProbe = preload("res://scripts/ui/hud/HudMechanicProbe.gd")

const PLATE_SIZE := Vector2(82, 20)
const BAR_X := 2.0
const BAR_Y := 14.0
const BAR_W := 78.0
const BAR_H := 4.0
const GHOST_HANG := 0.25
const LOW_HP_RATIO := 0.28

const _BILL_CYAN := Color("#50DCFF")
const _BILL_GOLD := Color("#FFD466")
const _REFRACT_VIOLET := Color("#B678FF")
const _REFRACT_BURST := Color("#63F5FF")
const _AURA_MINT := Color("#5CF0BA")
const _DOT_OUTLINE := Color(0.01, 0.015, 0.03, 0.96)

var fighter: FighterController
var caption: String
var accent: Color
var health_px: int = -1
var ghost_px: int = -1
var ghost_value: float = -1.0
var status_badge: String = ""

var _last_hp: float = -1.0
var _ghost_delay: float = 0.0
var _cur_ratio: float = 0.0
var _ghost_ratio: float = 0.0
var _char_id: String = ""
var _bill_stacks: int = 0
var _refract_stacks: int = 0
var _aura_ratio: float = 0.0
var _aura_px: int = 0
var _speed_surge: bool = false
var _verdict_vuln: bool = false

var _drawn_health_px: int = -1
var _drawn_ghost_px: int = -1
var _drawn_badge: String = ""
var _drawn_low_hp: bool = false
var _drawn_char_id: String = ""
var _drawn_bill_stacks: int = 0
var _drawn_refract_stacks: int = 0
var _drawn_aura_px: int = 0
var _drawn_speed_surge: bool = false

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
	if _verdict_vuln:
		return "破"
	if _aura_ratio > 0.0:
		return "翼"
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
		_bill_stacks = 0
		_refract_stacks = 0
		_aura_ratio = 0.0
		_aura_px = 0
		_speed_surge = false
		_verdict_vuln = false
		if visible:
			hide()
		return false
	var mx: float = HudMeters.meter_max(fighter.max_hp)
	var hp: float = HudMeters.meter_value(fighter.hp, fighter.max_hp)
	if _last_hp < 0.0 or ghost_value < 0.0:
		_last_hp = hp
		ghost_value = hp
		_ghost_delay = 0.0
	elif hp < _last_hp - 0.001:
		ghost_value = maxf(ghost_value, _last_hp)
		_ghost_delay = GHOST_HANG
		_last_hp = hp
	elif hp > _last_hp + 0.001:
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

	var probe: Dictionary = HudMechanicProbe.probe_fighter(fighter)
	_char_id = str(probe.get("char_id", ""))
	_bill_stacks = int(probe.get("bill_stacks", 0))
	_refract_stacks = int(probe.get("refract_stacks", 0))
	_aura_ratio = float(probe.get("aura_ratio", 0.0))
	_aura_px = roundi(BAR_W * _aura_ratio)
	_speed_surge = bool(probe.get("speed_surge", false))
	_verdict_vuln = bool(probe.get("verdict_vuln", false))
	status_badge = _badge_char()

	var low_hp: bool = _cur_ratio > 0.0008 and _cur_ratio < LOW_HP_RATIO
	return health_px != _drawn_health_px or ghost_px != _drawn_ghost_px \
		or status_badge != _drawn_badge or low_hp != _drawn_low_hp \
		or _char_id != _drawn_char_id or _bill_stacks != _drawn_bill_stacks \
		or _refract_stacks != _drawn_refract_stacks or _aura_px != _drawn_aura_px \
		or _speed_surge != _drawn_speed_surge

func update_health() -> void:
	if _sync_state(0.0):
		queue_redraw()

func _badge_palette(tag: String) -> Array[Color]:
	if tag == "载":
		return [Color(0.27, 0.10, 0.03, 0.97), Color(1.0, 0.66, 0.26, 0.95), Color(1.0, 0.90, 0.68, 1.0)]
	if tag == "破":
		return [Color(0.32, 0.06, 0.07, 0.97), Color(1.0, 0.78, 0.34, 0.98), Color(1.0, 0.92, 0.66, 1.0)]
	if tag == "翼":
		return [Color(0.06, 0.19, 0.17, 0.97), Color(0.42, 0.95, 0.76, 0.96), Color(0.94, 1.0, 0.97, 1.0)]
	return [Color(0.20, 0.08, 0.30, 0.97), Color(0.78, 0.56, 1.0, 0.95), Color(0.95, 0.88, 1.0, 1.0)]

func _draw_mechanic_pips() -> void:
	var pip_y: float = BAR_Y - 1.5
	# 鲸鱼计费印记（左侧 1~3 颗迷你圆点，满层转金）
	if _bill_stacks > 0:
		var col: Color = _BILL_GOLD if _bill_stacks >= HudMechanicProbe.WHALE_MAX_STACKS else _BILL_CYAN
		for i: int in range(_bill_stacks):
			var px: float = BAR_X + 2.5 + float(i) * 4.6
			draw_circle(Vector2(px, pip_y), 1.9, _DOT_OUTLINE, true, -1.0, true)
			draw_circle(Vector2(px, pip_y), 1.25, col, true, -1.0, true)
	# Gemini 双星折射（右侧 1~4 颗迷你菱点，3+ 层青白预警）
	if _refract_stacks > 0:
		var rcol: Color = _REFRACT_BURST if _refract_stacks >= HudMechanicProbe.GEMINI_MAX_STACKS - 1 else _REFRACT_VIOLET
		for i: int in range(_refract_stacks):
			var rx: float = BAR_X + BAR_W - 2.5 - float(i) * 4.6
			var bg := PackedVector2Array([
				Vector2(rx, pip_y - 2.0), Vector2(rx + 2.0, pip_y),
				Vector2(rx, pip_y + 2.0), Vector2(rx - 2.0, pip_y),
			])
			var fg := PackedVector2Array([
				Vector2(rx, pip_y - 1.3), Vector2(rx + 1.3, pip_y),
				Vector2(rx, pip_y + 1.3), Vector2(rx - 1.3, pip_y),
			])
			draw_colored_polygon(bg, _DOT_OUTLINE)
			draw_colored_polygon(fg, rcol)

func _draw() -> void:
	var w: float = size.x
	var h: float = size.y
	if w < 8.0 or h < 8.0:
		return
	var font: Font = get_theme_default_font()
	var low_hp: bool = _cur_ratio > 0.0008 and _cur_ratio < LOW_HP_RATIO
	_drawn_health_px = health_px
	_drawn_ghost_px = ghost_px
	_drawn_badge = status_badge
	_drawn_low_hp = low_hp
	_drawn_char_id = _char_id
	_drawn_bill_stacks = _bill_stacks
	_drawn_refract_stacks = _refract_stacks
	_drawn_aura_px = _aura_px
	_drawn_speed_surge = _speed_surge

	var theme: Dictionary = HudCharTheme.of(_char_id)
	var border_col: Color = theme["border"]
	var sec_col: Color = theme["secondary"]
	if low_hp:
		border_col = border_col.lerp(Color(1.0, 0.24, 0.28, 0.96), 0.65)
	else:
		border_col = Color(border_col.r, border_col.g, border_col.b, 0.90)

	# 1) 深墨底槽 + 角色专属细框色 + 左端阵营/槽位识别条
	draw_rect(Rect2(Vector2.ZERO, Vector2(w, h)), Color(0.012, 0.016, 0.028, 0.92))
	draw_rect(Rect2(0.5, 0.5, w - 1.0, h - 1.0), border_col, false, 1.0)
	draw_rect(Rect2(1.5, 2.0, 2.0, 9.5), accent.darkened(0.08))
	draw_rect(Rect2(1.0, h - 2.2, 2.2, 1.2), Color(sec_col, 0.85))
	draw_rect(Rect2(w - 3.2, h - 2.2, 2.2, 1.2), Color(sec_col, 0.85))

	# 1b) 顶边极克制充盈/疾速细条（不遮挡名字与血条）
	if _aura_ratio > 0.001:
		var aw: float = maxf(2.0, BAR_W * _aura_ratio)
		draw_rect(Rect2(BAR_X, 1.0, aw, 1.3), _AURA_MINT)
	elif _speed_surge:
		draw_rect(Rect2(BAR_X, 1.0, BAR_W, 1.1), Color(_REFRACT_BURST, 0.85))

	# 2) 右侧极简 1 字状态徽标（封 > 载 > 破 > 翼）
	var badge_reserve: float = 0.0
	if status_badge != "":
		badge_reserve = 15.0
		var bx: float = w - 15.5
		var by: float = 1.5
		var bw: float = 13.0
		var bh: float = 11.0
		var pal: Array[Color] = _badge_palette(status_badge)
		draw_rect(Rect2(bx, by, bw, bh), pal[0])
		draw_rect(Rect2(bx, by, bw, bh), pal[1], false, 1.0)
		var b_base: float = by + (bh - font.get_height(10)) * 0.5 + font.get_ascent(10)
		draw_string(font, Vector2(bx, b_base), status_badge, HORIZONTAL_ALIGNMENT_CENTER, bw, 10, pal[2])

	# 3) 名字（紧凑黑描边，避开右侧徽标）
	var cap_w: float = w - 8.0 - badge_reserve
	draw_string_outline(font, Vector2(4.0, 10.6), caption, HORIZONTAL_ALIGNMENT_CENTER, cap_w, 10, 3, Color(0.01, 0.015, 0.03, 0.95))
	draw_string(font, Vector2(4.0, 10.6), caption, HORIZONTAL_ALIGNMENT_CENTER, cap_w, 10, accent.lightened(0.55))

	# 4) 底部血条：深墨槽 + 延迟白色掉血残影 + 双层高光主血条
	var cur_w: float = BAR_W * _cur_ratio
	var ghost_w: float = maxf(cur_w, BAR_W * _ghost_ratio)
	draw_rect(Rect2(BAR_X, BAR_Y, BAR_W, BAR_H), Color(0.035, 0.045, 0.072, 0.98))
	if ghost_w > cur_w + 0.05:
		draw_rect(Rect2(BAR_X, BAR_Y, ghost_w, BAR_H), Color(1.0, 1.0, 1.0, 0.96))
	if cur_w > 0.05:
		var bar_col: Color = accent.lerp(Color(1.0, 0.18, 0.22), 0.72) if low_hp else accent
		draw_rect(Rect2(BAR_X, BAR_Y, cur_w, BAR_H), bar_col.darkened(0.14))
		draw_rect(Rect2(BAR_X, BAR_Y, cur_w, 1.6), bar_col.lightened(0.42))

	# 5) 血条上缘迷你机制印记点阵（鲸鱼计费 / Gemini 折射）
	if _bill_stacks > 0 or _refract_stacks > 0:
		_draw_mechanic_pips()
