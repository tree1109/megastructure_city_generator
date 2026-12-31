shader_type spatial;
render_mode unshaded, fog_disabled;
uniform bool cut;
uniform int axis;
uniform float offset_m;
varying vec3 tint;
varying float start;

void vertex(){
	tint = COLOR.rgb;
	start = axis==0 ? INSTANCE_CUSTOM.g : INSTANCE_CUSTOM.b;
	vec3 p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	if (cut && p[axis]>offset_m) {
		p[axis] = offset_m;
		VERTEX = (inverse(MODEL_MATRIX)*vec4(p,1.)).xyz;
	}
}

void fragment(){
	if(cut && start>=offset_m) discard;
	vec2 edge = min(UV,1.-UV)/max(fwidth(UV),vec2(.0001));
	ALBEDO = tint;
	ALPHA = .82-.60*smoothstep(.2,1.25,min(edge.x,edge.y));
}
