extends SceneTree
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const V := Arrival.Volume
const R := V.Routes
const Industry := preload("res://scripts/world/ring/industrial_yard.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<5: push_error(label)
	failures += 1


func check_service(v: V, terrain: Arrival.Terrain) -> void:
	var map := v.routes
	var works := map.works
	var types := [0,0,0]
	for yard in works.yards:
		if yard.kind==R.Works.Kind.SEWAGE:
			check(yard.unit!=null,"Sewage works have a dedicated site plan")
			continue
		types[yard.kind] += 1
		var center := yard.cell*256+Vector2i(152,152)
		var entrance := Vector2(center)-88.*(Vector2.DOWN if yard.front else Vector2.RIGHT)
		check(R.distance_sq(entrance,works.lines)<1.,"Industrial frontage")
		var height := terrain.height(center.x,center.y)
		var plant := Industry.new(yard,height,true,true)
		var cap := v.cell_at(yard.cell.x,yard.cell.y).floors[0]-V.UNDERSIDE
		for piece in plant.parts:
			var box := piece.frame*AABB(-piece.size*.5,piece.size)
			check(box.end.y<cap,"Below girders")
			var p := Vector2(box.get_center().x,box.get_center().z)
			var radius := maxf(box.size.x,box.size.z)*.5
			if box.position.y>terrain.height(p.x,p.y)+5.: continue
			check(R.distance_sq(p,works.lines)>=pow(radius+8.,2.),"Freight vehicle clearance")
	for exit in works.exits:
		check(R.distance_sq(exit,map.highways)<.01 and R.distance_sq(exit,works.lines)<.01,"Service junction meets highway")
	var cores := 0
	for piece in v.pieces:
		if piece.kind!=V.PRIMARY: continue
		var at := piece.box.get_center()
		if at.x>=4096. or at.z>=4096.: continue
		if not v.has_riser(roundi(at.x/256.),roundi(at.z/256.)): continue
		cores += 1
		check(works.gates.has(Vector2(at.x,at.z)+Vector2(64,64)),"Loaded core has access")
	print("Active cores ",cores," gates ",works.gates.size()," junctions ",works.exits.size()," tanks / depots / ruins ",types)
	check(cores>10 and works.exits.size()>=3 and not types.has(0),"Mixed industrial districts")
	# Flood the actual road segments from highway intersections, including
	# T junctions where the far endpoint is in the middle of another run.
	var reachable := PackedVector4Array()
	var unseen := []
	for line in works.lines:
		var a := Vector2(line.x,line.y)
		var b := Vector2(line.z,line.w)
		if R.distance_sq(a,map.highways)<.01 or R.distance_sq(b,map.highways)<.01:
			reachable.append(line)
		else: unseen.append(line)
	var head := 0
	while head<reachable.size():
		var road := reachable[head]
		head += 1
		for i in range(unseen.size()-1,-1,-1):
			var r: Vector4 = unseen[i]
			if maxf(r.x,road.x)>minf(r.z,road.z) or maxf(r.y,road.y)>minf(r.w,road.w): continue
			reachable.append(r)
			unseen.remove_at(i)
	for gate in works.gates:
		check(R.distance_sq(gate,reachable)<.01,"Gate connected to highway %s"%gate)


# Decks may span roads, so pick a stretch in the open to land on.
func open_point(v: V,service: bool) -> Vector2:
	var lines := v.routes.works.lines if service else v.routes.highways
	for line in lines:
		for i in 33:
			var p := Vector2(line.x,line.y).lerp(Vector2(line.z,line.w),i/32.).round()
			if minf(p.x,p.y)<300. or maxf(p.x,p.y)>3700.: continue
			if v.cell_at(int(p.x/256.),int(p.y/256.)).floors.is_empty() and R.distance_sq(p,lines)<.6: return p
	return Vector2.INF


# Rural lanes line the streets of a large conurbation all over.
func check_settled(ring: R.Ring) -> void:
	var region := R.Urban.new(ring)
	var settled := 0
	for n in 36:
		@warning_ignore("integer_division")
		var map := R.new(ring,2334720+n%6*8192,-155648+n/6*8192,true,false,region)
		settled += int(map.houses.any(func(h): return Rect2(0,0,4096,4096).has_point(h.point)))
	print("Settled windows ",settled," of 36")
	check(settled>=24,"Roadside villages all over the conurbation")


func _initialize() -> void:
	var ring := V.Ring.new(61223)
	check_settled(ring)
	var v := V.new(ring,2359296+2048,-131072+2048)
	var map := v.routes
	var works := map.works
	var t := Arrival.Terrain.new(v,Arrival.Terrain.sample_corners(v))
	check_service(v,t)
	# The outer boundary of a district, partly over open land.
	var edge := V.new(ring,2344960,-120832)
	for service: bool in [true,false]:
		var p := open_point(edge,service)
		check(p.is_finite(),"Open road")
		if not p.is_finite(): continue
		var access := Arrival.new(61223,edge.x-V.HALF+int(p.x),edge.z-V.HALF+int(p.y))
		var roads := access.history.city.plan.volume.routes
		check(not access.on_deck and R.distance_sq(access.target,roads.works.lines if service else roads.highways)<1.,"Surface arrival on a road")
	var shifted := V.new(ring,v.x+256,v.z-256)
	for z in 15:
		for x in range(1,16):
			var a := z*16+x
			var b := (z+1)*16+x-1
			check(works.strips[a].is_equal_approx(shifted.routes.works.strips[b]),"Stable service road after panning")
			check(works.paved[a]==shifted.routes.works.paved[b],"Stable industrial yards after panning")
	var count := 0
	var buildings := 0
	var interior := Rect2(0,0,4096,4096)
	var open := 0
	var trees := 0
	# Roads end on another road. Only a few access roads are cul-de-sacs.
	var ends := {}
	var village := V.new(ring,2336768,-145408)
	for network: R in [map,edge.routes,village.routes]:
		for line in network.highways:
			for point: Vector2 in [Vector2(line.x,line.y),Vector2(line.z,line.w)]:
				if not interior.has_point(point): continue
				var arms := 0
				for other in network.highways: arms += int(R.distance_sq(point,PackedVector4Array([other]))<1.)
				ends[point+Vector2(network._x-map._x,network._z-map._z)] = arms
	print("Road ends ",ends.values())
	check(ends.values().any(func(n): return n>=3),"Connected junctions")
	check(ends.values().count(1)*4<=ends.size(),"Mostly through roads")
	var vt := Arrival.Terrain.new(village,Arrival.Terrain.sample_corners(village))
	for town in village.routes.towns:
		check(R.distance_sq(town.turn,village.routes.highways)<1.,"Disconnected town turn")
		if not interior.has_point(town.turn): continue
		print("Village turn ",town.turn," lane ",town.axis," y ",vt.height(town.turn.x,town.turn.y))
		count += 1
	for house in village.routes.houses:
		if not interior.has_point(house.point): continue
		buildings += 1
		check(R.distance_sq(house.point,village.routes.lanes)>14.*14. and R.distance_sq(house.point,village.routes.highways)>34.*34.,"House in street")
	for town in map.towns:
		check(R.distance_sq(town.turn,map.highways)<1.,"Disconnected town turn")
		if not interior.has_point(town.turn): continue
		print("Turn ",town.turn," lane ",town.axis," y ",t.height(town.turn.x,town.turn.y))
		count += 1
	for house in map.houses:
		if not interior.has_point(house.point): continue
		buildings += 1
		check(R.distance_sq(house.point,map.lanes)>14.*14.,"House in street")
		check(R.distance_sq(house.point,map.highways)>34.*34.,"House on highway")
		check(R.distance_sq(house.point,works.lines)>=26.*26.,"House on service road")
	for cell in v.bays:
		for tree in cell.growth.trees:
			var p := Vector2(tree.x,tree.z)
			check(R.distance_sq(p,map.highways)>=26.*26. and R.distance_sq(p,map.lanes)>=52.*52.,"Tree on road or yard")
			check(R.distance_sq(p,works.lines)>=20.*20.,"Tree on freight road")
			trees += 1
		for tile in cell.growth.canopy:
			var p := Vector2(tile.x,tile.y)
			check(R.distance_sq(p,map.highways)>=48.*48. and R.distance_sq(p,map.lanes)>=74.*74. and R.distance_sq(p,works.lines)>=42.*42.,"Forest on road or yard")
		if cell.highway_distance<348.:
			open += 1
	print("Town turns ",count," houses ",buildings," open bays ",open," decks ",v.deck_count," trees ",trees)
	for post in v.posts.values()+v.cores.values():
		var at := Vector2(post.box.get_center().x,post.box.get_center().z)
		var half: float = post.box.size.x*.5
		check(R.distance_sq(at,map.highways)>=(half+22.)*(half+22.),"Column stands in a highway")
		check(R.distance_sq(at,map.lanes)>=(half+10.)*(half+10.),"Column stands in a lane")
	check(trees>0,"Roadside groves")
	R.Pools.apply("house.home",[0,0,1,0])
	R.Pools.apply("house.tower",[0,0,0,1])
	var forced := V.new(ring,village.x,village.z).routes
	for key in ["house.home","house.tower"]: R.Pools.apply(key,R.Pools.POOLS[key].weights)
	check(forced.houses.size()==village.routes.houses.size() and forced.houses.size()>0,"Stable housing count")
	for i in mini(forced.houses.size(),village.routes.houses.size()):
		var a := forced.houses[i]
		var b := village.routes.houses[i]
		check(a.style==(3 if b.tower else 2),"Roof by role")
		check(a.point==b.point and a.size==b.size and a.basis==b.basis and a.tower==b.tower,"Stable lot")
	var wrapped := R.new(ring,v.x-V.HALF+V.Ring.LENGTH,v.z-V.HALF)
	check(map.highways==wrapped.highways and map.lanes==wrapped.lanes,"Wrap world road layout")
	check(map.highways!=R.new(V.Ring.new(101),v.x-V.HALF,v.z-V.HALF).highways,"Independent road seeds")
	check(count>0 and buildings>8 and open>30 and v.deck_count>100,"Varied ground network")
	for d in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
		var next := V.new(ring,v.x+d.x*4096,v.z+d.y*4096)
		var nt := Arrival.Terrain.new(next,Arrival.Terrain.sample_corners(next))
		for i in 129:
			var point := Vector2i(64,64)+Vector2i(d)*64+Vector2i(d.y,d.x)*(i-64)
			var other := point-Vector2i(d)*128
			var a := Vector2(point)*32.
			var b := Vector2(other)*32.
			check(is_equal_approx(t.height(a.x,a.y),nt.height(b.x,b.y)),"Seam terrain grading")
			check(is_equal_approx(R.distance_sq(a,map.highways),R.distance_sq(b,next.routes.highways)),"Seam highway")
			check(is_equal_approx(R.distance_sq(a,map.lanes,40000.),R.distance_sq(b,next.routes.lanes,40000.)),"Seam lane")
			check(is_equal_approx(R.distance_sq(a,works.lines,40000.),R.distance_sq(b,next.routes.works.lines,40000.)),"Seam service road")
	for seed_value in [61223,0,99,2147483647]:
		for i in range(-8,9):
			var roads := R.new(V.Ring.new(seed_value),i*4096,-i*4096)
			for j in 16:
				for k in 16:
					var bounds := Rect2(j*256,k*256,256,256)
					check(R.within(roads.highways,bounds,22.).size()<=6 and R.within(roads.lanes,bounds,12.).size()<=3,"Instance capacity")
			var total := R.within(roads.highways,interior,22.).size()+R.within(roads.lanes,interior,12.).size()
			check(total<=64,"Page capacity")
	print("Ground routes failures: ",failures)
	quit(int(failures>0))
