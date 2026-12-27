extends RefCounted
class_name StageProps
## 场地交互物件库：上升风柱弹跳台、可破坏能量掩体/爆炸散热核心、掉落能量光球与发光攀岩墙标记

static func reset_all_props(root: Node = null) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	for prop in tree.get_nodes_in_group("destructible"):
		if prop is DestructibleProp and (root == null or root.is_ancestor_of(prop)):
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
static func spawn_ring(parent: Node3D, pos: Vector3, tint: Color, start: float, finish: float, duration: float, tilt := Vector3.ZERO, rise := 0.0, end_tint := Color.TRANSPARENT) -> void:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return
	var mesh := _ring(0.95, 1.0)
	mesh.rings = 32
	mesh.ring_segments = 5
	var mat := _material(tint.clamp(Color.TRANSPARENT, Color(0.95, 0.95, 0.95, 0.86)), 0.0, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var ring := _part(parent, mesh, mat, parent.to_local(pos))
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
	var _surge_left := 0.0
	var launch_velocity: float = 16.5
	var pad_radius: float = 1.65
	var pad_color: Color = Color(0.32, 0.88, 1.0)
	var _cooldowns: Dictionary = {}
	var _rings: Array[MeshInstance3D] = []
	var _t := 0.0
	var _wind: Node3D
	var _ribbon_mat: StandardMaterial3D
	var _wisp_mat: StandardMaterial3D
	var _domain_dim := 0.0

	func setup(pos: Vector3, radius: float, vel: float, col: Color) -> void:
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

		var steel := StageProps._material(Color(0.28, 0.34, 0.41), 0.78, 0.32)
		var pit := StageProps._material(Color(0.025, 0.04, 0.065), 0.45, 0.58)
		StageProps._part(self, StageProps._cylinder(radius, radius * 1.09, 0.08, 48), steel, Vector3.UP * 0.035)
		StageProps._part(self, StageProps._ring(radius * 0.86, radius), steel, Vector3.UP * 0.075).scale.y = 0.85 / radius
		StageProps._part(self, StageProps._cylinder(radius * 0.91, radius * 0.91, 0.012, 48), pit, Vector3.UP * 0.077)
		var vane := StageProps._box(Vector3(radius * 1.72, 0.018, radius * 0.07))
		for blade in range(2):
			StageProps._part(self, vane, steel, Vector3.UP * 0.094).rotation.y = PI * 0.25 + blade * PI * 0.5
		StageProps._part(self, StageProps._cylinder(radius * 0.1, radius * 0.14, 0.04, 12), steel, Vector3.UP * 0.11)
		var hoop := StageProps._ring(radius * 0.80, radius * 0.835)
		hoop.rings = 32
		hoop.ring_segments = 5
		var tint := col.clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		for level in range(3):
			var ring_mat := StageProps._material(Color(tint, 0.42), 0.0, 1.0)
			ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_rings.append(StageProps._part(self, hoop, ring_mat, Vector3.ZERO))
		_wind = Node3D.new()
		add_child(_wind)
		var ribbon := QuadMesh.new()
		ribbon.size = Vector2(radius * 0.065, 2.85)
		_ribbon_mat = StageProps._material(Color(col, 0.16), 0.0, 0.6, 0.32)
		_ribbon_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		for index in range(4):
			var angle := index * TAU / 4.0
			var offset := Vector3(0, 1.62, radius * 0.62).rotated(Vector3.UP, angle)
			StageProps._part(_wind, ribbon, _ribbon_mat, offset).rotation = Vector3(0, angle, -0.16)
		var wisps := GPUParticles3D.new()
		wisps.amount = 14
		wisps.lifetime = 1.6
		wisps.local_coords = true
		wisps.position.y = 0.16
		wisps.visibility_aabb = AABB(Vector3(-radius, -0.1, -radius), Vector3(radius * 2, 4, radius * 2))
		var flow := ParticleProcessMaterial.new()
		flow.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		flow.emission_box_extents = Vector3(radius * 0.55, 0.01, radius * 0.55)
		flow.direction = Vector3.UP
		flow.spread = 5.0
		flow.gravity = Vector3.ZERO
		flow.initial_velocity_min = 1.4
		flow.initial_velocity_max = 2.2
		wisps.process_material = flow
		var mote := StageProps._sphere(0.04)
		_wisp_mat = StageProps._material(Color(col, 0.38), 0.0, 0.5, 0.55)
		mote.material = _wisp_mat
		wisps.draw_pass_1 = mote
		wisps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(wisps)
		set_domain_dim(_domain_dim)
		body_entered.connect(_on_body_entered)

	func set_domain_dim(b: float) -> void:
		_domain_dim = clampf(b, 0.0, 1.0)
		if not _ribbon_mat:
			return
		var factor := lerpf(1.0, 0.12, _domain_dim)
		_ribbon_mat.albedo_color.a = 0.16 * factor
		_ribbon_mat.emission_energy_multiplier = 0.32 * factor
		_wisp_mat.albedo_color.a = 0.38 * factor
		_wisp_mat.emission_energy_multiplier = 0.55 * factor
		_update_rings()

	func _update_rings() -> void:
		var factor := lerpf(1.0, 0.12, _domain_dim)
		var boost := 0.35 * _surge_left / SURGE_TIME
		for index in range(_rings.size()):
			var phase := fposmod(_t * 1.35 + float(index) / _rings.size(), 1.0)
			var ring := _rings[index]
			ring.position.y = 0.25 + phase * 3.1
			var width := lerpf(0.75, 1.08, phase)
			ring.scale = Vector3(width, 1.0, width)
			var mat := ring.material_override as StandardMaterial3D
			mat.albedo_color.a = minf(0.92, (1.0 - phase) * 0.42 + boost) * factor

	func _process(delta: float) -> void:
		_t += delta
		_surge_left = maxf(0.0, _surge_left - delta)
		if _wind:
			_wind.rotation.y = _t * 0.85
		_update_rings()
		for k in _cooldowns.keys():
			_cooldowns[k] = float(_cooldowns[k]) - delta
			if float(_cooldowns[k]) <= 0.0:
				_cooldowns.erase(k)

	func _physics_process(_delta: float) -> void:
		if is_queued_for_deletion():
			return
		for body in get_overlapping_bodies():
			try_launch(body)

	func _on_body_entered(body: Node3D) -> void:
		try_launch(body)

	func try_launch(body: Node3D) -> bool:
		if body == null or not is_instance_valid(body):
			return false
		if not (body is CharacterBody3D):
			return false
		var bid := body.get_instance_id()
		if _cooldowns.has(bid):
			return false
		_cooldowns[bid] = 0.60
		var cb := body as CharacterBody3D
		cb.velocity.y = maxf(cb.velocity.y, launch_velocity)
		if cb.get("jumps_left") != null:
			cb.set("jumps_left", 2)
		AudioManager.play("jump_pad", -1.5)
		_surge_left = SURGE_TIME
		_update_rings()
		var tint := Color(pad_color, 0.82 * lerpf(1.0, 0.12, _domain_dim)).clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		StageProps.spawn_ring(get_parent(), global_position + Vector3.UP * 0.15, tint, pad_radius, pad_radius * 1.65, 0.26, Vector3.ZERO, 2.25)
		pad_launched.emit(body, global_position)
		return true


class EnergyPickup extends Area3D:
	signal collected(body: Node3D, kind: String, amount: float)

	var kind: String = "mp"
	var amount: float = 45.0
	var _age: float = 0.0
	var _orb: MeshInstance3D = null
	var _float_root: Node3D
	var _shell: StandardMaterial3D
	var _core: StandardMaterial3D
	var _halo: StandardMaterial3D
	var _shaft: StandardMaterial3D
	var _pickup_ring: Node3D = null
	var _pickup_ring_mat: StandardMaterial3D = null
	var _dim_factor := 1.0
	var _arena: Node

	func setup(pos: Vector3, pickup_kind: String) -> void:
		kind = pickup_kind
		position = Vector3(pos.x, maxf(0.95, pos.y), pos.z)
		var root := get_parent()
		if root and root.get_parent() and "_domain_blend" in root.get_parent():
			_arena = root.get_parent()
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
		StageProps._part(_float_root, StageProps._sphere(0.16), _core, Vector3.ZERO)
		# 顶部下指浮标菱锥，与主体同步上下浮动，强化“悬浮可拾取”提示
		StageProps._part(_float_root, StageProps._cylinder(0.14, 0.0, 0.28, 4), _core, Vector3.UP * 0.80)
		_halo = StageProps._material(Color(col, 0.62), 0.1, 0.22, 0.85)
		var orbit := StageProps._ring(0.58, 0.6)
		for direction in [-1.0, 1.0]:
			StageProps._part(_float_root, orbit, _halo, Vector3.ZERO).rotation = Vector3(0.52 * direction, 0, 0.29)
		_shaft = StageProps._material(Color(col, 0.24), 0.0, 0.6, 0.8)
		_shaft.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		StageProps._part(self, StageProps._cylinder(0.03, 0.21, 3.6, 8), _shaft, Vector3.UP * 1.02)
		# 脚下同色呼吸拾取光环（贴地 y=0.05，透明淡出，跟随领域压暗）
		var ground_local_y: float = maxf(0.05 - position.y, -0.98)
		_pickup_ring = Node3D.new()
		_pickup_ring.name = "PickupHalo"
		_pickup_ring.position = Vector3(0.0, ground_local_y, 0.0)
		add_child(_pickup_ring)
		var ring_col := Color(minf(col.r, 0.88), minf(col.g, 0.88), minf(col.b, 0.88), 0.42)
		_pickup_ring_mat = StageProps._material(ring_col, 0.0, 1.0, 0.0)
		_pickup_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_pickup_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_pickup_ring_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		var outer_band := StageProps._ring(0.56, 0.86)
		outer_band.rings = 40
		outer_band.ring_segments = 6
		StageProps._part(_pickup_ring, outer_band, _pickup_ring_mat, Vector3.ZERO).scale = Vector3(1.0, 0.28, 1.0)
		var inner_band := StageProps._ring(0.45, 0.50)
		inner_band.rings = 36
		inner_band.ring_segments = 4
		StageProps._part(_pickup_ring, inner_band, _pickup_ring_mat, Vector3.ZERO).scale = Vector3(1.0, 0.42, 1.0)
		set_domain_dim(float(_arena.get("_domain_blend")) if _arena else 0.0)
		body_entered.connect(_on_body_entered)

	func _process(delta: float) -> void:
		_age += delta
		if _age >= 22.0:
			queue_free()
			return
		if not _orb:
			return
		_float_root.position.y = sin(_age * 4.4) * 0.21 + sin(_age * 8.8) * 0.03
		_float_root.rotation.y = _age * 2.2
		_orb.rotation.x = sin(_age * 1.9) * 0.35
		# ArenaBuilder 只向初始物件广播领域变化，掉落物需跟随当前混合值。
		if _arena:
			var blend := float(_arena.get("_domain_blend"))
			if not is_equal_approx(_dim_factor, lerpf(1.0, 0.12, blend)):
				set_domain_dim(blend)
		_update_shaft()
		_update_halo()

	func set_domain_dim(b: float) -> void:
		_dim_factor = lerpf(1.0, 0.12, clampf(b, 0.0, 1.0))
		if not _shaft:
			return
		_shell.emission_energy_multiplier = 1.05 * _dim_factor
		_core.emission_energy_multiplier = 1.65 * _dim_factor
		_halo.emission_energy_multiplier = 0.95 * _dim_factor
		_halo.albedo_color.a = 0.62 * _dim_factor
		_update_shaft()
		_update_halo()

	func _life_fade() -> float:
		return clampf((22.0 - _age) / 2.0, 0.0, 1.0)

	func _update_shaft() -> void:
		if not _shaft:
			return
		var fade := _dim_factor * _life_fade()
		_shaft.albedo_color.a = (0.22 + 0.06 * sin(_age * 5.2)) * fade
		_shaft.emission_energy_multiplier = 0.85 * fade

	func _update_halo() -> void:
		if not _pickup_ring_mat or not _pickup_ring:
			return
		var breath := 0.5 + 0.5 * sin(_age * 2.4)
		_pickup_ring_mat.albedo_color.a = (0.24 + 0.28 * breath) * _dim_factor * _life_fade()
		var s := 0.94 + 0.12 * breath
		_pickup_ring.scale = Vector3(s, 1.0, s)

	func _physics_process(_delta: float) -> void:
		if is_queued_for_deletion():
			return
		for body in get_overlapping_bodies():
			if try_collect(body):
				return

	func _on_body_entered(body: Node3D) -> void:
		try_collect(body)

	func try_collect(body: Node3D) -> bool:
		if is_queued_for_deletion() or not is_instance_valid(body) or not (body is CharacterBody3D):
			return false
		if body.get("is_dead") == true:
			return false
		if body.has_method("collect_pickup"):
			body.call("collect_pickup", kind, amount)
		else:
			match kind:
				"hp":
					if body.get("hp") != null and body.get("max_hp") != null:
						body.set("hp", minf(float(body.get("max_hp")), float(body.get("hp")) + amount))
				"ult":
					if body.get("ult") != null and body.get("max_ult") != null:
						body.set("ult", minf(float(body.get("max_ult")), float(body.get("ult")) + amount))
				_:
					if body.get("mp") != null and body.get("max_mp") != null:
						body.set("mp", minf(float(body.get("max_mp")), float(body.get("mp")) + amount))
		if is_inside_tree() and _halo:
			StageProps.spawn_ring(get_parent(), _float_root.global_position, Color(_halo.albedo_color, 0.8 * _dim_factor), 0.52, 1.05, 0.22, Vector3.ZERO, 0.85)
		if DisplayServer.get_name() != "headless" and is_instance_valid(AudioManager):
			AudioManager.play_pickup(kind)
		collected.emit(body, kind, amount)
		queue_free()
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
	var _accent: StandardMaterial3D
	var _domain_dim := 0.0
	var _pulse := 0.0
	var _frost := false
	var _bamboo := false
	var _base_color: Color
	var _accent_color: Color
	var _drop: EnergyPickup
	var _ground_ring: MeshInstance3D
	var _ground_mat: StandardMaterial3D
	var _ground_fade: Tween
	var _ground_opacity := 1.0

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
		_update_glow()
		_base_color = _mat.albedo_color
		_accent_color = _accent.albedo_color

	func reset_prop() -> void:
		if is_instance_valid(_drop):
			_drop.queue_free()
			_drop = null
		hp = max_hp
		is_broken = false
		_shake = 0.0
		_pulse = 0.0
		position = _base_pos
		_visual.rotation = Vector3.ZERO
		_visual.show()
		if _ground_fade and _ground_fade.is_valid():
			_ground_fade.kill()
		_ground_opacity = 1.0
		_ground_ring.show()
		_mat.albedo_color = _base_color
		_accent.albedo_color = _accent_color
		_update_glow()
		_col_shape.set_deferred("disabled", false)
		set_process(true)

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

	func _build_core(radius: float, height: float) -> void:
		var armor := StageProps._material(Color(0.09, 0.11, 0.15), 0.78, 0.38)
		var steel := StageProps._material(Color(0.43, 0.49, 0.55), 0.88, 0.42)
		var amber := StageProps._material(Color(1.0, 0.65, 0.06), 0.32, 0.38)
		StageProps._part(_visual, StageProps._cylinder(radius * 0.88, radius, height * 0.19, 8), armor, Vector3.UP * height * 0.095)
		var stripe := StageProps._box(Vector3(radius * 0.238, height * 0.078, radius * 0.1))
		for index in range(24):
			var angle := index * TAU / 24.0
			var offset := Vector3(0, height * 0.14, radius * 0.905).rotated(Vector3.UP, angle)
			StageProps._part(_visual, stripe, amber if index % 2 else armor, offset).rotation.y = angle
		_mat = StageProps._material(Color(0.15, 0.055, 0.045), 0.42, 0.21, 0.42)
		var plasma := StageProps._cylinder(radius * 0.68, radius * 0.68, height * 0.68, 24)
		StageProps._part(_visual, plasma, _mat, Vector3.UP * height * 0.52)
		var rib := StageProps._box(Vector3(radius * 0.19, height * 0.68, radius * 0.21))
		for index in range(4):
			var angle := index * TAU / 4.0 + PI / 4.0
			var offset := Vector3(0, height * 0.52, radius * 0.79).rotated(Vector3.UP, angle)
			StageProps._part(_visual, rib, steel, offset).rotation.y = angle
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
		for i in range(8):
			var ang := TAU * float(i) / 8.0 + PI / 8.0
			var base_pos := Vector3(0, 0.075, radius * 1.21).rotated(Vector3.UP, ang)
			StageProps._part(_visual, cleat_mesh, trim_metal, base_pos).rotation.y = ang
			StageProps._part(_visual, stud_mesh, warn_mat, Vector3(0, 0.148, radius * 1.21).rotated(Vector3.UP, ang)).rotation.y = ang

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
		for side in range(4):
			var holder := Node3D.new()
			holder.rotation.y = side * TAU / 4.0
			_visual.add_child(holder)
			var a1 := Vector3(-radius * 0.32, y_lo, rb)
			var b1 := Vector3(radius * 0.22, y_hi, rt)
			var a2 := Vector3(radius * 0.32, y_lo, rb)
			var b2 := Vector3(-radius * 0.22, y_hi, rt)
			_strap_between(holder, a1, b1, strap_w, strap_d, trim_metal)
			_strap_between(holder, a2, b2, strap_w, strap_d, dark_metal)
			_strap_between(holder, a1 + crack_offset, b1 + crack_offset, strap_w * 0.26, 0.018, _accent)
			_strap_between(holder, a2 + crack_offset, b2 + crack_offset, strap_w * 0.26, 0.018, _accent)

	func _strap_between(parent: Node3D, a: Vector3, b: Vector3, width: float, depth: float, mat: Material) -> void:
		var dir := b - a
		var length := dir.length()
		if length < 0.01:
			return
		var y_axis := dir / length
		var ref := Vector3.FORWARD if absf(y_axis.dot(Vector3.FORWARD)) < 0.95 else Vector3.RIGHT
		var x_axis := ref.cross(y_axis).normalized()
		var z_axis := x_axis.cross(y_axis).normalized()
		var part := MeshInstance3D.new()
		part.mesh = StageProps._box(Vector3(width, length, depth))
		part.material_override = mat
		if mat is StandardMaterial3D and (mat as StandardMaterial3D).transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(part)
		part.basis = Basis(x_axis, y_axis, z_axis)
		part.position = (a + b) * 0.5

	func set_domain_dim(b: float) -> void:
		_domain_dim = clampf(b, 0.0, 1.0)
		_update_glow()

	func _set_ground_opacity(value: float) -> void:
		_ground_opacity = value
		_ground_mat.albedo_color.a = 0.46 * value * lerpf(1.0, 0.12, _domain_dim)

	func _update_glow() -> void:
		if not _mat:
			return
		_set_ground_opacity(_ground_opacity)
		var factor := lerpf(1.0, 0.12, _domain_dim)
		var wave := 0.5 + 0.5 * sin(_pulse)
		if hp < max_hp * 0.6:
			var critical := hp < max_hp * 0.3
			var warning := Color("#ff093a") if critical else Color("#ffac16")
			var edge := Color("#ff3451") if critical else Color("#ffe080")
			_mat.albedo_color = Color(warning.darkened(0.48), _mat.albedo_color.a)
			_mat.emission = warning
			_mat.emission_energy_multiplier = (lerpf(0.55, 1.65, wave) if critical else 0.76) * factor
			_accent.albedo_color = edge
			_accent.emission = edge
			_accent.emission_energy_multiplier = (lerpf(0.5, 2.1, wave) if critical else 0.94) * factor
		elif prop_kind == "cooling_core":
			_mat.emission = Color(0.95, 0.36, 0.1)
			_mat.emission_energy_multiplier = 0.4 * factor
			_accent.emission = Color(1.0, 0.16, 0.09).lerp(Color(1.0, 0.61, 0.04), wave)
			_accent.emission_energy_multiplier = lerpf(0.15, 0.55, wave) * factor
		else:
			if _frost:
				_mat.albedo_color = Color(0.34, 0.89, 0.94, 0.72)
			_mat.emission = Color(0.54, 1.0, 0.98) if _frost else Color(0.34, 0.8, 1.0)
			if _bamboo:
				_mat.emission = Color(0.25, 0.84, 0.44)
			_mat.emission_energy_multiplier = 0.32 * factor
			_accent.emission = _accent.albedo_color
			_accent.emission_energy_multiplier = (0.48 + (0.32 * wave if _frost else 0.0)) * factor
		if hp > 0.0 and _shake > RECOIL_TIME - FLASH_TIME:
			_mat.emission_energy_multiplier = minf(2.0, _mat.emission_energy_multiplier + 0.35 * factor)

	func _process(delta: float) -> void:
		var critical := hp < max_hp * 0.3
		if critical or (hp >= max_hp * 0.6 and (_frost or prop_kind == "cooling_core")):
			_pulse += delta * (14.0 if critical else 3.2)
			_update_glow()
		if _shake > 0.0:
			var flashing := _shake > RECOIL_TIME - FLASH_TIME
			_shake = maxf(0.0, _shake - delta)
			if flashing and _shake <= RECOIL_TIME - FLASH_TIME:
				_update_glow()
			var remaining := _shake / RECOIL_TIME
			_visual.rotation.z = 0.065 * remaining * sin(TAU * (1.0 - remaining))

	func _scatter_crystal(parent: Node) -> void:
		var shard := StageProps._cylinder(0.0, 0.095, 0.54, 4)
		for i in range(8):
			var angle := TAU * i / 8.0
			var dir := Vector3(sin(angle), 0.0, cos(angle))
			var chip := StageProps._part(parent, shard, _mat if _bamboo and i % 2 else _accent, position + Vector3.UP * prop_height * 0.4)
			chip.rotation = Vector3(0.8, angle, 0.0)
			var tween := chip.create_tween().set_parallel()
			tween.tween_property(chip, "position", chip.position + dir * 1.6 + Vector3.UP * (0.3 + i % 3 * 0.35), 0.32).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
			tween.tween_property(chip, "scale", Vector3.ZERO, 0.22).set_delay(0.1)
			tween.chain().tween_callback(chip.queue_free)

	func take_prop_damage(dmg: float, _hit_pos: Vector3 = Vector3.ZERO) -> bool:
		if is_broken or dmg <= 0.0:
			return false
		hp = maxf(0.0, hp - dmg)
		_shake = RECOIL_TIME
		_update_glow()
		if hp <= 0.0:
			is_broken = true
			if _col_shape:
				_col_shape.set_deferred("disabled", true)
			if _visual:
				_visual.visible = false
			_ground_fade = _ground_ring.create_tween()
			_ground_fade.tween_method(_set_ground_opacity, 1.0, 0.0, 0.18)
			_ground_fade.tween_callback(_ground_ring.hide)
			AudioManager.play("pillar_break", -1.0)
			var parent := get_parent()
			if parent != null and parent.is_inside_tree() and not parent.is_queued_for_deletion():
				var tint := Color(0.95, 0.58, 0.12) if prop_kind == "cooling_core" or _bamboo else Color(0.22, 0.87, 0.95)
				StageProps.spawn_ring(parent, global_position + Vector3.UP * 0.08, Color(tint, 0.84 * lerpf(1.0, 0.12, _domain_dim)), prop_radius * 0.65, prop_radius + 1.85, 0.26)
				var orb := EnergyPickup.new()
				_drop = orb
				parent.add_child(orb)
				orb.setup(position + Vector3.UP, drop_kind)
				orb.set_domain_dim(_domain_dim)
				if _frost or _bamboo:
					_scatter_crystal(parent)
			set_process(false)
			prop_broken.emit(self, global_position, prop_kind, drop_kind)
			return true
		return false


static func tag_climbable(body: StaticBody3D, visual_parent: Node3D, size: Vector3, accent: Color) -> Array[StandardMaterial3D]:
	body.add_to_group("climbable")
	var rail_mat := _material(Color(accent, 0.58), 0.45, 0.38, 0.28)
	var rung_mat := _material(Color(accent, 0.58), 0.18, 0.34, 0.42)
	var backing := _material(Color(0.06, 0.09, 0.13), 0.78, 0.4)
	var count := maxi(2, int(size.y / 0.85))
	var grip := _box(Vector3(0.035, size.y * 0.94, 0.012))
	var spine := _box(Vector3(0.085, size.y * 0.96, 0.009))
	for side in range(4):
		var face := Node3D.new()
		var span := size.x if side % 2 == 0 else size.z
		var depth := size.z if side % 2 == 0 else size.x
		face.rotation.y = side * PI * 0.5
		face.position = face.basis.z * depth * 0.5
		visual_parent.add_child(face)
		var width := minf(span * 0.52, 2.2)
		var segment := _box(Vector3(width * 0.28, 0.045, 0.012))
		for direction in [-1.0, 1.0]:
			var edge: float = direction * (span * 0.5 - minf(0.085, span * 0.12))
			_part(face, spine, backing, Vector3(edge, 0, 0.002))
			_part(face, grip, rail_mat, Vector3(edge, 0, 0.008))
		for row in range(count):
			var elevation := size.y * ((row + 0.5) / count - 0.5)
			for index in range(-1, 2):
				_part(face, segment, rung_mat, Vector3(index * width * 0.35, elevation, 0.008))
	return [rail_mat, rung_mat]
