shader_type spatial;
// Car glass. Clear at the start of the takeover, then filmed over, cracked and smeared.
render_mode blend_mix, depth_draw_opaque, cull_disabled, specular_schlick_ggx;
global uniform float takeover;
uniform sampler2D grime_tex : filter_linear_mipmap, repeat_enable;
varying vec3 p;

void vertex() {
	p = VERTEX;
}

void fragment() {
	vec2 g = vec2(p.x + p.z, -p.y);
	vec4 broad = texture(grime_tex, g * .37);
	vec4 fine = texture(grime_tex, g * 1.7);
	float age = smoothstep(.16, 1., takeover);
	float film = smoothstep(.85 - .5 * age, 1.2 - .5 * age, broad.r * .7 + fine.r * .4) * age;
	float crack = smoothstep(.55, .9, broad.a) * smoothstep(.35, .7, age);
	float gore = smoothstep(.4, 1., age);
	float blood = smoothstep(1.04 - .5 * gore, 1.12 - .46 * gore, broad.g * .6 + fine.b * .3 + broad.r * .4) * step(.01, gore);
	vec3 col = mix(vec3(.12, .17, .17), vec3(.09, .06, .045), film);
	col = mix(col, vec3(.32, .3, .27), crack * .7);
	ALBEDO = mix(col, vec3(.13, .004, .008), blood);
	ALPHA = clamp(mix(.42, .55, smoothstep(0., .35, takeover)) + .3 * film + .25 * crack + .35 * blood, 0., .97);
	ROUGHNESS = mix(.12, .6, film * (1. - blood));
	SPECULAR = .7;
}
