// Source: https://godotshaders.com/shader/magic-circle-that-draws-itself-and-opens-into-the-ground/
// License: MIT (godotshaders.com)
// HYPER Magic Circle, for Godot 4.4 and newer
// MIT License. Copyright (c) 2026 GonchoMaster Industries (https://gonchomaster.itch.io)
//
// A magic circle for the ground. It draws itself stroke by stroke, its sixteen signs light up
// one after another, and then the middle sinks into the floor in two steps, with light at the
// bottom. The floor stays flat: the depth is computed in the shader, on one plain quad.
//
// 1. Add a MeshInstance3D with a PlaneMesh of 4 x 4 m, 0.02 m above the floor.
// 2. Paste this in a new ShaderMaterial, in Geometry, Material Override.
// 3. Animate "progress" from 0 to 1 to draw it, and "fade_out" from 0 to 1 to burn it away.
//
// On a SphereMesh the circle turns to face the camera, like a ward around a character.
// No textures, no scripts, no includes. Turn Glow on in your WorldEnvironment to make it bloom.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;

group_uniforms drawing;
/** 0 = nothing on the floor, 1 = the whole circle. Animate this one. */
uniform float progress : hint_range(0.0, 1.0) = 1.0;
/** 0 = untouched, 1 = gone. The strokes burn away from the rim inwards. */
uniform float fade_out : hint_range(0.0, 1.0) = 0.0;
group_uniforms look;
/** Colour of the circle. */
uniform vec4 color : source_color = vec4(0.10, 0.50, 1.0, 1.0);
/** Colour of a stroke while it is being drawn, and of the light at the bottom. */
uniform vec4 lit_color : source_color = vec4(1.0, 0.72, 0.22, 1.0);
/** Brightness of the lines. High values bloom when Glow is on. */
uniform float brightness : hint_range(0.0, 4.0) = 1.0;
/** How dark the disc under the lines is. It keeps them readable on a pale floor. */
uniform float backing : hint_range(0.0, 1.0) = 0.92;
group_uniforms shape;
/** Signs around the circle. There are sixteen different ones. */
uniform int sign_count : hint_range(8, 24) = 16;
/** How far the middle sinks, as a part of the radius. 0 = a flat circle to stand on. */
uniform float depth : hint_range(0.0, 1.0) = 0.30;
/** Turning speed. Neighbouring layers turn against each other. */
uniform float spin_speed : hint_range(-4.0, 4.0) = 1.0;
group_uniforms;

const float OUTER = 0.90;    // outer ring; the rest of the quad is for its glow
const float BAND = 0.735;    // middle of the ring of signs
const float STEP_1 = 0.60;   // edge of the first step down
const float STEP_2 = 0.33;   // edge of the second

varying float ball;

void vertex() {
	// On a sphere the normal points away from the middle. On a plane it never does.
	ball = step(0.9, dot(normalize(VERTEX + vec3(0.00001)), NORMAL));
}

// ---- Drawing. "ink" is x: line, y: glow of color, z: glow of lit_color.

float window(float from, float to) {
	return clamp((progress - from) / (to - from), 0.0, 1.0);
}

// Adds a line at distance d. It is never thinner than a pixel, only fainter: no flicker far away.
// "pen" is x: how much of it is there, y: how freshly drawn it is, z: how far the drawn part is.
// Line and glow fade with the distance to the drawn part, so every end is round.
void stroke(inout vec3 ink, float d, float w, float px, vec3 pen) {
	float wide = max(w, px * 0.8);
	float far = length(vec2(d, pen.z));
	float line = (1.0 - smoothstep(wide - px * 0.7, wide + px * 0.7, far)) * (w / wide) * pen.x;
	ink.x = max(ink.x, line);
	ink.y += exp(-far * 28.0) * 0.40 * pen.x;
	ink.z += (line + exp(-far * 20.0) * 0.8 * pen.x) * pen.y;
}

// Follows the pen around a ring.
vec3 pen_on_ring(float turns, float radius, float from, float to) {
	float k = window(from, to);
	k = 1.0 - (1.0 - k) * (1.0 - k);
	float at = fract(turns);
	float gap = max(min(at - k, 1.0 - at), 0.0);
	// The heat trails behind the tip and also runs ahead of it, so the ring closes without a seam.
	float behind = fract(k - at);
	float fresh = max(exp(-behind * 6.0), exp((behind - 1.0) * 16.0));
	return vec3(smoothstep(0.0, 0.04, k), fresh * (1.0 - smoothstep(to, to + 0.12, progress)), gap * TAU * radius);
}

// Petals open one after another, each from its foot to its tip.
vec3 pen_on_petal(float r, float turns, float count, float foot, float tip, float from, float to) {
	float k = window(from, to);
	float at = fract(turns) * count;
	float head = k * (count + 3.0);
	// Distance to what is drawn: x in this petal, y in the first one, which is next to the last.
	vec2 grown = (tip - foot) * 1.3 * clamp(vec2(head - at, head) / 3.0, 0.0, 1.0);
	vec2 away = vec2(max(at - head, 0.0), (count - at) * 2.0) * TAU / count * r;
	vec2 gap = max(r - foot - grown, 0.0) + away;
	float behind = mod(min(head, count) - at, count);
	float fresh = max(exp(-max(behind - 1.0, 0.0) * 0.4), exp((behind - count) * 1.2));
	return vec3(smoothstep(0.0, 0.15, k), fresh * (1.0 - smoothstep(to, to + 0.12, progress)), min(gap.x, gap.y));
}

// Lens-shaped petals between two radii.
float petals(float r, float turns, float count, float from, float to, float fat) {
	float b = (fract(turns * count) - 0.5) * TAU / count;
	vec2 q = vec2(r * cos(b) - (from + to) * 0.5, abs(r * sin(b)));
	float half_long = (to - from) * 0.5;
	float off = (half_long * half_long - fat * fat) / (2.0 * fat);
	return abs(length(q + vec2(0.0, off)) - off - fat);
}

// ---- The sixteen signs, made up for HYPER VFX. Each one fits in a square from -1 to 1, y down.

float seg(vec2 p, vec2 a, vec2 b) {
	vec2 u = b - a;
	return length(p - a - u * clamp(dot(p - a, u) / dot(u, u), 0.0, 1.0));
}

float arc(vec2 p, vec2 c, float radius, float from, float to) {
	float m = radians(from + to) * 0.5;
	float h = radians(to - from) * 0.5;
	p -= c;
	p = vec2(cos(m) * p.x + sin(m) * p.y, abs(cos(m) * p.y - sin(m) * p.x));
	float open = length(p - radius * vec2(cos(h), sin(h)));
	return mix(open, abs(length(p) - radius), step(atan(p.y, p.x + 0.0001), h));
}

float blob(vec2 p, vec2 c) {
	return length(p - c) - 0.05;
}

float oval(vec2 p, vec2 c, vec2 size) {
	p = p - c + vec2(0.0001);
	float f = length(p / size);
	return abs(f * (f - 1.0) / length(p / (size * size)));
}

float curl(vec2 p) {
	return min(arc(p, vec2(-0.46, 0.0), 0.46, 0.0, 180.0),
		min(arc(p, vec2(-0.62, 0.0), 0.30, 180.0, 360.0), arc(p, vec2(-0.48, 0.0), 0.16, 0.0, 180.0)));
}

float sign_shape(vec2 p, int id) {
	vec2 m = vec2(abs(p.x), p.y);
	float a = atan(p.y, p.x + 0.0001);
	float r = length(p);
	if (id == 0) {
		float y = clamp(p.y, -0.85, 0.85);
		float stem = length(vec2((p.x - 0.24 * sin(y * 3.4)) * 0.8, p.y - y));
		return min(stem, min(blob(p, vec2(0.42, -0.5)), min(blob(p, vec2(-0.45, 0.02)), blob(p, vec2(0.5, 0.52)))));
	} else if (id == 1) {
		return min(oval(p, vec2(0.0, 0.05), vec2(0.42, 0.85)), blob(p, vec2(0.0, 0.35)));
	} else if (id == 2) {
		return min(arc(m, vec2(-0.55, 0.0), 1.0, -56.6, 56.6), blob(p, vec2(0.0)));
	} else if (id == 3) {
		return min(oval(p, vec2(0.0, 0.6), vec2(0.85, 0.24)),
			min(oval(p, vec2(0.0, -0.02), vec2(0.6, 0.2)), oval(p, vec2(0.0, -0.56), vec2(0.36, 0.16))));
	} else if (id == 4) {
		return min(curl(p), curl(-p));
	} else if (id == 5) {
		return min(min(arc(p, vec2(0.0), 0.84, -20.0, 272.0), arc(p, vec2(0.0), 0.4, 130.0, 430.0)),
			min(seg(p, vec2(-0.4, 0.0), vec2(-0.84, 0.0)), blob(p, vec2(0.0))));
	} else if (id == 6) {
		float u = mod(a, TAU);
		float k = clamp(round(((r - 0.1) / 0.075 - u) / TAU), 0.0, 1.0 - step(4.72, u));
		return min(abs(r - 0.1 - 0.075 * (u + TAU * k)), min(length(p + vec2(0.0, 0.925)), length(p - vec2(0.1, 0.0))));
	} else if (id == 7) {
		return min(min(seg(m, vec2(0.62, -0.2), vec2(0.85, -0.75)), seg(p, vec2(0.0, -0.4), vec2(0.0, -0.9))),
			min(arc(p, vec2(0.0, 0.75), 0.85, 215.0, 325.0), blob(p, vec2(0.0, 0.62))));
	} else if (id == 8) {
		return min(arc(m, vec2(1.0, 0.0), 0.82, 125.0, 235.0), blob(vec2(p.x, abs(p.y)), vec2(0.0, 0.82)));
	} else if (id == 9) {
		float t = atan(p.x, 0.0001 - p.y);
		t -= round(t * 3.0 / TAU) * TAU / 3.0;
		return min(abs(r - 0.45), seg(r * vec2(sin(t), cos(t)), vec2(0.0, 0.68), vec2(0.0, 0.95)));
	} else if (id == 10) {
		return min(min(seg(m, vec2(0.0, -0.85), vec2(0.394, 0.047)), arc(m, vec2(0.0, 0.22), 0.43, -23.7, 100.0)),
			blob(m, vec2(0.78, 0.6)));
	} else if (id == 11) {
		return min(arc(p, vec2(-0.1, -0.3), 0.55, -190.0, 60.0), min(blob(p, vec2(0.5, 0.6)), blob(p, vec2(-0.1, -0.3))));
	} else if (id == 12) {
		return min(oval(p, vec2(0.0, 0.5), vec2(0.7, 0.27)), min(blob(m, vec2(0.727, -0.14)), blob(m, vec2(0.31, -0.534))));
	} else if (id == 13) {
		return min(min(arc(p, vec2(0.0, 0.9), 1.5, 238.0, 302.0), seg(p, vec2(-0.6, -0.25), vec2(-0.54, 0.25))),
			min(seg(p, vec2(-0.2, -0.35), vec2(-0.18, 0.65)), min(seg(p, vec2(0.2, -0.35), vec2(0.18, 0.25)),
			seg(p, vec2(0.6, -0.25), vec2(0.54, 0.65)))));
	} else if (id == 14) {
		vec2 q = p * (1.0 - 2.0 * step(0.0, p.x + p.y));
		return min(abs(length(q + vec2(0.45)) - 0.32), min(seg(q, vec2(-0.2), vec2(0.02, -0.12)), seg(q, vec2(0.02, -0.12), vec2(-0.02, 0.12))));
	}
	return min(min(abs(length(p - vec2(0.42, -0.42)) - 0.36), blob(p, vec2(0.42, -0.42))),
		min(seg(p, vec2(-0.16, -0.5), vec2(-0.86, 0.1)), min(seg(p, vec2(-0.02, -0.02), vec2(-0.78, 0.82)), seg(p, vec2(0.5, 0.12), vec2(-0.06, 0.84)))));
}

// ---- The three levels. "px" is the size of a pixel: across the radius (x) and along the ring (y).

vec3 top_level(float r, float turns, vec2 px, float spin) {
	vec3 ink = vec3(0.0);
	stroke(ink, abs(r - OUTER), 0.016, px.x, pen_on_ring(turns + 0.19, OUTER, 0.0, 0.34));
	stroke(ink, abs(r - 0.855), 0.0045, px.x, pen_on_ring(0.4 - turns, 0.855, 0.06, 0.42));
	// Only the sign of this sector is computed. They light up one after another.
	float count = float(sign_count);
	float s = fract(turns - spin) * count;
	float i = floor(s);
	float born = mix(0.26, 0.66, i / count);
	float k = window(born, born + 0.05);
	float size = 0.088 * (1.0 + 0.5 * (1.0 - k) * (1.0 - k));
	vec2 q = vec2((s - i - 0.5) * TAU * BAND / count, BAND - r) / size;
	float fresh = 1.0 - smoothstep(born + 0.02, born + 0.16, progress);
	vec3 one = vec3(0.0);
	stroke(one, max(sign_shape(q, int(mod(i, 16.0))), 0.0) * size, 0.0095, max(px.x, px.y) * 0.8, vec3(k, fresh, 0.0));
	// Its glow ends inside its own sector.
	float reach = length(q) * size / 0.088 * max(count / 16.0, 1.0);
	return ink + one * vec3(1.0, vec2(1.0 - smoothstep(0.6, 1.5, reach)));
}

vec3 middle_level(float r, float turns, vec2 px, float spin) {
	vec3 ink = vec3(0.0);
	float grain = max(px.x, px.y);
	float foot = STEP_2 + 0.02;
	float tip = STEP_1 - 0.015;
	float a = turns + spin * 1.6;
	stroke(ink, petals(r, a, 12.0, foot, tip, 0.052), 0.0065, grain, pen_on_petal(r, a, 12.0, foot, tip, 0.40, 0.72));
	tip = STEP_1 - 0.09;
	a = spin * 1.6 - turns;
	stroke(ink, petals(r, a, 12.0, foot, tip, 0.026), 0.0048, grain, pen_on_petal(r, a, 12.0, foot, tip, 0.50, 0.80));
	stroke(ink, abs(r - STEP_2 - 0.010), 0.0085, px.x, pen_on_ring(-turns, STEP_2, 0.46, 0.78));
	return ink;
}

vec3 bottom_level(float r, vec2 px, float open) {
	vec3 ink = vec3(0.0);
	stroke(ink, abs(r - 0.24), 0.006, px.x, vec3(window(0.60, 0.74), 0.6, 0.0));
	float core = open * exp(-r * r * 22.0);
	return ink + vec3(0.0, 0.0, core * 1.9 + 0.10 * open);
}

// How deep the line of sight goes before it meets the round wall of a step.
float wall_at(vec2 p, vec2 slide, float radius) {
	float a = max(dot(slide, slide), 0.000001);
	float b = dot(p, slide);
	return max(sqrt(max(b * b - a * (dot(p, p) - radius * radius), 0.0)) - b, 0.0) / a;
}

// Light that climbs the wall from below, in narrow flutes. v is 0 at the edge and 1 at the bottom.
vec3 wall(vec2 p, float v, float count, float open) {
	float flute = 0.5 + 0.5 * cos(atan(p.y, p.x) * count);
	v = min(v, 1.0);
	return vec3(0.0, 0.10, v * v * (0.55 + 0.45 * flute)) * open;
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	vec4 h = fract(sin(vec4(0.0, 1.0, 57.0, 58.0) + dot(i, vec2(1.0, 57.0))) * 437.585);
	return mix(mix(h.x, h.y, f.x), mix(h.z, h.w, f.x), f.y);
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	// Where the line of sight moves for each unit it goes down.
	vec2 slide = vec2(-dot(VIEW, TANGENT), dot(VIEW, BINORMAL)) / max(dot(VIEW, NORMAL), 0.12);
	float round_mesh = step(0.5, ball);
	vec2 facing = vec2(NORMAL.x, -NORMAL.y) * 1.04;
	p = mix(p, facing, round_mesh);
	slide = mix(slide, facing * 0.8, round_mesh);
	vec2 dx = dFdx(p);
	vec2 dy = dFdy(p);

	float r = max(length(p), 0.0001);
	float spin = TIME * spin_speed * 0.022;
	float open = window(0.72, 1.0);
	open = (1.0 - pow(1.0 - open, 3.0)) * (1.0 - smoothstep(0.0, 0.7, fade_out));
	float drop = max(depth * open * 0.5, 0.00001);

	vec3 ink = vec3(0.0);
	vec2 n = p / r;
	vec2 px = vec2(abs(dot(dx, n)) + abs(dot(dy, n)), abs(dot(dx, vec2(-n.y, n.x))) + abs(dot(dy, vec2(-n.y, n.x))));
	float below = 1.0 - smoothstep(STEP_1 - px.x, STEP_1, r);
	float turns = atan(p.y, p.x) / TAU;
	// What is on the edge of a step also lights the level below, until the floor opens there.
	vec3 edge = vec3(0.0);
	stroke(edge, abs(r - STEP_1 - 0.014), 0.010, px.x, pen_on_ring(turns + 0.5, STEP_1, 0.16, 0.52));
	if (bool(1.0 - below)) {
		ink = edge + top_level(r, turns, px, spin);
	}
	if (bool(below)) {
		float sharp = max(length(slide), 0.001) / px.x;
		// First step: the wall, then the ring of petals at its foot.
		float hit = wall_at(p, slide, STEP_1);
		vec3 deep = wall(p + slide * hit, hit / drop, 48.0, open) * vec3(1.0, 1.0, 0.7);
		float foot = clamp((hit - drop) * sharp + 1.0, 0.0, 1.0);
		if (bool(foot)) {
			vec2 q = p + slide * drop;
			float rq = max(length(q), 0.0001);
			turns = atan(q.y, q.x) / TAU;
			vec3 ring = middle_level(rq, turns, px, spin);
			vec3 spill = ring * (1.0 - open);
			// The light of the bottom also reaches the ring.
			ring.z += 0.55 * open * exp((STEP_2 - rq) * 14.0);
			// Second step: its wall, then the bottom.
			hit = wall_at(q, slide, STEP_2);
			vec3 low = wall(q + slide * hit, hit / drop, 28.0, open);
			low = mix(low, bottom_level(length(q + slide * drop), px, open), clamp((hit - drop) * sharp + 1.0, 0.0, 1.0));
			ring = mix(ring, low + spill, 1.0 - smoothstep(STEP_2 - px.x, STEP_2, rq));
			deep = mix(deep, ring, foot);
		}
		ink = mix(ink, deep + edge * (1.0 - open), below);
	}

	// Burning away: from the rim inwards, in ragged patches with a hot edge.
	float patches = noise(p * 9.0) * 0.35;
	float front = fade_out * 1.25 - 0.25;
	float kept = smoothstep(front, front + 0.25, (1.0 - r) * 0.65 + patches);
	// The dark disc goes a step ahead of the lines: alone on a pale floor it would look like dirt.
	float under = smoothstep(front + 0.15, front + 0.40, (1.0 - max(r, 0.5)) * 0.65 + mix(0.1, patches, smoothstep(0.25, 0.5, r)));
	under = mix(1.0, under, smoothstep(0.0, 0.1, fade_out));
	float hot = 4.0 * kept * (1.0 - kept);
	ink.z += hot * max(ink.x, ink.y);

	float breath = 0.94 + 0.06 * sin(TIME * 2.2);
	float line = clamp(ink.x, 0.0, 1.0);
	float warm = clamp(ink.z * breath, 0.0, 1.0);
	float cold = clamp(ink.y * breath, 0.0, 1.0) * (1.0 - warm * 0.8);
	float halo = clamp(cold + warm, 0.0, 1.0) * (1.0 - smoothstep(OUTER + 0.02, 1.0, r));
	// Compatibility works in sRGB and the others in linear colour: this makes them match.
	vec3 base = OUTPUT_IS_SRGB ? pow(color.rgb, vec3(2.2)) : color.rgb;
	vec3 lit = OUTPUT_IS_SRGB ? pow(lit_color.rgb, vec3(2.2)) : lit_color.rgb;
	vec3 paint = base * ((OUTPUT_IS_SRGB ? 0.033 : 0.05) + cold) + lit * warm + clamp(ink.z - 1.0, 0.0, 0.8);
	paint /= mix(clamp(halo, 0.3, 1.0), 1.0, under);
	paint = mix(paint, mix(mix(base, lit, warm), vec3(1.0), 0.42 - 0.25 * warm) * 1.4, line);
	paint *= mix(1.0, brightness, max(line, halo));
	// The dark disc spreads softly behind the first stroke, from the rim to the middle.
	float behind = abs(fract(atan(p.y, p.x) / TAU + 0.69) - 0.5) * 2.0;
	float swept = smoothstep(0.0, 0.7, window(0.02, 0.44) * 1.6 - mix(0.9, behind * 0.7, clamp(r / OUTER, 0.0, 1.0)));
	float disc = backing * swept * (1.0 - smoothstep(OUTER - px.x, OUTER, r));
	disc *= under;
	disc = OUTPUT_IS_SRGB ? mix(1.0 - pow(1.0 - disc, 0.55), disc, clamp(cold * 0.8 + warm * 3.0, 0.0, 1.0)) : disc;
	ALBEDO = OUTPUT_IS_SRGB ? pow(paint, vec3(1.0 / 2.2)) : paint;
	ALPHA = clamp(max(disc, max(line, halo * 0.85)), 0.0, 1.0) * kept * mix(1.0, float(FRONT_FACING), round_mesh);
}
