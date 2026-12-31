// Ambient visibility only. Local lights and the vertical sun are separate.
const float SKY_FLOOR = .012;

float sky_access(float open, float direct) {
	float side = open*sqrt(open);
	return mix(mix(SKY_FLOOR,1.,side),.52+.48*open,direct);
}

// A soffit sees the ground hemisphere. Keep a little diffuse bounce, even
// on the outer silhouettes, and ease into it along flared column heads.
float facing_sky(float access, float normal_y) {
	float bounce = mix(min(SKY_FLOOR,access),access,.16);
	return mix(access,bounce,smoothstep(0.,.95,-normal_y));
}

float sky_irradiance(float day, float access) {
	return (.035+.40*sqrt(day))*access;
}
