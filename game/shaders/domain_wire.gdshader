shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, fog_disabled;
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

uniform bool u_pillar;
void vertex() {
	if (u_pillar) {
		VERTEX.y = (VERTEX.y+9.0)*smoothstep(0.56,1.0,u_expand)-9.0;
	}
	domain_pos = (MODEL_MATRIX * vec4(VERTEX,1.0)).xyz - u_center;
}
void fragment() {
	bool b = side_b(domain_pos.xz);
	vec3 primary = b ? u_primary_b.rgb : u_primary_a.rgb;
	vec3 secondary = b ? u_secondary_b.rgb : u_secondary_a.rgb;
	float rise = smoothstep(0.56,1.0,u_expand);
	float unit = max(u_radius, 0.01) / 25.0;
	float h = domain_pos.y-0.09;
	if (h < 0.0 || (!u_pillar && h > rise*(u_radius+0.1*unit))) { discard; }
	float cap = step(18.0*unit*rise-0.62*unit,h);
	float joint = step(0.88,fract(h/(3.0*unit)));
	ALBEDO = min(mix(primary,secondary,u_pillar ? max(cap,joint) : 0.32),vec3(0.85));
	// 封闭结界经纬壁保持克制透明度：看得清边界，又不糊住角色面部。
	ALPHA = u_pillar ? 0.58 : 0.30;
}
