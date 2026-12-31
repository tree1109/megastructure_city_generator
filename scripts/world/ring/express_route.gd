extends "res://scripts/world/ring/express_service.gd"
## Timetable of the high-speed trains in the world. trunk_train.gd times every
## line on its own. This one follows the lines that take trains over from each
## other, some way to both sides of a place, so that a train goes on from one to
## the next and stays the same one. Building it plans many lines: on a thread,
## with a plan of its own. A later route around another place carries on the
## numbers of the stops and trains of the one before.
##
## Reckoned east, in two measures: metres of track, and the way of the timetable
## on which all trains run equally fast. On that a stop costs one interval, and
## a train keeps its number k: it leaves each place at k*EVERY and an offset.
const Plan := preload("res://scripts/world/ring/trunk_plan.gd")
const Net := Plan.Net
const Ring := Plan.Ring
const BRAKE := Trunk.BRAKE
const GAP := SPEED*EVERY
const TURN := 130. # Longest time where trains turn back. The next one needs the switch.
const REACH := 90000. # At least so many metres to both sides, and on to the next stop.
const FARTHEST := 700000.
const EDGE := 45000. # Closer to the end of a route the next one is due.


## The track so many metres from the start, by the way of the timetable.
class Ways:
	var u := PackedFloat64Array() # In between, the metres of track
	var x := PackedFloat64Array()
	var q := PackedFloat64Array() # to one of the way change evenly.

	func add(way: float,metres: float,slope: float) -> void:
		u.append(way)
		x.append(metres)
		q.append(slope)

	func _part(way: float) -> int: return clampi(u.bsearch(way)-1,0,u.size()-2)

	func place(way: float) -> float:
		var i := _part(way)
		var d := way-u[i]
		return x[i]+(q[i]+(q[i+1]-q[i])*d*.5/(u[i+1]-u[i]))*d

	func slope(way: float) -> float:
		var i := _part(way)
		return lerpf(q[i],q[i+1],clampf((way-u[i])/(u[i+1]-u[i]),0.,1.))


## Between two stops, both ways of reckoning. a and b are metres of track.
class Run extends Leg:
	var ways: Ways
	var ua: float
	var ub: float
	var index: int # Of the western stop, within the route.
	var leaves: float # Seconds after k intervals: from the first stop
	var until: float # and from the second.
	var turn := 0 # What the number gains when the train turns back there.

	func reach() -> float: return absf(ub-ua)
	func way_at(t: float) -> float: return ua+way*made(minf(t,run))
	func middle(t: float) -> float: return ways.place(way_at(t))
	func pace(t: float) -> float: return super(t)*ways.slope(way_at(t))


class Ride extends Train:
	var shed := false # Nobody gets in or out where trains turn back.
	func doors() -> float: return 0. if shed else super()


class Stop:
	var number: int
	var x: float # Metres of track,
	var u: float # and on the way of the timetable.
	var line: Plan.Line
	var s: float # Along that line.
	var shed := false
	var hall := -1 # Level of the street below, for one between two storeys.
	var name := ""


## A line as part of the route.
class Part:
	var line: Plan.Line
	var plain: Net.Line
	var east: bool # Does it lead there from its first point?
	var x := 0. # Its western end.
	var u := 0.
	var rank := 0 # Number of the first stop from there.
	var stops: Array[Stop] = []

	func way() -> float: return line.way[-1] # Of the timetable, over the whole line.
	func way_at(s: float) -> float: return u+(line.way_to(s) if east else way()-line.way_to(s))
	func at(s: float) -> float: return x+(s if east else line.length-s)
	func along(metres: float) -> float: return metres-x if east else line.length-(metres-x)
	# The point where trains leave it, to the east or to the west.
	func far(eastern: bool) -> int: return 1 if eastern==east else 0


var parts: Array[Part] = []
var halts: Array[Stop] = []
var ways := Ways.new()
var anchor: Vector2i # World metres of the origin of the track.
var east: Array[Run] = []
var west: Array[Run] = []
var ends := Vector2i.ZERO # Do trains turn back in the west and in the east?
var home := Vector4i.ZERO # Line it was built around.
var stopped := false # Set from outside to give up.


# --- The way ------------------------------------------------------------------

## Lays out what lies around a world place on some line. Give the route before
## this one, if there was any, to go on with its numbers.
func build(plan: Plan,start: Net.Line,x: int,z: int,before = null) -> bool:
	home = start.key
	anchor = Vector2i(x,z)
	var first := _part(plan,start)
	if not first: return false
	parts = [first]
	var spot := first.at(_closest(first.line,x,z))
	for eastern: bool in [true,false]:
		var done := 0.
		var seen := {}
		while not stopped:
			var last: Part = parts[-1] if eastern else parts[0]
			seen[last.plain.key] = true
			done = last.x+last.line.length-spot if eastern else spot-last.x
			if last.line.ends[last.far(eastern)]:
				if eastern: ends.y = 1
				else: ends.x = 1
				break
			if done>FARTHEST: break
			if done>=REACH and parts.any(func(p: Part) -> bool: return p.stops.any(func(s: Stop) -> bool: return (s.x-spot if eastern else spot-s.x)>=REACH)): break
			var next := _next(plan,last,eastern)
			if not next or seen.has(next.plain.key): break
			_join(last,next,eastern)
			if eastern: parts.append(next)
			else: parts.push_front(next)
	if stopped: return false
	_number(before)
	_draw()
	_smooth()
	_time()
	return true


func _part(plan: Plan,plain: Net.Line) -> Part:
	var line := plan.trunk(plain)
	if not line.alive: return null
	var part := Part.new()
	part.line = line
	part.plain = plain
	part.east = line.pace>0.
	part.u = minf(line.start,line.start+line.length*line.pace)
	var places := []
	for run in line.passes: if run.station>=0.: places.append([run.station,run.level])
	if line.halt>=0.: places.append([line.halt,-1])
	for one: Array in places:
		var stop := Stop.new()
		stop.line = line
		stop.s = one[0]
		stop.hall = one[1]
		part.stops.append(stop)
	for far in 2:
		if not line.ends[far]: continue
		var stop := Stop.new()
		stop.line = line
		stop.s = line.length-Plan.SHED if far else Plan.SHED
		stop.shed = true
		part.stops.append(stop)
	_place(part)
	part.stops.sort_custom(func(a: Stop,b: Stop) -> bool: return a.x<b.x)
	# A train does not call again shortly after a stop.
	for n in range(part.stops.size()-1,0,-1):
		if (part.stops[n].x-part.stops[n-1].x)*line.spread<Plan.NEAR: part.stops.remove_at(n if part.stops[n-1].shed or not part.stops[n].shed else n-1)
	return part


static func _place(part: Part) -> void:
	for stop in part.stops:
		stop.x = part.at(stop.s)
		stop.u = part.way_at(stop.s)


static func _closest(line: Plan.Line,x: int,z: int) -> float:
	var p := Vector2(Ring.along(x-line.x),z-line.z)
	var best := INF
	var found := 0
	for n in line.points.size():
		var d := Vector2(line.points[n].x,line.points[n].z).distance_squared_to(p)
		if d>=best: continue
		best = d
		found = n
	return found*line.step


# The line that takes over the trains at an end, see trunk_plan.gd.
func _next(plan: Plan,part: Part,eastern: bool) -> Part:
	var far := part.far(eastern)
	var own := plan._served(part.plain)
	for arm in plan.node(part.plain,far).arms:
		if arm.line.key==part.plain.key or not arm.line.kind&Net.RAIL: continue
		var other := plan._served(arm.line)
		if other.is_empty() or absf(wrapf(other[arm.far]-own[far],-Plan.INTERVAL*.5,Plan.INTERVAL*.5))>=1.: continue
		var next := _part(plan,arm.line)
		if next and next.far(not eastern)==arm.far: return next
	return null


static func _join(last: Part,next: Part,eastern: bool) -> void:
	var end := last.u+last.way()
	next.x = last.x+last.line.length if eastern else last.x-next.line.length
	# The way starts anew with each section of the network, by whole intervals.
	var gap := end-next.u if eastern else last.u-(next.u+next.way())
	next.u += roundf(gap/GAP)*GAP
	_place(next)


# Metres begin at the first point. Stops and trains keep the numbers they had.
func _number(before) -> void:
	var offset := parts[0].x
	var rank := 0
	for part in parts:
		part.x -= offset
		part.rank = rank
		rank += part.stops.size()
	var slip := 0.
	var gain := 0
	if before:
		for part in parts:
			var old: Array = before.parts.filter(func(p: Part) -> bool: return p.plain.key==part.plain.key)
			if old.is_empty(): continue
			slip = roundf((old[0].u-part.u)/GAP)*GAP
			gain = old[0].rank-part.rank
			break
	for part in parts:
		part.u += slip
		part.rank += gain
		_place(part)
		for n in part.stops.size():
			part.stops[n].number = part.rank+n
			halts.append(part.stops[n])


func _draw() -> void:
	var points := PackedVector3Array()
	for part in parts:
		var line := part.line
		var shift := Vector3(Ring.along(line.x-anchor.x),-line.drop(),line.z-anchor.y)
		var source := line.points.duplicate()
		if not part.east: source.reverse()
		# Where two lines meet they share a point.
		for n in range(0 if points.is_empty() else 1,source.size()): points.append(source[n]+shift)
	track = Track.new(points,Plan.STEP)


# Every line has speeds of its own, the same as the next one where they meet.
func _smooth() -> void:
	for part in parts:
		var line := part.line
		var count := line.way.size()
		for n in range(0 if part==parts[0] else 1,count):
			var k := n if part.east else count-1-n
			ways.add(part.u+(line.way[k] if part.east else part.way()-line.way[k]),part.at(minf(k*Plan.PATCH,line.length)),line.tempo[k])


# --- The times ----------------------------------------------------------------

# Seconds after k intervals when a train leaves a stop.
static func _leaves(stop: Stop,way: int) -> float:
	if way>0: return (stop.number+1)*EVERY+(stop.u-BRAKE)/SPEED
	return (.5-stop.number)*EVERY-(stop.u+BRAKE)/SPEED


func _time() -> void:
	dwell = Trunk.DWELL
	for n in halts.size()-1:
		for way: int in [1,-1]:
			var from := halts[n if way>0 else n+1]
			var to := halts[n+1 if way>0 else n]
			var run := Run.new()
			run.ways = ways
			run.way = way
			run.index = n
			run.from = from.number
			run.to = to.number
			run.a = from.x
			run.b = to.x
			run.ua = from.u
			run.ub = to.u
			run.turned = from.shed
			run.run = 2.*run.rise()+maxf(0.,run.reach()-PUSH*run.rise()*run.rise())/SPEED
			run.leaves = _leaves(from,way)
			run.until = _leaves(to,way)
			if to.shed: _turn(run,to)
			(east if way>0 else west).append(run)
	count = 8


# A train goes back as the first one that leaves it enough time. Rather than
# stand there for long it arrives late.
static func _turn(run: Run,to: Stop) -> void:
	var back := _leaves(to,-run.way)
	var there := run.leaves+run.run
	run.turn = ceili((there+LEAST-back)/EVERY)
	run.until = back+run.turn*EVERY
	var spare := run.until-there-TURN
	if spare<=0.: return
	run.run += spare
	run.top = PUSH*.5*(run.run-sqrt(run.run*run.run-4.*run.reach()/PUSH))


func _legs(way: int) -> Array[Run]: return east if way>0 else west


## Numbers of trains are even eastbound and odd westbound. One that has turned
## back meanwhile comes with its new number, and one that left the route not at all.
func train(n: int,ahead := 0.) -> Train:
	var time := now+ahead
	for i in 8:
		var way := -1 if n&1 else 1
		var k := (n-(n&1))/2
		var list := _legs(way)
		var t := time-k*EVERY
		var turned := false
		for run in list:
			if t<run.leaves or t>=run.until: continue
			var found := Ride.new()
			found.n = n
			found.leg = run
			found.next = after(run)
			found.t = t-run.leaves
			found.dwell = run.until-run.leaves-run.run
			found.shed = _stop(run.to).shed
			if not found.next and found.stood()>=0.: return null
			return found
		for run in list:
			if not _stop(run.to).shed or t<run.until: continue
			n = 2*(k+run.turn)+(1 if way>0 else 0)
			turned = true
		if not turned: return null
	return null


## Trains within so many metres of a place on the track.
func near(place: float,reach: float) -> PackedInt32Array:
	var found := PackedInt32Array()
	for way: int in [1,-1]:
		for run in _legs(way):
			if maxf(run.a,run.b)<place-reach or minf(run.a,run.b)>place+reach: continue
			for k in range(floori((now-run.until)/EVERY)+1,floori((now-run.leaves)/EVERY)+1):
				var s := run.middle(now-k*EVERY-run.leaves)
				if absf(s-place)<=reach: found.append(2*k+(0 if way>0 else 1))
	return found


func _stop(number: int) -> Stop: return halts[number-halts[0].number]


## The stop of that number, or null outside of this route.
func stop(number: int) -> Stop:
	return _stop(number) if number>=halts[0].number and number<=halts[-1].number else null


func title(number: int) -> String:
	var one := stop(number)
	if not one: return ""
	return "車庫" if one.shed else (one.name if one.name!="" else "高鐵")+"站"


func after(leg: Leg) -> Leg:
	var run := leg as Run
	var to := _stop(run.to)
	var list := _legs(-run.way if to.shed else run.way)
	var n := run.index+(0 if to.shed else run.way)
	return list[n] if n>=0 and n<list.size() else null


## Last station of the way of a train. Where the route goes on beyond what is
## known, the next one.
func bound(leg: Leg) -> int:
	var last := halts[-1] if leg.way>0 else halts[0]
	if last.shed and stop(last.number-leg.way): return last.number-leg.way
	return leg.to


func turns(leg: Leg) -> bool: return _stop(leg.to).shed


func turns_at(number: int) -> bool: return stop(number)!=null and _stop(number).shed


func toward(leg: Leg) -> String:
	var last := halts[-1] if leg.way>0 else halts[0]
	return super(leg) if last.shed else ("東行列車" if leg.way>0 else "西行列車")


func arrivals(number: int,side: int) -> Array:
	var found := []
	for run in _legs(side):
		if run.to!=number or _stop(number).shed: continue
		var k := floori((now-run.until)/EVERY)+1
		for more in 3: found.append([(k+more)*EVERY+run.leaves+run.run-now,run,2*(k+more)+(0 if side>0 else 1)])
	return found


## How far a place on the track is from where the route ends unfinished.
func room(place: float) -> float:
	return minf(INF if ends.x else place-halts[0].x,INF if ends.y else halts[-1].x-place)
