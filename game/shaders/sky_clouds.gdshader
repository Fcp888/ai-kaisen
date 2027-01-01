shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

// 零贴图纯程序化风格化云海着色器（参考 gdq3d:Clouds2DDemo, MIT）。
// 零 sampler2D；所有 smoothstep 均严格满足 edge0 < edge1（RTX 5060 驱动兼容红线）。
uniform vec3 cloud_color : source_color = vec3(0.96, 0.98, 1.0);
uniform vec3 tint_color : source_color = vec3(0.56, 0.78, 0.88);
uniform float speed : hint_range(0.0, 2.0) = 0.045;
uniform float opacity : hint_range(0.0, 1.0) = 0.58;
uniform float cloud_scale : hint_range(1.0, 16.0) = 5.2;
uniform float inner_fade_start : hint_range(0.0, 0.75) = 0.15;
uniform float inner_fade_end : hint_range(0.05, 0.90) = 0.34;
uniform float outer_fade_start : hint_range(0.40, 0.92) = 0.60;
uniform float outer_fade_end : hint_range(0.50, 1.0) = 0.98;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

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

float cloud_fbm(vec2 p) {
	float total = 0.0;
	float amp = 0.54;
	mat2 rot = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8));
	for (int i = 0; i < 3; i++) {
		total += value_noise(p) * amp;
		p = rot * p * 2.03 + vec2(3.1, 1.7);
		amp *= 0.48;
	}
	return total;
}

float cloud_detail(vec2 p) {
	float n0 = value_noise(p);
	float n1 = value_noise(p * 2.07 + vec2(5.3, 2.9));
	return n0 * 0.66 + n1 * 0.34;
}

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float r = length(centered);

	// 中心竞技场区域淡出避开遮挡，外缘平滑消隐避免圆盘边界可见。
	float inner_a = clamp(inner_fade_start, 0.0, 0.85);
	float inner_b = max(inner_a + 0.01, clamp(inner_fade_end, 0.02, 0.95));
	float outer_a = clamp(outer_fade_start, 0.35, 0.94);
	float outer_b = max(outer_a + 0.01, clamp(outer_fade_end, 0.40, 1.0));

	float inner_mask = smoothstep(inner_a, inner_b, r);
	float outer_mask = 1.0 - smoothstep(outer_a, outer_b, r);
	float radial_mask = inner_mask * outer_mask;
	if (radial_mask <= 0.004) {
		discard;
	}

	float t = TIME * speed;
	vec2 uv_main = centered * cloud_scale + vec2(t, t * 0.37);
	float base_n = cloud_fbm(uv_main);

	// 双层错速漂移 + 轻微域扭曲，形成柔软层叠的风格化云团。
	vec2 uv_wisp = centered * (cloud_scale * 1.62) + vec2(-t * 0.62, t * 0.48) + vec2(base_n * 0.55, -base_n * 0.35);
	float detail_n = cloud_detail(uv_wisp);
	float density = base_n * 0.68 + detail_n * 0.32;

	float body_mask = smoothstep(0.36, 0.72, density);
	float crest_mask = smoothstep(0.50, 0.84, density);
	float wisp_mask = smoothstep(0.24, 0.58, detail_n);
	float far_haze = smoothstep(0.45, 0.95, r);

	// 云底染环境辅色，云顶受主色提亮，远景自然过渡到柔和大气色。
	vec3 col = mix(tint_color, cloud_color, crest_mask * 0.86 + 0.14);
	col = mix(col, tint_color, far_haze * 0.32);

	float cloud_alpha = body_mask * (0.78 + 0.22 * wisp_mask);
	float alpha = clamp(cloud_alpha * radial_mask * opacity * u_dim, 0.0, 0.88);
	if (alpha <= 0.004) {
		discard;
	}

	ALBEDO = col;
	ALPHA = alpha;
}
