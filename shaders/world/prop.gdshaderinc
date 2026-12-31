#include "res://shaders/world/surface_style.gdshaderinc"
uniform vec4 tint : source_color = vec4(1.);
uniform bool vertex_ink = false;
uniform bool linear_ink = false;
uniform float rough = 1.;
uniform float metal = 0.;
uniform float shine = .5;
uniform sampler2D skin : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
uniform bool textured = false;
uniform vec3 glow : source_color = vec3(0.);
uniform float glow_energy = 0.;
#ifdef SHEER
uniform bool covered = false; // Freight windows below the city decks.
#endif

void vertex() {
	if (vertex_ink && !linear_ink && !OUTPUT_IS_SRGB) {
		COLOR.rgb = mix(COLOR.rgb/12.92,pow((COLOR.rgb+.055)/1.055,vec3(2.4)),step(.04045,COLOR.rgb));
	}
}

void fragment() {
	SurfaceSample cell = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	vec4 paint = tint;
	if (vertex_ink) paint *= COLOR;
	if (textured) paint *= surface_texture(skin,UV,VERTEX,cell.shift);
	ALBEDO = deck_dither(paint.rgb*cell.pigment,cell.pattern);
	LIGHT_VERTEX = VERTEX+cell.shift;
	ROUGHNESS = rough;
	METALLIC = metal;
	SPECULAR = shine;
	EMISSION = glow*glow_energy;
#ifdef SHEER
	IRRADIANCE = vec4(0.,0.,0.,covered ? 1. : 0.);
	RADIANCE = vec4(0.,0.,0.,covered ? 1. : 0.);
	ALPHA = paint.a;
#endif
}
