shader_type spatial;
render_mode unshaded, cull_disabled, blend_add, depth_draw_never;

// 纯程序化「超空间棱晶圣物」着色器（参考 gdq3d:ImpossibleCubeDemo, MIT）
// 零外部纹理采样，适配 RTX 5060 Vulkan 与移动端；所有 smoothstep 严格满足 a < b。

uniform vec3 edge_color : source_color = vec3(0.42, 0.86, 1.0);
uniform vec3 core_color : source_color = vec3(0.16, 0.34, 0.92);
uniform float intensity : hint_range(0.0, 3.0) = 1.0;
uniform float pulse_speed : hint_range(0.1, 4.0) = 0.85;
uniform float grid_density : hint_range(2.0, 10.0) = 4.5;
uniform float is_octahedron : hint_range(0.0, 1.0) = 0.0;

varying vec3 v_local_pos;
varying vec3 v_ray_local;

float _grid_lines_3d(vec3 p, float freq) {
	vec3 cell = abs(fract(p * freq - 0.5) - 0.5);
	float d = min(min(cell.x, cell.y), cell.z);
	return 1.0 - smoothstep(0.022, 0.072, d);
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

	// 棱边发光线框：立方体按四边 UV 计算，八面体按三角形三边重心 UV 计算。
	float cube_border = min(min(UV.x, 1.0 - UV.x), min(UV.y, 1.0 - UV.y));
	float tri_border = min(min(UV.x, UV.y), max(0.0, 1.0 - UV.x - UV.y));
	float border_dist = mix(cube_border, tri_border, step(0.5, is_octahedron));

	float edge_sharp = 1.0 - smoothstep(0.015, 0.058, border_dist);
	float edge_halo = 1.0 - smoothstep(0.035, 0.175, border_dist);

	// 内部错位幻视能量网格：沿局部视线做双层视差折射投影，呈现不可能空间纵深感。
	vec3 ray_dir = normalize(v_ray_local);
	float t = TIME * pulse_speed;
	vec3 drift_a = vec3(t * 0.12, -t * 0.09, t * 0.07);
	vec3 drift_b = vec3(-t * 0.08, t * 0.14, -t * 0.11);

	vec3 p_inner = v_local_pos + ray_dir * 0.32 + drift_a;
	vec3 p_deep = v_local_pos * 1.18 + ray_dir * 0.74 + drift_b;
	float inner_grid = _grid_lines_3d(p_inner, grid_density);
	float deep_grid = _grid_lines_3d(p_deep, grid_density * 0.65);

	// 棱面掠射菲涅耳与斜向光带，强化立体层次且不遮挡背景。
	vec3 n_dir = normalize(NORMAL);
	vec3 v_dir = normalize(VIEW);
	float ndotv = clamp(abs(dot(n_dir, v_dir)), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, 2.3);
	float scan_band = smoothstep(0.52, 0.94, 0.5 + 0.5 * sin(v_local_pos.y * 5.2 - t * 2.1 + v_local_pos.x * 2.4));

	// 慢速脉冲色偏：围绕领域主色做克制的相位色散。
	float pulse = 0.78 + 0.22 * sin(t * 1.35 + v_local_pos.y * 1.4);
	float shift_phase = 0.5 + 0.5 * sin(t * 0.65 + dot(v_local_pos, vec3(1.1, 1.5, 0.85)));
	vec3 chroma_a = vec3(edge_color.r * 1.06, edge_color.g * 0.94, edge_color.b * 1.10);
	vec3 chroma_b = vec3(edge_color.b * 0.88, edge_color.r * 1.04, edge_color.g * 1.08);
	vec3 shifted_edge = mix(edge_color, mix(chroma_a, chroma_b, shift_phase), 0.24);
	vec3 shifted_core = mix(core_color, shifted_edge, 0.22 * scan_band);

	vec3 final_col = shifted_core * (0.12 + inner_grid * 0.52 + deep_grid * 0.34 + scan_band * 0.16)
			+ shifted_edge * (edge_sharp * 1.28 + edge_halo * 0.38 + fresnel * 0.44);
	final_col = min(final_col * pulse * intensity, vec3(1.85));

	float alpha = (edge_sharp * 0.88 + edge_halo * 0.30 + inner_grid * 0.32 + deep_grid * 0.20 + fresnel * 0.24) * intensity;
	alpha = clamp(alpha, 0.0, 0.92);
	if (alpha <= 0.004) {
		discard;
	}

	ALBEDO = final_col;
	ALPHA = alpha;
}
