shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled, cull_disabled;
uniform float u_time;
uniform float u_expand;
uniform float u_clash;
uniform float u_split_x;
uniform float u_radius = 25.5;
uniform float u_curtain_cells = 192.0;
uniform bool u_closed_barrier = true;
uniform vec4 u_primary_a : source_color;
uniform vec4 u_secondary_a : source_color;
uniform vec4 u_primary_b : source_color;
uniform vec4 u_secondary_b : source_color;
uniform vec3 u_center;
varying vec3 domain_pos;

float safe_angle(vec2 p) {
	if (p.x == 0.0) { return sign(p.y) * (0.5 * PI); }
	return atan(p.y, p.x);
}

float ripple(float z) {
	// Match the curtain mesh pitch.
	float cell = z*(u_curtain_cells/(2.0*max(u_radius, 0.01)));
	float tooth = 4.0*abs(fract(cell*0.5)-0.5)-1.0;
	float bend = 4.0*abs(fract(cell/6.0)-0.5)-1.0;
	return 0.17*bend + tooth*(0.085+0.035*sin(3.8*u_time+z));
}
float border(vec2 p) {
	return p.x - u_split_x - ripple(p.y);
}
bool side_b(vec2 p) {
	return u_clash > 0.5 && border(p) > 0.0;
}

void vertex() {
	domain_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - u_center;
}

void fragment() {
	float h = domain_pos.y;
	float rise = smoothstep(0.0, 1.6, h);
	float fall = 1.0 - smoothstep(10.5, 17.0, h);
	float fade = rise * fall;
	float a = safe_angle(domain_pos.xz);
	float strands = 1.0 - smoothstep(0.10, 0.30, abs(fract(a * 3.0 / TAU + h * 0.028 - u_time * 0.14) - 0.5));
	float bands = 1.0 - smoothstep(0.035, 0.095, abs(fract(h * 0.42 - u_time * 0.45) - 0.5));
	float core = 1.0 - smoothstep(0.0, 1.35, length(domain_pos.xz));
	float lines = max(strands * 0.55, bands * 0.50);
	vec3 color = mix(u_primary_a.rgb, u_secondary_a.rgb, max(lines, core * 0.60));
	ALBEDO = min(color, vec3(0.95));
	ALPHA = (0.08 + 0.34 * lines + 0.16 * core) * fade * smoothstep(0.0, 0.35, u_expand);
}
