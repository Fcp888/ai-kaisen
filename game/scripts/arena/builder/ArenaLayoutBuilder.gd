extends RefCounted
## 场地地板/边界几何构建、超大场平面外扩、外墙碰撞环、看台缩放适配与远景装饰阴影策略。

const CombatIds = preload("res://scripts/combat/CombatIds.gd")
const ArenaShaders = preload("res://scripts/arena/builder/ArenaShaders.gd")
const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")


static func scale_xz(v: Vector3, k: float) -> Vector3:
	return Vector3(v.x * k, v.y, v.z * k)


# 世界坐标星阵大理石地板 + 物理碰撞地板
static func build_floor(arena: ArenaBuilder, floor_shader: Shader) -> void:
	# 物理碰撞地板（契约：StaticBody3D + CylinderShape3D，y=0 顶面，完全不变）
	var body: StaticBody3D = StaticBody3D.new()
	var col: CollisionShape3D = CollisionShape3D.new()
	var cyl: CylinderShape3D = CylinderShape3D.new()
	cyl.radius = arena.arena_radius + 1.5
	cyl.height = 1.0
	arena._floor_col_shape = cyl
	col.shape = cyl
	col.position.y = -0.5
	body.add_child(col)
	arena.add_child(body)

	arena.floor_mat = ShaderMaterial.new()
	arena.floor_mat.shader = floor_shader
	arena.floor_mat.set_shader_parameter("arena_radius", arena.arena_radius)
	arena.floor_mat.set_shader_parameter("u_low_perf", arena._decor_lightweight())

	var disc: MeshInstance3D = MeshInstance3D.new()
	var mesh: CylinderMesh = CylinderMesh.new()
	mesh.top_radius = arena.arena_radius + 1.0
	mesh.bottom_radius = arena.arena_radius + 2.8
	mesh.height = 1.6
	mesh.radial_segments = 96
	arena._disc_mesh = mesh
	disc.mesh = mesh
	disc.position.y = -0.8
	disc.material_override = arena.floor_mat
	arena.add_child(disc)

	# 外圈石质平台阶梯
	var rim_mesh: MeshInstance3D = MeshInstance3D.new()
	var torus: TorusMesh = TorusMesh.new()
	torus.inner_radius = arena.arena_radius - 0.1
	torus.outer_radius = arena.arena_radius + 2.2
	torus.rings = 72
	torus.ring_segments = 16
	arena._rim_mesh = torus
	rim_mesh.mesh = torus
	rim_mesh.scale.y = 0.55
	rim_mesh.position.y = 0.15
	rim_mesh.material_override = arena._stone_mat
	arena.add_child(rim_mesh)


# 边界能量墙（保留战斗范围提示）
static func build_boundary_wall(arena: ArenaBuilder) -> void:
	var sh: Shader = Shader.new()
	sh.code = ArenaShaders.BARRIER
	arena.barrier_mat = ShaderMaterial.new()
	arena.barrier_mat.shader = sh

	var wall: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.top_radius = arena.arena_radius
	cyl.bottom_radius = arena.arena_radius
	cyl.height = 5.5
	cyl.radial_segments = 96
	cyl.cap_top = false
	cyl.cap_bottom = false
	arena._wall_mesh = cyl
	wall.mesh = cyl
	wall.position.y = 2.75
	wall.material_override = arena.barrier_mat
	arena.add_child(wall)


# 超大场内部布局平面等比外扩（高度不变，保证高台顶面、跳板与掉落点相对关系一致），
# 并在外环 r≈0.62*R 对称补置 4 座弹跳风柱 + 4 根可破坏晶柱/散热核。
static func expand_stage_layout(arena: ArenaBuilder, k: float) -> void:
	var spawns: Array = arena.stage_info.get("spawns", [])
	for i in range(spawns.size()):
		spawns[i] = scale_xz(spawns[i] as Vector3, k)
	var plats: Array = arena.stage_info.get("platforms", [])
	for pd: Dictionary in plats:
		pd["pos"] = scale_xz(pd["pos"] as Vector3, k)
		var sz: Vector3 = pd["size"] as Vector3
		pd["size"] = Vector3(sz.x * k, sz.y, sz.z * k)
	var brs: Array = arena.stage_info.get("bridges", [])
	for bd: Dictionary in brs:
		bd["from"] = scale_xz(bd["from"] as Vector3, k)
		bd["to"] = scale_xz(bd["to"] as Vector3, k)
	var pads: Array = arena.stage_info.get("jump_pads", [])
	for jp: Dictionary in pads:
		jp["pos"] = scale_xz(jp["pos"] as Vector3, k)
	var ds: Array = arena.stage_info.get("destructibles", [])
	for d: Dictionary in ds:
		d["pos"] = scale_xz(d["pos"] as Vector3, k)

	var ring_r: float = arena.arena_radius * 0.62
	var pad_col: Color = arena.stage_info.get("accent", Color(0.42, 0.78, 1.0)) as Color
	if not pads.is_empty():
		var first_pad: Dictionary = pads[0] as Dictionary
		pad_col = first_pad.get("color", pad_col) as Color
	for i in range(4):
		var ang_pad: float = TAU * float(i) / 4.0 + deg_to_rad(67.5)
		pads.append({
			"pos": Vector3(cos(ang_pad) * ring_r, 0.05, sin(ang_pad) * ring_r),
			"radius": 1.75,
			"launch_velocity": 18.0,
			"color": pad_col,
		})
	arena.stage_info["jump_pads"] = pads
	var core_kind: String = "cooling_core" if arena.current_stage_id == CombatIds.STAGE_CYBER_TOWER else "crystal_pillar"
	var drops: Array[String] = ["mp", "ult", "hp", "mp"]
	for i in range(4):
		var ang_prop: float = TAU * float(i) / 4.0 + deg_to_rad(22.5)
		ds.append({
			"pos": Vector3(cos(ang_prop) * ring_r, 0.0, sin(ang_prop) * ring_r),
			"radius": 1.05,
			"height": 3.6,
			"hp": 110.0,
			"kind": core_kind,
			"drop_kind": drops[i],
		})
	arena.stage_info["destructibles"] = ds


# 外墙碰撞环：48 段切向盒体碰撞，共享同一 BoxShape3D 随 arena_radius 同步外扩（位于限位半径之外，不影响角色原有限位手感）。
static func update_boundary_collision(arena: ArenaBuilder, radius: float) -> void:
	if arena._boundary_col_shapes.is_empty():
		var body: StaticBody3D = StaticBody3D.new()
		body.name = "BoundaryWallRing"
		body.collision_layer = CombatIds.LAYER_WORLD
		body.collision_mask = 0
		arena.add_child(body)
		arena._boundary_box_shape = BoxShape3D.new()
		for i in range(48):
			var cs: CollisionShape3D = CollisionShape3D.new()
			cs.shape = arena._boundary_box_shape
			body.add_child(cs)
			arena._boundary_col_shapes.append(cs)
	elif is_equal_approx(radius, arena._last_boundary_radius):
		return
	arena._last_boundary_radius = radius
	var ring_r: float = radius + 0.6
	var segs: float = float(arena._boundary_col_shapes.size())
	var seg_len: float = 2.0 * ring_r * tan(PI / segs) + 0.35
	if arena._boundary_box_shape != null:
		arena._boundary_box_shape.size = Vector3(seg_len, 6.0, 0.8)
	for i in range(arena._boundary_col_shapes.size()):
		var cs: CollisionShape3D = arena._boundary_col_shapes[i]
		var ang: float = TAU * float(i) / segs
		cs.position = Vector3(cos(ang) * ring_r, 3.0, sin(ang) * ring_r)
		cs.rotation = Vector3(0.0, -ang + PI * 0.5, 0.0)


# 看台/护栏环/高空星环/浮石/观众灯海/环境光尘/赛博远景天际线按 s 等比外扩；s=1 时精确还原标准布局。
static func adapt_stadium_layout(arena: ArenaBuilder, s: float) -> void:
	if arena._audience_base_pos.is_empty():
		for c: Node in arena._stadium.get_children():
			if c is MultiMeshInstance3D and (c as MultiMeshInstance3D).multimesh != null:
				arena._audience_mm = (c as MultiMeshInstance3D).multimesh
				for i in range(arena._audience_mm.instance_count):
					arena._audience_base_pos.append(arena._audience_mm.get_instance_transform(i).origin)
			elif c is MeshInstance3D:
				var mi_init: MeshInstance3D = c as MeshInstance3D
				mi_init.set_meta("base_pos", mi_init.position)
				mi_init.set_meta("base_scale", mi_init.scale)
				if mi_init.mesh is TorusMesh:
					var tm_init: TorusMesh = mi_init.mesh as TorusMesh
					mi_init.set_meta("base_inner", tm_init.inner_radius)
					mi_init.set_meta("base_outer", tm_init.outer_radius)
	var scale_unchanged: bool = arena._last_stadium_scale >= 0.0 and is_equal_approx(s, arena._last_stadium_scale)
	var giant_star_ring: bool = arena.current_stage_id == CombatIds.STAGE_STAR_TEMPLE and s > 1.001
	if not scale_unchanged and arena._audience_mm != null:
		var count: int = mini(arena._audience_mm.instance_count, arena._audience_base_pos.size())
		for i in range(count):
			var bp: Vector3 = arena._audience_base_pos[i]
			arena._audience_mm.set_instance_transform(i, Transform3D(Basis(), Vector3(bp.x * s, bp.y, bp.z * s)))
	for c: Node in arena._stadium.get_children():
		if c is MeshInstance3D and c.has_meta("base_pos"):
			var mi: MeshInstance3D = c as MeshInstance3D
			var is_first_ring: bool = not arena.ring_ornaments.is_empty() and mi == arena.ring_ornaments[0]
			if scale_unchanged and not is_first_ring:
				continue
			var bp: Vector3 = c.get_meta("base_pos") as Vector3
			var bs: Vector3 = c.get_meta("base_scale") as Vector3
			if mi.mesh is TorusMesh:
				var tm: TorusMesh = mi.mesh as TorusMesh
				if is_first_ring and giant_star_ring:
					# 超大场灯带对齐场界，管径固定，避免俯视时把管径也放大 2.12 倍。
					tm.inner_radius = arena.arena_radius - 0.13
					tm.outer_radius = arena.arena_radius + 0.13
					var halo_col: Color = Color(arena._ring_mats[0].albedo_color, 0.46)
					if arena._giant_halo_mat == null:
						arena._giant_halo_mat = StageProps._material(halo_col, 0.0, 0.82, 0.38)
						arena._giant_halo_mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
					else:
						arena._giant_halo_mat.albedo_color = halo_col
						arena._giant_halo_mat.emission = halo_col
						arena._giant_halo_mat.emission_energy_multiplier = 0.38
					mi.material_override = arena._giant_halo_mat
					arena._register_dim_mat(arena._giant_halo_mat)
				else:
					tm.inner_radius = float(c.get_meta("base_inner")) * s
					tm.outer_radius = float(c.get_meta("base_outer")) * s
				mi.position = bp
				mi.scale = bs
			else:
				mi.position = Vector3(bp.x * s, bp.y, bp.z * s)
				mi.scale = Vector3(bs.x * s, bs.y, bs.z) if mi.mesh is BoxMesh else bs
	if not scale_unchanged:
		arena._last_stadium_scale = s
		if arena._cyber_skyline != null:
			for h: Node in arena._cyber_skyline.get_children():
				if h is Node3D:
					var n3: Node3D = h as Node3D
					if not n3.has_meta("base_pos"):
						n3.set_meta("base_pos", n3.position)
					var hp: Vector3 = n3.get_meta("base_pos") as Vector3
					n3.position = Vector3(hp.x * s, hp.y, hp.z * s)
		if arena._ambient_dust_pm != null:
			arena._ambient_dust_pm.emission_box_extents = Vector3(30.0 * s, 2.0, 30.0 * s)
		if arena._ambient_dust != null:
			arena._ambient_dust.visibility_aabb = AABB(Vector3(-36.0 * s, -10.0, -36.0 * s), Vector3(72.0 * s, 24.0, 72.0 * s))


static func resize_arena(arena: ArenaBuilder, xy_scale: float) -> void:
	arena._stadium.visible = arena._stage_mode != StageThemes.BAMBOO_VALLEY
	# 旧场地沿用原始看台尺寸，竹谷的石环与结界贴合实际边界；超大场全部贴合新边界。
	var match_boundary: bool = arena._stage_mode == StageThemes.BAMBOO_VALLEY or GameState.is_giant_radius(arena.arena_radius)
	var visual_radius: float = arena.arena_radius if match_boundary else GameState.ARENA_RADIUS
	if arena._disc_mesh != null:
		arena._disc_mesh.top_radius = visual_radius + 1.0
		arena._disc_mesh.bottom_radius = visual_radius + 2.8
		arena._rim_mesh.inner_radius = visual_radius - 0.1
		arena._rim_mesh.outer_radius = visual_radius + 2.2
		arena._wall_mesh.top_radius = visual_radius
		arena._wall_mesh.bottom_radius = visual_radius
	if arena._floor_col_shape != null:
		arena._floor_col_shape.radius = arena.arena_radius + 1.5
	if arena.floor_mat != null:
		arena.floor_mat.set_shader_parameter("arena_radius", arena.arena_radius)
		arena.floor_mat.set_shader_parameter("u_ring_scale", xy_scale)
	if arena.barrier_mat != null:
		arena.barrier_mat.set_shader_parameter("u_band_repeat", 24.0 * xy_scale)
	if arena.fill_light != null:
		arena.fill_light.omni_range = 36.0 * xy_scale
	if arena.sun_light != null:
		arena.sun_light.directional_shadow_max_distance = 130.0 if xy_scale <= 1.001 else 240.0
	update_boundary_collision(arena, arena.arena_radius)


# BO3 切回合/训练重置反复重建：剔除即将随旧场地释放的装饰注册根与阴影备份，
# 仅保留常驻看台/天际线，杜绝悬垂引用与备份数组无限增长。
static func prune_stage_decor_tracking(arena: ArenaBuilder) -> void:
	var kept_roots: Array[Node] = []
	for root: Node in arena._far_decor_roots:
		if is_instance_valid(root) and not arena.stage_root.is_ancestor_of(root):
			kept_roots.append(root)
	arena._far_decor_roots = kept_roots
	var kept_backup: Array[Dictionary] = []
	for entry: Dictionary in arena._decor_shadow_backup:
		var gi: GeometryInstance3D = entry["node"] as GeometryInstance3D
		if is_instance_valid(gi) and not arena.stage_root.is_ancestor_of(gi):
			kept_backup.append(entry)
	arena._decor_shadow_backup = kept_backup


## 递归关闭装饰网面阴影（含根节点自身）；原本已 OFF 的（粒子/灯条/导引）不记录备份，避免恢复时误开。
static func set_decor_shadows_off(arena: ArenaBuilder, root: Node) -> void:
	if not is_instance_valid(root):
		return
	if root is GeometryInstance3D:
		var self_gi: GeometryInstance3D = root as GeometryInstance3D
		if self_gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			arena._decor_shadow_backup.append({"node": self_gi, "mode": self_gi.cast_shadow})
			self_gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child: Node in root.get_children():
		set_decor_shadows_off(arena, child)


## 画质切换时刷新：低配关闭全部注册装饰阴影；桌面按备份逐网面恢复原始模式。
static func refresh_decor_shadow_policy(arena: ArenaBuilder) -> void:
	if arena._decor_lightweight():
		for root: Node in arena._far_decor_roots:
			set_decor_shadows_off(arena, root)
	else:
		for entry: Dictionary in arena._decor_shadow_backup:
			var gi: GeometryInstance3D = entry["node"] as GeometryInstance3D
			if is_instance_valid(gi):
				gi.cast_shadow = int(entry["mode"])
		arena._decor_shadow_backup.clear()
