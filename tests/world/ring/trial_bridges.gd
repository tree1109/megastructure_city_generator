extends SceneTree
## Roads of the trial land cross its rivers on bridges that one can walk on.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Carpet := preload("res://scripts/world/view/road_carpet.gd")
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const Volume := Terrain.Volume
const Ring := Terrain.Ring
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",label)


func _initialize() -> void:
	var world := Ring.new(Ring.Trial.SEED | Ring.TRIAL)
	var chunk := Ring.Chunk.new(world.world_seed,-2117697,-1100893,Volume.SPAN)
	var volume := Volume.new(world,chunk.center_x(),chunk.center_z())
	var terrain := Terrain.new(volume,Terrain.sample_corners(volume))
	var graph := terrain.roads(volume)
	var over := 0
	var steepest := 0.
	var bays := {}
	for edge in graph.edges:
		if edge.kind==graph.RAMP: continue
		var last := NAN
		for s in range(0,int(edge.length),4):
			var p := edge.at(s)
			if not Rect2(0,0,Volume.SPAN,Volume.SPAN).has_point(p):
				last = NAN
				continue
			var y := terrain.road_height(p.x,p.y)
			var r := world.land.river(chunk.start_x+int(p.x),chunk.start_z+int(p.y))
			if r.x<-4.:
				over += 1
				check(y>r.y+4.8,"The deck clears the water")
				check(terrain.height(p.x,p.y)<r.y,"Water runs below")
				bays[Vector2i(p/Volume.BAY)] = true
			if r.x<Ring.Trial.BANK+100. and not is_nan(last): steepest = maxf(steepest,absf(y-last)/4.)
			last = y
	print("points above water %d in %d bays, steepest %.3f"%[over,bays.size(),steepest])
	check(over>10,"A river to cross")
	check(steepest<.3,"No step onto the bridge")
	# The surface of the carpet carries a traveller across, and nothing hangs below it.
	for bay: Vector2i in bays:
		var carpet := Carpet.new(graph,terrain,Rect2(Vector2(bay)*Volume.BAY,Vector2.ONE*Volume.BAY))
		var decks := 0
		var walls := 0
		for i in range(0,carpet.vertices.size(),3):
			var a := carpet.vertices[i]
			var normal := (carpet.vertices[i+1]-a).cross(carpet.vertices[i+2]-a).normalized()
			if absf(normal.y)<.2: walls += 1
			elif int(carpet.kinds[i].y)<carpet.VERGE and a.y>terrain.height(a.x,a.z)+3.: decks += 1
		check(decks>20 and walls>20,"Deck, parapets and piers in %s"%bay)
	# The distant page draws the same crossing.
	var page := Page.new()
	page.build(chunk,{},true)
	var far := 0
	for p in page.vertices:
		var r := world.land.river(chunk.start_x+int(p.x),chunk.start_z+int(p.z))
		if r.x<0. and p.y>r.y+3. and p.y<r.y+9.: far += 1
	print("far vertices above water ",far)
	check(far>50,"Bridges far away")
	print("trial bridge failures ",failures)
	quit(mini(failures,1))
