extends SceneTree
## The small houses of an old quarter from near to far. Their walls stand at every
## distance, what hangs on them goes with it, and no tier shows a house that
## another one lacks. Close storeys take the place of the skyline one by one.
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Quarter := preload("res://scripts/world/ring/skyline_quarter.gd")
const Quarters := preload("res://scripts/world/view/skyline_quarters.gd")
const Bay := Stage.Bay
const Grid := Stage.Grid
const Grown := Bay.Space.City.Grown
var failures := 0


class Tile:
	var visible := true
	var detail := Bay.Detail.NEAR
	var layers := {}
	const Detail := Bay.Detail


class Layer:
	var detail: Bay.Detail

	func _init(tier: Bay.Detail) -> void: detail = tier


# Keeps the boxes that a bay would upload.
class Recorder extends "res://scripts/viewer/structure/walkthrough_mesh.gd":
	var places: Array[Transform3D] = []
	var kinds := PackedColorArray()

	func _batch(transforms: Array[Transform3D], inks: PackedColorArray, luminous: bool, vessel: CylinderMesh = null) -> MultiMeshInstance3D:
		if not luminous and not vessel:
			places.append_array(transforms)
			kinds.append_array(surfaces)
			surfaces.clear()
		transforms.clear()
		inks.clear()
		return null


func check(ok: bool, note: String) -> void:
	if ok: return
	failures += 1
	if failures<12: printerr(note)


func _initialize() -> void:
	var usual := Grown.enabled()
	Grown.enable(true)
	var history: Grid.Arrival.History = Grid.Arrival.generate(61223,2359296,-131072).history
	for key: Vector3i in [Vector3i(5,1136,7),Vector3i(4,1136,6)]: houses(history,key)
	masks()
	Grown.enable(usual)
	print("Quarter tier failures: ",failures)
	quit(failures)


func houses(history: Grid.Arrival.History, key: Vector3i) -> void:
	var net := Bay.Routes.new(Bay.Space.new(history,key))
	var plan := Bay.StreetPlan.new(net,true)
	check(plan.homes.size()>60,"Houses at %s"%key)
	for tier: Bay.Detail in [Bay.Detail.MID,Bay.Detail.NEAR]:
		var bay := Recorder.new()
		bay.detail = tier
		bay.present = true
		bay.layout = net
		bay._streets(history,key,net,plan._center)
		bay._batch(bay.geometry,bay.colors,false)
		var lasting := {}
		var passing := 0
		for i in bay.places.size():
			if int(bay.kinds[i].r)&Bay.LOCAL_DETAIL: passing += 1
			else: lasting[Vector2i((Vector2(bay.places[i].origin.x,bay.places[i].origin.z)*10.).round())] = true
		check(passing>plan.homes.size(),"Trimmings end before the skyline begins")
		for home in plan.homes:
			var c: Vector3 = home.frame.origin
			var found := false
			for x in [0,-1,1]: for z in [0,-1,1]: found = found or lasting.has(Vector2i((Vector2(c.x,c.z)*10.).round())+Vector2i(x,z))
			check(found,"Walls of the house at %s for tier %d"%[c,tier])
		bay.solids.free()
		bay.free()
	var far := Quarter.new()
	far.build(history,Vector3i(key.x-key.x%4,key.y,key.z-key.z%4),true)
	var all := 0
	for x in 4:
		for z in 4:
			var at := Vector3i(key.x-key.x%4+x,key.y,key.z-key.z%4+z)
			if history.decks.has(at) and not history.fallen.has(at) and not history.city.grown.around(at).is_empty():
				all += Bay.StreetPlan.new(Bay.Routes.new(Bay.Space.new(history,at)),true).homes.size()
	check(far.houses==all,"%d houses in the skyline, %d on the plan"%[far.houses,all])
	var stopped := Quarter.new()
	stopped.cancelled = true
	stopped.build(history,Vector3i(key.x-key.x%4,key.y,key.z-key.z%4),true)
	check(stopped.vertices.is_empty(),"Nobody waits for a block that is not wanted")


func masks() -> void:
	var quarters := Quarters.new()
	for y: int in [592,1136]:
		var block := Quarters.Block.new()
		block.node = MeshInstance3D.new()
		quarters.add_child(block.node)
		quarters.blocks[[Vector2i(1,0),Vector3i(4,y,8)]] = block
	var low: Quarters.Block = quarters.blocks[[Vector2i(1,0),Vector3i(4,592,8)]]
	var high: Quarters.Block = quarters.blocks[[Vector2i(1,0),Vector3i(4,1136,8)]]
	var tile := Tile.new()
	tile.layers = {592:Layer.new(Bay.Detail.FAR),1136:Layer.new(Bay.Detail.MID)}
	quarters.sync({Vector2i(16+5,10):tile})
	check(low.near==0 and high.near==1<<9,"Only the storey that is drawn: %d %d"%[low.near,high.near])
	tile.layers[592].detail = Bay.Detail.NEAR
	tile.layers[1136].detail = Bay.Detail.FAR
	quarters.sync({Vector2i(16+5,10):tile})
	check(low.near==1<<9 and high.near==0,"The other storey after a climb")
	quarters.sync({})
	check(low.near==0 and high.near==0,"All of them once the stream has left")
	quarters.free()
