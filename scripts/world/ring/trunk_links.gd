extends RefCounted
## Slip roads of the trunks: a cloverleaf where two of them cross, a trumpet
## where one ends at another, and a spiral round a column down to the streets
## of a deck. Each is a light line of its own, found alike by every window.
const Plan := preload("res://scripts/world/ring/trunk_plan.gd")
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const TILE := 4096
const HALF := 5.
const STEP := 8.
const BESIDE := Plan.HALF+HALF
const SWEEP := 1000. # Outer curves meet a trunk this far from its junction.
const LOOP := 130.
const LANE := 8. # Middle of one direction.
const COIL := 62. # Radius of a spiral within one block,
const WIDE := 80. # and of one in the open.
const STEEP := .06
const ROUND := 1700. # A junction and its ways to a highway stay within this distance.
const WAY := 1250. # Longest street from the end of a branch to a highway.
static var _nets := {} # Highways by tile, shared like the trunks.
var _plan: Plan


# Winds round a hub, which carries it instead of piers.
class Slip extends Plan.Line:
	var hub := Vector2.INF
	var held := Vector2(-1.,-1.) # Metres along between which the hub carries it.
	var base := 0. # Foot of the hub.
	var street := PackedVector2Array() # On from the ground to a highway.

	func at2(s: float) -> Vector2:
		var p := at(s)
		return Vector2(p.x,p.z)


func _init(plan: Plan) -> void:
	_plan = plan


func near(x: int,z: int,size: Vector2,reach: float,lines: Array[Plan.Line]) -> Array[Slip]:
	var found: Array[Slip] = []
	var area := Rect2(Vector2.ZERO,size).grow(reach+ROUND)
	var seen := {}
	for plain in _plan.net.near(x,z,size,reach+ROUND+6.*Plan.GRID):
		for far in 2:
			var cell := plain.ends[far]
			if seen.has(cell): continue
			seen[cell] = true
			var meeting := _plan.node(plain,far)
			if meeting.roads in [0,2] or not area.has_point(Vector2(Plan.Ring.along(meeting.x-x),meeting.z-z)): continue
			found.append_array(_kept(["J",cell],_cross.bind(meeting)))
	for line in lines:
		if line.road and not line.passes.is_empty(): found.append_array(_kept(["S",line.key],_coils.bind(line)))
	return found


# Local axes of an interchange: along the main road and along the other one.
class Frame:
	var x: int
	var z: int
	var u: Vector2
	var v: Vector2
	var arms := {} # By side: line, whether it starts here, and its tail.


# Outer curves and inner loops in every quarter between two trunks.
func _cross(meeting: Plan.Meeting) -> Array:
	var found := []
	var frame := Frame.new()
	frame.x = meeting.x
	frame.z = meeting.z
	frame.u = meeting.way
	frame.v = meeting.way.orthogonal()
	for arm in meeting.arms:
		if arm.line.kind==Plan.Net.RAIL: continue
		var side := Vector2i(Vector2(arm.way.dot(frame.u),arm.way.dot(frame.v)).round())
		if absi(side.x)+absi(side.y)==1 and absf(arm.way.dot(frame.u)*arm.way.dot(frame.v))<.01: frame.arms[side] = [_plan.trunk(arm.line),arm.far==0,arm.tail]
	if meeting.roads==1: return _landing(meeting,frame.arms[Vector2i.RIGHT])
	if not frame.arms.has(Vector2i.LEFT) or not frame.arms.has(Vector2i.RIGHT): return found
	for sz: int in [-1,1]:
		if not frame.arms.has(Vector2i(0,sz)): continue
		var alone := not frame.arms.has(Vector2i(0,-sz))
		for sx: int in [-1,1]:
			var corner := Vector2(sx,sz)
			var c := corner*SWEEP
			var path := PackedVector2Array([Vector2(sx*(SWEEP+90.),sz*BESIDE)])
			path.append_array(_arc(c,SWEEP-BESIDE,-sz*PI*.5,-sx*sz*PI*.5))
			path.append(Vector2(sx*BESIDE,sz*(SWEEP+90.)))
			_join(found,frame,sx,sz,path,0)
			if alone: continue
			c = corner*(BESIDE+LOOP)
			path = PackedVector2Array([Vector2(sx*(BESIDE+LOOP-70.),sz*BESIDE)])
			path.append_array(_arc(c,LOOP,-sz*PI*.5,sx*sz*PI*1.5))
			path.append(Vector2(sx*BESIDE,sz*(BESIDE+LOOP-70.)))
			_join(found,frame,sx,sz,path,1)
		if alone:
			# Beyond the main road the lanes part: one winds down in a loop, the
			# other goes round it.
			var c := Vector2(-LANE-LOOP,-Plan.TAIL)
			var path := PackedVector2Array([Vector2(c.x+70.,c.y+LOOP)])
			path.append_array(_arc(c,LOOP,PI*.5,PI*1.5))
			path.append(Vector2(-LANE,c.y+70.))
			_join(found,frame,-1,sz,_flip(path,sz),2)
			var wide := LOOP+LANE*2.
			path = PackedVector2Array([Vector2(c.x-wide-LOOP-70.,c.y+LOOP)])
			path.append_array(_arc(c-Vector2(wide+LOOP,0),LOOP,PI*.5,-PI*.5))
			path.append_array(_arc(c,wide,PI,PI))
			path.append(Vector2(LANE,c.y+70.))
			_join(found,frame,-1,sz,_flip(path,sz),3)
	return found


# Where a branch ends in a town, each direction winds down to the ground and
# a street goes on to the nearest highway.
func _landing(meeting: Plan.Meeting,arm: Array) -> Array:
	var found := []
	var roads := _roads(meeting.x,meeting.z,Vector2.ZERO)
	for side: float in [-1.,1.]:
		var spare: Slip
		for form: Vector2 in [Vector2(WIDE,0),Vector2(WIDE,110),Vector2(95,0),Vector2(WIDE,220),Vector2(95,150),Vector2(110,60),Vector2(WIDE,330),Vector2(WIDE,440)]:
			var slip := _descent(meeting,arm,side,form.x,form.y,roads)
			if not slip: continue
			slip.street = _street(slip,roads,found)
			if not slip.street.is_empty():
				spare = slip
				break
			if not spare: spare = slip
		if not spare: continue
		if not spare.street.is_empty(): spare.foot = snappedf(spare.held.y+8.,STEP)
		spare.key.w = int(side)+2
		_carry(spare,56.)
		found.append(spare)
	return found


func _descent(meeting: Plan.Meeting,arm: Array,side: float,radius: float,early: float,roads: PackedVector4Array) -> Slip:
	var way := -meeting.way
	var start := way*-early
	var hub := start+way.orthogonal()*-side*(BESIDE+radius)
	var ground := _plan.region.world.height_at(meeting.x+roundi(hub.x),meeting.z+roundi(hub.y))
	if ground<2. or Routes.distance_sq(hub,roads)<900.: return null
	# The trunk must run straight for as long as the ramp keeps beside it.
	var line: Plan.Line = arm[0]
	for away in range(0,int(early)+331,30):
		var p := line.at(away+arm[2] if arm[1] else line.length-away-arm[2])
		var q := Vector2(Plan.Ring.along(line.x-meeting.x)+p.x,line.z-meeting.z+p.z)
		if early>0. and absf(q.cross(way))>1.: return null
	var top := _height(arm,early)
	var turns := maxf(1.,ceilf((top-ground)/(STEEP*radius)/TAU-.25))
	var slip := _wind(hash([meeting.x,meeting.z,side]),meeting.x,meeting.z,way,side,BESIDE,radius,(turns+.25)*TAU,150.,start)
	slip.base = ground-20.
	var last := slip.points.size()-1
	var foot := maxf(slip.ground[last],0.)+.35
	for n in last+1:
		var u := n*STEP
		var y := lerpf(top,foot,clampf((u-slip.held.x)/(slip.held.y-slip.held.x),0.,1.))
		if u<slip.held.x: y = _height(arm,maxf(0.,early+330.-u))
		if u>slip.held.y-80.: y = maxf(y,slip.ground[n]+.35)
		if u<=slip.held.y-250. and slip.ground[n]>=y-6.: return null
		if y<slip.ground[n]+7.5 and Routes.distance_sq(Vector2(slip.points[n].x,slip.points[n].z),roads)<400.: return null
		slip.points[n].y = y
	return slip


# Straight on to a highway, with one bend at the end of the ramp. Clear of
# every spiral here, on dry and even land.
func _street(slip: Slip,roads: PackedVector4Array,found: Array) -> PackedVector2Array:
	var last := slip.points[-1]
	var before := slip.points[-3]
	var from := Vector2(last.x,last.z)
	var out := (from-Vector2(before.x,before.z)).normalized()
	var best := INF
	var street := PackedVector2Array()
	for road in roads:
		var a := Vector2(road.x,road.y)
		var b := Vector2(road.z,road.w)
		if Geometry2D.get_closest_point_to_segment(from,a,b).distance_to(from)>WAY: continue
		var steps := ceili(a.distance_to(b)/60.)
		for n in range(1,steps):
			var to := a.lerp(b,float(n)/steps)
			var way := to-from
			var length := way.length()
			var turn := absf(out.angle_to(way))
			var cost := length+turn*120.+absf(way.normalized().dot((b-a).normalized()))*200.
			if cost>=best or length<120. or length>WAY or turn>1.9 or minf(to.distance_to(a),to.distance_to(b))<170.: continue
			if absf(way.normalized().dot((b-a).normalized()))>.8 or not _open_land(slip,from,to,roads,road,found): continue
			best = cost
			street = PackedVector2Array([from,to])
	return street


func _open_land(slip: Slip,from: Vector2,to: Vector2,roads: PackedVector4Array,road: Vector4,found: Array) -> bool:
	for other: Slip in found+[slip]:
		if Geometry2D.get_closest_point_to_segment(other.hub,from,to).distance_to(other.hub)<other.hub.distance_to(other.at2(other.held.y))+22.: return false
		if other!=slip:
			if Geometry2D.segment_intersects_segment(from,to,other.at2(other.held.y),other.at2(other.length))!=null: return false
			if not other.street.is_empty() and (Geometry2D.segment_intersects_segment(from,to,other.street[0],other.street[1])!=null or to.distance_to(other.street[1])<120.): return false
	for other in roads:
		if other!=road and Geometry2D.segment_intersects_segment(from,to,Vector2(other.x,other.y),Vector2(other.z,other.w))!=null: return false
	var steps := ceili(from.distance_to(to)/40.)
	var height := slip.ground[-1]
	for n in range(1,steps+1):
		var p := from.lerp(to,float(n)/steps)
		var x := slip.x+roundi(p.x)
		var z := slip.z+roundi(p.y)
		var next: float = _plan.region.world.height_at(x,z)
		if next<3. or absf(next-height)>5.: return false
		if Plan.core_clear(x,z)<24.: return false
		height = next
	return true


func _highways(x: int,z: int) -> PackedVector4Array:
	var key := [_plan.region.world.world_seed,x,z]
	Plan._gate.lock()
	var known = _nets.get(key)
	Plan._gate.unlock()
	if known!=null: return known
	var made := Routes.new(_plan.region.world,x,z,false,false,_plan.region).highways
	Plan._gate.lock()
	if _nets.size()>400: _nets.clear()
	_nets[key] = made
	Plan._gate.unlock()
	return made


# Highways around a place, in metres from some origin.
func _roads(from_x: int,from_z: int,p: Vector2) -> PackedVector4Array:
	var x := floori((from_x+p.x)/TILE)*TILE
	var z := floori((from_z+p.y)/TILE)*TILE
	var shift := Vector2(x-from_x,z-from_z)
	var found := PackedVector4Array()
	for l in _highways(Plan.Ring.along(x),z): found.append(Vector4(l.x+shift.x,l.y+shift.y,l.z+shift.x,l.w+shift.y))
	return found


static func _flip(path: PackedVector2Array,sz: int) -> PackedVector2Array:
	for n in path.size(): path[n].y *= sz
	return path


# From the main road up to the other one, given in local axes.
func _join(found: Array,frame: Frame,sx: int,sz: int,path: PackedVector2Array,name: int) -> void:
	for n in path.size(): path[n] = frame.u*path[n].x+frame.v*path[n].y
	var line := _lay(hash([frame.x,frame.z,sx,sz,name]),frame.x,frame.z,path)
	line.key.w = sx+4*sz+16*name
	var count := line.points.size()
	for n in count:
		var p := line.points[n]
		var q := Vector2(p.x,p.z)
		var u := clampf((float(n)/(count-1)-.1)/.8,0.,1.)
		var y := lerpf(_height(frame.arms[Vector2i(sx,0)],q.dot(frame.u)*sx),_height(frame.arms[Vector2i(0,sz)],q.dot(frame.v)*sz),u)
		if y<maxf(line.ground[n],0.)+6.: return
		for slab in _plan.slabs(line.x+roundi(p.x),line.z+roundi(p.z)):
			if y>slab[0]-54. and y<slab[0]+14.: return
			if Plan.core_clear(line.x+roundi(p.x),line.z+roundi(p.z))<HALF+12.: return
		line.points[n].y = y
	_carry(line,56.)
	found.append(line)


static func _height(arm: Array,away: float) -> float:
	var line: Plan.Line = arm[0]
	return line.at(away+arm[2] if arm[1] else line.length-away-arm[2]).y


func _kept(key: Array,make: Callable) -> Array:
	key.append(_plan.region.world.world_seed)
	Plan._gate.lock()
	var known := Plan._kept.has(key)
	var made: Array = Plan._kept.get(key,[])
	Plan._gate.unlock()
	if known: return made
	made = make.call()
	Plan._gate.lock()
	Plan._kept[key] = made
	Plan._gate.unlock()
	return made


# Even stations along a path, before heights are known.
func _lay(id: int,x: int,z: int,path: PackedVector2Array,survey := true) -> Slip:
	var line := Slip.new()
	line.id = absi(id)
	line.key = Vector4i(x,z,1<<20,0)
	line.x = x
	line.z = z
	line.link = true
	line.half = HALF
	line.step = STEP
	var total := 0.
	for n in range(1,path.size()): total += path[n].distance_to(path[n-1])
	var steps := maxi(4,roundi(total/STEP))
	line.length = steps*STEP
	line.bounds = Rect2(path[0],Vector2.ZERO)
	var walked := 0.
	var k := 0
	for n in range(1,path.size()):
		var piece := path[n].distance_to(path[n-1])
		while k<=steps and (k*total/steps<=walked+piece or n==path.size()-1):
			var p := path[n-1].lerp(path[n],clampf((k*total/steps-walked)/maxf(piece,.001),0.,1.))
			line.points.append(Vector3(p.x,0,p.y))
			line.ground.append(_plan.region.world.height_at(x+roundi(p.x),z+roundi(p.y)) if survey else 0.)
			line.cover.append(INF)
			line.bounds = line.bounds.expand(p)
			k += 1
		walked += piece
	return line


func _carry(line: Slip,gap: float) -> void:
	var span := Plan.Span.new()
	span.kind = Plan.SLIP
	span.to = line.length
	var s := gap*.5
	while s<line.length-6.:
		if s<line.held.x or s>line.held.y: span.posts.append(s)
		s += gap
	line.spans.append(span)


static func _arc(center: Vector2,radius: float,from: float,sweep: float) -> PackedVector2Array:
	var path := PackedVector2Array()
	var count := ceili(absf(sweep)*radius/6.)
	for n in count+1: path.append(center+Vector2.from_angle(from+sweep*n/count)*radius)
	return path


# Spirals beside a street that carries a trunk, one on either side at most.
func _coils(line: Plan.Line) -> Array:
	var found := []
	for run in line.passes:
		var middle: float = run.station if run.station>=0. else (run.from+run.to)*.5
		for side: float in [-1.,1.]:
			var best := INF
			var where := 0.
			for n in range(ceili((run.from+420.)/Plan.STEP),floori((run.to-420.)/Plan.STEP)):
				var p := line.points[n]
				var d := line.along(n*Plan.STEP)
				var way := Vector2(roundf(d.x),roundf(d.z))
				if absf(d.x*d.z)>.001: continue
				# Slide on to the row of columns.
				var here := (line.x+p.x)*way.x+(line.z+p.z)*way.y
				var s := n*Plan.STEP+fposmod(-here,256.)
				if fposmod(-here,256.)>=Plan.STEP or absf(s-middle)<Plan.HALL+340. and run.station>=0.: continue
				if absf(s-middle)>=best: continue
				var foot := line.at(s)
				var hub := Vector2(foot.x,foot.z)+Vector2(-way.y,way.x)*side*128.
				var x := line.x+roundi(hub.x)
				var z := line.z+roundi(hub.y)
				if Plan.core_clear(x,z)<120.: continue
				var firm := true
				for dx: int in [-200,0,200]:
					for dz: int in [-200,0,200]:
						var on := false
						for slab in _plan.slabs(x+dx,z+dz): on = on or slab[0]==run.level
						firm = firm and on
				if not firm: continue
				best = absf(s-middle)
				where = s
			if best==INF: continue
			var foot := line.at(where)
			var d := line.along(where)
			var slip := _wind(hash([line.id,side,run.level]),line.x+roundi(foot.x),line.z+roundi(foot.z),Vector2(roundf(d.x),roundf(d.z)),side,128.-COIL,COIL,TAU*2.,116.)
			var top := foot.y
			var total := slip.held.y-slip.held.x
			for n in slip.points.size(): slip.points[n].y = lerpf(top,run.level+.12,clampf((n*STEP-slip.held.x)/total,0.,1.))
			slip.base = run.level
			var level := Plan.Pass.new()
			level.level = run.level
			level.to = slip.length
			slip.passes.append(level)
			_carry(slip,48.)
			found.append(slip)
	return found


# Leave a carriageway, wind down and run straight on. Local to its axis.
func _wind(id: int,x: int,z: int,way: Vector2,side: float,near: float,radius: float,sweep: float,out: float,start := Vector2.ZERO) -> Slip:
	var across := Vector2(-way.y,way.x)*side
	var path := PackedVector2Array()
	for n in 41:
		var s := -330.+n*8.25
		path.append(start+way*s+across*lerpf(BESIDE,near,smoothstep(-230.,0.,s)))
	var hub := start+across*(near+radius)
	var lead := 0.
	for n in range(1,path.size()): lead += path[n].distance_to(path[n-1])
	var coil := _arc(hub,radius,(-across).angle(),sweep*side)
	path.append_array(coil)
	var last := coil[-1]-hub
	path.append(coil[-1]+Vector2(-last.y,last.x).normalized()*side*out)
	var slip := _lay(id,x,z,path)
	slip.hub = hub
	slip.held = Vector2(lead,lead+radius*sweep)
	return slip
