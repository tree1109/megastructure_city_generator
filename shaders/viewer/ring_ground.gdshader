shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
#include "res://shaders/viewer/roof_light.gdshaderinc"
#define LIVE_ROADS
#include "res://shaders/viewer/ground_routes.gdshaderinc"
instance uniform float industrial;
instance uniform float carpet = 0.; // This mesh is a road, see road_carpet.gd.
varying vec2 cell_position;
instance uniform vec3 bay_origin;
instance uniform vec4 verge_heat = vec4(0.); // The same heat beside a road, at the corners of the bay.
instance uniform float war = 0.; // Broken ground: open soil, heat and silt in COLOR.
instance uniform vec4 plan_temperature;
instance uniform vec4 plan_moisture;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	cell_position = VERTEX.xz;
}

void fragment() {
	vec2 q = world_pos.xz+frame_offset;
	// View-space derivatives. World coordinates kilometres from the origin
	// round neighbouring pixels to one point near the camera: a NaN normal.
	vec3 n = normalize(mat3(INV_VIEW_MATRIX)*cross(dFdy(VERTEX),dFdx(VERTEX)));
	n = n.y<0. ? -n : n;
	if (war>.5) {
		// Craters are too small for flat triangles.
		n = normalize(mat3(INV_VIEW_MATRIX)*NORMAL);
		n = n.y<0. ? -n : n;
	}
	SurfaceSample pixels = surface_sample(vec3(world_pos.x+frame_offset.x,world_pos.y,world_pos.z+frame_offset.y),n,mat3(VIEW_MATRIX));
	bool built = carpet>.5 && int(UV2.y+.5)==5;
	// Kerbs and bridges have upright faces, where the sign of Y is chance.
	if (built && dot(n,(INV_VIEW_MATRIX*vec4(VERTEX,0.)).xyz)>0.) n = -n;
	float s = 1.-n.y;
	float pixel = length(fwidth(q));
	q += (pixels.shift*mat3(VIEW_MATRIX)).xz;
	float erosion = field(q*.058);
	float dirt = mix(field(q*.64),.5,smoothstep(.35,1.4,pixel));
	float grit = mix(cloud_noise(q*11.),.5,smoothstep(.021,.12,pixel));
	float fine = mix(cloud_noise(q*42.),.5,smoothstep(.005,.04,pixel));
	vec2 plan = cell_position+bay_origin.xz;
	Flora flora = land_flora_at(plan,plan_temperature,plan_moisture,plan_patches(plan/64.,64.),q,world_pos.y);
	vec3 scar = war>.5 ? clamp(COLOR.rgb,0.,1.) : vec3(0.);
	float churned = clamp(scar.r+scar.g*.35*dirt,0.,1.)*(1.-.45*scar.b);
	Flora whole = flora;
	flora = war_flora(flora,carpet>.5 ? corner_mix(verge_heat,clamp(cell_position/256.,0.,1.)) : scar.g);
	float rock = smoothstep(.44-flora.barren,.79-flora.barren,erosion*.49+dirt*.42+grit*.12+s*2.2);
	vec3 meadow = mix(flora.low,flora.high,erosion);
	vec3 earth = mix(flora.bare*.37,flora.bare,dirt);
	vec3 color = mix(meadow,earth,rock);
	// Under a sun that never leaves the zenith, only the sky shapes a hollow.
	float hollow = war>.5 ? mix(.34,1.22,smoothstep(.12,.8,COLOR.a))*mix(.62,1.,smoothstep(.62,.97,n.y)) : 1.;
	vec3 clods = flora.bare*(.62+.62*dirt)*(.84+.3*smoothstep(.5,.72,cloud_noise(q*2.3)));
	// Turf in patches, thick in the hollows and thin on the rims.
	float damp = max(scar.b,smoothstep(.55,.2,COLOR.a));
	float drift = patchiness(plan*.045)*.55+patchiness(plan*.17)*.45; // As in ring_skyline.
	float turf = war>.5 ? smoothstep(0.,.45,scar.g)*smoothstep(.36,.66,.26*erosion+.24*dirt+.1*grit+.36+.55*(drift-.45)+.4*damp-.2*scar.r-.5*max(0.,s-.25)) : 0.;
	vec3 mud = mix(flora.bare*.36,whole.low,.4);
	if (war>.5) {
		// Thrown up subsoil is pale and stony, silt at the bottom dark and fine.
		color = mix(color,clods,churned*.6);
		color = mix(color,mud,scar.b*.5);
		color = mix(color,war_turf(.15+.5*dirt+.35*grit),turf);
		color *= mix(hollow,1.,.35*turf);
	}
	color *= .49+.48*grit+.38*fine+.24*dirt;
	vec2 p = cell_position;
	vec2 seams = abs(fract(p/9.+.5)-.5)*9.;
	float joint = 1.-smoothstep(.02,.085+pixel*.3,min(seams.x,seams.y));
	vec3 apron = vec3(.116,.124,.12)*(.39+.51*grit+.31*erosion+.19*dirt-.31*joint);
	color = mix(color,apron,work_pad(p,industrial));
	// Roads have a surface of their own.
	float road = 1e5;
	float aa = max(.035,pixel*.38);
	if (carpet>.5) {
		int kind = int(UV2.y+.5);
		float x = abs(UV.x);
		float half_width = UV2.x;
		vec3 tar = vec3(.056,.064,.067)*(.54+grit*.53+.33*dirt+.22*erosion);
		float wear = smoothstep(.27,.55,fine*.5+dirt*.5);
		float seen = wear*(1.-.93*smoothstep(.13,.88,pixel));
		float broken = smoothstep(.1,.18,fract(UV.y/14.))*(1.-smoothstep(.57,.65,fract(UV.y/14.)));
		road = 0.;
		if (kind==4) {
			// Loose gravel thins out into the ground beside it.
			color = mix(color,earth*.91,1.-smoothstep(.6,3.4,UV.x+erosion*2.-.6));
			road = 1e5;
		} else if (kind==2) color = mix(tar,vec3(.59,.57,.47),seen*.92);
		else if (kind==3) color = mix(tar,vec3(.72,.44,.13),seen*.92);
		else if (kind==5) color = vec3(.33,.33,.30)*(.7+.35*grit);
		else {
			color = tar;
			bool four = kind==0 || kind==7;
			float w = four ? min(abs(x-10.7)+(kind==7 ? 1.-broken : 0.),abs(x-5.45)+(1.-broken)) : abs(x-half_width+.7);
			float s2 = 1.-smoothstep(.09-aa,.16+aa,w);
			float m = four ? 1.-smoothstep(.08-aa,.14+aa,abs(x-.22)) : (1.-smoothstep(.08-aa,.14+aa,x))*broken;
			vec3 middle = four ? vec3(.72,.44,.13) : vec3(.59,.57,.47);
			if (kind!=1) color += (vec3(.59,.57,.47)*s2+middle*m)*seen;
		}
	}
	float cloud = cloud_shade(world_pos)*daylight;
	float radius = length(VERTEX);
	float blend = smoothstep(240.,430.,radius);
	float open = roof_open(world_pos);
	float direct = roof_sun(world_pos);
	local_light = 1.-blend;
	far_sun = roof_direct(open,direct,blend);
	float access = sky_access(open,direct);
	vec2 fill = skylight(access);
	AO = fill.x;
	IRRADIANCE = vec4(0.,0.,0.,fill.y);
	RADIANCE = vec4(0.,0.,0.,mirrored(access,1.));
	float sky = sky_irradiance(daylight,access);
	float sun = max(n.y,0.)*daylight*1.1*cloud_sun(cloud)*direct;
	vec3 remote = shore_tone(world_pos.y)*distant_soil(plan,vec2(road,1e5),radius,sky+sun,industrial,flora);
	if (built) remote = vec3(.2)*(sky+sun);
	if (war>.5) remote = mix(mix(remote,clods*(sky+sun),churned*.3),1.12*war_turf(.35+.4*drift)*(sky+sun),smoothstep(0.,.45,scar.g)*clamp(smoothstep(.15,.7,drift)*.86+.8*damp-.25*scar.r,0.,.92))*.93*mix(hollow,1.,.25);
	remote *= .81+.15*abs(n.z)+.13*patchiness(plan*.006);
	remote *= cloud_fill(cloud*open);
	ALBEDO = color*local_light*mix(vec3(1.),vec3(.26,.32,.41),cloud*direct);
	EMISSION = remote*blend;
	SPECULAR = .5*local_light;
	NORMAL = normalize(mat3(VIEW_MATRIX)*(n+vec3(grit-.5,0.,fine-.5)*.24));
	ROUGHNESS = .93-.32*rock;
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
