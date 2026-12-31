shader_type spatial;
render_mode blend_add, unshaded, fog_disabled, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://shaders/world/shaft_field.gdshaderinc"
varying flat float intensity;

void vertex() {
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	float seed = INSTANCE_CUSTOM.w;
	float a = seed*6.2831853;
	vec3 sway = vec3(sin(dust_phase*3.+a),cos(dust_phase*5.+2.*a),cos(dust_phase*4.+a));
	vec3 drift = (.25+.42*seed)*sway+.19*sin(dust_phase*7.+INSTANCE_CUSTOM.xyz*11.);
	// A world-aligned, wrapped 32 m cube. Fade before a mote can wrap.
	vec3 delta = mod(INSTANCE_CUSTOM.xyz*32.+drift-eye+16.,32.)-16.;
	float d = length(delta);
	vec3 p = eye+delta;
	float energy = smoothstep(.5,2.,d)*(1.-smoothstep(8.,15.5,d))*shaft_air(p);
	if (energy>0.) energy *= sunlight(p);
	if (energy>0.) energy *= shaft_light(p);
	intensity = energy*(.24+.76*seed)*(.8+.2*sway.y);
	vec4 center = VIEW_MATRIX*vec4(p,1.);
	float side = min(.043,d*.0045)*(.48+.74*seed);
	center.xy += VERTEX.xy*side;
	POSITION = energy>0. ? PROJECTION_MATRIX*center : vec4(2.,2.,2.,1.);
}

void fragment() {
	float r = length(UV*2.-1.);
	ALBEDO = vec3(1.,.86,.61);
	ALPHA = intensity*.55*(1.-smoothstep(.04,1.,r));
}
