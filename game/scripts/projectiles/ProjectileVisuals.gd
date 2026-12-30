extends RefCounted
## 弹体静态视觉构建与共享资源缓存（巨鲸、封禁、星辰、新月刃、漩涡与基础能量弹）。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const VfxLib = preload("res://scripts/combat/VfxLibrary.gd")

static var _whale_scene: PackedScene = null
static var _fengjin_scene: PackedScene = null
static var _star_scene: PackedScene = null
static var _bow_shader: Shader = null
static var _flare_shader: Shader = null


static func has_cached_props() -> bool:
	return _whale_scene != null or _fengjin_scene != null or _star_scene != null


static func clear_visual_cache() -> void:
	_whale_scene = null
	_fengjin_scene = null
	_star_scene = null
	_bow_shader = null
	_flare_shader = null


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


static func build_bolt(p: Projectile) -> void:
	var r: float = maxf(p.radius, 0.08)
	var core := ball(p.visual_root, Vector3.FORWARD * r * 0.24, Vector3(0.78, 0.78, 2.1) * r, Color(p._accent, 0.91))
	var mat := core.material_override as StandardMaterial3D
	mat.emission_enabled = true
	mat.emission = p._primary
	mat.emission_energy_multiplier = 0.24
	var cone := CylinderMesh.new()
	cone.radial_segments = 16
	cone.top_radius = 0.0
	cone.bottom_radius = r * 0.62
	cone.height = r * 2.8
	cone.cap_bottom = false
	piece(p.visual_root, cone, Color(p._primary, 0.28), Vector3.BACK * r * 1.12).rotation.x = PI * 0.5
	for side: float in [-1.0, 1.0]:
		var x: float = side
		if p._visual_id == CombatIds.CHAR_CHATGPT:
			var flame := CylinderMesh.new()
			flame.radial_segments = 5
			flame.top_radius = 0.0
			flame.bottom_radius = r * 0.24
			flame.height = r * 2.2
			piece(p.visual_root, flame, Color(p._accent, 0.8), Vector3(x * 0.48, 0, 0.54) * r).rotation = Vector3(PI * 0.5, x * 0.45, 0)
		elif p._visual_id == CombatIds.CHAR_WHALE:
			ball(p.visual_root, Vector3(x * 0.49, 0, 0.46) * r, Vector3(0.56, 0.56, 0.95) * r, Color(p._primary, 0.78))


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
	var ring := TorusMesh.new()
	ring.rings = 64
	ring.ring_segments = 6
	ring.inner_radius = 1.68
	ring.outer_radius = 1.72
	piece(p._orbit, ring, Color(p._accent, 0.66)).rotation.x = 1.12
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
				w.scale = Vector3.ONE * 1.15  # 原模型已 5.0m 长 ≈ 2.94× 人物身高!
				w.rotation.y = PI  # 修正 glTF +Z 朝前匹配 look_at(-Z)!
				p.anim_player = find_anim_player(w)
				if p.anim_player != null and p.anim_player.get_animation_list().size() > 0:
					# 优先播放 swim_surge 游动摆尾动画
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
			# 头部破浪水幕锥形半透明能量罩（Shader 流动水纹，朝向前方 -Z）
			if _bow_shader == null:
				_bow_shader = Shader.new()
				_bow_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;

void fragment() {
	float flow = sin(UV.y * 24.0 - u_time * 9.0 + sin(UV.x * 18.0 + u_time * 5.0) * 1.5) * 0.5 + 0.5;
	float flow2 = sin(UV.y * 11.0 - u_time * 6.0 + UV.x * 6.0) * 0.5 + 0.5;
	vec3 col = mix(vec3(0.30, 0.85, 1.0), vec3(0.88, 0.98, 1.0), flow * 0.7 + flow2 * 0.3);
	float a = (0.14 + flow * 0.22 + flow2 * 0.08) * (1.0 - UV.y * 0.45);
	ALBEDO = col * 0.95;
	ALPHA = a;
}
"""
			p.bow_shield_mat = ShaderMaterial.new()
			p.bow_shield_mat.shader = _bow_shader
			p.bow_shield = MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.12
			cone.bottom_radius = 1.75
			cone.height = 3.4
			cone.radial_segments = 32
			cone.cap_top = false
			cone.cap_bottom = false
			p.bow_shield.mesh = cone
			p.bow_shield.rotation_degrees.x = -90.0  # 锥尖朝向前方 -Z
			p.bow_shield.position = Vector3(0, 0, -2.9)
			p.bow_shield.material_override = p.bow_shield_mat
			p.visual_root.add_child(p.bow_shield)
			# 两侧尾流波纹环 ×2（脉动扩张的青白激浪能量环）
			for i in range(2):
				var ring := MeshInstance3D.new()
				var tm := TorusMesh.new()
				tm.inner_radius = 1.65 + i * 0.5
				tm.outer_radius = 1.85 + i * 0.5
				var rmat := StandardMaterial3D.new()
				rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				rmat.albedo_color = Color(p._primary.lerp(p._accent, i * 0.6), 0.4)
				tm.rings = 48
				tm.ring_segments = 6
				ring.mesh = tm
				ring.rotation_degrees.x = 90.0
				ring.position.z = 1.0 + i * 1.4
				ring.material_override = rmat
				p.visual_root.add_child(ring)
				p.whale_rings.append(ring)
				p.whale_ring_mats.append(rmat)
			add_glow(p, Color(0.25, 0.82, 1.0), 1.15, 10.5)

		"fengjin":
			# 招牌大招：与巨鲸同大的 3D 立体黑红钢印「封禁」双字 + 猩红警示光环 + 环绕电弧锁链!
			# 双面正读：去掉 PI 反转并移除中心红点，保证从发射者背后和对手迎面看都是端正的「封禁」!
			var fj: Node3D = add_prop(p, _fengjin_scene)
			if fj != null:
				fj.scale = Vector3.ONE * 1.02  # 5.3m 宽 × 3.05m 高 ≈ 2.6× 人物体量!
				fj.rotation.y = 0.0
			build_seal(p)
			var halo := MeshInstance3D.new()
			var hm := TorusMesh.new()
			if p._low_perf:
				hm.rings = 32
				hm.ring_segments = 6
			hm.inner_radius = 2.95
			hm.outer_radius = 3.16
			var hmat := StandardMaterial3D.new()
			hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			hmat.albedo_color = Color(p._primary, 0.48)
			halo.mesh = hm
			halo.rotation_degrees.x = 90.0
			halo.position.z = 0.0
			halo.material_override = hmat
			p.visual_root.add_child(halo)
			# 环绕四周跳跃的猩红警示电弧 / 锁链光环（4 条旋转能量短弧，XY 平面面向相机）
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
			# 十字交叉柔和紫粉星芒片（billboard 始终朝相机，晶莹四芒星辉）
			if _flare_shader == null:
				_flare_shader = Shader.new()
				_flare_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;
uniform vec4 u_col : source_color = vec4(0.82, 0.48, 1.0, 1.0);

void vertex() {
	mat4 bb = mat4(
		vec4(normalize(INV_VIEW_MATRIX[0].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[1].xyz), 0.0),
		vec4(normalize(INV_VIEW_MATRIX[2].xyz), 0.0),
		MODEL_MATRIX[3]
	);
	float sx = length(MODEL_MATRIX[0].xyz);
	float sy = length(MODEL_MATRIX[1].xyz);
	MODELVIEW_MATRIX = VIEW_MATRIX * bb;
	MODELVIEW_MATRIX[0].xyz *= sx;
	MODELVIEW_MATRIX[1].xyz *= sy;
}

void fragment() {
	vec2 c = UV - 0.5;
	float d = length(c);
	float core = exp(-d * 9.0);
	float flare = max(exp(-abs(c.x) * 26.0), exp(-abs(c.y) * 26.0)) * exp(-d * 4.5);
	float tw = 0.85 + 0.15 * sin(u_time * 10.0);
	float a = clamp((core * 1.1 + flare * 0.9) * tw, 0.0, 1.0);
	vec3 col = mix(u_col.rgb, vec3(1.0, 0.85, 1.0), core * 0.7);
	ALBEDO = col * 0.94;
	ALPHA = a * u_col.a * 0.82;
}
"""
			p.star_flare_mat = ShaderMaterial.new()
			p.star_flare_mat.shader = _flare_shader
			p.star_flare_mat.set_shader_parameter("u_col", Color(0.82, 0.48, 1.0) if is_big else Color(0.70, 0.55, 1.0))
			var flare := MeshInstance3D.new()
			var fpm := QuadMesh.new()
			fpm.size = Vector2(4.4, 4.4) if is_big else Vector2(2.0, 2.0)
			flare.mesh = fpm
			flare.material_override = p.star_flare_mat
			p.visual_root.add_child(flare)
			add_glow(p, Color(0.75, 0.42, 1.0), 1.1 if is_big else 0.55, 7.0 if is_big else 3.5)

		"blade", "page", CombatIds.CHAR_CLAUDE:
			build_bolt(p)
			# Claude 书页光刃：弯弧新月能量刃造型（主刃弧 + 多片渐变拖尾弧片）
			var main_blade := make_arc_band(0.55, 1.12, 150.0, 18, Color(p.tint_color.r, p.tint_color.g, p.tint_color.b, 0.98))
			p.visual_root.add_child(main_blade)
			# 刃口内侧亮白芯
			var core_blade := make_arc_band(0.55, 0.78, 150.0, 18, Color(p._accent, 0.9))
			core_blade.position.z = -0.02
			p.visual_root.add_child(core_blade)
			# 渐变拖尾弧片（错位跟随，层层衰减）
			for i in range(1 if p._low_perf else 3):
				var fade: float = 0.5 - float(i) * 0.14
				var trail := make_arc_band(0.55, 1.12, 150.0 - float(i) * 22.0, 14, Color(p.tint_color.r, p.tint_color.g, p.tint_color.b, fade))
				trail.position.z = 0.18 + float(i) * 0.22
				trail.rotation.z = deg_to_rad(10.0 + float(i) * 14.0)
				p.visual_root.add_child(trail)
				p.blade_trail_mats.append(trail.material_override as StandardMaterial3D)

		"vortex", "whirlpool":
			build_vortex(p)
		_:
			build_bolt(p)
