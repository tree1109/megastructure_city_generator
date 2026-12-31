shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled;
uniform int axis;
uniform float limit;
uniform float bottom;
uniform float height;
varying vec3 pos;
varying vec3 tint;
varying vec3 normal_w;

void vertex(){
	pos = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	tint = COLOR.rgb;
	normal_w = normalize(MODEL_NORMAL_MATRIX*NORMAL);
}
void fragment(){
	if(pos[axis] > limit) discard;
	float up = clamp((pos.y-bottom)/height,0.,1.);
	float shade = .75+.24*dot(normal_w,normalize(vec3(-.45,.8,.4)));
	ALBEDO = tint*shade*(.56+.63*up);
}
