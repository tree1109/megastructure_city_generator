shader_type spatial;
render_mode unshaded, fog_disabled, cull_disabled, depth_draw_never;
uniform int axis;
uniform float limit;
uniform float opacity = .085;
varying vec3 p;
varying vec3 tint;
varying float top;
void vertex(){
	// Collapse the district annotation to the real floor below the links.
	top = NORMAL.y;
	p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	p.y -= INSTANCE_CUSTOM.a;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(p,1.);
	tint = COLOR.rgb;
}
void fragment(){
	if (top<.99 || p[axis]>limit) discard;
	ALBEDO = tint;
	ALPHA = opacity;
}
