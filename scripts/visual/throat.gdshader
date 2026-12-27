shader_type spatial;
// The inside of the tunnel. The same tissue as the walls, squeezed by slow waves that run towards
// its middle. UV2.x is the distance from there, negative on the way in.
render_mode cull_disabled;
#define THROAT
uniform float swallow;
uniform float emergence = 1.;
#include "res://shaders/flesh_skin.gdshaderinc"

void vertex() {
	p = VERTEX;
	w = pow(abs(NORMAL), vec3(5.));
	w /= w.x + w.y + w.z;
	coat = 1.;
	shown = 1.;
	along = UV2.x;
	float wave = pow(max(sin(TIME * 1.15 + abs(along) * .42), 0.), 5.);
	float beat = sin(TIME * 2.4 + abs(along) * .9) * .65 + sin(TIME * 4.8 + abs(along) * 1.7) * .35;
	// The floor stays put under the player's feet.
	VERTEX += NORMAL * (.07 * wave + .012 * beat) * (1. - smoothstep(.35, .8, NORMAL.y));
}
