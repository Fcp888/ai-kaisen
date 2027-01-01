extends RefCounted
## 赛场外缘/非交战环带程序化浅水波纹环带装饰（参考 gdq3d:Water3DDemo, MIT）。
## 仅视觉 MeshInstance3D（零碰撞体、零外部贴图、零 Timer/Tween），不遮挡地面与跑酷路线；
## 无头模式、低配模式或移动端自动跳过（0 GPU 开销）。

const WATER_SHADER: Shader = preload("res://shaders/water_ripple_pool.gdshader")
const StageThemes = preload("res://scripts/arena/builder/StageThemes.gd")

const WATER_Y: float = 0.018
const RADIAL_SEGMENTS: int = 72
const RING_SUBDIVS: int = 3


static func can_spawn(arena: ArenaBuilder) -> bool:
	if arena == null or arena.stage_root == null:
		return false
	if DisplayServer.get_name() == "headless":
		return false
	return not (arena._decor_lightweight() or OS.has_feature("mobile"))


static func build_stage_water(arena: ArenaBuilder) -> MeshInstance3D:
	if not can_spawn(arena):
		return null

	var cfg: Dictionary = _stage_water_config(arena._stage_mode)
	if cfg.is_empty():
		return null

	var radius: float = maxf(8.0, arena.arena_radius)
	var inner_r: float = radius * float(cfg["inner_ratio"])
	var outer_r: float = maxf(inner_r + 1.2, radius - float(cfg["outer_margin"]))

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = WATER_SHADER
	mat.set_shader_parameter("shallow_color", cfg["shallow_color"])
	mat.set_shader_parameter("foam_color", cfg["foam_color"])
	mat.set_shader_parameter("wave_speed", float(cfg["wave_speed"]))
	mat.set_shader_parameter("ripple_density", float(cfg["ripple_density"]))
	mat.set_shader_parameter("caustic_intensity", float(cfg["caustic_intensity"]))
	mat.set_shader_parameter("base_alpha", float(cfg["base_alpha"]))
	mat.set_shader_parameter("u_dim", 1.0)

	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = str(cfg["node_name"])
	mi.mesh = _build_ring_mesh(inner_r, outer_r, RADIAL_SEGMENTS, RING_SUBDIVS)
	mi.material_override = mat
	mi.position = Vector3(0.0, WATER_Y, 0.0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 1.5

	arena.stage_root.add_child(mi)
	arena._register_far_decor(mi)
	return mi


static func _stage_water_config(mode: int) -> Dictionary:
	match mode:
		StageThemes.BAMBOO_VALLEY:
			# 青竹林谷：翡翠浅溪光圈
			return {
				"node_name": "StageWaterPool_Bamboo",
				"inner_ratio": 0.81,
				"outer_margin": 0.22,
				"shallow_color": Vector3(0.14, 0.72, 0.54),
				"foam_color": Vector3(0.76, 0.98, 0.88),
				"wave_speed": 0.95,
				"ripple_density": 9.5,
				"caustic_intensity": 0.68,
				"base_alpha": 0.42,
			}
		StageThemes.FROST_CITADEL:
			# 玄冰剑阁：玄冰镜面寒池环带
			return {
				"node_name": "StageWaterPool_Frost",
				"inner_ratio": 0.81,
				"outer_margin": 0.22,
				"shallow_color": Vector3(0.24, 0.70, 0.96),
				"foam_color": Vector3(0.88, 0.97, 1.0),
				"wave_speed": 0.72,
				"ripple_density": 8.0,
				"caustic_intensity": 0.78,
				"base_alpha": 0.40,
			}
		StageThemes.STAR_TEMPLE:
			# 星海神殿：星河水镜外环（避开外圈大理石高台）
			return {
				"node_name": "StageWaterPool_Star",
				"inner_ratio": 0.855,
				"outer_margin": 0.22,
				"shallow_color": Vector3(0.22, 0.44, 0.92),
				"foam_color": Vector3(0.84, 0.82, 1.0),
				"wave_speed": 0.85,
				"ripple_density": 11.0,
				"caustic_intensity": 0.72,
				"base_alpha": 0.38,
			}
		_:
			return {}


static func _build_ring_mesh(inner_r: float, outer_r: float, segs: int, rings: int) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for ir: int in range(rings):
		var v0: float = float(ir) / float(rings)
		var v1: float = float(ir + 1) / float(rings)
		var r0: float = lerpf(inner_r, outer_r, v0)
		var r1: float = lerpf(inner_r, outer_r, v1)
		for iseg: int in range(segs):
			var u0: float = float(iseg) / float(segs)
			var u1: float = float(iseg + 1) / float(segs)
			var a0: float = TAU * u0
			var a1: float = TAU * u1
			var c0: float = cos(a0)
			var s0: float = sin(a0)
			var c1: float = cos(a1)
			var s1: float = sin(a1)

			var p00: Vector3 = Vector3(c0 * r0, 0.0, s0 * r0)
			var p10: Vector3 = Vector3(c0 * r1, 0.0, s0 * r1)
			var p11: Vector3 = Vector3(c1 * r1, 0.0, s1 * r1)
			var p01: Vector3 = Vector3(c1 * r0, 0.0, s1 * r0)

			# Godot 4 顺时针绕序朝上 (+Y)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(u0, v0))
			st.add_vertex(p00)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(u0, v1))
			st.add_vertex(p10)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(u1, v1))
			st.add_vertex(p11)

			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(u0, v0))
			st.add_vertex(p00)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(u1, v1))
			st.add_vertex(p11)
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(u1, v0))
			st.add_vertex(p01)
	st.index()
	return st.commit()
