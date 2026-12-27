shader_type spatial;
render_mode cull_disabled;
// Tools start the job new and finish it filthy.
global uniform float takeover;
uniform vec4 tint : source_color;
uniform float metal;
uniform float paint;
varying vec3 p;
float hash(vec2 p2){return fract(sin(dot(p2, vec2(13.14,78.233)))*4375.5453);}
void vertex(){p=VERTEX;}
void fragment(){
	vec2 q=(p.xz+p.y*vec2(.57,.91))*595.;
	float grit=hash(floor(q*.89));
	float stain=sin(q.x*.32+.5*sin(q.y*.33))+cos(q.y*.13+sin(q.x*.16))+.82*grit;
	float scratch=step(mix(.985,.93,smoothstep(0.,.6,takeover)),hash(floor(vec2(q.x*1.4+q.y*.3,q.y*.063))));
	float chip=step(mix(2.9,1.75,smoothstep(0.,.8,takeover)),stain+.8*scratch);
	vec3 col=mix(tint.rgb,vec3(.36,.29,.21),paint*chip);
	col*=.82+.19*grit+.085*stain;
	col=mix(col,vec3(.10,.036,.015),metal*smoothstep(.98,1.9,-stain)*mix(.1,.85,takeover));
	col+=vec3(.24)*scratch*metal;
	// Dried blood, first in spots and then in sheets.
	float gore=sin(p.x*61.+2.*sin(p.z*47.))+cos(p.z*39.+1.7*sin(p.y*71.+p.x*33.))+.35*grit;
	float worse=smoothstep(.4,1.,takeover);
	col=mix(col,vec3(.17,.012,.016)*(.7+.5*grit),smoothstep(2.1-1.5*worse,2.4-1.5*worse,gore)*step(.01,worse)*.85);
	ALBEDO=col;
	METALLIC=metal*.5;
	ROUGHNESS=.72-.38*metal+.19*grit;
	EMISSION=col*(.17+.17*metal);
}
