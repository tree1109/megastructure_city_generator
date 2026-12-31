// Shared by the lit, streamed geometry and the unlit batches. Work in
// linear colour and plan-local metres so a floating-origin shift is invisible.
vec3 city_fill(vec3 pigment, float sky, float sun) {
	return pigment*(sky*vec3(.68,.85,1.)+sun*vec3(1.,.93,.78));
}

// Share of the light that a wall with `glass` windows sends back. Sides differ,
// as under a sky that is brighter in one direction.
float city_wall(float glass, vec3 n) {
	return (1.-.76*glass)*(.71+.32*max(0.,n.x)+.23*max(0.,-n.z));
}

float city_finish(vec3 metre, vec3 n, float range_m, bool structural) {
	float facade = (1.-smoothstep(.05,.45,abs(n.y)))*(1.-smoothstep(1200.,4800.,range_m));
	vec2 grid = vec2(metre.x+metre.z,metre.y)/vec2(12.,9.);
	vec2 width = max(fwidth(grid),vec2(.001));
	vec2 ribs = 1.-smoothstep(vec2(.04),vec2(.04)+width,abs(fract(grid)-.5));
	ribs = mix(ribs,vec2(.08),smoothstep(.25,.8,width));
	float relief = structural ? 1.-facade*(.035*ribs.x+.05*ribs.y) : 1.;
	return relief*(.81+.15*abs(n.z)+.13*cloud_noise(metre.xz*.006));
}

// Metres below the finished deck. A drip groove under the coping and
// recessed joints at the two skins cast a soft line across adjacent bays.
float deck_edge(vec2 plan, vec3 n, float down) {
	float u = abs(n.x)>abs(n.z) ? plan.y : plan.x;
	vec2 aa = max(fwidth(vec2(u,down)),vec2(.018));
	float joint = abs(mod(u+32.,64.)-32.);
	float cut = min(abs(down-4.),abs(down-38.));
	float reveal = 1.-smoothstep(.35-aa.y,.35+aa.y,cut);
	float lip = 1.-smoothstep(.7-aa.y,.7+aa.y,abs(down-5.));
	float pour = 1.-smoothstep(.21-aa.x,.21+aa.x,joint);
	float wash = 1.-smoothstep(0.,2.6,joint);
	float tone = 1.+.16*(1.-smoothstep(3.,4.,down))-.24*smoothstep(30.,42.,down);
	tone -= (.34*reveal+.17*lip)*(1.-smoothstep(.7,3.,aa.y));
	tone -= (.19*pour+.13*wash*(1.-smoothstep(4.,28.,down)))*(1.-smoothstep(.65,3.,aa.x));
	return tone;
}
