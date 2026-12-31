extends SceneTree
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Grid := Stage.Grid
const Detail := Stage.Bay.Detail
var failures := 0
var stage := Stage.new()


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr(label)


func settle(p: Vector3) -> void:
	var end := Time.get_ticks_msec()+15000
	while Time.get_ticks_msec()<end:
		await process_frame
		var before := stage.revision
		stage.follow(p)
		if stage.grid.center==stage.grid.key_at(p) and not stage.grid.worker.is_started() and stage.revision==before and not stage.grid.next_plan and not stage.queued:
			await physics_frame
			await physics_frame
			return
	check(false,"Timeout loading %s"%p)


# She falls past every storey there. None of them is made on the spot, and the
# floor she lands on is there in time.
func plunge(stack: Vector3) -> void:
	var bay: Stage.Bay
	for k in stage.tiles: if k==stage.grid.key_at(stack): bay = stage.tiles[k]
	var heights := bay.layers.keys()
	heights.sort()
	var y: float = heights.back()+30.
	var ground: float = heights.front()+2.
	await settle(Vector3(stack.x,y,stack.z))
	var changed := bay.layer_changes
	var speed := 0.
	var built := 0
	var last := Engine.get_physics_frames()
	while y>ground:
		await physics_frame
		var now := Engine.get_physics_frames()
		speed = minf(speed+9.8/60.*(now-last),32.)
		y = maxf(ground,y-speed/60.*(now-last))
		last = now
		var before := bay.layer_changes
		var waits: bool = stage._storey!=null
		stage.follow(Vector3(stack.x,y,stack.z))
		if bay.layer_changes>before and not waits: built += 1
		for h: int in heights: if absf(y-h)<20.: check(bay.layers[h].detail==Detail.NEAR,"No floor at %d, she is at %.0f"%[h,y])
	check(bay.layer_changes>changed,"Storeys change on the way")
	check(built==0,"Made on the spot: %d"%built)
	await settle(Vector3(stack.x,ground,stack.z))
	check(is_equal_approx(bay.settled(ground),1.),"All as it should be afterwards")


func run() -> void:
	var a := Grid.Arrival.new(61223,2359296+2176,-131072+2176)
	var patch := Stage.Deck.Ground.new()
	patch.update_patch(a.terrain,a.region)
	# As behind a loading screen.
	var city = a.history.city
	while not city.grown.all_ready(city,a.window.keys(),true): await process_frame
	city.grown.all_ready(city,Stage.surroundings(a.history,a.key),true)
	stage.build_patch(a.history,patch,a.window,a.key,true)
	patch.free()
	root.add_child(stage)
	var center := Vector3(2176,768,2176)
	await settle(center)
	print("LOD ",stage.counts,"  colliders ",stage.collider_count)
	check(stage.counts==Vector3i(9,16,56),"3 levels around centre")
	for k in stage.tiles:
		var tile := stage.tiles[k]
		check((tile.solids.get_child_count()>0)==(tile.detail==Detail.NEAR),"Only near tiles collide")
	check(Grid.parent(Vector2i(-1,-17))==Vector2i(-1,-2),"Negative plan offsets")
	check(Grid.local(Vector2i(-1,-17))==Vector2i(15,15),"Negative bay indices")
	var scanned := false
	# The central bay can be open highway. Exercise the same vertical LOD
	# checks over an actual stack within this plan, then return to the road.
	var stack := center
	var v := a.history.city.plan.volume
	var best := INF
	for i in range(4,12):
		for j in range(4,12):
			var levels := 0
			for y in v.cell_at(i,j).floors:
				if not a.history.fallen.has(Vector3i(i,y,j)): levels += 1
			var pos := Vector3((i+.5)*Grid.BAY,768,(j+.5)*Grid.BAY)
			if levels>=3 and pos.distance_squared_to(center)<best:
				stack = pos
				best = pos.distance_squared_to(center)
	await settle(stack)
	for k in stage.tiles:
		var bay := stage.tiles[k]
		if bay.detail!=Detail.NEAR or bay.layers.size()<3: continue
		var heights := bay.layers.keys()
		heights.sort()
		var foundation := bay.solids.get_instance_id()
		await settle(Vector3(stack.x,heights.front()+2.,stack.z))
		check(bay.layers[heights.front()].detail==Detail.NEAR,"Low floor detailed")
		await settle(Vector3(stack.x,heights.back()+2.,stack.z))
		check(bay.layers[heights.back()].detail==Detail.NEAR and bay.layers[heights.front()].detail!=Detail.NEAR,"Independent vertical LOD")
		check(bay.solids.get_instance_id()==foundation and bay.layer_changes>0,"Floor change preserves slab collisions")
		var landing := Vector3((k.x+.5)*Grid.BAY,heights.front()+.055,(k.y+.5)*Grid.BAY)
		check(not stage.prepare_landing(landing) and stage.prepare_landing(landing),"Prepare buildings before high-altitude landing")
		scanned = true
		break
	check(scanned,"Multi-storey fixture")
	await plunge(stack)
	await settle(center)
	var probe := Vector2i(5,8)
	var initial := stage.tiles[probe].get_instance_id()
	var west := Vector3(1408,768,2176)
	await settle(west)
	check(stage.tiles[probe].detail==Detail.NEAR and stage.upgrades>0 and stage.downgrades>0,"Promote and demote")
	check(not is_instance_id_valid(initial),"Replaced geometry freed")
	# The next plan has no colliders yet. Reject a fast crossing.
	var unknown := Vector3(-2,768,2176)
	check(stage.follow(unknown)==west and stage.waiting,"Guard unloaded neighbour")
	stage.grid.track(Vector3(128,768,2176))
	check(stage.grid.worker.is_started(),"Background neighbour generation")
	await settle(center)
	check(stage.grid.discarded>0 and stage.grid.plans.size()==1,"Discard stale plan after reversal")
	var edge := Vector3(3,768,2176)
	await settle(edge)
	var left := Vector2i(-1,8)
	check(stage.tiles.has(left) and stage.supported(edge-Vector3.RIGHT*3.),"Seam ready on both sides")
	if not stage.tiles.has(left):
		quit(1)
		return
	var h := stage.ground_at(edge-Vector3.RIGHT*3.)
	var near_plan: Dictionary = stage.grid.plans[Vector2i.LEFT]
	check(is_equal_approx(h,near_plan.terrain.height(4096,2176)),"Exact shared edge height")
	for x in range(5,-6,-1):
		var pos := Vector3(x,768,2176)
		check(stage.follow(pos)==pos and not stage.waiting,"Free passage across seam")
		var y := stage.ground_at(pos)
		var query := PhysicsRayQueryParameters3D.create(Vector3(x,y+1.,2176),Vector3(x,y-1.,2176),1)
		var hit := stage.get_world_3d().direct_space_state.intersect_ray(query)
		check(not hit.is_empty() and absf(hit.position.y-y)<.03,"Ground collision x=%s"%x)
		await physics_frame
	var walker := CharacterBody3D.new()
	var body := CollisionShape3D.new()
	body.shape = CapsuleShape3D.new()
	body.shape.radius = .42
	body.shape.height = 2.35
	body.position.y = 1.175
	walker.add_child(body)
	root.add_child(walker)
	walker.floor_snap_length = .3
	walker.position = Vector3(3.,stage.ground_at(edge)+.03,2176)
	for direction in [-1.,1.]:
		for i in 60:
			await physics_frame
			walker.position = stage.follow(walker.position)
			walker.velocity = Vector3(direction*6.,-1.,0.)
			walker.move_and_slide()
			if i>4: check(walker.is_on_floor(),"Walker stays grounded")
		check(walker.position.x*direction>1.,"Cross and return on foot")
	walker.queue_free()
	var previous := stage.tiles[left].get_instance_id()
	var count := stage.grid.generated
	await settle(center)
	check(not stage.tiles.has(left) and not is_instance_id_valid(previous),"Evict far objects")
	await settle(edge)
	check(stage.grid.generated==count and stage.ground_at(Vector3(0,768,2176))==h,"Return using cached plan")
	check(stage.tiles.size()<=82 and stage.tiles.size()==stage.get_child_count(),"Bounded residency and no duplicate nodes")
	var point := Vector3(-2050.5,768,2176.25)
	var x := stage.grid.world_x(point)
	var key := stage.grid.key_at(point)
	var terrain_y := stage.ground_at(point)
	var local := stage.rebase(point)
	check(local.x==2045.5 and stage.grid.key_at(local)==key and stage.grid.world_x(local)==x,"Integer identity survives origin change")
	check(is_equal_approx(stage.ground_at(local),terrain_y),"Terrain height preserved")
	check(stage.tiles[left].position==Vector3.ZERO,"Western plan now at origin")
	for i in 32:
		local = stage.rebase(local+Vector3(-4096.,0,4096.))
	check(local==Vector3(2045.5,768,2176.25) and stage.grid.world_x(local)==x-32*4096,"Fractional precision after repeated shifts")
	stage.reset_origin()
	check(stage.grid.base==Vector2i.ZERO and stage.tiles[left].position==Vector3(-4096,0,0),"Restore original frame")
	print("Plans ",stage.grid.generated,"  discarded ",stage.grid.discarded,"  freed ",stage.released)
	stage.queue_free()
	await process_frame
	print("Stream failures: ",failures)
	quit(failures)
