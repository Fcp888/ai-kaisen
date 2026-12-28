// Source: https://godotshaders.com/shader/lightning-arc-shader-electric-arc-between-two-points/
// License: MIT (godotshaders.com)
// Lightning Arc Shader (Electric Arc Between Two Points) for Godot 4
// MIT License. Copyright (c) 2026 gennai (https://gennai.itch.io)
//
// A crackling electric arc that runs between two points, drawn on one QuadMesh. Use a QuadMesh of
// size 1 x 1 and put it on a MeshInstance3D with this shader as Material Override. Point the node's
// local X axis from the first end to the second end, scale X to the distance between them and
// put the node halfway between. The arc then connects the two ends, and it follows when you move
// them. In GDScript, for ends a and b:
//   var d := b - a
//   var x := d.normalized()
//   var y := x.cross(Vector3.UP).normalized() if absf(x.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
//   node.global_transform = Transform3D(Basis(x * d.length(), y, x.cross(y)), (a + b) * 0.5)
//
// The bolt is a jagged line that is drawn again a few times a second, with a fainter copy of the
// last one behind it and a few side branches. The strip turns to face the camera and fades out at
// its sides, so you do not see a flat shape. Make strip_width larger for a more jagged bolt
// or longer branches. Nothing is read from textures.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, skip_vertex_transform, shadows_disabled, fog_disabled;

group_uniforms bolt;
// How often the bolt takes a new shape, per second.
uniform float restrike_rate : hint_range(1.0, 60.0) = 14.0;
// How far the bolt wanders from the straight line. 1 is about 12% of its length.
uniform float jaggedness : hint_range(0.0, 2.0) = 1.0;
// Number of straight pieces in the main bolt.
uniform int pieces : hint_range(6, 20) = 14;
// Number of side branches, 0 to 3.
uniform int branches : hint_range(0, 3) = 2;
// Changes the pattern so two arcs do not match.
uniform float seed : hint_range(0.0, 100.0) = 0.0;
// Fraction of the time the arc is on. Below 1 it drops out between strikes.
uniform float duty : hint_range(0.1, 1.0) = 0.9;

group_uniforms look;
uniform vec4 core_color : source_color = vec4(0.9, 0.95, 1.0, 1.0);
uniform vec4 glow_color : source_color = vec4(0.3, 0.55, 1.0, 1.0);
uniform float intensity : hint_range(0.0, 6.0) = 2.0;
// Thickness of the white core, in metres.
uniform float core_width : hint_range(0.005, 0.3) = 0.03;
// Radius of the blue glow, in metres.
uniform float glow_width : hint_range(0.02, 1.5) = 0.22;
// Width of the strip as a multiple of the arc length. Lets the bolt wander further.
uniform float strip_width : hint_range(0.2, 1.5) = 0.6;

varying vec3 v_size;

float arc_hash(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float seg_dist(vec2 p, vec2 a, vec2 b) {
	vec2 pa = p - a;
	vec2 ba = b - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
	return length(pa - ba * h);
}

// Height of the main bolt at the node k (0..pieces), for strike number tk.
float node_y(float k, float tk, float amp, float n) {
	float u = k / n;
	float env = sqrt(max(4.0 * u * (1.0 - u), 0.0));
	float coarse = (arc_hash(vec2(floor(k * 0.25), tk + seed * 7.0)) - 0.5);
	float coarse2 = (arc_hash(vec2(floor(k * 0.25) + 1.0, tk + seed * 7.0)) - 0.5);
	float sw = mix(coarse, coarse2, smoothstep(0.0, 1.0, fract(k * 0.25)));
	float fine = arc_hash(vec2(k, tk * 1.7 + seed * 3.0 + 40.0)) - 0.5;
	return (sw * 1.4 + fine * 1.1) * amp * env;
}

// Closeness of point p (x along the arc, y across, in metres) to the bolt of strike tk.
// Returns x = distance to the main line, y = distance to the nearest branch (with its fade).
vec2 bolt_dist(vec2 p, float tk, float len, float amp) {
	float n = float(pieces);
	float i = floor(clamp(p.x / len, 0.0, 0.9999) * n);
	float dm = 1e5;
	for (int j = -1; j <= 1; j++) {
		float k = i + float(j);
		if (k < 0.0 || k >= n) {
			continue;
		}
		vec2 a = vec2(k / n * len, node_y(k, tk, amp, n));
		vec2 b = vec2((k + 1.0) / n * len, node_y(k + 1.0, tk, amp, n));
		dm = min(dm, seg_dist(p, a, b));
	}
	float db = 1e5;
	for (int bi = 0; bi < 3; bi++) {
		if (bi >= branches) {
			break;
		}
		float fb = float(bi);
		float h1 = arc_hash(vec2(fb * 3.0 + 1.0, tk + seed * 5.0));
		float h2 = arc_hash(vec2(fb * 3.0 + 2.0, tk + seed * 5.0 + 11.0));
		float h3 = arc_hash(vec2(fb * 3.0 + 3.0, tk + seed * 5.0 + 23.0));
		float sx = (0.18 + 0.62 * h1) * len;
		float kk = sx / len * n;
		float ya = node_y(floor(kk), tk, amp, n);
		float yb = node_y(floor(kk) + 1.0, tk, amp, n);
		vec2 prev = vec2(sx, mix(ya, yb, fract(kk)));
		float ang = (0.45 + 0.7 * h2) * (h3 < 0.5 ? -1.0 : 1.0);
		float blen = len * (0.12 + 0.12 * h2);
		vec2 dir = vec2(cos(ang), sin(ang));
		vec2 nrm = vec2(-dir.y, dir.x);
		for (int s = 1; s <= 5; s++) {
			float fs = float(s) / 5.0;
			float jit = (arc_hash(vec2(fb * 7.0 + float(s), tk + seed + 61.0)) - 0.5) * blen * 0.28;
			vec2 cur = vec2(sx, mix(ya, yb, fract(kk))) + dir * blen * fs + nrm * jit;
			float d = seg_dist(p, prev, cur);
			// Fades toward the tip of the branch.
			float w = 1.0 - fs * 0.8;
			db = min(db, d / max(w, 0.2));
			prev = cur;
		}
	}
	return vec2(dm, db);
}

void vertex() {
	vec3 centre = MODEL_MATRIX[3].xyz;
	vec3 ax = MODEL_MATRIX[0].xyz;
	float len = length(ax);
	vec3 axn = ax / max(len, 1e-5);
	vec3 to_cam = INV_VIEW_MATRIX[3].xyz - centre;
	vec3 side = cross(axn, to_cam);
	float sl = length(side);
	side = sl > 1e-5 ? side / sl : INV_VIEW_MATRIX[0].xyz;
	float hw = 0.5 * strip_width * len;
	// The strip is a little longer than the arc so the glow at both ends is not cut off.
	float pad = 3.0 * glow_width;
	v_size = vec3(len, hw, pad);
	vec3 world = centre + axn * VERTEX.x * (len + 2.0 * pad) + side * VERTEX.y * 2.0 * hw;
	VERTEX = (VIEW_MATRIX * vec4(world, 1.0)).xyz;
	NORMAL = vec3(0.0, 0.0, 1.0);
}

void fragment() {
	float len = v_size.x;
	float hw = v_size.y;
	float pad = v_size.z;
	vec2 p = vec2((UV.x - 0.5) * (len + 2.0 * pad) + 0.5 * len, (UV.y - 0.5) * 2.0 * hw);
	float amp = 0.12 * len * jaggedness;
	amp = min(amp, hw * 0.55);
	float rate = restrike_rate;
	float tick = floor(TIME * rate + seed);
	float on = step(arc_hash(vec2(tick, seed + 5.0)), duty);
	float flick = 0.65 + 0.35 * arc_hash(vec2(tick, seed + 9.0));

	// One pixel in metres, so the core never gets thinner than the screen can show.
	float px = max(fwidth(p.x), fwidth(p.y));
	float cw = max(core_width, px * 1.3);

	vec2 d0 = bolt_dist(p, tick, len, amp);
	vec2 d1 = bolt_dist(p, tick - 1.0, len, amp);

	float core = exp(-pow(d0.x / cw, 2.0)) + 0.7 * exp(-pow(d0.y / (cw * 1.2), 2.0));
	// The glow reaches zero at 5 glow widths, so the strip's edge is never visible.
	float gw = glow_width * 5.0;
	float glow = (1.0 / (1.0 + pow(d0.x / glow_width, 2.0) * 6.0)) * (1.0 - smoothstep(0.0, gw, d0.x))
			+ 0.5 / (1.0 + pow(d0.y / (glow_width * 0.6), 2.0) * 6.0) * (1.0 - smoothstep(0.0, gw, d0.y));
	float ghost_core = exp(-pow(d1.x / (cw * 1.6), 2.0)) * 0.3;
	float ghost_glow = 0.35 / (1.0 + pow(d1.x / glow_width, 2.0) * 6.0) * (1.0 - smoothstep(0.0, gw, d1.x));

	// Bright flares at both ends.
	float e0 = length(p - vec2(0.0, 0.0));
	float e1 = length(p - vec2(len, 0.0));
	float ends = (1.0 / (1.0 + pow(e0 / (glow_width * 0.8), 2.0) * 4.0)) * (1.0 - smoothstep(0.0, gw, e0))
			+ (1.0 / (1.0 + pow(e1 / (glow_width * 0.8), 2.0) * 4.0)) * (1.0 - smoothstep(0.0, gw, e1));

	float lengthwise = 1.0 - smoothstep(0.5, 1.0, max(max(-p.x, p.x - len), 0.0) / pad);
	float edge = 1.0 - smoothstep(0.55, 1.0, abs(p.y) / hw);
	vec3 col = core_color.rgb * (core + ghost_core) * 1.4 + glow_color.rgb * (glow + ghost_glow + 0.6 * ends);
	ALBEDO = col * intensity * flick * on * edge * lengthwise;
}
