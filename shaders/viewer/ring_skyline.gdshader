shader_type spatial;
render_mode cull_disabled, unshaded;
#include "res://shaders/viewer/ground_routes.gdshaderinc"
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/city_lod.gdshaderinc"
#include "res://shaders/viewer/lod_ranges.gdshaderinc"
#include "res://shaders/world/facade.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
#include "res://shaders/viewer/view_distance.gdshaderinc"
uniform float horizon_ready = 0.;
uniform vec4 plan_temperature;
uniform vec4 plan_moisture;
uniform sampler2D occupied : filter_nearest, repeat_disable;
// Old quarters come in blocks of four by four bays of one storey. A bit for
// every bay whose storey is drawn nearer, or -1 for the page itself.
instance uniform int near_bays = -1;
// Nobody draws the houses, not even close by.
uniform bool quarters_painted = false;
#include "res://shaders/world/leaf_season.gdshaderinc"
#include "res://shaders/world/leaf_reach.gdshaderinc"
// Seen from high above, pages end in the mean colour of the ring instead.
uniform float lift : hint_range(0.,1.) = 0.;
uniform vec3 lift_ink;
uniform float lift_edge = 1.;
#include "res://shaders/viewer/ring_map.gdshaderinc"
uniform float lift_rim = 0.; // Pages blend into the map around them.
uniform float fresh = 1.; // A new page grows out of the map.
uniform float lift_air = 0.; // Share of the air below the observer.
varying float bulge; // Upward part of a rounded crown, negative elsewhere.
varying vec3 view_point;
varying vec3 tint;
// Multisampling reads slivers outside their triangle. The first vertex bounds
// what the interpolated pigment may become there.
varying flat vec3 dye;
varying vec3 world_pos;
varying vec3 metre;
varying vec2 face;
varying vec3 wall; // Position on a building, in the frame of facade.gdshaderinc.
varying flat vec4 facade_lines;
varying flat vec4 facade_counts;
varying flat vec3 facade_look;

// Small houses that are too far away to be drawn: light and dark roofs with
// lanes between them, down to their mean where a pixel holds several.
float quarter_tone(vec2 q) {
	vec2 w = q+vec2(patchiness(q*.012),patchiness(q.yx*.014+7.))*44.;
	vec2 grain = max(fwidth(w),vec2(.01));
	float blur = smoothstep(3.,11.,max(grain.x,grain.y));
	vec2 lot = w/vec2(12.5,10.5);
	vec2 id = floor(lot);
	float roof = fract(sin(dot(id,vec2(12.9898,78.233)))*43758.5453);
	vec2 rim = abs(fract(lot)-.5);
	float gap = smoothstep(.40,.47,max(rim.x,rim.y));
	vec2 way = abs(fract(w/vec2(63.,42.)+.5)-.5)*vec2(63.,42.);
	float lane = 1.-smoothstep(2.,3.6,min(way.x,way.y));
	return mix(mix(mix(.78,1.34,roof),.62,gap),.56,lane)*(1.-blur)+.93*blur;
}

void vertex() {
	// A whole triangle has one owner. Collapse hidden faces before rasterization.
	// Trees carry their canopy tile in the fraction and stay beyond its reach.
	// Buildings keep part of their facade there.
	ivec2 bay = ivec2(UV);
	bool taken = near_bays<0 ? texelFetch(occupied,bay,0).r>.5 : ((near_bays>>((bay.x&3)+(bay.y&3)*4))&1)!=0;
	if (taken && UV2.x<0. && fract(UV.x)>0.) {
		ivec2 tile = ivec2(floor(UV*8.));
		taken = within_reach(MODEL_MATRIX[3].xz+(vec2(tile)+.5)*32.,tile_reach(tile));
	}
	if (taken) VERTEX = vec3(0.);
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	metre = VERTEX;
	face = UV2;
	wall = vec3(0.);
	Facade f = facade_none();
	if (UV2.x>2.5) f = facade_corner(UV2,fract(UV),wall);
	facade_lines = f.lines;
	facade_counts = f.counts;
	facade_look = f.look;
	view_point = (MODELVIEW_MATRIX*vec4(VERTEX,1.)).xyz;
	tint = pow(COLOR.rgb,vec3(2.2));
	bulge = -1.;
	if (UV2.x<-.5 && UV2.x>-1.5) {
		tint = leaf_season(tint,floor(UV2.y),COLOR.a);
		if (fract(UV2.y)>0.) bulge = (fract(UV2.y)-.05)/.9;
	}
	dye = tint;
}

void fragment() {
	vec3 normal = normalize(cross(dFdy(view_point),dFdx(view_point)));
	vec3 n = mat3(INV_VIEW_MATRIX)*normal;
	// Orient both windings towards the observer, including slab undersides.
	if (dot(normal,view_point)>0.) n = -n;
	// Border skirts continue the ground they hang from.
	if (face.x< -2.5) n = vec3(0.,1.,0.);
	float up = bulge<0. ? max(n.y,0.) : min(bulge,1.);
	vec3 tint_lod = clamp(tint,dye*.6,dye*1.6);
	// Leave the wall before sampling, or its own roof shades the facade.
	vec3 probe = world_pos+vec3(n.x,0.,n.z)*8.;
	vec2 visibility = roof_visibility(probe);
	float open = visibility.x;
	float direct = roof_sun(probe);
	float access = face.x>=0. ? structure_access(visibility,direct,n.y) : sky_access(open,direct);
	float sky = sky_irradiance(daylight,access);
	float shade = cloud_shade(world_pos)*daylight;
	float sun = up*daylight*1.1*cloud_sun(shade)*direct;
	// Distant crowns share the darker pigment of the streamed foliage.
	if (face.x< -.5 && face.x> -1.5) tint_lod *= .55*LEAF_LIGHT;
	vec3 stone = city_fill(tint_lod,sky,sun);
	float range_m = length(view_point);
	// Dark recesses, sunlit concrete ribs and unlit strips at city scale.
	Facade building = Facade(facade_lines,facade_counts,facade_look);
	float glass = facade_glass(building,wall);
	vec3 course = facade_tone(building,wall);
	if (face.x< -1.5) {
		vec2 d = roads_at(metre.xz);
		Flora flora = land_flora_at(metre.xz,plan_temperature,plan_moisture,plan_patches(metre.xz/64.,64.),metre.xz,metre.y);
		flora = war_flora(flora,face.y);
		ivec2 cell = clamp(ivec2(metre.xz/256.),ivec2(0),ivec2(15));
		stone = shore_tone(metre.y)*distant_soil(metre.xz,d,range_m,sky+sun,works_grid[cell.y*16+cell.x],flora);
		if (face.y>0.) {
			float marks = mix(1.,war_marks(metre.xz,face.y,length(fwidth(metre.xz))*.7),smoothstep(22.,40.,min(d.x,d.y)));
			// The turf of the near ground: thick in the bowls, thin on the rims.
			float drift = patchiness(metre.xz*.045)*.55+patchiness(metre.xz*.17)*.45;
			float turf = smoothstep(0.,.45,face.y)*clamp(smoothstep(.15,.7,drift)*.86+1.3*(1.-marks),0.,.92);
			turf *= smoothstep(9.,20.,min(d.x,d.y));
			stone = mix(stone,1.12*war_turf(.35+.4*drift)*(sky+sun),turf)*.87*mix(marks,1.,.3*turf);
		}
	} else if (face.x>2.5 && abs(n.y)<.1) {
		stone *= city_wall(glass,n)*course;
	} else if (face.x>.5 && face.x<2.5) {
		vec2 q = metre.xz;
		float growth_field = patchiness(q*.017)*.54+patchiness(q*.075)*.32+patchiness(q*.22)*.14;
		if (up>.8) {
			vec2 st = mod(q,256.)-128.;
			int roads = int(floor(face.y/64.));
			// Bits 4 and 5 widen an axis to an arterial, bit 6 is a circle.
			float avenue = 64.;
			if ((roads & (st.x>0.?1:2))!=0) avenue = abs(st.y)-((roads&16)!=0?4.:0.);
			if ((roads & (st.y<0.?8:4))!=0) avenue = min(avenue,abs(st.x)-((roads&32)!=0?4.:0.));
			if ((roads&64)!=0) avenue = length(st)<10. ? 64. : min(avenue,length(st)-15.);
			float roadside = smoothstep(6.,10.,avenue);
			stone *= (.52+.56*growth_field)*mix(.48,1.,roadside);
			int quarter = (st.x>0.?1:0)+(st.y>0.?2:0);
			float painted = quarters_painted ? 1. : lod_fade(QUARTER_FADE,range_m);
			if ((roads&(128<<quarter))!=0 && painted>0.) stone *= mix(1.,quarter_tone(q),roadside*painted);
			if (face.x>1.5) {
				vec3 growth = mix(vec3(.022,.058,.033),vec3(.21,.245,.092),smoothstep(.26,.84,growth_field));
				float spread = smoothstep(.29,.64,growth_field+.15*patchiness(q*.009)-.08);
				stone = mix(stone,growth*(.35*sky+sun),.92*spread*mix(.35,1.,open)*roadside);
			}
		} else if (abs(n.y)<.01 && face.y>7.) {
			stone *= deck_edge(q,n,mod(face.y,64.)-8.);
		}
	}
	stone *= city_finish(metre,n,range_m,face.x>=0.);
	stone *= cloud_fill(shade*open);
	ALBEDO = distant_air(stone,daylight,range_m,lift);
#ifdef DISSOLVE
	float radius = length(world_pos.xz-INV_VIEW_MATRIX[3].xz);
	if (skyline_pixel(FRAGCOORD.xy)<skyline_share(radius,horizon_ready,fresh,lift_rim)) discard;
	if (page_dissolved(FRAGCOORD.xy,radius,lift_rim,lift_edge)) discard;
#endif
	if (map_on) {
		// From high up the pages lie under the same air as the map.
		ALBEDO = mix(ALBEDO,map_air(stone,daylight,lift_air,(INV_VIEW_MATRIX[3].y-world_pos.y)/range_m),lift);
		float melt = lift_rim*max(1.-fresh,max(1.-lift_edge,smoothstep(5500.,10000.,length(world_pos.xz-INV_VIEW_MATRIX[3].xz))));
		if (melt>0.) {
			float known;
			vec4 ground = map_ground(world_pos.xz,range_m*.0014,known);
			vec3 ink = map_lit(mix(lift_ink,map_pigment(ground,range_m*.0014),known),daylight);
			vec3 near = distant_air(ink,daylight,range_m,lift);
			ALBEDO = mix(ALBEDO,mix(near,map_air(ink,daylight,lift_air,(INV_VIEW_MATRIX[3].y-world_pos.y)/range_m),lift),melt);
		}
	}
}
