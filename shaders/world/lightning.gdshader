shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, fog_disabled;
uniform float width = 1.;
uniform vec2 ring_edge = vec2(-1000000.,1000000.);
varying float world_z;

void vertex() {
	VERTEX += CUSTOM0.xyz*width;
	world_z = (MODEL_MATRIX*vec4(VERTEX,1.)).z;
}

void fragment() {
	if (world_z<ring_edge.x || world_z>ring_edge.y) discard;
	ALBEDO = vec3(1.7,1.95,2.5);
}
