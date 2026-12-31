#[compute]
#version 450
// Builds the half resolution picture from the few pixels marched this frame and
// the history. History follows the cloud, not the scene, and gives way where it
// left the range of the new neighbourhood.
layout(local_size_x=8,local_size_y=8) in;
#include "cloud_block.glslinc"
layout(set=0,binding=1) uniform sampler2D fresh;
layout(set=0,binding=2) uniform sampler2D fresh_range;
layout(set=0,binding=3) uniform sampler2D history;
layout(rgba16f,set=0,binding=4) uniform restrict writeonly image2D target;
layout(rgba16f,set=0,binding=5) uniform restrict writeonly image2D shown;
layout(set=0,binding=6) uniform sampler2D depth_map;
layout(rg32f,set=0,binding=7) uniform restrict writeonly image2D range;

// Farthest of the four covered pixels, as in the march.
float scene_at(ivec2 at, vec2 uv) {
	ivec2 last = ivec2(b.size.zw)-1;
	float depth = 1.;
	for (int i=0; i<4; i++) depth = min(depth,texelFetch(depth_map,min(at*2+ivec2(i&1,i>>1),last),0).r);
	return depth>0. ? b.lens.z*b.lens.w/(depth*(b.lens.w-b.lens.z)+b.lens.z)*length(vec3((uv*2.-1.)*b.lens.xy,1.)) : 1e6;
}

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = ivec2(b.size.xy);
	if (any(greaterThanEqual(at,size))) return;
	ivec2 turn = turn_now();
	ivec2 cell = at/2;
	ivec2 cells = (size+1)/2;
	vec2 uv = (vec2(at)+.5)/vec2(size);
	float scene = scene_at(at,uv);
	vec4 mean = vec4(0.);
	vec4 power = vec4(0.);
	float far = 0.;
	float total = 0.;
	for (int j=-1; j<=1; j++) for (int i=-1; i<=1; i++) {
		ivec2 q = clamp(cell+ivec2(i,j),ivec2(0),cells-1);
		vec2 away = vec2(min(q*2+turn,size-1)-at);
		vec2 r = texelFetch(fresh_range,q,0).xy;
		// Prefer samples with the same scene behind them.
		float gap = abs(min(r.y,30000.)-min(scene,30000.))/max(20.,min(scene,30000.)*.05);
		float w = exp(-dot(away,away)*.28)/(1.+gap*gap*40.)+1e-5;
		vec4 v = texelFetch(fresh,q,0);
		mean += v*w;
		power += v*v*w;
		far += r.x*w;
		total += w;
	}
	mean /= total;
	far /= total;
	vec4 sway = sqrt(max(vec4(0.),power/total-mean*mean));
	vec4 result = mean;
	vec3 old = (b.before*vec4(b.eye.xyz+ray_at(uv)*far,1.)).xyz;
	vec2 was = old.z<0. ? vec2(old.x,-old.y)/(-old.z*b.lens.xy)*.5+.5 : vec2(-1.);
	if (b.light.w>0. && all(greaterThan(was,vec2(0.))) && all(lessThan(was,vec2(1.)))) {
		vec4 past = textureLod(history,was,0.);
		past = clamp(past,mean-2.2*sway-.006,mean+2.2*sway+.006);
		// A pixel marched itself counts most, the others hold what they have.
		bool own = at==min(cell*2+turn,size-1);
		vec4 now = own ? mix(texelFetch(fresh,cell,0),mean,.45) : mean;
		result = mix(past,now,own ? 1.-pow(b.light.w,3.) : 1.-pow(b.light.w,.4));
	}
	if (any(isnan(result)) || any(isinf(result))) result = vec4(0.);
	imageStore(target,at,result);
	imageStore(shown,at,result);
	imageStore(range,at,vec4(far,scene,0.,0.));
}
