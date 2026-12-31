shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
#include "res://shaders/viewer/atlas_roads.gdshaderinc"
uniform sampler2D palette : source_color, filter_linear, repeat_disable;
uniform int layer;
uniform float relief;
uniform bool overview = false;
uniform int urban_mode = 0;
uniform bool show_loss = false;
uniform sampler2D urban_cover : filter_nearest, repeat_disable;
uniform sampler2D urban_roads : filter_nearest, repeat_disable;
uniform int prior_mode = 0;
uniform sampler2D prior_cover : filter_nearest, repeat_disable;
uniform sampler2D prior_roads : filter_nearest, repeat_disable;
uniform vec3 prior_uv;
uniform float urban_blend = 1.;
uniform float cells = 8.0;
// Local seconds at grid centre, seconds per mesh unit and transit.
uniform vec3 aperture = vec3(0.);
uniform vec4 schedule = vec4(0.);
// Rivers of the trial land. Place of the map's centre in the region, and region per map unit.
uniform vec3 land_frame = vec3(0.);
uniform sampler2D land_water : filter_linear_mipmap, repeat_disable;
varying float along;
varying float value;
varying vec3 p;
varying float land;
void vertex(){
	land = UV.x;
	value = UV.x;
	if(layer==1) value = UV.y;
	if(layer==2) value = COLOR.r;
	if(layer==3) value = COLOR.g;
	if(layer==4) value = COLOR.b;
	if(layer==5) value = COLOR.a;
	VERTEX.y *= relief;
	p = VERTEX;
	along = VERTEX.x*MODEL_MATRIX[0].x+MODEL_MATRIX[3].x;
}
// Bilinear interpolation of four occupancy masks rounds off sample corners
// without inventing intermediate city classes where two colours meet.
vec4 occupancy(float code) {
	return max(vec4(0.),1.-abs(vec4(1.,2.,3.,4.)-round(code*4.25)));
}

vec3 districts(vec3 base, vec2 uv, sampler2D cover) {
	vec2 dim = vec2(textureSize(cover,0));
	vec2 loc = uv*dim-.5;
	vec2 f = fract(loc);
	vec2 at = (floor(loc)+.5)/dim;
	vec3 a = texture(cover,at).rgb;
	vec3 b = texture(cover,at+vec2(1.,0.)/dim).rgb;
	vec3 c = texture(cover,at+vec2(0.,1.)/dim).rgb;
	vec3 d = texture(cover,at+1./dim).rgb;
	vec4 weight = mix(mix(occupancy(a.g),occupancy(b.g),f.x),mix(occupancy(c.g),occupancy(d.g),f.x),f.y);
	vec4 delta = fwidth(weight);
	float peak = max(max(weight.x,weight.y),max(weight.z,weight.w));
	float aa = clamp(max(max(delta.x,delta.y),max(delta.z,delta.w)),.0001,.65);
	float inside = smoothstep(.5-.5*aa,.5+.5*aa,peak);
	float distance_px = abs(peak-.5)/aa;
	vec3 hue = (weight.x*vec3(.063,.86,.68)+weight.y*vec3(.095,.50,1.)
		+weight.z*vec3(.49,.31,1.)+weight.w*vec3(1.,.213,.175))/max(.01,dot(weight,vec4(1.)));
	vec3 fill = mix(base,hue,.32*inside);
	float edge = 1.-smoothstep(.24,1.05,distance_px);
	float casing = 1.-smoothstep(.7,1.7,distance_px);
	fill = mix(fill,vec3(.016,.032,.047),.72*casing);
	fill = mix(fill,hue,edge);
	if(show_loss) {
		float loss = mix(mix(a.b,b.b,f.x),mix(c.b,d.b,f.x),f.y);
		fill = mix(fill,vec3(1.,.28,.045),inside*smoothstep(.36,.64,loss)*.86);
	}
	return land>.375 ? fill : base;
}

vec3 mapped(vec3 base, vec2 uv, int mode, sampler2D cover, sampler2D roads) {
	vec2 dx = dFdx(uv);
	vec2 dy = dFdy(uv);
	if((mode & 1)!=0) base = districts(base,uv,cover);
	if((mode & 2)!=0) base = road_overlay(base,uv,dx,dy,roads);
	return base;
}

void fragment(){
	vec3 n = normalize(cross(dFdx(p),dFdy(p)));
	if(n.y<0.) n = -n;
	vec3 tint = texture(palette, vec2(value,0.5)).rgb;
	vec2 atlas_uv = p.xz*.1+.5;
	if(land_frame.z>0. && layer==0){
		vec2 at = land_frame.xy+vec2(along,p.z*MODEL_MATRIX[2].z+MODEL_MATRIX[3].z)*land_frame.z;
		// Far out a river is thinner than a pixel. Keep it as a fine line.
		float wet = texture(land_water,(at*1280.+.5)/1281.).r*max(1.,length(fwidth(at))*1280.*1.2);
		if(min(at.x,at.y)>0. && max(at.x,at.y)<1.) tint = mix(tint,vec3(.035,.20,.42),smoothstep(.02,.45,wet)*.9);
	}
	float light = max(0.,dot(n,normalize(vec3(-0.55,0.82,-0.42))));
	vec2 grid = vec2(along,p.z*MODEL_MATRIX[2].z+MODEL_MATRIX[3].z)*(cells/10.0);
	vec2 lines = abs(fract(grid+.5)-.5)/max(fwidth(grid),vec2(.0001));
	float line = 1.-smoothstep(.0,.8,min(lines.x,lines.y));
	float shore = 1.-smoothstep(.0,1.,abs(land-.375)/max(fwidth(land),.00001));
	float shade = .56+.57*light;
	float ink = .055*line+.12*shore;
	if(overview) tint = mix(tint,vec3(.07,.14,.19),.48)*.79;
	ALBEDO = tint*shade+vec3(ink);
	if(aperture.z>0.){
		float t = mod(aperture.x+along*aperture.y,86400.);
		float day_h = mix(schedule.z,schedule.w,.5-.5*cos(schedule.x-schedule.y*t));
		float u = clamp((day_h*1800.-abs(t-43200.))*2./aperture.z,-1.,1.);
		float energy = (acos(-u)+u*sqrt(max(0.,1.-u*u)))/PI;
		ALBEDO *= mix(vec3(.16,.24,.42),vec3(1.),sqrt(energy));
	}
	// Map annotations remain readable during local night.
	vec3 base = ALBEDO;
	ALBEDO = mapped(base,atlas_uv,urban_mode,urban_cover,urban_roads);
	if(urban_blend<1.){
		vec2 old_uv = prior_uv.xy+atlas_uv*prior_uv.z;
		bool inside = all(greaterThanEqual(old_uv,vec2(0.))) && all(lessThanEqual(old_uv,vec2(1.)));
		vec3 old = mapped(base,old_uv,prior_mode,prior_cover,prior_roads);
		ALBEDO = mix(inside ? old : base,ALBEDO,smoothstep(0.,1.,urban_blend));
	}
}
