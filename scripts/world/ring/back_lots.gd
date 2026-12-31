extends RefCounted
## Finds room in an old quarter for more places like those of back_ways.gd:
## between two houses that stand side by side, or on the open ground behind
## them. Nothing else moves for one, and it leaves a wide way around.
##
## Runs once per superblock, when all houses stand. A few are close to every
## station, elsewhere one follows the other after some 150 to 250 metres.
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const Ways := preload("res://scripts/world/ring/back_ways.gd")
enum { SQUEEZE, CURTAIN, CLIMB, GIRDER, HEAP, VENT, GLASS }
const KINDS := 5 # That take turns. The others come after all of them.
const COUNT := 6 # Of the fields along one side of a superblock.
const APART := 85. # Metres between two of them at the least,
const CLOSE := 50. # and around a station.
const HOUSES := 48 # Looked at for one place,
const SPOTS := 16 # and points of open ground.
# Between the walls that the first three need, and from end to end.
const WIDTH := [Vector2(.92,1.75),Vector2(1.75,4.4),Vector2(1.3,3.6)]
const LONG := [Vector2(6.,17.),Vector2(5.5,16.),Vector2(5.5,16.)]
const HALF := {GIRDER:Vector2(6.4,4.5),HEAP:Vector2(6.8,4.4),VENT:Vector2(5.5,2.6),GLASS:Vector2(2.9,3.2)} # Of the others.
const BLOWS := .42 # Share of the fields with a vent,
const SHOPS := .34 # and with a shopfront,
const AIR := 130. # metres from one to the next of its kind,
const BESIDE := 32. # and to a place of another kind.
const WALK := 1.45 # Free on all sides of those.

class Lot:
	var kind: int
	var at: Vector2 # Middle, metres of the plan.
	var way: Vector2 # From the street to what is behind the houses.
	var half: Vector2 # Along that way and across it.
	var walls := PackedInt64Array() # Names of the houses it lies between.
	var name: int

	func ring(margin := 0.) -> PackedVector2Array: return Weave.box(at,way,half+Vector2.ONE*margin)

	## On the deck in its middle. Z runs along the way.
	func frame(height: float) -> Transform3D:
		var z := Vector3(way.x,0.,way.y)
		return Transform3D(Basis(Vector3.UP.cross(z),Vector3.UP,z),Vector3(at.x,height,at.y))

var found: Array[Lot] = []
var _w: Weave
var _near := {} # Houses by 32 m cell.
var _taken: Array[Rect2] = [] # By places laid out by hand.


func _init(weave: Weave) -> void:
	_w = weave
	for house in _w.houses: _near.get_or_add(Vector2i((house.center/32.).floor()),[]).append(house)
	for bay: Weave.Bay in _w._bays.values():
		for area in Ways.areas(_w._city.plan.volume.data.world_seed,_global(bay.key)): _taken.append(Rect2(area.position+Vector2(bay.key.x,bay.key.z)*Weave.BAY-_w.origin,area.size))
	var rng := RandomNumberGenerator.new()
	for bay: Weave.Bay in _w._bays.values():
		var stop = _w._city.viaducts.metro.station(bay.key)
		if not stop: continue
		var p := Vector2(stop.at.x,stop.at.z)-_w.origin
		rng.seed = hash([_w._seed,_global(bay.key),"stop"])
		var turn := rng.randf()*TAU
		for i in 4: _try(p+Vector2.from_angle(turn+i*TAU*.25)*rng.randf_range(60.,95.),40.,posmod(_w._seed,KINDS)+i,CLOSE,rng)
	var wide := Weave.SPAN/COUNT
	for v in COUNT:
		for u in COUNT:
			rng.seed = hash([_w._seed,u,v,"lot"])
			# Neighbours begin with different kinds.
			_try(Vector2(u+rng.randf_range(.25,.75),v+rng.randf_range(.25,.75))*wide,wide*.35,posmod(_w._seed,KINDS)+u+2*v,APART,rng)
	_add(VENT,"air",BLOWS,wide,rng)
	_add(GLASS,"glass",SHOPS,wide,rng)


# One around every station, and some all over.
func _add(kind: int,word: String,odds: float,wide: float,rng: RandomNumberGenerator) -> void:
	for bay: Weave.Bay in _w._bays.values():
		var stop = _w._city.viaducts.metro.station(bay.key)
		if not stop: continue
		rng.seed = hash([_w._seed,_global(bay.key),"stop",word])
		var turn := rng.randf()*TAU
		for i in 9: if _single(kind,word,Vector2(stop.at.x,stop.at.z)-_w.origin+Vector2.from_angle(turn+i*TAU*.4)*rng.randf_range(45.,100.),35.,rng): break
	for v in COUNT: for u in COUNT:
		rng.seed = hash([_w._seed,u,v,word])
		if rng.randf()<odds: _single(kind,word,Vector2(u+rng.randf(),v+rng.randf())*wide,wide*.4,rng)


func _global(key: Vector3i) -> Vector3i: return Vector3i(_w._at.x+key.x-_w.cell.x,key.y,_w._at.y+key.z-_w.cell.y)


func _try(goal: Vector2,reach: float,first: int,apart: float,rng: RandomNumberGenerator) -> void:
	if not _w._inside(goal): return
	for k in KINDS:
		var kind := (first+k)%KINDS
		var lot := _open(kind,goal,reach,apart,rng) if HALF.has(kind) else _between(kind,goal,reach,apart,rng)
		if not lot: continue
		lot.name = hash([_w._seed,Vector2i(goal),"place"])
		found.append(lot)
		return


func _single(kind: int,word: String,goal: Vector2,reach: float,rng: RandomNumberGenerator) -> bool:
	if not _w._inside(goal): return false
	var lot := _open(kind,goal,reach,BESIDE,rng)
	if not lot or found.any(func(other: Lot) -> bool: return other.kind==kind and other.at.distance_to(lot.at)<AIR): return false
	lot.name = hash([_w._seed,Vector2i(goal),word])
	found.append(lot)
	return true


func _crowded(p: Vector2,apart: float) -> bool:
	for lot in found: if lot.at.distance_squared_to(p)<apart*apart: return true
	for area in _taken: if area.grow(25.).has_point(p): return true
	return false


func _around(p: Vector2,reach: float) -> Array:
	var list := []
	var a := Vector2i(((p-Vector2.ONE*reach)/32.).floor())
	var b := Vector2i(((p+Vector2.ONE*reach)/32.).floor())
	for v in range(a.y,b.y+1): for u in range(a.x,b.x+1): list.append_array(_near.get(Vector2i(u,v),[]))
	return list


# --- Between two houses ---------------------------------------------------

func _between(kind: int,goal: Vector2,reach: float,apart: float,rng: RandomNumberGenerator) -> Lot:
	var list := _around(goal,reach)
	if list.is_empty(): return null
	var from := rng.randi()%list.size()
	for i in mini(HOUSES,list.size()):
		var house: Weave.House = list[(from+i)%list.size()]
		if house.base>0. or house.row>0 or _crowded(house.center,apart): continue
		for other: Weave.House in _around(house.center,22.):
			if other==house or other.base>0.: continue
			var lot := _pair(kind,house,other)
			if lot and not _crowded(lot.at,apart): return lot
	return null


# Past the side of `a`, from the street in front of it. `b` is the other wall.
func _pair(kind: int,a: Weave.House,b: Weave.House) -> Lot:
	var off := b.center-a.center
	var side := a.front.orthogonal()
	if off.dot(side)<0.: side = -side
	var far := off.dot(side)-a.half.x
	if far>13. or far<2.: return null
	var c := absf(a.front.dot(b.front))
	var turned := c<.5
	if (absf(side.dot(b.front)) if turned else c)<.9995: return null # Two degrees.
	var gap := INF
	for p in b.corners(): gap = minf(gap,(p-a.center).dot(side)-a.half.x)
	if gap<WIDTH[kind].x or gap>WIDTH[kind].y: return null
	var long := b.half.x if turned else b.half.y
	var on := off.dot(a.front)
	var low := maxf(-a.half.y,on-long)
	var high := minf(a.half.y,on+long)
	if high-low<LONG[kind].x or high-low>LONG[kind].y: return null
	var lot := Lot.new()
	lot.kind = kind
	lot.way = -a.front
	lot.at = a.center+a.front*(low+high)*.5+side*(a.half.x+gap*.5)
	lot.half = Vector2((high-low)*.5,gap*.5)
	# A bay only knows its own houses.
	if _w._bay(a.center)!=_w._bay(b.center) or _w._bay(a.center)!=_w._bay(lot.at): return null
	lot.walls = PackedInt64Array([a.name,b.name])
	# Nothing else is in it or at either end, there is room to turn behind it,
	# and no door opens into it.
	var thin := lot.half.y-.03
	if not _free(Weave.box(lot.at,lot.way,Vector2(lot.half.x,thin)),0.): return null
	for end: float in [-1.,1.]: if not _free(Weave.box(lot.at+lot.way*end*(lot.half.x+1.2),lot.way,Vector2(1.2,maxf(thin-.05,.3))),0.,-INF): return null
	if not _free(Weave.box(lot.at+lot.way*(lot.half.x+3.4),lot.way,Vector2(1.5,1.5)),0.,-INF): return null
	for house: Weave.House in [a,b]: if _opens(house,lot): return null
	var room := lot.ring(2.6)
	for pole in _w.poles: if Geometry2D.is_point_in_polygon(pole.at,room): return null
	return lot


# Whether street_infill.gd is likely to put a door there. It has the last word.
static func _opens(house: Weave.House,lot: Lot) -> bool:
	for tight in 2:
		for side: int in [0,1,3,2]:
			if not (house.ways>>(side+4*tight))&1: continue
			var out: Vector2 = [house.front,house.front.orthogonal(),-house.front,-house.front.orthogonal()][side]
			return (lot.at-house.center).dot(out)>(house.half.x if side&1 else house.half.y)
	return false


# --- Open ground ----------------------------------------------------------

func _open(kind: int,goal: Vector2,reach: float,apart: float,rng: RandomNumberGenerator) -> Lot:
	for i in SPOTS:
		var p := goal+Vector2(rng.randf_range(-reach,reach),rng.randf_range(-reach,reach))
		var turned := rng.randf()<.5
		if not _w._inside(p) or not _vacant(p) or _crowded(p,apart): continue
		var close := _around(p,24.).filter(func(house: Weave.House) -> bool: return house.center.distance_squared_to(p)<576.)
		if close.size()<2: continue # Nobody comes by.
		var front: Vector2 = close[0].front
		var best := INF
		for house: Weave.House in close:
			var d := house.center.distance_squared_to(p)
			if d>=best: continue
			best = d
			front = house.front
		var lot := Lot.new()
		lot.kind = kind
		lot.at = p
		lot.way = front.orthogonal() if turned else front
		lot.half = HALF[kind]
		if not _free(lot.ring(),WALK,.6) or _on_edge_road(lot): continue
		var area := Rect2(p+_w.origin,Vector2.ZERO).grow(8.)
		if _w._low_sky and (_w._city.viaducts.on_pier(area,_w.level) or _w._city.viaducts.ceiling(area,_w.level)<9.): continue
		return lot
	return null


# The road along the edge of the slab is laid by somebody else.
func _on_edge_road(lot: Lot) -> bool:
	var ring := lot.ring()
	var area := Weave.bounds(ring)
	area.position += _w.origin
	var roads = _w._city.edge_roads
	for p: Vector2 in [ring[0],ring[1],ring[2],ring[3],lot.at]:
		var key: Vector3i = _w._bay(p).key
		if not roads.near(key).is_empty() and roads.crosses(key,area.grow(1.)): return true
	return false


func _vacant(p: Vector2) -> bool:
	return _w._plots[clampi(roundi(p.y/Weave.CELL),0,Weave.N-1)*Weave.N+clampi(roundi(p.x/Weave.CELL),0,Weave.N-1)]==Weave.FREE


# Whether a shape keeps this far from everything solid, and from the lanes.
func _free(shape: PackedVector2Array,houses: float,roads := 0.) -> bool:
	for p in shape: if not _w._inside(p) or not _vacant(p): return false
	var r := Weave.bounds(shape)
	var cells := Weave._cells(r.grow(maxf(1.,houses)))
	return not _w._meets(cells,_w._grid,shape,r,houses) and (roads==-INF or not _w._meets(cells,_w._pieces,shape,r,roads))
