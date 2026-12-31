shader_type spatial;
render_mode unshaded, fog_disabled;

varying float decks;
varying float height;
varying vec3 ink;

void vertex(){
	decks = INSTANCE_CUSTOM.r;
	height = VERTEX.y+.5;
	ink = COLOR.rgb;
}

void fragment(){
	float y = height*decks;
	float band = smoothstep(.67,.88,fract(y))*(1.-smoothstep(.3,1.,fwidth(y)));
	float light = height>.9999 ? 1.0 : .51+.2*NORMAL.x+.25*band;
	ALBEDO = ink*light;
}
