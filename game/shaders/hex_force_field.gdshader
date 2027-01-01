shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, cull_disabled;

// 程序化六边形蜂巢力场护盾（零外部贴图依赖，参考 MIT VFX Sketchbook / GDQuest ForceFieldDemo）
uniform vec4 u_color : source_color = vec4(0.18, 0.78, 1.0, 1.0);
uniform float u_alpha : hint_range(0.0, 1.0) = 0.42;
uniform float u_pulse : hint_range(0.0, 1.5) = 0.0;
uniform float u_hex_scale : hint_range(2.0, 24.0) = 9.0;
uniform float u_scan_speed : hint_range(0.0, 4.0) = 0.65;

varying vec3 v_local_pos;

float hex_dist(vec2 p) {
	p = abs(p);
	float c = dot(p, normalize(vec2(1.0, 1.7320508)));
	return max(c, p.x);
}

float hex_lattice(vec2 uv) {
	vec2 r = vec2(1.0, 1.7320508);
	vec2 h = r * 0.5;
	vec2 a = mod(uv, r) - h;
	vec2 b = mod(uv - h, r) - h;
	vec2 gv = dot(a, a) < dot(b, b) ? a : b;
	float edge_d = 0.5 - hex_dist(gv);
	float line = 1.0 - smoothstep(0.015, 0.085, edge_d);
	float inner_glow = 1.0 - smoothstep(0.06, 0.24, edge_d);
	return clamp(line + inner_glow * 0.28, 0.0, 1.0);
}

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	vec2 hex_uv = vec2(UV.x * 2.0, UV.y) * u_hex_scale;
	float hex = hex_lattice(hex_uv);

	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float fresnel = pow(1.0 - ndv, 2.2);
	float rim = smoothstep(0.08, 0.92, fresnel);

	float scan_phase = fract(v_local_pos.y * 0.42 - TIME * u_scan_speed);
	float scan_dist = abs(scan_phase - 0.5);
	float scan_band = 1.0 - smoothstep(0.02, 0.16, scan_dist);

	float breathe = 0.92 + 0.08 * sin(TIME * 2.4 + v_local_pos.y * 3.0);
	float pulse = clamp(u_pulse, 0.0, 1.5);

	float pattern = clamp(hex * (0.40 + 0.60 * rim) + scan_band * (0.28 + 0.46 * hex) + rim * 0.72, 0.0, 1.25);
	vec3 core_col = mix(u_color.rgb, vec3(0.92, 0.99, 1.0), 0.55);
	float highlight = clamp(rim * 0.45 + scan_band * 0.35 + pulse * 0.48, 0.0, 1.0);
	vec3 final_col = mix(u_color.rgb, core_col, highlight);

	ALBEDO = final_col * (0.85 + 0.35 * pattern + pulse * 0.45) * breathe;
	float body_fill = 0.12 + 0.10 * scan_band;
	ALPHA = clamp((body_fill + pattern * 0.58 + pulse * 0.28) * u_alpha, 0.0, 0.92);
}
