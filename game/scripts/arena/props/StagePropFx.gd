extends RefCounted
class_name StagePropFx
## 场地交互物件特效与 3D 微型血条模块：扩散光环、晶柱碎片飞散、受击自发光脉冲与世界空间血条。

const Builders = preload("res://scripts/arena/props/StagePropBuilders.gd")


## 短效环挂在场地上，动画随环销毁，不持有弹体或拾取物。
static func spawn_ring(parent: Node3D, pos: Vector3, tint: Color, start: float, finish: float, duration: float, tilt: Vector3 = Vector3.ZERO, rise: float = 0.0, end_tint: Color = Color.TRANSPARENT) -> MeshInstance3D:
	if not is_instance_valid(parent) or not parent.is_inside_tree() or parent.is_queued_for_deletion():
		return null
	if not pos.is_finite() or not tilt.is_finite() or not is_finite(duration) or duration <= 0.0:
		return null
	var mesh: TorusMesh = Builders.ring(0.95, 1.0)
	mesh.rings = 32
	mesh.ring_segments = 5
	var mat: StandardMaterial3D = Builders.material(tint.clamp(Color.TRANSPARENT, Color(0.95, 0.95, 0.95, 0.86)), 0.0, 1.0)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var ring_node: MeshInstance3D = Builders.part(parent, mesh, mat, parent.to_local(pos))
	if not ring_node.is_inside_tree():
		ring_node.free()
		return null
	ring_node.rotation = tilt
	ring_node.scale = Vector3.ONE * start
	var tw: Tween = ring_node.create_tween().set_parallel()
	tw.tween_property(ring_node, "scale", Vector3.ONE * finish, duration).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if rise > 0.0:
		tw.tween_property(ring_node, "position:y", ring_node.position.y + rise, duration)
	if end_tint.a > 0.0:
		tw.tween_property(mat, "albedo_color", Color(end_tint, tint.a * 0.7), duration * 0.55)
		tw.tween_property(mat, "albedo_color:a", 0.0, duration * 0.45).set_delay(duration * 0.55)
	else:
		tw.tween_property(mat, "albedo_color:a", 0.0, duration).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(ring_node.queue_free)
	return ring_node


static func scatter_crystal(parent: Node3D, origin: Vector3, mat: StandardMaterial3D, accent: StandardMaterial3D, bamboo: bool, release_time: float, chips: Array[MeshInstance3D]) -> void:
	var shard: CylinderMesh = Builders.cylinder(0.0, 0.095, 0.54, 4)
	for i: int in range(8):
		var angle: float = TAU * i / 8.0
		var dir: Vector3 = Vector3(sin(angle), 0.0, cos(angle))
		var chip: MeshInstance3D = Builders.part(parent, shard, mat if bamboo and i % 2 else accent, origin)
		chips.append(chip)
		chip.rotation = Vector3(0.8, angle, 0.0)
		var tween: Tween = chip.create_tween().set_parallel()
		tween.tween_property(chip, "position", chip.position + dir * 1.6 + Vector3.UP * (0.3 + i % 3 * 0.35), release_time).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(chip, "scale", Vector3.ZERO, 0.22).set_delay(0.1)
		tween.chain().tween_callback(chip.queue_free)


# 残血越少，晶核脉冲频率越高：满血 3.2 -> 30% 时 14.0 -> 濒碎 21.0（连续单调，无 smoothstep）
static func pulse_rate(ratio: float) -> float:
	var r: float = clampf(ratio, 0.0, 1.0)
	if r < 0.3:
		return lerpf(14.0, 21.0, 1.0 - r / 0.3)
	return lerpf(3.2, 14.0, pow(1.0 - clampf((r - 0.3) / 0.7, 0.0, 1.0), 1.35))


static func apply_damage_colors(hp: float, max_hp: float, prop_kind: String, frost: bool, bamboo: bool, mat: StandardMaterial3D, accent: StandardMaterial3D) -> void:
	if hp < max_hp * 0.6:
		var critical: bool = hp < max_hp * 0.3
		var warning: Color = Color("#ff093a") if critical else Color("#ffac16")
		var edge: Color = Color("#ff3451") if critical else Color("#ffe080")
		mat.albedo_color = Color(warning.darkened(0.48), mat.albedo_color.a)
		mat.emission = warning
		accent.albedo_color = edge
		accent.emission = edge
	elif prop_kind == "cooling_core":
		mat.emission = Color(0.95, 0.36, 0.1)
	else:
		if frost:
			mat.albedo_color = Color(0.34, 0.89, 0.94, 0.72)
		mat.emission = Color(0.54, 1.0, 0.98) if frost else Color(0.34, 0.8, 1.0)
		if bamboo:
			mat.emission = Color(0.25, 0.84, 0.44)
		accent.emission = accent.albedo_color


static func update_prop_glow(hp: float, max_hp: float, prop_kind: String, frost: bool, domain_dim: float, pulse: float, shake: float, recoil_time: float, flash_time: float, mat: StandardMaterial3D, accent: StandardMaterial3D) -> void:
	if mat == null:
		return
	var factor: float = lerpf(1.0, 0.12, domain_dim)
	var wave: float = 0.5 + 0.5 * sin(pulse)
	var damaged: bool = hp < max_hp
	if hp < max_hp * 0.6:
		if hp < max_hp * 0.3:
			mat.emission_energy_multiplier = lerpf(0.55, 1.65, wave) * factor
			accent.emission_energy_multiplier = lerpf(0.5, 2.1, wave) * factor
		else:
			# 残血越少，琥珀警示脉冲越明显；脉冲频率由 pulse_rate 随残血升高。
			var urgency: float = clampf((max_hp * 0.6 - hp) / maxf(max_hp * 0.3, 0.001), 0.0, 1.0)
			mat.emission_energy_multiplier = lerpf(0.76, lerpf(0.5, 1.5, wave), urgency) * factor
			accent.emission_energy_multiplier = lerpf(0.94, lerpf(0.45, 1.9, wave), urgency) * factor
	elif prop_kind == "cooling_core":
		mat.emission_energy_multiplier = (0.4 + ((0.26 * wave) if damaged else 0.0)) * factor
		accent.emission = Color(1.0, 0.16, 0.09).lerp(Color(1.0, 0.61, 0.04), wave)
		accent.emission_energy_multiplier = lerpf(0.15, 0.55, wave) * factor
	else:
		mat.emission_energy_multiplier = (0.32 + ((0.28 * wave) if damaged else 0.0)) * factor
		var accent_amp: float = 0.32 if frost else 0.0
		if damaged:
			accent_amp = maxf(accent_amp, 0.42)
		accent.emission_energy_multiplier = (0.48 + accent_amp * wave) * factor
	if hp > 0.0 and shake > recoil_time - flash_time:
		mat.emission_energy_multiplier = minf(2.0, mat.emission_energy_multiplier + 0.35 * factor)


# ================= 3D 世界空间微型血条（纯节点构建，满血隐藏；不持有宿主强引用） =================
class PropHealthBar extends RefCounted:
	const BAR_TOP_OFFSET: float = 0.45
	const BAR_HOLD_TIME: float = 3.0
	const BAR_FADE_TIME: float = 0.45
	const GHOST_DELAY_TIME: float = 0.07
	const GHOST_DRAIN_TIME: float = 0.30

	var root: Node3D = null
	var fill: MeshInstance3D = null
	var _ghost: MeshInstance3D = null
	var _fill_mesh: QuadMesh = null
	var _ghost_mesh: QuadMesh = null
	var _rim_mat: StandardMaterial3D = null
	var _trough_mat: StandardMaterial3D = null
	var _fill_mat: StandardMaterial3D = null
	var _ghost_mat: StandardMaterial3D = null
	var _width: float = 1.6
	var _height: float = 0.15
	var _hold: float = 0.0
	var _fade: float = 1.0
	var _fading: bool = false
	var _ghost_active: bool = false
	var _ghost_delay: float = 0.0
	var _ghost_time: float = 0.0
	var _ghost_from: float = 1.0
	var _ghost_to: float = 1.0

	func is_active() -> bool:
		return _hold > 0.0 or _fading

	func _bar_material(tint: Color, priority: int) -> StandardMaterial3D:
		var mat: StandardMaterial3D = Builders.material(tint, 0.0, 1.0)
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		mat.billboard_keep_scale = true
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.disable_receive_shadows = true
		mat.render_priority = priority
		return mat

	func _fill_color(ratio: float, prop_kind: String, bamboo: bool) -> Color:
		var r: float = clampf(ratio, 0.0, 1.0)
		# 70% 以上保持青绿，30% 以下转为亮金，中间平滑过渡。
		var heat: float = 1.0 - clampf((r - 0.3) / 0.45, 0.0, 1.0)
		if prop_kind == "cooling_core":
			return Color(1.0, 0.82, 0.28).lerp(Color(1.0, 0.58, 0.14), heat)
		var cool: Color = Color(0.42, 1.0, 0.58) if bamboo else Color(0.20, 0.96, 0.82)
		return cool.lerp(Color(1.0, 0.84, 0.30), heat)

	func _set_span(mesh: QuadMesh, node: MeshInstance3D, ratio: float) -> void:
		if mesh == null or not is_instance_valid(node):
			return
		var r: float = clampf(ratio, 0.002, 1.0)
		node.scale.x = r
		# 广告牌材质在相机空间按 scale.x 缩放；反向补偿网格中心偏移，使残血条始终贴左端缩短。
		mesh.center_offset = Vector3(-_width * (1.0 - r) / (2.0 * r), 0.0, 0.0)

	func _build(owner: Node3D, prop_radius: float, prop_height: float, prop_kind: String, bamboo: bool) -> void:
		if is_instance_valid(root) or not is_instance_valid(owner) or not owner.is_inside_tree() or owner.is_queued_for_deletion():
			return
		_width = clampf(prop_radius * 1.55, 1.15, 2.4)
		_height = clampf(prop_radius * 0.135, 0.115, 0.2)
		root = Node3D.new()
		root.name = "PropHealthBar"
		root.position = Vector3(0.0, prop_height + BAR_TOP_OFFSET, 0.0)
		owner.add_child(root)

		var rim_mesh: QuadMesh = QuadMesh.new()
		rim_mesh.size = Vector2(_width + 0.20, _height + 0.16)
		_rim_mat = _bar_material(Color(0.74, 0.82, 0.92, 0.38), 0)
		Builders.part(root, rim_mesh, _rim_mat, Vector3.ZERO)

		var trough_mesh: QuadMesh = QuadMesh.new()
		trough_mesh.size = Vector2(_width + 0.14, _height + 0.10)
		_trough_mat = _bar_material(Color(0.028, 0.038, 0.062, 0.90), 1)
		Builders.part(root, trough_mesh, _trough_mat, Vector3.ZERO)

		_ghost_mesh = QuadMesh.new()
		_ghost_mesh.size = Vector2(_width, _height)
		_ghost_mat = _bar_material(Color(1.0, 1.0, 1.0, 0.95), 2)
		_ghost = Builders.part(root, _ghost_mesh, _ghost_mat, Vector3.ZERO)
		_ghost.visible = false

		_fill_mesh = QuadMesh.new()
		_fill_mesh.size = Vector2(_width, _height)
		var full_col: Color = _fill_color(1.0, prop_kind, bamboo)
		_fill_mat = _bar_material(full_col, 3)
		fill = Builders.part(root, _fill_mesh, _fill_mat, Vector3.ZERO)
		_set_span(_fill_mesh, fill, 1.0)
		_fill_mat.albedo_color = Color(full_col, 1.0)
		root.visible = false

	func reset_state(prop_kind: String, bamboo: bool) -> void:
		_ghost_active = false
		_fading = false
		_hold = 0.0
		_fade = 1.0
		_ghost_delay = 0.0
		_ghost_time = 0.0
		_ghost_from = 1.0
		_ghost_to = 1.0
		if is_instance_valid(root):
			root.visible = false
		if is_instance_valid(_ghost):
			_ghost.visible = false
		if is_instance_valid(fill) and _fill_mesh != null:
			_set_span(_fill_mesh, fill, 1.0)
		if _fill_mat != null:
			_fill_mat.albedo_color = Color(_fill_color(1.0, prop_kind, bamboo), 1.0)
		if _rim_mat != null:
			_rim_mat.albedo_color = Color(0.74, 0.82, 0.92, 0.38)
		if _trough_mat != null:
			_trough_mat.albedo_color = Color(0.028, 0.038, 0.062, 0.90)
		if _ghost_mat != null:
			_ghost_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.95)

	func destroy() -> void:
		_ghost_active = false
		_fading = false
		_hold = 0.0
		_fade = 1.0
		_ghost_delay = 0.0
		_ghost_time = 0.0
		_ghost_from = 1.0
		_ghost_to = 1.0
		fill = null
		_ghost = null
		_fill_mesh = null
		_ghost_mesh = null
		_rim_mat = null
		_trough_mat = null
		_fill_mat = null
		_ghost_mat = null
		if is_instance_valid(root):
			root.visible = false
			# 破碎信号可能同帧重置。立即让出稳定节点名，旧条仍在帧末释放。
			root.name = "RetiredBar_%d" % root.get_instance_id()
			root.queue_free()
		root = null

	func show_hit(owner: Node3D, prop_radius: float, prop_height: float, prop_kind: String, bamboo: bool, is_broken: bool, prev_ratio: float, new_ratio: float, hp: float, max_hp: float, pulse: float) -> void:
		if is_broken or new_ratio <= 0.0:
			destroy()
			return
		_build(owner, prop_radius, prop_height, prop_kind, bamboo)
		if not is_instance_valid(root):
			return
		root.visible = true
		_hold = BAR_HOLD_TIME
		_fading = false
		_fade = 1.0
		if is_instance_valid(fill) and _fill_mesh != null:
			_set_span(_fill_mesh, fill, new_ratio)
			_fill_mat.albedo_color = Color(_fill_color(new_ratio, prop_kind, bamboo), 1.0)
		_ghost_from = clampf(prev_ratio, 0.0, 1.0)
		_ghost_to = clampf(new_ratio, 0.0, 1.0)
		_ghost_delay = GHOST_DELAY_TIME
		_ghost_time = 0.0
		_ghost_active = is_instance_valid(_ghost) and _ghost_from > _ghost_to + 0.0005
		if is_instance_valid(_ghost):
			_ghost.visible = _ghost_active
			if _ghost_active:
				_set_span(_ghost_mesh, _ghost, _ghost_from)
		_apply_visuals(hp, max_hp, prop_kind, bamboo, pulse, true)

	func _apply_visuals(hp: float, max_hp: float, prop_kind: String, bamboo: bool, pulse: float, on_hit: bool = false) -> void:
		if not is_instance_valid(root):
			return
		var a: float = clampf(_fade, 0.0, 1.0)
		if on_hit or _fading:
			_rim_mat.albedo_color = Color(0.74, 0.82, 0.92, 0.38 * a)
			_trough_mat.albedo_color = Color(0.028, 0.038, 0.062, 0.90 * a)
		if _fill_mat != null:
			var ratio: float = clampf(hp / maxf(max_hp, 0.001), 0.0, 1.0)
			var tint: Color = _fill_color(ratio, prop_kind, bamboo)
			var wave: float = 0.5 + 0.5 * sin(pulse)
			var lift: float = (0.14 * wave) if ratio < 0.6 else (0.04 * wave)
			_fill_mat.albedo_color = Color(tint.lerp(Color.WHITE, lift), a)
		if _ghost_active and (on_hit or _ghost_delay <= 0.0):
			var ga: float = 0.95 * a
			if _ghost_delay <= 0.0:
				var k: float = clampf(_ghost_time / GHOST_DRAIN_TIME, 0.0, 1.0)
				ga *= 1.0 - 0.8 * k
			_ghost_mat.albedo_color = Color(1.0, 1.0, 1.0, maxf(0.0, ga))

	func update(delta: float, hp: float, max_hp: float, prop_kind: String, bamboo: bool, pulse: float) -> void:
		if not is_instance_valid(root) or not root.visible:
			return
		if _hold > 0.0:
			_hold = maxf(0.0, _hold - delta)
			if _hold <= 0.0:
				_fading = true
		elif _fading:
			_fade = maxf(0.0, _fade - delta / BAR_FADE_TIME)
			if _fade <= 0.0:
				reset_state(prop_kind, bamboo)
				return
		if _ghost_active and is_instance_valid(_ghost):
			if _ghost_delay > 0.0:
				_ghost_delay = maxf(0.0, _ghost_delay - delta)
			else:
				_ghost_time += delta
				var k: float = clampf(_ghost_time / GHOST_DRAIN_TIME, 0.0, 1.0)
				var eased: float = k * k * (3.0 - 2.0 * k)
				_set_span(_ghost_mesh, _ghost, lerpf(_ghost_from, _ghost_to, eased))
				if k >= 1.0:
					_ghost_active = false
					_ghost.visible = false
		_apply_visuals(hp, max_hp, prop_kind, bamboo, pulse)
