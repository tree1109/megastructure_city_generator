// Climate at the corners of a 4096 m plan picks the colours of the ground.
uniform sampler2DArray flora_tones : filter_linear, repeat_disable;

struct Flora {
	vec3 low;
	vec3 high;
	vec3 bare;
	float barren;
};

float corner_mix(vec4 v, vec2 t) {
	return mix(mix(v.x,v.y,t.x),mix(v.z,v.w,t.x),t.y);
}

// `ragged` from 0 to 1 breaks up the border between two zones.
Flora flora_at(vec2 plan, vec4 temperature, vec4 moisture, float ragged) {
	vec2 t = plan/4096.;
	float warm = corner_mix(temperature,t)+(ragged-.5)*2.4;
	float wet = corner_mix(moisture,t)+(ragged-.5)*7.;
	vec2 uv = clamp(vec2((warm+40.)/80.,wet*.01),0.,1.);
	uv = (uv*(vec2(96.,64.)-1.)+.5)/vec2(96.,64.);
	Flora f;
	vec4 low = textureLod(flora_tones,vec3(uv,0.),0.);
	f.low = low.rgb;
	f.barren = low.a;
	f.high = textureLod(flora_tones,vec3(uv,1.),0.).rgb;
	f.bare = textureLod(flora_tones,vec3(uv,2.),0.).rgb;
	return f;
}
