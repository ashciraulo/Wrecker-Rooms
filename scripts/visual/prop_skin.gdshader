shader_type spatial;
render_mode cull_disabled, unshaded;
varying vec3 p;
void vertex(){
	p=VERTEX;
	float a=atan(p.y,p.x);
	float curl=UV.x*UV.x*(1.0-COLOR.r-COLOR.g);
	VERTEX.xy+=vec2(-p.y,p.x)*sin(7.0*a+TIME*1.65+UV.x*5.0)*curl*.13;
	VERTEX.z+=.12*curl*sin(a*11.0+TIME*1.8);
	VERTEX.xy*=1.0+(1.0-COLOR.g)*.055*sin(TIME*2.1-length(p)*4.0);
}
void fragment(){
	float lighting=clamp(dot(NORMAL,normalize(vec3(-.6,.8,.45))),0.0,1.0);
	// Side light on the coils where they turn under the roof.
	lighting=mix(lighting, .21+.79*abs(dot(NORMAL,normalize(vec3(-.5,.8,.34)))), COLOR.b);
	float ribs=sin(UV.x*96.0+sin(p.z*21.0));
	float spec=pow(lighting,14.0);
	vec3 meat=mix(vec3(.059,.02,.042),vec3(.58,.127,.082),lighting*(.68+.15*ribs));
	meat+=vec3(.43,.42,.37)*spec*(.7+.3*ribs);
	meat+=vec3(.19,.035,.01)*pow(abs(cos(18.0*UV.x-TIME*2.3)),14.0);
	vec3 ivory=mix(vec3(.21,.047,.03),vec3(.97,.75,.46),UV.x)*(.47+lighting*.53);
	ALBEDO=mix(meat,ivory,COLOR.r);
}
