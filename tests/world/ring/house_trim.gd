extends SceneTree
## Fittings of the small buildings: they fit every size that streets hand out,
## stay below bridges and off the neighbours, and outlive a change of storey.
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Street := Bay.StreetView
const Trim := Street.Trim
const Plan := Street.Plan
const Arrival := preload("res://scripts/world/ring/arrival.gd")
var failures := 0
var parts := 0


func check(ok: bool, note: String) -> void:
	if ok: return
	failures += 1
	if failures<20: printerr(note)


func _initialize() -> void:
	run.call_deferred()


func bay_node(present: bool) -> Bay:
	var bay := Bay.new()
	bay.present = present
	bay.add_child(bay.solids)
	return bay


# Boxes of the fittings, in the frame of the building at the origin.
func measure(bay: Bay, label: String) -> AABB:
	check(bay.fittings!=null,"No fittings on "+label)
	# Read before the upload, which keeps nothing without a window.
	while bay.fittings._next<bay.fittings._jobs.size(): bay.fittings._step()
	var all := AABB()
	for batch in [bay.fittings._broad]+bay.fittings._thin.values():
		parts += batch.places.size()
		for t: Transform3D in batch.places:
			check(t.is_finite() and absf(t.basis.determinant())>1e-8,"Empty part on "+label)
			all = all.merge(t*AABB(-Vector3.ONE*.5,Vector3.ONE))
	bay.fittings.finish()
	return all


func streets(present: bool) -> void:
	for style in [Plan.SHOP,Plan.FLATS,Plan.SHED,Plan.ARCADE,Plan.GARAGE,Plan.DEPOT]:
		for variant in 5:
			for size: Vector3 in [Vector3(5.8,3.8,7),Vector3(7.2,5.1,9),Vector3(12,15.2,16),Vector3(22,11.4,21)]:
				var label := "style %d%s, %s"%[style,String.chr(65+variant),size]
				var bay := bay_node(present)
				Street.building(bay,Vector3.ZERO,Basis.IDENTITY,size,style,floori(size.y/3.8+.001),variant)
				var box := measure(bay,label)
				for part in Street.roof_bodies(size,style,variant):
					var top := (Transform3D(part.basis,part.center)*AABB(-part.size*.5,part.size)).end.y
					check(top<=size.y+Trim.CLEARANCE,"Roof too high on %s: %.2f"%[label,top-size.y])
				check(box.position.y>=-.2,"Below the ground on "+label)
				check(box.end.x<=size.x*.5+.5 and box.position.x>=-size.x*.5-.5,"In the neighbour's wall on %s: %.2f"%[label,box.size.x-size.x])
				check(box.end.z<=size.z*.5+2.3 and box.position.z>=-size.z*.5-1.3,"In the street on %s: %s"%[label,box])
				bay.free()


func houses() -> void:
	for style in 4:
		for tower in [false,true]:
			for size: Vector3 in [Vector3(14,6,12),Vector3(24,14,21),Vector3(18,25,16)]:
				var bay := bay_node(true)
				var house := Bay.Volume.Routes.House.new()
				house.style = style
				house.tower = tower
				house.size = size
				house.basis = Basis.IDENTITY
				bay.roadside_house(house,0.)
				measure(bay,"house %d %s"%[style,size])
				bay.free()


# Opening another building rebuilds the storey, not what hangs on the streets.
func swap() -> void:
	var history: Arrival.History = Arrival.generate(61223,2361344,-129024).history
	var bay := bay_node(true)
	root.add_child(bay)
	for key: Vector3i in history.city.plan.parcels:
		if history.fallen.has(key): continue
		var net := Bay.Routes.new(Bay.Space.new(history,key))
		if net.deck.plots.is_empty(): continue
		bay._replace_layer(history,key,Bay.Detail.NEAR,net)
		var layer = bay.layers[key.y]
		if not layer.fittings: continue
		var frames := 0
		while not layer.fittings._jobs.is_empty() and frames<2000:
			await process_frame
			frames += 1
		var hung: Node = layer.fittings
		var count := hung.get_child_count()
		check(frames>0 and frames<2000 and count>1,"Fittings go up over several frames")
		bay._replace_layer(history,key,Bay.Detail.NEAR,net,{0:0},true)
		check(bay.layers[key.y].fittings==hung and hung.get_child_count()==count and hung._jobs.is_empty(),"Fittings survive the change")
		check(hung.get_parent()==bay.layers[key.y],"Fittings belong to the new storey")
		bay._replace_layer(history,key,Bay.Detail.MID,net)
		check(bay.layers[key.y].fittings==null,"Nothing hangs in the middle distance")
		await process_frame
		check(not is_instance_valid(hung),"Fittings leave with their storey")
		print("Fittings of ",key," went up in ",frames," frames")
		break
	bay.free()


func run() -> void:
	streets(true)
	streets(false)
	houses()
	await swap()
	print("House trim: ",parts," parts, failures ",failures)
	quit(int(failures>0))
