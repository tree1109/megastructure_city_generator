// Vertical sunlight in the open air bounded by the surrounding decks.
// The coarse footprint only controls the scattering medium. Occlusion comes
// from the same 8 m surface atlas used to light buildings and vegetation.
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
uniform sampler2D city_heights : filter_linear, repeat_disable;
uniform vec2 city_origin;
uniform float shaft_energy = 0.;
uniform float dust_phase = 0.;

float shaft_air(vec3 p) {
	vec2 size = vec2(textureSize(city_heights,0));
	vec3 cap = textureLod(city_heights,(p.xz-city_origin)/(256.*size),0.).rgb;
	// A skyline page that hasn't loaded yet isn't a hole in a roof.
	// At the corner of a missing cell three neighbours can contribute .75.
	float loaded = smoothstep(.75,.98,cap.b);
	float ceiling = cap.r/max(.001,cap.g);
	return loaded*smoothstep(.025,.73,cap.g)*(1.-smoothstep(ceiling-48.,ceiling,p.y))*inside_ring(p.z);
}

// Compare first, then filter. Averaging the roof heights would invent a
// sloping surface across the light well. Resolve page seams before filtering.
float sunlight(vec3 p) {
	vec2 at = p.xz/8.-.5;
	ivec2 base = ivec2(floor(at));
	vec2 f = fract(at);
	vec4 h = vec4(texelFetch(roof_map,roof_texel(base),0).r,
		texelFetch(roof_map,roof_texel(base+ivec2(1,0)),0).r,
		texelFetch(roof_map,roof_texel(base+ivec2(0,1)),0).r,
		texelFetch(roof_map,roof_texel(base+ivec2(1)),0).r);
	vec4 light = smoothstep(vec4(0.),vec4(5.),vec4(p.y)-h);
	return smoothstep(.08,.92,mix(mix(light.x,light.y,f.x),mix(light.z,light.w,f.x),f.y));
}

float shaft_light(vec3 p) {
	float shade = cloud_shade(p);
	return shaft_energy*(1.-smoothstep(.08,.96,shade));
}
