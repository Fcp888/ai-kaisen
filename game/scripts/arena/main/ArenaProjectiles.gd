extends RefCounted
## 生成弹体并逐帧推进星雨。延迟队列随场次清空，不单独创建计时器。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const Sight = preload("res://scripts/combat/ObstacleSight.gd")


static func spawn_projectile(arena: ArenaMain, params: Dictionary) -> Projectile:
	if not arena._arena_live():
		return null
	var owner_node: Variant = params.get("owner")
	if not is_same(owner_node, null) and not ArenaMain._live(owner_node):
		return null
	var caster := owner_node as Node3D
	match params.get("type", ""):
		"giant_whale":
			arena.spawn_skill_cast_burst(caster, CombatIds.CHAR_WHALE, CombatIds.SLOT_E)
		"fengjin":
			arena.spawn_skill_cast_burst(caster, CombatIds.CHAR_CLAUDE, CombatIds.SLOT_E)
	var p := Projectile.new()
	arena.add_child(p)
	if not p.is_inside_tree():
		p.free()
		return null
	p.add_to_group(&"_arena_proj")
	p.setup(params)
	return p if ArenaMain._live(p) else null


static func spawn_star_rain(arena: ArenaMain, caster: FighterController, target_pos: Vector3, count: int, dmg: float) -> bool:
	if not arena._arena_live() or not ArenaMain._live(caster) or count <= 0 or not target_pos.is_finite() or not is_finite(dmg):
		return false
	for i in range(count):
		arena.rain_timers.append({
			"delay": i * 0.11,
			"caster": caster,
			"pos": target_pos + Vector3(randf_range(-5.5, 5.5), 14.0 + randf_range(0, 4.0), randf_range(-5.5, 5.5)),
			"dmg": dmg,
			"type": "gemini_star",
		})
	return true


static func spawn_gemini_supernova(arena: ArenaMain, caster: FighterController, aim: Vector3, count: int, dmg: float) -> bool:
	if not arena._arena_live() or not ArenaMain._live(caster) or not ArenaMain._live(arena.hud) or count <= 0 or not is_finite(dmg):
		return false
	if not caster.global_position.is_finite() or not aim.is_finite() or aim.is_zero_approx():
		return false
	aim = Feel.safe_hit_dir(Vector3.ZERO, aim)
	arena.spawn_skill_cast_burst(caster, caster.char_id, CombatIds.SLOT_E)
	arena.hud.show_banner("超新星 · 紫星风暴！", Color(0.82, 0.46, 1.0), 1.3)
	var right := aim.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.01:
		right = Vector3.RIGHT
	var caster_chest := caster.global_position + Vector3.UP * 1.25
	var caster_exc: Array[RID] = [caster.get_rid()]
	var world := arena.get_world_3d()
	for i in range(count):
		var arc_ang := lerpf(-1.15, 1.15, float(i) / float(count - 1)) if count > 1 else 0.0
		var ring_off := right * sin(arc_ang) * 3.8 + Vector3.UP * (1.2 + cos(arc_ang) * 2.1 + (i % 3) * 0.55)
		var start_p := caster.global_position + ring_off + aim * 1.6
		# 贴墙释放时夹逼星辰出生点，杜绝外环星弹直接刷进建筑背面穿模。
		start_p = Sight.clamp_spawn(world, caster_chest, start_p, caster_exc)
		var spread := right * sin(arc_ang) * 0.22 + Vector3.UP * randf_range(-0.08, 0.14)
		var d: Vector3 = (aim + spread).normalized()
		arena.rain_timers.append({
			"delay": float(i) * 0.02 + randf_range(0.0, 0.04),
			"caster": caster,
			"pos": start_p,
			"dir": d,
			"dmg": dmg,
			"type": "gemini_super_star" if i % 3 == 0 else "gemini_star",
			"speed": randf_range(17.5, 23.0),
		})
	return true


static func update_rain(arena: ArenaMain, delta: float) -> void:
	var timers := arena.rain_timers
	if timers.is_empty():
		return
	if not arena._arena_live():
		timers.clear()
		return
	var homing_cache: Dictionary = {}
	for i in range(timers.size() - 1, -1, -1):
		var r: Dictionary = timers[i]
		var delay_left := float(r["delay"]) - delta
		r["delay"] = delay_left
		if delay_left <= 0.0:
			if ArenaMain._live(r["caster"]):
				var caster: FighterController = r["caster"]
				if r.has("dir"):
					var cid := caster.get_instance_id()
					var target: Variant
					if homing_cache.has(cid):
						target = homing_cache[cid]
					else:
						target = caster._resolve_living_enemy()
						homing_cache[cid] = target
					arena.spawn_projectile({
						"type": r["type"], "owner": caster, "arena": arena,
						"pos": r["pos"], "dir": r["dir"], "speed": r["speed"],
						"damage": r["dmg"], "radius": 1.1 if r["type"] == "gemini_super_star" else 0.72,
						"life": 2.4, "knockback": 7.5, "knockup": 2.5, "pierce": false,
						"color": Color(0.76, 0.40, 1.0), "homing_target": target, "homing_strength": 3.4,
					})
				else:
					arena.spawn_projectile({
						"type": r["type"], "owner": caster, "arena": arena,
						"pos": r["pos"], "dir": Vector3(randf_range(-0.15, 0.15), -1.0, randf_range(-0.15, 0.15)).normalized(),
						"speed": 26.0, "damage": r["dmg"], "radius": 0.95,
						"life": 1.4, "knockback": 4.0, "knockup": 2.0, "pierce": false,
						"color": Color(0.84, 0.45, 1.0),
					})
			timers.remove_at(i)
