// The look of living tissue, shared by the growths (workshop_flesh) and the Gullet (gullet).
// The model says what each point is made of (COLOR: bone, film, raw, occlusion). Flesh stays in
// dark reds and pinks. Bone is bone.
global uniform float takeover;
uniform sampler2D tissue : repeat_enable, filter_linear_mipmap;
// Metres of pattern: smaller bodies need a finer weave.
uniform float weave = 1.;
// Brightens a body that has to stand out from walls made of the same stuff.
uniform float lift = 1.;
// The least age this tissue shows, for flesh that is older than the room it stands in.
uniform float elder = 0.;

varying vec3 p;
varying vec3 w;
varying float shown;
varying float coat;

#ifdef THROAT
// The tunnel must look the same after half a turn about its middle, so its pattern does too.
uniform vec2 pivot;
varying float along;
#define PHASE abs(along)
#else
#define PHASE p.x
#endif

vec4 weigh(vec3 at, float scale, vec3 shift) {
	vec3 q = at * scale * weave + shift;
	return texture(tissue, q.zy) * w.x + texture(tissue, q.xz) * w.y + texture(tissue, q.xy) * w.z;
}

vec4 tri(float scale, vec3 shift) {
#ifdef THROAT
	vec3 turned = vec3(2. * pivot.x - p.x, p.y, 2. * pivot.y - p.z);
	return mix(weigh(p, scale, shift), weigh(turned, scale, shift), smoothstep(-1.2, 1.2, along));
#else
	return weigh(p, scale, shift);
#endif
}

void fragment() {
#ifdef FLESH_CUT
	if (FLESH_CUT) {
		discard;
	}
#endif
	vec4 broad = tri(.21, vec3(0.));
	vec4 mid = tri(.53, vec3(broad.r * .16));
	vec4 fine = tri(1.37, vec3(.31 + mid.r * .05));
	if (shown < .03 + .2 * fine.a * step(shown, .5)) {
		discard;
	}
	if (coat < .008 + .03 * mid.r) {
		discard;
	}
	// The look itself matures with the takeover: young tissue is smooth, old tissue is ravaged.
	float age = smoothstep(.1, .95, max(takeover, elder));
	float detail = mix(.35, 1., age);

	float bone = smoothstep(.3, .6, COLOR.r + (mid.r - .5) * .55 + (fine.a - .5) * .12);
	float film = smoothstep(.12, .72, COLOR.g + (broad.r - .5) * 1.5 + (mid.r - .5) * .6) * (1. - bone);
	float raw = clamp(COLOR.b + (broad.g - .5) * .5, 0., 1.);

	// Bundled fibres, dark in the grooves.
	float strand = mix(mid.g, fine.g, .25);
	vec3 muscle = mix(vec3(.18, .056, .074), vec3(.43, .175, .205), smoothstep(.05, .9, strand));
	muscle = mix(muscle, vec3(.33, .1, .118), (1. - detail) * .6);
	vec3 meat = mix(muscle, mix(vec3(.15, .034, .05), vec3(.33, .095, .12), fine.r), raw);
	// A dusky pink membrane, thin enough to show the capillaries under it.
	vec3 skin = mix(vec3(.42, .185, .215), vec3(.66, .37, .39), smoothstep(.3, .75, mid.r));
	float net = max(mid.b, fine.b * .8) * detail;
	skin = mix(skin, vec3(.2, .025, .06), net * .75);
	vec3 col = mix(meat, skin, film * .82);
	// Blisters are stretched thin: smooth, pale and shiny.
	float dome = smoothstep(.84, .97, COLOR.g);
	col = mix(col, mix(vec3(.6, .23, .26), vec3(.78, .43, .44), broad.r) * (1. - .45 * net), dome);

	// Bone: ivory, porous, stained where it leaves the flesh.
	vec3 ivory = mix(vec3(.66, .54, .38), vec3(.95, .88, .72), smoothstep(.2, .75, broad.r * .4 + fine.r * .6));
	ivory *= 1. - .5 * smoothstep(.62, .8, fine.a) * detail;
	ivory = mix(ivory, vec3(.23, .1, .05), smoothstep(.45, .95, mid.b) * .65 * detail);
	float seep = 1. - smoothstep(.35, .72, COLOR.r + (mid.r - .5) * .4);
	ivory = mix(ivory, vec3(.32, .03, .03), seep * mix(.45, .85, age));
	ivory = mix(ivory, vec3(.16, .008, .01), smoothstep(.62, .76, mid.g * .6 + broad.r * .5) * age * .6);
	col = mix(col, ivory, bone);

	// Blood gathers in creases and round the edge where tissue meets the building.
	float cavity = COLOR.a * mix(1., .7 + .6 * fine.r, detail);
	float blood = smoothstep(.62 - .22 * age, .78 - .12 * age, mid.r * .55 + broad.g * .5) * age * (1. - .55 * bone);
	col = mix(col, vec3(.15, .01, .017), blood * .38);
	col *= mix(.55, 1., smoothstep(0., .1, coat));
	col *= .3 + .7 * cavity;
	if (!FRONT_FACING) {
		col *= .35;
		NORMAL = -NORMAL;
	}

	float height = mix(strand * .9 + net * .55, fine.r * .5 + film * .2, film) * (1. - bone) + bone * (.35 - .3 * fine.a - .2 * mid.b);
	vec3 dx = dFdx(VERTEX), dy = dFdy(VERTEX);
	vec3 r1 = cross(dy, NORMAL), r2 = cross(NORMAL, dx);
	float det = dot(dx, r1);
	vec3 grad = sign(det) * (dFdx(height) * r1 + dFdy(height) * r2);
	NORMAL = normalize(abs(det) * NORMAL - grad * .017 / weave * detail * (1. - .8 * dome));

	col *= lift;
	ALBEDO = col;
	ROUGHNESS = clamp(mix(mix(.4, .2, film), .52, bone) + .22 * (fine.r - .5) - .16 * blood - .1 * raw, .24, .8);
	ROUGHNESS = mix(ROUGHNESS, .16, dome);
	SPECULAR = mix(.55, .35, bone);
	// Wet edges catch the light, which keeps shapes readable where red lies on red.
	float sheen = pow(1. - clamp(dot(NORMAL, VIEW), 0., 1.), 3.) * (1. - bone);
	AO = COLOR.a;
	AO_LIGHT_AFFECT = .5;
	// A little light carries through thin membrane, and flares when the building swallows.
	EMISSION = col * (.05 + .13 * film + .12 * dome + .22 * swallow) * (.85 + .15 * sin(TIME * 2.7 + PHASE)) + vec3(.13, .035, .045) * sheen * cavity;
}
