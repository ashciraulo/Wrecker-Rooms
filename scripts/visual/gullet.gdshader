shader_type spatial;
// The Gullet wears the same tissue as the walls. Its mesh is already posed when it gets here, so
// UV and UV2.x carry the rest position and the pattern stays put on the skin.
render_mode cull_disabled;
#include "res://shaders/flesh_motion.gdshaderinc"
// How far the person has turned into the Gullet, and what each point of them is: 0 flesh,
// 1 skin, 2 cloth, 3 hair and leather.
uniform float change = 1.;
// The light that clings to its outline as the change goes on.
uniform vec3 glow : source_color = vec3(0.);
varying float kind;
#define WORN
#include "res://shaders/flesh_skin.gdshaderinc"

void vertex() {
	p = vec3(UV, UV2.x);
	w = pow(abs(NORMAL), vec3(5.));
	w /= w.x + w.y + w.z;
	kind = UV2.y;
	coat = 1.;
	shown = 1.;
	// Something keeps moving under the skin.
	VERTEX += NORMAL * .0035 * smoothstep(.15, .6, change) * (1. - .7 * step(1.5, kind)) * sin(TIME * 3.1 + p.y * 17. + p.x * 9.);
}
