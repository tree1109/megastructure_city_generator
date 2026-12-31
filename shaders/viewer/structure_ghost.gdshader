shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never;
uniform int axis;
uniform float limit;
varying vec3 p;
varying vec3 tint;
varying float top;
varying float kind;

void vertex(){
	p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	top = NORMAL.y;
	kind = INSTANCE_CUSTOM.r;
	tint = COLOR.rgb;
}

void fragment(){
	if (p[axis]>limit || (kind<1.5 && top<.99)) discard;
	vec2 border = min(UV,1.-UV)/max(fwidth(UV),vec2(.0001));
	float edge = 1.-smoothstep(.0,.95,min(border.x,border.y));
	ALBEDO = tint+vec3(.12,.18,.21);
	ALPHA = .13+.17*edge;
}
