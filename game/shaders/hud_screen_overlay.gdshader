shader_type canvas_item;

uniform int u_mode = 0;
uniform float u_intensity : hint_range(0.0, 1.0) = 0.0;
uniform float u_time = 0.0;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453123); }

void fragment() {
	float intensity = u_intensity >= 0.0 && u_intensity <= 1.0 ? u_intensity : 0.0;
	float phase = u_time >= 0.0 && u_time < 1000000.0 ? mod(u_time, 12.5663706) : 0.0;
	vec2 c = UV - 0.5;
	float vig = smoothstep(0.30, 0.82, length(c * vec2(1.28, 1.0)));
	vec2 edge_d2 = min(UV, vec2(1.0) - UV);
	float edge_d = min(edge_d2.x, edge_d2.y);
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (u_mode == 1) {
		// 封禁：克制的猩红警戒边闪烁
		float pulse = 0.65 + 0.35 * sin(phase * 8.0);
		col = vec3(1.0, 0.08, 0.12);
		a = vig * 0.34 * pulse;
	} else if (u_mode == 2) {
		// 算力过载：低亮度青紫边缘脉冲 + 极轻扫描线，不白屏不糊眼
		float pulse = 0.65 + 0.35 * sin(phase * 5.5);
		vec3 edge = mix(vec3(0.20, 0.85, 1.0), vec3(0.75, 0.35, 1.0), 0.5 + 0.5 * sin(phase * 2.5));
		float scan = 0.5 + 0.5 * sin(UV.y * 420.0 + phase * 14.0);
		col = edge;
		a = vig * (0.28 * pulse + scan * 0.010);
	} else if (u_mode == 3) {
		// 大招释放瞬间：最大 alpha 限制为 0.28，保留大阵线条锐度
		float ang = atan(c.y, abs(c.x) < 0.00001 ? 0.00001 : c.x);
		float seg = floor((ang / 6.28318 + 0.5) * 40.0);
		float rnd = hash(vec2(seg, 1.0));
		float lines = step(0.45, rnd) * pow(max(sin(ang * 40.0), 0.0001), 3.0);
		col = vec3(1.0, 0.96, 0.82);
		a = vig * lines * 0.28;
	} else if (u_mode == 4) {
		// 按量计费：深青与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(phase * 5.5);
		vec3 gold = vec3(0.88, 0.72, 0.30);
		vec3 teal = vec3(0.10, 0.76, 0.70);
		col = mix(gold, teal, inner_line);
		a = (outer_line * 0.50 + inner_line * 0.40 + vig * 0.055) * pulse;
	} else if (u_mode == 5) {
		// 合规审查：暗红与暗金双层锐利细框脉动
		float outer_line = 1.0 - smoothstep(0.0010, 0.0024, abs(edge_d - 0.007));
		float inner_line = 1.0 - smoothstep(0.0008, 0.0018, abs(edge_d - 0.018));
		float pulse = 0.65 + 0.35 * sin(phase * 6.5);
		vec3 gold = vec3(0.86, 0.68, 0.28);
		vec3 crimson = vec3(0.84, 0.12, 0.18);
		col = mix(gold, crimson, inner_line);
		a = (outer_line * 0.52 + inner_line * 0.42 + vig * 0.06) * pulse;
	}
	COLOR = vec4(col, clamp(a * intensity, 0.0, 0.56));
}
