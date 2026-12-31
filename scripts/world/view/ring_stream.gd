extends Node3D
## One shared stream for live exploration and the debug viewport.
const ParkPlan := preload("res://scripts/world/ring/park_plan.gd")
const Parks := ParkPlan.Site
const Grid := preload("res://scripts/world/ring/stream_grid.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Deck := Bay.Deck
const Routes := Bay.Routes
const SHELL := Bay.SHELL
const Space := Bay.Space
const Services := preload("res://scripts/world/ring/service_grid.gd")
var service_changes := {}
const Receiving := preload("res://scripts/world/ring/receiving_state.gd")
var stations := Receiving.new()
var _stations_seen := 0
var service_seconds := 0.
const Pumps := preload("res://scripts/world/ring/park_pumps.gd")
var pumps := Pumps.new()
const BAY := Grid.BAY
const Lod := preload("res://scripts/world/view/lod.gd")
var grid: Grid
var skyline := preload("res://scripts/world/view/ring_skyline.gd").new()
var rim := preload("res://scripts/world/view/rim_wall.gd").new()
var trains := preload("res://scripts/world/view/trunk_train.gd").new()
const Train := preload("res://scripts/world/view/metro_train.gd")
var metro := Train.new()
var halts := Train.Power.new() # Current of the underground stations.
const Express := preload("res://scripts/world/view/express_line.gd")
var express := Express.new() # The high-speed railway,
var rail_halts := Express.Power.new() # and the current of its stations.
const StationNames := preload("res://scripts/world/ring/station_names.gd")
var names := StationNames.new() # Of the stations on railways.
## All that a traveller can ride on. metro_train.gd has the least of it:
##     riding, setup(), step(), shift(), renew(), and FLOOR above the rails
##     said(), carried() for each car that moves with the traveller aboard, and
##     departed() for one that leaves without
##     owns()     whether a body is one of its cars
##     subject()  for views from outside, or null where there is nothing to see
##     near()     what E would do, see rail_service.gd
##     air()      in a car, see cabin() in room_climate.gd, or nothing
##     caption()  a line about the ride
## One that is too fast for the bays to keep up also has
##     outlook()  where it is going, asked in every follow() while it carries
##                the traveller: {} if there is nothing to say, or
##                pace     metres per second now
##                path     scene points of its track, one per ~128 m the way it
##                         goes, from ~256 m behind the traveller to as far as
##                         it knows, at least 4 km when moving
##                landing  scene place where the traveller will be at the next
##                         stop, or Vector3.INF
## and in return it slows its clock by clear_ahead() and keeps its doors shut
## until the place is settled().
const Freight := preload("res://scripts/world/view/freight_line.gd")
var freight := Freight.new()
var rides: Array = [metro,express,freight]
const Wall := preload("res://scripts/world/ring/wall_state.gd")
var feed: Wall = Wall.working() # The station in the ring wall that supplies the railways.
var signs := preload("res://scripts/world/view/street_signs.gd").new()
var tiles: Dictionary[Vector2i,Bay] = {}
var ready_at := {}
var region: Rect2
var present: bool
var home: Vector2i
var spawn_level: int
var surfaces_material := ShaderMaterial.new()
var foliage_material := ShaderMaterial.new()
var coats := {} # See Bay.coat().
var ground_material := ShaderMaterial.new()
var lamps := PackedVector3Array()
var speakers := PackedVector3Array()
var street_lamps := PackedVector3Array() # Burn at night only.
var buildings := 0
var bridge_count := 0
var road_count := 0
var collider_count := 0
var revision := 0
var released := 0
var waiting := false
var at_wall := false
var cruising := false
var passing := false # Too fast to go indoors.
var rushing := false # Too fast for whole bays, see _rush().
var landing := Vector3.INF # Where a ride will let the traveller out.
var counts := Vector3i.ZERO
var floor_counts := Vector3i.ZERO
var upgrades := 0
var downgrades := 0
var last_frame := -1
var last_safe := Vector3.INF
signal shifted(delta: Vector3)
var shifts := 0


func rebase(p: Vector3) -> Vector3:
	# Cross the midpoint of the next half-plan before shifting to avoid
	# ping-pong at the seam. Height stays absolute throughout.
	var step := Vector2i.ZERO
	for axis in 2:
		var value := p.x if axis==0 else p.z
		if value< -Grid.Volume.HALF or value>Grid.Volume.SPAN+Grid.Volume.HALF:
			step[axis] = floori(value/Grid.Volume.SPAN)
	if step!=Vector2i.ZERO:
		var delta := _shift(step)
		shifted.emit(delta)
		return p+delta
	return p


func reset_origin() -> void:
	if grid.base!=Vector2i.ZERO: shifted.emit(_shift(-grid.base))


# Continue in a distant plan. The caller moves the observer there, and bays
# load around it as after a descent. `patch` may bring the finished plan.
func jump(id: Vector2i, patch := {}) -> void:
	if id!=grid.base: shifted.emit(_shift(id-grid.base))
	if not patch.is_empty(): grid.remember(id,patch)
	grid.center = Vector2i.MAX
	grid.previous = Vector2.INF
	last_safe = Vector3.INF


# The streets of all cities were laid out anew. Go on with `patch`, the finished
# plan around the traveller. Bays load again as after a jump.
func renew(id: Vector2i, patch: Dictionary) -> void:
	making_at = Vector2i.MAX # Whatever is under way shows the streets of before.
	for k: Vector2i in tiles.keys(): _detach(k)
	grid.renew(id,patch)
	skyline.renew()
	for ride in rides: ride.renew()
	last_safe = Vector3.INF
	_refresh()


## The freight line was surveyed only now. What was drawn in its way goes, see
## freight_lane.gd.
func give_way(line) -> void:
	if not Freight.Lane.tell(grid.origin.seed_value,line): return
	var passed := {}
	for p: Vector3 in line.points: passed[Vector2i(floori(float(line.x-grid.origin.start_x+p.x)/Grid.Volume.SPAN),floori(float(line.z-grid.origin.start_z+p.z)/Grid.Volume.SPAN))] = true
	for id: Vector2i in passed:
		if not grid.plans.has(id): continue
		var volume = grid.plans[id].history.city.plan.volume
		var kept: Array = volume.yards()
		for yard in volume.routes.works.yards:
			var k: Vector2i = id*Grid.SIDE+yard.cell
			if not yard in kept and tiles.has(k): _detach(k)
		for corner in Freight.Gate.corners(volume):
			var k: Vector2i = id*Grid.SIDE+corner
			if tiles.has(k): _detach(k)
	skyline.revise(passed)


func _shift(step: Vector2i) -> Vector3:
	var delta := -Grid.offset(step)
	grid.base += step
	skyline.relocate(grid)
	rim.relocate()
	for ride in rides: ride.shift(delta)
	shifts += 1
	grid.previous = Vector2.INF
	last_safe += delta
	landing += delta
	for k in tiles:
		var bay := tiles[k]
		bay.position = grid.local_offset(Grid.parent(k))
		bay.reset_physics_interpolation()
	_refresh()
	return delta


func build_patch(history: Space.History, patch: Deck.Ground, window: Dictionary, focus: Vector3i, evolved: bool) -> void:
	begin_patch(history,patch,focus,evolved)
	for key: Vector3i in window: add_bay(key,window[key])
	_refresh()


## For a stage that was never filled. Its views are not its children yet.
func discard(history: Space.History) -> void:
	for view: Node in [skyline,rim,trains,express.trains]+rides: view.free()
	history.city.grown.leave()
	ParkPlan.leave_all()


## The same in steps, for a loading screen that wants to show each bay. Every
## bay of the window follows with add_bay(), then follow() takes over.
func begin_patch(history: Space.History, patch: Deck.Ground, focus: Vector3i, evolved: bool) -> void:
	grid = Grid.new(history,patch.terrain)
	skyline.stations = stations
	add_child(skyline,false,Node.INTERNAL_MODE_BACK)
	add_child(rim,false,Node.INTERNAL_MODE_BACK)
	rim.setup(self)
	add_child(trains,false,Node.INTERNAL_MODE_BACK)
	trains.setup(self)
	express.now = service_seconds if express.now==0. else express.now
	for ride: Node3D in rides:
		add_child(ride,false,Node.INTERNAL_MODE_BACK)
		ride.setup(self)
	region = patch.region
	present = evolved
	home = Vector2i(focus.x,focus.z)
	spawn_level = focus.y
	eye = (Vector3(focus.x,0,focus.z)+Vector3(.5,0,.5))*BAY+Vector3.UP*focus.y
	ground_material.shader = preload("res://shaders/viewer/ring_ground.gdshader")
	surfaces_material.shader = preload("res://shaders/viewer/deck_surface.gdshader")
	foliage_material.shader = preload("res://shaders/viewer/terrace_foliage.gdshader")
	foliage_material.set_shader_parameter("in_city",true)
	for shader: Shader in [preload("res://shaders/viewer/ramp_surface.gdshader"),preload("res://shaders/world/sewer_surface.gdshader"),preload("res://shaders/world/core_paint.gdshader")]:
		coats[shader] = ShaderMaterial.new()
		coats[shader].shader = shader
	for material in [surfaces_material,ground_material,foliage_material]+coats.values(): skyline.roof.bind(material)
	var land := history.city.plan.volume.data.land
	if land: land.bind(ground_material,grid.origin.start_x,grid.origin.start_z)


func add_bay(key: Vector3i, route: Routes) -> void:
	_attach(Vector2i(key.x,key.z),route,key.y,Bay.Detail.NEAR)


# Prime just the two plans framing the first view. No movement, terrain
# simulation or asynchronous queue is left running during scene handoff.
func prepare_vista(spawn: Vector3, look: Vector2) -> void:
	var ahead := Grid.parent(Grid.cell(spawn+Vector3(look.x,0,look.y)*2400.))
	for id: Vector2i in [Vector2i.ZERO,ahead]:
		await skyline.prime(grid,id,present)
	skyline.sync_mask(tiles,home,Grid.cell(spawn))


func _attach(k: Vector2i, route: Routes, level: int, detail: Bay.Detail) -> void:
	var bay := _blank(k,detail)
	if detail==Bay.Detail.FAR and _drawn(k):
		bay.add_child(bay.solids)
		bay.hide()
	else: _construct(bay,Grid.local(k),grid.plans[Grid.parent(k)],route,present,level)
	_place(k,bay)


# Distant bays are drawn by their page alone.
func _drawn(k: Vector2i) -> bool:
	var id := Grid.parent(k)
	return skyline.pages.has(id) and skyline.pages[id].exact


func _blank(k: Vector2i, detail: Bay.Detail) -> Bay:
	var bay := Bay.new()
	bay.surfaces_material = surfaces_material
	bay.foliage_material = foliage_material
	bay.coats = coats
	bay.ground_material = ground_material
	bay.detail = detail
	if tiles.has(k): bay.stand = tiles[k].stand
	return bay


# Runs on the builder as well. Static, as a running call would keep the stream
# from being freed. Touches nothing in the tree.
static func _construct(bay: Bay, cell: Vector2i, data: Dictionary, route: Routes, evolved: bool, level: int, eye := NAN) -> void:
	var ground := Deck.Ground.new()
	ground.update_patch(data.terrain,Rect2(Vector2(cell)*BAY,Vector2.ONE*BAY),1<<bay.detail)
	bay.build_patch(data.history,ground,route,evolved,level,eye)
	ground.free()


# Storeys that will stand around `key` in some detail, within its own plan.
static func surroundings(history: Space.History, key: Vector3i) -> Array[Vector3i]:
	var keys: Array[Vector3i] = []
	for x in range(maxi(key.x-2,0),mini(key.x+3,Grid.SIDE)):
		for z in range(maxi(key.z-2,0),mini(key.z+3,Grid.SIDE)):
			var close := maxi(absi(x-key.x),absi(z-key.z))<2
			var tiers := Bay.storeys(history,Vector2i(x,z),key.y,Bay.Detail.NEAR if close else Bay.Detail.MID,true,key.y)
			for y: int in tiers: if tiers[y]!=Bay.Detail.FAR: keys.append(Vector3i(x,y,z))
	return keys


## Whether build_patch() finds its streets and parks worked out. Behind a
## loading screen only, as it may take every worker. Those that are idle by the
## time the last streets of the window are drawn go on with what comes into
## view next: the distant park that takes longest is then done much sooner.
static func warm(history: Space.History, window: Array, key: Vector3i) -> bool:
	var city := history.city
	var volume := city.plan.volume
	var streets: bool = city.grown.all_ready(city,window,true)
	if not ParkPlan.all_ready(volume,window,true): return false
	city.grown.all_ready(city,surroundings(history,key),true)
	var seen: Array[Vector3i] = []
	for x in range(maxi(key.x-Grid.RADIUS,0),mini(key.x+Grid.RADIUS+1,Grid.SIDE)):
		for z in range(maxi(key.z-Grid.RADIUS,0),mini(key.z+Grid.RADIUS+1,Grid.SIDE)): seen.append(Vector3i(x,key.y,z))
	ParkPlan.all_ready(volume,seen,true)
	return streets


func services_for(id: Vector2i) -> Services:
	# Routes and streamed cars must agree even before the near mesh exists.
	var data: Dictionary = grid.plans[id]
	if not data.has("services"):
		data.services = Services.new(data.history,present,service_changes.get_or_add(id,{}),stations)
	return data.services


func _place(k: Vector2i, bay: Bay) -> void:
	var id := Grid.parent(k)
	bay.position = grid.local_offset(id)
	if bay.service_lift:
		bay.service_lift.connect_grid(services_for(id),Grid.local(k),service_seconds)
	if bay.receiving: bay.receiving.connect_state(stations)
	bay.power(stations)
	if tiles.has(k):
		if tiles[k].detail>bay.detail: upgrades += 1
		if tiles[k].detail<bay.detail: downgrades += 1
		_detach(k)
	tiles[k] = bay
	for flow in bay.flows: flow.refresh(pumps)
	add_child(bay)
	ready_at[k] = Engine.get_physics_frames()+1


# One bay at a time is prepared behind the scenes, nearest first.
var builder := Thread.new()
var making: Bay
var making_at: Vector2i
const URGENT := 64.
var on_foot := true
var queued := false # A bay in reach still waits for the builder.
var _growing: Array[Bay.Stand] = [] # Of bays that went before it was done.
var moving := false: # Out of one tree and into another, what is under way goes on.
	set(value):
		moving = value
		skyline.moving = value


func _prepare(k: Vector2i, level: int, detail: Bay.Detail, eye: float) -> void:
	if builder.is_started(): return
	var stand = tiles[k].stand if tiles.has(k) else null
	if stand:
		if not stand.ready(): return
		if detail==Bay.Detail.NEAR: stand.shape()
	var data: Dictionary = grid.plans[Grid.parent(k)]
	if not ParkPlan.ready(data.history.city.plan.volume,Grid.local(k)): return
	# Old streets are worked out side by side before, not one by one on the builder.
	var history: Space.History = data.history
	if history.city.grown.active:
		var whole := true
		var tiers := Bay.storeys(history,Grid.local(k),level,detail,present,eye)
		for y: int in tiers:
			if tiers[y]!=Bay.Detail.FAR and not history.city.grown.ready(history.city,Vector3i(Grid.local(k).x,y,Grid.local(k).y)): whole = false
		if not whole: return
	data.terrain.roads(history.city.plan.volume)
	making = _blank(k,detail)
	making_at = k
	var job := _build.bind(making,Grid.local(k),data,present,level,eye)
	if builder.start(job,Thread.PRIORITY_LOW)!=OK: _drop()


static func _build(bay: Bay, cell: Vector2i, data: Dictionary, evolved: bool, level: int, eye: float) -> void:
	var route: Routes = null if level==SHELL else Routes.new(Space.new(data.history,Vector3i(cell.x,level,cell.y)))
	_construct(bay,cell,data,route,evolved,level,eye)


# --- Falling -----------------------------------------------------------------

const PLUNGE := 6. # Metres per second downwards, or up in a lift.
const LINGER := 1.5 # Seconds that it still counts afterwards.
const CLOSE := 40. # Storeys this near are not left to the builder.
var plunging := 0. # Seconds left of it.
var _height := NAN
var _storey # On the builder,
var _storey_at: Vector3i # its place,
var _storey_of: Bay # and the bay that it is for.


func _sink(p: Vector3) -> void:
	var pace := absf(p.y-_height)*Engine.physics_ticks_per_second if is_finite(_height) else 0.
	_height = p.y
	plunging = LINGER if pace>PLUNGE and pace<200. else maxf(0.,plunging-1./Engine.physics_ticks_per_second)


# Every storey that somebody falls past changes how it is drawn. Made on the
# spot, each would stop the picture for an instant. Returns whether one was put in.
func _fall_past(p: Vector3) -> bool:
	var best := Vector3i(-1,Bay.Detail.FAR,1<<20)
	var at := Vector2i.ZERO
	for k in grid.desired:
		var bay: Bay = tiles.get(k)
		if not bay or bay.level==SHELL or bay.detail==Bay.Detail.FAR or not grid.plans.has(Grid.parent(k)): continue
		var next := bay.due(p.y)
		if next.x<0 or not (next.y<best.y or next.y==best.y and next.z<best.z): continue
		var city = grid.plans[Grid.parent(k)].history.city
		if next.y!=Bay.Detail.FAR and not city.grown.ready(city,Vector3i(Grid.local(k).x,next.x,Grid.local(k).y)): continue
		best = next
		at = k
	if best.x<0: return false
	queued = true
	var bay := tiles[at]
	var history: Space.History = grid.plans[Grid.parent(at)].history
	var key := Vector3i(Grid.local(at).x,best.x,Grid.local(at).y)
	if best.y==Bay.Detail.NEAR and best.z<CLOSE and _range(at,p)<URGENT:
		return bay.update_layers(history,p-bay.position,false,false)
	if builder.is_started(): return false
	_storey = bay.blank(key,best.y)
	_storey_at = key
	_storey_of = bay
	if builder.start(Bay.storey.bind(history,key,best.y,_storey))!=OK: _drop()
	return false


func _put_in() -> bool:
	if not _storey or builder.is_alive(): return false
	builder.wait_to_finish()
	var part = _storey
	_storey = null
	if not is_instance_valid(_storey_of) or not _storey_of.is_inside_tree() or not _storey_of.layers.has(_storey_at.y):
		part.free()
		return false
	_storey_of.install(_storey_at,part)
	return true


func _discard(bay: Bay) -> void:
	_outlive(bay)
	bay.free()


# A stand that is freed waits for its trees, up to a second in a large forest.
func _outlive(bay: Bay) -> void:
	if bay.stand and not bay.stand.ready(): _growing.append(bay.stand)


# The builder reads meshes back through the main thread. Never join it while
# it runs without serving those requests, or both wait for each other.
func _drop() -> void:
	while builder.is_alive():
		RenderingServer.force_sync()
		OS.delay_msec(1)
	if builder.is_started(): builder.wait_to_finish()
	if making: _discard(making)
	making = null
	if _storey: _storey.free()
	_storey = null


# Install the finished bay unless the traveller has turned away.
func _collect(p: Vector3) -> bool:
	if not making or builder.is_alive(): return false
	builder.wait_to_finish()
	var bay := making
	making = null
	var k := making_at
	var d := (k-grid.center).abs()
	if (maxi(d.x,d.y)>Grid.RADIUS and not _lands(k)) or not grid.plans.has(Grid.parent(k)) or _detail(k,p,tiles.get(k))!=bay.detail:
		_discard(bay)
		return false
	_place(k,bay)
	return true


func _detach(k: Vector2i) -> void:
	var old := tiles[k]
	if old.service_lift: old.service_lift.disconnect_grid()
	tiles.erase(k)
	ready_at.erase(k)
	_outlive(old)
	remove_child(old)
	old.queue_free()
	released += 1


func _refresh() -> void:
	revision += 1
	lamps.clear()
	speakers.clear()
	street_lamps.clear()
	buildings = 0
	bridge_count = 0
	road_count = 0
	collider_count = 0
	counts = Vector3i.ZERO
	floor_counts = Vector3i.ZERO
	for bay in tiles.values():
		if not bay.visible and bay.detail!=Bay.Detail.FAR: continue
		counts[bay.detail] += 1
		buildings += bay.buildings
		bridge_count += bay.bridge_count
		road_count += bay.road_count
		collider_count += bay.shapes()
		for layer in bay.layers.values():
			floor_counts[layer.detail] += 1
			collider_count += layer.shapes()
		for lamp: Vector3 in bay.lamps: lamps.append(lamp+bay.position)
		for place: Vector3 in bay.speakers: speakers.append(place+bay.position)
		for lamp: Vector3 in bay.street_lamps(): street_lamps.append(lamp+bay.position)


func _level(history: Space.History, local: Vector2i, y: float, existing: Bay) -> int:
	var level := existing.level if existing and existing.level!=SHELL else spawn_level
	var best := INF
	if existing and history.decks.has(Vector3i(local.x,level,local.y)): best = absf(level-y)
	for floor_y in history.city.plan.volume.cell_at(local.x,local.y).floors:
		if present and history.fallen.has(Vector3i(local.x,floor_y,local.y)): continue
		var d := absf(floor_y-y)
		if d+12.<best:
			best = d
			level = floor_y
	return level


# Distance to the closest side of a bay.
func _range(k: Vector2i, p: Vector3) -> float:
	var d := (Vector2(k-grid.base*Grid.SIDE)*BAY+Vector2.ONE*(BAY*.5)-Vector2(p.x,p.z)).abs()
	return maxf(d.x,d.y)-BAY*.5


func _detail(k: Vector2i, p: Vector3, old: Bay) -> Bay.Detail:
	if rushing: return _glimpse(k,old)
	# Delay demotion by 48 metres so small movements around a threshold don't
	# churn physics bodies.
	var range_m := _range(k,p)
	if k==home or range_m<Lod.NEAR or (old and old.detail==Bay.Detail.NEAR and range_m<Lod.NEAR+Lod.BAY_SLACK):
		return Bay.Detail.NEAR
	if range_m<Lod.MID or (old and old.detail!=Bay.Detail.FAR and range_m<Lod.MID+Lod.BAY_SLACK):
		return Bay.Detail.MID
	return Bay.Detail.FAR


## Where the stream was last asked to load.
var eye: Vector3
var houses := 0 # Changes to the small houses that stand open.


## How much of a bay stands as it should from there, 0 to 1. For loading screens.
func built(k: Vector2i) -> float:
	var bay: Bay = tiles.get(k)
	if not bay: return 0.
	var due := _detail(k,eye,bay)
	if due==Bay.Detail.FAR: return 1.
	if bay.detail>due or bay.level==SHELL: return 0.
	return bay.settled(eye.y)


func _update(p: Vector3) -> void:
	eye = p
	grid.track(p)
	_foresee(p)
	skyline.tick(grid,p,present)
	if not _growing.is_empty(): _growing = _growing.filter(func(stand: Bay.Stand) -> bool: return not stand.ready())
	var dirty := false
	for k: Vector2i in tiles.keys():
		var d := (k-grid.center).abs()
		if k==home:
			var show_home := maxi(d.x,d.y)<=Grid.RADIUS
			if tiles[k].visible!=show_home:
				tiles[k].visible = show_home
				dirty = true
		elif maxi(d.x,d.y)>Grid.RADIUS and not rushing and not _lands(k):
			_detach(k)
			dirty = true
	if _put_in() or _collect(p):
		_refresh()
		skyline.sync_mask(tiles,home,grid.center)
		return
	# Resolve the closest missing or changed tile first. No stale queue
	# survives a turn. Only the near tier registers collision shapes.
	queued = false
	var called := false # One step towards the rooms of one house at a time.
	var order := grid.desired
	if rushing:
		order = []
		if _rush(p): dirty = true
	var passenger := riding()
	if plunging>0. and not rushing and _fall_past(p): dirty = true
	for k in order:
		var id := Grid.parent(k)
		if not grid.plans.has(id): continue
		var old: Bay = tiles.get(k)
		var detail := _detail(k,p,old)
		if detail==Bay.Detail.FAR:
			if old and old.detail==detail: continue
			# Passengers would feel a jolt. Any page does for them, or the builder.
			if passenger and not _drawn(k):
				if skyline.pages.has(id): continue
				queued = true
				if not (making and making_at==k): _prepare(k,SHELL,detail,NAN)
				continue
			# Nearer parks go first. A page may have drawn this one by then.
			if not _drawn(k) and not ParkPlan.ready(grid.plans[id].history.city.plan.volume,Grid.local(k),false,queued):
				queued = true
				continue
			_attach(k,null,spawn_level,detail)
		else:
			var history: Space.History = grid.plans[id].history
			var local := Grid.local(k)
			if old and old.detail==detail and old.level!=SHELL:
				if plunging>0. and not rushing: continue
				if old.update_layers(history,p-old.position,not (passing or passenger),not called):
					if old.visit==Bay.Visit.NONE:
						dirty = true
						break
					# Lamps, signs and roads are no different for a house that
					# opens, and the bays behind it need not wait for it.
					called = true
					queued = true
					if old.visit==Bay.Visit.DONE: houses += 1
				continue
			var level := _level(history,local,p.y,old)
			if passenger or (last_safe.is_finite() and tiles.size()>=9 and (not on_foot or detail!=Bay.Detail.NEAR or _range(k,p)>URGENT)):
				queued = true
				if not (making and making_at==k): _prepare(k,level,detail,p.y)
				continue
			var key := Vector3i(local.x,level,local.y)
			var parks := ParkPlan.ready(history.city.plan.volume,local)
			if not history.city.grown.ready(history.city,key) or not parks:
				queued = true
				continue
			_attach(k,Routes.new(Space.new(history,key)),level,detail)
		dirty = true
		break
	if dirty: _refresh()
	if dirty or skyline.dirty: skyline.sync_mask(tiles,home,grid.center)


# --- At the speed of a train ------------------------------------------------

const RUSH := Vector2(34.,28.) # Metres per second at which whole bays give up, and go on.
const VERGE := 200. # Bays this close to the track are drawn.
const OUTLOOK := 8000. # A landing farther than this does not matter yet.
const EASE := 1.2 # Trains brake at least that hard.
var _path := PackedVector3Array()
var _pace := 0.
var _near := false # The landing is in reach of the bays.
var _lane := {} # Bays along the track, the ones below it first.
var _clear := 1.


# What a ride says about its way. After it, nothing of that is left.
func _ask(p: Vector3) -> void:
	var ride = aboard()
	var view: Dictionary = ride.outlook() if ride and ride.has_method(&"outlook") else {}
	_path = view.get("path",PackedVector3Array())
	_pace = view.get("pace",0.)
	landing = view.get("landing",Vector3.INF)
	var gap := Vector2(landing.x-p.x,landing.z-p.z).abs()
	if maxf(gap.x,gap.y)>OUTLOOK: landing = Vector3.INF
	# In reach of the landing the way there still belongs to the ride.
	_near = maxf(gap.x,gap.y)<Grid.RADIUS*BAY
	rushing = _pace>(1. if _near else (RUSH.y if rushing else RUSH.x))


# The way ahead: its bays, its plans and pages, and how much of it is there.
func _foresee(p: Vector3) -> void:
	_lane.clear()
	_clear = 1.
	var ids: Array[Vector2i] = []
	var here := 0
	while here+1<_path.size() and p.distance_squared_to(_path[here+1])<p.distance_squared_to(_path[here]): here += 1
	var sight := _pace*_pace/(2.*EASE)+500.
	var far := -128. # Metres to the point. The border of a plan may lie before it.
	for i in range(here,_path.size()):
		if i>here: far += _path[i].distance_to(_path[i-1])
		if far>skyline.REACH: break
		var k := grid.key_at(_path[i])
		var id := Grid.parent(k)
		if id in ids or not grid.valid(k): continue
		ids.append(id)
		if not skyline.pages.has(id): _clear = minf(_clear,(far-300.)/(sight-300.))
		# Without its plan a stretch only lacks the rails.
		if not grid.plans.has(id): _clear = minf(_clear,maxf(.35,far/(Grid.RADIUS*BAY)))
	skyline.first = ids
	var plans := ids.slice(0,3)
	if landing.is_finite():
		var id := Grid.parent(grid.key_at(landing))
		if not id in plans: plans.append(id)
		if not grid.plans.has(id): _clear = minf(_clear,(Vector2(landing.x-p.x,landing.z-p.z).length()-400.)/900.)
	_clear = clampf(_clear,0.,1.)
	grid.want(plans,&"way")
	if not rushing: return
	for wide: float in [0.,VERGE]:
		for at in _path:
			var d := (grid.key_at(at)-grid.center).abs()
			if maxi(d.x,d.y)>Grid.RADIUS+1: break
			for side in ([Vector3.ZERO] if wide==0. else [Vector3(wide,0,wide),Vector3(wide,0,-wide),Vector3(-wide,0,wide),Vector3(-wide,0,-wide)]):
				var k := grid.key_at(at+side)
				d = (k-grid.center).abs()
				if maxi(d.x,d.y)<=Grid.RADIUS and grid.valid(k): _lane[k] = true


## How much of its pace a ride may keep, down to 0 if it is about to outrun
## even the pages of the skyline.
func clear_ahead() -> float: return _clear


## Whether a traveller may step out: every bay within reach of a place stands
## there whole, and the physics server knows it.
func settled(p: Vector3, reach := 64.) -> bool:
	var low := grid.key_at(p-Vector3(reach,0,reach))
	var high := grid.key_at(p+Vector3(reach,0,reach))
	for x in range(low.x,high.x+1):
		for z in range(low.y,high.y+1):
			var k := Vector2i(x,z)
			if grid.valid(k) and not _firm(k): return false
	return true


func _firm(k: Vector2i) -> bool:
	return tiles.has(k) and tiles[k].detail==Bay.Detail.NEAR and ready_at[k]<=Engine.get_physics_frames()


# Bays the traveller will step into are made before anything else is in reach.
func _lands(k: Vector2i) -> bool: return _range(k,landing)<URGENT


# At speed nothing that stands is made anew, except where the ride will end.
func _glimpse(k: Vector2i, old: Bay) -> Bay.Detail:
	var range_m := _range(k,landing)
	if range_m<(Lod.NEAR if _near else URGENT): return Bay.Detail.NEAR
	if old and old.detail!=Bay.Detail.FAR: return old.detail
	return Bay.Detail.MID if _lane.has(k) or (_near and range_m<Lod.MID) else Bay.Detail.FAR


# The pages show the world, and bays beside the track come as shells. Whole ones
# are only made around the landing. All of it is left to the builder. Returns
# whether something went that lies far behind.
func _rush(p: Vector3) -> bool:
	var gone := false
	for k: Vector2i in tiles.keys():
		if k==home or _lane.has(k) or minf(_range(k,p),_range(k,landing))<Lod.MID+Lod.BAY_SLACK: continue
		# A body with many shapes takes long to free.
		if tiles[k].detail==Bay.Detail.NEAR and Engine.get_process_frames()%16: continue
		_detach(k)
		gone = true
		if released%4==0: break
	if builder.is_started(): return gone
	var order: Array = _lane.keys()
	if landing.is_finite():
		var around: Array[Vector2i] = []
		var middle := grid.key_at(landing)
		for x in range(-3,4):
			for z in range(-3,4):
				var k := middle+Vector2i(x,z)
				if grid.valid(k) and _range(k,landing)<(Lod.MID if _near else URGENT): around.append(k)
		around.sort_custom(func(a: Vector2i,b: Vector2i) -> bool: return _range(a,landing)<_range(b,landing))
		order.append_array(around)
	for k: Vector2i in order:
		var id := Grid.parent(k)
		if not grid.plans.has(id): continue
		var old: Bay = tiles.get(k)
		var detail := _detail(k,p,old)
		var whole := detail==Bay.Detail.NEAR or (_near and _range(k,landing)<Lod.MID)
		if old and old.detail==detail and (old.level!=SHELL or not whole): continue
		queued = true
		if whole: _prepare(k,_level(grid.plans[id].history,Grid.local(k),landing.y,old),detail,landing.y)
		else: _prepare(k,SHELL,detail,NAN)
		if builder.is_started(): break
	return gone


# A high-altitude ray may hit the permanent slab before its buildings
# have collision. Load that floor and repeat the ray on the next tick.
func prepare_landing(foot: Vector3) -> bool:
	var k := grid.key_at(foot)
	if not tiles.has(k): return false
	var height := roundi(foot.y)
	# The soil of a park belongs to the storey whose pavement lies above it.
	var cell := Grid.local(k)
	for y: int in tiles[k].layers:
		if absf(y-foot.y)<Parks.DEPTH and Parks.at(grid.plans[Grid.parent(k)].history.city.plan.volume,Vector3i(cell.x,y,cell.y))>=0: height = y
	return _solid(k,height)


# The same for a roof. Its building stands on a storey below, which may be
# further from the eye than the next one above.
func prepare_roof(foot: Vector3) -> bool:
	var k := grid.key_at(foot)
	if not tiles.has(k): return false
	var city := (grid.plans[Grid.parent(k)].history as Space.History).city
	var cell := Grid.local(k)
	for y: int in tiles[k].layers:
		if y<foot.y and Bay.top_of(city,Vector3i(cell.x,y,cell.y))>foot.y-1. and not _solid(k,y): return false
	return true


func _solid(k: Vector2i, height: int) -> bool:
	var bay := tiles[k]
	if not bay.layers.has(height) or bay.layers[height].detail==Bay.Detail.NEAR: return true
	var history: Space.History = grid.plans[Grid.parent(k)].history
	var cell := Grid.local(k)
	var key := Vector3i(cell.x,height,cell.y)
	if not history.city.grown.ready(history.city,key): return false
	bay._replace_layer(history,key,Bay.Detail.NEAR,Routes.new(Space.new(history,key)))
	_refresh()
	return false


# Too high to land. Pages alone show the ground, so nothing holds back speed.
func cruise(p: Vector3) -> void:
	if not cruising:
		cruising = true
		waiting = false
		at_wall = false
	grid.center = grid.key_at(p)
	var dirty := false
	for k: Vector2i in tiles.keys():
		if k==home:
			if tiles[k].visible:
				tiles[k].hide()
				dirty = true
			continue
		_detach(k)
		dirty = true
		if released%8==0: break
	if grid.worker.is_started() and not grid.worker.is_alive(): grid.worker.wait_to_finish()
	skyline.tick(grid,p,present)
	if dirty: _refresh()
	if dirty or skyline.dirty:
		var shown := tiles.duplicate()
		shown.erase(home)
		skyline.sync_mask(shown,home,grid.center)


# Take up normal streaming below. Old safe ground is far behind.
func descend() -> void:
	if not cruising: return
	cruising = false
	grid.center = Vector2i.MAX
	grid.previous = Vector2.INF
	last_safe = Vector3.INF


func supported(p: Vector3) -> bool:
	# A capsule or diagonal step needs all touched bays. Give the physics
	# server a full tick to register a newly installed body.
	for dx in [-.85,.85]:
		for dz in [-.85,.85]:
			if not _firm(grid.key_at(p+Vector3(dx,0,dz))): return false
	return true


# A flight passes over ground that is still loading. Its pages are already drawn
# and landing waits for the bays below. Only a walker needs them under foot.
func follow(p: Vector3, walker := true) -> Vector3:
	# Neither does the ground under a train matter to those on it.
	var passenger := riding()
	walker = walker and not passenger
	on_foot = walker
	# Only the physical ring limits stop travel. Keep the player sliding
	# along the wall even when the forward component cannot advance.
	var x := clampf(p.x,-Grid.Ring.X_LIMIT-grid.world_x(Vector3.ZERO)+2.,Grid.Ring.X_LIMIT-grid.world_x(Vector3.ZERO)-2.)
	var z := clampf(p.z,-Grid.Ring.HALF-grid.world_z(Vector3.ZERO)+1.,Grid.Ring.HALF-grid.world_z(Vector3.ZERO)-1.)
	at_wall = x!=p.x or z!=p.z
	_sink(p)
	p.x = x
	p.z = z
	_ask(p)
	var frame := Engine.get_process_frames()
	if frame!=last_frame:
		last_frame = frame
		_update(p)
		if not rushing: signs.sync(self,p)
		express.attend(p)
	waiting = not supported(p)
	# Whoever steps off waits at the door for the ground, not where they got on.
	if not waiting or passenger: last_safe = p
	elif walker and last_safe.is_finite():
		p.x = last_safe.x
		p.z = last_safe.z
	return p


func ground_at(p: Vector3) -> float:
	var id := Grid.parent(grid.key_at(p))
	if not grid.plans.has(id): return -INF
	var local := p-grid.local_offset(id)
	return grid.plans[id].terrain.height(local.x,local.z)


func lift_at(actor: CharacterBody3D) -> Bay.CoreLift:
	# A lift faces +X on the grid corner and straddles two bays on Z.
	var k := grid.key_at(actor.global_position+Vector3.BACK*8.)
	var bay: Bay = tiles.get(k)
	return bay.service_lift if bay and bay.visible else null


func lift_target(actor: CharacterBody3D, eye: Vector3, ray: Vector3, limit := 24.) -> Dictionary:
	var lift := lift_at(actor)
	var hit := lift.pick(actor,eye,ray,limit) if lift else {}
	if not hit.is_empty(): return hit
	# Switches of a substation stand in the bay that owns them.
	var bay: Bay = tiles.get(grid.key_at(actor.global_position))
	return bay.receiving.pick(actor,eye,ray,limit) if bay and bay.visible and bay.receiving else {}


## The water of the parks around a place.
func flows(p: Vector3) -> Array:
	var found := []
	var k := grid.key_at(p)
	for x in range(-1,2):
		for z in range(-1,2):
			var bay: Bay = tiles.get(k+Vector2i(x,z))
			if bay and bay.visible: found.append_array(bay.flows)
	return found


func refresh_flows() -> void:
	for bay in tiles.values():
		for flow in bay.flows: flow.refresh(pumps)


## What carries the traveller, or null.
func aboard():
	for ride in rides: if ride.riding: return ride
	return null


func riding() -> bool: return aboard()!=null


## Whether a body will go away with a train.
func leaves(body: Node) -> bool: return rides.any(func(ride) -> bool: return ride.owns(body))


func step_lifts(delta: float, actor: CharacterBody3D, vehicles := []) -> void:
	service_seconds += delta
	feed.now = service_seconds
	var filling := pumps.moving()
	pumps.now = service_seconds
	if filling: refresh_flows()
	for ride in rides: ride.step(delta,actor,vehicles)
	if _stations_seen!=stations.version:
		_stations_seen = stations.version
		# One station feeds columns in many plans.
		for data in grid.plans.values(): if data.has("services"): data.services.rebuild()
		for bay in tiles.values(): bay.power(stations)
		skyline.power()
		_refresh()
	for bay in tiles.values():
		if bay.receiving: bay.receiving.tick()
		if bay.service_lift:
			bay.service_lift.station.now = service_seconds
			bay.service_lift.vehicles = vehicles
			bay.service_lift.step(delta,actor if bay.visible else null)


func _exit_tree() -> void:
	if moving: return
	_drop()
	for stand in _growing: stand.finish()
	names.close()
	if not grid: return
	grid.close()
	for data in grid.plans.values(): data.history.city.grown.leave()
	ParkPlan.leave_all()
