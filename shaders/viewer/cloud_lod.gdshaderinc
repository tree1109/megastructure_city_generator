// Outer weather clipmaps. Ray distances and heights in km relative to the eye.
// Each pair of windows is (new, previous), xy eye UV, z reciprocal width,
// w new share (or previous validity). Overlapping textures never scroll.
uniform bool weather_on = false;
uniform vec2 weather_origin;
uniform vec2 belt_origin;
uniform float belt_front;
uniform float weather_z;
uniform vec4 weather_window[6];
uniform sampler2D weather_0 : filter_linear, repeat_disable;
uniform sampler2D weather_1 : filter_linear, repeat_disable;
uniform sampler2D weather_2 : filter_linear, repeat_disable;
uniform sampler2D previous_0 : filter_linear, repeat_disable;
uniform sampler2D previous_1 : filter_linear, repeat_disable;
uniform sampler2D previous_2 : filter_linear, repeat_disable;
uniform sampler2D tower_map : filter_linear, repeat_disable;
uniform sampler2D tower_old : filter_linear, repeat_disable;

float window_mask(vec2 uv) {
	vec2 a = abs(uv-.5);
	return 1.-smoothstep(.39,.48,max(a.x,a.y));
}

vec4 weather_read(sampler2D fresh, sampler2D old, int index, vec2 p, vec4 fallback, float bias) {
	vec4 now = weather_window[index];
	vec4 last = weather_window[index+1];
	vec2 uv = now.xy+p*now.z;
	vec4 value = mix(fallback,textureLod(fresh,uv+bias,0.),window_mask(uv));
	if (now.w>=1.) return value;
	vec2 was = last.xy+p*last.z;
	vec4 prior = mix(fallback,textureLod(old,was+bias,0.),last.w*window_mask(was));
	return mix(prior,value,now.w);
}

// This window has a sample on each wall and only fades along X. Use the
// same world-anchored approximation for unloaded pages and beyond the cache.
vec4 belt_column(vec2 p) {
	vec2 q = belt_origin+p/1048.576;
	float moisture = .65*shape_noise(q)+.35*shape_noise(q*4.);
	float cover = smoothstep(.18,.82,moisture+.58*(belt_front-.5));
	vec4 mean = vec4(cover,1.25,.62,cover*.72);
	if (weather_window[4].z<=0.) return mean;
	vec2 size = vec2(textureSize(weather_2,0));
	vec2 uv = weather_window[4].xy+p*weather_window[4].z;
	uv.y = .5+(uv.y-.5)*size.x/size.y;
	vec2 bias = vec2(.5/size.x,0.);
	vec4 fresh = mix(mean,textureLod(weather_2,uv+bias,0.),window_mask(vec2(uv.x,.5)));
	if (weather_window[4].w>=1.) return fresh;
	float prev = weather_window[5].x+p.x*weather_window[5].z;
	vec4 prior = mix(mean,textureLod(previous_2,vec2(prev,uv.y)+bias,0.),weather_window[5].w*window_mask(vec2(prev,.5)));
	return mix(prior,fresh,weather_window[4].w);
}

vec4 weather_layer(int layer, vec2 p) {
	// Weather is sampled at lattice nodes, storms at pixel centres.
	vec4 mean = vec4(cloudy,1.25,.62,cloudy*.7);
	if (layer==0) return weather_read(weather_0,previous_0,0,p,mean,.5/48.);
	if (layer==1) return weather_read(weather_1,previous_1,2,p,mean,.5/48.);
	return belt_column(p);
}

// Sample in plan view for the ground shadow and along the ray for the sky.
vec4 regional_column(vec2 p, float dist) {
	if (dist<=380.) return weather_layer(1,p);
	vec4 c = weather_layer(2,p);
	if (dist<560.) c = mix(weather_layer(1,p),c,smoothstep(380.,560.,dist));
	return c;
}

float sheet_detail(vec2 p) {
	vec2 q = (p+weather_origin)/32.768;
	vec2 fold = vec2(shape_noise(q*2.),shape_noise(q*2.+17.))-.5;
	q += fold*.34;
	return .48*shape_noise(q)+.30*shape_noise(q*4.+31.)+.15*shape_noise(q*16.)+.07*shape_noise(q*32.);
}

// As small clouds become subpixel, broaden both opacity and illumination.
// A single pixel then represents part of a front, not a random bright dot.
float sheet_pattern(vec2 p, float footprint) {
	float blend = smoothstep(.5,9.,footprint);
	if (blend<=0.) return sheet_detail(p);
	vec2 q = belt_origin+p/1048.576;
	// Two scales of shear stretch the front into ribbons. Integer lattice
	// rotations preserve the period when the floating origin wraps.
	vec2 warp = vec2(shape_noise(q*3.+13.),shape_noise(q*3.-29.))-.5;
	q += .31*warp;
	float rolls = shape_noise(vec2(dot(q,vec2(3.,2.)),dot(q,vec2(-4.,6.))));
	vec2 fold = vec2(rolls,shape_noise(q*9.))-.5;
	q += .08*fold;
	float wisps = shape_noise(vec2(dot(q,vec2(8.,5.)),dot(q,vec2(-15.,24.))));
	float detail = mix(.55*wisps+.45*rolls,rolls,smoothstep(8.,65.,footprint));
	if (footprint<23.) {
		float fine = shape_noise(q*41.+fold);
		detail = mix(detail,fine,.26*(1.-smoothstep(5.,23.,footprint)));
	}
	if (blend>=1.) return detail;
	return mix(sheet_detail(p),detail,blend);
}

vec3 mapped_shadow(vec2 p, float eye, float pixel) {
	float dist = max(length(p),eye);
	if (pixel>=800.) return vec3(1.);
	vec4 c = regional_column(p,dist);
	float shade = smoothstep(.45,.92,sheet_pattern(p,pixel)+max(c.x,c.w*.74)-.44);
	if (dist<155.) {
		vec4 local = weather_layer(0,p);
		vec4 storm = weather_read(tower_map,tower_old,0,p,vec4(0.),0.);
		float dark = max(max(storm.r,storm.b*.8),max(local.x,local.w*.55));
		shade = mix(dark,shade,smoothstep(104.,155.,dist));
	}
	return mix(vec3(1.),vec3(.42,.50,.61),shade*daylight*cloud_shadow_gain*(1.-smoothstep(160.,800.,pixel)));
}

// Outside the resolved thunderheads, integrate two cloud surfaces instead
// of marching through hundreds of kilometres of empty air.
vec4 cloud_sheets(vec3 d, float eye, float day, float pixel) {
	vec4 sum = vec4(0.);
	if (abs(d.y)<.00001) return sum;
	for (int k=0; k<2; k++) {
		bool high = (k==0)==(d.y>0.);
		float height = high ? 5. : 1.85;
		float t = (height-eye)/d.y;
		if (t<=0.) continue;
		vec2 p = t*d.xz;
		// Follow the ring at orbital distances. This also keeps the projected
		// cloud edge on the inside of the wall in oblique views.
		if (map_on && eye>height) {
			float radius = RING_RADIUS*.001-height;
			float slope;
			t = ring_reach(d,(eye-height)/radius,slope)*radius;
			p = vec2(atan(t*d.x,radius-(eye-height)-t*d.y)*radius,t*d.z);
		}
		float dist = max(length(p),eye);
		float footprint = t*pixel/sqrt(max(abs(d.y),.04));
		if (dist<=104. || footprint>=800.) continue;
		float edge = 1.-smoothstep(2097.152-max(2.152,footprint),2097.152,abs(weather_z+p.y));
		if (edge<=0.) continue;
		vec4 c = regional_column(p,dist);
		float coverage = high ? c.w*.74 : c.x;
		float n = sheet_pattern(p,footprint);
		float aa = smoothstep(4.,64.,footprint);
		float clouds = mix(smoothstep(.47,.94,n+coverage-.44),coverage,aa)*smoothstep(0.,.14,coverage);
		float weight = smoothstep(104.,155.,dist)*(1.-smoothstep(160.,800.,footprint));
		float through = exp(-t*.012*exp(-max(eye-4.,0.)*.18));
		float light = map_on ? ring_day(p.x*1000./RING_RADIUS) : day;
		vec3 ink = mix(vec3(.24,.32,.44),vec3(.95,.97,1.),mix(smoothstep(.32,.87,n),.76,aa))*(light+.017);
		ink = mix(ink,map_air(ink,light,1.,abs(d.y)),smoothstep(60.,200.,eye));
		ink = mix(air_colour(day)*1.28,ink,through);
		float opacity = weight*clouds*edge*mix(.42,.94,through);
		sum += (1.-sum.a)*vec4(ink,1.)*opacity;
	}
	return sum;
}

// Half-resolution pass. March only the intersection with the cloud-bearing
// atmosphere, even when the observer is tens of km above it.
vec4 cloud_horizon(vec3 d, float eye, float day, float pixel, vec2 uv) {
	vec4 sheets = cloud_sheets(d,eye,day,pixel);
	if (eye>=156. || weather_window[0].z==0.) return sheets;
	float horizontal = max(.0001,length(d.xz));
	float aloft = smoothstep(28.,43.,eye);
	float slope = abs(d.y)<.00001 ? .00001 : d.y;
	vec2 bounds = (vec2(.2,17.)-eye)/slope;
	float start = max(min(bounds.x,bounds.y),mix(27.,0.,aloft)/horizontal);
	float stop = min(max(bounds.x,bounds.y),155./horizontal);
	if (stop<=start) return sheets;
	float spacing = (stop-start)/48.;
	float jitter = fract(52.9829189*fract(dot(floor(uv*vec2(1728.,972.)),vec2(.06711056,.00583715))));
	vec4 sum = vec4(0.);
	vec3 mist = air_colour(day)*1.31;
	float weather_mix = max(weather_window[0].w,weather_window[1].w);
	for (int i=0; i<48; i++) {
		float t = start+(float(i)+.32+.36*jitter)*spacing;
		vec2 p = d.xz*t;
		float y = eye+d.y*t;
		float r = t*horizontal;
		float far = max(r,eye);
		float edge = 1.-smoothstep(2096.,2097.152,abs(weather_z+p.y));
		float near = 1.-(1.-aloft)*(1.-smoothstep(27.,39.,r));
		float share = near*(1.-smoothstep(104.,155.,far))*edge*weather_mix;
		if (share<=.001) continue;
		vec4 head = weather_read(tower_map,tower_old,0,p,vec4(0.),0.);
		float peak = head.r+head.b;
		if (peak<.01 && y>8.) continue;
		vec4 c = weather_layer(0,p);
		vec2 q = (p+weather_origin)/8.192;
		float n = shape_noise(q+vec2(.19,.43)*y);
		float b = shape_noise(q*4.-vec2(.21,.42)*y+n);
		float fine = shape_noise(q*16.+vec2(.87,-1.2)*y+2.*b);
		float detail = .49*n+.33*b+.18*fine;
		float z = (y-c.y)/max(.22,c.z);
		float low = smoothstep(.38,.81,c.x+detail-.44)*smoothstep(-.13,.18,z)*(1.-smoothstep(.37,1.24,z+.62*(.5-detail)));
		float mid = smoothstep(.5,.94,c.w+b-.42)*(1.-smoothstep(.05,.49,abs(y-max(4.8,c.y+1.1))));
		low *= smoothstep(0.,.12,c.x);
		mid *= smoothstep(0.,.12,c.w);
		float storm = 0.;
		float relief = .48*(b-.5)+.26*(fine-.5);
		float lit = .28+.32*clamp(z,0.,1.)+relief;
		if (peak>.01) {
			float top = head.g/peak;
			float base = head.a/peak;
			float h = (y-base)/max(.25,top-base);
			float stem = head.r+1.1*(detail-.48)-.29*h;
			float core = smoothstep(.10,.56,stem)*smoothstep(-.04,.1,h)*(1.-smoothstep(.79,1.04,h+.21*(.5-detail)));
			float cap = smoothstep(.14,.72,head.b+.76*(detail-.56))*(1.-smoothstep(.02,.13,abs(h-.88-.21*(detail-.5))));
			storm = max(core,cap);
			lit = mix(lit,.16+.58*smoothstep(.18,.98,h)+relief+.32*(detail-.5),smoothstep(.02,.36,storm));
		}
		float mass = max(max(low,.58*mid),storm);
		if (mass<=.002) continue;
		float extinction = mass*(.74+1.52*abs(d.y));
		float alpha = (1.-exp(-spacing*extinction))*share;
		float through = exp(-t*(.006+.006*haze)*exp(-max(0.,eye-5.)*.16));
		vec3 light = mix(vec3(.09,.15,.23),vec3(.96,.98,1.),smoothstep(.08,.97,lit))*(day+.019);
		vec3 ink = mix(mist,light,through);
		sum += (1.-sum.a)*alpha*vec4(ink,1.);
		if (sum.a>.985) break;
	}
	return sum+(1.-sum.a)*sheets;
}
