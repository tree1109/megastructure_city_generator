shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float count;
uniform float days;
uniform float half_transit;
uniform float year;
uniform float midwinter;
uniform vec2 limits;

void fragment(){
	float hour = fract(days+UV.x*count);
	float season = .5-.5*cos(TAU*(days-hour-midwinter)/year);
	float half_day = mix(limits.x,limits.y,season)/48.;
	float u = clamp((half_day-abs(hour-.5))/half_transit,-1.,1.);
	float light = (acos(-u)+u*sqrt(max(0.,1.-u*u)))/PI;
	float edge = min(UV.y,1.-UV.y);
	float tick = step(.93,fract(UV.x*180.))*step(edge,.35);
	float rib = step(.965,fract(UV.x*count*4.));
	vec3 base = mix(vec3(.024,.098,.19),vec3(1.,.59,.16),light);
	base *= (UV2.x==0. ? 1. : .62)+.28*tick-.21*rib;
	ALBEDO = base+mix(vec3(.08,.26,.46),vec3(.44,.33,.18),light)*step(edge,.075);
}
