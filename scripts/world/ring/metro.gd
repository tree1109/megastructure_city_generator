extends RefCounted
## The underground as far as one planning window sees it, in plan-local metres.
## Tracks and stations lie inside the box of a deck, between its upper skin
## and the girders. Whoever builds on a deck asks through Viaducts, which only
## tells about the entrances. metro_view.gd draws the rest.
const Plan := preload("res://scripts/world/ring/metro_plan.gd")
const V := Plan.Volume
const BAY := V.BAY
const UP := Vector3.UP
const BED := -12.6 # Rails, from the pavement.
const PLATFORM := -11.5
const LOW := -18.85 # Rails below another line.
const HALF := 4.6 # Inside of a tunnel, two tracks.
const TALL := 5.1
const TRACK := 2.25 # From the middle to one track.
const BOX := Plan.BOX # Half length of a station,
const WIDE := 13.2 # half width between its walls
const EDGE := 4.05 # and from the middle to the edge of a platform.
const STAIR := Vector2(5.7,4.2) # Steps down to the tracks: this far out, this long.
const ROOF := -5.2 # Underside of its ceiling.
const DOOR := Vector2(10.6,14.) # Way out of a platform, along the station.
const TOP := 34. # The stairs reach the pavement here
const SHAFT := Vector2(14.1,17.2) # between these distances from the middle, short of any building.
const HOLE := 28.2 # Where the deck above them ends.
const HUT := Vector2(27.4,35.) # Along the station.
const STEP := 32.
const DIVE := Vector2(20.,122.) # Level below the other line, and back at the usual height.

class Station:
	const HEAD := 38.2 # Where its visitors step out,
	const MIDDLE := 15.65 # this far from the tracks.
	var id: int
	var at: Vector3 # Middle, on the pavement.
	var level: int
	var along: Vector3
	var hub: bool
	var lines: Array[int]

	func side() -> Vector3: return Vector3(-along.z,0.,along.x)
	func to(t: float,u: float,y := 0.) -> Vector3: return at+along*t+side()*u+UP*y
	func key() -> Vector3i: return Vector3i(floori(at.x/BAY),level,floori(at.z/BAY))
	func exits() -> Array: return [Vector2(1,1),Vector2(-1,1),Vector2(1,-1),Vector2(-1,-1)]


# At most STEP metres of track.
class Piece:
	var a: Vector3
	var b: Vector3
	var level: int
	var line: int
	var curved := false
	var ends := Vector2i.ZERO # 1 where the line begins or ends.


var fallen: Dictionary[Vector3i,bool] = {} # Decks lost since.
var stations: Array[Station] = []
var _origin: Vector2i
var _volume: V
var _plan: Plan
var _pieces: Dictionary[Vector2i,Array] = {} # By the bay of their middle.
var _near: Dictionary[Vector2i,Array] = {} # By every bay they touch.
var _stops: Dictionary[Vector3i,Station] = {}


static func window(origin: Vector2i) -> Rect2i: return Rect2i(origin,Vector2i.ONE*V.SIDE).grow(2)


func _init(volume: V) -> void:
	_volume = volume
	_origin = Vector2i((volume.x>>8)-(V.SIDE>>1),(volume.z>>8)-(V.SIDE>>1))
	_plan = Plan.shared(volume.data)
	var area := window(_origin)
	var all := _plan.lines(area.grow(1))
	if all.is_empty(): return
	for s in _plan.stops(area):
		var one := Station.new()
		var bay := Plan.Towns._step(_origin,s.at)
		one.id = s.id
		one.level = s.level
		one.at = Vector3(bay.x*BAY+BAY*.5,s.level,bay.y*BAY+BAY*.5)
		one.along = Vector3(1,0,0) if s.x else Vector3(0,0,1)
		one.hub = s.hub
		one.lines = s.lines
		stations.append(one)
		_stops[one.key()] = one
	var known := {}
	for l in all: _trace(l,all,known)


# Lines that share a tunnel are one there.
func _trace(l: Plan.Line,all: Array[Plan.Line],known: Dictionary) -> void:
	_plan.towns._lock.lock()
	var extent := _plan.extent(l)
	_plan.towns._lock.unlock()
	if extent.x<0: return
	var shift := (Vector2(Plan.Towns._step(_origin,Plan.Towns.around(l.bays[0])))+Vector2.ONE*.5)*BAY
	var shape := outline(l,extent)
	var line: PackedVector2Array = shape[0]
	var bends: Array = shape[1]
	var dives := {}
	for p in l.bays:
		if not Rect2i(_origin,Vector2i.ONE*V.SIDE).grow(3).has_point(_origin+Plan.Towns._step(_origin,Plan.Towns.around(p))): continue
		_plan.towns._lock.lock()
		var axis := _plan.dips(p,l.level,all)
		_plan.towns._lock.unlock()
		if axis>=0: dives[Vector2i(p-l.bays[0])] = axis
	var points := PackedVector2Array()
	var curved := []
	for i in line.size()-1:
		var a := line[i]
		var b := line[i+1]
		if a.distance_to(b)<.05: continue
		var axis := 0 if absf(b.x-a.x)>=absf(b.y-a.y)*.99 else 1
		var cuts := [0.]
		var places := []
		# The middle of the first bay stands on a multiple of STEP in the world.
		for n in range(ceili(minf(a[axis],b[axis])/STEP),floori(maxf(a[axis],b[axis])/STEP)+1): places.append(n*STEP)
		for at: Vector2i in dives:
			if dives[at]!=axis or absf((Vector2(at)*BAY-a)[1-axis])>1.: continue
			for t: float in [DIVE.x,DIVE.y]: for side: float in [-1.,1.]: places.append(at[axis]*BAY+side*t)
		for s: Station in stations:
			if s.level!=l.level: continue
			var c := Vector2(s.at.x,s.at.z)-shift
			if absf(s.along.x if axis==0 else s.along.z)<.5 or absf((c-a)[1-axis])>1.: continue
			for side: float in [-1.,1.]: places.append(c[axis]+side*BOX)
		for v: float in places:
			var u := (v-a[axis])/(b[axis]-a[axis])
			if u>0. and u<1. and minf(u,1.-u)*a.distance_to(b)>.4: cuts.append(u)
		cuts.sort()
		for u: float in cuts:
			points.append(a.lerp(b,u))
			curved.append(bends[i+1])
	points.append(line[-1])
	var limit := Rect2(0,0,V.SIDE*BAY,V.SIDE*BAY).grow(BAY)
	for i in points.size()-1:
		var piece := Piece.new()
		var a := points[i]+shift
		var b := points[i+1]+shift
		if not limit.has_point((a+b)*.5): continue
		piece.a = Vector3(a.x,l.level+_depth(points[i],points[i+1]-points[i],dives),a.y)
		piece.b = Vector3(b.x,l.level+_depth(points[i+1],points[i+1]-points[i],dives),b.y)
		piece.level = l.level
		piece.line = l.id
		piece.curved = curved[i]
		# Only the first and the last piece can close a tunnel.
		var name := [mini_of(piece.a,piece.b),maxi_of(piece.a,piece.b)]
		if known.has(name):
			# Goes on for one of them.
			var one: Piece = known[name]
			var turned := piece.a.distance_to(one.a)>1.
			if i>0: one.ends[int(turned)] = 0
			if i<points.size()-2: one.ends[int(not turned)] = 0
			continue
		piece.ends = Vector2i(int(i==0),int(i==points.size()-2))
		known[name] = piece
		var middle := (piece.a+piece.b)*.5
		_pieces.get_or_add(_bay(middle),[]).append(piece)
		var box := Rect2(a,Vector2.ZERO).expand(b).grow(HALF+3.)
		for k in range(floori(box.position.y/BAY),floori(box.end.y/BAY)+1):
			for j in range(floori(box.position.x/BAY),floori(box.end.x/BAY)+1): _near.get_or_add(Vector2i(j,k),[]).append(piece)


## The middle of a line with its curves, in metres from the middle of its first
## bay, and which of the points end a piece of a curve.
static func outline(l: Plan.Line,extent: Vector2i) -> Array:
	var from: Vector2 = Vector2(l.bays[extent.x]-l.bays[0])*BAY
	var to: Vector2 = Vector2(l.bays[extent.y]-l.bays[0])*BAY
	from -= Vector2(l.bays[extent.x+1]-l.bays[extent.x])*(BOX+7.)
	to += Vector2(l.bays[extent.y]-l.bays[extent.y-1])*(BOX+7.)
	# The outer stops stand on straight track, so only whole turns are cut off.
	var line := PackedVector2Array([from])
	var bends := [false]
	for arc: Array in Plan.arcs(l.turns):
		if _behind(l,arc[1],extent.x,true) or _behind(l,arc[1],extent.y,false): continue
		for s in 9:
			line.append(arc[0].lerp(arc[1],s/8.).lerp(arc[1].lerp(arc[2],s/8.),s/8.))
			bends.append(s>0)
	line.append(to)
	bends.append(false)
	return [line,bends]


# Whether a turn lies on the part of the line beyond its outermost stop.
static func _behind(l: Plan.Line,tip: Vector2,stop: int,before: bool) -> bool:
	var run := 0.
	var goal := -1.
	var at := Vector2(l.bays[stop]-l.bays[0])*BAY
	var mark := -1.
	for i in l.turns.size()-1:
		if l.turns[i].is_equal_approx(tip): goal = run
		var q := Geometry2D.get_closest_point_to_segment(at,l.turns[i],l.turns[i+1])
		if mark<0. and q.distance_to(at)<.5: mark = run+l.turns[i].distance_to(at)
		run += l.turns[i].distance_to(l.turns[i+1])
	return goal<mark if before else goal>mark


static func mini_of(a: Vector3,b: Vector3) -> Vector3i:
	var p := Vector3i((a*4.).round())
	var q := Vector3i((b*4.).round())
	return p if p<q else q
static func maxi_of(a: Vector3,b: Vector3) -> Vector3i:
	var p := Vector3i((a*4.).round())
	var q := Vector3i((b*4.).round())
	return q if p<q else p


static func _bay(p: Vector3) -> Vector2i: return Vector2i(floori(p.x/BAY),floori(p.z/BAY))


static func _depth(p: Vector2,d: Vector2,dives: Dictionary) -> float:
	var axis := 0 if absf(d.x)>absf(d.y) else 1
	for at: Vector2i in dives:
		var c := p-Vector2(at)*BAY
		if dives[at]!=axis or absf(c[1-axis])>1. or absf(c[axis])>=DIVE.y: continue
		return lerpf(LOW,BED,clampf((absf(c[axis])-DIVE.x)/(DIVE.y-DIVE.x),0.,1.))
	return BED


# --- Questions of others ----------------------------------------------------

func pieces(bay: Vector2i) -> Array: return _pieces.get(bay,[])
func bays() -> Array: return _pieces.keys()
func station(key: Vector3i) -> Station: return _stops.get(key)


func on_deck(bay: Vector2i) -> Array[Station]:
	var found: Array[Station] = []
	for y in _volume.cell_at(bay.x,bay.y).floors:
		var s: Station = _stops.get(Vector3i(bay.x,y,bay.y))
		if s: found.append(s)
	return found


static func _rect(s: Station,t: Vector2,u: Vector2,way: Vector2) -> Rect2:
	var a := s.to(t.x*way.x,u.x*way.y)
	var b := s.to(t.y*way.x,u.y*way.y)
	return Rect2(a.x,a.z,0.,0.).expand(Vector2(b.x,b.z))


## Stretches of tunnel within what is left of a deck, as pairs of points on the
## rails. They reach a little further, as they pass its outer walls.
func bores(key: Vector3i,slab: PackedVector2Array,after: bool) -> PackedVector3Array:
	var found := PackedVector3Array()
	for piece: Piece in pieces(Vector2i(key.x,key.z)):
		if piece.level!=key.y: continue
		var way := piece.b-piece.a
		var d := way.normalized()
		var count := maxi(1,ceili(way.length()/4.))
		var from := -1
		for n in count+1:
			var here := n<count and state(piece.a.lerp(piece.b,(n+.5)/count),key.y,way,slab,after)==TUNNEL
			if here and from<0: from = n
			elif not here and from>=0:
				found.append(piece.a.lerp(piece.b,from/float(count))-d*(0. if from==0 and piece.ends.x else 2.2))
				found.append(piece.a.lerp(piece.b,n/float(count))+d*(0. if n==count and piece.ends.y else 2.2))
				from = -1
	return found


## Openings in the skin of a deck, where stairs come up.
func holes(key: Vector3i) -> Array[Rect2]:
	var found: Array[Rect2] = []
	var s := station(key)
	if s: for way: Vector2 in s.exits(): found.append(_rect(s,Vector2(HOLE,TOP),SHAFT,way))
	return found


## Ground that the entrances need, with room to step out.
func huts(key: Vector3i) -> Array[Rect2]:
	var found: Array[Rect2] = []
	var s := station(key)
	if s: for way: Vector2 in s.exits(): found.append(_rect(s,Vector2(HUT.x-.4,HUT.y+3.),Vector2(SHAFT.x-.7,SHAFT.y+.7),way))
	return found


func _huts_in(area: Rect2,level: int) -> Array[Rect2]:
	var found: Array[Rect2] = []
	if _stops.is_empty(): return found
	for k in range(floori(area.position.y/BAY),floori(area.end.y/BAY)+1):
		for i in range(floori(area.position.x/BAY),floori(area.end.x/BAY)+1):
			for r in huts(Vector3i(i,level,k)): if r.intersects(area,true): found.append(r)
	return found


func on_stairs(area: Rect2,level: int) -> bool: return not _huts_in(area,level).is_empty()


func parts(area: Rect2,low: float,high: float,margin := 1.) -> Array[PackedVector2Array]:
	var found: Array[PackedVector2Array] = []
	if _stops.is_empty(): return found
	var seen := {}
	for s in stations:
		if s.level+4.<=low or s.level>=high or seen.has(s.level): continue
		seen[s.level] = true
		for r in _huts_in(area.grow(margin),s.level):
			var q := r.grow(margin)
			found.append(PackedVector2Array([q.position,Vector2(q.end.x,q.position.y),q.end,Vector2(q.position.x,q.end.y)]))
	return found


## Is a place at this height inside another tunnel or a station?
func inside(p: Vector3,own: Piece,margin := .2) -> bool:
	var bay := _bay(p)
	var s := station(Vector3i(bay.x,own.level if own else roundi(p.y),bay.y))
	if s and own:
		var d := p-s.at
		if absf(d.dot(s.along))<BOX and absf(d.dot(s.side()))<WIDE and d.y>BED-2.: return true
	for other: Piece in _near.get(bay,[]):
		if other==own or own and other.level!=own.level: continue
		var a := Vector2(other.a.x,other.a.z)
		var b := Vector2(other.b.x,other.b.z)
		var q := Geometry2D.get_closest_point_to_segment(Vector2(p.x,p.z),a,b)
		if q.distance_to(Vector2(p.x,p.z))>HALF-margin: continue
		# A corner of the outline is not in it.
		if (Vector2(p.x,p.z)-a).dot(b-a)<-.01 or (Vector2(p.x,p.z)-b).dot(b-a)>.01: continue
		if absf(lerpf(other.a.y,other.b.y,a.distance_to(q)/maxf(.01,a.distance_to(b)))-p.y)<3.: return true
	return false


enum { TUNNEL, OPEN, LOST }


## The same for a map, which does not know what is left of a deck.
func gone(p: Vector3,level: int,d: Vector3) -> bool:
	return not fallen.is_empty() and state(p,level,d,PackedVector2Array(),true)==LOST


## How much sky a track sees: 0 inside a deck, 1 on a bridge below another
## deck, 2 on one with nothing above.
func exposed(p: Vector3,level: int) -> int:
	var bay := _bay(p)
	var cell := _volume.surrounding_cell(bay.x,bay.y)
	if Geometry2D.is_point_in_polygon(Vector2(p.x,p.z)-Vector2(bay)*BAY,_volume.outline_at(Vector3i(bay.x,level,bay.y))): return 0
	for y in cell.floors: if y>level and not fallen.has(Vector3i(bay.x,y,bay.y)): return 1
	return 2


## What became of a place on a track. `slab` is what is left of the deck there.
func state(p: Vector3,level: int,d: Vector3,slab: PackedVector2Array,after: bool) -> int:
	var bay := _bay(p)
	if after and fallen.has(Vector3i(bay.x,level,bay.y)): return LOST
	if not slab.is_empty() and Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),slab): return TUNNEL
	if not after: return OPEN
	# A bridge falls with either of the decks that hold it.
	var step := Vector2i(roundi(d.x),roundi(d.z))
	if step.x and step.y or _plan.towns.whole(bay+_origin,level):
		for q: Vector2i in [bay+step,bay-step,bay+Vector2i(step.x,0),bay-Vector2i(step.x,0),bay+Vector2i(0,step.y),bay-Vector2i(0,step.y)]:
			var edge := (Vector2(q-bay)*BAY*.5+(Vector2(bay)+Vector2.ONE*.5)*BAY-Vector2(p.x,p.z)).dot(Vector2(q-bay))
			if fallen.has(Vector3i(q.x,level,q.y)) and edge<90.: return LOST
		return OPEN
	for side: int in [-1,1]:
		var q := bay
		for n in Plan.GAP+1:
			q += step*side
			if fallen.has(Vector3i(q.x,level,q.y)): return LOST
			if _plan.towns.whole(q+_origin,level): break
	return OPEN
