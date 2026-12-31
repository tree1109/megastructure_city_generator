extends SceneTree
const Space := preload("res://scripts/world/ring/local_space.gd")
const History := Space.History
const Volume := Space.Volume
const Ring := Volume.Ring
var failures := 0
var total := 0


func check(ok: bool, description: String) -> void:
	if ok: return
	if failures<6: push_error(description)
	failures += 1


func build(x: int, z: int) -> History:
	var plan := History.Plan.new(Volume.new(Ring.new(61223),x,z))
	var nets := {}
	for i in 4: nets[i] = Space.Net.new(plan,i)
	return History.new(Space.City.new(plan,nets),nets)


func validate(plot: Space.Plot) -> void:
	var site := plot.site
	var y := float(site.key.y)
	check(plot.floors[0].entry==site.entry and plot.approach.grow(.01).has_point(Vector2(site.tap.x,site.tap.z)),"Entrance to street")
	for f in plot.floors:
		total += 1
		check(is_equal_approx(f.y,y) and f.clearance>2. and f.y+f.rise<=site.bounds.end.y+.001,"Height")
		y = f.y+f.rise
		check(f.shaft==plot.floors[0].shaft,"Shared shaft")
		check((f.entry==site.entry)==(f==plot.floors[0]),"Only street level has a street entrance")
		var reserved: Array[Rect2] = [f.shaft,f.equipment,f.service]
		if f.debris.has_area(): reserved.append(f.debris)
		reserved.append_array(f.routes)
		for i in reserved.size():
			var r := reserved[i]
			check(r.has_area() and f.outline.grow(.001).encloses(r),"Reservation inside "+plot.id)
			for j in i:
				check(not r.grow(-.001).intersects(reserved[j]),"Overlap %s %s %s"%[plot.id,i,j])
		var hall := f.routes[0]
		var cross := f.routes[1]
		var bridge := f.routes[2]
		check(hall.intersects(cross,true) and cross.intersects(bridge,true) and bridge.grow(.001).intersects(f.shaft),"Continuous route")
		if f.entry.is_finite(): check(hall.grow(.001).has_point(plot.entrance),"Street entrance touches hall")
		check(f.category(f.shaft.get_center(),true)=="井道","Query shaft")


func snapshot(space: Space) -> Dictionary:
	var values := {}
	for plot in space.plots:
		var rows := []
		for floor in plot.floors:
			var rects := []
			for r: Rect2 in [floor.outline,floor.shaft,floor.equipment]+floor.routes:
				rects.append([r.position-plot.entrance,r.size])
			rows.append([floor.y,floor.rise,rects])
		values[plot.id] = [plot.site.entry-space.history.networks[0].position(space.key),plot.direction,rows]
	return values


func _initialize() -> void:
	var city := build(96256,-106752)
	var unique := {}
	var empty := 0
	var fallen := 0
	var ports := {}
	var matched := 0
	for p in city.city.plan.parcels:
		var space := Space.new(city,p)
		if space.plots.is_empty():
			empty += 1
			check(not space.empty_reason(false).is_empty(),"Explain vacant sites")
		if space.record.broken and not space.plots.is_empty():
			fallen += 1
			check(space.floors_at(0,true).is_empty() and not space.floors_at(0,false).is_empty(),"Cannot rebuild on a breach")
		for road in space.roads:
			if ports.has(road.id):
				var a: Dictionary = ports[road.id]
				check(a.end==road.end and a.direction==-road.direction and a.broken==road.broken,"Shared road port")
				matched += 1
			ports[road.id] = road
		for plot in space.plots:
			check(not unique.has(plot.id),"Duplicate plot")
			unique[plot.id] = true
			validate(plot)
	check(unique.size()==city.city.sites.size() and empty>0 and fallen>0 and matched>0,"Sample coverage")
	# Two inner bays with several street-facing plots each. The game never moves
	# its windows by a part. Old quarters rely on that, the plan does not.
	Space.City.Grown.enable(false)
	city = build(96256,-106752)
	var crowded: Array[Vector3i] = []
	for key in city.city.plan.parcels:
		if crowded.size()<2 and key.x>1 and key.x<15 and Space.new(city,key).plots.size()==3: crowded.append(key)
	check(crowded.size()==2,"Crowded sample bays")
	var p := crowded[0]
	var original := snapshot(Space.new(city,p))
	check(original.size()==3 and original==snapshot(Space.new(build(96256+Ring.LENGTH,-106752),p)),"Periodic and repeatable")
	var shifted := build(96512,-106752)
	check(original==snapshot(Space.new(shifted,p-Vector3i.RIGHT)),"Neighbour recomputation")
	var f06 := crowded[1]
	check(snapshot(Space.new(city,f06))==snapshot(Space.new(shifted,f06-Vector3i.RIGHT)),"Second bay recomputation")
	Space.City.Grown.enable()
	var edge := build(Ring.LENGTH-Volume.HALF,Ring.HALF)
	check(edge.city.plan.volume.z==Ring.HALF-Volume.HALF,"Outer wall")
	check(Space.new(edge,Vector3i(15,0,16)).plots.is_empty(),"No phantom floors outside")
	print("Local space: ",unique.size()," buildings, ",total," floors, ",matched," road pairs, ",fallen," lost decks, ",failures," failures")
	quit(int(failures>0))
