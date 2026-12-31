shader_type spatial;
render_mode blend_add, unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://shaders/world/shaft_field.gdshaderinc"
uniform sampler2D depth_map : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D grain : filter_linear, repeat_enable;
uniform float reach;
uniform vec2 limits;

void vertex() {
	POSITION = vec4(VERTEX.xy,1.,1.);
}

void fragment() {
	float depth = textureLod(depth_map,SCREEN_UV,0.).r;
	vec4 view = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,max(depth,.000001),1.);
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 ray = normalize(mat3(INV_VIEW_MATRIX)*view.xyz);
	float end = depth<=0. ? reach : min(reach,length(view.xyz)/view.w);
	// Clip to the interval in which light and the city can overlap.
	float start = 0.;
	if (abs(ray.y)>.00001) {
		vec2 t = (limits-eye.y)/ray.y;
		start = max(start,min(t.x,t.y));
		end = min(end,max(t.x,t.y));
	} else if (eye.y<limits.x || eye.y>limits.y) discard;
	if (end<=start) discard;
	// Stratify along each ray. Stable per-pixel offsets avoid moving bands
	// as the camera crosses a narrow slot or stops inside a lit column.
	float jitter = fract(52.982*fract(dot(floor(FRAGCOORD.xy),vec2(.06711,.00584))));
	// Along the star axis a column changes much more slowly than across it.
	float rate = mix(.075,.032,ray.y*ray.y);
	int steps = clamp(int(ceil((end-start)*rate)),4,48);
	float stride = (end-start)/float(steps);
	float weight = 0.;
	float center = 0.;
	vec2 drift = vec2(cos(dust_phase),sin(dust_phase))*3.;
	for (int i=0; i<steps; i++) {
		float t = start+(float(i)+jitter)*stride;
		vec3 p = eye+ray*t;
		float lit = sunlight(p);
		if (lit<=0.) continue;
		float air = shaft_air(p);
		if (air<=0.) continue;
		// Both periods divide a whole 4096 m plan so shifts have no seam.
		vec2 q = (p.xz+drift)/4096.;
		float streak = .64*textureLod(grain,q,0.).r+.36*textureLod(grain,q*4.,0.).r;
		float density = .27+1.55*streak*streak;
		float w = lit*air*density*(1.-smoothstep(.50*reach,reach,t));
		weight += w;
		center += t*w;
	}
	if (weight<=0.) discard;
	vec3 mid = eye+ray*(center/weight);
	// Open plazas have clear air. A confined slot traps more dust, and
	// particles scatter most strongly towards an eye looking up the shaft.
	float confined = 1.-smoothstep(.22,1.,roof_open(mid));
	float scatter = mix(.004,.023,confined);
	float facing = max(0.,ray.y);
	ALBEDO = vec3(1.,.94,.835)*(1.+.9*pow(facing,4.)+3.6*pow(facing,16.));
	ALPHA = shaft_light(mid)*scatter*(1.-exp(-weight*stride*.009));
}
