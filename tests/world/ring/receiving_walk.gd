extends SceneTree
## A traveller walks in from the gate of a broken station, works the four
## switches one after another and sees the columns of the city supplied again.
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Hall := preload("res://scripts/world/view/receiving_hall.gd")
const Grid := Stage.Grid
const SPEED := 6.
# Where to go, and the switch that is used there.
const TOUR := [[Vector2(3,214),-1],[Vector2(3,206),-1],[Vector2(140,206),-1],[Vector2(140,80),-1],[Vector2(-83,80),-1],[Vector2(-83,92.6),0],
	[Vector2(-83,80),-1],[Vector2(0,80),-1],[Vector2(0,24),-1],[Vector2(19,24),-1],[Vector2(19,34),1],[Vector2(19,24),-1],[Vector2(-19,24),-1],[Vector2(-19,34),2],
	[Vector2(-19,24),-1],[Vector2(0,24),-1],[Vector2(0,104.2),3]]
var failures := 0
var stage := Stage.new()
var actor := CharacterBody3D.new()


func _initialize() -> void: run.call_deferred()


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	push_error("FAILED "+label)


func run() -> void:
	var a := Grid.Arrival.new(114514,2438656+384,-175360+384)
	var patch := Stage.Deck.Ground.new()
	patch.update_patch(a.terrain,a.region)
	stage.build_patch(a.history,patch,{},a.key,true)
	patch.free()
	root.add_child(stage)
	var lot
	for l in a.history.city.plan.volume.factories.lots: if l.airport is Hall.Station: lot = l
	check(lot!=null and lot.airport.site.state==Hall.Station.Plan.FAULT,"A broken station")
	for z in range(lot.cell.y,lot.cell.y+3):
		for x in range(lot.cell.x,lot.cell.x+3):
			var key := Vector3i(x,int(lot.y),z)
			stage._attach(Vector2i(x,z),Stage.Routes.new(Stage.Space.new(a.history,key)),key.y,Stage.Bay.Detail.NEAR)
	var hall: Hall
	for bay in stage.tiles.values(): if bay.receiving: hall = bay.receiving
	check(hall!=null and not hall.lamps[0].visible and hall.module.position==Hall.MODULES[0],"Dark halls, the spare on its rack")
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = .3
	shape.shape.height = 1.7
	shape.position.y = .86
	actor.add_child(shape)
	actor.collision_mask = 1
	root.add_child(actor)
	await physics_frame
	await physics_frame
	var t := hall.global_transform
	var grid: Stage.Services = stage.services_for(Vector2i.ZERO)
	check(not grid.trunks.is_empty() and grid.trunks.keys().all(func(c): return not grid.fed(c)),"No trunk line in the columns")
	var own := grid.trunks.keys().filter(func(c): return hall.site in grid.trunks[c])
	var before := grid.version
	actor.global_position = t*Vector3(TOUR[0][0].x,.1,TOUR[0][0].y)
	for stop: Array in TOUR.slice(1):
		await _go(t*Vector3(stop[0].x,0,stop[0].y))
		if stop[1]<0: continue
		var eye := actor.global_position+Vector3.UP*1.55
		var button: AABB = t*Hall.key(stop[1])
		var hit := stage.lift_target(actor,eye,eye.direction_to(button.get_center()),4.)
		check(hit.get("switch",-1)==stop[1] and hit.get("lift")==hall,"Switch %d in reach"%stop[1])
		if hit.is_empty(): continue
		print(hit.label)
		check(hit.lift.use(hit,actor),"It can be used")
		print("  ",hit.lift.feedback)
		check(not hit.lift.use(hit,actor) or stop[1]==0,"Its label has changed")
		if stop[1]==0 and not stage.stations.lit(hall.site): hall.operate(0)
	check(stage.stations.live(hall.site) and hall.lamps[0].visible and hall.module.position==Hall.MODULES[2],"Repaired and lit")
	stage.step_lifts(.1,actor)
	check(grid.version>before and own.size()>1 and own.all(func(c): return grid.fed(c)),"The columns are fed again")
	print(hall.reading())
	# The change outlives the bay.
	var middle: Vector2i = lot.cell+Vector2i.ONE
	var key := Vector3i(middle.x,int(lot.y),middle.y)
	stage._attach(middle,Stage.Routes.new(Stage.Space.new(a.history,key)),key.y,Stage.Bay.Detail.NEAR)
	check(stage.tiles[middle].receiving!=hall and stage.stations.live(stage.tiles[middle].receiving.site) and stage.tiles[middle].receiving.lamps[0].visible,"Still repaired after streaming")
	# and the journey: what a save holds brings it back in another run.
	var saved: Dictionary = bytes_to_var(var_to_bytes(stage.stations.changes))
	var again := Stage.Receiving.new()
	check(not again.live(hall.site),"Broken in a new journey")
	again.restore(saved)
	check(again.live(hall.site) and again.version>0,"Repaired in the one that goes on")
	print("Receiving walk failures: ",failures)
	stage.free()
	quit(int(failures>0))


func _go(to: Vector3) -> void:
	for n in 4000:
		var way := (to-actor.global_position)*Vector3(1,0,1)
		if way.length()<.15: return
		# Long steps are safe, the sweep still finds every wall on the way.
		actor.velocity = way.normalized()*minf(SPEED*4.,way.length()*60.)+Vector3.DOWN*2.
		actor.move_and_slide()
		if n%8==7: await physics_frame
	check(false,"Way to %s blocked at %s"%[to,actor.global_position])
