extends RefCounted
## Absolute X remains int64. Physics operates in metres relative to the chunk corner.
const Routes := preload("res://scripts/world/ring/deck_routes.gd")
const Walk := preload("res://scripts/world/ring/foot_route.gd")
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const Space := Routes.Space
const Volume := Space.Volume
const Ring := Volume.Ring
const History := Space.History
const Parks := preload("res://scripts/world/ring/park_plan.gd")
const SIDE := 4
const RADIUS := 100.
var chunk: Ring.Chunk
var x: int
var z: int
var target: Vector2
var key: Vector3i
var history: History
var terrain: Terrain
var region: Rect2
var climate: int
var window: Dictionary[Vector3i,Routes] = {}
var spawn := Vector3.INF
var on_deck := false
# A player-picked deck must never fall through to terrain or a neighbouring bay.
var deck_only := false
# A live pick also supplies the exact position within this 4096 m plan.
var preferred_spot := Vector3.INF
var outlook := Vector2.ZERO
var regard := Vector3.INF # Something to look up at on arrival, within the plan.
var ledges := PackedVector3Array()
var vista := false # Came for the view: look down at it, with or without a door within a walk.
# Only a lower bound is known during the background survey. Once landed,
# shelter is the measured walk to the door, not the as-the-crow-flies estimate.
var estimate := INF
var shelter := INF
var shelter_plot: Space.Plot
var shelter_path := PackedVector3Array()


static func generate(value: int, cx: int, cz: int) -> Dictionary:
	var plan := History.Plan.new(Volume.new(Ring.new(value),cx,cz))
	var graphs := {}
	for i in 4: graphs[i] = Space.Net.new(plan,i)
	var surface := Terrain.new(plan.volume,Terrain.sample_corners(plan.volume))
	return {"history":History.new(Space.City.new(plan,graphs),graphs),"terrain":surface}


# Index into WorldHistory.REGIONS from one RingWorld sample.
static func climate_of(env: PackedFloat32Array) -> int:
	return 0 if env[1]<4. else (2 if env[2]>68. else (3 if env[2]<29. else 1))


func _init(value: int, along: int, across: int, patch: Dictionary = {}, level := -1) -> void:
	x = Ring.along(along)
	z = Ring.across(across)
	chunk = Ring.Chunk.new(value,x,z,Volume.SPAN)
	target = Vector2(x-chunk.start_x,z-chunk.start_z)
	if patch.is_empty(): patch = generate(value,chunk.center_x(),chunk.center_z())
	history = patch.history
	terrain = patch.terrain
	var volume := history.city.plan.volume
	var env := volume.data.sample_at(x,z)
	climate = climate_of(env)
	var cell := Vector2i(target/Volume.BAY).clampi(0,Volume.SIDE-1)
	var origin := (cell-Vector2i.ONE*(SIDE>>1)).clampi(0,Volume.SIDE-SIDE)
	region = Rect2(Vector2(origin)*Volume.BAY,Vector2.ONE*(SIDE*Volume.BAY))
	key = Vector3i(cell.x,roundi(terrain.height(target.x,target.y)),cell.y)
	for y in volume.cell_at(cell.x,cell.y).floors:
		var at := Vector3i(cell.x,y,cell.y)
		if not history.fallen.has(at) and y>key.y and (level==-1 or level==y):
			key = at
			on_deck = true
	for dz in SIDE:
		for dx in SIDE:
			var k := Vector3i(origin.x+dx,key.y,origin.y+dz)
			window[k] = Routes.new(Space.new(history,k))


func doors() -> Array[Space.Plot]:
	var result: Array[Space.Plot] = []
	for net: Routes in window.values():
		if not net.deck.empty_reason(true).is_empty(): continue
		for plot in net.deck.plots:
			if plot.collapsed or plot.floors.is_empty(): continue
			if plot.floors[0].entry.is_finite() and plot.site.entry.y==key.y:
				result.append(plot)
	return result


func survey_shelter() -> void:
	estimate = INF
	for plot in doors():
		for p in ledges: estimate = minf(estimate,p.distance_to(plot.site.entry))


# Pair each live doorway with the safe feet, after the view and landing tests.
func approaches() -> Array:
	var options := []
	for plot in doors():
		for p in ledges if outlook!=Vector2.ZERO else PackedVector3Array([spawn]):
			var distance := p.distance_to(plot.site.entry)
			if distance<=Walk.LIMIT: options.append([distance,p,plot])
	options.sort_custom(func(a,b): return a[0]<b[0])
	return options


func try_walk(route: Walk, foot: Vector3, plot: Space.Plot) -> void:
	var door := plot.site.entry
	var out := Vector3(plot.direction.x,0,plot.direction.y)
	var porch := door+out*4.
	var inside := door-out*2.
	if not route.walkable(porch,inside): return
	var path := route.find(foot,porch)
	if path.is_empty(): return
	path[0] = foot
	path.append(door)
	var distance := Walk.metres(path)
	if distance>=shelter or distance>Walk.LIMIT: return
	path.append(inside)
	shelter = distance
	shelter_path = path
	shelter_plot = plot
	if outlook!=Vector2.ZERO:
		_stand(foot)


func _stand(foot: Vector3) -> void:
	spawn = foot
	target = Vector2(foot.x,foot.z)
	x = chunk.start_x+roundi(foot.x)
	z = chunk.start_z+roundi(foot.z)


func choose(space: PhysicsDirectSpaceState3D, rng: RandomNumberGenerator) -> bool:
	shelter = INF
	shelter_plot = null
	shelter_path.clear()
	var capsule := CapsuleShape3D.new()
	capsule.radius = .42
	capsule.height = 2.35
	if deck_only:
		spawn = Vector3.INF
		return on_deck and _choose_deck(space,rng,capsule)
	var interior := region.grow(-5.)
	if outlook!=Vector2.ZERO:
		var forward := Vector3(outlook.x,0,outlook.y)
		var safe := PackedVector3Array()
		for p in ledges:
			if not interior.has_point(Vector2(p.x,p.z)): continue
			var foot := landing(space,p+Vector3.UP*2.6,p.y-1.,capsule,Vector3.UP*1.175)
			if not foot.is_finite() or absf(foot.y-p.y)>.45: continue
			var eye := foot+Vector3.UP*1.55
			var ray := PhysicsRayQueryParameters3D.create(eye,eye+forward*260.,1)
			ray.hit_from_inside = true
			if not space.intersect_ray(ray).is_empty(): continue
			ray.to = eye-forward*4.+Vector3.UP
			if not space.intersect_ray(ray).is_empty(): continue
			safe.append(foot)
		ledges = safe
		if vista and not safe.is_empty(): _stand(safe[0])
		return not safe.is_empty()
	# Sample the clicked slab first. An obstructed or fallen slab may have open ground below.
	for slab in [true,false]:
		if slab and not on_deck: continue
		for i in 192:
			var p := target+Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*RADIUS
			if not interior.has_point(p): continue
			if slab and Vector2i(p/Volume.BAY)!=Vector2i(key.x,key.z): continue
			var y := Parks.floor_at(history.city.plan.volume,key,Vector3(p.x,0,p.y)) if slab else terrain.height(p.x,p.y)
			if is_nan(y): continue
			var foot := landing(space,Vector3(p.x,y+2.6,p.y),y-1.,capsule,Vector3.UP*1.175)
			if foot.is_finite() and absf(foot.y-y)<.45:
				spawn = foot
				return true
	return false


func _choose_deck(space: PhysicsDirectSpaceState3D, rng: RandomNumberGenerator, capsule: Shape3D) -> bool:
	var deck := window[key].deck
	if not deck.record or history.fallen.has(key): return false
	var centre := history.built_roads.position(key)
	var roads := deck.roads.filter(func(road): return not road.broken)
	# Without a street of the plan, along one that grew.
	var lanes := []
	var streets := [] # The ones that may stand higher than the deck.
	if (preferred_spot.is_finite() or roads.is_empty()) and not history.city.grown.around(key).is_empty(): streets = history.city.grown.slice(history.city,key).roads
	if roads.is_empty() and not streets.is_empty():
		var bay := Rect2(Vector2(key.x,key.z)*Volume.BAY,Vector2.ONE*Volume.BAY).grow(-6.)
		for road in streets:
			if road.half<1.4: continue
			for i in range(1,road.line.size()):
				if bay.has_point(road.line[i-1]) and bay.has_point(road.line[i]): lanes.append([road.line[i-1],road.line[i],road.half])
	var roadside := 48 if not roads.is_empty() or not lanes.is_empty() else 0
	# Try the live position before consuming any of the normal random draws.
	for i in range(-1 if preferred_spot.is_finite() else 0,roadside+96):
		var p := centre
		if i<0:
			p = Vector3(preferred_spot.x,key.y,preferred_spot.z)
			p.y += Weave.height_at(streets,Vector2(p.x,p.z))
		elif i<roadside and roads.is_empty():
			var leg: Array = lanes[rng.randi_range(0,lanes.size()-1)]
			var aside: Vector2 = (leg[1]-leg[0]).orthogonal().normalized()*(leg[2]-.8)*(1. if rng.randf()<.5 else -1.)
			var spot: Vector2 = leg[0].lerp(leg[1],rng.randf())+aside
			p = Vector3(spot.x,centre.y,spot.y)
		elif i<roadside:
			var d: Vector3i = roads[rng.randi_range(0,roads.size()-1)].direction
			var axis := Vector3(d)
			var offset := history.built_roads.half_width(key,d)+rng.randf_range(1.,3.)
			var side := 1. if rng.randf()<.5 else -1.
			p += axis*rng.randf_range(28.,84.)+Vector3.UP.cross(axis)*offset*side
		else:
			p += Vector3.FORWARD.rotated(Vector3.UP,rng.randf()*TAU)*sqrt(rng.randf())*56.
		if not history.city.plan.volume.contains_deck_xz(key,p): continue
		var indoors := false
		for plot in deck.plots:
			if plot.site.bounds.grow(.6).has_point(p+Vector3.UP):
				indoors = true
				break
		if indoors: continue
		# Only a park lowers it. A lane of the old quarter may have raised it.
		p.y += Parks.floor_at(history.city.plan.volume,key,p)-key.y
		if is_nan(p.y): continue
		var foot := landing(space,p+Vector3.UP*2.6,p.y-1.,capsule,Vector3.UP*1.175)
		if foot.is_finite() and absf(foot.y-p.y)<.45:
			spawn = foot
			return true
	return false


static func landing(space: PhysicsDirectSpaceState3D, at: Vector3, bottom: float, shape: Shape3D, offset: Vector3) -> Vector3:
	var query := PhysicsRayQueryParameters3D.create(at,Vector3(at.x,bottom,at.z),1)
	query.hit_from_inside = true
	var hit := space.intersect_ray(query)
	if hit.is_empty() or hit.normal.y<.75: return Vector3.INF
	var foot: Vector3 = hit.position+Vector3.UP*.055
	var test := PhysicsShapeQueryParameters3D.new()
	test.shape = shape
	test.transform = Transform3D(Basis.IDENTITY,foot+offset)
	test.collision_mask = 1
	if not space.intersect_shape(test,1).is_empty(): return Vector3.INF
	for dir in [Vector3.RIGHT,Vector3.LEFT,Vector3.BACK,Vector3.FORWARD]:
		query.from = foot+dir*.23+Vector3.UP*.2
		query.to = query.from-Vector3.UP*.5
		var support := space.intersect_ray(query)
		if support.is_empty() or support.normal.y<.75: return Vector3.INF
	return foot
