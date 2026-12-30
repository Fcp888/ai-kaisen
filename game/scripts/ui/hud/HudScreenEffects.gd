extends RefCounted
## 战斗屏幕特效与边缘指示。由 HUD 的 draw 回调同步绘制，使用同一视口坐标系。

const HudRoster = preload("res://scripts/ui/hud/HudRoster.gd")

const MODES := {"ban": 1, "overload": 2, "ult_flash": 3, "billing": 4, "audit": 5}

static func mode_for(fx_type: String) -> int:
	return int(MODES.get(fx_type, 0))

static func make_overlay() -> ColorRect:
	# 全屏氛围暗角叠加层（低光污染：封禁 / 算力过载 / 大招闪光 / 按量计费 / 合规审查）
	var fx_sh := Shader.new()
	fx_sh.code = """
shader_type canvas_item;
uniform int u_mode = 0;
uniform float u_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float u_time = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

void fragment() {
	float intensity = u_intensity >= 0.0 && u_intensity <= 1.0 ? u_intensity : 0.0;
	float phase = u_time >= 0.0 && u_time < 1000000.0 ? mod(u_time, 12.5663706) : 0.0;
	vec2 c = UV - 0.5;
	float vig = smoothstep(0.30, 0.82, length(c * vec2(1.28, 1.0)));
	vec2 edge_d2 = min(UV, vec2(1.0) - UV);
	float edge_d = min(edge_d2.x, edge_d2.y);
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (u_mode == 1) {
		// 封禁：克制的猩红警戒边闪烁
		float pulse = 0.65 + 0.35 * sin(phase * 8.0);
		col = vec3(1.0, 0.08, 0.12);
		a = vig * 0.34 * pulse;
	} else if (u_mode == 2) {
		// 算力过载：低亮度青紫边缘脉冲 + 极轻扫描线，不白屏不糊眼
		float pulse = 0.65 + 0.35 * sin(phase * 5.5);
		vec3 edge = mix(vec3(0.20, 0.85, 1.0), vec3(0.75, 0.35, 1.0), 0.5 + 0.5 * sin(phase * 2.5));
		float scan = 0.5 + 0.5 * sin(UV.y * 420.0 + phase * 14.0);
		col = edge;
		a = vig * (0.28 * pulse + scan * 0.010);
	} else if (u_mode == 3) {
		// 大招释放瞬间：最大 alpha 限制为 0.28，保留大阵线条锐度
		float ang = atan(c.y, abs(c.x) < 0.00001 ? 0.00001 : c.x);
		float seg = floor((ang / 6.28318 + 0.5) * 40.0);
		float rnd = hash(vec2(seg, 1.0));
		float lines = step(0.45, rnd) * pow(max(0.0, sin(ang * 40.0)), 3.0);
		col = vec3(1.0, 0.96, 0.82);
		a = vig * lines * 0.28;
	} else if (u_mode == 4) {
		// 按量计费：深青与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(phase * 5.5);
		vec3 gold = vec3(0.88, 0.72, 0.30);
		vec3 teal = vec3(0.10, 0.76, 0.70);
		col = mix(gold, teal, inner_line);
		a = (outer_line * 0.50 + inner_line * 0.40 + vig * 0.055) * pulse;
	} else if (u_mode == 5) {
		// 合规审查：暗红与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(phase * 6.5);
		vec3 gold = vec3(0.86, 0.68, 0.28);
		vec3 crimson = vec3(0.84, 0.12, 0.18);
		col = mix(gold, crimson, inner_line);
		a = (outer_line * 0.52 + inner_line * 0.42 + vig * 0.06) * pulse;
	}
	COLOR = vec4(col, clamp(a * intensity, 0.0, 0.56));
}
"""
	var fx_mat := ShaderMaterial.new()
	fx_mat.shader = fx_sh
	var fx_rect := ColorRect.new()
	fx_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_rect.material = fx_mat
	fx_rect.visible = false
	return fx_rect

static func hit_direction_angle(attacker_world_pos: Vector3, local_fighter: FighterController, cam: Camera3D) -> float:
	if not attacker_world_pos.is_finite():
		return -PI * 0.5
	var ref_pos := Vector3.ZERO
	if is_instance_valid(local_fighter) and local_fighter.is_inside_tree():
		ref_pos = local_fighter.global_position
	elif is_instance_valid(cam) and cam.is_inside_tree():
		ref_pos = cam.global_position
	var rel := attacker_world_pos - ref_pos
	rel.y = 0.0
	var right_v := Vector3.RIGHT
	var fwd_v := Vector3.FORWARD
	if is_instance_valid(cam) and cam.is_inside_tree() and cam.global_transform.is_finite():
		var cb := cam.global_transform.basis
		right_v = Vector3(cb.x.x, 0.0, cb.x.z)
		fwd_v = Vector3(-cb.z.x, 0.0, -cb.z.z)
		right_v = right_v.normalized() if right_v.length_squared() > 0.00001 else Vector3.RIGHT
		fwd_v = fwd_v.normalized() if fwd_v.length_squared() > 0.00001 else Vector3.FORWARD
	if not rel.is_finite() or rel.length_squared() < 0.0001:
		rel = fwd_v
	return Vector2(rel.dot(right_v), -rel.dot(fwd_v)).angle()

## 慢呼吸叠加轻微回拍。HUD 负责低血量进出过渡，边缘亮度始终低于 0.21。
static func urgency_alpha(urgency: float, ui_time: float = 0.0) -> float:
	if not is_finite(urgency) or not is_finite(ui_time):
		return 0.0
	var phase := fposmod(ui_time, 1.32) * TAU / 1.32
	var breath := 0.5 - 0.5 * cos(phase)
	var beat := pow(maxf(0.0, sin(phase + 0.32)), 8.0)
	return clampf(urgency, 0.0, 1.0) * (0.068 + 0.094 * breath + 0.04 * beat)

static func draw_urgency(edges: Control, urgency: float, ui_time: float) -> void:
	var bounds := edges.size
	var alpha := urgency_alpha(urgency, ui_time)
	if alpha <= 0.0 or not bounds.is_finite() or minf(bounds.x, bounds.y) < 64.0:
		return
	var stride := clampf(minf(bounds.x, bounds.y) * (0.060 + 0.11 * alpha) / 24.0, 1.0, 4.0)
	for i in range(24):
		var inset := (float(i) + 0.5) * stride
		var strength := pow(1.0 - i / 24.0, 2.4)
		var tint := Color(0.95, 0.04, 0.14, alpha * strength)
		edges.draw_rect(Rect2(Vector2.ONE * inset, bounds - Vector2.ONE * inset * 2.0), tint, false, stride)

static func draw_hit_directions(edges: Control, hits: Array[Dictionary], duration: float) -> void:
	var bounds := edges.size
	if bounds.x < 16.0 or bounds.y < 16.0:
		bounds = edges.get_viewport().get_visible_rect().size
	var center := bounds * 0.5
	var radius := minf(bounds.x, bounds.y) * 0.34
	if radius < 24.0:
		radius = 160.0
	for item in hits:
		var dur := float(item.get("duration", duration))
		var left := float(item.get("remaining", 0.0))
		var ang := float(item.get("angle", 0.0))
		if not is_finite(dur) or not is_finite(left) or not is_finite(ang) or dur <= 0.0 or left <= 0.0:
			continue
		var alpha := smoothstep(0.0, 0.85, clampf(left / maxf(dur, 0.01), 0.0, 1.0))
		var heavy := bool(item.get("heavy", false))
		var half_span := 0.46 if heavy else 0.34
		var arc_w := 15.0 if heavy else 9.5
		var half_w := arc_w * 0.5
		var outline_col := Color(0.06, 0.015, 0.025, 0.92 * alpha)
		edges.draw_arc(center, radius, ang - half_span - 0.025, ang + half_span + 0.025, 32, outline_col, arc_w + 5.0, true)
		var segs := 10
		var seg_step := (half_span * 2.0) / float(segs)
		var c_edge := Color(0.86, 0.12, 0.10) if heavy else Color(0.60, 0.05, 0.11)
		var c_core := Color(1.0, 0.86, 0.32) if heavy else Color(1.0, 0.68, 0.20)
		for i in range(segs):
			var a0 := ang - half_span + float(i) * seg_step
			var t := (float(i) + 0.5) / float(segs)
			var peak := 1.0 - absf(t - 0.5) * 2.0
			var col := c_edge.lerp(c_core, peak * peak)
			col.a = alpha
			edges.draw_arc(center, radius, a0, a0 + seg_step + 0.006, 4, col, arc_w, true)
		if heavy:
			var gold_rim := Color(1.0, 0.86, 0.40, 0.96 * alpha)
			edges.draw_arc(center, radius - half_w - 0.6, ang - half_span, ang + half_span, 28, gold_rim, 2.0, true)
			edges.draw_arc(center, radius + half_w + 0.6, ang - half_span, ang + half_span, 28, gold_rim, 2.0, true)
		var dir_v := Vector2(cos(ang), sin(ang))
		var perp := Vector2(-dir_v.y, dir_v.x)
		var tip_in := 17.0 if heavy else 12.0
		var tip_a := center + dir_v * (radius - half_w - tip_in)
		var tip_b := center + dir_v * (radius + half_w + 2.0) + perp * (half_w + 5.0)
		var tip_c := center + dir_v * (radius + half_w + 2.0) - perp * (half_w + 5.0)
		var head_col := Color(1.0, 0.82, 0.30, alpha) if heavy else Color(0.86, 0.10, 0.12, alpha)
		edges.draw_colored_polygon(PackedVector2Array([tip_a, tip_b, tip_c]), head_col)
		edges.draw_polyline(PackedVector2Array([tip_a, tip_b, tip_c, tip_a]), outline_col, 2.0, true)
		for side_sign in [-1.0, 1.0]:
			var s := float(side_sign)
			var a_end: float = ang + half_span * s
			var p_dir := Vector2(cos(a_end), sin(a_end))
			var t_dir: Vector2 = Vector2(-sin(a_end), cos(a_end)) * s
			var base_c := center + p_dir * radius
			var wing_a := base_c - p_dir * half_w
			var wing_b := base_c + p_dir * half_w
			var wing_tip: Vector2 = base_c + t_dir * (13.0 if heavy else 9.5)
			var wing_col := Color(1.0, 0.76, 0.26, alpha) if heavy else Color(0.72, 0.06, 0.11, alpha)
			edges.draw_colored_polygon(PackedVector2Array([wing_a, wing_b, wing_tip]), wing_col)
			edges.draw_polyline(PackedVector2Array([wing_a, wing_b, wing_tip, wing_a]), outline_col, 1.8, true)

static func draw_offscreen_enemies(edges: Control, all_fighters: Array[FighterController], local_fighter: FighterController, lab: PanelContainer) -> void:
	var bounds := edges.size
	var cam := edges.get_viewport().get_camera_3d()
	if cam == null or not bounds.is_finite() or not cam.global_transform.is_finite() or minf(bounds.x, bounds.y) < 64.0:
		return
	var center := bounds * 0.5
	var limit := (center - Vector2(40, 148)).max(Vector2.ONE)
	var used: Array[Vector2] = []
	for f in all_fighters:
		if not is_instance_valid(f) or not f.is_inside_tree() or f == local_fighter or f.is_dead or f.hp <= 0:
			continue
		if GameState.are_allies(local_fighter.team_id, f.team_id, GameState.match_format):
			continue
		var target := f.global_position + Vector3.UP
		var dir: Vector2
		if cam.is_position_behind(target):
			# 背后投影会翻转，直接取相机坐标，正后方指向下沿。
			var local := cam.to_local(target)
			dir = Vector2(local.x, maxf(local.z, 0.01))
		else:
			var point := cam.unproject_position(target)
			if Rect2(Vector2.ZERO, bounds).has_point(point):
				continue
			dir = point - center
		if not dir.is_finite() or dir.length_squared() < 0.00001:
			continue
		dir = dir.normalized()
		var ratio := dir.abs() / limit
		var side := ratio.x > ratio.y
		var pos := center + dir / maxf(maxf(ratio.x, ratio.y), 0.00001)
		# 右侧避开队伍信息和技能轮，同方向敌人沿边错位。
		if side and dir.x > 0:
			pos.y = clampf(pos.y, minf(254.0, center.y), maxf(bounds.y - 306.0, center.y))
		elif not side and dir.y > 0:
			pos.x = minf(pos.x, bounds.x - 294)
		var step := Vector2.DOWN if side else Vector2.RIGHT
		if (pos - center).dot(step) > 0:
			step = -step
		for i in range(used.size()):
			for other in used:
				if pos.distance_squared_to(other) < 52 * 52:
					pos += step * 56
		if lab.visible and lab.get_global_rect().grow(36).has_point(pos):
			pos.y = lab.get_global_rect().end.y + 20
		used.append(pos)
		_draw_enemy_marker(edges, pos.round(), dir, HudRoster.fighter_color(f, local_fighter), roundi(f.global_position.distance_to(local_fighter.global_position)))

static func _draw_enemy_marker(edges: Control, pos: Vector2, dir: Vector2, ink: Color, meters: int) -> void:
	var wing := dir.orthogonal() * 11.0
	var base := pos - dir * 8.0
	var arrow := PackedVector2Array([base + wing, pos + dir * 13.0, base - wing, pos - dir * 2.0, base + wing])
	edges.draw_polyline(arrow, Color("#080c19"), 4, true)
	edges.draw_colored_polygon(arrow.slice(0, 4), ink)
	var font := edges.get_theme_default_font()
	var origin := pos + Vector2(-30, 30)
	var caption := "%dm" % meters
	edges.draw_string_outline(font, origin, caption, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, 4, Color.BLACK)
	edges.draw_string(font, origin, caption, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, ink.lightened(0.35))

static func update_edges(edges: Control, hits: Array[Dictionary], delta: float, show_warning: bool, result_visible: bool) -> void:
	var was_active := edges.visible
	var step := maxf(0.0, delta) if is_finite(delta) else 0.0
	if result_visible:
		hits.clear()
	elif not hits.is_empty():
		for i in range(hits.size() - 1, -1, -1):
			var left := float(hits[i].get("remaining", 0.0)) - step
			if not is_finite(left) or left <= 0.0:
				hits.remove_at(i)
			else:
				hits[i]["remaining"] = left
	var has_hits := not hits.is_empty() and not result_visible
	edges.visible = not result_visible and (show_warning or has_hits)
	if edges.visible or was_active:
		edges.queue_redraw()
