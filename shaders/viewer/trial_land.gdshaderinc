// Materials of the trial land, see trial_land.gd. Needs flora_ground.gdshaderinc.
// Near ground and distant pages read the same corners, so no material pops.
uniform bool land_on = false;
uniform sampler2D land_ground : filter_linear_mipmap, repeat_disable;
uniform vec2 land_corner; // Low corner of the region in the frame of `p`.
const float LAND_SPAN = 327680.;
const float LAND_ROW = 1281.;
const vec3 LAND_SAND = vec3(.43,.35,.225);
const vec3 LAND_ROCK = vec3(.088,.082,.076);
const vec3 LAND_SNOW = vec3(.74,.79,.84);

bool land_covers(vec2 p) {
	vec2 d = p-land_corner;
	return land_on && min(d.x,d.y)>=0. && max(d.x,d.y)<LAND_SPAN;
}

// Sand, local relief, warmth at sea level, rock.
vec4 land_at(vec2 p) {
	return textureLod(land_ground,((p-land_corner)/256.+.5)/LAND_ROW,0.);
}

float land_warmth(vec4 land, float height) {
	return -20.+60.*land.b-.0055*max(height,0.);
}

vec3 land_shares(vec4 land, float warmth, float ragged) {
	float rock = smoothstep(.1,.45,land.a+(ragged-.5)*.5*smoothstep(0.,.1,land.a));
	float snow = (1.-smoothstep(-7.,-3.,warmth+(ragged-.5)*3.))*(1.-.95*rock);
	return vec3(smoothstep(.3,.7,land.r+(ragged-.5)*.3),rock,snow);
}

vec3 land_tint(vec3 ink, vec3 share) {
	return mix(mix(mix(ink,LAND_SAND,share.x),LAND_ROCK,share.y),LAND_SNOW,share.z);
}

Flora land_flora(Flora f, vec4 land, float warmth, float ragged) {
	vec3 share = land_shares(land,warmth,ragged);
	f.low = land_tint(f.low,share);
	f.high = land_tint(f.high,share);
	f.bare = land_tint(f.bare,share);
	// Sand and snow lie closed. Nothing shows through them.
	f.barren = mix(f.barren,-1.,max(max(share.x,share.y),share.z));
	return f;
}

Flora land_flora_at(vec2 plan, vec4 temperature, vec4 moisture, float ragged, vec2 p, float height) {
	if (!land_covers(p)) return flora_at(plan,temperature,moisture,ragged);
	vec4 land = land_at(p);
	float warmth = land_warmth(land,height);
	return land_flora(flora_at(plan,vec4(warmth),moisture,ragged),land,warmth,ragged);
}
