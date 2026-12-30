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

uniform int u_mode_a;
uniform int u_mode_b;
uniform float u_lanes = 24.0;
varying flat int motif;
varying vec3 tint;
varying float visibility_gain;

void vertex() {
	float id = float(INSTANCE_ID);
	float lane = mod(id, 2.0) * 2.0 - 1.0;
	float phase = fract(id * 0.618034 + 0.13);
	float life = fract(phase + u_time * (0.052 + 0.035 * fract(id * 0.413)));
	float sway = sin(u_time * 0.86 + id * 4.1);
	float split = u_clash > 0.5 ? u_split_x : 0.0;
	// Leave clearance for ripple(), the lateral drift and the billboard.
	float span = u_radius - 0.5;
	float t = (floor(id * 0.5) + 0.5) / u_lanes;
	float x = mix(split + lane * 0.65, lane * span, t) + 0.14 * sway;
	float z = sqrt(max(0.0, span * span - x * x)) * (fract(id * 0.37744 + 0.31) * 1.94 - 0.97);
	bool b = side_b(vec2(x, z));
	motif = b ? u_mode_b : u_mode_a;
	tint = b ? u_primary_b.rgb : u_primary_a.rgb;
	vec3 accent = b ? u_secondary_b.rgb : u_secondary_a.rgb;
	if (motif == 0) {
		tint = phase < 0.35 ? accent : mix(tint, vec3(0.0, 0.82, 0.96), 0.65);
	} else if (motif == 2) {
		tint = mix(tint, vec3(0.03, 0.90, 0.44), phase);
	} else if (motif == 3) {
		tint = mix(tint, accent, 0.19);
	}
	float pulse = 0.78 + 0.22 * sin(id + u_time * (motif == 3 ? 5.0 : 2.0));
	visibility_gain = pulse * smoothstep(0.0, 0.12, life) * (1.0 - smoothstep(0.8, 1.0, life))
		* smoothstep(0.56, 1.0, u_expand);
	vec3 pos = vec3(x, 0.28 + life * 9.0, z);
	pos += (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * (0.8 + phase * 0.4);
	VERTEX = pos;
}

void fragment() {
	vec2 p = abs(UV * 2.0 - 1.0);
	float d;
	if (motif == 0) {
		d = length(vec2(p.x, (p.y - 0.27) * 2.2));
	} else if (motif == 1) {
		d = p.x * 1.65 + p.y;
	} else if (motif == 2) {
		d = max(p.x * 2.8, p.y);
	} else {
		d = sqrt(p.x) + sqrt(p.y);
	}
	float aa = max(fwidth(d) * 0.5, 0.04);
	float core = 1.0 - smoothstep(0.62 - aa, 0.62 + aa, d);
	float glow = 1.0 - smoothstep(0.0, 1.0, length(p));
	ALBEDO = min(tint + vec3(0.10 * core), vec3(0.95));
	ALPHA = visibility_gain * (0.68 * core + 0.26 * glow);
}
