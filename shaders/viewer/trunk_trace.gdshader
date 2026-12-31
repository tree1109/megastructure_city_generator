shader_type spatial;
render_mode unshaded, fog_disabled, cull_back, depth_test_disabled, depth_draw_never;
// Carriageways and rails seen through the city above them.
uniform int axis;
uniform float limit = 1e7;
uniform float ceiling = 1e7;
uniform float opacity = .85;
const float WIDE = 31.; // Widest carriageway, five pixels across from any distance.
varying vec3 p;
varying vec3 tint;
varying float level;
varying float top;

void vertex(){
	float pixel = 2./(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y);
	VERTEX.x *= max(1.,pixel*5./WIDE);
	p = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	tint = pow(COLOR.rgb,vec3(2.2));
	level = INSTANCE_CUSTOM.a;
	top = NORMAL.y;
}

void fragment(){
	if (top<.9 || p[axis]>limit || level>ceiling) discard;
	ALBEDO = tint;
	ALPHA = opacity;
}
