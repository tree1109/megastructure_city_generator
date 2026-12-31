// Move a lighting sample along its surface without moving the geometry.
vec3 pixel_point(vec3 p, vec3 n, float rate, float pixel_width) {
	float scale = max(rate,1.);
	vec3 delta = (floor(p*scale)+.5)/scale-p;
	return p+(delta-n*dot(delta,n))*(1.-smoothstep(.45,1.,pixel_width*scale))*step(1.,rate);
}

// 4x4 Bayer ranks in surface coordinates. Centre thresholds in each bin.
const float BAYER[16] = {
	0., 8., 2.,10.,
	12.,4.,14., 6.,
	3.,11., 1., 9.,
	15.,7.,13., 5.
};

float bayer_threshold(vec2 q) {
	ivec2 cell = ivec2(mod(floor(q*32.),4.));
	return (BAYER[cell.y*4+cell.x]+.5)/16.;
}

// Pick adjacent brightness values without quantising the hue. Blend the
// ordered result into the continuous light, including when pixelation is off.
vec3 deck_dither(vec3 energy, vec2 bayer_sample) {
	if (bayer_sample.y<=0.) return energy;
	float peak = max(energy.r,max(energy.g,energy.b));
	if (peak<.00001) return energy;
	float scaled = sqrt(peak)*8.;
	float rounded = (floor(scaled)+step(bayer_sample.x,fract(scaled)))/8.;
	return energy*mix(1.,rounded*rounded/peak,bayer_sample.y);
}
