extends RefCounted
## Underground lines of a megastructure. They join the town centres that the
## elevated roads join, from middle to middle, and every centre has a second
## line across it. Decided from drawings alone and in world bays, like the
## roads in expressway_plan.gd, whose survey this one shares.
const Towns := preload("res://scripts/world/ring/expressway_plan.gd")
const Volume := Towns.Volume
const VERSION := 1
const BAY := Volume.BAY
const DIRS := Towns.DIRS
const FAR := 26 # Bays between two centres that share a line.
const REACH := 12 # Of a crossing line, to either side.
const GAP := 3 # Bays without a whole slab in a row,
const OPEN := 520 # which the builders liked, as nothing had to be cut there.
const RADIUS := 300.
const SPACING := 1200.
const CROWD := 2.9 # Bays between two stations.
const BOX := 65. # Half length of a platform.
const DIVE := 124. # Straight track either side of a passage under another line.

class Stop:
	var at: Vector2i
	var level: int
	var x: bool # The tracks run along x.
	var hub := false # Of a town centre.
	var id: int
	var rank: int
	var lines: Array[int] = []


class Line:
	var id: int
	var level: int
	var a: Towns.Centre
	var b: Towns.Centre # Null for one that crosses its centre.
	var bays: Array[Vector2i] = [] # World bays, not wrapped, whole length.
	var turns := PackedVector2Array() # Metres from the middle of the first bay.
	var stops: Array[Stop] = []
	var hubs: Array[int] = [] # Places in `bays` that must have a stop.
	var known := false

	func box() -> Rect2i:
		var r := Rect2i(bays[0],Vector2i.ONE)
		for p in bays: r = r.merge(Rect2i(p,Vector2i.ONE))
		return r


static var _gate := Mutex.new()
static var _shared := {}
var towns: Towns
var _value: int
var _lines := {}
var _across := {}
var _owners := {}


static func shared(world: Volume.Ring) -> RefCounted:
	_gate.lock()
	var plan = _shared.get(world.world_seed)
	var base = Towns.shared(world)
	if plan==null or plan.towns!=base:
		if _shared.size()>3: _shared.clear()
		plan = new(world)
		_shared[world.world_seed] = plan
	_gate.unlock()
	return plan


func _init(world: Volume.Ring,base: Towns = null) -> void:
	towns = base if base else Towns.shared(world)
	_value = world.world_seed


func _roll(a: int,b: int,stream: int) -> int: return hash(PackedInt64Array([_value,VERSION,stream,a,b])) & 65535


## The line between two centres, or null. The bays start at the one that comes
## first in the world.
func link(a: Towns.Centre,b: Towns.Centre) -> Line:
	if b.at<a.at:
		var c := a
		a = b
		b = c
	var key := [a.at,b.at]
	if _lines.has(key): return _lines[key]
	_lines[key] = null
	var way := Towns._step(a.at,b.at)
	if way.length_squared()>FAR*FAR or not towns.joined(a,b): return null
	var level := towns._level(a,b)
	if level<0: return null
	var path := _route(a.at,a.at+way,level,_others(a,b))
	if path.size()<7: return null
	var l := Line.new()
	l.level = level
	l.a = a
	l.b = b
	l.id = hash(PackedInt64Array([a.id,b.id,level,1]))
	l.bays = path
	l.turns = _spine(path)
	_lines[key] = l
	return l


# Middles of other towns are no thoroughfares.
func _others(a: Towns.Centre,b: Towns.Centre) -> Dictionary:
	var taken := {}
	for c in towns.near(Rect2i(a.at,Vector2i.ONE).grow(FAR+10)):
		if c==a or c==b: continue
		for k in range(-1,2): for i in range(-1,2): taken[Towns.around(c.at+Vector2i(i,k))] = true
	return taken


func links(n: Towns.Centre) -> Array[Line]:
	var found: Array[Line] = []
	for c in towns.near(Rect2i(n.at,Vector2i.ONE).grow(FAR)):
		if c==n: continue
		var l := link(n,c)
		if l: found.append(l)
	return found


## The second line of a centre, along whichever axis the others leave free.
func across(n: Towns.Centre) -> Line:
	if _across.has(n.at): return _across[n.at]
	_across[n.at] = null
	var used := [0,0]
	for l in links(n):
		if l.level!=n.home: continue
		used[int(_leaves(l,n).y!=0)] += 1
	var best: Line
	var score := 0.
	for axis in 2:
		var d := Vector2i(1,0) if axis==0 else Vector2i(0,1)
		var run := [0,0]
		for side in 2:
			var step := d*(1-2*side)
			while run[side]<REACH and towns.whole(n.at+step*(run[side]+1),n.home): run[side] += 1
			# Its last stop needs a bay of its own behind it.
			run[side] = maxi(0,run[side]-1)
		var s: float = minf(run[0],7.)+minf(run[1],7.)+(run[0]+run[1])*.2-6.*used[axis]+_roll(n.at.x,n.at.y,91+axis)/65536.
		if run[0]+run[1]<5 or s<=score: continue
		score = s
		best = Line.new()
		for i in range(-run[1],run[0]+1): best.bays.append(n.at+d*i)
	if best:
		best.level = n.home
		best.a = n
		best.id = hash(PackedInt64Array([n.id,n.home,2]))
		best.turns = _spine(best.bays)
	_across[n.at] = best
	return best


func _leaves(l: Line,n: Towns.Centre) -> Vector2i: return l.bays[1]-l.bays[0] if l.a==n else l.bays[-2]-l.bays[-1]


## The axis whose platforms lie in the very middle of a centre, 0 for x. The
## tracks of the other one pass below or end a bay before.
func owner(n: Towns.Centre,level: int) -> int:
	var key := Vector3i(n.at.x,level,n.at.y)
	if _owners.has(key): return _owners[key]
	var arms := {}
	for l in links(n): if l.level==level: arms[_leaves(l,n)] = true
	var second := across(n)
	if second and level==second.level:
		var i := second.bays.find(n.at)
		if i>0: arms[second.bays[i-1]-n.at] = true
		if i<second.bays.size()-1: arms[second.bays[i+1]-n.at] = true
	var sides := [0,0]
	for d: Vector2i in arms: sides[int(d.y!=0)] += 1
	var axis: int = _roll(n.at.x^level,n.at.y,93)&1
	if sides[0]!=sides[1]: axis = int(sides[1]>sides[0])
	_owners[key] = axis if sides[0]+sides[1] else -1
	return _owners[key]


## Every line that may touch `area`, in an order of the world's own.
func lines(area: Rect2i) -> Array[Line]:
	var found: Array[Line] = []
	if not Towns._on: return found
	towns._lock.lock()
	var all := towns.near(area.grow(FAR+10))
	for i in all.size():
		var one := across(all[i])
		if one and _touches(one,area): found.append(one)
		for j in range(i+1,all.size()):
			var l := link(all[i],all[j])
			if l and _touches(l,area): found.append(l)
	found.sort_custom(func(p: Line,q: Line) -> bool: return p.id<q.id)
	towns._lock.unlock()
	return found


static func _touches(l: Line,area: Rect2i) -> bool:
	return l.bays.any(func(p: Vector2i) -> bool: return area.has_point(area.position+Towns._step(area.position,p)))


# --- Tracks -----------------------------------------------------------------

# A turn is 45 degrees at most and stands two bays from the next one, three
# from a centre.
func _route(a: Vector2i,b: Vector2i,level: int,taken: Dictionary) -> Array[Vector2i]:
	var area := Rect2i(a,Vector2i.ZERO).expand(b).grow(9)
	var best := {}
	var came := {}
	var heap := []
	var done := {}
	var last := Vector4i.MAX
	for d in range(0,8,2):
		var s := Vector4i(a.x,a.y,d,0)
		best[s] = 0
		heap.append([_rest(a,b),s])
	heap.sort_custom(Towns._before)
	while not heap.is_empty():
		var s: Vector4i = Towns._pop(heap)[1]
		if done.has(s): continue
		done[s] = true
		var p := Vector2i(s.x,s.y)
		var run := (s.w&15)-1
		if p==b:
			if s.z%2 or run<3: continue
			last = s
			break
		for turn: int in [0,1,-1]:
			if turn and run<2: continue
			var d := posmod(s.z+turn,8)
			var q: Vector2i = p+DIRS[d]
			if not area.has_point(q) or q==a or taken.has(Towns.around(q)): continue
			# How many bays the track has been off the slabs for.
			var open := s.w>>4
			var price := 1000
			if not towns.whole(q,level):
				if d%2 or turn or open==GAP or not _bearing(q,level) and not _bearing(p,level): continue
				open += 1
				price = OPEN
			else:
				if open and turn: continue
				open = 0
				if d%2==0: price = 880 if towns.arterial(q,level,DIRS[d].x!=0) else 1000
				else:
					if Towns.core_corner(maxi(p.x,q.x),maxi(p.y,q.y)): continue
					# The bay beside the end with the lower z carries half of it.
					if not towns.whole(Vector2i(q.x,p.y) if q.y>p.y else Vector2i(p.x,q.y),level): continue
					price = 1244
			if turn: price += 900
			var t := Vector4i(q.x,q.y,d,(open<<4)+1+(1 if turn else mini(3,run+1)))
			var c: int = best[s]+price
			if c>=best.get(t,1<<60): continue
			best[t] = c
			came[t] = s
			Towns._push(heap,[c+_rest(q,b),t])
	var path: Array[Vector2i] = []
	if last==Vector4i.MAX: return path
	while true:
		path.append(Vector2i(last.x,last.y))
		if not came.has(last): break
		last = came[last]
	path.reverse()
	return path


static func _rest(p: Vector2i,b: Vector2i) -> int:
	var d := (b-p).abs()
	return OPEN*maxi(d.x,d.y)


# A diagonal runs half a bay aside, clear of the columns.
static func _aside(d: Vector2i) -> Vector2: return Vector2(d.x*signi(d.y)*BAY*.5,0.) if d.x and d.y else Vector2.ZERO


static func _spine(bays: Array[Vector2i]) -> PackedVector2Array:
	var line := PackedVector2Array([Vector2.ZERO])
	var d := bays[1]-bays[0]
	for i in range(1,bays.size()-1):
		var e := bays[i+1]-bays[i]
		if e==d: continue
		var at := Vector2(bays[i]-bays[0])*BAY
		line.append(Geometry2D.line_intersects_line(at+_aside(d),Vector2(d),at+_aside(e),Vector2(e)))
		d = e
	line.append(Vector2(bays[-1]-bays[0])*BAY)
	return line


## The turns with curves in their place, each corner's own arc: [from, tip, to].
static func arcs(line: PackedVector2Array) -> Array:
	var found := []
	for i in range(1,line.size()-1):
		var u := line[i]-line[i-1]
		var v := line[i+1]-line[i]
		var t := minf(RADIUS*tan(absf(u.angle_to(v))*.5),minf(u.length()*(1. if i==1 else .5),v.length()*(1. if i==line.size()-2 else .5)))
		found.append([line[i]-u.normalized()*t,line[i],line[i]+v.normalized()*t])
	return found


## Does the line run straight through the middle of bay `i` for some way?
func straight(l: Line,i: int,room: float) -> bool:
	if i<=0 or i>=l.bays.size()-1: return true
	var d := l.bays[i]-l.bays[i-1]
	if d!=l.bays[i+1]-l.bays[i] or d.x and d.y: return false
	var at := Vector2(l.bays[i]-l.bays[0])*BAY
	var from := l.turns[0]
	for arc: Array in arcs(l.turns)+[[l.turns[-1],l.turns[-1],l.turns[-1]]]:
		var to: Vector2 = arc[0]
		if (to-from).normalized().dot(Vector2(d))>.99 and (at-from).dot(Vector2(d))>=-.01 and (to-at).dot(Vector2(d))>=-.01 and absf((at-from).cross(Vector2(d)))<.01:
			return ((at-from).dot(Vector2(d))>=room or from==l.turns[0]) and ((to-at).dot(Vector2(d))>=room or arc[1]==l.turns[-1])
		from = arc[2]
	return false


## Which axis goes below where two lines cross in the middle of a bay: 0 for x,
## 1 for z, or -1 if neither does.
func dips(p: Vector2i,level: int,all: Array[Line]) -> int:
	var found := [false,false]
	for l in all:
		if l.level!=level: continue
		var i := place(l,p)
		if i<0: continue
		if not straight(l,i,DIVE): return -1
		var on := l.bays[mini(i+1,l.bays.size()-1)]-l.bays[maxi(i-1,0)]
		var ends := i==0 or i==l.bays.size()-1
		var axis := int(on.y!=0)
		if ends and _middle_of(p,level)==1-axis: continue # Ends before it gets here.
		found[axis] = true
	if not found[0] or not found[1]: return -1
	var own := _middle_of(p,level)
	return 1-own if own>=0 else _roll(p.x,p.y^level,94)&1


func _middle_of(p: Vector2i,level: int) -> int:
	p = Towns.around(p)
	var n := towns.centre(floori(p.x/float(Towns.PITCH)),floori(p.y/float(Towns.PITCH)))
	return owner(n,level) if n and n.at==p else -1


static func place(l: Line,p: Vector2i) -> int:
	for i in l.bays.size(): if Towns._step(l.bays[i],p)==Vector2i.ZERO: return i
	return -1


# Any slab at all, though the edge of the plate cuts it.
func _bearing(p: Vector2i,level: int) -> bool:
	p = Towns.around(p)
	return towns._sampler.storeys_at(p.x,p.y).floors.has(level)


# --- Stations ---------------------------------------------------------------

## May platforms lie under bay `i` of a line?
func fits(l: Line,i: int,all: Array[Line]) -> bool:
	var p := l.bays[i]
	if not straight(l,i,BOX+8.) or not towns.whole(p,l.level) or towns.works(Towns.around(p),l.level) or towns.runway(Towns.around(p),l.level): return false
	for d in range(0,8,2): if not towns.whole(p+DIRS[d],l.level): return false
	var x := l.bays[maxi(1,i)].x!=l.bays[maxi(1,i)-1].x
	var below := dips(p,l.level,all)
	if below==int(not x): return false
	for other in all:
		if other==l or other.level!=l.level: continue
		var n := place(other,p)
		var crosses := false
		if n>=0:
			var at := maxi(1,n)
			crosses = (other.bays[at].x!=other.bays[at-1].x)!=x or not straight(other,n,BOX+8.)
			if crosses and (n==0 or n==other.bays.size()-1) and _middle_of(p,l.level)==int(not x): continue
			if not crosses or below>=0: continue
		else: crosses = _passes(other,Vector2(Towns._step(other.bays[0],p))*BAY)
		if crosses: return false
	return true


# Does a line cut the box of a station without calling at its bay?
func _passes(l: Line,at: Vector2) -> bool:
	for i in l.turns.size()-1:
		if Geometry2D.get_closest_point_to_segment(at,l.turns[i],l.turns[i+1]).distance_to(at)<BOX+26.: return true
	return false


## Where trains of a line call, before others had their say.
func calls(l: Line) -> Array[Stop]:
	if l.known: return l.stops
	l.known = true
	var all := lines(l.box().grow(2))
	var picks := {}
	var n := l.bays.size()
	for end in ([0,n-1] if l.b else [l.bays.find(l.a.at)]):
		var c := l.bays[end]
		var near := l.bays[1 if end==0 else end-1]
		var x := near.x!=c.x
		var own := _middle_of(c,l.level)
		if own==int(not x) and fits(l,end,all): picks[end] = true
		else:
			# The next bay out, on whichever side a line that goes on has it.
			var sides := [end+1,end-1] if _roll(c.x,c.y^l.level,95)&1 else [end-1,end+1]
			for i: int in sides:
				if i>0 and i<n-1 and fits(l,i,all):
					picks[i] = true
					break
	l.hubs.assign(picks.keys())
	l.hubs.sort()
	var free: Array[int] = []
	for i in range(1,n-1): if fits(l,i,all): free.append(i)
	if not l.b:
		# Out to the last bays that have the room.
		for i: int in ([free[0],free[-1]] if free.size()>1 else []): picks[i] = true
	var fixed := picks.keys()
	fixed.sort()
	for j in fixed.size()-1:
		var length := _length(l,fixed[j],fixed[j+1])
		var parts := maxi(1,roundi(length/SPACING))
		for part in range(1,parts):
			var best := -1
			var off := SPACING*.42
			for i in free:
				if i<=fixed[j] or i>=fixed[j+1]: continue
				var d := absf(_length(l,fixed[j],i)-length*part/parts)
				if d<off:
					off = d
					best = i
			if best>=0: picks[best] = true
	var places := picks.keys()
	places.sort()
	for i: int in places:
		var s := Stop.new()
		s.at = Towns.around(l.bays[i])
		s.level = l.level
		s.x = l.bays[maxi(1,i)].x!=l.bays[maxi(1,i)-1].x
		s.hub = l.hubs.has(i)
		s.id = hash(PackedInt64Array([_value,VERSION,s.at.x,s.at.y,s.level]))
		s.lines = [l.id]
		l.stops.append(s)
	return l.stops


static func _length(l: Line,i: int,j: int) -> float:
	var sum := 0.
	for n in range(i,j): sum += Vector2(l.bays[n+1]-l.bays[n]).length()*BAY
	return sum


## The stations of an area. Of two that crowd each other the one with more
## lines stays.
func stops(area: Rect2i) -> Array[Stop]:
	var found: Array[Stop] = []
	towns._lock.lock()
	var at := {}
	for l in lines(area.grow(ceili(CROWD)*2)):
		for s in calls(l):
			var key := Vector3i(s.at.x,s.level,s.at.y)
			if not at.has(key):
				var copy := Stop.new()
				copy.at = s.at
				copy.level = s.level
				copy.x = s.x
				copy.id = s.id
				at[key] = copy
			at[key].hub = at[key].hub or s.hub
			at[key].lines.append(l.id)
	towns._lock.unlock()
	var all := at.values()
	for s: Stop in all: s.rank = s.lines.size()+(8 if s.hub else 0)
	for s: Stop in all:
		if not area.has_point(area.position+Towns._step(area.position,s.at)): continue
		var stays := true
		for t: Stop in all:
			if t==s or t.level!=s.level or s.hub or Vector2(Towns._step(s.at,t.at)).length()>CROWD: continue
			if t.rank>s.rank or t.rank==s.rank and t.id>s.id: stays = false
		if stays: found.append(s)
	found.sort_custom(func(p: Stop,q: Stop) -> bool: return p.at<q.at if p.at!=q.at else p.level<q.level)
	return found


## First and last bay that a line really has track in: it ends behind its
## outermost stops.
func extent(l: Line) -> Vector2i:
	var all := calls(l)
	if all.size()<2: return Vector2i(-1,-1) # Nowhere to go: never built.
	var from := place(l,all[0].at)
	var to := place(l,all[-1].at)
	return Vector2i(from,to)
