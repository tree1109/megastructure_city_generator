extends SceneTree
const Stage := preload("res://scripts/world/view/ring_stream.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, note: String) -> void:
	if ok: return
	failures += 1
	printerr(note)


func run() -> void:
	var patch := Stage.Grid.Arrival.generate(61223,2361344,-129024)
	var history: Stage.Space.History = patch.history
	var chosen: Stage.Space.City.Site
	for site in history.city.sites:
		if site.kind!=Stage.Space.City.HOUSING or history.fallen.has(site.key): continue
		if not chosen or site.bounds.size.y>chosen.bounds.size.y: chosen = site
	if not chosen or chosen.bounds.size.y<170.:
		printerr("Missing tall residential test case")
		quit(1)
		return
	var key := chosen.key
	var net := Stage.Routes.new(Stage.Space.new(history,key))
	var index := -1
	for i in net.deck.plots.size():
		if net.deck.plots[i].site==chosen: index = i
	var building := net.deck.plots[index]
	var ground := Stage.Deck.Ground.new()
	var patch_rect := Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.)
	ground.update_patch(patch.terrain,patch_rect)
	var stage := Stage.new()
	stage.build_patch(history,ground,{key:net},key,true)
	ground.free()
	root.add_child(stage)
	var bay := stage.tiles[Vector2i(key.x,key.z)]
	var space := stage.get_world_3d().direct_space_state
	var top := building.floors.size()-1
	for n: int in [0,1,2,top,top-1,1,0]:
		var f := building.floors[n]
		var mid := f.routes[0].get_center()
		var at := Vector3(mid.x,f.y+1.5,mid.y)
		for j in bay.layers.size()+2:
			if not bay.update_layers(history,at): break
		await physics_frame
		await physics_frame
		var layer = bay.layers[key.y]
		check(layer.detail==Stage.Bay.Detail.NEAR and layer.occupied.has(index),"Interior retained at %d"%n)
		var query := PhysicsRayQueryParameters3D.create(at,at-Vector3.UP*2.,1)
		query.hit_from_inside = true
		var down := space.intersect_ray(query)
		check(not down.is_empty() and absf(down.position.y-f.y)<.04 and down.normal.y>.99,"Missing floor %d"%n)
		query.to = at+Vector3.UP*f.rise
		var up := space.intersect_ray(query)
		check(not up.is_empty() and up.position.y-f.y>2.2,"Missing ceiling or insufficient clearance %d"%n)
	for j in bay.layers.size()+2:
		if not bay.update_layers(history,chosen.entry+Vector3.RIGHT*400.): break
	check(bay.layers[key.y].occupied.is_empty(),"Unload rooms outside near range")
	print("Residential ",key," levels ",top+1," height ",chosen.bounds.size.y," m. Interior stream failures: ",failures)
	stage.queue_free()
	await process_frame
	quit(failures)
