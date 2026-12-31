shader_type spatial;
// Street lamps on the trunk line, see boulevard_lights.gd. Kind 0 is a lamp
// head of a street up close, 1 stands for it from afar, 2 is a column.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://shaders/viewer/lod_ranges.gdshaderinc"
uniform float daylight : hint_range(0.,1.) = 1.;
uniform float lift : hint_range(0.,1.) = 0.;
varying flat vec2 lamp; // Column, brightness.

void vertex() {
	vec3 at = MODEL_MATRIX[3].xyz;
	float kind = INSTANCE_CUSTOM.x;
	vec4 seen = VIEW_MATRIX*vec4(at,1.);
	float range_m = length(seen.xyz);
	vec3 away = abs(at-CAMERA_POSITION_WORLD);
	// The points of the skyline take over where the posts fade out.
	float far = max(lod_fade(CLOSE_FADE,length(away.xz)),lod_fade(CLOSE_DROP,away.y));
	float shown = kind<.5 ? 1.-far : (kind<1.5 ? far : 1.);
	float column = step(1.5,kind);
	float size = max(mix(2.6,8.,column),range_m*mix(.0055,.008,column));
	seen.xyz *= 1.-min(mix(.4,4.,column)/range_m,.5);
	seen.xy += VERTEX.xy*size;
	float night = smoothstep(.35,.05,daylight);
	lamp = vec2(column,shown*night*smoothstep(26000.,7000.,range_m)*(1.-lift));
	POSITION = PROJECTION_MATRIX*seen;
	if (lamp.y<=.002) POSITION = vec4(2.,2.,2.,1.);
}

void fragment() {
	float r = length(UV*2.-1.);
	float glow = .55*pow(max(1.-r,0.),2.5)+smoothstep(.24,.08,r);
	ALBEDO = mix(vec3(1.,.67,.33),vec3(.95,.86,.7),lamp.x)*glow*lamp.y;
}
