shader_type spatial;
render_mode cull_disabled, diffuse_lambert, specular_disabled;
#include "res://shaders/world/surface_style.gdshaderinc"
uniform float reach = 110.;
varying vec3 pigment;

void vertex() {
	vec3 root = (MODEL_MATRIX*vec4(0.,0.,0.,1.)).xyz;
	// Sink into the ground with distance instead of vanishing at a border.
	VERTEX *= 1.-smoothstep(reach*.55,reach,distance(root,CAMERA_POSITION_WORLD));
	float gust = sin(root.x*.21+root.z*.13+TIME*1.7)+.5*sin(root.x*.9+TIME*3.1);
	VERTEX.x += UV.y*UV.y*(.05+.06*gust);
	pigment = COLOR.rgb*mix(.55,1.12,UV.y);
}

void fragment() {
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	ALBEDO = pigment;
	NORMAL = normalize((VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz);
	ROUGHNESS = 1.;
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO = deck_dither(ALBEDO*pixels.pigment,pixels.pattern);
}
