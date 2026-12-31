#[compute]
#version 450
// Clouds as volumes. A quarter of the half resolution pixels is marched per frame. Low clouds, storms and the middle
// layer share one march. The star stands overhead, so the shadow inside a
// cloud follows from the water straight above a point.
layout(local_size_x=8,local_size_y=8) in;
#include "cloud_block.glslinc"
layout(set=0,binding=1) uniform sampler2D depth_map;
layout(set=0,binding=2) uniform sampler2D column_map;
layout(set=0,binding=3) uniform sampler3D billows;
layout(set=0,binding=4) uniform sampler2D map_b;
layout(set=0,binding=8) uniform sampler2DArray roof_map; // Highest surface in 8 m columns.
layout(set=0,binding=7) uniform sampler2D map_c; // Fog all day, at dawn, floor, depth.
layout(rgba16f,set=0,binding=5) uniform restrict writeonly image2D target; // Light, cover.
layout(rg32f,set=0,binding=6) uniform restrict writeonly image2D range; // Cloud and scene distance.
#define PHASE(i) b.phase[i].xy
#define OTHER(i) b.phase[i].zw
#define FADE b.state.x
#include "cloud_shape.gdshaderinc"
const int STEPS = 64;
const int MIST_STEPS = 12;
// One bit per storm in the shared 24-entry weather block. Never evict a
// cloud because another storm's broad anvil bound crosses this ray.
const float STORM_RANGE = 5.2;
const float LENS = 4300.; // Match CloudView.LENS.
const vec3 BIG = vec3(3000.,2500.,3000.);
const vec3 SMALL = vec3(750.,620.,750.);
const float SIGMA = .028; // Extinction of dense cloud per metre.

float billows_at = .5; // Lumps at the last sampled point.
uint candidates = 0u;

vec4 billow(vec3 p) {
	// Two sizes with unrelated ratios. Wrapped offsets keep precision.
	vec3 o = vec3(b.drift.x,0.,b.drift.y);
	vec4 a = textureLod(billows,p/BIG+o,0.);
	vec4 c = textureLod(billows,p.zyx/SMALL+o.zyx*4.,0.);
	vec4 v = vec4(a.r,c.g,a.b,c.r);
	if (FADE>0.) {
		o = vec3(b.drift.z,0.,b.drift.w);
		a = textureLod(billows,p/BIG+o,0.);
		c = textureLod(billows,p.zyx/SMALL+o.zyx*4.,0.);
		v = mix(v,vec4(a.r,c.g,a.b,c.r),FADE);
	}
	return v;
}

float edge_fade(float z) {
	return smoothstep(0.,24.,min(z-b.edge.x,b.edge.y-z));
}

// Height of the lenses over a place, 0 to 1. Few stand together, of many sizes,
// drawn out across the wind.
float lens(vec2 p, float wave) {
	vec2 c = floor(p);
	float best = -1.;
	for (int j=-1; j<=1; j++) for (int i=-1; i<=1; i++) {
		vec2 g = c+vec2(float(i),float(j));
		vec2 k = mod(g,1024.);
		if (shape_hash(k+77.)>.16+.34*wave) continue;
		vec2 q = p-g-.15-.7*vec2(shape_hash(k),shape_hash(k+331.));
		q = vec2(dot(q,b.high.xy),dot(q,vec2(-b.high.y,b.high.x)));
		q.x += .35*q.y*q.y; // Tips trail downwind.
		float size = mix(.30,.85,shape_hash(k+513.));
		best = max(best,1.-length(q*vec2(2.1,1.))/size);
	}
	return best;
}

// Metres inside a low cloud, negative outside.
float low_cloud(vec3 p, out float form, out float tall, out float up) {
	vec4 c = textureLod(column_map,(p.xz-b.column.xy)/(b.column.z*b.column.w),0.);
	form = c.w;
	tall = max(c.y,60.);
	up = p.y-c.z;
	float side = c.x*mix(2600.,1500.,form);
	// Round the shoulder between side and top.
	float roof = c.y-up;
	float k = mix(90.,320.,form);
	float m = clamp(.5+.5*(roof-side)/k,0.,1.);
	float d = mix(roof,side,m)-k*m*(1.-m);
	return min(d,up*1.6+30.);
}

// Metres inside a storm: a leaning tower below a wide, thin anvil.
float storm_cloud(int i, vec3 p, out float up, out float tall, out float flat_top) {
	vec4 s = b.storm[i*2];
	vec4 t = b.storm[i*2+1];
	tall = t.y-t.x;
	up = p.y-t.x;
	float h = up/tall;
	vec2 wind = b.high.xy;
	vec2 q = p.xz-s.xy-wind*tall*.10*h*h;
	float d = length(q);
	float r = s.z*mix(1.42,.86,smoothstep(0.,.5,h))*mix(.55,1.,smoothstep(.02,.35,s.w));
	// Several rising heads of unequal height, not one smooth column.
	vec3 big = vec3(p.x/8200.,p.y/7600.,p.z/8200.)+t.z;
	float heads = textureLod(billows,big,0.).r;
	r *= .50+.95*heads;
	float body = min(r-d,(.94-h+.10*(heads-.5))*tall*.9);
	// The anvil spreads with the high wind and thins with distance.
	float spread = smoothstep(.45,.9,h)*smoothstep(.25,.6,s.w);
	if (spread<=.05) {
		flat_top = 0.;
		return min(body,up*2.+60.);
	}
	vec2 a = q-wind*s.z*1.3;
	float along = dot(a,wind)/(s.z*3.5);
	float across = dot(a,vec2(-wind.y,wind.x))/(s.z*2.3);
	// Lobes and long fingers instead of a round plate.
	float lobes = textureLod(billows,vec3(a.x/19000.,t.z,a.y/19000.),0.).b;
	float fingers = textureLod(billows,vec3(along*.35+t.z,.37,across*1.6),0.).b;
	float e = sqrt(along*along+across*across)+(lobes-.5)*1.1+(fingers-.5)*.7;
	float thick = tall*.10*pow(max(0.,1.-e),.6);
	float anvil = min(thick-abs(up-tall*(.90+.03*along)),(1.-e)*s.z*1.2);
	// Taper the outer fingers inside the traversal bound, even with wind lean.
	anvil = min(anvil,(STORM_RANGE-.15)*s.z-length(p.xz-s.xy));
	flat_top = smoothstep(-300.,300.,anvil-body);
	float k = 500.;
	float m = clamp(.5+.5*(body-anvil)/k,0.,1.);
	return min(mix(anvil,body,m)+k*m*(1.-m),up*2.+60.);
}

// Extinction at a point. `far` returns a safe distance when outside.
float density(vec3 p, float detail, out float far, out float shape, out float base_up, out float height) {
	float form, tall, up;
	float low = low_cloud(p,form,tall,up);
	far = -low;
	shape = 0.;
	base_up = up;
	height = tall;
	float sum = 0.;
	float swell = mix(110.,420.,form)*clamp(tall/900.,.35,1.);
	bool in_low = low>-swell;
	float tower = -1e5;
	float t_up = 0., t_tall = 1., t_flat = 0.;
	for (uint bits=candidates; bits!=0u; bits &= bits-1u) {
		int i = findLSB(bits);
		vec4 s = b.storm[i*2];
		vec2 heights = b.storm[i*2+1].xy;
		// Above the stem the anvil needs the full search radius. Below
		// it, reject distant volumes before fetching any 3D noise.
		float h = (p.y-heights.x)/(heights.y-heights.x);
		float radius = h<.45 ? 2.1*s.z+900. : STORM_RANGE*s.z;
		float gap = max(length(p.xz-s.xy)-radius,max(heights.x-p.y,p.y-heights.y));
		if (gap>700.) { tower = max(tower,-gap); continue; }
		float u, l, f;
		float d = storm_cloud(i,p,u,l,f);
		if (d>tower) { tower = d; t_up = u; t_tall = l; t_flat = f; }
	}
	far = min(far,-tower);
	bool in_tower = tower>-700.;
	if (!in_low && !in_tower) return 0.;
	vec4 n = detail>0. ? billow(p) : vec4(textureLod(billows,p/BIG+vec3(b.drift.x,0.,b.drift.y),0.).r,.5,.5,.5);
	if (detail>1.) {
		// Close clouds need folds of a few tens of metres.
		float close = textureLod(billows,p.yzx/173.+b.drift.xyx,0.).g;
		n.g = mix(n.g,close,.5*(detail-1.));
		n.w = mix(n.w,close,.22*(detail-1.));
	}
	float lumps = n.r*.60+n.w*.25+n.g*.15;
	billows_at = lumps;
	if (in_low) {
		// Flat layers fray softly, towers swell in rounded heads.
		float d = low+swell*(mix(n.b*.8+n.g*.2,lumps,smoothstep(.2,.6,form))*1.75-1.05);
		float soft = mix(150.,55.,form);
		sum = smoothstep(0.,soft,d)*smoothstep(-20.,mix(120.,50.,form),up)*mix(.42,1.,form);
	}
	if (in_tower) {
		vec3 stretched = p*vec3(1./9000.,1./2500.,1./9000.)+vec3(b.drift.x,0.,b.drift.y)/3.;
		float streak = t_flat>.01 ? textureLod(billows,stretched,0.).b : 0.;
		// Far from the body the swells shrink, so no lump floats on its own.
		float d = mix(mix(820.*((n.r*.80+n.w*.14+n.g*.06)*1.6-.95),620.*((n.r*.55+n.w*.28+n.g*.17)*1.6-.95),max(0.,detail-1.)),1100.*(streak-.60),t_flat);
		d = tower+(d>0. ? d*mix(.38,1.,smoothstep(-480.,60.,tower)) : d);
		float s = smoothstep(0.,mix(210.,520.,t_flat),d)*mix(1.,.22,t_flat)*smoothstep(-30.,120.,t_up);
		if (s>sum) {
			sum = s;
			shape = 1.;
			base_up = t_up;
			height = t_tall;
		}
	}
	return sum*SIGMA*edge_fade(p.z);
}

float roof_top(ivec2 cell) {
	// Match roof_shade.gdshaderinc.
	cell = (cell+ivec2(b.roof.xy)*512)&ivec2(4095);
	return texelFetch(roof_map,ivec3(cell&ivec2(511),(cell.y>>9)*8+(cell.x>>9)),0).r;
}

vec3 room_local(vec3 p) {
	p -= b.room.xyz;
	return vec3(dot(p.xz,b.walls.xy),p.y,dot(p.xz,vec2(-b.walls.y,b.walls.x)));
}

bool in_room(vec3 p) {
	return b.room.w>0. && all(lessThan(abs(room_local(p)),vec3(b.walls.z,b.roof.z,b.walls.w)));
}

// Metres of clear air ahead of a camera indoors.
float room_ahead(vec3 eye, vec3 d) {
	if (!in_room(eye)) return 0.;
	vec3 o = room_local(eye);
	vec3 r = vec3(dot(d.xz,b.walls.xy),d.y,dot(d.xz,vec2(-b.walls.y,b.walls.x)));
	r = mix(r,vec3(1e-5),lessThan(abs(r),vec3(1e-5)));
	vec3 t = (sign(r)*vec3(b.walls.z,b.roof.z,b.walls.w)-o)/r;
	return min(t.x,min(t.y,t.z))*b.room.w;
}

// The weather knows nothing of the megastructure. x: share of the cloud that
// finds its way here, y: share of daylight. Cloud curls in below the rim of
// a slab, further under high ones, and thins along walls.
vec2 shelter(vec3 p, float noise) {
	if (in_room(p)) return vec2(1.-b.room.w,.2);
	if (b.roof.w<.5) return vec2(1.);
	vec2 at = p.xz/8.-.5;
	ivec2 cell = ivec2(floor(at));
	vec2 f = at-vec2(cell);
	float under = 0.;
	float above = 0.;
	for (int i=0; i<4; i++) {
		ivec2 o = ivec2(i&1,i>>1);
		vec2 w = mix(1.-f,f,vec2(o));
		float h = roof_top(cell+o)-p.y;
		under += w.x*w.y*smoothstep(1.,7.,h);
		above += w.x*w.y*max(0.,h);
	}
	int stride = smoothstep(60.,260.,above)>noise ? 16 : 4;
	at = p.xz/(8.*float(stride))-.5;
	cell = ivec2(floor(at));
	f = at-vec2(cell);
	vec2 weight[3] = vec2[3](.5*(1.-f)*(1.-f),.5+f*(1.-f),.5*f*f);
	float open = 0.;
	float city = 0.;
	for (int y=0; y<3; y++) for (int x=0; x<3; x++) {
		float w = weight[x].x*weight[y].y;
		float h = roof_top((cell+ivec2(x-1,y-1))*stride+stride/2)-p.y;
		open += w*(1.-smoothstep(1.,7.,h));
		city += w*smoothstep(-190.,-30.,h);
	}
	float enters = mix(mix(.4,1.,smoothstep(.35,1.,open)),smoothstep(.06,.62,open)*.7,under);
	// Warm air rising from inhabited decks keeps the cloud off them.
	enters *= 1.-(b.roof.w-1.)*smoothstep(.15,.75,city);
	return vec2(enters,mix(1.,.12+.6*open,under));
}

vec3 haze_colour(vec3 d) {
	return b.horizon.rgb*mix(1.,.9,clamp(d.y*3.,0.,1.));
}

void main() {
	ivec2 cell = ivec2(gl_GlobalInvocationID.xy);
	if (any(greaterThanEqual(cell*2,ivec2(b.size.xy)))) return;
	ivec2 at = min(cell*2+turn_now(),ivec2(b.size.xy)-1);
	// Farthest of the four covered pixels, so clouds reach behind thin edges.
	ivec2 full = at*2;
	ivec2 last = ivec2(b.size.zw)-1;
	float depth = 1.;
	for (int i=0; i<4; i++) depth = min(depth,texelFetch(depth_map,min(full+ivec2(i&1,i>>1),last),0).r);
	vec2 uv = (vec2(at)+.5)/b.size.xy;
	vec3 eye = b.eye.xyz;
	vec3 d = ray_at(uv);
	// Reversed depth: 0 lies on the far plane and means open sky.
	float scene = 1e6;
	if (depth>0.) scene = b.lens.z*b.lens.w/(depth*(b.lens.w-b.lens.z)+b.lens.z)*length(vec3((uv*2.-1.)*b.lens.xy,1.));
	// The map ends at a distance along the ground. From high above, clouds
	// straight below stay in sight until the view of the whole ring takes over.
	float level = max(length(d.xz),1e-4);
	float limit = b.light.z/level;
	float aloft = 1.-smoothstep(28000.,43000.,eye.y);
	float reach = aloft>0. ? min(limit,scene) : 0.;
	// The side walls bound all weather.
	if (abs(d.z)>1e-5) {
		vec2 w = (b.edge.xy-eye.z)/d.z;
		reach = min(reach,max(w.x,w.y));
	}
	// Interleaved gradient noise, moved every frame.
	float dither = fract(52.9829189*fract(dot(vec2(at)+5.588238*mod(floor(b.eye.w*.25),64.),vec2(.06711056,.00583715))));

	float indoors = room_ahead(eye,d);
	// Low layer as a slab, storms as upright discs.
	float inv = 1./(abs(d.y)<1e-5 ? 1e-5 : d.y);
	vec2 slab = (b.edge.zw-eye.y)*inv;
	slab = vec2(max(0.,min(slab.x,slab.y)),min(reach,max(slab.x,slab.y)));
	vec2 span = slab.y>slab.x ? slab : vec2(1e6,-1.);
	float a = max(1e-6,dot(d.xz,d.xz));
	for (int i=0; i<int(b.state.y); i++) {
		vec4 s = b.storm[i*2];
		vec4 t = b.storm[i*2+1];
		vec2 o = eye.xz-s.xy;
		float r = s.z*STORM_RANGE;
		float q = dot(o,d.xz);
		float disc = q*q-a*(dot(o,o)-r*r);
		if (disc<=0.) continue;
		float root = sqrt(disc);
		vec2 v = (vec2(t.x-60.,t.y+200.)-eye.y)*inv;
		vec2 hit = vec2(max(max(0.,(-q-root)/a),min(v.x,v.y)),min(min(reach,(-q+root)/a),max(v.x,v.y)));
		if (hit.y<=hit.x) continue;
		candidates |= 1u<<uint(i);
		span = vec2(min(span.x,hit.x),max(span.y,hit.y));
	}

	span.x = max(span.x,indoors);
	float day = b.light.x;
	vec3 sun = vec3(1.02,.965,.87)*day+vec3(.012,.018,.032);
	vec3 sky = mix(vec3(.010,.015,.028),vec3(.145,.20,.275),day);
	vec3 below = mix(vec3(.006,.009,.015),vec3(.055,.068,.075),day);
	vec3 glow = vec3(0.);
	float left = 1.;
	float seen = 0.;
	float weight = 0.;
	if (span.y>span.x) {
		float t = span.x;
		// A wall close by leaves only a few metres. One long step per ray would
		// make single pixels far too dense and leave the others clear.
		float fine = min(max(26.,(span.y-span.x)/900.),(span.y-span.x)*.25);
		t += fine*dither;
		bool inside = true;
		float clear_at = t; // Last point known to be outside.
		for (int i=0; i<STEPS && t<span.y && left>.012; i++) {
			vec3 p = eye+d*t;
			float far, storm, up, tall;
			float pixel = t*.0022;
			float detail = pixel<90. ? 1.+(1.-smoothstep(900.,3200.,t)) : 0.;
			float s = density(p,detail,far,storm,up,tall);
			float folds = billows_at;
			// A ray that skims a cloud sea meets no empty space to leap over.
			// Even growth lets the steps left always reach the far side, or
			// distant towers would dissolve into dots.
			float least = max(max(fine,t*.0105),t*(pow(span.y/max(t,1.),1./float(STEPS-i))-1.));
			float stride = clamp(far*.55,least,2600.);
			if (s<=0.) { clear_at = t; t += stride*mix(.8,1.2,dither); inside = false; continue; }
			if (!inside && t-clear_at>least) {
				// A long stride entered the cloud. Find its face, or neighbouring
				// pixels would start at different depths and show a grid.
				float outer = clear_at;
				for (int k=0; k<4; k++) {
					float middle = .5*(outer+t);
					float o0, o1, o2, o3;
					if (density(eye+d*middle,detail,o0,o1,o2,o3)>0.) t = middle;
					else outer = middle;
				}
				t += least*(dither-.5);
				p = eye+d*t;
				s = density(p,detail,far,storm,up,tall);
				folds = billows_at;
				if (s<=0.) { t += least*.5; inside = true; continue; }
			}
			inside = true;
			stride = min(least*mix(1.,2.2,1.-left),span.y-t+.01);
			vec2 cover = t<9000. ? shelter(p,dither) : vec2(1.);
			s *= cover.x;
			if (s<1e-6) { t += stride; continue; }
			// Water straight above decides how much light arrives here.
			float f0, f1, f2, f3;
			float deep = s*35.;
			if (left>.35) deep += density(p+vec3(0.,60.,0.),1.,f0,f1,f2,f3)*90.;
			else deep += s*90.; // Hidden parts need no fine shade.
			deep += density(p+vec3(0.,200.,0.),0.,f0,f1,f2,f3)*210.;
			deep += density(p+vec3(0.,560.,0.),0.,f0,f1,f2,f3)*mix(480.,900.,storm);
			if (storm>.5) deep += density(p+vec3(0.,1700.,0.),0.,f0,f1,f2,f3)*2000.;
			// Single light plus a softer share that has scattered many times.
			float direct = .66*exp(-deep*.75)+.34*exp(-deep*.09);
			// Creases between the heads stay in shade, crests catch the light.
			direct *= mix(.46,1.08,smoothstep(.25,.72,folds));
			float h = clamp(up/tall,0.,1.);
			float open = exp(-deep*.055);
			vec3 light = sun*direct+(sky*mix(.34,1.,h)*mix(.40,1.,open)+below*(1.-h)*.7)*mix(.48,1.22,smoothstep(.2,.75,folds));
			light *= cover.y;
			// Heavy rain cloud lets little through at its foot.
			light *= mix(1.,mix(.50,1.,smoothstep(.02,.55,h)),storm);
			// Forward scatter brightens thin rims seen towards the star.
			light += sun*.35*pow(max(0.,d.y),6.)*exp(-deep*1.6)*exp(-s*180.);
			light += vec3(.62,.74,1.)*1.7*b.flash.w*exp(-distance(p,b.flash.xyz)/1700.);
			float hold = exp(-s*stride);
			float part = left*(1.-hold);
			float air = exp(-t*b.horizon.w/mix(42000.,17000.,b.light.y));
			glow += part*mix(haze_colour(d),light,air);
			seen += part*t;
			weight += part;
			left *= hold;
			t += stride;
		}
		// Fade out before the end of the map instead of ending in a line.
		float gone = 1.-(1.-smoothstep(limit*.72,limit,seen/max(weight,1e-4)))*aloft;
		glow *= 1.-gone;
		left = mix(left,1.,gone);
	}

	// Middle layer: small regular lumps, thin enough for a few samples.
	vec2 m = (vec2(b.state.z,b.state.z+b.state.w)-eye.y)*inv;
	m = vec2(max(0.,min(m.x,m.y)),min(reach,max(m.x,m.y)));
	if (m.y>m.x && left>.02 && m.x<limit) {
		float gone = 0., mid_at = m.x;
		vec3 colour = vec3(0.);
		float keep = 1.;
		float step_m = min(m.y-m.x,2400.)/5.;
		for (int i=0; i<5; i++) {
			float t = m.x+(float(i)+dither)*step_m;
			vec3 p = eye+d*t;
			vec4 h = textureLod(map_b,(p.xz-b.map.xy)*b.map.z,0.);
			if (max(h.z,h.w)<.02) continue;
			float y = (p.y-b.state.z)/b.state.w;
			float wave = smoothstep(.12,.50,h.w);
			float n = .5*shape_noise(p.xz/SHAPE_CELL[5]+PHASE(5)+31.);
			n += .5*shape_noise(shape_turn(p.xz,.4536,.8912)/SHAPE_CELL[6]+PHASE(6));
			vec2 q = shape_turn(p.xz,.8253,.5646)/SHAPE_CELL[7]+PHASE(7);
			q += .9*(vec2(shape_noise(q*2.),shape_noise(q*2.+91.))-.5);
			vec2 c = shape_cells(q*vec2(1.,2.));
			float core = shape_core(smoothstep(.2,.8,n),h.z*.82*(1.-wave));
			float lump = smoothstep(-.05,.40,core)*(1.12-c.x*1.45)-abs(y-.4)*.75;
			// Seen from its own height the layer needs folds in the vertical too.
			if (t<16000. && lump>0.) lump -= (1.-smoothstep(7000.,16000.,t))*(.95*textureLod(billows,p.zyx/SMALL+vec3(b.drift.y,0.,b.drift.x)*4.,0.).g-.25);
			float s = smoothstep(0.,.6,lump)*.0030*edge_fade(p.z);
			if (wave>0.) {
				// Air that rises over a slope and sinks again leaves a smooth lens.
				float dome = lens(p.xz/LENS+b.high.zw,wave);
				float bow = (y-.26-.22*dome)/.62;
				// Moist and dry layers show as steps in the rim.
				float rim = dome-bow*bow+.10*sin(y*19.);
				float smooth_lens = smoothstep(0.,.30,rim)*.0042*edge_fade(p.z);
				if (smooth_lens>s) { s = smooth_lens; lump = dome*.75+.25*(1.-y); }
			}
			if (s<=0.) continue;
			float hold = exp(-s*step_m);
			vec3 light = sun*mix(.30,.90,clamp(y+.45-lump*.8,0.,1.))+sky*.8;
			colour += keep*(1.-hold)*light;
			keep *= hold;
		}
		float air = exp(-mid_at*b.horizon.w/mix(46000.,20000.,b.light.y));
		gone = (1.-keep)*(1.-smoothstep(limit*.6,limit,mid_at))*aloft;
		if (gone>0.) {
			colour = mix(haze_colour(d),colour/max(1e-4,1.-keep),air);
			// Seen from above, the middle layer hides what stands below it.
			bool front = weight<=0. || mid_at<seen/weight;
			if (front) { glow = glow*(1.-gone)+colour*gone; left *= 1.-gone; }
			else { glow += left*gone*colour; left *= 1.-gone; }
			if (weight<=0.) { seen = mid_at; weight = 1.; }
		}
	}

	// Fog by region, thickest on its floor. Hollows far away show it as well.
	float open = 1.-smoothstep(9000.,16000.,eye.y); // The view from space is clear.
	float share = b.haze.w*open;
	if (share>.004) {
		vec2 f = (b.mist.zw+vec2(-40.,0.)-eye.y)*inv;
		f = vec2(max(0.,min(f.x,f.y)),min(min(scene,limit*.9),max(f.x,f.y)));
		if (abs(d.z)>1e-5) {
			vec2 w = (b.edge.xy-eye.z)/d.z;
			f = vec2(max(f.x,min(w.x,w.y)),min(f.y,max(w.x,w.y)));
		}
		f.x = max(f.x,indoors);
		if (f.y>f.x) {
			vec3 colour = vec3(0.);
			float keep = 1.;
			float from = 0.;
			float middle_at = 0.;
			for (int i=0; i<MIST_STEPS && keep>.01; i++) {
				// Short steps nearby, long ones towards the horizon.
				float to = (float(i)+1.)/float(MIST_STEPS);
				to *= mix(.12,1.,to);
				float u = mix(from,to,dither);
				float t = mix(f.x,f.y,u);
				vec3 p = eye+d*t;
				vec4 m = textureLod(map_c,(p.xz-b.map.xy)*b.map.z,0.);
				float amount = min(b.haze.z,m.x+m.y*b.mist.y);
				// Without scene depth the ground is drawn by the sky, so no mist below it.
				if (depth<=0. && p.y<m.z-20.) break;
				float lift = max(0.,p.y-m.z)/m.w;
				float s = min(amount*b.haze.x,b.haze.y)*exp(-lift);
				// Slow swells keep it from lying like a sheet.
				float wisp = textureLod(billows,p*vec3(1.,2.2,1.)/1000.+vec3(b.drift.x,0.,b.drift.y)*3.,0.).r*.34;
				// The volume repeats each kilometre, these two patterns never do.
				wisp += .40*shape_noise(shape_turn(p.xz,.9553,.2955)/SHAPE_CELL[0]+PHASE(0))+.26*shape_noise(shape_turn(p.xz,.4536,.8912)/SHAPE_CELL[1]+PHASE(1));
				s *= share*mix(1.,smoothstep(.22,.78,wisp)*1.7+.08,smoothstep(60.,700.,t))*(1.-smoothstep(limit*.55,limit*.9,t))*edge_fade(p.z);
				if (in_room(p)) s *= 1.-b.room.w;
				float hold = exp(-s*(to-from)*(f.y-f.x));
				from = to;
				if (hold>.9999) continue;
				// Light falls from straight above and fades on its way down.
				float deep = s*m.w;
				float shade = smoothstep(-.02,.12,textureLod(column_map,(p.xz-b.column.xy)/(b.column.z*b.column.w),0.).x);
				float clear = mix(b.mist.x,1.,smoothstep(300.,2400.,t));
				vec3 light = sun*.62*exp(-deep*.9)*(1.-.7*shade)*clear+b.horizon.rgb*mix(.34,.62,clear);
				light = mix(b.horizon.rgb*mix(.4,1.,clear),light,exp(-t*b.horizon.w/9000.));
				light += vec3(.62,.74,1.)*1.2*b.flash.w*exp(-distance(p,b.flash.xyz)/1700.);
				float part = keep*(1.-hold);
				colour += part*light;
				middle_at += part*t;
				keep *= hold;
			}
			float hide = 1.-keep;
			if (hide>.001) {
				middle_at /= hide;
				float cloud_at = seen/max(weight,1e-4);
				if (weight<=0. || middle_at<cloud_at) { glow = glow*keep+colour; left *= keep; }
				else { glow += left*colour; left *= keep; }
				if (weight<=0.) { seen = middle_at; weight = 1.; }
			}
		}
	}
	imageStore(target,cell,vec4(glow,1.-left));
	imageStore(range,cell,vec4(weight>0. ? seen/weight : min(scene,b.light.z),min(scene,1e6),0.,0.));
}
