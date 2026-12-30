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

void vertex() {
	domain_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz - u_center;
	domain_pos.x += ripple(domain_pos.z);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(domain_pos + u_center,1.0);
}
void fragment() {
	float h = domain_pos.y-0.09;
	float z = domain_pos.z;
	float radius = length(domain_pos.xz);
	float aa = clamp(0.38*length(fwidth(vec2(h,z))),0.015,0.09);
	float edge = min(min(h,14.0-h),u_radius-radius);
	float seam_bot = stroke(h,0.10,aa);
	float seam_top = stroke(14.0-h,0.06,aa)*0.6;
	float edge_rim = stroke(edge,0.055,aa)*0.7;
	float thread = stroke(mod(z+2.0,4.0)-2.0,0.025,aa)*0.30*(1.0-smoothstep(0.0,14.0,h)*0.55);
	float line = max(max(seam_bot,seam_top),max(edge_rim,thread));
	ALBEDO = min(mix(vec3(0.04,0.05,0.08),vec3(0.95,0.85,0.58),line),vec3(0.95));
	ALPHA = clamp(mix(0.06,0.68,line)*step(0.0,edge),0.0,0.72);
}
