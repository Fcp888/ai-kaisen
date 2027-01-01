shader_type spatial;
render_mode cull_disabled, unshaded;

// 远景山脊树冠纯程序化风摆与清雅光影渐变着色器（参考 gdq3d:WindTreesDemo, MIT）
// 零外部贴图、零 sampler2D，适配 RTX 5060 Vulkan；全部 smoothstep 严格满足 edge0 < edge1。

uniform vec3 top_color : source_color = vec3(0.32, 0.62, 0.42);
uniform vec3 base_color : source_color = vec3(0.08, 0.23, 0.18);
uniform vec3 haze_color : source_color = vec3(0.36, 0.52, 0.45);
uniform vec2 wind_dir = vec2(0.84, 0.54);
uniform float wind_speed : hint_range(0.1, 4.0) = 1.15;
uniform float sway_strength : hint_range(0.0, 2.5) = 0.65;
uniform float gust_scale : hint_range(0.005, 0.2) = 0.032;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

varying float v_height;
varying float v_radial;
varying float v_tint;
varying float v_haze;
varying float v_gust;
varying float v_sun;

float _canopy_wave(vec2 p, float t) {
	float w1 = sin(p.x * 1.10 + p.y * 0.72 + t);
	float w2 = sin(p.x * 2.15 - p.y * 1.38 + t * 1.57) * 0.45;
	float w3 = cos(p.x * 0.68 + p.y * 1.85 - t * 0.79) * 0.30;
	return (w1 + w2 + w3) / 1.75;
}

void vertex() {
	float phase = INSTANCE_CUSTOM.x;
	float sway_mul = max(INSTANCE_CUSTOM.y, 0.45);
	v_tint = clamp(INSTANCE_CUSTOM.z, 0.0, 1.0);
	v_haze = clamp(INSTANCE_CUSTOM.w, 0.0, 1.0);

	// UV.y = 0.0 为树根（严格静止），UV.y = 1.0 为树梢（轻柔风摆）
	v_height = clamp(UV.y, 0.0, 1.0);
	v_radial = clamp(UV.x, 0.0, 1.0);
	float root_lock = smoothstep(0.08, 1.0, v_height);
	float bend = root_lock * root_lock;

	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 dir_w = normalize(wind_dir);
	vec2 gust_uv = world_pos.xz * gust_scale - dir_w * (TIME * wind_speed * 0.28);
	float wave = _canopy_wave(gust_uv, TIME * wind_speed + phase);
	float crown_flutter = sin(TIME * (wind_speed * 2.35) + phase * 2.7 + VERTEX.y * 5.2 + world_pos.x * 0.12) * 0.16 * v_radial;
	v_gust = clamp(wave * 0.5 + 0.5, 0.0, 1.0);

	// 将世界风向映射到实例局部空间，保证整片远景山林顺风同向摇曳
	vec3 local_wind = (inverse(MODEL_MATRIX) * vec4(dir_w.x, 0.0, dir_w.y, 0.0)).xyz;
	vec2 wind_xz = length(local_wind.xz) > 0.001 ? normalize(local_wind.xz) : vec2(1.0, 0.0);

	float disp = (wave * 0.72 + 0.28 + crown_flutter) * sway_strength * sway_mul * bend;
	VERTEX.x += wind_xz.x * disp;
	VERTEX.z += wind_xz.y * disp;
	VERTEX.y -= abs(disp) * 0.14 * root_lock;

	// 计算柔和定向日照因子，保持与远山一致的清雅明暗层次
	vec3 world_n = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 sun_dir = normalize(vec3(-0.48, 0.62, -0.62));
	v_sun = clamp(dot(world_n, sun_dir) * 0.5 + 0.5, 0.0, 1.0);
}

void fragment() {
	float grad = smoothstep(0.12, 0.96, v_height);
	vec3 col = mix(base_color, top_color, grad);

	// 树干与内冠微沉，外沿受光与阵风掠过时泛出柔和清光
	float trunk_shade = smoothstep(0.0, 0.35, v_height);
	col *= mix(0.76, 1.0, trunk_shade);
	float sun_lift = smoothstep(0.32, 0.92, v_sun) * (0.35 + 0.65 * v_radial);
	float gust_sheen = smoothstep(0.35, 0.95, v_gust) * smoothstep(0.42, 1.0, v_height);
	vec3 sunlit_tint = mix(top_color, vec3(0.92, 0.95, 0.86), 0.26);
	col = mix(col, sunlit_tint, (sun_lift * 0.22 + gust_sheen * 0.16) * (0.75 + 0.25 * v_tint));

	// 远景山岚雾气融合（山脚雾浓、树梢清透，远层叠加层次雾）
	float foot_mist = (1.0 - smoothstep(0.05, 0.72, v_height)) * 0.42;
	float total_mist = clamp(foot_mist + v_haze * 0.48, 0.0, 0.72);
	col = mix(col, haze_color, total_mist);

	ALBEDO = col * u_dim;
}
