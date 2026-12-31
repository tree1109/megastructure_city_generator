extends RefCounted
## Every distance at which the city changes how it is drawn, in metres.
##
## A thing is described once in scripts/world/ring and drawn from there by each
## tier. A tier may leave parts out but never adds or moves one:
##   walk-in   rooms and cut openings of the storeys around the traveller
##   NEAR      full bay with collision and street furniture
##   MID       bay without furniture, windows painted by facade.gdshaderinc
##   skyline   one mesh per 4096 m plan, the same boxes and the same windows
##   quarters  streets and small houses of the old quarters on those pages
## Whatever a tier lacks has to fade out before the tier takes over. The test
## tests/world/ring/facade_lod.gd holds these numbers to that.

## Horizontal distance to the side of a 256 m bay, and the delay on the way out.
const NEAR := 256.
const MID := 512.
const BAY_SLACK := 48.
## Vertical distance to the storeys of a deck, measured from LAYER_FOOT above it.
const LAYER_FOOT := 24.
const LAYER_NEAR := 128.
const LAYER_NEAR_SLACK := 32.
const LAYER_MID := 350.
const LAYER_MID_SLACK := 40.
## Distance to a building whose storeys are open to walk in.
const INDOORS := 38.
const INDOORS_KEPT := 53.
const LITTER := 48. # Rubble and scraps on the floor of a room.
const BELONGINGS := 30. # Whatever stands in a small house, to the middle of it.
const TRIM_TILE := 64. # Side of the squares that hold them.
const SKYLINE := 11000.
const QUARTERS := 2200.

## Fades of the shaders, from first to last trace. The values the renderer
## uses stand in shaders/viewer/lod_ranges.gdshaderinc under the same names.
const FADES := {
	"LIT_FADE":Vector2(180,480), # Streamed light to the light of the skyline.
	"ROOF_FADE":Vector2(250,350), # Shadow cascades to the roof map.
	"LOCAL_FADE":Vector2(215,345), # Parts the skyline leaves out.
	"CLOSE_FADE":Vector2(170,250), # Parts only NEAR has, across the ground
	"CLOSE_DROP":Vector2(100,150), # and up or down.
	"TRIM_FADE":Vector2(65,95), # Pipes, bars and frames of small buildings.
	"TREE_FADE":Vector2(38,46), # Close mesh of a tree to its fine one.
	"PANE_FADE":Vector2(18,34), # Glass that hides a room from afar.
	"QUARTER_FADE":Vector2(1500,2100), # Small houses to a pattern on the deck.
}
