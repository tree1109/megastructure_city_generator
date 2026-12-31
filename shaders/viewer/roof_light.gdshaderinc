#ifndef MATERIAL_YARD
#include "res://shaders/world/surface_style.gdshaderinc"
varying vec2 street_pattern;
#endif

// The engine's last cascade can lose a high slab before the ground blends
// into a distant page. Guard the directional light even nearby under deep
// cover. In open streets keep the finer edge cast by the actual geometry.
varying float far_sun;
varying float local_light;
// SDFGI gathers its own ambient light and replaces IRRADIANCE.
uniform bool gathered = false;

// Skylight left at this point, for AO and the alpha of IRRADIANCE. The engine
// takes the darker of AO and screen-space occlusion instead of both, so an AO
// carrying the roofs would erase every contact shadow below them. Fade the
// ambient light itself and leave AO to the small gaps.
vec2 skylight(float access) {
	return gathered ? vec2(access,0.) : vec2(1.,1.-min(access,1.));
}

// Share of the sky mirrored by a surface, as the alpha of RADIANCE takes it
// away. A rough street or wall mostly mirrors the houses opposite. Without
// this the open sky lays a blue veil over every shaded place.
float mirrored(float access, float rough) {
	return 1.-min(access,1.)*mix(1.,.42,smoothstep(.2,.6,rough));
}

// Walls see one half of the sky, which is brighter in one direction. Follows
// city_wall() and city_finish(), so the sides of a house keep their order on
// the way to the skyline.
float wall_light(vec3 n) {
	float side = (.71+.32*max(0.,n.x)+.23*max(0.,-n.z))*(.81+.15*abs(n.z))/.9;
	return mix(1.,side,smoothstep(.95,.35,abs(n.y)));
}

float roof_direct(float open, float direct, float remote) {
	float deep = 1.-smoothstep(.5,.86,open);
	return mix(1.,direct,max(deep,remote));
}

void light() {
	// Lambert and GGX with an extra occluder on the directional light only.
	float nl = max(dot(NORMAL,LIGHT),0.);
	vec3 energy = LIGHT_COLOR*ATTENUATION*(LIGHT_IS_DIRECTIONAL ? far_sun : 1.)*nl;
#ifdef MATERIAL_YARD
	float preview = yard_mask.x;
	vec2 ordered = vec2(yard_mask.y,dither_strength*(1.-smoothstep(.4,1.,yard_mask.z*32.)));
	vec3 matte = energy;
	vec3 shine = LIGHT;
	vec3 toward = VIEW;
	vec3 glossy = NORMAL;
	// The game uses one receiver for all three. Only the experiment with
	// different grid sizes needs separate directions and falloffs.
	if (preview>0. && (diffuse_grid!=shadow_grid || specular_grid!=shadow_grid)) {
		vec3 n = normalize(world_normal);
		vec3 dp = pixel_point(world_pos,n,diffuse_grid,yard_mask.z);
		vec3 sp = pixel_point(world_pos,n,specular_grid,yard_mask.z);
		vec3 diffuse_point = (VIEW_MATRIX*vec4(dp,1.)).xyz;
		vec3 specular_point = (VIEW_MATRIX*vec4(sp,1.)).xyz;
		vec3 receiver = (VIEW_MATRIX*vec4(pixel_point(world_pos,n,shadow_grid,yard_mask.z),1.)).xyz;
		vec3 incident = LIGHT;
		vec3 irradiance = LIGHT_COLOR*ATTENUATION*(LIGHT_IS_DIRECTIONAL ? far_sun : 1.);
		float diffuse_ratio = 1.;
		float specular_ratio = 1.;
		toward = normalize(-specular_point);
		if (!LIGHT_IS_DIRECTIONAL) {
			vec4 bulb = yard_bulb(receiver,LIGHT,VIEW_MATRIX);
			if (bulb.w>0.) {
				vec3 d_ray = bulb.xyz-diffuse_point;
				vec3 s_ray = bulb.xyz-specular_point;
				float falloff = max(yard_falloff(bulb.xyz-receiver,bulb.w),.00001);
				incident = normalize(d_ray);
				shine = normalize(s_ray);
				diffuse_ratio = yard_falloff(d_ray,bulb.w)/falloff;
				specular_ratio = yard_falloff(s_ray,bulb.w)/falloff;
			}
		}
		vec3 flat_n = diffuse_grid>0. ? relief(dp,n,mat3(VIEW_MATRIX),yard_mask.w) : NORMAL;
		glossy = specular_grid>0. ? relief(sp,n,mat3(VIEW_MATRIX),yard_mask.w) : NORMAL;
		matte = irradiance*diffuse_ratio*max(dot(flat_n,incident),0.);
		nl = max(dot(glossy,shine),0.);
		energy = irradiance*specular_ratio*nl;
	}
	DIFFUSE_LIGHT += (preview>0. ? yard_tones(matte,ordered) : matte)*(1.-METALLIC)/PI;
	vec3 h = normalize(shine+toward);
	float nh = max(dot(glossy,h),0.);
	float nv = max(dot(glossy,toward),.001);
#else
	DIFFUSE_LIGHT += deck_dither(energy,street_pattern)*(1.-METALLIC)/PI;
	vec3 h = normalize(LIGHT+VIEW);
	float nh = max(dot(NORMAL,h),0.);
	float nv = max(dot(NORMAL,VIEW),.001);
#endif
	float a = max(ROUGHNESS*ROUGHNESS,.003);
	float d = nh*nh*(a*a-1.)+1.;
	float lobe = a*a/(PI*d*d)*.5/max(mix(2.*nl*nv,nl+nv,a),.001);
	vec3 f0 = mix(vec3(.04),ALBEDO,METALLIC);
#ifdef MATERIAL_YARD
	vec3 fresnel = f0+(1.-f0)*pow(1.-max(dot(shine,h),0.),5.);
	vec3 highlight = energy*lobe*fresnel*SPECULAR_AMOUNT*local_light;
	SPECULAR_LIGHT += preview>0. ? yard_tones(highlight,ordered) : highlight;
#else
	vec3 fresnel = f0+(1.-f0)*pow(1.-max(dot(LIGHT,h),0.),5.);
	SPECULAR_LIGHT += deck_dither(energy*lobe*fresnel*SPECULAR_AMOUNT*local_light,street_pattern);
#endif
}
