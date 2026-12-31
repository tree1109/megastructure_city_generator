extends "res://scripts/world/ring/guideway.gd"
## The great freight line as the ground trains run on, metre by metre. It is
## put together from strips, one per line of the network, so that a train can
## go on through a meeting point. Distances may start below zero, as strips are
## added at both ends. Places are in the scene, whose origin moves with the
## traveller. Frames climb with the line and lean into its curves.
const Plan := preload("res://scripts/world/ring/freight_plan.gd")
const FULL := 222.2 # 800 km/h, with both converters. One is enough for 600.
const NEED := 790. # Megawatts for that.
const APART := 25000. # Metres between two stops, about.
const AWAY := 768. # Middle of the platform of a hub, from the meeting point.
const REACH := 672. # Half of what has to be straight at a stop.
const ROAM := 6000. # A stop may move this far to find such a place.
const EVEN := .05 # Metres that a straight may be out of line.
const PULL := 1.2 # Of a train, and its brake, m/s2.
const LAUNCH := 1.1 # Pull and brake that the speeds along the way allow for.
const SETTLED := 3. # Sideways pull in a curve, m/s2. Leaning takes two thirds of it.
const LIFTED := 1.2 # The same where the grade changes.
const TILT := .21
const EASE := 400. # Metres to the end of a line over which it stands up. The next one often leans the other way.


class Stop:
	var s: float
	var hub := false
	var title := ""
	var lent := false # Another line that leaves on the same track has built the platform.
	var across := false # One that comes in on it has its own on the other side.


# What is worked out once about a line, on a thread.
class Strip:
	var plain: Plan.Net.Line
	var line: Plan.Line
	var key: Vector4i
	var leans := PackedFloat32Array()
	var paces := PackedFloat32Array() # The most speed at every point.
	var stops: Array[Stop] = []
	var shared := Vector2.ZERO # Metres from either end drawn by another line.
	var ahead := [null,null] # The line that goes on at the first and the last point.


class Part:
	var strip: Strip
	var from := 0.
	var base := Vector3.ZERO


var parts: Array[Part] = []
var first := 0. # The ends of what is laid.
var last := 0.


func _init(strip: Strip) -> void:
	super([[STEP,0.]])
	var part := Part.new()
	part.strip = strip
	parts.append(part)
	last = strip.line.length
	length = last


## Puts the first strip where the scene is. `x` and `z` are the world metres at
## its origin.
func lay(x: int,z: int) -> void:
	for part in parts: part.base = Vector3(Plan.Ring.along(part.strip.line.x-x),0.,part.strip.line.z-z)


func shift(delta: Vector3) -> void: for part in parts: part.base += delta


## The end of the way a train going `way` comes to: what goes on there, or null.
func beyond(way: int) -> Plan.Net.Line: return parts[-1].strip.ahead[1] if way>0 else parts[0].strip.ahead[0]


func extend(way: int,strip: Strip) -> void:
	var end := parts[-1] if way>0 else parts[0]
	var part := Part.new()
	part.strip = strip
	part.base = end.base+Vector3(Plan.Ring.along(strip.line.x-end.strip.line.x),0.,strip.line.z-end.strip.line.z)
	if way>0:
		part.from = last
		last += strip.line.length
		parts.append(part)
	else:
		first -= strip.line.length
		part.from = first
		parts.push_front(part)


## Forgets what lies behind a train that goes `way`.
func trim(s: float,way: int) -> void:
	while way>0 and parts.size()>1 and s>parts[1].from+AWAY*4.:
		parts.pop_front()
		first = parts[0].from
	while way<0 and parts.size()>1 and s<parts[-1].from-AWAY*4.:
		last = parts[-1].from
		parts.pop_back()


## All stops in order: [metres, stop].
func stops() -> Array:
	var found := []
	for part in parts:
		for stop in part.strip.stops:
			var s := part.from+stop.s
			# Lines that share a track out of a meeting point also share its stop.
			if found.is_empty() or absf(s-found[-1][0])>10.: found.append([s,stop])
	found.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0])
	return found


func part_at(s: float) -> Part:
	for n in range(parts.size()-1,0,-1): if s>=parts[n].from: return parts[n]
	return parts[0]


# Metres along the line of a part.
static func _along(part: Part,s: float) -> float: return s-part.from


# Between two surveyed points the way follows a smooth curve through both.
func _spot(s: float) -> Array:
	var part := part_at(s)
	var line := part.strip.line
	var u := _along(part,s)
	var inside := clampf(u,0.,line.length)
	var f := minf(inside/line.step,line.points.size()-1.0001)
	var n := int(f)
	var t := f-n
	var a := line.points[n]+part.base
	var b := line.points[n+1]+part.base
	var before := line.points[n-1]+part.base if n>0 else a*2.-b
	var after := line.points[n+2]+part.base if n<line.points.size()-2 else b*2.-a
	var m := (b-before)*.5
	var k := (after-a)*.5
	var d := b-a
	var at := a+(m+(d*3.-m*2.-k+(m+k-d*2.)*t)*t)*t
	var way := (m+((d*3.-m*2.-k)*2.+(m+k-d*2.)*3.*t)*t).normalized()
	at += way*(u-inside)
	return [at,way]


func place(s: float) -> Vector3: return _spot(s)[0]


func heading(s: float) -> float:
	var way: Vector3 = _spot(s)[1]
	return atan2(-way.x,-way.z)


func lean(s: float) -> float:
	var part := part_at(s)
	var list := part.strip.leans
	var f := clampf(_along(part,s)/part.strip.line.step,0.,list.size()-1.001)
	return lerpf(list[int(f)],list[int(f)+1],f-int(f))


## The most speed that curves and slopes allow there.
func pace(s: float) -> float:
	var part := part_at(s)
	var list := part.strip.paces
	return list[clampi(roundi(_along(part,s)/part.strip.line.step),0,list.size()-1)]


func frame(s: float,side := 0.,high := 0.) -> Transform3D:
	var spot := _spot(s)
	var pose := Transform3D(Basis.looking_at(spot[1],UP)*Basis(Vector3.BACK,lean(s)),spot[0])
	pose.origin = pose*Vector3(side,high,0.)
	return pose


## Metres along the way next to a point. `close` is a first guess, or NAN.
func along(p: Vector3,close := NAN) -> float:
	var best := close
	if is_nan(best) or absf(best-clampf(best,first,last))>1. or place(best).distance_to(p)>900.:
		var d := INF
		for part in parts:
			var line := part.strip.line
			for n in range(0,line.points.size(),8):
				var away := (line.points[n]+part.base-p).length_squared()
				if away>=d: continue
				d = away
				best = part.from+n*line.step
	for i in 6:
		var spot := _spot(best)
		best += (p-spot[0]).dot(spot[1])
	return best


# --- Survey, on a thread ----------------------------------------------------

static func survey(plan: Plan,plain: Plan.Net.Line) -> Strip:
	var strip := Strip.new()
	var line := plan.trunk(plain)
	strip.plain = plain
	strip.line = line
	strip.key = plain.key
	_bends(strip)
	var hubs := [null,null]
	for far in 2:
		var hub := Stop.new()
		hub.hub = true
		hub.title = "貨運樞紐"
		# Of two on one track the one with the lower key is drawn.
		var drawn := [plain,far]
		for item: Array in plan._along_with(plain,far):
			if item[1]!=far: hub.across = true
			if item[0].key>plain.key: continue
			strip.shared[far] = maxf(strip.shared[far],(item[2]-1)*line.step)
			if item[1]==far: hub.lent = true
			if item[0].key<drawn[0].key: drawn = item
		var off := _off(plan._course_of(drawn[0]).line.length,drawn[1])
		hub.s = line.length-off if far else off
		if (plain as Plan.Freight.Track).hubs[far]: hubs[far] = hub
		var node := plan.node(plain,far)
		var own := node.arm(plain,far)
		var best: Plan.Arm = null
		for arm in node.arms:
			if arm.way.dot(own.way)>-.5: continue
			# Doors and platforms are on the right. Where two lines meet head-on
			# the platforms of the other one are on the wrong side.
			if arm.far==far: continue
			if best==null or arm.line.kind==Plan.Net.RAIL and best.line.kind!=Plan.Net.RAIL: best = arm
		if best: strip.ahead[far] = best.line
	_place_stops(strip,hubs)
	return strip


# From a meeting point to the platform of its hub, in the middle of a span.
static func _off(length_: float,far: int) -> float:
	return length_-_span(length_-AWAY) if far else _span(AWAY)


static func _span(s: float) -> float: return roundi((s-32.)/64.)*64.+32.


static func _bends(strip: Strip) -> void:
	var line := strip.line
	var count := line.points.size()
	var bends := PackedFloat32Array()
	for n in count:
		var a := clampi(n,5,count-6)
		var u := line.points[a]-line.points[a-5]
		var v := line.points[a+5]-line.points[a]
		bends.append(-Vector2(u.x,u.z).angle_to(Vector2(v.x,v.z))/(5.*line.step))
		var slope := absf(line.points[a+5].y-line.points[a-5].y)/(10.*line.step)
		var most := minf(FULL,sqrt(SETTLED/maxf(absf(bends[n]),1.e-7)))
		strip.paces.append(minf(most,lerpf(FULL,FULL*.7,clampf((slope-.016)/.014,0.,1.))))
		var arch := absf(line.points[a+5].y-2.*line.points[a].y+line.points[a-5].y)/(25.*line.step*line.step)
		strip.paces[n] = minf(strip.paces[n],sqrt(LIFTED/maxf(arch,1.e-7)))
	for n in range(1,count): strip.paces[n] = minf(strip.paces[n],sqrt(pow(strip.paces[n-1],2.)+2.*LAUNCH*line.step))
	for n in range(count-2,-1,-1): strip.paces[n] = minf(strip.paces[n],sqrt(pow(strip.paces[n+1],2.)+2.*LAUNCH*line.step))
	for n in count:
		var sum := 0.
		for k in range(-3,4): sum += bends[clampi(n+k,0,count-1)]
		strip.leans.append(clampf(atan(pow(strip.paces[n],2.)*sum/7./GRAVITY),-TILT,TILT)*smoothstep(0.,EASE,mini(n,count-1-n)*line.step))


# One at every hub, and some in between, where the line runs straight and a
# station finds room between the cores.
static func _place_stops(strip: Strip,hubs: Array) -> void:
	var length_ := strip.line.length
	var wanted := []
	var count := maxi(1,roundi(length_/APART))
	for k in range(1 if hubs[0] or hubs[1] else 0,count+1):
		if hubs[0] and hubs[1]:
			if k<count: wanted.append(length_*k/count)
		elif hubs[0]:
			if k*APART<length_-8000.: wanted.append(k*APART)
		elif hubs[1]:
			if k*APART<length_-8000.: wanted.push_front(length_-k*APART)
		elif k<count: wanted.append((k+.5)*length_/count)
	if hubs[0] and _berth(strip.line,hubs[0].s,0.)>=0.: strip.stops.append(hubs[0])
	for near: float in wanted:
		var s := _berth(strip.line,near,ROAM)
		# Where another line is drawn, only a hub has a platform.
		if s<0. or s-REACH<strip.shared.x or s+REACH>length_-strip.shared.y: continue
		var stop := Stop.new()
		stop.s = s
		stop.title = "K%d 貨運站"%roundi(s/1000.)
		strip.stops.append(stop)
	if hubs[1] and _berth(strip.line,hubs[1].s,0.)>=0.: strip.stops.append(hubs[1])


# The middle of a span close to `near` with a straight on both sides, or -1.
# Without room to roam only that place will do.
static func _berth(line: Plan.Line,near: float,roam: float) -> float:
	var best := -1.
	var least := 60.
	var reach := int(REACH/line.step)
	var middle := _span(near) if roam>0. else near
	for n in range(-int(roam/64.),int(roam/64.)+1):
		var s := middle+n*64.
		var c := int(s/line.step)
		if c<reach or c>=line.points.size()-reach: continue
		var cost := absf(s-near)/1000.
		if cost>=least: continue
		var a := line.points[c-reach]
		var b := line.points[c+reach]
		var way := Vector2(b.x-a.x,b.z-a.z).normalized()
		var off := 0.
		var up := 0.
		for k in range(-reach,reach+1,3):
			var p := line.points[c+k]
			off = maxf(off,absf(way.cross(Vector2(p.x-a.x,p.z-a.z))))
			up = maxf(up,absf(p.y-lerpf(a.y,b.y,(k+reach)/(2.*reach))))
		if roam>0. and (off>EVEN or up>.6 or absf(b.y-a.y)/(REACH*2.)>.008): continue
		# Cranes, a lift and piers stand on the right, up to 50 m out.
		var side := Vector2(-way.y,way.x)
		var at := line.points[c]
		var out := Vector2(at.x,at.z)
		for t: float in [0.,-494.,-182.,182.,494.]:
			for x: float in ([-24.,46.] if t!=0. else [50.]):
				var q := out+way*t+side*x
				var free := Plan.core_clear(line.x+roundi(q.x),line.z+roundi(q.y))
				if free<8.: cost += (8.-free)*2.
		if line.ground[c]<0.: cost += 20. # The sea.
		for k in range(-reach,reach+1,7): cost += maxf(0.,line.points[c+k].y-line.ground[c+k]-40.)*.2
		if cost<least:
			least = cost
			best = s
	return best
