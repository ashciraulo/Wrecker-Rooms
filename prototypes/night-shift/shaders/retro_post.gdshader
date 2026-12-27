shader_type canvas_item;
// Full-screen retro pass, applied over the 854x480 render (scaled up with nearest filtering):
// a per-area colour grade (shadows and highlights toned separately), slight lens fringing at
// the edges, colour banding with ordered dithering, film grain, and a vignette.
// The Workshop grade is warm fluorescent yellow with greenish shadows.

uniform sampler2D screen_texture : hint_screen_texture, filter_nearest;
uniform float color_levels = 26.0;
uniform float dither_strength = 1.0;
uniform float vignette = 0.55;
uniform float contrast = 1.12;
uniform float saturation = 1.08;
uniform vec3 shadow_tone = vec3(0.92, 1.0, 0.86);
uniform vec3 highlight_tone = vec3(1.08, 1.0, 0.8);
uniform float fringe = 1.0;   // edge colour fringing, in render pixels
uniform float grain = 0.045;

float bayer4(vec2 p) {
	ivec2 i = ivec2(mod(p, 4.0));
	int idx = i.x + i.y * 4;
	float m[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0, 3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
	return m[idx] / 16.0;
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 dc = uv - 0.5;
	vec2 px = SCREEN_PIXEL_SIZE * fringe * dot(dc, dc) * 4.0;
	vec3 c;
	c.r = texture(screen_texture, uv + dc * px * 2.0).r;
	c.g = texture(screen_texture, uv).g;
	c.b = texture(screen_texture, uv - dc * px * 2.0).b;
	// Grade.
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, saturation);
	c = (c - 0.5) * contrast + 0.5;
	c *= mix(shadow_tone, highlight_tone, smoothstep(0.1, 0.8, l));
	// Grain, changing about 24 times a second so it reads as film, not noise.
	float t = floor(TIME * 24.0);
	vec2 cell = floor(FRAGCOORD.xy / 2.0);
	c += (hash(cell + t * 17.13) - 0.5) * grain;
	// Banding with ordered dither.
	float d = (bayer4(FRAGCOORD.xy) - 0.5) * dither_strength / color_levels;
	c = floor((c + d) * color_levels + 0.5) / color_levels;
	c *= 1.0 - dot(dc, dc) * vignette * 2.0;
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
