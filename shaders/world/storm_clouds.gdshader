shader_type spatial;
// Puts the cloud volumes, rain shafts and valley fog over the scene. CloudPass
// marches the volumes at half resolution. Fog and rain use closed forms.
render_mode unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled;
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
uniform sampler2D depth_map : hint_depth_texture, filter_nearest, repeat_disable;
uniform float haze = .35;
uniform float valley_fog = 0.;
uniform float exposure = 1.; // Open sky around the observer.
uniform vec4 flash = vec4(0.); // Local position, energy.
uniform vec2 rain_lean = vec2(.16,-.11); // Along the storm heading.
// Light with cover, and distance to cloud and scene, from CloudPass.
uniform sampler2D cloud_light : filter_nearest, repeat_disable, hint_default_transparent;
uniform sampler2D cloud_range : filter_nearest, repeat_disable, hint_default_black;
uniform bool cloud_volume = false;
uniform float valley_floor = 0.; // Ground below the observer.
const float FOG_DEPTH = 46.;
const float LIMIT = 30000.;

void vertex() {
	POSITION = vec4(VERTEX.xy,1.,1.);
}

// Entry and exit of a slab in a sheared space where the deck is level.
vec2 slab(float h, float k, float lo, float hi) {
	float inv = 1./(abs(k)<.00001 ? .00001 : k);
	vec2 t = vec2(lo-h,hi-h)*inv;
	return vec2(min(t.x,t.y),max(t.x,t.y));
}

// Mean of a clamped linear ramp along a path, so no layer ends in a flat lid.
float ramp(float a, float b) {
	if (abs(b-a)<.001) return clamp(.5*(a+b),0.,1.);
	vec2 u = vec2(a,b);
	vec2 h = mix(mix(vec2(0.),.5*u*u,step(vec2(0.),u)),u-.5,step(vec2(1.),u));
	return (h.y-h.x)/(b-a);
}

// Mean of the fade towards the side walls along a path.
float edge_mean(float z, float q) {
	vec2 a = vec2(z-ring_edge.x,ring_edge.y-z)/RIM_FADE;
	vec2 b = vec2(q-ring_edge.x,ring_edge.y-q)/RIM_FADE;
	return min(a.x,b.x)<1. ? ramp(a.x,b.x) : (min(a.y,b.y)<1. ? ramp(a.y,b.y) : 1.);
}

// Half resolution to full. Neighbours with another scene depth weigh little,
// so clouds neither bleed over towers nor leave a rim around them.
vec4 cloud_at(vec2 uv, float scene, out float at) {
	at = 1e6;
	if (!cloud_volume) return vec4(0.);
	// A partially rebound pair must not index past the smaller texture.
	ivec2 dims = textureSize(cloud_light,0);
	if (dims != textureSize(cloud_range,0) || any(lessThanEqual(dims,ivec2(0)))) return vec4(0.);
	vec2 size = vec2(dims);
	vec2 q = uv*size-.5;
	ivec2 cell = ivec2(floor(q));
	vec2 t = fract(q);
	vec4 sum = vec4(0.);
	float far = 0.;
	float total = 0.;
	for (int i=0; i<4; i++) {
		ivec2 o = ivec2(i&1,i>>1);
		ivec2 c = clamp(cell+o,ivec2(0),ivec2(size)-1);
		vec2 r = texelFetch(cloud_range,c,0).xy;
		vec2 e = mix(1.-t,t,vec2(o));
		float gap = abs(min(r.y,30000.)-min(scene,30000.))/max(20.,min(scene,30000.)*.05);
		float w = (e.x*e.y+.002)/(1.+gap*gap*40.);
		sum += texelFetch(cloud_light,c,0)*w;
		far += r.x*w;
		total += w;
	}
	// Only composite finite, premultiplied light with valid coverage.
	if (!(total>0.) || isnan(far) || isinf(far) || any(isnan(sum)) || any(isinf(sum))
			|| sum.a<0. || sum.a>total) return vec4(0.);
	at = far/total;
	return sum/total;
}

// Distance to the scene for a depth value.
float scene_distance(float depth, vec2 uv, mat4 inverse_projection) {
	vec4 p = inverse_projection*vec4(uv*2.-1.,depth,1.);
	return length(p.xyz/p.w);
}

vec3 flash_light(vec3 p) {
	return vec3(.62,.74,1.)*1.5*flash.w*exp(-distance(p,flash.xyz)/1700.);
}

void fragment() {
	float depth = textureLod(depth_map,SCREEN_UV,0.).r;
	vec4 view = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,max(depth,.000001),1.);
	view.xyz /= view.w;
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 d = normalize(mat3(INV_VIEW_MATRIX)*view.xyz);
	float reach = depth<=0. ? LIMIT : min(LIMIT,length(view.xyz));
	// Walls draw without depth. Stop the path at the wall plane itself.
	vec2 ring = slab(eye.z,d.z,ring_edge.x,ring_edge.y);
	float enter = max(0.,ring.x);
	reach = min(reach,max(0.,ring.y));
	float indirect = sqrt(daylight);
	vec3 horizon = mix(vec3(.024,.042,.084),vec3(.27,.46,.64),indirect);
	float scene = depth<=0. ? 1e6 : length(view.xyz);
	float deck_at;
	vec4 deck = cloud_at(SCREEN_UV,scene,deck_at);
	// Depth has one sample per pixel, so a tower in front of white cloud would
	// end in stairs. Share the cloud across such an outline.
	if (cloud_volume) {
		vec4 sum = deck*4.;
		bool outline = false;
		for (int i=0; i<4; i++) {
			vec2 uv = SCREEN_UV+vec2(ivec2(i==0 ? 1 : (i==1 ? -1 : 0),i==2 ? 1 : (i==3 ? -1 : 0)))/VIEWPORT_SIZE;
			float beside = textureLod(depth_map,uv,0.).r;
			float other = beside<=0. ? 1e6 : scene_distance(beside,uv,INV_PROJECTION_MATRIX);
			bool edge = abs(min(other,LIMIT)-min(scene,LIMIT))>max(20.,min(other,scene)*.1);
			float at;
			sum += edge ? cloud_at(uv,other,at) : deck;
			outline = outline || edge;
		}
		if (outline) deck = sum*.125;
	}

	// Compose near to far. The CPU sorts storms by distance to the observer.
	vec3 color = vec3(0.);
	float left = 1.;
	float fog = 0.;
	if (valley_fog>.004 && enter<=0.) {
		float low = max(0.,eye.y-valley_floor)/FOG_DEPTH;
		float k = max(d.y*reach/FOG_DEPTH,-low);
		// At the valley floor a downward ray has k=0. Evaluate the limit
		// there, and avoid multiplying an underflow by an overflow aloft.
		float mean = abs(k)<.001 ? exp(-low) : (exp(-low)-exp(-(low+k)))/k;
		fog = 1.-exp(-valley_fog*.0052*reach*mean);
		// The haze thins out before the unlimited sky ray.
		fog *= reach>=LIMIT ? .92 : 1.;
		color += fog*horizon*vec3(1.04,1.,.95)*mix(.35,.94,exposure);
		left *= 1.-fog;
	}
	bool pending = deck.a>.001;
	for (int i=0; i<storm_count; i++) {
		vec4 disc = storm_disc[i];
		vec4 shape = storm_body[i];
		vec2 rel = eye.xz-disc.xy;
		// Rain column, darker near its core and streaked along the outline.
		float a = max(.000001,dot(d.xz,d.xz));
		float b = dot(rel,d.xz);
		float r = disc.z*.9;
		float disc2 = b*b-a*(dot(rel,rel)-r*r);
		vec4 rain = vec4(0.);
		float rain_at = LIMIT;
		if (shape.z>.01 && disc2>0.) {
			float root = sqrt(disc2);
			vec2 t = vec2(-b-root,-b+root)/a;
			vec2 v = slab(eye.y,d.y,-4000.,shape.x+200.);
			t = vec2(max(enter,max(t.x,v.x)),min(reach,min(t.y,v.y)));
			if (t.y>t.x) {
				vec3 p = eye+d*(t.x>0. ? t.x : min(t.y,r));
				vec2 w = (p.xz-disc.xy)+rain_lean*(shape.x-p.y);
				float outside = smoothstep(0.,900.,t.x);
				float streak = .55*tile_noise(vec2(w.x-w.y,p.y*.10)/230.+shape.w)+.45*tile_noise(vec2(w.x+w.y,p.y*.08)/75.+shape.w);
				// Path near the axis carries more water than a grazing path.
				float inner = root*root/(a*r*r);
				float tau = shape.z*ramp((shape.x+200.-eye.y-d.y*t.x)/360.,(shape.x+200.-eye.y-d.y*t.y)/360.)*(t.y-t.x)*edge_mean(eye.z+d.z*t.x,eye.z+d.z*t.y)*.00074*mix(1.,inner*(.25+1.5*streak),outside);
				rain.a = 1.-exp(-tau);
				rain.rgb = mix(vec3(.012,.018,.032),vec3(.225,.30,.375),daylight)*mix(1.,.80+.4*streak,outside);
				rain.rgb *= mix(mix(.42,1.,exposure),1.,smoothstep(120.,1500.,t.y));
				rain.rgb += flash_light(p)*.5;
				rain.rgb = mix(horizon*.72,rain.rgb,exp(-t.x/11000.));
				rain_at = t.x;
			}
		}
		if (pending && rain_at<LIMIT) {
			// Cross-fade the order where rain leaves its cloud.
			float share = smoothstep(-500.,500.,rain_at-deck_at);
			float ahead = deck.a*share;
			color += left*deck.rgb*share;
			left *= 1.-ahead;
			float rest = (1.-share)/max(.0001,1.-ahead);
			deck *= rest;
			pending = deck.a>.001;
		}
		color += left*rain.a*rain.rgb;
		left *= 1.-rain.a;
	}
	if (pending) {
		color += left*deck.rgb;
		left *= 1.-deck.a;
	}
	ALPHA = 1.-left;
	ALBEDO = color/max(.0001,ALPHA);
}
