// Light under the storeys above for a surface with a finish of its own, as in
// deck_surface.gdshader. Without it the engine lights a part inside a core as
// if it stood in the open. Its material has to be a Bay.coat().
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/lod_ranges.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
#include "res://shaders/viewer/roof_light.gdshaderinc"

// Skylight and star left at a point in the world.
vec2 roofed(vec3 at, vec3 facing, float range_m) {
	vec3 probe = at+vec3(facing.x,0.,facing.z)*8.;
	float direct = roof_sun(probe);
	vec2 visibility = roof_visibility(probe);
	float star = roof_direct(visibility.x,direct,lod_fade(ROOF_FADE,range_m))*cloud_sun(cloud_shade(at)*daylight);
	return vec2(structure_access(visibility,direct,facing.y),star);
}
