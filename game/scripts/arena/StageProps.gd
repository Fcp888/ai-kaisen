extends RefCounted
class_name StageProps
## 场地交互物件库：上升风柱弹跳台、可破坏能量掩体/爆炸散热核心、掉落能量光球与发光攀岩墙标记

const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const PropBuilders = preload("res://scripts/arena/props/StagePropBuilders.gd")
const PropFx = preload("res://scripts/arena/props/StagePropFx.gd")
const PropVisuals = preload("res://scripts/arena/StagePropVisuals.gd")


static func _live_character(body: Node3D) -> bool:
	return is_instance_valid(body) and body is CharacterBody3D and body.is_inside_tree() \
		and not body.is_queued_for_deletion() and body.get("is_dead") != true \
		and (not "hp" in body or float(body.get("hp")) > 0.0)


static func reset_all_props(root: Node = null) -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null or (root != null and not is_instance_valid(root)):
		return
	for pad: Node in tree.get_nodes_in_group("updraft_pad"):
		if pad is UpdraftPad and not pad.is_queued_for_deletion() and (root == null or root.is_ancestor_of(pad)):
			(pad as UpdraftPad).reset_pad()
	for prop: Node in tree.get_nodes_in_group("destructible"):
		if prop is DestructibleProp and not prop.is_queued_for_deletion() and (root == null or root.is_ancestor_of(prop)):
			(prop as DestructibleProp).reset_prop()


static func _part(parent: Node3D, mesh: Mesh, mat: StandardMaterial3D, pos: Vector3) -> MeshInstance3D:
	return PropBuilders.part(parent, mesh, mat, pos)


static func _material(tint: Color, metal: float, rough: float, glow: float = 0.0) -> StandardMaterial3D:
	return PropBuilders.material(tint, metal, rough, glow)


static func _box(size: Vector3) -> BoxMesh:
	return PropBuilders.box(size)


static func _cylinder(top: float, bottom: float, height: float, sides: int) -> CylinderMesh:
	return PropBuilders.cylinder(top, bottom, height, sides)


static func _ring(inner: float, outer: float) -> TorusMesh:
	return PropBuilders.ring(inner, outer)


static func _sphere(radius: float) -> SphereMesh:
	return PropBuilders.sphere(radius)


## 短效环挂在场地上，动画随环销毁，不持有弹体或拾取物。
static func spawn_ring(parent: Node3D, pos: Vector3, tint: Color, start: float, finish: float, duration: float, tilt: Vector3 = Vector3.ZERO, rise: float = 0.0, end_tint: Color = Color.TRANSPARENT) -> MeshInstance3D:
	return PropFx.spawn_ring(parent, pos, tint, start, finish, duration, tilt, rise, end_tint)


class UpdraftPad extends Area3D:
	signal pad_launched(body: Node3D, pad_pos: Vector3)

	const SURGE_TIME: float = 0.18
	const LAUNCH_COOLDOWN: float = 0.60
	var launch_velocity: float = 16.5
	var pad_radius: float = 1.65
	var pad_color: Color = Color(0.32, 0.88, 1.0)
	var _cooldowns: Dictionary = {}
	var _retry_overlap: bool = false
	var _fx: PropVisuals.Updraft = PropVisuals.Updraft.new(SURGE_TIME)

	static func make_base_mesh() -> ArrayMesh:
		return PropBuilders.make_updraft_base_mesh()

	func setup(pos: Vector3, radius: float, vel: float, col: Color, base_mesh: Mesh = null) -> void:
		position = pos
		pad_radius = radius
		launch_velocity = vel
		pad_color = col
		add_to_group("updraft_pad")
		monitoring = true
		monitorable = true
		collision_mask = 3

		var cs: CollisionShape3D = CollisionShape3D.new()
		var cyl: CylinderShape3D = CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = 2.6
		cs.shape = cyl
		cs.position.y = 1.2
		add_child(cs)

		_fx.add_base(self, radius, base_mesh if base_mesh != null else make_base_mesh())
		body_entered.connect(_on_body_entered)
		set_process(false)
		set_physics_process(false)

	func bind_wind(batch: MultiMesh, index: int) -> void:
		_fx.bind_wind(batch, index, transform, pad_color, pad_radius)

	func set_domain_dim(b: float) -> void:
		_fx.set_domain_dim(b, pad_radius)

	func _process(delta: float) -> void:
		if not _fx.update(delta, pad_radius):
			set_process(false)

	func reset_pad() -> void:
		_cooldowns.clear()
		_fx.reset(pad_radius)
		set_process(false)
		# 重置时已站在台上的角色不会再次触发 body_entered。
		_retry_overlap = true
		set_physics_process(true)

	func _exit_tree() -> void:
		_cooldowns.clear()
		_retry_overlap = false
		_fx.clear()

	func _physics_process(delta: float) -> void:
		if is_queued_for_deletion() or not monitoring:
			return
		# 同一角色必须既离开风柱又过冷却才能再次触发，低顶下持续重叠只弹一次。
		for k: Variant in _cooldowns.keys():
			var kid: int = int(k)
			if not is_instance_id_valid(kid):
				_cooldowns.erase(k)
				continue
			if float(_cooldowns[k]) > 0.0:
				_cooldowns[k] = maxf(0.0, float(_cooldowns[k]) - delta)
			var overlap_body: Node3D = instance_from_id(kid) as Node3D
			if float(_cooldowns[k]) <= 0.0 and not overlaps_body(overlap_body):
				_cooldowns.erase(k)
		if _retry_overlap:
			_retry_overlap = false
			for body: Node3D in get_overlapping_bodies():
				_on_body_entered(body)
		if _cooldowns.is_empty() and not _retry_overlap:
			set_physics_process(false)

	func _on_body_entered(body: Node3D) -> void:
		# mask 3 也能探到地板，只有暂时不能起跳的角色才需要重试。
		if body is CharacterBody3D and not _cooldowns.has(body.get_instance_id()) and not try_launch(body):
			_retry_overlap = true
			set_physics_process(true)

	func try_launch(body: Node3D) -> bool:
		if is_queued_for_deletion() or not is_inside_tree() or not monitoring or not StageProps._live_character(body):
			return false
		var bid: int = body.get_instance_id()
		if _cooldowns.has(bid):
			return false
		var cb: CharacterBody3D = body as CharacterBody3D
		var parkour: ParkourController = cb.get("parkour") as ParkourController
		# 登台已锁定安全落点，先让胶囊越过台沿。落地仍在风柱内才弹起。
		if is_instance_valid(parkour) and (parkour.is_mantling or parkour.is_edge_assist):
			return false
		_cooldowns[bid] = LAUNCH_COOLDOWN
		set_physics_process(true)
		if is_instance_valid(parkour) and parkour.is_busy():
			parkour.cancel_traversal()
			if not StageProps._live_character(body):
				_cooldowns.erase(bid)
				return false
		cb.velocity.y = maxf(cb.velocity.y, launch_velocity)
		ParkourController.refresh_air_charges(cb)
		AudioManager.play("jump_pad", -1.5)
		set_process(true)
		_fx.play_launch(self, pad_radius, pad_color)
		if StageProps._live_character(body):
			pad_launched.emit(body, global_position)
		return true


class EnergyPickup extends Area3D:
	signal collected(body: Node3D, kind: String, amount: float)

	const RELEASE_TIME: float = 0.32
	const LIFETIME: float = 22.0
	var kind: String = "mp"
	var amount: float = 45.0
	var _age: float = 0.0
	var _fx: PropVisuals.Pickup = PropVisuals.Pickup.new(RELEASE_TIME, LIFETIME)

	func setup(pos: Vector3, pickup_kind: String, release_offset: float = 0.0) -> void:
		kind = pickup_kind if pickup_kind in ["hp", "ult", "mp"] else "mp"
		position = Vector3(pos.x, maxf(0.95, pos.y), pos.z)
		_fx.spawn_beam(self)
		add_to_group("pickup")
		monitoring = true
		monitorable = true
		collision_mask = 3
		var col: Color = Color(0.28, 0.90, 1.0)
		match kind:
			"hp":
				amount = 160.0
				col = Color(0.28, 0.96, 0.56)
			"ult":
				amount = 30.0
				col = Color(1.0, 0.84, 0.28)
			_:
				amount = 48.0
				col = Color(0.16, 0.48, 1.0)

		var cs: CollisionShape3D = CollisionShape3D.new()
		var sp: SphereShape3D = SphereShape3D.new()
		sp.radius = 1.15
		cs.shape = sp
		add_child(cs)

		_fx.build(self, col, release_offset)
		_fx.update(_age, 0.0)
		body_entered.connect(_on_body_entered)
		set_physics_process(false)

	func _process(delta: float) -> void:
		if is_queued_for_deletion() or delta <= 0.0 or not is_finite(delta):
			return
		var previous_age: float = _age
		_age += delta
		if _age >= LIFETIME:
			queue_free()
			return
		_fx.update(_age, previous_age)

	func set_domain_dim(b: float) -> void:
		_fx.set_domain_dim(b)

	func _physics_process(_delta: float) -> void:
		if is_queued_for_deletion() or not monitoring:
			return
		# 只为仍在范围内、入场时未能拾取的角色补判（如原地复活）。
		var retry: bool = false
		for body: Node3D in get_overlapping_bodies():
			if body is CharacterBody3D:
				if try_collect(body):
					return
				retry = true
		if not retry:
			set_physics_process(false)

	func _on_body_entered(body: Node3D) -> void:
		if body is CharacterBody3D and not is_queued_for_deletion() and not try_collect(body):
			set_physics_process(true)

	func try_collect(body: Node3D) -> bool:
		if is_queued_for_deletion() or not is_inside_tree() or not monitoring or not StageProps._live_character(body):
			return false
		if _age >= LIFETIME or not is_finite(amount) or amount <= 0.0:
			return false
		if not body.has_method("collect_pickup") and (not kind in body or not ("max_" + kind) in body):
			return false
		# 先占用，再回调。多人同帧进入、重叠轮询和回调重入共享同一删除标记。
		queue_free()
		hide()
		if body.has_method("collect_pickup"):
			body.call("collect_pickup", kind, amount)
		else:
			body.set(kind, minf(float(body.get("max_" + kind)), float(body.get(kind)) + amount))
		_fx.play_collect(self)
		if DisplayServer.get_name() != "headless" and is_instance_valid(AudioManager):
			AudioManager.play_pickup(kind)
		if StageProps._live_character(body):
			collected.emit(body, kind, amount)
		return true


class DestructibleProp extends StaticBody3D:
	signal prop_broken(prop: Node3D, pos: Vector3, kind: String, drop_kind: String)

	const RECOIL_TIME: float = 0.12
	const FLASH_TIME: float = 0.08
	var prop_kind: String = "crystal_pillar"
	var drop_kind: String = "mp"
	var max_hp: float = 110.0
	var hp: float = 110.0
	var prop_radius: float = 1.0
	var prop_height: float = 3.6
	var is_broken: bool = false
	var _base_pos: Vector3 = Vector3.ZERO
	var _col_shape: CollisionShape3D = null
	var _intact_layer: int = 1
	var _intact_mask: int = 1
	var _drop: EnergyPickup = null
	var _fx: PropVisuals.Breakable = PropVisuals.Breakable.new(RECOIL_TIME, FLASH_TIME)
	# 保留场景 QA 读取的模型、材质和血条入口。
	var _visual: Node3D:
		get: return _fx.visual
	var _mat: StandardMaterial3D:
		get: return _fx.material
	var _bar_root: Node3D:
		get: return _fx.health_bar.root
	var _bar_fill: MeshInstance3D:
		get: return _fx.health_bar.fill

	func setup(pos: Vector3, radius: float, height: float, init_hp: float, kind: String, drop: String) -> void:
		position = pos
		_base_pos = pos
		prop_radius = radius
		prop_height = height
		max_hp = init_hp
		hp = init_hp
		prop_kind = kind
		drop_kind = drop
		add_to_group("destructible")
		set_meta("prop_ref", self)

		_col_shape = CollisionShape3D.new()
		var cyl: CylinderShape3D = CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = height
		_col_shape.shape = cyl
		_col_shape.position.y = height * 0.5
		add_child(_col_shape)
		_fx.build(self, radius, height, kind, init_hp)

	func _clear_break_effects() -> void:
		if is_instance_valid(_drop) and not _drop.is_queued_for_deletion():
			_drop.queue_free()
		_drop = null
		_fx.clear_chips()

	func reset_prop() -> void:
		if is_queued_for_deletion():
			return
		_clear_break_effects()
		hp = max_hp
		if is_broken:
			collision_layer = _intact_layer
			collision_mask = _intact_mask
		is_broken = false
		position = _base_pos
		_fx.reset(prop_kind)
		_fx.refresh_damage_state(self, hp, max_hp, prop_kind)
		_col_shape.set_deferred("disabled", false)

	func set_domain_dim(b: float) -> void:
		var dim: float = clampf(b, 0.0, 1.0)
		if not is_finite(dim) or dim == _fx.domain_dim:
			return
		_fx.set_domain_dim(dim, hp, max_hp, prop_kind)
		# 破碎后仍由场地广播，掉落物无需逐帧查询祖先节点。
		if is_instance_valid(_drop) and not _drop.is_queued_for_deletion():
			_drop.set_domain_dim(dim)

	func _process(delta: float) -> void:
		if is_broken or is_queued_for_deletion() or delta <= 0.0 or not is_finite(delta):
			return
		_fx.update(delta, hp, max_hp, prop_kind)

	func take_prop_damage(dmg: float, _hit_pos: Vector3 = Vector3.ZERO) -> bool:
		if not is_inside_tree() or is_queued_for_deletion() or is_broken or not is_finite(dmg) or dmg <= 0.0:
			return false
		var prev_hp: float = hp
		hp = maxf(0.0, hp - dmg)
		_fx.recoil()
		_fx.refresh_damage_state(self, hp, max_hp, prop_kind)
		if hp <= 0.0:
			is_broken = true
			# 形状延迟禁用，先同步切断双向碰撞，破碎回调里的射线和移动立即放行。
			_intact_layer = collision_layer
			_intact_mask = collision_mask
			collision_layer = 0
			collision_mask = 0
			_fx.health_bar.destroy()
			if _col_shape != null:
				_col_shape.set_deferred("disabled", true)
			_fx.hide_broken()
			AudioManager.play_prop_break(prop_kind == "cooling_core")
			var parent: Node3D = get_parent() as Node3D
			if parent != null and parent.is_inside_tree() and not parent.is_queued_for_deletion():
				_fx.spawn_burst(parent, global_position, prop_kind, prop_radius)
				var orb: EnergyPickup = EnergyPickup.new()
				_drop = orb
				parent.add_child(orb)
				var origin: Vector3 = position + Vector3.UP * prop_height * 0.4
				var pickup_pos: Vector3 = position + Vector3.UP
				orb.setup(pickup_pos, drop_kind, origin.y - pickup_pos.y)
				orb.set_domain_dim(_fx.domain_dim)
				_fx.scatter(parent, origin, EnergyPickup.RELEASE_TIME)
			prop_broken.emit(self, global_position, prop_kind, drop_kind)
			return true
		AudioManager.play_prop_hit(hp / maxf(max_hp, 0.001), prop_kind == "cooling_core")
		_fx.show_hit(self, prop_radius, prop_height, prop_kind, is_broken, prev_hp, hp, max_hp)
		return false

	func _exit_tree() -> void:
		_clear_break_effects()
		_fx.stop_fade()


static func make_climb_material(accent: Color) -> StandardMaterial3D:
	return PropBuilders.make_climb_material(accent)


static func climb_lip(theme: String) -> float:
	return PropBuilders.climb_lip(theme)


static func tag_climbable(body: StaticBody3D, visual_parent: Node3D, size: Vector3, mat: StandardMaterial3D, theme: String) -> void:
	# StagePlatforms 在入树前调用。只标记平台原有的盒体，挑檐、导轨和抓点均不参与碰撞。
	if not is_instance_valid(body) or body.is_queued_for_deletion() or body.is_in_group("destructible"):
		return
	if not size.is_finite() or size.x <= 0.0 or size.y <= 0.0 or size.z <= 0.0:
		return
	body.add_to_group("climbable")
	if not is_instance_valid(visual_parent) or visual_parent.is_queued_for_deletion() or mat == null:
		return
	if visual_parent.has_node(^"ClimbRails"):
		return
	PropBuilders.build_climb_rails(visual_parent, size, mat, theme)
