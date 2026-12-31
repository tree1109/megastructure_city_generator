shader_type spatial;
#include "res://shaders/viewer/ring_clouds.gdshaderinc"
#include "res://shaders/viewer/city_lod.gdshaderinc"
#include "res://shaders/world/facade.gdshaderinc"
#include "res://shaders/viewer/lod_ranges.gdshaderinc"
#include "res://shaders/viewer/roof_shade.gdshaderinc"
uniform float rain = 0.;
#ifdef MATERIAL_YARD
uniform float texels_per_metre = 0.;
uniform float dither_strength : hint_range(0.,1.) = 0.;
uniform float original_share = 0.;
#endif
instance uniform float trim = 0.; // Thin parts, see trim() in fittings.gd.
// Finish.OXIDIZED. Two cladding plates per 13.3 m core wall sector.
const int OXIDIZED = 10;
const vec2 PLATE = vec2(6.65,4.);
// Finish.PANE. From afar a pane hides the room behind it. Close by it is gone.
const int PANE = 11;
const float RECESS = .24; // As in facade.gd.

varying vec3 world_pos;
varying vec3 world_normal;
varying vec3 ink;
varying flat vec4 surface;
varying vec2 local_uv;
varying vec3 wall; // Position on a building, in the frame of facade.gdshaderinc.
varying vec3 sight; // From the eye, in the same frame.
varying flat vec4 facade_lines;
varying flat vec4 facade_counts;
varying flat vec3 facade_look;
varying flat vec3 facade_width; // Width along X and Z, height of a storey.
varying flat vec3 eye;

void vertex() {
	eye = MAIN_CAM_INV_VIEW_MATRIX[3].xyz;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	ink = OUTPUT_IS_SRGB ? COLOR.rgb : pow(COLOR.rgb, vec3(2.2));
	// Finish index, liquid exposure, historical wear and plant cover.
	surface = UV2.x>1. ? vec4(0.,UV2.x-2.,UV2.y,COLOR.a) : INSTANCE_CUSTOM;
	// The paving packs its finish and the exposure into one number below zero.
	if (UV2.x<-.5) surface = vec4(floor(-UV2.x-.999),max(0.,fract(-UV2.x-.999)-.001)/.9,UV2.y,COLOR.a);
	local_uv = UV;
	wall = vec3(0.);
	sight = vec3(0.);
	Facade f = facade_none();
	facade_width = vec3(1.);
	if (UV2.x<=1. && UV2.x>=-.5 && surface.r>=2048.) {
		int facing;
		f = facade_box(surface,COLOR.a,VERTEX,wall,facing);
		surface.gb = facade_weather(surface.g);
		vec3 scale = vec3(length(MODEL_MATRIX[0].xyz),length(MODEL_MATRIX[1].xyz),length(MODEL_MATRIX[2].xyz));
		facade_width = vec3(abs(facade_turn(facing,scale.xz)),scale.y/f.look.y);
		sight = (world_pos-eye)*mat3(MODEL_MATRIX)/scale;
		sight = vec3(facade_turn(facing,sight.xz),sight.y).xzy;
	}
	facade_lines = f.lines;
	facade_counts = f.counts;
	facade_look = f.look;
	if (UV2.x<=1. && UV2.x>=-.5) surface.r = mod(surface.r,64.);
	if (surface.r==float(PANE)) {
		wall = VERTEX;
		if (NORMAL.z<.5) wall.z = 9.; // Only seen from outside.
		facade_width = vec3(length(MODEL_MATRIX[0].xyz),0.,length(MODEL_MATRIX[1].xyz));
	}
	if (surface.r==7.) local_uv.x *= 6.2831853*length(MODEL_MATRIX[0].xyz);
	if (surface.r==float(OXIDIZED)) {
		// Metres along each face, including diagonal walls. The sector
		// phase is unchanged by a 4096 m rebase or a doorway splitting a wall.
		vec3 axis = MODEL_MATRIX[2].xyz;
		vec2 cell = mod(floor((MODEL_MATRIX[3].xz+128.)/256.),16.);
		float phase = dot(cell,vec2(17.,43.))+round(dot(normalize(axis).xz,vec2(37.,65.)));
		float u = abs(NORMAL.x)>.5 ? VERTEX.z*length(axis) : VERTEX.x*length(MODEL_MATRIX[0].xyz);
		local_uv = vec2(u+phase*PLATE.x,world_pos.y);
	}
}

float hash2(vec2 p) {
	vec3 a = fract(vec3(p.xyx) * .1031);
	a += dot(a, a.yzx + 33.33);
	return fract((a.x + a.y) * a.z);
}

float grain(vec2 p) {
	vec2 a = floor(p);
	vec2 t = smoothstep(vec2(0.), vec2(1.), fract(p));
	return mix(mix(hash2(a), hash2(a + vec2(1,0)), t.x),
		mix(hash2(a + vec2(0,1)), hash2(a + 1.), t.x), t.y);
}

#ifdef MATERIAL_YARD
#include "res://shaders/viewer/surface_pixels.gdshaderinc"
#include "res://shaders/viewer/material_light.gdshaderinc"
#endif
#include "res://shaders/viewer/roof_light.gdshaderinc"

// Replace an octave with its average before it falls below two pixels.
float octave(vec2 q, vec2 rate, vec2 footprint) {
	vec2 w = rate*footprint;
	return mix(grain(q*rate),.5,smoothstep(.22,.75,max(w.x,w.y)));
}

// Anti-aliased joints with a distance fade to keep distant windows stable.
float joint(vec2 uv, float width) {
	vec2 dist = abs(fract(uv+.5)-.5);
	vec2 aa = max(fwidth(uv), vec2(.0001));
	vec2 line = (1.-smoothstep(vec2(width)-aa,vec2(width)+aa,dist))*(1.-smoothstep(.08,.45,aa));
	return max(line.x,line.y);
}

// Old glass, told apart by the place of its window in the plan, so that every
// distance finds the same panes missing.
vec3 cold_glass(vec2 plan, float height, float wear) {
	float pane = hash2(floor(vec2(plan.x+plan.y*1.7,height)+.137));
	return vec3(.024,.031,.034)*(.5+pane)*step(.05+wear*.44,pane)+vec3(.004,.005,.006);
}

void fragment() {
	bool flat_top = world_normal.y > .85;
	vec2 plane = world_pos.xz+frame_offset;
	vec2 q = abs(world_normal.y) > .7 ? plane : vec2(plane.x+plane.y,world_pos.y);
	// Lofted columns carry their unrolled girth so textures wrap round them.
	if (local_uv.x>5. && abs(world_normal.y)<.7) q.x = local_uv.x;
	int type = int(surface.r+.5);
	bool close_detail = type>=32;
	bool local_detail = (type&16)!=0;
	type = type & 15;
	if (type==OXIDIZED) q = abs(world_normal.y)>.7 ? mod(plane,4096.) : local_uv;
	bool facade = type==8 || type==9;
	bool wing = type==9;
	if (facade) type = 0;
	if (type==7) {
		// CylinderMesh sides occupy the first half of the UV strip.
		if (abs(world_normal.y)<.7) q.x = local_uv.x;
		type = 1;
	}
	float water = surface.g;
	float wear = surface.b;
	float moss = surface.a;
	vec2 px = fwidth(q);
	float pixel = length(px);
	// Take derivatives before snapping the material. Retire subpixel cells.
	float span = max(px.x,px.y);
	vec3 n = normalize(world_normal);
#ifndef MATERIAL_YARD
	float texels_per_metre = world_surface_style.x;
	float dither_strength = world_surface_style.y;
#endif
	float density = max(texels_per_metre,1.);
	float blocks = 1.-smoothstep(.35,1.,span*density);
	vec2 pattern = vec2(bayer_threshold(q),dither_strength*(1.-smoothstep(.4,1.,span*32.)));
#ifdef MATERIAL_YARD
	float preview = step(original_share,SCREEN_UV.x);
	float light_grid = shadow_grid*preview;
	blocks *= preview;
#else
	float light_grid = texels_per_metre;
	street_pattern = pattern;
#endif
	LIGHT_VERTEX = light_grid>0. ? (VIEW_MATRIX*vec4(pixel_point(world_pos,n,light_grid,span),1.)).xyz : VERTEX;
	if (texels_per_metre==0.) blocks = 0.;
	vec2 cell = floor(q*density);
	q = mix(q,(cell+.5)/density,blocks);
	float broad = octave(q,vec2(.31),px);
	float patches = octave(q,vec2(1.8),px);
	float grit = mix(grain(q*18.),.5,smoothstep(.016,.082,pixel));
	float fine = mix(grain(q*64.),.5,smoothstep(.004,.024,pixel));
	float streaks = octave(q,vec2(3.8,.17),px)*.65 + octave(q,vec2(14.,.39),px)*.35;
	float seam = joint(q/vec2(8.,4.),.003);
	float stain = smoothstep(.43,.81,streaks*.66+broad*.34);
	vec2 plan = mod(plane,4096.);
	float macro = cloud_noise(plan*.017)*.54+cloud_noise(plan*.075)*.32+cloud_noise(plan*.22)*.14;
	// Planted slabs carry a green tint. Only their top face grows anything.
	bool meadow = type==0 && ink.g>1.3*max(ink.r,ink.b);
	Facade building = Facade(facade_lines,facade_counts,facade_look);
	float glass = 0.;
	vec3 ink_lod = meadow ? vec3(.138,.175,.175) : ink;
	vec3 color = ink_lod*(.46+.34*broad+.26*patches+.26*grit+.18*fine);
	float rough = .84;
	float metal = 0.;
	float bump = .032;
	if (type==3) {
		// Cold panes, interrupted by oxidised mullions and missing glass.
		vec2 grid = local_uv*vec2(4.,1.);
		float pane = hash2(floor(grid)+floor(world_pos.xz*.01));
		float bar = joint(grid,.035);
		color = mix(ink*(.38+pane),vec3(.021,.026,.028),bar);
		color *= mix(1.,.1,step(pane,.05+wear*.44));
		rough = mix(.28+.32*stain,.86,bar);
		metal = .38;
		bump = .009;
	} else if (type==OXIDIZED) {
		// Rain collects at the joins, exposing irregular areas of dark
		// steel and long oxide runs beneath the horizontal laps.
		vec2 plate = q/PLATE;
		vec2 edge = abs(fract(plate+.5)-.5)*PLATE;
		float rim_wear = (1.-smoothstep(.03,.42,min(edge.x,edge.y)))*(1.-smoothstep(.16,.68,pixel));
		float run = smoothstep(.42,.76,streaks)*(.38+.62*fract(plate.y));
		float bloom = octave(q,vec2(.071,.042),px);
		float corrosion = smoothstep(.39,.65,.34*bloom+.26*broad+.16*patches+.14*streaks+.10*grit
			+.13*rim_wear+.14*run+.06*wear);
		float variation = hash2(floor(plate));
		vec3 steel = vec3(.112,.140,.129)*(.5+2.*ink.r);
		vec3 oxide = ink*mix(vec3(.48,.38,.32),vec3(1.92,1.42,.99),patches*.42+bloom*.58);
		color = mix(steel,oxide,corrosion)*(.58+.22*variation+.28*grit+.20*fine+.15*streaks);
		float weld = joint(plate,.006);
		float bolt = length(vec2(edge.x-.14,fract(q.y)-.5));
		float head = (1.-smoothstep(.05-pixel*.5,.065+pixel*.5,bolt))*(1.-smoothstep(.045,.14,pixel));
		color *= 1.-.57*weld-.19*run+.32*head;
		metal = mix(.68,.13,corrosion);
		rough = mix(.45,.88,corrosion)-.16*rain;
		bump = .04+.075*corrosion;
	} else if (type==1 || type==5 || type==6) {
		float rust = smoothstep(.64-.09*wear,.87,broad*.38+grain(q*.055)*.49+patches*.13);
		color = mix(color,vec3(.14,.058,.027)*(.55+fine),rust);
		metal = .64-.47*rust;
		rough = .42+rust*.42;
		if (type==5) color *= .66+.31*mix(smoothstep(.0,.28,fract(q.y*5.)),.86,smoothstep(.2,.7,px.y*5.));
	} else if (type==4) {
		color *= .24+.76*smoothstep(.17+wear*.32,.56,patches*.37+fine*.63);
	} else {
		float dirt = mix(stain,broad,flat_top ? 1. : .18);
		if (type==0) {
			float pour = grain(q*vec2(.035,.012));
			color = ink_lod*(.80+.19*pour+.085*broad+.065*grit);
			color *= (1.-.17*seam)*(1.-dirt*(.11+.18*wear));
			bump = .012;
		}
		// Same field and pigments as ring_skyline, so patches of growth keep
		// their shape when a bay streams in. Small noise only frays the rims.
		float colonies = flat_top ? macro*.78+broad*.13+patches*.09 : .76*grain(q*vec2(.07,.028))+.24*dirt;
		if (meadow && flat_top) {
			vec3 growth = mix(vec3(.022,.058,.033),vec3(.21,.245,.092),smoothstep(.26,.84,macro+.10*(broad-.5)));
			float spread = smoothstep(.29,.64,macro+.15*cloud_noise(plan*.009)-.08+.16*(patches-.5));
			color = mix(color,growth*(.62+.34*patches+.42*grit),.92*spread);
		}
		color = mix(color,vec3(.054,.078,.032),moss*smoothstep(.43,.74,colonies));
		if (flat_top) {
			float wet = clamp(.09+water*.52+rain*.51,0.,1.);
			float puddle = broad*.49+patches*.25+grit*.045+wet*.32;
			float fade = min(.085,fwidth(puddle)*.44);
			float pool = smoothstep(.72-fade,.76+fade,puddle);
#ifdef MATERIAL_YARD
			// The low strip by the lamp holds water even between showers.
			if (type==2 && water>.99) pool = max(pool,smoothstep(.21,.39,puddle-.06));
#endif
			color *= 1.-.22*wet-.36*pool;
			rough = mix(.81-.36*wet,.13+.12*rain,pool);
			metal = pool*.21;
			bump *= 1.-.92*pool;
		}
	}
	if (facade_look.y>0. && abs(world_normal.y)<.1) {
		// Panes sit a hand's breadth behind the wall, so that looking along it
		// shows the side of the opening instead of the glass.
		Bays bays = facade_bays(building,wall);
		vec2 grid = bays.at;
		vec2 aa = bays.aa;
		bool faces = facade_faces(wall);
		vec3 form = facade_form(building);
		vec2 bay = vec2((faces ? facade_width.x : facade_width.y)*bays.pitch,facade_width.z);
		vec3 ray = faces ? sight : sight.zyx;
		vec2 slip = ray.xy/max(abs(ray.z),.05)*RECESS/bay;
		float open = facade_open(building,bays,grid);
		vec2 behind = grid+slip;
		// A pane belongs to the opening in front of it.
		float seen = floor(behind)==floor(grid) ? facade_open(building,bays,behind) : 0.;
		glass = min(open,mix(seen,open,smoothstep(.1,.3,aa.x)));
		float mullion = 1.-clamp((.065/bay.x-abs(fract(behind.x)-.5))/aa.x+.5,0.,1.)*(1.-smoothstep(.05,.2,aa.x));
		vec3 along = cross(vec3(0.,1.,0.),world_normal)*(faces ? sign(wall.z) : -sign(wall.x));
		float side = fract(grid.x)-.5;
		float reach = -side*bay.x+sign(side)*.6;
		float rise = (.5*(form.y+form.z)-fract(grid.y))*bay.y;
		vec3 cold = cold_glass(plan+along.xz*reach,world_pos.y+rise,wear);
		cold = mix(vec3(.06,.075,.074),cold,mullion);
		color *= facade_tone(building,wall);
		color = mix(color,color*.55,open-glass);
		color = mix(color,cold,glass);
		rough = mix(rough,.34,glass*mullion);
		metal = mix(metal,.38,glass);
		bump *= 1.-.8*glass;
	}
	if (type==PANE) {
		vec3 along = cross(vec3(0.,1.,0.),world_normal);
		float reach = -wall.x*facade_width.x+sign(wall.x)*.6;
		color = cold_glass(plan+along.xz*reach,world_pos.y-wall.y*facade_width.z,wear);
		rough = .34;
		metal = .38;
		bump = .002;
	}
	// A few distinct tones in the worn paint, without banding the sky or light.
	if (blocks>0. && type!=PANE && type!=3 && glass==0.) {
		float tone = .55*hash2(cell)+.45*grit;
		color *= 1.+blocks*(floor(tone*5.)-2.)*.105;
	}
	bool rim = UV2.x>1. && abs(local_uv.x-1.)<.1 && abs(world_normal.y)<.01;
	float edge_light = rim ? deck_edge(plan,world_normal,local_uv.y) : 1.;
	color *= edge_light;
	float shade = cloud_shade(world_pos)*daylight;
	// The closest point of a merged bay is at least 512 m away. Complete
	// the hand-off earlier, even when neighbouring bays change on different ticks.
	float range_m = distance(world_pos,eye);
	float blend = lod_fade(LIT_FADE,range_m);
	local_light = 1.-blend;
	ALBEDO = color*local_light;
	METALLIC = metal;
	ROUGHNESS = rough;
	// The cascades end at 440 m. Hand over to the roof map before they fade.
	vec3 probe = world_pos+vec3(world_normal.x,0.,world_normal.z)*8.;
	float remote = lod_fade(ROOF_FADE,range_m);
	float direct = roof_sun(probe);
	vec2 visibility = roof_visibility(probe);
	float open = visibility.x;
	far_sun = roof_direct(open,direct,remote)*cloud_sun(shade);
	float access = structure_access(visibility,direct,world_normal.y);
	vec2 fill = skylight(access*wall_light(world_normal));
	AO = fill.x;
	IRRADIANCE = vec4(0.,0.,0.,fill.y);
	RADIANCE = vec4(0.,0.,0.,mirrored(access,rough));
	float sky = sky_irradiance(daylight,access);
	float sun = max(world_normal.y,0.)*daylight*1.1*cloud_sun(shade)*direct;
	vec3 pigment = wing ? ink_lod*pow(.76,2.2) : ink_lod;
	// Match the underside concrete of the merged skyline (#627076).
	// The shade behind lost sheets stays dark.
	if (UV2.x>1. && world_normal.y<-.85 && ink.g>.066) pigment = vec3(.122,.164,.183);
	vec3 stone = city_fill(pigment,sky,sun);
	if (facade && abs(world_normal.y)<.1) stone *= city_wall(facade_glass(building,wall),world_normal)*facade_tone(building,wall);
	if (UV2.x>1. && flat_top) {
		stone = city_fill(vec3(.122,.164,.183),sky,sun)*(.52+.56*macro);
		if (meadow) {
			vec3 growth = mix(vec3(.022,.058,.033),vec3(.21,.245,.092),smoothstep(.26,.84,macro));
			float spread = smoothstep(.29,.64,macro+.15*cloud_noise(plan*.009)-.08);
			stone = mix(stone,growth*(.35*sky+sun),.92*spread*mix(.35,1.,open));
		}
	}
	if (rim) stone = city_fill(vec3(.122,.164,.183),sky,sun)*edge_light;
	stone *= city_finish(vec3(plan.x,world_pos.y,plan.y),world_normal,range_m,true);
	EMISSION = stone*blend*cloud_fill(shade*open);
	SPECULAR = .5*local_light;
	NORMAL_MAP = vec3(.5+bump*(grit-.5),.5+bump*(fine-.5),1.);
#ifdef MATERIAL_YARD
	yard_mask = vec4(preview,pattern.x,span,bump);
#endif
	// Keep opaque depth and remove minor silhouettes progressively instead
	// of erasing a whole 256 m block on the same frame.
	if (type==PANE && wall.z>1.) discard;
	if (local_detail || close_detail || type==3 || type==PANE) {
		float drop = local_detail ? lod_fade(LOCAL_FADE,range_m) : blend;
		if (close_detail) {
			vec3 away = min(abs(world_pos-eye),vec3(range_m));
			drop = max(drop,max(lod_fade(CLOSE_FADE,length(away.xz)),lod_fade(CLOSE_DROP,away.y)));
		}
		if (trim>.5) drop = max(drop,lod_fade(TRIM_FADE,range_m));
		if (type==PANE) drop = 1.-lod_fade(PANE_FADE,range_m);
		float threshold = fract(52.982*fract(dot(floor(FRAGCOORD.xy),vec2(.06711,.00584))));
		if (threshold<drop) discard;
	}
}
