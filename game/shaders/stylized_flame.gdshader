shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 纯程序化风格化分层焰舌着色器（灵感源自 gdq3d:StylizedFireDemo, MIT）。
// 零外部贴图；所有 smoothstep 均严格满足 edge0 < edge1（RTX 5060 驱动兼容红线）。
uniform vec3 core_color : source_color = vec3(1.0, 0.96, 0.86);
uniform vec3 mid_color : source_color = vec3(0.96, 0.62, 0.22);
uniform vec3 outer_color : source_color = vec3(0.56, 0.16, 0.82);
uniform float time_scale : hint_range(0.2, 6.0) = 2.35;
uniform float intensity : hint_range(0.2, 3.0) = 1.25;
uniform float edge_softness : hint_range(0.02, 0.35) = 0.13;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

varying float v_phase;
varying float v_strength;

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

float flame_fbm(vec2 p) {
	float total = 0.0;
	float amp = 0.54;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 3; i++) {
		total += value_noise(p) * amp;
		p = rot * p * 2.06 + vec2(1.9, 3.7);
		amp *= 0.48;
	}
	return total;
}

void vertex() {
	v_phase = INSTANCE_CUSTOM.x;
	v_strength = INSTANCE_CUSTOM.y > 0.001 ? INSTANCE_CUSTOM.y : 1.0;

	// UV.y = 1.0 为火盆底部锚点，UV.y = 0.0 为焰尖；底部固定，顶部随风轻摆。
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	float sway_weight = h * h;
	float t = TIME * time_scale + v_phase;
	float sway_x = sin(t * 1.45 + h * 4.2) * 0.11 + sin(t * 2.75 + h * 7.0) * 0.04;
	float sway_z = cos(t * 1.25 + h * 3.8 + 1.3) * 0.09;
	VERTEX.x += sway_x * sway_weight;
	VERTEX.z += sway_z * sway_weight;
	VERTEX.y *= 0.94 + 0.08 * sin(t * 2.1 + v_phase * 1.7);
}

void fragment() {
	float h = clamp(1.0 - UV.y, 0.0, 1.0);
	float t = TIME * time_scale + v_phase;

	// 向上滚流的双层噪声 + 正弦横向摆动，塑造灵动撕裂的风格化焰舌。
	float wave_offset = sin(h * 6.5 - t * 2.2) * 0.11 * h + sin(h * 11.0 - t * 3.6) * 0.045 * h;
	vec2 flow_uv = vec2((UV.x - 0.5) * 2.8 + wave_offset * 1.5, h * 3.4 - t * 1.15);
	float n_main = flame_fbm(flow_uv);
	float n_detail = value_noise(vec2((UV.x - 0.5) * 5.2, h * 6.2 - t * 2.1) + vec2(v_phase, 0.0));
	float n = n_main * 0.72 + n_detail * 0.28;

	// 焰舌水滴轮廓：底部圆润、中段饱满、顶部自然收尖。
	float width_profile = mix(0.92, 0.18, pow(h, 0.85));
	float dx = abs((UV.x * 2.0 - 1.0) + wave_offset) / max(width_profile, 0.08);
	float radial_mask = 1.0 - smoothstep(0.18, 1.0, dx);
	float base_fade = smoothstep(0.0, 0.14, h);
	float tip_fade = 1.0 - smoothstep(0.68, 1.0, h);
	float shape_mask = radial_mask * base_fade * tip_fade;

	// 风格化侵蚀场（alpha erosion）：向上逐渐增强侵蚀，使焰尖产生跃动分叉。
	float erosion = mix(0.18, 0.62, h);
	float field = clamp(shape_mask * (0.68 + 0.68 * n) - erosion * 0.32, 0.0, 1.0);

	float soft = clamp(edge_softness, 0.02, 0.35);
	float outer_mask = smoothstep(0.14, 0.14 + soft, field);
	float mid_mask = smoothstep(0.36, 0.36 + soft, field);
	float core_zone = 1.0 - smoothstep(0.38, 0.82, h);
	float core_mask = smoothstep(0.58, 0.58 + soft, field) * core_zone;

	// 三段渐变色：边缘深色 -> 主色 -> 核心炽白。
	vec3 col = mix(outer_color, mid_color, mid_mask);
	col = mix(col, core_color, core_mask);

	float alpha = clamp(outer_mask * (0.72 + 0.28 * mid_mask) * u_dim, 0.0, 0.92);
	if (alpha <= 0.005) {
		discard;
	}

	ALBEDO = col * (intensity * (0.85 + 0.35 * core_mask)) * v_strength;
	ALPHA = alpha;
}
