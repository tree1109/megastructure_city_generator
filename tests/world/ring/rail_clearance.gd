extends SceneTree
## Nothing solid stands in the way of the express trains: piers of roads that
## run above or cross below, slip roads, cable towers, columns, parapets.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Plan := preload("res://scripts/world/ring/trunk_plan.gd")
const View := preload("res://scripts/world/view/trunk_view.gd")
const Viaducts := preload("res://scripts/world/ring/viaducts.gd")
const Spans := preload("res://scripts/world/view/viaduct_view.gd")
const SEED := 114514
# Metres to each side of the middle and above the rails, for two trains.
const ROOM := AABB(Vector3(-4.6,.45,-16.),Vector3(9.2,4.2,32.))
# North of the station of the quick start, where a pier of the road above stood
# on the tracks. Slip roads, a cable tower, and a railway that meets another
# right below a road.
const SPOTS := [Vector2i(2702945,-65505),Vector2i(2702945,-66500),Vector2i(2696202,-43402),Vector2i(6388843,399648),Vector2i(6638720,816256)]
var failures := 0
var steps := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func _initialize() -> void:
	var world := Plan.Ring.new(SEED)
	for spot in SPOTS: _window(Volume.new(world,floori(spot.x/4096.)*4096+2048,floori(spot.y/4096.)*4096+2048),spot)
	check(steps>400,"Railways to look at")
	print("rail clearance: %d steps, %d failures"%[steps,failures])
	quit(mini(failures,1))


func _window(v: Volume,spot: Vector2i) -> void:
	var frames := {}
	for section in v.trunks.sections:
		var line := section.line
		if not line.alive or line.link: continue
		for n in range(section.first,section.last):
			var a := line.points[n]+section.shift
			var b := line.points[n+1]+section.shift
			var m := (a+b)*.5-Vector3.UP*line.drop()
			if not Rect2(0,0,4096,4096).has_point(Vector2(m.x,m.z)): continue
			steps += 1
			var t := Transform3D(Basis.looking_at(b-a,Vector3.UP),m)
			for dz in range(-1,2): for dx in range(-1,2):
				frames.get_or_add(Vector2i(floori((m.x+dx*70.)/Volume.BAY),floori((m.z+dz*70.)/Volume.BAY)),{})[t] = true
	check(not frames.is_empty(),"No running railway near %s"%spot)
	var roads := Viaducts.new(v)
	for bay: Vector2i in frames:
		var solid := []
		for part in View.new(v,bay,true,0).parts: if part.solid: solid.append(part.t)
		for part in Spans.new(roads,bay,true,false).parts: if part.solid: solid.append(part.t)
		for corner: Vector2i in [bay,bay+Vector2i(1,0),bay+Vector2i(0,1),bay+Vector2i.ONE]:
			var post = v.posts.get(corner)
			if post: solid.append(Transform3D(Basis.from_scale(post.box.size),post.box.get_center()))
		for t: Transform3D in frames[bay]:
			var back := t.affine_inverse()
			for part: Transform3D in solid: check(not _within(back*part),"Something solid in the way at %s near %s"%[t.origin.round(),spot])
	_piers(v,spot)


# A box at an angle, looked at point by point.
func _within(r: Transform3D) -> bool:
	if not ROOM.intersects(r*AABB(-Vector3.ONE*.5,Vector3.ONE)): return false
	var size := Vector3i((Vector3(r.basis.x.length(),r.basis.y.length(),r.basis.z.length())/.8).ceil()).clamp(Vector3i.ONE,Vector3i.ONE*160)
	for i in size.x+1: for j in size.y+1: for k in size.z+1:
		if ROOM.has_point(r*(Vector3(i,j,k)/Vector3(size)-Vector3.ONE*.5)): return true
	return false


# Few piers may be left out for it, and never two in a row on a road.
func _piers(v: Volume,spot: Vector2i) -> void:
	for section in v.trunks.sections:
		if section.line.link: continue
		for span in section.line.spans:
			if span.kind in [Plan.CABLE,Plan.DEEP] or span.posts.size()<2: continue
			var places: Array = v.trunks.posts().filter(func(o) -> bool: return o.section==section and o.span==span).map(func(o) -> float: return o.s)
			places.sort()
			for n in range(1,places.size()): check(places[n]-places[n-1]<(span.posts[1]-span.posts[0])*2.+60.,"Piers missing near %s at %.0f of %s"%[spot,places[n],section.line.key])
