extends RefCounted
## 弹体静态视觉构建与共享资源缓存（巨鲸、封禁、星辰、白龙光矛、书页刃、水滴核与双子棱星）。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")
const BOW_SHADER: Shader = preload("res://shaders/projectile_whale_bow.gdshader")
const FLARE_SHADER: Shader = preload("res://shaders/projectile_star_flare.gdshader")

static var _whale_scene: PackedScene = null
static var _fengjin_scene: PackedScene = null
static var _star_scene: PackedScene = null


static func has_cached_props() -> bool:
	return _whale_scene != null or _fengjin_scene != null or _star_scene != null


static func clear_visual_cache() -> void:
	_whale_scene = null
	_fengjin_scene = null
	_star_scene = null


static func preload_props() -> void:
	if _whale_scene == null and ResourceLoader.exists("res://assets/props/giant_whale.glb"):
		_whale_scene = load("res://assets/props/giant_whale.glb") as PackedScene
	if _fengjin_scene == null and ResourceLoader.exists("res://assets/props/fengjin_stamp.glb"):
		_fengjin_scene = load("res://assets/props/fengjin_stamp.glb") as PackedScene
	if _star_scene == null and ResourceLoader.exists("res://assets/props/gemini_star.glb"):
		_star_scene = load("res://assets/props/gemini_star.glb") as PackedScene


static func safe_color(c: Color) -> Color:
	return Color(minf(c.r, 0.95), minf(c.g, 0.95), minf(c.b, 0.95), c.a)


static func piece(parent: Node3D, mesh: Mesh, color: Color, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = safe_color(color)
	var mesh_node := MeshInstance3D.new()
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh_node.mesh = mesh
	mesh_node.material_override = mat
	parent.add_child(mesh_node)
	mesh_node.position = pos
	return mesh_node


static func _glow_piece(parent: Node3D, mesh: Mesh, color: Color, emit: Color, energy: float, pos: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := piece(parent, mesh, color, pos)
	var mat := mi.material_override as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = safe_color(emit)
	mat.emission_energy_multiplier = energy
	return mi


static func _make_cone(top_r: float, bot_r: float, height: float, segs: int, cap_top: bool = true, cap_bot: bool = false) -> CylinderMesh:
	var cone := CylinderMesh.new()
	cone.top_radius = top_r
	cone.bottom_radius = bot_r
	cone.height = height
	cone.radial_segments = segs
	cone.cap_top = cap_top
	cone.cap_bottom = cap_bot
	return cone


static func _make_ring(r_in: float, r_out: float, rings: int = 24, segs: int = 6) -> TorusMesh:
	var tm := TorusMesh.new()
	tm.inner_radius = r_in
	tm.outer_radius = r_out
	tm.rings = rings
	tm.ring_segments = segs
	return tm


static func ball(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 12
	sphere.rings = 6
	var mesh_node := piece(parent, sphere, color, pos)
	mesh_node.scale = size
	return mesh_node


## 生成一条弧形能量带网格（XY 平面，顶点色 alpha 两端渐隐），用于封禁电弧与新月刃
static func make_arc_band(r_in: float, r_out: float, arc_deg: float, segments: int, color: Color) -> MeshInstance3D:
	var verts := PackedVector3Array()
	var cols := PackedColorArray()
	var start: float = -deg_to_rad(arc_deg) * 0.5
	var span: float = deg_to_rad(arc_deg)
	for i in range(segments):
		var t0: float = float(i) / float(segments)
		var t1: float = float(i + 1) / float(segments)
		var a0: float = start + span * t0
		var a1: float = start + span * t1
		var fade0: float = sin(PI * t0)
		var fade1: float = sin(PI * t1)
		var p0 := Vector3(cos(a0) * r_in, sin(a0) * r_in, 0.0)
		var p1 := Vector3(cos(a0) * r_out, sin(a0) * r_out, 0.0)
		var p2 := Vector3(cos(a1) * r_in, sin(a1) * r_in, 0.0)
		var p3 := Vector3(cos(a1) * r_out, sin(a1) * r_out, 0.0)
		verts.append_array([p0, p1, p2, p1, p3, p2])
		var c0 := Color(color.r, color.g, color.b, color.a * fade0)
		var c1 := Color(color.r, color.g, color.b, color.a * fade1)
		cols.append_array([c0, c0, c1, c0, c1, c1])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_COLOR] = cols
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = Color(0.95, 0.95, 0.95, 1)
	var mi := MeshInstance3D.new()
	mi.mesh = am
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


static func add_glow(p: Projectile, color: Color, energy: float, reach: float) -> void:
	if p._low_perf:
		return
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = reach
	p.visual_root.add_child(light)


static func find_anim_player(node: Node) -> AnimationPlayer:
	if node is AnimationPlayer:
		return node as AnimationPlayer
	for c: Node in node.get_children():
		var found: AnimationPlayer = find_anim_player(c)
		if found != null:
			return found
	return null


static func add_prop(p: Projectile, scene: PackedScene) -> Node3D:
	if scene == null or not scene.can_instantiate():
		return null
	var instance: Node = scene.instantiate()
	if not is_instance_valid(instance):
		return null
	# 先保留未转换的根节点，避免错误的资源类型在 as Node3D 后丢失唯一引用。
	if not instance is Node3D or not p._node_available(p.visual_root):
		instance.free()
		return null
	p.visual_root.add_child(instance)
	if instance.get_parent() == null:
		instance.free()
		return null
	return instance as Node3D


static func _build_whale_droplet(p: Projectile) -> void:
	# 深海流线水滴泡核 + 交错水环（告别纯圆球）
	var r: float = maxf(p.radius, 0.1)
	var deep := Color(0.08, 0.56, 0.92)
	var core := ball(p.visual_root, Vector3.FORWARD * r * 0.36, Vector3(0.46, 0.46, 0.72) * r, Color(p._accent, 0.92))
	var cmat := core.material_override as StandardMaterial3D
	cmat.emission_enabled = true
	cmat.emission = p._accent
	cmat.emission_energy_multiplier = 0.45
	ball(p.visual_root, Vector3.FORWARD * r * 0.28, Vector3(0.66, 0.66, 1.05) * r, Color(p._primary, 0.46))
	var tail := _make_cone(0.0, r * 0.58, r * 2.35, 12, false, false)
	piece(p.visual_root, tail, Color(deep.lerp(p._primary, 0.55), 0.62), Vector3.BACK * r * 0.95).rotation.x = PI * 0.5
	for i in range(2):
		var ring := piece(p.visual_root, _make_ring(r * (0.64 + i * 0.22), r * (0.74 + i * 0.22), 20, 5),
				Color(p._accent if i == 0 else p._primary, 0.66 - i * 0.16), Vector3.BACK * r * (0.18 + i * 0.55))
		ring.rotation = Vector3(PI * 0.5 + (0.38 if i == 0 else -0.34), 0.0, 0.55 * float(i))
	for side: float in [-1.0, 1.0]:
		ball(p.visual_root, Vector3(side * 0.56, side * 0.18, 0.52) * r, Vector3(0.22, 0.22, 0.34) * r, Color(p._accent, 0.78))


static func _build_claude_blade(p: Projectile) -> void:
	# 扁平旋转书页刃片 / 羽毛镖 + 绯金锐利新月刃（移除圆球核）
	var r: float = maxf(p.radius, 0.12)
	var gold := Color(0.98, 0.78, 0.34)
	for side: float in [-1.0, 1.0]:
		var page := BoxMesh.new()
		page.size = Vector3(r * 0.74, r * 0.05, r * 1.48)
		var leaf := _glow_piece(p.visual_root, page, Color(p._primary, 0.92), p._primary, 0.36, Vector3(side * r * 0.30, 0.0, 0.0))
		leaf.rotation = Vector3(0.0, side * 0.12, side * 0.30)
		var trim := BoxMesh.new()
		trim.size = Vector3(r * 0.10, r * 0.06, r * 1.54)
		var edge := _glow_piece(p.visual_root, trim, Color(gold, 0.95), gold, 0.48, Vector3(side * r * 0.64, -r * 0.10, 0.0))
		edge.rotation = leaf.rotation
	for i in range(4):
		var dart := BoxMesh.new()
		dart.size = Vector3(r * 0.20, r * 0.04, r * 0.85)
		var fin := piece(p.visual_root, dart, Color(p._accent if i % 2 == 0 else p._primary, 0.86))
		fin.rotation.y = float(i) * PI * 0.5 + PI * 0.25
		fin.position = Vector3(sin(fin.rotation.y), 0.0, cos(fin.rotation.y)) * r * 0.42
	var s: float = clampf(r / 0.85, 0.65, 1.35)
	var main_blade := make_arc_band(0.55 * s, 1.12 * s, 150.0, 18, Color(p.tint_color.r, p.tint_color.g, p.tint_color.b, 0.98))
	p.visual_root.add_child(main_blade)
	var core_blade := make_arc_band(0.55 * s, 0.78 * s, 150.0, 18, Color(p._accent, 0.9))
	core_blade.position.z = -0.02
	p.visual_root.add_child(core_blade)
	for i in range(1 if p._low_perf else 3):
		var fade: float = 0.5 - float(i) * 0.14
		var trail := make_arc_band(0.55 * s, 1.12 * s, 150.0 - float(i) * 22.0, 14, Color(p.tint_color.r, p.tint_color.g, p.tint_color.b, fade))
		trail.position.z = 0.18 + float(i) * 0.22
		trail.rotation.z = deg_to_rad(10.0 + float(i) * 14.0)
		p.visual_root.add_child(trail)
		p.blade_trail_mats.append(trail.material_override as StandardMaterial3D)


static func _build_chatgpt_lance(p: Projectile) -> void:
	# 专属圣白黄金龙炎尖锥 / 羽翼光矛
	var r: float = maxf(p.radius, 0.12)
	var ivory := Color(0.96, 0.97, 1.0)
	var gold := Color(1.0, 0.84, 0.36)
	var tip := _make_cone(0.0, r * 0.42, r * 2.45, 4, false, true)
	var tip_node := _glow_piece(p.visual_root, tip, Color(ivory, 0.96), ivory, 0.55, Vector3.FORWARD * r * 0.78)
	tip_node.rotation = Vector3(-PI * 0.5, 0.0, PI * 0.25)
	var shaft := _make_cone(0.0, r * 0.36, r * 2.35, 4, false, true)
	var shaft_node := _glow_piece(p.visual_root, shaft, Color(gold, 0.86), gold, 0.42, Vector3.BACK * r * 1.15)
	shaft_node.rotation = Vector3(PI * 0.5, 0.0, PI * 0.25)
	var halo := _glow_piece(p.visual_root, _make_ring(r * 0.62, r * 0.72, 24, 5), Color(gold, 0.84), gold, 0.45, Vector3.BACK * r * 0.12)
	halo.rotation.x = PI * 0.5
	for side: float in [-1.0, 1.0]:
		var outer_wing := BoxMesh.new()
		outer_wing.size = Vector3(r * 1.38, r * 0.055, r * 0.36)
		var ow := _glow_piece(p.visual_root, outer_wing, Color(ivory, 0.92), ivory, 0.38, Vector3(side * r * 0.72, r * 0.08, r * 0.34))
		ow.rotation = Vector3(0.0, -side * 0.54, side * 0.18)
		var inner_wing := BoxMesh.new()
		inner_wing.size = Vector3(r * 0.92, r * 0.05, r * 0.26)
		var iw := _glow_piece(p.visual_root, inner_wing, Color(gold, 0.88), gold, 0.44, Vector3(side * r * 0.52, -r * 0.12, r * 0.78))
		iw.rotation = Vector3(0.0, -side * 0.62, -side * 0.22)
	if r >= 0.75:
		add_glow(p, Color(1.0, 0.92, 0.72), 0.75, 4.8)


static func _build_gemini_prism(p: Projectile) -> void:
	# 紫青双子错位棱镜菱星
	var r: float = maxf(p.radius, 0.1)
	var cyan := Color(0.28, 0.92, 1.0)
	var violet := Color(0.76, 0.38, 1.0)
	for i in range(2):
		var side: float = -1.0 if i == 0 else 1.0
		var col: Color = violet if i == 0 else cyan
		var offset := Vector3(side * r * 0.34, side * r * 0.10, -side * r * 0.22)
		var front := _glow_piece(p.visual_root, _make_cone(0.0, r * 0.44, r * 1.15, 4, false, true), Color(col, 0.92), col, 0.45, offset + Vector3.FORWARD * r * 0.55)
		front.rotation = Vector3(-PI * 0.5, side * 0.22, PI * 0.25)
		var back := _glow_piece(p.visual_root, _make_cone(0.0, r * 0.44, r * 1.15, 4, false, true), Color(p._accent, 0.84), col, 0.32, offset + Vector3.BACK * r * 0.55)
		back.rotation = Vector3(PI * 0.5, side * 0.22, PI * 0.25)
	var orbit_ring := piece(p.visual_root, _make_ring(r * 0.82, r * 0.90, 24, 5), Color(cyan.lerp(violet, 0.5), 0.72))
	orbit_ring.rotation = Vector3(0.95, 0.45, 0.0)
	p.star_flare_mat = ShaderMaterial.new()
	p.star_flare_mat.shader = FLARE_SHADER
	p.star_flare_mat.set_shader_parameter("u_col", Color(0.68, 0.58, 1.0))
	var flare := MeshInstance3D.new()
	var fpm := QuadMesh.new()
	fpm.size = Vector2.ONE * (r * 2.5)
	flare.mesh = fpm
	flare.material_override = p.star_flare_mat
	p.visual_root.add_child(flare)


static func build_bolt(p: Projectile) -> void:
	match p._visual_id:
		CombatIds.CHAR_WHALE:
			_build_whale_droplet(p)
			return
		CombatIds.CHAR_CLAUDE:
			_build_claude_blade(p)
			return
		CombatIds.CHAR_CHATGPT:
			_build_chatgpt_lance(p)
			return
		CombatIds.CHAR_GEMINI:
			_build_gemini_prism(p)
			return
	var r: float = maxf(p.radius, 0.08)
	var core := ball(p.visual_root, Vector3.FORWARD * r * 0.24, Vector3(0.78, 0.78, 2.1) * r, Color(p._accent, 0.91))
	var mat := core.material_override as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = p._primary
	mat.emission_energy_multiplier = 0.24
	var cone := _make_cone(0.0, r * 0.62, r * 2.8, 16, false, false)
	piece(p.visual_root, cone, Color(p._primary, 0.28), Vector3.BACK * r * 1.12).rotation.x = PI * 0.5


static func build_seal(p: Projectile) -> void:
	p._seal = Node3D.new()
	p.visual_root.add_child(p._seal)
	p._seal.position.z = -0.48
	for i in range(4):
		var horizontal: bool = i < 2
		var sign_side: float = -1.0 if i % 2 == 0 else 1.0
		var bar := BoxMesh.new()
		bar.size = Vector3(5.86, 0.055, 0.04) if horizontal else Vector3(0.055, 3.7, 0.04)
		var offset: Vector3 = Vector3.UP * 1.85 if horizontal else Vector3.RIGHT * 2.93
		piece(p._seal, bar, Color(p._accent, 0.46), offset * sign_side)


static func build_orbit(p: Projectile) -> void:
	p._orbit = Node3D.new()
	p.visual_root.add_child(p._orbit)
	var ring_a := _make_ring(1.68, 1.72, 48, 6)
	piece(p._orbit, ring_a, Color(p._accent, 0.66)).rotation.x = 1.12
	var ring_b := _make_ring(1.48, 1.52, 48, 6)
	piece(p._orbit, ring_b, Color(0.28, 0.92, 1.0, 0.58)).rotation = Vector3(-1.12, 0.42, 0.0)
	for i in range(3):
		var pos: Vector3 = Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 3.0).rotated(Vector3.RIGHT, 1.12)
		ball(p._orbit, pos * 1.7, Vector3.ONE * 0.15, Color(p._accent, 0.9))


static func build_vortex(p: Projectile) -> void:
	for i in range(2 if p._low_perf else 3):
		var layer := Node3D.new()
		p.add_child(layer)
		layer.position.y = i * 0.1
		p._ripples.append(layer)
		var r: float = p.radius * (1.0 - i * 0.25)
		for j in range(2):
			var arc := make_arc_band(r * 0.89, r, 166.0, 28, Color(p._primary.lerp(p._accent, i * 0.45), 0.63))
			layer.add_child(arc)
			arc.rotation.x = PI * 0.5
			arc.rotate_y(j * PI)
	if p._low_perf:
		return
	# 预设竖直，圆心高 1.3。平铺后抵消圆心偏移，让外沿留在漩涡内。
	var portal_scale: float = clampf(p.radius / 1.5, 0.05, 0.65)
	var origin := Vector3(p.global_position.x, 0.04, p.global_position.z + 1.3 * portal_scale)
	var portal: Node3D = VfxLib.spawn_arcane_portal(p.arena_ref, origin, 0.0, portal_scale, 1.2, p._low_perf)
	if p._node_available(portal):
		portal.rotate_object_local(Vector3.RIGHT, -PI * 0.5)


static func build_visual(p: Projectile) -> void:
	match p.proj_type:
		"giant_whale":
			# 招牌大招：2.8~3.2 倍人物大的发光蓝鲸 + swim_surge 游动摆尾 + 破浪水幕锥形罩 + 尾流波纹环!
			var w: Node3D = add_prop(p, _whale_scene)
			if w != null:
				w.scale = Vector3.ONE * 1.15
				w.rotation.y = PI
				p.anim_player = find_anim_player(w)
				if p.anim_player != null and p.anim_player.get_animation_list().size() > 0:
					var pick: StringName = StringName(p.anim_player.get_animation_list()[0])
					for an: String in p.anim_player.get_animation_list():
						if an.to_lower().contains("swim"):
							pick = StringName(an)
							break
					var a: Animation = p.anim_player.get_animation(pick)
					if a:
						a.loop_mode = Animation.LOOP_LINEAR
					p.anim_player.play(pick)
					p.anim_player.speed_scale = 2.1
			p.bow_shield_mat = ShaderMaterial.new()
			p.bow_shield_mat.shader = BOW_SHADER
			p.bow_shield = MeshInstance3D.new()
			p.bow_shield.mesh = _make_cone(0.12, 1.75, 3.4, 32, false, false)
			p.bow_shield.rotation_degrees.x = -90.0
			p.bow_shield.position = Vector3(0, 0, -2.9)
			p.bow_shield.material_override = p.bow_shield_mat
			p.visual_root.add_child(p.bow_shield)
			for i in range(2):
				var ring := MeshInstance3D.new()
				var rmat := StandardMaterial3D.new()
				rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				rmat.albedo_color = Color(p._primary.lerp(p._accent, i * 0.6), 0.4)
				ring.mesh = _make_ring(1.65 + i * 0.5, 1.85 + i * 0.5, 48, 6)
				ring.rotation_degrees.x = 90.0
				ring.position.z = 1.0 + i * 1.4
				ring.material_override = rmat
				p.visual_root.add_child(ring)
				p.whale_rings.append(ring)
				p.whale_ring_mats.append(rmat)
			add_glow(p, Color(0.25, 0.82, 1.0), 1.15, 10.5)

		"fengjin":
			var fj: Node3D = add_prop(p, _fengjin_scene)
			if fj != null:
				fj.scale = Vector3.ONE * 1.02
				fj.rotation.y = 0.0
			build_seal(p)
			var halo := MeshInstance3D.new()
			var hm := _make_ring(2.95, 3.16, 32 if p._low_perf else 64, 6)
			var hmat := StandardMaterial3D.new()
			hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hmat.albedo_color = Color(p._primary, 0.48)
			halo.mesh = hm
			halo.rotation_degrees.x = 90.0
			halo.material_override = hmat
			p.visual_root.add_child(halo)
			p.fengjin_arc_root = Node3D.new()
			p.visual_root.add_child(p.fengjin_arc_root)
			for i in range(4):
				var arc := make_arc_band(3.35, 3.62, 62.0, 10, Color(1.0, 0.14, 0.20, 0.9))
				arc.rotation.z = deg_to_rad(float(i) * 90.0 + 22.0)
				p.fengjin_arc_root.add_child(arc)
				p._fengjin_arcs.append(arc)
			add_glow(p, Color(1.0, 0.12, 0.16), 1.1, 11.0)

		"gemini_star", "gemini_super_star":
			var is_big: bool = p.proj_type == "gemini_super_star"
			if is_big:
				build_orbit(p)
			var st: Node3D = add_prop(p, _star_scene)
			if st != null:
				st.scale = Vector3.ONE * (1.25 if is_big else 0.56)
			p.star_flare_mat = ShaderMaterial.new()
			p.star_flare_mat.shader = FLARE_SHADER
			p.star_flare_mat.set_shader_parameter("u_col", Color(0.82, 0.48, 1.0) if is_big else Color(0.70, 0.55, 1.0))
			var flare := MeshInstance3D.new()
			var fpm := QuadMesh.new()
			fpm.size = Vector2(4.4, 4.4) if is_big else Vector2(2.0, 2.0)
			flare.mesh = fpm
			flare.material_override = p.star_flare_mat
			p.visual_root.add_child(flare)
			add_glow(p, Color(0.75, 0.42, 1.0), 1.1 if is_big else 0.55, 7.0 if is_big else 3.5)

		"blade", "page", CombatIds.CHAR_CLAUDE:
			_build_claude_blade(p)
		"dragon", CombatIds.CHAR_CHATGPT:
			_build_chatgpt_lance(p)
		"water", CombatIds.CHAR_WHALE:
			_build_whale_droplet(p)
		"vortex", "whirlpool":
			build_vortex(p)
		_:
			build_bolt(p)
