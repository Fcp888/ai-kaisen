extends Node3D
class_name DomainOverlay
## ChatGPT 白龙娘「算力碾压」—— 类似《咒术回战》五条悟「无量空处」的震撼领域展开效果（终极打磨版）！
## 升级点：白芯→冰蓝→紫罗兰扭曲吸积盘 / 向奇点聚拢的二进制 Token 脉冲光带穹顶 / 双层贴地数据阵法光环 /
##         外圈稀疏细长流光雨线（半径 > 9.5m 绝不糊镜头）/ 收束时白洞瞬时膨胀发光后坍缩消散！

var is_active: bool = false
var blend: float = 0.0
var dome: MeshInstance3D = null
var dome_mat: ShaderMaterial = null
var rings: Array[MeshInstance3D] = []
var black_hole: MeshInstance3D = null
var white_ring: MeshInstance3D = null
var accretion_disk: MeshInstance3D = null
var accretion_mat: ShaderMaterial = null
var ground_circles: Array[MeshInstance3D] = []
var ground_mats: Array[ShaderMaterial] = []
var rain_lines: Array[MeshInstance3D] = []
var rain_data: Array[Vector3] = []  # x: 角度, y: 半径, z: 当前高度
var collapse_flash: MeshInstance3D = null
var collapse_flash_mat: StandardMaterial3D = null
var collapse_t: float = -1.0
var orbit_root: Node3D = null
var shard_root: Node3D = null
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
	# 1. 吞没全场的巨大黑洞星空穹顶（无量空处核心视觉 + 向奇点聚拢的二进制 Token 脉冲光带 + 深空星云层次！）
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
	// 第二层缓慢流动的深空星云（丰富层次）
	float nebula2 = sin(theta * 7.0 + u_time * 1.6 - phi * 6.0) * sin(phi * 5.0 + u_time * 0.9) * 0.5 + 0.5;

	// 星点闪烁
	vec2 star_uv = floor(vec2(phi * 45.0, theta * 45.0));
	float st = step(0.968, hash(star_uv)) * (0.5 + 0.5 * sin(u_time * 9.0 + hash(star_uv + 3.1) * 25.0));

	// 高速向奇点聚拢的二进制 Token 脉冲光带（theta 方向不断上移 = 向顶部奇点汇聚！）
	float band = pow(max(0.0, sin(theta * 22.0 + u_time * 7.0)), 22.0);
	vec2 cell = vec2(floor(phi * 60.0), floor(theta * 26.0 + u_time * 4.2));
	float digit = step(0.55, hash(cell));            // 0/1 二进制跳变
	float digit_tw = 0.6 + 0.4 * sin(u_time * 12.0 + hash(cell + 7.7) * 20.0);
	vec3 token_pulse = vec3(0.45, 0.95, 1.0) * band * digit * digit_tw * 2.6;
	vec3 token_pulse2 = vec3(0.85, 0.55, 1.0) * pow(max(0.0, sin(theta * 15.0 + u_time * 5.0 + 2.1)), 24.0) * digit * 1.8;

	vec3 void_col = vec3(0.01, 0.012, 0.045);
	vec3 cyan_flow = vec3(0.28, 0.86, 1.0) * streak1 * 2.2;
	vec3 violet_flow = vec3(0.76, 0.44, 1.0) * streak2 * 1.9;
	vec3 nebula = vec3(0.12, 0.25, 0.58) * spiral * 0.42 + vec3(0.20, 0.10, 0.42) * nebula2 * 0.35;
	vec3 stars = vec3(0.95, 0.98, 1.0) * st * 2.6;

	// 赤道处强烈事件视界光带
	float horizon = exp(-pow(d.y * 5.5, 2.0));
	vec3 hglow = mix(vec3(0.35, 0.85, 1.0), vec3(0.95, 0.72, 1.0), 0.5 + 0.5 * sin(phi * 3.0 + u_time * 2.0)) * horizon * 1.45;

	ALBEDO = (void_col + cyan_flow + violet_flow + nebula + stars + hglow + token_pulse + token_pulse2) * u_blend;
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

	# 2. 悬停于空中的漆黑奇点 + 耀眼吸积白环 + 扭曲吸积盘（白芯 → 冰蓝 → 紫罗兰 → 透明渐变！）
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

	# 扭曲吸积盘：径向环形渐变 Shader（告别单调纯白圆环！）
	var ash := Shader.new()
	ash.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;
uniform float u_blend = 0.0;

void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	float ang = atan(c.y, c.x);
	// 扭曲旋涡流纹（越靠内旋转越快，模拟吸积剪切）
	float swirl = sin(ang * 6.0 - u_time * 5.0 + (1.0 - r) * 14.0) * 0.5 + 0.5;
	float swirl2 = sin(ang * 11.0 + u_time * 8.0 + r * 9.0) * 0.5 + 0.5;
	// 环形渐变：冰白芯 -> 冰蓝 -> 紫罗兰 -> 透明（克制 HDR 防止过曝白屏）
	vec3 col = vec3(0.76, 0.94, 1.0);
	col = mix(col, vec3(0.32, 0.78, 1.0), smoothstep(0.30, 0.56, r));
	col = mix(col, vec3(0.62, 0.30, 0.96), smoothstep(0.56, 0.86, r));
	float ring = smoothstep(0.28, 0.38, r) * (1.0 - smoothstep(0.78, 1.0, r));
	float energy = 0.50 + 0.35 * swirl + 0.18 * swirl2;
	ALBEDO = col * energy * 1.08;
	ALPHA = ring * energy * u_blend * 0.86;
}
"""
	accretion_mat = ShaderMaterial.new()
	accretion_mat.shader = ash
	accretion_disk = MeshInstance3D.new()
	var apm := PlaneMesh.new()
	apm.size = Vector2(15.0, 15.0)
	accretion_disk.mesh = apm
	accretion_disk.rotation_degrees = Vector3(76.0, 0.0, 0.0)
	accretion_disk.position = Vector3(0, 9.0, 0)
	accretion_disk.material_override = accretion_mat
	add_child(accretion_disk)

	# 收束白洞瞬时膨胀闪光球（平时隐藏）
	collapse_flash = MeshInstance3D.new()
	var cfm := SphereMesh.new()
	cfm.radius = 1.0
	cfm.height = 2.0
	collapse_flash_mat = StandardMaterial3D.new()
	collapse_flash_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	collapse_flash_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	collapse_flash_mat.albedo_color = Color(0.92, 0.98, 1.0, 0.0)
	collapse_flash.mesh = cfm
	collapse_flash.position = Vector3(0, 9.0, 0)
	collapse_flash.material_override = collapse_flash_mat
	collapse_flash.visible = false
	add_child(collapse_flash)

	# 3. 3 条高速倾斜旋转的算力轨道光环（挂在 orbit_root 上，激活时随领域中心移动）
	orbit_root = Node3D.new()
	add_child(orbit_root)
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
		orbit_root.add_child(rm)
		rings.append(rm)

	# 4. 失重悬浮的精致算力晶体碎片（保持外环通透不遮挡镜头！）
	shard_root = Node3D.new()
	add_child(shard_root)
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
		shard_root.add_child(sm)
		shards.append(sm)

	# 5. 贴地旋转的「数据阵法光环」×2（y=0.12，内外两圈反向旋转的符文刻度阵！）
	for i in range(2):
		var gsh := Shader.new()
		gsh.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_time = 0.0;
uniform float u_blend = 0.0;
uniform float u_dir = 1.0;
uniform vec4 u_col : source_color = vec4(0.40, 0.90, 1.0, 1.0);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

void fragment() {
	vec2 c = UV - 0.5;
	float r = length(c) * 2.0;
	float ang = atan(c.y, c.x) + u_time * u_dir;
	// 多重同心刻度环
	float ring_a = 1.0 - smoothstep(0.0, 0.020, abs(r - 0.62) - 0.012);
	float ring_b = 1.0 - smoothstep(0.0, 0.020, abs(r - 0.86) - 0.010);
	float ring_c = 1.0 - smoothstep(0.0, 0.016, abs(r - 0.40) - 0.008);
	// 旋转符文刻度块（数据阵法感）
	float seg = floor((ang / 6.28318 + 0.5) * 48.0);
	float tick = step(0.35, hash(vec2(seg, floor(r * 8.0))));
	float tick_band = smoothstep(0.55, 0.60, r) * (1.0 - smoothstep(0.80, 0.86, r));
	// 放射状细线
	float spokes = pow(max(0.0, sin(ang * 12.0)), 18.0) * smoothstep(0.30, 0.45, r) * (1.0 - smoothstep(0.86, 0.95, r)) * 0.6;
	float glow = ring_a + ring_b + ring_c + tick * tick_band * (0.6 + 0.4 * sin(u_time * 6.0 + seg)) + spokes;
	ALBEDO = u_col.rgb * (1.2 + glow);
	ALPHA = clamp(glow, 0.0, 1.0) * u_blend * 0.9;
}
"""
		var gmat := ShaderMaterial.new()
		gmat.shader = gsh
		gmat.set_shader_parameter("u_dir", 1.0 if i == 0 else -0.7)
		gmat.set_shader_parameter("u_col", Color(0.40, 0.90, 1.0) if i == 0 else Color(0.82, 0.48, 1.0))
		var gc := MeshInstance3D.new()
		var gpm := PlaneMesh.new()
		gpm.size = Vector2(26.0 + i * 9.0, 26.0 + i * 9.0)
		gc.mesh = gpm
		gc.position = Vector3(0, 0.12 + i * 0.025, 0)
		gc.material_override = gmat
		add_child(gc)
		ground_circles.append(gc)
		ground_mats.append(gmat)

	# 6. 外圈稀疏细长的 3D 垂直流光雨线（半径 > 9.5m，绝不糊在相机脸上！）
	for i in range(26):
		var lm := MeshInstance3D.new()
		var lb := BoxMesh.new()
		lb.size = Vector3(0.055, randf_range(1.8, 3.6), 0.055)
		var lmat := StandardMaterial3D.new()
		lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		lmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		lmat.albedo_color = Color(0.42, 0.90, 1.0, 0.55) if i % 2 == 0 else Color(0.85, 0.55, 1.0, 0.50)
		lm.mesh = lb
		lm.material_override = lmat
		var ang := randf() * TAU
		var dist := randf_range(9.6, 23.5)
		var h := randf_range(0.5, 14.0)
		lm.position = Vector3(cos(ang) * dist, h, sin(ang) * dist)
		add_child(lm)
		rain_lines.append(lm)
		rain_data.append(Vector3(ang, dist, h))

func activate(caster: Node, center: Vector3, duration: float = 5.5) -> void:
	owner_fighter = caster
	center_pos = Vector3(center.x, 0.0, center.z)
	global_position = Vector3.ZERO
	black_hole.position = Vector3(center_pos.x, 9.5, center_pos.z)
	white_ring.position = Vector3(center_pos.x, 9.5, center_pos.z)
	accretion_disk.position = Vector3(center_pos.x, 9.5, center_pos.z)
	collapse_flash.position = Vector3(center_pos.x, 9.5, center_pos.z)
	orbit_root.position = Vector3(center_pos.x, 0.0, center_pos.z)
	shard_root.position = Vector3(center_pos.x, 0.0, center_pos.z)
	for i in range(ground_circles.size()):
		ground_circles[i].position = Vector3(center_pos.x, 0.12 + i * 0.025, center_pos.z)
	for i in range(rain_lines.size()):
		var rd := rain_data[i]
		rain_lines[i].position = Vector3(center_pos.x + cos(rd.x) * rd.y, rd.z, center_pos.z + sin(rd.x) * rd.y)
	duration_left = duration
	total_duration = duration
	tick_timer = 0.0
	collapse_t = -1.0
	collapse_flash.visible = false
	is_active = true
	visible = true

func _process(delta: float) -> void:
	if not is_active and blend <= 0.001 and collapse_t < 0.0:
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
		if blend <= 0.001 and collapse_t < 0.0:
			visible = false

	if dome_mat:
		dome_mat.set_shader_parameter("u_time", time_acc)
		dome_mat.set_shader_parameter("u_blend", blend)
	if accretion_mat:
		accretion_mat.set_shader_parameter("u_time", time_acc)
		accretion_mat.set_shader_parameter("u_blend", blend)
	for i in range(ground_mats.size()):
		ground_mats[i].set_shader_parameter("u_time", time_acc)
		ground_mats[i].set_shader_parameter("u_blend", blend)
	if arena_ref:
		arena_ref.set_domain_blend(blend)

	# 吸积盘与白环持续旋涡
	white_ring.rotation.x += delta * 2.4
	white_ring.rotation.y += delta * 1.7
	accretion_disk.rotation.y += delta * 0.8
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
	# 流光雨线缓慢上升循环 + 呼吸闪烁
	for i in range(rain_lines.size()):
		var rd := rain_data[i]
		rd.z += delta * (1.6 + float(i % 4) * 0.5)
		if rd.z > 15.5:
			rd.z = 0.4
		rain_data[i] = rd
		var lm := rain_lines[i]
		lm.position = Vector3(center_pos.x + cos(rd.x) * rd.y, rd.z, center_pos.z + sin(rd.x) * rd.y)
		var lmat := lm.material_override as StandardMaterial3D
		if lmat:
			var base_a := 0.55 if i % 2 == 0 else 0.50
			lmat.albedo_color.a = base_a * blend * (0.6 + 0.4 * sin(time_acc * 5.0 + float(i) * 1.7))

	# 收束白洞：瞬时膨胀发光后坍缩消散！
	if collapse_t >= 0.0:
		collapse_t += delta
		var t := collapse_t
		if t <= 0.35:
			# 膨胀发光阶段
			var k := t / 0.35
			collapse_flash.visible = true
			collapse_flash.scale = Vector3.ONE * (1.0 + k * 13.0)
			collapse_flash_mat.albedo_color.a = 0.95 * blend
			white_ring.scale = Vector3.ONE * (1.0 + k * 0.9)
			black_hole.scale = Vector3.ONE * (1.0 - k * 0.55)
		elif t <= 0.75:
			# 坍缩消散阶段
			var k2 := (t - 0.35) / 0.4
			collapse_flash.scale = Vector3.ONE * (14.0 * (1.0 - k2) + 0.05)
			collapse_flash_mat.albedo_color.a = 0.95 * (1.0 - k2)
			white_ring.scale = Vector3.ONE * maxf(0.05, 1.9 * (1.0 - k2))
			black_hole.scale = Vector3.ONE * maxf(0.02, 0.45 * (1.0 - k2))
		else:
			collapse_t = -1.0
			collapse_flash.visible = false
			white_ring.scale = Vector3.ONE
			black_hole.scale = Vector3.ONE
			if not is_active and blend <= 0.001:
				visible = false

func _apply_domain_pressure() -> void:
	if owner_fighter == null or not is_instance_valid(owner_fighter):
		return
	var arena := get_parent()
	if arena and arena.has_method("apply_domain_tick"):
		arena.apply_domain_tick(owner_fighter, 38.0, 0.55)

func _collapse_white_hole() -> void:
	is_active = false
	collapse_t = 0.0  # 触发白洞瞬时膨胀发光 -> 坍缩消散动画
	AudioManager.play("impact_domain", 2.0, 0.04)
	var arena := get_parent()
	if arena and arena.has_method("apply_domain_collapse") and owner_fighter != null and is_instance_valid(owner_fighter):
		arena.apply_domain_collapse(owner_fighter, 145.0)
