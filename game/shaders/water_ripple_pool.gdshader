shader_type spatial;
render_mode blend_mix, depth_draw_never;

// 零外部贴图纯程序化浅水波纹与焦散着色器（参考 gdq3d:Water3DDemo, MIT）。
// 严格遵守 RTX 5060 红线：零外部纹理采样，所有 smoothstep 严格满足 edge0 < edge1。

uniform vec3 shallow_color : source_color = vec3(0.14, 0.72, 0.54);
uniform vec3 foam_color : source_color = vec3(0.76, 0.98, 0.88);
uniform float wave_speed : hint_range(0.1, 4.0) = 0.95;
uniform float ripple_density : hint_range(2.0, 24.0) = 9.5;
uniform float caustic_intensity : hint_range(0.0, 2.0) = 0.68;
uniform float base_alpha : hint_range(0.05, 0.85) = 0.42;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

varying vec3 v_world_pos;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(127.1, 311.7));
	q += dot(q, q + 34.23);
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

float caustic_filaments(vec2 p, float t) {
	vec2 p1 = p * 0.42 + vec2(t * 0.24, -t * 0.18);
	vec2 p2 = vec2(p.x * 0.78 - p.y * 0.62, p.x * 0.62 + p.y * 0.78) * 0.56 + vec2(-t * 0.20, t * 0.26);
	float w1 = sin(p1.x * 2.35 + sin(p1.y * 2.05 + t * 0.72));
	float w2 = sin(p2.y * 2.50 + cos(p2.x * 2.15 - t * 0.84));
	float n = value_noise(p * 0.34 + vec2(t * 0.14, t * 0.11));
	float ridge = 1.0 - abs(w1 * 0.55 + w2 * 0.45 + (n - 0.5) * 0.42);
	return smoothstep(0.62, 0.96, clamp(ridge, 0.0, 1.0));
}

void vertex() {
	float r = clamp(UV.y, 0.0, 1.0);
	float ang = UV.x * 6.2831853;
	float edge_damp = smoothstep(0.0, 0.22, r) * (1.0 - smoothstep(0.78, 1.0, r));
	float t = TIME * wave_speed;
	float micro_wave = sin(r * ripple_density * 3.14159 - t * 2.2 + sin(ang * 4.0) * 0.35);
	VERTEX.y += micro_wave * 0.004 * edge_damp;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float r = clamp(UV.y, 0.0, 1.0);
	float ang = UV.x * 6.2831853;
	float t = TIME * wave_speed;

	// 多层同心扩散波纹 + 岸缘回波
	float w_primary = sin(r * ripple_density * 3.14159 - t * 2.35 + 0.42 * sin(ang * 4.0 + t * 0.55));
	float w_harmonic = sin(r * ripple_density * 5.20 - t * 3.20 - 0.32 * cos(ang * 7.0 - t * 0.78));
	float w_reflect = sin((1.0 - r) * ripple_density * 2.60 - t * 1.65 + 0.24 * sin(ang * 5.0));
	float wave_sum = w_primary * 0.56 + w_harmonic * 0.28 + w_reflect * 0.16;
	float ripple_crest = smoothstep(0.32, 0.92, wave_sum * 0.5 + 0.5);

	// 焦散高光细纹（世界坐标采样，绕环零接缝）
	float c_main = caustic_filaments(v_world_pos.xz, t);
	float c_fine = caustic_filaments(v_world_pos.xz * 1.62 + vec2(3.1, -2.7), t * 1.25);
	float caustics = clamp(c_main * 0.72 + c_fine * 0.42, 0.0, 1.0) * caustic_intensity;

	// 径向内外缘柔化 + 岸边微沫
	float inner_fade = smoothstep(0.0, 0.24, r);
	float outer_fade = 1.0 - smoothstep(0.74, 1.0, r);
	float radial_mask = inner_fade * outer_fade;
	float inner_shore = smoothstep(0.06, 0.20, r) * (1.0 - smoothstep(0.20, 0.36, r));
	float outer_shore = smoothstep(0.62, 0.78, r) * (1.0 - smoothstep(0.78, 0.94, r));
	float shore_foam = (inner_shore + outer_shore) * (0.35 + 0.65 * ripple_crest) * 0.45;

	// Fresnel 视角边缘通透光泽
	float ndotv = clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0);
	float fresnel = smoothstep(0.06, 0.88, pow(1.0 - ndotv, 2.5));

	float foam_mix = clamp(ripple_crest * 0.42 + caustics * 0.52 + shore_foam + fresnel * 0.26, 0.0, 1.0);
	vec3 water_col = mix(shallow_color, foam_color, foam_mix);
	float sparkle = clamp(caustics * 0.55 + ripple_crest * 0.22 + fresnel * 0.18, 0.0, 1.0);

	ALBEDO = water_col * u_dim;
	EMISSION = mix(shallow_color, foam_color, 0.68) * (sparkle * 0.48 * radial_mask * u_dim);
	ROUGHNESS = mix(0.18, 0.06, fresnel);
	SPECULAR = 0.72;
	METALLIC = 0.06;

	float alpha_body = base_alpha * (0.72 + 0.38 * fresnel + 0.26 * ripple_crest + 0.22 * caustics);
	ALPHA = clamp(alpha_body * radial_mask * u_dim, 0.0, 0.72);
}
