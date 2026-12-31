extends "res://scripts/assets/street.gd"
## Metric footprints. Local X follows the kerb, +Z faces the pedestrians.
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Pools := preload("res://scripts/assets/asset_pools.gd")
var _pools: Pools = Pools.snapshot()

class Prop:
	var kind: int
	var pose: Transform3D
	var area: Rect2
	var variant: int

var props: Array[Prop] = []
var _blocked: Array[Rect2] = []
var _random := RandomNumberGenerator.new()


func _init(plan: Plan, net: Plan.Routes, after: bool) -> void:
	if plan.density<=0.: return
	var deck := net.deck
	var c := deck.history.built_roads.position(deck.key)
	for plot in deck.plots: _blocked.append(plot.approach.grow(.85))
	for tree in plan._trees: _blocked.append(Rect2(tree.x-1.6,tree.z-1.6,3.2,3.2))
	for mouth in plan.mouths: _blocked.append(mouth.grow(3.4))
	# Every house has a door that somebody wants to get to.
	for home in plan.homes: if home.enters(): _blocked.append(Plan.City.Grown.Weave.bounds(home.doorstep()))
	for unit in plan.blocks: if unit.home.enters(): _blocked.append(Plan.City.Grown.Weave.bounds(unit.home.doorstep()))
	if plan.ways and plan.ways.tee:
		_blocked.append(Rect2(plan.ways.tee.p,Vector2.ZERO).grow(20.))
		for edge in plan.ways.edges:
			if edge.kind!=Plan.Ways.SPIRAL: continue
			for p in edge.points: _blocked.append(Rect2(p,Vector2.ZERO).grow(9.))
	# Keep stops at the foot of the buildings and wrecks in the parking
	# strip. The centre of the carriageway and every crossing stay clear.
	for road in deck.roads:
		if after and road.broken: continue
		var axis := Vector3(road.direction)
		var side := Vector3.UP.cross(axis)
		var half: float = deck.history.built_roads.half_width(deck.key,road.direction)
		# Nothing waits in the junction or on its rounded corners.
		var mouth: float = plan.ways.reach[road.direction].cuts.x if plan.ways.reach.has(road.direction) else 0.
		for sign_v: int in [-1,1]:
			var outward := side*sign_v
			_random.seed = hash([deck.id,road.id,sign_v,"stops"])
			var shelter := plan.density>.55
			for j in range(20,110,17):
				var u := j+_random.randf_range(-3.,3.)
				var p := c+axis*u
				if _random.randf()>.27+.64*plan.density: continue
				if u<mouth+2.5: continue
				var kind := SHELTER if shelter else _pools.pick("stop",_random)
				if _place(kind,p+outward*(half+2.85),-outward,plan):
					if kind==SHELTER: shelter = false
			if not after: continue
			_random.seed = hash([deck.id,road.id,sign_v,"evacuation"])
			for j in range(19,112,12):
				if _random.randf()>.08+.38*plan.density: continue
				var u := j+_random.randf_range(-3.,3.)
				if u<mouth+5.: continue
				var p := c+axis*u
				var kind := _pools.pick("freight" if plan._zone==Plan.Zones.INDUSTRY else "traffic",_random)
				var tilt := _random.randf_range(-.145,.145)
				_place(kind,p+outward*(half-2.05)+Vector3.UP*.04,outward.rotated(Vector3.UP,tilt),plan)
	# Back lanes get smaller objects only. Never narrow a pedestrian alley.
	for lane in plan.streets:
		var length := lane.b.distance_to(lane.a)
		if lane.width<Plan.LANE or length<22.: continue
		var dir := (lane.b-lane.a)/length
		_random.seed = hash([deck.id,lane.a-c,lane.b-c,"kerb"])
		for j in range(9,int(length)-7,16):
			if _random.randf()>.25+.65*plan.density: continue
			var normal := dir.cross(Vector3.UP)*(1. if _random.randi()%2 else -1.)
			var p := lane.a+dir*j-normal*(lane.width*.5-.72)
			var kind := _pools.pick("lane",_random)
			if kind==PARCELS and not after: continue
			_place(kind,p+Vector3.UP*.027,normal,plan,lane)
	if after: _close_kerbs(plan,deck,c)
	if plan.pits: props = props.filter(func(prop: Prop) -> bool: return not plan.over_pit(prop.area.grow(.6)))
	# Nor in the way of somebody who comes out between two houses.
	for lot in plan.lots:
		var ends: Rect2 = Plan.City.Grown.Weave.bounds(lot.ring(1.6))
		props = props.filter(func(prop: Prop) -> bool: return not prop.area.intersects(ends))
	# Nothing is left where the street sank.
	if plan.breaks and not plan.breaks.pits.is_empty(): props = props.filter(func(prop: Prop) -> bool: return not plan.breaks.crosses(prop.area))


# Barriers came last. They only take places nothing else has claimed, so the
# rest of the street stays as it was.
func _close_kerbs(plan: Plan, deck, c: Vector3) -> void:
	for road in deck.roads:
		if road.broken: continue
		var axis := Vector3(road.direction)
		var side := Vector3.UP.cross(axis)
		var half: float = deck.history.built_roads.half_width(deck.key,road.direction)
		var mouth: float = plan.ways.reach[road.direction].cuts.x if plan.ways.reach.has(road.direction) else 0.
		for sign_v: int in [-1,1]:
			_random.seed = hash([deck.id,road.id,sign_v,"barriers"])
			for j in range(16,112,16):
				var u := j+_random.randf_range(-4.,4.)
				var turn := _random.randf_range(-.2,.2)
				var facing := 1. if _random.randf()<.5 else -1.
				if _random.randf()>.10+.22*plan.density or u<mouth+4.: continue
				_place(BARRIER,c+axis*u+side*sign_v*(half-1.75)+Vector3.UP*.04,(axis*facing).rotated(Vector3.UP,turn),plan)


func _place(kind: int, p: Vector3, front: Vector3, plan: Plan, own: Plan.Street = null) -> bool:
	var axes := Basis(Vector3.UP.cross(front),Vector3.UP,front)
	var s: Vector3 = SIZES[kind]
	var extent := axes.x.abs()*s.x+axes.z.abs()*s.z
	var span := Vector2(extent.x,extent.z)
	var r := Rect2(Vector2(p.x,p.z)-span*.5,span)
	if plan._edge.crosses(plan._key,r): return false
	for reserved in _blocked:
		if reserved.intersects(r): return false
	for lane in plan.streets:
		if lane!=own and lane.bounds().grow(1.2).intersects(r): return false
	for unit in plan.blocks:
		var b := unit.box
		if Rect2(b.position.x,b.position.z,b.size.x,b.size.z).grow(.22).intersects(r): return false
	for home in plan.homes: if home.area.grow(.22).intersects(r): return false
	var prop := Prop.new()
	prop.kind = kind
	prop.pose = Transform3D(axes,p)
	prop.area = r
	prop.variant = _pools.pick("paint",_random) if kind in [CAR,VAN] else _random.randi_range(0,4)
	props.append(prop)
	_blocked.append(r.grow(.45))
	return true
