shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform float u_dim = 1.0;
varying vec3 neon;
varying vec3 window_data;
void vertex() {
	float offset = INSTANCE_CUSTOM.x;
	neon = mix(vec3(0.045, 0.58, 0.84), vec3(0.56, 0.095, 0.85), INSTANCE_CUSTOM.y);
	window_data = vec3(fract(TIME * 0.085 + offset) * 1.3 - 0.15, offset, INSTANCE_CUSTOM.z);
}
void fragment() {
	vec2 grid = UV * vec2(7.0, window_data.z);
	vec2 cell = floor(grid);
	vec2 f = abs(fract(grid) - 0.5);
	float lit = step(0.52, fract(dot(cell, vec2(0.319, 0.671)) + window_data.y));
	float panes = (1.0 - smoothstep(0.24, 0.40, f.x)) * (1.0 - smoothstep(0.08, 0.23, f.y));
	float rail = 1.0 - smoothstep(0.007, 0.020, abs(abs(UV.x - 0.5) - 0.43));
	float trail = window_data.x - UV.y;
	float head = 1.0 - smoothstep(0.0, 0.012, abs(trail));
	float echo = smoothstep(-0.01, 0.0, trail) * (1.0 - smoothstep(0.0, 0.12, trail));
	ALBEDO = mix(neon, vec3(0.68, 0.84, 0.97), head * 0.42);
	ALPHA = u_dim * min(0.80, panes * (0.21 * lit + 0.42 * echo) + 0.43 * rail + 0.57 * head);
}
