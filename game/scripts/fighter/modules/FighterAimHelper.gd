extends RefCounted
## 角色选敌、瞄准方向、近战视线与受击类型推断辅助。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")


static func combat_targets(f: FighterController) -> Array:
	if is_instance_valid(f.arena_ref) and f.arena_ref.has_method("get_fighters"):
		return f.arena_ref.get_fighters()
	return [f.opponent] if is_instance_valid(f.opponent) else []


static func is_live_enemy(f: FighterController, foe: FighterController) -> bool:
	return (is_instance_valid(foe) and foe != f and foe.is_inside_tree() and not foe.is_queued_for_deletion()
		and not foe.is_dead and foe.hp > 0.0 and not GameState.are_allies(f.team_id, foe.team_id, GameState.match_format))


static func resolve_living_enemy(f: FighterController) -> FighterController:
	if is_instance_valid(f.opponent) and is_live_enemy(f, f.opponent):
		return f.opponent
	var best: FighterController = null
	var best_d: float = INF
	var candidates: Array = (f.arena_ref as ArenaMain).fighters if (is_instance_valid(f.arena_ref) and f.arena_ref is ArenaMain) else combat_targets(f)
	for cand: Variant in candidates:
		var foe: FighterController = cand as FighterController
		if not is_live_enemy(f, foe):
			continue
		var d: float = f.global_position.distance_squared_to(foe.global_position)
		if d < best_d:
			best_d = d
			best = foe
	return best


static func resolve_aim_target(f: FighterController) -> FighterController:
	if f.is_ai or f.lock_on:
		return resolve_living_enemy(f)
	if is_instance_valid(f.arena_ref) and f.arena_ref.has_method("get_soft_lock_target"):
		var soft: Variant = f.arena_ref.get_soft_lock_target(f)
		if soft is FighterController and is_live_enemy(f, soft as FighterController):
			return soft as FighterController
	return null


static func face_free_input(f: FighterController) -> void:
	if f.wish_dir.length_squared() > 0.04:
		f.rotation.y = atan2(-f.wish_dir.x, -f.wish_dir.z)
	elif is_instance_valid(f.arena_ref) and f.arena_ref.has_method("get_camera_aim_direction"):
		var cam_dir: Vector3 = f.arena_ref.get_camera_aim_direction(f.global_position + Vector3(0.0, 1.1, 0.0))
		if cam_dir.is_finite() and not Vector2(cam_dir.x, cam_dir.z).is_zero_approx():
			f.rotation.y = atan2(-cam_dir.x, -cam_dir.z)


static func unit_or(direction: Vector3, fallback: Vector3) -> Vector3:
	if not direction.is_finite() or direction.is_zero_approx():
		return fallback
	return direction.normalized()


static func flat_dodge_direction(f: FighterController, direction: Vector3) -> Vector3:
	var flat: Vector3 = Vector3(direction.x, 0.0, direction.z)
	if not flat.is_finite() or flat.is_zero_approx():
		flat = -f.global_transform.basis.z
		flat.y = 0.0
	return unit_or(flat, Vector3.FORWARD)


static func get_aim_direction(f: FighterController) -> Vector3:
	if f.aim_dir_override.is_finite() and f.aim_dir_override.length_squared() > 0.01:
		return f.aim_dir_override.normalized()
	var target: FighterController = resolve_aim_target(f)
	if target != null:
		var to_op: Vector3 = (target.global_position + Vector3(0.0, 1.0, 0.0)) - (f.global_position + Vector3(0.0, 1.1, 0.0))
		if to_op.is_finite() and not to_op.is_zero_approx():
			return to_op.normalized()
	if not f.is_ai and not f.lock_on and is_instance_valid(f.arena_ref) and f.arena_ref.has_method("get_camera_aim_direction"):
		var cam_aim: Vector3 = f.arena_ref.get_camera_aim_direction(f.global_position + Vector3(0.0, 1.1, 0.0))
		if cam_aim.is_finite() and not cam_aim.is_zero_approx():
			return cam_aim.normalized()
	return unit_or(-f.global_transform.basis.z, Vector3.FORWARD)


static func has_melee_los(f: FighterController, from_pos: Vector3, to_pos: Vector3, foe: FighterController) -> bool:
	var exclude: Array[RID] = [f.get_rid()]
	if foe != null and is_instance_valid(foe):
		exclude.append(foe.get_rid())
	return ObstacleSight.has_melee_los(f.get_world_3d(), from_pos, to_pos, exclude)


static func infer_hit_kind(f: FighterController, amount: float, impulse: Vector3, heavy: bool, attacker: Node, melee: Dictionary) -> String:
	var damage_mul: float = 0.65 if f.domain_buff_id == CombatIds.CHAR_CLAUDE else 1.0
	if f.shield_timer > 0.0:
		damage_mul = minf(damage_mul, 0.25)
	var lethal: bool = (f.hp - amount * damage_mul) <= 0.0
	var dist: float = 999.0
	if attacker is Node3D and attacker != f:
		dist = f.global_position.distance_to((attacker as Node3D).global_position)
	return Feel.infer_hit_kind(str(melee.get("hit_kind", "")), heavy, impulse.y,
			Vector2(impulse.x, impulse.z).length(), f.shield_timer > 0.0, f.is_on_floor(), lethal, dist)
