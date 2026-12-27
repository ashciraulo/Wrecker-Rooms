shader_type spatial;
render_mode unshaded;
varying vec3 p;
void vertex(){p=VERTEX/.39;}
void fragment(){
	vec2 q=p.xy-vec2(.11*sin(TIME*.91),.06*sin(TIME*1.17));
	float r=length(q);
	float a=atan(q.y,q.x);
	float fibre=.5+.27*sin(a*91.0+sin(a*19.0)*6.0+r*8.0)+.22*cos(183.0*a+r*13.0);
	vec3 gold=mix(vec3(.56,.055,.01),vec3(1.0,.87,.31),fibre);
	float slit=length(q*vec2(4.0+sin(TIME*1.8),1.0));
	vec3 c=mix(vec3(.005,.002,.007),gold,smoothstep(.56,.61,slit));
	c*=1.0-smoothstep(.42,.93,r);
	c+=vec3(1.0,.8,.55)*(1.0-smoothstep(.04,.13,length(p.xy-vec2(-.23,.24))));
	ALBEDO=c;
}
