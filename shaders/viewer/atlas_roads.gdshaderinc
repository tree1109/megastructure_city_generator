// Lookup for AtlasRoads. Distances are in screen pixels even in an oblique view.
uniform float road_visibility[5];
const vec3 ROAD_COLOR[5] = vec3[5](
	vec3(1.,.74,.16),vec3(1.,.34,.08),vec3(.91,.90,.74),
	vec3(.66,.79,.87),vec3(.40,.55,.64));
const float ROAD_RADIUS[5] = float[5](1.65,1.15,.94,.73,.56);

vec4 road_fetch(sampler2D routes, int slot) {
	return texelFetch(routes,ivec2(slot%512,slot/512),0);
}

vec3 road_overlay(vec3 base, vec2 uv, vec2 dx, vec2 dy, sampler2D routes) {
	mat2 jacobian = mat2(dx,dy);
	if (abs(determinant(jacobian))<1.e-14 || road_visibility[0]<=0.) return base;
	mat2 pixels = inverse(jacobian);
	ivec2 cell = clamp(ivec2(uv*64.),ivec2(0),ivec2(63));
	int header = (cell.y*64+cell.x)*2;
	ivec4 a = ivec4(road_fetch(routes,header));
	ivec2 b = ivec2(road_fetch(routes,header+1).xy);
	int ends[6] = int[6](a.x,a.y,a.z,a.w,b.x,b.y);
	// Keep a stroke inside the halo copied into adjacent lookup bins.
	float pad = .75/(64.*max(length(dx),length(dy)));
	vec3 ink = base;
	for (int grade=4;grade>=0;grade--){
		if (road_visibility[grade]<=0. || ends[grade]==ends[grade+1]) continue;
		float nearest = 100.;
		for (int i=ends[grade];i<ends[grade+1];i++){
			vec4 edge = road_fetch(routes,i);
			vec2 start = pixels*(edge.xy-uv);
			vec2 segment = pixels*(edge.zw-edge.xy);
			float t = clamp(-dot(start,segment)/max(dot(segment,segment),1.e-6),0.,1.);
			vec2 d = start+t*segment;
			nearest = min(nearest,dot(d,d));
		}
		float radius = ROAD_RADIUS[grade];
		float width = grade<=1 ? .95 : .55;
		float dist = sqrt(nearest);
		float border = 1.-smoothstep(radius+width-.55,radius+width+.55,dist);
		float core = 1.-smoothstep(radius-.53,radius+.53,dist);
		vec3 stroke = mix(ink,vec3(.017,.035,.056),border*.84);
		stroke = mix(stroke,ROAD_COLOR[grade],core);
		ink = mix(ink,stroke,road_visibility[grade]*(1.-smoothstep(pad*.65,pad,dist)));
	}
	return ink;
}
