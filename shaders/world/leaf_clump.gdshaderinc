float speck(vec3 p) {
	p = fract(p*vec3(.1031,.1030,.0973));
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}

float clump(vec3 p) {
	vec3 c = floor(p);
	vec3 t = smoothstep(vec3(0.),vec3(1.),fract(p));
	vec4 low = vec4(speck(c),speck(c+vec3(1,0,0)),speck(c+vec3(0,1,0)),speck(c+vec3(1,1,0)));
	vec4 high = vec4(speck(c+vec3(0,0,1)),speck(c+vec3(1,0,1)),speck(c+vec3(0,1,1)),speck(c+1.));
	vec4 mid = mix(low,high,t.z);
	return mix(mix(mid.x,mid.y,t.x),mix(mid.z,mid.w,t.x),t.y);
}
