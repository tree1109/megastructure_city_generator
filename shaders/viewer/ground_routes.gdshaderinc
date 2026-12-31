#include "res://shaders/viewer/flora_ground.gdshaderinc"
#include "res://shaders/viewer/trial_land.gdshaderinc"
#include "res://shaders/viewer/battlefield.gdshaderinc"
// Roads painted on the terrain itself. Distances are in plan metres.
vec2 edge_distance(vec2 point, vec4 line) {
	vec2 d = line.zw-line.xy;
	vec2 v = point-line.xy;
	float n = dot(d,d);
	if (n<1.) return vec2(1e5,0.);
	float t = clamp(dot(v,d)/n,0.,1.);
	return vec2(length(v-d*t),t*sqrt(n));
}

float asphalt(float dist, float lane, float aa) {
	float w = min(dist-12.,lane-5.);
	return 1.-smoothstep(-aa,aa,w);
}

float speck(vec2 p) {
	vec3 s = fract(p.xyx*vec3(.1031,.1030,.0973));
	s += dot(s,s.yzx+33.33);
	return fract((s.x+s.y)*s.z);
}

float patchiness(vec2 p) {
	vec2 q = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(speck(q),speck(q+vec2(1,0)),t.x),mix(speck(q+vec2(0,1)),speck(q+1.),t.x),t.y);
}

// Same noise on a lattice repeating every `period` cells. A whole number of
// periods per plan lets the pattern run on across plan borders.
float plan_patches(vec2 p, float period) {
	vec2 q = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(speck(mod(q,period)),speck(mod(q+vec2(1,0),period)),t.x),mix(speck(mod(q+vec2(0,1),period)),speck(mod(q+1.,period)),t.x),t.y);
}

// Both sides of the streaming boundary converge on the same distant surface.
float work_pad(vec2 p, float industrial) {
	vec2 edge = abs(mod(p,256.)-148.);
	return industrial*(1.-smoothstep(86.,105.,max(edge.x,edge.y)));
}

vec3 distant_soil(vec2 p, vec2 d, float radius, float light_sum, float industrial, Flora flora) {
	float grass = plan_patches(p/128.,32.)*.55+plan_patches(p/32.,128.)*.3+plan_patches(p/8.,512.)*.15;
	// Average of the near layers: growth, with bare soil showing through.
	float bare = clamp(.35+flora.barren,0.,1.);
	vec3 soil = 1.15*mix(mix(flora.low,flora.bare*.45,bare),mix(flora.high,flora.bare,bare),grass);
	soil = mix(soil,vec3(.105,.114,.109)*(.68+grass*.54),work_pad(p,industrial));
	float shoulder = 1.-smoothstep(0.,6.,min(d.x-12.,d.y-5.));
	soil = mix(soil,vec3(.13,.104,.078),shoulder);
	float road = asphalt(d.x,d.y,max(.8,radius*.00085));
	return mix(soil,vec3(.049,.057,.061),road)*light_sum;
}

// Wet sand along the waterline, for the near ground and the pages alike.
float shore_tone(float height) {
	return mix(.80,1.,smoothstep(0.,2.5,height));
}

float service_distance(vec2 p, vec4 runs) {
	vec2 along = max(runs.xz-p,p-runs.yw);
	vec2 normal = abs(p.yx-64.);
	vec2 d = max(along,normal);
	return min(d.x,d.y);
}

#ifndef LIVE_ROADS
uniform vec4 service_grid[256];
uniform float works_grid[256];
uniform vec4 routes[64];
uniform int trunk_count;
uniform int link_count;

vec2 roads_at(vec2 p) {
	vec2 result = vec2(1e5);
	for(int i=0; i<trunk_count; i++) result.x = min(result.x,edge_distance(p,routes[i]).x);
	for(int i=0; i<link_count; i++) result.y = min(result.y,edge_distance(p,routes[i+trunk_count]).x);
	ivec2 cell = ivec2(floor(p/256.));
	if (all(greaterThanEqual(cell,ivec2(0))) && all(lessThan(cell,ivec2(16)))) {
		result.y = min(result.y,service_distance(mod(p,256.),service_grid[cell.y*16+cell.x])-3.);
	}
	return result;
}
#endif
