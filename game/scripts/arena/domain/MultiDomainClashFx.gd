extends RefCounted
## 三重/四重领域对抗专属 3D 视觉特效与公平结算数学助手。
## 3人：三角共振（3扇区地面裂隙 + 三角阵印 + 3道角色色汇聚电弧 + 旋转干涉环核心）。
## 4人：四极湮灭（4象限十字裂隙 + 四方封印 + 4道汇聚电弧 + 高频脉动核心 + 临界碎裂火花）。

const MAX_PARTICIPANTS: int = 4
const WIN_THRESHOLD_3: float = 0.50
const WIN_THRESHOLD_4: float = 0.42
const WIN_LEAD_MARGIN: float = 0.10
const TRIPLE_INSTABILITY_RATE: float = 0.22
const QUAD_INSTABILITY_RATE: float = 0.30
const CORE_HEIGHT: float = 1.85
const SPARK_COUNT: int = 12
const ARC_SHADER_PATH: String = "res://assets/vfx_shaders/batch3/lightning_arc.gdshader"

var root_node: Node3D = null
var rift_nodes: Array[MeshInstance3D] = []; var rift_mats: Array[StandardMaterial3D] = []
var chord_nodes: Array[MeshInstance3D] = []; var chord_mats: Array[StandardMaterial3D] = []
var ray_nodes: Array[MeshInstance3D] = []; var ray_mats: Array[StandardMaterial3D] = []
var tether_arcs: Array[MeshInstance3D] = []; var tether_mats: Array[ShaderMaterial] = []
var core_root: Node3D = null; var core_orb: MeshInstance3D = null; var core_mat: StandardMaterial3D = null
var core_outer_orb: MeshInstance3D = null; var core_outer_mat: StandardMaterial3D = null
var ring_nodes: Array[MeshInstance3D] = []; var ring_mats: Array[StandardMaterial3D] = []
var warning_sparks: MultiMeshInstance3D = null; var warning_spark_mat: StandardMaterial3D = null
var _active_count: int = 0; var _colors: Array[Color] = []
var _radius: float = GameState.DOMAIN_RADIUS_OPEN; var _shatter_active: bool = false


static func rebalance_shares_on_join(existing: PackedFloat32Array, new_count: int) -> PackedFloat32Array:
	var n: int = clampi(new_count, 2, MAX_PARTICIPANTS)
	var out: PackedFloat32Array = PackedFloat32Array()
	out.resize(n)
	if existing.size() != n - 1:
		var eq: float = 1.0 / float(n)
		for i: int in range(n):
			out[i] = eq
		return out
	var entry: float = 1.0 / float(n)
	var keep: float = 1.0 - entry
	var total: float = entry
	for i: int in range(n - 1):
		var v: float = existing[i] if is_finite(existing[i]) and existing[i] > 0.0 else (1.0 / float(n - 1))
		out[i] = v * keep
		total += out[i]
	out[n - 1] = entry
	if total > 0.0001:
		for i: int in range(n):
			out[i] = out[i] / total
	return out


static func apply_pressure_to_shares(shares: PackedFloat32Array, idx: int, delta_share: float) -> PackedFloat32Array:
	var n: int = shares.size()
	if n < 2 or idx < 0 or idx >= n or not is_finite(delta_share) or delta_share <= 0.0:
		return shares
	var out: PackedFloat32Array = shares.duplicate()
	var gain: float = clampf(delta_share, 0.0, 0.25)
	var other_sum: float = 0.0
	for i: int in range(n):
		if i != idx:
			other_sum += maxf(0.0, out[i] - 0.05)
	var actual: float = minf(gain, other_sum)
	if actual <= 0.0001:
		return out
	out[idx] += actual
	for i: int in range(n):
		if i != idx and other_sum > 0.0001:
			out[i] -= actual * (maxf(0.0, out[i] - 0.05) / other_sum)
	var sum: float = 0.0
	for i: int in range(n):
		out[i] = maxf(0.05, out[i]) if is_finite(out[i]) else (1.0 / float(n))
		sum += out[i]
	if sum > 0.0001:
		for i: int in range(n):
			out[i] = out[i] / sum
	return out


static func evaluate_resolution(participants: Array[Dictionary], clash_count: int) -> Dictionary:
	var n: int = participants.size()
	if n < 2:
		return {"winner_idx": -1, "collapse": true, "top_share": 0.0, "lead": 0.0}
	var best_idx: int = -1
	var best_s: float = -1.0
	var second_s: float = -1.0
	for i: int in range(n):
		var s: float = float(participants[i].get("share", 0.0))
		if not is_finite(s):
			s = 0.0
		if s > best_s:
			second_s = best_s
			best_s = s
			best_idx = i
		elif s > second_s:
			second_s = s
	var threshold: float = WIN_THRESHOLD_4 if clash_count >= 4 else WIN_THRESHOLD_3
	var lead: float = best_s - maxf(0.0, second_s)
	var decisive: bool = best_idx >= 0 and best_s >= threshold and lead >= WIN_LEAD_MARGIN
	return {"winner_idx": best_idx if decisive else -1, "collapse": not decisive, "top_share": best_s, "lead": lead}


static func format_clash_title(clash_count: int, instability: float, time_left: float) -> String:
	var critical: bool = (clash_count >= 4 and (instability >= 0.58 or time_left <= 1.5)) or (instability >= 0.72 or time_left <= 1.2)
	if clash_count >= 4:
		return "四重领域坍缩临界" if critical else "四重领域对抗"
	return "三重领域坍缩临界" if critical else "三重领域对抗"


static func radial_knockback_dir(pos: Vector3, center: Vector3, idx: int, count: int) -> Vector3:
	var away: Vector3 = pos - center
	away.y = 0.0
	if away.is_finite() and away.length_squared() > 0.04:
		return away.normalized()
	var angle: float = TAU * float(idx) / float(maxi(count, 1))
	return Vector3(cos(angle), 0.0, sin(angle))


static func _boost_arc_color(c: Color) -> Color:
	return Color.from_hsv(c.h, clampf(c.s * 1.25 + 0.08, 0.0, 1.0), clampf(c.v * 1.10, 0.0, 1.0), 1.0)

func _sample_smooth_color(phase: float) -> Color:
	var n: int = _colors.size()
	if n <= 0:
		return Color(0.88, 0.84, 0.74)
	if n == 1:
		return _colors[0]
	var wrapped: float = fposmod(phase, float(n))
	var idx_a: int = int(floor(wrapped)) % n
	var idx_b: int = (idx_a + 1) % n
	var t: float = smoothstep(0.0, 1.0, wrapped - floor(wrapped))
	return _colors[idx_a].lerp(_colors[idx_b], t)


func _make_add_mat(col: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_color = col
	return mat

func _add_mesh(parent: Node3D, label: String, mesh: Mesh, mat: Material, vis: bool = false) -> MeshInstance3D:
	var node: MeshInstance3D = MeshInstance3D.new()
	node.name = label; node.mesh = mesh; node.material_override = mat
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; node.visible = vis
	parent.add_child(node)
	return node


func build(canopy: Node3D, initial_radius: float) -> void:
	_radius = initial_radius
	root_node = Node3D.new()
	root_node.name = "MultiClashFxRoot"
	root_node.visible = false
	canopy.add_child(root_node)

	var rift_mesh: BoxMesh = BoxMesh.new(); rift_mesh.size = Vector3(1.0, 0.03, 0.34)
	var chord_mesh: BoxMesh = BoxMesh.new(); chord_mesh.size = Vector3(1.0, 0.035, 0.24)
	var ray_mesh: BoxMesh = BoxMesh.new(); ray_mesh.size = Vector3(1.0, 0.025, 0.65)
	for i: int in range(MAX_PARTICIPANTS):
		var rm: StandardMaterial3D = _make_add_mat(Color(1.0, 0.92, 0.65, 0.85))
		rift_mats.append(rm); rift_nodes.append(_add_mesh(root_node, "MultiRift%d" % i, rift_mesh, rm))
		var cm: StandardMaterial3D = _make_add_mat(Color(1.0, 0.86, 0.45, 0.78))
		chord_mats.append(cm); chord_nodes.append(_add_mesh(root_node, "MultiChord%d" % i, chord_mesh, cm))
		var ym: StandardMaterial3D = _make_add_mat(Color(0.5, 0.85, 1.0, 0.42))
		ray_mats.append(ym); ray_nodes.append(_add_mesh(root_node, "MultiSectorRay%d" % i, ray_mesh, ym))

	core_root = Node3D.new(); core_root.name = "ResonanceCore"; core_root.position = Vector3(0.0, CORE_HEIGHT, 0.0)
	root_node.add_child(core_root)
	var orb_mesh: SphereMesh = SphereMesh.new()
	orb_mesh.radius = 0.56; orb_mesh.height = 1.12; orb_mesh.radial_segments = 24; orb_mesh.rings = 14
	core_mat = _make_add_mat(Color(0.95, 0.92, 0.86, 0.82))
	core_orb = _add_mesh(core_root, "CoreOrb", orb_mesh, core_mat, true)
	var outer_mesh: SphereMesh = SphereMesh.new()
	outer_mesh.radius = 0.98; outer_mesh.height = 1.96; outer_mesh.radial_segments = 24; outer_mesh.rings = 14
	core_outer_mat = _make_add_mat(Color(0.76, 0.84, 0.96, 0.36))
	core_outer_orb = _add_mesh(core_root, "CoreOuterHalo", outer_mesh, core_outer_mat, true)

	var ring_mesh: TorusMesh = TorusMesh.new()
	ring_mesh.outer_radius = 1.65; ring_mesh.inner_radius = 1.50; ring_mesh.rings = 32; ring_mesh.ring_segments = 6
	for i: int in range(3):
		var rmat: StandardMaterial3D = _make_add_mat(Color(0.95, 0.84, 0.50, 0.60))
		var rnode: MeshInstance3D = _add_mesh(core_root, "InterferenceRing%d" % i, ring_mesh, rmat, true)
		rnode.scale = Vector3.ONE * (1.0 + float(i) * 0.34)
		ring_nodes.append(rnode); ring_mats.append(rmat)

	var arc_shader: Shader = load(ARC_SHADER_PATH) as Shader if ResourceLoader.exists(ARC_SHADER_PATH) else null
	if arc_shader != null:
		var shared_quad: QuadMesh = QuadMesh.new(); shared_quad.size = Vector2.ONE
		for i: int in range(MAX_PARTICIPANTS):
			var amat: ShaderMaterial = ShaderMaterial.new(); amat.shader = arc_shader
			amat.set_shader_parameter("seed", 19.0 + float(i) * 23.0)
			amat.set_shader_parameter("intensity", 2.55); amat.set_shader_parameter("jaggedness", 0.88)
			amat.set_shader_parameter("core_width", 0.048); amat.set_shader_parameter("glow_width", 0.34)
			amat.set_shader_parameter("restrike_rate", 16.0); amat.set_shader_parameter("duty", 0.94)
			tether_mats.append(amat); tether_arcs.append(_add_mesh(root_node, "MultiTetherArc%d" % i, shared_quad, amat))

	var spark_mm: MultiMesh = MultiMesh.new(); spark_mm.transform_format = MultiMesh.TRANSFORM_3D
	spark_mm.use_colors = true
	var sq: QuadMesh = QuadMesh.new(); sq.size = Vector2(0.45, 0.14)
	spark_mm.mesh = sq; spark_mm.instance_count = SPARK_COUNT
	warning_spark_mat = _make_add_mat(Color(1.0, 1.0, 1.0, 0.0))
	warning_spark_mat.vertex_color_use_as_albedo = true
	warning_sparks = MultiMeshInstance3D.new(); warning_sparks.name = "CollapseWarnSparks"
	warning_sparks.multimesh = spark_mm; warning_sparks.material_override = warning_spark_mat
	warning_sparks.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; warning_sparks.visible = false
	root_node.add_child(warning_sparks)


func configure(clash_count: int, participants: Array[Dictionary], active_radius: float) -> void:
	_radius = active_radius
	_active_count = clash_count if clash_count >= 3 else 0
	_shatter_active = false
	_colors.clear()
	for entry: Dictionary in participants:
		_colors.append(entry.get("color", Color(0.45, 0.85, 1.0)) as Color)
	if root_node == null:
		return
	root_node.visible = _active_count >= 3
	if _active_count < 3:
		reset()
		return
	var n: int = mini(_active_count, MAX_PARTICIPANTS)
	for i: int in range(MAX_PARTICIPANTS):
		var used: bool = i < n
		rift_nodes[i].visible = used; chord_nodes[i].visible = used; ray_nodes[i].visible = used
		if used:
			var c_a: Color = _colors[i] if i < _colors.size() else Color.CYAN
			var c_b: Color = _colors[(i + 1) % n] if ((i + 1) % n) < _colors.size() else Color.WHITE
			var edge: Color = c_a.lerp(c_b, 0.5).lightened(0.32)
			rift_mats[i].albedo_color = Color(edge.r, edge.g, edge.b, 0.86)
			chord_mats[i].albedo_color = Color(edge.r, edge.g, edge.b, 0.72)
			ray_mats[i].albedo_color = Color(c_a.r, c_a.g, c_a.b, 0.44)
		if i < tether_mats.size():
			var ct: Color = _boost_arc_color(_colors[i] if i < _colors.size() else Color.WHITE)
			tether_mats[i].set_shader_parameter("glow_color", ct)
			tether_mats[i].set_shader_parameter("core_color", ct.lightened(0.38))
			tether_arcs[i].visible = false
	for i: int in range(ring_nodes.size()):
		ring_nodes[i].visible = (i < 2) or (_active_count >= 4)
		var rc: Color = _colors[i % maxi(_colors.size(), 1)] if not _colors.is_empty() else Color(0.95, 0.84, 0.50)
		ring_mats[i].albedo_color = Color(rc.r, rc.g, rc.b, 0.60)
	core_orb.visible = true; core_outer_orb.visible = true; warning_sparks.visible = false
	if warning_sparks != null and not _colors.is_empty():
		var mm: MultiMesh = warning_sparks.multimesh
		for i: int in range(SPARK_COUNT):
			mm.set_instance_color(i, _colors[i % _colors.size()].lightened(0.28))


func apply_radius(active_radius: float) -> void:
	_radius = active_radius

func apply_detail(low_perf: bool) -> void:
	if warning_sparks != null: warning_sparks.multimesh.visible_instance_count = (SPARK_COUNT >> 1) if low_perf else -1
	if low_perf:
		for arc: MeshInstance3D in tether_arcs: arc.visible = false


func update(elapsed: float, instability: float, time_left: float, low_perf: bool, headless: bool, casters: Array[Node], center_pos: Vector3) -> void:
	if root_node == null or _active_count < 3 or _shatter_active:
		return
	var n: int = mini(_active_count, MAX_PARTICIPANTS)
	var inst: float = clampf(instability, 0.0, 1.0)
	var spin: float = elapsed * (0.18 + inst * (0.65 if n >= 4 else 0.42))
	var rift_len: float = maxf(4.0, _radius * 0.94)
	var seal_r: float = maxf(3.0, _radius * (0.46 if n >= 4 else 0.42))
	var chord_len: float = maxf(0.5, 2.0 * seal_r * sin(PI / float(n)))
	var flicker: float = 0.72 + 0.28 * sin(elapsed * (14.0 + inst * 24.0))

	for i: int in range(n):
		var a1: float = spin + TAU * float(i) / float(n)
		var a2: float = spin + TAU * float(i + 1) / float(n)
		var mid_a: float = (a1 + a2) * 0.5
		var d1: Vector3 = Vector3(cos(a1), 0.0, sin(a1))
		rift_nodes[i].position = d1 * (rift_len * 0.5) + Vector3(0.0, 0.11, 0.0)
		rift_nodes[i].rotation = Vector3(0.0, -a1, 0.0)
		rift_nodes[i].scale = Vector3(rift_len, 1.0, 1.0 + inst * 0.65)
		rift_mats[i].albedo_color.a = clampf((0.68 + 0.28 * inst) * flicker, 0.35, 0.98)

		var p1: Vector3 = d1 * seal_r
		var p2: Vector3 = Vector3(cos(a2), 0.0, sin(a2)) * seal_r
		var seg: Vector3 = p2 - p1
		chord_nodes[i].position = (p1 + p2) * 0.5 + Vector3(0.0, 0.12, 0.0)
		chord_nodes[i].rotation = Vector3(0.0, atan2(-seg.z, seg.x), 0.0)
		chord_nodes[i].scale = Vector3(chord_len, 1.0, 1.0 + inst * 0.55)
		chord_mats[i].albedo_color.a = clampf((0.55 + 0.35 * inst) * flicker, 0.30, 0.95)

		var rdir: Vector3 = Vector3(cos(mid_a), 0.0, sin(mid_a))
		ray_nodes[i].position = rdir * (rift_len * 0.44) + Vector3(0.0, 0.105, 0.0)
		ray_nodes[i].rotation = Vector3(0.0, -mid_a, 0.0)
		ray_nodes[i].scale = Vector3(rift_len * 0.86, 1.0, 1.0 + 0.35 * sin(elapsed * 8.0 + float(i)))

	var base_mul: float = 1.16 if n >= 4 else 1.0
	var inner_pulse: float = 1.0 + (0.14 + 0.22 * inst) * sin(elapsed * (8.5 + inst * 14.0))
	var outer_pulse: float = 1.08 + (0.18 + 0.24 * inst) * cos(elapsed * (6.2 + inst * 10.0))
	core_orb.scale = Vector3.ONE * inner_pulse * base_mul
	core_outer_orb.scale = Vector3.ONE * outer_pulse * base_mul
	if not _colors.is_empty():
		var phase: float = elapsed * (0.95 + inst * 1.45)
		var inner_c: Color = _sample_smooth_color(phase).lightened(0.36 + 0.14 * inst)
		var outer_c: Color = _sample_smooth_color(phase + 0.5 * float(_colors.size()))
		core_mat.albedo_color = Color(inner_c.r, inner_c.g, inner_c.b, 0.78 + 0.12 * inst)
		core_outer_mat.albedo_color = Color(outer_c.r, outer_c.g, outer_c.b, 0.32 + 0.16 * inst)
	for i: int in range(ring_nodes.size()):
		if not ring_nodes[i].visible:
			continue
		var rspeed: float = (1.6 + float(i) * 0.85 + inst * 4.2) * (1.0 if i % 2 == 0 else -1.0)
		ring_nodes[i].rotation = Vector3(0.65 + float(i) * 0.55, elapsed * rspeed, elapsed * rspeed * 0.72)
		ring_mats[i].albedo_color.a = clampf((0.40 + 0.28 * inst) * (0.75 + 0.25 * sin(elapsed * 19.0 + float(i) * 2.1)), 0.20, 0.68)

	var core_world: Vector3 = center_pos + Vector3(0.0, CORE_HEIGHT, 0.0)
	if not low_perf and not headless and not tether_arcs.is_empty():
		for i: int in range(tether_arcs.size()):
			var arc: MeshInstance3D = tether_arcs[i]
			if i >= n or i >= casters.size():
				arc.visible = false; continue
			var body: Node3D = casters[i] as Node3D
			var start_p: Vector3 = (body.global_position + Vector3(0.0, 1.35, 0.0)) if (is_instance_valid(body) and body.is_inside_tree()) else (center_pos + Vector3(cos(TAU * float(i) / float(n)), 0.0, sin(TAU * float(i) / float(n))) * (_radius * 0.36) + Vector3(0.0, 1.35, 0.0))
			var d: Vector3 = core_world - start_p
			if not is_finite(d.length_squared()) or d.length_squared() < 0.04:
				arc.visible = false; continue
			var x: Vector3 = d.normalized()
			var ref: Vector3 = Vector3.UP if absf(x.y) < 0.99 else Vector3.RIGHT
			var y: Vector3 = (ref - x * x.dot(ref)).normalized()
			arc.global_transform = Transform3D(Basis(d, y, x.cross(y)), (start_p + core_world) * 0.5)
			tether_mats[i].set_shader_parameter("intensity", 2.45 + inst * 2.15)
			tether_mats[i].set_shader_parameter("jaggedness", 0.75 + inst * 0.78)
			arc.visible = true

	var show_warn: bool = not headless and (inst >= 0.55 or (time_left > 0.0 and time_left <= 1.5))
	warning_sparks.visible = show_warn
	if show_warn:
		var warn_t: float = clampf(maxf((inst - 0.55) / 0.45, 1.0 - time_left / 1.5), 0.0, 1.0)
		warning_spark_mat.albedo_color = Color(1.0, 1.0, 1.0, 0.38 + 0.58 * warn_t)
		var mm: MultiMesh = warning_sparks.multimesh
		var count: int = mm.visible_instance_count if low_perf else mm.instance_count
		for i: int in range(count):
			var phase: float = fmod(elapsed * (2.6 + warn_t * 3.4) + float(i) / float(maxi(count, 1)), 1.0)
			var ang: float = TAU * float(i) / float(maxi(count, 1)) + elapsed * 1.4
			var r_dist: float = 0.9 + phase * (4.2 + warn_t * 5.0)
			var pos: Vector3 = Vector3(cos(ang) * r_dist, CORE_HEIGHT + sin(phase * PI) * 1.6 - 0.4, sin(ang) * r_dist)
			var rad: Vector3 = Vector3(cos(ang), 0.25, sin(ang)).normalized()
			var up_v: Vector3 = Vector3.UP.cross(rad).normalized()
			mm.set_instance_transform(i, Transform3D(Basis(rad * (0.9 + warn_t * 0.9), up_v * 0.22, rad.cross(up_v)), pos))


func enter_shatter() -> void:
	if _active_count < 3:
		return
	_shatter_active = true
	for arc: MeshInstance3D in tether_arcs:
		arc.visible = false


func update_shatter(shatter: float) -> void:
	if root_node == null or not _shatter_active:
		return
	var s: float = clampf(shatter, 0.0, 1.0)
	var fade: float = 1.0 - smoothstep(0.0, 0.92, s)
	core_orb.scale = Vector3.ONE * (1.15 + s * 4.4)
	core_mat.albedo_color.a = fade * 0.80
	core_outer_orb.scale = Vector3.ONE * (1.28 + s * 5.6)
	core_outer_mat.albedo_color.a = fade * 0.42
	for i: int in range(ring_nodes.size()):
		if ring_nodes[i].visible:
			ring_nodes[i].scale = Vector3.ONE * ((1.0 + float(i) * 0.34) * (1.0 + s * 3.6))
			ring_mats[i].albedo_color.a = fade * 0.60
	for i: int in range(MAX_PARTICIPANTS):
		if rift_nodes[i].visible: rift_mats[i].albedo_color.a = fade * 0.8
		if chord_nodes[i].visible: chord_mats[i].albedo_color.a = fade * 0.7
		if ray_nodes[i].visible: ray_mats[i].albedo_color.a = fade * 0.4
	if warning_sparks != null:
		warning_spark_mat.albedo_color.a = fade * 0.85


func reset() -> void:
	_active_count = 0; _shatter_active = false; _colors.clear()
	if root_node != null: root_node.visible = false
	for rn: MeshInstance3D in rift_nodes: rn.visible = false
	for cn: MeshInstance3D in chord_nodes: cn.visible = false
	for yn: MeshInstance3D in ray_nodes: yn.visible = false
	for arc: MeshInstance3D in tether_arcs: arc.visible = false
	for i: int in range(ring_nodes.size()):
		ring_nodes[i].visible = false; ring_nodes[i].scale = Vector3.ONE * (1.0 + float(i) * 0.34)
	if core_orb != null: core_orb.scale = Vector3.ONE
	if core_outer_orb != null: core_outer_orb.scale = Vector3.ONE; core_outer_orb.visible = false
	if warning_sparks != null: warning_sparks.visible = false
