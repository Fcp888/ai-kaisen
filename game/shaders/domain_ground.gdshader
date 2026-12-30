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

uniform float u_expiry;
uniform int u_mode_a;
uniform int u_mode_b;
uniform vec4 u_ink_a : source_color;
uniform vec4 u_ink_b : source_color;
uniform vec2 u_origin;
uniform float u_shatter = -1.0;

float rail(float r, vec2 cell, float radius, float gap, float aa) {
	return stroke(r-radius,0.061,aa)*smoothstep(gap-aa,gap+aa,abs(cell.y));
}
float segment(vec2 p, vec2 a, vec2 b) {
	vec2 v = b-a;
	return length(p-a-v*clamp(dot(p-a,v)/max(dot(v,v), 0.0001), 0.0, 1.0));
}
float star4(vec2 p, float size) {
	vec2 q = abs(p);
	return segment(vec2(max(q.x,q.y), min(q.x,q.y)), vec2(size,0.0), vec2(0.20*size));
}

// 返回主线、金属镶边的覆盖率，交叉处取并集，避免叠亮。
vec2 ledger(vec2 p, float r, float a, float aa) {
	float square = max(abs(p.x), abs(p.y));
	float gold = stroke(min(abs(square-1.75),abs(square-2.12)), 0.066, aa);
	float blue = stroke(min(abs(r-3.24),abs(r-3.65)), 0.072, aa);
	vec2 q = sector(r,a,8.0);
	blue = max(blue, stroke(segment(q, vec2(3.65,0.0), vec2(21.1,0.0)), 0.047, aa));
	gold = max(gold, node(q-vec2(11.5,0.0), 0.46, aa));
	blue = max(blue, stroke(min(abs(r-6.6),abs(r-16.3)), 0.065, aa));
	gold = max(gold, ticks(r, a+0.15*u_time, 64.0, 6.0, 0.34, aa));
	gold = max(gold, ticks(r, a-0.09*u_time, 128.0, 17.0, 0.42, aa));
	// 算珠穿杆，内外盘逆向拨动。
	vec2 rod = sector(r, a+0.105*u_time, 32.0);
	blue = max(blue, stroke(segment(rod,vec2(8.1,0.0),vec2(10.6,0.0)), 0.038, aa));
	float bead = abs(rod.x-9.35) + 0.48*abs(rod.y);
	gold = max(gold, 1.0-smoothstep(0.31-aa,0.31+aa,bead));
	vec2 abacus = sector(r,a-0.07*u_time,64.0);
	float dash = box_dist(vec2(abs(abacus.x-19.4)-0.35, abacus.y), vec2(0.11,0.53));
	gold = max(gold, 1.0-smoothstep(-aa,aa,dash));
	vec2 tally = sector(r,a+0.085*u_time,24.0);
	blue = max(blue,rail(r,tally,21.45,1.13,aa));
	blue = max(blue,stroke(segment(tally,vec2(20.68,0.0),vec2(22.22,0.0)),0.058,aa));
	float beads = abs(abs(tally.x-21.45)-0.31)+0.36*abs(tally.y);
	gold = max(gold,1.0-smoothstep(0.21-aa,0.21+aa,beads));
	return vec2(blue,gold);
}

vec2 decree(vec2 p, float r, float a, float aa) {
	vec2 q = abs(rotate2(p,0.075*u_time));
	float d = max(q.x,q.y);
	float red = stroke(min(abs(d-12.65),abs(d-13.1)), 0.073, aa);
	red = max(red, stroke(box_dist(rotate2(p, PI*0.25-0.11*u_time),vec2(8.6)),0.057,aa));
	float gold = stroke(sector(r,a-0.06*u_time,8.0).x-18.8,0.067,aa);
	gold = max(gold, stroke(d-11.7,0.104,aa)*smoothstep(8.6,8.8,min(q.x,q.y)));
	// 朱印内的秤杆、吊索与两只对称秤盘。
	vec2 s = abs(p);
	red = max(red, stroke(box_dist(p,vec2(1.35,2.25)),0.085,aa));
	float crossbar = min(box_dist(s,vec2(7.8,0.045)),box_dist(s,vec2(0.045,7.8)));
	gold = max(gold, 1.0-smoothstep(-aa,aa,crossbar));
	float marks = abs(fract(s.x/0.7+0.5)-0.5)*0.7;
	gold = max(gold, stroke(marks,0.04,aa)*step(s.y,0.31)*step(s.x,7.5));
	vec2 pan = vec2(abs(s.x-5.9),p.y);
	float chain = segment(pan,vec2(0.0),vec2(1.65,3.65));
	float bowl = segment(pan,vec2(0.0,4.33),vec2(1.65,3.65));
	red = max(red, stroke(min(chain,bowl),0.065,aa));
	gold = max(gold, stroke(segment(pan,vec2(0.0,3.65),vec2(1.65,3.65)),0.063,aa));
	vec2 seal = sector(r,a+u_time*0.08,24.0);
	red = max(red,rail(r,seal,22.0,1.25,aa));
	vec2 link = seal-vec2(22.0,0.0);
	float bars = box_dist(vec2(link.x,abs(link.y)-0.61),vec2(0.23,0.065));
	bars = min(bars,box_dist(link,vec2(0.53,0.084)));
	red = max(red,1.0-smoothstep(-aa,aa,bars));
	gold = max(gold, stroke(box_dist(link,vec2(0.32,1.05)),0.055,aa));
	red = max(red, ticks(r,a-0.09*u_time,64.0,20.85,0.22,aa));
	return vec2(red,gold);
}

vec2 astrolabe(vec2 p, float r, float a, float aa) {
	vec2 q = sector(r,a+0.12*u_time,8.0);
	float rays = segment(abs(q),vec2(18.2,0.0),vec2(6.1,2.527));
	float cyan = stroke(rays,0.068,aa);
	vec2 inner = sector(r,a-0.17*u_time+PI/8.0,8.0);
	float star = segment(abs(inner),vec2(9.5,0.0),vec2(3.9,1.616));
	cyan = max(cyan, stroke(star,0.052,aa));
	vec2 lat = rotate2(p,u_time*0.19);
	vec2 lon = rotate2(p,-u_time*0.19);
	float orbit = min(abs(length(lat*vec2(1.0,2.45))-15.4),abs(length(lon*vec2(2.45,1.0))-15.4));
	float silver = stroke(orbit,0.071,aa);
	silver = max(silver, node(q-vec2(18.2,0.0),0.38,aa));
	silver = max(silver, stroke(min(abs(r-1.0),abs(r-1.44)),0.064,aa));
	cyan = max(cyan,ticks(r,a+u_time*0.3,32.0,2.2,0.28,aa));
	float scan = a-u_time*0.085;
	float bit = step(0.0,cos(floor(scan*128.0/TAU+0.5)*PI));
	float bits = ticks(r,scan,128.0,20.3,0.26+bit*0.42,aa);
	silver = max(silver,bits*step(-0.6,cos(scan*8.0)));
	cyan = max(cyan,stroke(min(abs(r-19.35),abs(r-21.3)),0.055,aa));
	vec2 code = sector(r,a+0.10*u_time,8.0);
	cyan = max(cyan,rail(r,code,22.0,1.52,aa));
	vec2 hub = code-vec2(22.0,0.0);
	silver = max(silver,node(hub,0.43,aa));
	cyan = max(cyan,stroke(star4(rotate2(hub,PI*0.25),0.90),0.054,aa));
	silver = max(silver,1.0-smoothstep(-aa,aa,box_dist(vec2(hub.x,abs(hub.y)-1.20),vec2(0.32,0.065))));
	return vec2(cyan,silver);
}

vec2 twins(vec2 p, float r, float a, float aa) {
	vec2 axis = rotate2(p,0.09*u_time);
	// 两星绕各自焦点反向公转，始终镜像，轨道与弦端随星心移动。
	vec2 focus = vec2(7.0,0.0) + rotate2(vec2(1.15,0.0),0.64*u_time);
	vec2 first = axis-focus;
	vec2 second = axis-vec2(-focus.x,focus.y);
	float violet = stroke(star4(rotate2(first,0.48*u_time),5.35),0.088,aa);
	float rose = stroke(star4(rotate2(second,-0.48*u_time),5.35),0.088,aa);
	violet = max(violet,node(second,1.05,aa));
	rose = max(rose,node(first,1.05,aa));
	vec2 q = vec2(abs(axis.x),axis.y);
	violet = max(violet,stroke(length(q-focus)-9.28,0.052,aa));
	rose = max(rose,stroke(length(q-focus)-8.85,0.045,aa));
	float chords = min(segment(q,focus,vec2(0.0,17.5)),segment(q,focus,vec2(0.0,-17.5)));
	chords = min(chords,segment(abs(q),vec2(17.5,0.0),vec2(0.0,17.5)));
	rose = max(rose,stroke(chords,0.048,aa));
	violet = max(violet,stroke(star4(axis,17.5),0.054,aa));
	vec2 sky = sector(r,a+u_time*0.092,12.0);
	vec2 satellite = vec2(21.05,2.28);
	float chain = segment(abs(sky),vec2(20.1,0.0),satellite);
	chain = min(chain,segment(abs(sky),satellite,vec2(19.32,5.177)));
	violet = max(violet,stroke(chain,0.065,aa));
	rose = max(rose,node(abs(sky)-satellite,0.28,aa));
	rose = max(rose,stroke(star4(sky-vec2(20.1,0.0),1.15),0.058,aa));
	violet = max(violet, ticks(r,a-u_time*0.12,96.0,21.85,0.32,aa));
	return vec2(violet,rose);
}

void fragment() {
	vec2 p = domain_pos.xz;
	float aa = clamp(0.38*length(fwidth(p)),0.012,0.105);
	float r = length(p);
	float a = safe_angle(p);
	bool b = side_b(p);
	vec3 primary = b ? u_primary_b.rgb : u_primary_a.rgb;
	vec3 secondary = b ? u_secondary_b.rgb : u_secondary_a.rgb;
	vec3 ink = b ? u_ink_b.rgb : u_ink_a.rgb;
	int mode = b ? u_mode_b : u_mode_a;
	float edge = 1.0-smoothstep(u_radius-aa,u_radius+aa,r);
	if (edge <= 0.0) { discard; }
	if (u_shatter >= 0.0) {
		float wave = length(p-u_origin*(1.0-u_shatter))-u_radius*u_shatter;
		float chip = fract(a*72.0/TAU);
		float gap = 0.48 + 1.4*fract(floor(a*72.0/TAU)*0.618);
		float shards = stroke(wave+gap,0.05,aa)*step(0.42,chip);
		float ring = stroke(wave,0.10,aa);
		float veil = 1.0-smoothstep(0.58,1.0,u_shatter);
		vec3 pigment = mix(ink,primary,shards);
		ALBEDO = min(mix(pigment,secondary,ring),vec3(0.95));
		ALPHA = 0.985*edge*veil;
	} else {
		vec2 radial = p-u_origin*(1.0-u_expand);
		float distance_from_center = length(radial);
		float front = distance_from_center-u_radius*u_expand;
		float reveal = 1.0-smoothstep(-aa,aa,front);
		float lead = stroke(front,0.09,aa)*(1.0-smoothstep(0.94,1.0,u_expand));
		if (front > 0.09+aa) { discard; }
		// 十二道短刻线只在波前附近计算。
		float echo = 0.0;
		if (u_expand < 1.0 && abs(front+1.55) < 0.45) {
			float angle = safe_angle(radial);
			float marks = ticks(distance_from_center,angle,12.0,u_radius*u_expand-1.55,0.32,aa);
			echo = max(stroke(front+1.55,0.068,aa),marks)
				*smoothstep(0.08,0.16,u_expand)*(1.0-smoothstep(0.86,1.0,u_expand));
		}
		// 阵图按当前领域半径等比缩放，17.5m 封闭结界内圈纹样不会被裁掉。
		float unit = u_radius / 25.5;
		float pattern_scale = 25.5 / max(u_radius, 0.01);
		vec2 fp = p * pattern_scale;
		float fr = r * pattern_scale;
		float faa = aa * pattern_scale;
		vec2 lines;
		if (mode == 0) {
			lines = ledger(fp,fr,a,faa);
		} else if (mode == 1) {
			lines = decree(fp,fr,a,faa);
		} else if (mode == 2) {
			lines = astrolabe(fp,fr,a,faa);
		} else {
			lines = twins(fp,fr,a,faa);
		}
		// 十二定桩，先点亮节点，再接通径向线路和外圈刻度。
		float anchor_r = u_radius - 0.5*unit;
		float dial_inner = u_radius - 2.75*unit;
		float trace_end = u_radius - 0.82*unit;
		float edge_r = u_radius - 1.04*unit;
		float tick_a = u_radius - 1.49*unit;
		float tick_b = u_radius - 1.71*unit;
		float needle_r = u_radius - 1.91*unit;
		vec2 q = sector(r,a,12.0);
		float anchor = node(q-vec2(anchor_r,0.0),0.32*unit,aa);
		float trace = stroke(segment(q,vec2(dial_inner,0.0),vec2(trace_end,0.0)),0.059,aa);
		float dial = stroke(min(abs(r-dial_inner),abs(r-edge_r)),0.062,aa);
		float scale_marks = 0.0;
		if (u_closed_barrier) {
			// 2, 10 and 30 degree divisions share the same outer edge.
			float compass = a-0.045*u_time;
			scale_marks = ticks(r,compass,180.0,tick_a,0.21,aa);
			scale_marks = max(scale_marks,ticks(r,compass,36.0,tick_b,0.43,aa));
			vec2 major = sector(r,compass,12.0)-vec2(needle_r,0.0);
			float needle = abs(major.x)+3.1*abs(major.y);
			scale_marks = max(scale_marks,1.0-smoothstep(0.63-aa,0.63+aa,needle));
		} else {
			// 开放式领域：宽阔的星图边界刻度环，提示无墙开放、可跑出圈。
			float open_a = a-0.03*u_time;
			float open_rim = max(stroke(r-(u_radius-0.42*unit),0.10,aa),stroke(r-(u_radius-1.34*unit),0.055,aa));
			float open_ticks = ticks(r,open_a,72.0,u_radius-0.94*unit,0.38,aa);
			open_ticks = max(open_ticks,ticks(r,open_a,24.0,u_radius-1.84*unit,0.54,aa));
			vec2 open_major = sector(r,open_a,12.0)-vec2(u_radius-3.05*unit,0.0);
			float open_star = stroke(star4(rotate2(open_major,PI*0.25),0.34*unit),0.052,aa);
			scale_marks = max(max(open_rim,open_ticks),open_star);
		}
		// 先从经线交点沿两侧合拢，避免整条同心圆瞬时跳亮。
		float sweep = smoothstep(0.0,0.32,-front-0.38*abs(q.y));
		dial *= mix(sweep,1.0,smoothstep(0.96,1.0,u_expand));
		lines.x = max(lines.x,max(dial,trace));
		lines.y = max(lines.y,scale_marks);
		if (u_expiry > 0.0) {
			float rim = stroke(r-edge_r,0.14,aa);
			lines.y = max(lines.y,rim*u_expiry);
		}
		float seam = 0.0;
		vec3 color = mix(ink,primary,lines.x);
		color = mix(color,secondary,lines.y);
		color = mix(color,mode == 0 ? vec3(0.04,0.74,0.55) : secondary,anchor);
		if (u_clash > 0.5 && abs(p.x-u_split_x) < 1.6) {
			float d = abs(border(p));
			// Positive pressure expands A (left). Lengthen its sparks as it advances.
			float advantage = (b ? -1.0 : 1.0)*u_split_x/(0.7843137*max(u_radius, 0.01));
			float z = p.y + (b ? 0.86 : 0.0);
			float pulse = 0.5+0.5*sin(5.4*u_time+floor(z/1.72)*2.4);
			vec2 spark = vec2(d-0.54,mod(z,1.72)-0.86);
			float reach = 0.19+0.13*pulse+0.11*advantage;
			float fleck = abs(spark.x)+2.2*abs(spark.y-0.48*spark.x);
			float sparks = (1.0-smoothstep(reach-aa,reach+aa,fleck))*(0.48+0.50*pulse);
			float rim = max(sparks,stroke(d-0.26,0.062,aa)*0.85);
			float gold = stroke(d,0.155,aa);
			color = mix(color,primary,rim);
			color = mix(color,vec3(0.95,0.62,0.16),gold);
			color = mix(color,vec3(0.95,0.92,0.78),stroke(d,0.067,aa));
			// 沿锯齿中线交替走金青短节，暗边也限制在金线内。
			if (d < 0.155) {
				float phase = p.y-6.0*u_time;
				float along = mod(phase,3.44)-1.72;
				float tick = max(d,abs(along)-0.20);
				vec3 tint = mod(phase,6.88) < 3.44 ? vec3(0.95,0.55,0.08) : vec3(0.12,0.90,0.84);
				color = mix(color,vec3(0.035,0.05,0.09),gold*stroke(tick,0.15,aa));
				color = mix(color,tint,gold*stroke(tick,0.078,aa));
			}
			seam = max(rim,gold);
		}
		ALBEDO = min(mix(color,secondary,max(lead,echo)),vec3(0.95));
		// 墨底透出石纹和接触阴影，笔画仍接近实色。
		float coverage = max(echo,max(max(lines.x,lines.y),max(anchor,seam)));
		float base_alpha = mix(0.95,0.68,smoothstep(0.62,0.95,u_expand));
		// 完全展开后墨底缓慢呼吸（仅向下微调透明度，笔画覆盖率不变，绝不叠亮过曝）。
		float breath = 1.0 - 0.06 * (0.5 + 0.5 * sin(u_time * 1.25)) * smoothstep(0.96, 1.0, u_expand);
		base_alpha *= breath;
		float opacity = mix(base_alpha,0.985,coverage);
		ALPHA = edge*max(reveal*opacity,lead)*smoothstep(0.0,0.035,u_expand);
	}
}
