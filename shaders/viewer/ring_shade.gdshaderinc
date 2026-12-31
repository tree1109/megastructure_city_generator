// The shades between the star and the ring. Each is a flat sheet of square
// panels in a girder frame. Lengths in the drawing are thousands of km, the
// smallest part that shows depends on the size of a pixel.
uniform float shade_radius = .65894882; // Everything here in ring radii.
uniform float shade_half = 1.4022e-3; // Half its width across the ring.
uniform float shade_pitch = .414027; // From one shade to the next, on their orbit.
uniform vec2 shade_span = vec2(.1,.3); // Both ends of the nearest one, from the observer.
uniform float shade_gap = .34105118; // From its orbit out to the observer.
const float SHADE_UNIT = 1.e6/1.70891319e11;
const float SHADE_BAY = 32.;
const float SHADE_DEPTH = 5.; // Between the panels and the girders in front.

float shade_hash(vec2 p) {
	vec3 a = fract(vec3(p.xyx)*.1031);
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}

float shade_box(vec2 p, vec2 low, vec2 high) {
	vec2 d = max(low-p,p-high);
	return min(max(d.x,d.y),0.)+length(max(d,0.));
}

// A girder along x from 0 to `len`: two chords with cross braces between them.
float shade_girder(vec2 p, float len, float half_wide, float bar, float pixel) {
	float solid = shade_box(p,vec2(0.,-half_wide),vec2(len,half_wide));
	if (pixel>half_wide*.7 || solid>0.) return solid;
	float chord = half_wide-bar-abs(p.y);
	float cell = half_wide*2.;
	float x = mod(p.x,cell*2.);
	x = abs(x-cell);
	float brace = abs(x-(p.y+half_wide))*.7071-bar*.6;
	float post = abs(mod(p.x+cell*.5,cell)-cell*.5)-bar*.5;
	return max(solid,min(chord,min(brace,post)));
}

// Uneven cells along a line. Returns the number of the cell, then how far
// its two borders lie behind and ahead.
vec3 shade_cell(float at, float size, float seed) {
	float n = floor(at/size);
	float low = (n+shade_hash(vec2(n,seed))*.72)*size;
	if (at<low) {
		n -= 1.;
		low = (n+shade_hash(vec2(n,seed))*.72)*size;
	}
	float high = (n+1.+shade_hash(vec2(n+1.,seed))*.72)*size;
	return vec3(n,at-low,high-at);
}

// How far the panels reach past the mean end. `end` tells both ends apart.
// Broad terraces, then blocks of uneven width, then teeth on some of them.
float shade_step(float y, float end, float pixel) {
	vec3 broad = shade_cell(y,83.,11.+end);
	vec3 block = shade_cell(y,21.,23.+end);
	float pick = shade_hash(vec2(block.x,31.+end));
	float reach = (floor(shade_hash(vec2(broad.x,7.+end))*4.)-1.5)*7.;
	reach += (floor(pick*5.)-2.)*4.;
	// A few modules stand far out, a few bays are still open.
	float odd = shade_hash(vec2(block.x,37.+end));
	reach += odd>.88 ? 17. : (odd<.10 ? -15. : 0.);
	float kind = shade_hash(vec2(block.x,43.+end));
	if (pixel<4. && kind>.35) {
		float tooth = kind>.7 ? 5.3 : 8.7;
		vec3 t = shade_cell(y,tooth,47.+end);
		reach += (shade_hash(vec2(t.x,53.+end))-.5)*6.5*(1.-smoothstep(2.,4.,pixel));
	}
	if (pixel<.8) {
		vec3 t = shade_cell(y,1.7,59.+end);
		reach += (step(.55,shade_hash(vec2(t.x,61.+end)))-.5)*1.2*(1.-smoothstep(.4,.8,pixel));
	}
	return reach;
}

// Signed distance to the panels. x runs inwards from an end, y across.
float shade_panels(vec2 p, float end, float half_y, float pixel) {
	float body = max(-p.x-60.,abs(p.y)-half_y);
	if (p.x<60.) body = max(body,-p.x-shade_step(p.y,end,pixel));
	// Blocks along the sides only stand outwards, night must stay dark.
	float flank = p.y<0. ? 100. : 200.;
	vec3 c = shade_cell(p.x,88.,flank+end);
	float over_side = abs(p.y)-half_y;
	float tall = 3.+15.*pow(shade_hash(vec2(c.x,flank+3.+end)),2.);
	float side = max(max(4.+20.*shade_hash(vec2(c.x,flank+5.))-c.y,14.-c.z),max(over_side-tall,-2.-over_side));
	vec3 s = shade_cell(p.x,27.,flank+9.+end);
	float small = shade_hash(vec2(s.x,flank+13.+end));
	if (small>.55) side = min(side,max(max(5.-s.y,3.-s.z),max(over_side-tall-(small-.5)*16.,-2.-over_side)));
	return min(body,max(side,-p.x+40.));
}

// A mast in its cell: place, height, half arm, and chance.
vec4 shade_mast(float n, float end) {
	float chance = shade_hash(vec2(n,71.+end));
	float tall = 46.+150.*pow(shade_hash(vec2(n,73.+end)),2.2);
	float place = (n+.32+.36*shade_hash(vec2(n,79.+end)))*57.;
	return vec4(place,tall,4.+11.*shade_hash(vec2(n,83.+end)),chance);
}

// A girder from border to border of a cell, held by a leg near each of them.
float shade_tie(float x, vec3 cell, float level, float half_wide, float pixel) {
	float wide = cell.y+cell.z;
	float d = shade_girder(vec2(cell.y,x+level),wide,half_wide,half_wide*.19,pixel);
	float leg = min(abs(cell.y-wide*.12),abs(cell.z-wide*.2));
	return min(d,shade_girder(vec2(x+level,leg),level+34.,half_wide*.7,half_wide*.15,pixel));
}

// Signed distance to the frame: beams, masts, needles and cross girders.
float shade_frame(vec2 p, float end, float half_y, float pixel) {
	float d = 1.e5;
	float ay = abs(p.y);
	if (p.x<70. && ay<half_y+8.) {
		// Beams of all lengths, some in pairs, some missing.
		float n = floor(p.y/23.);
		float pick = shade_hash(vec2(n,89.+end));
		float y = p.y-(n+.25+.5*shade_hash(vec2(n,97.+end)))*23.;
		if (pick>.28) {
			float far = 6.+58.*pow((pick-.28)/.72,2.);
			float thick = .8+1.5*shade_hash(vec2(n,101.+end));
			d = shade_girder(vec2(p.x+far,y),far+32.,thick,thick*.19,pixel);
			if (pick>.5 && pick<.68) d = min(d,shade_girder(vec2(p.x+far*.55,y-4.4),far*.55+32.,.9,.18,pixel));
		}
		// Girders tie them together, each stretch at a height of its own.
		vec3 c = shade_cell(p.y,96.,103.+end);
		float level = 12.+20.*shade_hash(vec2(c.x,107.+end));
		if (shade_hash(vec2(c.x,109.+end))>.22) d = min(d,shade_tie(p.x,c,level,1.5,pixel));
		c = shade_cell(p.y,61.,113.+end);
		if (shade_hash(vec2(c.x,127.+end))>.62) d = min(d,shade_tie(p.x,c,36.+26.*shade_hash(vec2(c.x,129.+end)),.9,pixel));
		d = min(d,shade_girder(vec2(p.y+half_y,p.x-34.),half_y*2.,2.4,.42,pixel));
		// Masts. Arms differ in number, spacing and width.
		n = floor(p.y/57.);
		vec4 mast = shade_mast(n,end);
		if (mast.w>.24) {
			float m = p.y-mast.x;
			float run = p.x+mast.y;
			float up = clamp(run/mast.y,0.,1.);
			float slim = mix(.35,.8+.007*mast.y,up);
			d = min(d,max(abs(m)-slim,-run));
			float gap = 8.+11.*shade_hash(vec2(n,131.+end));
			float row = floor(run/gap);
			float rung = run-(row+.5)*gap;
			float odd = shade_hash(vec2(row+n*17.,137.+end));
			float arm = mast.z*mix(.25,1.,up)*(.45+.75*odd);
			// Some arms reach out on one side only.
			float to = odd<.3 ? max(m-arm,-m) : (odd<.5 ? max(-m-arm,m) : abs(m)-arm);
			if (run>3. && p.x<-20. && odd>.12) {
				d = min(d,max(abs(rung)-.38,to));
				if (mast.w>.55) d = min(d,max(abs(to+.4)-.4,abs(rung)-1.2-2.*odd));
			}
			// A cabin or a flat antenna somewhere on the way.
			float at = mast.y*(.2+.45*shade_hash(vec2(n,139.+end)));
			float big = 1.8+3.4*shade_hash(vec2(n,149.+end));
			float off = (shade_hash(vec2(n,151.+end))-.5)*big*1.6;
			d = min(d,shade_box(vec2(run,m-off),vec2(at,-big),vec2(at+big*(mast.w>.6 ? 2.6 : 1.),big)));
		}
		// Needles come in clusters.
		n = floor(p.y/7.);
		float crowd = shade_hash(vec2(shade_cell((n+.5)*7.,64.,157.+end).x,163.+end));
		float chance = shade_hash(vec2(n,167.+end));
		if (chance<crowd*crowd*1.1) {
			float q = p.y-(n+.15+.7*shade_hash(vec2(n,173.+end)))*7.;
			float reach = 14.+96.*pow(shade_hash(vec2(n,179.+end)),2.6);
			float along = p.x+reach;
			d = min(d,max(abs(q)-.10-.5*clamp(along/reach,0.,1.),-along));
		}
		d = max(d,p.x-36.4);
	}
	// Antennas along the sides, in groups of uneven size and spacing.
	float past = ay-half_y;
	if (past>-30. && p.x>40.) {
		float flank = (p.y<0. ? 300. : 400.)+end;
		float n = floor(p.x/310.);
		float x = p.x-(n+.3+.4*shade_hash(vec2(n,flank)))*310.;
		float wide = 14.+52.*shade_hash(vec2(n,flank+3.));
		if (abs(x)<wide) {
			float row = floor(x/9.);
			float pick = shade_hash(vec2(row+n*31.,flank+5.));
			float tall = 12.+78.*pow(pick,1.7);
			float w = x-(row+.3+.4*shade_hash(vec2(row+n*31.,flank+7.)))*9.;
			if (pick>.22) d = min(d,max(abs(w)-mix(1.,.2,clamp(past/tall,0.,1.)),past-tall));
			float step_ = 7.+7.*pick;
			if (pick>.5) d = min(d,max(abs(mod(past,step_)-step_*.5)-.3,max(abs(w)-2.8,past-tall*.8)));
		}
		float shelf = 5.+7.*shade_hash(vec2(n,flank+11.));
		d = min(d,shade_box(vec2(x,past),vec2(-wide-6.,shelf),vec2(wide*.8,shelf+2.5)));
		d = max(d,-past-30.);
		// The side beam runs along the whole length.
		d = min(d,shade_girder(vec2(p.x,past+3.),1.e6,2.6,.45,pixel));
	}
	return d;
}

float shade_cut(float d, float pixel) {
	return clamp(.5-d/pixel,0.,1.);
}

// What hides the star, for a sight line that meets the sheet at p.
float shade_cover(vec2 p, float end, float half_y, float pixel) {
	return max(shade_cut(shade_panels(p,end,half_y,pixel),pixel),shade_cut(shade_frame(p,end,half_y,pixel),pixel));
}

// Seams of a square grid, faded once a pixel holds several lines.
float shade_seam(vec2 p, float cell, float wide, float pixel) {
	vec2 q = abs(fract(p/cell+.5)-.5)*cell;
	float line = clamp((wide+pixel*.5-min(q.x,q.y))/max(pixel,wide*.3),0.,1.)*min(1.,wide/pixel+.15);
	return line*(1.-smoothstep(cell*.15,cell*.5,pixel));
}

// Along the orbit from the nearest end, inwards, then across. z is 1 at the
// end ahead. Panels follow every pitch.
vec3 shade_place(float s, float z) {
	float middle = (shade_span.x+shade_span.y)*.5;
	float turn = floor((s-middle)/shade_pitch+.5)*shade_pitch;
	float x = s-shade_span.x-turn;
	float ahead = shade_span.y+turn-s;
	return vec3(vec2(min(x,ahead),z)/SHADE_UNIT,step(ahead,x));
}

// Where a sight line meets the cylinder of radius shade_radius+rise. The
// far side when `beyond`. x along the orbit, y across, z the distance.
bool shade_hit(vec3 d, float rise, bool beyond, out vec3 at, out float slope) {
	float gap = shade_gap-rise;
	float round_ = shade_radius+rise;
	float a = dot(d.xy,d.xy);
	float b = (round_+gap)*d.y;
	float c = gap*(2.*round_+gap);
	float inner = b*b-a*c;
	if (inner<=0. || b<=0. && c>0.) return false;
	float root = sqrt(inner);
	float t = beyond || c<0. ? (b+root)/a : c/(b+root);
	slope = root/round_;
	at = vec3(atan(t*d.x,round_+gap-t*d.y)*round_,aside+t*d.z,t);
	return true;
}

// rgb with its own light, a is how much it hides.
vec4 shade_view(vec3 d, float pixel, bool beyond) {
	vec3 at;
	float slope;
	if (!shade_hit(d,0.,beyond,at,slope)) return vec4(0.);
	float half_y = shade_half/SHADE_UNIT;
	float reach = half_y+100.;
	// Fully inside a pixel the sheet still has a width.
	float foot = max(at.z*pixel/SHADE_UNIT,1.e-3);
	if (abs(at.y)/SHADE_UNIT>reach+foot) return vec4(0.);
	vec3 place = shade_place(at.x,at.y);
	vec2 p = place.xy;
	float end = place.z;
	if (p.x<-200.-foot) return vec4(0.);
	bool sunny = beyond || shade_gap<0.;
	float sheet = shade_panels(p,end,half_y,foot);
	float flat_ = shade_cut(sheet,foot);
	// Panels: a dark mirror. Its frame and joints catch what light there is.
	vec2 cell = floor(p/SHADE_BAY+.5);
	vec2 small = floor(p/4.);
	float tone = mix(1.,.72+.56*shade_hash(cell),1.-smoothstep(8.,30.,foot));
	tone *= mix(1.,.86+.28*shade_hash(small+91.),1.-smoothstep(1.,4.,foot));
	vec3 back = vec3(.0150,.0205,.0300)*tone;
	float seams = shade_seam(p,SHADE_BAY,.7,foot);
	float thin = shade_seam(p,4.,.09,foot)*.6+shade_seam(p,.5,.012,foot)*.35;
	back += vec3(.050,.064,.082)*seams+vec3(.022,.029,.038)*thin;
	// Ribs across every other bay give the sheet a grain.
	float rib = step(.5,fract((cell.x+cell.y)*.5+.25))*(.5+.5*sin(p.x*6.2831/1.))*(1.-smoothstep(.15,.5,foot));
	back *= 1.+.35*rib;
	// Starlight creeps round the outline.
	float glow = exp(min(sheet,0.)/.7)*(1.-smoothstep(1.,8.,foot));
	float open = exp(-max(p.x,0.)/90.);
	back += vec3(1.,.66,.34)*glow*(.10+.75*open);
	vec3 front = vec3(.34,.25,.15)*tone+vec3(.55,.45,.32)*(seams+.5*thin);
	vec4 result = vec4(sunny ? front : back,flat_);
	// Lamps where the seams cross, warm on the panels.
	if (!sunny && foot<6.) {
		vec2 knot = p-cell*SHADE_BAY-SHADE_BAY*.5*sign(p-cell*SHADE_BAY);
		float lamp = exp(-dot(knot,knot)/max(.02,foot*foot*.8))*step(.35,shade_hash(cell+5.));
		result.rgb += vec3(1.,.72,.38)*lamp*.8*(1.-smoothstep(1.5,5.,foot));
	}
	// Girders stand in front of the panels, on the side of the ring.
	vec3 near_at = at;
	float unused;
	if (!beyond && foot<SHADE_DEPTH && shade_hit(d,SHADE_DEPTH*SHADE_UNIT,false,near_at,unused)) p = shade_place(near_at.x,near_at.y).xy;
	float bars = shade_frame(p,end,half_y,foot);
	float cut = shade_cut(bars,foot);
	vec3 steel = sunny ? vec3(.62,.50,.36) : vec3(.052,.064,.080);
	float lip = clamp(1.+bars/max(.35,foot),0.,1.);
	float outside = 1.-smoothstep(-6.,12.,p.x);
	if (!sunny) steel += vec3(1.,.70,.40)*lip*(.05+.55*max(outside,smoothstep(-2.,3.,abs(p.y)-half_y)));
	result.rgb = mix(result.rgb,steel,cut);
	result.a = max(result.a,cut);
	if (!sunny && foot<4.) {
		// Red beacons at the tips of the masts.
		vec4 mast = shade_mast(floor(p.y/57.),end);
		vec2 tip = vec2(p.x+mast.y-.6,p.y-mast.x);
		float beacon = exp(-dot(tip,tip)/max(.5,foot*foot*1.5))*step(.24,mast.w)*step(70.,mast.y)*step(abs(p.y),half_y);
		result.rgb += vec3(1.,.16,.06)*beacon*1.4;
		result.a = max(result.a,beacon);
	}
	return result;
}
