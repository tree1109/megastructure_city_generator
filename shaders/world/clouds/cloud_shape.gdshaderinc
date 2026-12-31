// Layout of the clouds seen from above. Shared by the volume pass and by the
// shade on ground and buildings, so a shadow always lies below its cloud.
// Callers define PHASE(i) and OTHER(i), the wrapped lattice offsets of each
// pattern, and FADE, the share of the neighbouring cloud period.
const float SHAPE_CELL[8] = float[8](3100.,1210.,470.,2500.,8900.,6300.,1650.,560.);
const float STREET_LENGTH = 16500.;

float shape_hash(vec2 p) {
	vec3 q = fract(vec3(p.xyx)*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float shape_noise(vec2 p) {
	vec2 c = floor(p);
	vec2 t = p-c;
	t = t*t*(3.-2.*t);
	vec2 a = mod(c,1024.);
	vec2 b = mod(c+1.,1024.);
	return mix(mix(shape_hash(a),shape_hash(vec2(b.x,a.y)),t.x),mix(shape_hash(vec2(a.x,b.y)),shape_hash(b),t.x),t.y);
}

// Turned lattices never line up with one another. Match CloudView.TURN.
vec2 shape_turn(vec2 p, float c, float s) {
	return vec2(c*p.x-s*p.y,s*p.x+c*p.y);
}

// Distance to the nearest and second nearest cell centre.
vec2 shape_cells(vec2 p) {
	vec2 c = floor(p);
	vec2 best = vec2(9.);
	for (int j=-1; j<=1; j++) for (int i=-1; i<=1; i++) {
		vec2 g = c+vec2(float(i),float(j));
		vec2 k = mod(g,1024.);
		vec2 q = g+.12+.76*vec2(shape_hash(k),shape_hash(k+331.))-p;
		float d = dot(q,q);
		best = d<best.x ? vec2(d,best.x) : vec2(best.x,min(best.y,d));
	}
	return sqrt(best);
}

// Rank of a point from 0 to 1. Cloud stands where the rank exceeds 1 - cover.
// `kind` holds form, street and open from the weather map.
float shape_rank(vec2 xz, vec3 kind, vec2 a, vec2 b, vec2 c, vec2 street, vec2 cells, vec2 warp) {
	float n = .54*shape_noise(shape_turn(xz,.9553,.2955)/SHAPE_CELL[0]+a);
	n += .30*shape_noise(shape_turn(xz,.4536,.8912)/SHAPE_CELL[1]+b);
	n += .16*shape_noise(shape_turn(xz,-.4161,.9093)/SHAPE_CELL[2]+c);
	n = smoothstep(.17,.83,n);
	if (kind.y>.01) {
		// Rows follow the wind across the ring and wander a little.
		float bend = shape_noise(xz/SHAPE_CELL[5]+warp)-.5;
		float row = .5+.5*sin(6.28318*(xz.x/SHAPE_CELL[3]+street.x+1.1*bend));
		row = mix(row,shape_noise(vec2(xz.x/SHAPE_CELL[3]+street.x,xz.y/STREET_LENGTH+street.y)),.35);
		n = mix(n,.30*n+.70*row,kind.y);
	}
	// Stratocumulus over a wide sea organises into cells.
	float layer = smoothstep(.22,.4,kind.x)*(1.-smoothstep(.62,.8,kind.x))*(1.-kind.y);
	if (layer>.01) {
		vec2 bend = vec2(shape_noise(xz*3./SHAPE_CELL[5]+warp*3.),shape_noise(xz*3./SHAPE_CELL[5]+warp*3.+57.))-.5;
		vec2 d = shape_cells(xz/SHAPE_CELL[4]+cells+.32*bend);
		float seam = clamp((d.y-d.x)*1.9,0.,1.);
		float closed = .50*smoothstep(0.,.55,seam)+.50*n;
		float rings = .62*(1.-smoothstep(.0,.62,seam))+.38*n;
		n = mix(n,mix(closed,rings,smoothstep(.35,.65,kind.z)),layer);
	}
	return n;
}

float shape_low(vec2 xz, vec3 kind) {
	float n = shape_rank(xz,kind,PHASE(0),PHASE(1),PHASE(2),PHASE(3),PHASE(4),PHASE(5));
	if (FADE>0.) {
		float m = shape_rank(xz,kind,OTHER(0),OTHER(1),OTHER(2),OTHER(3),OTHER(4),OTHER(5));
		float k = 1.-FADE;
		n = clamp(.5+((n-.5)*k+(m-.5)*FADE)/sqrt(k*k+FADE*FADE),0.,1.);
	}
	return n;
}

// Signed depth into the cloud in rank units, positive inside.
float shape_core(float rank, float cover) {
	// At zero cover billow noise must not resurrect isolated fragments.
	return rank-1.+cover*1.04-.02-.25*(1.-smoothstep(0.,.07,cover));
}

// Share of sunlight a low cloud holds back.
float shape_shade(float core, float form) {
	return smoothstep(-.02,mix(.10,.20,form),core)*mix(.72,.95,form);
}
