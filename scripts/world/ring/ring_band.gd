extends RefCounted
## Mean ground colour across the ring, as seen from too far to tell places apart.
## Averages the same climate samples as the near ground. Holds no local detail.
const Flora := preload("res://scripts/world/ring/flora.gd")
const Ring := Flora.Ring
const ROWS := 128
const ALONG := 96
const SOFT := 3 # Rows blended to either side.
const SEA := Color(.016,.085,.107)
const SHOAL := Color(.03,.13,.14)
var world: Ring


func _init(value: int) -> void:
	world = Ring.new(value)


# Pigment the distant ground shader averages to.
static func pigment(temp: float, wet: float, cover: float, civ: float) -> Color:
	var g := Flora.ground(temp,wet)
	var bare := clampf(.35+g[0].a,0.,1.)
	var low := g[0].lerp(g[2]*.45,bare)
	var high := g[1].lerp(g[2],bare)
	var ink := low.lerp(high,.5)*1.15
	# Forest and structures, in the shares the bake shader of the map expects.
	var share := Flora.weights(temp,wet)
	for area: int in Flora.CANOPY:
		var kind := Flora.kind_in(area)
		var leaf: Color = Flora.LEAF[kind].srgb_to_linear()*Flora.GAIN[kind]*.62
		ink = ink.lerp(Color(leaf.r*1.42,leaf.g*1.37,leaf.b*1.12),share[area]*Flora.CANOPY[area])
	var dev := (cover*.48+civ*.52)*.01
	return ink.lerp(Color(.093,.116,.108),smoothstep(.16,.77,dev)*lerpf(.09,.75,smoothstep(.72,.75,dev)))


# Share of land and its colour in one row. Positions are spread over the
# whole length, so no single region tints the ring.
func row(j: int) -> Color:
	var sum := Color(0,0,0,0)
	var z := roundi(((j+.5)/ROWS-.5)*Ring.WIDTH)
	for i in ALONG:
		var x := Ring.along((i*Ring.LENGTH)/ALONG+j*7919*4096)
		var s := world.sample_at(x,z)
		var ink := pigment(s[1],s[2],s[3],s[4]) if s[0]>0. else SEA.lerp(SHOAL,smoothstep(-400.,0.,s[0]))
		sum += Color(ink.r,ink.g,ink.b,1. if s[0]>0. else 0.)
	return sum/ALONG


func bake() -> Image:
	var image := Image.create_empty(ROWS,1,false,Image.FORMAT_RGBAF)
	var rows: Array[Color] = []
	for j in ROWS: rows.append(row(j))
	for j in ROWS:
		var sum := Color(0,0,0,0)
		var weight := 0.
		for d in range(-SOFT,SOFT+1):
			if j+d<0 or j+d>=ROWS: continue
			var w := 1.+SOFT-absi(d)
			sum += rows[j+d]*w
			weight += w
		image.set_pixel(j,0,sum/weight)
	return image
