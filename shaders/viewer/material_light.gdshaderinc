// Only compiled by the street in material_ground.gd. A zero rate bypasses
// that stage. The shadow receiver, diffuse sample and highlight can differ.
uniform float diffuse_grid = 0.;
uniform float specular_grid = 0.;
uniform float shadow_grid = 0.;
uniform float light_steps = 0.;
uniform vec4 yard_bulbs[3]; // World position and range, unit attenuation exponent.
varying vec4 yard_mask; // Preview side, threshold, footprint and relief.

vec3 relief(vec3 p, vec3 n, mat3 view_basis, float bump) {
	vec2 uv = abs(n.y)>.7 ? p.xz : vec2(p.x+p.z,p.y);
	vec3 along = normalize(cross(abs(n.y)>.7 ? vec3(0.,0.,1.) : vec3(0.,1.,0.),n));
	vec2 slope = (vec2(grain(uv*18.),grain(uv*64.))-.5)*bump*2.;
	return normalize(view_basis*(n+along*slope.x+cross(n,along)*slope.y));
}

// Quantise brightness, not channels, so a lantern keeps its hue. Compress
// highlights before rounding and retain the brightest HDR samples.
vec3 yard_tones(vec3 energy, vec2 pattern) {
	if (light_steps<2.) return deck_dither(energy,pattern);
	float value = max(energy.r,max(energy.g,energy.b));
	if (value<.00001) return energy;
	float bands = max(light_steps-1.,1.);
	float t = sqrt(value/(value+1.));
	float bias = (.5-pattern.x)*pattern.y;
	float level = floor(t*bands+.5+bias)/bands;
	float gain = level*level/max(1.-level*level,.001);
	return energy*(level>=1. ? max(1.,bands*.55/value) : gain/value);
}

// Godot supplies the combined distance attenuation and shadow visibility.
// Keep the visibility at LIGHT_VERTEX, correcting just the radial falloff
// for each of the two independent samples.
float yard_falloff(vec3 ray, float radius) {
	float d = max(.01,length(ray));
	float r = d/max(radius,.01);
	float edge = max(1.-r*r*r*r,0.);
	return edge*edge/d;
}

vec4 yard_bulb(vec3 origin, vec3 light_dir, mat4 view_matrix) {
	float best = -2.;
	vec4 source = vec4(0.);
	for (int i=0;i<3;i++) {
		vec4 bulb = yard_bulbs[i];
		vec3 pos = (view_matrix*vec4(bulb.xyz,1.)).xyz;
		float score = dot(normalize(pos-origin),light_dir);
		if (bulb.w>0. && score>best) {
			best = score;
			source = vec4(pos,bulb.w);
		}
	}
	return source;
}
