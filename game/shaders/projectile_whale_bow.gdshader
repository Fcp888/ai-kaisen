shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;

uniform float u_time = 0.0;

void fragment() {
	float flow = sin(UV.y * 24.0 - u_time * 9.0 + sin(UV.x * 18.0 + u_time * 5.0) * 1.5) * 0.5 + 0.5;
	float flow2 = sin(UV.y * 11.0 - u_time * 6.0 + UV.x * 6.0) * 0.5 + 0.5;
	vec3 col = mix(vec3(0.30, 0.85, 1.0), vec3(0.88, 0.98, 1.0), flow * 0.7 + flow2 * 0.3);
	float a = (0.14 + flow * 0.22 + flow2 * 0.08) * (1.0 - UV.y * 0.45);
	ALBEDO = col * 0.95;
	ALPHA = a;
}
