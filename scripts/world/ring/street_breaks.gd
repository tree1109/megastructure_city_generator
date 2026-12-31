extends RefCounted
## Where streets of the plan gave way. On tired decks the carriageway sank into
## the hollow of the box: one end of the slab still hangs from the rim, so that
## whoever falls in walks out over it. A street loses all of its middle there and
## got a temporary bridge, an arterial only one carriageway. A street towards a
## bay that came down simply ends at the edge.
##
## Follows from the seed, the place and the state of the deck, and is found
## without working out any old quarter. All sizes in metres, axes of the plan.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const BAY := float(Volume.BAY)
const DEEP := 3. # Leaves the tunnels of the metro alone.
const SOUND := .42 # Stress up to which nothing happens,
const TIRED := .78 # and that of the last decks that still stand.
const ODDS := .36 # Of a pit on one of those.
const FROM := 46. # Metres from the crossing,
const TO := 100. # clear of the next one.
const KERB := 2.4 # Left along a street, so that every lane still gets out.
const BRIDGE := 3.6 # Width of a temporary one. Any vehicle of the game fits.
const APRON := 2.2 # Its ends rest on the street.

class Pit:
	var key: Vector3i
	var area: Rect2
	var way: Vector2 # Along the street. The slab hangs from the end it comes from.
	var center: Vector2
	var half: Vector2 # Along the street and across.
	var bridge: bool
	var name: int

	func at(s: float,v: float) -> Vector2: return center+way*s+way.orthogonal()*v

# A street that ends at the edge of what fell.
class Stub:
	var way: Vector2
	var half: float
	var from: Vector2
	var to: Vector2

var pits: Array[Pit] = []
var stubs: Array[Stub] = []


## What became of the streets of one bay.
func _init(history,key: Vector3i) -> void:
	var city = history.city
	if not history.decks.has(key) or history.fallen.has(key) or not city.street_arms.has(key): return
	var roads = city.built_networks[city.Net.ROAD]
	var c: Vector3 = roads.position(key)
	var middle := Vector2(c.x,c.z)
	var arms: Array = city.street_arms[key].duplicate()
	arms.sort()
	var open := []
	for d: Vector3i in arms:
		var way := Vector2(d.x,d.z)
		var half: float = roads.half_width(key,d)
		if not history.fallen.has(key+d):
			open.append(d)
			continue
		if city.ramp_at(key): continue
		var stub := Stub.new()
		stub.way = way
		stub.half = half
		stub.from = middle+way*(half+4.)
		stub.to = middle+way*BAY*.5
		stubs.append(stub)
	var record = history.decks[key]
	if open.is_empty() or city.ramp_at(key) or record.debris or city.grown.sealed.has(key): return
	var volume = city.plan.volume
	var id: Vector3i = roads.global_key(key)
	var h := hash([volume.data.world_seed,id,"sunk"])
	if posmod(h,1000)*.001>=ODDS*smoothstep(SOUND,TIRED,record.stress): return
	var d: Vector3i = open[posmod(h>>10,open.size())]
	if volume.is_partial(key) or city.quarantine.faces.has(key): return
	var pit := Pit.new()
	pit.key = key
	pit.name = h
	pit.way = Vector2(d.x,d.z)*(1. if h>>14&1 else -1.)
	var arterial: bool = roads.arterial(key,d)
	var half: float = roads.half_width(key,d)
	pit.half = Vector2(4.4+(h>>15)%5*.4,half-KERB)
	pit.bridge = not arterial
	pit.center = middle+Vector2(d.x,d.z)*lerpf(FROM,TO,((h>>18)&255)/255.)
	if arterial:
		# Between the median and the lane along the kerb.
		pit.half.y = (half-KERB-2.)*.5
		pit.center += pit.way.orthogonal()*(2.+pit.half.y)*(1. if h>>26&1 else -1.)
	var out := pit.way*pit.half.x+pit.way.orthogonal()*pit.half.y
	pit.area = Rect2(pit.center-out.abs(),out.abs()*2.)
	# Nothing else may stand on it or run through it.
	var reach := pit.area.grow(APRON+6.)
	if not city.viaducts.parts(reach,key.y-DEEP-1.5,key.y+6.).is_empty() or city.viaducts.on_pier(reach,key.y): return
	for hole in city.viaducts.metro.holes(key)+city.viaducts.metro.huts(key): if hole.intersects(reach): return
	if city.viaducts.landing(key,pit.center,16.): return
	pits.append(pit)


## Streets end where the deck does, which often broke off further in.
func trim(outline: PackedVector2Array) -> void:
	for i in range(stubs.size()-1,-1,-1):
		var stub := stubs[i]
		var length := stub.from.distance_to(stub.to)
		var s := 0.
		while s<length:
			var whole := true
			for v: float in [-1.,-.5,0.,.5,1.]: whole = whole and Geometry2D.is_point_in_polygon(stub.from+stub.way*minf(s+1.,length-.05)+stub.way.orthogonal()*v*stub.half,outline)
			if not whole: break
			s += 1.
		if s<24.: stubs.remove_at(i)
		else: stub.to = stub.from+stub.way*minf(s,length)


## Openings in the upper skin of a deck.
func holes() -> Array[Rect2]:
	var rows: Array[Rect2] = []
	for pit in pits: rows.append(pit.area)
	return rows


## Whether something of this size would hang over a pit or stand on the bridge.
func crosses(area: Rect2,margin := APRON+5.) -> bool:
	for pit in pits: if pit.area.grow(margin).intersects(area): return true
	return false
