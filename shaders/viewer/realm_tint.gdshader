shader_type canvas_item;
// Colours of the realms over the terrain. Vertices carry metres from the corner
// of the chart along and across the ring, and the height in UV.x.
uniform vec2 origin;
uniform vec2 along;
uniform vec2 across;
uniform vec2 up;
uniform vec4 edge; // Metres where the terrain ends: west, east, north, south.
uniform float strength = .3;
uniform float rim = 1780000.;
varying vec2 place;
varying float height;

void vertex() {
	place = VERTEX;
	height = UV.x;
	VERTEX = origin+along*VERTEX.x+across*VERTEX.y+up*max(UV.x,0.);
}

void fragment() {
	if(place.x<edge.x || place.x>edge.y || place.y<edge.z || place.y>edge.w) discard;
	float shown = smoothstep(-40.,60.,height)*COLOR.a;
	vec3 ink = COLOR.rgb/max(COLOR.a,.01);
	// The strip below a wall belongs to no realm.
	float office = step(rim,abs(place.y));
	shown = mix(shown,smoothstep(-40.,60.,height)*.9,office);
	ink = mix(ink,vec3(.62,.67,.72),office);
	float line = 1.-smoothstep(.6,1.4,abs(abs(place.y)-rim)/max(1.,fwidth(place.y)));
	COLOR = vec4(mix(ink,vec3(.93,.95,.97),line),mix(shown*strength,.8*smoothstep(-40.,60.,height),line));
}
