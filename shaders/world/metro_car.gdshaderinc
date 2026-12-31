// Cars and boards of the underground. A tunnel lets no light of the sky in,
// so the ambient part only comes back on bridges in the open air. Nor does the
// sun shine in, which has no shadows of its own a few hundred metres away.
#include "res://shaders/viewer/roof_light.gdshaderinc"
const float DARK = .012; // Like SKY_FLOOR of the walls around.
instance uniform float open_air = 0.;
uniform float roughness = .8;
uniform float metallic = 0.;
// Lamps in a car are only real ones up close. Further off than `fading` the
// inside glows instead, by `lamps`, and the windows of a distant car by `lit`.
uniform vec3 lit : source_color = vec3(0.);
uniform vec3 lamps : source_color = vec3(0.);
uniform vec2 fading = vec2(55.,80.);
instance uniform float dark = 0.; // Share of the lamps that is out.
varying vec3 paint;
varying flat float sky;
varying flat float power;

void vertex() {
	paint = mix(COLOR.rgb/12.92,pow((COLOR.rgb+.055)/1.055,vec3(2.4)),step(.04045,COLOR.rgb));
	// Trains in the distance share one mesh and say it one by one.
	sky = max(open_air,INSTANCE_CUSTOM.x);
	power = 1.-max(dark,INSTANCE_CUSTOM.y);
}

void fragment() {
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	ALBEDO = paint;
	ROUGHNESS = roughness;
	METALLIC = metallic;
	AO = mix(DARK,.8,sky);
	far_sun = smoothstep(0.,.1,sky);
	local_light = 1.;
	EMISSION = (lit+paint*lamps*smoothstep(fading.x,fading.y,length(VERTEX)))*power;
#ifdef GLASS
	ALPHA = .22;
#endif
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
