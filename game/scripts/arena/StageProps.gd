extends RefCounted
class_name StageProps
## 场地交互物件库：上升风柱弹跳台、可破坏能量掩体/爆炸散热核心、掉落能量光球与发光攀岩墙标记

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

static func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 12
	mesh.rings = 6
	return mesh

class UpdraftPad extends Area3D:
	signal pad_launched(body: Node3D, pad_pos: Vector3)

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
		collision_mask = 1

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
		for level in range(3):
			var ring_mat := StageProps._material(Color(col, 0.42), 0.0, 0.42, 0.5)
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
		for index in range(_rings.size()):
			var phase := fposmod(_t * 1.35 + float(index) / _rings.size(), 1.0)
			var ring := _rings[index]
			ring.position.y = 0.25 + phase * 3.1
			var width := lerpf(0.75, 1.08, phase)
			ring.scale = Vector3(width, 1.0, width)
			var mat := ring.material_override as StandardMaterial3D
			mat.albedo_color.a = (1.0 - phase) * 0.42 * factor
			mat.emission_energy_multiplier = 0.5 * factor

	func _process(delta: float) -> void:
		_t += delta
		if _wind:
			_wind.rotation.y = _t * 0.85
		_update_rings()
		for k in _cooldowns.keys():
			_cooldowns[k] = float(_cooldowns[k]) - delta
			if float(_cooldowns[k]) <= 0.0:
				_cooldowns.erase(k)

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
		pad_launched.emit(body, global_position)
		return true


class EnergyPickup extends Area3D:
	signal collected(body: Node3D, kind: String, amount: float)

	var kind: String = "mp"
	var amount: float = 45.0
	var _age: float = 0.0
	var _orb: MeshInstance3D = null
	var _base_y: float = 1.0

	func setup(pos: Vector3, pickup_kind: String) -> void:
		kind = pickup_kind
		position = Vector3(pos.x, maxf(0.95, pos.y), pos.z)
		_base_y = position.y
		add_to_group("pickup")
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
		_orb = StageProps._part(self, gem, StageProps._material(Color(col, 0.68), 0.35, 0.14, 0.4), Vector3.ZERO)
		_orb.scale.y = 1.35
		var core := StageProps._material(col.lightened(0.65), 0.0, 0.2, 0.55)
		StageProps._part(self, StageProps._sphere(0.12), core, Vector3.ZERO)
		var halo := StageProps._material(Color(col, 0.62), 0.1, 0.22, 0.55)
		var orbit := StageProps._ring(0.58, 0.6)
		for direction in [-1.0, 1.0]:
			StageProps._part(self, orbit, halo, Vector3.ZERO).rotation = Vector3(0.52 * direction, 0, 0.29)
		body_entered.connect(_on_body_entered)

	func _process(delta: float) -> void:
		_age += delta
		if _age >= 22.0:
			queue_free()
			return
		position.y = _base_y + sin(_age * 3.8) * 0.22
		if _orb:
			rotation.y += delta * 2.2
			_orb.rotation.x = sin(_age * 1.9) * 0.35

	func _on_body_entered(body: Node3D) -> void:
		try_collect(body)

	func try_collect(body: Node3D) -> bool:
		if body == null or not is_instance_valid(body) or not (body is CharacterBody3D):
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
		AudioManager.play("pickup_orb", -1.5)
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
	var _shake: float = 0.0
	var _base_pos: Vector3 = Vector3.ZERO
	var _col_shape: CollisionShape3D = null
	var _accent: StandardMaterial3D
	var _domain_dim := 0.0
	var _pulse := 0.0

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
			_build_crystal(radius, height)
		_update_glow()

	func _build_crystal(radius: float, height: float) -> void:
		var stone := StageProps._material(Color(0.09, 0.12, 0.18), 0.18, 0.72)
		StageProps._part(_visual, StageProps._cylinder(radius * 0.81, radius, height * 0.16, 8), stone, Vector3.UP * height * 0.08)
		StageProps._part(_visual, StageProps._cylinder(radius * 0.86, radius * 0.86, height * 0.04, 8), stone, Vector3.UP * height * 0.17)
		_mat = StageProps._material(Color(0.15, 0.55, 0.85, 0.63), 0.25, 0.18, 0.32)
		_accent = StageProps._material(Color(0.55, 0.94, 1.0), 0.25, 0.18, 0.48)
		var spire := StageProps._cylinder(radius * 0.22, radius * 0.62, height * 0.83, 6)
		StageProps._part(_visual, spire, _mat, Vector3.UP * height * 0.585)
		var prism := StageProps._cylinder(radius * 0.05, radius * 0.24, height * 0.73, 5)
		StageProps._part(_visual, prism, _accent, Vector3.UP * height * 0.55)
		for index in range(3):
			var angle := index * TAU / 3.0
			var length := height * (0.32 + index * 0.075)
			var shard := StageProps._cylinder(radius * 0.035, radius * 0.22, length, 5)
			var center := Vector3(0, height * 0.15 + length * 0.5, radius * 0.67).rotated(Vector3.UP, angle)
			StageProps._part(_visual, shard, _mat, center).rotation = Vector3(atan2(radius * 0.46, length), angle, 0)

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

	func set_domain_dim(b: float) -> void:
		_domain_dim = clampf(b, 0.0, 1.0)
		_update_glow()

	func _update_glow() -> void:
		if not _mat:
			return
		var factor := lerpf(1.0, 0.12, _domain_dim)
		var critical := hp < max_hp * 0.5
		var wave := 0.5 + 0.5 * sin(_pulse)
		var coral := Color(1.0, 0.16, 0.09)
		if prop_kind == "cooling_core":
			_mat.emission = coral if critical else Color(0.95, 0.36, 0.1)
			_mat.emission_energy_multiplier = (0.52 if critical else 0.4) * factor
			_accent.emission = coral.lerp(Color(1.0, 0.61, 0.04), wave)
			_accent.emission_energy_multiplier = lerpf(0.15, 0.55, wave) * factor
		else:
			var flash := maxf(_shake / 0.35, 0.55 + 0.45 * wave) if critical else 0.0
			_mat.albedo_color = Color(0.15, 0.55, 0.85, 0.63).lerp(Color(coral, 0.63), flash)
			_mat.emission = Color(0.34, 0.8, 1.0).lerp(coral, flash)
			_mat.emission_energy_multiplier = lerpf(0.32, 0.48, flash) * factor
			_accent.emission = Color(0.55, 0.94, 1.0).lerp(coral, flash)
			_accent.emission_energy_multiplier = 0.48 * factor

	func _process(delta: float) -> void:
		_pulse += delta * (10.0 if hp < max_hp * 0.5 else 3.2)
		if prop_kind == "cooling_core" or hp < max_hp * 0.5:
			_update_glow()
		if _shake > 0.0:
			_shake = maxf(0.0, _shake - delta * 2.8)
			_visual.position = Vector3(randf_range(-1, 1), 0.0, randf_range(-1, 1)) * _shake * 0.16
		elif _visual != null:
			_visual.position = Vector3.ZERO

	func take_prop_damage(dmg: float, _hit_pos: Vector3 = Vector3.ZERO) -> bool:
		if is_broken or dmg <= 0.0:
			return false
		hp = maxf(0.0, hp - dmg)
		_shake = 0.35
		_update_glow()
		if hp <= 0.0:
			is_broken = true
			if _col_shape:
				_col_shape.set_deferred("disabled", true)
			if _visual:
				_visual.visible = false
			AudioManager.play("pillar_break", -1.0)
			var parent := get_parent()
			if parent != null:
				var orb := EnergyPickup.new()
				parent.add_child(orb)
				orb.setup(global_position + Vector3(0, 1.0, 0), drop_kind)
			prop_broken.emit(self, global_position, prop_kind, drop_kind)
			queue_free()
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
