#[compute]
#version 450
// Tiling 3D noise for billows, computed once.
// R: rounded lumps, G: fine lumps, B: soft wisps.
layout(local_size_x=4,local_size_y=4,local_size_z=4) in;
layout(rgba8,set=0,binding=0) uniform restrict writeonly image3D target;

vec3 hash3(ivec3 p, int n) {
	uvec3 q = uvec3((p+n*4)%n)*uvec3(1597334673u,3812015801u,2798796415u);
	uint h = (q.x^q.y^q.z)*1597334673u;
	uvec3 r = h*uvec3(1597334673u,3812015801u,2798796415u);
	return vec3(r>>8)/16777215.;
}

float worley(vec3 p, int n) {
	p *= float(n);
	ivec3 c = ivec3(floor(p));
	float best = 9.;
	for (int k=-1; k<=1; k++) for (int j=-1; j<=1; j++) for (int i=-1; i<=1; i++) {
		ivec3 g = c+ivec3(i,j,k);
		vec3 d = vec3(g)+hash3(g,n)-p;
		best = min(best,dot(d,d));
	}
	return 1.-min(1.,sqrt(best));
}

float value(vec3 p, int n) {
	p *= float(n);
	ivec3 c = ivec3(floor(p));
	vec3 t = p-vec3(c);
	t = t*t*(3.-2.*t);
	float v[8];
	for (int i=0; i<8; i++) v[i] = hash3(c+ivec3(i&1,(i>>1)&1,i>>2),n).x;
	return mix(mix(mix(v[0],v[1],t.x),mix(v[2],v[3],t.x),t.y),mix(mix(v[4],v[5],t.x),mix(v[6],v[7],t.x),t.y),t.z);
}

void main() {
	vec3 p = (vec3(gl_GlobalInvocationID)+.5)/vec3(imageSize(target));
	float lumps = .60*worley(p,4)+.28*worley(p,8)+.12*worley(p,16);
	float fine = .60*worley(p,8)+.27*worley(p,16)+.13*worley(p,28);
	float wisps = .5*value(p,5)+.3*value(p,11)+.2*value(p,23);
	imageStore(target,ivec3(gl_GlobalInvocationID),vec4(clamp((lumps-.18)*1.6,0.,1.),clamp((fine-.18)*1.6,0.,1.),wisps,1.));
}
