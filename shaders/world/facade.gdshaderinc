// Counterpart of scripts/world/ring/facade.gd, which decides where windows are.
// Walls arrive in the frame of their building: X across the front, Z towards
// it, both from -.5 to .5, and Y in storeys from the foot.
struct Facade {
	vec4 lines; // Hall from left to right, corridor from the rear to the front.
	vec4 counts; // Windows left and right of the hall, behind and before the corridor.
	vec3 look; // Windows at the rear, storeys, style.
};
// Where a pixel lies in the bays of its side.
struct Bays {
	vec2 at; // Bays and storeys.
	vec2 aa; // Reach of the pixel in both.
	float count;
	float pitch; // Width of a bay as a share of the side.
};
const float FACADE_BAND = .1;
const float FACADE_BAND_TONE = .7;
// Width, sill and head by style, in 32nds of a bay or a storey.
const float FACADE_OPENING[5] = {16.,11.,19.,13.,15.};
const vec2 FACADE_LIGHTS[3] = {vec2(10.,22.),vec2(6.,22.),vec2(10.,20.)};
// Colour of the infill between the windows of a column, over that of the wall.
const vec3 FACADE_PANEL[5] = {vec3(0.70,0.68,0.61),vec3(0.62,0.72,0.79),vec3(1.00,1.00,1.00),vec3(0.83,0.63,0.53),vec3(0.68,0.78,0.84)};
const vec3 FACADE_FORMS[4] = {vec3(26.,10.,24.),vec3(18.,9.,23.),vec3(20.,10.,21.),vec3(17.,10.,22.)};

vec3 facade_form(Facade f) {
	int style = int(f.look.z+.5);
	if (style<15) return vec3(FACADE_OPENING[style%5],FACADE_LIGHTS[style/5])/32.;
	return FACADE_FORMS[style==15 ? 0 : style/4-3]/32.;
}

float facade_blank(Facade f) {
	int style = int(f.look.z+.5);
	return style<16 ? 0. : float(style&3);
}

Facade facade_none() { return Facade(vec4(0.),vec4(0.),vec3(0.)); }

Facade facade_unpack(int front, int side, int count) {
	Facade f;
	f.lines = vec4(ivec4(front,front>>8,side,side>>8)&ivec4(255))/255.;
	f.counts = vec4(ivec4(front>>16,count>>12,0,count>>15)&ivec4(7));
	f.look = vec3(ivec3(side>>16,count>>5,count)&ivec3(15,127,31));
	return f;
}

// A skyline corner, from its second UV and the fractions of its owner's bay.
Facade facade_corner(vec2 uv, vec2 share, out vec3 wall) {
	int count = int(uv.x)-3;
	Facade f = facade_unpack(int(share.x*524288.),int(share.y*1048576.),count);
	f.counts.z = float(count>>18&3);
	wall = vec3(vec2(ivec2(count>>20,count>>21)&ivec2(1))-.5,uv.y).xzy;
	return f;
}

// Turns the plan of a box into the frame of the building.
vec2 facade_turn(int facing, vec2 at) {
	if (facing==1) return vec2(-at.y,at.x);
	if (facing==2) return -at;
	if (facing==3) return vec2(at.y,-at.x);
	return at;
}

// A corner of an instanced unit box, from its custom data and its alpha.
Facade facade_box(vec4 custom, float alpha, vec3 corner, out vec3 wall, out int facing) {
	int front = int(alpha*16777216.);
	int side = int(custom.b);
	Facade f = facade_unpack(front,side,int(custom.r)>>6);
	f.counts.z = float(side>>22&3);
	facing = side>>20&3;
	float tall = f.look.y-float(front>>19&31)/32.;
	wall = vec3(facade_turn(facing,corner.xz),(corner.y+.5)*tall).xzy;
	return f;
}

// Exposure and wear of such a box.
vec2 facade_weather(float packed) {
	int bits = int(packed);
	return vec2(ivec2(bits,bits>>12)&ivec2(4095))/4095.;
}

// Whether this side is the front or the rear.
bool facade_faces(vec3 wall) { return abs(wall.z)>abs(wall.x); }

Bays facade_bays(Facade f, vec3 wall) {
	vec3 reach = fwidth(wall);
	bool faces = facade_faces(wall);
	float u = (faces ? wall.x : wall.z)+.5;
	vec2 lines = faces ? (wall.z>0. ? f.lines.xy : vec2(1.)) : f.lines.zw;
	vec2 counts = faces ? (wall.z>0. ? f.counts.xy : vec2(f.look.x,0.)) : f.counts.zw;
	vec3 stretch = u<lines.x ? vec3(0.,lines.x,counts.x) : u<lines.y ? vec3(lines,1.) : vec3(lines.y,1.,counts.y);
	Bays b;
	b.count = stretch.z;
	b.pitch = max(stretch.y-stretch.x,.001)/max(stretch.z,1.);
	b.at = vec2((u-stretch.x)/b.pitch,wall.y);
	b.aa = max(vec2((faces ? reach.x : reach.z)/b.pitch,reach.y),vec2(.0005));
	return b;
}

// 1 inside an opening. Openings below the size of a pixel leave their average.
float facade_open(Facade f, Bays b, vec2 at) {
	if (b.count<.5 || at.y<facade_blank(f) || at.y>f.look.y) return 0.;
	vec3 form = facade_form(f);
	vec2 size = vec2(form.x,form.z-form.y);
	vec2 away = abs(fract(at)-vec2(.5,.5*(form.y+form.z)));
	vec2 open = clamp((size*.5-away)/b.aa+.5,0.,1.);
	open = mix(open,size,smoothstep(.4,1.,b.aa));
	return open.x*open.y;
}

// Light of the wall, darker along the slab at the top of every storey.
float facade_course(Facade f, vec3 wall) {
	float aa = max(fwidth(wall.y),.0005);
	if (wall.y<0. || wall.y>f.look.y) return 1.;
	float away = abs(fract(wall.y)-(1.-.5*FACADE_BAND));
	float line = clamp((.5*FACADE_BAND-away)/aa+.5,0.,1.);
	line = mix(line,FACADE_BAND,smoothstep(.3,.8,aa));
	return mix(1.,FACADE_BAND_TONE,line);
}

float facade_glass(Facade f, vec3 wall) {
	Bays b = facade_bays(f,wall);
	return facade_open(f,b,b.at);
}

// Colour of the wall around the openings: courses, and on towers the panels
// that join the windows of a column from head to sill.
vec3 facade_tone(Facade f, vec3 wall) {
	vec3 tone = vec3(facade_course(f,wall));
	int style = int(f.look.z+.5);
	if (style>14) return tone;
	Bays b = facade_bays(f,wall);
	vec3 form = facade_form(f);
	float rise = b.at.y-form.z;
	if (b.count<.5 || rise<0. || rise>f.look.y-1.) return tone;
	vec2 size = vec2(form.x,1.-form.z+form.y);
	vec2 away = abs(vec2(fract(b.at.x),fract(rise-.5*size.y+.5))-.5);
	vec2 cover = clamp((size*.5-away)/b.aa+.5,0.,1.);
	cover = mix(cover,size,smoothstep(.4,1.,b.aa));
	return mix(tone,FACADE_PANEL[style%5],cover.x*cover.y);
}
