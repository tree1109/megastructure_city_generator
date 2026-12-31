shader_type spatial;
// The freight line below a city. The same paint, in the light that the storeys
// above leave over, as in deck_surface.gdshader.
#include "res://shaders/world/freight_paint.gdshaderinc"
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/city_lod.gdshaderinc"
#include "res://shaders/viewer/lod_ranges.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
#include "res://shaders/viewer/roof_light.gdshaderinc"
varying vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	FREIGHT_VERTEX
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX*NORMAL);
}

void fragment() {
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	vec4 coat = freight_coat();
	float range_m = length(VERTEX);
	float shade = cloud_shade(world_pos)*daylight;
	float blend = lod_fade(LIT_FADE,range_m);
	local_light = 1.-blend;
	ALBEDO = coat.rgb*local_light;
	ROUGHNESS = mix(roughness,.95,coat.a);
	METALLIC = metallic*(1.-coat.a);
	vec3 probe = world_pos+vec3(world_normal.x,0.,world_normal.z)*8.;
	float direct = roof_sun(probe);
	vec2 visibility = roof_visibility(probe);
	float open = visibility.x;
	far_sun = roof_direct(open,direct,lod_fade(ROOF_FADE,range_m))*cloud_sun(shade);
	float access = structure_access(visibility,direct,world_normal.y);
	vec2 fill = skylight(access*wall_light(world_normal));
	AO = fill.x;
	IRRADIANCE = vec4(0.,0.,0.,fill.y);
	RADIANCE = vec4(0.,0.,0.,mirrored(access,ROUGHNESS));
	float sky = sky_irradiance(daylight,access);
	float sun = max(world_normal.y,0.)*daylight*1.1*cloud_sun(shade)*direct;
	EMISSION = city_fill(coat.rgb,sky,sun)*blend*cloud_fill(shade*open);
	SPECULAR = .35*local_light;
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
