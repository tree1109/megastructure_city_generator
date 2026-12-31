shader_type spatial;
render_mode unshaded, fog_disabled, depth_draw_never;
// Draw just the portion omitted by the opaque pass. Keep silhouettes readable
// outside the selected bay without writing depth over the streets beneath.
uniform float focus_limit;
uniform vec3 focus;
varying vec3 p;
varying vec3 tint;
varying float focus_y;
void vertex() {
	p = (MODEL_MATRIX * vec4(VERTEX, 1.)).xyz;
	focus_y = INSTANCE_CUSTOM.r < 0. ? INSTANCE_CUSTOM.a : p.y;
	tint = COLOR.rgb;
}
void fragment() {
	if (focus_y <= focus_limit) discard;
	vec3 ray = INV_VIEW_MATRIX[2].xyz;
	vec2 at = p.xz - ray.xz * (p.y - focus.y) / max(ray.y, .001);
	float outside = smoothstep(175., 660., length(at - focus.xz));
	vec2 edge = min(UV, 1. - UV) / max(fwidth(UV), vec2(.0001));
	float rim = 1. - smoothstep(.1, 1., min(edge.x, edge.y));
	ALBEDO = mix(tint, vec3(.27, .57, .75), .55);
	ALPHA = mix(.012, .072, outside) + rim * mix(.034, .09, outside);
}
