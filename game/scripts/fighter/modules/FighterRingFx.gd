extends RefCounted
## 角色脚底状态环（连击光环、低血警告与贴墙滑落收束/缘光呼吸反馈）。

const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

const RING_SHADER: Shader = preload("res://shaders/fighter_ring.gdshader")

const WALL_FADE_OUT_SPEED: float = 12.0
const WALL_FADE_IN_SPEED: float = 9.0
const WALL_MIN_SCALE: float = 0.28
const WALL_VIS_EPSILON: float = 0.02
const WALL_RIM_NODE_NAME: String = "WallSlideRim"
const SOFT_RING_NODE_NAME: String = "SoftFootRing"
const SOFT_RING_SIZE: float = 2.08
const SOFT_RING_ALPHA_SCALE: float = 0.72


static func _retire(layer: Variant) -> void:
	if is_instance_valid(layer) and not layer.is_queued_for_deletion():
		layer.hide()
		layer.queue_free()


static func cleanup_orphan(fighter: FighterController) -> void:
	var orphan: Node = fighter.get_node_or_null(WALL_RIM_NODE_NAME)
	if is_instance_valid(orphan):
		_retire(orphan)


static func _ensure_soft_ring(ring: Variant) -> MeshInstance3D:
	if not is_instance_valid(ring) or ring.is_queued_for_deletion():
		return null
	var ring_mesh_node: MeshInstance3D = ring as MeshInstance3D
	if ring_mesh_node != null and ring_mesh_node.mesh != null:
		ring_mesh_node.mesh = null
	var existing: MeshInstance3D = ring.get_node_or_null(SOFT_RING_NODE_NAME) as MeshInstance3D
	if is_instance_valid(existing) and not existing.is_queued_for_deletion():
		return existing
	var soft: MeshInstance3D = MeshInstance3D.new()
	soft.name = SOFT_RING_NODE_NAME
	var quad: PlaneMesh = PlaneMesh.new()
	quad.size = Vector2(SOFT_RING_SIZE, SOFT_RING_SIZE)
	soft.mesh = quad
	soft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	soft.position = Vector3(0.0, -0.025, 0.0)
	var smat: ShaderMaterial = ShaderMaterial.new()
	smat.shader = RING_SHADER
	smat.set_shader_parameter(&"u_mode", 0.0)
	soft.material_override = smat
	ring.add_child(soft)
	return soft


static func _sync_soft_ring(ring: Variant, tint: Color) -> void:
	var soft: MeshInstance3D = _ensure_soft_ring(ring)
	if not is_instance_valid(soft):
		return
	var smat: ShaderMaterial = soft.material_override as ShaderMaterial
	if smat == null:
		return
	var glow: float = float(ring.combo_glow)
	var pulse: float = 0.5 - 0.5 * cos(float(ring.phase) * TAU * 1.8) if (bool(ring.warning) or glow > 0.0) else 0.0
	smat.set_shader_parameter(&"u_color", tint)
	smat.set_shader_parameter(&"u_alpha", clampf(tint.a, 0.0, 1.0) * SOFT_RING_ALPHA_SCALE)
	smat.set_shader_parameter(&"u_glow", glow)
	smat.set_shader_parameter(&"u_pulse", pulse)


static func reset_ring(fighter: FighterController, ring: Variant) -> void:
	if is_instance_valid(ring):
		ring.wall_fade = 0.0
		ring.wall_phase = 0.0
		ring.visible = true
		_retire(ring.wall_rim)
		ring.wall_rim = null
		_sync_soft_ring(ring, ring.base_color as Color)
	cleanup_orphan(fighter)


static func update_ring(fighter: FighterController, ring: Variant, dt: float, low_perf: bool) -> void:
	if not is_instance_valid(ring):
		return
	var aura_active: bool = _update_aura(fighter, ring, dt, low_perf)
	_update_wall_ring(fighter, ring, dt, aura_active)
	var mat: StandardMaterial3D = ring.material_override as StandardMaterial3D
	var tint: Color = mat.albedo_color if mat != null else (ring.base_color as Color)
	_sync_soft_ring(ring, tint)


static func _update_aura(fighter: FighterController, ring: Variant, dt: float, low_perf: bool) -> bool:
	var target: float = 1.0 if fighter.combo_count >= 10 else (0.48 if fighter.combo_count >= 5 else 0.0)
	var low_hp: bool = fighter.hp > 0.0 and fighter.hp <= fighter.max_hp * 0.25
	if not low_hp and not ring.warning and target == 0.0 and ring.combo_glow == 0.0:
		return false
	ring.phase = fposmod(ring.phase + dt, 20.0)
	ring.warning = low_hp
	ring.combo_glow = move_toward(ring.combo_glow, target, dt * 3.8)
	var glow: float = ring.combo_glow
	var pulse: float = 0.5 - 0.5 * cos(ring.phase * TAU * 1.8)
	var base_col: Color = ring.base_color
	var tint: Color = base_col.lerp(Color("#ffe183"), glow * 0.65)
	if low_hp:
		tint = tint.lerp(Color("#ff493c"), 0.34 + pulse * 0.45)
		tint.a = 0.72 + 0.2 * pulse
	ring.scale = Vector3.ONE * (1.0 + 0.045 * pulse if low_hp else 1.0)
	(ring.material_override as StandardMaterial3D).albedo_color = tint
	if glow <= 0.0:
		_retire(ring.aura)
		ring.aura = null
		return true
	if not is_instance_valid(ring.aura):
		ring.aura = VfxLib.attach_motif(ring, "combo", ring.accent, Color("#ffdc73"), low_perf)
		if ring.aura == null:
			return true
	ring.aura.rotation.x = -PI * 0.5
	ring.aura.rotate_object_local(Vector3.BACK, dt * (1.1 + glow * 2.1))
	ring.aura.position.y = 0.09 + glow * 0.15
	ring.aura.scale = Vector3.ONE * (0.94 + glow * 0.42 + pulse * 0.035)
	var mat: StandardMaterial3D = ring.aura.material_override as StandardMaterial3D
	mat.albedo_color = Color(Color.WHITE.lerp(Color("#ffcc68"), smoothstep(0.48, 1.0, glow)), glow * (0.56 + 0.14 * pulse))
	return true


static func _ensure_wall_rim(fighter: FighterController, ring: Variant) -> MeshInstance3D:
	if is_instance_valid(ring.wall_rim) and not ring.wall_rim.is_queued_for_deletion():
		return ring.wall_rim as MeshInstance3D
	if not fighter.is_inside_tree() or fighter.is_queued_for_deletion():
		return null
	var rim: MeshInstance3D = MeshInstance3D.new()
	rim.name = WALL_RIM_NODE_NAME
	var cap: CapsuleMesh = CapsuleMesh.new()
	cap.radius = 0.49
	cap.height = 1.78
	cap.radial_segments = 16
	cap.rings = 4
	rim.mesh = cap
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.position = Vector3(0.0, 0.88, 0.0)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = RING_SHADER
	var accent: Color = ring.accent
	mat.set_shader_parameter(&"u_mode", 1.0)
	mat.set_shader_parameter(&"u_color", accent.lerp(Color.WHITE, 0.35))
	mat.set_shader_parameter(&"u_alpha", 0.0)
	rim.material_override = mat
	rim.visible = false
	fighter.add_child(rim)
	ring.wall_rim = rim
	return rim


static func _update_wall_ring(fighter: FighterController, ring: Variant, dt: float, aura_active: bool) -> void:
	var sliding: bool = fighter.is_wall_sliding
	var prev_fade: float = ring.wall_fade
	var target_fade: float = 1.0 if sliding else 0.0
	var speed: float = WALL_FADE_OUT_SPEED if sliding else WALL_FADE_IN_SPEED
	var fade: float = move_toward(prev_fade, target_fade, maxf(dt, 0.0) * speed)
	ring.wall_fade = fade
	if not sliding and fade <= 0.0 and prev_fade <= 0.0:
		if not ring.visible:
			ring.visible = true
		if is_instance_valid(ring.wall_rim) and ring.wall_rim.visible:
			ring.wall_rim.hide()
		return
	var vis: float = 1.0 - smoothstep(0.0, 1.0, fade)
	var base_scale: Vector3 = ring.scale if aura_active else Vector3.ONE
	var mat: StandardMaterial3D = ring.material_override as StandardMaterial3D
	var base_tint: Color = mat.albedo_color if (aura_active and mat != null) else (ring.base_color as Color)
	ring.scale = base_scale * lerpf(WALL_MIN_SCALE, 1.0, vis)
	if mat != null:
		mat.albedo_color = Color(base_tint.r, base_tint.g, base_tint.b, base_tint.a * vis)
	ring.visible = vis > WALL_VIS_EPSILON
	if fade > WALL_VIS_EPSILON:
		ring.wall_phase = fposmod(ring.wall_phase + maxf(dt, 0.0), 20.0)
		var rim: MeshInstance3D = _ensure_wall_rim(fighter, ring)
		if is_instance_valid(rim):
			var pulse: float = 0.5 - 0.5 * cos(ring.wall_phase * TAU * 1.4)
			var rim_alpha: float = smoothstep(0.0, 1.0, fade) * (0.28 + 0.16 * pulse)
			var rim_mat: ShaderMaterial = rim.material_override as ShaderMaterial
			if rim_mat != null:
				rim_mat.set_shader_parameter(&"u_alpha", rim_alpha)
			var offset: Vector3 = Vector3(0.0, 0.88, 0.0)
			if fighter.wall_slide_normal.length_squared() > 0.0001:
				var local_n: Vector3 = fighter.global_basis.inverse() * fighter.wall_slide_normal.normalized()
				local_n.y = 0.0
				if local_n.length_squared() > 0.0001:
					offset += local_n.normalized() * 0.04
			rim.position = offset
			rim.visible = true
	elif is_instance_valid(ring.wall_rim) and ring.wall_rim.visible:
		ring.wall_rim.hide()
