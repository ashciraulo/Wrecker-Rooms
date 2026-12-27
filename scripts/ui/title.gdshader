shader_type canvas_item;
uniform sampler2D screen : hint_screen_texture, filter_nearest;
void fragment(){
	vec2 p=SCREEN_UV;
	vec3 c=texture(screen,p).rgb;
	float grain=fract(sin(dot(floor(FRAGCOORD.xy),vec2(38.5,47.2))+floor(TIME*12.))*7491.);
	c*=1.02-.97*dot(p-.5,p-.5);
	c*=.44+.59*smoothstep(.12,.64,p.x);
	c*=.955+.045*sin(FRAGCOORD.y*3.14);
	COLOR=vec4(c+vec3(.016,.01,.005)+.052*(grain-.5),1.);
}
