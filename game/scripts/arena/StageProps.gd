extends RefCounted
class_name StageProps
## 场地交互物件库：上升风柱弹跳台、可破坏能量掩体/爆炸散热核心、掉落能量光球与发光攀岩墙标记

const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const PropBuilders = preload("res://scripts/arena/props/StagePropBuilders.gd")
const PropFx = preload("res://scripts/arena/props/StagePropFx.gd")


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
	var _surge_left: float = 0.0
	var launch_velocity: float = 16.5
	var pad_radius: float = 1.65
	var pad_color: Color = Color(0.32, 0.88, 1.0)
	var _cooldowns: Dictionary = {}
	var _retry_overlap: bool = false
	var _wind: MultiMesh = null
	var _wind_index: int = 0
	var _domain_dim: float = 0.0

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

		var base: MeshInstance3D = MeshInstance3D.new()
		base.mesh = base_mesh if base_mesh != null else make_base_mesh()
		base.scale = Vector3(radius, 1.0, radius)
		base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(base)
		body_entered.connect(_on_body_entered)
		set_process(false)
		set_physics_process(false)

	# 静止台位只上传一次。领域压暗和起跳增亮按实例独立更新。
	func bind_wind(batch: MultiMesh, index: int) -> void:
		if batch == null or index < 0 or index >= batch.instance_count:
			_wind = null
			return
		_wind = batch
		_wind_index = index
		_wind.set_instance_transform(index, transform)
		_wind.set_instance_color(index, pad_color)
		_update_rings()

	func set_domain_dim(b: float) -> void:
		var dim: float = clampf(b, 0.0, 1.0)
		if not is_equal_approx(dim, _domain_dim):
			_domain_dim = dim
			_update_rings()

	func _update_rings() -> void:
		if _wind != null and _wind_index < _wind.instance_count:
			var factor: float = lerpf(1.0, 0.12, _domain_dim)
			var boost: float = 0.35 * _surge_left / SURGE_TIME
			_wind.set_instance_custom_data(_wind_index, Color(pad_radius, factor, boost, 0.0))

	func _process(delta: float) -> void:
		_surge_left = maxf(0.0, _surge_left - delta)
		_update_rings()
		if _surge_left <= 0.0:
			set_process(false)

	func reset_pad() -> void:
		_cooldowns.clear()
		_surge_left = 0.0
		_update_rings()
		set_process(false)
		# 重置时已站在台上的角色不会再次触发 body_entered。
		_retry_overlap = true
		set_physics_process(true)

	func _exit_tree() -> void:
		_cooldowns.clear()
		_retry_overlap = false
		_surge_left = 0.0
		_wind = null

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
		_surge_left = SURGE_TIME
		set_process(true)
		_update_rings()
		var tint: Color = Color(pad_color, 0.82 * lerpf(1.0, 0.12, _domain_dim)).clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		StageProps.spawn_ring(get_parent() as Node3D, global_position + Vector3.UP * 0.15, tint, pad_radius, pad_radius * 1.65, 0.26, Vector3.ZERO, 2.25)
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
	var _release_offset: float = 0.0
	var _orb: MeshInstance3D = null
	var _float_root: Node3D = null
	var _shell: StandardMaterial3D = null
	var _core: StandardMaterial3D = null
	var _halo: StandardMaterial3D = null
	var _shaft: StandardMaterial3D = null
	var _loot_beam: Node3D = null
	var _pickup_ring: Node3D = null
	var _pickup_ring_mat: StandardMaterial3D = null
	var _dim_factor: float = 1.0
	var _low_perf: bool = false

	func _is_low_perf() -> bool:
		if OS.has_feature("mobile"):
			return true
		var node: Node = get_parent()
		while node != null:
			if node.has_method("_is_low_perf"):
				return bool(node.call("_is_low_perf"))
			node = node.get_parent()
		return false

	func setup(pos: Vector3, pickup_kind: String, release_offset: float = 0.0) -> void:
		kind = pickup_kind if pickup_kind in ["hp", "ult", "mp"] else "mp"
		position = Vector3(pos.x, maxf(0.95, pos.y), pos.z)
		_release_offset = release_offset
		_low_perf = _is_low_perf()
		if not _low_perf and is_inside_tree():
			_loot_beam = VfxLib.spawn_loot_beam(self, global_position, 0.72, _low_perf)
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

		var vis: Dictionary = PropBuilders.build_pickup_visuals(self, col, position.y, _low_perf)
		_float_root = vis.get("float_root") as Node3D
		_orb = vis.get("orb") as MeshInstance3D
		_shell = vis.get("shell") as StandardMaterial3D
		_core = vis.get("core") as StandardMaterial3D
		_halo = vis.get("halo") as StandardMaterial3D
		_shaft = vis.get("shaft") as StandardMaterial3D
		_pickup_ring = vis.get("pickup_ring") as Node3D
		_pickup_ring_mat = vis.get("pickup_ring_mat") as StandardMaterial3D
		_update_float()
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
		if _low_perf and previous_age >= RELEASE_TIME and floori(previous_age * 30.0) == floori(_age * 30.0):
			return
		if _orb != null:
			_update_float()

	func _update_float() -> void:
		# 跟碎片从同一点散开，晶石原地展开、轻弹，判定球始终固定。
		var formed: float = smoothstep(0.0, RELEASE_TIME, _age)
		var wave: float = sin(_age * TAU / 2.2)
		_float_root.position.y = lerpf(_release_offset, 0.19 * wave, formed) + 0.48 * formed * (1.0 - formed)
		_float_root.rotation.y = _age * 1.75 + 0.52 * formed
		_float_root.scale = Vector3.ONE * (0.46 + 0.54 * formed + 0.035 * wave)
		_orb.rotation.x = wave * 0.16
		var fade: float = _dim_factor * formed * clampf((LIFETIME - _age) / 2.0, 0.0, 1.0)
		if _shaft != null:
			_shaft.albedo_color.a = (0.21 + 0.05 * wave) * fade
		_pickup_ring_mat.albedo_color.a = (0.38 + 0.14 * wave) * fade
		var s: float = 1.0 + 0.06 * wave
		_pickup_ring.scale = Vector3(s, 1.0, s)

	func set_domain_dim(b: float) -> void:
		var factor: float = lerpf(1.0, 0.12, clampf(b, 0.0, 1.0))
		if _shell == null or is_equal_approx(factor, _dim_factor):
			return
		var ratio: float = factor / _dim_factor
		_dim_factor = factor
		_shell.emission_energy_multiplier = 1.05 * _dim_factor
		_core.emission_energy_multiplier = 1.65 * _dim_factor
		_halo.emission_energy_multiplier = 0.95 * _dim_factor
		_halo.albedo_color.a = 0.62 * _dim_factor
		_pickup_ring_mat.albedo_color.a *= ratio
		if _shaft != null:
			_shaft.albedo_color.a *= ratio
			_shaft.emission_energy_multiplier = 0.85 * _dim_factor
		if is_instance_valid(_loot_beam):
			_loot_beam.visible = _dim_factor > 0.5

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
		if is_inside_tree():
			VfxLib.spawn_pickup_sparkle(get_parent(), global_position + Vector3(0.0, 0.6, 0.0), _is_low_perf())
		if is_inside_tree() and _halo != null:
			StageProps.spawn_ring(get_parent() as Node3D, _float_root.global_position, Color(_halo.albedo_color, 0.8 * _dim_factor), 0.52, 1.05, 0.22, Vector3.ZERO, 0.85)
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
	var _visual: Node3D = null
	var _mat: StandardMaterial3D = null
	var _shake: float = 0.0
	var _base_pos: Vector3 = Vector3.ZERO
	var _col_shape: CollisionShape3D = null
	var _intact_layer: int = 1
	var _intact_mask: int = 1
	var _accent: StandardMaterial3D = null
	var _domain_dim: float = 0.0
	var _pulse: float = 0.0
	var _pulse_speed: float = 3.2
	var _frost: bool = false
	var _bamboo: bool = false
	var _base_color: Color = Color.WHITE
	var _accent_color: Color = Color.WHITE
	var _drop: EnergyPickup = null
	var _chips: Array[MeshInstance3D] = []
	var _ground_ring: MeshInstance3D = null
	var _ground_mat: StandardMaterial3D = null
	var _ground_fade: Tween = null
	var _ground_opacity: float = 1.0
	var _health_bar: PropFx.PropHealthBar = PropFx.PropHealthBar.new()
	var _bar_root: Node3D:
		get:
			return _health_bar.root if _health_bar != null else null
	var _bar_fill: MeshInstance3D:
		get:
			return _health_bar.fill if _health_bar != null else null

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

		_visual = Node3D.new()
		add_child(_visual)

		var mats: Dictionary = {}
		if kind == "cooling_core":
			mats = PropBuilders.build_core(_visual, radius, height)
		else:
			var parent_node: Node = get_parent()
			var arena: Node = parent_node.get_parent() if parent_node != null else null
			_frost = kind == "frost" or (kind == "crystal_pillar" and arena != null and arena.get("current_stage_id") == "frost_citadel")
			_bamboo = kind == "bamboo" or (kind == "crystal_pillar" and arena != null and arena.get("current_stage_id") == "bamboo_valley")
			mats = PropBuilders.build_crystal(_visual, radius, height, _frost, _bamboo)
		_mat = mats.get("mat") as StandardMaterial3D
		_accent = mats.get("accent") as StandardMaterial3D
		PropBuilders.build_breakable_frame(_visual, radius, height, kind == "cooling_core", _accent)

		var rim: TorusMesh = PropBuilders.ring(radius * 1.08, radius * 1.13)
		rim.rings = 32
		rim.ring_segments = 5
		var tint: Color = _accent.albedo_color.clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		_ground_mat = PropBuilders.material(Color(tint, 0.46), 0.0, 1.0)
		_ground_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		# 独立于受击摇摆和破碎时立即隐藏的主体。
		_ground_ring = PropBuilders.part(self, rim, _ground_mat, Vector3.UP * 0.04)
		_refresh_damage_state()
		_base_color = _mat.albedo_color
		_accent_color = _accent.albedo_color

	func _clear_break_effects() -> void:
		if is_instance_valid(_drop) and not _drop.is_queued_for_deletion():
			_drop.queue_free()
		_drop = null
		for chip: MeshInstance3D in _chips:
			if is_instance_valid(chip) and not chip.is_queued_for_deletion():
				chip.queue_free()
		_chips.clear()

	func reset_prop() -> void:
		if is_queued_for_deletion():
			return
		_clear_break_effects()
		hp = max_hp
		if is_broken:
			collision_layer = _intact_layer
			collision_mask = _intact_mask
		is_broken = false
		_shake = 0.0
		_pulse = 0.0
		_health_bar.reset_state(prop_kind, _bamboo)
		position = _base_pos
		_visual.rotation = Vector3.ZERO
		_visual.show()
		if _ground_fade != null and _ground_fade.is_valid():
			_ground_fade.kill()
		_ground_fade = null
		_set_ground_opacity(1.0)
		_ground_ring.show()
		_mat.albedo_color = _base_color
		_accent.albedo_color = _accent_color
		_refresh_damage_state()
		_col_shape.set_deferred("disabled", false)

	func set_domain_dim(b: float) -> void:
		var dim: float = clampf(b, 0.0, 1.0)
		if not is_finite(dim) or dim == _domain_dim:
			return
		_domain_dim = dim
		if _ground_mat != null:
			_set_ground_opacity(_ground_opacity)
		_update_glow()
		# 破碎后仍由场地广播，掉落物无需逐帧查询祖先节点。
		if is_instance_valid(_drop) and not _drop.is_queued_for_deletion():
			_drop.set_domain_dim(_domain_dim)

	func _set_ground_opacity(value: float) -> void:
		_ground_opacity = value
		_ground_mat.albedo_color.a = 0.46 * value * lerpf(1.0, 0.12, _domain_dim)

	# 色阶和频率只随血量改变，满血的普通晶柱与竹晶无需接收空闲帧。
	func _refresh_damage_state() -> void:
		_pulse_speed = PropFx.pulse_rate(hp / maxf(max_hp, 0.001))
		set_process(hp > 0.0 and (hp < max_hp or _frost or prop_kind == "cooling_core"))
		PropFx.apply_damage_colors(hp, max_hp, prop_kind, _frost, _bamboo, _mat, _accent)
		_update_glow()

	func _update_glow() -> void:
		PropFx.update_prop_glow(hp, max_hp, prop_kind, _frost, _domain_dim, _pulse, _shake, RECOIL_TIME, FLASH_TIME, _mat, _accent)

	func _process(delta: float) -> void:
		if is_broken or is_queued_for_deletion() or delta <= 0.0 or not is_finite(delta):
			return
		_pulse += delta * _pulse_speed
		if _shake > 0.0:
			_shake = maxf(0.0, _shake - delta)
			var remaining: float = _shake / RECOIL_TIME
			_visual.rotation.z = 0.065 * remaining * sin(TAU * (1.0 - remaining))
		_update_glow()
		if _health_bar.is_active():
			_health_bar.update(delta, hp, max_hp, prop_kind, _bamboo, _pulse)

	func take_prop_damage(dmg: float, _hit_pos: Vector3 = Vector3.ZERO) -> bool:
		if not is_inside_tree() or is_queued_for_deletion() or is_broken or not is_finite(dmg) or dmg <= 0.0:
			return false
		var prev_hp: float = hp
		hp = maxf(0.0, hp - dmg)
		_shake = RECOIL_TIME
		_refresh_damage_state()
		if hp <= 0.0:
			is_broken = true
			# 形状延迟禁用，先同步切断双向碰撞，破碎回调里的射线和移动立即放行。
			_intact_layer = collision_layer
			_intact_mask = collision_mask
			collision_layer = 0
			collision_mask = 0
			_health_bar.destroy()
			if _col_shape != null:
				_col_shape.set_deferred("disabled", true)
			if _visual != null:
				_visual.visible = false
			_ground_fade = _ground_ring.create_tween()
			_ground_fade.tween_method(_set_ground_opacity, 1.0, 0.0, 0.18)
			_ground_fade.tween_callback(_ground_ring.hide)
			AudioManager.play_prop_break(prop_kind == "cooling_core")
			var parent: Node3D = get_parent() as Node3D
			if parent != null and parent.is_inside_tree() and not parent.is_queued_for_deletion():
				var tint: Color = Color(0.95, 0.58, 0.12) if prop_kind == "cooling_core" or _bamboo else Color(0.22, 0.87, 0.95)
				var burst: MeshInstance3D = StageProps.spawn_ring(parent, global_position + Vector3.UP * 0.08, Color(tint, 0.84 * lerpf(1.0, 0.12, _domain_dim)), prop_radius * 0.65, prop_radius + 1.85, 0.26)
				if burst != null:
					_chips.append(burst)
				var orb: EnergyPickup = EnergyPickup.new()
				_drop = orb
				parent.add_child(orb)
				var origin: Vector3 = position + Vector3.UP * prop_height * 0.4
				var pickup_pos: Vector3 = position + Vector3.UP
				orb.setup(pickup_pos, drop_kind, origin.y - pickup_pos.y)
				orb.set_domain_dim(_domain_dim)
				if _frost or _bamboo:
					PropFx.scatter_crystal(parent, origin, _mat, _accent, _bamboo, EnergyPickup.RELEASE_TIME, _chips)
			prop_broken.emit(self, global_position, prop_kind, drop_kind)
			return true
		AudioManager.play_prop_hit(hp / maxf(max_hp, 0.001), prop_kind == "cooling_core")
		_health_bar.show_hit(self, prop_radius, prop_height, prop_kind, _bamboo, is_broken, prev_hp / maxf(max_hp, 0.001), hp / maxf(max_hp, 0.001), hp, max_hp, _pulse)
		return false

	func _exit_tree() -> void:
		_clear_break_effects()
		if _ground_fade != null and _ground_fade.is_valid():
			_ground_fade.kill()
		_ground_fade = null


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
