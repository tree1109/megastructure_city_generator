extends SceneTree

const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Network := preload("res://scripts/world/ring/infrastructure.gd")
var failures := 0
var beside := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<5: push_error(label)
	failures += 1


func validate(net: Network) -> void:
	for p in net.adjacency:
		var lot := net.plan.parcels[p]
		check(lot.kind not in [Plan.NATURE,Plan.RESERVE],"No service through vacant floor")
		if net.kind==Network.FREIGHT: check(lot.kind!=Plan.HOME or lot.core,"Freight constraints")
		for q in net.adjacency[p]:
			check(net.adjacency[q].has(p),"Bidirectional")
			check(net.toward.has(p)==net.toward.has(q) and net.external.has(p)==net.external.has(q),"Component state")
		var path := net.path_to_source(p)
		if net.toward.has(p):
			check(not net.external.has(p) and path.front()==p and net.sources.has(path.back()),"Supply traced to in-window source")
			for i in path.size()-1: check(net.adjacency[path[i]].has(path[i+1]),"Real trace links")
		else: check(path.is_empty(),"No fictitious supply")
	for edge in net.edges:
		var delta := (edge.a-edge.b).abs()
		check(edge.points[0]==net.position(edge.a) and edge.points[-1]==net.position(edge.b),"Endpoint geometry")
		if delta.y==0:
			check(delta.x+delta.z==1,"Horizontal adjacency")
		else:
			check(delta.x+delta.z==0 and edge.points.size()==4,"Riser path")
			var a := edge.points[1]
			var b := edge.points[2]
			var i := edge.a.x+int(a.x>edge.points[0].x)
			var k := edge.a.z+int(a.z>edge.points[0].z)
			var away := Vector2(a.x-i*Volume.BAY,a.z-k*Volume.BAY).abs()
			check(a.x==b.x and a.z==b.z and net.plan.volume.has_riser(i,k),"At a service core")
			if net.kind in [Network.ROAD,Network.FREIGHT] and net.plan.volume.cores.has(Vector2i(i,k)):
				# Stairs stand on the deck: outside the barrel, off the ramp
				# exit on the diagonal and off both streets.
				beside += 1
				check(away.length()>Volume.Core.RADIUS+Volume.Core.THICKNESS+10.,"Stairs inside a ramp barrel")
				check(absf(away.x-away.y)*sqrt(.5)>30.,"Stairs on the ramp exit")
				check(maxf(away.x,away.y)<Volume.BAY*.5-12.,"Stairs in the street")
			else: check(maxf(away.x,away.y)<32.,"Shaft clearance")
	for source in net.sources:
		var lot := net.plan.parcels[source]
		if net.kind in [Network.ROAD,Network.FREIGHT]: check(lot.kind==Plan.HUB,"Terminal")
		if net.kind==Network.WATER: check(lot.moisture>=25.,"Wet source")
		if net.kind==Network.POWER: check(lot.kind==Plan.INDUSTRY,"Power source")


func border(net: Network, side: Vector3i) -> Dictionary:
	var ids := {}
	for edge in net.ports:
		if edge.b-edge.a!=side: continue
		var a := net.global_key(edge.a)
		var b := net.global_key(edge.b)
		var tip := edge.points[-1]
		var x := Ring.along(net.plan.volume.x-Volume.HALF+roundi(tip.x))
		var z := net.plan.volume.z-Volume.HALF+roundi(tip.z)
		var forward := side==Vector3i.RIGHT or side==Vector3i.BACK
		ids[a if forward else b] = [b if forward else a,x,tip.y,z]
	return ids


func paired(a: Plan, b: Plan, side: Vector3i) -> bool:
	var full := true
	for service in 4:
		var left := border(Network.new(a,service),side)
		var right := border(Network.new(b,service),-side)
		check(left==right,"Cross-window ports "+str(service)+" "+str(side))
		full = full and not left.is_empty()
	return full


func _initialize() -> void:
	var world := Ring.new(61223)
	var plan := Plan.new(Volume.new(world,96000,-106496))
	for service in 4:
		var start := Time.get_ticks_msec()
		var net := Network.new(plan,service)
		print("Layer ",service," nodes ",net.adjacency.size()," links ",net.edges.size()," vertical ",net.vertical," ports ",net.ports.size()," sources ",net.sources.size()," reachable ",net.toward.size()," external ",net.external.size()," ms ",Time.get_ticks_msec()-start)
		validate(net)
		check(net.vertical>0 and net.sources.size()>0 and net.ports.size()>0,"Missing layers")
	check(paired(plan,Plan.new(Volume.new(world,96000+Volume.SPAN,-106496)),Vector3i.RIGHT),"Populated east border")
	# A macro setback may leave an entire edge without freight. Check
	# every pair for symmetry, including that edge and a busy crossing.
	var south := false
	for x in [96000,2361344,2357248]:
		var z := -106496 if x==96000 else -129024
		var source := plan if x==96000 else Plan.new(Volume.new(world,x,z))
		south = paired(source,Plan.new(Volume.new(world,x,z+Volume.SPAN)),Vector3i.BACK) or south
	check(south,"Populated south border")
	var tested_seam := false
	for z in range(-1200000,1200000,32000):
		if world.sample_at(0,z)[3]<85.: continue
		# Test every crossed border until all four networks reach the seam.
		tested_seam = paired(Plan.new(Volume.new(world,-Volume.HALF,z)),Plan.new(Volume.new(world,Volume.HALF,z)),Vector3i.RIGHT)
		if tested_seam: break
	check(tested_seam,"Uninterrupted network across X zero")
	var tested_wall := false
	for z in range(-1100000,1100000,16000):
		if world.sample_at(Ring.X_LIMIT,z)[3]<70.: continue
		var east := Plan.new(Volume.new(world,Ring.X_LIMIT-Volume.HALF,z))
		var west := Plan.new(Volume.new(world,-Ring.X_LIMIT+Volume.HALF,z))
		var middle := Plan.new(Volume.new(world,Ring.X_LIMIT,z))
		if middle.parcels.is_empty(): continue
		check(east.volume.wall_x==Volume.SPAN and west.volume.wall_x==0,"Single boundary")
		for service in 4:
			check(border(Network.new(east,service),Vector3i.RIGHT).is_empty(),"East barrier")
			check(border(Network.new(west,service),Vector3i.LEFT).is_empty(),"West barrier")
			var combined := Network.new(middle,service)
			for link in combined.edges:
				check(not middle.volume.crosses_wall(link.a.x,link.b.x),"Interior wall crossing")
		tested_wall = true
		print("Wall sample Z ",z)
		break
	check(tested_wall,"Wall beside generated decks")
	var sea := Plan.new(Volume.new(world,1760000,-2045952))
	for service in 4:
		var empty := Network.new(sea,service)
		check(empty.adjacency.is_empty() and empty.ports.is_empty(),"Ocean")
	# A city where ramp barrels share corners with service risers.
	var ramps := Plan.new(Volume.new(Ring.new(7),10913792,-468992))
	for service in 4: validate(Network.new(ramps,service))
	check(beside>0,"A riser beside a ramp barrel")
	print("Infrastructure failures: ",failures)
	quit(failures)
