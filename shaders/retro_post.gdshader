shader_type canvas_item;
// Full-screen retro pass: colour banding with ordered dithering, a warm grade and a vignette.
// The game already renders at 854x480 and is scaled up with nearest filtering.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float color_levels = 28.0;
uniform float dither_strength = 1.0;
uniform float vignette = 0.45;
uniform vec3 tint = vec3(1.04, 1.0, 0.9);
uniform float contrast = 1.08;

float bayer4(vec2 p) {
	ivec2 i = ivec2(mod(p, 4.0));
	int idx = i.x + i.y * 4;
	float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[idx] / 16.0;
}

void fragment() {
	vec3 c = texture(screen_texture, SCREEN_UV).rgb;
	c = (c - 0.5) * contrast + 0.5;
	c *= tint;
	float d = (bayer4(FRAGCOORD.xy) - 0.5) * dither_strength / color_levels;
	c = floor((c + d) * color_levels + 0.5) / color_levels;
	vec2 uv = SCREEN_UV - 0.5;
	c *= 1.0 - dot(uv, uv) * vignette * 2.0;
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
