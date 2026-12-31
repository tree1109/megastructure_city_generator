// Ground of the whole ring width from nested maps around the observer. The
// coarse levels are always there. A finer one covers them once it is ready.
uniform bool map_on = false;
uniform sampler2D map_0 : filter_linear, repeat_disable;
uniform sampler2D map_1 : filter_linear, repeat_disable;
uniform sampler2D map_2 : filter_linear, repeat_disable;
uniform sampler2D map_3 : filter_linear, repeat_disable;
uniform sampler2D map_4 : filter_linear, repeat_disable;
uniform sampler2D map_5 : filter_linear, repeat_disable;
uniform sampler2D map_6 : filter_linear, repeat_disable;
uniform sampler2D map_7 : filter_linear, repeat_disable;
uniform vec4 map_place[8]; // Middle from the observer, spans. Metres.
uniform float map_ready[8];
const float MAP_TEXEL[9] = float[9](64.,256.,1024.,4096.,8192.,32768.,131072.,262144.,900000.);
uniform float cloudy = .45;
const vec3 SCATTER = vec3(.026,.058,.100); // Through all air, straight down.

vec3 air_colour(float day) {
	return mix(vec3(.004,.008,.018),vec3(.15,.30,.44),sqrt(day));
}

// Ground in daylight, as the pages average it with their own shade. Broken cloud is averaged like the ground below it.
vec3 map_lit(vec3 pigment, float day) {
	pigment = mix(pigment,vec3(.55),cloudy*.12);
	return pigment*((.035+.40*sqrt(day))*vec3(.68,.85,1.)+day*(.53-.15*cloudy)*vec3(1.,.97,.95));
}

// The share `whole` of the air lies between the ground and the observer.
vec3 map_air(vec3 ground, float day, float whole, float slope) {
	vec3 through = exp(-SCATTER*min(whole/clamp(slope,.0005,1.),60.));
	return ground*through+air_colour(day)*(1.-through);
}

vec4 map_read(int level, vec2 uv) {
	if (level==0) return textureLod(map_0,uv,0.);
	if (level==1) return textureLod(map_1,uv,0.);
	if (level==2) return textureLod(map_2,uv,0.);
	if (level==3) return textureLod(map_3,uv,0.);
	if (level==4) return textureLod(map_4,uv,0.);
	if (level==5) return textureLod(map_5,uv,0.);
	if (level==6) return textureLod(map_6,uv,0.);
	return textureLod(map_7,uv,0.);
}

// Pigment and height, weighted by a, at a point given from the observer.
// `footprint` is the size of a pixel on the ground.
vec4 map_ground(vec2 p, float footprint, out float known) {
	vec4 sum = vec4(0.);
	float left = 1.;
	for (int i=0; i<8; i++) {
		if (map_ready[i]<=0. || footprint>MAP_TEXEL[i+1]*1.6) continue;
		vec2 uv = (p-map_place[i].xy)/map_place[i].zw;
		vec2 edge = abs(uv);
		// Levels as wide as the ring only end along it.
		float inside = i<4 ? max(edge.x,edge.y) : edge.x;
		float w = map_ready[i]*(1.-smoothstep(.43,.49,inside));
		w *= 1.-smoothstep(MAP_TEXEL[i+1]*.5,MAP_TEXEL[i+1]*1.6,footprint);
		if (w<=0.) continue;
		sum += left*w*map_read(i,uv+.5);
		left *= 1.-w;
		if (left<.004) break;
	}
	known = 1.-left;
	return sum/max(known,.0001);
}

// Water replaces the pigment below sea level.
vec3 map_pigment(vec4 ground, float footprint) {
	vec3 sea = mix(vec3(.030,.130,.140),vec3(.016,.085,.107),smoothstep(0.,400.,-ground.a));
	float soft = max(2.,footprint*.012);
	return mix(sea,ground.rgb,smoothstep(-soft,soft,ground.a));
}
