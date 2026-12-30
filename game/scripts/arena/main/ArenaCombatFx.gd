extends RefCounted
## 竞技场拥有池和内部子节点。开场预热，回合清场仍走 ArenaMain._clear_round_fx。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")

const POOL := &"_arena_combat_fx_pool"
const _SKILL_MARK_KINDS := [Feel.HIT_KIND_PROJECTILE, Feel.HIT_KIND_SHOCKWAVE, Feel.HIT_KIND_LAUNCH, Feel.HIT_KIND_HEAVY]
enum Mode { PULSE, SPARK, WAVE, SLASH, BLADE }

class Layer extends MeshInstance3D:
	var entry: Dictionary
	var paint: StandardMaterial3D
	var blade: ShaderMaterial
	var mode: Mode
	var age: float
	var life: float
	var origin: Vector3
	var heading: Quaternion
	var velocity: Vector3
	var size: Vector3
	var twist: float
	var tint: Color
	var lead: bool
	var cap: Vector2

	# 每帧从原始值求姿态；后来的命中也能压低首击，绝不逐层乘暗。
	func draw_at(t: float) -> void:
		var limits: Vector2 = Vector2.ONE if cap == Vector2.ZERO else cap
		var inv: float = 1.0 - t
		var alpha: float = inv * tint.a
		var at: Vector3 = origin
		var stretch: Vector3 = size
		match mode:
			Mode.PULSE:
				at += velocity * t
				if twist != 0.0:
					quaternion = heading * Quaternion(Vector3.BACK, twist * t)
				stretch *= 1.0 - 0.76 * inv * inv * inv
				alpha = (1.0 - t * t) * tint.a
			Mode.SPARK:
				at += velocity * age + Vector3.DOWN * 7.0 * age * age
				stretch *= inv
				alpha = inv * inv * tint.a
			Mode.WAVE:
				var inv2: float = inv * inv
				var r: float = lerpf(size.z, size.x, 1.0 - inv2 * inv2)
				stretch = Vector3(r, size.y, r)
				alpha = inv2 * tint.a
			Mode.SLASH:
				stretch = Vector3(1.0 + t * 0.85, 0.14, 1.0 + t * 0.85)
			Mode.BLADE:
				blade.set_shader_parameter(&"intensity", 1.85 * limits.x)
				blade.set_shader_parameter(&"progress", 1.0 - 0.98 * inv * inv)
		if mode != Mode.BLADE:
			paint.albedo_color = Color(tint, alpha * limits.x)
		position = at
		scale = stretch * limits.y

class Bank extends RefCounted:
	var idle: Array[Layer] = []
	var available: int = 0
	var active: Array[Dictionary]
	var family: Mode

	func _init(list: Array[Dictionary], capacity: int, group: Mode) -> void:
		active = list
		family = group
		idle.resize(capacity)

	func refill(arena: ArenaMain) -> void:
		# 清场会把正在播的直系子节点 queue_free。只在更新阶段补缺，不拿排队删除的节点。
		while available + active.size() < idle.size():
			var layer: Layer = Layer.new()
			layer.hide()
			layer.top_level = true
			layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			layer.paint = VfxLib.new_motif_material() if family == Mode.PULSE else StandardMaterial3D.new()
			layer.paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			layer.paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			layer.material_override = layer.paint
			layer.entry = {"node": layer, "mat": layer.paint, "bound": true}
			if family == Mode.BLADE and not arena._is_low_perf():
				layer.blade = VfxLib.sword_material(Color.WHITE, true, true)
			arena.add_child(layer, false, Node.INTERNAL_MODE_BACK)
			idle[available] = layer
			available += 1

	func take(mode: Mode, pos: Vector3, life: float, lead: bool = false, cap: Vector2 = Vector2.ZERO) -> Layer:
		if not pos.is_finite() or not is_finite(life) or life <= 0.0:
			return null
		var layer: Layer = null
		# 满载时提前复用旧层，留出同帧清场后、下次 refill 前的四个主命中位置。
		while available > 0 and active.size() < idle.size() - (4 if family == Mode.PULSE else 1):
			available -= 1
			if ArenaMain._live(idle[available]):
				layer = idle[available]
				break
		if layer == null:
			if not lead or active.is_empty():
				return null
			# 满池优先让旧的装饰层让位，主命中始终可读。
			for entry: Dictionary in active:
				if ArenaMain._live(entry.node) and (layer == null or not entry.node.lead):
					layer = entry.node
					if not layer.lead:
						break
			if layer == null:
				return null
			active.erase(layer.entry)
		if mode == Mode.BLADE and layer.blade == null:
			available += 1
			return null
		layer.mode = mode
		layer.life = maxf(0.001, life)
		layer.age = 0.0
		layer.origin = pos
		layer.heading = Quaternion.IDENTITY
		layer.size = Vector3.ONE
		layer.tint = Color.WHITE
		layer.lead = lead
		layer.cap = cap
		layer.material_override = (layer.blade as Material) if mode == Mode.BLADE else (layer.paint as Material)
		active.append(layer.entry)
		return layer

	func advance(arena: ArenaMain, delta: float) -> void:
		for i: int in range(active.size() - 1, -1, -1):
			var node: Variant = active[i].node
			if not ArenaMain._live(node):
				arena._retire_fx(node)
				active.remove_at(i)
				continue
			var layer: Layer = node
			layer.age += delta
			if layer.age >= layer.life:
				layer.hide()
				active.remove_at(i)
				idle[available] = layer
				available += 1
			else:
				layer.draw_at(layer.age / layer.life)
		refill(arena)

class FxPool extends RefCounted:
	var particles: Bank
	var waves: Bank
	var arcs: Bank
	var groups: Array[Bank]
	var ground: RayCast3D = RayCast3D.new()
	var quad: QuadMesh
	var dust: TorusMesh
	var wave: TorusMesh
	var sphere: SphereMesh
	var shard: PrismMesh = PrismMesh.new()
	var palettes: Dictionary = {}
	var low: bool

static func _shared_sphere_mesh() -> SphereMesh:
	return VfxLib.shared_sphere()
static func _shared_shockwave_torus() -> TorusMesh:
	return VfxLib.shared_torus(&"wave", 0.86, 1.0, 48)
static func _shared_dust_torus() -> TorusMesh:
	return VfxLib.shared_torus(&"dust", 0.62, 0.96, 24)
static func _shared_slash_torus(heavy: bool) -> TorusMesh:
	return VfxLib.shared_torus(&"heavy", 1.15, 1.55, 32) if heavy else VfxLib.shared_torus(&"light", 0.75, 0.98, 32)

static func _pool(arena: ArenaMain) -> FxPool:
	if arena.has_meta(POOL):
		return arena.get_meta(POOL) as FxPool
	var pool: FxPool = FxPool.new()
	arena.set_meta(POOL, pool)
	var compact: bool = arena._is_mobile or arena._is_low_perf()
	pool.particles = Bank.new(arena.fx_particles, 40 if compact else 64, Mode.PULSE)
	pool.waves = Bank.new(arena.shockwaves, 14 if compact else 20, Mode.WAVE)
	pool.arcs = Bank.new(arena.slash_arcs, 6 if compact else 8, Mode.BLADE)
	pool.groups = [pool.particles, pool.waves, pool.arcs]
	for bank: Bank in pool.groups:
		bank.refill(arena)
	pool.ground.enabled = false
	pool.ground.top_level = true
	pool.ground.collision_mask = CombatIds.LAYER_WORLD
	pool.ground.target_position = Vector3.DOWN * 32.18
	arena.add_child(pool.ground, false, Node.INTERNAL_MODE_BACK)
	pool.shard.size = Vector3(0.085, 0.44, 0.065)
	pool.sphere = _shared_sphere_mesh()
	pool.dust = _shared_dust_torus()
	pool.wave = _shared_shockwave_torus()
	_warm_motifs(pool, arena._is_low_perf())
	return pool

static func _warm_motifs(pool: FxPool, low: bool) -> void:
	if not low:
		pool.quad = VfxLib._get_slash_quad(true, true)
		for i: int in pool.arcs.available + pool.arcs.active.size():
			var slot: Layer = pool.arcs.idle[i] if i < pool.arcs.available else pool.arcs.active[i - pool.arcs.available].node
			if ArenaMain._live(slot) and slot.blade == null:
				slot.blade = VfxLib.sword_material(Color.WHITE, true, true)
	pool.low = low
	for id: String in CombatIds.ALL_CHARS + [""]:
		pool.palettes[id] = _palette(id, low)

static func _palette(id: String, low: bool) -> Dictionary:
	var p: Dictionary = VfxLib.combat_colors(id)
	var a: Color = p.primary
	var b: Color = p.core
	p.mark = VfxLib.motif_mesh(id, a, b, low)
	p.ring = VfxLib.motif_mesh("ring", Color(b, 0.72), b, low)
	p.heavy_ring = VfxLib.motif_mesh("ring", Color("#ffcf54"), Color("#ffcf54"), low)
	p.guard_ring = VfxLib.motif_mesh("ring", Color("#acffff"), Color("#acffff"), low)
	p.ko_ring = VfxLib.motif_mesh("ring", Color("#ffe998"), Color("#ffe998"), low)
	p[Feel.HIT_KIND_LIGHT] = VfxLib.motif_mesh(Feel.HIT_KIND_LIGHT, a, Color("#fff4cd"), low)
	p[Feel.HIT_KIND_LAUNCH] = VfxLib.motif_mesh(Feel.HIT_KIND_LAUNCH, a, b.lerp(Color("#fff1ac"), 0.55), low)
	p[Feel.HIT_KIND_PROJECTILE] = VfxLib.motif_mesh(Feel.HIT_KIND_PROJECTILE, a, b, low)
	p[Feel.HIT_KIND_BEAM] = VfxLib.motif_mesh(Feel.HIT_KIND_BEAM, Color(a.lightened(0.32), 0.75), Color(b, 0.65), low)
	p[Feel.HIT_KIND_SHOCKWAVE] = VfxLib.motif_mesh(Feel.HIT_KIND_SHOCKWAVE, a, b.lerp(Color("#e8cfab"), 0.36), low)
	p[Feel.HIT_KIND_HEAVY] = VfxLib.motif_mesh(Feel.HIT_KIND_HEAVY, Color("#f12a22"), Color("#ffcf54"), low)
	p[Feel.HIT_KIND_GUARD] = VfxLib.motif_mesh(Feel.HIT_KIND_GUARD, Color("#28bfff"), Color("#acffff"), low)
	p[Feel.HIT_KIND_KO] = VfxLib.motif_mesh(Feel.HIT_KIND_KO, Color("#fa482d"), Color("#ffe998"), low)
	return p

static func _track(arena: ArenaMain, layer: Node3D) -> void:
	if layer is Layer and layer.get_parent() == arena:
		layer.quaternion = layer.heading
		layer.draw_at(0.0)
		layer.show()

static func _pulse(arena: ArenaMain, mesh: Mesh, pos: Vector3, axis: Vector3, radius: float, life: float,
		twist: float = 0.0, travel: float = 0.0, cap: Vector2 = Vector2.ZERO, lead: bool = false) -> void:
	if not is_finite(radius) or radius <= 0.0:
		return
	var bank: Bank = _pool(arena).particles
	if not lead and bank.available <= 8:
		return
	var layer: Layer = bank.take(Mode.PULSE, pos, life, lead, cap)
	if layer == null:
		return
	var dir: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, axis)
	layer.mesh = mesh
	layer.heading = Quaternion(Vector3.BACK, dir)
	layer.size = Vector3.ONE * radius
	layer.velocity = dir * travel
	layer.twist = twist
	_track(arena, layer)

static func spawn_skill_cast_burst(arena: ArenaMain, caster: Node3D, char_id: String, slot: String) -> void:
	if not arena._arena_live() or not ArenaMain._live(caster):
		return
	var p: Dictionary = Feel.get_skill_profile(char_id, slot)
	var dir: Vector3 = -caster.global_basis.z
	if caster is FighterController:
		dir = Feel.safe_hit_dir(Vector3.ZERO, caster.cast_aim, dir)
	var low: bool = arena._is_low_perf()
	var colors: Dictionary = _colors(arena, char_id)
	var pos: Vector3 = caster.global_position + Vector3.UP * 1.15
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
	_pulse(arena, colors.mark, pos, dir, p.cast_ring_scale, life, twist, 0.75 if slot == CombatIds.SLOT_R else 0.4)
	if not low and slot != CombatIds.SLOT_Q:
		_pulse(arena, colors.ring, pos, dir, float(p.cast_ring_scale) * 1.26, life * 0.68, 0.0, 1.5)
	arena.trigger_camera_punch(dir, p.cast_shake, p.cast_fov_kick)

static func _colors(arena: ArenaMain, id: String) -> Dictionary:
	var pool: FxPool = _pool(arena)
	return pool.palettes[id] if pool.palettes.has(id) else _palette(id, pool.low)

static func spawn_dragon_surge_hit(arena: ArenaMain, pos: Vector3, dir: Vector3, p: Dictionary) -> void:
	if not arena._arena_live():
		return
	var colors: Dictionary = _colors(arena, CombatIds.CHAR_CHATGPT)
	_pulse(arena, colors.mark, pos, dir, p.hit_ring_scale, 0.24, 0.0, 1.7, ArenaMain.HitFeedback.impact_limits(pos, _pool(arena).groups), true)
	arena.trigger_camera_punch(dir, p.hit_shake, p.cast_fov_kick)

static func _ground_contact(victim: FighterController) -> Vector3:
	var foot: Vector3 = victim.global_position
	if not victim.is_on_floor() and victim.arena_ref is ArenaMain:
		var ray: RayCast3D = _pool(victim.arena_ref as ArenaMain).ground
		ray.global_position = foot + Vector3.UP * 0.18
		ray.force_raycast_update()
		if ray.is_colliding():
			foot = ray.get_collision_point()
	return foot + Vector3.UP * 0.08

static func spawn_black_flash(arena: ArenaMain, pos: Vector3, yaw: float, cap: Vector2 = Vector2.ZERO) -> void:
	if not arena._arena_live() or arena._is_low_perf():
		return
	var layer: Layer = _pool(arena).arcs.take(Mode.BLADE, pos, 0.28, false, cap)
	if layer == null:
		return
	layer.mesh = _pool(arena).quad
	layer.heading = VfxLib.sword_rotation(yaw, true, layer.blade)
	_track(arena, layer)

static func spawn_kind_impact(arena: ArenaMain, victim: FighterController, kind: String, axis: Vector3,
		char_id: String, source: Dictionary = {}) -> void:
	if not arena._arena_live() or not ArenaMain._live(victim):
		return
	var colors: Dictionary = _colors(arena, char_id)
	var pos: Vector3 = victim.global_position + Vector3.UP * 1.05
	var dir: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, axis)
	var cap: Vector2 = ArenaMain.HitFeedback.impact_limits(pos, _pool(arena).groups)
	var motion: Vector4 = ArenaMain.HitFeedback.IMPACT_MOTION.get(kind, Vector4(1.0, 0.2, 0.0, 0.0))
	match kind:
		Feel.HIT_KIND_LIGHT:
			motion.x = clampf(float(source.get("ring_scale", 1.0)), 0.8, 1.28)
		Feel.HIT_KIND_HEAVY:
			spawn_black_flash(arena, pos, atan2(-dir.x, -dir.z), cap)
			_pulse(arena, colors.heavy_ring, pos, dir, 2.95, 0.21, 0.0, 1.25, cap)
		Feel.HIT_KIND_LAUNCH:
			pos.y -= 0.7
			dir = (Vector3.UP + dir * 0.18).normalized()
		Feel.HIT_KIND_PROJECTILE:
			motion.x = clampf(float(source.get("wave_size", 1.7)) * 0.74, 0.95, 1.78)
		Feel.HIT_KIND_SHOCKWAVE:
			pos = _ground_contact(victim)
			dir = Vector3.UP
			motion.x = clampf(float(source.get("wave_size", 6.0)) * 0.62, 3.1, 5.6)
		Feel.HIT_KIND_GUARD:
			pos -= dir * 0.9
			if not arena._is_low_perf():
				_pulse(arena, colors.guard_ring, pos, dir, 1.42, 0.16, 0.0, 0.0, cap)
		Feel.HIT_KIND_KO:
			_pulse(arena, colors.ko_ring, pos, Vector3.UP, 4.8, 0.34, 0.0, 0.55, cap)
	_pulse(arena, colors[kind] if Feel.HIT_PROFILES.has(kind) else colors.ring, pos, dir, motion.x, motion.y, motion.z, motion.w, cap, true)
	if not arena._is_low_perf() and _SKILL_MARK_KINDS.has(kind) and source.has("skill_origin") and char_id in CombatIds.ALL_CHARS:
		_pulse(arena, colors.mark, victim.global_position + Vector3.UP, axis, minf(motion.x * 1.1, 2.1), 0.20,
				2.4 if char_id == CombatIds.CHAR_WHALE else 0.0, -0.25, cap)

static func spawn_combat_burst(arena: ArenaMain, pos: Vector3, dir: Vector3,
		primary: Color, core: Color, ring_scale: float, ring_count: int,
		spark_count: int, ground_ripple: bool) -> void:
	if not arena._arena_live() or not pos.is_finite() or not is_finite(ring_scale) or ArenaMain.HitFeedback.consume_melee_burst(arena, pos, dir):
		return
	var axis: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, dir)
	var pool: FxPool = _pool(arena)
	var cap: Vector2 = ArenaMain.HitFeedback.impact_limits(pos, pool.groups)
	var white: Color = core.lerp(Color.WHITE, 0.85)
	for i: int in mini(ring_count + 1, pool.waves.idle.size()):
		var radius: float = ring_scale * (0.85 if i == 0 else 1.3 + 0.48 * i)
		var color: Color = white if i == 0 else primary.lerp(core, 0.18 * (i - 1))
		_wave(arena, pos + axis * (0.16 * i), axis, color, radius, 0.16 + 0.085 * i, false, cap, i == 0)
	if ground_ripple:
		arena.spawn_dust_ring(Vector3(pos.x, 0.09, pos.z), primary, ring_scale * 2.65)
	var side: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, axis.cross(Vector3.UP), Vector3.RIGHT)
	var up: Vector3 = side.cross(axis)
	var count: int = ceili(spark_count * 0.5) if pool.low else spark_count
	var speed_scale: float = sqrt(maxf(ring_scale, 0.01))
	for i: int in mini(count, pool.particles.available - 12):
		var radial: Vector3 = side * cos(i * 2.39996) + up * sin(i * 2.39996)
		var ray: Vector3 = (axis * (0.35 + (i % 5) * 0.32) + radial).normalized()
		var layer: Layer = pool.particles.take(Mode.SPARK, pos + ray * 0.42, 0.22 + (i % 7) * 0.025, false, cap)
		if layer == null:
			break
		layer.mesh = pool.shard
		layer.tint = white if i % 3 == 0 else (core if i % 3 == 1 else primary)
		layer.heading = Quaternion(Vector3.UP, ray)
		layer.size = Vector3(1.0, ring_scale, 1.0)
		layer.velocity = ray * (8.0 + i % 9) * speed_scale
		_track(arena, layer)

static func spawn_fx_burst(arena: ArenaMain, pos: Vector3, color: Color, count: int, size_s: float, life: float) -> void:
	if not arena._arena_live() or ArenaMain.HitFeedback.suppresses_legacy_sparks(arena, pos, count, size_s):
		return
	# 龙翼突进仅在释放帧发出这次特效，无投射物。
	if count == 18 and is_equal_approx(size_s, 0.42):
		for f: FighterController in arena.fighters:
			if not ArenaMain._live(f) or f.char_id != CombatIds.CHAR_CHATGPT or f.state_name != "dodge":
				continue
			if f.cast_slot == CombatIds.SLOT_E and f.cast_fired and pos.is_equal_approx(f.global_position + Vector3.UP):
				arena.spawn_skill_cast_burst(f, CombatIds.CHAR_CHATGPT, CombatIds.SLOT_E)
				return
	var pool: FxPool = _pool(arena)
	var base_a: float = clampf(color.a, 0.45, 1.0)
	for i: int in mini(count, pool.particles.available - 12):
		var layer: Layer = pool.particles.take(Mode.SPARK, pos, maxf(life, 0.05) * randf_range(0.58, 0.96))
		if layer == null:
			break
		var is_core: bool = (i % 3 == 0)
		layer.mesh = pool.sphere
		layer.size *= maxf(size_s * randf_range(0.28, 0.62) * (0.78 if is_core else 1.0), 0.015)
		layer.velocity = Vector3(randf_range(-8.2, 8.2), randf_range(1.6, 8.8), randf_range(-8.2, 8.2))
		layer.tint = Color(color.lerp(Color.WHITE, 0.72 if is_core else 0.16),
				base_a * (randf_range(0.66, 0.72) if is_core else randf_range(0.58, 0.65)))
		_track(arena, layer)

static func spawn_slash_arc(arena: ArenaMain, pos: Vector3, yaw: float, color: Color, heavy: bool) -> void:
	if not arena._arena_live():
		return
	VfxLib.spawn_melee_slash(arena, pos, yaw, 4 if heavy else 1, heavy, arena._is_low_perf())
	if heavy:
		arena.spawn_sword_slash_arc(pos, yaw, color, true, false)
	var layer: Layer = _pool(arena).arcs.take(Mode.SLASH, pos, 0.20)
	if layer != null:
		layer.mesh = _shared_slash_torus(heavy)
		layer.tint = Color(color, 0.88)
		layer.heading = Quaternion.from_euler(Vector3(randf_range(-0.3, 0.3), yaw, 0.35 if heavy else -0.25))
		_track(arena, layer)

static func spawn_shockwave(arena: ArenaMain, pos: Vector3, color: Color, max_r: float, duration: float) -> void:
	_wave(arena, pos, Vector3.UP, color, max_r, duration, false)
static func spawn_dust_ring(arena: ArenaMain, pos: Vector3, color: Color, max_r: float) -> void:
	spawn_landing_puff(arena, pos, color, max_r)
static func spawn_landing_puff(arena: ArenaMain, pos: Vector3, color: Color = Color(0.80, 0.86, 0.95), max_r: float = 1.6) -> void:
	pos.y = maxf(0.08, pos.y)
	_wave(arena, pos, Vector3.UP, color, max_r, 0.34, true)
static func spawn_wall_jump_puff(arena: ArenaMain, pos: Vector3, normal: Vector3) -> void:
	if normal.is_finite() and not normal.is_zero_approx():
		_wave(arena, pos, normal.normalized(), Color(0.78, 0.85, 0.88), 0.5, 0.24, true)
static func _wave(arena: ArenaMain, pos: Vector3, axis: Vector3, color: Color, radius: float, life: float,
		dust: bool, cap: Vector2 = Vector2.ZERO, lead: bool = false) -> void:
	if not is_instance_valid(arena) or not arena._arena_live() or not is_finite(radius) or radius <= 0.0:
		return
	var pool: FxPool = _pool(arena)
	var layer: Layer = pool.waves.take(Mode.WAVE, pos, life, lead, cap)
	if layer != null:
		layer.mesh = pool.dust if dust else pool.wave
		layer.heading = Quaternion(Vector3.UP, axis)
		layer.size = Vector3(radius, 0.10, minf(0.32, radius * 0.22)) if dust else Vector3(radius, 0.11, minf(0.42, radius * 0.26))
		layer.tint = Color(color if dust else color.lerp(Color.WHITE, 0.24), clampf(color.a, 0.35, 1.0) * (0.38 if dust else 0.56))
		_track(arena, layer)
	if dust and not pool.low and (axis.y < 0.9 or radius >= 1.5) and pool.particles.available >= 14:
		var tangent: Vector3 = Vector3.RIGHT if axis.y > 0.9 else axis.cross(Vector3.UP).normalized()
		for i: int in 2:
			var puff: Layer = pool.particles.take(Mode.SPARK, pos, 0.19)
			if puff == null:
				break
			puff.mesh = pool.sphere
			puff.size = Vector3(0.115, 0.08, 0.115)
			puff.tint = Color(color, 0.28)
			puff.velocity = axis * 1.5 + tangent * (1.25 if i == 0 else -1.25)
			_track(arena, puff)

static func update(arena: ArenaMain, delta: float) -> void:
	var pool: FxPool = _pool(arena)
	if pool.low != arena._is_low_perf():
		_warm_motifs(pool, arena._is_low_perf())
	ArenaMain.HitFeedback.flush_pending_hits(arena)
	for bank: Bank in pool.groups:
		bank.advance(arena, delta)
