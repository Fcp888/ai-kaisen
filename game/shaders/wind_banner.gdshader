shader_type spatial;
render_mode cull_disabled;

// 纯程序化风摆垂幅战旗着色器（参考 MIT 来源：GDQuest Flag3DDemo）
// 零外部贴图依赖，顶边固定（UV.y = 0 -> 1 摆幅渐增），多层正弦波自然风摆 + 布料高光与边缘微光。
// 严格遵守 RTX 5060 Vulkan 规范：所有 smoothstep(a, b, x) 均满足 a < b。

uniform vec4 u_cloth_color : source_color = vec4(0.14, 0.30, 0.66, 1.0);
uniform vec4 u_cloth_deep : source_color = vec4(0.06, 0.13, 0.32, 1.0);
uniform vec4 u_accent_color : source_color = vec4(0.96, 0.78, 0.38, 1.0);
uniform float u_wave_size : hint_range(0.0, 1.2) = 0.34;
uniform float u_face_distortion : hint_range(0.0, 1.0) = 0.42;
uniform float u_wind_speed : hint_range(0.1, 4.0) = 1.35;
uniform float u_phase = 0.0;
uniform float u_glow_strength : hint_range(0.0, 2.0) = 0.85;
uniform float u_anim_scale : hint_range(0.0, 1.0) = 1.0;

varying vec2 v_uv;
varying float v_crest;
varying float v_sway_mask;

void vertex() {
	v_uv = UV;

	// 顶边（UV.y = 0）牢牢锚定横杆，向底边（UV.y = 1）平滑渐增摆幅
	float pin = smoothstep(0.0, 0.96, UV.y);
	float amp = pin * pin * u_anim_scale;
	v_sway_mask = pin;

	float t = TIME * u_wind_speed;
	float w1 = sin(t * 1.45 - UV.y * 5.2 + UV.x * 2.1 + u_phase);
	float w2 = sin(t * 2.38 - UV.y * 8.8 - UV.x * 3.2 + u_phase * 1.63) * 0.42;
	float w3 = cos(t * 3.35 - UV.y * 13.4 + UV.x * 4.6 + u_phase * 2.17) * 0.18;
	float wave = (w1 + w2 + w3) / 1.60;

	// 低频整体阵风侧飘
	float gust = sin(t * 0.76 + u_phase * 0.85) * 0.24;
	float disp = (wave + gust * 0.45) * u_wave_size * amp;

	VERTEX.z += disp;
	// 参考 Flag3DDemo 的面形守恒微扰，避免布料拉伸生硬
	VERTEX.x += (wave * 0.30 + gust * 0.26) * u_face_distortion * u_wave_size * amp;
	VERTEX.y += abs(wave) * 0.10 * u_face_distortion * u_wave_size * amp;

	// 解析波峰用于片元柔和折光与褶皱明暗
	float crest_raw = cos(t * 1.45 - UV.y * 5.2 + UV.x * 2.1 + u_phase) * 0.72
		+ cos(t * 2.38 - UV.y * 8.8 - UV.x * 3.2 + u_phase * 1.63) * 0.28;
	v_crest = clamp(crest_raw * 0.5 + 0.5, 0.0, 1.0);
}

void fragment() {
	// 纵向布料渐变（顶深底亮）+ 褶皱明暗
	float grad_y = smoothstep(0.05, 0.92, v_uv.y);
	vec3 cloth = mix(u_cloth_deep.rgb, u_cloth_color.rgb, 0.38 + 0.62 * grad_y);
	float fold_shade = mix(0.76, 1.18, v_crest * (0.35 + 0.65 * v_sway_mask));
	cloth *= fold_shade;

	// 纯程序化左右金边与底缘双饰带（所有 smoothstep 严格满足 a < b）
	float edge_l = 1.0 - smoothstep(0.055, 0.095, v_uv.x);
	float edge_r = smoothstep(0.905, 0.945, v_uv.x);
	float hem_b = smoothstep(0.895, 0.935, v_uv.y);
	float inner_line_l = smoothstep(0.115, 0.130, v_uv.x) * (1.0 - smoothstep(0.130, 0.148, v_uv.x));
	float inner_line_r = smoothstep(0.852, 0.870, v_uv.x) * (1.0 - smoothstep(0.870, 0.885, v_uv.x));
	float trim_mask = clamp(edge_l + edge_r + hem_b + (inner_line_l + inner_line_r) * 0.65, 0.0, 1.0);

	// 中上部菱形星辉纹章（纯距离场，零贴图）
	vec2 p = (v_uv - vec2(0.5, 0.38)) * vec2(1.0, 2.35);
	float diamond = abs(p.x) + abs(p.y);
	float outer_ring = 1.0 - smoothstep(0.014, 0.032, abs(diamond - 0.24));
	float inner_core = 1.0 - smoothstep(0.055, 0.088, diamond);
	float emblem = clamp(outer_ring + inner_core * 0.85, 0.0, 1.0);

	// 柔和丝绸高光与菲涅尔边缘微光
	float sheen = smoothstep(0.52, 0.96, v_crest) * (0.28 + 0.72 * v_sway_mask);
	float ndotv = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float rim = pow(clamp(1.0 - ndotv, 0.0, 1.0), 2.6);

	vec3 col = mix(cloth, u_accent_color.rgb, clamp(trim_mask * 0.88 + emblem * 0.92, 0.0, 1.0));
	col += u_accent_color.rgb * sheen * 0.14;

	ALBEDO = col;
	ROUGHNESS = mix(0.76, 0.42, clamp(sheen * 0.7 + trim_mask * 0.35, 0.0, 1.0));
	METALLIC = clamp(trim_mask * 0.38 + emblem * 0.32, 0.0, 0.5);
	SPECULAR = 0.38;
	EMISSION = u_accent_color.rgb * (trim_mask * 0.26 + emblem * 0.48 + rim * 0.24 + sheen * 0.08) * u_glow_strength;
}
