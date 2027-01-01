shader_type sky;

uniform float u_time = 0.0;

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void sky() {
	vec3 dir = EYEDIR;
	float th = clamp(dir.y, 0.0, 1.0);
	vec3 col = mix(vec3(0.28, 0.14, 0.34), vec3(0.032, 0.050, 0.155), smoothstep(0.0, 0.55, th));
	col = mix(vec3(0.022, 0.028, 0.078), col, smoothstep(-0.20, 0.03, dir.y));
	float wave1 = sin(dir.x * 2.8 + u_time * 0.18) * cos(dir.z * 2.4 - u_time * 0.12);
	float wave2 = sin(dir.x * 5.2 - dir.z * 3.6 + u_time * 0.25) * 0.5;
	float aur = smoothstep(-0.25, 0.85, wave1 + wave2);
	float curtain = aur * smoothstep(0.02, 0.26, th) * (1.0 - smoothstep(0.42, 0.92, th));
	vec3 ac = mix(vec3(0.14, 0.78, 0.74), vec3(0.54, 0.28, 0.96), 0.5 + 0.5 * sin(dir.x * 1.8 - u_time * 0.10));
	col += ac * curtain * 0.34;
	vec2 sp = dir.xz / (abs(dir.y) + 0.65) * 48.0;
	vec2 cell = floor(sp);
	vec2 fr = fract(sp) - 0.5;
	float sv = hash21(cell);
	float star = (1.0 - smoothstep(0.0, 0.11, length(fr))) * step(0.84, sv);
	col += vec3(0.92, 0.95, 1.0) * star * (0.55 + 0.45 * sin(u_time * 2.2 + sv * 30.0)) * smoothstep(0.05, 0.35, th);
	COLOR = col;
}
