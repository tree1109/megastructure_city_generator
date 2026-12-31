extends SceneTree
const Plan := preload("res://scripts/world/ring/interior_plan.gd")
const Arrival := preload("res://scripts/world/ring/arrival.gd")
var kinds := {}
var rooms := 0
var levels := 0
var portals := 0
var stairs := 0
var failures := 0


func check(ok: bool, note: String) -> void:
	if not ok:
		if failures<8: printerr(note)
		failures += 1


func validate(net: Plan.Routes, i: int) -> void:
	var plot := net.deck.plots[i]
	var openings: Array[Rect2] = []
	for n in plot.floors.size():
		var plan := Plan.new(net,i,n,true)
		levels += 1
		var floor_data := plan.floor_data
		var tag := "%s %d"%[plot.id,n]
		var covered := 0.
		for j in plan.slabs.size():
			var slab := plan.slabs[j]
			covered += slab.get_area()
			for hole in openings: check(not slab.intersects(hole),"Sealed stair "+tag)
			for k in j: check(not slab.intersects(plan.slabs[k]),"Overlapping slabs "+tag)
		for hole in openings: covered += hole.get_area()
		if n>0:
			check(absf(covered-plot.floors[n-1].outline.get_area())<.1,"Missing floor "+tag)
		openings.clear()
		for port in plan.portals:
			portals += 1
			var at := Vector2(port.door.x,port.door.z)
			var along := at-Vector2(port.normal.x,port.normal.z)*.5
			check(floor_data.routes[0].has_point(along) or floor_data.routes[1].has_point(along),"Bridge not in corridor "+tag)
		for edge in plan.climbs:
			openings.append(edge.opening)
			if edge.kind==Plan.Vertical.STAIR: stairs += 1
		if n+1<plot.floors.size(): check(not openings.is_empty(),"No climb "+tag)
		for room in plan.rooms:
			kinds[room.kind] = true
			rooms += 1
			check(room.width>=2. and room.area.size.x>room.width,"Door width "+tag)
			var threshold := room.door-Vector2(0,.5)
			check(plan.cross.has_point(threshold),"Door to corridor "+tag)
			var area := plot.project(room.area.grow(-.15))
			check(floor_data.outline.encloses(area) and not area.intersects(floor_data.shaft),"Room bounds "+tag)
			for route in floor_data.routes: check(not area.intersects(route),"Blocked route "+tag)


func _initialize() -> void:
	for center: Vector2i in [Vector2i(2361344,-129024),Vector2i(96256,-96256)]:
		var history: Plan.Space.History = Arrival.generate(61223,center.x,center.y).history
		for key in history.city.plan.parcels:
			if history.fallen.has(key): continue
			var net := Plan.Routes.new(Plan.Space.new(history,key))
			for i in net.deck.plots.size(): validate(net,i)
	check(kinds.size()==5 and rooms>0 and portals>0 and stairs>0,"Incomplete sample")
	print("Interior floors ",levels," rooms ",rooms," types ",kinds.keys()," bridge portals ",portals," stairs ",stairs," failures ",failures)
	quit(int(failures>0))
