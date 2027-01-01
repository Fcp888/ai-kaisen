shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled;

uniform vec4 base_color : source_color = vec4(0.30, 0.85, 1.0, 1.0);
uniform vec4 rim_color : source_color = vec4(0.92, 0.96, 1.0, 1.0);
uniform int u_mode = 0;

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float aa = clamp(fwidth(r) * 0.5, 0.002, 0.025);
	float ang = atan(p.y, p.x);
	float band = 0.0;

	if (u_mode == 1) {
		float box_d = max(abs(p.x), abs(p.y));
		float frame = 1.0 - smoothstep(0.032 - aa, 0.032 + aa, abs(box_d - 0.84));
		float inner_f = (1.0 - smoothstep(0.020 - aa * 0.5, 0.020 + aa * 0.5, abs(box_d - 0.70))) * 0.55;
		float corner = smoothstep(0.64, 0.72, min(abs(p.x), abs(p.y))) * (1.0 - smoothstep(0.85, 0.92, box_d)) * 0.72;
		band = max(max(frame, inner_f), corner);
	} else if (u_mode == 2) {
		float star_r = 0.78 + 0.14 * abs(cos(ang * 4.0));
		float outer = 1.0 - smoothstep(0.032 - aa, 0.032 + aa, abs(r - 0.92));
		float star = (1.0 - smoothstep(0.026 - aa * 0.6, 0.026 + aa * 0.6, abs(r - star_r))) * 0.85;
		band = max(outer, star);
	} else if (u_mode == 3) {
		float r_a = length(vec2((p.x - 0.12) * 1.08, p.y * 0.94));
		float r_b = length(vec2((p.x + 0.12) * 1.08, p.y * 0.94));
		float oa = 1.0 - smoothstep(0.028 - aa * 0.6, 0.028 + aa * 0.6, abs(r_a - 0.76));
		float ob = 1.0 - smoothstep(0.028 - aa * 0.6, 0.028 + aa * 0.6, abs(r_b - 0.76));
		band = max(oa, ob);
	} else {
		float outer = 1.0 - smoothstep(0.035 - aa, 0.035 + aa, abs(r - 0.92));
		float inner_r = 0.68 + 0.028 * sin(ang * 6.0);
		float ripple = (1.0 - smoothstep(0.024 - aa * 0.6, 0.024 + aa * 0.6, abs(r - inner_r))) * 0.65;
		band = max(outer, ripple);
	}

	ALBEDO = min(mix(base_color.rgb, rim_color.rgb, smoothstep(0.70, 0.95, r)), vec3(0.95));
	ALPHA = 0.40 * band * min(1.0, 0.035 / aa);
}
