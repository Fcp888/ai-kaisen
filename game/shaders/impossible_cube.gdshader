shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 纯程序化「四角色领域高空圣物」着色器（零外部纹理采样，适配 RTX 5060 Vulkan 与移动端）。
// 所有 smoothstep 严格满足 a < b；fragment() 内零 return。
// u_relic_mode: 0=whale 深海潮汐, 1=claude 赤金律令, 2=chatgpt 圣白日冕, 3=gemini 虹彩棱晶。

uniform vec3 edge_color : source_color = vec3(0.42, 0.86, 1.0);
uniform vec3 core_color : source_color = vec3(0.16, 0.34, 0.92);
uniform float intensity : hint_range(0.0, 3.0) = 1.0;
uniform float pulse_speed : hint_range(0.1, 4.0) = 0.85;
uniform float grid_density : hint_range(2.0, 10.0) = 4.5;
uniform float is_octahedron : hint_range(0.0, 1.0) = 0.0;
uniform int u_relic_mode = 3;

varying vec3 v_local_pos;
varying vec3 v_ray_local;

float _grid_lines_3d(vec3 p, float freq) {
	vec3 cell = abs(fract(p * freq - 0.5) - 0.5);
	float d = min(min(cell.x, cell.y), cell.z);
	return 1.0 - smoothstep(0.022, 0.072, d);
}

float _wave_caustics(vec3 p, float t) {
	float w1 = sin(p.y * 5.2 - t * 1.9 + sin(p.x * 3.4 + p.z * 3.1));
	float w2 = cos(p.x * 4.6 + p.z * 4.6 + t * 1.4 - p.y * 2.2);
	float crest = 0.5 + 0.5 * (w1 * 0.58 + w2 * 0.42);
	return smoothstep(0.46, 0.92, crest);
}

float _decree_runes(vec3 p, float freq, float t) {
	vec2 q = abs(fract(p.xy * (freq * 0.55)) - 0.5);
	float bar = 1.0 - smoothstep(0.03, 0.09, min(q.x, q.y));
	float seal_band = smoothstep(0.58, 0.95, 0.5 + 0.5 * sin(p.y * 7.0 - t * 1.5));
	return clamp(bar * 0.72 + seal_band * 0.35, 0.0, 1.0);
}

float _solar_rays(vec3 p, float t) {
	float ang = atan(p.y, p.x + 0.0001);
	float rays = 0.5 + 0.5 * cos(ang * 8.0 + t * 1.1);
	float shimmer = 0.5 + 0.5 * sin(length(p) * 6.5 - t * 2.4);
	return smoothstep(0.35, 0.92, rays * 0.65 + shimmer * 0.35);
}

void vertex() {
	v_local_pos = VERTEX;
	vec3 cam_local = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	v_ray_local = VERTEX - cam_local;
}

void fragment() {
	if (intensity <= 0.002) {
		discard;
	}

	float cube_border = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	float tri_border = min(min(UV.x, UV.y), max(0.0, 1.0 - UV.x - UV.y));
	float border_dist = mix(cube_border, tri_border, step(0.5, is_octahedron));

	float edge_sharp = 1.0 - smoothstep(0.015, 0.058, border_dist);
	float edge_halo = 1.0 - smoothstep(0.035, 0.175, border_dist);

	vec3 ray_dir = normalize(v_ray_local);
	float t = TIME * pulse_speed;
	vec3 n_dir = normalize(NORMAL);
	vec3 v_dir = normalize(VIEW);
	float ndotv = clamp(abs(dot(n_dir, v_dir)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.2);

	float pattern_a = 0.0;
	float pattern_b = 0.0;
	float scan_band = 0.0;
	vec3 shifted_edge = edge_color;
	vec3 shifted_core = core_color;
	float pulse = 0.84 + 0.16 * sin(t * 1.25 + v_local_pos.y * 1.3);

	if (u_relic_mode == 0) {
		// Whale：深海潮汐焦散与慢速柔波律动
		pattern_a = _wave_caustics(v_local_pos + ray_dir * 0.22, t);
		pattern_b = _wave_caustics(v_local_pos * 1.35 - ray_dir * 0.35, t * 0.72);
		scan_band = smoothstep(0.45, 0.92, 0.5 + 0.5 * sin(v_local_pos.y * 3.8 - t * 1.35));
		vec3 aqua = vec3(0.28, 0.92, 0.96);
		shifted_edge = mix(edge_color, aqua, 0.32 * scan_band);
		shifted_core = mix(core_color, shifted_edge, 0.28 * pattern_a);
		pulse = 0.82 + 0.18 * sin(t * 0.95 + v_local_pos.y * 1.1);
	} else if (u_relic_mode == 1) {
		// Claude：赤金律令法印正交刻纹与庄严脉动
		pattern_a = _decree_runes(v_local_pos + ray_dir * 0.14, grid_density, t);
		pattern_b = _grid_lines_3d(v_local_pos + vec3(0.0, -t * 0.08, 0.0), grid_density * 0.55);
		scan_band = smoothstep(0.54, 0.95, 0.5 + 0.5 * sin(v_local_pos.y * 4.5 - t * 1.6));
		vec3 gilt = vec3(1.0, 0.78, 0.32);
		shifted_edge = mix(edge_color, gilt, 0.36 * (0.4 + 0.6 * scan_band));
		shifted_core = mix(core_color, edge_color, 0.24 * pattern_a);
		pulse = 0.86 + 0.14 * sin(t * 0.85);
	} else if (u_relic_mode == 2) {
		// ChatGPT：圣白黄金八芒日冕光辉
		pattern_a = _solar_rays(v_local_pos + ray_dir * 0.18, t);
		pattern_b = smoothstep(0.42, 0.94, 0.5 + 0.5 * sin(length(v_local_pos) * 5.4 - t * 2.1));
		scan_band = smoothstep(0.48, 0.92, 0.5 + 0.5 * cos(v_local_pos.x * 3.2 - t * 1.8));
		vec3 holy_gold = vec3(1.0, 0.94, 0.74);
		shifted_edge = mix(edge_color, holy_gold, 0.34 * pattern_a);
		shifted_core = mix(core_color, vec3(0.96, 0.98, 1.0), 0.38 * pattern_b);
		pulse = 0.88 + 0.12 * sin(t * 1.45 + length(v_local_pos));
	} else {
		// Gemini：虹彩紫青超空间双层视差网格 + 色散相位差
		vec3 drift_a = vec3(t * 0.15, -t * 0.11, t * 0.09);
		vec3 drift_b = vec3(-t * 0.10, t * 0.16, -t * 0.13);
		pattern_a = _grid_lines_3d(v_local_pos + ray_dir * 0.34 + drift_a, grid_density);
		pattern_b = _grid_lines_3d(v_local_pos * 1.2 + ray_dir * 0.76 + drift_b, grid_density * 0.65);
		scan_band = smoothstep(0.50, 0.94, 0.5 + 0.5 * sin(v_local_pos.y * 5.4 - t * 2.5 + v_local_pos.x * 2.6));
		float shift_phase = 0.5 + 0.5 * sin(t * 1.15 + dot(v_local_pos, vec3(1.3, 1.7, 0.95)));
		vec3 cyan_prism = vec3(0.28, 0.92, 1.0);
		vec3 magenta_prism = vec3(0.96, 0.44, 0.90);
		shifted_edge = mix(edge_color, mix(cyan_prism, magenta_prism, shift_phase), 0.44);
		shifted_core = mix(core_color, shifted_edge, 0.30 * scan_band);
		pulse = 0.80 + 0.20 * sin(t * 1.9 + v_local_pos.y * 1.6);
	}

	vec3 final_col = shifted_core * (0.14 + pattern_a * 0.52 + pattern_b * 0.34 + scan_band * 0.18)
			+ shifted_edge * (edge_sharp * 1.32 + edge_halo * 0.42 + fresnel * 0.48);
	final_col = min(final_col * pulse * intensity, vec3(1.90));

	float alpha = (edge_sharp * 0.88 + edge_halo * 0.32 + pattern_a * 0.32 + pattern_b * 0.20 + fresnel * 0.26) * intensity;
	alpha = clamp(alpha, 0.0, 0.92);
	if (alpha <= 0.004) {
		discard;
	}

	ALBEDO = final_col;
	ALPHA = alpha;
}
