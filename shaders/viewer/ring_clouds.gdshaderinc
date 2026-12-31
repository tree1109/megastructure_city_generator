// Same world-space low cloud field for the sky, volume pass and soft shadows.
#define MAX_STORMS 24
uniform vec2 anvil_wind = vec2(1.,0.);
uniform float cloud_shadow_gain : hint_range(0.,1.) = 1.;
uniform vec2 frame_offset = vec2(0.);
// Wrapped lattice offsets of each cloud pattern, set by CloudView.
uniform vec2 deck_phase[8];
// Neighbouring cloud period, blended in near the change. Share 0 to .5.
uniform vec2 deck_other[8];
uniform float deck_fade = 0.;
// Weather map around the observer. A: cover, form, street, open sea cells.
// B: base, depth, middle and high cover.
uniform sampler2D cloud_map_a : filter_linear, repeat_disable, hint_default_black;
uniform sampler2D cloud_map_b : filter_linear, repeat_disable, hint_default_black;
uniform vec3 cloud_frame = vec3(0.,0.,.00001); // Local origin, one over span.
uniform float cover_extra = 0.; // Added by previews that ask for more cloud.
uniform vec3 solar = vec3(0.,1.,0.);
uniform float daylight : hint_range(0.,1.) = 1.;
uniform int storm_count = 0;
uniform vec4 storm_disc[MAX_STORMS]; // Local x, z, radius, strength.
uniform vec4 storm_body[MAX_STORMS]; // Base, top, rain, texture phase.
// Local Z of the two side walls. No cloud, rain, fog or shade lies beyond.
uniform vec2 ring_edge = vec2(-1000000.,1000000.);
const float RIM_FADE = 24.; // Match StormField.RIM_FADE.

float inside_ring(float z) {
	return smoothstep(0.,RIM_FADE,min(z-ring_edge.x,ring_edge.y-z));
}

float cloud_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float cloud_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	vec4 v = vec4(cloud_hash(cell),cloud_hash(cell+vec2(1,0)),cloud_hash(cell+vec2(0,1)),cloud_hash(cell+1.));
	return mix(mix(v.x,v.y,t.x),mix(v.z,v.w,t.x),t.y);
}

float field(vec2 p) {
	return .55*cloud_noise(p)+.29*cloud_noise(p*2.13+8.)+.16*cloud_noise(p*4.31-1.);
}

// The lattice repeats after 1024 cells, so an origin shift or the X seam
// changes only the wrapped phase.
float tile_noise(vec2 p) {
	ivec2 cell = ivec2(floor(p));
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	vec2 a = vec2(cell&ivec2(1023));
	vec2 b = vec2((cell+1)&ivec2(1023));
	vec4 v = vec4(cloud_hash(a),cloud_hash(vec2(b.x,a.y)),cloud_hash(vec2(a.x,b.y)),cloud_hash(b));
	return mix(mix(v.x,v.y,t.x),mix(v.z,v.w,t.x),t.y);
}

#define PHASE(i) deck_phase[i]
#define OTHER(i) deck_other[i]
#define FADE deck_fade
#include "res://shaders/world/clouds/cloud_shape.gdshaderinc"

// Storm mass above a point, matching StormField.State.cloud_at().
float storm_shade(vec3 p) {
	float m = 0.;
	for (int i=0; i<storm_count; i++) {
		vec4 s = storm_disc[i];
		vec2 q = (p.xz-s.xy)/s.z;
		if (dot(q,q)>30. || p.y>=storm_body[i].y) continue;
		float head = s.w*(1.-smoothstep(.62,1.35,length(q)));
		// Soft penumbra of the wind-blown anvil above the rain core.
		vec2 a = vec2((dot(q,anvil_wind)-1.3)/3.5,dot(q,vec2(-anvil_wind.y,anvil_wind.x))/2.3);
		float cap = .53*smoothstep(.25,.65,s.w)*(1.-smoothstep(.32,1.1,length(a)));
		m = max(m,max(head,cap)*(1.-smoothstep(storm_body[i].y-650.,storm_body[i].y,p.y)));
	}
	return min(1.,m*1.4)*inside_ring(p.z);
}

// Cover, form, street and open cells of the low cloud above a point.
vec4 low_sky(vec3 p, out float under, out vec4 levels) {
	vec2 uv = (p.xz-cloud_frame.xy)*cloud_frame.z;
	vec4 m = textureLod(cloud_map_a,uv,0.);
	levels = textureLod(cloud_map_b,uv,0.);
	vec2 h = levels.xy;
	m.x = clamp(m.x+cover_extra,0.,1.);
	under = (1.-smoothstep(h.x,h.x+max(1.,h.y*.6),p.y))*inside_ring(p.z);
	return m;
}

// Shadow of the drawn clouds. The star is overhead, so no parallax.
float cloud_shade(vec3 p) {
	float under;
	vec4 levels;
	vec4 m = low_sky(p,under,levels);
	float low = 0.;
	if (under>0. && m.x>.01) low = shape_shade(shape_core(shape_low(p.xz,m.yzw),m.x),m.y)*under;
	float mid = 0.;
	if (levels.z>.02 && p.y<5100.) {
		float n = .5*shape_noise(p.xz/SHAPE_CELL[5]+PHASE(5)+31.);
		n += .5*shape_noise(shape_turn(p.xz,.4536,.8912)/SHAPE_CELL[6]+PHASE(6));
		float core = shape_core(smoothstep(.2,.8,n),levels.z*.82*(1.-smoothstep(.12,.50,levels.w)));
		mid = .42*smoothstep(-.04,.35,core)*(1.-smoothstep(4500.,5100.,p.y))*inside_ring(p.z);
	}
	return cloud_shadow_gain*mix(max(low,storm_shade(p)),1.,mid);
}

// The cloud absorbs direct starlight. The sky still lights the shaded side.
float cloud_sun(float shadow) { return 1.-.91*shadow; }
vec3 cloud_fill(float shadow) { return mix(vec3(1.),vec3(.67,.77,.90),shadow); }
