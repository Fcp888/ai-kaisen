shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, cull_disabled;

// 四角色程序化专属护盾着色器（零外部贴图依赖）
// u_style: 0=whale 深海泡纹波澜护罩, 1=claude 赤金律令菱格结界,
//          2=chatgpt 圣白金边棱镜盾甲, 3=gemini 紫青双星折射星膜
uniform vec4 u_color : source_color = vec4(0.06, 0.48, 1.0, 1.0);
uniform vec4 u_accent : source_color = vec4(0.40, 0.95, 1.0, 1.0);
uniform float u_alpha : hint_range(0.0, 1.0) = 0.46;
uniform float u_pulse : hint_range(0.0, 1.5) = 0.0;
uniform float u_hex_scale : hint_range(2.0, 24.0) = 8.0;
uniform float u_scan_speed : hint_range(0.0, 4.0) = 0.65;
uniform float u_style : hint_range(0.0, 3.0) = 0.0;

varying vec3 v_local_pos;

float hash21(vec2 p) {
	vec2 q = fract(p * vec2(123.34, 456.21));
	q += dot(q, q + 45.32);
	return fract(q.x * q.y);
}

// Style 0: whale 深海泡纹波澜（焦散水纹 + 上浮气泡环）
vec2 whale_bubble_pattern(vec2 uv, float t) {
	vec2 flow_a = uv * 1.15 + vec2(t * 0.22, -t * 0.35);
	vec2 flow_b = uv * 1.65 + vec2(-t * 0.28, -t * 0.18);
	float w1 = sin(flow_a.x * 2.4 + sin(flow_a.y * 2.1 + t * 1.3));
	float w2 = sin(flow_b.y * 2.7 - cos(flow_b.x * 1.9 - t * 1.1));
	float caustic_d = abs(w1 + w2) * 0.5;
	float caustic = 1.0 - smoothstep(0.05, 0.36, caustic_d);

	vec2 bub_uv = vec2(uv.x * 1.05 + sin(uv.y * 0.8 + t * 1.6) * 0.14, uv.y + t * 0.85);
	vec2 cell = floor(bub_uv);
	vec2 gv = fract(bub_uv) - 0.5;
	float h = hash21(cell);
	vec2 offset = vec2(h - 0.5, fract(h * 17.3) - 0.5) * 0.34;
	float rad = 0.14 + fract(h * 9.7) * 0.18;
	float d = length(gv - offset);
	float ring = 1.0 - smoothstep(0.015, 0.065, abs(d - rad));
	float bubble_glint = 1.0 - smoothstep(0.01, 0.10, length(gv - offset - vec2(-rad * 0.32, rad * 0.32)));
	float bubbles = clamp(ring * 0.92 + bubble_glint * 0.55, 0.0, 1.0);
	return vec2(clamp(caustic * 0.58 + bubbles * 0.88, 0.0, 1.0), bubbles);
}

// Style 1: claude 赤金律令菱格结界（45度双线菱格 + 封条节点 + 卷轴竖纹）
vec2 claude_decree_pattern(vec2 uv, float t) {
	vec2 rot_uv = vec2(uv.x - uv.y, uv.x + uv.y) * 0.70710678;
	vec2 gv = fract(rot_uv) - 0.5;
	vec2 ag = abs(gv);
	float box_d = 0.5 - max(ag.x, ag.y);
	float outer_line = 1.0 - smoothstep(0.012, 0.052, box_d);
	float inner_line = 1.0 - smoothstep(0.008, 0.036, abs(box_d - 0.135));
	float cross_d = min(ag.x, ag.y);
	float center_seal = (1.0 - smoothstep(0.01, 0.045, cross_d)) * (1.0 - smoothstep(0.10, 0.18, max(ag.x, ag.y)));
	float corner_stud = 1.0 - smoothstep(0.03, 0.095, length(ag - vec2(0.45, 0.45)));
	float scroll_grain = 0.5 + 0.5 * sin(uv.x * 12.56637 + t * 0.4);
	float lattice = clamp(outer_line * 0.95 + inner_line * 0.62 + corner_stud * 0.75 + center_seal * 0.52, 0.0, 1.0);
	float gold_mask = clamp(inner_line * 0.85 + corner_stud + center_seal * 0.7 + scroll_grain * 0.14, 0.0, 1.0);
	return vec2(lattice, gold_mask);
}

// Style 2: chatgpt 圣白金边棱镜盾甲（交错龙鳞叠瓦 + 棱面高光 + 金边脊线）
vec2 chatgpt_prism_scale_pattern(vec2 uv, float ndv, float t) {
	vec2 sc = vec2(uv.x * 1.12, uv.y * 1.25);
	float row = floor(sc.y);
	sc.x += mod(row, 2.0) * 0.5;
	vec2 cell = floor(sc);
	vec2 gv = fract(sc) - vec2(0.5, 0.5);
	float scale_sdf = abs(gv.x) * 1.25 + max(gv.y + 0.18, -gv.y * 0.55);
	float edge_d = abs(scale_sdf - 0.58);
	float gold_ridge = 1.0 - smoothstep(0.012, 0.062, edge_d);
	float spine = (1.0 - smoothstep(0.01, 0.045, abs(gv.x))) * smoothstep(-0.35, 0.25, gv.y);
	float facet_h = hash21(cell);
	float facet_sheen = 0.45 + 0.55 * sin(facet_h * 6.28318 + ndv * 4.5 + t * 1.4);
	float plate_fill = (1.0 - smoothstep(0.42, 0.62, scale_sdf)) * facet_sheen * 0.34;
	float pattern = clamp(gold_ridge * 0.95 + spine * 0.42 + plate_fill, 0.0, 1.0);
	float gold_mask = clamp(gold_ridge * 0.95 + spine * 0.55, 0.0, 1.0);
	return vec2(pattern, gold_mask);
}

// Style 3: gemini 紫青双星折射星膜（三角晶面网格 + 四芒双星闪烁 + 棱镜色散）
vec3 gemini_star_prism_pattern(vec2 uv, float ndv, float t) {
	vec2 tri_uv = vec2(uv.x - uv.y * 0.5773503, uv.y * 1.1547005);
	vec2 cell = floor(tri_uv);
	vec2 f = fract(tri_uv);
	float diag = abs(f.x - f.y);
	float tri_edge = min(min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)), diag * 0.70710678);
	float facet_line = 1.0 - smoothstep(0.012, 0.058, tri_edge);

	float tri_side = step(f.y, f.x);
	float h = hash21(cell + vec2(tri_side * 13.7, tri_side * 7.1));
	float prism_phase = fract(h + ndv * 0.85 + t * 0.22);
	float shimmer = 0.35 + 0.65 * pow(0.5 + 0.5 * sin(prism_phase * 6.28318), 2.0);

	vec2 q = f - 0.5;
	float star_cross = 1.0 - smoothstep(0.008, 0.055, abs(q.x) * abs(q.y) * 14.0 + length(q) * 0.12);
	float star_pulse = 0.45 + 0.55 * sin(t * 3.4 + h * 12.56637);
	float star = star_cross * (1.0 - smoothstep(0.06, 0.30, length(q))) * star_pulse;

	float pattern = clamp(facet_line * 0.82 + star * 1.05 + shimmer * 0.24, 0.0, 1.0);
	return vec3(pattern, prism_phase, star);
}

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	vec2 base_uv = vec2(UV.x * 2.0, UV.y) * u_hex_scale;
	float ndv = clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	float pulse = clamp(u_pulse, 0.0, 1.5);
	float t = TIME;

	float fresnel = pow(1.0 - ndv, 2.2);
	float rim = smoothstep(0.08, 0.92, fresnel);
	float pattern = 0.0;
	float scan_band = 0.0;
	float body_fill = 0.12;
	float breathe = 0.92 + 0.08 * sin(t * 2.4 + v_local_pos.y * 3.0);
	vec3 final_col = u_color.rgb;

	if (u_style < 0.5) {
		// 0: whale 深海泡纹波澜护罩
		vec2 whale = whale_bubble_pattern(base_uv, t * u_scan_speed * 1.6);
		float wave_warp = sin(v_local_pos.x * 3.6 + t * 2.3) * 0.06 + cos(v_local_pos.z * 3.1 - t * 1.8) * 0.04;
		float scan_phase = fract(v_local_pos.y * 0.46 - t * u_scan_speed + wave_warp);
		scan_band = 1.0 - smoothstep(0.02, 0.19, abs(scan_phase - 0.5));
		rim = smoothstep(0.06, 0.88, pow(1.0 - ndv, 2.0));
		pattern = clamp(whale.x * (0.48 + 0.52 * rim) + scan_band * (0.28 + 0.44 * whale.x) + rim * 0.72, 0.0, 1.25);
		float foam_mix = clamp(whale.y * 0.55 + rim * 0.52 + scan_band * 0.34 + pulse * 0.45, 0.0, 1.0);
		final_col = mix(u_color.rgb, u_accent.rgb, foam_mix);
		body_fill = 0.14 + 0.11 * scan_band;
	} else if (u_style < 1.5) {
		// 1: claude 赤金律令菱格结界
		vec2 claude = claude_decree_pattern(base_uv, t);
		float scan_phase = fract(v_local_pos.y * 0.58 + t * u_scan_speed);
		scan_band = 1.0 - smoothstep(0.015, 0.11, abs(scan_phase - 0.5));
		rim = smoothstep(0.10, 0.90, pow(1.0 - ndv, 2.4));
		pattern = clamp(claude.x * (0.52 + 0.48 * rim) + scan_band * (0.34 + 0.50 * claude.x) + rim * 0.68, 0.0, 1.25);
		float gold_mix = clamp(claude.y * 0.68 + scan_band * 0.42 + rim * 0.36 + pulse * 0.50, 0.0, 1.0);
		final_col = mix(u_color.rgb, u_accent.rgb, gold_mix);
		body_fill = 0.13 + 0.09 * scan_band;
	} else if (u_style < 2.5) {
		// 2: chatgpt 圣白金边棱镜盾甲
		vec2 gpt = chatgpt_prism_scale_pattern(base_uv, ndv, t);
		float scan_phase = fract(v_local_pos.y * 0.38 - t * u_scan_speed);
		scan_band = 1.0 - smoothstep(0.018, 0.14, abs(scan_phase - 0.5));
		rim = smoothstep(0.05, 0.86, pow(1.0 - ndv, 1.85));
		pattern = clamp(gpt.x * (0.46 + 0.54 * rim) + scan_band * (0.30 + 0.46 * gpt.x) + rim * 0.78, 0.0, 1.25);
		float gold_trim = clamp(gpt.y * 0.62 + rim * 0.44 + scan_band * 0.38 + pulse * 0.45, 0.0, 1.0);
		final_col = mix(u_color.rgb, u_accent.rgb, gold_trim);
		body_fill = 0.15 + 0.12 * scan_band;
	} else {
		// 3: gemini 紫青双星折射星膜
		vec3 gem = gemini_star_prism_pattern(base_uv, ndv, t);
		float scan_a = 1.0 - smoothstep(0.016, 0.12, abs(fract((v_local_pos.y + v_local_pos.x * 0.45) * 0.44 - t * u_scan_speed) - 0.5));
		float scan_b = 1.0 - smoothstep(0.016, 0.12, abs(fract((v_local_pos.y - v_local_pos.x * 0.45) * 0.44 + t * u_scan_speed * 0.85) - 0.5));
		scan_band = clamp(scan_a * 0.72 + scan_b * 0.65, 0.0, 1.0);
		rim = smoothstep(0.07, 0.90, pow(1.0 - ndv, 2.1));
		pattern = clamp(gem.x * (0.50 + 0.50 * rim) + scan_band * (0.32 + 0.45 * gem.x) + rim * 0.74, 0.0, 1.25);
		vec3 rose_gold = vec3(1.0, 0.54, 0.88);
		float split_wave = 0.5 + 0.5 * sin(gem.y * 6.28318 + v_local_pos.x * 2.4 - t * 1.9);
		vec3 twin_col = mix(u_color.rgb, u_accent.rgb, split_wave);
		float star_mix = clamp(gem.z * 0.85 + rim * 0.42 + scan_b * 0.35 + pulse * 0.45, 0.0, 1.0);
		final_col = mix(twin_col, rose_gold, star_mix * 0.52);
		final_col = mix(final_col, vec3(0.96, 0.98, 1.0), clamp(gem.z * 0.75 + pulse * 0.35, 0.0, 0.85));
		body_fill = 0.12 + 0.11 * scan_band;
	}

	vec3 hit_lift = mix(final_col, vec3(1.0, 0.98, 0.95), clamp(pulse * 0.42, 0.0, 0.75));
	ALBEDO = hit_lift * (0.88 + 0.38 * pattern + pulse * 0.48) * breathe;
	ALPHA = clamp((body_fill + pattern * 0.58 + pulse * 0.28) * u_alpha, 0.0, 0.92);
}
