shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://shaders/viewer/view_distance.gdshaderinc"
#include "res://shaders/viewer/sky_access.gdshaderinc"

uniform float daylight = 1.;
uniform float lift_rim = 0.;
uniform float lift = 0.;
instance uniform float ready = 0.;
instance uniform float detail = 0.;
varying vec3 world_pos;
varying vec3 pigment;
varying float sky;

void vertex() {
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	pigment = pow(COLOR.rgb,vec3(2.2));
	sky = COLOR.a;
}

void fragment() {
	float radius = length(world_pos.xz-INV_VIEW_MATRIX[3].xz);
	float pixel = skyline_pixel(FRAGCOORD.xy);
	float share = skyline_share(radius,ready,detail,lift_rim);
	vec3 n = normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	// Keep distant silhouettes solid while they still contrast with the sky.
	// Only let the background through once the pigment has faded into air.
	if (pixel>=share*(1.-smoothstep(22900.,24100.,radius))) discard;
	if (dot(n,VERTEX)>0.) n = -n;
	n = mat3(INV_VIEW_MATRIX)*n;
	float sun = max(0.,n.y)*daylight*.96;
	float ambient = sky_irradiance(daylight,facing_sky(sky,n.y));
	vec3 irradiance = ambient*vec3(.68,.85,1.)+vec3(1.,.93,.78)*sun*sky;
	vec3 stone = pigment*irradiance*(.80+.16*abs(n.z));
	ALBEDO = distant_air(stone,daylight,length(VERTEX),lift);
}
