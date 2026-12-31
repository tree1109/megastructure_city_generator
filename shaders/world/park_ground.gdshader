shader_type spatial;
// Soil, lawn, leaf litter, shores and ways of a park. The mask holds one texel
// per metre: distance to a path, to a road and to water, then how deep in the
// wood. Vertices lie on texels, so both bays of a joint read the same values.
render_mode diffuse_lambert, specular_schlick_ggx;
#include "res://shaders/world/surface_style.gdshaderinc"
uniform sampler2D mask : filter_linear, repeat_disable;
uniform float arid = 0.;
uniform float cold = 0.;
uniform float fronts[8]; // Metres that every stream has water. UV2 names one and the place along it.
varying vec3 at;
varying vec3 up;
varying float drained;

void vertex() {
	at = (MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
	up = NORMAL;
	drained = UV2.x<.5 ? 0. : smoothstep(-2.,3.,UV2.y-fronts[int(UV2.x+.5)-1]);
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

// Grain fades to its mean where a pixel covers it.
float grain(vec2 p, float rate, float px) {
	return mix(cloud(p*rate),.5,smoothstep(.25,.8,rate*px));
}

void fragment() {
	SurfaceSample pixels = surface_sample(at,NORMAL*mat3(VIEW_MATRIX),mat3(VIEW_MATRIX));
	vec2 p = at.xz;
	float px = length(fwidth(p));
	vec4 m = texture(mask,UV);
	float path = (m.r-.5)*255./16.;
	float road = (m.g-.5)*255./16.;
	float wet = (m.b-.5)*255./12.;
	float wood = m.a-.5;
	float wide = grain(p,.045,px);
	float patchy = grain(p,.23,px);
	float mid = grain(p,1.1,px);
	float fine = grain(p,5.3,px);
	float grit = grain(p,17.,px);
	vec3 lush = vec3(.040,.078,.026);
	vec3 dry = vec3(.118,.136,.050);
	lush = mix(mix(lush,vec3(.17,.145,.058),arid),vec3(.050,.066,.040),cold*(1.-arid));
	dry = mix(mix(dry,vec3(.29,.225,.115),arid),vec3(.135,.128,.062),cold*(1.-arid));
	vec3 soil = vec3(.150,.100,.062);
	vec3 dark = vec3(.060,.050,.030);
	vec3 c = mix(lush,dry,clamp(.12+.85*(wide*.55+patchy*.45)+.25*(mid-.5),0.,1.)*.68);
	c *= .78+.44*fine;
	// Leaf litter under the trees.
	float shade = smoothstep(-.02,.16,wood+.10*(patchy-.5));
	c = mix(c,mix(dark*1.15,vec3(.105,.082,.040),mid*.8+.2*fine)*(.75+.5*grit),shade*.78);
	// Bare soil where it is steep or worn.
	float steep = 1.-normalize(up).y;
	float bare = smoothstep(.045,.12,steep+.05*(mid-.5)+.03*(fine-.5));
	bare = max(bare,smoothstep(.72,.86,patchy*.6+wide*.3+mid*.2)*.35);
	vec3 earth = soil*(.72+.36*mid+.30*grit);
	c = mix(c,earth,bare*.9);
	// Wet soil at the shore, then gravel under the water.
	float shore = smoothstep(2.6,.2,wet+1.2*(mid-.5));
	c = mix(c,mix(dark*1.2,vec3(.23,.19,.13),fine)*(.8+.4*grit),shore);
	c = mix(c,vec3(.09,.085,.055)*(.7+.6*mid),smoothstep(0.,-1.6,wet));
	// Without water: pale silt, cracked in the middle, with stones and leaves.
	float bare_bed = drained*smoothstep(1.4,-.3,wet+.9*(mid-.5));
	vec2 q = p*2.1+vec2(mid,patchy)*.5;
	vec2 cell = floor(q);
	float one = 9.;
	float two = 9.;
	for (int j = -1; j<=1; j++) for (int i = -1; i<=1; i++) {
		vec2 n = cell+vec2(float(i),float(j));
		float r = distance(q,n+vec2(dice(n),dice(n+37.)));
		if (r<one) { two = one; one = r; } else two = min(two,r);
	}
	float crack = smoothstep(.12,.02,two-one)*smoothstep(-.2,-1.1,wet)*(1.-smoothstep(.1,.35,px));
	vec3 silt = mix(vec3(.165,.135,.092),vec3(.235,.20,.145),patchy*.6+mid*.4)*(.84+.32*grit);
	silt = mix(silt,vec3(.165,.16,.145)*(.7+.6*fine),smoothstep(.58,.72,mid)*.8);
	silt = mix(silt,dark*1.6,smoothstep(.62,.8,wide*.5+patchy*.5)*.55);
	c = mix(c,mix(silt,vec3(.055,.043,.03),crack*.8),bare_bed);
	// Pressed gravel, grown over from the edges. A bank under a bridge has none.
	float level = smoothstep(.09,.04,steep);
	float edge = path+(mid-.5)*.55+(fine-.5)*.35;
	float walk = smoothstep(.12,-.12,edge)*level;
	vec3 gravel = mix(vec3(.33,.29,.22),vec3(.25,.21,.155),mid)*(.82+.36*grit);
	c = mix(c,earth*.9,smoothstep(.9,.1,edge)*.6*(1.-walk)*level);
	c = mix(c,gravel,walk);
	float drive = smoothstep(.06,-.06,road)*level;
	c = mix(c,vec3(.27,.268,.255)*(.85+.3*fine),smoothstep(.62,.5,road)*(1.-drive)*level);
	c = mix(c,vec3(.105,.11,.115)*(.85+.25*mid+.15*grit),drive);
	ALBEDO = c;
	ROUGHNESS = mix(.97,.55,clamp(shore*.6*(1.-drained),0.,1.));
	SPECULAR = .25;
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO = deck_dither(ALBEDO*pixels.pigment,pixels.pattern);
}
