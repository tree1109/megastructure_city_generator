extends "res://scripts/world/ring/trunk_links.gd"
## Ways between a trunk and the ground highways: long slip roads that part
## early and come down beside the trunk, and windings that cross over each other
## where these find no room. Planned along whole trunks, so every window finds
## the same ones.
const FAR := 3000. # Nothing here reaches farther from its crossing.
const APART := 4800. # Between two of these along one trunk.
const CLEAR := 8.5 # Height between two carriageways.
const DEEPEST := 140. # No slip road comes down from higher up.
const PULLS := [.6,.3,0.] # Shift of the windings below the trunk and across the road.
const RADII := [125.,110.,140.,95.,80.]
const TAIL := 110. # Straight on the ground, square to the highway.
const SPREAD := [170.,220.,280.,350.] # From the trunk to the crossroads on either side.
enum { WOVEN, LONG, MIXED }


# A crossing with a highway, in metres from the origin of the trunk.
class Site:
	var s: float
	var p: Vector2
	var a: Vector2 # The highway there.
	var b: Vector2
	var kind: int


func around(x: int,z: int,size: Vector2,reach: float) -> Array[Slip]:
	var found: Array[Slip] = []
	for line in _plan.near(x,z,size,reach+FAR):
		if not line.road: continue
		var shift := Vector2(Plan.Ring.along(line.x-x),line.z-z)
		var area := Rect2(-shift,size).grow(reach+FAR)
		for site: Site in _kept(["C",line.key],_crossings.bind(line)):
			if area.has_point(site.p): found.append_array(_kept(["D",line.key,roundi(site.s)],_interchange.bind(line,site)))
	return found


func _crossings(line: Plan.Line) -> Array:
	var found := []
	var from := 1700.
	var tile := Vector2i.MAX
	var roads := PackedVector4Array()
	for n in range(int(1700./Plan.STEP),line.points.size()-int(1700./Plan.STEP)):
		if n*Plan.STEP<from or line.cover[n]<INF or line.ground[n]<3. or line.points[n].y-line.ground[n]>DEEPEST: continue
		var p := Vector2(line.points[n].x,line.points[n].z)
		var q := Vector2(line.points[n+1].x,line.points[n+1].z)
		var here := Vector2i(floori((line.x+p.x)/TILE),floori((line.z+p.y)/TILE))
		if here!=tile:
			tile = here
			roads = _roads(line.x,line.z,p)
		for road in roads:
			var a := Vector2(road.x,road.y)
			var b := Vector2(road.z,road.w)
			var hit = Geometry2D.segment_intersects_segment(p,q,a,b)
			if hit==null or absf((q-p).normalized().cross((b-a).normalized()))<.45: continue
			var site := Site.new()
			site.s = (n+p.distance_to(hit)/Plan.STEP)*Plan.STEP
			site.p = hit
			site.a = a
			site.b = b
			site.kind = [WOVEN,MIXED,LONG,WOVEN,MIXED][absi(hash([line.id,int(site.s/64.)]))%5]
			found.append(site)
			from = site.s+APART
			break
	return found


# Out on the right of each carriageway, in from the left. The two ways on one
# side of the trunk face each other across the highway, a plain crossroads.
# Every way keeps clear of those before it, or tries the next form.
func _interchange(line: Plan.Line,site: Site) -> Array:
	var found := []
	var roads := _roads(line.x,line.z,site.p)
	# By key: once the plans are forgotten, the same trunk comes back as another object.
	var others := _plan.near(line.x+roundi(site.p.x),line.z+roundi(site.p.y),Vector2.ZERO,900.).filter(func(o: Plan.Line) -> bool: return o.key!=line.key)
	for quarter: Vector2 in [Vector2(1,1),Vector2(-1,-1),Vector2(1,-1),Vector2(-1,1)]:
		var straight: bool = site.kind==LONG or (site.kind==MIXED and quarter.x*quarter.y>0.)
		for form in 2:
			var slip := _long(line,site,quarter,roads,found,others) if straight==(form==0) else _woven(line,site,quarter,roads,found,others)
			if slip:
				slip.key.w = int(quarter.x)+4*int(quarter.y)
				found.append(slip)
				break
	return found


# Places on the highway for a crossroads on one side of the trunk. The second
# way meets the first one, or keeps well away from it.
func _places(line: Plan.Line,site: Site,quarter: Vector2,roads: PackedVector4Array,found: Array) -> Array:
	var d := line.along(site.s)*quarter.x
	var way := Vector2(d.x,d.z).normalized()
	var road := (site.b-site.a).normalized()
	if road.dot(Vector2(-way.y,way.x)*quarter.y)<0.: road = -road
	var places := []
	for spread: float in SPREAD: places.append(site.p+road*spread/absf(way.cross(road)))
	for other: Slip in found:
		var end := other.at2(other.length)
		if (end-site.p).dot(road)<0.: continue
		places = places.filter(func(p: Vector2) -> bool: return p.distance_to(end)>120.)
		places.push_front(end)
	return places.filter(func(p: Vector2) -> bool: return _lands(site,p,roads) and _ground(line,p)>=2.)


# Part early, come down beside the trunk and swing out to the crossroads.
func _long(line: Plan.Line,site: Site,quarter: Vector2,roads: PackedVector4Array,found: Array,others: Array) -> Slip:
	var d := line.along(site.s)*quarter.x
	var out := (site.b-site.a).normalized().orthogonal()
	if out.dot(Vector2(d.x,d.z))<0.: out = -out
	var top := line.at(site.s).y
	for goal: Vector2 in _places(line,site,quarter,roads,found):
		var foot := _ground(line,goal)+.35
		var tip := goal-out*TAIL
		for early: float in [430.,520.,620.]:
			var last := site.s-quarter.x*early
			for run: float in [900.,1100.,1300.,1500.,1700.,1900.,2100.]:
				if (top-foot)/(run+early-TAIL-60.)>STEEP: continue
				var first := last-quarter.x*run
				if first<400. or first>line.length-400. or not _free(line,first-quarter.x*330.,last): continue
				var path := PackedVector2Array()
				var steps := int((run+330.)/16.)
				for n in steps+1:
					var u := n*16.
					var s := first+quarter.x*(u-330.)
					var side := line.along(s)*quarter.x
					var p := line.at(s)
					path.append(Vector2(p.x,p.z)+Vector2(-side.z,side.x).normalized()*quarter.y*(BESIDE+22.*smoothstep(100.,700.,u)))
				var start := path[-1]
				var ahead := (path[-1]-path[-2]).normalized()
				var hold := start.distance_to(tip)*.42
				for n in range(1,33): path.append(start.bezier_interpolate(start+ahead*hold,tip-out*hold,tip,n/32.))
				path.append(goal)
				var slip := _finish(line,site,path,330.,TAIL,func(u: float) -> float: return line.at(first+quarter.x*(u-330.)).y,foot,roads,found,others)
				if slip: return slip
				break
	return null


# Windings of a wide oval, pulled across the trunk and the road.
func _woven(line: Plan.Line,site: Site,quarter: Vector2,roads: PackedVector4Array,found: Array,others: Array) -> Slip:
	var d := line.along(site.s)*quarter.x
	var way := Vector2(d.x,d.z).normalized()
	var across := Vector2(-way.y,way.x)*quarter.y
	var out := (site.b-site.a).normalized().orthogonal()
	if out.dot(way)<0.: out = -out
	var places := _places(line,site,quarter,roads,found)
	for pull: float in PULLS:
		for radius: float in RADII:
			for room: float in [150.,220.,300.]:
				# The hub stands before the road, with room for the last bend.
				var back := (-radius-room-across.dot(out)*(BESIDE+radius))/way.dot(out)
				var first := site.s+quarter.x*back
				if absf(back)>800. or not _free(line,first-quarter.x*330.,first): continue
				# The trunk may bend between the hub and the road.
				var at := line.at(first)
				var here := Vector2(at.x,at.z)
				for goal: Vector2 in places:
					var foot := _ground(line,goal)+.35
					var tip := goal-out*TAIL
					var path := _winding(line,first,quarter,radius,tip-out*70.-here,pull,at.y-foot)
					for n in path.size(): path[n] += here
					# Round the corner between the last tangent and the tail.
					var knee := path[-1]
					var leave := path[-2]
					var length := leave.distance_to(knee)
					if length<40. or absf((knee-leave).angle_to(out))>1.2: continue
					path.resize(path.size()-1)
					var from := knee.move_toward(leave,minf(length,110.))
					if length>110.: path.append(from)
					for n in range(1,17): path.append(from.lerp(knee,n/16.).lerp(knee.lerp(tip,n/16.),n/16.))
					path.append(goal)
					var slip := _finish(line,site,path,330.,TAIL,func(u: float) -> float: return line.at(first+quarter.x*(u-330.)).y,foot,roads,found,others)
					if slip: return slip
	return null


# Beside a carriageway, round and round, and straight out to a goal.
func _winding(line: Plan.Line,s: float,quarter: Vector2,radius: float,goal: Vector2,pull: float,drop: float) -> PackedVector2Array:
	var d := line.along(s)*quarter.x
	var way := Vector2(d.x,d.z).normalized()
	var across := Vector2(-way.y,way.x)*quarter.y
	var path := PackedVector2Array()
	for n in 41:
		var u := -330.+n*8.25
		path.append(way*u+across*BESIDE)
	var hub := across*(BESIDE+radius)
	var out := goal-hub
	var leave := out.angle()-quarter.y*acos(minf(1.,radius/out.length()))
	var sweep := fposmod((leave-(-across).angle())*quarter.y,TAU)
	var bend := _bends(hub,radius,across,quarter.y,sweep,pull)
	while _run(bend)*STEEP<drop:
		sweep += TAU
		bend = _bends(hub,radius,across,quarter.y,sweep,pull)
	path.append_array(bend)
	path.append(goal)
	return path


# Drawn out along the trunk like a running track, round at both ends.
static func _bends(hub: Vector2,radius: float,across: Vector2,side: float,sweep: float,pull: float) -> PackedVector2Array:
	var path := PackedVector2Array()
	var from := (-across).angle()
	var shift := (-across-across.rotated(side*PI*.5)*.7)*radius*pull
	var count := ceili(sweep*18.)
	for n in range(1,count+1):
		var a := sweep*n/count
		var open := smoothstep(0.,PI*.8,a)*smoothstep(0.,PI*.8,sweep-a)
		path.append(hub+Vector2.from_angle(from+side*a)*radius*lerpf(1.,1./sqrt(1.-.5*pow(sin(a),2.)),open)+shift*open)
	return path


static func _run(path: PackedVector2Array) -> float:
	var total := 0.
	for n in range(1,path.size()): total += path[n].distance_to(path[n-1])
	return total


# Heights, and every clearance. The quick checks come first.
func _finish(line: Plan.Line,site: Site,path: PackedVector2Array,lead: float,tail: float,high: Callable,foot: float,roads: PackedVector4Array,found: Array,others: Array) -> Slip:
	var slip := _lay(hash([line.id,site.p.round(),path[0].round(),path[-1].round()]),line.x,line.z,path,false)
	var end := slip.length-tail
	var top: float = high.call(lead)
	if (top-foot)/(end-lead)>STEEP*1.12: return null
	var count := slip.points.size()
	for n in count:
		var u := n*STEP
		slip.points[n].y = high.call(u) if u<lead else lerpf(top,foot,clampf((u-lead)/(end-lead),0.,1.))
	for n in range(3,count-3):
		var a := slip.points[n]-slip.points[n-3]
		var b := slip.points[n+3]-slip.points[n]
		if absf(Vector2(a.x,a.z).angle_to(Vector2(b.x,b.z)))>.5: return null
	# Below the trunk itself.
	var middle := int(site.s/Plan.STEP)
	for n in range(int(lead/STEP)+8,count):
		var p := slip.points[n]
		for k in range(maxi(1,middle-32),mini(line.points.size(),middle+32)):
			var a := line.points[k-1]
			var b := line.points[k]
			if a.y-p.y<13. and Geometry2D.get_closest_point_to_segment(Vector2(p.x,p.z),Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(Vector2(p.x,p.z))<Plan.HALF+HALF+1.: return null
	for n in range(0,count,2):
		for m in range(n+16,count,2):
			var e := slip.points[m]-slip.points[n]
			if absf(e.y)<CLEAR and e.x*e.x+e.z*e.z<196.: return null
	for other: Slip in found: if not _apart(slip,other): return null
	for other: Plan.Line in others:
		var shift := Vector3(Plan.Ring.along(other.x-line.x),0,other.z-line.z)
		for n in range(0,count,2):
			for k in other.points.size():
				var e := other.points[k]+shift-slip.points[n]
				if absf(e.x)<60. and absf(e.z)<60. and absf(e.y)<30.: return null
	slip.ground.clear()
	for n in count:
		var p := slip.points[n]
		slip.ground.append(_ground(line,Vector2(p.x,p.z)))
		var u := n*STEP
		if u<end-170. and p.y<slip.ground[n]+5.: return null
		if u>end-170.: slip.points[n].y = maxf(p.y,slip.ground[n]+.35)
		if n%6==0:
			for slab in _plan.slabs(line.x+roundi(p.x),line.z+roundi(p.z)):
				if p.y>slab[0]-54. and p.y<slab[0]+14.: return null
				if Plan.core_clear(line.x+roundi(p.x),line.z+roundi(p.z))<HALF+12.: return null
		if u<end-40. and p.y<slip.ground[n]+7.5 and Routes.distance_sq(Vector2(p.x,p.z),roads)<400.: return null
	_carry(slip,48.)
	slip.foot = snappedf(end+8.,STEP) # The road graph takes over from here.
	return slip


static func _apart(a: Slip,b: Slip) -> bool:
	if not a.bounds.grow(16.).intersects(b.bounds): return true
	var facing := a.at2(a.length).distance_to(b.at2(b.length))<1. # They share a crossroads.
	for n in range(0,a.points.size()-(6 if facing else 0),2):
		var p := a.points[n]
		if not b.bounds.grow(16.).has_point(Vector2(p.x,p.z)): continue
		for q in b.points:
			if absf(q.y-p.y)<CLEAR and absf(q.x-p.x)<15. and absf(q.z-p.z)<15.: return false
	return true


func _ground(line: Plan.Line,p: Vector2) -> float: return _plan.region.world.height_at(line.x+roundi(p.x),line.z+roundi(p.y))


# Is this stretch of a trunk whole, dry and under the open sky?
func _free(line: Plan.Line,from: float,to: float) -> bool:
	var low := minf(from,to)
	var high := maxf(from,to)
	if low<400. or high>line.length-400.: return false
	for n in range(int(low/Plan.STEP),int(high/Plan.STEP)+1): if line.cover[n]<INF or line.ground[n]<3.: return false
	for gap in line.breaks: if gap.x<high+60. and gap.y>low-60.: return false
	return true


# Is this a place on the highway of the crossing, away from its other junctions?
static func _lands(site: Site,p: Vector2,roads: PackedVector4Array) -> bool:
	if Geometry2D.get_closest_point_to_segment(p,site.a,site.b).distance_to(p)>1. or p.distance_to(site.a)<170. or p.distance_to(site.b)<170.: return false
	for road in roads:
		var a := Vector2(road.x,road.y)
		var b := Vector2(road.z,road.w)
		if (a==site.a and b==site.b) or (a==site.b and b==site.a): continue
		if Geometry2D.get_closest_point_to_segment(p,a,b).distance_to(p)<150.: return false
	return true
