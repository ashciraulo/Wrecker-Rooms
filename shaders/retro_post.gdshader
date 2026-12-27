shader_type canvas_item;
// Full-screen retro pass, applied over the 854x480 render (scaled up with nearest filtering):
// a per-area colour grade (shadows and highlights toned separately), slight lens fringing at
// the edges, colour banding with ordered dithering, film grain, and a vignette.
// The Workshop grade is warm fluorescent yellow with greenish shadows.

// The takeover drives how rough the picture is. The uniforms below are the look at about .35.
global uniform float takeover;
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
// How deep the player is in the tunnel, which looks its worst whatever the workshop does.
uniform float depth = 0.0;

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
	// Clean and simple at 0, the house look by .35, then harsher.
	float settled = smoothstep(0.0, 0.35, max(takeover, depth));
	float worse = smoothstep(0.35, 1.0, max(takeover, depth));
	float levels = mix(72.0, color_levels, settled);
	vec3 low_tone = mix(mix(vec3(0.97, 0.99, 1.0), shadow_tone, settled), vec3(0.98, 0.84, 0.83), worse);
	vec3 high_tone = mix(mix(vec3(1.02, 1.0, 0.95), highlight_tone, settled), vec3(1.1, 0.95, 0.85), worse);
	float gain = mix(1.03, contrast, settled) + 0.03 * worse;
	float sat = mix(1.0, saturation, settled) - 0.2 * worse;
	vec2 dc = uv - 0.5;
	vec2 px = SCREEN_PIXEL_SIZE * fringe * (0.25 + 0.75 * settled + 0.9 * worse) * dot(dc, dc) * 4.0;
	vec3 c;
	c.r = texture(screen_texture, uv + dc * px * 2.0).r;
	c.g = texture(screen_texture, uv).g;
	c.b = texture(screen_texture, uv - dc * px * 2.0).b;
	// Grade.
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = mix(vec3(l), c, sat);
	c = (c - 0.5) * gain + 0.5;
	c *= mix(low_tone, high_tone, smoothstep(0.1, 0.8, l));
	// Grain, changing about 24 times a second so it reads as film, not noise.
	float t = floor(TIME * 24.0);
	vec2 cell = floor(FRAGCOORD.xy / 2.0);
	c += (hash(cell + t * 17.13) - 0.5) * grain * (0.2 + 0.8 * settled + 0.6 * worse);
	// Banding with ordered dither.
	float d = (bayer4(FRAGCOORD.xy) - 0.5) * dither_strength * (0.3 + 0.7 * settled) / levels;
	c = floor((c + d) * levels + 0.5) / levels;
	c *= 1.0 - dot(dc, dc) * vignette * (0.8 + 1.2 * settled + 0.5 * worse);
	COLOR = vec4(clamp(c, 0.0, 1.0), 1.0);
}
