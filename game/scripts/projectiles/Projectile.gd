extends Node3D
class_name Projectile
## 统一技能弹体系统：巨型蓝鲸、3D 立体「封禁」大字、Gemini 紫蓝渐变四角星、水弹、书页刃、白龙炎弹

var proj_type: String = "orb"
var owner_fighter: Node = null
var direction: Vector3 = Vector3.FORWARD
var speed: float = 22.0
var damage: float = 40.0
var radius: float = 0.65
var life_left: float = 3.0
var knockback: float = 6.0
var knockup: float = 1.5
var silence_duration: float = 0.0
var hit_targets: Array = []
var pierce: bool = false
var homing_target: Node = null
var homing_strength: float = 0.0
var visual_root: Node3D = null
var anim_player: AnimationPlayer = null
var age: float = 0.0
var trail_timer: float = 0.0
var tint_color: Color = Color(0.3, 0.8, 1.0)
var arena_ref: Node = null

static var _whale_scene: PackedScene = null
static var _fengjin_scene: PackedScene = null
static var _star_scene: PackedScene = null

static func preload_props() -> void:
	if _whale_scene == null and ResourceLoader.exists("res://assets/props/giant_whale.glb"):
		_whale_scene = load("res://assets/props/giant_whale.glb")
	if _fengjin_scene == null and ResourceLoader.exists("res://assets/props/fengjin_stamp.glb"):
		_fengjin_scene = load("res://assets/props/fengjin_stamp.glb")
	if _star_scene == null and ResourceLoader.exists("res://assets/props/gemini_star.glb"):
		_star_scene = load("res://assets/props/gemini_star.glb")

func setup(params: Dictionary) -> void:
	preload_props()
	proj_type = str(params.get("type", "orb"))
	owner_fighter = params.get("owner", null)
	arena_ref = params.get("arena", null)
	direction = (params.get("dir", Vector3.FORWARD) as Vector3).normalized()
	speed = float(params.get("speed", 22.0))
	damage = float(params.get("damage", 40.0))
	radius = float(params.get("radius", 0.7))
	life_left = float(params.get("life", 2.8))
	knockback = float(params.get("knockback", 7.0))
	knockup = float(params.get("knockup", 2.0))
	silence_duration = float(params.get("silence", 0.0))
	pierce = bool(params.get("pierce", false))
	homing_target = params.get("homing_target", null)
	homing_strength = float(params.get("homing_strength", 0.0))
	tint_color = params.get("color", Color(0.3, 0.8, 1.0))

	global_position = params.get("pos", Vector3.ZERO)
	visual_root = Node3D.new()
	add_child(visual_root)
	_build_visual()
	_orient_to_dir()

func _orient_to_dir() -> void:
	if direction.length_squared() > 0.001:
		look_at(global_position + direction, Vector3.UP)

func _build_visual() -> void:
	match proj_type:
		"giant_whale":
			# 招牌大招：2.8~3.2 倍人物大的发光蓝鲸 + 游动尾鳍动画 + 破浪光环!
			if _whale_scene != null:
				var w := _whale_scene.instantiate()
				w.scale = Vector3.ONE * 1.15  # 原模型已 5.0m 长 ≈ 2.94× 人物身高!
				w.rotation.y = PI  # 修正 glTF +Z 朝前匹配 look_at(-Z)!
				visual_root.add_child(w)
				anim_player = _find_anim_player(w)
				if anim_player != null and anim_player.get_animation_list().size() > 0:
					var aname := anim_player.get_animation_list()[0]
					var a := anim_player.get_animation(aname)
					if a: a.loop_mode = Animation.LOOP_LINEAR
					anim_player.play(aname)
					anim_player.speed_scale = 2.1
			# 环绕激浪能量环
			for i in range(2):
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 1.65 + i * 0.5
				tm.outer_radius = 1.85 + i * 0.5
				var rmat := StandardMaterial3D.new()
				rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				rmat.albedo_color = Color(0.32, 0.88, 1.0, 0.72)
				ring.mesh = tm
				ring.rotation_degrees.x = 90.0
				ring.position.z = 1.0 + i * 1.4
				ring.material_override = rmat
				visual_root.add_child(ring)
			var light := OmniLight3D.new()
			light.light_color = Color(0.25, 0.82, 1.0)
			light.light_energy = 5.0
			light.omni_range = 10.5
			visual_root.add_child(light)

		"fengjin":
			# 招牌大招：与巨鲸同大的 3D 立体黑红钢印「封禁」双字 + 猩红警示光环!
			# 双面正读：去掉 PI 反转并移除中心红点，保证从发射者背后和对手迎面看都是端正的「封禁」!
			if _fengjin_scene != null:
				var fj := _fengjin_scene.instantiate()
				fj.scale = Vector3.ONE * 1.02  # 5.3m 宽 × 3.05m 高 ≈ 2.6× 人物体量!
				fj.rotation.y = 0.0
				visual_root.add_child(fj)
			var halo := MeshInstance3D.new()
			var hm := TorusMesh.new()
			hm.inner_radius = 2.95
			hm.outer_radius = 3.16
			var hmat := StandardMaterial3D.new()
			hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hmat.albedo_color = Color(1.0, 0.12, 0.18, 0.85)
			halo.mesh = hm
			halo.rotation_degrees.x = 90.0
			halo.position.z = 0.0
			halo.material_override = hmat
			visual_root.add_child(halo)
			var light := OmniLight3D.new()
			light.light_color = Color(1.0, 0.12, 0.16)
			light.light_energy = 4.2
			light.omni_range = 11.0
			visual_root.add_child(light)

		"gemini_star", "gemini_super_star":
			var is_big := proj_type == "gemini_super_star"
			if _star_scene != null:
				var st := _star_scene.instantiate()
				st.scale = Vector3.ONE * (1.25 if is_big else 0.56)
				visual_root.add_child(st)
			var glow := OmniLight3D.new()
			glow.light_color = Color(0.75, 0.42, 1.0)
			glow.light_energy = 3.2 if is_big else 1.5
			glow.omni_range = 7.0 if is_big else 3.5
			visual_root.add_child(glow)

		"blade":
			# Claude 书页光刃（锋利弯弧片）
			var bm := MeshInstance3D.new()
			var box := BoxMesh.new()
			box.size = Vector3(1.5, 0.12, 0.65)
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = tint_color
			bm.mesh = box
			bm.material_override = mat
			visual_root.add_child(bm)

		_:
			# 通用能量球（思维水弹 / 白龙星辉弹）
			var m := MeshInstance3D.new()
			var sp := SphereMesh.new()
			sp.radius = radius * 0.62
			sp.height = radius * 1.24
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mat.albedo_color = tint_color
			m.mesh = sp
			m.material_override = mat
			visual_root.add_child(m)
			var gl := OmniLight3D.new()
			gl.light_color = tint_color
			gl.light_energy = 2.0
			gl.omni_range = 4.0
			visual_root.add_child(gl)

func _find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node
	for c in node.get_children():
		var found := _find_anim_player(c)
		if found != null:
			return found
	return null

func _process(delta: float) -> void:
	age += delta
	life_left -= delta
	if life_left <= 0.0:
		_spawn_expire_burst()
		queue_free()
		return

	# 可选软追踪
	if homing_target != null and is_instance_valid(homing_target) and homing_strength > 0.0:
		var target_pos: Vector3 = homing_target.global_position + Vector3(0, 1.0, 0)
		var to_t := (target_pos - global_position).normalized()
		direction = direction.lerp(to_t, minf(1.0, homing_strength * delta)).normalized()
		_orient_to_dir()

	global_position += direction * speed * delta

	# 炫酷飞行姿态
	if proj_type == "gemini_star" or proj_type == "gemini_super_star":
		visual_root.rotation.z += delta * 11.0
	elif proj_type == "fengjin":
		# 始终让「封禁」正面朝向当前相机 -> 发射者/对手/旁观者永远看到端正清晰的「封禁」二字！
		var cam := get_viewport().get_camera_3d()
		if cam != null:
			var cp := Vector3(cam.global_position.x, visual_root.global_position.y, cam.global_position.z)
			if cp.distance_squared_to(visual_root.global_position) > 0.2:
				visual_root.look_at(cp, Vector3.UP)
				visual_root.rotate_y(PI)
		var s := 1.0 + sin(age * 16.0) * 0.035
		visual_root.scale = Vector3.ONE * s
	elif proj_type == "giant_whale":
		# 巨鲸优雅上下起伏破浪飞行
		visual_root.position.y = sin(age * 6.5) * 0.24
	elif proj_type == "blade":
		visual_root.rotation.y += delta * 14.0

	# 拖尾粒子
	trail_timer += delta
	var trail_gap := 0.032 if proj_type in ["giant_whale", "fengjin"] else 0.055
	if trail_timer >= trail_gap and arena_ref != null and arena_ref.has_method("spawn_fx_burst"):
		trail_timer = 0.0
		var col := tint_color
		var sc := 0.28
		if proj_type == "giant_whale":
			col = Color(0.32, 0.88, 1.0); sc = 0.52
		elif proj_type == "fengjin":
			col = Color(1.0, 0.12, 0.18); sc = 0.24
		elif proj_type == "gemini_star" or proj_type == "gemini_super_star":
			col = Color(0.76, 0.40, 1.0); sc = 0.22
		var tpos := global_position - direction * (0.9 if proj_type == "fengjin" else 0.0)
		arena_ref.spawn_fx_burst(tpos, col, 2 if proj_type in ["giant_whale", "fengjin"] else 1, sc, 0.30)

	# 边界检测（超过角斗场大圆墙则炸裂）
	var flat_r := Vector2(global_position.x, global_position.z).length()
	if flat_r > GameState.ARENA_RADIUS + 2.5 or global_position.y < -1.0:
		_spawn_expire_burst()
		queue_free()
		return

	# 命中判定
	if arena_ref != null and arena_ref.has_method("get_fighters"):
		for f in arena_ref.get_fighters():
			if f == owner_fighter or not is_instance_valid(f) or f in hit_targets:
				continue
			if f.is_dead or f.invuln_timer > 0.0:
				continue
			var f_center: Vector3 = f.global_position + Vector3(0, 0.95, 0)
			if global_position.distance_to(f_center) <= radius + 0.72:
				hit_targets.append(f)
				_on_hit(f)
				if not pierce:
					queue_free()
					return

func _on_hit(target: Node) -> void:
	var kb_dir := Vector3(direction.x, 0.0, direction.z).normalized()
	if kb_dir.length_squared() < 0.01:
		kb_dir = Vector3.FORWARD
	target.take_hit(damage, kb_dir * knockback + Vector3(0, knockup, 0), proj_type in ["giant_whale", "fengjin", "gemini_super_star"], owner_fighter, silence_duration)
	if arena_ref != null:
		if proj_type == "giant_whale":
			AudioManager.play("impact_whale", 3.0)
			arena_ref.spawn_shockwave(target.global_position + Vector3(0, 0.2, 0), Color(0.25, 0.85, 1.0), 8.5)
			arena_ref.spawn_fx_burst(target.global_position + Vector3(0, 1.2, 0), Color(0.45, 0.94, 1.0), 28, 0.65, 0.75)
			arena_ref.add_screen_shake(0.65)
		elif proj_type == "fengjin":
			AudioManager.play("impact_fengjin", 3.0)
			arena_ref.spawn_shockwave(target.global_position + Vector3(0, 0.3, 0), Color(1.0, 0.10, 0.16), 9.0)
			arena_ref.spawn_fx_burst(target.global_position + Vector3(0, 1.2, 0), Color(1.0, 0.18, 0.22), 28, 0.62, 0.75)
			arena_ref.add_screen_shake(0.72)
		elif proj_type == "gemini_super_star":
			AudioManager.play("hit_heavy", 1.5)
			arena_ref.spawn_shockwave(target.global_position + Vector3(0, 0.4, 0), Color(0.78, 0.38, 1.0), 5.0)
			arena_ref.spawn_fx_burst(target.global_position + Vector3(0, 1.0, 0), Color(0.88, 0.48, 1.0), 16, 0.45, 0.55)
			arena_ref.add_screen_shake(0.35)
		else:
			arena_ref.spawn_fx_burst(target.global_position + Vector3(0, 1.0, 0), tint_color, 10, 0.30, 0.35)
			arena_ref.add_screen_shake(0.16)

func _spawn_expire_burst() -> void:
	if arena_ref == null:
		return
	if proj_type == "giant_whale":
		arena_ref.spawn_shockwave(global_position, Color(0.25, 0.85, 1.0), 7.0)
		arena_ref.spawn_fx_burst(global_position, Color(0.45, 0.94, 1.0), 20, 0.55, 0.65)
	elif proj_type == "fengjin":
		arena_ref.spawn_shockwave(global_position, Color(1.0, 0.10, 0.16), 7.5)
		arena_ref.spawn_fx_burst(global_position, Color(1.0, 0.18, 0.22), 20, 0.55, 0.65)
