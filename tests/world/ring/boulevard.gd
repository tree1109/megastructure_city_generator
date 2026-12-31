extends SceneTree
## The main streets and core columns of a city with a broken substation stay
## dark, and burn at night once it is repaired. The points of light of the
## skyline stand where the street has a post.
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Air := preload("res://scripts/viewer/structure/deck_atmosphere.gd")
const Plan := preload("res://scripts/world/ring/boulevard_plan.gd")
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const View := preload("res://scripts/world/view/boulevard_lights.gd")
const Grid := Stage.Grid
var failures := 0
var stage := Stage.new()
var air := Air.new()
var camera := Camera3D.new()
var actor := CharacterBody3D.new()


func _initialize() -> void: run.call_deferred()


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	push_error("FAILED "+label)


func run() -> void:
	var a := Grid.Arrival.new(114514,2438656+384,-175360+384)
	var history := a.history
	var city := history.city
	var volume := city.plan.volume
	var net = city.built_networks[Plan.City.Net.ROAD]
	var began := Time.get_ticks_usec()
	var found := Plan.survey(city,history.fallen)
	var took := Time.get_ticks_usec()-began
	check(not found.is_empty(),"Lights around a broken station")
	var site: Plan.Receiving.Site
	var total := Vector2i.ZERO
	for lights: Plan.Lights in found.values():
		site = lights.site
		total += Vector2i(lights.streets.size(),lights.columns.size())
		check(site.state!=Plan.Receiving.DARK,"No lights without voltage")
		for p in lights.streets:
			var key := Vector3i(floori(p.x/256.),roundi(p.y-Plan.HEAD),floori(p.z/256.))
			check(city.street_arms.has(key) and not history.fallen.has(key),"A street under each lamp")
			var d: Vector3 = (p-net.position(key)).abs()
			check(minf(d.x,d.z)<=net.ARTERIAL and maxf(d.x,d.z)<=128.,"The lamp hangs over the carriageway")
	check(total.x>50 and total.y>8,"Streets and columns")
	print("lights ",total,"  ",took/1000.," ms")
	var patch := Stage.Deck.Ground.new()
	patch.update_patch(a.terrain,a.region)
	# A main street of the same structure.
	var key := Vector3i(-1,0,0)
	for k: Vector3i in city.street_arms:
		if k.x<1 or k.z<1 or k.x>14 or k.z>14 or history.fallen.has(k) or volume.factories.feeding(k)==null or volume.factories.station(k): continue
		if city.street_arms[k].any(func(d): return net.arterial(k,d) and not history.fallen.has(k+d)): key = k
	stage.build_patch(history,patch,{},a.key,true)
	patch.free()
	root.add_child(stage)
	root.add_child(camera)
	root.add_child(air)
	air.setup(history,true,camera,stage)
	air.set_process(false)
	stage._attach(Vector2i(key.x,key.z),Stage.Routes.new(Stage.Space.new(history,key)),key.y,Stage.Bay.Detail.NEAR)
	stage._refresh()
	site = volume.factories.feeding(key)
	var bay: Stage.Bay = stage.tiles[Vector2i(key.x,key.z)]
	var view: View = bay.layers[key.y].street.boulevard
	check(view!=null and not view.heads.is_empty(),"Lamp heads up close")
	# Only a post that had to give way to a door or a bridge may be missing.
	var near := 0
	var far: PackedVector3Array = found[site.id].streets
	for p in far:
		if Vector2i(floori(p.x/256.),floori(p.z/256.))!=Vector2i(key.x,key.z) or absf(p.y-key.y)>12.: continue
		if Array(view.heads).any(func(q: Vector3): return q.distance_to(p)<.05): near += 1
	check(near>=2,"Both tiers put them in the same place")
	air.daylight = 0.
	camera.position = view.heads[0]-Vector3.UP*5.
	var broken := site.state==Plan.Receiving.FAULT
	if broken:
		check(not view.visible and stage.street_lamps.is_empty(),"Dark before the repair")
	stage.stations.put(site,"fitted",true)
	stage.stations.put(site,"closed",true)
	stage.step_lifts(.1,actor)
	check(view.visible and stage.street_lamps.size()>=view.heads.size(),"Lit after the repair")
	air._sample(camera.position)
	check(air.pool.any(func(l): return l.visible and l.position.distance_to(view.heads[0])<.1 and l.light_energy>8.),"They light the road at night")
	air.daylight = 1.
	air._sample(camera.position)
	check(not air.pool.any(func(l): return l.visible and l.position.distance_to(view.heads[0])<.1),"and rest by day")
	stage._attach(Vector2i(key.x,key.z),Stage.Routes.new(Stage.Space.new(history,key)),key.y,Stage.Bay.Detail.NEAR)
	check(stage.tiles[Vector2i(key.x,key.z)].layers[key.y].street.boulevard.visible,"Still lit after streaming")
	stage.stations.put(site,"closed",false)
	stage.step_lifts(.1,actor)
	check(stage.street_lamps.is_empty(),"Dark once the breaker opens")
	actor.free()
	print("boulevard: ",failures," failures")
	quit(failures)
