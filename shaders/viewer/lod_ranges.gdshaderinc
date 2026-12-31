// Fades between the tiers, in metres. Explained and tested through
// scripts/world/view/lod.gd, which holds the same numbers.
const vec2 LIT_FADE = vec2(180.,480.);
const vec2 ROOF_FADE = vec2(250.,350.);
const vec2 LOCAL_FADE = vec2(215.,345.);
const vec2 CLOSE_FADE = vec2(170.,250.);
const vec2 CLOSE_DROP = vec2(100.,150.);
const vec2 TRIM_FADE = vec2(65.,95.);
const vec2 TREE_FADE = vec2(38.,46.);
const vec2 PANE_FADE = vec2(18.,34.);
const vec2 QUARTER_FADE = vec2(1500.,2100.);

float lod_fade(vec2 fade, float metres) {
	return smoothstep(fade.x,fade.y,metres);
}
