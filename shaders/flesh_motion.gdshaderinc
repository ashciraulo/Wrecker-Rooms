// Movement shared by everything rooted in the growth, so teeth, gums and strands stay together.
uniform float swallow;
uniform float gape;
uniform float emergence = 1.;

// The middle mouth opens on a tunnel: true where its throat has parted. q is how far out from
// the middle a point rests, 1 on the lip.
bool parted(vec3 p, float q) {
	return abs(p.x) < 3. && p.z < -5.9 && q < .62 * smoothstep(.12, .8, gape);
}

float from_middle(vec3 p) {
	return length((p.xy - vec2(0., 2.4)) / vec2(2.02, 1.66));
}

vec3 flesh_motion(vec3 p, vec3 n, float pulse) {
	vec3 v = p;
	float beat = sin(TIME * 2.4 + p.x * .7 + p.y) * .65 + sin(TIME * 4.8 + p.x * 1.4 + p.y * 2.) * .35;
	if (p.z < -5.9) {
		float centre = abs(p.x) < 3. ? 0. : sign(p.x) * 6.;
		vec2 local = p.xy - vec2(centre, 2.4);
		float ring = 1. - smoothstep(1.2, 2.3, length(local * vec2(.78, 1.)));
		float twitch = .022 * sin(TIME * 1.85 + centre) - swallow * .17;
		v.xy += local * ring * twitch;
		v.z += ring * swallow * .16;
		if (centre == 0. && gape > 0.) {
			// The middle mouth opens to the floor: the lower jaw drops, the corners spread.
			float move = gape * (1. - smoothstep(1.5, 2.9, length(local)));
			v.y += move * (tanh(local.y * 3.) * .66 - .74);
			v.x += move * tanh(local.x * 2.) * .5;
		}
	}
	float tug = 1. - smoothstep(.25, 1.8, length(p - vec3(-6.5, 1.12, 7.36)));
	v.xy -= (p.xy - vec2(-6.5, 1.2)) * tug * .3 * swallow;
	v += n * beat * pulse * .011 * smoothstep(.05, .44, p.y);
	return v;
}
