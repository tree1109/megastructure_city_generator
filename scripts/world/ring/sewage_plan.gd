extends RefCounted
## Sites of the ground treatment plants. One plant of 3 by 2 bays at most in
## every 4 km block of the world, beside a core whose sewer trunk feeds it.
## Everything is decided from world coordinates, so any window agrees.
## Results are in the local metres of the window that asked.
const BLOCK := 16 # Bays. A plant and its conduit never leave their block.
const NEAR := 1300. # Longest distance from the core to the middle of the plant.
const RELIEFS := [16.,40.] # Preferred, then accepted.
const ROOM := 44. # Clear height needed below the lowest girders.
const PAD := 152. # Middle of every pad in its bay, as for other ground works.
const LANE := 44. # Conduits run between the posts and the collector roads.
const RISE := 28. # Axis of a conduit above grade, over roads and pipe racks.
const SPAN := 64.
const STEPS := [Vector2i(0,0),Vector2i(1,0),Vector2i(2,0),Vector2i(2,1),Vector2i(1,1),Vector2i(0,1)]

# One unit of the plant, in process order.
class Unit:
	var cell: Vector2i
	var step: int
	var level: float # Top of its pad.
	var drop: float # From there to the ground where its ramp lands.
	var next := Vector3.INF # From the middle of this pad to that of the next.

# One length of the main between a core and its plant.
class Conduit:
	var cell: Vector2i
	var a: Vector3
	var b: Vector3
	var post := false # A trestle stands at the start.

class Plant:
	var core: Vector2i
	var cells: Array[Vector2i] = []
	var units: Array[Unit] = []
	var conduits: Array[Conduit] = []
	var relief: float

var plants: Array[Plant] = []
var _owner: WeakRef # The volume holds these works. A strong reference back would keep both forever.
var _v: get = _whose
var _network
var _sampler
var _low: Vector2i # World bay of the window corner.
var _heights: Dictionary[Vector2i,float] = {}
var _cells := {}
var _cores: Dictionary[Vector2i,bool] = {}


func _whose(): return _owner.get_ref()


func _init(v,network,sampler) -> void:
	_owner = weakref(v)
	_network = network
	_sampler = sampler
	_low = Vector2i((v.x-2048)>>8,(v.z-2048)>>8)
	for bz in range(floori(_low.y/float(BLOCK)),floori((_low.y+15)/float(BLOCK))+1):
		for bx in range(floori(_low.x/float(BLOCK)),floori((_low.x+15)/float(BLOCK))+1):
			var plant := _settle(Vector2i(bx,bz)*BLOCK)
			if plant: plants.append(plant)


func at(cell: Vector2i) -> Plant:
	for plant in plants: if cell in plant.cells: return plant
	return null


# First core in a fixed random order with level ground beside it.
func _settle(corner: Vector2i) -> Plant:
	var hubs: Array = []
	for k in range(1,BLOCK):
		if posmod(corner.y+k,4)!=2: continue
		for i in range(1,BLOCK):
			var c := corner+Vector2i(i,k)
			if posmod(c.x,4)==2+((c.y>>2)&1): hubs.append([hash(Vector3i(posmod(c.x,_v.PERIOD),c.y,_v.data.sub_seed(463,256))),c])
	hubs.sort()
	for limit: float in RELIEFS:
		for hub in hubs:
			if not core(hub[1]): continue
			var plant := _beside(corner,hub[1],limit)
			if plant: return plant
	return null


func _beside(corner: Vector2i,hub: Vector2i,limit: float) -> Plant:
	var best := INF
	var chosen := []
	for size: Vector2i in [Vector2i(3,2),Vector2i(2,3)]:
		for k in range(maxi(corner.y,hub.y-7),mini(corner.y+BLOCK-size.y,hub.y+6)+1):
			for i in range(maxi(corner.x,hub.x-7),mini(corner.x+BLOCK-size.x,hub.x+6)+1):
				var from := Vector2i(i,k)
				var away := (Vector2(from)+Vector2(size)*.5).distance_to(Vector2(hub))*256.
				if away>NEAR or away*.04>=best: continue
				var lift := _relief(from,size)
				var cost := lift*4.+away*.04
				if lift>limit or cost>=best or not _free(from,size): continue
				var order := _order(from,size,hub)
				if not _route(hub,order[0]): continue
				best = cost
				chosen = [order,lift]
	if chosen.is_empty(): return null
	return _lay_out(hub,chosen[0],chosen[1])


func height(p: Vector2i) -> float:
	if not _heights.has(p): _heights[p] = _v.data.ground_at(p.x*256,p.y*256)
	return _heights[p]


func _bay(p: Vector2i):
	var q := p-_low
	if q.x>=0 and q.y>=0 and q.x<16 and q.y<16: return _v.cell_at(q.x,q.y)
	if not _cells.has(p): _cells[p] = _sampler.cell_at(p.x,p.y)
	return _cells[p]


func _relief(from: Vector2i,size: Vector2i) -> float:
	var low := INF
	var high := -INF
	for k in size.y+1:
		for i in size.x+1:
			var h := height(from+Vector2i(i,k))
			low = minf(low,h)
			high = maxf(high,h)
	return high-low if low>=16. else INF


func _free(from: Vector2i,size: Vector2i) -> bool:
	for k in size.y+1:
		for i in size.x+1: if core(from+Vector2i(i,k)): return false
	for k in size.y:
		for i in size.x:
			var p := from+Vector2i(i,k)
			if absf((p.y+.5)*256.)>_v.Ring.HALF-256.: return false
			if _v.data.land and _v.data.land.flows(p.x*256,p.y*256): return false
			var middle := (Vector2(p-_low)+Vector2.ONE*.5)*256.
			if absf(middle.x-_v.wall_x)<400. or _network.near_distance(middle)<380.*380.: return false
			if _v.Routes.distance_sq(middle,_network.lanes)<190.*190.: return false
			var bay = _bay(p)
			if bay.shaft or (not bay.environment.is_empty() and bay.terrain<16.): return false
			var top := maxf(maxf(height(p),height(p+Vector2i.RIGHT)),maxf(height(p+Vector2i.DOWN),height(p+Vector2i.ONE)))
			if not bay.floors.is_empty() and bay.floors[0]-top-_v.RELIEF-_v.UNDERSIDE<ROOM: return false
	return true


# The same survey as StructureVolume makes for every fourth lattice point.
func core(c: Vector2i) -> bool:
	if _cores.has(c): return _cores[c]
	_cores[c] = false
	if posmod(c.y,4)!=2 or posmod(c.x,4)!=2+((c.y>>2)&1): return false
	var h := height(c)
	var p := Vector2(c-_low)*256.
	if h<16. or (p.x-128.<_v.wall_x)!=(p.x+128.<_v.wall_x): return false
	if _network.near_distance(p)<146.*146. or _v.Routes.distance_sq(p,_network.lanes)<136.*136.: return false
	var occupied := 0
	var stops := {}
	for d: Vector2i in _v.CORNERS:
		var bay = _bay(c-d)
		if bay.environment.is_empty() or bay.shaft or not bay.shapes.is_empty() or absf(bay.terrain-h)>12.: return false
		if not bay.floors.is_empty(): occupied += 1
		for y in bay.floors: stops[y] = true
	_cores[c] = occupied>=2 and stops.size()>=2
	return _cores[c]


# Start at the corner nearest to the core and go round once.
func _order(from: Vector2i,size: Vector2i,hub: Vector2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var best := INF
	for flip in 4:
		var line: Array[Vector2i] = []
		for s: Vector2i in STEPS:
			var q := s if size.x==3 else Vector2i(s.y,s.x)
			if flip&1: q.x = size.x-1-q.x
			if flip&2: q.y = size.y-1-q.y
			line.append(from+q)
		var away := (Vector2(line[0])+Vector2.ONE*.5).distance_squared_to(Vector2(hub))
		if away<best:
			best = away
			cells = line
	return cells


# The main turns at most twice and passes no other core.
func _route(hub: Vector2i,cell: Vector2i) -> bool:
	for k in range(mini(hub.y,cell.y),maxi(hub.y,cell.y)+1): if k!=hub.y and core(Vector2i(hub.x,k)): return false
	for i in range(mini(hub.x,cell.x),maxi(hub.x,cell.x)+1): if i!=hub.x and core(Vector2i(i,cell.y)): return false
	return true


func _lay_out(hub: Vector2i,cells: Array[Vector2i],relief: float) -> Plant:
	var plant := Plant.new()
	plant.core = hub-_low
	plant.relief = relief
	for i in cells.size():
		var unit := Unit.new()
		unit.cell = cells[i]-_low
		unit.step = i
		var top := -INF
		for q: Vector2 in [Vector2(82,82),Vector2(222,82),Vector2(82,222),Vector2(222,222)]: top = maxf(top,_grade(Vector2(unit.cell)*256.+q))
		unit.level = top+1.
		plant.units.append(unit)
		plant.cells.append(unit.cell)
	for i in cells.size():
		var unit := plant.units[i]
		unit.drop = unit.level-_grade(Vector2(unit.cell)*256.+Vector2(200,52))
		if i+1<cells.size():
			var other := plant.units[i+1]
			var d := other.cell-unit.cell
			unit.next = Vector3(d.x*256.,other.level-unit.level,d.y*256.)
	_conduct(plant)
	return plant


# Ground of the coarse survey, which every window shares.
func _grade(p: Vector2) -> float:
	var q := p/256.
	var c := Vector2i(q.floor())
	var t := q-Vector2(c)
	c += _low
	return lerpf(lerpf(height(c),height(c+Vector2i.RIGHT),t.x),lerpf(height(c+Vector2i.DOWN),height(c+Vector2i.ONE),t.x),t.y)


func _conduct(plant: Plant) -> void:
	var goal := plant.cells[0]
	var c := Vector2(plant.core)*256.
	var row := goal.y*256.+LANE
	var last := Vector2(goal.x*256.+PAD-52.,row)
	var line := PackedVector2Array()
	if goal.y==plant.core.y: line.append(Vector2(c.x+(54. if last.x>c.x else -54.),row))
	else: line.append_array([Vector2(c.x+LANE,c.y+(54. if goal.y>plant.core.y else -54.)),Vector2(c.x+LANE,row)])
	line.append_array([last,last+Vector2(0,PAD-52.-LANE)])
	for i in range(1,line.size()):
		var a := line[i-1]
		var b := line[i]
		if a==b: continue
		# Split on the world grid. A length belongs to the bay of its middle.
		var axis := 0 if a.y==b.y else 1
		var stops := PackedFloat32Array([a[axis]])
		var way := signf(b[axis]-a[axis])
		# Half a span off the lattice keeps every trestle out of the roads.
		var u := (floorf(a[axis]/SPAN+.5)+.5)*SPAN if way>0. else (ceilf(a[axis]/SPAN-.5)-.5)*SPAN
		while (b[axis]-u)*way>.5:
			stops.append(u)
			u += SPAN*way
		stops.append(b[axis])
		for j in range(1,stops.size()):
			var p := a
			var q := a
			p[axis] = stops[j-1]
			q[axis] = stops[j]
			var part := Conduit.new()
			var middle := (p+q)*.5
			part.cell = Vector2i((middle/256.).floor())
			part.a = Vector3(p.x,_grade(p)+RISE,p.y)
			part.b = Vector3(q.x,_grade(q)+RISE,q.y)
			if i==line.size()-1 and j==stops.size()-1: part.b.y = plant.units[0].level+RISE-2.
			part.post = i>1 or j>1
			plant.conduits.append(part)
