extends RefCounted
## 小鲸鲸专属「挂单 → 拉扯 → 结算」计费闭环：
## Q 命中按施法者分槽叠加计费印记；R 恢复深海漩涡强拉扯与少量潮汐晶刺视觉，
## 命中带印记目标触发有上限结算回蓝与保速额外真伤。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const GroundSpikesFx = preload("res://scripts/combat/GroundSpikesFx.gd")

const MAX_STACKS: int = 3
const MARK_TTL_MS: int = 6000
const POPUP_CD_MS: int = 320
const SETTLE_MP_BASE: float = 6.0
const SETTLE_MP_PER_STACK: float = 4.0
const SETTLE_MP_CAST_CAP: float = 24.0
const SETTLE_MP_WIN_MS: int = 250
const SETTLE_TRUE_DMG_PER_STACK: float = 5.2
const VORTEX_PULL_SPEED: float = 12.5
const VORTEX_PULL_LIFT: float = 4.8
const VORTEX_SPLASH_RADIUS: float = 4.8
const VORTEX_SPLASH_DMG: float = 36.0

const _META_MARKS := &"_whale_bill_marks"
const _META_POPUP := &"_whale_bill_popup_ms"
const _META_SETTLE_WIN_MS := &"_whale_settle_win_ms"
const _META_SETTLE_MP_USED := &"_whale_settle_mp_used"
const _LEGACY_METAS: Array[StringName] = [
	&"_whale_bill_stacks",
	&"_whale_bill_expire_ms",
	&"_whale_bill_caster_id",
]


static func _arena_live(arena: Node) -> bool:
	if not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.is_inside_tree():
		return false
	if arena.has_method("is_match_running") and not bool(arena.call("is_match_running")):
		return false
	return true


static func clear_state(fighter: FighterController) -> void:
	if not is_instance_valid(fighter):
		return
	for key: StringName in [_META_MARKS, _META_POPUP, _META_SETTLE_WIN_MS, _META_SETTLE_MP_USED]:
		if fighter.has_meta(key):
			fighter.remove_meta(key)
	for legacy: StringName in _LEGACY_METAS:
		if fighter.has_meta(legacy):
			fighter.remove_meta(legacy)


static func _get_marks(target: FighterController, now_ms: int) -> Dictionary:
	if not target.has_meta(_META_MARKS):
		return {}
	var raw: Variant = target.get_meta(_META_MARKS)
	if not (raw is Dictionary):
		return {}
	var marks: Dictionary = raw as Dictionary
	var stale: Array[int] = []
	for key: Variant in marks.keys():
		var entry: Variant = marks[key]
		if not (entry is Dictionary) or now_ms > int((entry as Dictionary).get("expire_ms", 0)):
			stale.append(int(key))
	for k: int in stale:
		marks.erase(k)
	return marks


static func _consume_mp_budget(fighter: FighterController, want_mp: float, now_ms: int) -> float:
	var win_end: int = int(fighter.get_meta(_META_SETTLE_WIN_MS, 0))
	var used: float = float(fighter.get_meta(_META_SETTLE_MP_USED, 0.0)) if now_ms <= win_end else 0.0
	if now_ms > win_end:
		fighter.set_meta(_META_SETTLE_WIN_MS, now_ms + SETTLE_MP_WIN_MS)
	var avail: float = maxf(0.0, SETTLE_MP_CAST_CAP - used)
	var granted: float = minf(want_mp, avail)
	fighter.set_meta(_META_SETTLE_MP_USED, used + granted)
	return granted


static func ensure_arena_hook(arena: Node) -> void:
	if not is_instance_valid(arena) or arena.is_queued_for_deletion():
		return
	if not arena.child_entered_tree.is_connected(_on_arena_child_entered):
		arena.child_entered_tree.connect(_on_arena_child_entered)


static func _on_arena_child_entered(node: Node) -> void:
	if node is Projectile and not node.tree_exiting.is_connected(_on_projectile_exiting):
		node.tree_exiting.connect(_on_projectile_exiting.bind(node), Object.CONNECT_ONE_SHOT)


static func _on_projectile_exiting(p: Projectile) -> void:
	if not is_instance_valid(p) or p.hit_targets.is_empty():
		return
	if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
		return
	if p.proj_type not in ["water", "orb"]:
		return
	var caster: FighterController = p.owner_fighter as FighterController
	var arena: Node = p.arena_ref
	if (not is_instance_valid(caster) or caster.is_queued_for_deletion() or caster.is_dead
			or caster.char_id != CombatIds.CHAR_WHALE or not _arena_live(arena)):
		return
	for raw: Variant in p.hit_targets:
		var target: FighterController = raw as FighterController
		if is_instance_valid(target) and not target.is_queued_for_deletion() and not target.is_dead:
			apply_billing_mark(caster, target)


static func apply_billing_mark(caster: FighterController, target: FighterController) -> int:
	if not is_instance_valid(caster) or not is_instance_valid(target) or target.is_dead or caster == target:
		return 0
	if GameState.are_allies(caster.team_id, target.team_id, GameState.match_format):
		return 0
	var now_ms: int = Time.get_ticks_msec()
	var cid: int = caster.get_instance_id()
	var marks: Dictionary = _get_marks(target, now_ms)
	var prev_entry: Dictionary = marks.get(cid, {}) as Dictionary
	var prev_stacks: int = int(prev_entry.get("stacks", 0))
	var stacks: int = mini(MAX_STACKS, prev_stacks + 1)
	marks[cid] = {
		"stacks": stacks,
		"expire_ms": now_ms + MARK_TTL_MS,
	}
	target.set_meta(_META_MARKS, marks)

	var arena: Node = caster.arena_ref
	if _arena_live(arena):
		if arena is Node3D:
			StageProps.spawn_ring(arena as Node3D, target.global_position + Vector3(0.0, 0.16, 0.0),
					Color(0.24, 0.84, 1.0, 0.78), 0.35, 1.25 + float(stacks) * 0.22, 0.24,
					Vector3.ZERO, 0.06, Color(1.0, 0.83, 0.40, 0.70))
		var last_pop: int = int(target.get_meta(_META_POPUP, -10000))
		if now_ms - last_pop >= POPUP_CD_MS and arena.has_method("spawn_status_text"):
			target.set_meta(_META_POPUP, now_ms)
			arena.spawn_status_text(target.global_position + Vector3(0.0, 0.25, 0.0),
					"计费 ×%d" % stacks, Color("#6be6ff") if stacks < MAX_STACKS else Color("#ffd466"))
	return stacks


static func get_billing_stacks(caster: FighterController, target: FighterController) -> int:
	if not is_instance_valid(caster) or not is_instance_valid(target):
		return 0
	var now_ms: int = Time.get_ticks_msec()
	var marks: Dictionary = _get_marks(target, now_ms)
	var cid: int = caster.get_instance_id()
	if not marks.has(cid):
		return 0
	var entry: Dictionary = marks[cid] as Dictionary
	return maxi(0, int(entry.get("stacks", 0)))


static func spawn_vortex_fx(arena: Node, center: Vector3, low_perf: bool) -> void:
	if not _arena_live(arena):
		return
	if arena.has_method("spawn_shockwave"):
		arena.spawn_shockwave(center + Vector3(0.0, 0.2, 0.0), Color(0.16, 0.72, 1.0), 7.8)
	if arena is Node3D:
		var root: Node3D = arena as Node3D
		VfxLib.spawn_pulse(root, CombatIds.CHAR_WHALE, center + Vector3.UP * 0.14,
				Vector3.UP, Color("#0a46b8"), Color("#50dcff"), 5.0, 0.62, 5.2, 0.22, low_perf)
		VfxLib.spawn_pulse(root, CombatIds.CHAR_WHALE, center + Vector3.UP * 0.26,
				Vector3.UP, Color("#1278e8"), Color("#8ef3ff"), 3.4, 0.54, -6.4, 0.30, low_perf)
		if not low_perf:
			VfxLib.spawn_pulse(root, CombatIds.CHAR_WHALE, center + Vector3.UP * 0.36,
					Vector3.UP, Color("#38c8ff"), Color("#ffd466"), 2.1, 0.46, 7.8, 0.38, false)
		# 少量紧凑潮汐晶刺作漩涡点缀，区别于粗重地刺。
		GroundSpikesFx.spawn(arena, center, Color("#38c8ff"), 3.1, 4, low_perf)


static func compute_pull_impulse(fighter: FighterController, target: FighterController, flat_aim: Vector3) -> Vector3:
	var anchor: Vector3 = fighter.global_position + flat_aim * 2.2
	var to_anchor: Vector3 = Vector3(anchor.x - target.global_position.x, 0.0, anchor.z - target.global_position.z)
	var dir: Vector3 = to_anchor.normalized() if to_anchor.length_squared() > 0.04 else -flat_aim
	return dir * VORTEX_PULL_SPEED + Vector3(0.0, VORTEX_PULL_LIFT, 0.0)


static func pull_nearby_enemies(fighter: FighterController, primary: FighterController, center: Vector3,
		dmg_mul: float, hit_cb: Callable) -> void:
	if not is_instance_valid(fighter) or not hit_cb.is_valid():
		return
	var chest: Vector3 = Vector3.UP * 1.05
	for cand: Variant in fighter._combat_targets():
		var foe: FighterController = cand as FighterController
		if foe == primary or not fighter._is_live_enemy(foe):
			continue
		if Vector2(foe.global_position.x - center.x, foe.global_position.z - center.z).length() > VORTEX_SPLASH_RADIUS:
			continue
		if not fighter._has_melee_los(fighter.global_position + chest, foe.global_position + chest, foe):
			continue
		var to_center: Vector3 = Vector3(center.x - foe.global_position.x, 0.0, center.z - foe.global_position.z)
		var pull_dir: Vector3 = to_center.normalized() if to_center.length_squared() > 0.01 else Vector3.ZERO
		hit_cb.call(fighter, foe, VORTEX_SPLASH_DMG * dmg_mul, pull_dir * 8.5 + Vector3(0.0, 3.6, 0.0), 0.0)
		settle_billing_mark(fighter, foe)


static func settle_billing_mark(fighter: FighterController, target: FighterController) -> int:
	if not is_instance_valid(fighter) or not is_instance_valid(target) or target.is_dead:
		return 0
	if target.invuln_timer > 0.0 or target._dodge_invulnerable:
		return 0
	var stacks: int = get_billing_stacks(fighter, target)
	if stacks <= 0:
		return 0
	var now_ms: int = Time.get_ticks_msec()
	var marks: Dictionary = _get_marks(target, now_ms)
	marks.erase(caster_id_of(fighter))
	if marks.is_empty():
		if target.has_meta(_META_MARKS):
			target.remove_meta(_META_MARKS)
	else:
		target.set_meta(_META_MARKS, marks)
	if NetworkManager.is_lan_active() and not NetworkManager.is_hosting:
		return stacks

	var want_mp: float = SETTLE_MP_BASE + float(stacks) * SETTLE_MP_PER_STACK
	var mp_gain: float = _consume_mp_budget(fighter, want_mp, now_ms)
	if mp_gain > 0.0:
		fighter.mp = minf(fighter.max_mp, fighter.mp + mp_gain)
		fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
		if NetworkManager.is_lan_active() and NetworkManager.is_hosting and not fighter.multiplayer.get_peers().is_empty():
			fighter.rpc("_rpc_apply_auth_vitals", fighter.hp, fighter.mp, fighter.ult, fighter.is_dead,
					fighter.silence_timer, fighter.overload_timer, "", Color.WHITE)

	# 额外真伤保速结算：保留主漩涡拉扯速度与硬直，绝不被二次 take_hit 清零。
	var true_dmg: float = SETTLE_TRUE_DMG_PER_STACK * float(stacks)
	var red: float = 0.65 if target.domain_buff_id == CombatIds.CHAR_CLAUDE else 1.0
	if target.shield_timer > 0.0:
		red = minf(red, 0.25)
	var effective_dmg: float = minf(true_dmg / maxf(red, 0.25), true_dmg * 2.0)
	if is_instance_valid(target) and not target.is_dead:
		var saved_vel: Vector3 = target.velocity
		var saved_hit_dir: Vector3 = target.hit_direction
		var saved_hitstun: float = target.hitstun_timer
		var saved_hitstun_dur: float = target.hitstun_duration
		var saved_state_timer: float = target.state_timer
		target.take_hit(effective_dmg, saved_vel, false, fighter, 0.0, {
			"hit_kind": Feel.HIT_KIND_BEAM,
			"flash_strength": 0.0,
		})
		if is_instance_valid(target) and not target.is_dead and saved_vel.length_squared() > 0.01:
			target.velocity = saved_vel
			target.hit_direction = saved_hit_dir
			target.hitstun_timer = maxf(target.hitstun_timer, saved_hitstun)
			target.hitstun_duration = maxf(target.hitstun_duration, saved_hitstun_dur)
			target.state_timer = maxf(target.state_timer, saved_state_timer)

	var arena: Node = fighter.arena_ref
	if _arena_live(arena):
		if arena is Node3D:
			VfxLib.spawn_pulse(arena as Node3D, CombatIds.CHAR_WHALE, target.global_position + Vector3.UP * 0.9,
					Vector3.UP, Color("#ffd466"), Color("#50dcff"), 2.4, 0.34, -4.0, 0.25)
		if arena.has_method("spawn_status_text") and mp_gain > 0.0:
			arena.spawn_status_text(target.global_position + Vector3(0.0, 0.45, 0.0),
					"账单结算 +%dMP!" % int(round(mp_gain)), Color("#ffd466"))
	if mp_gain > 0.0:
		fighter.state_badge_changed.emit("账单结算 +%dMP" % int(round(mp_gain)), Color("#50dcff"))
	return stacks


static func caster_id_of(fighter: FighterController) -> int:
	return fighter.get_instance_id()
