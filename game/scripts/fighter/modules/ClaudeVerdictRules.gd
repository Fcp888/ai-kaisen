extends RefCounted
## 克劳德专属「前方扇形拒止 + 消弹 + 审判破招」规则模块：
## R 为 120° 前方扇形拒止冲击波，仅在权威端消去敌方迎面弹体与结算 MP，
## 命中非无敌的沉默/出招目标触发审判破招增伤。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const RangeRules = preload("res://scripts/combat/SkillRangeRules.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

const CONE_COS_MIN: float = 0.50  # 前方 ±60°（120° 扇形）
const CLOSE_GUARD_RADIUS: float = 2.4
const BASE_R_DAMAGE: float = 104.0
const VERDICT_BONUS_DAMAGE: float = 28.0
const BASE_R_SILENCE: float = 1.0
const VERDICT_BONUS_SILENCE: float = 0.35
const DENY_MP_PER_PROJ: float = 6.0
const DENY_MP_CAP: float = 24.0
const VERDICT_MP_REWARD: float = 8.0


static func _arena_live(arena: Node) -> bool:
	if not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.is_inside_tree():
		return false
	if arena.has_method("is_match_running") and not bool(arena.call("is_match_running")):
		return false
	return true


static func _is_authority() -> bool:
	return not NetworkManager.is_lan_active() or NetworkManager.is_hosting


static func _sync_lan_vitals(fighter: FighterController) -> void:
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting and not fighter.multiplayer.get_peers().is_empty():
		fighter.rpc("_rpc_apply_auth_vitals", fighter.hp, fighter.mp, fighter.ult, fighter.is_dead,
				fighter.silence_timer, fighter.overload_timer, "", Color.WHITE)


static func is_in_denial_cone(origin: Vector3, flat_aim: Vector3, point: Vector3, max_range: float) -> bool:
	var dx: float = point.x - origin.x
	var dz: float = point.z - origin.z
	var dist_sq: float = dx * dx + dz * dz
	if dist_sq > max_range * max_range:
		return false
	if dist_sq <= CLOSE_GUARD_RADIUS * CLOSE_GUARD_RADIUS:
		return true
	var flat_dir: Vector3 = Vector3(dx, 0.0, dz).normalized()
	return flat_dir.dot(flat_aim) >= CONE_COS_MIN


static func is_verdict_vulnerable(foe: FighterController) -> bool:
	if not is_instance_valid(foe) or foe.is_dead:
		return false
	if foe.invuln_timer > 0.0 or foe._dodge_invulnerable:
		return false
	if foe.silence_timer > 0.0:
		return true
	if foe.state_name == "cast":
		return true
	return foe.state_name == "attack" and foe.attack_duration > 0.0


static func deny_incoming_projectiles(fighter: FighterController, flat_aim: Vector3, max_range: float) -> int:
	if not _is_authority():
		return 0
	if not is_instance_valid(fighter) or not fighter.is_inside_tree():
		return 0
	var tree: SceneTree = fighter.get_tree()
	if tree == null:
		return 0
	var arena: Node = fighter.arena_ref
	if not _arena_live(arena):
		return 0
	var denied: int = 0
	for node: Node in tree.get_nodes_in_group(&"projectiles"):
		var p: Projectile = node as Projectile
		if p == null or not is_instance_valid(p) or p.is_queued_for_deletion() or not p.is_inside_tree():
			continue
		if p.arena_ref != arena or p.owner_fighter == fighter:
			continue
		if p.proj_type not in Projectile.LIGHT_BOLTS and p.proj_type != "gemini_super_star":
			continue
		if p.owner_fighter is FighterController:
			if GameState.are_allies(fighter.team_id, (p.owner_fighter as FighterController).team_id, GameState.match_format):
				continue
		if not is_in_denial_cone(fighter.global_position, flat_aim, p.global_position, max_range):
			continue
		if arena is Node3D:
			StageProps.spawn_ring(arena as Node3D, p.global_position, Color(1.0, 0.24, 0.22, 0.88),
					0.26, 1.45, 0.22, Vector3(PI * 0.5, 0.0, 0.0), 0.0, Color(1.0, 0.78, 0.36, 0.75))
		p._retire()
		denied += 1

	if denied > 0:
		var mp_gain: float = minf(DENY_MP_CAP, float(denied) * DENY_MP_PER_PROJ)
		fighter.mp = minf(fighter.max_mp, fighter.mp + mp_gain)
		fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
		_sync_lan_vitals(fighter)
		if arena.has_method("spawn_status_text"):
			arena.spawn_status_text(fighter.global_position + Vector3(0.0, 0.4, 0.0),
					"拒绝请求 ×%d!" % denied, Color("#ffb35a"))
		fighter.state_badge_changed.emit("拒止弹体 +%dMP" % int(mp_gain), Color("#ff6b4a"))
	return denied


static func spawn_denial_cone_fx(arena: Node, fighter: FighterController, flat_aim: Vector3, low_perf: bool) -> void:
	if not _arena_live(arena):
		return
	var origin: Vector3 = fighter.global_position
	if arena.has_method("spawn_shockwave"):
		arena.spawn_shockwave(origin + flat_aim * 2.8 + Vector3(0.0, 0.45, 0.0), Color(1.0, 0.16, 0.20), 6.4)
	if arena is Node3D:
		var root: Node3D = arena as Node3D
		var chest: Vector3 = origin + Vector3(0.0, 1.15, 0.0)
		VfxLib.spawn_pulse(root, CombatIds.CHAR_CLAUDE, chest + flat_aim * 1.4,
				flat_aim, Color("#ef3229"), Color("#ffb35a"), 3.35, 0.34, 0.0, 4.2, low_perf)
		var fan_angles: Array[float] = []
		if not low_perf:
			fan_angles = [-36.0, 36.0]
		for deg: float in fan_angles:
			var side_dir: Vector3 = flat_aim.rotated(Vector3.UP, deg_to_rad(deg))
			VfxLib.spawn_pulse(root, CombatIds.CHAR_CLAUDE, chest + side_dir * 1.8,
					side_dir, Color("#d6122c"), Color("#ffd470"), 2.45, 0.30, 0.0, 3.6, false)


static func execute_denial_wave(fighter: FighterController, aim: Vector3, dmg_mul: float,
		low_perf: bool, hit_cb: Callable) -> bool:
	AudioManager.play("skill_fengjin", -3.0)
	var max_range: float = RangeRules.get_slot_range(CombatIds.CHAR_CLAUDE, CombatIds.SLOT_R)
	var flat_aim: Vector3 = fighter._unit_or(Vector3(aim.x, 0.0, aim.z), RangeRules.resolve_manual_forward(fighter))
	var arena: Node = fighter.arena_ref
	spawn_denial_cone_fx(arena, fighter, flat_aim, low_perf)
	var is_auth: bool = _is_authority()
	if is_auth:
		deny_incoming_projectiles(fighter, flat_aim, max_range)

	var chest: Vector3 = Vector3.UP * 1.05
	var verdict_triggered: bool = false
	for cand: Variant in fighter._combat_targets():
		var foe: FighterController = cand as FighterController
		if not fighter._is_live_enemy(foe):
			continue
		if not is_in_denial_cone(fighter.global_position, flat_aim, foe.global_position, max_range):
			continue
		if not fighter._has_melee_los(fighter.global_position + chest, foe.global_position + chest, foe):
			continue
		var counter: bool = is_auth and is_verdict_vulnerable(foe)
		var away: Vector3 = Vector3(foe.global_position.x - fighter.global_position.x, 0.0,
				foe.global_position.z - fighter.global_position.z)
		var push_dir: Vector3 = away.normalized() if away.length_squared() > 0.01 else flat_aim
		var dmg: float = (BASE_R_DAMAGE + (VERDICT_BONUS_DAMAGE if counter else 0.0)) * dmg_mul
		var sil: float = BASE_R_SILENCE + (VERDICT_BONUS_SILENCE if counter else 0.0)
		hit_cb.call(fighter, foe, dmg, push_dir * 18.0 + Vector3(0.0, 5.0, 0.0), sil)
		if counter:
			verdict_triggered = true
			if _arena_live(arena):
				if arena is Node3D:
					VfxLib.spawn_pulse(arena as Node3D, CombatIds.CHAR_CLAUDE, foe.global_position + Vector3.UP,
							Vector3.UP, Color("#ffd470"), Color("#ff3455"), 2.35, 0.30, 2.4, 0.0, low_perf)
				if arena.has_method("spawn_status_text"):
					arena.spawn_status_text(foe.global_position + Vector3(0.0, 0.45, 0.0),
							"审判破招!", Color("#ffd470"))

	if is_auth and verdict_triggered:
		fighter.mp = minf(fighter.max_mp, fighter.mp + VERDICT_MP_REWARD)
		fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
		_sync_lan_vitals(fighter)
		fighter.state_badge_changed.emit("审判破招 +%dMP" % int(VERDICT_MP_REWARD), Color("#ffd470"))
	return true
