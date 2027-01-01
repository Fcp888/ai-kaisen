shader_type spatial;
render_mode cull_back, diffuse_burley, specular_schlick_ggx;

// 纯程序化折射闪耀晶簇着色器（灵感源自 gdq3d:CrystalsDemo, MIT）
// 零外部贴图依赖，适配 RTX 5060 Vulkan 与移动端；所有 smoothstep 均满足 edge0 < edge1。

uniform vec4 u_core_color : source_color = vec4(0.12, 0.52, 0.78, 1.0);
uniform vec4 u_tip_color : source_color = vec4(0.58, 0.94, 1.0, 1.0);
uniform vec4 u_fresnel_color : source_color = vec4(0.32, 0.95, 1.0, 1.0);
uniform vec4 u_refract_accent : source_color = vec4(0.76, 0.62, 1.0, 1.0);
uniform float u_fresnel_power : hint_range(1.0, 8.0) = 3.6;
uniform float u_emission_energy : hint_range(0.0, 4.0) = 1.15;
uniform float u_pulse_speed : hint_range(0.1, 4.0) = 0.85;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

varying vec3 v_local_pos;
varying float v_height;
varying float v_phase;
varying float v_hue_shift;
varying float v_glow_mul;

float _facet_shimmer(vec3 p, vec3 view_dir, float t) {
	vec3 q = p * 4.2 + view_dir * 2.1;
	float s1 = sin(q.x + q.y * 1.35 + t);
	float s2 = cos(q.z * 1.55 - q.y * 1.15 - t * 1.3);
	float s3 = sin((q.x - q.z) * 1.8 + t * 0.75);
	return clamp((s1 * s2 + s3) * 0.35 + 0.5, 0.0, 1.0);
}

void vertex() {
	v_local_pos = VERTEX;
	v_height = clamp(1.0 - UV.y, 0.0, 1.0);
	v_phase = INSTANCE_CUSTOM.x;
	v_hue_shift = clamp(INSTANCE_CUSTOM.z, 0.0, 1.0);
	v_glow_mul = max(INSTANCE_CUSTOM.w, 0.45);
}

void fragment() {
	vec3 n_dir = normalize(NORMAL);
	vec3 v_dir = normalize(VIEW);
	float ndotv = clamp(dot(n_dir, v_dir), 0.0, 1.0);
	float fresnel = pow(1.0 - ndotv, u_fresnel_power);

	float t = TIME * u_pulse_speed + v_phase;
	float pulse = 0.76 + 0.24 * sin(t);
	float shimmer = _facet_shimmer(v_local_pos, v_dir, t * 1.45);
	float glint = smoothstep(0.68, 0.96, shimmer);

	// 晶柱基部深寒蓝向晶尖冰白过渡，并叠加程序化内部折射彩光
	float height_grad = smoothstep(0.08, 0.95, v_height);
	vec3 base_col = mix(u_core_color.rgb, u_tip_color.rgb, height_grad);
	vec3 refract_col = mix(u_fresnel_color.rgb, u_refract_accent.rgb, v_hue_shift * 0.65 + shimmer * 0.35);

	// 切面内部折光带（通过法线与视线的错角模拟棱面色散）
	float facet_band = smoothstep(0.25, 0.85, abs(sin(dot(n_dir, vec3(3.1, 4.7, 2.9)) + v_local_pos.y * 5.0)));
	vec3 surface_col = mix(base_col, refract_col, clamp(fresnel * 0.58 + facet_band * 0.22, 0.0, 0.85));

	ALBEDO = surface_col * u_dim;
	METALLIC = 0.58;
	ROUGHNESS = mix(0.22, 0.08, fresnel);
	SPECULAR = 0.85;

	float edge_emit = fresnel * (1.15 + 0.35 * pulse);
	float core_emit = (0.16 + 0.26 * height_grad) * pulse;
	float sparkle_emit = glint * (0.45 + 0.55 * fresnel);
	vec3 emit_col = mix(base_col, refract_col, clamp(fresnel * 0.75 + glint * 0.4, 0.0, 1.0));
	EMISSION = emit_col * (core_emit + edge_emit + sparkle_emit) * u_emission_energy * v_glow_mul * u_dim;
}
