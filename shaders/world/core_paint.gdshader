shader_type spatial;
// Plain painted steel inside a core, such as the car of the lift.
#include "res://shaders/viewer/roofed.gdshaderinc"
instance uniform vec3 ink : source_color = vec3(.5);

void fragment() {
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	vec3 facing = normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
	vec2 light = roofed((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,facing,length(VERTEX));
	local_light = 1.;
	far_sun = light.y;
	vec2 fill = skylight(light.x*wall_light(facing));
	ALBEDO = ink;
	ROUGHNESS = .73;
	AO = fill.x;
	IRRADIANCE = vec4(0.,0.,0.,fill.y);
	RADIANCE = vec4(0.,0.,0.,mirrored(light.x,ROUGHNESS));
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
