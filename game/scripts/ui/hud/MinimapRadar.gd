extends Control
## 圆形战术雷达小地图：124×124 暗蓝半透明毛玻璃圆盘 + 角色主题外环与方向棱角（MOUSE_FILTER_IGNORE）。
## 仅超大场（arena_r > 40m）或 4P / 2v2 多人模式自动显示，装饰与点位绘制委托 MinimapRadarDecor。

const Decor = preload("res://scripts/ui/hud/MinimapRadarDecor.gd")
const HudMechanicProbe = preload("res://scripts/ui/hud/HudMechanicProbe.gd")

const DIAMETER: float = 124.0
const CENTER: Vector2 = Vector2(62.0, 62.0)
const OUTER_R: float = 59.5
const MAP_R: float = 50.0
const PICKUP_COLORS: Dictionary = {
	"hp": Color(0.34, 0.98, 0.58),
	"ult": Color(1.0, 0.86, 0.32),
	"mp": Color(0.26, 0.64, 1.0),
}
const HEIGHT_STEP: float = 1.6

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
	var me: Object = _resolve_local(fighters, local_f, fallback)
	var dots: Array[Dictionary] = []
	var roster_count: int = _collect_fighters(fighters, me, dots)
	var gems: Array[Dictionary] = _collect_pickups(pickups)
	set_snapshot(safe_r, domain_info, dots, gems)
	return GameState.is_giant_radius(safe_r) or roster_count > 2 or GameState.match_format == GameState.MatchFormat.TEAM_2V2

static func _resolve_local(fighters: Array, local_f: Node, fallback: Node) -> Object:
	var me: Object = null
	if local_f != null and is_instance_valid(local_f):
		me = local_f
	elif is_instance_valid(fallback):
		me = fallback
	if me == null and fighters != null:
		for f: Variant in fighters:
			if f is Object and is_instance_valid(f) and bool((f as Object).get("is_local_player")):
				me = f as Object
				break
	return me

static func elevation_for(delta_y: float) -> int:
	if not is_finite(delta_y) or absf(delta_y) < HEIGHT_STEP:
		return 0
	return 1 if delta_y > 0.0 else -1

static func _collect_fighters(fighters: Array, me: Object, dots: Array[Dictionary]) -> int:
	# 角色点位：0=本机（亮青+朝向三角），1=友军（翠绿+色环），2=敌方（珊瑚红+色环/棱角）
	var roster_count: int = 0
	var local_y: float = NAN
	var target: Object = null
	if is_instance_valid(me) and bool(me.get("lock_on")) and not bool(me.get("is_dead")):
		var candidate: Variant = me.get("opponent")
		if candidate is Object and is_instance_valid(candidate):
			target = candidate as Object
	if fighters != null:
		for raw: Variant in fighters:
			if not (raw is Object) or not is_instance_valid(raw):
				continue
			var f: Object = raw as Object
			var fpos: Vector3 = Vector3.ZERO
			var fyaw: float = 0.0
			if f is Node3D:
				var n3: Node3D = f as Node3D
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
				fpos = pv as Vector3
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
			var kind: int = 2
			if me != null and f == me:
				kind = 0
				local_y = fpos.y
			elif me != null:
				var mt: Variant = me.get("team_id")
				var ft: Variant = f.get("team_id")
				if mt != null and ft != null and GameState.are_allies(int(mt), int(ft), GameState.match_format):
					kind = 1
			var probe: Dictionary = HudMechanicProbe.probe_fighter(f, me)
			var b_s: int = int(probe.get("bill_stacks", 0))
			var r_s: int = int(probe.get("refract_stacks", 0))
			var mark_stacks: int = b_s if b_s >= r_s else r_s
			var mark_kind: String = "bill" if (b_s > 0 and b_s >= r_s) else ("refract" if r_s > 0 else "")
			dots.append({
				"x": fpos.x, "y": fpos.y, "z": fpos.z, "kind": kind, "yaw": fyaw,
				"locked": kind == 2 and f == target,
				"char_id": str(probe.get("char_id", "")),
				"mark_stacks": mark_stacks, "mark_kind": mark_kind,
			})
	for dot: Dictionary in dots:
		dot["elevation"] = elevation_for(float(dot["y"]) - local_y)
	return roster_count

static func _collect_pickups(pickups: Array) -> Array[Dictionary]:
	var gems: Array[Dictionary] = []
	if pickups != null:
		for p: Variant in pickups:
			if p == null or (p is Object and not is_instance_valid(p)):
				continue
			var ppos: Variant = null
			var pkind: String = "mp"
			if p is Node3D:
				var pn: Node3D = p as Node3D
				if pn.is_queued_for_deletion() or not pn.visible:
					continue
				ppos = pn.global_position if pn.is_inside_tree() else pn.position
				var kv: Variant = pn.get("kind")
				if kv != null:
					pkind = str(kv)
			elif p is Dictionary:
				var pd: Dictionary = p as Dictionary
				ppos = pd.get("position", pd.get("pos", pd.get("global_position", null)))
				pkind = str(pd.get("kind", "mp"))
			elif p is Object:
				var po: Object = p as Object
				ppos = po.get("global_position")
				if not (ppos is Vector3):
					ppos = po.get("position")
				var kv2: Variant = po.get("kind")
				if kv2 != null:
					pkind = str(kv2)
			if not (ppos is Vector3) or not (ppos as Vector3).is_finite():
				continue
			var pp: Vector3 = ppos as Vector3
			gems.append({"x": pp.x, "z": pp.z, "kind": pkind})
	return gems

static func _domain_snapshot(domain_info: Dictionary) -> Dictionary:
	var dom: Dictionary = {"active": false, "center": Vector3.ZERO, "radius": 0.0, "closed": true, "color": Color(1.0, 0.86, 0.48)}
	if not domain_info.is_empty():
		dom["active"] = bool(domain_info.get("active", false))
		var c_v: Variant = domain_info.get("center", Vector3.ZERO)
		if c_v is Vector3 and (c_v as Vector3).is_finite():
			dom["center"] = c_v
		dom["closed"] = bool(domain_info.get("closed", true))
		var fallback: float = GameState.get_domain_radius(bool(dom["closed"])) if bool(dom["active"]) else 0.0
		var r_v: Variant = domain_info.get("radius", fallback)
		dom["radius"] = maxf(float(r_v), 0.0) if (r_v is int or r_v is float) and is_finite(float(r_v)) else 0.0
		dom["active"] = bool(dom["active"]) and c_v is Vector3 and (c_v as Vector3).is_finite() and float(dom["radius"]) > 0.0
		var col_v: Variant = domain_info.get("color", null)
		if col_v is Color:
			dom["color"] = col_v
	return dom

func set_snapshot(p_arena_r: float, p_domain: Dictionary, p_fighters: Array[Dictionary], p_pickups: Array[Dictionary]) -> void:
	var next_r: float = maxf(p_arena_r, 1.0) if is_finite(p_arena_r) else 1.0
	var dom: Dictionary = _domain_snapshot(p_domain)
	var col_v: Variant = dom.color
	var next_col: Color = Color(1.0, 0.86, 0.48)
	if col_v is Color and (col_v as Color).a > 0.01 and ((col_v as Color).r + (col_v as Color).g + (col_v as Color).b) > 0.12:
		next_col = col_v as Color
	var changed: bool = not is_equal_approx(arena_r, next_r) \
		or domain_active != bool(dom.active) \
		or domain_closed != bool(dom.closed) \
		or not is_equal_approx(domain_radius, float(dom.radius)) \
		or domain_center != dom.center \
		or domain_color != next_col \
		or fighter_dots != p_fighters \
		or pickup_dots != p_pickups
	arena_r = next_r
	domain_active = bool(dom.active)
	domain_center = dom.center
	domain_radius = float(dom.radius)
	domain_closed = bool(dom.closed)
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
	var off: Vector2 = Vector2(x, z) * (MAP_R / maxf(arena_r, 1.0))
	if limit >= 0.0 and off.length_squared() > limit * limit:
		off = off.normalized() * limit
	return CENTER + off

static func ring_half_angle(distance: float, radius: float) -> float:
	return Decor.ring_half_angle(distance, radius, MAP_R)

static func elevation_position(p: Vector2, direction: int, locked: bool) -> Vector2:
	var spacing: float = 11.5 if locked else 8.0
	var marker: Vector2 = p + Vector2.UP * float(direction) * spacing
	if marker.distance_to(CENTER) > OUTER_R - 7.0:
		marker = p + Vector2.RIGHT * (-spacing if p.x > CENTER.x else spacing)
	return marker

func _draw_contact(dot: Dictionary, locked: bool) -> void:
	var p: Vector2 = _map_world(float(dot.get("x", 0.0)), float(dot.get("z", 0.0)), MAP_R - 1.4)
	var elevation: int = int(dot.get("elevation", 0))
	var elev_pos: Vector2 = elevation_position(p, elevation, locked) if elevation != 0 else p
	Decor.draw_contact(self, p, dot, locked, anim_time, elev_pos)

func _draw() -> void:
	var local_dot: Dictionary = {}
	var locked_dot: Dictionary = {}
	for d: Dictionary in fighter_dots:
		var kind: int = int(d.get("kind", 2))
		if kind == 0:
			local_dot = d
		elif kind == 2 and bool(d.get("locked", false)):
			locked_dot = d

	# 1-3) 毛玻璃底盘 + 角色主题外环 + 十字微刻度
	Decor.draw_chassis(self, CENTER, OUTER_R, MAP_R, str(local_dot.get("char_id", "")))

	# 4) 领域覆盖层（位于角色层下方，偏心领域按真实圆心裁剪）
	if domain_active and domain_radius > 0.0:
		var dc: Vector2 = _map_world(domain_center.x, domain_center.z, -1.0)
		Decor.draw_domain(self, CENTER, MAP_R, dc, domain_radius * MAP_R / arena_r, domain_color, domain_closed, anim_time)
		if GameState.is_giant_radius(arena_r) and dc.distance_to(CENTER) <= MAP_R:
			draw_circle(dc, 2.3, Color(0.02, 0.05, 0.10, 0.88), true, -1.0, true)
			draw_circle(dc, 1.4, Color(1.0, 0.96, 0.78, 0.96), true, -1.0, true)

	# 5) 可拾取晶石
	for i: int in range(pickup_dots.size()):
		var g: Dictionary = pickup_dots[i]
		var gp: Vector2 = _map_world(float(g.get("x", 0.0)), float(g.get("z", 0.0)), MAP_R - 1.2)
		var gk: String = str(g.get("kind", "mp"))
		var gcol: Color = PICKUP_COLORS.get(gk, PICKUP_COLORS["mp"])
		var tw: float = 0.5 + 0.5 * sin(anim_time * 4.4 + float(i) * 1.9)
		draw_circle(gp, 3.4 + 0.5 * tw, Color(gcol.r, gcol.g, gcol.b, 0.18 + 0.14 * tw), true, -1.0, true)
		draw_circle(gp, 2.9, Color(0.012, 0.02, 0.04, 0.88), true, -1.0, true)
		draw_circle(gp, 1.95 + 0.2 * tw, gcol, true, -1.0, true)
		draw_circle(gp, 0.75, Color(1.0, 1.0, 1.0, 0.85), true, -1.0, true)

	# 6) 队友十字、敌方菱形（带专属色环与方向棱角），锁定目标与本机始终居顶
	for d: Dictionary in fighter_dots:
		var kind: int = int(d.get("kind", 2))
		if kind == 0 or (kind == 2 and bool(d.get("locked", false))):
			continue
		_draw_contact(d, false)
	if not locked_dot.is_empty():
		_draw_contact(locked_dot, true)
	if not local_dot.is_empty():
		var pos: Vector2 = Vector2(float(local_dot.get("x", 0.0)), float(local_dot.get("z", 0.0)))
		var lp: Vector2 = _map_world(pos.x, pos.y, MAP_R - 3.2)
		var out_of_domain: bool = domain_active and domain_radius > 0.0 \
			and pos.distance_to(Vector2(domain_center.x, domain_center.z)) > domain_radius
		Decor.draw_local_marker(self, lp, local_dot, out_of_domain, anim_time)
