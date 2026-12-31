extends SceneTree
## Industrial sites keep an enterable hall and a separate yard at every LOD.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const City := Arrival.Space.City
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Works := preload("res://scripts/world/ring/works_exterior.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	if failures<=5: push_error(label)


func _initialize() -> void:
	var history: Arrival.History = Arrival.generate(61223,2308096,-706560).history
	var styles := {}
	for site in history.city.sites:
		if site.kind!=City.WORKS: continue
		styles[site.variant] = true
		var hall := site.parts[0]
		check(maxf(hall.size.x,hall.size.z)>=66. and site.main_count>=3,"Wide hall and process yard")
		for i in range(1,site.main_count):
			var tank := site.parts[i]
			check(tank.size.x==tank.size.z and tank.position.y==site.key.y,"Circular grounded vessel")
			check(site.bounds.encloses(tank) and not hall.intersects(tank),"Yard outside hall, inside plot")
			for j in range(1,i): check(not tank.intersects(site.parts[j]),"Separate vessels")
	check(styles.size()==5,"All five works variants")
	# A09 is now a workshop-majority district. Also exercise a full works
	# cluster, retaining the multi-vessel LOD and collision checks.
	var mixed := Vector3i(0,1536,8)
	check(history.city.plan.parcels[mixed].primary==City.WORKSHOP,"A09 repair district")
	_check_yard(history,mixed,2)
	var dense: Arrival.History = Arrival.generate(114514,-104448,59392).history
	_check_yard(dense,Vector3i(4,592,6),5)
	print("Variants ",styles.size()," industrial hall failures: ",failures)
	quit(failures)


func _check_yard(history: Arrival.History, key: Vector3i, minimum: int) -> void:
	var deck := Arrival.Space.new(history,key)
	var expected := {}
	for plot in deck.plots:
		var site := plot.site
		if site.kind!=City.WORKS: continue
		var box := site.parts[0]
		var rect := Rect2(box.position.x,box.position.z,box.size.x,box.size.z)
		check(not plot.floors.is_empty(),"Hall can be entered")
		for floor in plot.floors: check(rect.encloses(floor.outline),"No rooms in tanks")
		for i in range(1,site.main_count):
			var vessel := Works.vessel(site,i)
			expected[vessel.frame.origin] = vessel.size
	check(expected.size()>=minimum,"Tank group "+str(key))
	var routes := Arrival.Routes.new(deck)
	var bay := Bay.new()
	bay.add_child(bay.solids)
	for tier in [Bay.Detail.NEAR,Bay.Detail.MID,Bay.Detail.FAR]:
		bay._replace_layer(history,key,tier,routes if tier!=Bay.Detail.FAR else null,{0:0})
		var layer: Bay = bay.layers[key.y]
		var cylinders := 0
		for collider in layer.solids.get_children():
			if not collider is CollisionShape3D or not collider.shape is CylinderShape3D: continue
			if not expected.has(collider.position): continue
			var size: Vector3 = expected[collider.position]
			check(size.x==collider.shape.radius*2. and size.y==collider.shape.height,"Cylinder matches plan")
			cylinders += 1
		check(cylinders==(expected.size() if tier==Bay.Detail.NEAR else 0),"Vessel collision tier")
		var visible := 0
		for child in layer.get_children():
			if child is MultiMeshInstance3D and child.multimesh.mesh is CylinderMesh:
				visible += child.multimesh.instance_count
		check(visible>=expected.size(),"Cylinder batch survives LOD change")
	bay.free()
	print(key," vessels ",expected.size())

