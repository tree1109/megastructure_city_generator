shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;

// Clouds of spray at the foot of a waterfall. Each quad faces the camera.
uniform float reach = 5000.;
uniform float lift_day = 1.;
uniform float lift = 0.;
uniform sampler2D depth_map : hint_depth_texture, filter_nearest;
varying float own;
varying float size;

void vertex() {
	own = fract(float(INSTANCE_ID)*.618);
	size = length(MODEL_MATRIX[0].xyz);
	float age = fract(TIME*.11+own);
	vec3 at = MODEL_MATRIX[3].xyz+vec3(0.,(age-.3)*size*.5,0.);
	float wide = size*(.7+.6*age);
	MODELVIEW_MATRIX = VIEW_MATRIX*mat4(INV_VIEW_MATRIX[0]*wide,INV_VIEW_MATRIX[1]*wide,INV_VIEW_MATRIX[2],vec4(at,1.));
	COLOR.a = sin(age*PI);
}

float speck(vec2 p) {
	vec3 s = fract(p.xyx*vec3(.1031,.1030,.0973));
	s += dot(s,s.yzx+33.33);
	return fract((s.x+s.y)*s.z);
}

float puff(vec2 p) {
	vec2 q = floor(p);
	vec2 t = smoothstep(vec2(0.),vec2(1.),fract(p));
	return mix(mix(speck(q),speck(q+vec2(1,0)),t.x),mix(speck(q+vec2(0,1)),speck(q+1.),t.x),t.y);
}

void fragment() {
	vec2 p = UV-.5;
	float round_edge = smoothstep(.5,.08,length(p));
	float n = puff(UV*3.+own*37.+vec2(0.,TIME*.35))*.6+puff(UV*7.+own*11.+vec2(0.,TIME*.6))*.4;
	vec4 behind = INV_PROJECTION_MATRIX*vec4(SCREEN_UV*2.-1.,texture(depth_map,SCREEN_UV).r,1.);
	float gap = VERTEX.z-behind.z/behind.w;
	float soft = clamp(gap/(size*.25),0.,1.);
	float away = length(VERTEX);
	ALBEDO = vec3(.60,.66,.70)*mix(.035,1.,lift_day);
	ALPHA = .62*COLOR.a*round_edge*smoothstep(.2,.75,n)*soft*smoothstep(4.,40.,away)*(1.-smoothstep(reach*.5,reach,away))*(1.-lift);
}
