extends RefCounted
## 赛场外缘火柱/灯塔柱头风格化能量焰芯装饰（灵感源自 gdq3d:StylizedFireDemo, MIT）。
## 单次 MultiMeshInstance3D 批量绘制 8 簇立体交叉焰舌，零外部贴图、零 Timer/Tween；
## 无头模式或低配/移动端自动跳过（0 GPU 开销，无泄漏）。

const FLAME_SHADER: Shader = preload("res://shaders/stylized_flame.gdshader")
const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")

const FLAME_CLUSTER_COUNT: int = 8
const FIN_COUNT: int = 3
const WIDTH_SEGMENTS: int = 2
const HEIGHT_SEGMENTS: int = 4


static func can_spawn(arena: ArenaBuilder) -> bool:
	if arena == null or arena.stage_root == null:
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return not (arena._decor_lightweight() or OS.has_feature("mobile"))


static func build_rim_flames(arena: ArenaBuilder) -> MultiMeshInstance3D:
	if not can_spawn(arena):
		return null

	var palette: Dictionary = _stage_palette(arena._stage_mode)
	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = FLAME_SHADER
	mat.set_shader_parameter("core_color", palette["core"])
	mat.set_shader_parameter("mid_color", palette["mid"])
	mat.set_shader_parameter("outer_color", palette["outer"])
	mat.set_shader_parameter("time_scale", float(palette["speed"]))
	mat.set_shader_parameter("intensity", float(palette["intensity"]))
	mat.set_shader_parameter("edge_softness", 0.13)
	mat.set_shader_parameter("u_dim", 1.0)

	var batch: MultiMesh = MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = _build_crossed_flame_mesh(0.95, 1.85)
	batch.instance_count = FLAME_CLUSTER_COUNT

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 20261231 + arena._stage_mode * 97
	var anchor_y: float = _pillar_flame_y(arena._stage_mode)
	var flame_scale: Vector3 = _stage_scale(arena._stage_mode)
	var ring_r: float = arena.arena_radius + 3.0

	for idx: int in range(FLAME_CLUSTER_COUNT):
		var pillar_idx: int = idx * 2
		var pos: Vector3 = Vector3.ZERO
		if pillar_idx < arena.pillars.size() and arena.pillars[pillar_idx] != null:
			var p_pos: Vector3 = arena.pillars[pillar_idx].position
			pos = Vector3(p_pos.x, anchor_y, p_pos.z)
		else:
			var ang: float = TAU * float(idx) / float(FLAME_CLUSTER_COUNT)
			pos = Vector3(cos(ang) * ring_r, anchor_y, sin(ang) * ring_r)

		var yaw: float = rng.randf_range(0.0, TAU)
		var s_mul: float = rng.randf_range(0.92, 1.12)
		var basis: Basis = Basis(Vector3.UP, yaw).scaled(flame_scale * s_mul)
		batch.set_instance_transform(idx, Transform3D(basis, pos))
		batch.set_instance_custom_data(idx, Color(rng.randf_range(0.0, TAU), rng.randf_range(0.92, 1.12), 0.0, 1.0))

	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.name = "StageRimFlames"
	mmi.multimesh = batch
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.extra_cull_margin = 2.5
	arena.stage_root.add_child(mmi)
	arena._register_far_decor(mmi)
	return mmi


static func _pillar_flame_y(mode: int) -> float:
	# 对齐 RimDecor._build_torch_pillars 偶数高柱：base_y = 0.70 + h + 0.42 + 0.275
	var h: float = 11.5 * (0.56 if mode == StageThemes.FROST_CITADEL else 1.0)
	var base_y: float = 0.70 + h + 0.42 + 0.275
	match mode:
		StageThemes.SKY_ISLANDS:
			return base_y + 1.16
		StageThemes.CYBER_TOWER:
			return base_y + 1.28
		StageThemes.FROST_CITADEL:
			return base_y + 0.92
		StageThemes.BAMBOO_VALLEY:
			return 2.60
		_:
			return base_y + 0.06


static func _stage_scale(mode: int) -> Vector3:
	match mode:
		StageThemes.FROST_CITADEL:
			return Vector3(0.92, 1.05, 0.92)
		StageThemes.CYBER_TOWER:
			return Vector3(0.84, 1.18, 0.84)
		StageThemes.SKY_ISLANDS:
			return Vector3(0.96, 1.08, 0.96)
		StageThemes.BAMBOO_VALLEY:
			return Vector3(0.88, 1.00, 0.88)
		_:
			return Vector3(1.02, 1.12, 1.02)


static func _stage_palette(mode: int) -> Dictionary:
	match mode:
		StageThemes.FROST_CITADEL: # 玄冰剑阁：冰蓝焰
			return {"core": Vector3(0.92, 0.99, 1.0), "mid": Vector3(0.28, 0.82, 1.0), "outer": Vector3(0.08, 0.26, 0.72), "speed": 2.10, "intensity": 1.15}
		StageThemes.CYBER_TOWER: # 霓虹算力塔：青品焰
			return {"core": Vector3(0.94, 1.0, 0.98), "mid": Vector3(0.10, 0.94, 0.96), "outer": Vector3(0.86, 0.14, 0.68), "speed": 2.75, "intensity": 1.28}
		StageThemes.BAMBOO_VALLEY: # 青竹林谷：翠玉焰
			return {"core": Vector3(0.94, 1.0, 0.88), "mid": Vector3(0.28, 0.90, 0.52), "outer": Vector3(0.08, 0.42, 0.24), "speed": 1.95, "intensity": 1.12}
		StageThemes.SKY_ISLANDS: # 浮空仙岛：琥珀金焰
			return {"core": Vector3(1.0, 0.98, 0.88), "mid": Vector3(1.0, 0.74, 0.24), "outer": Vector3(0.76, 0.34, 0.08), "speed": 2.20, "intensity": 1.18}
		_: # 星海神殿：紫金焰
			return {"core": Vector3(1.0, 0.96, 0.86), "mid": Vector3(0.96, 0.62, 0.22), "outer": Vector3(0.56, 0.16, 0.82), "speed": 2.35, "intensity": 1.22}


static func _build_crossed_flame_mesh(width: float, height: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_w: float = width * 0.5
	for fin: int in range(FIN_COUNT):
		var rot: Basis = Basis(Vector3.UP, PI * float(fin) / float(FIN_COUNT))
		for iy: int in range(HEIGHT_SEGMENTS):
			var v0: float = 1.0 - float(iy) / float(HEIGHT_SEGMENTS)
			var v1: float = 1.0 - float(iy + 1) / float(HEIGHT_SEGMENTS)
			var y0: float = height * (1.0 - v0)
			var y1: float = height * (1.0 - v1)
			for ix: int in range(WIDTH_SEGMENTS):
				var u0: float = float(ix) / float(WIDTH_SEGMENTS)
				var u1: float = float(ix + 1) / float(WIDTH_SEGMENTS)
				var p00: Vector3 = rot * Vector3(lerpf(-half_w, half_w, u0), y0, 0.0)
				var p10: Vector3 = rot * Vector3(lerpf(-half_w, half_w, u1), y0, 0.0)
				var p11: Vector3 = rot * Vector3(lerpf(-half_w, half_w, u1), y1, 0.0)
				var p01: Vector3 = rot * Vector3(lerpf(-half_w, half_w, u0), y1, 0.0)
				st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
				st.set_uv(Vector2(u1, v0)); st.add_vertex(p10)
				st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
				st.set_uv(Vector2(u0, v0)); st.add_vertex(p00)
				st.set_uv(Vector2(u1, v1)); st.add_vertex(p11)
				st.set_uv(Vector2(u0, v1)); st.add_vertex(p01)
	st.generate_normals()
	return st.commit()
