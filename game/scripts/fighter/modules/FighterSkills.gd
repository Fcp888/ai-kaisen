extends RefCounted
## 本地与联机共用施法、打断退款和持续技能效果。释放帧通过控制器分派到领域或 SkillKits。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

static func begin_cast(fighter: FighterController, slot: String, aim: Vector3) -> void:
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

# 本地和联机镜像共用释放判定。结算可能同步触发 KO，先锁住释放帧，失败再回滚。
static func fire_cast(fighter: FighterController) -> bool:
	FighterController.FighterVisuals.clear_cast_glow(fighter)
	fighter.cast_fired = true
	if not fighter._execute_skill(fighter.cast_slot, fighter.cast_aim):
		abort_cast(fighter, false)
		return false
	fighter._pending_cast_refund.clear()
	fighter._training_release_frame = Engine.get_physics_frames()
	fighter.deep_think_timer = 0.0
	return true

static func abort_cast(fighter: FighterController, show_tip: bool = true) -> void:
	FighterController.FighterVisuals.clear_cast_glow(fighter)
	if fighter.cast_slot == CombatIds.SLOT_F:
		# 对顶或友方抢先展开时，只退掉本次 F 临时赋予的无敌。
		fighter.invuln_timer = maxf(0.0, fighter._pre_domain_invuln - fighter.cast_elapsed)
		fighter._dodge_invulnerable = fighter._pre_domain_dodge and fighter.invuln_timer > 0.0
	if fighter.state_name == "cast":
		fighter.state_name = "jump" if not fighter.is_on_floor() else "idle"
		fighter.state_timer = 0.0
	fighter.cast_slot = ""
	fighter.cast_fired = false
	fighter.remote_action_only = false
	refund_unfired_cast(fighter, show_tip)

static func update_cast(fighter: FighterController, dt: float) -> void:
	if fighter.state_name != "cast":
		return
	if not fighter.cast_fired and (fighter.hitstun_timer > 0.0 or fighter.silence_timer > 0.0):
		abort_cast(fighter)
		return
	fighter.cast_elapsed += dt
	fighter.state_timer = maxf(0.0, fighter.cast_duration - fighter.cast_elapsed)
	var flat_aim: Vector3 = fighter._unit_or(Vector3(fighter.cast_aim.x, 0.0, fighter.cast_aim.z), Vector3.ZERO)
	if not fighter.cast_fired:
		fighter.velocity.x = move_toward(fighter.velocity.x, 0.0, 20.0 * dt)
		fighter.velocity.z = move_toward(fighter.velocity.z, 0.0, 20.0 * dt)
		if fighter.cast_elapsed >= fighter.cast_release_at:
			if not fire_cast(fighter):
				return
			fighter.spring_pitch_vel -= 1.50 if fighter.cast_slot == CombatIds.SLOT_F else 1.0
			fighter.spring_stretch_vel += 1.20
			if fighter.state_name != "cast":
				return
	else:
		var release_age: float = fighter.cast_elapsed - fighter.cast_release_at
		var push: Vector3 = flat_aim * (2.4 if release_age < 0.09 else 0.0)
		var recoil: Vector3 = -flat_aim * (3.0 if fighter.cast_slot == CombatIds.SLOT_F else 1.35)
		var target: Vector3 = push + recoil * clampf(release_age / 0.20, 0.0, 1.0)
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
	if fighter._pending_cast_refund.is_empty():
		return
	var r_slot: String = str(fighter._pending_cast_refund.get("slot", ""))
	var mp_cost: float = float(fighter._pending_cast_refund.get("mp_cost", 0.0))
	var ult_before: float = float(fighter._pending_cast_refund.get("ult_before", fighter.ult))
	var prev_last: String = str(fighter._pending_cast_refund.get("prev_last_cast", ""))
	fighter._pending_cast_refund.clear()
	if not r_slot.is_empty() and fighter.cooldowns.has(r_slot):
		fighter.cooldowns[r_slot] = 0.0
	if mp_cost > 0.0:
		fighter.mp = minf(fighter.max_mp, fighter.mp + mp_cost)
		fighter.mp_changed.emit(fighter.mp, fighter.max_mp)
	fighter.ult = clampf(ult_before, 0.0, fighter.max_ult)
	fighter._ult_was_full = fighter.ult >= fighter.max_ult
	fighter.ult_changed.emit(fighter.ult, fighter.max_ult)
	fighter.last_cast_slot = prev_last
	if show_tip and fighter.is_local_player and not fighter.is_ai:
		fighter.show_combat_status("打断返还CD", Color("#7BE8FF"), false)

static func activate_domain(fighter: FighterController) -> bool:
	if (not fighter.arena_ref.has_method("activate_domain")
			or not fighter.arena_ref.activate_domain(fighter, fighter.global_position)):
		return false
	fighter.domains_cast_count += 1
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
	if not is_instance_valid(fighter.arena_ref) or not fighter.arena_ref.has_method("spawn_projectile"):
		return false
	var caster_chest: Vector3 = fighter.global_position + Vector3.UP * 1.25
	var foe_live: FighterController = fighter._resolve_aim_target()
	var target_chest: Vector3 = foe_live.global_position + Vector3.UP if foe_live != null else caster_chest + dir * 22.0
	var excludes: Array[RID] = [fighter.get_rid()]
	var world: World3D = fighter.get_world_3d()
	# 散射和自由瞄准时目标视线与真实出生点不共线，必须独立检查枪口段。
	var spawn_at: Vector3 = ObstacleSight.clamp_spawn(world, caster_chest, pos, excludes)
	var sight: Dictionary = ObstacleSight.evaluate_shot(world, caster_chest, target_chest, excludes)
	var params: Dictionary = {
		"type": type, "owner": fighter, "arena": fighter.arena_ref, "pos": spawn_at, "dir": dir,
		"speed": spd, "damage": dmg, "radius": rad, "life": life, "knockback": kb,
		"knockup": ku, "silence": sil, "pierce": pierce, "color": col,
		"homing_target": foe_live if homing > 0.0 else null, "homing_strength": homing,
		"grace_rids": sight.grace_rids, "hit_kind": hit_kind,
	}
	var projectile: Projectile = fighter.arena_ref.spawn_projectile(params)
	return is_instance_valid(projectile) and not projectile.is_queued_for_deletion()

# 龙翼仅检测原胶囊与敌方的重叠，不触发伤害或完美闪避判定。
static func check_surge_contact(fighter: FighterController) -> void:
	if (not fighter.is_inside_tree() or not is_instance_valid(fighter.arena_ref)
			or not is_instance_valid(fighter._body_collider) or fighter._body_collider.shape == null):
		return
	var world: World3D = fighter.get_world_3d()
	if world == null or world.direct_space_state == null:
		return
	var query: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	query.shape = fighter._body_collider.shape
	query.transform = fighter._body_collider.global_transform
	query.collision_mask = CombatIds.LAYER_FIGHTER
	query.exclude = [fighter.get_rid()]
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
	for orb in fighter.orbit_orbs:
		if is_instance_valid(orb):
			orb.queue_free()
	fighter.orbit_orbs.clear()

static func spawn_orbit_orbs(fighter: FighterController) -> void:
	clear_orbit_orbs(fighter)
	fighter.orbit_timer = 5.0
	fighter.orbit_fire_timer = 0.4
	var low: bool = fighter.arena_ref is ArenaMain and (fighter.arena_ref as ArenaMain)._is_low_perf()
	var colors: Dictionary = VfxLib.combat_colors(CombatIds.CHAR_CHATGPT)
	for i in range(4):
		var orb: MeshInstance3D = MeshInstance3D.new()
		var sphere: SphereMesh = SphereMesh.new()
		sphere.radius = 0.30
		sphere.height = 0.60
		sphere.radial_segments = 16
		sphere.rings = 8
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.86, 0.96, 1.0)
		orb.mesh = sphere
		orb.material_override = mat
		orb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		fighter.add_child(orb)
		if not low:
			var wing: MeshInstance3D = VfxLib.attach_motif(orb, CombatIds.CHAR_CHATGPT, colors.primary, colors.core)
			if wing != null:
				wing.scale = Vector3.ONE * 0.47
				wing.rotation.x = 0.86
		fighter.orbit_orbs.append(orb)

static func update_orbit_orbs(fighter: FighterController, dt: float) -> void:
	fighter.orbit_timer -= dt
	fighter.orbit_fire_timer -= dt
	for i in range(fighter.orbit_orbs.size()):
		var orb: MeshInstance3D = fighter.orbit_orbs[i]
		if not is_instance_valid(orb):
			continue
		var ang: float = Time.get_ticks_msec() * 0.004 + float(i) * TAU / float(maxi(fighter.orbit_orbs.size(), 1))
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
