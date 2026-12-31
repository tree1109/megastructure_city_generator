shader_type spatial;
render_mode unshaded;
void fragment(){
	vec2 gap = min(UV,1.-UV);
	float border = 1.-smoothstep(.025,.085,min(gap.x,gap.y));
	vec3 metal = mix(vec3(.055,.17,.23),vec3(.19,.43,.50),abs(NORMAL.y));
	metal *= COLOR.r*(.77+.23*step(.08,fract(UV.y*4.)));
	ALBEDO = mix(metal,mix(vec3(.012,.035,.065),vec3(.96,.51,.12),COLOR.g),border);
}
