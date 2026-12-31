#include "res://shaders/viewer/sky_access.gdshaderinc"

// Highest surface in every 8 m column. The star stays at the zenith, so one
// height decides whether a distant point receives direct light.
uniform sampler2DArray roof_map : filter_linear, repeat_disable;
uniform ivec2 roof_base = ivec2(0);

ivec3 roof_texel(ivec2 cell) {
	cell = (cell+roof_base*512)&ivec2(4095);
	return ivec3(cell&ivec2(511),(cell.y>>9)*8+(cell.x>>9));
}

// Quadratic B-spline over nine columns. Texels are resolved one by one,
// so the penumbra stays continuous across plan borders.
float roof_sun(vec3 p) {
	vec2 at = p.xz/8.;
	vec2 cell = floor(at);
	vec2 f = at-cell;
	vec2 weight[3] = {.5*(1.-f)*(1.-f),.5+f*(1.-f),.5*f*f};
	float lit = 0.;
	for (int y=0; y<3; y++) for (int x=0; x<3; x++) {
		float h = texelFetch(roof_map,roof_texel(ivec2(cell)+ivec2(x-1,y-1)),0).r;
		lit += weight[x].x*weight[y].y*(1.-smoothstep(3.,8.,h-p.y));
	}
	return smoothstep(.12,.88,lit);
}

// Sample visibility, never height: mixing empty sky with a tall roof before
// attenuation makes a sharp step at every column. Two broad, world-anchored
// B-splines soften side light without widening the direct sun above.
vec2 roof_scatter(vec3 p, int stride) {
	// Keep sample centres on real 8 m texels. Both strides divide a 512-cell
	// page, so shifting the origin or crossing a page keeps the same lattice.
	vec2 at = (p.xz/8.-.5)/float(stride);
	ivec2 cell = ivec2(floor(at));
	vec2 f = fract(at);
	vec2 weight[3] = {.5*(1.-f)*(1.-f),.5+f*(1.-f),.5*f*f};
	vec2 light = vec2(0.);
	for (int y=0; y<3; y++) for (int x=0; x<3; x++) {
		ivec2 probe = (cell+ivec2(x-1,y-1))*stride+ivec2(stride/2);
		float h = texelFetch(roof_map,roof_texel(probe),0).r;
		float depth = h-p.y;
		float sky = exp(-max(0.,depth-4.)/185.);
		// A probe just below a solid roof is close to its *sunlit top*.
		// Limit side light there, but keep taps in actual openings bright.
		float side = min(sky,1.-.74*smoothstep(4.,40.,depth));
		light += weight[x].x*weight[y].y*vec2(sky,side);
	}
	return light;
}

vec2 roof_visibility(vec3 p) {
	return .5*(roof_scatter(p,8)+roof_scatter(p,16));
}

float roof_open(vec3 p) {
	return roof_visibility(p).x;
}

float structure_access(vec2 visibility, float direct, float normal_y) {
	float open = mix(visibility.y,visibility.x,smoothstep(0.,.85,normal_y));
	return facing_sky(sky_access(open,direct),normal_y);
}
