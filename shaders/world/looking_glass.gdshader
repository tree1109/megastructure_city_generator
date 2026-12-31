shader_type spatial;
render_mode ambient_light_disabled, depth_draw_never, shadows_disabled;
#include "res://shaders/world/surface_style.gdshaderinc"
// A mirror, the pane of a shop window, or water on the ground. What stands in
// front of it is drawn by mirror_view.gd; everything else is only a dusky tone.
uniform sampler2D image : filter_linear, repeat_disable, hint_default_transparent;
uniform bool live = false;
uniform int kind = 0; // 0 mirror, 1 pane, 2 puddle
uniform vec3 dusk : source_color = vec3(.045,.06,.075);
uniform vec2 size = vec2(1.);
uniform float seed = 0.;
uniform float rain = 0.;
uniform vec4 rings[6]; // Of feet in the water: metres from the middle, age, strength.
varying vec2 at; // Metres from the middle.

float hash(vec2 p) { return fract(sin(dot(p,vec2(127.1,311.7))+seed)*43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.,1.)),f.x),f.y);
}
float cloudy(vec2 p) { return noise(p)*.55+noise(p*2.3+7.)*.3+noise(p*5.1+3.)*.15; }

void vertex() { at = (UV-.5)*size; }

vec2 ripples(out float foam) {
	vec2 push = vec2(0.);
	foam = 0.;
	for (int i = 0; i<6; i++) {
		float age = rings[i].z;
		if (rings[i].w<=0. || age>2.2) continue;
		vec2 off = at-rings[i].xy;
		float r = length(off);
		float front = .06+age*.75;
		float wave = sin((r-front)*34.)*exp(-pow((r-front)*6.5,2.))*rings[i].w*exp(-age*1.7);
		push += off/max(r,.01)*wave;
		foam += abs(wave)*.12;
	}
	// Drops of rain, one to a cell at a time.
	if (rain>.02) {
		vec2 cell = floor(at*4.);
		float beat = TIME*1.3+hash(cell)*7.;
		vec2 spot = (cell+.25+.5*vec2(hash(cell+floor(beat)),hash(cell+floor(beat)+9.)))/4.;
		vec2 off = at-spot;
		float r = length(off);
		float age = fract(beat);
		push += off/max(r,.004)*sin((r-age*.2)*110.)*exp(-pow((r-age*.2)*26.,2.))*(1.-age)*rain*.8;
	}
	return push;
}

void fragment() {
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	float foam = 0.;
	vec2 push = vec2(0.);
	float edge = 1.;
	float damp = 0.;
	if (kind==2) {
		vec2 u = at/(size*.5);
		float r = length(u)+(cloudy(at*1.15+seed)-.5)*.62;
		edge = 1.-smoothstep(.74,.80,r);
		damp = 1.-smoothstep(.78,.98,r); // Wet ground around it.
		push = ripples(foam);
		push += (vec2(noise(at*3.+TIME*.35),noise(at*3.-TIME*.3+5.))-.5)*.03;
	}
	else if (kind==1) push = (vec2(noise(at*1.4),noise(at*1.4+4.))-.5)*.10; // Old glass.
	else push = (vec2(noise(at*2.2),noise(at*2.2+4.))-.5)*.02;
	vec2 uv = vec2(1.-SCREEN_UV.x,SCREEN_UV.y)+push*(kind==2 ? .045 : .02);
	vec4 seen = live ? textureLod(image,uv,0.) : vec4(0.);
	vec3 beyond = dusk*mix(1.25,.55,smoothstep(0.,1.,SCREEN_UV.y));
	vec3 image_light = mix(beyond,seen.rgb,seen.a);
	float facing = clamp(dot(NORMAL,VIEW),0.,1.);
	float glance = pow(1.-facing,5.);
	ALBEDO = vec3(0.);
	METALLIC = 0.;
	SPECULAR = .35;
	ROUGHNESS = .12;
	if (kind==0) {
		// The silver went from the edges first, and nobody dusted it.
		vec2 u = abs(at)/(size*.5);
		float bald = smoothstep(.72,.84,cloudy(at*5.)+smoothstep(.70,1.02,max(u.x,u.y))*.40);
		float dust = smoothstep(.35,.9,cloudy(at*2.6+11.))*.12+.03;
		EMISSION = image_light*vec3(.90,.94,.92)*(1.-dust)*(1.-bald*.86);
		ALBEDO = mix(vec3(.30,.29,.26)*dust,vec3(.055,.05,.045),bald);
		ROUGHNESS = mix(.15,.8,bald);
		ALPHA = 1.;
	}
	else if (kind==1) {
		float smear = smoothstep(.42,.85,cloudy(at*vec2(1.3,.8)+2.));
		float share = mix(.42,.92,glance);
		EMISSION = image_light*share;
		ALBEDO = vec3(.07,.066,.06)*smear*.5;
		ALPHA = clamp(.16+smear*.08+glance*.6+seen.a*.34,0.,1.);
		EMISSION /= max(ALPHA,.2);
	}
	else {
		float share = mix(.50,.95,glance);
		EMISSION = image_light*share*edge+dusk*foam*3.;
		ALBEDO = vec3(.018,.019,.018);
		ROUGHNESS = mix(.55,.07,edge);
		ALPHA = max(edge*mix(.80,.97,glance),damp*.42);
		NORMAL = normalize(NORMAL+(VIEW_MATRIX*vec4(push.x,0.,push.y,0.)).xyz*.6*edge);
	}
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO = deck_dither(ALBEDO*pixels.pigment,pixels.pattern);
}
