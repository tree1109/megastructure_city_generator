shader_type spatial;
#include "res://shaders/world/leaf_clump.gdshaderinc"
#include "res://shaders/world/leaf_reach.gdshaderinc"
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
#include "res://shaders/viewer/roof_light.gdshaderinc"
#include "res://shaders/viewer/lod_ranges.gdshaderinc"
uniform bool in_city = false;
varying vec3 pigment;
varying vec3 local_point;
varying vec3 world_pos;

void vertex() {
	// Local coordinates keep the canopy shape stable across floating-origin shifts.
	float lobe = sin(VERTEX.x*12.+VERTEX.y*7.)*cos(VERTEX.z*14.);
	bool hanging = COLOR.a < .75;
	if (hanging) {
		VERTEX.xz *= (.84+VERTEX.y)*(1.3+lobe*.44);
		VERTEX.x += .13*sin(VERTEX.y*14.);
	} else {
		VERTEX *= 1.+lobe*.32;
	}
	local_point = VERTEX;
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	pigment = pow(COLOR.rgb,vec3(2.2))*(.82+VERTEX.y*.72+lobe*.24);
}

void fragment() {
	SurfaceSample pixels = surface_sample(world_pos,NORMAL*mat3(VIEW_MATRIX),mat3(VIEW_MATRIX));
	// Irregular leaf clusters fade to a flat crown once they reach pixel size.
	vec3 p = local_point+8.;
	float pixel = length(fwidth(local_point));
	float leaves = mix(clump(p*11.),.5,smoothstep(.03,.09,pixel))*.55;
	leaves += mix(clump(p*31.),.5,smoothstep(.011,.032,pixel))*.45;
	vec3 color = pigment*(1.+(leaves-.5)*.8);
	far_sun = 1.;
	local_light = 1.;
	AO = 1.;
	IRRADIANCE = vec4(0.);
	EMISSION = vec3(0.);
	if (in_city) {
		// A crown can be in a different light well from its trunk or neighbour.
		float direct = roof_sun(world_pos);
		float open = roof_open(world_pos);
		float shade = cloud_shade(world_pos)*daylight;
		float range_m = length(VERTEX);
		float blend = lod_fade(LIT_FADE,range_m);
		local_light = 1.-blend;
		// Thin leaves catch diffuse light on both sides. Keep the effect
		// proportional to skylight so a sealed shaft can still go dark.
		float sky_light = sky_access(open,direct);
		sky_light *= 1.+.85*(1.-sky_light);
		vec2 fill = skylight(sky_light);
		AO = fill.x;
		IRRADIANCE = vec4(0.,0.,0.,fill.y);
		far_sun = roof_direct(open,direct,lod_fade(ROOF_FADE,range_m))*cloud_sun(shade);
		if (blend>0.) {
			vec3 n = mat3(INV_VIEW_MATRIX)*normalize(NORMAL);
			float sky = sky_irradiance(daylight,sky_light);
			float sun = max(n.y,0.)*daylight*1.1*cloud_sun(shade)*direct;
			EMISSION = blend*color*LEAF_LIGHT*(sky*vec3(.68,.85,1.)+sun*vec3(1.,.93,.78))*cloud_fill(shade*open);
		}
	}
	ALBEDO = color*local_light;
	SPECULAR = .25*local_light;
	ROUGHNESS = .92;
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
