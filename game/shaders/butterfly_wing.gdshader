shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

// 纯程序化轻量化双翼扑动着色器（灵感源自 sketch:butterflies_particles, MIT）
// 零外部贴图依赖，适配 RTX 5060 Vulkan 与移动端，所有 smoothstep 均满足 edge0 < edge1。

uniform vec4 u_color_primary : source_color = vec4(0.38, 0.88, 0.78, 1.0);
uniform vec4 u_color_secondary : source_color = vec4(0.96, 0.95, 0.82, 1.0);
uniform vec4 u_edge_color : source_color = vec4(0.82, 1.0, 0.94, 1.0);
uniform float u_emission_energy : hint_range(0.0, 4.0) = 1.0;
uniform float u_flap_speed : hint_range(1.0, 24.0) = 10.5;
uniform float u_flap_amp : hint_range(0.1, 1.35) = 0.82;
uniform float u_dim : hint_range(0.0, 1.0) = 1.0;

varying float v_tint_mix;
varying float v_alpha_mul;

void vertex() {
	float phase = INSTANCE_CUSTOM.x;
	float speed_mul = max(INSTANCE_CUSTOM.y, 0.45);
	v_tint_mix = clamp(INSTANCE_CUSTOM.z, 0.0, 1.0);
	v_alpha_mul = clamp(INSTANCE_CUSTOM.w, 0.0, 1.0);

	float wave = TIME * u_flap_speed * speed_mul + phase;
	float flap = sin(wave);
	float span = abs(VERTEX.x);
	float angle = flap * u_flap_amp;
	float sx = sign(VERTEX.x);

	// 沿蝶身中轴（x = 0）对称折翼，翼尖附带轻微滞后柔动
	float tip_lag = span * 0.28 * cos(wave);
	VERTEX.x = sx * span * cos(angle);
	VERTEX.y += span * sin(angle) + tip_lag * 0.12 - flap * 0.028;
}

void fragment() {
	// 映射为左右镜像半翼坐标系：p.x ∈ [0, 1]（中轴到翼尖），p.y ∈ [-1, 1]（后翼到前翼）
	vec2 p = vec2(abs(UV.x - 0.5) * 2.0, 1.0 - UV.y * 2.0);

	// 前翼与后翼双瓣轮廓（严格保证 smoothstep(edge0 < edge1)）
	vec2 fw_p = vec2((p.x - 0.46) / 0.48, (p.y - 0.28 - p.x * 0.24) / 0.42);
	float forewing = 1.0 - smoothstep(0.68, 1.0, length(fw_p));

	vec2 hw_p = vec2((p.x - 0.33) / 0.35, (p.y + 0.34 + p.x * 0.10) / 0.36);
	float hindwing = 1.0 - smoothstep(0.65, 1.0, length(hw_p));

	// 纤细蝶身
	vec2 body_p = vec2(p.x / 0.085, p.y / 0.50);
	float body = 1.0 - smoothstep(0.55, 1.0, length(body_p));

	float wing = max(forewing, hindwing);
	float mask = max(wing, body);

	// 柔和发光边缘与微弱翅脉纹理
	float edge_band = smoothstep(0.08, 0.42, wing) * (1.0 - smoothstep(0.45, 0.92, wing));
	float tip_glow = smoothstep(0.35, 0.95, p.x) * wing;
	float vein = smoothstep(0.72, 1.0, sin(p.x * 16.0 - abs(p.y) * 9.0) * 0.5 + 0.5) * 0.20;

	vec3 base_col = mix(u_color_primary.rgb, u_color_secondary.rgb, v_tint_mix);
	float glow_mix = clamp(edge_band * 0.85 + tip_glow * 0.42 + vein, 0.0, 1.0);
	vec3 final_col = mix(base_col, u_edge_color.rgb, glow_mix);
	final_col = mix(final_col, base_col * 0.55, body * 0.65);

	float alpha = mask * v_alpha_mul * u_dim * 0.88;
	if (alpha < 0.02) {
		discard;
	}

	ALBEDO = final_col * u_dim;
	EMISSION = mix(final_col, u_edge_color.rgb, edge_band) * u_emission_energy * u_dim;
	ALPHA = alpha;
}
