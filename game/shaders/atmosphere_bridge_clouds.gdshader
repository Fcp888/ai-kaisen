shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float u_dim = 1.0;
varying float phase;
varying float warmth;
void vertex() {
	phase = INSTANCE_CUSTOM.x + TIME * 0.12;
	warmth = INSTANCE_CUSTOM.z;
	VERTEX.x += 2.0 * sin(phase);
	VERTEX.y += 0.26 * sin(phase + VERTEX.x * 0.5) - 0.025 * VERTEX.z;
}
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	p.y += 0.10 * sin(6.0 * p.x + phase);
	float veil = 1.0 - smoothstep(0.12, 0.81, dot(p, p));
	ALBEDO = mix(vec3(0.46, 0.72, 0.74), vec3(0.96, 0.79, 0.51), warmth * (0.72 + 0.28 * p.y));
	ALPHA = (0.17 + 0.03 * sin(phase)) * veil * u_dim;
}
