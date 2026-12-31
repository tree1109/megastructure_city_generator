extends SceneTree
const Route := preload("res://scripts/world/ring/foot_route.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr(message)


func box(size: Vector3, at: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var piece := CollisionShape3D.new()
	piece.shape = BoxShape3D.new()
	piece.shape.size = size
	body.add_child(piece)
	body.position = at
	root.add_child(body)
	return body


func run() -> void:
	# An opening between the two bays and a narrow, offset connecting strip.
	box(Vector3(18,1,32),Vector3(-11,-.5,0))
	box(Vector3(18,1,32),Vector3(11,-.5,0))
	var bridge := box(Vector3(4,1,6),Vector3(0,-.5,10))
	var wall := box(Vector3(1,4,6),Vector3(8,2,1))
	await physics_frame
	await physics_frame
	var route := Route.new(root.world_3d.direct_space_state)
	var a := Vector3(-14,0,0)
	var b := Vector3(14,0,0)
	check(not route.walkable(a,b),"No shortcut across a hole")
	check(not route.walkable(Vector3(4,0,0),b),"Blocked at head and body height")
	var path := route.find(a,b)
	check(path.size()>=3 and path[0]==a and path[-1]==b and Route.metres(path)>28.,"Reach the other side around the opening")
	for i in range(1,path.size()):
		check(route.walkable(path[i-1],path[i]),"Every simplified leg supported")
	bridge.queue_free()
	wall.queue_free()
	await process_frame
	await physics_frame
	await physics_frame
	check(route.find(a,b).is_empty(),"Disconnected decks have no walk")
	check(route.find(a,a+Vector3.UP*20.).is_empty(),"No switch to a different deck")
	check(route.find(a,a+Vector3.RIGHT*6.).size()==2,"Open pavement keeps the straight walk")
	box(Vector3(.1,3,6),Vector3(-9,1.5,0))
	await physics_frame
	await physics_frame
	var near := Vector3(-4,0,0)
	check(not route.walkable(a,near),"A rail between grid nodes blocks the direct walk")
	path = route.find(a,near)
	check(path.size()>=3 and path[-1]==near,"Replan past a thin rail between clear samples")
	for i in range(1,path.size()):
		check(route.walkable(path[i-1],path[i]),"Detour clears the rail")
	print("Deck foot route failures: ",failures)
	quit(failures)
