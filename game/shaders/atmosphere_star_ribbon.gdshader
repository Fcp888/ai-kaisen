shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform float u_dim = 1.0;
varying float glow;
void vertex() {
	float phase = INSTANCE_CUSTOM.x + TIME * 0.23;
	VERTEX.x *= 1.4 + INSTANCE_CUSTOM.y * 1.5;
	VERTEX.x += 1.15 * sin(phase * 0.5);
	VERTEX.y += 0.42 * sin(phase);
	VERTEX.z += 0.38 * cos(phase);
	glow = (0.48 + 0.18 * cos(phase)) * u_dim;
}
void fragment() {
	ALBEDO = vec3(0.85, 0.47, 0.12);
	EMISSION = vec3(0.16, 0.075, 0.01);
	ALPHA = glow;
}
