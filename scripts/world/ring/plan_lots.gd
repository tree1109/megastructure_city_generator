extends RefCounted
## Finds room for the places of back_lots.gd along the streets of the plan.
## The rows of houses there leave slits, passages and courts behind them. All of
## it lies along the two axes of the bay. Nothing else moves for a place.
##
## One bay is looked at by itself. The strip behind the outer houses belongs to
## two bays, so each only uses its own on the sides of +X and +Z, and keeps well
## away from the other two.
const Lots := preload("res://scripts/world/ring/back_lots.gd")
const APART := 85. # Metres between two of them,
const CLOSE := 50. # and in the bay of a station.
const MOST := 2 # In one bay,
const STATION := 4 # and around a station.
const BLOWS := .45 # Share of the bays with a vent besides,
const SHOPS := .4 # and with a shopfront.
const EDGE := 1.5 # Free along the edges of the bay on its own sides,
const OTHER := 45. # along the others,
const DROP := 14. # and wherever no whole deck goes on.
const SPOTS := 160 # Points of open ground to look at.
const TALL := 9. # Free above it.
const AVENUE := 4.6 # Of pavement beside a street of the plan.

var found: Array = []
var _plan # street_infill.gd
var _data
var _slab: PackedVector2Array # Empty while the deck is whole.
var _room: Rect2
var _solid: Array[Rect2] = []
var _roads: Array[Rect2] = []
var _doors: Array[Rect2] = []


## `quarters` holds the corners of the bay where houses of the plan stand.
func _init(plan,data,quarters: Array,form) -> void:
	_plan = plan
	_data = data
	if form.broken: _slab = form.plan
	_room = Rect2(plan._center.x,plan._center.z,0.,0.).grow_individual(plan.HALF-OTHER,plan.HALF-OTHER,plan.HALF-_edge(Vector3i.RIGHT),plan.HALF-_edge(Vector3i.BACK))
	_collect(form)
	var middle := Vector2(plan._center.x,plan._center.z)
	var stop = data.history.city.viaducts.metro.station(plan._key)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([data.id,"places"])
	var pairs := _pairs(quarters)
	for i in range(pairs.size()-1,0,-1):
		var j := rng.randi_range(0,i)
		var one = pairs[i]
		pairs[i] = pairs[j]
		pairs[j] = one
	var open := _courts(quarters,middle,rng,[Lots.HEAP,Lots.GIRDER])
	var first := rng.randi()%Lots.KINDS
	var apart := CLOSE if stop else APART
	# Every kind has its turn, so that no bay is full of one of them.
	for turn in Lots.KINDS*2:
		if found.size()>=(STATION if stop else MOST): break
		var kind := (first+turn)%Lots.KINDS
		for lot in (open if Lots.HALF.has(kind) else pairs):
			if lot.kind!=kind or (found+plan.lots).any(func(other) -> bool: return other.at.distance_squared_to(lot.at)<apart*apart): continue
			lot.name = hash([data.id,Vector2i((lot.at-middle).round()),"place"])
			found.append(lot)
			break
	_add(Lots.VENT,"air",BLOWS,quarters,middle,stop!=null,rng)
	_add(Lots.GLASS,"glass",SHOPS,quarters,middle,stop!=null,rng)


func _add(kind: int,word: String,odds: float,quarters: Array,middle: Vector2,always: bool,rng: RandomNumberGenerator) -> void:
	rng.seed = hash([_data.id,word])
	if rng.randf()>=odds and not always: return
	for lot in _courts(quarters,middle,rng,[kind]):
		if (found+_plan.lots).any(func(other) -> bool: return other.at.distance_to(lot.at)<Lots.BESIDE): continue
		lot.name = hash([_data.id,Vector2i((lot.at-middle).round()),word])
		found.append(lot)
		return


func _edge(way: Vector3i) -> float:
	var decks: Dictionary = _data.history.decks
	var next: Vector3i = _plan._key+way
	return EDGE if decks.has(next) and not decks[next].broken else DROP


func _collect(form) -> void:
	for block in _plan.blocks:
		_solid.append(block.home.area)
		if block.home.enters() and block.home.recess==0.: _doors.append(Lots.Weave.bounds(block.home.doorstep(1.2)))
	for home in _plan.homes:
		_solid.append(home.area)
		if home.enters() and home.recess==0.: _doors.append(Lots.Weave.bounds(home.doorstep(1.2)))
	for plot in _data.plots:
		var box: AABB = plot.site.bounds
		_solid.append(Rect2(box.position.x,box.position.z,box.size.x,box.size.z).grow(1.))
		_roads.append(plot.approach)
	for tree in _plan._trees: _solid.append(Rect2(tree.x,tree.z,0.,0.).grow(2.))
	for tree in _plan.courts: _solid.append(Rect2(tree.x,tree.z,0.,0.).grow(1.))
	for pole in _plan.poles: _solid.append(Rect2(pole.at,Vector2.ZERO).grow(.3))
	for pit in form.pits: _solid.append(pit.area(2.))
	var posts: Dictionary = _data.history.city.plan.volume.posts
	for c: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		var post = posts.get(Vector2i(_plan._key.x,_plan._key.z)+c)
		if post and _plan._key.y<=post.stops[-1]: _solid.append(Rect2(post.box.position.x,post.box.position.z,post.box.size.x,post.box.size.z).grow(1.))
	for lane in _plan.streets: _roads.append(lane.bounds())
	for mouth in _plan.mouths: _roads.append(mouth.grow(3.))
	if _plan.breaks: for hole in _plan.breaks.holes(): _solid.append(hole.grow(3.))
	var c: Vector3 = _plan._center
	for road in _data.roads:
		var way := Vector2(road.direction.x,road.direction.z)
		var half: float = _plan._halves[Vector3(road.direction)]+AVENUE
		var side := way.orthogonal().abs()*half
		var a := Vector2(c.x,c.z)-way*half
		_roads.append(Rect2(a,Vector2.ZERO).expand(a+way*(_plan.HALF+half)).grow_individual(side.x,side.y,side.x,side.y))


static func _hits(list: Array[Rect2],area: Rect2) -> bool:
	for one in list: if one.intersects(area): return true
	return false


# The deck, the edge of the bay, and what crosses above.
func _stands(area: Rect2) -> bool:
	if not _room.encloses(area): return false
	if _slab:
		for p: Vector2 in [area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)]:
			if not Geometry2D.is_point_in_polygon(p,_slab): return false
	if _plan._covered(area,TALL) or _plan.over_pit(area) or _plan._edge.crosses(_plan._key,area.grow(1.)): return false
	var roads = _data.history.city.viaducts
	return not roads.fills(area,_plan._key.y-.5,_plan._key.y+TALL)


func _in(quarters: Array,p: Vector2) -> bool:
	return Vector2i(1 if p.x>_plan._center.x else -1,1 if p.y>_plan._center.z else -1) in quarters


# --- Between two houses ---------------------------------------------------

func _pairs(quarters: Array) -> Array:
	var list := []
	var blocks: Array = _plan.blocks
	for i in blocks.size(): for j in i:
		var a: Rect2 = blocks[i].home.area
		var b: Rect2 = blocks[j].home.area
		for axis in 2:
			if a.get_center()[axis]>b.get_center()[axis]:
				var c := a
				a = b
				b = c
			var gap: float = b.position[axis]-a.end[axis]
			var low := maxf(a.position[1-axis],b.position[1-axis])
			var high := minf(a.end[1-axis],b.end[1-axis])
			if gap<.9 or gap>4.4 or high-low<5.5: continue
			if blocks[i].home.recess+blocks[j].home.recess>0.: continue
			var at := Vector2.ZERO
			at[axis] = a.end[axis]+gap*.5
			at[1-axis] = (low+high)*.5
			if not _in(quarters,at): continue
			for kind in 3:
				if gap<Lots.WIDTH[kind].x or gap>Lots.WIDTH[kind].y or high-low>Lots.LONG[kind].y or high-low<Lots.LONG[kind].x: continue
				var lot := Lots.Lot.new()
				lot.kind = kind
				lot.at = at
				lot.half = Vector2((high-low)*.5,gap*.5)
				lot.walls = PackedInt64Array([blocks[i].name,blocks[j].name])
				lot.way = _inward(lot,axis)
				if lot.way!=Vector2.ZERO: list.append(lot)
	return list


# From the end that is next to a street to the other one. Nothing stands in it
# or at its ends, and there is room to turn behind it.
func _inward(lot,axis: int) -> Vector2:
	var way := Vector2.ZERO
	way[1-axis] = 1.
	var side := Vector2.ONE-way
	var thin: Vector2 = way*lot.half.x+side*(lot.half.y-.03)
	var area := Rect2(lot.at-thin,thin*2.)
	if _hits(_solid,area) or _hits(_roads,area) or _hits(_doors,area) or not _stands(area): return Vector2.ZERO
	var best := Vector2.ZERO
	var least := INF
	for end: float in [-1.,1.]:
		var p: Vector2 = lot.at+way*end*(lot.half.x+1.5)
		var here := Rect2(p,Vector2.ZERO).grow(1.45)
		if _hits(_solid,here) or not _stands(here): return Vector2.ZERO
		var far := INF
		for road in _roads: far = minf(far,p.distance_to(p.clamp(road.position,road.end)))
		if far<least:
			least = far
			best = -way*end
	return best if least<14. else Vector2.ZERO


# --- Courts and empty plots -----------------------------------------------

func _courts(quarters: Array,middle: Vector2,rng: RandomNumberGenerator,kinds: Array) -> Array:
	var list := []
	if quarters.is_empty(): return list
	for i in SPOTS:
		var q: Vector2i = quarters[rng.randi()%quarters.size()]
		var lot := Lots.Lot.new()
		lot.kind = kinds[i%kinds.size()]
		lot.half = Lots.HALF[lot.kind]
		lot.at = middle+Vector2(rng.randf_range(16.,122.),rng.randf_range(16.,122.))*Vector2(q)
		lot.way = [Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT,Vector2.UP][rng.randi()%4]
		var extent: Vector2 = lot.half if lot.way.y==0. else Vector2(lot.half.y,lot.half.x)
		var area := Rect2(lot.at-extent,extent*2.)
		var wide := area.grow(Lots.WALK)
		if _hits(_solid,wide) or _hits(_doors,wide) or _hits(_roads,area.grow(.6)) or not _stands(wide): continue
		var near := 0
		for block in _plan.blocks: if block.home.area.grow(12.).intersects(area): near += 1
		if near<2: continue # Nobody comes by.
		list.append(lot)
	return list
