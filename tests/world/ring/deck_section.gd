extends SceneTree
## The inside of the box decks: rooms stay in the slab, clear of tunnels and
## columns, their shell has no gaps, and a traveller can use them.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Section := preload("res://scripts/world/ring/deck_section.gd")
const Form := Section.Terrace
const V := Arrival.Volume
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<12: push_error(label)
	failures += 1


func _initialize() -> void: run.call_deferred()


func run() -> void:
	var data := Arrival.generate(61223,2359296,-131072)
	var h: Arrival.History = data.history
	var city := h.city
	var count := {}
	var torn := Vector3i.ZERO
	var way := Vector3i.ZERO
	for key: Vector3i in city.plan.parcels:
		if h.fallen.has(key): continue
		var form := Form.new(city,key,h)
		for hole in form.openings: hole.build()
		var section := Section.new(city,key,form)
		if section.runs.is_empty(): continue
		count.decks = count.get("decks",0)+1
		_shell(city,key,form,section,count)
		check(not Section.bands(city,key,form).is_empty() or section.rooms.is_empty(),"Distant deck looks solid")
		if section.runs.any(func(r): return r.torn) and not section.rooms.is_empty(): torn = key
		if way==Vector3i.ZERO and form.openings and form.openings[0].landing!=Vector3.ZERO and not _tour(form,section).is_empty(): way = key
		if count.decks%40==0:
			var again := Section.new(city,key,Form.new(city,key,h))
			check(again.rooms==section.rooms,"Same rooms every time")
	print("Sections ",count)
	check(count.get("rooms",0)>100 and count.get("tunnels",0)>0 and count.get("stairs",0)>0,"Coverage")
	_window()
	check(torn!=Vector3i.ZERO and way!=Vector3i.ZERO,"Broken deck and a way in")
	if way!=Vector3i.ZERO:
		var form := Form.new(city,way,h)
		for hole in form.openings: hole.build()
		var bay := _scene(data,way)
		for i in 3: await physics_frame
		var tour := _tour(form,Section.new(city,way,form))
		check(await _walk(tour),"From the walk of an open block through both flights")
		tour.reverse()
		check(await _walk(tour),"And back out")
		bay.free()
	if torn!=Vector3i.ZERO:
		var bay := _scene(data,torn)
		for i in 3: await physics_frame
		_probe(bay,torn,Section.new(city,torn,Form.new(city,torn,h)))
		bay.free()
	print("Deck section failures: ",failures)
	quit(int(failures>0))


func _shell(city: Section.City,key: Vector3i,form: Form,section: Section,count: Dictionary) -> void:
	var v := city.plan.volume
	var ring := PackedVector2Array()
	for p in form.plan: ring.append(p-section._origin)
	for room in section.rooms:
		count.rooms = count.get("rooms",0)+1
		for rest in Geometry2D.clip_polygons(room,ring): check(absf(Section._area(rest))<1.,"Room leaves the deck %s"%key)
		for c in V.CORNERS:
			var spot: Vector2i = Vector2i(key.x,key.z)+c
			var radius: float = V.Core.OUTER if v.cores.has(spot) else (Form.Column.bearing_radius(v.posts[spot]) if v.posts.has(spot) else 0.)
			if radius>0.: for p in room: check(p.distance_to(Vector2(c)*V.BAY)>radius+1.,"Room in the bearing of a column %s"%key)
	for i in section.rooms.size(): for j in i:
		for rest in Geometry2D.intersect_polygons(section.rooms[i],section.rooms[j]): check(absf(Section._area(rest))<1.,"Rooms overlap")
	if not section.stairs.is_empty(): count.stairs = count.get("stairs",0)+1
	var station := city.viaducts.metro.station(key)
	if station:
		for room in section.rooms: check(not Geometry2D.is_point_in_polygon(section._plan(station.at),room),"Room in a station")
	# What crosses a tunnel would hang in front of the trains.
	for tunnel in section._tunnels:
		if not section.rooms.any(func(room): return not Geometry2D.intersect_polygons(room,tunnel).is_empty()): continue
		count.tunnels = count.get("tunnels",0)+1
		var middle := Vector2.ZERO
		for p in tunnel: middle += p*.25
		for part in section.parts:
			var d := key.y-part.t.origin.y
			var half := absf(part.t.basis.x.y)*.5+absf(part.t.basis.y.y)*.5+absf(part.t.basis.z.y)*.5
			if d-half>13.2 or d+half<7.6: continue
			var a := section._plan(part.t.origin-part.t.basis.z*.5)
			var b := section._plan(part.t.origin+part.t.basis.z*.5)
			var hit := Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a,b]),tunnel)
			for line in hit: check(line[0].distance_to(line[-1])<2.2,"Part in a tunnel %s %s %s"%[key,part.t,part.ink])
	# Every wall that was taken away is replaced over its whole length.
	var area := 0.
	for i in form.outline.size()-1:
		# Between two bays of a park there is no wall to take away.
		if form.walls[i]==form.walls[i+1] or not section.dropped.has(form.walls[i]): continue
		area += form.outline[i].distance_to(form.outline[i+1])
	var top := 0.
	for i in range(0,section.faces.size(),3):
		if section.inks[i]!=Color(Section.CONCRETE): continue
		var a := section.faces[i]
		var b := section.faces[i+1]
		var c := section.faces[i+2]
		var high := maxf(a.y,maxf(b.y,c.y))
		# In a park the soil slid off a torn edge, which begins at its trough.
		if high<key.y-.01 and not (form.basin>=0 and absf(high-key.y+Form.Parks.DEPTH)<.01): continue
		var size := (b-a).cross(c-a).length()*.5
		top += size/(high-minf(a.y,minf(b.y,c.y)))
	check(absf(area-top)<maxf(.5,area*.002),"Gap in the outer wall %s: %.2f of %.2f m"%[key,top,area])


# The next planning window has to find the same rooms.
func _window() -> void:
	var data := Arrival.generate(114514,-96256,59392)
	var city: Section.City = data.history.city
	var other := Arrival.generate(114514,-96256+1024,59392)
	var next: Section.City = other.history.city
	var shift := Vector2(city.plan.volume.x-next.plan.volume.x,city.plan.volume.z-next.plan.volume.z)
	check(shift!=Vector2.ZERO,"Different windows")
	var bays := Vector3i(roundi(shift.x)/V.BAY,0,roundi(shift.y)/V.BAY)
	var same := 0
	for key: Vector3i in city.plan.parcels:
		var twin := key+bays
		if mini(key.x,key.z)<5 or maxi(key.x,key.z)>10 or not next.plan.parcels.has(twin) or data.history.fallen.has(key) or other.history.fallen.has(twin): continue
		# A park belongs to the plan that drew it.
		if city.plan.volume.parks.has(key) or next.plan.volume.parks.has(twin): continue
		var a := Section.survey(city,key,Form.new(city,key,null))
		var b := Section.survey(next,twin,Form.new(next,twin,null))
		check(a.size()==b.size(),"Walls differ between windows %s"%key)
		for i in mini(a.size(),b.size()): check(a[i].salt==b[i].salt and a[i].spans.size()==b[i].spans.size(),"Rooms differ between windows %s"%key)
		same += a.size()
	print("Compared walls ",same)
	check(same>5,"Windows overlap")


func _scene(data: Dictionary,key: Vector3i) -> Bay:
	var bay := Bay.new()
	var ground := Bay.Deck.Ground.new()
	ground.update_patch(data.terrain,Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.))
	bay.build_patch(data.history,ground,null,true,key.y)
	ground.free()
	root.add_child(bay)
	return bay


# From the walk into the second floor, up to the first and down to the lowest.
func _tour(form: Form,section: Section) -> Array:
	for hole in form.openings:
		for run in section.runs:
			if section.entries.is_empty(): return []
			var p := section._plan(section.entries[0])-run.line[0]
			var u := p.dot(run.along())
			if section.stairs.is_empty() or u<0. or u>run.line[0].distance_to(run.line[-1]) or absf(p.dot(run.inward()))>9.: continue
			var low := (section._plan(section.stairs[0][0])-run.line[0]).dot(run.along())
			var high := (section._plan(section.stairs[0][1])-run.line[0]).dot(run.along())+.9
			var r := run.reach
			if absf((section._plan(section.stairs[0][0])-run.line[0]).dot(run.inward())-r+1.7)>.1: continue
			var door := .9+(r-.9)*.5
			var at := func(x: float,y: float,down: float) -> Vector3: return section._point(run.at(x,y),down)
			return [section._point(run.at(u,(section._plan(hole.landing)-run.line[0]).dot(run.inward())),section._key.y-hole.landing.y),at.call(u,4.,26.),at.call(u,door,26.),at.call(high+2.5,door,26.),at.call(high+2.,r-5.2,26.),at.call(low-2.,r-5.2,14.),at.call(low-2.,r-5.3,14.),at.call(high+2.,r-5.2,26.),at.call(high+2.,r-1.7,26.),at.call(low-2.,r-1.7,38.)]
	return []


func _walk(points: Array) -> bool:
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
		while Vector2(body.position.x-target.x,body.position.z-target.z).length()>.5 and steps<1500:
			var d := target-body.position
			d.y = 0.
			body.velocity = d.normalized()*20.+Vector3.DOWN*(1. if body.is_on_floor() else 20.)
			body.move_and_slide()
			steps += 1
			if steps%60==0: await physics_frame
		if steps>=1500 or absf(body.position.y-target.y)>1.2:
			print("Stage ",i," stopped at ",body.position," heading to ",target)
			for n in body.get_slide_collision_count():
				var c := body.get_slide_collision(n)
				print("  against ",c.get_position()," ",c.get_normal()," ",c.get_collider_shape().shape.size if c.get_collider_shape().shape is BoxShape3D else "mesh")
			good = false
			break
	body.queue_free()
	return good


# Rays inside the rooms of a broken deck meet a ceiling and a floor.
func _probe(bay: Bay,key: Vector3i,section: Section) -> void:
	var space := bay.get_world_3d().direct_space_state
	var hits := 0
	for room in section.rooms:
		var box := Rect2(room[0],Vector2.ZERO)
		for p in room: box = box.expand(p)
		for n in 40:
			var p := box.position+Vector2(fmod(n*.618,1.),fmod(n*.317,1.))*box.size
			if not Geometry2D.is_point_in_polygon(p,room): continue
			var from := section._point(p,36.5)
			var down := space.intersect_ray(PhysicsRayQueryParameters3D.create(from,from-Vector3.UP*8.))
			var up := space.intersect_ray(PhysicsRayQueryParameters3D.create(from,from+Vector3.UP*50.))
			check(not down.is_empty() and down.position.y>key.y-38.1,"Hole in the lower slab at %s"%from)
			check(not up.is_empty() and up.position.y<key.y-4.9,"Hole in the upper slab at %s"%from)
			hits += 1
	check(hits>10,"Probed rooms")
	print("Probed ",hits)
