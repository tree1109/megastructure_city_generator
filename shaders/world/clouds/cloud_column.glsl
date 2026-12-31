#[compute]
#version 450
// Seen from above: how deep each spot lies inside a low cloud and how high
// that cloud reaches. The march then needs one fetch per step.
layout(local_size_x=8,local_size_y=8) in;
#include "cloud_block.glslinc"
layout(set=0,binding=1) uniform sampler2D map_a; // Cover, form, street, open.
layout(set=0,binding=2) uniform sampler2D map_b; // Base, depth, middle, lens.
layout(rgba16f,set=0,binding=3) uniform restrict writeonly image2D target;
#define PHASE(i) b.phase[i].xy
#define OTHER(i) b.phase[i].zw
#define FADE b.state.x
#include "cloud_shape.gdshaderinc"

void main() {
	ivec2 at = ivec2(gl_GlobalInvocationID.xy);
	vec2 xz = b.column.xy+(vec2(at)+.5)*b.column.z;
	vec2 uv = (xz-b.map.xy)*b.map.z;
	vec4 m = textureLod(map_a,uv,0.);
	vec4 h = textureLod(map_b,uv,0.);
	float cover = clamp(m.x+b.map.w,0.,1.);
	float core = shape_core(shape_low(xz,m.yzw),cover);
	// Separate towers rise from the middle of their cloud. Layers stay level.
	float inside = clamp(core/max(.16,cover*.8),0.,1.);
	float tower = pow(inside,.72);
	// Neighbouring clouds reach different heights.
	float lot = shape_noise(xz/SHAPE_CELL[5]+PHASE(5));
	tower *= mix(.38,1.15,smoothstep(.25,.85,lot));
	// A cloud sea rolls. Its crests stand well above the troughs.
	float roll = shape_noise(xz/SHAPE_CELL[1]+PHASE(1)*1.+17.)*.6+shape_noise(xz/SHAPE_CELL[2]+PHASE(2)+5.)*.4;
	float rise = h.y*mix((.55+.25*sqrt(inside))*mix(.55,1.45,smoothstep(.2,.8,roll)),max(.12,tower),smoothstep(.3,.75,m.y));
	imageStore(target,at,vec4(core,rise,h.x,m.y));
}
