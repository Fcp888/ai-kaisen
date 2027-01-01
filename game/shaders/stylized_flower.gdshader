shader_type spatial;
render_mode cull_disabled;

// 纯程序化风格化山花着色器（灵感源自 sketch:flower_field, MIT）
// 零外部贴图；支持十字/星形花瓣着色、顶底渐变与微风摆动；所有 smoothstep 均严格满足 a < b。

uniform vec4 u_stem_base : source_color = vec4(0.14, 0.34, 0.16, 1.0);
uniform vec4 u_stem_tip : source_color = vec4(0.46, 0.72, 0.32, 1.0);
uniform vec4 u_petal_pink : source_color = vec4(0.96, 0.72, 0.81, 1.0);
uniform vec4 u_petal_white : source_color = vec4(0.95, 0.97, 0.93, 1.0);
uniform vec4 u_petal_cyan : source_color = vec4(0.68, 0.91, 0.89, 1.0);
uniform vec4 u_stamen_color : source_color = vec4(0.98, 0.86, 0.42, 1.0);
uniform vec2 u_wind_dir = vec2(0.84, 0.54);
uniform float u_wind_speed : hint_range(0.1, 5.0) = 1.45;
uniform float u_wind_strength : hint_range(0.0, 0.8) = 0.19;
uniform float u_gust_scale : hint_range(0.02, 1.0) = 0.17;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

varying float v_height;
varying float v_hue;
varying float v_bloom;
varying float v_part_mask;
varying float v_petal_r;
varying float v_petal_angle;
varying float v_gust;

float _flower_wave(vec2 p, float t) {
	float w1 = sin(p.x * 1.12 + p.y * 0.78 + t);
	float w2 = sin(p.x * 2.18 - p.y * 1.36 + t * 1.54) * 0.45;
	float w3 = cos(p.x * 0.68 + p.y * 1.84 - t * 0.76) * 0.30;
	return (w1 + w2 + w3) / 1.75;
}

void vertex() {
	float phase = INSTANCE_CUSTOM.x;
	v_hue = clamp(INSTANCE_CUSTOM.y, 0.0, 1.0);
	float sway_mul = max(INSTANCE_CUSTOM.z, 0.45);
	v_bloom = clamp(INSTANCE_CUSTOM.w, 0.65, 1.25);

	// COLOR.r: 0=茎叶, 1=花瓣; COLOR.g: 花心到瓣尖径向距离; COLOR.b: 星形瓣角相位
	v_part_mask = COLOR.r;
	v_petal_r = COLOR.g;
	v_petal_angle = COLOR.b;

	// UV.y = 1.0 为根部，UV.y = 0.0 为花冠顶部，确保根部牢牢锚定地面
	v_height = clamp(1.0 - UV.y, 0.0, 1.0);
	float bend = v_height * v_height;

	vec3 world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec2 dir_w = normalize(u_wind_dir);
	vec2 gust_uv = world_pos.xz * u_gust_scale - dir_w * (TIME * u_wind_speed * 0.34);
	float wave = _flower_wave(gust_uv, TIME * u_wind_speed + phase);
	float flutter = sin(TIME * (u_wind_speed * 2.4) + phase * 2.7 + VERTEX.x * 5.0) * 0.14;
	v_gust = clamp(wave * 0.5 + 0.5, 0.0, 1.0);

	vec3 local_wind = (inverse(MODEL_MATRIX) * vec4(dir_w.x, 0.0, dir_w.y, 0.0)).xyz;
	vec2 wind_xz = length(local_wind.xz) > 0.001 ? normalize(local_wind.xz) : vec2(1.0, 0.0);

	float disp = (wave * 0.72 + 0.24 + flutter) * u_wind_strength * sway_mul * bend;
	VERTEX.x += wind_xz.x * disp;
	VERTEX.z += wind_xz.y * disp;
	VERTEX.y -= abs(disp) * 0.16 * v_height;

	// 柔和法线上偏，还原风格化花丛漫反射质感
	NORMAL = normalize(mix(NORMAL, vec3(0.0, 1.0, 0.0), 0.72));
}

void fragment() {
	// 茎叶自底向顶的嫩绿渐变
	float stem_grad = smoothstep(0.06, 0.74, v_height);
	vec3 stem_col = mix(u_stem_base.rgb, u_stem_tip.rgb, stem_grad);

	// 依据 INSTANCE_CUSTOM.y 在浅粉 / 月白 / 淡青三组清雅花色间区分色调
	float to_white = smoothstep(0.18, 0.48, v_hue);
	float to_cyan = smoothstep(0.56, 0.86, v_hue);
	vec3 petal_base = mix(u_petal_pink.rgb, u_petal_white.rgb, to_white);
	petal_base = mix(petal_base, u_petal_cyan.rgb, to_cyan);

	// 星形/十字花瓣径向纹理与花心金蕊高光
	float star_rib = 0.5 + 0.5 * sin(v_petal_angle * 31.4159265);
	float tip_lift = smoothstep(0.32, 0.96, v_petal_r);
	float core_mask = 1.0 - smoothstep(0.10, 0.40, v_petal_r);
	vec3 petal_col = mix(petal_base * 0.92, petal_base * 1.08, tip_lift * (0.65 + 0.35 * star_rib));
	petal_col = mix(petal_col, u_stamen_color.rgb, core_mask * 0.82);

	float petal_mask = smoothstep(0.35, 0.65, v_part_mask);
	vec3 final_col = mix(stem_col, petal_col, petal_mask);

	// 柔和底暗顶亮渐变（避免生硬阴影，突出花冠通透感）
	float ao_grad = mix(0.46, 1.0, smoothstep(0.0, 0.58, v_height));
	float sheen = smoothstep(0.45, 0.95, v_gust) * petal_mask;

	ALBEDO = final_col * ao_grad * u_dim;
	ROUGHNESS = mix(0.86, 0.54, petal_mask);
	SPECULAR = mix(0.14, 0.28, petal_mask);
	EMISSION = petal_col * petal_mask * (0.06 + 0.10 * sheen) * v_bloom * u_dim;
}
