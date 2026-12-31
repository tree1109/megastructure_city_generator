shader_type spatial;
#include "res://shaders/world/surface_style.gdshaderinc"
#include "res://shaders/world/freight_paint.gdshaderinc"

void vertex() { FREIGHT_VERTEX }

void fragment() {
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	vec4 coat = freight_coat();
	ALBEDO = coat.rgb;
	ROUGHNESS = mix(roughness,.95,coat.a);
	METALLIC = metallic*(1.-coat.a);
	SPECULAR = .35;
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO = deck_dither(ALBEDO*pixels.pigment,pixels.pattern);
}
