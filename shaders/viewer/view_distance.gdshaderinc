// Include in the sky, water, city and smoke so they meet in the same air.
// Local precipitation and humidity already attenuate geometry in Environment.
vec3 distant_air(vec3 ink, float day, float sight_m, float space_blend) {
	// The last kilometres meet the sky, allowing for the dry air that
	// Environment will blend over this colour on the way to the camera.
	vec3 far_tint = mix(vec3(.021,.037,.074),vec3(.249,.413,.592),sqrt(day));
	return mix(ink,far_tint,smoothstep(6500.,23200.,sight_m)*(1.-space_blend));
}

// Complementary coverage on the detailed page and its cheaper successor.
// Distance on the ground keeps the hand-off in the loaded annulus on ascent.
float skyline_share(float sight_m, float outer_share, float inner_share, float chart_share) {
	float crossfade = smoothstep(8100.,10400.,sight_m);
	// Until inner_share arrives a silhouette may cover its outer approaches.
	return (1.-chart_share)*outer_share*mix(smoothstep(3200.,6000.,sight_m),crossfade,inner_share);
}

float skyline_pixel(vec2 p) {
	return fract(52.9829189*fract(dot(floor(p),vec2(.06711056,.00583715))));
}

// One threshold per pixel. Low values belong to the silhouette, high ones
// to the aerial chart, and the detailed page fills the space between them.
bool page_dissolved(vec2 pixel, float radius, float edge_gain, float remaining) {
	float fade = max(1.-remaining,edge_gain*smoothstep(7000.,10400.,radius));
	return skyline_pixel(pixel)>=1.-fade;
}
