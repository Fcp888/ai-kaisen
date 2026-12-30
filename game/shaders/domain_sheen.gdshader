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

vec2 rotate2(vec2 p, float a) {
	float c = cos(a), s = sin(a);
	return vec2(c*p.x - s*p.y, s*p.x + c*p.y);
}
float stroke(float d, float w, float aa) {
	return (1.0 - smoothstep(max(0.0, w-aa), w+aa, abs(d))) * min(1.0, w/aa);
}
float box_dist(vec2 p, vec2 half_size) {
	vec2 q = abs(p) - half_size;
	return max(q.x, q.y);
}
// 折叠到单个扇区，x 沿经线，y 为切向距离。
vec2 sector(float r, float a, float n) {
	float span = TAU / max(n, 1.0);
	float t = mod(a + 0.5*span, span) - 0.5*span;
	return r * vec2(cos(t), sin(t));
}
float ticks(float r, float a, float n, float radius, float h, float aa) {
	float d = abs(fract(a*n/TAU + 0.5)-0.5) * (TAU*radius/max(n, 1.0));
	return stroke(d, 0.048, aa) * (1.0 - smoothstep(h-aa, h+aa, abs(r-radius)));
}
float node(vec2 p, float size, float aa) {
	float d = length(p);
	return max(stroke(d-size, 0.052, aa), stroke(d, 0.105, aa));
}

void fragment() {
	if (domain_pos.y < 0.02) { discard; }
	float rise = smoothstep(0.30, 1.0, u_expand);
	if (rise <= 0.0) { discard; }
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float fres = pow(1.0 - abs(dot(n, v)), 3.0);
	bool b = side_b(domain_pos.xz);
	vec3 primary = b ? u_primary_b.rgb : u_primary_a.rgb;
	vec3 secondary = b ? u_secondary_b.rgb : u_secondary_a.rgb;
	float h = domain_pos.y;
	float equator = stroke(h - 0.35, 0.10, 0.06);
	float crown = stroke(h - u_radius * 0.985, 0.12, 0.08);
	float rim = max(fres * 0.85, max(equator, crown) * 0.5);
	vec3 color = mix(primary, secondary, 0.30 + 0.25 * fres);
	ALBEDO = min(color, vec3(0.88));
	ALPHA = clamp(rim * 0.16 * rise, 0.0, 0.20);
}
