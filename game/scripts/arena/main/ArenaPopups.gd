extends RefCounted
## 飘字保留在所属场景中。按镜头平面避让，命中后只读取表现数据，不回写战斗结果。

const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const POOL := &"_combat_popup_pool"
const CLASH_SHOWN := &"_combat_clash_shown"
const INK := Color(0.012, 0.018, 0.046, 1.0)
const STYLES := {
	"light":     {"font": 58, "priority": 10, "amp": 0.12, "dur": 0.72, "rise": 1.48, "color": Color.WHITE},
	"beam":      {"font": 49, "priority": 9,  "amp": 0.08, "dur": 0.56, "rise": 1.22, "color": Color("#c5f7ff")},
	"heavy":     {"font": 78, "priority": 12, "amp": 0.32, "dur": 0.86, "rise": 1.72, "color": Color("#ffcb50")},
	"launch":    {"font": 80, "priority": 13, "amp": 0.36, "dur": 0.90, "rise": 2.35, "color": Color("#d1a3ff")},
	"burst":     {"font": 96, "priority": 14, "amp": 0.45, "dur": 0.98, "rise": 1.94, "color": Color("#ff683c")},
	"counter":   {"font": 90, "priority": 16, "amp": 0.42, "dur": 0.95, "rise": 1.78, "color": Color("#ff637e")},
	"guard":     {"font": 64, "priority": 11, "amp": 0.10, "dur": 0.74, "rise": 1.08, "color": Color("#82edff")},
	"perfect":   {"font": 84, "priority": 16, "amp": 0.35, "dur": 0.98, "rise": 1.68, "color": Color("#fff08a")},
	"heal":      {"font": 70, "priority": 13, "amp": 0.18, "dur": 0.94, "rise": 1.62, "color": Color("#64ffb2")},
	"shield":    {"font": 70, "priority": 13, "amp": 0.16, "dur": 0.92, "rise": 1.30, "color": Color("#65cbff")},
	"clash":     {"font": 90, "priority": 17, "amp": 0.30, "dur": 1.12, "rise": 1.35, "color": Color("#ffd678")},
	"status":    {"font": 72, "priority": 13, "amp": 0.20, "dur": 0.88, "rise": 1.40},
}


static func fan_axis(arena: ArenaMain) -> Vector3:
	if ArenaMain._live(arena.camera):
		var cam_x := arena.camera.global_transform.basis.x
		cam_x.y = 0.0
		if cam_x.is_finite() and cam_x.length_squared() > 0.0001:
			return cam_x.normalized()
	return Vector3.RIGHT


static func lateral_busy(arena: ArenaMain, lateral: float) -> bool:
	for d in arena.dmg_labels:
		if absf(float(d.lateral) - lateral) < 0.01 and float(d.age) < float(d.dur) * 0.45:
			return true
	return false


static func next_slot(arena: ArenaMain) -> int:
	var now := Time.get_ticks_msec()
	var count: int = ArenaMain.POPUP_FAN_OFFSETS.size()
	if arena.dmg_labels.is_empty() or now - arena._popup_last_spawn_ms > ArenaMain.POPUP_FAN_RESET_MSEC:
		arena._popup_slot_idx = 0
	var slot: int = arena._popup_slot_idx % count
	arena._popup_slot_idx = (slot + 1) % count
	arena._popup_last_spawn_ms = now
	return slot


static func _acquire(arena: ArenaMain) -> Label3D:
	# 高负载时先让淡出的连射和普攻让位，池中节点始终挂在 arena 下。
	while arena.dmg_labels.size() >= ArenaMain.POPUP_MAX_ACTIVE:
		var retire := 0
		var lowest := INF
		for i in arena.dmg_labels.size():
			var old: Dictionary = arena.dmg_labels[i]
			var score := float(old.get("priority", 10)) - 8.0 * float(old.age) / float(old.dur)
			if score < lowest:
				retire = i
				lowest = score
		var entry: Dictionary = arena.dmg_labels.pop_at(retire)
		if ArenaMain._live(entry.node):
			return entry.node as Label3D
		arena._retire_fx(entry.node)
	var pool: Array = arena.get_meta(POOL, [])
	while not pool.is_empty():
		var cached: Variant = pool.pop_back()
		if ArenaMain._live(cached):
			return cached as Label3D
		arena._retire_fx(cached)
	var lb := Label3D.new()
	lb.pixel_size = ArenaMain.POPUP_PIXEL_SIZE
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.no_depth_test = true
	lb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	arena.add_child(lb)
	return lb


static func register_popup(arena: ArenaMain, lb: Label3D, d: Dictionary) -> void:
	while arena.dmg_labels.size() >= ArenaMain.POPUP_MAX_ACTIVE:
		var oldest: Dictionary = arena.dmg_labels.pop_front()
		arena._retire_fx(oldest.get("node"))
	arena.dmg_labels.append(d)
	arena._apply_popup_pose(lb, d)
	lb.show()


static func clear_popups(arena: ArenaMain) -> void:
	for d in arena.dmg_labels:
		arena._retire_fx(d.get("node"))
	arena.dmg_labels.clear()
	for lb in arena.get_meta(POOL, []):
		arena._retire_fx(lb)
	arena.remove_meta(POOL)
	arena.remove_meta(CLASH_SHOWN)
	arena._popup_slot_idx = 0
	arena._popup_last_spawn_ms = -100000


static func _status_kind(message: String) -> String:
	var msg := message.to_lower()
	if "对顶" in msg or "对拼" in msg or "共振" in msg or "湮灭" in msg or "clash" in msg:
		return "clash"
	if "闪避" in msg or "perfect dodge" in msg:
		return "perfect"
	if "格挡" in msg or "减伤" in msg or "防御" in msg or "block" in msg or "guard" in msg:
		return "guard"
	if "护盾" in msg or "shield" in msg:
		return "shield"
	if "生命" in msg or "治疗" in msg or "回血" in msg or "heal" in msg:
		return "heal"
	if "反击" in msg or "暴击" in msg or "黑闪" in msg or "crit" in msg or "counter" in msg:
		return "counter"
	if "挑空" in msg or "击飞" in msg or "launch" in msg:
		return "launch"
	if "重击" in msg or "终结" in msg or "finisher" in msg:
		return "heavy"
	return "status"


static func _style(lb: Label3D, d: Dictionary, kind: String) -> void:
	var style: Dictionary = STYLES[kind]
	var amp := float(style.amp)
	var tint: Color = style.get("color", d.tint)
	if d.ban:
		tint = Color("#ff4658")
	lb.font_size = style.font
	lb.outline_size = maxi(18, roundi(lb.font_size * 0.30))
	lb.render_priority = style.priority
	lb.outline_render_priority = lb.render_priority - 1
	d.kind = kind
	d.priority = style.priority
	d.dur = style.dur
	d.rise = style.rise
	d.drift = 0.10 if d.status else 0.20 + amp * 0.24
	d.base_color = tint
	d.pop_amp = amp
	d.pop_damp = 15.0 - 12.0 * amp
	d.pop_freq = 24.0 - 13.0 * amp
	d.peak_at = 0.036 + amp * 0.075
	d.flash = 0.085 if amp >= 0.30 else 0.0
	d.flash_color = tint.lerp(Color.WHITE, 0.70)
	# Label3D 的 AABB 可能仍是上条池化文字。用当前字体排版尺寸，预留描边和弹出峰值。
	var font := lb.font if lb.font != null else ThemeDB.fallback_font
	var width := font.get_string_size(lb.text, HORIZONTAL_ALIGNMENT_LEFT, -1, lb.font_size).x
	var size := Vector2(width, lb.font_size) + Vector2.ONE * lb.outline_size * 1.5
	d.half = size * (0.5 * lb.pixel_size * (1.0 + amp))


# 将不同深度的旧字投到新字所在平面，再求每条横向候选线上最近的空位。
# 同一目标左右交替。两名角色在镜头里重合时也避让，远处互不遮挡的两组则独立起扇。
static func _place(arena: ArenaMain, d: Dictionary) -> void:
	var origin: Vector3 = d.origin
	var right: Vector3 = d.right
	var up: Vector3 = d.up
	var half: Vector2 = d.half
	var side := float(d.side)
	var forward := up.cross(right)
	var camera_pos := origin - forward
	if ArenaMain._live(arena.camera) and arena.camera.global_position.is_finite():
		camera_pos = arena.camera.global_position
	var depth := maxf(0.1, (origin - camera_pos).dot(forward))
	var blocked: Array[Rect2] = []
	for old in arena.dmg_labels:
		if old.node == d.node or not ArenaMain._live(old.node) or float(old.age) >= float(old.dur) * 0.88:
			continue
		var rel: Vector3 = old.node.position - camera_pos
		var old_depth := rel.dot(forward)
		if old_depth <= 0.01:
			continue
		var ratio := depth / old_depth
		var delta := rel * ratio + camera_pos - origin
		var center := Vector2(delta.dot(right), delta.dot(up))
		var margin: Vector2 = half + (old.half as Vector2) * ratio + Vector2(0.07, 0.05)
		blocked.append(Rect2(center - margin, margin * 2.0))
		if old.target_id == d.target_id and (int(d.target_id) != 0 or origin.distance_squared_to(old.origin) < 2.25):
			side = -float(old.side)
	blocked.sort_custom(func(a: Rect2, b: Rect2) -> bool: return a.position.y < b.position.y)
	var inner := maxf(0.55, half.x + 0.05) * side
	var outer := inner + (half.x + 0.92) * side
	var columns := [inner, -inner, outer, -outer, 0.0]
	if d.status:
		columns = [0.0, inner, -inner, outer, -outer]
	var best := INF
	for x: float in columns:
		var y := 0.0
		for rect in blocked:
			if rect.has_point(Vector2(x, y)):
				y = rect.end.y + 0.001
		var cost := y + absf(x) * 0.40
		if not d.status and x == 0.0:
			cost += 0.60
		if cost < best:
			best = cost
			d.lateral = x
			d.lift = y
			d.side = signf(x) if x != 0.0 else side


static func apply_pose(lb: Label3D, d: Dictionary) -> void:
	var age := float(d.age)
	var t := clampf(age / maxf(0.05, float(d.dur)), 0.0, 1.0)
	var arc := t * (2.0 - t)
	var lateral := float(d.lateral)
	var x := lateral + signf(lateral) * float(d.drift) * arc
	var up: Vector3 = d.get("up", Vector3.UP)
	lb.position = d.origin + d.right * x + up * (float(d.get("lift", 0.0)) + float(d.rise) * arc)
	# 短促放大后按阻尼回弹；大小、字色和描边共享同一时钟。
	var peak := float(d.get("peak_at", 0.05))
	var tail := maxf(0.0, age - peak)
	var spring := 1.0 + float(d.pop_amp) * exp(-float(d.pop_damp) * tail) * cos(float(d.pop_freq) * tail)
	lb.scale = Vector3.ONE * lerpf(0.70, spring, smoothstep(0.0, peak, age))
	var col: Color = d.base_color
	if age < float(d.flash):
		col = col.lerp(d.flash_color, 1.0 - age / float(d.flash))
	col.a *= 1.0 - smoothstep(0.62, 1.0, t)
	lb.modulate = col
	lb.outline_modulate = Color(INK, col.a)


static func _target_at(arena: ArenaMain, feet: Vector3) -> FighterController:
	# 旧接口只传坐标。只在出字点精确对应角色时关联，不能把领域扣费或弹道对拼误认成受击。
	var target: FighterController = null
	for f in arena.fighters:
		if ArenaMain._live(f) and f.global_position.distance_squared_to(feet) < 0.0001:
			if target == null or f._flash_until_usec > target._flash_until_usec:
				target = f
	return target


static func _spawn(arena: ArenaMain, origin: Vector3, message: String, kind: String,
		tint: Color, target: FighterController, tier: int = -1, ban: bool = false) -> void:
	var lb := _acquire(arena)
	lb.text = message
	var slot := arena._next_popup_slot()
	var right := arena._popup_fan_axis()
	var up := Vector3.UP
	if ArenaMain._live(arena.camera) and arena.camera.global_basis.is_finite():
		up = arena.camera.global_basis.y.normalized()
	var watch := tier >= 0 and target != null and target.flash_timer > 0.0
	var d := {
		"node": lb, "age": 0.0, "origin": origin, "right": right, "up": up,
		"lateral": 0.0, "lift": 0.0, "side": signf(float(ArenaMain.POPUP_FAN_OFFSETS[slot])),
		"tint": tint, "status": tier < 0, "tier": tier, "ban": ban,
		"target_id": target.get_instance_id() if target != null else 0,
		"pending_slot": target.fighter_slot if watch else -1,
	}
	_style(lb, d, kind)
	_place(arena, d)
	arena._register_popup(lb, d)


static func spawn_status_text(arena: ArenaMain, pos: Vector3, message: String, tint: Color) -> void:
	if not arena._arena_live() or not pos.is_finite() or message.is_empty():
		return
	_spawn(arena, pos + Vector3.UP * 3.05, message, _status_kind(message), tint, _target_at(arena, pos))


# take_hit 在飘字创建后才提交 last_hit_kind。下一条同目标数字入队前或首个表现帧补齐一次，
# 不使用延迟回调，绝不让同帧后一次受击把前一次数字全染成同色。
static func _resolve_damage(arena: ArenaMain, d: Dictionary) -> void:
	if int(d.pending_slot) < 0:
		return
	var f := arena.get_fighter_by_slot(int(d.pending_slot))
	d.pending_slot = -1
	if not ArenaMain._live(f) or f.get_instance_id() != int(d.target_id) or not ArenaMain._live(d.node):
		return
	var kind: String = d.kind
	if f.is_dead or f.last_hit_kind == Feel.HIT_KIND_KO:
		kind = "burst"
	elif f.shield_timer > 0.0 or f.last_hit_kind == Feel.HIT_KIND_GUARD:
		kind = "guard"
	elif f.last_hit_kind == Feel.HIT_KIND_LAUNCH:
		kind = "launch"
	elif f.last_hit_kind == Feel.HIT_KIND_BEAM and int(d.tier) == 0:
		kind = "beam"
	elif f.last_hit_kind == Feel.HIT_KIND_HEAVY and int(d.tier) < 2:
		kind = "heavy"
	if kind != d.kind:
		_style(d.node, d, kind)
		_place(arena, d)
		apply_pose(d.node, d)


static func spawn_damage_text(arena: ArenaMain, pos: Vector3, amount: int, heavy: bool, is_ban: bool) -> void:
	if not arena._arena_live() or not pos.is_finite():
		return
	var target := _target_at(arena, pos - Vector3.UP * 2.05)
	if target != null:
		for d in arena.dmg_labels:
			if int(d.target_id) == target.get_instance_id():
				_resolve_damage(arena, d)
	var tier := 0
	if amount >= ArenaMain.POPUP_DAMAGE_BURST_MIN:
		tier = 2
	elif amount >= ArenaMain.POPUP_DAMAGE_HEAVY_MIN or heavy or is_ban:
		tier = 1
	var kind: String = ["light", "heavy", "burst"][tier]
	if target != null and target.shield_timer > 0.0:
		kind = "guard"
	_spawn(arena, pos, "-" + str(amount), kind, Color.WHITE, target, tier, is_ban)


static func _clash_callout_text(clash_count: int) -> String:
	if clash_count >= 4:
		return "四极湮灭!"
	if clash_count == 3:
		return "三角共振!"
	return "阵法对顶!"


static func _clash_callout(arena: ArenaMain) -> void:
	if not arena.is_clash_active() or arena.match_state != "fighting":
		arena.remove_meta(CLASH_SHOWN)
		return
	var clash_count: int = maxi(2, arena.domain_overlay.clash_count)
	var shown_count: int = int(arena.get_meta(CLASH_SHOWN, 0))
	if shown_count >= clash_count or (ArenaMain._live(arena.domain_cutin) and arena.domain_cutin.is_playing_cutin()):
		return
	arena.set_meta(CLASH_SHOWN, clash_count)
	var msg: String = _clash_callout_text(clash_count)
	if clash_count >= 3:
		spawn_status_text(arena, arena.get_active_domain_center(), msg, Color.WHITE)
		return
	var owner: Node3D = arena.domain_overlay.owner_fighter as Node3D
	var challenger: Node3D = arena.domain_overlay.challenger_fighter as Node3D
	if ArenaMain._live(owner) and ArenaMain._live(challenger):
		spawn_status_text(arena, (owner.global_position + challenger.global_position) * 0.5, msg, Color.WHITE)


static func update(arena: ArenaMain, delta: float) -> void:
	if not arena._arena_live() or not is_finite(delta) or delta < 0.0:
		return
	_clash_callout(arena)
	for i in range(arena.dmg_labels.size() - 1, -1, -1):
		var d: Dictionary = arena.dmg_labels[i]
		var lb: Variant = d.get("node")
		if not ArenaMain._live(lb):
			arena._retire_fx(lb)
			arena.dmg_labels.remove_at(i)
			continue
		d.age = float(d.age) + delta
		if float(d.age) >= float(d.dur):
			arena.dmg_labels.remove_at(i)
			lb.hide()
			var pool: Array = arena.get_meta(POOL, [])
			pool.append(lb)
			arena.set_meta(POOL, pool)
			continue
		_resolve_damage(arena, d)
		arena._apply_popup_pose(lb as Label3D, d)
