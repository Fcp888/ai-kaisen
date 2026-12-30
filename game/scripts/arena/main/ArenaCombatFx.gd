extends RefCounted
## 管理打击火花、冲击波和斩弧。所有临时节点直接挂在竞技场下。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")


const _SKILL_MARK_KINDS := {
	Feel.HIT_KIND_PROJECTILE: true,
	Feel.HIT_KIND_SHOCKWAVE: true,
	Feel.HIT_KIND_LAUNCH: true,
	Feel.HIT_KIND_HEAVY: true,
}

static var _sphere_mesh: SphereMesh = null
static var _shockwave_torus: TorusMesh = null
static var _dust_torus: TorusMesh = null
static var _slash_torus_heavy: TorusMesh = null
static var _slash_torus_light: TorusMesh = null


static func _shared_sphere_mesh() -> SphereMesh:
	if _sphere_mesh == null:
		var sp := SphereMesh.new()
		sp.radius = 1.0
		sp.height = 2.0
		sp.radial_segments = 6
		sp.rings = 4
		_sphere_mesh = sp
	return _sphere_mesh


static func _shared_shockwave_torus() -> TorusMesh:
	if _shockwave_torus == null:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.72
		tm.outer_radius = 1.0
		_shockwave_torus = tm
	return _shockwave_torus


static func _shared_dust_torus() -> TorusMesh:
	if _dust_torus == null:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.55
		tm.outer_radius = 0.95
		tm.rings = 24
		tm.ring_segments = 6
		_dust_torus = tm
	return _dust_torus


static func _shared_slash_torus(heavy: bool) -> TorusMesh:
	if heavy:
		if _slash_torus_heavy == null:
			var tm := TorusMesh.new()
			tm.inner_radius = 1.15
			tm.outer_radius = 1.55
			tm.rings = 32
			tm.ring_segments = 6
			_slash_torus_heavy = tm
		return _slash_torus_heavy
	if _slash_torus_light == null:
		var tm := TorusMesh.new()
		tm.inner_radius = 0.75
		tm.outer_radius = 0.98
		tm.rings = 32
		tm.ring_segments = 6
		_slash_torus_light = tm
	return _slash_torus_light


# 保留场地的回合清场入口；插值、自然寿命交给每层自己的 Tween。
static func _track(arena: ArenaMain, layer: Node3D) -> void:
	if ArenaMain._live(layer):
		arena.fx_particles.append({"node": layer, "bound": true})


static func spawn_skill_cast_burst(arena: ArenaMain, caster: Node3D, char_id: String, slot: String) -> void:
	if not arena._arena_live() or not ArenaMain._live(caster):
		return
	var p: Dictionary = Feel.get_skill_profile(char_id, slot)
	var dir: Vector3 = -caster.global_basis.z
	if caster is FighterController:
		dir = Feel.safe_hit_dir(Vector3.ZERO, caster.cast_aim, dir)
	var low: bool = arena._is_low_perf()
	var colors: Dictionary = VfxLib.combat_colors(char_id)
	var pos: Vector3 = caster.global_position + Vector3.UP * 1.15
	var radius: float = float(p.cast_ring_scale)
	if slot == CombatIds.SLOT_R:
		dir = Vector3.UP
		pos = caster.global_position + Vector3.UP * 0.16
	elif slot == CombatIds.SLOT_E:
		SkillKits.spawn_e_cast_fx(arena, caster, char_id, low)
		pos += dir * 0.85
	else:
		pos += dir * 1.0
	var twist: float = 2.65 if char_id == CombatIds.CHAR_WHALE else (1.36 if char_id == CombatIds.CHAR_GEMINI else 0.0)
	var life: float = 0.18 if slot == CombatIds.SLOT_Q else 0.34
	_track(arena, VfxLib.spawn_pulse(arena, char_id, pos, dir, colors.primary, colors.core,
			radius, life, twist, 0.75 if slot == CombatIds.SLOT_R else 0.4, low))
	if not low and slot != CombatIds.SLOT_Q:
		_track(arena, VfxLib.spawn_pulse(arena, "ring", pos, dir, Color(colors.core, 0.72), colors.core,
				radius * 1.26, life * 0.68, 0.0, 1.5))
	arena.trigger_camera_punch(dir, p.cast_shake, p.cast_fov_kick)


static func spawn_dragon_surge_hit(arena: ArenaMain, pos: Vector3, dir: Vector3, p: Dictionary) -> void:
	if not arena._arena_live():
		return
	# 龙翼擦身只留白金音锥，不能触发扣血、格挡或命中逻辑。
	var colors: Dictionary = VfxLib.combat_colors(CombatIds.CHAR_CHATGPT)
	_track(arena, VfxLib.spawn_pulse(arena, CombatIds.CHAR_CHATGPT, pos, dir, colors.primary,
			colors.core, p.hit_ring_scale, 0.24, 0.0, 1.7, arena._is_low_perf()))
	arena.trigger_camera_punch(dir, p.hit_shake, p.cast_fov_kick)


static func _ground_contact(victim: FighterController) -> Vector3:
	var foot: Vector3 = victim.global_position
	if not victim.is_on_floor():
		var world: World3D = victim.get_world_3d()
		if world != null and world.direct_space_state != null:
			var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					foot + Vector3.UP * 0.18, foot + Vector3.DOWN * 32.0, CombatIds.LAYER_WORLD)
			var ground: Dictionary = world.direct_space_state.intersect_ray(query)
			foot = ground.get("position", foot)
	return foot + Vector3.UP * 0.08


static func spawn_kind_impact(arena: ArenaMain, victim: FighterController, kind: String, axis: Vector3,
		char_id: String, source: Dictionary = {}) -> void:
	if not arena._arena_live() or not ArenaMain._live(victim):
		return
	var low: bool = arena._is_low_perf()
	var colors: Dictionary = VfxLib.combat_colors(char_id)
	var primary: Color = colors.primary
	var core: Color = colors.core
	var pos: Vector3 = victim.global_position + Vector3.UP * 1.05
	var dir: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, axis)
	var radius: float = 1.0
	var life: float = 0.2
	var twist: float = 0.0
	var travel: float = 0.0
	match kind:
		Feel.HIT_KIND_LIGHT:
			radius = clampf(float(source.get("ring_scale", 1.0)), 0.8, 1.28)
			core = Color("#fff4cd")
			life = 0.145
			travel = 0.26
		Feel.HIT_KIND_HEAVY:
			primary = Color("#f12a22")
			core = Color("#ffcf54")
			radius = 2.05
			life = 0.285
			travel = 0.72
			_track(arena, arena.spawn_sword_slash_arc(pos, atan2(-dir.x, -dir.z), primary, true, true))
			_track(arena, VfxLib.spawn_pulse(arena, "ring", pos, dir, core, core, 2.95, 0.21, 0.0, 1.25, low))
		Feel.HIT_KIND_LAUNCH:
			pos.y -= 0.7
			dir = (Vector3.UP + dir * 0.18).normalized()
			radius = 1.55
			life = 0.32
			twist = 2.85
			travel = 0.76
			core = core.lerp(Color("#fff1ac"), 0.55)
		Feel.HIT_KIND_PROJECTILE:
			radius = clampf(float(source.get("wave_size", 1.7)) * 0.74, 0.95, 1.78)
			travel = 0.55
		Feel.HIT_KIND_BEAM:
			# 只有一层半透明细弧和短火星。高频 tick 不挂预设、不震屏、不再创建光源。
			primary = Color(primary.lightened(0.32), 0.75)
			core = Color(core, 0.65)
			radius = 0.62
			life = 0.105
			travel = 0.12
			twist = 0.62
		Feel.HIT_KIND_SHOCKWAVE:
			pos = _ground_contact(victim)
			dir = Vector3.UP
			radius = clampf(float(source.get("wave_size", 6.0)) * 0.62, 3.1, 5.6)
			life = 0.39
			core = core.lerp(Color("#e8cfab"), 0.36)
		Feel.HIT_KIND_GUARD:
			pos -= dir * 0.9
			primary = Color("#28bfff")
			core = Color("#acffff")
			radius = 1.18
			life = 0.225
			travel = -0.16
			if not low:
				_track(arena, VfxLib.spawn_pulse(arena, "ring", pos, dir, core, core, 1.42, 0.16))
		Feel.HIT_KIND_KO:
			primary = Color("#fa482d")
			core = Color("#ffe998")
			radius = 3.1
			life = 0.42
			travel = 1.25
			_track(arena, VfxLib.spawn_pulse(arena, "ring", pos, Vector3.UP, core, core, 4.8, 0.34, 0.0, 0.55, low))
	_track(arena, VfxLib.spawn_pulse(arena, kind, pos, dir, primary, core, radius, life, twist, travel, low))
	# 只在真正穿透或冲击时叠加施法者的印记，防御和持续伤害永远不吃这一层。
	if not low and _SKILL_MARK_KINDS.has(kind) and source.has("skill_origin") and char_id in CombatIds.ALL_CHARS:
		var mark_pos: Vector3 = victim.global_position + Vector3.UP
		var spin: float = 2.4 if char_id == CombatIds.CHAR_WHALE else 0.0
		_track(arena, VfxLib.spawn_pulse(arena, char_id, mark_pos, axis, colors.primary, colors.core,
				minf(radius * 1.1, 2.1), 0.20, spin, -0.25))



static func spawn_combat_burst(arena: ArenaMain, pos: Vector3, dir: Vector3,
		primary: Color, core: Color, ring_scale: float, ring_count: int,
		spark_count: int, ground_ripple: bool) -> void:
	if not arena._arena_live():
		return
	if ArenaMain.HitFeedback.consume_melee_burst(arena, pos, dir):
		return
	var axis := Feel.safe_hit_dir(Vector3.ZERO, dir)
	var low := arena._is_low_perf()
	VfxLib.spawn_hit_spark(arena, pos, ring_count >= 2, "", low)
	var white := core.lerp(Color.WHITE, 0.85)
	for i in range(ring_count + 1):
		var radius := ring_scale * (0.85 if i == 0 else 1.3 + 0.48 * i)
		arena.spawn_shockwave(pos + axis * (0.16 * i), white if i == 0 else primary.lerp(core, 0.18 * (i - 1)), radius, 0.16 + 0.085 * i)
		if not arena.shockwaves.is_empty():
			var ring: MeshInstance3D = arena.shockwaves.back()["node"]
			ring.quaternion = Quaternion(Vector3.UP, axis)
	if ground_ripple:
		arena.spawn_dust_ring(Vector3(pos.x, 0.09, pos.z), primary, ring_scale * 2.65)
	var shard := PrismMesh.new()
	shard.size = Vector3(0.085, ring_scale * 0.44, 0.065)
	var side := axis.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	var up := side.cross(axis)
	var count := ceili(spark_count * 0.5) if low else spark_count
	var speed_scale := sqrt(maxf(ring_scale, 0.01))
	for i in range(count):
		var angle := i * 2.39996
		var radial := side * cos(angle) + up * sin(angle)
		var ray := (axis * (0.35 + (i % 5) * 0.32) + radial).normalized()
		var m := MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		var rem := i % 3
		mat.albedo_color = white if rem == 0 else (core if rem == 1 else primary)
		m.mesh = shard
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.quaternion = Quaternion(Vector3.UP, ray)
		m.position = pos + ray * 0.42
		arena.add_child(m)
		var life := 0.22 + (i % 7) * 0.025
		arena.fx_particles.append({"node": m, "mat": mat, "vel": ray * (8.0 + i % 9) * speed_scale,
			"life": life, "max_life": life})


static func spawn_fx_burst(arena: ArenaMain, pos: Vector3, color: Color, count: int, size_s: float, life: float) -> void:
	if not arena._arena_live():
		return
	# Vitals 与领域旧接口还会在胸口请求两组小球。已由同一次受击接管时只画一批灼烧火星。
	if (count == 3 or count == 4) and size_s <= 0.18:
		for target: FighterController in arena.fighters:
			if ArenaMain._live(target) and target.has_meta(ArenaMain.HitFeedback.PENDING_HIT) \
					and pos.is_equal_approx(target.global_position + Vector3.UP * 1.2):
				return
	# 龙翼突进仅在释放帧发出这次特效，无投射物。
	if count == 18 and is_equal_approx(size_s, 0.42):
		for f in arena.fighters:
			if not ArenaMain._live(f) or f.char_id != CombatIds.CHAR_CHATGPT or f.state_name != "dodge":
				continue
			if f.cast_slot == CombatIds.SLOT_E and f.cast_fired and pos.is_equal_approx(f.global_position + Vector3.UP):
				arena.spawn_skill_cast_burst(f, CombatIds.CHAR_CHATGPT, CombatIds.SLOT_E)
				return
	var sp := _shared_sphere_mesh()
	var safe_life := maxf(life, 0.05)
	for i in range(count):
		var m := MeshInstance3D.new()
		var base_r := maxf(size_s * randf_range(0.5, 1.1), 0.02)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = color
		m.mesh = sp
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.position = pos
		m.scale = Vector3.ONE * base_r
		arena.add_child(m)
		arena.fx_particles.append({
			"node": m, "mat": mat,
			"vel": Vector3(randf_range(-7.5, 7.5), randf_range(1.5, 8.5), randf_range(-7.5, 7.5)),
			"life": safe_life * randf_range(0.7, 1.25), "max_life": safe_life, "base_scale": base_r,
		})


static func spawn_shockwave(arena: ArenaMain, pos: Vector3, color: Color, max_r: float, duration: float) -> void:
	if not arena._arena_live():
		return
	var m := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.9)
	m.mesh = _shared_shockwave_torus()
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = pos
	m.scale = Vector3(0.4, 0.25, 0.4)
	arena.add_child(m)
	arena.shockwaves.append({"node": m, "mat": mat, "age": 0.0, "dur": duration, "max_r": max_r})


static func spawn_slash_arc(arena: ArenaMain, pos: Vector3, yaw: float, color: Color, heavy: bool) -> void:
	if not arena._arena_live():
		return
	VfxLib.spawn_melee_slash(arena, pos, yaw, 4 if heavy else 1, heavy, arena._is_low_perf())
	if heavy:
		arena.spawn_sword_slash_arc(pos, yaw, color, true, false)
	var m := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.88)
	m.mesh = _shared_slash_torus(heavy)
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = pos
	m.rotation = Vector3(randf_range(-0.3, 0.3), yaw, 0.35 if heavy else -0.25)
	m.scale = Vector3(1.0, 0.14, 1.0)
	arena.add_child(m)
	arena.slash_arcs.append({"node": m, "mat": mat, "age": 0.0, "dur": 0.20})


static func spawn_dust_ring(arena: ArenaMain, pos: Vector3, color: Color, max_r: float) -> void:
	if not arena._arena_live():
		return
	var m := MeshInstance3D.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.45)
	m.mesh = _shared_dust_torus()
	m.material_override = mat
	m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	m.position = Vector3(pos.x, maxf(0.08, pos.y), pos.z)
	m.scale = Vector3(0.35, 0.16, 0.35)
	arena.add_child(m)
	arena.shockwaves.append({"node": m, "mat": mat, "age": 0.0, "dur": 0.34, "max_r": max_r,
			"peak_alpha": 0.45, "thickness": 0.16})


static func update(arena: ArenaMain, delta: float) -> void:
	ArenaMain.HitFeedback.flush_pending_hits(arena)
	var particles := arena.fx_particles
	for i in range(particles.size() - 1, -1, -1):
		var p: Dictionary = particles[i]
		var node_v: Variant = p["node"]
		if p.has("bound"):
			if not ArenaMain._live(node_v):
				arena._retire_fx(node_v)
				particles.remove_at(i)
			continue
		var life_left := float(p["life"]) - delta
		p["life"] = life_left
		if life_left <= 0.0 or not ArenaMain._live(node_v):
			arena._retire_fx(node_v)
			particles.remove_at(i)
			continue
		var m: MeshInstance3D = node_v
		var v: Vector3 = p["vel"]
		v.y -= 14.0 * delta
		p["vel"] = v
		m.position += v * delta
		var t := clampf(life_left / maxf(0.0001, float(p["max_life"])), 0.0, 1.0)
		var sc := t * float(p.get("base_scale", 1.0))
		m.scale = Vector3(sc, sc, sc)
		(p["mat"] as StandardMaterial3D).albedo_color.a = t
	var waves := arena.shockwaves
	for i in range(waves.size() - 1, -1, -1):
		var s: Dictionary = waves[i]
		var age := float(s["age"]) + delta
		s["age"] = age
		var t := age / maxf(0.0001, float(s["dur"]))
		var node_v: Variant = s["node"]
		if t >= 1.0 or not ArenaMain._live(node_v):
			arena._retire_fx(node_v)
			waves.remove_at(i)
			continue
		var m: MeshInstance3D = node_v
		var inv_t := 1.0 - t
		var r := lerpf(0.6, float(s["max_r"]), 1.0 - inv_t * inv_t * inv_t)
		m.scale = Vector3(r, float(s.get("thickness", 0.25)), r)
		(s["mat"] as StandardMaterial3D).albedo_color.a = inv_t * float(s.get("peak_alpha", 0.9))
	var arcs := arena.slash_arcs
	for i in range(arcs.size() - 1, -1, -1):
		var a: Dictionary = arcs[i]
		var age := float(a["age"]) + delta
		a["age"] = age
		var t := age / maxf(0.0001, float(a["dur"]))
		var node_v: Variant = a["node"]
		if t >= 1.0 or not ArenaMain._live(node_v):
			arena._retire_fx(node_v)
			arcs.remove_at(i)
			continue
		var m: MeshInstance3D = node_v
		var xy := 1.0 + t * 0.85
		m.scale = Vector3(xy, 0.14, xy)
		(a["mat"] as StandardMaterial3D).albedo_color.a = (1.0 - t) * 0.9
