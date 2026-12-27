shader_type spatial;
// One skin for every growth on the building and the cars.
render_mode cull_disabled;
#include "res://shaders/flesh_motion.gdshaderinc"
#define FLESH_CUT parted(p, from_middle(p))
#include "res://shaders/flesh_skin.gdshaderinc"
uniform float moves = 1.;

void vertex() {
	p = VERTEX;
	w = pow(abs(NORMAL), vec3(5.));
	w /= w.x + w.y + w.z;
	coat = UV.x >= 1. ? 1. : UV.x;
	// UV.y is how far this point travels as it grows. Skins on flat surfaces also carry the order
	// in which they spread (UV.x from 1 to 2).
	float order = UV.x >= 1. ? (UV.x - 1.) * .78 : clamp(UV.y / .6, 0., 1.) * .5;
	shown = UV.y < .004 && UV.x < 1. ? 1. : smoothstep(order, order + .22, emergence);
	VERTEX = moves > .5 ? flesh_motion(VERTEX, NORMAL, 1.) : VERTEX;
	VERTEX -= NORMAL * UV.y * (1. - shown);
}
