extends "res://scripts/assets/street.gd"
## What people left along the lanes of an old quarter. Metres and axes as in
## street_life.gd, but the kerbs run at any angle.
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Life := preload("res://scripts/world/ring/street_life.gd")
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const DOORSTEP := [BINS,PARCELS,BENCH,VENDOR,BINS,PARCELS]
# What stands in a small square, by its use: where, from -1 to 1 along its lane
# and away from it, and which way it looks.
const YARDS := [
	[[BENCH,0.,-.42,0.],[BENCH,0.,.42,2.],[BENCH,-.32,0.,1.],[BENCH,.32,0.,3.],[BINS,.86,-.84,0.]],
	[[VENDOR,-.62,-.9,0.],[VENDOR,-.42,-.9,0.],[PARCELS,.55,-.8,0.],[PARCELS,.78,-.5,3.],[BENCH,.1,-.1,0.],[VAN,.35,.45,1.]],
	[[BENCH,-.2,-.86,0.],[BENCH,.2,-.86,0.],[BINS,.88,.1,3.],[BENCH,-.88,.15,1.],[CAR,.45,.3,1.]]
]
var props: Array = []
var _doors: Array[Rect2] = [] # Ways to the large buildings, and what else has to stay free.


func _init(plan: Plan, history: Plan.Space.History, after: bool, plots := []) -> void:
	if not plan.grown: return
	for plot in plots: _doors.append(plot.approach.grow(.85))
	for home in plan.homes:
		if home.enters(): _doors.append(_step(home))
	for lot in plan.lots: _doors.append(Weave.bounds(lot.ring(.8)))
	var rng := RandomNumberGenerator.new()
	for home in plan.homes:
		if home.row or home.rank>Weave.Class.ALLEY or home.style==Plan.DEPOT or not home.level: continue
		rng.seed = hash([home.name,"doorstep"])
		if rng.randf()>.42: continue
		var kind: int = DOORSTEP[rng.randi_range(0,DOORSTEP.size()-1)]
		if kind==PARCELS and not after: continue
		var size: Vector3 = SIZES[kind]
		var side := 1. if rng.randf()<.5 else -1.
		if home.enters() and home.turn==0: side = -1.
		var p := home.frame*Vector3(side*(home.size.x*.5-size.x*.5-.1),0,home.size.z*.5+size.z*.5+.06)
		_put(plan,history,after,kind,p,home.frame.basis.z,rng.randi_range(0,4))
	for yard in plan.grown.yards:
		if _bay(yard.center)!=Vector2i(plan._key.x,plan._key.z): continue
		rng.seed = yard.name
		var front := Vector3(yard.front.x,0,yard.front.y)
		var across := Vector3.UP.cross(front)
		for one: Array in YARDS[yard.use]:
			var ink := rng.randi_range(0,4)
			if not after and one[0] in [PARCELS,CAR,VAN]: continue
			var at: Vector3 = Vector3(yard.center.x,plan._key.y+.02,yard.center.y)+across*one[1]*yard.half.x+front*one[2]*yard.half.y
			_put(plan,history,after,one[0],at,front.rotated(Vector3.UP,one[3]*PI*.5+rng.randf_range(-.05,.05)).normalized(),ink)
	for road in plan.grown.roads:
		if road.given or road.rank>Weave.Class.LANE or road.rank<Weave.Class.STREET or road.half<3.6: continue
		var length := 0.
		for i in road.line.size()-1: length += road.line[i].distance_to(road.line[i+1])
		rng.seed = hash([road.name,"parked"])
		var s := road.clear.x+rng.randf_range(6.,40.)
		while s<length-road.clear.y-6.:
			var spot := Weave.along(road.line,s)
			var side := 1. if rng.randf()<.5 else -1.
			var out := Vector2(-spot[1].y,spot[1].x)*side
			var kind := VAN if rng.randf()<.25 else CAR
			var front := Vector3(-out.x,0,-out.y).rotated(Vector3.UP,rng.randf_range(-.1,.1))
			var at: Vector2 = spot[0]+out*(road.half-1.25)
			var ink := rng.randi_range(0,4)
			if _bay(at)==Vector2i(plan._key.x,plan._key.z) and after: _put(plan,history,after,kind,Vector3(at.x,plan._key.y+.04,at.y),front,ink,road)
			s += rng.randf_range(38.,110.)


# Where people step out of a house.
static func _step(home: Plan.Home) -> Rect2:
	return Weave.bounds(home.doorstep(1.2))


static func _bay(p: Vector2) -> Vector2i: return Vector2i((p/Weave.BAY).floor())


func _put(plan: Plan,history: Plan.Space.History,after: bool,kind: int,p: Vector3,front: Vector3,variant: int,own: Weave.Road = null) -> void:
	var size: Vector3 = SIZES[kind]
	var axes := Basis(Vector3.UP.cross(front),Vector3.UP,front)
	var ring := PackedVector2Array()
	for q: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		var v := p+axes*Vector3(q.x*size.x*.5,0,q.y*size.z*.5)
		ring.append(Vector2(v.x,v.z))
	var area := Weave.bounds(ring)
	if after and not plan.stands(ring,area,history): return
	for door in _doors: if door.intersects(area): return
	for pole in plan.poles: if area.grow(.5).has_point(pole.at): return
	for home in plan.homes: if home.area.intersects(area) and not Weave.apart(ring,home.corners(),.02): return
	for road in plan.grown.roads:
		if road==own: continue
		var room := road.half+(2.5 if own else -.3)
		if not area.grow(2.6).intersects(road.area): continue
		for i in range(1,road.line.size()):
			var a := road.line[i-1]
			var b := road.line[i]
			if not area.grow(room).intersects(Rect2(a,Vector2.ZERO).expand(b)): continue
			for v in ring: if Geometry2D.get_closest_point_to_segment(v,a,b).distance_to(v)<room: return
	var prop := Life.Prop.new()
	prop.kind = kind
	prop.pose = Transform3D(axes,p)
	prop.area = area
	prop.variant = variant
	props.append(prop)
