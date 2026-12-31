extends SceneTree
## A traveller walks into the park beside automated factory 72 through every
## gate and the core door, along every way and over every bridge.
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Plan := preload("res://scripts/world/ring/park_plan.gd")
const Signs := preload("res://scripts/world/view/street_signs.gd")
const PACE := .12 # Metres in one step, 7 m/s at 60 Hz.
var failures := 0
var level := 1536
var plan: Plan
var stage := Stage.new()
var body := CharacterBody3D.new()
var stuck_at: Vector3
var hurdle := ""


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<60: push_error(label)
	failures += 1


func _initialize() -> void: run.call_deferred()


func run() -> void:
	plan = Plan.of(0)
	var bays: Array[Vector2i] = [Vector2i(2,8),Vector2i(6,10)]
	for c in plan.cells: bays.append(c)
	for z in range(9,15): bays.append(Vector2i(1,z))
	var a := Stage.Grid.Arrival.new(114514,-96256,59392)
	build(a,bays)
	await walk(a.history)
	print("PARK WALK ","FAIL %d"%failures if failures else "OK")
	quit(1 if failures else 0)


func build(a, bays: Array[Vector2i]) -> void:
	var patch := Stage.Deck.Ground.new()
	patch.update_patch(a.terrain,a.region)
	stage.build_patch(a.history,patch,{},a.key,true)
	patch.free()
	root.add_child(stage)
	stage.set_process(false)
	for c in bays:
		if not a.history.city.plan.parcels.has(Vector3i(c.x,level,c.y)): continue
		stage._attach(c,Stage.Routes.new(Stage.Space.new(a.history,Vector3i(c.x,level,c.y))),level,Stage.Bay.Detail.NEAR)
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = .24
	shape.shape.height = 1.7
	shape.position.y = .85
	body.add_child(shape)
	body.floor_snap_length = .28
	body.floor_max_angle = .872665
	root.add_child(body)
	print("built ",Time.get_ticks_msec())


func walk(history) -> void:
	for i in 3: await physics_frame
	_floor()
	_gates()
	_door()
	_ways()
	if plan.site.has("lake"): _lake()
	_storey(history)
	print("walked ",Time.get_ticks_msec())


func ground(p: Vector2) -> float: return level+plan.ground(plan.bay_at(p)).height(p)


# What a foot finds there.
func top(p: Vector2) -> float:
	var hit := ray(Vector3(p.x,level+2.,p.y),Vector3(p.x,level-20.,p.y))
	return hit.position.y if hit else -INF


func ray(from: Vector3, to: Vector3) -> Dictionary:
	return root.world_3d.direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,to))


# No hole anywhere, joints included: what lies below a point is the soil or stands on it.
func _floor() -> void:
	var rays := 0
	for c in plan.cells:
		for j in 65:
			for i in 65:
				var p := Vector2(c)*256.+Vector2(minf(i*4.,255.99),minf(j*4.,255.99))
				if plan.bay_at(p)!=c: continue
				var g := plan.ground(c)
				if g.read(g.core,p)<1. or g.read(g.d,p)<1.: continue
				var y := ground(p)
				var hit := ray(Vector3(p.x,y+60.,p.y),Vector3(p.x,y-30.,p.y))
				rays += 1
				check(not hit.is_empty() and hit.position.y>y-.35,"A hole at %s, soil %.2f, hit %s"%[p,y-level,hit.get("position")])
	print("rays ",rays)


## Walks a line. False once the traveller gets stuck or drops away from it.
func follow(points: PackedVector3Array, near := 2.5) -> bool:
	body.position = points[0]+Vector3.UP*.4
	body.velocity = Vector3.ZERO
	hurdle = "off the line"
	var fall := 0.
	for i in range(1,points.size()):
		var q := points[i]
		var limit := int(Vector2(q.x-body.position.x,q.z-body.position.z).length()/PACE*2.)+40
		while limit>0:
			var v := Vector2(q.x-body.position.x,q.z-body.position.z)
			if v.length()<.5: break
			v = v.normalized()*PACE*60.
			fall = .05 if body.is_on_floor() else fall+9.8/60.
			body.velocity = Vector3(v.x,-fall,v.y)
			body.move_and_slide()
			limit -= 1
		stuck_at = body.position
		if limit<=0:
			var hit := body.get_last_slide_collision()
			if hit:
				var shape: CollisionShape3D = hit.get_collider_shape()
				hurdle = "%s at %s, normal %s"%[shape.shape.size if shape.shape is BoxShape3D else shape.shape,shape.global_position-Vector3.UP*level,hit.get_normal()]
		if limit<=0 or absf(body.position.y-q.y)>near: return false
	return true


# Whether there is a floor on the other side.
func beyond(_gate) -> bool: return true


func _gates() -> void:
	for g in plan.gates:
		var line := PackedVector3Array()
		for k in range(-6 if beyond(g) else 0,14): # A stream runs further in behind one of them.
			var p := g.at+g.dir*k
			line.append(Vector3(p.x,level if k<1 else top(p),p.y))
		check(follow(line),"Gate %s stops at %s: %s"%[g.at,stuck_at,hurdle])
		line.reverse()
		check(follow(line),"The way out of gate %s stops at %s: %s"%[g.at,stuck_at,hurdle])


func _door() -> void:
	for door: Array in plan.site.doors:
		var line := PackedVector3Array()
		for k in range(0,40):
			var p: Vector2 = door[0]+door[1]*(60.+k)
			line.append(Vector3(p.x,level if k<16 else top(p),p.y))
		check(follow(line),"The core door at %s stops at %s: %s"%[door[0],stuck_at,hurdle])


func _ways() -> void:
	var length := 0.
	var bridges := 0
	for n in plan.ways.size():
		var way := plan.ways[n]
		for back in [false,true]:
			var line := PackedVector3Array()
			for i in way.p.size():
				# A way ends in front of the basin in the middle of the plaza.
				if plan.places.any(func(q: Plan.Place) -> bool: return q.kind=="plaza" and q.at.distance_to(way.p[i])<8.): continue
				line.append(Vector3(way.p[i].x,level+way.y[i],way.p[i].y))
			if back: line.reverse()
			if not follow(line):
				check(false,"Way %d (kind %d, %s) stops at %s of %s to %s: %s"%[n,way.kind,"back" if back else "out",stuck_at-Vector3.UP*level,line[0],line[-1],hurdle])
		for i in range(1,way.p.size()): length += way.p[i].distance_to(way.p[i-1])
		bridges += way.spans.size()
	print("walked %.1f km of ways both ways, %d bridges"%[length/1000.,bridges])


# Wading ends before the deep of the lake.
func _lake() -> void:
	var c: Vector2 = plan.site.lake.at
	for k in 24:
		var dir := Vector2.from_angle(k*TAU/24.)
		var p := c
		while plan.lake_at(p.x,p.y)<4.: p += dir
		var line := PackedVector3Array([Vector3(p.x,ground(p)+.3,p.y),Vector3(c.x,level-6.,c.y)])
		follow(line,99.)
		check(stuck_at.y>level+plan.site.lake.level-1.5,"The lake drowns at %s"%stuck_at)


func dry_places() -> Array[Vector2]: return [Vector2(700,2700),Vector2(1010,3680),Vector2(1300,3000)]


# Whoever stands on the soil is on the storey of the park, in the open air.
func _storey(history) -> void:
	var volume = history.city.plan.volume
	for p in dry_places():
		var c := plan.bay_at(p)
		var key := Vector3i(c.x,level,c.y)
		var foot := Vector3(p.x,Plan.floor_at(volume,key,Vector3(p.x,0,p.y)),p.y)
		check(absf(foot.y-top(p))<.35,"Another floor at %s: %.2f, %.2f"%[p,foot.y,top(p)])
		var deck := Signs.standing_deck(stage,foot)
		check(deck and deck.key==key,"No storey at %s"%foot)
		check(stage.prepare_landing(foot),"No landing at %s"%foot)
