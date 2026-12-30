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

uniform float u_sides;
uniform float u_speed;

void fragment() {
	vec2 p = domain_pos.xz;
	float aa = clamp(0.38*length(fwidth(p)),0.015,0.12);
	float r = length(p);
	float a = safe_angle(p);
	float angle = a+u_time*u_speed;
	bool b = side_b(p);
	vec3 primary = b ? u_primary_b.rgb : u_primary_a.rgb;
	vec3 secondary = b ? u_secondary_b.rgb : u_secondary_a.rgb;
	float outer = stroke(r-u_radius+0.25,0.06,aa);
	float inner = stroke(r-u_radius*0.57,0.052,aa);
	float poly = sector(r,angle,u_sides).x-u_radius*0.72;
	float frame = stroke(abs(poly)-0.16,0.044,aa);
	float marks = ticks(r,angle,u_sides*16.0,u_radius-1.04,0.32,aa);
	float runes = ticks(r,a-u_time*u_speed,u_sides*4.0,u_radius*0.615,0.34,aa);
	vec2 q = sector(r,angle,u_sides*2.0)-vec2(u_radius-1.07,0.0);
	float jewel = stroke(dot(abs(q),vec2(0.7071))-0.51,0.065,aa);
	float metal = max(jewel,max(marks,runes));
	ALBEDO = min(mix(primary,secondary,metal),vec3(0.90));
	ALPHA = max(metal,max(frame,max(outer,inner)))*0.55*smoothstep(0.38,1.0,u_expand);
}
