shader_type spatial;
// The Gullet wears the same tissue as the walls. Its mesh is already posed when it gets here, so
// UV and UV2.x carry the rest position and the pattern stays put on the skin.
render_mode cull_disabled;
#include "res://shaders/flesh_motion.gdshaderinc"
#include "res://shaders/flesh_skin.gdshaderinc"

void vertex() {
	p = vec3(UV, UV2.x);
	w = pow(abs(NORMAL), vec3(5.));
	w /= w.x + w.y + w.z;
	coat = 1.;
	shown = 1.;
	// Something keeps moving under the skin.
	VERTEX += NORMAL * .0035 * sin(TIME * 3.1 + p.y * 17. + p.x * 9.);
}
