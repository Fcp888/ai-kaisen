extends RefCounted
## 双星游侠专属「双星折射印记 → 星辉折射爆裂」连携模块：
## Q 紫星连射 / E 超新星群 / R 星雨命中按施法者分槽叠加折射印记，
## 满层触发星辉折射爆裂（范围伤害 + 少量回蓝 + 独立计时疾速，绝不跨局污染 move_speed）。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

const MAX_STACKS: int = 3
const MARK_TTL_MS: int = 5500
const BURST_CD_MS: int = 650
const POPUP_CD_MS: int = 320
const BURST_RADIUS: float = 5.4
const BURST_DAMAGE: float = 46.0
const BURST_MP_REWARD: float = 6.0
const SPEED_BOOST_MUL: float = 1.24
const SPEED_BOOST_MS: int = 2200

const _META_MARKS := &"_gemini_refract_marks"
const _META_POPUP := &"_gemini_refract_popup_ms"
const _META_SPEED_UNTIL := &"_gemini_speed_until_ms"
const _META_BASE_SPEED := &"_gemini_base_move_speed"
const _LEGACY_METAS: Array[StringName] = [
	&"_gemini_refract_stacks",
	&"_gemini_refract_expire_ms",
	&"_gemini_refract_caster_id",
	&"_gemini_refract_burst_cd_ms",
	&"_gemini_speed_boost_token",
]


static func _arena_live(arena: Node) -> bool:
	if not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.is_inside_tree():
		return false
	if arena.has_method("is_match_running") and not bool(arena.call("is_match_running")):
		return false
	return true


static func _base_speed_of(fighter: FighterController) -> float:
	if fighter.has_meta(_META_BASE_SPEED):
		return float(fighter.get_meta(_META_BASE_SPEED, fighter.move_speed))
	if fighter.char_info.has("move_speed"):
		return float(fighter.char_info["move_speed"])
	return fighter.move_speed


static func clear_state(fighter: FighterController) -> void:
	if not is_instance_valid(fighter):
		return
	if fighter.has_meta(_META_BASE_SPEED) or fighter.has_meta(_META_SPEED_UNTIL):
		fighter.move_speed = _base_speed_of(fighter)
	for key: StringName in [_META_MARKS, _META_POPUP, _META_SPEED_UNTIL, _META_BASE_SPEED]:
		if fighter.has_meta(key):
			fighter.remove_meta(key)
	for legacy: StringName in _LEGACY_METAS:
		if fighter.has_meta(legacy):
			fighter.remove_meta(legacy)


static func get_speed_mul(fighter: FighterController) -> float:
	if not is_instance_valid(fighter):
		return 1.0
	var until_ms: int = int(fighter.get_meta(_META_SPEED_UNTIL, 0))
	return SPEED_BOOST_MUL if (until_ms > 0 and Time.get_ticks_msec() <= until_ms) else 1.0


static func tick_speed_surge(fighter: FighterController) -> void:
	if not is_instance_valid(fighter) or not fighter.has_meta(_META_SPEED_UNTIL):
		return
	var until_ms: int = int(fighter.get_meta(_META_SPEED_UNTIL, 0))
	if Time.get_ticks_msec() >= until_ms:
		fighter.move_speed = _base_speed_of(fighter)
		if fighter.has_meta(_META_SPEED_UNTIL):
			fighter.remove_meta(_META_SPEED_UNTIL)
		if fighter.has_meta(_META_BASE_SPEED):
			fighter.remove_meta(_META_BASE_SPEED)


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
		if not (entry is Dictionary):
			stale.append(int(key))
			continue
		var d: Dictionary = entry as Dictionary
		var exp_ms: int = int(d.get("expire_ms", 0))
		var cd_ms: int = int(d.get("burst_cd_ms", 0))
		if now_ms > exp_ms and now_ms >= cd_ms:
			stale.append(int(key))
	for k: int in stale:
		marks.erase(k)
	return marks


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
	if p.proj_type not in ["gemini_star", "gemini_super_star"]:
		return
	var caster: FighterController = p.owner_fighter as FighterController
	var arena: Node = p.arena_ref
	if (not is_instance_valid(caster) or caster.is_queued_for_deletion() or caster.is_dead
			or caster.char_id != CombatIds.CHAR_GEMINI or not _arena_live(arena)):
		return
	var delta: int = 2 if p.proj_type == "gemini_super_star" else 1
	for raw: Variant in p.hit_targets:
		var target: FighterController = raw as FighterController
		if is_instance_valid(target) and not target.is_queued_for_deletion() and not target.is_dead:
			add_refraction_stack(caster, target, delta)


static func add_refraction_stack(caster: FighterController, target: FighterController, delta: int = 1) -> int:
	if not is_instance_valid(caster) or not is_instance_valid(target) or target.is_dead or caster == target:
		return 0
	if GameState.are_allies(caster.team_id, target.team_id, GameState.match_format):
		return 0
	var now_ms: int = Time.get_ticks_msec()
	var cid: int = caster.get_instance_id()
	var marks: Dictionary = _get_marks(target, now_ms)
	var entry: Dictionary = marks.get(cid, {}) as Dictionary
	var prev_exp: int = int(entry.get("expire_ms", 0))
	var burst_cd: int = int(entry.get("burst_cd_ms", 0))
	var stacks: int = int(entry.get("stacks", 0)) if now_ms <= prev_exp else 0
	stacks = mini(MAX_STACKS, stacks + maxi(1, delta))

	if stacks >= MAX_STACKS and now_ms >= burst_cd:
		marks[cid] = {
			"stacks": 0,
			"expire_ms": 0,
			"burst_cd_ms": now_ms + BURST_CD_MS,
		}
		target.set_meta(_META_MARKS, marks)
		_trigger_refraction_burst(caster, target)
		return 0

	# 爆裂冷却期内封顶 MAX_STACKS - 1，避免冷却结束瞬间被单颗擦弹白嫖满爆。
	if now_ms < burst_cd:
		stacks = mini(MAX_STACKS - 1, stacks)
	marks[cid] = {
		"stacks": stacks,
		"expire_ms": now_ms + MARK_TTL_MS,
		"burst_cd_ms": burst_cd,
	}
	target.set_meta(_META_MARKS, marks)

	var arena: Node = caster.arena_ref
	if _arena_live(arena):
		if arena is Node3D:
			StageProps.spawn_ring(arena as Node3D, target.global_position + Vector3(0.0, 0.95, 0.0),
					Color(0.50, 0.88, 1.0, 0.72), 0.25, 1.05 + float(stacks) * 0.16, 0.20,
					Vector3(0.35, 0.0, 0.2), 0.0, Color(0.76, 0.42, 1.0, 0.65))
		var last_pop: int = int(target.get_meta(_META_POPUP, -10000))
		if now_ms - last_pop >= POPUP_CD_MS and arena.has_method("spawn_status_text"):
			target.set_meta(_META_POPUP, now_ms)
			arena.spawn_status_text(target.global_position + Vector3(0.0, 0.25, 0.0),
					"折射 ×%d" % stacks, Color("#a58cff"))
	return stacks


static func _trigger_refraction_burst(caster: FighterController, target: FighterController) -> void:
	var arena: Node = caster.arena_ref
	if not _arena_live(arena):
		return
	var center: Vector3 = target.global_position + Vector3.UP * 0.9
	AudioManager.play("skill_star", 3.5)
	var low: bool = arena.has_method("_is_low_perf") and bool(arena.call("_is_low_perf"))
	if arena is Node3D:
		var root: Node3D = arena as Node3D
		VfxLib.spawn_pulse(root, CombatIds.CHAR_GEMINI, center, Vector3.UP,
				Color("#683eff"), Color("#80dfff"), 3.6, 0.34, 4.2, 0.0, low)
		StageProps.spawn_ring(root, center, Color(0.50, 0.90, 1.0, 0.88),
				0.38, 3.8, 0.28, Vector3(0.22, 0.0, -0.18), 0.0, Color(1.0, 0.48, 0.92, 0.72))
	if arena.has_method("spawn_status_text"):
		arena.spawn_status_text(target.global_position + Vector3(0.0, 0.42, 0.0),
				"星辉折射爆裂!", Color("#80dfff"))

	var dmg_mul: float = 1.20 if caster.domain_buff_id == CombatIds.CHAR_CHATGPT else 1.0
	var chest: Vector3 = Vector3.UP * 1.0
	for cand: Variant in caster._combat_targets():
		var foe: FighterController = cand as FighterController
		if not caster._is_live_enemy(foe) or foe.invuln_timer > 0.0:
			continue
		if Vector2(foe.global_position.x - center.x, foe.global_position.z - center.z).length() > BURST_RADIUS:
			continue
		if not caster._has_melee_los(center, foe.global_position + chest, foe):
			continue
		var away: Vector3 = Vector3(foe.global_position.x - center.x, 0.0, foe.global_position.z - center.z)
		var push: Vector3 = (away.normalized() * 4.5 + Vector3(0.0, 1.4, 0.0)) if away.length_squared() > 0.01 else Vector3(0.0, 1.4, 0.0)
		foe.take_hit(BURST_DAMAGE * dmg_mul, push, false, caster, 0.0, {
			"hit_kind": Feel.HIT_KIND_PROJECTILE,
			"flash_strength": 0.45,
		})

	caster.mp = minf(caster.max_mp, caster.mp + BURST_MP_REWARD)
	caster.mp_changed.emit(caster.mp, caster.max_mp)
	if NetworkManager.is_lan_active() and NetworkManager.is_hosting and not caster.multiplayer.get_peers().is_empty():
		caster.rpc("_rpc_apply_auth_vitals", caster.hp, caster.mp, caster.ult, caster.is_dead,
				caster.silence_timer, caster.overload_timer, "", Color.WHITE)
	_grant_speed_surge(caster)


static func _grant_speed_surge(caster: FighterController) -> void:
	if not is_instance_valid(caster) or caster.is_queued_for_deletion() or not caster.is_inside_tree():
		return
	var base_speed: float = _base_speed_of(caster)
	caster.set_meta(_META_BASE_SPEED, base_speed)
	caster.set_meta(_META_SPEED_UNTIL, Time.get_ticks_msec() + SPEED_BOOST_MS)
	caster.move_speed = base_speed * SPEED_BOOST_MUL
	caster.state_badge_changed.emit("星辉折射 · 疾速!", Color("#80dfff"))


static func spawn_prism_e_cast_fx(arena: Node, _caster: Node3D, pos: Vector3, low_perf: bool) -> void:
	if not _arena_live(arena):
		return
	if arena is Node3D:
		var root: Node3D = arena as Node3D
		VfxLib.spawn_pulse(root, CombatIds.CHAR_GEMINI, pos + Vector3.UP * 1.1,
				Vector3.UP, Color("#683eff"), Color("#80dfff"), 2.9, 0.34, 3.6, 0.18, low_perf)
		if not low_perf:
			VfxLib.spawn_pulse(root, CombatIds.CHAR_GEMINI, pos + Vector3.UP * 1.25,
					Vector3.UP, Color("#80dfff"), Color("#ff74ec"), 2.1, 0.28, -4.4, 0.24, false)
