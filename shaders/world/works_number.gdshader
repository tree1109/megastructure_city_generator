shader_type spatial;
// A stencilled digit painted on the concrete of an automated works. The paint
// only scales the wall behind it, so it keeps that wall's light and haze.
render_mode unshaded, blend_mul, depth_draw_never, shadows_disabled, fog_disabled;
uniform float lift : hint_range(0.,1.) = 0.;
varying flat vec3 mark; // Digit, wear, salt.
varying flat float tall;
varying float range_m;

float hash2(vec2 p) {
	vec3 a = fract(vec3(p.xyx)*.1031);
	a += dot(a,a.yzx+33.33);
	return fract((a.x+a.y)*a.z);
}

float grain(vec2 p) {
	vec2 a = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(hash2(a),hash2(a+vec2(1,0)),t.x),mix(hash2(a+vec2(0,1)),hash2(a+1.),t.x),t.y);
}

float bar(vec2 p, vec2 a, vec2 b) {
	// Square ends, as cut from sheet metal.
	vec2 d = b-a;
	float l = length(d);
	d /= l;
	vec2 q = p-(a+b)*.5;
	vec2 e = abs(vec2(dot(q,d),dot(q,vec2(-d.y,d.x))))-vec2(l*.5,.07);
	return length(max(e,0.))+min(max(e.x,e.y),0.);
}

float ring(vec2 p, vec2 c, float r) { return abs(length(p-c)-r)-.07; }

// Distance to one digit of height 1, centred on the origin.
float digit(int n, vec2 p) {
	float d = 1.;
	if (n==0) {
		vec2 q = abs(p)-vec2(0.,.21);
		d = abs(length(vec2(q.x,max(q.y,0.)))-.22)-.07;
	} else if (n==1) d = min(bar(p,vec2(.05,.5),vec2(.05,-.5)),bar(p,vec2(.04,.43),vec2(-.17,.27)));
	else if (n==2) {
		d = max(ring(p,vec2(0.,.21),.22),min(-p.y+.21,dot(p-vec2(0.,.21),vec2(-.62,-.78))));
		d = min(d,bar(p,vec2(.185,.1),vec2(-.2,-.41)));
		d = min(d,bar(p,vec2(-.27,-.43),vec2(.27,-.43)));
	} else if (n==3) {
		d = max(ring(p,vec2(-.01,.215),.215),min(-p.x-.01,-p.y+.25));
		d = min(d,max(ring(p,vec2(-.01,-.205),.225),min(-p.x-.01,p.y+.24)));
	} else if (n==4) {
		d = min(bar(p,vec2(.05,.47),vec2(-.24,-.17)),bar(p,vec2(-.29,-.2),vec2(.29,-.2)));
		d = min(d,bar(p,vec2(.12,.16),vec2(.12,-.5)));
	} else if (n==5) {
		d = min(bar(p,vec2(-.2,.43),vec2(.25,.43)),bar(p,vec2(-.17,.45),vec2(-.19,.02)));
		d = min(d,max(ring(p,vec2(0.,-.18),.25),min(-p.x-.1,p.y+.27)));
	} else if (n==6 || n==9) {
		if (n==9) p = -p;
		d = min(ring(p,vec2(0.,-.195),.235),bar(p,vec2(-.2,-.08),vec2(.1,.47)));
	} else if (n==7) d = min(bar(p,vec2(-.25,.43),vec2(.25,.43)),bar(p,vec2(.2,.43),vec2(-.07,-.5)));
	else d = min(ring(p,vec2(0.,.235),.195),ring(p,vec2(0.,-.195),.235));
	// The bridges that held the stencil together.
	float bridge = .017-abs(p.x);
	if (n==1 || n==7) bridge = .017-abs(p.y+.12);
	if (n==4) bridge = .017-abs(p.x+.02);
	return max(d,bridge);
}

void vertex() {
	mark = INSTANCE_CUSTOM.xyz;
	tall = length(MODEL_MATRIX[1].xyz);
	range_m = length((MODELVIEW_MATRIX*vec4(VERTEX,1.)).xyz);
}

void fragment() {
	vec2 p = vec2(UV.x,1.-UV.y)-.5;
	vec2 m = p*tall+mark.z*vec2(613.,877.);
	float pixel = max(fwidth(p.y),.0005);
	float edge = digit(int(mark.x+.5),p)+(grain(m*.9)-.5)*.006;
	float ink = smoothstep(pixel,-pixel,edge);
	// Flakes, rain streaks below them and the open joints between the panels.
	float flake = grain(m*.11)*.45+grain(m*.42)*.33+grain(m*1.9)*.22;
	float rain = grain(vec2(m.x*.75,m.y*.035));
	float lost = flake*.62+rain*.38+(.5-UV.y)*-.10;
	float held = 1.-smoothstep(1.-mark.y*.62-.10,1.-mark.y*.62+.10,lost+.12);
	vec2 joint = abs(fract(vec2(p.x*tall/11.+.5,p.y*tall/12.7+.5))-.5)*vec2(11.,12.7);
	float seam = smoothstep(.12,.4,min(joint.x,joint.y));
	ink *= mix(.16,1.,held)*mix(.82,1.,rain)*mix(1.,mix(.5,1.,seam),smoothstep(1800.,500.,range_m));
	ink *= smoothstep(12000.,3500.,range_m)*(1.-lift);
	ALBEDO = mix(vec3(1.),vec3(1.62,1.55,1.40),ink);
}
