extends RefCounted
## 管理打击火花、冲击波和斩弧。所有临时节点直接挂在竞技场下。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const SkillKits = preload("res://scripts/fighter/SkillKits.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")


static func spawn_skill_cast_burst(arena: ArenaMain, caster: Node3D, char_id: String, slot: String) -> void:
	if not arena._arena_live() or not ArenaMain._live(caster):
		return
	var p: Dictionary = Feel.get_skill_profile(char_id, slot)
	var dir := -caster.global_basis.z
	if caster is FighterController:
		dir = Feel.safe_hit_dir(Vector3.ZERO, caster.cast_aim, dir)
	var tint: Color = Feel.get_accent_pair(char_id).rim if char_id == CombatIds.CHAR_CHATGPT else p.cast_color
	var pos := caster.global_position
	if slot == CombatIds.SLOT_E:
		SkillKits.spawn_e_cast_fx(arena, caster, char_id, arena._is_low_perf())
	arena.spawn_combat_burst(pos + Vector3.UP * 1.15, dir, tint, p.core_color,
		p.cast_ring_scale, p.cast_ring_count, p.cast_spark_count, p.ground_ripple)
	arena.trigger_camera_punch(dir, p.cast_shake, p.cast_fov_kick)


static func spawn_dragon_surge_hit(arena: ArenaMain, pos: Vector3, dir: Vector3, p: Dictionary) -> void:
	arena.spawn_combat_burst(pos, dir, Feel.get_accent_pair(CombatIds.CHAR_CHATGPT).rim, p.core_color,
		p.hit_ring_scale, p.cast_ring_count, p.hit_spark_count, p.ground_ripple)
	arena.trigger_camera_punch(dir, p.hit_shake, p.cast_fov_kick)


static func spawn_combat_burst(arena: ArenaMain, pos: Vector3, dir: Vector3,
		primary: Color, core: Color, ring_scale: float, ring_count: int,
		spark_count: int, ground_ripple: bool) -> void:
	if not arena._arena_live():
		return
	var axis := Feel.safe_hit_dir(Vector3.ZERO, dir)
	var low := arena._is_low_perf()
	VfxLib.spawn_hit_spark(arena, pos, ring_count >= 2, "", low)
	var white := core.lerp(Color.WHITE, 0.85)
	for i in range(ring_count + 1):
		var radius := ring_scale * (0.85 if i == 0 else 1.3 + 0.48 * i)
		arena.spawn_shockwave(pos + axis * (0.16 * i), white if i == 0 else primary.lerp(core, 0.18 * (i - 1)), radius, 0.16 + 0.085 * i)
		var ring: MeshInstance3D = arena.shockwaves.back()["node"]
		ring.quaternion = Quaternion(Vector3.UP, axis)
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if ground_ripple:
		arena.spawn_dust_ring(Vector3(pos.x, 0.09, pos.z), primary, ring_scale * 2.65)
	var shard := PrismMesh.new()
	shard.size = Vector3(0.085, ring_scale * 0.44, 0.065)
	var side := axis.cross(Vector3.UP).normalized()
	if side.is_zero_approx():
		side = Vector3.RIGHT
	var up := side.cross(axis)
	var count := ceili(spark_count * 0.5) if low else spark_count
	for i in range(count):
		var angle := i * 2.39996
		var radial := side * cos(angle) + up * sin(angle)
		var ray := (axis * (0.35 + (i % 5) * 0.32) + radial).normalized()
		var m := MeshInstance3D.new()
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = [white, core, primary][i % 3]
		m.mesh = shard
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m.quaternion = Quaternion(Vector3.UP, ray)
		m.position = pos + ray * 0.42
		arena.add_child(m)
		var life := 0.22 + (i % 7) * 0.025
		arena.fx_particles.append({"node": m, "mat": mat, "vel": ray * (8.0 + i % 9) * sqrt(ring_scale),
			"life": life, "max_life": life})


static func spawn_fx_burst(arena: ArenaMain, pos: Vector3, color: Color, count: int, size_s: float, life: float) -> void:
	if not arena._arena_live():
		return
	# 龙翼突进仅在释放帧发出这次特效，无投射物。
	if count == 18 and is_equal_approx(size_s, 0.42):
		for f in arena.fighters:
			if not ArenaMain._live(f) or f.char_id != CombatIds.CHAR_CHATGPT or f.state_name != "dodge":
				continue
			if f.cast_slot == CombatIds.SLOT_E and f.cast_fired and pos.is_equal_approx(f.global_position + Vector3.UP):
				arena.spawn_skill_cast_burst(f, CombatIds.CHAR_CHATGPT, CombatIds.SLOT_E)
				return
	for i in range(count):
		var m := MeshInstance3D.new()
		var sp := SphereMesh.new()
		sp.radius = size_s * randf_range(0.5, 1.1)
		sp.height = sp.radius * 2.0
		sp.radial_segments = 6
		sp.rings = 4
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = color
		m.mesh = sp
		m.material_override = mat
		m.position = pos
		arena.add_child(m)
		arena.fx_particles.append({
			"node": m, "mat": mat,
			"vel": Vector3(randf_range(-7.5, 7.5), randf_range(1.5, 8.5), randf_range(-7.5, 7.5)),
			"life": life * randf_range(0.7, 1.25), "max_life": life,
		})


static func spawn_shockwave(arena: ArenaMain, pos: Vector3, color: Color, max_r: float, duration: float) -> void:
	if not arena._arena_live():
		return
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.72
	tm.outer_radius = 1.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.9)
	m.mesh = tm
	m.material_override = mat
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
	var tm := TorusMesh.new()
	tm.inner_radius = 1.15 if heavy else 0.75
	tm.outer_radius = 1.55 if heavy else 0.98
	tm.rings = 32
	tm.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.88)
	m.mesh = tm
	m.material_override = mat
	m.position = pos
	m.rotation = Vector3(randf_range(-0.3, 0.3), yaw, 0.35 if heavy else -0.25)
	m.scale = Vector3(1.0, 0.14, 1.0)
	arena.add_child(m)
	arena.slash_arcs.append({"node": m, "mat": mat, "age": 0.0, "dur": 0.20})


static func spawn_dust_ring(arena: ArenaMain, pos: Vector3, color: Color, max_r: float) -> void:
	if not arena._arena_live():
		return
	var m := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.55
	tm.outer_radius = 0.95
	tm.rings = 24
	tm.ring_segments = 6
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(color.r, color.g, color.b, 0.45)
	m.mesh = tm
	m.material_override = mat
	m.position = Vector3(pos.x, maxf(0.08, pos.y), pos.z)
	m.scale = Vector3(0.35, 0.16, 0.35)
	arena.add_child(m)
	arena.shockwaves.append({"node": m, "mat": mat, "age": 0.0, "dur": 0.34, "max_r": max_r})


static func update(arena: ArenaMain, delta: float) -> void:
	for i in range(arena.fx_particles.size() - 1, -1, -1):
		var p: Dictionary = arena.fx_particles[i]
		p["life"] = float(p["life"]) - delta
		if float(p["life"]) <= 0.0 or not ArenaMain._live(p["node"]):
			arena._retire_fx(p["node"])
			arena.fx_particles.remove_at(i)
			continue
		var m: MeshInstance3D = p["node"]
		var v: Vector3 = p["vel"]
		v.y -= 14.0 * delta
		p["vel"] = v
		m.position += v * delta
		var t := float(p["life"]) / float(p["max_life"])
		m.scale = Vector3.ONE * t
		p["mat"].albedo_color.a = t
	for i in range(arena.shockwaves.size() - 1, -1, -1):
		var s: Dictionary = arena.shockwaves[i]
		s["age"] = float(s["age"]) + delta
		var t := float(s["age"]) / maxf(0.0001, float(s["dur"]))
		if t >= 1.0 or not ArenaMain._live(s["node"]):
			arena._retire_fx(s["node"])
			arena.shockwaves.remove_at(i)
			continue
		var m: MeshInstance3D = s["node"]
		var r := lerpf(0.6, float(s["max_r"]), 1.0 - pow(1.0 - t, 3.0))
		m.scale = Vector3(r, 0.25, r)
		s["mat"].albedo_color.a = (1.0 - t) * 0.9
	for i in range(arena.slash_arcs.size() - 1, -1, -1):
		var a: Dictionary = arena.slash_arcs[i]
		a["age"] = float(a["age"]) + delta
		var t := float(a["age"]) / maxf(0.0001, float(a["dur"]))
		if t >= 1.0 or not ArenaMain._live(a["node"]):
			arena._retire_fx(a["node"])
			arena.slash_arcs.remove_at(i)
			continue
		var m: MeshInstance3D = a["node"]
		m.scale = Vector3(1.0 + t * 0.85, 0.14, 1.0 + t * 0.85)
		a["mat"].albedo_color.a = (1.0 - t) * 0.9
