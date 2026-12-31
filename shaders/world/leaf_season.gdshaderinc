// x is autumn colour, y the dry season, both from 0 to 1.
uniform vec2 season = vec2(0.);

// Habit 1 turns in autumn, 2 yellows in the dry season. `own` differs per tree.
vec3 leaf_season(vec3 pigment, float habit, float own) {
	float light = dot(pigment,vec3(.3,.6,.1));
	vec3 fall = mix(vec3(2.1,.95,.22),vec3(1.75,.55,.24),own)*light*1.25;
	vec3 dry = mix(vec3(1.6,1.12,.42),vec3(1.35,1.1,.36),own)*light*1.1;
	float turned = season.x*smoothstep(.0,.25,own+season.x-1.15);
	if (habit>1.5) return mix(pigment,dry,season.y*(.55+.4*own));
	if (habit>.5) return mix(pigment,fall,turned*.88);
	return pigment;
}
