extends SceneTree
## Perimeter roads, viaducts and open edge blocks: placement, agreement
## between windows, and a walking body on the real collision.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const View := preload("res://scripts/world/view/edge_road_view.gd")
const Form := View.Terrace
const V := Arrival.Volume
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<6: push_error(label)
	failures += 1


func _initialize() -> void:
	run.call_deferred()


func signature(volume: V,s,offset := Vector3.ZERO) -> Vector3i:
	return Vector3i(((s.a+s.b)*.5-offset).round())


func run() -> void:
	var data := Arrival.generate(61223,2361344,-129024)
	var h: Arrival.History = data.history
	var city := h.city
	var v := city.plan.volume
	var roads := city.edge_roads
	var inside := Rect2(0,0,V.SPAN,V.SPAN).grow(-300.)
	var length := 0.
	var bridged := 0
	for key in roads.pieces:
		for s in roads.pieces[key]:
			length += s.a.distance_to(s.b)
			var middle: Vector3 = (s.a+s.b)*.5
			if not inside.has_point(Vector2(middle.x,middle.z)): continue
			check(roads._covered(Vector2(middle.x,middle.z),key.y),"Road over open air")
			for post in v.posts.values():
				if post.stops[-1]<=key.y or post.box.end.y<=key.y: continue
				var at: Vector3 = post.box.get_center()
				var near := Geometry2D.get_closest_point_to_segment(Vector2(at.x,at.z),Vector2(s.a.x,s.a.z),Vector2(s.b.x,s.b.z))
				check(near.distance_to(Vector2(at.x,at.z))>post.box.size.x*.5+s.half-1.,"Column in the carriageway")
	for site in city.sites:
		var b: AABB = site.bounds
		check(not roads.crosses(site.key,Rect2(b.position.x,b.position.z,b.size.x,b.size.z)),"Building in the carriageway")
	print("Perimeter roads ",int(length)," m, runs ",roads.runs.size()," spurs ",roads.spurs.size())
	check(length>7000. and roads.spurs.size()>10,"Perimeter road joined to the streets")
	# The same road from a window two bays away.
	var other := Arrival.new(61223,2361344+512,-129024+256)
	var ov := other.history.city.plan.volume
	var shift := Vector3(v.x-ov.x,0,v.z-ov.z)
	var known := {}
	for key in roads.pieces:
		for s in roads.pieces[key]:
			if s.out!=Vector3.ZERO: known[signature(v,s)] = true
	var same := 0
	for key in other.history.city.edge_roads.pieces:
		for s in other.history.city.edge_roads.pieces[key]:
			if s.out==Vector3.ZERO: continue
			var p := signature(ov,s,shift)
			if not inside.grow(-600.).has_point(Vector2(p.x,p.z)): continue
			check(known.has(p),"Perimeter road moves with the window")
			same += 1
	check(same>100,"Compared perimeter roads")
	await walk_block(data)
	await viaducts()
	print("Edge road failures: ",failures)
	quit(int(failures>0))


func scene(data: Dictionary,key: Vector3i) -> Bay:
	var bay := Bay.new()
	var ground := Bay.Deck.Ground.new()
	ground.update_patch(data.terrain,Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.))
	bay.build_patch(data.history,ground,null,true,key.y)
	ground.free()
	root.add_child(bay)
	return bay


# Walk a capsule through a list of points and return where it ends.
func walk(points: Array) -> bool:
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = CapsuleShape3D.new()
	shape.shape.radius = .4
	shape.shape.height = 1.8
	shape.position.y = .9
	body.add_child(shape)
	body.floor_max_angle = deg_to_rad(46.)
	body.floor_snap_length = .5
	root.add_child(body)
	body.position = points[0]+Vector3.UP*.3
	await physics_frame
	var good := true
	for i in range(1,points.size()):
		var target: Vector3 = points[i]
		var steps := 0
		while Vector2(body.position.x-target.x,body.position.z-target.z).length()>.7 and steps<1500:
			var d := target-body.position
			d.y = 0.
			body.velocity = d.normalized()*24.+Vector3.DOWN*(1. if body.is_on_floor() else 20.)
			body.move_and_slide()
			steps += 1
			if steps%60==0: await physics_frame
		if steps>=1500 or absf(body.position.y-target.y)>1.6:
			print("Stopped at ",body.position," heading to ",target)
			good = false
			break
	body.queue_free()
	return good


func walk_block(data: Dictionary) -> void:
	var h: Arrival.History = data.history
	var seen := {}
	var crossed := 0
	for key in h.city.plan.parcels:
		if h.fallen.has(key): continue
		for hole in Form.new(h.city,key,h).openings:
			if seen.has(hole.style): continue
			hole.build()
			var web := Vector2i.ZERO
			for part in hole.parts:
				if part.ink!=hole.STEEL or not part.coarse or hole.wreck.z>0.: continue
				var axis: Vector3 = part.t.basis.z
				if absf(axis.y)<.001: continue
				check(is_equal_approx(absf(axis.y),hole.LOW-hole.TOP),"Web runs between both deck chords")
				if absf(axis.dot(hole.along))>1.: web[int(axis.y>0.)] += 1
			if hole.wreck.z<=0.: check(web.x>=2 and absi(web.x-web.y)<=hole.profile.size(),"Continuous alternating Warren web")
			var bay := scene(data,key)
			await physics_frame
			await physics_frame
			var inner: float = hole.back-hole.LIP
			var w := inner-1.7
			var gate: float = hole.stand.x+hole.LIP+2.
			var drop: float = minf(hole.WALK/tan(deg_to_rad(33.)),hole.stand.y-gate-10.)
			var fall := drop*tan(deg_to_rad(33.))
			var ok := await walk([hole.at(gate+1.6,inner+3.),hole.at(gate+1.6,w,.1),hole.at(gate+3.2+drop*.5,w,.1+fall*.5),hole.at(gate+3.2+drop+2.,w,.1+fall),hole.at(gate+3.2+drop+2.,w-3.,.1+fall),hole.at(hole.stand.x+4.,w-3.,.1+fall)])
			check(ok,"Inspection walk of %s"%hole.STYLES[hole.style])
			if hole.road:
				var lane: float = (hole.LANE.x+hole.LANE.y)*.5
				ok = await walk([hole.at(2.,lane),hole.at(hole.width-2.,lane)])
				check(ok,"Road bridge over %s"%hole.STYLES[hole.style])
				crossed += 1
			seen[hole.style] = true
			bay.free()
	print("Walked open blocks ",seen.keys()," bridges ",crossed)
	check(seen.size()>=3 and crossed>0,"Walkable open blocks")


func viaducts() -> void:
	var data := Arrival.generate(61223,2366656,-134656)
	var h: Arrival.History = data.history
	var city := h.city
	var v := city.plan.volume
	check(city.viaducts.list.size()==1,"One viaduct in the reference window")
	if city.viaducts.list.is_empty(): return
	var road := city.viaducts.list[0]
	var nv := Arrival.new(61223,2366656-1024,-134656+1024).history.city
	var next := nv.viaducts
	var shift := Vector2(v.x-nv.plan.volume.x,v.z-nv.plan.volume.z)
	check(shift!=Vector2.ZERO,"Different windows")
	check(next.list.any(func(r): return r.id==road.id and (r.a-shift).distance_to(road.a)<.1 and (r.b-shift).distance_to(road.b)<.1 and r.piers.size()==road.piers.size() and absf(r.piers[0]-road.piers[0])<.01),"Viaduct moves with the window")
	for key in road.ends: check(city.plan.parcels.has(key) or v.is_partial(key),"Landing on a deck")
	for site in city.sites:
		var b: AABB = site.bounds
		for i in 40:
			var p := road.at(road.length*i/39.)
			if Rect2(b.position.x,b.position.z,b.size.x,b.size.z).grow(road_half()).has_point(Vector2(p.x,p.z)):
				check(b.end.y<road.level-6. or b.position.y>road.level+30.,"Building in the way of a viaduct")
		for s in road.piers:
			for side: float in [-1.,1.]:
				var p := road.at(s,side*city.Viaducts.LEG)
				if site.key.y<road.level: check(not Rect2(b.position.x,b.position.z,b.size.x,b.size.z).grow(3.).has_point(Vector2(p.x,p.z)),"Building round a pier")
	var bays := {}
	for i in 60:
		var p := road.at(lerpf(-20.,road.length+20.,i/59.))
		bays[Vector3i(floori(p.x/256.),road.level,floori(p.z/256.))] = true
	var scenes := []
	for key in bays: scenes.append(scene(data,key))
	await physics_frame
	await physics_frame
	var stops := []
	for i in 23:
		var s := lerpf(-20.,road.length+20.,i/22.)
		if road.lost(s) or road.lost(s+16.): break
		stops.append(road.at(s,3.)+Vector3.UP*.1)
	check(stops.size()>8,"Standing part of the viaduct")
	check(await walk(stops),"Walk the viaduct")
	print("Viaduct ",int(road.length)," m, walked ",stops.size()," stages")
	for bay in scenes: bay.free()


func road_half() -> float: return 9.
