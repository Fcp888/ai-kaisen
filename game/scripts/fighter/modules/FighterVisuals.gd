extends RefCounted
## 装配角色模型、状态标记和战斗特效。角色节点持有网格、残影池和命中光源。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const GHOST_LIFE := 0.24
const GHOST_LIMIT := 3
const SKIP_BONE_KEYS := {"pelvis": true, "skirt": true, "tail": true, "clavicle": true}
const COL_SILENCE := Color(1.0, 0.16, 0.22)
const COL_OVERLOAD := Color(0.45, 0.90, 1.0)
const COL_DOMAIN_STATUS := Color(1.0, 0.72, 0.30)
const COL_DEEP_THINK := Color(0.32, 0.92, 1.0)

# 让每个角色自己的脚圈持有表现状态。换模时旧圈连同子层一起退场。
class StatusRing extends MeshInstance3D:
	var base_color: Color
	var accent: Color
	var phase: float = 0.0
	var combo_glow: float = 0.0
	var warning: bool = false
	var perfect: bool = false
	var closed: bool = false
	var aura: MeshInstance3D
	var charge: MeshInstance3D
	var dodge_wave: MeshInstance3D


class DodgeEcho extends MeshInstance3D:
	var capsule: CapsuleMesh
	var silhouette: MultiMeshInstance3D
	var edge: MeshInstance3D
	var age: float = 0.0
	var perfect: bool = false


static func _low_perf(fighter: FighterController) -> bool:
	return fighter.arena_ref is ArenaMain and (fighter.arena_ref as ArenaMain)._is_low_perf()


static func _retire(layer: Variant) -> void:
	if is_instance_valid(layer) and not layer.is_queued_for_deletion():
		layer.hide()
		layer.queue_free()


static func begin_cast_glow(fighter: FighterController) -> void:
	var ring: StatusRing = fighter._fighter_ring as StatusRing
	if not is_instance_valid(ring) or fighter.is_dead:
		return
	clear_cast_glow(fighter)
	var colors: Dictionary = VfxLib.combat_colors(fighter.char_id)
	ring.charge = VfxLib.attach_motif(ring, fighter.char_id, colors.primary, colors.core, _low_perf(fighter))
	if ring.charge == null:
		return
	var is_ult_slot: bool = fighter.cast_slot == CombatIds.SLOT_R
	var axis: Vector3 = Vector3.UP if is_ult_slot else (fighter.global_basis.inverse() * fighter.cast_aim)
	if not axis.is_finite() or axis.length_squared() < 0.0001:
		axis = Vector3.FORWARD
	else:
		axis = axis.normalized()
	ring.charge.position = Vector3.UP * 0.42 if is_ult_slot else (Vector3.UP * 1.04 + axis * 0.65)
	ring.charge.quaternion = Quaternion(Vector3.BACK, axis)
	var size: float = 1.06 if is_ult_slot else (0.66 if fighter.cast_slot == CombatIds.SLOT_Q else 0.94)
	ring.charge.scale = Vector3.ONE * size
	var mat: StandardMaterial3D = ring.charge.material_override as StandardMaterial3D
	mat.albedo_color.a = 0.28
	var dur: float = maxf(fighter.cast_release_at, 0.04)
	var spin: float = 1.25 if fighter.cast_slot != CombatIds.SLOT_Q else 0.70
	var tw: Tween = ring.charge.create_tween().set_parallel()
	tw.tween_property(ring.charge, "scale", Vector3.ONE * 0.22, dur).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tw.tween_property(ring.charge, "quaternion", ring.charge.quaternion * Quaternion(Vector3.BACK, spin), dur)
	tw.tween_property(mat, "albedo_color:a", 0.96, dur)
	tw.chain().tween_callback(ring.charge.queue_free)


static func clear_cast_glow(fighter: FighterController) -> void:
	var ring: StatusRing = fighter._fighter_ring as StatusRing
	if is_instance_valid(ring):
		_retire(ring.charge)
		ring.charge = null

static func load_model(fighter: FighterController) -> void:
	var path: String = str(fighter.char_info["model"])
	if ResourceLoader.exists(path):
		var sc: PackedScene = load(path) as PackedScene
		if sc != null:
			var inst: Node = sc.instantiate()
			# Blender(-Y 前方) -> glTF export_yup(+Z 前方)；内部翻转 180° 使角色正脸、四肢与动作统一对齐 Godot -Z 前方约定
			fighter.model_root.add_child(inst)
			if inst is Node3D:
				(inst as Node3D).rotation.y = PI
			fighter.anim_player = fighter._find_anim_player(inst)
			if fighter.anim_player != null:
				fighter._configure_loop_anims()
				Cc0Anims.install_on(fighter.anim_player)
				fighter._play_anim("Idle", 0.05)

static func build_indicators(fighter: FighterController) -> void:
	var ring: StatusRing = StatusRing.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.72
	tm.outer_radius = 0.85
	var rm: StandardMaterial3D = StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var base_c: Color = fighter.char_info.get("color", Color.WHITE)
	rm.albedo_color = Color(base_c.r, base_c.g, base_c.b, 0.75)
	ring.base_color = rm.albedo_color
	ring.accent = fighter._character_accent()
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.mesh = tm
	ring.position.y = 0.06
	ring.material_override = rm
	fighter._fighter_ring = ring
	fighter.add_child(ring)

	fighter.shield_mesh = MeshInstance3D.new()
	var sm: SphereMesh = SphereMesh.new()
	sm.radius = 1.25
	sm.height = 2.5
	var shmat: StandardMaterial3D = StandardMaterial3D.new()
	shmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	shmat.albedo_color = Color(0.18, 0.76, 1.0, 0.17)
	shmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	fighter.shield_mesh.mesh = sm
	fighter.shield_mesh.position.y = 0.95
	fighter.shield_mesh.material_override = shmat
	fighter.shield_mesh.visible = false
	fighter.add_child(fighter.shield_mesh)

	fighter.think_ring = MeshInstance3D.new()
	var trm: TorusMesh = TorusMesh.new()
	trm.inner_radius = 1.0
	trm.outer_radius = 1.15
	var tmat: StandardMaterial3D = StandardMaterial3D.new()
	tmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tmat.albedo_color = Color(0.28, 0.92, 1.0)
	fighter.think_ring.mesh = trm
	fighter.think_ring.position.y = 1.05
	fighter.think_ring.material_override = tmat
	fighter.think_ring.visible = false
	fighter.add_child(fighter.think_ring)

	fighter.silence_label = Label3D.new()
	fighter.silence_label.text = ""
	fighter.silence_label.font_size = 56
	fighter.silence_label.outline_size = 12
	fighter.silence_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	fighter.silence_label.position = Vector3(0, 2.38, 0)
	fighter.silence_label.modulate = Color(1.0, 0.16, 0.22)
	fighter.add_child(fighter.silence_label)
	if not fighter.defeated.is_connected(_on_defeated):
		fighter.defeated.connect(_on_defeated)
	var on_exit: Callable = _on_exit.bind(fighter)
	if not fighter.tree_exiting.is_connected(on_exit):
		fighter.tree_exiting.connect(on_exit)

static func _on_defeated(fighter: FighterController) -> void:
	_clear_combat_status(fighter, true)


static func _on_exit(fighter: FighterController) -> void:
	_clear_combat_status(fighter, true)
	ArenaMain.HitFeedback.clear_pending(fighter)


static func _clear_combat_status(fighter: FighterController, closed: bool) -> void:
	var ring: StatusRing = fighter._fighter_ring as StatusRing
	if is_instance_valid(ring):
		ring.closed = closed
		ring.warning = false
		ring.perfect = false
		ring.combo_glow = 0.0
		ring.phase = 0.0
		ring.scale = Vector3.ONE
		(ring.material_override as StandardMaterial3D).albedo_color = ring.base_color
		clear_cast_glow(fighter)
		_retire(ring.aura)
		_retire(ring.dodge_wave)
		ring.aura = null
		ring.dodge_wave = null
	for ghost: MeshInstance3D in fighter._ghosts:
		_retire(ghost)
	fighter._ghosts.clear()
	fighter._ghost_next = 0
	fighter._perfect_trail = 0.0
	fighter.ghost_count = 0
	fighter.ghost_timer = 0.0
	fighter.flash_timer = 0.0
	fighter._flash_until_usec = 0
	_retire(fighter._hit_light)
	fighter._hit_light = null
	if is_instance_valid(fighter.shield_mesh):
		fighter.shield_mesh.hide()
		fighter.shield_mesh.rotation = Vector3.ZERO
	if is_instance_valid(fighter.think_ring):
		fighter.think_ring.hide()
		fighter.think_ring.rotation = Vector3.ZERO
	if is_instance_valid(fighter.silence_label):
		fighter.silence_label.text = ""


static func _update_aura(fighter: FighterController, ring: StatusRing, dt: float) -> void:
	var target: float = 1.0 if fighter.combo_count >= 10 else (0.48 if fighter.combo_count >= 5 else 0.0)
	var low_hp: bool = fighter.hp > 0.0 and fighter.hp <= fighter.max_hp * 0.25
	if not low_hp and not ring.warning and target == 0.0 and ring.combo_glow == 0.0:
		return
	ring.phase = fposmod(ring.phase + dt, 20.0)
	ring.warning = low_hp
	ring.combo_glow = move_toward(ring.combo_glow, target, dt * 3.8)
	var glow: float = ring.combo_glow
	var pulse: float = 0.5 - 0.5 * cos(ring.phase * TAU * 1.8)
	var tint: Color = ring.base_color.lerp(Color("#ffe183"), glow * 0.65)
	if low_hp:
		tint = tint.lerp(Color("#ff493c"), 0.34 + pulse * 0.45)
		tint.a = 0.72 + 0.2 * pulse
	ring.scale = Vector3.ONE * (1.0 + 0.045 * pulse if low_hp else 1.0)
	(ring.material_override as StandardMaterial3D).albedo_color = tint
	if glow <= 0.0:
		_retire(ring.aura)
		ring.aura = null
		return
	if not is_instance_valid(ring.aura):
		ring.aura = VfxLib.attach_motif(ring, "combo", ring.accent, Color("#ffdc73"), _low_perf(fighter))
		if ring.aura == null:
			return
		ring.aura.rotation.x = -PI * 0.5
	ring.aura.rotate_object_local(Vector3.BACK, dt * (1.1 + glow * 2.1))
	ring.aura.position.y = 0.09 + glow * 0.15
	ring.aura.scale = Vector3.ONE * (0.94 + glow * 0.42 + pulse * 0.035)
	var mat: StandardMaterial3D = ring.aura.material_override as StandardMaterial3D
	mat.albedo_color = Color(Color.WHITE.lerp(Color("#ffcc68"), smoothstep(0.48, 1.0, glow)), glow * (0.56 + 0.14 * pulse))


static func update_visual_status(fighter: FighterController, dt: float) -> void:
	var ring: StatusRing = fighter._fighter_ring as StatusRing
	if fighter.is_dead or fighter.state_name == "ko" or fighter.state_name == "victory":
		if is_instance_valid(ring) and not ring.closed:
			_clear_combat_status(fighter, true)
		return
	# reset_for_new_round 在所有状态清零后同步调用一次 dt=0。
	if dt == 0.0 and fighter.combo_count == 0 and fighter._perfect_trail <= 0.0 and fighter.hp == fighter.max_hp:
		_clear_combat_status(fighter, false)
		ArenaMain.HitFeedback.clear_pending(fighter)
	elif is_instance_valid(ring):
		_update_aura(fighter, ring, dt)
	if fighter.shield_mesh != null:
		var show_shield: bool = fighter.shield_timer > 0.0
		if fighter.shield_mesh.visible != show_shield:
			fighter.shield_mesh.visible = show_shield
		if show_shield:
			fighter.shield_mesh.rotation.y += dt * 2.5
	if fighter.think_ring != null:
		var show_think: bool = fighter.deep_think_timer > 0.0
		if fighter.think_ring.visible != show_think:
			fighter.think_ring.visible = show_think
		if show_think:
			fighter.think_ring.rotation.x += dt * 4.0
			fighter.think_ring.rotation.y += dt * 5.2
	fighter.domain_status_text = ""
	match fighter.domain_debuff_id:
		CombatIds.CHAR_WHALE:
			fighter.domain_status_text = "按量计费中"
		CombatIds.CHAR_CLAUDE:
			fighter.domain_status_text = "合规审查中"
		CombatIds.CHAR_CHATGPT:
			fighter.domain_status_text = "算力碾压中"
		CombatIds.CHAR_GEMINI:
			fighter.domain_status_text = "多模态星穹中"
	if fighter.silence_label != null:
		var label_text: String = ""
		var label_color: Color = COL_SILENCE
		var has_label: bool = true
		if fighter.silence_timer > 0.0:
			label_text = "【封禁中 %.1fs】" % fighter.silence_timer
			label_color = COL_SILENCE
		elif fighter.overload_timer > 0.0:
			label_text = "信息过载！"
			label_color = COL_OVERLOAD
		elif fighter.domain_status_text != "":
			label_text = fighter.domain_status_text
			label_color = COL_DOMAIN_STATUS
		elif fighter.deep_think_timer > 0.0:
			label_text = "R1 深度思考 ×1.65"
			label_color = COL_DEEP_THINK
		else:
			has_label = false
		if fighter.silence_label.text != label_text:
			fighter.silence_label.text = label_text
		if has_label and not fighter.silence_label.modulate.is_equal_approx(label_color):
			fighter.silence_label.modulate = label_color

static func spawn_second_jump_rings(fighter: FighterController) -> void:
	if not is_instance_valid(fighter.arena_ref):
		return
	var accent: Color = fighter._character_accent()
	var cyan: Color = Color(0.56, 0.96, 1.0)
	if fighter.arena_ref.has_method("spawn_dust_ring"):
		fighter.arena_ref.spawn_dust_ring(fighter.global_position + Vector3(0, 0.06, 0), cyan, 1.25)
		fighter.arena_ref.spawn_dust_ring(fighter.global_position + Vector3(0, 0.16, 0), Color(0.92, 0.98, 1.0), 0.85)
	elif fighter.arena_ref.has_method("spawn_fx_burst"):
		fighter.arena_ref.spawn_fx_burst(fighter.global_position + Vector3(0, 0.08, 0), Color(cyan, 0.6), 7, 0.26, 0.34)
		fighter.arena_ref.spawn_fx_burst(fighter.global_position + Vector3(0, 0.18, 0), Color(0.94, 0.98, 1.0, 0.5), 5, 0.20, 0.28)
	else:
		spawn_dust(fighter, fighter.global_position + Vector3(0, 0.08, 0), accent, 1.1)

static func update_step_dust(fighter: FighterController, dt: float) -> void:
	var horiz_sq: float = fighter.velocity.x * fighter.velocity.x + fighter.velocity.z * fighter.velocity.z
	if not fighter.is_on_floor() or horiz_sq <= 25.0:
		fighter._step_elapsed = 0.0
		return
	fighter._step_elapsed += dt
	if fighter._step_elapsed >= 0.26:
		fighter._step_elapsed -= 0.26
		if is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("spawn_fx_burst"):
			fighter.arena_ref.spawn_fx_burst(fighter.global_position + Vector3(0, 0.08, 0), Color(0.76, 0.82, 0.90), 2, 0.14, 0.22)

static func _perfect_wave(fighter: FighterController, ring: StatusRing) -> void:
	ring.perfect = true
	var low: bool = _low_perf(fighter)
	var axis: Vector3 = fighter.dodge_dir if not fighter.dodge_dir.is_zero_approx() else -fighter.global_basis.z
	var cyan: Color = Color("#32ebff")
	var gold: Color = Color("#ffdb70")
	var center: Vector3 = fighter.global_position + Vector3.UP * 0.92
	# Vitals 已有一层贴地环。这里的逆向撕裂环和升起的金边都归角色所有。
	ring.dodge_wave = VfxLib.spawn_pulse(ring, "dodge", center, -axis, cyan, gold, 1.9, 0.28, 2.2, 0.8, low)
	if not low and is_instance_valid(ring.dodge_wave):
		VfxLib.spawn_pulse(ring.dodge_wave, "dodge", fighter.global_position + Vector3.UP * 0.18,
				Vector3.UP, gold, cyan, 2.1, 0.26, -2.5, 1.45)


# 快照只读骨骼局部姿态，一张 MultiMesh 画躯干和肢段，不复制 GLB、动画播放器或皮肤材质。
static func _freeze_pose(ghost: DodgeEcho, skeleton: Skeleton3D) -> void:
	var bones: int = skeleton.get_bone_count()
	if bones == 0:
		return
	if not is_instance_valid(ghost.silhouette):
		ghost.silhouette = MultiMeshInstance3D.new()
		ghost.silhouette.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ghost.silhouette.material_override = ghost.material_override
		var body: SphereMesh = SphereMesh.new()
		body.radial_segments = 8
		body.rings = 4
		var batch: MultiMesh = MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = body
		batch.instance_count = bones
		ghost.silhouette.multimesh = batch
		ghost.add_child(ghost.silhouette)
	var parts: MultiMesh = ghost.silhouette.multimesh
	if parts.instance_count != bones:
		parts.instance_count = bones
	var count: int = 0
	for i in bones:
		var parent_index: int = skeleton.get_bone_parent(i)
		if parent_index < 0:
			continue
		var key: String = String(skeleton.get_bone_name(i)).to_lower().get_slice(".", 0)
		if SKIP_BONE_KEYS.has(key):
			continue
		var start: Vector3 = skeleton.get_bone_global_pose(parent_index).origin
		var end: Vector3 = skeleton.get_bone_global_pose(i).origin
		var length_vec: Vector3 = end - start
		if not length_vec.is_finite() or length_vec.length_squared() < 0.00001:
			continue
		var size: float = 0.12
		match key:
			"head":
				size = 0.31
				start = end
				end += Vector3.UP * 0.16
				length_vec = end - start
			"spine", "chest", "neck":
				size = 0.34
			"shin", "foot", "thigh":
				size = 0.17
		var basis: Basis = Basis(Quaternion(Vector3.UP, length_vec.normalized()))
		basis *= Basis.from_scale(Vector3(size, length_vec.length() + size * 0.68, size))
		parts.set_instance_transform(count, Transform3D(basis, start.lerp(end, 0.5)))
		count += 1
	parts.visible_instance_count = count
	if count > 0:
		ghost.mesh = null
		ghost.silhouette.global_transform = skeleton.global_transform
		ghost.silhouette.show()


static func spawn_dodge_ghost(fighter: FighterController) -> void:
	if not fighter.is_inside_tree() or fighter.is_dead or fighter.is_queued_for_deletion():
		return
	if fighter._ghosts.is_empty():
		var cap: CapsuleMesh = CapsuleMesh.new()
		cap.radius = 0.42
		cap.height = 1.68
		cap.radial_segments = 12
		cap.rings = 4
		for i in GHOST_LIMIT:
			var ghost: DodgeEcho = DodgeEcho.new()
			ghost.capsule = cap
			ghost.top_level = true
			ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ghost.material_override = mat
			ghost.hide()
			fighter.add_child(ghost)
			fighter._ghosts.append(ghost)
	var echo: DodgeEcho = fighter._ghosts[fighter._ghost_next] as DodgeEcho
	fighter._ghost_next = (fighter._ghost_next + 1) % GHOST_LIMIT
	var tint: Color = fighter._character_color()
	echo.perfect = fighter._perfect_trail > 0.0
	echo.age = 0.0
	echo.mesh = echo.capsule
	if is_instance_valid(echo.silhouette):
		echo.silhouette.hide()
	if is_instance_valid(echo.edge):
		echo.edge.hide()
	var pose: Transform3D = (fighter.model_root.global_transform
			if is_instance_valid(fighter.model_root) else fighter.global_transform)
	echo.global_transform = pose.translated_local(Vector3.UP * 0.86)
	if echo.perfect:
		var ring: StatusRing = fighter._fighter_ring as StatusRing
		if is_instance_valid(ring) and not ring.perfect:
			_perfect_wave(fighter, ring)
		tint = Color("#30efff") if fighter.ghost_count % 2 == 0 else Color("#ffda65")
		var skeleton: Skeleton3D = fighter._skeleton_rig._skeleton
		if not _low_perf(fighter) and is_instance_valid(skeleton):
			_freeze_pose(echo, skeleton)
		if not is_instance_valid(echo.edge):
			echo.edge = VfxLib.attach_motif(echo, "dodge", Color("#78ffff"), Color("#ffdb70"), true)
		if is_instance_valid(echo.edge):
			echo.edge.scale = Vector3(0.57, 0.91, 0.6)
			echo.edge.rotation.z = float(fighter.ghost_count) * 0.47
			(echo.edge.material_override as StandardMaterial3D).albedo_color.a = 0.48
			echo.edge.show()
	(echo.material_override as StandardMaterial3D).albedo_color = Color(tint, 0.44 if echo.perfect else 0.32)
	echo.show()
	fighter.ghost_count += 1
	fighter.ghost_timer = GHOST_LIFE / GHOST_LIMIT


static func fade_ghosts(fighter: FighterController, delta: float) -> void:
	# 客机 _finish_ko(false) 不发 defeated。胜者也可能暂停物理帧，_process 仍在。
	var ring: StatusRing = fighter._fighter_ring as StatusRing
	if is_instance_valid(ring):
		var match_ended: bool = false
		if fighter.arena_ref is ArenaMain:
			var st: String = (fighter.arena_ref as ArenaMain).match_state
			match_ended = st == "ko" or st == "over"
		if fighter.is_dead or fighter.state_name == "victory" or match_ended:
			if not ring.closed:
				_clear_combat_status(fighter, true)
			return
		if fighter._perfect_trail <= 0.0:
			ring.perfect = false
	for node: MeshInstance3D in fighter._ghosts:
		var ghost: DodgeEcho = node as DodgeEcho
		if not is_instance_valid(ghost) or not ghost.visible:
			continue
		ghost.age += delta
		var left: float = clampf(1.0 - ghost.age / GHOST_LIFE, 0.0, 1.0)
		(ghost.material_override as StandardMaterial3D).albedo_color.a = left * (0.44 if ghost.perfect else 0.32)
		if ghost.perfect and is_instance_valid(ghost.edge):
			(ghost.edge.material_override as StandardMaterial3D).albedo_color.a = left * left * 0.48
			ghost.edge.rotation.z += delta * 3.5
		if left <= 0.0:
			ghost.hide()


static func spawn_dust(fighter: FighterController, pos: Vector3, col: Color, radius: float) -> void:
	if not is_instance_valid(fighter.arena_ref):
		return
	if fighter.arena_ref.has_method("spawn_dust_ring"):
		fighter.arena_ref.spawn_dust_ring(pos, col, radius)
	elif fighter.arena_ref.has_method("spawn_fx_burst"):
		fighter.arena_ref.spawn_fx_burst(pos, Color(col, 0.55), maxi(4, int(radius * 5.0)), 0.24, 0.32)

static func flash_body(fighter: FighterController, duration: float, tint: Color, energy: float) -> void:
	if fighter.is_dead or not fighter.is_inside_tree() or fighter.is_queued_for_deletion():
		return
	if not is_finite(duration) or duration <= 0.0 or not is_finite(energy):
		return
	fighter.flash_timer = duration
	fighter._flash_until_usec = Time.get_ticks_usec() + roundi(duration * 1_000_000.0)
	if not is_instance_valid(fighter._hit_light):
		fighter._hit_light = OmniLight3D.new()
		fighter._hit_light.position = Vector3(0, 1.1, -0.65)
		fighter._hit_light.omni_range = 1.85
		fighter._hit_light.omni_attenuation = 1.6
		fighter._hit_light.shadow_enabled = false
		fighter.add_child(fighter._hit_light)
	fighter._hit_light.light_color = tint
	fighter._hit_light.light_energy = maxf(energy, 0.0)
	fighter._hit_light.visible = true

static func fade_flash(fighter: FighterController, now: int) -> void:
	if fighter.is_dead:
		if fighter.flash_timer > 0.0 or fighter._flash_until_usec != 0:
			fighter.flash_timer = 0.0
			fighter._flash_until_usec = 0
		if is_instance_valid(fighter._hit_light) and fighter._hit_light.visible:
			fighter._hit_light.light_energy = 0.0
			fighter._hit_light.visible = false
		return
	if fighter.flash_timer <= 0.0:
		return
	var left: float = clampf((fighter._flash_until_usec - now) / 1_000_000.0, 0.0, fighter.flash_timer)
	if is_instance_valid(fighter._hit_light):
		fighter._hit_light.light_energy *= left / fighter.flash_timer
		var keep_visible: bool = left > 0.0
		if fighter._hit_light.visible != keep_visible:
			fighter._hit_light.visible = keep_visible
	fighter.flash_timer = left

# 正式场景在受击结算后读真实类型。第三方场地保留 spawn_fx_burst 兼容路径。
static func spawn_directional_hit_sparks(fighter: FighterController, impulse: Vector3, heavy: bool) -> void:
	if fighter.arena_ref is ArenaMain:
		ArenaMain.HitFeedback.note_legacy_hit(fighter, impulse, heavy)
		return
	if not is_instance_valid(fighter.arena_ref) or not fighter.arena_ref.has_method("spawn_fx_burst"):
		return
	var spray_dir: Vector3 = Vector3(-impulse.x, 0.0, -impulse.z)
	if spray_dir.length_squared() < 0.0001:
		spray_dir = Vector3(-fighter.global_transform.basis.z.x, 0.0, -fighter.global_transform.basis.z.z)
	spray_dir = spray_dir.normalized() if spray_dir.length_squared() > 0.0001 else Vector3.FORWARD
	var side: Vector3 = spray_dir.cross(Vector3.UP).normalized()
	var hit_point: Vector3 = fighter.global_position + Vector3(0, 1.05, 0)
	var fx_list: Variant = fighter.arena_ref.get("fx_particles")
	var fx_start: int = fx_list.size() if fx_list is Array else -1
	# 沿主轴错位排布小尺寸短寿命火簇形成定向带；若场地暴露 fx_particles 则赋予定向初速使火花真正沿轴飞出
	fighter.arena_ref.spawn_fx_burst(hit_point, Color(1.0, 0.92, 0.68) if heavy else Color(1.0, 0.96, 0.80),
			7 if heavy else 4, 0.13 if heavy else 0.10, 0.20 if heavy else 0.15)
	fighter.arena_ref.spawn_fx_burst(hit_point + spray_dir * (0.32 if heavy else 0.22),
			fighter._character_accent().lightened(0.38), 5 if heavy else 3,
			0.10 if heavy else 0.08, 0.18 if heavy else 0.13)
	if fx_start >= 0 and fx_list is Array and fx_list.size() > fx_start:
		for i in range(fx_start, fx_list.size()):
			if fx_list[i] is Dictionary:
				fx_list[i]["vel"] = (spray_dir * randf_range(9.0, 15.0 if heavy else 11.0)
						+ side * randf_range(-2.4, 2.4) + Vector3.UP * randf_range(0.6, 3.2))
