extends RefCounted
## Adjacent storeys share the same corridor junction. Edges include both
## approaches, turn landings and the actual rise, in volume-local metres.
const Space := preload("res://scripts/world/ring/local_space.gd")
enum { STAIR, RAMP, LADDER }
enum { WALK, CROUCH, PACK, HAUL }
const NAMES := ["折返樓梯","運料坡道","維修梯井"]
const PROFILES := ["站立","蹲行","背包","雙手搬運"]
# Width and headroom, including travel margins. Gameplay tuning values.
const BODY := [Vector2(.8,1.95),Vector2(.85,1.35),Vector2(1.15,2.1),Vector2(1.65,2.2)]
const TREAD := .26
const RISER := .18
const GRADE := .20
const TURN := 1.45
const STAIR_WIDTH := 1.32
const RAMP_WIDTH := 3.
const LADDER_WIDTH := 1.1
const EPS := .002
var plot: Space.Plot
var links: Array[Array] = []
var origin: Vector2
var across: Vector2
var outward: Vector2


class Flight:
	var start: Vector3
	var finish: Vector3
	var steps := 0

	func _init(a: Vector3, b: Vector3, n: int) -> void:
		start = a
		finish = b
		steps = n


class Link:
	var kind: int
	var level: int
	var width: float
	var headroom: float
	var grade := 0.
	var opening: Rect2
	var well: Rect2
	var flights: Array[Flight] = []
	var landings: Array[AABB] = []
	var path := PackedVector3Array()
	var reason := ""
	var damage := false

	func blocked(profile: int, after: bool) -> String:
		if reason!="": return reason
		if after and damage: return "落石阻擋"
		if kind==LADDER and profile==HAUL: return "攀梯需要雙手"
		if width+EPS<BODY[profile].x: return "淨寬不足"
		if headroom+EPS<BODY[profile].y: return "淨高不足"
		return ""

	func points(reverse: bool) -> PackedVector3Array:
		var copy := path.duplicate()
		if reverse: copy.reverse()
		return copy


func _init(building: Space.Plot) -> void:
	plot = building
	origin = plot.entrance
	across = plot.across
	outward = plot.direction
	for i in plot.floors.size()-1:
		var a := plot.floors[i]
		var b := plot.floors[i+1]
		var shaft := _local(a.shaft)
		var stair_span := 2.*STAIR_WIDTH+.12
		var left := shaft.get_center().x-(stair_span+.18+LADDER_WIDTH)*.5
		var front := shaft.end.y
		var stairs := Rect2(left,shaft.position.y,stair_span,shaft.size.y)
		var ladder := Rect2(left+stair_span+.18,front-TURN-1.2,LADDER_WIDTH,TURN+1.2)
		var pair: Array[Link] = []
		pair.append(_make(i,STAIR,stairs,STAIR_WIDTH,TURN))
		pair.append(_make(i,LADDER,ladder,LADDER_WIDTH,TURN))
		var ramp := _ramp_bay(a,b)
		if ramp.has_area(): pair.append(_make(i,RAMP,ramp,RAMP_WIDTH,RAMP_WIDTH))
		links.append(pair)


func _local(r: Rect2) -> Rect2:
	var a := r.position-origin
	return Rect2(a.dot(across),a.dot(outward),r.size.dot(across),r.size.dot(outward)).abs()


func _point(x: float, y: float, z: float) -> Vector3:
	var p := origin+across*x+outward*z
	return Vector3(p.x,y,p.y)


func _pad(edge: Link, r: Rect2, y: float) -> void:
	var box := plot.project(r)
	edge.landings.append(AABB(Vector3(box.position.x,y-.2,box.position.y),Vector3(box.size.x,.2,box.size.y)))


# Use the rear wing only where the two floors have a common footprint.
# A stack of repeated switchbacks has a constant run within each wing.
func _ramp_bay(a: Space.Floor, b: Space.Floor) -> Rect2:
	if a.outline!=b.outline: return Rect2()
	var cross := _local(a.routes[1])
	var shell := _local(a.outline)
	var core := _local(a.shaft)
	var width := 2.*RAMP_WIDTH+.2
	var depth := cross.position.y-shell.position.y-1.5
	var run := depth-2.*RAMP_WIDTH
	if run<6.: return Rect2()
	var pairs := ceili(a.rise/(2.*run*GRADE))
	if a.rise/pairs-Space.SLAB<BODY[HAUL].y: return Rect2()
	var length := a.rise/(pairs*2.*GRADE)+2.*RAMP_WIDTH
	for x: float in [shell.end.x-width-1.,shell.position.x+5.]:
		if x<shell.position.x+1. or x+width>shell.end.x-1.: continue
		if x<core.end.x+1. and x+width>core.position.x-1.: continue
		return Rect2(x,cross.position.y-length,width,length)
	return Rect2()


func _make(i: int, kind: int, bay: Rect2, width: float, turn: float) -> Link:
	var edge := Link.new()
	edge.kind = kind
	edge.level = i
	edge.width = width
	var a := plot.floors[i]
	var b := plot.floors[i+1]
	edge.headroom = minf(a.clearance,b.clearance)
	edge.well = plot.project(bay)
	edge.opening = plot.project(Rect2(bay.position,bay.size-Vector2(0,turn)))
	var near_z := bay.end.y-turn
	var left := bay.position.x+width*.5
	var right := bay.end.x-width*.5
	var rise := b.y-a.y
	if rise<=0. or absf(a.rise-rise)>EPS:
		edge.reason = "樓面高差不符"
		return edge
	for f in [a,b]:
		if not f.outline.grow(EPS).encloses(edge.well):
			edge.reason = "超出支撐樓面"
		if kind!=RAMP and not f.shaft.grow(EPS).encloses(edge.well):
			edge.reason = "井道空間不足"
		if f.equipment.intersects(edge.well) or f.service.intersects(edge.well):
			edge.reason = "設備或維修縫衝突"
		if f.debris.has_area() and f.debris.intersects(edge.well): edge.damage = true
	if edge.reason!="": return edge
	_approach(edge,a,left,bay.end.y-turn*.5,false)
	if kind==LADDER:
		near_z -= .36
		var steps := ceili(rise/.3)
		_flight(edge,_point(left,a.y,near_z),_point(left,b.y,near_z),steps)
	else:
		var far_z := bay.position.y+turn
		var run := near_z-far_z
		var cap := floorf(run/TREAD)*RISER if kind==STAIR else run*GRADE
		if cap<=0.:
			edge.reason = "轉折平台空間不足"
			return edge
		var count := 2*maxi(1,ceili(rise/(cap*2.)-.0001))
		var step_count := ceili(rise/count/RISER-.0001) if kind==STAIR else 0
		edge.grade = rise/(count*run)
		edge.headroom = minf(edge.headroom,2.*rise/count-Space.SLAB)
		if kind==RAMP and edge.grade>GRADE+EPS: edge.reason = "坡度過陡"
		if kind==STAIR and (run/step_count<TREAD-EPS or rise/count/step_count>RISER+EPS):
			edge.reason = "踏步超限"
		for j in count:
			var back := j%2==1
			var x := right if back else left
			var top := a.y+rise*(j+1)/count
			var start := _point(x,a.y+rise*j/count,far_z if back else near_z)
			var finish := _point(x,top,near_z if back else far_z)
			_flight(edge,start,finish,step_count)
			if j==count-1: break
			var z := near_z if back else bay.position.y
			_pad(edge,Rect2(bay.position.x,z,bay.size.x,turn),top)
			edge.path.append(_point(x,top,z+turn*.5))
			edge.path.append(_point(left if back else right,top,z+turn*.5))
	_approach(edge,b,right,bay.end.y-turn*.5,true)
	return edge


func _flight(edge: Link, a: Vector3, b: Vector3, steps: int) -> void:
	edge.flights.append(Flight.new(a,b,steps))
	edge.path.append(a)
	edge.path.append(b)


# Start and end every edge at the intersection of the hall and cross passage.
func _approach(edge: Link, f: Space.Floor, lane: float, pad: float, reverse: bool) -> void:
	var cross := _local(f.routes[1])
	var hall := _local(f.routes[0])
	var bridge := _local(f.routes[2])
	var x := lane if edge.kind==RAMP else bridge.get_center().x
	var z := cross.get_center().y
	var points := PackedVector3Array([_point(hall.get_center().x,f.y,z)])
	if absf(x-hall.get_center().x)>EPS: points.append(_point(x,f.y,z))
	points.append(_point(x,f.y,pad))
	if absf(x-lane)>EPS: points.append(_point(lane,f.y,pad))
	if reverse: points.reverse()
	edge.path.append_array(points)
	if not hall.grow(EPS).intersects(cross) or (edge.kind!=RAMP and not cross.grow(EPS).intersects(bridge)):
		edge.reason = "主通道未接合"
	if edge.kind!=RAMP and not f.routes[2].grow(EPS).intersects(f.shaft):
		edge.reason = "井道未接合"
	if edge.kind==RAMP and not f.routes[1].grow(EPS).intersects(edge.well):
		edge.reason = "坡道未接合"
	edge.width = minf(edge.width,minf(cross.size.y,hall.size.x))
	if edge.kind!=RAMP: edge.width = minf(edge.width,bridge.size.x)
	for j in points.size()-1:
		var a := Vector2(points[j].x,points[j].z)
		var b := Vector2(points[j+1].x,points[j+1].z)
		var clear := Rect2(a,b-a).abs().grow(edge.width*.5-EPS)
		if f.equipment.intersects(clear) or f.service.intersects(clear):
			edge.reason = "通道被占用"
		if f.debris.has_area() and f.debris.intersects(clear): edge.damage = true


func route(from: int, to: int, profile: int, after: bool) -> Dictionary:
	var path := PackedVector3Array()
	var used: Array[Link] = []
	var direction := signi(to-from)
	if after and plot.collapsed: return {"reason":"樓板坍塌"}
	if mini(from,to)<0 or maxi(from,to)>links.size(): return {"reason":"樓層不存在"}
	if direction==0: return {"reason":"","path":path,"edges":used}
	for n in range(from,to,direction):
		var i := mini(n,n+direction)
		var chosen: Link
		var why := ""
		for edge: Link in links[i]:
			var problem := edge.blocked(profile,after)
			if problem=="":
				chosen = edge
				break
			if why=="": why = problem
		if not chosen: return {"reason":"%02d–%02d F  %s"%[i+1,i+2,why],"edges":used}
		used.append(chosen)
		var part := chosen.points(direction<0)
		if not path.is_empty():
			if path[-1].distance_to(part[0])>EPS: return {"reason":"通道端點錯位"}
			# Consecutive flights often share an apron. Avoid walking out to
			# the hall and retracing the exact same approach on every landing.
			while part.size()>1 and path.size()>1 and part[1]==path[-2]:
				path.resize(path.size()-1)
				part.remove_at(0)
			part.remove_at(0)
		path.append_array(part)
	# A journey to or from the ground floor includes the entrance hall.
	if from==0 or to==0:
		var entrance := plot.floors[0].entry
		var hall := plot.floors[0].routes[0].grow(EPS)
		if not hall.has_point(Vector2(entrance.x,entrance.z)): return {"reason":"入口未接合"}
		if from==0: path.insert(0,entrance)
		else: path.append(entrance)
	return {"reason":"","path":path,"edges":used}
