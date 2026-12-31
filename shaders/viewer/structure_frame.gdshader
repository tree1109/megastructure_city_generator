shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform bool cut;
uniform bool dim;
uniform int axis;
uniform float offset_m;
uniform float min_y;
uniform float range_m;
uniform float focus_limit = 1e7;
varying vec3 tint;
varying vec3 n;
varying vec3 p;
varying float kind;
varying float start;
varying float focus_y;

void vertex(){
	tint = COLOR.rgb;
	kind = abs(INSTANCE_CUSTOM.r);
	start = axis==0 ? INSTANCE_CUSTOM.g : INSTANCE_CUSTOM.b;
	n = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	p = (MODEL_MATRIX * vec4(VERTEX,1.)).xyz;
	// Exterior facilities stay intact on their supporting deck.
	focus_y = INSTANCE_CUSTOM.r < 0. ? INSTANCE_CUSTOM.a : p.y;
	// Flatten crossing members onto the cutting plane, retaining solid caps.
	if (cut && p[axis]>offset_m) {
		p[axis] = offset_m;
		VERTEX = (inverse(MODEL_MATRIX)*vec4(p,1.)).xyz;
	}
}

void fragment(){
	if (focus_y > focus_limit) discard;
	if (cut && start>=offset_m) discard;
	float depth = clamp((p.y-min_y)/range_m,0.,1.);
	float directional = dot(n,normalize(vec3(-.44,.86,.28)));
	float light = (.46+.50*directional)*(.58+depth*.50);
	vec2 border = min(UV,1.-UV)/max(fwidth(UV),vec2(.0001));
	float edge = 1.-smoothstep(.1,.85,min(border.x,border.y));
	vec3 ink = tint*max(.23,light);
	if(kind<.5){
		ink *= 1.-edge*.45;
	}else if(kind>1.5){
		ink *= 1.+.16*cos(p.y*.047);
	}
	if(cut && abs(p[axis]-offset_m)<.01) ink = tint*1.22;
	ALBEDO = (dim ? ink*.24 : ink)+vec3(.016,.036,.056)*(1.-depth);
}
