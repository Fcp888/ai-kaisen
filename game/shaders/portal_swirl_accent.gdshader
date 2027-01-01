shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, cull_disabled;

// 纯程序化领域旋涡装饰（参考 sketch:portal_preview MIT，零外部贴图、零反序 smoothstep）。
uniform vec4 u_accent : source_color = vec4(0.96, 0.38, 0.18, 1.0);
uniform vec4 u_core_color : source_color = vec4(0.06, 0.02, 0.03, 1.0);
uniform float u_fade : hint_range(0.0, 1.0) = 1.0;
uniform float u_speed : hint_range(0.1, 4.0) = 1.15;
uniform float u_swirl_turns : hint_range(1.0, 8.0) = 3.4;
uniform float u_intensity : hint_range(0.2, 2.5) = 1.15;

float safe_angle(vec2 p) {
	if (p.x == 0.0) {
		return sign(p.y) * (0.5 * PI);
	}
	return atan(p.y, p.x);
}

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

float value_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(cell);
	float b = hash21(cell + vec2(1.0, 0.0));
	float c = hash21(cell + vec2(0.0, 1.0));
	float d = hash21(cell + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float total = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 3; i++) {
		total += value_noise(p) * amp;
		p = rot * p * 2.05 + vec2(1.7, 3.1);
		amp *= 0.5;
	}
	return total;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r >= 1.0 || u_fade <= 0.004) {
		discard;
	}

	float t = TIME * u_speed;
	float angle = safe_angle(p);
	float swirl_a = angle + r * u_swirl_turns - t;
	float swirl_b = angle - r * (u_swirl_turns * 0.75) + t * 0.72;

	// 极坐标螺旋扭曲噪声：形成三臂主旋涡与五臂细流。
	vec2 flow_uv = vec2(cos(swirl_a), sin(swirl_a)) * (1.6 + r * 2.4) + vec2(0.0, -t * 0.45);
	float n_main = fbm(flow_uv);
	float arms_primary = 0.5 + 0.5 * sin(swirl_a * 3.0 + n_main * 3.2);
	float arms_fine = 0.5 + 0.5 * sin(swirl_b * 5.0 - n_main * 2.4);
	float swirl_raw = arms_primary * 0.65 + arms_fine * 0.35;
	float swirl_energy = smoothstep(0.28, 0.86, swirl_raw) * (0.55 + 0.45 * n_main);

	// 柔和中心暗井 + 螺旋能量带 + 发光外环（全部严格正序 smoothstep）。
	float well_mask = 1.0 - smoothstep(0.12, 0.42, r);
	float spiral_zone = smoothstep(0.14, 0.36, r) * (1.0 - smoothstep(0.76, 0.98, r));
	float rim_mask = smoothstep(0.56, 0.78, r) * (1.0 - smoothstep(0.78, 0.98, r));
	float rim_pulse = 0.84 + 0.16 * sin(angle * 4.0 - t * 2.2 + n_main * 2.0);
	float disc_feather = 1.0 - smoothstep(0.72, 1.0, r);

	float energy = swirl_energy * spiral_zone;
	float rim = rim_mask * rim_pulse;

	vec3 hot_tint = mix(u_accent.rgb, vec3(1.0, 0.95, 0.88), 0.42);
	vec3 base_col = mix(u_core_color.rgb, u_accent.rgb, clamp(energy * 0.9 + rim * 0.95, 0.0, 1.0));
	vec3 final_col = base_col + hot_tint * (rim * 0.62 + energy * energy * 0.36) * u_intensity;
	final_col = min(final_col, vec3(1.35));

	float alpha = (well_mask * 0.24 + energy * 0.46 + rim * 0.62) * disc_feather * u_fade;
	alpha = clamp(alpha, 0.0, 0.76);
	if (alpha <= 0.004) {
		discard;
	}

	ALBEDO = final_col;
	ALPHA = alpha;
}
