extends RefCounted
## Timetable of high-speed trains that carry people. They keep to the speed,
## the interval and the right-hand running of trunk_train.gd, call at every
## stop and turn back at both ends. Places follow from the clock alone, so a
## train is the same one for as long as somebody rides on it.
const Trunk := preload("res://scripts/world/view/trunk_train.gd")
const UP := Vector3.UP
const CARS := Trunk.CARS
const CAR := Trunk.CAR
const SPEED := Trunk.SPEED
const PUSH := Trunk.PUSH
const EVERY := Trunk.EVERY
const LANE := Trunk.LANE
const BOGIE := 8.6 # From the middle of a car.
const HALF := CARS*CAR*.5 # Of a train.
const LEAST := 70. # Shortest time at a platform,
const MOST := 170. # and the longest that keeps the track free for the next train.
const SWITCH := Vector2(196.,396.) # Metres beyond a last stop where trains change track.
# Seconds after the stop, and before the start.
const OPENS := Vector2(1.2,3.4)
const CLOSES := Vector2(6.4,4.)
const BELL := 10.


## A smooth way through the surveyed points of a line, which are 32 m apart.
class Track:
	var points: PackedVector3Array
	var step: float
	var length: float
	var _seen := 0
	var _far := Vector3.INF # Looked for from here last time, without success,
	var _away := 0. # with nothing closer than this.

	func _init(source: PackedVector3Array,apart: float) -> void:
		points = source
		step = apart
		length = (source.size()-1)*apart

	## Place `side` metres to the right, as seen from `origin`. Far from the
	## middle of the world that keeps the millimetres.
	func at(s: float,side := 0.,origin := Vector3.ZERO) -> Vector3:
		var last := points.size()-1
		var u := clampf(s/step,0.,last-.0001)
		var n := int(u)
		u -= n
		var b := points[n]-origin
		var c := points[n+1]-origin
		var a := points[n-1]-origin if n>0 else b*2.-c
		var d := points[n+2]-origin if n+2<=last else c*2.-b
		var p := b+((c-a)*.5+((a*2.-b*5.+c*4.-d)*.5+(b*3.-a-c*3.+d)*.5*u)*u)*u
		if side==0.: return p
		var way := (c-a).lerp(d-b,u)
		return p+Vector3(-way.z,0.,way.x).normalized()*side

	func along(s: float) -> Vector3: return (at(s+4.)-at(s-4.)).normalized()

	## Metres along, metres to the right and height above the rails of a point.
	func find(p: Vector3) -> Vector3:
		var best := _best(p,maxi(0,_seen-4),mini(points.size()-1,_seen+4))
		if Vector2(points[best].x-p.x,points[best].z-p.z).length()>step*2. and p.distance_to(_far)>_away*.4:
			best = _best(p,0,points.size()-1,8)
			best = _best(p,maxi(0,best-8),mini(points.size()-1,best+8))
			_far = p
			_away = maxf(0.,points[best].distance_to(p)-step*2.)
		_seen = best
		var s := best*step
		for i in 2: s += (p-at(s)).dot(along(s))
		s = clampf(s,0.,length)
		var way := along(s)
		var from := p-at(s)
		return Vector3(s,from.dot(Vector3(-way.z,0.,way.x).normalized()),from.y)

	func _best(p: Vector3,from: int,to: int,stride := 1) -> int:
		var found := from
		var near := INF
		for n in range(from,to+1,stride):
			var d := points[n].distance_squared_to(p)
			if d>=near: continue
			near = d
			found = n
		return found


## One way between two stops, with the time at the second one after it.
class Leg:
	var from: int
	var to: int
	var a: float
	var b: float
	var way: int # +1 along the line, or -1.
	var turned := false # The train has just turned back.
	var begins: float # On the clock of a round trip.
	var run: float
	var top := SPEED

	func middle(t: float) -> float: return a+way*made(minf(t,run))

	func reach() -> float: return absf(b-a)

	# Seconds of speeding up, the same as of braking.
	func rise() -> float: return minf(top/PUSH,sqrt(reach()/PUSH))

	func made(t: float) -> float:
		var up := rise()
		if t<=0.: return 0.
		if t<up: return .5*PUSH*t*t
		if t>run-up: return reach()-.5*PUSH*(run-t)*(run-t)
		return .5*PUSH*up*up+PUSH*up*(t-up)

	func pace(t: float) -> float:
		return clampf(minf(minf(t,run-t),rise())*PUSH,0.,SPEED)

	## Metres right of the line at which a car runs here.
	func lane(s: float) -> float:
		if not turned: return way*LANE
		return way*LANE*(2.*smoothstep(SWITCH.x,SWITCH.y,absf(s-a))-1.)


## State of one train. Its cars are counted along the line, whichever way it goes.
class Train:
	var n: int
	var leg: Leg
	var next: Leg
	var t: float # Seconds since it left.
	var dwell: float

	func middle() -> float: return leg.middle(t)
	func pace() -> float: return leg.pace(t)
	## Seconds since it came to rest. Before that, those still to go below zero.
	func stood() -> float: return t-leg.run
	## Seconds until it leaves the platform.
	func left() -> float: return leg.run+dwell-t
	## +1 or -1: the way it goes, at a platform the one it will go.
	func way() -> int: return next.way if stood()>=0. else leg.way
	## Right or left platform, as seen along the line.
	func side() -> int: return leg.way
	func place(car: int) -> float: return middle()+(car-(CARS-1)*.5)*CAR
	## How far the doors at the platform are open.
	func doors() -> float: return smoothstep(OPENS.x,OPENS.y,stood())*smoothstep(CLOSES.y,CLOSES.x,left())


var track: Track
var stops: PackedFloat32Array
var legs: Array[Leg] = []
var names := PackedStringArray()
var round_trip := 0.
var dwell := 0.
var count := 0
var now := 0.


func _init(way: Track = null,at := PackedFloat32Array(),called := PackedStringArray()) -> void:
	if not way: return
	track = way
	stops = at
	names = called
	var last := at.size()-1
	var running := 0.
	for k in last*2:
		var leg := Leg.new()
		leg.way = 1 if k<last else -1
		leg.from = k if k<last else last*2-k
		leg.to = leg.from+leg.way
		leg.a = at[leg.from]
		leg.b = at[leg.to]
		leg.turned = leg.from==(0 if leg.way>0 else last)
		leg.run = 2.*leg.rise()+maxf(0.,leg.reach()-PUSH*leg.rise()*leg.rise())/SPEED
		legs.append(leg)
		running += leg.run
	# Trains share the whole round evenly, and so do the stops the spare time.
	count = ceili((running+legs.size()*LEAST)/EVERY)
	round_trip = count*EVERY
	dwell = (round_trip-running)/legs.size()
	if dwell>MOST:
		# Rather than stand for so long they run slower.
		for leg in legs:
			leg.run += dwell-MOST
			leg.top = PUSH*.5*(leg.run-sqrt(leg.run*leg.run-4.*leg.reach()/PUSH))
		dwell = MOST
	var t := 0.
	for leg in legs:
		leg.begins = t
		t += leg.run+dwell


func train(n: int,ahead := 0.) -> Train:
	var found := Train.new()
	var t := fposmod(now+ahead+n*EVERY,round_trip)
	var k := legs.size()-1
	while legs[k].begins>t: k -= 1
	found.n = n
	found.leg = legs[k]
	found.next = legs[(k+1)%legs.size()]
	found.t = t-found.leg.begins
	found.dwell = dwell
	return found


func trains() -> Array[Train]:
	var found: Array[Train] = []
	for n in count: found.append(train(n))
	return found


## Where the middle of a car is. Its -Z looks along the line.
func frame(one: Train,car: int,origin := Vector3.ZERO) -> Transform3D:
	var s := one.place(car)
	var a := track.at(s-BOGIE,one.leg.lane(s-BOGIE),origin)
	var b := track.at(s+BOGIE,one.leg.lane(s+BOGIE),origin)
	return Transform3D(Basis.looking_at(b-a,UP),(a+b)*.5)


## Trains that will stand at one platform, as [seconds until then, leg that
## brings them, number], soonest first. One that stands there has 0 or less.
func arrivals(stop: int,side: int) -> Array:
	var found := []
	for n in count:
		var t := fposmod(now+n*EVERY,round_trip)
		for leg in legs:
			if leg.to!=stop or leg.way!=side: continue
			var wait := leg.begins+leg.run-t
			if wait<-dwell: wait += round_trip
			found.append([wait,leg,n])
	found.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0])
	return found


## Leg by which a train goes on after another one.
func after(leg: Leg) -> Leg: return legs[(legs.find(leg)+1)%legs.size()]


## Last stop of the way that a leg belongs to.
func bound(leg: Leg) -> int: return stops.size()-1 if leg.way>0 else 0


## Whether a leg ends where trains only turn back, away from any platform.
func turns(_leg: Leg) -> bool: return false


func turns_at(_stop: int) -> bool: return false


func title(stop: int) -> String: return names[stop] if stop>=0 and stop<names.size() else ""


## Where the trains of a leg go, in words.
func toward(leg: Leg) -> String: return "往 "+title(bound(leg))


## Numbers of the trains near a place on the track.
func near(_place: float,_reach: float) -> PackedInt32Array: return PackedInt32Array(range(count))


## Sets the clock so that the next train reaches a platform in so many seconds.
func expect(stop: int,side: int,seconds: float) -> void:
	for one: Array in arrivals(stop,side):
		if one[0]<seconds: continue
		now += one[0]-seconds
		return
