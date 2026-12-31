shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://shaders/viewer/ground_routes.gdshaderinc"
uniform vec2 plan_offset;
uniform float span;
uniform float bay;
varying vec3 p;

void vertex(){
	p = VERTEX;
}

void fragment(){
	vec2 edge = min(p.xz,span-p.xz);
	float d = min(edge.x,edge.y);
	vec2 uv = p.xz/bay;
	vec2 dist = abs(fract(uv+.5)-.5)/max(fwidth(uv),vec2(.0001));
	float line = 1.-smoothstep(.0,.85,min(dist.x,dist.y));
	float rim = 1.-smoothstep(.0,1.4,abs(d)/max(fwidth(d),.001));
	vec3 n = normalize(cross(dFdx(p),dFdy(p)));
	if(n.y<0.) n = -n;
	float shade = .42+.82*max(0.,dot(n,normalize(vec3(-.66,.72,-.4))));
	float slope = 1.-smoothstep(.72,.98,n.y);
	vec3 rock = mix(COLOR.rgb,vec3(.39,.41,.38),.48*slope);
	vec3 ground = rock * shade;
	vec2 road = roads_at(p.xz+plan_offset);
	ground = mix(ground,vec3(.87,.65,.32),asphalt(road.x,road.y,1.)*smoothstep(0.,6.,p.y));
	if(p.y<0.) ground = mix(ground, vec3(.07,.20,.29), .62);
	if(d<0.) ground *= .48;
	ALBEDO = ground + vec3(.044,.068,.064)*line + vec3(.22,.36,.34)*rim;
}
