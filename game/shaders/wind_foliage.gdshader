shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

// 纯程序化风吹草叶/竹叶顶点着色器（灵感源自 gdq3d:WindGrassDemo, MIT）
// 零外部贴图依赖，适配 RTX 5060 Vulkan 与移动端；所有 smoothstep 均满足 edge0 < edge1。

uniform vec4 u_base_color : source_color = vec4(0.14, 0.34, 0.16, 1.0);
uniform vec4 u_tip_color : source_color = vec4(0.56, 0.78, 0.32, 1.0);
uniform vec4 u_warm_tip : source_color = vec4(0.84, 0.88, 0.44, 1.0);
uniform vec2 u_wind_dir = vec2(0.86, 0.51);
uniform float u_wind_speed : hint_range(0.1, 6.0) = 1.65;
uniform float u_wind_strength : hint_range(0.0, 1.5) = 0.28;
uniform float u_gust_scale : hint_range(0.02, 1.0) = 0.19;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

varying float v_height;
varying float v_tint;
varying float v_gust;

float _wind_wave(vec2 p, float t) {
	float w1 = sin(p.x * 1.15 + p.y * 0.75 + t);
	float w2 = sin(p.x * 2.35 - p.y * 1.45 + t * 1.62) * 0.5;
	float w3 = cos(p.x * 0.62 + p.y * 1.95 - t * 0.83) * 0.35;
	return (w1 + w2 + w3) / 1.85;
}

void vertex() {
	float phase = INSTANCE_CUSTOM.x;
	float sway_mul = max(INSTANCE_CUSTOM.y, 0.45);
	v_tint = clamp(INSTANCE_CUSTOM.z, 0.0, 1.0);
	float height_mul = max(INSTANCE_CUSTOM.w, 0.5);

	// UV.y = 1.0 为叶根，UV.y = 0.0 为叶尖，确保根部牢牢锚定地面
	v_height = clamp(1.0 - UV.y, 0.0, 1.0);
	float bend = v_height * v_height;

	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 dir_w = normalize(u_wind_dir);
	vec2 gust_uv = world_pos.xz * u_gust_scale - dir_w * (TIME * u_wind_speed * 0.38);
	float wave = _wind_wave(gust_uv, TIME * u_wind_speed + phase);
	float flutter = sin(TIME * (u_wind_speed * 2.75) + phase * 3.1 + VERTEX.x * 6.0) * 0.18;
	v_gust = clamp(wave * 0.5 + 0.5, 0.0, 1.0);

	// 将世界风向投影到实例局部空间，保证不同朝向草簇顺风一致倾倒
	vec3 local_wind = (inverse(MODEL_MATRIX) * vec4(dir_w.x, 0.0, dir_w.y, 0.0)).xyz;
	vec2 wind_xz = length(local_wind.xz) > 0.001 ? normalize(local_wind.xz) : vec2(1.0, 0.0);

	float disp = (wave * 0.72 + 0.28 + flutter) * u_wind_strength * sway_mul * height_mul * bend;
	VERTEX.x += wind_xz.x * disp;
	VERTEX.z += wind_xz.y * disp;
	VERTEX.y -= abs(disp) * 0.22 * v_height;
}

void fragment() {
	float tip_factor = smoothstep(0.18, 0.96, v_height);
	vec3 leaf_col = mix(u_base_color.rgb, u_tip_color.rgb, tip_factor);
	float warm_mask = smoothstep(0.55, 1.0, v_height) * (0.45 + 0.55 * v_tint);
	leaf_col = mix(leaf_col, u_warm_tip.rgb, warm_mask * 0.58);

	// 顺风阵风掠过时叶尖泛起柔和日光高光
	float sun_sheen = smoothstep(0.45, 0.95, v_gust) * smoothstep(0.40, 1.0, v_height);
	ALBEDO = leaf_col * u_dim;
	ROUGHNESS = mix(0.84, 0.52, tip_factor);
	SPECULAR = 0.28;
	EMISSION = u_warm_tip.rgb * (0.04 + 0.11 * sun_sheen) * u_dim;
}
