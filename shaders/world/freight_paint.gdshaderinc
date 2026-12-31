// Painted and cast surfaces of the freight line. Colours come from the mesh.
// Dirt runs down walls and gathers low, a little different on every instance.
uniform float roughness = .8;
uniform float metallic = 0.;
uniform float grime = .35;
varying vec3 coat_ink;
varying vec3 coat_at;
varying vec3 coat_face;
varying flat float coat_shift;


vec3 freight_ink(vec3 ink) { return mix(ink/12.92,pow((ink+.055)/1.055,vec3(2.4)),step(.04045,ink)); }

// Varyings can only be set from vertex() itself.
#define FREIGHT_VERTEX coat_ink = freight_ink(COLOR.rgb); coat_at = VERTEX; coat_face = NORMAL; coat_shift = fract(float(INSTANCE_ID)*.618)*97.;

float coat_hash(vec2 p) {
	vec3 a = fract(vec3(p.xyx)*.1031);
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}

float coat_grain(vec2 p) {
	vec2 a = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(coat_hash(a),coat_hash(a+vec2(1,0)),t.x),mix(coat_hash(a+vec2(0,1)),coat_hash(a+1.),t.x),t.y);
}

// Colour, and how much of it is dirt.
vec4 freight_coat() {
	vec3 n = abs(coat_face);
	vec2 q = n.y>.7 ? coat_at.xz : vec2(n.x>n.z ? coat_at.z : coat_at.x,coat_at.y);
	q.x += coat_shift;
	float pixel = length(fwidth(q));
	float fine = 1.-smoothstep(.1,.5,pixel);
	float blot = coat_grain(q*.23)*.6+coat_grain(q*.9)*.4;
	float run = n.y>.7 ? coat_grain(q*2.3) : coat_grain(vec2(q.x*2.6,q.y*.16));
	// Floors are swept by feet and wheels, so they stain softly.
	float level = step(.7,n.y);
	float dirt = smoothstep(.5,mix(.95,1.15,level),blot*.55+mix(.5,run,fine)*.5)*grime*mix(1.,.55,level);
	return vec4(mix(coat_ink*(1.-.16*grime*mix(.5,blot,fine)),vec3(.052,.047,.04),dirt),dirt);
}
