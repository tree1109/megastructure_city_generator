shader_type spatial;
// Alpha is the transmission of the air in front of the wall. The sky behind
// supplies the scattered light, so haze, dusk and night always agree with it.
render_mode unshaded, cull_disabled, fog_disabled, shadows_disabled, depth_draw_never;
uniform float daylight = 1.;
uniform float extinction = .00009; // Near-ground haze per metre.
const float HAZE_DEPTH = 1100.;
const float AIR_DEPTH = 8000.;
const float RING_RADIUS = 1.70891e11;
const vec3 AIR = vec3(5.8,13.5,33.1)*.000001;
varying vec3 metre;
varying vec3 facing;
varying vec3 world_pos;
varying flat float face;
varying flat float bay; // Middle of the recess.
varying flat float way;

void vertex() {
	metre = VERTEX;
	facing = NORMAL;
	face = UV.y;
	bay = UV2.x;
	way = sign(MODEL_MATRIX[2][2]);
	world_pos = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	// The wall outlasts the far plane. Keep only the frustum's sides and front.
	POSITION = PROJECTION_MATRIX*(MODELVIEW_MATRIX*vec4(VERTEX,1.));
	POSITION.z = POSITION.w*.5;
}

float lattice(vec2 p) {
	vec3 q = fract(mod(p,4096.).xyx*vec3(.1031,.1030,.0973));
	q += dot(q,q.yzx+33.33);
	return fract((q.x+q.y)*q.z);
}

float noise(vec2 p) {
	vec2 c = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),p-c);
	return mix(mix(lattice(c),lattice(c+vec2(1,0)),t.x),mix(lattice(c+vec2(0,1)),lattice(c+1.),t.x),t.y);
}

// A joint fades to its average coverage before it becomes narrower than a pixel.
float joint(float at, float period, float width, float pixel) {
	float d = abs(fract(at/period+.5)-.5)*period;
	float line = clamp((width*.5-d)/pixel+.5,0.,1.)*min(1.,width/pixel);
	return mix(line,width/period,smoothstep(.25,.7,pixel/period));
}

// Optical depth of an exponential layer along a straight path.
float layer(float a, float b, float len, float depth) {
	float k = (b-a)/depth;
	float mean = abs(k)<.001 ? exp(-a/depth) : (exp(-a/depth)-exp(-b/depth))/k;
	return mean*len;
}

// The depth buffer cannot sort ribs a hundred kilometres away. Follow the
// sight line through the profile instead, so each pixel blends one surface.
bool hidden(vec3 eye, vec3 at, int kind, float slack) {
	vec3 d = at-eye;
	if (eye.z>=0. || d.z<=0.) return false;
	float rise = at.x*at.x/(2.*RING_RADIUS);
	// Shoulder edges: metres behind the inner face, height.
	if (at.z>slack && eye.y-d.y*eye.z/d.z<16384.+rise-slack) return true;
	bool upper = at.y-rise>65537.;
	if (upper && at.z>4096.+slack && eye.y+d.y*(4096.-eye.z)/d.z<65536.+rise-slack) return true;
	if (kind==0 || kind==4) return false;
	// Surfaces of a recess are seen only through its own opening.
	float t = ((upper ? 12288. : 4096.)-eye.z)/d.z;
	vec2 gate = eye.xy+d.xy*t;
	if (gate.y<(upper ? 73728. : 20480.)+rise-slack) return true;
	return abs(gate.x-bay)>24576.+slack;
}

void fragment() {
	vec3 eye = INV_VIEW_MATRIX[3].xyz;
	vec3 ray = world_pos-eye;
	float len = length(ray);
	ray /= len;
	// Sample points outside a sliver triangle can extrapolate to infinity.
	if (!(len<1.e9)) discard;
	vec3 n = normalize(facing);
	int kind = int(face+.5);
	// Analytic pixel footprint. Derivatives lose precision against the surface.
	float cosine = max(.004,abs(kind==2 ? ray.x : ray.z));
	float unit = len*2./(PROJECTION_MATRIX[1][1]*VIEWPORT_SIZE.y)*1.1;
	unit = abs(unit);
	vec2 pixel = max(vec2(.0005),unit*sqrt(1.+ray.xy*ray.xy/(cosine*cosine)));
	if (hidden(metre-vec3(ray.xy,ray.z*way)*len,metre,kind,kind>=4 ? 1. : 2.+.4*unit)) discard;
	vec2 at = vec2(kind==2 ? metre.z : metre.x,metre.y);
	float widest = max(pixel.x,pixel.y);

	// Pale worn concrete. Joints repeat at human, building and wall scale.
	vec3 color = vec3(.40,.405,.39);
	float tone = lattice(floor(at/256.)+7.)-.5;
	color *= 1.+.10*tone*(1.-smoothstep(60.,240.,widest));
	float cast_tone = lattice(floor(at/vec2(16.,8.))+31.)-.5;
	color *= 1.+.11*cast_tone*(1.-smoothstep(2.,8.,widest));
	float streak = noise(vec2(at.x/9.,at.y/420.))*.55+noise(vec2(at.x/31.,at.y/1700.)+5.)*.45;
	color *= mix(1.,.62+.76*streak,1.-smoothstep(3.,14.,pixel.x));
	float broad = noise(vec2(at.x/700.,at.y/5200.)+3.);
	color *= mix(1.,.86+.28*broad,1.-smoothstep(180.,600.,pixel.x));
	float grain = noise(at*3.1)*.6+noise(at*13.)*.4;
	color *= mix(1.,.80+.4*grain,1.-smoothstep(.03,.16,widest));
	float fine = max(joint(at.x,16.,.16,pixel.x),joint(at.y,8.,.12,pixel.y));
	float course = max(joint(at.x,256.,3.,pixel.x),joint(at.y,512.,4.,pixel.y));
	float grand = joint(at.x,4096.,64.,pixel.x);
	color *= (1.-.42*fine)*(1.-.5*course)*(1.-.55*grand);
	// Damp, moss-stained foot within reach of soil and spray.
	float damp = (1.-smoothstep(0.,1.,(metre.y-120.)/(420.+900.*broad)))*(.35+.65*streak);
	color = mix(color,vec3(.085,.105,.070),.62*damp);

	// The star stands at the zenith: vertical faces see only sky and ground.
	float sun = 0.;
	float shade = 1.;
	if (kind==4) {
		sun = 1.1*n.y;
		color = mix(color,vec3(.72,.74,.74),.8);
	} else if (kind==5) shade = .34;
	else if (kind==3) shade = .42;
	else if (kind==2) shade = .74;
	else if (kind==1) {
		float side = 24576.-abs(UV.x);
		shade = .72-.26*exp(-side/3200.);
	}
	// Ribs end some way off. Reach the flat surface behind them gradually.
	if (kind!=4) shade = mix(shade,.74,smoothstep(1.4e6,4.0e6,abs(metre.x)));
	float up = max(metre.y,0.);
	float sky = (.035+.40*sqrt(daylight))*(.5+.5*n.y)*mix(.12,1.,exp(-up/14000.));
	float bounce = .40*daylight*(.5-.5*n.y);
	color *= shade*(sky*vec3(.72,.87,1.)+bounce*vec3(1.,.97,.88))+sun*daylight*vec3(1.,.96,.88);

	float tau = extinction*layer(max(eye.y,0.),up,len,HAZE_DEPTH);
	vec3 air = AIR*layer(max(eye.y,0.),up,len,AIR_DEPTH);
	ALBEDO = color*exp(clamp(air.g-air,vec3(-3.),vec3(.3)));
	ALPHA = exp(-tau-air.g);
	if (!(ALPHA>.001)) discard;
	vec4 clip = PROJECTION_MATRIX*vec4(VERTEX,1.);
	DEPTH = clamp(clip.z/clip.w,0.,1.);
}
