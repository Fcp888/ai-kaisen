extends RefCounted
## 五个舞台共用的天空和边界着色器。地板着色器与碰撞尺寸一起保留在 ArenaBuilder。

const SKY := """
shader_type sky;
uniform float u_time = 0.0;
uniform float u_domain = 0.0;
uniform int u_stage_mode = 0;

float hash21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise2(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
			   mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0; float a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * noise2(p); p = p * 2.03 + 17.7; a *= 0.5; }
	return v;
}

void sky() {
	vec3 dir = EYEDIR;
	float h = clamp(dir.y, -1.0, 1.0);
	float th = clamp(h, 0.0, 1.0);

	vec2 sp = dir.xz / (abs(dir.y) + 0.62) * 55.0;
	vec2 cell = floor(sp);
	vec2 fr = fract(sp) - 0.5;
	float sh = hash21(cell);
	vec2 off = (vec2(hash21(cell + 11.3), hash21(cell + 27.7)) - 0.5) * 0.7;
	float star = (1.0 - smoothstep(0.0, 0.10, length(fr - off))) * step(0.80, sh);
	float tw = 0.53 + 0.42 * sin(u_time * (1.2 + sh * 3.2) + sh * 41.0);
	vec3 moon_dir = normalize(vec3(0.38, 0.62, -0.55));
	float mdot = clamp(dot(dir, moon_dir), -1.0, 1.0);
	float halo = pow(max(mdot, 0.0), 70.0) * 0.55 + pow(max(mdot, 0.0), 420.0) * 1.1;

	vec3 col = vec3(0.0);
	if (u_stage_mode == 1) {
		// ---- 浮空仙岛：青碧天穹 + 层叠云海 + 温润金辉 ----
		vec3 horizon_j = vec3(0.62, 0.76, 0.72);
		vec3 mid_j     = vec3(0.24, 0.58, 0.64);
		vec3 zenith_j  = vec3(0.07, 0.24, 0.40);
		col = mix(horizon_j, mid_j, smoothstep(0.0, 0.26, th));
		col = mix(col, zenith_j, smoothstep(0.18, 0.82, th));
		col = mix(vec3(0.14, 0.28, 0.30), col, smoothstep(-0.22, 0.02, h));
		vec2 cp = dir.xz / (abs(dir.y) + 0.36) * 2.2 + vec2(u_time * 0.018, -u_time * 0.008);
		float cloud_n = fbm(cp);
		float sun_d = clamp(dot(dir, normalize(vec3(0.45, 0.38, -0.78))), 0.0, 1.0);
		// 云底和暖边共用一次噪声，避免多采样整片天空。
		float bank = cloud_n + 0.15 - abs(h - 0.12) * 0.94;
		float cloud_band = smoothstep(0.33, 0.70, bank);
		float lining = 1.0 - smoothstep(0.0, 0.095, abs(bank - 0.46));
		vec3 cloud_col = mix(vec3(0.61, 0.79, 0.80), vec3(0.98, 0.85, 0.59), sun_d * sun_d);
		col = mix(col, cloud_col, cloud_band * 0.74);
		col += vec3(1.0, 0.82, 0.49) * (lining * sun_d * 0.10 + pow(sun_d, 28.0) * 0.24 + pow(sun_d, 260.0) * 0.46);
		col = min(col, vec3(0.96));
	} else if (u_stage_mode == 2) {
		// ---- 霓虹算力塔：深靛赛博夜空 + 地平线紫青网格辉光 + 光柱 ----
		vec3 horizon_c2 = vec3(0.20, 0.10, 0.34);
		vec3 zenith_c2  = vec3(0.016, 0.020, 0.068);
		col = mix(horizon_c2, zenith_c2, smoothstep(0.0, 0.52, th));
		col = mix(vec3(0.014, 0.016, 0.042), col, smoothstep(-0.18, 0.02, h));
		float scan = (1.0 - smoothstep(0.0, 0.022, abs(fract(th * 20.0 - u_time * 0.08) - 0.5))) * (1.0 - smoothstep(0.0, 0.28, th));
		col += mix(vec3(0.24, 0.82, 1.0), vec3(0.76, 0.32, 1.0), 0.5 + 0.5 * sin(dir.x * 2.5)) * scan * 0.09;
		float azimuth = dot(dir.xz, dir.xz) > 0.0 ? atan(dir.z, dir.x) : 0.0;
		float beams = pow(max(0.0, sin(azimuth * 8.0 + 0.6)), 14.0) * (1.0 - smoothstep(0.02, 0.45, th));
		col += mix(vec3(0.18, 0.78, 1.0), vec3(0.72, 0.28, 1.0), 0.5 + 0.5 * cos(dir.x * 4.0)) * beams * 0.20;
		col += vec3(0.84, 0.90, 1.0) * star * tw * smoothstep(0.12, 0.42, th) * 0.95;
		col = min(col, vec3(0.95));
	} else if (u_stage_mode == 3) {
		// ---- 玄冰剑阁：寒夜冰穹 + 冰青剑光极光 + 高山雪雾 ----
		vec3 horizon_f = vec3(0.22, 0.38, 0.56);
		vec3 mid_f     = vec3(0.08, 0.19, 0.34);
		vec3 zenith_f  = vec3(0.018, 0.045, 0.115);
		col = mix(horizon_f, mid_f, smoothstep(0.0, 0.28, th));
		col = mix(col, zenith_f, smoothstep(0.18, 0.78, th));
		col = mix(vec3(0.08, 0.14, 0.22), col, smoothstep(-0.20, 0.02, h));
		float f_aur = smoothstep(-0.15, 0.85, sin(dir.x * 3.8 + u_time * 0.14) * cos(dir.z * 2.9 - u_time * 0.10));
		float f_curtain = f_aur * smoothstep(0.08, 0.32, th) * (1.0 - smoothstep(0.50, 0.94, th));
		float lower_fold = 1.0 - smoothstep(0.0, 0.062, abs(h - 0.22 - 0.19 * f_aur));
		col += mix(vec3(0.28, 0.88, 0.96), vec3(0.42, 0.44, 1.0), 0.5 + 0.5 * sin(dir.x * 2.2)) * f_curtain * (0.33 + lower_fold * 0.15);
		col += vec3(0.90, 0.96, 1.0) * star * tw * smoothstep(0.14, 0.45, th) * 0.90;
		float sun_f = clamp(dot(dir, normalize(vec3(-0.42, 0.42, -0.80))), 0.0, 1.0);
		col += vec3(0.84, 0.94, 1.0) * (pow(sun_f, 40.0) * 0.16 + pow(sun_f, 320.0) * 0.32);
		col = min(col, vec3(0.95));
	} else if (u_stage_mode == 4) {
		vec3 sun_dir = normalize(vec3(-0.48, 0.32, -0.82));
		float sun = clamp(dot(dir, sun_dir), 0.0, 1.0);
		float mist = fbm(dir.xz * 4.0 + h * 2.0);
		vec3 haze = mix(vec3(0.36, 0.55, 0.49), vec3(0.86, 0.70, 0.42), sun * sun);
		float valley_mist = 1.0 - smoothstep(0.0, 0.14, abs(h - 0.06 - mist * 0.16));
		haze = mix(haze, vec3(0.76, 0.79, 0.64), valley_mist * 0.34);
		col = mix(haze, vec3(0.11, 0.34, 0.35), smoothstep(0.04, 0.48, h + mist * 0.09));
		col = mix(col, vec3(0.035, 0.09, 0.16), smoothstep(0.32, 0.88, h));
		col = mix(vec3(0.045, 0.12, 0.11), col, smoothstep(-0.12, 0.08, h));
		vec2 ray = vec2(dot(dir, normalize(cross(sun_dir, vec3(0.0, 1.0, 0.0)))), h - sun_dir.y);
		float ray_angle = dot(ray, ray) > 0.000001 ? atan(ray.y, ray.x) : 0.0;
		float shafts = pow(0.5 + 0.5 * sin(ray_angle * 19.0 + mist * 4.0), 6.0);
		col += vec3(0.96, 0.70, 0.30) * (pow(sun, 14.0) * (0.24 + shafts * 0.16) + smoothstep(0.998, 0.999, sun));
		col = min(col, vec3(0.96));
	} else {
		// ---- 星海神殿：黄昏星穹 + 蓝紫极光 + 星环皓月 ----
		vec3 horizon_c = vec3(0.98, 0.50, 0.20);
		vec3 dusk_c    = vec3(0.46, 0.19, 0.44);
		vec3 zenith_c  = vec3(0.040, 0.060, 0.185);
		col = mix(horizon_c, dusk_c, smoothstep(0.0, 0.20, th));
		col = mix(col, zenith_c, smoothstep(0.10, 0.62, th));
		col = mix(vec3(0.030, 0.024, 0.058), col, smoothstep(-0.18, 0.015, h));
		float aw1 = sin(dir.x * 2.9 + u_time * 0.16) * cos(dir.z * 2.5 - u_time * 0.11);
		float aw2 = sin(dir.x * 5.6 - dir.z * 3.8 + u_time * 0.22) * 0.45;
		float aur = smoothstep(-0.20, 0.88, aw1 + aw2);
		float curtain = aur * smoothstep(0.04, 0.30, th) * (1.0 - smoothstep(0.45, 0.96, th));
		float wave_band = 0.78 + 0.22 * sin(dir.x * 3.4 + u_time * 0.14);
		vec3 aurora_c = mix(vec3(0.16, 0.85, 0.68), vec3(0.46, 0.30, 0.96), 0.5 + 0.5 * sin(dir.z * 2.2 - u_time * 0.10));
		col += aurora_c * curtain * wave_band * 0.38;
		col += vec3(0.92, 0.95, 1.0) * star * tw * smoothstep(0.10, 0.38, th) * 1.15;
		// 斜穿星盘的远轨，近处由实体星轨接续。轨迹不横切地平线。
		float arc = dot(dir, normalize(vec3(-0.24, 0.94, 0.23))) - 0.32;
		float trail = 1.0 - smoothstep(0.0, 0.038, abs(arc));
		float thread = 1.0 - smoothstep(0.0, 0.0032, abs(arc - 0.007));
		col += vec3(0.48, 0.58, 0.93) * (trail * 0.065 + thread * 0.14) * smoothstep(0.14, 0.46, th);
		float moon_r = 0.105;
		float disc = smoothstep(0.99449, 0.99554, mdot);
		vec3 mcross = normalize(cross(moon_dir, vec3(0.0, 1.0, 0.0)));
		vec3 mup = normalize(cross(mcross, moon_dir));
		vec2 muv = vec2(dot(dir, mcross), dot(dir, mup)) / moon_r;
		float mare = mdot > 0.994 ? fbm(muv * 2.8 + 4.2) : 0.0;
		vec3 moon_col = mix(vec3(1.08, 1.00, 0.86), vec3(0.72, 0.70, 0.70), mare * 0.55);
		float ring_r = length(muv * vec2(1.0, 2.15));
		float ring_side = dot(muv / max(length(muv), 0.0001), normalize(vec2(0.85, 0.30)));
		float ring1 = (1.0 - smoothstep(0.025, 0.10, abs(ring_r - 1.85))) * (1.0 - disc);
		float ring2 = (1.0 - smoothstep(0.020, 0.07, abs(ring_r - 2.55))) * (1.0 - disc);
		vec3 rings_col = vec3(0.85, 0.74, 1.00) * (ring1 * 0.85 + ring2 * 0.50) * (0.55 + 0.45 * ring_side);
		col += vec3(1.00, 0.90, 0.74) * halo * 0.85;
		col += rings_col;
		col = mix(col, moon_col * 1.65, disc);
	}

	// ---- 领域展开：统一压暗为深渊紫黑 ----
	vec3 abyss = col * 0.08 + vec3(0.020, 0.010, 0.048);
	abyss += vec3(0.50, 0.32, 0.95) * star * tw * 0.85;
	abyss += vec3(0.45, 0.25, 0.90) * halo * 0.35;
	col = mix(col, abyss, u_domain);

	COLOR = col;
}
"""

const BARRIER := """
shader_type spatial;
render_mode cull_disabled, blend_add, unshaded, depth_draw_never;
uniform float u_time = 0.0;
uniform vec3 u_accent = vec3(0.25, 0.68, 1.0);
uniform float u_band_repeat = 24.0;
uniform int u_stage_mode = 0;
void fragment() {
	float h = clamp(UV.y, 0.0, 1.0);
	float fade = pow(1.0 - h, 2.2) * 0.42;
	float band = 1.0 - smoothstep(0.0, 0.08, abs(fract(UV.x * u_band_repeat) - 0.5));
	float scan = 0.65 + 0.35 * sin(h * 26.0 - u_time * 3.0);
	vec3 top_col = (u_stage_mode == 1) ? vec3(0.84, 0.94, 0.72) : ((u_stage_mode == 2) ? vec3(0.76, 0.32, 1.0) : ((u_stage_mode == 3) ? vec3(0.56, 0.84, 1.0) : vec3(0.82, 0.35, 1.0)));
	if (u_stage_mode == 4) { top_col = vec3(0.92, 0.72, 0.34); }
	vec3 col = mix(u_accent, top_col, h);
	ALBEDO = min(col * (0.4 + 0.6 * band) * scan, vec3(0.90));
	ALPHA = clamp(fade * (0.36 + 0.56 * band), 0.0, 0.42);
}
"""
