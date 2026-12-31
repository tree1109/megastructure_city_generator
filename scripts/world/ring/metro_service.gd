extends RefCounted
## Timetable of the underground. A hop is the track between two neighbouring
## stations. Every hop takes a whole number of intervals including the stop at
## its end, so each one can be timed on its own: whatever became of the tracks
## further on, trains of adjoining hops still meet. Where the track is broken or
## ends, trains turn back. Places follow from the clock alone. World bays, and
## metres from the middle of the first bay of a hop.
const Metro := preload("res://scripts/world/ring/metro.gd")
const Plan := Metro.Plan
const Towns := Plan.Towns
const BAY := Plan.BAY
const EVERY := 120. # Seconds between two trains of one hop and direction.
const DWELL := 20.
const PUSH := 1. # Metres a second gained each second.
const FASTEST := 23.
const SLOTS := 2 # Hops that share a track take turns within the interval.
const OPENS := Vector2(.8,2.4) # Doors, in seconds since the train came to rest.
const CLOSES := Vector2(16.4,18.)
const SWITCH := Vector2(67.,107.) # A train that turned back changes track here.
const CARS := 3
const CAR := 18.2 # From the middle of one car to the next.
const HALF := 27.2 # Length of half a train.
const BOGIE := 6.2
const SKY: Array[float] = [0.,.16,1.] # Daylight in a tunnel, below another deck and out in the open.
const TAIL := 72. # Straight track known beyond either end of a hop.
enum { UNKNOWN, OPEN, LOST }

class Hop:
	var id: int
	var level: int
	var ends: Array[Vector2i] = [] # Bays of both stations,
	var names: Array[int] = [] # their ids
	var sides: Array[int] = [] # and on which side of each the hop leaves, 1 or -1.
	var bays: Array[Vector2i] = []
	var path := PackedVector3Array()
	var reach := PackedFloat32Array()
	var length: float
	var slot := -1 # None where too many hops would share a track.
	var state := UNKNOWN
	var air := PackedByteArray() # How much sky there is every fourth metre between the stations.
	var intervals := 1
	var speed: float

	func run() -> float: return intervals*EVERY-DWELL

	func schedule() -> void:
		while true:
			var t := run()
			var root := PUSH*PUSH*t*t-4.*PUSH*length
			if root>=0.:
				speed = (PUSH*t-sqrt(root))*.5
				if speed<=FASTEST: return
			intervals += 1

	## Metres made this many seconds after departure.
	func way(age: float) -> float:
		var t := clampf(age,0.,run())
		var up := speed/PUSH
		if t<up: return .5*PUSH*t*t
		if t>run()-up: return length-.5*PUSH*(run()-t)*(run()-t)
		return speed*(t-up*.5)

	func pace(age: float) -> float:
		if age<=0. or age>=run(): return 0.
		return minf(speed,PUSH*minf(age,run()-age))

	func sky(s: float) -> float:
		var i := floori((s-Metro.BOX)/4.)
		return SKY[air[i]] if i>=0 and i<air.size() else 0.

	func at(s: float) -> Vector3:
		s = clampf(s,-TAIL,length+TAIL)
		var i := clampi(reach.bsearch(s)-1,0,path.size()-2)
		return path[i].lerp(path[i+1],(s-reach[i])/(reach[i+1]-reach[i]))


## One train under way, or standing at the station it has reached.
class Train:
	var hop: Hop
	var way: int # 1 towards the second station, -1 to the first.
	var number: int # Its departure, counted from the start of the clock.
	var age: float
	var turned: bool # Leaves from the track it came in on.

	func key() -> Array: return [hop.id,way,number]
	func made() -> float: return hop.way(age)
	func pace() -> float: return hop.pace(age)
	func stood() -> float: return age-hop.run() # Negative while it runs.
	func goal() -> int: return 1 if way>0 else 0

	## On the track, this many metres ahead of the middle of the train.
	func place(ahead: float,aside := 0.) -> Vector3:
		var s := made()+ahead
		var along := s if way>0 else hop.length-s
		var p := hop.at(along)
		var d := (hop.at(along+way*.5)-hop.at(along-way*.5)).normalized()
		var right := Vector3(-d.z,0.,d.x).normalized()
		return p+right*(track(s)+aside)

	## Daylight that falls on a car, from 0 to 1.
	func sky(n: int) -> float:
		var middle := made()+((CARS-1)*.5-n)*CAR
		var sum := 0.
		for t: float in [-8.,-4.,0.,4.,8.]: sum += hop.sky(middle+t if way>0 else hop.length-middle-t)
		return sum*.2

	func track(s: float) -> float:
		return Metro.TRACK*(lerpf(-1.,1.,smoothstep(SWITCH.x,SWITCH.y,s)) if turned else 1.)

	## Middle of a car between its bogies, at the height of the rails.
	func car(n: int) -> Transform3D:
		var ahead := ((CARS-1)*.5-n)*CAR
		var a := place(ahead+BOGIE)
		var b := place(ahead-BOGIE)
		return Transform3D(Basis.looking_at(a-b,Vector3.UP),(a+b)*.5)


## How far the doors are open, 0 to 1, by the seconds since the train stopped.
static func doors(stood: float) -> float:
	return clampf(minf((stood-OPENS.x)/(OPENS.y-OPENS.x),(CLOSES.y-stood)/(CLOSES.y-CLOSES.x)),0.,1.)


var hops: Dictionary[int,Hop] = {}
var at_station: Dictionary[int,Array] = {}
var now := 0.
var _plan: Plan
# Only the job below touches these.
var _made := {} # Hops of a line, by its id.
var _known := {}
var _slots := {}


func _init(plan: Plan) -> void: _plan = plan


# --- Survey, on any one thread at a time ------------------------------------

## Hops that touch an area of world bays. Hand them to adopt() afterwards.
func survey(area: Rect2i) -> Array:
	var found := {}
	for l in _plan.lines(area):
		for hop: Hop in _hops(l): if _touches(hop,area): found[hop.id] = hop
	for id: int in found: found[id].slot = _slot(found[id])
	return found.values()


static func _touches(hop: Hop,area: Rect2i) -> bool:
	return hop.bays.any(func(p: Vector2i) -> bool: return area.has_point(area.position+Towns._step(area.position,p)))


func _hops(l: Plan.Line) -> Array:
	if _made.has(l.id): return _made[l.id]
	var list := []
	_made[l.id] = list
	_plan.towns._lock.lock()
	var extent := _plan.extent(l)
	_plan.towns._lock.unlock()
	if extent.x<0: return list
	var calls := {}
	for s in _plan.stops(l.box().grow(1)): if s.level==l.level: calls[s.at] = s
	var line: PackedVector3Array
	var last := -1
	for i in range(extent.x,extent.y+1):
		var s: Plan.Stop = calls.get(Towns.around(l.bays[i]))
		if not s or s.x!=(l.bays[maxi(1,i)].x!=l.bays[maxi(1,i)-1].x): continue
		if last>=0:
			if line.is_empty(): line = _course(l,extent)
			var hop := _between(l,line,calls[Towns.around(l.bays[last])],last,s,i)
			if hop: list.append(_known.get_or_add(hop.id,hop))
		last = i
	return list


# The middle of the tracks of a whole line, with its passages below others.
func _course(l: Plan.Line,extent: Vector2i) -> PackedVector3Array:
	var all := _plan.lines(l.box().grow(2))
	var dives := {}
	_plan.towns._lock.lock()
	for p in l.bays:
		var axis := _plan.dips(p,l.level,all)
		if axis>=0: dives[p-l.bays[0]] = axis
	_plan.towns._lock.unlock()
	var line: PackedVector2Array = Metro.outline(l,extent)[0]
	var points := PackedVector3Array()
	for i in line.size()-1:
		var a := line[i]
		var b := line[i+1]
		if a.distance_to(b)<.05: continue
		var axis := 0 if absf(b.x-a.x)>=absf(b.y-a.y)*.99 else 1
		var cuts := [0.]
		for at: Vector2i in dives:
			if dives[at]!=axis or absf((Vector2(at)*BAY-a)[1-axis])>1.: continue
			for t: float in [-Metro.DIVE.y,-Metro.DIVE.x,Metro.DIVE.x,Metro.DIVE.y]:
				var u := (at[axis]*BAY+t-a[axis])/(b[axis]-a[axis])
				if u>.0001 and u<.9999: cuts.append(u)
		cuts.sort()
		for u: float in cuts:
			var p := a.lerp(b,u)
			points.append(Vector3(p.x,Metro._depth(p,b-a,dives),p.y))
	points.append(Vector3(line[-1].x,Metro.BED,line[-1].y))
	return points


func _between(l: Plan.Line,line: PackedVector3Array,from: Plan.Stop,i: int,to: Plan.Stop,j: int) -> Hop:
	var a := Vector2(l.bays[i]-l.bays[0])*BAY
	var b := Vector2(l.bays[j]-l.bays[0])*BAY
	var middle := PackedVector3Array()
	var begun := false
	for n in line.size()-1:
		var p := Vector2(line[n].x,line[n].z)
		var q := Vector2(line[n+1].x,line[n+1].z)
		if not begun:
			if Geometry2D.get_closest_point_to_segment(a,p,q).distance_to(a)>.5: continue
			begun = true
		elif middle.is_empty() or middle[-1].distance_to(line[n])>.05: middle.append(line[n])
		if Geometry2D.get_closest_point_to_segment(b,p,q).distance_to(b)<.5: break
	if not begun: return null
	var hop := Hop.new()
	hop.level = l.level
	var out := l.bays[i+1]-l.bays[i]
	var back := l.bays[j-1]-l.bays[j]
	var first := Vector3(a.x,Metro.BED,a.y)
	var last := Vector3(b.x,Metro.BED,b.y)
	middle.insert(0,first)
	middle.append(last)
	# Close to a station the track is straight and level.
	middle.insert(0,first-Vector3(out.x,0.,out.y)*TAIL)
	middle.append(last-Vector3(back.x,0.,back.y)*TAIL)
	hop.ends = [from.at,to.at]
	hop.names = [from.id,to.id]
	hop.sides = [out.x+out.y,back.x+back.y]
	for n in range(i,j+1): hop.bays.append(Towns.around(l.bays[n]))
	# The same from either end.
	if to.id<from.id:
		for list: Array in [hop.ends,hop.names,hop.sides,hop.bays]: list.reverse()
		middle.reverse()
	var shift := middle[1]*Vector3(1.,0.,1.)
	var run := 0.
	for n in middle.size():
		var p := middle[n]-shift
		if n: run += hop.path[-1].distance_to(p)
		if n and run-hop.reach[-1]<.001: continue
		hop.path.append(p)
		hop.reach.append(run)
	for n in hop.reach.size(): hop.reach[n] -= TAIL
	hop.length = run-TAIL*2.
	hop.id = hash([hop.level,hop.bays])
	hop.schedule()
	return hop


# Turns are dealt out in the order of the ids, so every window finds the same.
func _slot(hop: Hop) -> int:
	if _slots.has(hop.id): return _slots[hop.id]
	var box := Rect2i(hop.bays[0],Vector2i.ONE)
	for p in hop.bays: box = box.merge(Rect2i(hop.bays[0]+Towns._step(hop.bays[0],p),Vector2i.ONE))
	var taken := {}
	var steps := _steps(hop)
	for l in _plan.lines(box):
		for other: Hop in _hops(l):
			if other.id>=hop.id or other.level!=hop.level: continue
			if _steps(other).keys().any(func(k) -> bool: return steps.has(k)): taken[_slot(other)] = true
	_slots[hop.id] = -1
	for n in SLOTS:
		if taken.has(n): continue
		_slots[hop.id] = n
		break
	return _slots[hop.id]


# Two hops with a pair of neighbouring bays in common share a track there.
static func _steps(hop: Hop) -> Dictionary:
	var found := {}
	for n in hop.bays.size()-1:
		var p := hop.bays[n]
		var q := hop.bays[n+1]
		found[[p,q] if p<q else [q,p]] = true
	return found


## Whether trains can pass, by the plans at hand: `near` finds the metro.gd of
## a world bay and its place there, or nothing.
func judge(hop: Hop,near: Callable) -> int:
	var origin := hop.bays[0]
	_plan.towns._lock.lock()
	var state := _judge(hop,origin,near)
	_plan.towns._lock.unlock()
	return state


func _judge(hop: Hop,origin: Vector2i,near: Callable) -> int:
	var whole := OPEN
	for n in 2:
		var spot: Array = near.call(hop.ends[n])
		if spot.is_empty(): whole = UNKNOWN
		elif spot[0].fallen.has(Vector3i(spot[1].x,hop.level,spot[1].y)): return LOST
	var air := PackedByteArray()
	var s := Metro.BOX
	while s<hop.length-Metro.BOX:
		var p := hop.at(s)
		var d := hop.at(s+1.)-hop.at(s-1.)
		var bay := Vector2i(floori(p.x/BAY+.5),floori(p.z/BAY+.5))
		s += 4.
		var spot: Array = near.call(Towns.around(origin+bay))
		if spot.is_empty():
			whole = UNKNOWN
			continue
		var there := p-Vector3(bay.x,0.,bay.y)*BAY+Vector3(spot[1].x+.5,0.,spot[1].y+.5)*BAY
		if spot[0].gone(there,hop.level,d): return LOST
		air.append(spot[0].exposed(there,hop.level))
	if whole==OPEN: hop.air = air
	return whole


# --- Service ----------------------------------------------------------------

func adopt(list: Array) -> void:
	for hop: Hop in list:
		if hops.has(hop.id): continue
		hops[hop.id] = hop
		for n in 2: at_station.get_or_add(hop.names[n],[]).append(hop)


## The hop that a train goes on with after this one, or null if it turns back.
func onward(hop: Hop,way: int) -> Hop:
	var n := 1 if way>0 else 0
	for other: Hop in at_station.get(hop.names[n],[]):
		if other==hop or other.slot!=hop.slot or other.state!=OPEN: continue
		var m := other.names.find(hop.names[n])
		if other.sides[m]!=hop.sides[n]: return other
	return null


## Whether it is known where a train goes from there.
func settled(hop: Hop,way: int) -> bool:
	var n := 1 if way>0 else 0
	return not at_station.get(hop.names[n],[]).any(func(other: Hop) -> bool: return other.state==UNKNOWN and other.slot==hop.slot)


static func _away(hop: Hop,station: int) -> int: return 1 if hop.names[0]==station else -1


func _train(hop: Hop,way: int,number: int) -> Train:
	var t := Train.new()
	t.hop = hop
	t.way = way
	t.number = number
	t.age = now-number*EVERY-hop.slot*EVERY/SLOTS
	t.turned = onward(hop,-way)==null
	return t


func trains(hop: Hop) -> Array[Train]:
	var found: Array[Train] = []
	if hop.state!=OPEN or hop.slot<0: return found
	var last := floori(now/EVERY-hop.slot/float(SLOTS))
	for way: int in [1,-1]: for n in hop.intervals: found.append(_train(hop,way,last-n))
	return found


## What a train does next, once it has stood its time.
func after(t: Train) -> Train:
	var hop := onward(t.hop,t.way)
	var number := t.number+t.hop.intervals
	return _train(hop,_away(hop,t.hop.names[t.goal()]),number) if hop else _train(t.hop,-t.way,number)


## The same train now that the clock has moved on.
func follow(t: Train) -> Train:
	var next := _train(t.hop,t.way,t.number)
	while next.age>=next.hop.intervals*EVERY: next = after(next)
	return next


## Trains that will stop at a platform, soonest first: [seconds, train]. The
## platform is named by the way its trains go through the station, 1 or -1.
func arrivals(station: int,way: int) -> Array:
	var found := []
	for hop: Hop in at_station.get(station,[]):
		if hop.state!=OPEN or hop.slot<0 or hop.sides[hop.names.find(station)]!=-way: continue
		var last := floori(now/EVERY-hop.slot/float(SLOTS))
		for n in hop.intervals:
			var t := _train(hop,-_away(hop,station),last-n)
			found.append([maxf(0.,-t.stood()),t])
		found.append([hop.run()-_train(hop,-_away(hop,station),last+1).age,_train(hop,-_away(hop,station),last+1)])
	found.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0])
	return found


## Bays of the next stop and of the last one that is known, on from the station
## a train is bound for.
func bound(t: Train) -> Array[Vector2i]:
	var hop := onward(t.hop,t.way)
	var way := _away(hop,t.hop.names[t.goal()]) if hop else -t.way
	if not hop: hop = t.hop
	var first := hop.ends[1 if way>0 else 0]
	var last := first
	for n in 40:
		var next := onward(hop,way)
		if not next: break
		way = _away(next,hop.names[1 if way>0 else 0])
		hop = next
		last = hop.ends[1 if way>0 else 0]
		if last==first: break
	return [first,last]
