extends RefCounted
## 白龙娘专属「龙翼突进 → 龙翼充盈 → 强化 Q 翼光扩爆」闭环：
## E 本身严格保持 mobility_only（0 直接伤害 / 0 击飞），突进结束后获得 ~2.2s 龙翼充盈，
## 下一发 Q 提速扩爆并在命中时触发圣白翼光震荡（跳过主目标二次打断，仅震荡周边敌人）。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

const DASH_LEAD_MS: int = 360
const AURA_AFTER_DASH_MS: int = 2200
const LAN_REMOTE_GRACE_MS: int = 150
const EMPOWERED_SPEED: float = 38.0
const EMPOWERED_RADIUS: float = 1.25
const EMPOWERED_DAMAGE: float = 139.0
const SHOCKWAVE_RADIUS: float = 4.6
const SHOCKWAVE_DAMAGE: float = 25.0
const SHOCKWAVE_KNOCKBACK: float = 6.5
const ORB_DAMAGE_MUL: float = 1.12

const _META_UNTIL := &"_chatgpt_dragon_aura_until_ms"
const _META_TOKEN := &"_chatgpt_dragon_aura_token"
const _META_TWEEN := &"_chatgpt_dragon_aura_tween"
const _META_Q_MUL := &"_chatgpt_empowered_q_mul"
const _META_ORB_BOOSTED := &"_chatgpt_orb_boosted"


static func _arena_live(arena: Node) -> bool:
	if not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.is_inside_tree():
		return false
	if arena.has_method("is_match_running") and not bool(arena.call("is_match_running")):
		return false
	return true


static func _kill_aura_tween(fighter: FighterController) -> void:
	if not fighter.has_meta(_META_TWEEN):
		return
	var old_tw: Variant = fighter.get_meta(_META_TWEEN)
	if fighter.has_meta(_META_TWEEN):
		fighter.remove_meta(_META_TWEEN)
	if old_tw is Tween and is_instance_valid(old_tw):
		(old_tw as Tween).kill()


static func ensure_orb_hook(arena: Node) -> void:
	if not is_instance_valid(arena) or arena.is_queued_for_deletion():
		return
	if not arena.child_entered_tree.is_connected(_on_arena_child_entered):
		arena.child_entered_tree.connect(_on_arena_child_entered)


static func _on_arena_child_entered(node: Node) -> void:
	if node is Projectile:
		_boost_orbit_orb.call_deferred(node)


static func _boost_orbit_orb(node: Node) -> void:
	if not (node is Projectile):
		return
	var p: Projectile = node as Projectile
	if not is_instance_valid(p) or p.is_queued_for_deletion() or p.proj_type != "orb":
		return
	if p.has_meta(_META_ORB_BOOSTED):
		return
	var caster: FighterController = p.owner_fighter as FighterController
	if not is_instance_valid(caster) or caster.char_id != CombatIds.CHAR_CHATGPT:
		return
	p.set_meta(_META_ORB_BOOSTED, true)
	p.damage *= ORB_DAMAGE_MUL


static func clear_state(fighter: FighterController) -> void:
	if not is_instance_valid(fighter):
		return
	var next_token: int = int(fighter.get_meta(_META_TOKEN, 0)) + 1
	fighter.set_meta(_META_TOKEN, next_token)
	_kill_aura_tween(fighter)
	if fighter.has_meta(_META_UNTIL):
		fighter.remove_meta(_META_UNTIL)


static func grant_after_dash(fighter: FighterController) -> void:
	if not is_instance_valid(fighter) or fighter.is_queued_for_deletion() or not fighter.is_inside_tree():
		return
	_kill_aura_tween(fighter)
	var token: int = int(fighter.get_meta(_META_TOKEN, 0)) + 1
	fighter.set_meta(_META_TOKEN, token)
	fighter.set_meta(_META_UNTIL, Time.get_ticks_msec() + DASH_LEAD_MS + AURA_AFTER_DASH_MS)

	# 突进结束帧亮起龙翼充盈视觉与提示，不造成任何伤害或击飞。
	var tw: Tween = fighter.create_tween()
	fighter.set_meta(_META_TWEEN, tw)
	tw.tween_interval(0.34)
	tw.tween_callback(_on_dash_finished.bind(fighter, token))


static func _on_dash_finished(fighter: FighterController, token: int) -> void:
	if not is_instance_valid(fighter) or fighter.is_queued_for_deletion() or not fighter.is_inside_tree() or fighter.is_dead:
		return
	if int(fighter.get_meta(_META_TOKEN, 0)) != token or not has_aura(fighter):
		return
	var arena: Node = fighter.arena_ref
	if not _arena_live(arena):
		return
	fighter.state_badge_changed.emit("龙翼充盈!", Color("#e4f3ff"))
	var low: bool = arena.has_method("_is_low_perf") and bool(arena.call("_is_low_perf"))
	if arena is Node3D:
		VfxLib.spawn_pulse(arena as Node3D, CombatIds.CHAR_CHATGPT, fighter.global_position + Vector3.UP * 1.05,
				Vector3.UP, Color("#fcffff"), Color("#ffda83"), 2.1, 0.30, 1.8, 0.15, low)


static func has_aura(fighter: FighterController) -> bool:
	if not is_instance_valid(fighter):
		return false
	var until_ms: int = int(fighter.get_meta(_META_UNTIL, 0))
	if until_ms <= 0:
		return false
	var grace: int = LAN_REMOTE_GRACE_MS if (
			NetworkManager.is_lan_active() and NetworkManager.is_hosting and not fighter.is_local_player) else 0
	return Time.get_ticks_msec() <= until_ms + grace


static func consume_aura(fighter: FighterController) -> bool:
	if not has_aura(fighter):
		return false
	fighter.set_meta(_META_UNTIL, 0)
	return true


static func spawn_empowered_cast_fx(fighter: FighterController, spawn_pos: Vector3, aim: Vector3, low_perf: bool) -> void:
	var arena: Node = fighter.arena_ref
	if not _arena_live(arena):
		return
	if arena is Node3D:
		VfxLib.spawn_pulse(arena as Node3D, CombatIds.CHAR_CHATGPT, spawn_pos,
				aim, Color("#fcffff"), Color("#ffda83"), 2.45, 0.28, 0.0, 2.2, low_perf)
	if arena.has_method("spawn_status_text"):
		arena.spawn_status_text(fighter.global_position + Vector3(0.0, 0.35, 0.0), "龙翼充盈 · 扩爆!", Color("#ffda83"))


static func attach_empowered_q_hook(fighter: FighterController, dmg_mul: float) -> void:
	var arena: Node = fighter.arena_ref
	if not is_instance_valid(arena) or arena.is_queued_for_deletion():
		return
	var count: int = arena.get_child_count()
	var p: Projectile = null
	for i: int in range(count - 1, -1, -1):
		var cand: Projectile = arena.get_child(i) as Projectile
		if (cand != null and is_instance_valid(cand) and not cand.is_queued_for_deletion()
				and cand.owner_fighter == fighter and cand.proj_type == "dragon"
				and not cand.has_meta(_META_Q_MUL)):
			p = cand
			break
	if p == null:
		return
	p.set_meta(_META_Q_MUL, dmg_mul)
	if not p.tree_exiting.is_connected(_on_empowered_q_exiting):
		p.tree_exiting.connect(_on_empowered_q_exiting.bind(p), Object.CONNECT_ONE_SHOT)


static func _on_empowered_q_exiting(p: Projectile) -> void:
	if not is_instance_valid(p) or p.hit_targets.is_empty():
		return
	if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
		return
	var caster: FighterController = p.owner_fighter as FighterController
	var arena: Node = p.arena_ref
	if (not is_instance_valid(caster) or caster.is_queued_for_deletion() or caster.is_dead
			or not _arena_live(arena)):
		return
	var dmg_mul: float = float(p.get_meta(_META_Q_MUL, 1.0))
	var hit_pos: Vector3 = p.global_position
	var low: bool = arena.has_method("_is_low_perf") and bool(arena.call("_is_low_perf"))
	if arena.has_method("spawn_shockwave"):
		arena.spawn_shockwave(hit_pos, Color(0.92, 0.97, 1.0), 5.6)
	if arena is Node3D:
		VfxLib.spawn_pulse(arena as Node3D, CombatIds.CHAR_CHATGPT, hit_pos,
				Vector3.UP, Color("#fcffff"), Color("#ffda83"), 3.4, 0.32, 2.2, 0.0, low)

	var chest: Vector3 = Vector3.UP * 1.0
	for cand: Variant in caster._combat_targets():
		var foe: FighterController = cand as FighterController
		if not caster._is_live_enemy(foe) or foe.invuln_timer > 0.0:
			continue
		if foe in p.hit_targets:
			# 主目标已承受强化 Q 本体伤害与击飞，跳过二次 take_hit 防止叠伤并清零击飞速度。
			continue
		if Vector2(foe.global_position.x - hit_pos.x, foe.global_position.z - hit_pos.z).length() > SHOCKWAVE_RADIUS:
			continue
		if not caster._has_melee_los(hit_pos, foe.global_position + chest, foe):
			continue
		var away: Vector3 = Vector3(foe.global_position.x - hit_pos.x, 0.0, foe.global_position.z - hit_pos.z)
		var push: Vector3 = away.normalized() * SHOCKWAVE_KNOCKBACK + Vector3(0.0, 2.2, 0.0) if away.length_squared() > 0.01 else Vector3(0.0, 2.2, 0.0)
		foe.take_hit(SHOCKWAVE_DAMAGE * dmg_mul, push, false, caster, 0.0, {
			"hit_kind": Feel.HIT_KIND_SHOCKWAVE,
			"flash_strength": 0.55,
		})
