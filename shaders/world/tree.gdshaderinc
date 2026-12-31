#include "res://shaders/world/leaf_clump.gdshaderinc"
#include "res://shaders/world/leaf_season.gdshaderinc"
#include "res://shaders/world/leaf_reach.gdshaderinc"
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
#include "res://shaders/viewer/roof_light.gdshaderinc"
// Whole trees in one mesh of unit height. Vertex alpha is 1 on leaves and 0
// on bark, vertex colour already carries the pigment of each part.
varying vec3 pigment;
// Multisampling reads slivers outside their triangle. The first vertex bounds
// what the interpolated pigment may become there.
varying flat vec3 dye;
varying vec3 local_point;
varying float leafy;
varying vec3 world_pos;
varying flat float gain;
#ifdef TREE_SWAP
#include "res://shaders/viewer/lod_ranges.gdshaderinc"
varying flat float close_share; // How far the close mesh has taken over.
varying flat float is_close;
#endif

void vertex() {
	local_point = VERTEX*length(MODEL_MATRIX[1].xyz);
	leafy = COLOR.a;
	gain = UV.y;
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	if (!within_reach(MODEL_MATRIX[3].xz+INSTANCE_CUSTOM.xy,INSTANCE_CUSTOM.z)) VERTEX = vec3(0.);
#ifdef TREE_SWAP
	// The whole tree swaps at once, by the distance to its foot.
	close_share = 1.-lod_fade(TREE_FADE,distance(MODEL_MATRIX[3].xyz,CAMERA_POSITION_WORLD));
	is_close = INSTANCE_CUSTOM.w;
	if (is_close>.5 ? close_share<=0. : close_share>=1.) VERTEX = vec3(0.);
#endif
	float own = fract(sin(dot(floor(MODEL_MATRIX[3].xz),vec2(.129898,.78233)))*437.585);
	pigment = leaf_season(pow(COLOR.rgb,vec3(2.2)),UV.x,own);
	dye = pigment;
}

vec3 leaf_far(vec3 color, float up, float side, float shade, float direct, float open) {
	float sky = sky_irradiance(daylight,sky_access(open,direct));
	float sun = up*daylight*1.1*cloud_sun(shade)*direct;
	color *= LEAF_LIGHT*(sky*vec3(.68,.85,1.)+sun*vec3(1.,.93,.78))*(.875+.15*side);
	return color*cloud_fill(shade*open);
}

void fragment() {
	SurfaceSample pixels = surface_sample(world_pos,NORMAL*mat3(VIEW_MATRIX),mat3(VIEW_MATRIX));
#ifdef TREE_SWAP
	if (close_share>0. && close_share<1.) {
		float grain = fract(52.9829189*fract(dot(floor(FRAGCOORD.xy),vec2(.06711056,.00583715))));
		if ((grain<close_share)!=(is_close>.5)) discard;
	}
#endif
	// Clusters are metres wide here, and fade to flat pigment with distance.
	float pixel = length(fwidth(local_point));
	float leaves = .5;
	if (pixel<.75) leaves += .55*(clump(local_point*1.3+40.)-.5)*(1.-smoothstep(.25,.75,pixel));
	if (pixel<.24) leaves += .45*(clump(local_point*4.2+40.)-.5)*(1.-smoothstep(.08,.24,pixel));
	vec3 color = clamp(pigment,dye*.5,dye*2.)*(1.+(leaves-.5)*mix(.45,.95,leafy));
	if (!FRONT_FACING) NORMAL = -NORMAL;
	// Converge on the light of the skyline before it takes over.
	float blend = eye.z*smoothstep(120.,380.,length(VERTEX));
	float shade = cloud_shade(world_pos)*daylight;
	float direct = roof_sun(world_pos);
	float open = roof_open(world_pos);
	local_light = 1.-blend;
	far_sun = roof_direct(open,direct,0.);
	vec2 fill = skylight(sky_access(open,direct));
	AO = fill.x;
	IRRADIANCE = vec4(0.,0.,0.,fill.y);
	if (blend>0.) {
		vec3 n = mat3(INV_VIEW_MATRIX)*normalize(NORMAL);
		EMISSION = blend*leaf_far(color*gain,max(n.y,0.),abs(n.z),shade,direct,open);
	}
	ALBEDO = color*local_light*(1.-.64*shade*direct);
	// The star stands at the zenith, so steep leaves lie almost along its rays.
	// Read their shadow slightly outside the crown, or they shade themselves.
	LIGHT_VERTEX = VERTEX+pixels.shift+NORMAL*.45+(VIEW_MATRIX*vec4(0.,1.,0.,0.)).xyz*.9;
	ROUGHNESS = .93;
	SPECULAR = .25*local_light;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
