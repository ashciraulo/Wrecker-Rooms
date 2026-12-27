shader_type spatial;
// Hard and wet details seated in the growth: teeth, eyes, spawn, strands and the dark of a throat.
render_mode cull_disabled;
#include "res://shaders/flesh_motion.gdshaderinc"
global uniform float takeover;
uniform int kind = 0; // 0 enamel, 1 eye, 2 spawn, 3 slime, 4 void
uniform float moves = 1.;
uniform float elder = 0.;
// In the tunnel: the middle it is turned about. UV2.x is the distance from there.
uniform bool turned = false;
uniform vec2 pivot;
// Eyes: radius, and which way the socket faces (zero: into the room from the side walls).
uniform float ball = .43;
uniform vec3 facing = vec3(0.);
// On the Gullet UV and UV2.x hold the rest position, and UV2.y the radius of each eye.
uniform bool skinned = false;
// 1 for an ordinary human eye and even teeth, 0 for the growths' own.
uniform float human = 0.;
uniform sampler2D tissue : repeat_enable, filter_linear_mipmap;
varying vec3 p;
varying vec3 dir;
varying vec3 rest;
varying float size;

void vertex() {
	p = VERTEX;
	dir = NORMAL;
	rest = skinned ? vec3(UV, UV2.x) * 4. : VERTEX;
	size = skinned ? UV2.y : ball;
	if (turned && UV2.x > 0.) {
		rest.xz = 2. * pivot - rest.xz;
	}
	if (moves > .5) {
		VERTEX = flesh_motion(VERTEX, NORMAL, 0.);
	}
	if (kind == 4 && gape > 0. && abs(p.x) < 3.) {
		VERTEX.y -= gape * .2;
		VERTEX.xy += (p.xy - vec2(0., 2.4)) * gape * .9;
	}
}

void fragment() {
	// Teeth go with the ring they are rooted in. COLOR.b runs from root to tip.
	if (moves > .5 && (kind == 4 ? gape > .2 && abs(p.x) < 3. : parted(p, from_middle(p) + (kind == 0 ? .19 * COLOR.b : 0.)))) {
		discard;
	}
	vec4 n = texture(tissue, rest.xy * 1.9 + rest.z * vec2(1.3, .7));
	float age = smoothstep(.1, .95, max(takeover, elder));
	vec3 col;
	float rough = .3, glow = 0.;
	if (kind == 0) {
		// Teeth push up out of the gum, dark and bloody at the root.
		if (COLOR.b > emergence * 1.6 - .5) {
			discard;
		}
		col = mix(vec3(.34, .1, .06), vec3(.96, .88, .7), smoothstep(.12, .62, COLOR.b + (n.g - .5) * .5));
		col = mix(col, vec3(.17, .006, .01), smoothstep(.58, .72, n.r * .6 + n.b * .4 + .12 * age) * age);
		col *= (.75 + .4 * n.g) * mix(vec3(.62, .45, .32), vec3(1.), COLOR.a) * COLOR.a;
		rough = .24;
	} else if (kind == 1) {
		if (emergence < .55) {
			discard;
		}
		vec3 centre = p - normalize(dir) * size;
		vec3 look = normalize((inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.)).xyz - centre);
		float phase = centre.z * 1.34 + sign(centre.x) * 3.1;
		// It tracks the player and darts.
		look = normalize(look + .13 * tanh(4. * sin(phase + TIME * 1.72 + .9 * sin(TIME * .85))) * vec3(0., .3, 1.) + (facing == vec3(0.) ? vec3(-sign(centre.x), 0., 0.) : facing) * .5);
		vec3 d = normalize(dir);
		float a = acos(clamp(dot(d, look), -1., 1.));
		vec3 side = normalize(cross(look, vec3(0., 1., 0.)));
		float turn = atan(d.y, dot(d, side));
		float veins = smoothstep(.35, .9, n.b + (texture(tissue, rest.zy * 4.3).b) * .8);
		col = mix(vec3(.62, .42, .38), vec3(.3, .015, .02), clamp(veins * .85 + smoothstep(.75, 1.3, a) * .7, 0., 1.));
		float iris = 1. - smoothstep(.47, .52, a);
		float spokes = .55 + .45 * sin(turn * 46. + 3. * sin(turn * 9.));
		vec3 ember = mix(vec3(.36, .02, .01), vec3(.95, .25, .05), spokes * smoothstep(.5, .16, a));
		col = mix(col, ember, iris);
		float slit = length(vec2(dot(d, side) * 3.4, d.y - look.y) );
		col = mix(col, vec3(.006, .0, .002), 1. - smoothstep(.34, .4, slit));
		glow = iris * (skinned ? 1.6 : .55);
		if (human > 0.) {
			// Round pupil, brown iris, clean white. All three give way together.
			float disc = 1. - smoothstep(.5, .56, a);
			vec3 plain = mix(vec3(.6, .56, .52), mix(vec3(.1, .045, .02), vec3(.2, .1, .045), spokes), disc);
			plain = mix(plain, vec3(.004), 1. - smoothstep(.2, .25, a));
			col = mix(col, plain, human);
			glow *= 1. - human;
		}
		rough = .07;
	} else if (kind == 2) {
		col = mix(vec3(.36, .06, .075), vec3(.62, .23, .22), n.r) * (.55 + .45 * smoothstep(-.6, .6, -dir.y));
		col = mix(col, vec3(.1, .0, .012), smoothstep(.5, .9, n.b));
		rough = .13;
		glow = .16 + .1 * sin(TIME * 2.1 + p.x * 9.);
	} else if (kind == 3) {
		col = vec3(.4, .07, .075) * (.6 + .5 * n.r);
		rough = .1;
		glow = .08;
	} else {
		// The dark waits until the lips have closed round it.
		if (emergence < .6) {
			discard;
		}
		col = vec3(.012, .001, .003);
		rough = 1.;
	}
	if (kind != 0 && kind != 1 && kind != 4 && n.a * .6 > emergence) {
		discard;
	}
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = kind == 4 ? 0. : .6;
	EMISSION = col * (glow + .2 * swallow);
}
