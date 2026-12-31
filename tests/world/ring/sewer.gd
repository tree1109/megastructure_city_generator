extends SceneTree
## Sewer trunks: mains clear of the spiral, and a body walking from the
## ground through every open door on the real collision.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Sewer := preload("res://scripts/world/ring/sewer_plan.gd")
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const V := Arrival.Volume
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const LINE := 4.75 # Middle of the stair.
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<8: push_error(label)
	failures += 1


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var data := Arrival.generate(61223,2204908,-262744)
	var other := Arrival.generate(61223,2361344,-129024)
	for h: Arrival.History in [data.history,other.history]: survey(h)
	await climb(data,true,true)
	await climb(data,false,true)
	await climb(other,true,false)
	print("Sewer failures: ",failures)
	quit(int(failures>0))


func survey(h: Arrival.History) -> void:
	var city := h.city
	var v := city.plan.volume
	var plan := city.sewer
	check(plan.trunks.size()==v.cores.size(),"One trunk in every core")
	var drained := 0
	for key in plan.flow:
		var at := key
		var steps := 0
		while plan.flow[at]!=Vector3i.ZERO and steps<=Sewer.FARTHEST:
			at += plan.flow[at]
			steps += 1
		check(plan.flow[at]==Vector3i.ZERO and v.bearing_at(at)!=null,"Main ends at a core %s"%key)
		drained += 1
		if plan.leaking(key,h.fallen): check(not h.fallen.has(key),"Leak from a lost slab")
	var hung := 0
	for key in plan.flow:
		if h.fallen.has(key): continue
		for hole in Terrace.new(city,key,h).openings:
			for path in plan.exposed(key,hole):
				hung += 1
				for p in path: check(hole.contains(p,.5),"Main hangs inside the open block %s"%key)
	check(hung>0,"Mains show in open blocks")
	print("Mains across open blocks ",hung)
	var feeds := 0
	var seats := 0
	for cell in plan.trunks:
		var trunk := plan.trunks[cell]
		var live: Array[Vector3i] = []
		if trunk.ramp: live = trunk.ramp.active(city,h.fallen)
		for i in range(1,trunk.rise.size()):
			var slope := (trunk.rise[i]-trunk.rise[i-1])/(2.*Sewer.EYE*sin(PI/Sewer.STEPS))
			check(slope>=0. and slope<tan(deg_to_rad(40.)),"Stair too steep")
		seats += trunk.post.seats.size()
		for feed in trunk.feeds(h.fallen):
			feeds += 1
			check(feed.cut==h.fallen.has(feed.key),"Main and slab share their fate")
			check(feed.path[0].y>feed.key.y-V.UNDERSIDE and feed.path[0].y<feed.key.y-Sewer.PIPE,"Main inside the box deck")
			if not trunk.ramp: continue
			for i in range(1,feed.path.size()):
				for p in trunk.ramp.path:
					var near := Geometry3D.get_closest_point_to_segment(p,feed.path[i-1],feed.path[i])
					var level := Vector2(near.x-p.x,near.z-p.z).length()
					if level<Sewer.Ramp.HALF: check(p.y-near.y>4. or near.y-p.y>6.,"Main across the spiral %s"%feed.key)
			if live.is_empty(): continue
			for beam in trunk.ramp.supports(live):
				var box := AABB(-Vector3.ONE*.5,Vector3.ONE)
				var inverse := beam.affine_inverse()
				for i in range(1,feed.path.size()):
					check(not box.intersects_segment(inverse*feed.path[i-1],inverse*feed.path[i]) is Vector3,"Main through a bearing %s"%feed.key)
	print("Drained bays ",drained," of ",city.plan.parcels.size()," mains at cores ",feeds," of ",seats)
	check(drained>city.plan.parcels.size()*.7 and feeds>=seats*.9,"Most storeys are drained")


# From one door to the next along the stair.
func flight(trunk: Sewer.Trunk,from: int,to: int) -> PackedVector3Array:
	var line := PackedVector3Array()
	var step := 1 if to>=from else -1
	for n in range(from,to+step,step): line.append(trunk.tread(n,LINE))
	return line


func climb(data: Dictionary,present: bool,road: bool) -> void:
	var h: Arrival.History = data.history
	var city := h.city
	var fallen: Dictionary = h.fallen if present else {}
	var picked := {}
	for cell in city.sewer.trunks:
		if cell.x<1 or cell.y<1 or cell.x>14 or cell.y>14: continue
		var trunk := city.sewer.trunks[cell]
		var kind := trunk.ramp!=null
		if kind==road and picked.is_empty(): picked[kind] = cell
	check(not picked.is_empty(),"A core %s a spiral road"%("with" if road else "without"))
	for kind: bool in picked:
		var cell: Vector2i = picked[kind]
		var trunk := city.sewer.trunks[cell]
		var live: Array[Vector3i] = []
		if trunk.ramp: live = trunk.ramp.active(city,fallen)
		var gates := trunk.gates(Supports.CoreAccess.new(trunk.post,fallen,trunk.ramp,live))
		check(gates.size()>=2,"Two doors to walk between")
		var bays: Array[Node] = []
		for d: Vector2i in V.CORNERS:
			var at := cell-d
			var bay := Bay.new()
			var ground := Bay.Deck.Ground.new()
			ground.update_patch(data.terrain,Rect2(Vector2(at)*256.,Vector2.ONE*256.))
			bay.build_patch(h,ground,null,present,0)
			ground.free()
			root.add_child(bay)
			bays.append(bay)
		await physics_frame
		await physics_frame
		var done := 0
		for i in range(1,gates.size()):
			var a := gates[i-1]
			var b := gates[i]
			var first: int = trunk.marks[roundi(a.y-Sewer.Ramp.LIFT)] if a.level else 0
			var last: int = trunk.marks[roundi(b.y-Sewer.Ramp.LIFT)]
			var route := PackedVector3Array()
			for j in range(a.path.size()-1,-1,-1): route.append(a.path[j])
			route.append_array(flight(trunk,first,last))
			route.append_array(b.path)
			# A quarter turn along the gallery.
			for turn in 7: route.append(trunk.center*Vector3(1,0,1)+Vector3.UP*b.y+Sewer.OUT.rotated(Vector3.UP,turn*PI/12.)*32.)
			var ok := await walk(route)
			check(ok,"Stair from %d to %d at %s"%[a.level,b.level,cell])
			route.reverse()
			ok = await walk(route)
			check(ok,"Stair back from %d to %d at %s"%[b.level,a.level,cell])
			done += int(ok)
		print("Core ",cell," road ",kind," present ",present," doors ",gates.map(func(g): return g.title)," flights walked ",done)
		for bay in bays: bay.free()


func walk(points: PackedVector3Array) -> bool:
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = .42
	shape.shape.height = 2.35
	shape.position.y = 1.175
	body.add_child(shape)
	body.floor_snap_length = .42
	root.add_child(body)
	body.position = points[0]+UP_START
	await physics_frame
	var ok := true
	var count := 0
	for target in points:
		var budget := 40+ceili(body.position.distance_to(target)/.3)
		while Vector2(body.position.x-target.x,body.position.z-target.z).length()>.3 and budget>0:
			var d := (target-body.position)*Vector3(1,0,1)
			body.velocity = d.limit_length(.35)*Engine.physics_ticks_per_second-Vector3.UP*3.
			body.move_and_slide()
			body.apply_floor_snap()
			budget -= 1
			count += 1
			if count%400==0: await physics_frame
		if budget<=0 or absf(body.position.y-target.y)>1.2:
			print("Stopped at ",body.position," heading to ",target)
			ok = false
			break
	body.queue_free()
	return ok

const UP_START := Vector3(0,.12,0)
