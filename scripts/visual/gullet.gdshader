shader_type spatial;
render_mode cull_disabled;

uniform sampler2D field : repeat_enable, filter_linear_mipmap;
uniform vec4 base : source_color;
uniform bool tissue;
uniform bool teeth;
uniform float glow;

void fragment(){
	// Two bind-space projections. They stay registered even as the elbows fold.
	vec3 p=vec3(UV.x-.5,(1.-UV.y)/.35,UV2.x-.5);
	vec2 q=vec2(p.x+.71*p.z,p.y+.42*p.z);
	vec2 r=vec2(p.z-.53*p.x,p.y*1.16+p.x*.43);
	float mottling=texture(field,q*.95).r;
	float folds=texture(field,r*1.7+vec2(mottling*.04)).r;
	float fiber=texture(field,q*vec2(7.,1.3)+folds*.08).r;
	float pores=texture(field,r*17.).r;
	float veins=1.-smoothstep(.003,.031,abs(folds+.24*mottling-.63));
	float grain=clamp(.42+.27*pores+.48*fiber+.34*mottling,0.,1.25);
	vec3 pigment=base.rgb;
	if(tissue){
		float fat=smoothstep(.45,.73,.5*mottling+.35*fiber+.15*pores);
		float wound=smoothstep(.46,.64,folds*.56+mottling*.44);
		pigment=mix(pigment,vec3(.55,.31,.18),fat);
		pigment=mix(pigment,vec3(.225,.013,.011),wound);
		pigment=mix(pigment,vec3(.032,.009,.019),veins*.52);
		pigment*=.64+smoothstep(.31,.65,fiber)*.51;
		// Grime on extremities, clotted blood around the gums.
		float lip=1.-smoothstep(.94,1.41,length((p.xy-vec2(0.,2.05))/vec2(.19,.3)));
		pigment=mix(pigment,vec3(.23,.009,.018)*grain,lip*(1.-smoothstep(-.27,-.16,p.z))*.83);
		pigment*=.42+.58*smoothstep(.04,.35,p.y);
	}else if(teeth){
		pigment=mix(vec3(.19,.048,.012),pigment,smoothstep(.21,.61,fiber));
	}
	ALBEDO=pigment*grain;
	ROUGHNESS=tissue ? clamp(.21+.34*folds-.24*veins,.15,.61) : .24;
	NORMAL=normalize(NORMAL+vec3(fiber-.5,pores-.5,folds-.5)*(tissue ? .38 : .12));
	SPECULAR=.53;
	EMISSION=ALBEDO*glow;
}
