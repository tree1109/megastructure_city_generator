// Grass that came back. Broken ground holds the rain, so it is greener than dry
// country around it. `tone` runs from shaded to dry blades.
vec3 war_turf(float tone) { return mix(vec3(.034,.066,.016),vec3(.108,.150,.040),tone); }

// Ground of an old front seen from afar: growth over greyish subsoil.
Flora war_flora(Flora f, float heat) {
	float h = clamp(heat,0.,1.);
	f.barren += .12*h;
	f.bare = mix(f.bare,mix(vec3(dot(f.bare,vec3(.3,.55,.15))),vec3(.20,.185,.16),.5),.75*h);
	float back = smoothstep(0.,.45,h);
	f.low = mix(f.low,war_turf(.25),.8*back);
	f.high = mix(f.high,war_turf(.95),.72*back);
	return f;
}

// Distant pages paint the craters that are too small for their triangles. The
// numbers match scripts/world/ring/battlefield.gd, so each one lies in its place.
uniform ivec2 war_origin; // Corner of the plan in metres of the field.
uniform int war_salt;
uniform vec2 war_great; // The largest crater.
uniform vec3 war_zero; // Middle and radius of a hydrogen crater, if any.

uint war_roll(ivec2 cell, int k) {
	uint h = uint(cell.x)*73856093u ^ uint(cell.y)*19349663u ^ uint(k)*83492791u ^ uint(war_salt);
	h = (h ^ (h>>16u))*0x45d9f3bu;
	h = (h ^ (h>>16u))*0x45d9f3bu;
	return h ^ (h>>16u);
}

float war_part(ivec2 cell, int k) { return float(war_roll(cell,k))/4294967296.; }

// Shade of the ground: dark bowls with a pale rim. `pixel` in metres.
float war_marks(vec2 p, float heat, float pixel) {
	const float SIDE[4] = float[4](14.,44.,160.,1800.);
	const float SHARE[4] = float[4](.92,.85,.7,.6);
	const vec2 RADIUS[4] = vec2[4](vec2(1.9,3.1),vec2(5.,7.5),vec2(15.,20.),vec2(41.,48.));
	const float REACH[4] = float[4](2.1,2.3,2.4,2.5);
	const float MEAN[4] = float[4](.93,.97,.985,1.);
	vec2 q = p+vec2(war_origin);
	float shade = mix(.66,1.,smoothstep(.2,1.,length(q-war_great)/195.));
	if (war_zero.z>0.) {
		float t = length(q-war_zero.xy)/war_zero.z;
		shade *= mix(.84,1.,smoothstep(.3,.95,t))+.14*smoothstep(.85,1.,t)*(1.-smoothstep(1.05,1.6,t));
	}
	for (int kind=0; kind<4; kind++) {
		float side = SIDE[kind];
		float clear = 1.-smoothstep(RADIUS[kind].x*.35,RADIUS[kind].x*1.3,pixel);
		float tone = 1.;
		if (clear>0.) {
			vec2 corner = floor(q/side-.5);
			for (int n=0; n<4; n++) {
				ivec2 cell = ivec2(corner)+ivec2(n&1,n>>1);
				if (war_part(cell,kind*16+1)>=SHARE[kind]*heat) continue;
				vec2 spot = (vec2(cell)+vec2(war_part(cell,kind*16+2),war_part(cell,kind*16+3)))*side;
				float radius = mix(RADIUS[kind].x,RADIUS[kind].y,war_part(cell,kind*16+4));
				if (kind>1) {
					// Large ones never cross the border of a plan.
					vec2 edge = abs(mod(spot,4096.)-2048.);
					if (max(edge.x,edge.y)>2048.-radius*REACH[kind]) continue;
				}
				if (kind==3 && (war_zero.z>0. || length(spot-war_great)<700.)) continue;
				if (length(spot-war_zero.xy)<war_zero.z*1.12) continue;
				float t = length(q-spot)/radius;
				tone *= mix(.42,1.,smoothstep(.35,1.,t))+.16*smoothstep(.8,1.05,t)*(1.-smoothstep(1.05,1.7,t));
			}
		}
		shade *= mix(mix(1.,MEAN[kind],heat),tone,clear);
	}
	return shade;
}
