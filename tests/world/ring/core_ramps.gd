extends SceneTree
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Arrival := Stage.Grid.Arrival
const V := Arrival.Volume
const Ramp := V.Ramp
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const Utilities := preload("res://scripts/world/ring/core_utilities.gd")
const Net := Supports.Net
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<6: printerr(label)
	failures += 1


func walk(body: CharacterBody3D, path: PackedVector3Array) -> void:
	body.position = path[0]+Vector3.UP*.08
	body.floor_snap_length = .42
	var steps := 0
	for target in path:
		var d := (target-body.position)*Vector3(1,0,1)
		var budget := ceili(d.length()/.4)+12
		while d.length()>.15 and budget>0:
			body.velocity = d.limit_length(.5)*Engine.physics_ticks_per_second-Vector3.UP*3.
			body.move_and_slide()
			body.apply_floor_snap()
			d = (target-body.position)*Vector3(1,0,1)
			budget -= 1
			steps += 1
			if not body.is_on_floor():
				check(false,"Lost ground near %s heading to %s"%[body.position,target])
				return
		if budget<=0 or absf(body.position.y-target.y)>.25:
			check(false,"Stopped at %s heading to %s"%[body.position,target])
			return
	print("Traversed ",steps," steps to ",body.position)


func check_utilities(post: V.Core, frame: Supports, graphs: Dictionary) -> void:
	for kind in [Net.WATER,Net.POWER]:
		var net: Net = graphs[kind]
		var expected := {}
		var spans := 0
		for edge in net.edges:
			if edge.a.y==edge.b.y: continue
			# Independently decode the surveyed corner from the pipe route.
			var turn := edge.points[1]
			if Vector2i((Vector2(turn.x,turn.z)/V.BAY).round())!=post.cell: continue
			spans += 1
			for key: Vector3i in [edge.a,edge.b]:
				expected[key] = expected.get(key,0)+1
		check(frame.services.get(kind,{})==expected,"Link ends assigned to the actual shaft")
		var mains := 0
		var branches := 0
		for part in frame.parts:
			if not part.tube or part.ink!=(Utilities.MAIN if kind==Net.WATER else Utilities.CABLE): continue
			if part.solid:
				mains += 1
				var p := part.t.origin-post.center
				check(Vector2(p.x,p.z).length()<24. and part.t.basis.y.normalized()==Vector3.UP,"Mains in central well")
			else:
				branches += 1
				check(is_zero_approx(part.t.basis.y.y),"Horizontal branches clear the paths")
		var count := 1 if kind==Net.WATER else 3
		check(mains==spans*count and branches==expected.size()*count,"One bundle per link and one branch per landing")


func service_well() -> void:
	var h := Arrival.new(61223,2359680,-130432).history
	var post := h.city.plan.volume.cores[Vector2i(11,6)]
	var frame := Supports.new()
	# Even without a road, the shaft still carries both utility networks.
	frame.core(post,h.fallen,null,[],h.networks,true)
	check_utilities(post,frame,h.networks)
	check(frame.services.has(Net.POWER) and frame.services.get(Net.WATER,{}).size()>2,"Multiple utility branches without ramp stops")
	if not frame.services.has(Net.WATER) or not frame.services.has(Net.POWER): return
	var ramp := h.city.ramps[post.cell]
	var road := Supports.new()
	road.core(post,h.fallen,ramp,ramp.active(h.city,h.fallen),h.networks,true)
	check_utilities(post,road,h.networks)
	check(road.services==frame.services,"Road access does not change utility branches")
	var loss: Vector3i = frame.services[Net.WATER].keys()[0]
	var graphs := h.networks.duplicate()
	graphs[Net.WATER] = Net.new(h.city.plan,Net.WATER,h.networks[Net.WATER],{loss:true})
	var broken := Supports.new()
	broken.core(post,h.fallen,null,[],graphs,true)
	check_utilities(post,broken,graphs)
	check(not broken.services.get(Net.WATER,{}).has(loss) and broken.services.get(Net.POWER,{})==frame.services[Net.POWER],"Independent water outage leaves power intact")
	graphs = h.networks.duplicate()
	var power_loss: Vector3i = frame.services[Net.POWER].keys()[0]
	graphs[Net.POWER] = Net.new(h.city.plan,Net.POWER,h.networks[Net.POWER],{power_loss:true})
	var blackout := Supports.new()
	blackout.core(post,h.fallen,null,[],graphs,true)
	check_utilities(post,blackout,graphs)
	check(not blackout.services.get(Net.POWER,{}).has(power_loss) and blackout.services.get(Net.WATER,{})==frame.services[Net.WATER],"Independent power outage leaves water intact")


func run() -> void:
	var arrival := Arrival.new(61223,2355776,-142784)
	var h := arrival.history
	var city := h.city
	var v := city.plan.volume
	check(arrival.target==Vector2(576,576),"Ground access coordinate")
	var posts := [0,0]
	for post in v.pieces:
		if post.kind not in [V.PRIMARY,V.SECONDARY]: continue
		posts[post.kind-V.SECONDARY] += 1
		check(not post.stops.is_empty() and (post.lift_face==Vector3.ZERO or post.lift_face.is_normalized()),"External lift stops")
		check((post.box.size.x>=48.)==(post.kind==V.PRIMARY),"Post tier width")
	check(posts.min()>0,"Both support tiers")
	check(posts[0]+posts[1]+v.cores.size()==v.pier_count,"Core included in structural inventory")
	check(v.cores.size()>city.ramps.size(),"Load-bearing posts exist without roads")
	for post: V.Core in v.cores.values():
		check(post.kind==V.CORE and post.box.position.y<post.center.y,"Embedded structural post")
		check(Vector2(post.center.x,post.center.z)==Vector2(post.cell*V.BAY),"Core on surveyed corner")
		check(not v.posts.has(post.cell) and post.stops.size()>=2,"Single multi-level bearing")
		for key in post.seats:
			check(post.cell-Vector2i(key.x,key.z) in V.CORNERS,"Shares the actual slab corner")
			check(v.bearing_at(key)==post and h.decks[key].core_supported,"Structural load assigned")
			var seat := post.seats[key]
			check(seat.end.y==key.y and post.box.end.y>=key.y,"Seat elevation")
			var deck := AABB(Vector3(key.x*V.BAY,key.y-V.DECK_DEPTH,key.z*V.BAY),Vector3(V.BAY,V.DECK_DEPTH,V.BAY))
			check(seat.intersects(post.box) and seat.grow(.01).intersects(deck),"Continuous connection into floor")
	var sample := v.cores[Vector2i(2,2)]
	check(sample.stops.size()>=4 and sample.seats.size()>=sample.stops.size()*3,"All faces including non-road levels")
	# Hold the seed, network and building layout fixed. Only the post changes.
	v.cores.erase(sample.cell)
	var missing := Arrival.History.new(city,city.built_networks)
	v.cores[sample.cell] = sample
	var changed := 0
	for key in sample.seats:
		check(not missing.decks[key].core_supported,"Removing the post releases every load")
		if missing.decks[key].stress>h.decks[key].stress: changed += 1
	check(changed==sample.seats.size(),"All assigned slabs take higher stress without the core")
	# Removing every core must push some exposed slabs over the threshold.
	var held := v.cores.duplicate()
	v.cores.clear()
	var damaged := Arrival.History.new(city,city.built_networks)
	for cell in held: v.cores[cell] = held[cell]
	check(damaged.breaches>h.breaches,"Cores prevent actual collapses in the reference district")
	# Remove only one face on a shared level. The other transfer slab stays.
	var loss: Vector3i = sample.seats.keys()[0]
	var survivor := loss
	for key in sample.seats:
		if key!=loss and key.y==loss.y: survivor = key
	check(survivor!=loss,"Two seats on one level")
	var cut := Supports.new()
	cut.core(sample,{loss:true})
	var retained := false
	for part in cut.parts:
		if not is_zero_approx(part.t.basis.z.y):
			var bottom := (part.t*AABB(-Vector3.ONE*.5,Vector3.ONE)).position.y
			check(sample.crown==V.Core.Crown.UNFINISHED and bottom>sample.stops[-1],"Only the unfinished crown has diagonal struts")
		check(part.t.origin!=sample.seats[loss].get_center(),"Broken seat removed")
		if part.t.origin==sample.seats[survivor].get_center(): retained = true
	check(retained,"Second face survives on the same level without a road")
	print("Without core: ",changed," floors under higher stress; exposed corner breaches ",h.breaches," -> ",damaged.breaches)
	print("Main ",posts[1]," secondary ",posts[0]," cores ",v.cores.size()," ramps ",city.ramps.size())
	for spiral: Ramp in city.ramps.values():
		var live := spiral.active(city,h.fallen)
		for other in v.cores:
			if other!=spiral.cell: check(other.distance_squared_to(spiral.cell)>=16,"Core spacing")
		if not live.is_empty():
			for beam in spiral.supports(live):
				check(is_zero_approx(beam.basis.z.y),"Ramp bearings use only level ties and upright posts")
		var frame := Supports.new()
		frame.core(v.cores[spiral.cell],h.fallen,spiral,live,h.networks,true)
		for key in live:
			check(key.y in frame.bearing_levels,"Transfer girders at surviving exits")
		check_utilities(v.cores[spiral.cell],frame,h.networks)
		print(spiral.cell," stations ",spiral.stations.size()," live ",live)
		check(not v.posts.has(spiral.cell),"No solid pillar in the spiral bore")
		check(V.Routes.distance_sq(Vector2(spiral.start.x,spiral.start.z),v.routes.works.lines)<.01,"Ramp meets service road")
		check(absf(arrival.terrain.height(spiral.start.x,spiral.start.z)-spiral.start.y)<.06,"Entry height")
		for i in range(1,spiral.path.size()):
			var d := spiral.path[i]-spiral.path[i-1]
			var run_m := Vector2(d.x,d.z).length()*(Ramp.RADIUS-Ramp.HALF)/Ramp.RADIUS
			check(d.y>=0. and d.y<=Ramp.GRADE*run_m+.001,"Inside lane grade")
			if i>=Ramp.STEPS: check(spiral.path[i].y-spiral.path[i-Ramp.STEPS].y>12.,"Vertical clearance")
		for key in live:
			check(not h.fallen.has(key) and city.street_arms.has(key),"Surviving street")
			check(spiral.arms[key][-1].distance_to(h.built_roads.position(key))<.06,"Deck centre alignment")
	var ramp := city.ramps[Vector2i(2,2)]
	var keys := ramp.active(city,h.fallen)
	check(keys.size()==3,"Three elevations")
	var original := Supports.new()
	original.core(v.cores[ramp.cell],{},ramp,keys,city.built_networks,true)
	check(original.services.is_empty(),"Horizontal utilities at a ramp do not imply risers")
	service_well()
	var broken := h.fallen.duplicate()
	broken[keys[1]] = true
	check(ramp.active(city,broken)==[keys[0],keys[2]],"Skip a collapsed landing")
	var stage := Stage.new()
	var patch := Stage.Deck.Ground.new()
	patch.update_patch(arrival.terrain,arrival.region)
	stage.build_patch(h,patch,arrival.window,arrival.key,true)
	patch.free()
	root.add_child(stage)
	var body := CharacterBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .42
	shape.height = 2.35
	collider.position.y = 1.175
	collider.shape = shape
	body.add_child(collider)
	root.add_child(body)
	await physics_frame
	await physics_frame
	for key in keys:
		var path := ramp.route_to(key)
		var dir: Vector3i = city.street_arms[key].filter(func(d): return not h.fallen.has(key+d))[0]
		path.append(path[-1]+Vector3(dir)*42.)
		walk(body,path)
		path.reverse()
		walk(body,path)
	stage.queue_free()
	body.queue_free()
	await process_frame
	print("Core ramp failures: ",failures)
	quit(int(failures>0))
