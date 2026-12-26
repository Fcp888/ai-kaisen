extends RefCounted
class_name StageProps
## 场地交互物件库：上升风柱弹跳台、可破坏能量掩体/爆炸散热核心、掉落能量光球与发光攀岩墙标记

class UpdraftPad extends Area3D:
	signal pad_launched(body: Node3D, pad_pos: Vector3)

	var launch_velocity: float = 16.5
	var pad_radius: float = 1.65
	var pad_color: Color = Color(0.32, 0.88, 1.0)
	var _cooldowns: Dictionary = {}
	var _rings: Array[MeshInstance3D] = []
	var _t: float = 0.0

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

		var base := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = radius; bm.bottom_radius = radius * 1.12; bm.height = 0.14; bm.radial_segments = 32
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = Color(0.08, 0.12, 0.20)
		bmat.emission_enabled = true
		bmat.emission = col
		bmat.emission_energy_multiplier = 0.75
		bmat.metallic = 0.65; bmat.roughness = 0.25
		base.mesh = bm; base.material_override = bmat; base.position.y = 0.05
		add_child(base)

		for i in range(3):
			var r := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = radius * 0.72; tm.outer_radius = radius * 0.84; tm.rings = 32; tm.ring_segments = 6
			var rm := StandardMaterial3D.new()
			rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			rm.albedo_color = Color(col.r, col.g, col.b, 0.68)
			r.mesh = tm; r.material_override = rm
			add_child(r)
			_rings.append(r)
		body_entered.connect(_on_body_entered)

	func _process(delta: float) -> void:
		_t += delta
		for i in range(_rings.size()):
			var phase := fposmod(_t * 1.35 + float(i) / float(_rings.size()), 1.0)
			_rings[i].position.y = 0.25 + phase * 3.1
			var sc := lerpf(0.75, 1.08, phase)
			_rings[i].scale = Vector3(sc, 1.0, sc)
			var mat := _rings[i].material_override as StandardMaterial3D
			if mat:
				mat.albedo_color.a = (1.0 - phase) * 0.72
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
				col = Color(0.26, 0.78, 1.0)

		var cs := CollisionShape3D.new()
		var sp := SphereShape3D.new()
		sp.radius = 1.15
		cs.shape = sp
		add_child(cs)

		_orb = MeshInstance3D.new()
		var om := SphereMesh.new()
		om.radius = 0.42; om.height = 0.84; om.radial_segments = 16; om.rings = 10
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = col
		_orb.mesh = om; _orb.material_override = mat
		add_child(_orb)

		var halo := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.58; tm.outer_radius = 0.66; tm.rings = 24; tm.ring_segments = 6
		var hmat := StandardMaterial3D.new()
		hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		hmat.albedo_color = Color(col.r, col.g, col.b, 0.78)
		halo.mesh = tm; halo.material_override = hmat
		_orb.add_child(halo)
		body_entered.connect(_on_body_entered)

	func _process(delta: float) -> void:
		_age += delta
		if _age >= 22.0:
			queue_free()
			return
		position.y = _base_y + sin(_age * 3.8) * 0.22
		if _orb:
			_orb.rotation.y += delta * 2.2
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
	var _base_color: Color = Color(0.32, 0.78, 1.0)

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

		var is_core := (kind == "cooling_core")
		_base_color = Color(0.95, 0.42, 0.28) if is_core else Color(0.34, 0.80, 1.0)
		_mat = StandardMaterial3D.new()
		_mat.albedo_color = Color(0.14, 0.16, 0.24) if is_core else Color(0.16, 0.22, 0.34)
		_mat.metallic = 0.65; _mat.roughness = 0.30
		_mat.emission_enabled = true
		_mat.emission = _base_color
		_mat.emission_energy_multiplier = 0.65

		var body := MeshInstance3D.new()
		var bm := CylinderMesh.new()
		bm.top_radius = radius * (0.85 if is_core else 0.78)
		bm.bottom_radius = radius
		bm.height = height
		bm.radial_segments = 8 if not is_core else 12
		body.mesh = bm; body.material_override = _mat; body.position.y = height * 0.5
		_visual.add_child(body)

		for i in range(2):
			var band := MeshInstance3D.new()
			var tm := TorusMesh.new()
			tm.inner_radius = radius * 0.86; tm.outer_radius = radius * 1.04; tm.rings = 16; tm.ring_segments = 6
			var bmat := StandardMaterial3D.new()
			bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			bmat.albedo_color = _base_color
			band.mesh = tm; band.material_override = bmat
			band.position.y = height * (0.30 + float(i) * 0.42)
			_visual.add_child(band)

	func _process(delta: float) -> void:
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
		if _mat:
			var frac := hp / maxf(max_hp, 1.0)
			_mat.emission = Color(1.0, 0.22, 0.18) if frac < 0.5 else _base_color
			_mat.emission_energy_multiplier = 0.92 if frac < 0.5 else 0.72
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


static func tag_climbable(body: StaticBody3D, visual_parent: Node3D, size: Vector3, accent: Color) -> void:
	body.add_to_group("climbable")
	# 在平台四周添加低光污染发光符文攀岩导轨，让玩家一眼识别可攀爬立面
	var rail_mat := StandardMaterial3D.new()
	rail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rail_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.72)
	var strip_count := maxi(2, int(size.y / 0.85))
	for side in range(4):
		var is_x := (side < 2)
		var sgn := -1.0 if side % 2 == 0 else 1.0
		var span := size.z if is_x else size.x
		for k in range(strip_count):
			var bar := MeshInstance3D.new()
			var bm := BoxMesh.new()
			var len_s := minf(span * 0.52, 2.2)
			bm.size = Vector3(0.06, 0.07, len_s) if is_x else Vector3(len_s, 0.07, 0.06)
			bar.mesh = bm; bar.material_override = rail_mat
			var y := -size.y * 0.5 + (float(k) + 0.55) * (size.y / float(strip_count))
			bar.position = Vector3(sgn * (size.x * 0.5 + 0.02), y, 0.0) if is_x else Vector3(0.0, y, sgn * (size.z * 0.5 + 0.02))
			visual_parent.add_child(bar)
