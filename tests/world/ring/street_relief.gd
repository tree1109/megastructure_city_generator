extends SceneTree
## Old streets that stand higher than their deck, and streets of the plan that
## sank into it: what the data promises, and a body that walks along both.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Quarter := preload("res://scripts/world/ring/skyline_quarter.gd")
const Raised := preload("res://scripts/world/view/raised_street.gd")
const Broken := preload("res://scripts/world/view/street_break_view.gd")
const Breaks := Bay.StreetPlan.Breaks
const Weave := Bay.Space.City.Grown.Weave
const Metro := preload("res://scripts/world/ring/metro.gd")
const V := Bay.Volume
var failures := 0
var data: Dictionary


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void: run.call_deferred()


func run() -> void:
	var usual := Bay.Space.City.Grown.enabled()
	Bay.Space.City.Grown.enable(true)
	for place: Array in [[61223,2359296,-131072,1136],[114514,2004992,-489472,992]]:
		data = Arrival.generate(place[0],place[1],place[2])
		var walks := raised(place[3])
		sunk()
		await visit(walks)
	Bay.Space.City.Grown.enable(usual)
	print("Street relief failures: ",failures)
	quit(int(failures>0))


# Returns bays with raised streets that lie on them as a whole.
func raised(level: int) -> Dictionary:
	var city: Bay.Space.City = data.history.city
	var found := {}
	var count := [0,0]
	var high := 0
	for field in city.grown.fields.values():
		if field.key.y!=level: continue
		var weave := city.grown.weave(city,field)
		var again := Weave.new(city,field.key,field.kind,field.at,field.seed_id,field.closed)
		check(weave.digest()==again.digest(),"The same once more at %s"%field.key)
		var sides := []
		for road in weave.roads:
			if road.climb.is_empty(): continue
			check(road.rank in [Weave.Class.ALLEY,Weave.Class.WALK] and not road.given,"A main street stays down")
			count[int(road.stairs)] += 1
			var last := 0.
			for i in range(1,road.line.size()): last += road.line[i].distance_to(road.line[i-1])
			check((road.climb[0].y==0. or road.tip<0) and (road.climb[-1].y==0. or road.tip>0),"Both ends come down")
			check(road.climb[0].x>=0. and road.climb[-1].x<=last+.01,"Not beyond the street")
			for i in range(1,road.climb.size()):
				var d := road.climb[i]-road.climb[i-1]
				check(d.x>0.,"Forward along the street")
				check(absf(d.y)/d.x<=(.501 if road.stairs else .1001),"Too steep %s"%road.climb)
				if road.stairs: check(absf(d.y/Weave.RISER-roundf(d.y/Weave.RISER))<.01,"Whole steps")
			for s in range(int(road.climb[0].x)+1,int(road.climb[-1].x)):
				var spot := Weave.along(road.line,s)
				for v: float in [-1.,0.,1.]:
					var p := spot[0]+spot[1].orthogonal()*v*road.body()
					for other in weave.roads:
						if other==road or not other.area.has_point(p): continue
						check(Weave.beside(other.line,p).y>other.half,"A raised street over another one at %s"%p)
			var bay := Vector2i((Weave.along(road.line,last*.5)[0]/V.BAY).floor())
			var key := Vector3i(bay.x,level,bay.y)
			if Rect2(Vector2(bay)*V.BAY,Vector2.ONE*V.BAY).grow(-5.).encloses(road.area): found.get_or_add(key,[]).append(road)
			sides.append(road)
		for house in weave.houses:
			if house.base==0.: continue
			high += 1
			check(house.road in sides and house.row==0,"Only along a raised street")
			if not house.free: continue
			var door: float = Weave.beside(house.road.line,house.center+house.front.orthogonal()*house.half.x*Weave.DOOR+house.front*house.half.y).x
			check(absf(house.road.height(door)-house.base)<.12,"A door %.2f m off the street"%absf(house.road.height(door)-house.base))
	print("raised: ramps ",count[0]," stairs ",count[1]," houses ",high)
	check(count[0]>10 and count[1]>30,"Enough of both")
	return found


func sunk() -> void:
	var h: Arrival.History = data.history
	var city := h.city
	var pits := 0
	check(Breaks.DEEP+.6<-Metro.ROOF-.3,"Above the tunnels")
	for key: Vector3i in city.plan.parcels:
		var breaks := Breaks.new(h,key)
		for pit in breaks.pits:
			pits += 1
			var bay := Rect2(key.x*V.BAY,key.z*V.BAY,V.BAY,V.BAY)
			check(bay.grow(-10.).encloses(pit.area),"All of it on one deck")
			var slab := Bay.Terrace.new(city,key,h)
			for x: float in [-1.,1.]: for z: float in [-1.,1.]: check(Geometry2D.is_point_in_polygon(pit.at(x*(pit.half.x+4.),z*(pit.half.y+1.)),slab.plan),"On what is left of %s"%key)
			check(slab.openings.is_empty(),"Beside an opening")
			for site in city.sites_at.get(key,[]): check(not Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z).intersects(pit.area),"A building over a pit")
			var c: Vector3 = h.built_roads.position(key)
			var on := (pit.center-Vector2(c.x,c.z)).abs()
			check(minf(on.x,on.y)<=5.5,"In the carriageway")
	print("sunk: ",pits)
	check(pits>30,"Some sank")


func visit(walks: Dictionary) -> void:
	var h: Arrival.History = data.history
	var order := walks.keys().filter(func(key: Vector3i) -> bool: return h.decks.has(key) and not h.fallen.has(key) and Rect2i(0,0,16,16).has_point(Vector2i(key.x,key.z)))
	order.sort_custom(func(a,b): return walks[a].size()>walks[b].size() or (walks[a].size()==walks[b].size() and a<b))
	var ways := 0
	var doors := 0
	for key: Vector3i in order.slice(0,3):
		var bay := await build(key)
		var infill = bay.layers[key.y].infill
		for road: Weave.Road in walks[key]:
			var line := road.risen()
			if not infill.whole and Geometry2D.intersect_polyline_with_polygon(line,infill.ground).size()!=1: continue
			var route := PackedVector3Array()
			var from := maxf(road.climb[0].x-1.,0.)
			var to := road.climb[-1].x+(1. if road.tip<1 else 0.)
			var n := ceili((to-from)/1.5)
			for i in n+1:
				var s := lerpf(from,to,float(i)/n)
				var p := Weave.along(road.line,s)[0]
				route.append(Vector3(p.x,key.y+road.height(s),p.y))
			ways += 1
			check(await walk(bay,route),"Up and down %s %s"%[key,route[0]])
			# Back up at the end where it is high, then to the doors.
			for home in infill.homes:
				if not home.enters() or home.base<.4 or home.rank!=road.rank or home.row: continue
				var step: Vector3 = home.gate()*Vector3(0.,0.,.7)
				var near := Weave.beside(road.line,Vector2(step.x,step.z))
				if near.y>road.body()+1.2 or absf(road.height(near.x)-home.base)>.15: continue
				var p := Weave.along(road.line,near.x)[0]
				doors += 1
				check(await walk(bay,PackedVector3Array([Vector3(p.x,key.y+road.height(near.x),p.y),step])),"To a door at %s"%step)
		bay.free()
	print("walked ",ways," streets and to ",doors," doors")
	check(ways>5 and doors>3,"Something to walk")
	var seen := [0,0]
	for key: Vector3i in h.city.plan.parcels:
		var breaks := Breaks.new(h,key)
		if breaks.pits.is_empty() or seen[int(breaks.pits[0].bridge)]>1: continue
		var pit := breaks.pits[0]
		seen[int(pit.bridge)] += 1
		var bay := await build(key)
		var at := func(s: float,v: float,y: float) -> Vector3:
			var p := pit.at(s,v)
			return Vector3(p.x,key.y+y,p.y)
		var x := pit.half.x
		if pit.bridge: check(await walk(bay,PackedVector3Array([at.call(-x-6.,0.,0.),at.call(-x-1.,0.,.2),at.call(0.,0.,.2),at.call(x+1.,0.,.2),at.call(x+6.,0.,0.)])),"Over the bridge at %s"%key)
		var v := pit.half.y-.75
		check(await walk(bay,PackedVector3Array([at.call(x-2.2,v,-Breaks.DEEP+.6),at.call(0.,v,-1.5),at.call(-x+.5,v,-.1),at.call(-x-.9,v,0.)])),"Out of the pit at %s"%key)
		var space := bay.get_world_3d().direct_space_state
		for s: float in [-x-1.,x+1.]: check(not space.intersect_ray(PhysicsRayQueryParameters3D.create(at.call(s,v,.6),at.call(s,v,-1.),3)).is_empty(),"Ground before it")
		bay.free()
	check(seen[0]>0 and seen[1]>0,"Both kinds")


func build(key: Vector3i) -> Bay:
	var bay := Bay.new()
	var ground := Bay.Deck.Ground.new()
	ground.update_patch(data.terrain,Rect2(Vector2(key.x,key.z)*V.BAY,Vector2.ONE*V.BAY))
	bay.build_patch(data.history,ground,Bay.Routes.new(Bay.Space.new(data.history,key)),true,key.y)
	ground.free()
	root.add_child(bay)
	await physics_frame
	await physics_frame
	return bay


func walk(_bay: Bay,points: PackedVector3Array) -> bool:
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = .3
	shape.shape.height = 1.7
	shape.position.y = .85
	body.add_child(shape)
	body.floor_snap_length = .42
	root.add_child(body)
	body.position = points[0]+Vector3.UP*.2
	await physics_frame
	var ok := true
	for target in points:
		var budget := 40+ceili(body.position.distance_to(target)/.1)
		while Vector2(body.position.x-target.x,body.position.z-target.z).length()>.3 and budget>0:
			var d := (target-body.position)*Vector3(1,0,1)
			body.velocity = d.limit_length(.2)*Engine.physics_ticks_per_second-Vector3.UP*3.
			body.move_and_slide()
			body.apply_floor_snap()
			budget -= 1
		if budget<=0 or absf(body.position.y-target.y)>.45:
			print("Stopped at ",body.position," heading to ",target)
			ok = false
			break
	body.queue_free()
	return ok
