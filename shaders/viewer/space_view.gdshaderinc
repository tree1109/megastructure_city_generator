// The ring, the star and the stars from any height, solved per pixel. Every
// distance is a fraction of the ring radius. Written without differences of
// large numbers, so 32 bits hold from the ground to the star.
#include "res://shaders/viewer/ring_map.gdshaderinc"
uniform float space : hint_range(0.,1.) = 0.; // 0 keeps the ground sky.
uniform float climb = 0.; // Height / ring radius.
uniform float over = 0.; // Height above the ground below / ring radius.
uniform float aside = 0.; // Z on the ring / ring radius.
#include "res://shaders/viewer/ring_shade.gdshaderinc"
uniform float thin_air = 1.; // Air density at the observer against the ground.
uniform vec2 star_far = vec2(1.); // Distance to the star in its radii, squared less one.
uniform vec3 star_way = vec3(0.,1.,0.);
uniform float star_turn = 0.;
uniform sampler2D band : filter_linear, repeat_disable;
uniform vec4 day_clock = vec4(0.); // Local day, day of the year, sectors, half transit.
uniform vec3 day_length = vec3(8.,16.,120.);
uniform float midwinter = 15.;
const float RING_RADIUS = 1.70891e11;
const float RING_HALF = 1.2271848e-5;
const float RIM_OUT = 1.2463598e-5;
const float LAYER = 4.68134e-8; // 8 km of air.
const float STAR_SIZE = .00407101;
// The rim walls are a mesh as long as the camera node rises, see Voyage.PARK.
const float RIM_TOP = 1.53399e-6;
const float RIM_MESH = 2.3407e-5;
const vec3 RIM_AIR = vec3(.0464,.108,.2648); // Match rim_wall.gdshader, through 8 km.
const float FINEST = 1.5; // Pixels. A distant ring never gets thinner.

float space_hash(vec3 p) {
	p = fract(p*vec3(.1031,.1030,.0973));
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}

float space_noise(vec3 p) {
	vec3 c = floor(p);
	vec3 t = smoothstep(vec3(0.),vec3(1.),p-c);
	vec4 a = vec4(space_hash(c),space_hash(c+vec3(1,0,0)),space_hash(c+vec3(0,1,0)),space_hash(c+vec3(1,1,0)));
	vec4 b = vec4(space_hash(c+vec3(0,0,1)),space_hash(c+vec3(1,0,1)),space_hash(c+vec3(0,1,1)),space_hash(c+1.));
	vec4 m = mix(a,b,t.z);
	return mix(mix(m.x,m.y,t.x),mix(m.z,m.w,t.x),t.y);
}

// Same schedule as RingDaylight, for a place `turn` radians along the ring.
float ring_day(float turn) {
	float phase = day_clock.x+turn*day_clock.z/TAU;
	float hour = fract(phase);
	float season = .5-.5*cos(TAU*(day_clock.y-hour-midwinter)/day_length.z);
	float edge = clamp((mix(day_length.x,day_length.y,season)/48.-abs(hour-.5))/day_clock.w,-1.,1.);
	// Rounding must not leave a negative share, it goes under a root.
	return clamp((acos(-edge)+edge*sqrt(max(0.,1.-edge*edge)))/PI,0.,1.);
}

vec3 ring_band(float across) {
	return texture(band,vec2(across/RING_HALF*.5+.5,.5)).rgb;
}

// Distance to the ground from `up` ring radii above it.
float ring_reach(vec3 d, float up, out float root) {
	float a = dot(d.xy,d.xy);
	float b = d.y*(1.-up);
	float c = up*(2.-up);
	root = sqrt(b*b+a*c);
	// Two forms of the same root. Each avoids subtracting near equals.
	return b<0. ? c/(root-b) : (b+root)/max(a,1.e-12);
}

// Mapped ground on the sight line, following hills and valleys. Returns
// pigment and distance in metres. `known` is 0 where only the band is left.
vec4 ring_mapped(vec3 d, float pixel, out float known) {
	float up = over;
	float root;
	float t = 0.;
	vec4 ground = vec4(0.);
	float footprint = 0.;
	known = 0.;
	for (int i=0; i<4; i++) {
		t = ring_reach(d,up,root);
		footprint = t*RING_RADIUS*pixel/sqrt(clamp(root,.02,1.));
		vec2 p = vec2(atan(t*d.x,1.-climb-t*d.y),t*d.z)*RING_RADIUS;
		ground = map_ground(p,footprint,known);
		if (known<=0. || footprint>2500.) break;
		up = max(climb-max(ground.a,0.)/RING_RADIUS,2.e-11);
	}
	return vec4(map_pigment(ground,footprint),t*RING_RADIUS);
}

// Colour, and how much of the pixel hides the stars.
vec4 ring_view(vec3 d, float pixel, vec4 mapped, float known) {
	float root;
	float t = ring_reach(d,climb,root);
	float turn = atan(t*d.x,1.-climb-t*d.y);
	float across = aside+t*d.z;
	float footprint = max(t*pixel,1.e-12);
	float half_seen = max(RIM_OUT,footprint*FINEST*.5);
	float cover = clamp((half_seen-abs(across))/footprint+.5,0.,1.);
	float day = ring_day(turn);
	if (footprint>RIM_OUT*.5) {
		// Below a pixel only the mean across the ring is left.
		float far = smoothstep(RIM_OUT*.5,RIM_OUT*2.,footprint);
		across = mix(across,0.,far);
	}
	across = clamp(across,-RIM_OUT,RIM_OUT);
	vec3 pigment = mix(ring_band(across),mapped.rgb,known);
	if (abs(across)>RING_HALF) pigment = vec3(.30,.30,.29);
	// `root` is the slope of the sight line where it meets the ground.
	vec3 ground = map_air(map_lit(pigment,day),day,max(0.,1.-thin_air),root);
	return vec4(ground,cover);
}

// Sunlit air in front of a rim wall, which its mesh blends over. a is 1 there.
vec4 rim_air(vec3 d) {
	if (climb>=RIM_MESH || abs(aside)>=RING_HALF || d.z==0.) return vec4(0.);
	float len = (sign(d.z)*RING_HALF-aside)/d.z;
	float x = len*d.x;
	float up = climb+len*d.y;
	float high = (up*(2.-up)-x*x)/(1.+sqrt((1.-up)*(1.-up)+x*x));
	if (high<0. || high>RIM_TOP) return vec4(0.);
	const float depth = LAYER;
	float k = (high-climb)/depth;
	float mean = abs(k)<.001 ? exp(-climb/depth) : (exp(-climb/depth)-exp(-high/depth))/k;
	return vec4(air_colour(ring_day(atan(x,1.-up)))*(1.-exp(-RIM_AIR*min(mean*len/depth,200.))),1.);
}

vec3 star_field(vec3 d, float pixel) {
	float c = cos(star_turn);
	float s = sin(star_turn);
	d = vec3(c*d.x-s*d.y,s*d.x+c*d.y,d.z);
	vec3 light = vec3(0.);
	// Faint band of a galaxy, tilted against the ring.
	float lane = dot(d,normalize(vec3(.35,.48,.80)));
	light += vec3(.010,.012,.018)*exp(-lane*lane*18.)*(.35+space_noise(d*7.)*.8+space_noise(d*21.)*.4);
	vec3 axis = abs(d);
	float major = max(axis.x,max(axis.y,axis.z));
	int face = major==axis.x ? 0 : (major==axis.y ? 1 : 2);
	vec2 uv = face==0 ? d.yz : (face==1 ? d.zx : d.xy);
	float side = float(face)*2.+step(0.,face==0 ? d.x : (face==1 ? d.y : d.z));
	uv /= major;
	for (int layer=0; layer<2; layer++) {
		float cells = layer==0 ? 26. : 74.;
		vec2 at = uv*cells;
		vec2 cell = floor(at);
		vec3 key = vec3(cell+200.,side*17.+float(layer)*131.);
		float chance = space_hash(key);
		if (chance>(layer==0 ? .30 : .20)) continue;
		vec2 spot = vec2(space_hash(key+7.1),space_hash(key+19.7))*.7+.15;
		float gap = length(at-cell-spot)/cells/max(pixel,1.e-7);
		float power = pow(space_hash(key+41.3),layer==0 ? 5. : 9.);
		vec3 tint = mix(vec3(1.,.78,.58),vec3(.68,.80,1.),space_hash(key+3.7));
		light += tint*exp(-gap*gap*1.3)*(.06+1.7*power);
	}
	return light;
}

// Disc, limb and corona. rgb is light, a hides what lies behind.
vec4 star_view(vec3 d, float pixel, float shade) {
	float mu = dot(d,star_way);
	float off = length(cross(d,star_way));
	float far = sqrt(star_far.y+1.);
	float size = 1./far;
	float seen = mu>0. ? 1.-smoothstep(size-pixel*.75,size+pixel*.75,off) : 0.;
	// The eye adapts as the star fills the view.
	float wide = smoothstep(.01,.25,size);
	vec3 result = vec3(0.);
	if (seen>0.) {
		float inside = sqrt(max(0.,1.-min(1.,off*off/(size*size))));
		vec3 face = mix(vec3(1.,.55,.22),vec3(1.,.93,.78),pow(inside,.55));
		float surface = 1.;
		if (size>.02) {
			float near = far*mu-sqrt(max(0.,far*far*mu*mu-star_far.y));
			vec3 n = d*near-star_way*far;
			float show = smoothstep(.02,.12,size);
			float cells = space_noise(n*46.)*.6+space_noise(n*117.)*.4;
			float fine = space_noise(n*900.);
			fine = mix(fine,space_noise(n*2600.),.6*(1.-smoothstep(.00004,.0004,pixel*near)));
			float broad = space_noise(n*5.+3.);
			float detail = 1.-smoothstep(.0005,.004,pixel*near);
			surface = mix(1.,.30+.72*cells+.34*(fine-.5)*detail+.24*broad,show);
			// Magnetic spots, in two belts beside the equator.
			float gap = (abs(n.z)-.33)*7.;
			float belt = exp(-gap*gap);
			float spot = smoothstep(.72,.90,space_noise(n*13.+11.)+.10*(space_noise(n*60.)-.5))*belt;
			surface *= 1.-.72*spot*show;
			face = mix(face,face*mix(vec3(1.,.36,.09),vec3(1.05,.98,.86),clamp(surface,0.,1.)),show);
		}
		result += face*max(surface,0.)*mix(8.,.95,wide)*seen;
	}
	float height = max(0.,off-size)/size;
	if (mu>0.) {
		float turn = atan(dot(d,vec3(0.,0.,1.)),dot(d,normalize(vec3(star_way.y,-star_way.x,0.))));
		float rays = .7+.6*space_noise(vec3(cos(turn)*3.,sin(turn)*3.,1.+height*.25));
		float corona = (.34*exp(-height*2.6)+.035*exp(-height*.8)*rays)*mix(.55,.8,wide);
		corona += .55*exp(-height*26.)*wide;
		result += vec3(1.,.80,.56)*corona*(1.-.8*smoothstep(.4,1.,size))*(1.-seen)*mix(.35,1.,shade);
	}
	return vec4(result,seen);
}

vec3 space_sky(vec3 d, float day, float pixel, vec4 mapped, float known) {
	vec3 light = star_field(d,pixel);
	vec4 star = star_view(d,pixel,day);
	light *= 1.-.85*day*thin_air;
	light = light*(1.-star.a)+star.rgb;
	vec4 ring = ring_view(d,pixel,mapped,known);
	// The star stands in front of the far side of the ring.
	light = mix(light,ring.rgb,ring.a*(1.-star.a));
	vec4 far_shade = shade_view(d,pixel,true);
	light = mix(light,far_shade.rgb,far_shade.a*(1.-star.a));
	if (shade_gap>0.) {
		vec4 near_shade = shade_view(d,pixel,false);
		light = mix(light,near_shade.rgb,near_shade.a);
	}
	vec4 wall = rim_air(d);
	light = mix(light,wall.rgb,wall.a);
	// Air left between the observer and space, thickest along the ground.
	float path = thin_air/clamp(d.y+.02,.02,1.);
	vec3 veil = exp(-SCATTER*min(path,30.)*step(0.,d.y+.02));
	return light*veil+air_colour(day)*(1.-veil);
}
