extends RefCounted
## 场地交互物的显示状态。节点仍挂在原物件或场地下，辅助类不保存物件本身。

const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const PropBuilders = preload("res://scripts/arena/props/StagePropBuilders.gd")
const PropFx = preload("res://scripts/arena/props/StagePropFx.gd")


## 单个风柱在共享 MultiMesh 里的亮度与起跳脉冲。
class Updraft extends RefCounted:
	var _surge_time: float
	var _surge_left: float = 0.0
	var _wind: MultiMesh = null
	var _wind_index: int = 0
	var _domain_dim: float = 0.0

	func _init(surge_time: float) -> void:
		_surge_time = surge_time

	func add_base(pad: Area3D, radius: float, mesh: Mesh) -> void:
		var base: MeshInstance3D = MeshInstance3D.new()
		base.mesh = mesh
		base.scale = Vector3(radius, 1.0, radius)
		base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pad.add_child(base)

	# 静止台位只上传一次。领域压暗和起跳增亮按实例独立更新。
	func bind_wind(batch: MultiMesh, index: int, pad_transform: Transform3D, pad_color: Color, pad_radius: float) -> void:
		if batch == null or index < 0 or index >= batch.instance_count:
			_wind = null
			return
		_wind = batch
		_wind_index = index
		_wind.set_instance_transform(index, pad_transform)
		_wind.set_instance_color(index, pad_color)
		_update_rings(pad_radius)

	func set_domain_dim(b: float, pad_radius: float) -> void:
		var dim: float = clampf(b, 0.0, 1.0)
		if not is_equal_approx(dim, _domain_dim):
			_domain_dim = dim
			_update_rings(pad_radius)

	func _update_rings(pad_radius: float) -> void:
		if _wind != null and _wind_index < _wind.instance_count:
			var factor: float = lerpf(1.0, 0.12, _domain_dim)
			var boost: float = 0.35 * _surge_left / _surge_time
			_wind.set_instance_custom_data(_wind_index, Color(pad_radius, factor, boost, 0.0))

	func update(delta: float, pad_radius: float) -> bool:
		_surge_left = maxf(0.0, _surge_left - delta)
		_update_rings(pad_radius)
		return _surge_left > 0.0

	func reset(pad_radius: float) -> void:
		_surge_left = 0.0
		_update_rings(pad_radius)

	func clear() -> void:
		_surge_left = 0.0
		_wind = null

	func play_launch(pad: Area3D, pad_radius: float, pad_color: Color) -> void:
		_surge_left = _surge_time
		_update_rings(pad_radius)
		var tint: Color = Color(pad_color, 0.82 * lerpf(1.0, 0.12, _domain_dim)).clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		PropFx.spawn_ring(pad.get_parent() as Node3D, pad.global_position + Vector3.UP * 0.15,
			tint, pad_radius, pad_radius * 1.65, 0.26, Vector3.ZERO, 2.25)


## 晶石的漂浮与淡出只改变可见节点，判定球保持原位。
class Pickup extends RefCounted:
	var _release_time: float
	var _lifetime: float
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

	func _init(release_time: float, lifetime: float) -> void:
		_release_time = release_time
		_lifetime = lifetime

	func _is_low_perf(pickup: Node3D) -> bool:
		if OS.has_feature("mobile"):
			return true
		var node: Node = pickup.get_parent()
		while node != null:
			if node.has_method("_is_low_perf"):
				return bool(node.call("_is_low_perf"))
			node = node.get_parent()
		return false

	func spawn_beam(pickup: Node3D) -> void:
		_low_perf = _is_low_perf(pickup)
		if not _low_perf and pickup.is_inside_tree():
			_loot_beam = VfxLib.spawn_loot_beam(pickup, pickup.global_position, 0.72, _low_perf)

	func build(pickup: Node3D, col: Color, release_offset: float) -> void:
		_release_offset = release_offset
		var vis: Dictionary = PropBuilders.build_pickup_visuals(pickup, col, pickup.position.y, _low_perf)
		_float_root = vis.get("float_root") as Node3D
		_orb = vis.get("orb") as MeshInstance3D
		_shell = vis.get("shell") as StandardMaterial3D
		_core = vis.get("core") as StandardMaterial3D
		_halo = vis.get("halo") as StandardMaterial3D
		_shaft = vis.get("shaft") as StandardMaterial3D
		_pickup_ring = vis.get("pickup_ring") as Node3D
		_pickup_ring_mat = vis.get("pickup_ring_mat") as StandardMaterial3D

	func update(age: float, previous_age: float) -> void:
		if _orb == null:
			return
		if _low_perf and previous_age >= _release_time and floori(previous_age * 30.0) == floori(age * 30.0):
			return
		# 跟碎片从同一点散开，晶石原地展开、轻弹，判定球始终固定。
		var formed: float = smoothstep(0.0, _release_time, age)
		var wave: float = sin(age * TAU / 2.2)
		_float_root.position.y = lerpf(_release_offset, 0.19 * wave, formed) + 0.48 * formed * (1.0 - formed)
		_float_root.rotation.y = age * 1.75 + 0.52 * formed
		_float_root.scale = Vector3.ONE * (0.46 + 0.54 * formed + 0.035 * wave)
		_orb.rotation.x = wave * 0.16
		var fade: float = _dim_factor * formed * clampf((_lifetime - age) / 2.0, 0.0, 1.0)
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

	func play_collect(pickup: Node3D) -> void:
		if pickup.is_inside_tree():
			VfxLib.spawn_pickup_sparkle(pickup.get_parent(), pickup.global_position + Vector3(0.0, 0.6, 0.0), _is_low_perf(pickup))
		if pickup.is_inside_tree() and _halo != null:
			PropFx.spawn_ring(pickup.get_parent() as Node3D, _float_root.global_position,
				Color(_halo.albedo_color, 0.8 * _dim_factor), 0.52, 1.05, 0.22, Vector3.ZERO, 0.85)


## 掩体受击与破碎效果。碎片挂在场地上，重置和退树时需要单独清理。
class Breakable extends RefCounted:
	var visual: Node3D = null
	var material: StandardMaterial3D = null
	var health_bar: PropFx.PropHealthBar = PropFx.PropHealthBar.new()
	var domain_dim: float = 0.0
	var _recoil_time: float
	var _flash_time: float
	var _shake: float = 0.0
	var _accent: StandardMaterial3D = null
	var _pulse: float = 0.0
	var _pulse_speed: float = 3.2
	var _frost: bool = false
	var _bamboo: bool = false
	var _base_color: Color = Color.WHITE
	var _accent_color: Color = Color.WHITE
	var _chips: Array[MeshInstance3D] = []
	var _ground_ring: MeshInstance3D = null
	var _ground_mat: StandardMaterial3D = null
	var _ground_fade: Tween = null
	var _ground_opacity: float = 1.0

	func _init(recoil_time: float, flash_time: float) -> void:
		_recoil_time = recoil_time
		_flash_time = flash_time

	func build(prop: StaticBody3D, radius: float, height: float, kind: String, init_hp: float) -> void:
		visual = Node3D.new()
		prop.add_child(visual)

		var mats: Dictionary = {}
		if kind == "cooling_core":
			mats = PropBuilders.build_core(visual, radius, height)
		else:
			var parent_node: Node = prop.get_parent()
			var arena: Node = parent_node.get_parent() if parent_node != null else null
			_frost = kind == "frost" or (kind == "crystal_pillar" and arena != null and arena.get("current_stage_id") == "frost_citadel")
			_bamboo = kind == "bamboo" or (kind == "crystal_pillar" and arena != null and arena.get("current_stage_id") == "bamboo_valley")
			mats = PropBuilders.build_crystal(visual, radius, height, _frost, _bamboo)
		material = mats.get("mat") as StandardMaterial3D
		_accent = mats.get("accent") as StandardMaterial3D
		PropBuilders.build_breakable_frame(visual, radius, height, kind == "cooling_core", _accent)

		var rim: TorusMesh = PropBuilders.ring(radius * 1.08, radius * 1.13)
		rim.rings = 32
		rim.ring_segments = 5
		var tint: Color = _accent.albedo_color.clamp(Color.TRANSPARENT, Color(0.92, 0.92, 0.92))
		_ground_mat = PropBuilders.material(Color(tint, 0.46), 0.0, 1.0)
		_ground_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		# 独立于受击摇摆和破碎时立即隐藏的主体。
		_ground_ring = PropBuilders.part(prop, rim, _ground_mat, Vector3.UP * 0.04)
		refresh_damage_state(prop, init_hp, init_hp, kind)
		_base_color = material.albedo_color
		_accent_color = _accent.albedo_color

	func clear_chips() -> void:
		for chip: MeshInstance3D in _chips:
			if is_instance_valid(chip) and not chip.is_queued_for_deletion():
				chip.queue_free()
		_chips.clear()

	func stop_fade() -> void:
		if _ground_fade != null and _ground_fade.is_valid():
			_ground_fade.kill()
		_ground_fade = null

	func reset(kind: String) -> void:
		_shake = 0.0
		_pulse = 0.0
		health_bar.reset_state(kind, _bamboo)
		visual.rotation = Vector3.ZERO
		visual.show()
		stop_fade()
		_set_ground_opacity(1.0)
		_ground_ring.show()
		material.albedo_color = _base_color
		_accent.albedo_color = _accent_color

	func set_domain_dim(dim: float, hp: float, max_hp: float, prop_kind: String) -> void:
		domain_dim = dim
		if _ground_mat != null:
			_set_ground_opacity(_ground_opacity)
		_update_glow(hp, max_hp, prop_kind)

	func _set_ground_opacity(value: float) -> void:
		_ground_opacity = value
		_ground_mat.albedo_color.a = 0.46 * value * lerpf(1.0, 0.12, domain_dim)

	# 色阶和频率只随血量改变，满血的普通晶柱与竹晶无需接收空闲帧。
	func refresh_damage_state(prop: StaticBody3D, hp: float, max_hp: float, prop_kind: String) -> void:
		_pulse_speed = PropFx.pulse_rate(hp / maxf(max_hp, 0.001))
		prop.set_process(hp > 0.0 and (hp < max_hp or _frost or prop_kind == "cooling_core"))
		PropFx.apply_damage_colors(hp, max_hp, prop_kind, _frost, _bamboo, material, _accent)
		_update_glow(hp, max_hp, prop_kind)

	func _update_glow(hp: float, max_hp: float, prop_kind: String) -> void:
		PropFx.update_prop_glow(hp, max_hp, prop_kind, _frost, domain_dim, _pulse, _shake,
			_recoil_time, _flash_time, material, _accent)

	func update(delta: float, hp: float, max_hp: float, prop_kind: String) -> void:
		_pulse += delta * _pulse_speed
		if _shake > 0.0:
			_shake = maxf(0.0, _shake - delta)
			var remaining: float = _shake / _recoil_time
			visual.rotation.z = 0.065 * remaining * sin(TAU * (1.0 - remaining))
		_update_glow(hp, max_hp, prop_kind)
		if health_bar.is_active():
			health_bar.update(delta, hp, max_hp, prop_kind, _bamboo, _pulse)

	func recoil() -> void:
		_shake = _recoil_time

	func show_hit(prop: StaticBody3D, prop_radius: float, prop_height: float, prop_kind: String,
			is_broken: bool, prev_hp: float, hp: float, max_hp: float) -> void:
		health_bar.show_hit(prop, prop_radius, prop_height, prop_kind, _bamboo, is_broken,
			prev_hp / maxf(max_hp, 0.001), hp / maxf(max_hp, 0.001), hp, max_hp, _pulse)

	func hide_broken() -> void:
		if visual != null:
			visual.visible = false
		_ground_fade = _ground_ring.create_tween()
		_ground_fade.tween_method(_set_ground_opacity, 1.0, 0.0, 0.18)
		_ground_fade.tween_callback(_ground_ring.hide)

	func spawn_burst(parent: Node3D, pos: Vector3, prop_kind: String, prop_radius: float) -> void:
		var tint: Color = Color(0.95, 0.58, 0.12) if prop_kind == "cooling_core" or _bamboo else Color(0.22, 0.87, 0.95)
		var burst: MeshInstance3D = PropFx.spawn_ring(parent, pos + Vector3.UP * 0.08,
			Color(tint, 0.84 * lerpf(1.0, 0.12, domain_dim)), prop_radius * 0.65, prop_radius + 1.85, 0.26)
		if burst != null:
			_chips.append(burst)

	func scatter(parent: Node3D, origin: Vector3, release_time: float) -> void:
		if _frost or _bamboo:
			PropFx.scatter_crystal(parent, origin, material, _accent, _bamboo, release_time, _chips)
