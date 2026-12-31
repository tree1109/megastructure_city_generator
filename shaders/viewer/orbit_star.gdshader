shader_type spatial;
render_mode unshaded;
void fragment(){
	float mu = clamp(dot(NORMAL,VIEW),0.,1.);
	float grain = fract(sin(dot(floor(UV*180.),vec2(14.27,97.31)))*4953.);
	ALBEDO = mix(vec3(1.,.28,.028),vec3(1.,.94,.68),pow(mu,.75)*(.94+.06*grain));
}
