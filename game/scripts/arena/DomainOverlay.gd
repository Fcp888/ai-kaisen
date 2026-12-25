extends Node3D
class_name DomainOverlay
## ChatGPT 白龙娘「算力碾压」—— 类似《咒术回战》五条悟「无量空处」的震撼领域展开效果！

var is_active: bool = false
var blend: float = 0.0
var dome: MeshInstance3D = null
var dome_mat: ShaderMaterial = null
var rings: Array[MeshInstance3D] = []
var black_hole: MeshInstance3D = null
var white_ring: MeshInstance3D = null
var shards: Array[MeshInstance3D] = []
var center_pos: Vector3 = Vector3.ZERO
var duration_left: float = 0.0
var total_duration: float = 5.5
var owner_fighter: Node = null
var tick_timer: float = 0.0
var time_acc: float = 0.0
var arena_ref: ArenaBuilder = null

func _ready() -> void:
	_build_domain_visuals()
	visible = false

func _build_domain_visuals() -> void:
	# 1. 吞没全场的巨大黑洞星空穹顶（无量空处核心视觉！）
	var sh := Shader.new()
	sh.code = """
shader_type spatial;
render_mode cull_front, unshaded, depth_draw_never;
uniform float u_time = 0.0;
uniform float u_blend = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

void fragment() {
	vec3 d = normalize(VERTEX);
	float phi = atan(d.z, d.x);
	float theta = acos(clamp(d.y, -1.0, 1.0));

	// 无限拉伸的星轨与极速 Token 光流！
	float streak1 = pow(max(0.0, sin(phi * 28.0 + u_time * 3.5 + sin(theta * 9.0) * 2.0)), 14.0);
	float streak2 = pow(max(0.0, cos(phi * 46.0 - u_time * 5.2 + theta * 5.0)), 18.0);
	float spiral = sin(theta * 14.0 - u_time * 4.5 + phi * 4.0) * 0.5 + 0.5;

	// 星点闪烁
	vec2 star_uv = floor(vec2(phi * 45.0, theta * 45.0));
	float st = step(0.968, hash(star_uv)) * (0.5 + 0.5 * sin(u_time * 9.0 + hash(star_uv + 3.1) * 25.0));

	vec3 void_col = vec3(0.01, 0.012, 0.045);
	vec3 cyan_flow = vec3(0.28, 0.86, 1.0) * streak1 * 2.2;
	vec3 violet_flow = vec3(0.76, 0.44, 1.0) * streak2 * 1.9;
	vec3 nebula = vec3(0.12, 0.25, 0.58) * spiral * 0.42;
	vec3 stars = vec3(0.95, 0.98, 1.0) * st * 2.6;

	// 赤道处强烈事件视界光带
	float horizon = exp(-pow(d.y * 5.5, 2.0));
	vec3 hglow = mix(vec3(0.35, 0.85, 1.0), vec3(0.95, 0.72, 1.0), 0.5 + 0.5 * sin(phi * 3.0 + u_time * 2.0)) * horizon * 1.45;

	ALBEDO = (void_col + cyan_flow + violet_flow + nebula + stars + hglow) * u_blend;
	ALPHA = u_blend;
}
"""
	dome_mat = ShaderMaterial.new()
	dome_mat.shader = sh
	dome = MeshInstance3D.new()
	var sp := SphereMesh.new()
	sp.radius = 48.0
	sp.height = 96.0
	sp.radial_segments = 64
	sp.rings = 32
	dome.mesh = sp
	dome.material_override = dome_mat
	add_child(dome)

	# 2. 悬停于空中的漆黑奇点 + 耀眼吸积白环！
	black_hole = MeshInstance3D.new()
	var bhm := SphereMesh.new()
	bhm.radius = 3.2
	bhm.height = 6.4
	var bmat := StandardMaterial3D.new()
	bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bmat.albedo_color = Color(0.0, 0.0, 0.0)
	black_hole.mesh = bhm
	black_hole.position = Vector3(0, 9.0, 0)
	black_hole.material_override = bmat
	add_child(black_hole)

	white_ring = MeshInstance3D.new()
	var wrm := TorusMesh.new()
	wrm.inner_radius = 3.35
	wrm.outer_radius = 4.6
	wrm.rings = 64
	wrm.ring_segments = 16
	var wmat := StandardMaterial3D.new()
	wmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wmat.albedo_color = Color(0.85, 0.96, 1.0)
	white_ring.mesh = wrm
	white_ring.position = Vector3(0, 9.0, 0)
	white_ring.material_override = wmat
	add_child(white_ring)

	# 3. 3 条高速倾斜旋转的算力轨道光环
	for i in range(3):
		var rm := MeshInstance3D.new()
		var t := TorusMesh.new()
		t.inner_radius = 8.5 + i * 5.2
		t.outer_radius = 8.75 + i * 5.2
		t.rings = 72
		t.ring_segments = 8
		var rmat := StandardMaterial3D.new()
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.albedo_color = Color(0.45, 0.90, 1.0) if i % 2 == 0 else Color(0.88, 0.52, 1.0)
		rm.mesh = t
		rm.position = Vector3(0, 4.5 + i * 2.1, 0)
		rm.rotation_degrees = Vector3(18 * (i - 1), i * 35, 22 * (1 - i))
		rm.material_override = rmat
		add_child(rm)
		rings.append(rm)

	# 4. 失重悬浮的精致算力晶体碎片（保持外环通透不遮挡镜头！）
	for i in range(34):
		var sm := MeshInstance3D.new()
		var bm := BoxMesh.new()
		var sz := randf_range(0.18, 0.48)
		bm.size = Vector3(sz, sz * randf_range(0.5, 2.0), sz * 0.20)
		var smat := StandardMaterial3D.new()
		smat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		smat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		smat.albedo_color = Color(0.38, 0.88, 1.0, 0.82) if i % 2 == 0 else Color(0.88, 0.56, 1.0, 0.80)
		sm.mesh = bm
		var ang := randf() * TAU
		var dist := randf_range(11.0, 24.5)
		sm.position = Vector3(cos(ang) * dist, randf_range(2.2, 13.0), sin(ang) * dist)
		sm.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		sm.material_override = smat
		add_child(sm)
		shards.append(sm)

func activate(caster: Node, center: Vector3, duration: float = 5.5) -> void:
	owner_fighter = caster
	center_pos = Vector3(center.x, 0.0, center.z)
	global_position = Vector3.ZERO
	black_hole.position = Vector3(center_pos.x, 9.5, center_pos.z)
	white_ring.position = Vector3(center_pos.x, 9.5, center_pos.z)
	duration_left = duration
	total_duration = duration
	tick_timer = 0.0
	is_active = true
	visible = true

func _process(delta: float) -> void:
	if not is_active and blend <= 0.001:
		return
	time_acc += delta
	if is_active:
		duration_left -= delta
		blend = minf(1.0, blend + delta * 3.8)
		tick_timer += delta
		if tick_timer >= 0.45:
			tick_timer = 0.0
			_apply_domain_pressure()
		if duration_left <= 0.0:
			_collapse_white_hole()
	else:
		blend = maxf(0.0, blend - delta * 2.5)
		if blend <= 0.001:
			visible = false

	if dome_mat:
		dome_mat.set_shader_parameter("u_time", time_acc)
		dome_mat.set_shader_parameter("u_blend", blend)
	if arena_ref:
		arena_ref.set_domain_blend(blend)
	white_ring.rotation.x += delta * 2.4
	white_ring.rotation.y += delta * 1.7
	for i in range(rings.size()):
		rings[i].rotation.y += delta * (1.2 + i * 0.45) * (1.0 if i % 2 == 0 else -1.0)
		rings[i].rotation.x += delta * 0.45
	for i in range(shards.size()):
		var s := shards[i]
		s.position.y += delta * (0.9 + float(i % 5) * 0.25)
		if s.position.y > 16.0:
			s.position.y = 0.6
		s.rotation.x += delta * 1.1
		s.rotation.y += delta * 1.4

func _apply_domain_pressure() -> void:
	if owner_fighter == null or not is_instance_valid(owner_fighter):
		return
	var arena := get_parent()
	if arena and arena.has_method("apply_domain_tick"):
		arena.apply_domain_tick(owner_fighter, 38.0, 0.55)

func _collapse_white_hole() -> void:
	is_active = false
	AudioManager.play("impact_domain", 2.0, 0.04)
	var arena := get_parent()
	if arena and arena.has_method("apply_domain_collapse") and owner_fighter != null and is_instance_valid(owner_fighter):
		arena.apply_domain_collapse(owner_fighter, 145.0)
