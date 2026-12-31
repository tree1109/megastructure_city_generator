shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/viewer/roofed.gdshaderinc"
varying vec3 tint;
varying vec3 local;
void vertex() {
	tint = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb,vec3(2.2));
	local = VERTEX;
}
float patina(vec2 p) {
	vec3 a = fract(p.xyx*vec3(.1031,.103,.0973));
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}
void fragment() {
	vec3 n = normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	if (dot(n,VERTEX)>0.) n = -n;
	NORMAL = n;
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	vec2 p = local.xz+local.y*vec2(.2,1.);
	float fade = 1.-smoothstep(.035,.21,length(fwidth(p)));
	float grit = patina(floor(p*16.));
	float seams = 1.-smoothstep(.02,.14,abs(fract(local.y/3.)-.5));
	ALBEDO = tint*(1.+(grit-.5)*fade*.46-.06*seams);
	ROUGHNESS = .89;
	vec3 facing = normalize(mat3(INV_VIEW_MATRIX)*n);
	vec2 light = roofed((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,facing,length(VERTEX));
	local_light = 1.;
	far_sun = light.y;
	vec2 fill = skylight(light.x*wall_light(facing));
	AO = fill.x;
	IRRADIANCE = vec4(0.,0.,0.,fill.y);
	RADIANCE = vec4(0.,0.,0.,mirrored(light.x,ROUGHNESS));
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
