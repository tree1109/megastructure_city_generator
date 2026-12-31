shader_type spatial;
render_mode cull_disabled;
#include "res://shaders/viewer/roofed.gdshaderinc"
// Vertex alpha: 1 dry outside, .5 the lined bore, .3 standing and 0 falling
// water. UV above zero marks a tread, in metres along and across it.
varying vec4 tint;
varying vec3 local;
varying vec3 face;

void vertex() {
	tint = OUTPUT_IS_SRGB ? COLOR : vec4(pow(COLOR.rgb,vec3(2.2)),COLOR.a);
	local = VERTEX;
	face = NORMAL;
}

float grain(vec3 p) {
	p = fract(p*vec3(.1031,.103,.0973));
	p += dot(p,p.yzx+33.33);
	return fract((p.x+p.y)*p.z);
}

float cloud(vec3 p) {
	vec3 i = floor(p);
	vec3 f = p-i;
	f = f*f*(3.-2.*f);
	vec4 a = vec4(grain(i),grain(i+vec3(1,0,0)),grain(i+vec3(0,1,0)),grain(i+vec3(1,1,0)));
	vec4 b = vec4(grain(i+vec3(0,0,1)),grain(i+vec3(1,0,1)),grain(i+vec3(0,1,1)),grain(i+vec3(1,1,1)));
	vec4 c = mix(a,b,f.z);
	vec2 d = mix(c.xz,c.yw,f.x);
	return mix(d.x,d.y,f.y);
}

void fragment() {
	vec3 n = normalize(cross(dFdy(VERTEX),dFdx(VERTEX)));
	if (dot(n,VERTEX)>0.) n = -n;
	NORMAL = n;
	SurfaceSample pixels = part_sample(VERTEX,NORMAL,MODEL_MATRIX,VIEW_MATRIX);
	float fade = 1.-smoothstep(.05,.5,length(fwidth(local)));
	if (tint.a<.25) {
		// Ropes of water, faster than the eye follows a single drop.
		vec3 p = vec3(local.xz*8.,local.y*.4+TIME*4.6);
		float rope = cloud(p.xzy)*.65+cloud(p.xzy*vec3(2.7,2.,2.7))*.35;
		if (rope<.46-.2*(1.-fade)) discard;
		ALBEDO = mix(tint.rgb*.7,vec3(.5,.52,.42),smoothstep(.6,.85,rope));
		EMISSION = ALBEDO*.06;
		ROUGHNESS = .25;
	} else if (tint.a<.4) {
		// Slow scum with bright threads where the surface tears.
		vec2 p = local.xz*1.3;
		float swirl = cloud(vec3(p,TIME*.25)+cloud(vec3(p*.7,TIME*.13))*2.2);
		float foam = smoothstep(.68,.86,swirl)*fade;
		ALBEDO = mix(tint.rgb*(.3+.4*swirl),vec3(.3,.31,.2),foam);
		SPECULAR = .25;
		EMISSION = ALBEDO*.08;
		ROUGHNESS = mix(.3,.7,foam);
	} else {
		bool wall = abs(face.y)<.5;
		// Cast in rings of three metres. Rust and lime run down from the joints.
		float ring = fract(local.y/3.);
		float joint = wall ? (1.-smoothstep(.01,.03,min(ring,1.-ring)))*fade : 0.;
		float runs = wall ? cloud(vec3(local.x*1.7,local.y*.07,local.z*1.7)) : cloud(local*vec3(.5));
		float fine = cloud(local*vec3(5.))*.6+cloud(local*vec3(17.))*.4;
		vec3 ink = tint.rgb*(.72+.5*runs+(fine-.5)*.4*fade)*(1.-.45*joint);
		float inside = step(tint.a,.75);
		float wet = inside*smoothstep(.45,.75,runs);
		ALBEDO = mix(ink,ink*vec3(.55,.66,.42),wet*.8);
		ROUGHNESS = mix(.92,.42,wet);
		if (UV.x>.5) {
			// Bearing bars of a steel grating, with a frame at either end.
			vec2 mesh = vec2(UV.y*13.,(UV.x-1.)*8.);
			vec2 aa = fwidth(mesh);
			vec2 bar = smoothstep(vec2(.30),vec2(.30)+aa+.02,abs(fract(mesh)-.5));
			float hole = (1.-max(bar.x,bar.y))*(1.-smoothstep(.25,.8,max(aa.x,aa.y)));
			ALBEDO *= mix(1.,.3,max(hole,.45*smoothstep(.25,.8,max(aa.x,aa.y))));
		}
		// Fixtures along the stair light the narrow bore evenly.
		EMISSION = ALBEDO*vec3(1.,.8,.5)*.16*inside;
	}
	vec3 facing = normalize(mat3(INV_VIEW_MATRIX)*n);
	vec2 light = roofed((INV_VIEW_MATRIX*vec4(VERTEX,1.)).xyz,facing,length(VERTEX));
	local_light = 1.;
	far_sun = light.y;
	vec2 fill = skylight(light.x*wall_light(facing));
	AO = fill.x;
	IRRADIANCE = vec4(0.,0.,0.,fill.y);
	RADIANCE = vec4(0.,0.,0.,mirrored(light.x,ROUGHNESS));
	LIGHT_VERTEX = VERTEX+pixels.shift;
	ALBEDO *= pixels.pigment;
	street_pattern = pixels.pattern;
}
