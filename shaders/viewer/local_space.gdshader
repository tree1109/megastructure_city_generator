shader_type spatial;
render_mode unshaded, fog_disabled;
varying vec3 tint;
varying vec3 normal_world;
uniform float focus_limit = 1e7;
varying float elevation;

void vertex() {
	elevation = (MODEL_MATRIX * vec4(VERTEX,1.)).y;
	tint = COLOR.rgb;
	normal_world = normalize(MODEL_NORMAL_MATRIX * NORMAL);
}

void fragment() {
	if (elevation > focus_limit) discard;
	vec2 border = min(UV, 1.0-UV) / max(fwidth(UV), vec2(.0001));
	float edge = smoothstep(.0, .85, min(border.x, border.y));
	float light = dot(abs(normal_world), vec3(.55, 1., .78));
	ALBEDO = tint * light * mix(.81, 1., edge);
}
