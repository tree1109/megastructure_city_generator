shader_type spatial;
// Night lights of a works that still runs, kept a few pixels wide at any
// distance. Kind 0 is a warm work lamp, 1 a slow red beacon.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
uniform float daylight : hint_range(0.,1.) = 1.;
uniform float lift : hint_range(0.,1.) = 0.;
varying flat vec2 lamp;
varying flat float gain;

void vertex() {
	lamp = INSTANCE_CUSTOM.xy;
	vec4 seen = VIEW_MATRIX*vec4(MODEL_MATRIX[3].xyz,1.);
	float range_m = length(seen.xyz);
	float size = max(lamp.x>.5 ? 9. : 7.,range_m*.011);
	// Stand in front of the fitting that carries the lamp.
	seen.xyz *= 1.-min(6./range_m,.5);
	seen.xy += VERTEX.xy*size;
	float pulse = lamp.x>.5 ? smoothstep(.55,1.,.5+.5*sin(TIME*1.7+lamp.y*6.283)) : 1.;
	gain = pulse*smoothstep(.35,.05,daylight)*smoothstep(26000.,9000.,range_m)*(1.-lift);
	POSITION = PROJECTION_MATRIX*seen;
}

void fragment() {
	float r = length(UV*2.-1.);
	float glow = pow(max(1.-r,0.),2.)+smoothstep(.28,.1,r);
	ALBEDO = (lamp.x>.5 ? vec3(1.,.13,.07) : vec3(1.,.72,.38))*glow*gain*.9;
}
