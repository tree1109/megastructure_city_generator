shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// Waves repeat at the 4096 m rebase interval. Keep the waterline at Y=0.
varying vec2 metres;
varying vec2 course; // Seconds since the spring, metres off the middle.
varying float speed; // Metres per second, zero in a lake.
uniform bool river = false; // Inland water, above the sea.
// Local Z of the two rim walls. Water ends at their inner faces.
uniform vec2 rim = vec2(-1.e9,1.e9);

uniform float lift : hint_range(0.,1.) = 0.;
uniform vec3 lift_ink;
uniform float lift_edge = 1.;
#include "res://shaders/viewer/ring_map.gdshaderinc"
#include "res://shaders/viewer/view_distance.gdshaderinc"
uniform float lift_rim = 0.;
uniform float lift_air = 0.;
uniform float lift_day = 1.;

void vertex() {
	metres = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	course = UV;
	speed = river ? UV2.x : 0.;
}

// Smooth noise that repeats after `period` cells along X.
float grain(vec2 p, float period) {
	vec2 q = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),p-q);
	vec4 x = mod(vec4(q.x,q.x+1.,q.x,q.x+1.),period);
	vec3 a = fract(vec3(x.x,q.y,x.x)*vec3(.1031,.1030,.0973)); a += dot(a,a.yzx+33.33);
	vec3 b = fract(vec3(x.y,q.y,x.y)*vec3(.1031,.1030,.0973)); b += dot(b,b.yzx+33.33);
	vec3 c = fract(vec3(x.z,q.y+1.,x.z)*vec3(.1031,.1030,.0973)); c += dot(c,c.yzx+33.33);
	vec3 d = fract(vec3(x.w,q.y+1.,x.w)*vec3(.1031,.1030,.0973)); d += dot(d,d.yzx+33.33);
	return mix(mix(fract((a.x+a.y)*a.z),fract((b.x+b.y)*b.z),t.x),mix(fract((c.x+c.y)*c.z),fract((d.x+d.y)*d.z),t.x),t.y);
}

void fragment() {
	if (metres.y<rim.x || metres.y>rim.y) discard;
	if (map_on && page_dissolved(FRAGCOORD.xy,length(metres-INV_VIEW_MATRIX[3].xz),lift_rim,lift_edge)) discard;
	vec2 p = metres * (TAU / 4096.0);
	float detail = 1.0 - smoothstep(2., 9., length(fwidth(metres)));
	vec2 drift = vec2(sin(dot(p,vec2(9.,-11.)) + TIME*.20), cos(dot(p,vec2(21.,5.)) - TIME*.27));
	float swell = sin(dot(p, vec2(12., 37.)) + TIME * .42 + drift.x*1.7)
		* cos(dot(p, vec2(-32., 9.)) + drift.y);
	float ripple = sin(dot(p, vec2(54., -153.)) - TIME * .78 + swell * 3. + drift.y)
		* sin(dot(p,vec2(103.,71.)) + drift.x*2.9);
	float crest = sin(dot(p, vec2(93., 312.)) + TIME * 1.13 + ripple*3. + drift.x);
	float glancing = pow(1.0 - clamp(dot(VIEW, NORMAL), 0.0, 1.0), 3.);
	ALBEDO = mix(vec3(.016, .085, .107), vec3(.064, .164, .192), glancing)
		* (1.0 + .07 * swell + detail * (.09 * ripple + .03 * crest));
	vec3 n = vec3(.025 * ripple * detail, 1., .035 * swell + .023 * crest * detail);
	NORMAL = normalize(mat3(VIEW_MATRIX) * n);
	ROUGHNESS = .34 - .13 * glancing;
	SPECULAR = .64;
	if (speed>0.) {
		// The pattern hangs on the time a drop has been on its way, so it runs with
		// the water, stretches where that is fast and never shears. TIME and the
		// course both start over after an hour, and so do all lattices.
		float drop = step(12.,speed);
		float pixel = length(fwidth(course.y))+length(fwidth(metres));
		vec2 q = vec2(mod(course.x-TIME,3600.),course.y);
		float broad = grain(q*vec2(.5,.11),1800.);
		float mid = mix(grain(q*vec2(1.5,mix(.42,.7,drop)),5400.),.5,smoothstep(1.2,4.5,pixel));
		float small = mix(grain(q*vec2(4.,mix(1.3,2.,drop)),14400.),.5,smoothstep(.3,1.3,pixel));
		float wave = .5*broad+.32*mid+.18*small;
		float wild = smoothstep(2.4,7.,speed);
		float foam = smoothstep(.9-.36*wild,1.14-.32*wild,.3*broad+.42*mid+.28*small+.1*wild)*smoothstep(1.9,3.,speed);
		foam = mix(foam,.34+.62*smoothstep(.25,.65,.25*broad+.45*mid+.3*small),drop);
		// Boulders that part the water of a fall.
		float bare = drop*smoothstep(.66,.74,.75*grain(vec2(q.y*.13,floor(course.x/3600.)),3600.)+.25*grain(vec2(q.y*.6,metres.y*.4),3600.));
		foam *= 1.-.85*bare;
		vec3 water = mix(vec3(.021,.088,.092),vec3(.064,.164,.182),glancing)*(.72+.56*wave);
		ALBEDO = mix(mix(water,vec3(.05,.047,.044),bare),vec3(.60,.66,.68),foam);
		// Bumps from the slope of the pattern on the screen.
		vec3 dx = dFdx(VERTEX);
		vec3 dy = dFdy(VERTEX);
		vec3 up = mix(normalize((VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz),normalize(cross(dy,dx)),drop);
		float high = wave*mix(.35,1.3,wild)/(1.+pixel*.6);
		vec3 r1 = cross(dy,up);
		vec3 r2 = cross(up,dx);
		float det = dot(dx,r1);
		vec3 slope = sign(det)*(dFdx(high)*r1+dFdy(high)*r2)/max(abs(det),1e-6);
		NORMAL = normalize(up-slope*min(1.,.45/max(length(slope),1e-4)));
		ROUGHNESS = mix(ROUGHNESS,.8,foam);
		SPECULAR = mix(.64,.25,foam);
	}
	float distance_m = length(VERTEX);
	float far_sea = smoothstep(6500.,23200.,distance_m)*(1.-lift);
	ALBEDO *= 1.-far_sea;
	SPECULAR *= 1.-far_sea;
	EMISSION = distant_air(vec3(0.),lift_day,distance_m,lift);
	if (map_on) {
		float melt = lift_rim*max(1.-lift_edge,smoothstep(5500.,10000.,length(metres-INV_VIEW_MATRIX[3].xz)));
		float known;
		float fine = length(VERTEX)*.0014;
		vec4 ground = map_ground(metres,fine,known);
		// Land whose page is still missing is no water.
		if (!river) melt = max(melt,known*smoothstep(60.,75.,ground.a));
		vec3 ink = map_lit(mix(lift_ink,map_pigment(ground,fine),known),lift_day);
		// The haze of the pages, which thin out in front of this sheet.
		vec3 near = distant_air(ink,lift_day,distance_m,lift);
		ink = mix(near,map_air(ink,lift_day,lift_air,(INV_VIEW_MATRIX[3].y-0.)/length(VERTEX)),lift);
		ALBEDO *= 1.-melt;
		SPECULAR *= 1.-melt;
		EMISSION = mix(EMISSION,ink,melt);
	}
}
