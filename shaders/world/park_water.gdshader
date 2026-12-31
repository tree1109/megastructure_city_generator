shader_type spatial;
// Still and running water of a park. COLOR.r is the depth over 5 m, COLOR.g is
// 1 where it runs, COLOR.b the foam, COLOR.a the cover at the end of a stream.
render_mode diffuse_lambert, specular_schlick_ggx, cull_disabled, depth_draw_always;
#include "res://shaders/world/surface_style.gdshaderinc"
instance uniform float front = 1e6; // Metres down the bed that the water has come.
varying vec3 at;

void vertex() {
	// It comes low, and rises behind its head.
	if (COLOR.g>.5) VERTEX.y -= .22*smoothstep(9.,0.,front-UV.y);
	at = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
}

float dice(vec2 p) {
	p = mod(p,4096.);
	vec3 a = fract(vec3(p.xyx)*.1031);
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}

float cloud(vec2 p) {
	vec2 a = floor(p);
	vec2 t = fract(p);
	t = t*t*(3.-2.*t);
	return mix(mix(dice(a),dice(a+vec2(1,0)),t.x),mix(dice(a+vec2(0,1)),dice(a+1.),t.x),t.y);
}

void fragment() {
	SurfaceSample pixels = surface_sample(at,vec3(0.,1.,0.),mat3(VIEW_MATRIX));
	float px = clamp(length(fwidth(at.xz)),0.,50.);
	float keep = 1.-smoothstep(.25,1.4,px);
	float runs = step(.5,COLOR.g);
	// The head of the water in a dry bed: ragged, thin and full of foam.
	float lead = mix(1e6,front-UV.y+1.6*(cloud(at.xz*.9)-.5)+.25*UV.x*UV.x*-.12,runs);
	if (lead<0.) discard;
	float head = smoothstep(7.,0.,lead);
	// Ripples travel down a stream and drift on the lake.
	vec2 q = mix((at.xz+(pixels.shift*mat3(VIEW_MATRIX)).xz)*.9+vec2(TIME*.22,TIME*.13),vec2(UV.x*1.6,UV.y*.35-TIME*.55),runs);
	float a = cloud(q*1.7)-.5;
	float b = cloud(q*4.1+vec2(7.,-TIME*.4))-.5;
	float c = cloud(q*.35+3.)-.5;
	float deep = clamp(COLOR.r*3.+.25,0.,1.);
	vec3 ink = mix(vec3(.060,.080,.052),vec3(.014,.044,.048),deep);
	float froth = max(COLOR.b,head);
	float foam = froth*smoothstep(.35,.65,cloud(vec2(UV.x*3.,UV.y*1.2-TIME*2.2))+.35*cloud(at.xz*3.)+froth*.35-.15+.3*head);
	vec3 flat_up = normalize(mat3(VIEW_MATRIX)*vec3(0.,1.,0.));
	vec3 tilt = NORMAL+mat3(VIEW_MATRIX)*vec3(a*.10+b*.06,0.,b*.10-a*.05)*keep;
	NORMAL = dot(tilt,tilt)>.01 ? normalize(tilt) : flat_up;
	// The open sky lies on the surface at a low angle.
	float graze = pow(1.-clamp(dot(VIEW,NORMAL),0.,1.),3.);
	ALBEDO = mix(mix(ink*(1.+.25*c),vec3(.17,.26,.31)*(1.+.5*a),.12+.62*graze),vec3(.52,.58,.58),foam);
	// Foam scatters. A shiny one would bloom.
	float broken = smoothstep(.02,.2,froth);
	ROUGHNESS = mix(.24,1.,broken);
	SPECULAR = mix(.5,0.,broken);
	ALPHA = clamp(mix(.62,.97,deep)+foam+.3*graze,0.,1.)*smoothstep(0.,.03,COLOR.a)*smoothstep(0.,1.2,lead);
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO = deck_dither(ALBEDO*pixels.pigment,pixels.pattern);
}
