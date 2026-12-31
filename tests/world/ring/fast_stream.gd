extends SceneTree
## The stream around a traveller on a train at 90 m/s: shells beside the track
## and pages for the rest, nothing made on the main thread, and a station that
## stands whole before the train does. The train is no more than a point on a
## real line. Arguments: metres to go and metres per second.
const Stream := preload("res://scripts/world/view/ring_stream.gd")
const Grid := Stream.Grid
const Detail := Stream.Bay.Detail
const Plan := preload("res://scripts/world/ring/trunk_plan.gd")
const SEED := 114514
const LINE := Vector4i(329,-8,2,-1)
const PUSH := 3.
const BRAKE := 1.2
const TELLS := 7000. # So far ahead the ride knows where it will stop.


# Counts what the main thread has to build by itself.
class Watched extends Stream:
	var by_hand := 0

	func _attach(k: Vector2i,route: Routes,level: int,detail: Bay.Detail) -> void:
		if detail!=Bay.Detail.FAR or not _drawn(k): by_hand += 1
		super(k,route,level,detail)


# Runs down its line and stops where told. The actor moves with it.
class Phantom extends Node3D:
	signal said(text: String)
	signal carried(moved: Transform3D,holds: Callable)
	signal departed(holds: Callable)
	const FLOOR := 1.1
	var riding := false
	var stream
	var line: Plan.Line
	var s := 0.
	var goal := 0.
	var most := 90.
	var pace := 0.
	var eased := 1.

	func setup(stage) -> void: stream = stage
	func renew() -> void: pass
	func shift(_delta: Vector3) -> void: pass
	func owns(_body) -> bool: return false
	func caption() -> String: return ""
	func near(_actor) -> Dictionary: return {}
	func air(_at: Vector3,_outside: Dictionary) -> Dictionary: return {}
	func subject(): return null

	# From metres along the line into the scene, by way of integer world metres.
	func place(at: float,up := FLOOR) -> Vector3:
		var p := line.at(at)
		var grid: Grid = stream.grid
		return Vector3(line.x-grid.origin.start_x-grid.base.x*Grid.Volume.SPAN+p.x,p.y-line.drop()+up,line.z-grid.origin.start_z-grid.base.y*Grid.Volume.SPAN+p.z)

	func outlook() -> Dictionary:
		if not riding: return {}
		var way := 1. if goal>s else -1. # As it came.
		var path := PackedVector3Array()
		var at := s-way*256.
		while at>=0. and at<=line.length:
			path.append(place(at,0.))
			at += way*128.
		return {"pace":pace*eased,"path":path,"landing":place(goal) if absf(goal-s)<TELLS else Vector3.INF}

	func step(delta: float,actor,_vehicles) -> void:
		if not riding: return
		eased = move_toward(eased,stream.clear_ahead(),delta*.5)
		var left := absf(goal-s)
		var limit := sqrt(2.*BRAKE*left)
		pace = minf(limit,minf(most,pace+PUSH*delta))
		s = move_toward(s,goal,maxf(pace*eased,.05)*delta)
		actor.position = place(s)


var failures := 0
var stage := Watched.new()
var ride := Phantom.new()
var walker := CharacterBody3D.new()


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void: run.call_deferred()


# As the live view goes about it.
func tick() -> void:
	await physics_frame
	var p := stage.rebase(walker.position)
	walker.position = stage.follow(p)
	stage.step_lifts(1./60.,walker)


func settle(label: String) -> void:
	var end := Time.get_ticks_msec()+60000
	var calm := 0
	while calm<30:
		var before := stage.revision
		await process_frame
		await tick()
		var busy := stage.queued or stage.making or stage.revision!=before or stage.grid.worker.is_started() or stage.grid.next_plan
		calm = 0 if busy else calm+1
		if Time.get_ticks_msec()<end: continue
		return check(false,"Nothing settles: "+label)


func board() -> void:
	var plan := Plan.new(Plan.Urban.new(Plan.Ring.new(SEED)))
	plan.net._prepare(3,5)
	for plain in plan.net.lines(4): if plain.key==LINE: ride.line = plan.trunk(plain)
	if ride.line: ride.goal = ride.line.halt


func run() -> void:
	var args := OS.get_cmdline_user_args()
	board()
	var line := ride.line
	if not line or ride.goal<=0.:
		printerr("No station on the line")
		quit(1)
		return
	ride.s = minf(line.length-300.,ride.goal+(float(args[0]) if args else 9000.))
	if args.size()>1: ride.most = float(args[1])
	var from := line.at(ride.s)
	var arrival := Grid.Arrival.new(SEED,line.x+roundi(from.x),line.z+roundi(from.z))
	var ground := Stream.Deck.Ground.new()
	ground.update_patch(arrival.terrain,arrival.region)
	var city = arrival.history.city
	while not city.grown.all_ready(city,arrival.window.keys(),true): await process_frame
	stage.rides.append(ride)
	stage.build_patch(arrival.history,ground,arrival.window,arrival.key,true)
	ground.free()
	root.add_child(stage)
	root.add_child(walker)
	walker.position = ride.place(ride.s)
	await settle("where they get on")
	check(stage.clear_ahead()==1.,"Nobody rides")
	print("Before ",stage.counts,"  pages ",stage.skyline.pages.size(),"/",stage.skyline.wanted.size())
	await lost()
	ride.riding = true
	await journey()
	await arrive()
	print("Fast stream failures: ",failures)
	stage.queue_free()
	await process_frame
	quit(int(failures>0))


# Whoever leaves a train between two stations is where they left it, and the
# stream forgets the ride at once.
func lost() -> void:
	ride.riding = true
	while ride.pace*ride.eased<60.: await tick()
	check(stage.rushing and stage.grid.wanted.size()>1 and not stage.skyline.first.is_empty(),"On the way")
	# A page is gone from under the track ahead.
	var id := Grid.parent(stage.grid.key_at(ride.place(ride.s+400.*signf(ride.goal-ride.s))))
	var page: Dictionary = stage.skyline.pages[id]
	stage.skyline.pages.erase(id)
	stage._foresee(walker.position)
	check(stage.clear_ahead()<.1,"The train has to wait for it: %.2f"%stage.clear_ahead())
	stage.skyline.pages[id] = page
	await tick()
	check(stage.clear_ahead()>.9,"and goes on: %.2f"%stage.clear_ahead())
	ride.riding = false
	var spot := walker.position
	var by_hand := stage.by_hand
	for i in 20:
		walker.position += Vector3(.1,0,0)
		await tick()
		check(walker.position.distance_to(spot)<1.1 or stage.supported(walker.position),"Held where they got off")
	check(not stage.rushing and stage.grid.wanted.is_empty() and stage.clear_ahead()==1.,"The way is forgotten")
	await settle("the open track")
	check(stage.supported(walker.position) and stage.settled(walker.position),"Solid ground below the track")
	print("Got off at 60 m/s: %d bays by hand, then %s"%[stage.by_hand-by_hand,stage.counts])
	ride.pace = 0.
	walker.position = ride.place(ride.s)
	await tick()


func journey() -> void:
	var began := Time.get_ticks_msec()
	var by_hand := 0
	var layers := {}
	var worst := 0.
	var sum := 0.
	var frames := 0
	var fast := 0
	var bare := 0
	var railed := 0
	var reach := PackedFloat32Array() # Metres of rails ahead.
	var most := 0
	var slow := 1.
	var ready := -1.
	var plans := []
	var pages := []
	var since := {}
	var jobs := {}
	var out := 0
	var last := Time.get_ticks_msec()
	while ride.s!=ride.goal and Time.get_ticks_msec()-began<600000:
		await physics_frame
		var was := stage.rushing
		by_hand = stage.by_hand
		var at := Time.get_ticks_usec()
		var p := stage.rebase(walker.position)
		check(stage.follow(p)==p,"The stream holds a passenger back")
		if not stage.rushing: layers.clear()
		var spent := (Time.get_ticks_usec()-at)/1000.
		walker.position = p
		stage.step_lifts(1./60.,walker)
		frames += 1
		slow = minf(slow,stage.clear_ahead())
		check(stage.by_hand==by_hand,"A bay is built on the main thread at %.0f m/s"%ride.pace)
		if was and stage.rushing:
			worst = maxf(worst,spent)
			sum += spent
			fast += 1
			for tile: Stream.Bay in stage.tiles.values():
				check(layers.get_or_add(tile.get_instance_id(),tile.layer_changes)==tile.layer_changes,"A storey is built on the main thread")
			var k := stage.grid.key_at(p)
			var bay: Stream.Bay = stage.tiles.get(k)
			var drawn := bay!=null and bay.visible
			if not drawn and not stage.skyline.pages.has(Grid.parent(k)): bare += 1
			if drawn and bay.detail!=Detail.FAR: railed += 1
			if fast%30==0 and fast>300 and absf(ride.goal-ride.s)>1200.:
				var way := 0.
				while way<1000. and _rails(way): way += 64.
				reach.append(way)
		most = maxi(most,stage.tiles.size())
		check(ride.pace*ride.eased<34.5 or stage.rushing,"The quick way begins at %.1f m/s"%ride.pace)
		# How long the workers take.
		var now := Time.get_ticks_msec()
		_time(since,&"plan",stage.grid.worker.is_alive(),now,plans)
		for lane in stage.skyline.lanes:
			if lane.job!=jobs.get(lane):
				if jobs.get(lane): pages.append(now-since[lane])
				jobs[lane] = lane.job
				since[lane] = now
		if ready<0. and ride.goal!=ride.s and stage.landing.is_finite() and stage.settled(stage.landing): ready = absf(ride.goal-ride.s)
		if now-last>10000:
			last = now
			out += 1
			print("%4.1f km to go at %3.0f m/s, %s, plans %d, pages %d/%d, clear %.2f"%[absf(ride.goal-ride.s)/1000.,ride.pace*ride.eased,stage.counts,stage.grid.plans.size(),stage.skyline.pages.size(),stage.skyline.wanted.size(),stage.clear_ahead()])
	var took := (Time.get_ticks_msec()-began)/1000.
	print("%.0f s for %.0f ticks, %d of them fast; follow() %.2f ms on average, %.1f at most"%[took,frames,fast,sum/maxi(1,fast),worst])
	print("Rails below the train %.1f %%, neither page nor bay %d times, at most %d tiles, clear %.2f at least, %d shifts"%[100.*railed/maxi(1,fast),bare,most,slow,stage.shifts])
	reach.sort()
	print("Rails ahead: %.0f m at least, %.0f mostly"%[reach[0],reach[reach.size()/2]])
	print("The landing stood %.0f m before the stop"%ready)
	print("Plans ms ",plans,"  pages ms ",pages)
	check(fast>600,"Fast most of the way")
	check(bare==0,"A hole below the train")
	check(railed>fast*.95,"Rails below the train")
	check(reach[0]>250.,"Rails ahead of the train")
	check(most<=86,"Bounded tiles: %d"%most)
	check(stage.shifts>0,"The frame has moved on the way")
	check(ready>0.,"The station stands before the train does")


func _rails(ahead: float) -> bool:
	var bay: Stream.Bay = stage.tiles.get(stage.grid.key_at(ride.place(ride.s+ahead*signf(ride.goal-ride.s))))
	return bay!=null and bay.detail!=Detail.FAR


func _time(since: Dictionary,name,alive: bool,now: int,out: Array) -> void:
	if alive: since.get_or_add(name,now)
	elif since.has(name):
		out.append(now-since[name])
		since.erase(name)


func arrive() -> void:
	var line := ride.line
	var p := ride.place(ride.goal)
	check(walker.position.distance_to(p)<.01,"At the station")
	check(stage.settled(p),"One may step out")
	check(not stage.settled(p+Vector3(0,0,3000.)),"Not where nothing stands")
	for i in 3: await tick()
	check(not stage.rushing,"Whole bays again once it stands")
	# Out onto the platform beside the track.
	var d := line.along(ride.goal)
	var side := Vector3(-d.z,0,d.x).normalized()
	ride.riding = false
	walker.position = p+side*8.
	for i in 30:
		var spot := walker.position+side*.03
		walker.position = spot
		await tick()
		check(walker.position.distance_to(spot)<.01,"Nobody is pulled back into the train")
	var query := PhysicsRayQueryParameters3D.create(walker.position+Vector3.UP,walker.position+Vector3.DOWN*2.)
	check(not walker.get_world_3d().direct_space_state.intersect_ray(query).is_empty(),"A platform to stand on")
	check(stage.landing==Vector3.INF and stage.clear_ahead()==1. and stage.skyline.first.is_empty(),"Nothing of the ride is left")
	# In the middle of a bay the slack between the tiers does not count.
	var middle := (stage.grid.cell(walker.position)*Grid.BAY as Vector2)+Vector2.ONE*(Grid.BAY*.5)
	walker.position = Vector3(middle.x,walker.position.y,middle.y)
	await settle("the station")
	print("After ",stage.counts,"  floors ",stage.floor_counts,"  tiles ",stage.tiles.size(),"  plans ",stage.grid.plans.size())
	check(stage.counts==Vector3i(9,16,56),"Three levels around the station: %s"%stage.counts)
	for bay in stage.tiles.values(): check(bay.level!=Stream.SHELL or bay.detail==Detail.FAR,"No shell stays")
	check(stage.tiles.size()<=82,"Nothing is left behind")
	check(stage.grid.wanted.is_empty(),"Nobody wants plans any more")
	# Every caller has a list of its own.
	var a := Vector2i(40,0)
	var b := Vector2i(41,0)
	var grid := stage.grid
	grid.want([b])
	grid.want([a,b],&"train")
	check(grid.wanted==[a,b],"Those with a name go first")
	grid.want([],&"train")
	check(grid.wanted==[b],"The others keep theirs")
	grid.want([])
	check(grid.wanted.is_empty(),"All of them gone")
