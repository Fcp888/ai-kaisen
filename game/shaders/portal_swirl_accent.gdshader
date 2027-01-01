shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, cull_disabled;

// 纯程序化四角色领域脚下旋涡气场着色器（零外部贴图、零反序 smoothstep、零 fragment 内 return）。
// u_style: 0=whale 深海同心浪涡, 1=claude 绯金刻纹律令旋, 2=chatgpt 圣白放射日轮光, 3=gemini 紫青双螺旋星云。

uniform vec4 u_accent : source_color = vec4(0.96, 0.38, 0.18, 1.0);
uniform vec4 u_secondary : source_color = vec4(0.94, 0.76, 0.34, 1.0);
uniform vec4 u_core_color : source_color = vec4(0.06, 0.02, 0.03, 1.0);
uniform float u_fade : hint_range(0.0, 1.0) = 1.0;
uniform float u_speed : hint_range(0.1, 4.0) = 1.15;
uniform float u_swirl_turns : hint_range(1.0, 8.0) = 3.4;
uniform float u_intensity : hint_range(0.2, 2.5) = 1.15;
uniform int u_style = 0;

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

float octagon_dist(vec2 p) {
	vec2 q = abs(p);
	float d_sq = max(q.x, q.y);
	float d_dia = (q.x + q.y) * 0.70710678;
	return max(d_sq, d_dia);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	if (r >= 1.0 || u_fade <= 0.004) {
		discard;
	}

	float t = TIME * u_speed;
	float angle = safe_angle(p);
	float disc_feather = 1.0 - smoothstep(0.74, 1.0, r);

	float energy = 0.0;
	float rim = 0.0;
	float well_mask = 1.0 - smoothstep(0.12, 0.42, r);
	float sec_blend = 0.0;

	if (u_style == 0) {
		// Whale：深海同心浪涡 + 双臂缓流 + 泡沫波峰
		float swirl_w = angle + r * (u_swirl_turns * 0.85) - t * 0.78;
		float n_sea = fbm(vec2(cos(swirl_w), sin(swirl_w)) * (1.4 + r * 2.2) + vec2(0.0, -t * 0.35));
		float concentric = 0.5 + 0.5 * sin(r * 21.0 - t * 2.6 + n_sea * 2.6);
		float tide_arms = 0.5 + 0.5 * sin(swirl_w * 2.0 + n_sea * 2.2);
		float wave_crest = smoothstep(0.42, 0.90, concentric * 0.68 + tide_arms * 0.32);
		float zone = smoothstep(0.14, 0.34, r) * (1.0 - smoothstep(0.76, 0.98, r));
		float outer_foam = smoothstep(0.60, 0.78, r) * (1.0 - smoothstep(0.78, 0.98, r));
		energy = wave_crest * zone * (0.62 + 0.38 * n_sea);
		rim = outer_foam * (0.78 + 0.22 * sin(angle * 6.0 - t * 1.8 + n_sea * 2.4));
		sec_blend = smoothstep(0.55, 0.92, concentric) * 0.45;
	} else if (u_style == 1) {
		// Claude：绯金刻纹律令旋（八角封印框 + 逆旋刻纹 + 律令刻度）
		float ca = cos(t * 0.32);
		float sa = sin(t * 0.32);
		vec2 p_rot = vec2(p.x * ca - p.y * sa, p.x * sa + p.y * ca);
		float oct_r = octagon_dist(p_rot);
		float oct_ring_out = 1.0 - smoothstep(0.014, 0.048, abs(oct_r - 0.74));
		float oct_ring_in = 1.0 - smoothstep(0.012, 0.042, abs(oct_r - 0.48));
		float swirl_c = angle - r * u_swirl_turns + t * 0.95;
		float n_decree = fbm(vec2(cos(swirl_c), sin(swirl_c)) * (1.8 + r * 2.0));
		float ticks = smoothstep(0.68, 0.94, 0.5 + 0.5 * cos((angle + t * 0.32) * 8.0));
		float arms = smoothstep(0.34, 0.88, 0.5 + 0.5 * sin(swirl_c * 4.0 + n_decree * 2.4));
		float zone = smoothstep(0.16, 0.36, r) * (1.0 - smoothstep(0.75, 0.96, r));
		energy = (arms * 0.62 + ticks * 0.38) * zone;
		rim = clamp(oct_ring_out * 1.05 + oct_ring_in * 0.72, 0.0, 1.25);
		sec_blend = clamp(oct_ring_out * 0.85 + ticks * 0.45, 0.0, 1.0);
	} else if (u_style == 2) {
		// ChatGPT：圣白放射日轮光（八芒主芒 + 十六细芒 + 日冕圣环）
		float ray_main = 0.5 + 0.5 * cos(angle * 8.0 - t * 0.65);
		float ray_fine = 0.5 + 0.5 * cos(angle * 16.0 + t * 0.95);
		float sunburst = smoothstep(0.42, 0.92, ray_main * 0.72 + ray_fine * 0.28);
		float solar_halo = 1.0 - smoothstep(0.022, 0.082, abs(r - 0.68));
		float inner_crown = 1.0 - smoothstep(0.018, 0.068, abs(r - 0.36));
		float pulse = 0.85 + 0.15 * sin(r * 12.0 - t * 2.4);
		float zone = smoothstep(0.10, 0.28, r) * (1.0 - smoothstep(0.76, 0.98, r));
		energy = sunburst * zone * pulse;
		rim = clamp(solar_halo * 1.05 + inner_crown * 0.75, 0.0, 1.25);
		well_mask = (1.0 - smoothstep(0.08, 0.36, r)) * 0.55;
		sec_blend = clamp(solar_halo * 0.75 + ray_main * 0.5, 0.0, 1.0);
	} else {
		// Gemini：紫青双螺旋星云（双焦点互绕星核 + 双臂星尘旋涡）
		float orbit = t * 1.05;
		vec2 focus_a = vec2(cos(orbit), sin(orbit)) * 0.26;
		vec2 focus_b = -focus_a;
		float da = length(p - focus_a);
		float db = length(p - focus_b);
		float core_a = 1.0 - smoothstep(0.04, 0.26, da);
		float core_b = 1.0 - smoothstep(0.04, 0.26, db);
		float helix_a = angle + r * (u_swirl_turns * 1.25) - t * 1.35;
		float helix_b = angle + r * (u_swirl_turns * 1.25) - t * 1.35 + PI;
		float n_neb = fbm(vec2(cos(helix_a), sin(helix_a)) * (1.8 + r * 2.6) + vec2(t * 0.3, -t * 0.25));
		float arm_a = smoothstep(0.32, 0.90, 0.5 + 0.5 * sin(helix_a * 2.0 + n_neb * 2.8));
		float arm_b = smoothstep(0.32, 0.90, 0.5 + 0.5 * sin(helix_b * 2.0 - n_neb * 2.4));
		float zone = smoothstep(0.10, 0.30, r) * (1.0 - smoothstep(0.74, 0.98, r));
		float rim_ring = smoothstep(0.62, 0.78, r) * (1.0 - smoothstep(0.78, 0.98, r));
		energy = clamp((arm_a * 0.58 + arm_b * 0.58) * zone + (core_a + core_b) * 0.42, 0.0, 1.2);
		rim = rim_ring * (0.80 + 0.20 * sin(angle * 4.0 + t * 2.6));
		sec_blend = clamp(arm_b * 0.75 + core_b * 0.85, 0.0, 1.0);
	}

	vec3 tone = mix(u_accent.rgb, u_secondary.rgb, clamp(sec_blend, 0.0, 1.0));
	vec3 hot_tint = mix(tone, vec3(1.0, 0.97, 0.92), 0.44);
	vec3 base_col = mix(u_core_color.rgb, tone, clamp(energy * 0.92 + rim * 0.95, 0.0, 1.0));
	vec3 final_col = base_col + hot_tint * (rim * 0.64 + energy * energy * 0.38) * u_intensity;
	final_col = min(final_col, vec3(1.42));

	float alpha = (well_mask * 0.24 + energy * 0.48 + rim * 0.64) * disc_feather * u_fade;
	alpha = clamp(alpha, 0.0, 0.78);
	if (alpha <= 0.004) {
		discard;
	}

	ALBEDO = final_col;
	ALPHA = alpha;
}
