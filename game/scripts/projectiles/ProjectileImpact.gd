extends RefCounted
## 弹体命中、对撞、障碍物结算与命中特效（冲击环、封禁十字、到期爆散）。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Feel = preload("res://scripts/combat/CombatFeelConfig.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const ObstacleSight = preload("res://scripts/combat/ObstacleSight.gd")


static func spawn_impact_rings(p: Projectile, pos: Vector3) -> void:
	var parent: Node3D = p.get_parent() as Node3D
	if not p._node_available(parent):
		return
	var outer := Color(0.32, 0.83, 0.95)
	var end_tint := Color.TRANSPARENT
	match p.proj_type:
		"fengjin":
			outer = Color(0.95, 0.61, 0.12)
		"gemini_super_star":
			outer = Color(0.72, 0.36, 0.95)
			end_tint = Color(0.95, 0.78, 0.34)
		"giant_whale":
			pass
		_:
			StageProps.spawn_ring(parent, pos, Color(p._primary, 0.84), 0.24, 1.32, 0.23)
			return
	var snap: Color = outer.lerp(Color.WHITE, 0.82)
	StageProps.spawn_ring(parent, pos, Color(snap, 0.82), 0.42, 2.15, 0.22, Vector3(-0.48, 0, 0.19))
	StageProps.spawn_ring(parent, pos, Color(outer, 0.86), 0.68, 3.45, 0.28, Vector3(0.32, 0, -0.14), 0.0, end_tint)


static func resolve_clashes(p: Projectile) -> void:
	if p.owner_fighter == null:
		return
	var tree: SceneTree = p.get_tree()
	if tree.get_node_count_in_group(&"projectiles") < 2:
		return
	var pos: Vector3 = p.global_position
	for node: Node in tree.get_nodes_in_group(&"projectiles"):
		if node == p or not p._node_available(node):
			continue
		var other: Projectile = node as Projectile
		if other == null or other.arena_ref != p.arena_ref or other.owner_fighter == p.owner_fighter:
			continue
		if p._heavy_bolt and other._heavy_bolt:
			continue
		var reach: float = p.radius + other.radius
		var other_pos: Vector3 = other.global_position
		if pos.distance_squared_to(other_pos) > reach * reach:
			continue
		var enemy: Node = other.owner_fighter
		if not p._node_available(enemy):
			continue
		if p.owner_fighter is FighterController and enemy is FighterController:
			if GameState.are_allies((p.owner_fighter as FighterController).team_id, (enemy as FighterController).team_id, GameState.match_format):
				continue
		if not ObstacleSight.blocking_hit(p.get_world_3d(), pos, other_pos).is_empty():
			continue
		var contact: Vector3 = pos.lerp(other_pos, p.radius / maxf(reach, 0.001))
		var second: Color = other._primary if other._primary != p._primary else other._accent
		if p._heavy_bolt or other._heavy_bolt:
			var heavy: Projectile = p if p._heavy_bolt else other
			heavy._impact(contact, null, true)
		else:
			StageProps.spawn_ring(p.get_parent(), contact, Color(p._primary, 0.86), 0.28, 1.85, 0.26)
			StageProps.spawn_ring(p.get_parent(), contact, Color(second, 0.86), 0.28, 1.65, 0.24, Vector3(PI / 2.0, 0, 0))
		if p._node_available(p.arena_ref) and p.arena_ref.has_method("spawn_fx_burst"):
			p.arena_ref.spawn_fx_burst(contact, p._primary, 4 if p._low_perf else 8, 0.34, 0.22)
			p.arena_ref.spawn_fx_burst(contact, second.lightened(0.25), 3 if p._low_perf else 6, 0.24, 0.16)
		if p._node_available(AudioManager):
			AudioManager.play_projectile_clash()
		var now_ms: int = Time.get_ticks_msec()
		if now_ms - Projectile._last_clash_popup_ms >= 360 and p._node_available(p.arena_ref) and p.arena_ref.has_method("spawn_status_text"):
			Projectile._last_clash_popup_ms = now_ms
			if p._heavy_bolt or other._heavy_bolt:
				p.arena_ref.spawn_status_text(contact, "破弹!", Color("#FFD466"))
				if p._node_available(AudioManager) and AudioManager.camera_shake_enabled and p.arena_ref.get("shake_amount") != null:
					p.arena_ref.shake_amount = maxf(float(p.arena_ref.shake_amount), 0.14)
			else:
				p.arena_ref.spawn_status_text(contact, "弹道对拼!", Color("#9AEBFF"))
		if not other._heavy_bolt:
			other._retire()
		if not p._heavy_bolt:
			p._retire()
			return


static func hit_fighters(p: Projectile, world: World3D, prev: Vector3) -> void:
	if not p._has_fighters or not p._node_available(p.arena_ref) or p.is_queued_for_deletion():
		return
	# 实战直接遍历当前名单并逐个验活，避免 get_fighters() 每弹每帧复制数组。
	var fighters: Array = (p.arena_ref as ArenaMain).fighters if p.arena_ref is ArenaMain else p.arena_ref.get_fighters()
	var pos: Vector3 = p.global_position
	var moving: bool = prev.distance_squared_to(pos) > 0.00000001
	var reach_sq: float = (p.radius + 0.72) * (p.radius + 0.72)
	for f: Variant in fighters:
		if f == p.owner_fighter or not p._node_available(f) or not f is FighterController or f in p.hit_targets:
			continue
		var target: FighterController = f as FighterController
		if p.owner_fighter is FighterController and GameState.are_allies((p.owner_fighter as FighterController).team_id, target.team_id, GameState.match_format):
			continue
		if target.is_dead or target.hp <= 0.0 or target.invuln_timer > 0.0:
			continue
		var f_center: Vector3 = target.global_position + Vector3(0, 0.95, 0)
		var contact: Vector3 = Geometry3D.get_closest_point_to_segment(f_center, prev, pos) if moving else pos
		if contact.distance_squared_to(f_center) > reach_sq:
			continue
		# 碰撞半径能先于弹心触及墙后身体，接触点到胸口也必须畅通。
		if not ObstacleSight.blocking_hit(world, contact, f_center, p.grace_rids).is_empty():
			continue
		p.hit_targets.append(target)
		on_hit(p, target)
		if not p._node_available(p):
			return
		if not p.pierce or p._lost_context():
			p._retire()
			return


# 直射沿实际航向取样，追踪弹只参考仍在场的目标。垂直星雨不借用施法者另一条锁敌线。
static func auto_eval_sight(p: Projectile, world: World3D, origin: Vector3, target_pos: Vector3) -> void:
	p._sight_evaluated = true
	if p.speed <= 0.0 or p.direction.y < -0.99:
		return
	if not target_pos.is_finite():
		target_pos = origin + p.direction * p.speed * p.life_left
	var sight: Dictionary = ObstacleSight.evaluate_shot(world, origin, target_pos)
	p.grace_rids.assign(sight.grace_rids)


static func hit_obstacle(p: Projectile, hit: Dictionary) -> void:
	var collider: Variant = hit.collider
	var contact: Vector3 = hit.position
	p.global_position = contact
	if p._node_available(collider) and collider.has_method("take_prop_damage"):
		collider.take_prop_damage(p.damage, contact)
		# 核心反击可能已经同步结束回合。
		if not p._node_available(p):
			return
	if not p._lost_context():
		impact(p, contact)
	p._retire()


static func impact(p: Projectile, pos: Vector3, victim: FighterController = null, heavy_clash: bool = false) -> void:
	if not p._node_available(p) or not p._node_available(p.arena_ref):
		return
	var kind: String = p.proj_type
	if kind == "orb" and p._visual_id in [CombatIds.CHAR_WHALE, CombatIds.CHAR_CHATGPT]:
		kind = p._visual_id
	var prof: Dictionary = Feel.get_projectile_profile(kind)
	var hit_dir: Vector3 = Feel.safe_hit_dir(Vector3.ZERO, p.direction)
	if p._node_available(victim):
		# 必须读取结算后的类型。近身弹、空中重击、盾挡以及瞬间补血木桩共享这条路径。
		var resolved: String = victim.last_hit_kind if Feel.HIT_PROFILES.has(victim.last_hit_kind) else p.hit_kind
		prof["hit_kind"] = resolved
		prof["hit_dir"] = hit_dir
		prof["char_id"] = p._visual_id
		prof["skill_origin"] = p.proj_type
		if p.arena_ref.has_method("trigger_local_hitstop"):
			p.arena_ref.trigger_local_hitstop(p.owner_fighter as FighterController, victim, prof)
		if resolved in [Feel.HIT_KIND_BEAM, Feel.HIT_KIND_GUARD, Feel.HIT_KIND_KO] or victim.is_dead:
			return
		if not (p.arena_ref is ArenaMain):
			spawn_impact_rings(p, pos)
		if not p._low_perf and p.proj_type == "fengjin":
			spawn_fengjin_cross(p, pos)
		return
	# 对撞、墙面、到期爆散没有受击者，不得触发局部顿帧、命中音或镜头冲击。
	if p.hit_kind == Feel.HIT_KIND_BEAM:
		return
	if p.arena_ref.has_method("spawn_combat_burst"):
		var radius_scale: float = minf(float(prof.wave_size) / 1.78, 2.1)
		p.arena_ref.spawn_combat_burst(pos, hit_dir, p._primary, p._accent, radius_scale,
				1, ceili(float(prof.spark_count) * 0.5), false)
	else:
		spawn_impact_rings(p, pos)
	if heavy_clash and p._heavy_bolt and not p._low_perf:
		VfxLib.spawn_lightning_strike(p.arena_ref, pos, 0.72, p._low_perf)


static func on_hit(p: Projectile, target: FighterController) -> void:
	if not p._node_available(p) or not p._node_available(target) or p._lost_context():
		return
	var hit_pos: Vector3 = target.global_position
	var kb_dir: Vector3 = Vector3(p.direction.x, 0.0, p.direction.z).normalized()
	if kb_dir.length_squared() < 0.01:
		kb_dir = Vector3.FORWARD
	var impulse: Vector3 = kb_dir * p.knockback + Vector3.UP * p.knockup
	var context: Dictionary = {"hit_kind": p.hit_kind}
	if p.hit_kind == Feel.HIT_KIND_BEAM:
		context["flash_strength"] = 0.0
	var arena: ArenaMain = p.arena_ref as ArenaMain
	var caster: FighterController = p.owner_fighter as FighterController
	if not target.take_hit(p.damage, impulse, p.proj_type in Projectile.HEAVY_IMPACT_TYPES, p.owner_fighter, p.silence_duration, context):
		return
	# 致死回调可能同步将本弹体移入删除队列。仅用事先取得的场地与命中数据，不再访问弹体子树。
	if ArenaMain._live(target) and target.is_dead and ArenaMain._live(arena):
		arena.trigger_local_hitstop(caster, target, {"hit_kind": Feel.HIT_KIND_KO, "hit_dir": impulse})
		return
	if not p._node_available(p) or not p._node_available(target) or p._lost_context():
		return
	var height: float = 1.2 if p._heavy_bolt else 1.0
	impact(p, hit_pos + Vector3.UP * height, target)


## 封禁命中特效：面向相机的红色十字封条，瞬时展开后碎散
static func spawn_fengjin_cross(p: Projectile, pos: Vector3) -> void:
	var parent: Node = p.get_parent()
	if not p._node_available(p) or not p._node_available(parent):
		return
	var cross := Node3D.new()
	parent.add_child(cross)
	if not cross.is_inside_tree():
		cross.free()
		return
	cross.global_position = pos
	var bar_mats: Array[StandardMaterial3D] = []
	for i in range(2):
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(4.2, 0.7, 0.1)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(p._primary, 0.86)
		bar.mesh = bm
		bar.material_override = mat
		bar.rotation.z = deg_to_rad(45.0 if i == 0 else -45.0)
		cross.add_child(bar)
		bar_mats.append(mat)
	# 面向当前相机，保证封条正面冲击感
	var cam: Camera3D = p.get_viewport().get_camera_3d()
	if p._node_available(cam) and (cam.global_position - pos).cross(Vector3.UP).length_squared() > 0.000001:
		cross.look_at(cam.global_position, Vector3.UP)
	cross.scale = Vector3.ONE * 0.35
	# 十字命中特效比弹体活得久，Tween 仅绑定十字本身。提前离树时同时终止材质插值。
	var tw: Tween = cross.create_tween()
	cross.tree_exiting.connect(tw.kill, Object.CONNECT_ONE_SHOT)
	tw.set_parallel(true)
	tw.tween_property(cross, "scale", Vector3.ONE * 1.9, 0.5).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for bm2: StandardMaterial3D in bar_mats:
		tw.tween_property(bm2, "albedo_color:a", 0.0, 0.5).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(cross.queue_free)


static func spawn_expire_burst(p: Projectile) -> void:
	if not p.is_inside_tree():
		return
	if p._heavy_bolt:
		impact(p, p.global_position)
	else:
		spawn_impact_rings(p, p.global_position)
