shader_type spatial;
// Steam over the vents of a works that still runs. Each instance is one puff
// that rises, drifts and thins out, then starts again at the mouth.
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
#include "res://shaders/viewer/view_distance.gdshaderinc"
uniform float daylight : hint_range(0.,1.) = 1.;
uniform float lift : hint_range(0.,1.) = 0.;
uniform vec2 drift = vec2(.8,.6);
varying float age;
varying flat float own;
varying float range_m;

float hash2(vec2 p) {
	vec3 a = fract(vec3(p.xyx)*.1031);
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}

float grain(vec2 p) {
	vec2 a = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(hash2(a),hash2(a+vec2(1,0)),t.x),mix(hash2(a+vec2(0,1)),hash2(a+1.),t.x),t.y);
}

void vertex() {
	own = INSTANCE_CUSTOM.y;
	age = fract(INSTANCE_CUSTOM.x+TIME*.021);
	float mouth = INSTANCE_CUSTOM.z;
	float reach = mouth*9.;
	vec3 at = MODEL_MATRIX[3].xyz;
	at.y += reach*(1.1*age+.35*sqrt(age));
	at.xz += drift*reach*pow(age,1.4)+(vec2(own,fract(own*7.3))-.5)*mouth*(1.+3.*age);
	vec2 corner = VERTEX.xy*mouth*(2.2+7.*age);
	vec3 world = at+INV_VIEW_MATRIX[0].xyz*corner.x+INV_VIEW_MATRIX[1].xyz*corner.y;
	vec4 seen = VIEW_MATRIX*vec4(world,1.);
	range_m = length(seen.xyz);
	POSITION = PROJECTION_MATRIX*seen;
}

void fragment() {
	vec2 p = UV*2.-1.;
	float cloud = grain(UV*3.+own*37.+age*2.)*.6+grain(UV*7.+own*19.-age*3.)*.4;
	float body = smoothstep(1.,.25,length(p)+.55*(1.-cloud));
	float sky = .05+.80*sqrt(daylight);
	vec3 ink = vec3(.86,.90,.93)*sky*(.72+.28*smoothstep(.8,-.8,p.y));
	ALBEDO = distant_air(ink,daylight,range_m,lift);
	ALPHA = body*smoothstep(0.,.05,age)*pow(1.-age,1.5)*.62*(1.-lift)*(1.-smoothstep(8100.,10400.,range_m));
}
