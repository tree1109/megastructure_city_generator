shader_type canvas_item;
// One level of the distant map. Colour is the pigment of the land, alpha the
// terrain height in metres. Evaluates RingWorld.sample_at() on the GPU.
render_mode unshaded, blend_disabled;
uniform sampler2D table : filter_nearest, repeat_disable;
uniform sampler2D plans : filter_linear, repeat_disable;
uniform sampler2DArray flora_tones : filter_linear, repeat_disable;
uniform sampler2D canopy_tones : filter_linear, repeat_disable;
uniform vec4 phase[23];
uniform vec4 place[23];
uniform vec2 span; // Metres.
uniform vec2 texel; // Metres per texel.
uniform float low_z; // World Z of the first row.
uniform ivec2 corner; // World bays of the low corner, wrapped.
uniform bool drawn = false; // Structures are drawn one by one.
uniform bool wooded = false; // Stands of trees are resolved.
// The trial land, see trial_land.gd.
uniform bool land_on = false;
uniform sampler2D land_height : filter_linear_mipmap, repeat_disable;
uniform sampler2D land_ground : filter_linear_mipmap, repeat_disable;
uniform sampler2D land_settle : filter_linear, repeat_disable;
uniform sampler2D land_water : filter_linear_mipmap, repeat_disable; // Share under rivers.
uniform vec2 land_offset; // From the low corner of the region to that of the window, metres.
const float LAND_SPAN = 327680.;
const float HALF_WIDTH = 2097152.;
const vec2 GRAD[8] = vec2[8](vec2(1.,0.),vec2(-1.,0.),vec2(0.,-1.),vec2(0.,1.),
	vec2(.7071,.7071),vec2(-.7071,.7071),vec2(.7071,-.7071),vec2(-.7071,-.7071));

vec2 slope(int first, int row, ivec2 k) {
	int n = first+k.y*row+k.x;
	return GRAD[int(texelFetch(table,ivec2(n&1023,n>>10),0).r*255.+.5)];
}

float octave(int slot, vec2 uv) {
	vec4 at = place[slot];
	if (at.z<=0.) return 0.;
	vec2 p = phase[slot].xy+uv*phase[slot].zw;
	vec2 cell = floor(p);
	vec2 f = p-cell;
	vec2 t = f*f*f*(f*(f*6.-15.)+10.);
	ivec2 k = ivec2(cell);
	int first = int(at.x);
	int row = int(at.y);
	return at.z*mix(
		mix(dot(slope(first,row,k),f),dot(slope(first,row,k+ivec2(1,0)),f-vec2(1.,0.)),t.x),
		mix(dot(slope(first,row,k+ivec2(0,1)),f-vec2(0.,1.)),dot(slope(first,row,k+ivec2(1)),f-1.),t.x),t.y);
}

float noise(int channel, vec2 uv) {
	return octave(channel*3,uv)+octave(channel*3+1,uv)+octave(channel*3+2,uv);
}

float speck(ivec2 k) {
	vec3 s = fract(vec3(k.xyx&ivec3(4095))*vec3(.1031,.1030,.0973));
	s += dot(s,s.yzx+33.33);
	return fract((s.x+s.y)*s.z);
}

float patches(vec2 bay, float cells) {
	vec2 p = bay/cells;
	ivec2 k = ivec2(floor(p));
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(speck(k),speck(k+ivec2(1,0)),t.x),mix(speck(k+ivec2(0,1)),speck(k+1),t.x),t.y);
}

void fragment() {
	// Fields.
	float z = clamp(low_z+UV.y*span.y,-HALF_WIDTH,HALF_WIDTH);
	float latitude = abs(z/HALF_WIDTH);
	float land = noise(0,UV);
	float ridge = max(0.,.45-abs(noise(1,UV)));
	float height = clamp(350.+land*5300.+ridge*3400.*smoothstep(-.1,.4,land)+noise(2,UV)*650.,-3000.,5000.);
	vec2 at = land_offset+UV*span;
	bool surveyed = land_on && min(at.x,at.y)>=0. && max(at.x,at.y)<LAND_SPAN;
	float fine = max(0.,log2(texel.x/256.));
	at = (at/256.+.5)/1281.;
	if (surveyed) height = textureLod(land_height,at,fine).r;
	float temp = clamp(31.-49.*latitude*latitude-.0055*max(height,0.)+noise(3,UV)*19.,-40.,40.);
	float wet = clamp(.52+noise(4,UV)*.96-height*.000065,0.,1.);
	float habitable = (1.-smoothstep(5.,39.,abs(temp-16.)))*smoothstep(.04,.45,wet);
	float shore = smoothstep(-300.,120.,height);
	if (surveyed) shore *= textureLod(land_settle,((land_offset+UV*span)/4096.+.5)/81.,0.).r;
	float civ = shore*clamp(.25+habitable*.50+noise(5,UV)*.85,0.,1.);
	float cover = shore*smoothstep(.22,.94,civ+noise(6,UV)*.62);

	// Ground as the distant pages show it. Patches run on across windows.
	vec2 bay = vec2(corner)+UV*span/256.;
	float ragged = 0.;
	for (int i=0; i<5; i++) {
		float cells = exp2(float(i*2)-1.); // 128 m to 32 km.
		float w = smoothstep(1.,3.,cells*256./texel.x)*(1.+.25*float(i));
		if (w>0.) ragged += w*(patches(bay+float(i)*17.3,cells)-.5);
	}
	ragged *= .32; // Octaves lost to coarse texels leave their mean.
	vec2 uv = clamp(vec2((temp+ragged*2.4+40.)/80.,wet+ragged*.07),0.,1.);
	uv = (uv*(vec2(96.,64.)-1.)+.5)/vec2(96.,64.);
	vec4 low = textureLod(flora_tones,vec3(uv,0.),0.);
	vec3 high = textureLod(flora_tones,vec3(uv,1.),0.).rgb;
	vec3 soil = textureLod(flora_tones,vec3(uv,2.),0.).rgb;
	float bare = clamp(.35+low.a,0.,1.);
	vec3 color = 1.15*mix(mix(low.rgb,soil*.45,bare),mix(high,soil,bare),clamp(.5+ragged*.8,0.,1.));
	float open = 1.; // Room for trees.
	if (surveyed) {
		vec4 land = textureLod(land_ground,at,fine);
		float cold = -20.+60.*land.b-.0055*max(height,0.)+ragged*3.;
		float rock = smoothstep(.1,.45,land.a);
		float snow = (1.-smoothstep(-7.,-3.,cold))*(1.-.95*rock);
		float sand = smoothstep(.3,.7,land.r);
		color = mix(mix(mix(color,1.15*vec3(.43,.35,.225),sand),1.15*vec3(.088,.082,.076),rock),1.15*vec3(.74,.79,.84),snow);
		float river = textureLod(land_water,at,fine).r;
		color = mix(color,vec3(.022,.105,.122),river);
		open = (1.-max(max(sand,rock),snow))*(1.-river);
	}
	vec4 wood = textureLod(canopy_tones,uv,0.);
	float stand = wood.a;
	if (wooded) stand = wood.a<.05 ? 0. : smoothstep(-.03,.05,octave(21,UV)+octave(22,UV)-mix(.52,-.52,wood.a));
	stand *= step(26.,height)*open;
	color = mix(color,wood.rgb/max(wood.a,.01)*(1.+.25*ragged),stand);

	// Structures. Red is their outline, green the storey, blue the roads.
	float dev = cover*.48+civ*.52;
	vec3 plan = texture(plans,UV).rgb;
	float built = plan.r;
	float storey = plan.g/max(plan.r,.01);
	if (!drawn) {
		// Expected share of all structures the region planner would place.
		built = smoothstep(.16,.77,dev)*mix(.09,.75,smoothstep(.72,.75,dev))*step(24.,height);
		storey = .7;
	}
	float plot = mix(.5,speck(ivec2(floor(bay))),1.-smoothstep(200.,600.,texel.x));
	float street = 1.-smoothstep(.10,.16,min(abs(fract(bay.x)-.5),abs(fract(bay.y)-.5)));
	street = mix(street,.24,smoothstep(40.,130.,texel.x));
	vec3 deck = mix(vec3(.085,.108,.112),vec3(.155,.170,.165),plot);
	deck = mix(deck,vec3(.060,.085,.040),smoothstep(.62,.80,plot)*.8);
	deck *= mix(.62,1.06,storey)*(1.-.35*street);
	color = mix(color,deck,built);
	color = mix(color,vec3(.049,.057,.061),plan.b*(1.-built));
	COLOR = vec4(color,height);
}
