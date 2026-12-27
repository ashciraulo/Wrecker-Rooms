shader_type canvas_item;
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_nearest;

void fragment() {
	vec2 pixel = floor(SCREEN_UV / SCREEN_PIXEL_SIZE);
	vec3 col = texture(scene, SCREEN_UV).rgb;
	float grain = fract(52.982 * fract(dot(pixel, vec2(.06711,.00583)))) - .5;
	vec2 edge = SCREEN_UV * 2.0 - 1.0;
	col = (col - .4) * 1.1 + .4;
	col *= vec3(1.07,1.01,.92) * (1.0 - .16 * dot(edge,edge));
	COLOR = vec4(floor(clamp(col + grain*.052, 0.0, 1.0)*42.0+.5)/42.0,1.0);
}
