extends RefCounted
class_name StageProps
## 场地交互物件库：上升风柱弹跳台、可破坏能量掩体/爆炸散热核心、掉落能量光球与发光攀岩墙标记

const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

static func _live_character(body: Node3D) -> bool:
	return is_instance_valid(body) and body is CharacterBody3D and body.is_inside_tree() \
		and not body.is_queued_for_deletion() and body.get("is_dead") != true \
		and (not "hp" in body or float(body.get("hp")) > 0.0)

static func reset_all_props(root: Node = null) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or (root != null and not is_instance_valid(root)):
		return
	for pad in tree.get_nodes_in_group("updraft_pad"):
		if pad is UpdraftPad and not pad.is_queued_for_deletion() and (root == null or root.is_ancestor_of(pad)):
			pad.reset_pad()
	for prop in tree.get_nodes_in_group("destructible"):
		if prop is DestructibleProp and not prop.is_queued_for_deletion() and (root == null or root.is_ancestor_of(prop)):
			prop.reset_prop()

static func _part(parent: Node3D, mesh: Mesh, mat: StandardMaterial3D, pos: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = mat
	part.position = pos
	if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	return part

static func _material(tint: Color, metal: float, rough: float, glow: float = 0.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.metallic = metal
	mat.roughness = rough
	if tint.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if glow > 0.0:
		mat.emission_enabled = true
		mat.emission = Color(tint, 1.0)
		mat.emission_energy_multiplier = glow
	return mat

static func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh

static func _cylinder(top: float, bottom: float, height: float, sides: int) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = sides
	return mesh

static func _ring(inner: float, outer: float) -> TorusMesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = 48
	mesh.ring_segments = 6
	return mesh

## 短效环挂在场地上，动画随环销毁，不持有弹体或拾取物。
static func spawn_ring(parent: Node3D, pos: Vector3, tint: Color, start: float, finish: float, duration: float, tilt := Vector3.ZERO, rise := 0.0, end_tint := Color.TRANSPARENT) -> MeshInstance3D:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return null
	if not pos.is_finite() or not tilt.is_finite() or not is_finite(duration) or duration <= 0.0:
		return null
	var mesh := _ring(0.95, 1.0)
	mesh.rings = 32
	mesh.ring_segments = 5
	var mat := _material(tint.clamp(Color.TRANSPARENT, Color(0.95, 0.95, 0.95, 0.86)), 0.0, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var ring := _part(parent, mesh, mat, parent.to_local(pos))
	if not ring.is_inside_tree():
		ring.free()
		return null
	ring.rotation = tilt
	ring.scale = Vector3.ONE * start
	var tw := ring.create_tween().set_parallel()
	tw.tween_property(ring, "scale", Vector3.ONE * finish, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if rise > 0.0:
		tw.tween_property(ring, "position:y", ring.position.y + rise, duration)
	if end_tint.a > 0.0:
		tw.tween_property(mat, "albedo_color", Color(end_tint, tint.a * 0.7), duration * 0.55)
		tw.tween_property(mat, "albedo_color:a", 0.0, duration * 0.45).set_delay(duration * 0.55)
	else:
		tw.tween_property(mat, "albedo_color:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(ring.queue_free)
	return ring

static func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return mesh

class UpdraftPad extends Area3D:
	signal pad_launched(body: Node3D, pad_pos: Vector3)

	const SURGE_TIME := 0.18
	const LAUNCH_COOLDOWN := 0.60
	var _surge_left := 0.0
	var launch_velocity: float = 16.5
	var pad_radius: float = 1.65
	var pad_color: Color = Color(0.32, 0.88, 1.0)
	var _cooldowns: Dictionary = {}
	var _retry_overlap := false
	var _wind: MultiMesh
	var _wind_index: int
	var _domain_dim := 0.0

	# 单位半径的金属底座和深色风口。全场共用两层表面，缩放只作用于网格的 XZ。
	static func make_base_mesh() -> ArrayMesh:
		var steel := SurfaceTool.new()
		steel.begin(Mesh.PRIMITIVE_TRIANGLES)
		steel.append_from(StageProps._cylinder(1.0, 1.09, 0.08, 32), 0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.035))
		var rim := StageProps._ring(0.86, 1.0)
		rim.rings = 32
		steel.append_from(rim, 0, Transform3D(Basis.from_scale(Vector3(1, 0.85, 1)), Vector3.UP * 0.075))
		var vane := StageProps._box(Vector3(1.72, 0.018, 0.07))
		for blade in range(2):
			var axes := Basis(Vector3.UP, PI * 0.25 + blade * PI * 0.5)
			steel.append_from(vane, 0, Transform3D(axes, Vector3.UP * 0.094))
		steel.append_from(StageProps._cylinder(0.1, 0.14, 0.04, 12), 0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.11))
		steel.set_material(StageProps._material(Color(0.28, 0.34, 0.41), 0.78, 0.32))
		var base := steel.commit()
		var pit := SurfaceTool.new()
		pit.begin(Mesh.PRIMITIVE_TRIANGLES)
		pit.append_from(StageProps._cylinder(0.91, 0.91, 0.012, 32), 0, Transform3D(Basis.IDENTITY, Vector3.UP * 0.077))
		pit.set_material(StageProps._material(Color(0.025, 0.04, 0.065), 0.45, 0.58))
		return pit.commit(base)

	func setup(pos: Vector3, radius: float, vel: float, col: Color, base_mesh: Mesh = null) -> void:
		position = pos
		pad_radius = radius
		launch_velocity = vel
		pad_color = col
		add_to_group("updraft_pad")
		monitoring = true
		monitorable = true
		collision_mask = 3

		var cs := CollisionShape3D.new()
		var cyl := CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = 2.6
		cs.shape = cyl
		cs.position.y = 1.2
		add_child(cs)

		var base := MeshInstance3D.new()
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
		var dim := clampf(b, 0.0, 1.0)
		if not is_equal_approx(dim, _domain_dim):
			_domain_dim = dim
			_update_rings()

	func _update_rings() -> void:
		if _wind and _wind_index < _wind.instance_count:
			var factor := lerpf(1.0, 0.12, _domain_dim)
			var boost := 0.35 * _surge_left / SURGE_TIME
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
		for k in _cooldowns.keys():
			if not is_instance_id_valid(k):
				_cooldowns.erase(k)
				continue
			if _cooldowns[k] > 0.0:
				_cooldowns[k] = maxf(0.0, float(_cooldowns[k]) - delta)
			if _cooldowns[k] <= 0.0 and not overlaps_body(instance_from_id(k) as Node3D):
				_cooldowns.erase(k)
		if _retry_overlap:
			_retry_overlap = false
			for body in get_overlapping_bodies():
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
		var bid := body.get_instance_id()
		if _cooldowns.has(bid):
			return false
		var cb := body as CharacterBody3D
		var parkour := cb.get("parkour") as ParkourController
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
		var tint := Color(pad_color, 0.82 * lerpf(1.0, 0.12, _domain_dim)).clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		StageProps.spawn_ring(get_parent(), global_position + Vector3.UP * 0.15, tint, pad_radius, pad_radius * 1.65, 0.26, Vector3.ZERO, 2.25)
		if StageProps._live_character(body):
			pad_launched.emit(body, global_position)
		return true


class EnergyPickup extends Area3D:
	signal collected(body: Node3D, kind: String, amount: float)

	const RELEASE_TIME := 0.32
	const LIFETIME := 22.0
	var kind: String = "mp"
	var amount: float = 45.0
	var _age: float = 0.0
	var _release_offset := 0.0
	var _orb: MeshInstance3D = null
	var _float_root: Node3D
	var _shell: StandardMaterial3D
	var _core: StandardMaterial3D
	var _halo: StandardMaterial3D
	var _shaft: StandardMaterial3D
	var _loot_beam: Node3D
	var _pickup_ring: Node3D = null
	var _pickup_ring_mat: StandardMaterial3D = null
	var _dim_factor := 1.0
	var _low_perf := false

	func _is_low_perf() -> bool:
		if OS.has_feature("mobile"):
			return true
		var node := get_parent()
		while node != null:
			if node.has_method("_is_low_perf"):
				return bool(node.call("_is_low_perf"))
			node = node.get_parent()
		return false

	func setup(pos: Vector3, pickup_kind: String, release_offset := 0.0) -> void:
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
		var col := Color(0.28, 0.90, 1.0)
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

		var cs := CollisionShape3D.new()
		var sp := SphereShape3D.new()
		sp.radius = 1.15
		cs.shape = sp
		add_child(cs)

		var gem := StageProps._sphere(0.42)
		gem.radial_segments = 4
		gem.rings = 1
		# 浮动仅作用于外观，拾取范围固定。
		_float_root = Node3D.new()
		add_child(_float_root)
		_shell = StageProps._material(Color(col, 0.62), 0.35, 0.14, 1.05)
		_orb = StageProps._part(_float_root, gem, _shell, Vector3.ZERO)
		_orb.scale.y = 1.35
		_core = StageProps._material(col.lightened(0.78), 0.0, 0.2, 1.65)
		var core := StageProps._part(_float_root, StageProps._sphere(0.16), _core, Vector3.ZERO)
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# 顶部下指浮标菱锥，与主体同步上下浮动，强化“悬浮可拾取”提示
		var marker := StageProps._part(_float_root, StageProps._cylinder(0.14, 0.0, 0.28, 4), _core, Vector3.UP * 0.80)
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_halo = StageProps._material(Color(col, 0.62), 0.1, 0.22, 0.95)
		var orbit := StageProps._ring(0.57, 0.60)
		orbit.rings = 20 if _low_perf else 32
		orbit.ring_segments = 4
		StageProps._part(_float_root, orbit, _halo, Vector3.ZERO).rotation = Vector3(-0.52, 0, 0.29)
		if not _low_perf:
			StageProps._part(_float_root, orbit, _halo, Vector3.ZERO).rotation = Vector3(0.52, 0, 0.29)
			_shaft = StageProps._material(Color(col, 0.24), 0.0, 0.6, 0.85)
			_shaft.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			StageProps._part(self, StageProps._cylinder(0.03, 0.21, 3.6, 8), _shaft, Vector3.UP * 1.02)
		# 地面双环合为一层，低配只保留外圈。高台上略高于台面镶边。
		var ground_local_y := maxf(0.05 - position.y, -0.93)
		var ring_col := Color(minf(col.r, 0.88), minf(col.g, 0.88), minf(col.b, 0.88), 0.42)
		_pickup_ring_mat = StageProps._material(ring_col, 0.0, 1.0)
		_pickup_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_pickup_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		_pickup_ring = StageProps._part(self, _ground_halo(_low_perf), _pickup_ring_mat, Vector3.UP * ground_local_y)
		_pickup_ring.name = "PickupHalo"
		_update_float()
		body_entered.connect(_on_body_entered)
		set_physics_process(false)

	func _ground_halo(low_perf: bool) -> ArrayMesh:
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var bands: Array[Vector2] = [Vector2(0.56, 0.86)]
		if not low_perf:
			bands.append(Vector2(0.45, 0.50))
		var segments := 20 if low_perf else 32
		var prev := Vector3.RIGHT
		for i in range(1, segments + 1):
			var angle := TAU * i / segments
			var dir := Vector3(cos(angle), 0, sin(angle))
			for band in bands:
				st.add_vertex(prev * band.x)
				st.add_vertex(prev * band.y)
				st.add_vertex(dir * band.y)
				st.add_vertex(dir * band.y)
				st.add_vertex(dir * band.x)
				st.add_vertex(prev * band.x)
			prev = dir
		st.index()
		return st.commit()

	func _process(delta: float) -> void:
		if is_queued_for_deletion() or delta <= 0.0 or not is_finite(delta):
			return
		var previous_age := _age
		_age += delta
		if _age >= LIFETIME:
			queue_free()
			return
		if _low_perf and previous_age >= RELEASE_TIME and floori(previous_age * 30.0) == floori(_age * 30.0):
			return
		if _orb:
			_update_float()

	func _update_float() -> void:
		# 跟碎片从同一点散开，晶石原地展开、轻弹，判定球始终固定。
		var formed := smoothstep(0.0, RELEASE_TIME, _age)
		var wave := sin(_age * TAU / 2.2)
		_float_root.position.y = lerpf(_release_offset, 0.19 * wave, formed) + 0.48 * formed * (1.0 - formed)
		_float_root.rotation.y = _age * 1.75 + 0.52 * formed
		_float_root.scale = Vector3.ONE * (0.46 + 0.54 * formed + 0.035 * wave)
		_orb.rotation.x = wave * 0.16
		var fade := _dim_factor * formed * clampf((LIFETIME - _age) / 2.0, 0.0, 1.0)
		if _shaft:
			_shaft.albedo_color.a = (0.21 + 0.05 * wave) * fade
		_pickup_ring_mat.albedo_color.a = (0.38 + 0.14 * wave) * fade
		var s := 1.0 + 0.06 * wave
		_pickup_ring.scale = Vector3(s, 1.0, s)

	func set_domain_dim(b: float) -> void:
		var factor := lerpf(1.0, 0.12, clampf(b, 0.0, 1.0))
		if not _shell or is_equal_approx(factor, _dim_factor):
			return
		var ratio := factor / _dim_factor
		_dim_factor = factor
		_shell.emission_energy_multiplier = 1.05 * _dim_factor
		_core.emission_energy_multiplier = 1.65 * _dim_factor
		_halo.emission_energy_multiplier = 0.95 * _dim_factor
		_halo.albedo_color.a = 0.62 * _dim_factor
		_pickup_ring_mat.albedo_color.a *= ratio
		if _shaft:
			_shaft.albedo_color.a *= ratio
			_shaft.emission_energy_multiplier = 0.85 * _dim_factor
		if is_instance_valid(_loot_beam):
			_loot_beam.visible = _dim_factor > 0.5

	func _physics_process(_delta: float) -> void:
		if is_queued_for_deletion() or not monitoring:
			return
		# 只为仍在范围内、入场时未能拾取的角色补判（如原地复活）。
		var retry := false
		for body in get_overlapping_bodies():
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
			VfxLib.spawn_pickup_sparkle(get_parent(), global_position + Vector3(0, 0.6, 0), _is_low_perf())
		if is_inside_tree() and _halo:
			StageProps.spawn_ring(get_parent(), _float_root.global_position, Color(_halo.albedo_color, 0.8 * _dim_factor), 0.52, 1.05, 0.22, Vector3.ZERO, 0.85)
		if DisplayServer.get_name() != "headless" and is_instance_valid(AudioManager):
			AudioManager.play_pickup(kind)
		if StageProps._live_character(body):
			collected.emit(body, kind, amount)
		return true


class DestructibleProp extends StaticBody3D:
	signal prop_broken(prop: Node3D, pos: Vector3, kind: String, drop_kind: String)

	var prop_kind: String = "crystal_pillar"
	var drop_kind: String = "mp"
	var max_hp: float = 110.0
	var hp: float = 110.0
	var prop_radius: float = 1.0
	var prop_height: float = 3.6
	var is_broken: bool = false
	var _visual: Node3D = null
	var _mat: StandardMaterial3D = null
	const RECOIL_TIME := 0.12
	const FLASH_TIME := 0.08
	var _shake: float = 0.0
	var _base_pos: Vector3 = Vector3.ZERO
	var _col_shape: CollisionShape3D = null
	var _intact_layer: int
	var _intact_mask: int
	var _accent: StandardMaterial3D
	var _domain_dim := 0.0
	var _pulse := 0.0
	var _pulse_speed := 3.2
	var _frost := false
	var _bamboo := false
	var _base_color: Color
	var _accent_color: Color
	var _drop: EnergyPickup
	var _chips: Array[MeshInstance3D] = []
	var _ground_ring: MeshInstance3D
	var _ground_mat: StandardMaterial3D
	var _ground_fade: Tween
	var _ground_opacity := 1.0
	# 微型血条状态（纯节点构建，满血隐藏；受击显示，3.0s 未受击淡出，击碎即销毁）
	const BAR_TOP_OFFSET := 0.45
	const BAR_HOLD_TIME := 3.0
	const BAR_FADE_TIME := 0.45
	const GHOST_DELAY_TIME := 0.07
	const GHOST_DRAIN_TIME := 0.30
	var _bar_root: Node3D = null
	var _bar_fill: MeshInstance3D = null
	var _bar_ghost: MeshInstance3D = null
	var _bar_fill_mesh: QuadMesh = null
	var _bar_ghost_mesh: QuadMesh = null
	var _bar_rim_mat: StandardMaterial3D = null
	var _bar_trough_mat: StandardMaterial3D = null
	var _bar_fill_mat: StandardMaterial3D = null
	var _bar_ghost_mat: StandardMaterial3D = null
	var _bar_width: float = 1.6
	var _bar_height: float = 0.15
	var _bar_hold: float = 0.0
	var _bar_fade: float = 1.0
	var _bar_fading: bool = false
	var _ghost_active: bool = false
	var _ghost_delay: float = 0.0
	var _ghost_time: float = 0.0
	var _ghost_from: float = 1.0
	var _ghost_to: float = 1.0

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
		var cyl := CylinderShape3D.new()
		cyl.radius = radius
		cyl.height = height
		_col_shape.shape = cyl
		_col_shape.position.y = height * 0.5
		add_child(_col_shape)

		_visual = Node3D.new()
		add_child(_visual)

		if kind == "cooling_core":
			_build_core(radius, height)
		else:
			var arena := get_parent().get_parent() if get_parent() else null
			_frost = kind == "frost" or (kind == "crystal_pillar" and arena != null and arena.get("current_stage_id") == "frost_citadel")
			_bamboo = kind == "bamboo" or (kind == "crystal_pillar" and arena != null and arena.get("current_stage_id") == "bamboo_valley")
			_build_crystal(radius, height)
		_build_breakable_frame(radius, height, kind == "cooling_core")
		var rim := StageProps._ring(radius * 1.08, radius * 1.13)
		rim.rings = 32
		rim.ring_segments = 5
		var tint := _accent.albedo_color.clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		_ground_mat = StageProps._material(Color(tint, 0.46), 0.0, 1.0)
		_ground_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		# 独立于受击摇摆和破碎时立即隐藏的主体。
		_ground_ring = StageProps._part(self, rim, _ground_mat, Vector3.UP * 0.04)
		_refresh_damage_state()
		_base_color = _mat.albedo_color
		_accent_color = _accent.albedo_color

	func _clear_break_effects() -> void:
		if is_instance_valid(_drop) and not _drop.is_queued_for_deletion():
			_drop.queue_free()
		_drop = null
		for chip in _chips:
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
		_reset_health_bar_state()
		position = _base_pos
		_visual.rotation = Vector3.ZERO
		_visual.show()
		if _ground_fade and _ground_fade.is_valid():
			_ground_fade.kill()
		_ground_fade = null
		_set_ground_opacity(1.0)
		_ground_ring.show()
		_mat.albedo_color = _base_color
		_accent.albedo_color = _accent_color
		_refresh_damage_state()
		_col_shape.set_deferred("disabled", false)

	func _build_crystal(radius: float, height: float) -> void:
		var stone := StageProps._material(Color(0.09, 0.12, 0.18), 0.18, 0.72)
		StageProps._part(_visual, StageProps._cylinder(radius * 0.81, radius, height * 0.16, 8), stone, Vector3.UP * height * 0.08)
		StageProps._part(_visual, StageProps._cylinder(radius * 0.86, radius * 0.86, height * 0.04, 8), stone, Vector3.UP * height * 0.17)
		_mat = StageProps._material(Color(0.15, 0.55, 0.85, 0.63), 0.25, 0.18, 0.32)
		_accent = StageProps._material(Color(0.55, 0.94, 1.0), 0.25, 0.18, 0.48)
		if _frost:
			_accent.albedo_color = Color(0.86, 1.0, 1.0)
			_mat.roughness = 0.08
		elif _bamboo:
			_mat.albedo_color = Color(0.17, 0.56, 0.32, 0.76)
			_accent.albedo_color = Color(0.68, 0.96, 0.54)
		var spire := StageProps._cylinder(0.0 if _frost else radius * 0.22, radius * 0.62, height * 0.83, 6)
		StageProps._part(_visual, spire, _mat, Vector3.UP * height * 0.585)
		var prism := StageProps._cylinder(radius * 0.05, radius * 0.24, height * 0.73, 5)
		StageProps._part(_visual, prism, _accent, Vector3.UP * height * 0.55)
		var count := 5 if _frost else 3
		for index in range(count):
			var angle := index * TAU / count
			var length := height * (0.32 + index * 0.075)
			var shard := StageProps._cylinder(radius * 0.035, radius * 0.22, length, 5)
			var center := Vector3(0, height * 0.15 + length * 0.5, radius * 0.67).rotated(Vector3.UP, angle)
			StageProps._part(_visual, shard, _accent if _frost and index % 2 else _mat, center).rotation = Vector3(atan2(radius * 0.46, length), angle, 0)

	# 同材质的环形装饰只提交一批。局部变换随 _visual 受击摆动，碰撞柱始终静止。
	func _radial_parts(mesh: Mesh, mat: StandardMaterial3D, count: int, offset: Vector3, phase := 0.0, axes := Basis.IDENTITY) -> void:
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = count
		var pose := Transform3D(axes, offset)
		for i in count:
			batch.set_instance_transform(i, pose.rotated(Vector3.UP, phase + TAU * i / count))
		var parts := MultiMeshInstance3D.new()
		parts.multimesh = batch
		parts.material_override = mat
		_visual.add_child(parts)

	func _build_core(radius: float, height: float) -> void:
		var armor := StageProps._material(Color(0.09, 0.11, 0.15), 0.78, 0.38)
		var steel := StageProps._material(Color(0.43, 0.49, 0.55), 0.88, 0.42)
		var amber := StageProps._material(Color(1.0, 0.65, 0.06), 0.32, 0.38)
		StageProps._part(_visual, StageProps._cylinder(radius * 0.88, radius, height * 0.19, 8), armor, Vector3.UP * height * 0.095)
		var stripe := StageProps._box(Vector3(radius * 0.238, height * 0.078, radius * 0.1))
		var stripe_pos := Vector3(0, height * 0.14, radius * 0.905)
		_radial_parts(stripe, armor, 12, stripe_pos)
		_radial_parts(stripe, amber, 12, stripe_pos, TAU / 24.0)
		_mat = StageProps._material(Color(0.15, 0.055, 0.045), 0.42, 0.21, 0.42)
		var plasma := StageProps._cylinder(radius * 0.68, radius * 0.68, height * 0.68, 24)
		StageProps._part(_visual, plasma, _mat, Vector3.UP * height * 0.52)
		var rib := StageProps._box(Vector3(radius * 0.19, height * 0.68, radius * 0.21))
		_radial_parts(rib, steel, 4, Vector3(0, height * 0.52, radius * 0.79), PI / 4.0)
		var fin := StageProps._ring(radius * 0.65, radius * 0.95)
		for index in range(3):
			StageProps._part(_visual, fin, armor, Vector3.UP * height * (0.32 + index * 0.19)).scale.y = 0.32
		StageProps._part(_visual, StageProps._cylinder(radius * 0.81, radius, height * 0.12, 8), armor, Vector3.UP * height * 0.9)
		_accent = StageProps._material(Color(0.91, 0.16, 0.025), 0.2, 0.16, 0.55)
		var dome := StageProps._sphere(radius * 0.19)
		dome.is_hemisphere = true
		dome.height = height * 0.04
		StageProps._part(_visual, dome, _accent, Vector3.UP * height * 0.96)

	# 可击碎机关/掩体识别件：外圈深色金属底座环（让出 y=0.04 地面提示圈）+ 横向护箍 + 交叉斜向护箍与裂纹亮缝
	func _build_breakable_frame(radius: float, height: float, is_core: bool) -> void:
		var dark_metal := StageProps._material(Color(0.10, 0.11, 0.14), 0.78, 0.38)
		var trim_metal := StageProps._material(Color(0.24, 0.26, 0.31), 0.86, 0.30)
		var warn_mat := StageProps._material(Color(0.72, 0.52, 0.18), 0.42, 0.52, 0.12)

		var collar := StageProps._ring(radius * 1.15, radius * 1.26)
		collar.rings = 32
		collar.ring_segments = 8
		StageProps._part(_visual, collar, dark_metal, Vector3.UP * 0.07).scale.y = 1.15
		var cleat_mesh := StageProps._box(Vector3(radius * 0.13, 0.13, radius * 0.14))
		var stud_mesh := StageProps._box(Vector3(radius * 0.065, 0.025, radius * 0.085))
		_radial_parts(cleat_mesh, trim_metal, 8, Vector3(0, 0.075, radius * 1.21), PI / 8.0)
		_radial_parts(stud_mesh, warn_mat, 8, Vector3(0, 0.148, radius * 1.21), PI / 8.0)

		var y_lo: float = height * (0.32 if is_core else 0.34)
		var y_hi: float = height * (0.68 if is_core else 0.70)
		var rb: float = radius * (1.06 if is_core else 0.66)
		var rt: float = radius * (1.02 if is_core else 0.52)
		var hoop_lo := StageProps._ring(radius * (0.94 if is_core else 0.54), radius * (1.14 if is_core else 0.70))
		hoop_lo.rings = 24
		hoop_lo.ring_segments = 6
		StageProps._part(_visual, hoop_lo, dark_metal, Vector3.UP * y_lo).scale.y = 0.65
		var hoop_hi := StageProps._ring(radius * (0.90 if is_core else 0.40), radius * (1.10 if is_core else 0.56))
		hoop_hi.rings = 24
		hoop_hi.ring_segments = 6
		StageProps._part(_visual, hoop_hi, dark_metal, Vector3.UP * y_hi).scale.y = 0.65

		var strap_w: float = radius * 0.125
		var strap_d: float = radius * 0.085
		var crack_d: float = strap_d * 0.5 + 0.012
		var crack_offset := Vector3(0, 0, crack_d)
		for side: float in [-1.0, 1.0]:
			var a := Vector3(side * radius * 0.32, y_lo, rb)
			var b := Vector3(-side * radius * 0.22, y_hi, rt)
			_strap_between(a, b, strap_w, strap_d, trim_metal if side < 0.0 else dark_metal)
			_strap_between(a + crack_offset, b + crack_offset, strap_w * 0.26, 0.018, _accent)

	func _strap_between(a: Vector3, b: Vector3, width: float, depth: float, mat: StandardMaterial3D) -> void:
		var dir := b - a
		var length := dir.length()
		if length < 0.01:
			return
		var y_axis := dir / length
		var ref := Vector3.FORWARD if absf(y_axis.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
		var x_axis := ref.cross(y_axis).normalized()
		var z_axis := x_axis.cross(y_axis).normalized()
		var mesh := StageProps._box(Vector3(width, length, depth))
		_radial_parts(mesh, mat, 4, (a + b) * 0.5, 0.0, Basis(x_axis, y_axis, z_axis))

	func set_domain_dim(b: float) -> void:
		var dim := clampf(b, 0.0, 1.0)
		if not is_finite(dim) or dim == _domain_dim:
			return
		_domain_dim = dim
		if _ground_mat:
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
		_pulse_speed = _pulse_rate(hp / maxf(max_hp, 0.001))
		set_process(hp > 0.0 and (hp < max_hp or _frost or prop_kind == "cooling_core"))
		if hp < max_hp * 0.6:
			var critical := hp < max_hp * 0.3
			var warning := Color("#ff093a") if critical else Color("#ffac16")
			var edge := Color("#ff3451") if critical else Color("#ffe080")
			_mat.albedo_color = Color(warning.darkened(0.48), _mat.albedo_color.a)
			_mat.emission = warning
			_accent.albedo_color = edge
			_accent.emission = edge
		elif prop_kind == "cooling_core":
			_mat.emission = Color(0.95, 0.36, 0.1)
		else:
			if _frost:
				_mat.albedo_color = Color(0.34, 0.89, 0.94, 0.72)
			_mat.emission = Color(0.54, 1.0, 0.98) if _frost else Color(0.34, 0.8, 1.0)
			if _bamboo:
				_mat.emission = Color(0.25, 0.84, 0.44)
			_accent.emission = _accent.albedo_color
		_update_glow()

	func _update_glow() -> void:
		if not _mat:
			return
		var factor := lerpf(1.0, 0.12, _domain_dim)
		var wave := 0.5 + 0.5 * sin(_pulse)
		var damaged := hp < max_hp
		if hp < max_hp * 0.6:
			if hp < max_hp * 0.3:
				_mat.emission_energy_multiplier = lerpf(0.55, 1.65, wave) * factor
				_accent.emission_energy_multiplier = lerpf(0.5, 2.1, wave) * factor
			else:
				# 残血越少，琥珀警示脉冲越明显；脉冲频率由 _pulse_rate 随残血升高。
				var urgency := clampf((max_hp * 0.6 - hp) / maxf(max_hp * 0.3, 0.001), 0.0, 1.0)
				_mat.emission_energy_multiplier = lerpf(0.76, lerpf(0.5, 1.5, wave), urgency) * factor
				_accent.emission_energy_multiplier = lerpf(0.94, lerpf(0.45, 1.9, wave), urgency) * factor
		elif prop_kind == "cooling_core":
			_mat.emission_energy_multiplier = (0.4 + ((0.26 * wave) if damaged else 0.0)) * factor
			_accent.emission = Color(1.0, 0.16, 0.09).lerp(Color(1.0, 0.61, 0.04), wave)
			_accent.emission_energy_multiplier = lerpf(0.15, 0.55, wave) * factor
		else:
			_mat.emission_energy_multiplier = (0.32 + ((0.28 * wave) if damaged else 0.0)) * factor
			var accent_amp := 0.32 if _frost else 0.0
			if damaged:
				accent_amp = maxf(accent_amp, 0.42)
			_accent.emission_energy_multiplier = (0.48 + accent_amp * wave) * factor
		if hp > 0.0 and _shake > RECOIL_TIME - FLASH_TIME:
			_mat.emission_energy_multiplier = minf(2.0, _mat.emission_energy_multiplier + 0.35 * factor)

	# 残血越少，晶核脉冲频率越高：满血 3.2 -> 30% 时 14.0 -> 濒碎 21.0（连续单调，无 smoothstep）
	func _pulse_rate(ratio: float) -> float:
		var r := clampf(ratio, 0.0, 1.0)
		if r < 0.3:
			return lerpf(14.0, 21.0, 1.0 - r / 0.3)
		return lerpf(3.2, 14.0, pow(1.0 - clampf((r - 0.3) / 0.7, 0.0, 1.0), 1.35))

	# ================= 3D 世界空间微型血条（纯节点构建，满血隐藏） =================
	func _bar_material(tint: Color, priority: int) -> StandardMaterial3D:
		var mat := StageProps._material(tint, 0.0, 1.0)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.disable_receive_shadows = true
		mat.render_priority = priority
		return mat

	func _bar_fill_color(ratio: float) -> Color:
		var r := clampf(ratio, 0.0, 1.0)
		# 70% 以上保持青绿，30% 以下转为亮金，中间平滑过渡。
		var heat := 1.0 - clampf((r - 0.3) / 0.45, 0.0, 1.0)
		if prop_kind == "cooling_core":
			return Color(1.0, 0.82, 0.28).lerp(Color(1.0, 0.58, 0.14), heat)
		var cool := Color(0.42, 1.0, 0.58) if _bamboo else Color(0.20, 0.96, 0.82)
		return cool.lerp(Color(1.0, 0.84, 0.30), heat)

	func _set_bar_span(mesh: QuadMesh, node: MeshInstance3D, ratio: float) -> void:
		if mesh == null or not is_instance_valid(node):
			return
		var r := clampf(ratio, 0.002, 1.0)
		node.scale.x = r
		# 广告牌材质在相机空间按 scale.x 缩放；反向补偿网格中心偏移，使残血条始终贴左端缩短。
		mesh.center_offset = Vector3(-_bar_width * (1.0 - r) / (2.0 * r), 0.0, 0.0)

	func _build_health_bar() -> void:
		if is_instance_valid(_bar_root) or not is_inside_tree() or is_queued_for_deletion():
			return
		_bar_width = clampf(prop_radius * 1.55, 1.15, 2.4)
		_bar_height = clampf(prop_radius * 0.135, 0.115, 0.2)
		_bar_root = Node3D.new()
		_bar_root.name = "PropHealthBar"
		_bar_root.position = Vector3(0.0, prop_height + BAR_TOP_OFFSET, 0.0)
		add_child(_bar_root)

		var rim_mesh := QuadMesh.new()
		rim_mesh.size = Vector2(_bar_width + 0.20, _bar_height + 0.16)
		_bar_rim_mat = _bar_material(Color(0.74, 0.82, 0.92, 0.38), 0)
		StageProps._part(_bar_root, rim_mesh, _bar_rim_mat, Vector3.ZERO)

		var trough_mesh := QuadMesh.new()
		trough_mesh.size = Vector2(_bar_width + 0.14, _bar_height + 0.10)
		_bar_trough_mat = _bar_material(Color(0.028, 0.038, 0.062, 0.90), 1)
		StageProps._part(_bar_root, trough_mesh, _bar_trough_mat, Vector3.ZERO)

		_bar_ghost_mesh = QuadMesh.new()
		_bar_ghost_mesh.size = Vector2(_bar_width, _bar_height)
		_bar_ghost_mat = _bar_material(Color(1.0, 1.0, 1.0, 0.95), 2)
		_bar_ghost = StageProps._part(_bar_root, _bar_ghost_mesh, _bar_ghost_mat, Vector3.ZERO)
		_bar_ghost.visible = false

		_bar_fill_mesh = QuadMesh.new()
		_bar_fill_mesh.size = Vector2(_bar_width, _bar_height)
		_bar_fill_mat = _bar_material(_bar_fill_color(1.0), 3)
		_bar_fill = StageProps._part(_bar_root, _bar_fill_mesh, _bar_fill_mat, Vector3.ZERO)
		_set_bar_span(_bar_fill_mesh, _bar_fill, 1.0)
		_bar_fill_mat.albedo_color = Color(_bar_fill_color(1.0), 1.0)
		_bar_root.visible = false

	func _reset_health_bar_state() -> void:
		_ghost_active = false
		_bar_fading = false
		_bar_hold = 0.0
		_bar_fade = 1.0
		_ghost_delay = 0.0
		_ghost_time = 0.0
		_ghost_from = 1.0
		_ghost_to = 1.0
		if is_instance_valid(_bar_root):
			_bar_root.visible = false
		if is_instance_valid(_bar_ghost):
			_bar_ghost.visible = false
		if is_instance_valid(_bar_fill) and _bar_fill_mesh:
			_set_bar_span(_bar_fill_mesh, _bar_fill, 1.0)
		if _bar_fill_mat:
			_bar_fill_mat.albedo_color = Color(_bar_fill_color(1.0), 1.0)
		if _bar_rim_mat:
			_bar_rim_mat.albedo_color = Color(0.74, 0.82, 0.92, 0.38)
		if _bar_trough_mat:
			_bar_trough_mat.albedo_color = Color(0.028, 0.038, 0.062, 0.90)
		if _bar_ghost_mat:
			_bar_ghost_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.95)

	func _destroy_health_bar() -> void:
		_ghost_active = false
		_bar_fading = false
		_bar_hold = 0.0
		_bar_fade = 1.0
		_ghost_delay = 0.0
		_ghost_time = 0.0
		_ghost_from = 1.0
		_ghost_to = 1.0
		_bar_fill = null
		_bar_ghost = null
		_bar_fill_mesh = null
		_bar_ghost_mesh = null
		_bar_rim_mat = null
		_bar_trough_mat = null
		_bar_fill_mat = null
		_bar_ghost_mat = null
		if is_instance_valid(_bar_root):
			_bar_root.visible = false
			# 破碎信号可能同帧重置。立即让出稳定节点名，旧条仍在帧末释放。
			_bar_root.name = "RetiredBar_%d" % _bar_root.get_instance_id()
			_bar_root.queue_free()
		_bar_root = null

	func _show_health_bar_hit(prev_ratio: float, new_ratio: float) -> void:
		if is_broken or new_ratio <= 0.0:
			_destroy_health_bar()
			return
		_build_health_bar()
		if not is_instance_valid(_bar_root):
			return
		_bar_root.visible = true
		_bar_hold = BAR_HOLD_TIME
		_bar_fading = false
		_bar_fade = 1.0
		if is_instance_valid(_bar_fill) and _bar_fill_mesh:
			_set_bar_span(_bar_fill_mesh, _bar_fill, new_ratio)
			_bar_fill_mat.albedo_color = Color(_bar_fill_color(new_ratio), 1.0)
		_ghost_from = clampf(prev_ratio, 0.0, 1.0)
		_ghost_to = clampf(new_ratio, 0.0, 1.0)
		_ghost_delay = GHOST_DELAY_TIME
		_ghost_time = 0.0
		_ghost_active = is_instance_valid(_bar_ghost) and _ghost_from > _ghost_to + 0.0005
		if is_instance_valid(_bar_ghost):
			_bar_ghost.visible = _ghost_active
			if _ghost_active:
				_set_bar_span(_bar_ghost_mesh, _bar_ghost, _ghost_from)
		_apply_health_bar_visuals(true)

	func _apply_health_bar_visuals(on_hit := false) -> void:
		if not is_instance_valid(_bar_root):
			return
		var a := clampf(_bar_fade, 0.0, 1.0)
		if on_hit or _bar_fading:
			_bar_rim_mat.albedo_color = Color(0.74, 0.82, 0.92, 0.38 * a)
			_bar_trough_mat.albedo_color = Color(0.028, 0.038, 0.062, 0.90 * a)
		if _bar_fill_mat:
			var ratio := clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
			var tint := _bar_fill_color(ratio)
			var wave := 0.5 + 0.5 * sin(_pulse)
			var lift := (0.14 * wave) if ratio < 0.6 else (0.04 * wave)
			_bar_fill_mat.albedo_color = Color(tint.lerp(Color.WHITE, lift), a)
		if _ghost_active and (on_hit or _ghost_delay <= 0.0):
			var ga := 0.95 * a
			if _ghost_delay <= 0.0:
				var k := clampf(_ghost_time / GHOST_DRAIN_TIME, 0.0, 1.0)
				ga *= 1.0 - 0.8 * k
			_bar_ghost_mat.albedo_color = Color(1.0, 1.0, 1.0, maxf(0.0, ga))

	func _update_health_bar(delta: float) -> void:
		if not is_instance_valid(_bar_root) or not _bar_root.visible:
			return
		if _bar_hold > 0.0:
			_bar_hold = maxf(0.0, _bar_hold - delta)
			if _bar_hold <= 0.0:
				_bar_fading = true
		elif _bar_fading:
			_bar_fade = maxf(0.0, _bar_fade - delta / BAR_FADE_TIME)
			if _bar_fade <= 0.0:
				_reset_health_bar_state()
				return
		if _ghost_active and is_instance_valid(_bar_ghost):
			if _ghost_delay > 0.0:
				_ghost_delay = maxf(0.0, _ghost_delay - delta)
			else:
				_ghost_time += delta
				var k := clampf(_ghost_time / GHOST_DRAIN_TIME, 0.0, 1.0)
				var eased := k * k * (3.0 - 2.0 * k)
				_set_bar_span(_bar_ghost_mesh, _bar_ghost, lerpf(_ghost_from, _ghost_to, eased))
				if k >= 1.0:
					_ghost_active = false
					_bar_ghost.visible = false
		_apply_health_bar_visuals()

	func _process(delta: float) -> void:
		if is_broken or is_queued_for_deletion() or delta <= 0.0 or not is_finite(delta):
			return
		_pulse += delta * _pulse_speed
		if _shake > 0.0:
			_shake = maxf(0.0, _shake - delta)
			var remaining := _shake / RECOIL_TIME
			_visual.rotation.z = 0.065 * remaining * sin(TAU * (1.0 - remaining))
		_update_glow()
		if _bar_hold > 0.0 or _bar_fading:
			_update_health_bar(delta)

	func _scatter_crystal(parent: Node, origin: Vector3) -> void:
		var shard := StageProps._cylinder(0.0, 0.095, 0.54, 4)
		for i in range(8):
			var angle := TAU * i / 8.0
			var dir := Vector3(sin(angle), 0.0, cos(angle))
			var chip := StageProps._part(parent, shard, _mat if _bamboo and i % 2 else _accent, origin)
			_chips.append(chip)
			chip.rotation = Vector3(0.8, angle, 0.0)
			var tween := chip.create_tween().set_parallel()
			tween.tween_property(chip, "position", chip.position + dir * 1.6 + Vector3.UP * (0.3 + i % 3 * 0.35), EnergyPickup.RELEASE_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tween.tween_property(chip, "scale", Vector3.ZERO, 0.22).set_delay(0.1)
			tween.chain().tween_callback(chip.queue_free)

	func take_prop_damage(dmg: float, _hit_pos: Vector3 = Vector3.ZERO) -> bool:
		if not is_inside_tree() or is_queued_for_deletion() or is_broken or not is_finite(dmg) or dmg <= 0.0:
			return false
		var prev_hp := hp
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
			_destroy_health_bar()
			if _col_shape:
				_col_shape.set_deferred("disabled", true)
			if _visual:
				_visual.visible = false
			_ground_fade = _ground_ring.create_tween()
			_ground_fade.tween_method(_set_ground_opacity, 1.0, 0.0, 0.18)
			_ground_fade.tween_callback(_ground_ring.hide)
			AudioManager.play_prop_break(prop_kind == "cooling_core")
			var parent := get_parent()
			if parent != null and parent.is_inside_tree() and not parent.is_queued_for_deletion():
				var tint := Color(0.95, 0.58, 0.12) if prop_kind == "cooling_core" or _bamboo else Color(0.22, 0.87, 0.95)
				var burst := StageProps.spawn_ring(parent, global_position + Vector3.UP * 0.08, Color(tint, 0.84 * lerpf(1.0, 0.12, _domain_dim)), prop_radius * 0.65, prop_radius + 1.85, 0.26)
				if burst != null:
					_chips.append(burst)
				var orb := EnergyPickup.new()
				_drop = orb
				parent.add_child(orb)
				var origin := position + Vector3.UP * prop_height * 0.4
				var pickup_pos := position + Vector3.UP
				orb.setup(pickup_pos, drop_kind, origin.y - pickup_pos.y)
				orb.set_domain_dim(_domain_dim)
				if _frost or _bamboo:
					_scatter_crystal(parent, origin)
			prop_broken.emit(self, global_position, prop_kind, drop_kind)
			return true
		AudioManager.play_prop_hit(hp / maxf(max_hp, 0.001), prop_kind == "cooling_core")
		_show_health_bar_hit(prev_hp / maxf(max_hp, 0.001), hp / maxf(max_hp, 0.001))
		return false

	func _exit_tree() -> void:
		_clear_break_effects()
		if _ground_fade != null and _ground_fade.is_valid():
			_ground_fade.kill()
		_ground_fade = null


static func make_climb_material(accent: Color) -> StandardMaterial3D:
	var mat := _material(Color(accent.lightened(0.08), 0.78), 0.12, 0.48, 0.56)
	mat.vertex_color_use_as_albedo = true
	mat.disable_receive_shadows = true
	return mat


static func _climb_strip(st: SurfaceTool, face: Basis, center: Vector3, width: float, height: float, opacity: float, rise := 0.0) -> void:
	var c := face * center
	var x := (face.x * width + Vector3.UP * rise) * 0.5
	var y := Vector3.UP * height * 0.5
	st.set_color(Color(1.0, 1.0, 1.0, opacity))
	st.add_vertex(c - x - y)
	st.add_vertex(c - x + y)
	st.add_vertex(c + x + y)
	st.add_vertex(c + x + y)
	st.add_vertex(c + x - y)
	st.add_vertex(c - x - y)


static func climb_lip(theme: String) -> float:
	return 0.23 if theme == "jade" else (0.19 if theme == "marble" else 0.07)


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
	# 灯带贴在各主题挑檐的外侧，避免被玉石或大理石檐口遮住。
	var lip := climb_lip(theme)
	var lip_y := size.y * 0.5 - 0.13
	# 四面导轨、抓点和台沿共用一个静态表面，亮度差写入顶点透明度。
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var count := maxi(2, int(size.y / 0.85))
	for side in range(4):
		var face := Basis(Vector3.UP, side * PI * 0.5)
		st.set_normal(face.z)
		var span := size.x if side % 2 == 0 else size.z
		var wall := (size.z if side % 2 == 0 else size.x) * 0.5
		var ledge := Vector3(0, lip_y, wall + lip + 0.012)
		_climb_strip(st, face, ledge, span * 0.96, 0.16, 0.16)
		_climb_strip(st, face, ledge, span * 0.94, 0.073, 0.78)
		var width := minf(span * 0.52, 2.2)
		for direction in [-1.0, 1.0]:
			var edge: float = direction * (span * 0.5 - (0.32 if theme == "cyber" else 0.085))
			var rail := Vector3(edge, 0, wall + 0.014)
			_climb_strip(st, face, rail, 0.085, size.y * 0.96, 0.15)
			_climb_strip(st, face, rail, 0.035, size.y * 0.94, 0.66)
		for row in range(count):
			var elevation := size.y * ((row + 0.5) / count - 0.5)
			for index in range(-1, 2):
				# 最上一排两翼向上收拢，示意翻越方向。
				var rise := -index * 0.15 if row == count - 1 else 0.0
				var grip := Vector3(index * width * 0.35, elevation - absf(rise) * 0.5, wall + 0.014)
				_climb_strip(st, face, grip, width * 0.28, 0.045, 0.65 if row < count - 1 else 1.0, rise)
	st.index()
	_part(visual_parent, st.commit(), mat, Vector3.ZERO).name = "ClimbRails"
