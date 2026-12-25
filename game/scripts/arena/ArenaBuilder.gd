extends Node3D
class_name ArenaBuilder
## 1:30 巨大圆形角斗场生成器（直径 51m / 半径 25.5m，黄昏星穹科技古风角斗场）

var arena_radius: float = GameState.ARENA_RADIUS
var world_env: WorldEnvironment = null
var sun_light: DirectionalLight3D = null
var barrier_mat: ShaderMaterial = null
var floor_mat: ShaderMaterial = null
var pillars: Array[Node3D] = []
var ring_ornaments: Array[MeshInstance3D] = []
var time_acc: float = 0.0

func _ready() -> void:
	_build_environment()
	_build_floor()
	_build_boundary_wall()
	_build_colosseum_architecture()
	_build_floating_rings()

func _build_environment() -> void:
	world_env = WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.03, 0.05, 0.14)
	sky_mat.sky_horizon_color = Color(0.16, 0.14, 0.30)
	sky_mat.ground_bottom_color = Color(0.03, 0.03, 0.07)
	sky_mat.ground_horizon_color = Color(0.10, 0.09, 0.18)
	sky_mat.sun_angle_max = 22.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.52
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 0.96
	env.glow_enabled = true
	env.glow_intensity = 0.42
	env.glow_strength = 0.78
	env.glow_bloom = 0.06
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_ADDITIVE
	env.fog_enabled = true
	env.fog_light_color = Color(0.08, 0.10, 0.22)
	env.fog_density = 0.0042
	world_env.environment = env
	add_child(world_env)

	# 主日光（电影级斜逆光，突出立体感、绝不过曝！）
	sun_light = DirectionalLight3D.new()
	sun_light.rotation_degrees = Vector3(-42.0, 32.0, 0.0)
	sun_light.light_color = Color(1.0, 0.93, 0.85)
	sun_light.light_energy = 1.28
	sun_light.shadow_enabled = true
	sun_light.shadow_blur = 1.5
	sun_light.directional_shadow_max_distance = 80.0
	add_child(sun_light)

	# 补光（冷蓝侧光凸显人物与质感）
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-24.0, -148.0, 0.0)
	rim.light_color = Color(0.55, 0.72, 1.0)
	rim.light_energy = 0.95
	add_child(rim)

func _build_floor() -> void:
	# 物理碰撞地板（大圆盘）
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = arena_radius + 1.5
	cyl.height = 1.0
	col.shape = cyl
	col.position.y = -0.5
	body.add_child(col)
	add_child(body)

	# 自定义 GLSL 地板着色器（严格使用世界坐标 wpos.xz，同心星环刻度绝不变形！）
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
uniform float arena_radius = 25.5;
uniform float u_time = 0.0;
uniform float u_domain = 0.0;
varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f*f*(3.0-2.0*f);
	return mix(mix(hash(i), hash(i+vec2(1,0)), f.x), mix(hash(i+vec2(0,1)), hash(i+vec2(1,1)), f.x), f.y);
}

void fragment() {
	vec2 p = wpos.xz;
	float r = length(p);
	float ang = atan(p.y, p.x);

	// 精致暖灰蓝石砖 + 棋盘微反差（清晰呈现 1:30 巨大移动速度感与空间距离！）
	float n1 = noise(p * 0.45);
	float n2 = noise(p * 2.1);
	float tile_r = abs(fract(r * 0.35) - 0.5);
	float tile_a = abs(fract(ang * 16.0 / 6.28318) - 0.5);
	float checker = mod(floor(r * 0.35) + floor((ang + 3.14159) * 8.0 / 6.28318), 2.0);
	float seam = smoothstep(0.032, 0.0, tile_r) * 0.45 + smoothstep(0.025, 0.0, tile_a) * smoothstep(2.5, 6.0, r) * 0.30;

	vec3 base_day = mix(vec3(0.042, 0.056, 0.105), vec3(0.082, 0.102, 0.168), n1 * 0.55 + checker * 0.35 + n2 * 0.10);
	base_day -= vec3(seam * 0.032);

	// 刀锋般锐利的发光同心战术刻度环 + 中心八芒星决斗阵 + 边界脉冲警戒圈
	float ring1 = smoothstep(0.11, 0.0, abs(r - 4.0));
	float ring2 = smoothstep(0.09, 0.0, abs(r - 12.5));
	float ring3 = smoothstep(0.09, 0.0, abs(r - 19.5));
	float edge = smoothstep(0.32, 0.0, abs(r - (arena_radius - 0.55)));
	float spokes = smoothstep(0.012, 0.0, abs(sin(ang * 6.0))) * smoothstep(4.0, 4.8, r) * smoothstep(arena_radius - 0.3, arena_radius - 1.5, r) * 0.38;
	float star_center = smoothstep(0.08, 0.0, abs(sin(ang * 4.0) * 1.9 - (r - 2.0))) * smoothstep(4.4, 0.0, r);

	vec3 glow_col = vec3(0.18, 0.62, 1.0) * (ring1 * 0.95 + ring2 * 0.55 + ring3 * 0.45 + spokes + star_center * 0.90);
	glow_col += vec3(0.72, 0.32, 1.0) * edge * (1.05 + 0.3 * sin(u_time * 3.0 + ang * 8.0));

	if (u_domain > 0.001) {
		float wave = 0.5 + 0.5 * sin(r * 1.5 - u_time * 6.0 + sin(ang * 6.0) * 2.0);
		vec3 void_base = mix(vec3(0.01, 0.015, 0.05), vec3(0.08, 0.16, 0.42), wave * 0.5);
		float grid_v = smoothstep(0.08, 0.0, abs(fract(r * 0.45 - u_time * 0.9) - 0.5));
		vec3 void_em = vec3(0.45, 0.90, 1.0) * grid_v * 1.6 + vec3(0.90, 0.52, 1.0) * edge * 2.1;
		base_day = mix(base_day, void_base, u_domain);
		glow_col = mix(glow_col, void_em, u_domain);
	}

	ALBEDO = base_day;
	ROUGHNESS = mix(0.34, 0.58, n2);
	METALLIC = 0.25;
	EMISSION = glow_col;
}
"""
	floor_mat = ShaderMaterial.new()
	floor_mat.shader = shader
	floor_mat.set_shader_parameter("arena_radius", arena_radius)

	var disc := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = arena_radius + 1.0
	mesh.bottom_radius = arena_radius + 2.8
	mesh.height = 1.6
	mesh.radial_segments = 96
	disc.mesh = mesh
	disc.position.y = -0.8
	disc.material_override = floor_mat
	add_child(disc)

	# 外圈石质平台阶梯（增强宏伟角斗场尺度感）
	var rim_mesh := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = arena_radius - 0.1
	torus.outer_radius = arena_radius + 2.2
	torus.rings = 72
	torus.ring_segments = 16
	var stone := StandardMaterial3D.new()
	stone.albedo_color = Color(0.12, 0.14, 0.22)
	stone.roughness = 0.55
	stone.metallic = 0.35
	rim_mesh.mesh = torus
	rim_mesh.scale.y = 0.55
	rim_mesh.position.y = 0.15
	rim_mesh.material_override = stone
	add_child(rim_mesh)

func _build_boundary_wall() -> void:
	# 半透明六边形能量边界墙（提醒战斗范围）
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_disabled, blend_add, unshaded, depth_draw_never;
uniform float u_time = 0.0;
void fragment() {
	float h = UV.y;
	float fade = pow(1.0 - h, 2.2) * 0.55;
	float band = smoothstep(0.08, 0.0, abs(fract(UV.x * 24.0) - 0.5));
	float scan = 0.65 + 0.35 * sin(h * 26.0 - u_time * 3.0);
	vec3 col = mix(vec3(0.25, 0.68, 1.0), vec3(0.82, 0.35, 1.0), h);
	ALBEDO = col * (0.4 + 0.6 * band) * scan;
	ALPHA = clamp(fade * (0.38 + 0.62 * band), 0.0, 0.48);
}
"""
	barrier_mat = ShaderMaterial.new()
	barrier_mat.shader = sh

	var wall := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = arena_radius
	cyl.bottom_radius = arena_radius
	cyl.height = 5.5
	cyl.radial_segments = 96
	cyl.cap_top = false
	cyl.cap_bottom = false
	wall.mesh = cyl
	wall.position.y = 2.75
	wall.material_override = barrier_mat
	add_child(wall)

func _build_colosseum_architecture() -> void:
	# 环形多层角斗场看台与 16 根发光石柱（远景参考物让走位速度感超强！）
	var pillar_mat := StandardMaterial3D.new()
	pillar_mat.albedo_color = Color(0.14, 0.16, 0.25)
	pillar_mat.roughness = 0.5
	pillar_mat.metallic = 0.4

	var gem_mat := StandardMaterial3D.new()
	gem_mat.albedo_color = Color(0.35, 0.80, 1.0)
	gem_mat.emission_enabled = true
	gem_mat.emission = Color(0.30, 0.72, 1.0)
	gem_mat.emission_energy_multiplier = 2.6

	var count := 16
	for i in range(count):
		var ang := TAU * float(i) / float(count)
		var r := arena_radius + 3.4
		var holder := Node3D.new()
		holder.position = Vector3(cos(ang) * r, 0.0, sin(ang) * r)
		holder.rotation.y = -ang

		# 石柱本体
		var p := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.72
		cm.bottom_radius = 1.02
		var h := 13.5 if i % 2 == 0 else 8.5
		cm.height = h
		cm.radial_segments = 8
		p.mesh = cm
		p.position.y = h * 0.5
		p.material_override = pillar_mat
		holder.add_child(p)

		# 柱顶发光晶核（形成宏伟圆环天际线）
		var gem := MeshInstance3D.new()
		var gm := SphereMesh.new()
		gm.radius = 0.65
		gm.height = 1.3
		gm.radial_segments = 6
		gm.rings = 3
		gem.mesh = gm
		gem.position.y = h + 1.3
		gem.material_override = gem_mat
		holder.add_child(gem)

		add_child(holder)
		pillars.append(holder)

	# 外围环形观众看台（真正的中空石块弧环，不遮挡地板和天际线！）
	for tier in range(3):
		var segs := 32
		var r_tier := arena_radius + 7.2 + tier * 5.2
		var h_tier := 2.4 + tier * 2.5
		var sm := StandardMaterial3D.new()
		sm.albedo_color = Color(0.11 + tier * 0.02, 0.13 + tier * 0.02, 0.22 + tier * 0.025)
		sm.roughness = 0.68
		sm.metallic = 0.18
		var bm := BoxMesh.new()
		bm.size = Vector3(TAU * r_tier / segs * 0.96, h_tier, 3.6)
		for i in range(segs):
			var ang := TAU * float(i) / float(segs)
			var blk := MeshInstance3D.new()
			blk.mesh = bm
			blk.position = Vector3(cos(ang) * r_tier, h_tier * 0.5 - 0.4, sin(ang) * r_tier)
			blk.rotation.y = -ang + PI * 0.5
			blk.material_override = sm
			add_child(blk)

	# 高空环形灯光灯带（让圆形角斗场轮廓分明如史诗剧场）
	var halo := MeshInstance3D.new()
	var ht := TorusMesh.new()
	ht.inner_radius = arena_radius + 5.5
	ht.outer_radius = arena_radius + 6.1
	ht.rings = 96
	ht.ring_segments = 12
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(0.45, 0.65, 1.0)
	hmat.emission_enabled = true
	hmat.emission = Color(0.45, 0.68, 1.0)
	hmat.emission_energy_multiplier = 2.0
	halo.mesh = ht
	halo.position.y = 22.5
	halo.material_override = hmat
	add_child(halo)
	ring_ornaments.append(halo)

func _build_floating_rings() -> void:
	# 天穹中缓缓旋转的巨型星环（增强史诗科技角斗场氛围）
	for i in range(2):
		var m := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 18.0 + i * 9.0
		t.outer_radius = 18.28 + i * 9.0
		t.rings = 96
		t.ring_segments = 8
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.55, 0.72, 1.0) if i == 0 else Color(0.85, 0.45, 1.0)
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 2.2
		m.mesh = t
		m.position.y = 24.0 + i * 5.0
		m.rotation_degrees = Vector3(14.0 if i == 0 else -18.0, 0.0, 9.0 if i == 0 else -12.0)
		m.material_override = mat
		add_child(m)
		ring_ornaments.append(m)

func set_domain_blend(blend: float) -> void:
	if floor_mat:
		floor_mat.set_shader_parameter("u_domain", clampf(blend, 0.0, 1.0))
	if sun_light:
		sun_light.light_energy = lerpf(1.28, 0.16, blend)
	if world_env and world_env.environment:
		world_env.environment.ambient_light_energy = lerpf(0.52, 0.24, blend)
		world_env.environment.fog_light_color = Color(0.14, 0.16, 0.32).lerp(Color(0.01, 0.02, 0.08), blend)

func _process(delta: float) -> void:
	time_acc += delta
	if floor_mat:
		floor_mat.set_shader_parameter("u_time", time_acc)
	if barrier_mat:
		barrier_mat.set_shader_parameter("u_time", time_acc)
	for i in range(ring_ornaments.size()):
		ring_ornaments[i].rotation.y += delta * (0.08 if i % 2 == 0 else -0.06)
