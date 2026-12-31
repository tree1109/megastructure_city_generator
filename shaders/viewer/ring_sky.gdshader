shader_type sky;
render_mode use_half_res_pass;
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/space_view.gdshaderinc"
#include "res://shaders/viewer/view_distance.gdshaderinc"

uniform float visibility : hint_range(0.,1.) = 0.;
uniform float disk_radius = .00407;
uniform float blade = 100.; // End of the shade, in radii of the star from its centre.
uniform bool opening = true;
uniform float haze = .35;
#include "res://shaders/viewer/cloud_lod.gdshaderinc"
// Cloud above the observer. Low clouds and storms are drawn by storm_clouds.
uniform float overcast = .5;
// Threads of ice high above everything else, drawn out by the high wind.
uniform vec2 veil_phase[3];
uniform vec2 veil_other[3];
uniform vec2 high_wind = vec2(0.,1.);
uniform float veil_cover = .3;
const float SHADOW_REACH = 237.27; // Radius of the star, projected on the shades.
const float SHADE_LONGEST = 200.; // Tips of the longest masts.
const float VEIL_HEIGHT = 9000.;
const float LOW_HEIGHT = 1500.;

uniform vec4 fog_ink = vec4(0.); // Colour and density of the scene's fog.

// The plate sweeps towards -X. The edge crosses opposite sides of the
// same star at dawn and dusk. The integrated area is computed by RingDaylight.
float visible_star(vec3 d) {
	vec2 p = vec2(d.x,dot(d,vec3(0.,-solar.z,solar.y)))/disk_radius;
	float aa = max(.001,.5*length(fwidth(p)));
	float disk = 1.-smoothstep(1.-aa,1.+aa,length(p));
	if (solar.y*d.y<=0. || disk<=0. || blade<-1.2) return 0.;
	// The end of a shade in outline. Its long sides lie just off the disk.
	float past = (blade+(opening ? p.x : -p.x))*SHADOW_REACH;
	return past>SHADE_LONGEST ? disk : disk*(1.-shade_cover(vec2(-past,p.y*SHADOW_REACH),opening ? 1. : 0.,shade_half/SHADE_UNIT,aa*2.*SHADOW_REACH));
}

// Threads run along the wind. Broad patches decide where they stand.
float veil(vec2 at, vec2 phase[3]) {
	vec2 q = vec2(dot(at,high_wind),dot(at,vec2(-high_wind.y,high_wind.x)));
	float patches = shape_noise(q/vec2(23000.,15000.)+phase[0]);
	float bend = shape_noise(q/vec2(26000.,11000.)+phase[1])-.5;
	q.y += bend*5200.;
	float broad = shape_noise(q/vec2(21000.,3400.)+phase[2]);
	float thread = .5*shape_noise(q/vec2(21000.,1300.)+phase[2]+17.)+.32*shape_noise(q/vec2(10500.,560.)+phase[2]*2.)+.18*shape_noise(q/vec2(7000.,230.)+phase[2]*3.);
	float place = smoothstep(.98-veil_cover*.75,1.40-veil_cover*.6,.68*patches+.32*broad+.2);
	// Most of the ice is a soft sheet. Threads only comb it.
	return place*mix(.16,.62,smoothstep(.22,.86,thread*.62+broad*.38))*smoothstep(0.,.1,veil_cover);
}

vec3 background_sky(vec3 d, vec3 eye, bool cubemap) {
	vec3 beyond = vec3(0.);
	float pixel = max(length(fwidth(d))*.7,1.e-6);
	vec4 mapped = vec4(0.);
	float known = 0.;
	if (map_on && !cubemap && (space>0. || d.y<0.)) mapped = ring_mapped(d,pixel,known);
	if (weather_on && known>0. && mapped.a>0.) {
		mapped.rgb *= mapped_shadow(d.xz*mapped.a*.001,climb*RING_RADIUS*.001,mapped.a*.001*pixel);
	}
	if (space>0.) {
		if (!cubemap) beyond = space_sky(d,daylight,pixel,mapped,known);
	}
	float h = max(d.y,0.);
	float mu = max(0.,dot(d,solar));
	float indirect = sqrt(daylight);
	vec3 warmth = vec3(1.,.91,.76);
	vec3 horizon = mix(vec3(.024,.042,.084),vec3(.27,.46,.64),indirect);
	vec3 zenith = mix(vec3(.003,.009,.027),vec3(.041,.156,.345),indirect);
	// Where this ray meets each layer decides whether the layer exists there.
	float slope = d.z/(h+.08);
	float storm = smoothstep(.56,.98,overcast)*haze*inside_ring(eye.z+slope*LOW_HEIGHT);
	horizon = mix(horizon,vec3(.17,.255,.34)*daylight+.012,storm);
	zenith = mix(zenith,vec3(.10,.15,.20)*daylight+.01,storm);
	// Long slant paths lose contrast through moist air.
	float transmission = exp(-(.075+.18*haze)/(.035+h));
	vec3 air = mix(horizon,zenith,pow(transmission,.66)*pow(h,.22));
	air += daylight*warmth*(.09*pow(mu,5.)+.25*pow(mu,48.)+.42*pow(mu,470.));
	air += warmth*8.*visible_star(d);
	air = mix(air,horizon*.8,storm*.42);
	// Only a brief rise above the two along-ring horizons. No overhead band.
	float rise = smoothstep(.0,.008,h)*(1.-smoothstep(.009,.052,h));
	float width = .19/(1.+h*165.);
	float rim = 1.-smoothstep(width*.5,width,abs(d.z));
	air *= 1.-visibility*rise*rim*.18*(1.-haze);

	if (!cubemap && d.y>0.) {
		float up = max(200.,VEIL_HEIGHT-eye.y);
		vec2 at = d.xz/(h+.035)*up;
		float strands = veil(at,veil_phase);
		if (deck_fade>0.) strands = mix(strands,veil(at,veil_other),deck_fade);
		float veil = strands*inside_ring(eye.z+at.y)*(1.-smoothstep(VEIL_HEIGHT-600.,VEIL_HEIGHT,eye.y));
		vec3 ice = vec3(.98,.99,1.)*daylight*.92+horizon*.25;
		air = mix(air,ice,veil*smoothstep(.0,.22,h)*.55);
	}
	vec3 result = mix(horizon*.53,air,smoothstep(-.14,.04,d.y));
	if (map_on && !cubemap && d.y<0. && space<1.) {
		// Ground below and between the loaded pages, in the same haze.
		vec3 ground = map_lit(mix(ring_band(clamp(aside,-RING_HALF,RING_HALF)),mapped.rgb,known),daylight);
		// The pages use this haze. The sky's own takes over farther out.
		ground = distant_air(ground,daylight,mapped.a,space);
		ground = mix(ground,fog_ink.rgb,1.-exp(-mapped.a*fog_ink.a));
		// The farthest ground is lost in the air just above the horizon.
		ground = mix(ground,mix(horizon*.53,air,.87),smoothstep(9000.,90000.,mapped.a));
		result = mix(mix(horizon*.53,air,.87),ground,1.-smoothstep(-.02,-.004,d.y));
	}
	return mix(result,beyond,space);
}

void sky() {
	if (AT_HALF_RES_PASS) {
		vec4 weather = vec4(0.);
		if (!AT_CUBEMAP_PASS && weather_on) {
			float eye_km = (map_on ? climb*RING_RADIUS : POSITION.y)*.001;
			weather = cloud_horizon(EYEDIR,eye_km,daylight,length(fwidth(EYEDIR))*.5,SCREEN_UV);
		}
		COLOR = weather.rgb;
		ALPHA = weather.a;
	} else {
		vec3 background = background_sky(EYEDIR,POSITION,AT_CUBEMAP_PASS);
		if (!AT_CUBEMAP_PASS && weather_on) {
			background = background*(1.-HALF_RES_COLOR.a)+HALF_RES_COLOR.rgb;
		}
		COLOR = background;
	}
}
