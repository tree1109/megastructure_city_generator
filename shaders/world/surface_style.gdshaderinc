// Only world materials opt in. A camera filter would also change people and clothes.
#include "res://shaders/viewer/surface_pixels.gdshaderinc"
global uniform vec2 world_surface_style; // Cells per metre, Bayer strength.

struct SurfaceSample {
	vec3 shift; // View-space offset for the lighting receiver and texture lookup.
	float pigment;
	vec2 pattern;
};

SurfaceSample surface_sample(vec3 p, vec3 n, mat3 to_view) {
	vec3 a = abs(n);
	vec2 q = a.y>max(a.x,a.z) ? p.xz : vec2(a.x>a.z ? p.z : p.x,p.y);
	vec2 width = fwidth(q);
	float span = max(width.x,width.y);
	float rate = world_surface_style.x;
	float strength = world_surface_style.y*(1.-smoothstep(.4,1.,span*32.));
	SurfaceSample s = SurfaceSample(vec3(0.),1.,vec2(0.));
	if (strength>0.) s.pattern = vec2(bayer_threshold(q),strength);
	if (rate>0. && span*rate<1.) {
		s.shift = to_view*(pixel_point(p,n,rate,span)-p);
		// A little pigment variation gives even solid-colour meshes a readable grid.
		vec3 h = fract(floor(q*rate).xyx*vec3(.1031,.103,.0973));
		h += dot(h,h.yzx+33.33);
		float tone = fract((h.x+h.y)*h.z);
		s.pigment += (floor(tone*5.)-2.)*.045*(1.-smoothstep(.35,1.,span*rate));
	}
	return s;
}

// Use the part's axes in metres, so the pattern moves with each car or wheel.
// The view-space origin also works for individual MultiMesh instances.
SurfaceSample part_sample(vec3 vertex, vec3 normal, mat4 model, mat4 view) {
	mat3 axes = mat3(view)*mat3(normalize(model[0].xyz),normalize(model[1].xyz),normalize(model[2].xyz));
	vec3 p = (vertex-(view*model[3]).xyz)*axes;
	return surface_sample(p,normal*axes,axes);
}

// Move across the same tangent plane in UV space. Keep the continuous
// derivatives for mip selection, including at the edges of the cells.
vec4 surface_texture(sampler2D skin_map, vec2 uv, vec3 vertex, vec3 shift) {
	vec3 dx = dFdx(vertex);
	vec3 dy = dFdy(vertex);
	vec3 cross_xy = cross(dx,dy);
	float area = max(dot(cross_xy,cross_xy),1e-20);
	vec2 offset = vec2(dot(cross(shift,dy),cross_xy),dot(cross(dx,shift),cross_xy))/area;
	vec2 u = dFdx(uv);
	vec2 v = dFdy(uv);
	return textureGrad(skin_map,uv+u*offset.x+v*offset.y,u,v);
}
