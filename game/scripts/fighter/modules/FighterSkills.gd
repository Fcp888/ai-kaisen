extends RefCounted
## 本地与联机共用施法、打断退款和持续技能效果。释放帧通过控制器分派到领域或 SkillKits。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const HitRules = preload("res://scripts/combat/HitReactionRules.gd")
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const _SURGE_QUERY := &"_fighter_surge_query"

static func begin_cast(fighter: FighterController, slot: String, aim: Vector3) -> void:
	if fighter.attack_duration > 0.0:
		FighterController.FighterMelee._close_swing(fighter, false)
	fighter._surge_pending = false
	fighter.cast_slot = slot
	fighter.cast_aim = fighter._unit_or(aim, -fighter.global_transform.basis.z)
	fighter.cast_elapsed = 0.0
	match slot:
		CombatIds.SLOT_F:
			fighter.cast_release_at = 0.24
			fighter.cast_duration = 0.96
		CombatIds.SLOT_E:
			fighter.cast_release_at = 0.11 if fighter.char_id == CombatIds.CHAR_CHATGPT else 0.22
			fighter.cast_duration = 0.62 if fighter.char_id == CombatIds.CHAR_CHATGPT else 0.72
		CombatIds.SLOT_R:
			fighter.cast_release_at = 0.20
			fighter.cast_duration = 0.66
		_:
			fighter.cast_release_at = 0.18
			fighter.cast_duration = 0.58
	fighter.cast_fired = false
	fighter.state_name = "cast"
	fighter.state_timer = fighter.cast_duration
	fighter.brake_timer = 0.0
	if slot == CombatIds.SLOT_F:
		fighter._pre_domain_invuln = fighter.invuln_timer
		fighter._pre_domain_dodge = fighter._dodge_invulnerable
		fighter._dodge_invulnerable = false
		fighter.invuln_timer = maxf(fighter.invuln_timer, 1.1)
		if fighter.is_on_floor() and not fighter.remote_action_only:
			fighter.velocity.y = maxf(fighter.velocity.y, 1.6)
	fighter.spring_pitch_vel += 0.50
	fighter.spring_y_vel += 0.25 if slot == CombatIds.SLOT_F else 0.18
	fighter._play_cast_anim()
	if slot in CombatIds.BASIC_SLOTS:
		FighterController.FighterVisuals.begin_cast_glow(fighter)
	# 资源由控制器在起手前预扣，远端纯表现镜像没有退款快照。
	var pending := fighter._pending_cast_refund
	if not pending.is_empty():
		if float(pending.get("mp_cost", 0.0)) > 0.0:
			fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
		if fighter.ult != float(pending.get("ult_before", fighter.ult)):
			fighter.ult_changed.emit(fighter.ult, fighter.max_ult)

# 深海漩涡只有一个目标，失锁或隔墙时 SkillKits 只画水圈。其他范围技和弹体允许打空。
static func _can_release_vortex(fighter: FighterController) -> bool:
	if not fighter._has_cast_context():
		return false
	var target := fighter._resolve_aim_target()
	if target == null:
		return false
	var chest := Vector3.UP * 1.05
	return fighter._has_melee_los(fighter.global_position + chest, target.global_position + chest, target)

# 本地和联机镜像共用释放判定。结算可能同步触发 KO，先锁住释放帧，失败再回滚。
static func fire_cast(fighter: FighterController) -> bool:
	if fighter.cast_fired or fighter.state_name != "cast":
		return false
	if fighter.hitstun_timer > 0.0 or fighter.silence_timer > 0.0:
		abort_cast(fighter)
		return false
	var slot := fighter.cast_slot
	if (slot not in CombatIds.ALL_SLOTS or (slot == CombatIds.SLOT_R
			and fighter.char_id == CombatIds.CHAR_WHALE and not _can_release_vortex(fighter))):
		abort_cast(fighter, false)
		return false
	var pending := fighter._pending_cast_refund
	fighter.cast_fired = true
	HitRules.note_attacker_skill(fighter, slot, fighter.char_id + "_" + slot)
	if not fighter._execute_skill(slot, fighter.cast_aim):
		if is_same(pending, fighter._pending_cast_refund):
			fighter.cast_fired = false
			abort_cast(fighter, false)
		return false
	pending.clear()
	if is_same(pending, fighter._pending_cast_refund):
		FighterController.FighterVisuals.clear_cast_glow(fighter)
	fighter._training_release_frame = Engine.get_physics_frames()
	fighter.deep_think_timer = 0.0
	return true

static func abort_cast(fighter: FighterController, show_tip: bool = true) -> void:
	if fighter.cast_fired:
		return
	FighterController.FighterVisuals.clear_cast_glow(fighter)
	if fighter.cast_slot == CombatIds.SLOT_F and fighter.state_name != "dodge":
		# 对顶或友方抢先展开时，只退掉本次 F 临时赋予的无敌。
		fighter.invuln_timer = maxf(0.0, fighter._pre_domain_invuln - fighter.cast_elapsed)
		fighter._dodge_invulnerable = fighter._pre_domain_dodge and fighter.invuln_timer > 0.0
	if fighter.state_name == "cast":
		fighter.state_name = "jump" if not fighter.is_on_floor() else "idle"
		fighter.state_timer = 0.0
		fighter.remote_action_only = false
	fighter.cast_slot = ""
	fighter.cast_elapsed = 0.0
	fighter.cast_duration = 0.0
	fighter.cast_release_at = 0.0
	refund_unfired_cast(fighter, show_tip)

static func update_cast(fighter: FighterController, dt: float) -> void:
	if fighter.state_name != "cast" or not is_finite(dt) or dt <= 0.0:
		return
	if not fighter.cast_fired and (fighter.hitstun_timer > 0.0 or fighter.silence_timer > 0.0):
		abort_cast(fighter)
		return
	fighter.cast_elapsed += dt
	fighter.state_timer = maxf(0.0, fighter.cast_duration - fighter.cast_elapsed)
	if not fighter.cast_fired:
		fighter.velocity.x = move_toward(fighter.velocity.x, 0.0, 20.0 * dt)
		fighter.velocity.z = move_toward(fighter.velocity.z, 0.0, 20.0 * dt)
		if fighter.cast_elapsed >= fighter.cast_release_at:
			if not fire_cast(fighter):
				return
			if fighter.state_name != "cast":
				return
			fighter.spring_pitch_vel -= 1.50 if fighter.cast_slot == CombatIds.SLOT_F else 1.0
			fighter.spring_stretch_vel += 1.20
	else:
		var flat_aim: Vector3 = fighter._unit_or(Vector3(fighter.cast_aim.x, 0.0, fighter.cast_aim.z), Vector3.ZERO)
		var release_age: float = fighter.cast_elapsed - fighter.cast_release_at
		var push := 2.4 if release_age < 0.09 else 0.0
		var recoil := 3.0 if fighter.cast_slot == CombatIds.SLOT_F else 1.35
		var target := flat_aim * (push - recoil * clampf(release_age / 0.20, 0.0, 1.0))
		fighter.velocity.x = move_toward(fighter.velocity.x, target.x, 22.0 * dt)
		fighter.velocity.z = move_toward(fighter.velocity.z, target.z, 22.0 * dt)

	fighter._play_cast_anim()
	if fighter.cast_elapsed >= fighter.cast_duration:
		fighter.state_name = "idle"
		fighter.state_timer = 0.0
		fighter.cast_slot = ""
		fighter.remote_action_only = false
		fighter.spring_pitch_vel += 0.8

static func refund_unfired_cast(fighter: FighterController, show_tip: bool = true) -> void:
	var pending := fighter._pending_cast_refund
	if pending.is_empty() or fighter.cast_fired:
		return
	var r_slot: String = pending.get("slot", "")
	var mp_cost := float(pending.get("mp_cost", 0.0))
	var ult_before := float(pending.get("ult_before", fighter.ult))
	fighter.last_cast_slot = pending.get("prev_last_cast", "")
	pending.clear()
	if not r_slot.is_empty() and fighter.cooldowns.has(r_slot):
		fighter.cooldowns[r_slot] = 0.0
	# 客机收到硬直、封禁或死亡包时，房主已经把退款计入包内资源，只需撤销本机预扣 CD。
	var authoritative := ((fighter.state_name == "hit" or fighter.is_dead or fighter.silence_timer > 0.0
			or fighter.hitstun_timer > 0.0) and NetworkManager.is_lan_active() and not NetworkManager.is_hosting)
	if not authoritative:
		if mp_cost > 0.0:
			fighter.mp = clampf(fighter.mp + mp_cost, 0.0, fighter.max_mp)
		fighter.ult = clampf(ult_before, 0.0, fighter.max_ult)
	fighter._ult_was_full = fighter.ult >= fighter.max_ult
	# 所有字段先提交，信号回调再次施法时不会读到半笔退款。
	if mp_cost > 0.0:
		fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
	if show_tip and fighter.is_local_player and not fighter.is_ai:
		fighter.show_combat_status("打断返还CD", Color("#7BE8FF"), false)

static func activate_domain(fighter: FighterController) -> bool:
	if (not is_instance_valid(fighter.arena_ref) or not fighter.arena_ref.has_method("activate_domain")
			or not fighter.arena_ref.activate_domain(fighter, fighter.global_position)):
		return false
	fighter.domains_cast_count += 1
	HitRules.note_attacker_skill(fighter, CombatIds.SLOT_F, fighter.char_id + "_F")
	fighter.state_timer = maxf(fighter.state_timer, 0.72)
	fighter.cast_duration = maxf(fighter.cast_duration, fighter.cast_elapsed + 0.72)
	fighter._dodge_invulnerable = false
	fighter.invuln_timer = maxf(fighter.invuln_timer, 1.1)
	fighter._play_anim(fighter._skill_clip(CombatIds.SLOT_F), 0.05, 1.0)
	AudioManager.play("skill_domain", 4.0)
	fighter._vibrate_mobile(40)
	return true

static func spawn_proj(fighter: FighterController, type: String, pos: Vector3, dir: Vector3,
		spd: float, dmg: float, rad: float, life: float, kb: float, ku: float,
		sil: float, pierce: bool, col: Color, homing: float = 0.0, hit_kind: String = "") -> bool:
	var arena := fighter.arena_ref
	if (not is_instance_valid(arena) or arena.is_queued_for_deletion() or not arena.has_method("spawn_projectile")
			or not fighter.is_inside_tree() or fighter.is_dead or fighter.is_queued_for_deletion()
			or not pos.is_finite() or not dir.is_finite() or dir.is_zero_approx()
			or life <= 0.0 or rad <= 0.0 or not is_finite(kb) or not is_finite(ku) or not is_finite(sil)):
		return false
	var world := fighter.get_world_3d()
	if world == null:
		return false
	var caster_chest: Vector3 = fighter.global_position + Vector3.UP * 1.25
	var foe_live: FighterController = fighter._resolve_aim_target()
	var target_chest: Vector3 = foe_live.global_position + Vector3.UP if foe_live != null else caster_chest + dir * 22.0
	var excludes: Array[RID] = [fighter.get_rid()]
	# 散射和自由瞄准时目标视线与真实出生点不共线，必须独立检查枪口段。
	var spawn_at: Vector3 = ObstacleSight.clamp_spawn(world, caster_chest, pos, excludes)
	var sight: Dictionary = ObstacleSight.evaluate_shot(world, caster_chest, target_chest, excludes)
	var resolved_hit_kind: String = HitRules.default_projectile_hit_kind(type, hit_kind)
	HitRules.note_attacker_skill(fighter, fighter.cast_slot, "", type)
	var params: Dictionary = {
		"type": type, "owner": fighter, "arena": arena, "pos": spawn_at, "dir": dir,
		"speed": spd, "damage": dmg, "radius": rad, "life": life, "knockback": kb,
		"knockup": ku, "silence": sil, "pierce": pierce, "color": col,
		"homing_target": foe_live if homing > 0.0 else null, "homing_strength": homing,
		"grace_rids": sight.grace_rids, "hit_kind": resolved_hit_kind,
	}
	var projectile: Projectile = arena.spawn_projectile(params)
	if not is_instance_valid(projectile) or projectile.is_queued_for_deletion():
		return false
	if not projectile.is_inside_tree():
		if projectile.get_parent() == null:
			projectile.free()
		return false
	return true

# 龙翼仅检测原胶囊与敌方的重叠，不触发伤害或完美闪避判定。
static func check_surge_contact(fighter: FighterController) -> void:
	var body := fighter._body_collider
	if (not fighter._surge_pending or fighter.is_dead
			or not fighter.is_inside_tree() or not is_instance_valid(fighter.arena_ref)
			or not is_instance_valid(body) or body.shape == null):
		return
	var world: World3D = fighter.get_world_3d()
	if world == null or world.direct_space_state == null:
		return
	# 查询随胶囊释放，只保存形状资源和自身 RID，不在静态变量中持有角色。
	var query: PhysicsShapeQueryParameters3D
	if body.has_meta(_SURGE_QUERY):
		query = body.get_meta(_SURGE_QUERY)
	else:
		query = PhysicsShapeQueryParameters3D.new()
		query.collision_mask = CombatIds.LAYER_FIGHTER
		query.exclude = [fighter.get_rid()]
		body.set_meta(_SURGE_QUERY, query)
	if query.shape != body.shape:
		query.shape = body.shape
	query.transform = body.global_transform
	for contact in world.direct_space_state.intersect_shape(query):
		var foe: FighterController = contact.collider as FighterController
		if not fighter._is_live_enemy(foe) or foe.invuln_timer > 0.0:
			continue
		fighter._surge_pending = false
		var p: Dictionary = Feel.get_skill_profile(fighter.char_id, CombatIds.SLOT_E)
		p["mobility_only"] = true
		var hit_pos: Vector3 = foe.global_position + Vector3.UP
		var hit_dir: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, fighter.dodge_dir, -fighter.global_basis.z)
		fighter.arena_ref.trigger_local_hitstop(fighter, foe, p)
		fighter.arena_ref.spawn_dragon_surge_hit(hit_pos, hit_dir, p)
		return

static func clear_orbit_orbs(fighter: FighterController) -> void:
	HitRules.clear_state(fighter, true)
	fighter.orbit_timer = 0.0
	fighter.orbit_fire_timer = 0.0
	for orb in fighter.orbit_orbs:
		if not is_instance_valid(orb) or orb.is_queued_for_deletion():
			continue
		if orb.get_parent() == null:
			orb.free()
		else:
			orb.queue_free()
	fighter.orbit_orbs.clear()

static func spawn_orbit_orbs(fighter: FighterController) -> void:
	clear_orbit_orbs(fighter)
	if fighter.is_dead or fighter.is_queued_for_deletion():
		return
	fighter.orbit_timer = 5.0
	fighter.orbit_fire_timer = 0.4
	var low: bool = fighter.arena_ref is ArenaMain and (fighter.arena_ref as ArenaMain)._is_low_perf()
	var colors: Dictionary = VfxLib.combat_colors(CombatIds.CHAR_CHATGPT) if not low else {}
	# 四颗球只有变换和装饰各自独立，同一次召唤共享网格和材质。
	var sphere := SphereMesh.new()
	sphere.radius = 0.30
	sphere.height = 0.60
	sphere.radial_segments = 16
	sphere.rings = 8
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.86, 0.96, 1.0)
	for i in range(4):
		var orb: MeshInstance3D = MeshInstance3D.new()
		orb.mesh = sphere
		orb.material_override = mat
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fighter.add_child(orb)
		if orb.get_parent() == null:
			orb.free()
			continue
		if not low:
			var wing: MeshInstance3D = VfxLib.attach_motif(orb, CombatIds.CHAR_CHATGPT, colors.primary, colors.core)
			if wing != null:
				wing.scale = Vector3.ONE * 0.47
				wing.rotation.x = 0.86
		fighter.orbit_orbs.append(orb)

static func update_orbit_orbs(fighter: FighterController, dt: float) -> void:
	if fighter.orbit_timer <= 0.0 or not is_finite(dt) or dt <= 0.0:
		return
	fighter.orbit_timer -= dt
	fighter.orbit_fire_timer -= dt
	var count := fighter.orbit_orbs.size()
	var phase := Time.get_ticks_msec() * 0.004
	var spacing := TAU / float(maxi(count, 1))
	for i in range(count):
		var orb: MeshInstance3D = fighter.orbit_orbs[i]
		if not is_instance_valid(orb):
			continue
		var ang := phase + float(i) * spacing
		orb.position = Vector3(cos(ang) * 1.65, 1.25 + sin(ang * 2.0) * 0.25, sin(ang) * 1.65)
		orb.rotation.y = -ang
		orb.scale = Vector3.ONE * (1.0 + 0.09 * sin(ang * 4.0))
	if fighter.orbit_fire_timer <= 0.0:
		var orb_target: FighterController = fighter._resolve_aim_target()
		if orb_target == null:
			orb_target = fighter._resolve_living_enemy()
		if orb_target != null:
			fighter.orbit_fire_timer = 0.85
			var dir: Vector3 = fighter.get_aim_direction()
			spawn_proj(fighter, "orb", fighter.global_position + Vector3(0, 1.4, 0) + dir * 1.4,
					dir, 27.0, 39.0, 0.6, 2.2, 3.0, 0.8, 0.0, false, Color(0.82, 0.94, 1.0), 5.0, Feel.HIT_KIND_PROJECTILE)
	if fighter.orbit_timer <= 0.0:
		clear_orbit_orbs(fighter)
