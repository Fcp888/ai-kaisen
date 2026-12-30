extends Control
## 圆形战术雷达小地图：124×124 暗蓝半透明毛玻璃圆盘 + 细金边（MOUSE_FILTER_IGNORE）。
## 仅超大场（arena_r > 40m）或 4P / 2v2 多人模式自动显示，提供场地边界、领域占比、晶石与敌我方位的一眼态势。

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
const LOCK_INK := Color("#FFDA78")
const DOT_EDGE := Color("#06101EF2")
const HEIGHT_STEP := 1.6
const _CARDINAL_DIRS := [Vector2(0.0, -1.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0), Vector2(-1.0, 0.0)]
const _DIAG_DIRS := [
	Vector2(0.70710678, -0.70710678),
	Vector2(0.70710678, 0.70710678),
	Vector2(-0.70710678, 0.70710678),
	Vector2(-0.70710678, -0.70710678),
]

var arena_r: float = GameState.ARENA_RADIUS
var domain_active: bool = false
var domain_center: Vector3 = Vector3.ZERO
var domain_radius: float = 0.0
var domain_closed: bool = true
var domain_color: Color = Color(1.0, 0.86, 0.48)
var fighter_dots: Array[Dictionary] = []
var pickup_dots: Array[Dictionary] = []
var anim_time: float = 0.0

var _tri_pts := PackedVector2Array()
var _diamond_pts := PackedVector2Array()

func _init() -> void:
	name = "TacticalMinimap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	custom_minimum_size = Vector2(DIAMETER, DIAMETER)
	size = Vector2(DIAMETER, DIAMETER)
	visible = false
	_tri_pts.resize(3)
	_diamond_pts.resize(4)

func layout_for_touch(enabled: bool) -> void:
	if enabled:
		set_anchors_preset(Control.PRESET_TOP_LEFT)
		offset_left = 30.0
		offset_right = 30.0 + DIAMETER
		offset_top = 128.0
		offset_bottom = 128.0 + DIAMETER
	else:
		set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		offset_left = 36.0
		offset_right = 36.0 + DIAMETER
		offset_top = -120.0 - DIAMETER
		offset_bottom = -120.0

## 把节点与字典归一为绘制快照。返回场地与人数条件，过场和结算遮挡由 HUD 处理。
func update_from_arena(radius: float, fighters: Array, local_f: Node, fallback: Node, domain_info: Dictionary, pickups: Array) -> bool:
	var safe_r: float = maxf(radius, 1.0) if is_finite(radius) else 1.0
	var me := _resolve_local(fighters, local_f, fallback)
	var dots: Array[Dictionary] = []
	var roster_count := _collect_fighters(fighters, me, dots)
	var gems := _collect_pickups(pickups)
	set_snapshot(safe_r, domain_info, dots, gems)
	return GameState.is_giant_radius(safe_r) or roster_count > 2 or GameState.match_format == GameState.MatchFormat.TEAM_2V2

static func _resolve_local(fighters: Array, local_f: Node, fallback: Node) -> Object:
	# 解析本机玩家（优先调用方传入，其次 HUD 绑定的本地角色，最后按 is_local_player 兜底）
	var me: Object = null
	if local_f != null and is_instance_valid(local_f):
		me = local_f
	elif is_instance_valid(fallback):
		me = fallback
	if me == null and fighters != null:
		for f in fighters:
			if f is Object and is_instance_valid(f) and bool(f.get("is_local_player")):
				me = f
				break
	return me

static func elevation_for(delta_y: float) -> int:
	if not is_finite(delta_y) or absf(delta_y) < HEIGHT_STEP:
		return 0
	return 1 if delta_y > 0.0 else -1

static func _collect_fighters(fighters: Array, me: Object, dots: Array[Dictionary]) -> int:
	# 角色点位：0=本机（亮青+朝向三角），1=友军（翠绿），2=敌方（珊瑚红）
	var roster_count := 0
	var local_y := NAN
	var target: Object = null
	if is_instance_valid(me) and bool(me.get("lock_on")) and not bool(me.get("is_dead")):
		var candidate: Variant = me.get("opponent")
		if candidate is Object and is_instance_valid(candidate):
			target = candidate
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
				local_y = fpos.y
			elif me != null:
				var mt: Variant = me.get("team_id")
				var ft: Variant = f.get("team_id")
				if mt != null and ft != null and GameState.are_allies(int(mt), int(ft), GameState.match_format):
					kind = 1
			dots.append({
				"x": fpos.x, "y": fpos.y, "z": fpos.z, "kind": kind, "yaw": fyaw,
				"locked": kind == 2 and f == target,
			})
	# 本机未必位于数组开头。只保存数值快照，角色离场时无需管理节点引用。
	for dot in dots:
		dot["elevation"] = elevation_for(float(dot["y"]) - local_y)
	return roster_count

static func _collect_pickups(pickups: Array) -> Array[Dictionary]:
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
	return gems

static func _domain_snapshot(domain_info: Dictionary) -> Dictionary:
	# 领域信息（active / center / radius / closed / color）
	var dom := {"active": false, "center": Vector3.ZERO, "radius": 0.0, "closed": true, "color": Color(1.0, 0.86, 0.48)}
	if not domain_info.is_empty():
		dom["active"] = bool(domain_info.get("active", false))
		var c_v: Variant = domain_info.get("center", Vector3.ZERO)
		if c_v is Vector3 and c_v.is_finite():
			dom["center"] = c_v
		dom["closed"] = bool(domain_info.get("closed", true))
		# 保留权威快照的实际半径。仅在活动领域缺少半径时，按本次形态补全。
		var fallback := GameState.get_domain_radius(dom["closed"]) if dom["active"] else 0.0
		var r_v: Variant = domain_info.get("radius", fallback)
		dom["radius"] = maxf(float(r_v), 0.0) if (r_v is int or r_v is float) and is_finite(float(r_v)) else 0.0
		dom["active"] = dom["active"] and c_v is Vector3 and c_v.is_finite() and dom["radius"] > 0.0
		var col_v: Variant = domain_info.get("color", null)
		if col_v is Color:
			dom["color"] = col_v
	return dom

func set_snapshot(p_arena_r: float, p_domain: Dictionary, p_fighters: Array[Dictionary], p_pickups: Array[Dictionary]) -> void:
	var next_r := maxf(p_arena_r, 1.0) if is_finite(p_arena_r) else 1.0
	var dom := _domain_snapshot(p_domain)
	var col_v: Variant = dom.color
	var next_col := Color(1.0, 0.86, 0.48)
	if col_v is Color and (col_v as Color).a > 0.01 and ((col_v as Color).r + (col_v as Color).g + (col_v as Color).b) > 0.12:
		next_col = col_v
	var changed: bool = not is_equal_approx(arena_r, next_r) \
		or domain_active != dom.active \
		or domain_closed != dom.closed \
		or not is_equal_approx(domain_radius, float(dom.radius)) \
		or domain_center != dom.center \
		or domain_color != next_col \
		or fighter_dots != p_fighters \
		or pickup_dots != p_pickups
	arena_r = next_r
	domain_active = dom.active
	domain_center = dom.center
	domain_radius = dom.radius
	domain_closed = dom.closed
	domain_color = next_col
	fighter_dots = p_fighters
	pickup_dots = p_pickups
	if changed and visible:
		queue_redraw()

func clear_snapshot() -> void:
	if not domain_active and domain_closed and domain_radius == 0.0 and domain_center == Vector3.ZERO \
			and fighter_dots.is_empty() and pickup_dots.is_empty():
		return
	domain_active = false
	domain_closed = true
	domain_radius = 0.0
	domain_center = Vector3.ZERO
	fighter_dots = []
	pickup_dots = []
	if visible:
		queue_redraw()

func _map_world(x: float, z: float, limit: float = MAP_R) -> Vector2:
	var off := Vector2(x, z) * (MAP_R / maxf(arena_r, 1.0))
	if limit >= 0.0 and off.length_squared() > limit * limit:
		off = off.normalized() * limit
	return CENTER + off

## 从指向场心的方向向两侧展开的可见半角。外扩波纹与实体边界须分别裁剪。
static func ring_half_angle(distance: float, radius: float) -> float:
	if radius <= 0.0 or distance >= MAP_R + radius:
		return 0.0
	if distance + radius <= MAP_R:
		return PI
	if distance + MAP_R <= radius:
		return 0.0
	var cos_half := (distance * distance + radius * radius - MAP_R * MAP_R) / (2.0 * distance * radius)
	return acos(clampf(cos_half, -1.0, 1.0))

func _draw_domain(dc: Vector2, dr: float) -> void:
	var dist := dc.distance_to(CENTER)
	if dist >= MAP_R + dr:
		return
	var pulse := 0.5 + 0.5 * sin(anim_time * 4.0)
	var fill := Color(domain_color, 0.16 if domain_closed else 0.07 + 0.05 * pulse)
	var axis := (CENTER - dc).angle()
	var half_arc := ring_half_angle(dist, dr)
	var start := axis - half_arc
	var span := half_arc * 2.0
	if dist + dr <= MAP_R:
		draw_circle(dc, dr, fill, true, -1.0, true)
	elif dist + MAP_R <= dr:
		# 领域边界完全在场外，整张地图都在圈内。
		draw_circle(CENTER, MAP_R, fill, true, -1.0, true)
		return
	else:
		# 两圆相交：沿领域弧和场地弧围出交集，仅描领域弧。
		var chord := (dist * dist + dr * dr - MAP_R * MAP_R) / (2.0 * dist)
		var map_half := acos(clampf((dist - chord) / MAP_R, -1.0, 1.0))
		var lens := PackedVector2Array()
		var steps := maxi(2, ceili(span * 12.0))
		var map_steps := maxi(2, ceili(map_half * 24.0))
		for i in range(steps):
			lens.append(dc + Vector2.from_angle(start + span * i / steps) * dr)
		for i in range(map_steps):
			lens.append(CENTER + Vector2.from_angle(axis + PI - map_half + 2.0 * map_half * i / map_steps) * MAP_R)
		if half_arc > 0.001 and map_half > 0.001:
			draw_colored_polygon(lens, fill)
	var bright := domain_color.lerp(Color.WHITE, 0.32)
	if domain_closed:
		# 封闭结界：双层实壁（深托底 + 高亮实线 + 内侧细反光），一眼区别于开放虚环。
		draw_arc(dc, dr, start, start + span, 76, DOT_EDGE, 4.2, true)
		draw_arc(dc, dr, start, start + span, 76, Color(bright, 0.99), 2.4, true)
		if dr > 5.0:
			var inner_half := ring_half_angle(dist, dr - 2.8)
			if inner_half > 0.001:
				draw_arc(dc, dr - 2.8, axis - inner_half, axis + inner_half, 64, Color(1.0, 1.0, 1.0, 0.32), 1.0, true)
	else:
		# 标准场居中开放时两圆恰好重合，波纹改向内收，避免盖住外圈刻度。
		var wave := 0.5 - 0.5 * cos(anim_time * TAU / 1.8)
		var wave_r := dr + (1.0 + 2.5 * wave) * (-1.0 if dr >= MAP_R and dist < 3.4 else 1.0)
		var wave_half := ring_half_angle(dist, wave_r)
		if wave_half > 0.001:
			draw_arc(dc, wave_r, axis - wave_half, axis + wave_half, 76, Color(bright, 0.52 - 0.36 * wave), 1.4, true)
		var count := maxi(1, roundi(span * dr / 7.5))
		var step := span / count
		var dash_col := Color(bright, 0.74 + 0.26 * pulse)
		for i in range(count):
			var a := start + step * i
			var b := a + step * 0.54
			draw_arc(dc, dr, a, b, 5, DOT_EDGE, 3.4, true)
			draw_arc(dc, dr, a, b, 5, dash_col, 2.0, true)

static func elevation_position(p: Vector2, direction: int, locked: bool) -> Vector2:
	var spacing := 11.5 if locked else 8.0
	var marker := p + Vector2.UP * direction * spacing
	if marker.distance_to(CENTER) > OUTER_R - 7.0:
		# 靠近盘边时移到侧面，三角仍保持向上或向下。
		marker = p + Vector2.RIGHT * (-spacing if p.x > CENTER.x else spacing)
	return marker

func _draw_elevation(p: Vector2, direction: int, locked: bool, col: Color) -> void:
	var marker := elevation_position(p, direction, locked)
	var tip := Vector2.UP * direction
	var fill_col := col.lightened(0.54)
	for layer in range(2):
		var r := 4.6 if layer == 0 else 3.0
		_tri_pts[0] = marker + tip * r
		_tri_pts[1] = marker + Vector2.RIGHT * r - tip * r * 0.65
		_tri_pts[2] = marker - Vector2.RIGHT * r - tip * r * 0.65
		draw_colored_polygon(_tri_pts, DOT_EDGE if layer == 0 else fill_col)

func _draw_contact(dot: Dictionary, locked: bool) -> void:
	var p := _map_world(float(dot.get("x", 0.0)), float(dot.get("z", 0.0)), MAP_R - 1.4)
	var ally := int(dot.get("kind", 2)) == 1
	var col := ALLY_COLOR if ally else ENEMY_COLOR
	if ally:
		draw_circle(p, 4.8, DOT_EDGE, true, -1.0, true)
		draw_line(p + Vector2.LEFT * 3.3, p + Vector2.RIGHT * 3.3, col, 2.3, true)
		draw_line(p + Vector2.UP * 3.3, p + Vector2.DOWN * 3.3, col, 2.3, true)
	else:
		for layer in range(2):
			var r := 5.3 if layer == 0 else 3.7
			_diamond_pts[0] = p + Vector2.UP * r
			_diamond_pts[1] = p + Vector2.RIGHT * r
			_diamond_pts[2] = p + Vector2.DOWN * r
			_diamond_pts[3] = p + Vector2.LEFT * r
			draw_colored_polygon(_diamond_pts, DOT_EDGE if layer == 0 else col)
	if locked:
		var radius := 7.1 + 0.45 * sin(anim_time * 5.0)
		for i in range(4):
			var angle := (i + 0.5) * PI * 0.5
			draw_arc(p, radius, angle - 0.50, angle + 0.50, 9, DOT_EDGE, 3.6, true)
			draw_arc(p, radius, angle - 0.50, angle + 0.50, 9, LOCK_INK, 1.8, true)
	var elevation := int(dot.get("elevation", 0))
	if elevation != 0:
		_draw_elevation(p, elevation, locked, col)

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
	for dir in _CARDINAL_DIRS:
		var tangent: Vector2 = dir.orthogonal()
		draw_line(c + dir * (MAP_R - 3.4), c + dir * (MAP_R + 2.6), Color(0.98, 0.88, 0.58, 0.92), 1.7, true)
		draw_line(c + dir * (MAP_R + 4.1) - tangent * 1.9, c + dir * (MAP_R + 4.1) + tangent * 1.9, Color(0.98, 0.88, 0.58, 0.72), 1.3, true)
	for d2 in _DIAG_DIRS:
		draw_line(c + d2 * (MAP_R - 1.8), c + d2 * (MAP_R + 1.8), Color(0.72, 0.86, 1.0, 0.34), 1.0, true)
	draw_circle(c, 1.1, Color(0.70, 0.86, 1.0, 0.34), true, -1.0, true)

	# 4) 场心参考圈与领域标记均在角色层下方，偏心领域按真实圆心裁剪。
	if domain_active and domain_radius > 0.0:
		var dc := _map_world(domain_center.x, domain_center.z, -1.0)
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

	# 6) 队友十字、敌方菱形。锁定框压在其他敌人之上，本机朝向始终可见。
	var local_dot: Dictionary = {}
	var locked_dot: Dictionary = {}
	for d in fighter_dots:
		var kind := int(d.get("kind", 2))
		if kind == 0:
			local_dot = d
		elif kind == 2 and bool(d.get("locked", false)):
			locked_dot = d
		else:
			_draw_contact(d, false)
	if not locked_dot.is_empty():
		_draw_contact(locked_dot, true)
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
		_tri_pts[0] = lp + fwd * 10.9
		_tri_pts[1] = lp + fwd * 2.4 + side * 4.6
		_tri_pts[2] = lp + fwd * 2.4 - side * 4.6
		draw_colored_polygon(_tri_pts, Color(0.01, 0.016, 0.03, 0.92))
		_tri_pts[0] = lp + fwd * 9.4
		_tri_pts[1] = lp + fwd * 3.2 + side * 3.3
		_tri_pts[2] = lp + fwd * 3.2 - side * 3.3
		draw_colored_polygon(_tri_pts, LOCAL_COLOR)
		draw_circle(lp, 4.2, Color(0.01, 0.016, 0.03, 0.92), true, -1.0, true)
		draw_circle(lp, 2.9, LOCAL_COLOR, true, -1.0, true)
		draw_circle(lp, 1.2, Color(1.0, 1.0, 1.0, 0.92), true, -1.0, true)
