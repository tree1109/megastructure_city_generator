extends RefCounted
## Quarters of a megastructure that became town centres, and the elevated roads
## between them. A road stays on one storey, high above its streets. Everything
## is decided from drawings within FAR bays of the place in question, in world
## bays, so no window, order or traveller has a say. Losses come later.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const VERSION := 1
const BAY := Volume.BAY
const PITCH := 18 # Bays between town centres, about 4.6 km.
const FAR := 40 # Longest road between two of them.
const RISE := 35. # Of the carriageway above the street, as on the trunks.
const HALF := 12.
const GAP := 2 # Bays that cables may bridge in one go.
const ALTER := 1500 # Price of a turn.
const RUN := 2 # Bays a ramp needs on its way down.
const DIRS := [Vector2i(1,0),Vector2i(1,1),Vector2i(0,1),Vector2i(-1,1),Vector2i(-1,0),Vector2i(-1,-1),Vector2i(0,-1),Vector2i(1,-1)]

const Factories := preload("res://scripts/world/ring/factory_lots.gd")
const Runways := preload("res://scripts/world/ring/airport_plan.gd")
const Receiving := preload("res://scripts/world/ring/receiving_plan.gd")
const Trunks := preload("res://scripts/world/ring/trunk_plan.gd")

# As much of a planning window as the survey of a works asks for.
class Scout:
	var data
	var sampler
	var routes := {}


class Centre:
	var at: Vector2i # World bay beside a core.
	var id: int
	var home: int # Storey it grew on.


class Line:
	var id: int
	var level: int
	var a: Centre
	var b: Centre
	var bays: Array[Vector2i] = [] # From gate to gate, wrapped like the world.


static var _gate := Mutex.new()
static var _shared := {}
static var _on := true # Goes with the old quarters, see grown_streets.gd.
var _lock := Mutex.new()
var _sampler: Volume.Sampler
var _scout := Scout.new()
var _trunk: Trunks
var _works := {}
var _over := {} # Heights of the trunks above a bay, by tiles of 16.
var _strips := {}
var _value: int
var _salt: int
var _floors := {}
var _centres := {}
var _joined := {}
var _lines := {}


static func enable(on := true) -> void: _on = on


## One survey for all windows of a world. lines() may be asked by any thread.
static func shared(world: Volume.Ring) -> RefCounted:
	_gate.lock()
	var plan = _shared.get(world.world_seed)
	if plan==null or plan._floors.size()>400000:
		if _shared.size()>3: _shared.clear()
		plan = new(world)
		_shared[world.world_seed] = plan
	_gate.unlock()
	return plan


func _init(world: Volume.Ring) -> void:
	_sampler = Volume.Sampler.new(world)
	_scout.data = world
	_scout.sampler = _sampler
	_scout.routes = {"region":_sampler.region}
	_trunk = Trunks.new(_sampler.region)
	_value = world.world_seed
	_salt = world.sub_seed(260+preload("res://scripts/world/ring/infrastructure.gd").ROAD,BAY)


static func around(p: Vector2i) -> Vector2i: return Vector2i(posmod(p.x+(Volume.PERIOD>>1),Volume.PERIOD)-(Volume.PERIOD>>1),p.y)


# Whole slabs only. A bay cut by the edge of a plate carries no piers.
func floors(p: Vector2i) -> PackedInt32Array:
	p = around(p)
	if _floors.has(p): return _floors[p]
	var cell := _sampler.storeys_at(p.x,p.y)
	var list := PackedInt32Array()
	for y in cell.floors: if not cell.shapes.has(y): list.append(y)
	_floors[p] = list
	return list


func whole(p: Vector2i,level: int) -> bool: return floors(p).has(level)


# A works in the street block, a runway or a trunk in the same storey.
func works(p: Vector2i,level: int) -> Factories.Lot:
	var tile := Vector2i(p.x>>3,p.y>>3)
	if not _works.has(tile): _works[tile] = Factories.wishes(tile,_scout)
	var lot: Factories.Lot = _works[tile]
	return lot if lot and int(lot.y)==level and lot.bays().has_point(p) else null


func trunk(p: Vector2i,level: int) -> bool:
	var tile := Vector2i(p.x>>4,p.y>>4)
	if not _over.has(tile):
		var found := {}
		var low := tile*16*BAY
		for l in _trunk.near(low.x,low.y,Vector2.ONE*16*BAY,300.):
			var shift := Vector3(Volume.Ring.along(l.x-low.x),0,l.z-low.y)
			for point in l.points:
				var at := point+shift
				var box := Rect2(at.x,at.z,0,0).grow(l.half+HALF+60.)
				for k in range(floori((box.position.y-128.)/BAY)+1,floori((box.end.y+128.)/BAY)+1):
					for i in range(floori((box.position.x-128.)/BAY)+1,floori((box.end.x+128.)/BAY)+1):
						# The road is within a street's width of the middle or of the lines there.
						if i<0 or k<0 or i>15 or k>15: continue
						found.get_or_add(tile*16+Vector2i(i,k),{})[roundi(at.y)] = true
		_over[tile] = found
	for y: int in _over[tile].get(p,{}): if y>level+4 and y<level+130: return true
	return false


func runway(p: Vector2i,level: int) -> bool:
	var tile := Vector2i(p.x>>3,p.y>>3)
	if not _strips.has(tile): _strips[tile] = Runways.near(_sampler.region,Rect2i(tile*8,Vector2i.ONE*8))+Receiving.near(_sampler.region,Rect2i(tile*8,Vector2i.ONE*8))
	for found: Array in _strips[tile]:
		var air: Rect2i = found[0].airspace()
		if level>=found[0].y and Rect2i(air.position+found[1],air.size).has_point(p): return true
	return false


# May the road go from one bay to the next?
func _passable(p: Vector2i,q: Vector2i,level: int) -> bool:
	q = around(q)
	if trunk(q,level) or runway(q,level): return false
	if p.x!=q.x and p.y!=q.y:
		# A diagonal passes half of the bay beside the end with the lower z.
		var side := Vector2i(q.x,p.y) if q.y>p.y else Vector2i(p.x,q.y)
		if trunk(side,level) or runway(side,level) or works(side,level): return false
	var lot := works(q,level)
	if not lot: return true
	var inner := lot.bays().grow(-1)
	if inner.has_point(q): return false
	if p.x!=q.x and p.y!=q.y: return false
	# Along the rim of the lot, never through a row one block wide.
	return not lot.bays().has_point(p) or p.x==q.x and (q.x==lot.cell.x or q.x==lot.cell.x+lot.blocks.x) or p.y==q.y and (q.y==lot.cell.y or q.y==lot.cell.y+lot.blocks.y)


static func core_corner(i: int,k: int) -> bool: return posmod(k,4)==2 and posmod(i,4)==2+((k>>2)&1)


func arterial(p: Vector2i,level: int,x: bool) -> bool:
	var storey := hash(Vector2i(level,_salt))
	return posmod(p.y+storey if x else p.x+(storey>>4),4)==0


func _roll(a: int,b: int,stream: int) -> float: return (hash(PackedInt64Array([_value,VERSION,stream,a,b])) & 65535)/65535.


## The town centre of one square of the survey lattice, if it has the room.
func centre(i: int,k: int) -> Centre:
	var key := Vector2i(i,k)
	if _centres.has(key): return _centres[key]
	_centres[key] = null
	if _roll(i,k,72)<.12: return null
	var best: Centre
	var score := -INF
	for dz in range(3,PITCH-3):
		for dx in range(3,PITCH-3):
			var p := around(Vector2i(i*PITCH+dx,k*PITCH+dz))
			if not core_corner(p.x+1,p.y+1): continue
			for y in floors(p):
				var room := 0
				for d: Vector2i in DIRS: for n: int in [2,4,6]: if whole(p+d*n,y): room += 1
				if room<19: continue
				var s := room*.05+_roll(p.x,p.y,71)+_roll(p.x^y,p.y,73)*.5
				if s<=score: continue
				score = s
				best = Centre.new()
				best.at = p
				best.home = y
				best.id = hash(PackedInt64Array([_value,VERSION,p.x,p.y]))
	_centres[key] = best
	return best


func near(area: Rect2i) -> Array[Centre]:
	var found: Array[Centre] = []
	for k in range(floori(area.position.y/float(PITCH)),floori(area.end.y/float(PITCH))+1):
		for i in range(floori(area.position.x/float(PITCH)),floori(area.end.x/float(PITCH))+1):
			var n := centre(i,k)
			if n and area.has_point(area.position+_step(area.position,n.at)): found.append(n)
	return found


# Shortest way round the ring.
static func _step(a: Vector2i,b: Vector2i) -> Vector2i: return around(b-a)


# Relative neighbourhood graph: joined unless a third is nearer to both. It
# holds the shortest tree, so nobody is cut off.
func joined(a: Centre,b: Centre) -> bool:
	var key := [a.at,b.at] if a.at<b.at else [b.at,a.at]
	if _joined.has(key): return _joined[key]
	var d := _step(a.at,b.at).length_squared()
	var ok := d<=FAR*FAR
	if ok:
		for c in near(Rect2i(a.at,Vector2i.ONE).grow(FAR)):
			if c==a or c==b: continue
			if maxi(_step(a.at,c.at).length_squared(),_step(b.at,c.at).length_squared())<d:
				ok = false
				break
	_joined[key] = ok
	return ok


# The storey of a road: whole at both ends, and close to where they live.
func _level(a: Centre,b: Centre) -> int:
	var best := -1
	var cost := 1<<30
	for y in floors(a.at):
		if not whole(b.at,y): continue
		var c := absi(y-a.home)+absi(y-b.home)
		if c<cost:
			cost = c
			best = y
	return best


## Where the road comes down: a crossing of arterials some way from the middle,
## so that through traffic stays out of the old centre.
func gate(n: Centre,level: int) -> Vector2i:
	var best := Vector2i.MAX
	var score := INF
	for dz in range(-7,8):
		for dx in range(-7,8):
			var p := around(n.at+Vector2i(dx,dz))
			if not arterial(p,level,true) or not arterial(p,level,false): continue
			if not whole(p,level) or trunk(p,level) or runway(p,level) or works(p,level): continue
			var room := 0
			for d: Vector2i in DIRS: if whole(p+d,level): room += 1
			var ways := 0
			for d in range(0,8,2): ways += int(descends(p,DIRS[d],level))
			if room<8 or ways<3: continue
			var s: float = absf(Vector2(dx,dz).length()-5.)+_roll(p.x^level,p.y,74)
			if dx==0 or dz==0: s += 4. # Not on the lines that lead to the middle.
			if s<score:
				score = s
				best = p
	return best


## Can a ramp come down on the arterial from here?
func descends(p: Vector2i,d: Vector2i,level: int) -> bool:
	for n in range(1,RUN+1):
		var q := around(p+d*n)
		if not whole(q,level) or trunk(q,level) or runway(q,level) or works(q,level): return false
	return true


## The road between two centres, or null.
func line(a: Centre,b: Centre) -> Line:
	if b.at<a.at:
		var c := a
		a = b
		b = c
	var key := [a.at,b.at]
	if _lines.has(key): return _lines[key]
	_lines[key] = null
	if not joined(a,b): return null
	var level := _level(a,b)
	if level<0: return null
	var from := gate(a,level)
	var to := gate(b,level)
	# Two centres with one crossing between them need no road.
	if from==Vector2i.MAX or to==Vector2i.MAX or from==to: return null
	var path := _route(from,from+_step(from,to),level)
	var open := 0
	for p in path:
		open = 0 if whole(p,level) else open+1
		if open>GAP: return null
	if path.size()<3: return null
	var l := Line.new()
	l.level = level
	l.a = a
	l.b = b
	l.id = hash(PackedInt64Array([a.id,b.id,level]))
	for p in path: l.bays.append(around(p))
	_lines[key] = l
	return l


## Every road that may touch `area`, in an order of the world's own.
func lines(area: Rect2i) -> Array[Line]:
	var found: Array[Line] = []
	if not _on: return found
	_lock.lock()
	var all := near(area.grow(FAR+9))
	for i in all.size():
		for j in range(i+1,all.size()):
			var l := line(all[i],all[j])
			if l and l.bays.any(func(p: Vector2i) -> bool: return area.has_point(area.position+_step(area.position,p))): found.append(l)
	found.sort_custom(func(p: Line,q: Line) -> bool: return p.id<q.id)
	_lock.unlock()
	return found


# Whole numbers throughout, for the same choice on every machine. A turn is 45
# degrees at most and stands two bays from the next one.
func _route(a: Vector2i,b: Vector2i,level: int) -> Array[Vector2i]:
	var area := Rect2i(a,Vector2i.ZERO).expand(b).grow(9)
	var best := {}
	var came := {}
	var heap := []
	var done := {}
	var last := Vector4i.MAX
	for d in range(0,8,2):
		var s := Vector4i(a.x,a.y,d,1)
		best[s] = 0
		heap.append([_rest(a,b),s])
	while not heap.is_empty():
		var s: Vector4i = _pop(heap)[1]
		if done.has(s): continue
		done[s] = true
		var p := Vector2i(s.x,s.y)
		# Both ends lie on an arterial, with room for the bend.
		if p==b and s.z%2==0 and s.w==2:
			last = s
			break
		for turn: int in [0,1,-1]:
			if turn and s.w<2: continue
			var d := posmod(s.z+turn,8)
			var q: Vector2i = p+DIRS[d]
			if not area.has_point(q): continue
			var price := 1000
			if d%2==0: price = 600 if arterial(q,level,DIRS[d].x!=0) else 1220
			else:
				# A core fills its corner. Diagonals pass beside one, never through.
				if core_corner(maxi(p.x,q.x),maxi(p.y,q.y)): continue
				price = 1414
			if not _passable(p,q,level): continue
			if not whole(q,level): price *= 3 # A bridge over an opening.
			if turn: price += ALTER
			var t := Vector4i(q.x,q.y,d,1 if turn else mini(2,s.w+1))
			var c: int = best[s]+price
			if c>=best.get(t,1<<60): continue
			best[t] = c
			came[t] = s
			_push(heap,[c+_rest(q,b),t])
	var path: Array[Vector2i] = []
	if last==Vector4i.MAX: return path
	while true:
		path.append(Vector2i(last.x,last.y))
		if not came.has(last): break
		last = came[last]
	path.reverse()
	return path


# Never more than what is left to pay.
static func _rest(p: Vector2i,b: Vector2i) -> int:
	var d := (b-p).abs()
	return 600*maxi(d.x,d.y)


static func _before(a: Array,b: Array) -> bool: return a[0]<b[0] or (a[0]==b[0] and a[1]<b[1])


static func _push(heap: Array,entry: Array) -> void:
	var n := heap.size()
	heap.append(entry)
	while n>0:
		var up := (n-1)>>1
		if not _before(entry,heap[up]): break
		heap[n] = heap[up]
		n = up
	heap[n] = entry


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var entry: Array = heap.pop_back()
	if heap.is_empty(): return top
	var n := 0
	while 2*n+1<heap.size():
		var next := 2*n+1
		if next+1<heap.size() and _before(heap[next+1],heap[next]): next += 1
		if not _before(heap[next],entry): break
		heap[n] = heap[next]
		n = next
	heap[n] = entry
	return top
