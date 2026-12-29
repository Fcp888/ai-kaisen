extends RefCounted
## 装配角色模型、状态标记和战斗特效。角色节点持有网格、残影池和命中光源。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const Cc0Anims = preload("res://scripts/combat/Cc0AnimLoader.gd")
const GHOST_LIFE := 0.24
const GHOST_LIMIT := 3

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
	var ring: MeshInstance3D = MeshInstance3D.new()
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = 0.72
	tm.outer_radius = 0.85
	var rm: StandardMaterial3D = StandardMaterial3D.new()
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var base_c: Color = fighter.char_info.get("color", Color.WHITE)
	rm.albedo_color = Color(base_c.r, base_c.g, base_c.b, 0.75)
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
	shmat.albedo_color = Color(1.0, 0.36, 0.28, 0.28)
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

static func update_visual_status(fighter: FighterController, dt: float) -> void:
	if fighter.shield_mesh != null:
		fighter.shield_mesh.visible = fighter.shield_timer > 0.0
		fighter.shield_mesh.rotation.y += dt * 2.5
	if fighter.think_ring != null:
		fighter.think_ring.visible = fighter.deep_think_timer > 0.0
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
		if fighter.silence_timer > 0.0:
			fighter.silence_label.text = "【封禁中 %.1fs】" % fighter.silence_timer
			fighter.silence_label.modulate = Color(1.0, 0.16, 0.22)
		elif fighter.overload_timer > 0.0:
			fighter.silence_label.text = "信息过载！"
			fighter.silence_label.modulate = Color(0.45, 0.90, 1.0)
		elif fighter.domain_status_text != "":
			fighter.silence_label.text = fighter.domain_status_text
			fighter.silence_label.modulate = Color(1.0, 0.72, 0.30)
		elif fighter.deep_think_timer > 0.0:
			fighter.silence_label.text = "R1 深度思考 ×1.65"
			fighter.silence_label.modulate = Color(0.32, 0.92, 1.0)
		else:
			fighter.silence_label.text = ""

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
	if not fighter.is_on_floor() or Vector2(fighter.velocity.x, fighter.velocity.z).length() <= 5.0:
		fighter._step_elapsed = 0.0
		return
	fighter._step_elapsed += dt
	if fighter._step_elapsed >= 0.26:
		fighter._step_elapsed -= 0.26
		if is_instance_valid(fighter.arena_ref) and fighter.arena_ref.has_method("spawn_fx_burst"):
			fighter.arena_ref.spawn_fx_burst(fighter.global_position + Vector3(0, 0.08, 0), Color(0.76, 0.82, 0.90), 2, 0.14, 0.22)

static func spawn_dodge_ghost(fighter: FighterController) -> void:
	if fighter._ghosts.is_empty():
		var cap: CapsuleMesh = CapsuleMesh.new()
		cap.radius = 0.42
		cap.height = 1.68
		cap.radial_segments = 12
		cap.rings = 4
		for i in GHOST_LIMIT:
			var ghost: MeshInstance3D = MeshInstance3D.new()
			ghost.mesh = cap
			ghost.top_level = true
			ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var mat: StandardMaterial3D = StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			ghost.material_override = mat
			ghost.hide()
			fighter.add_child(ghost)
			fighter._ghosts.append(ghost)
	var echo: MeshInstance3D = fighter._ghosts[fighter._ghost_next]
	fighter._ghost_next = (fighter._ghost_next + 1) % GHOST_LIMIT
	var tint: Color = fighter._character_color()
	if fighter._perfect_trail > 0.0:
		tint = Color("#30efff") if fighter.ghost_count % 2 == 0 else Color("#ffda65")
	(echo.material_override as StandardMaterial3D).albedo_color = Color(tint, 0.38)
	# 残影定格在生成时的视觉姿态，沿用原胶囊网格和淡出池。
	var pose: Transform3D = (fighter.model_root.global_transform
			if is_instance_valid(fighter.model_root) else fighter.global_transform)
	echo.global_transform = pose.translated_local(Vector3.UP * 0.86)
	echo.show()
	fighter.ghost_count += 1
	fighter.ghost_timer = GHOST_LIFE / GHOST_LIMIT

static func fade_ghosts(fighter: FighterController, delta: float) -> void:
	for ghost in fighter._ghosts:
		if ghost.visible:
			var mat: StandardMaterial3D = ghost.material_override as StandardMaterial3D
			mat.albedo_color.a = maxf(0.0, mat.albedo_color.a - 0.38 * delta / GHOST_LIFE)
			if mat.albedo_color.a <= 0.0:
				ghost.hide()

static func spawn_dust(fighter: FighterController, pos: Vector3, col: Color, radius: float) -> void:
	if not is_instance_valid(fighter.arena_ref):
		return
	if fighter.arena_ref.has_method("spawn_dust_ring"):
		fighter.arena_ref.spawn_dust_ring(pos, col, radius)
	elif fighter.arena_ref.has_method("spawn_fx_burst"):
		fighter.arena_ref.spawn_fx_burst(pos, Color(col, 0.55), maxi(4, int(radius * 5.0)), 0.24, 0.32)

static func flash_body(fighter: FighterController, duration: float, tint: Color, energy: float) -> void:
	if not is_finite(duration) or duration <= 0.0 or not is_finite(energy):
		return
	fighter.flash_timer = duration
	fighter._flash_until_usec = Time.get_ticks_usec() + roundi(duration * 1_000_000.0)
	if not is_instance_valid(fighter._hit_light):
		fighter._hit_light = OmniLight3D.new()
		fighter._hit_light.position = Vector3(0, 1.1, -0.65)
		fighter._hit_light.omni_range = 1.8
		fighter.add_child(fighter._hit_light)
	fighter._hit_light.light_color = tint
	fighter._hit_light.light_energy = energy
	fighter._hit_light.visible = true

static func fade_flash(fighter: FighterController, now: int) -> void:
	var left: float = clampf((fighter._flash_until_usec - now) / 1_000_000.0, 0.0, fighter.flash_timer)
	if is_instance_valid(fighter._hit_light):
		fighter._hit_light.light_energy *= left / fighter.flash_timer
		fighter._hit_light.visible = left > 0.0
	fighter.flash_timer = left

# 沿击飞反方向在击中点迸出方向性火花：只复用 arena_ref.spawn_fx_burst，不新增网格资产。
static func spawn_directional_hit_sparks(fighter: FighterController, impulse: Vector3, heavy: bool) -> void:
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
