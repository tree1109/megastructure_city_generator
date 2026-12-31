extends SceneTree
## The underground of real windows: clear of columns, mains and foundations,
## the same from the next window, and a body that walks from the pavement down
## to the platform, on to the tracks and up on the other side.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Metro := preload("res://scripts/world/ring/metro.gd")
const View := preload("res://scripts/world/view/metro_view.gd")
const Sewer := preload("res://scripts/world/ring/sewer_plan.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const V := Metro.V
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void: run.call_deferred()


func run() -> void:
	check(Metro.LOW-.6>-(Sewer.MAIN-Sewer.PIPE*.5)-.3 and Metro.LOW+Metro.TALL+.5<Metro.BED-.5,"A passage between the mains and the station above")
	for place: Array in [[114514,2004992,-489472],[61223,2359296,-131072],[114514,2004992,-495616]]:
		var data := Arrival.generate(place[0],place[1],place[2])
		survey(data.history,place)
		await visit(data)
	print("Metro failures: ",failures)
	quit(int(failures>0))


func survey(h: Arrival.History,place: Array) -> void:
	var city := h.city
	var v := city.plan.volume
	var metro := city.viaducts.metro
	var count := 0
	for bay: Vector2i in metro.bays():
		for piece: Metro.Piece in metro.pieces(bay):
			count += 1
			check(absf(piece.a.y-piece.b.y)<=.062*Vector2(piece.a.x-piece.b.x,piece.a.z-piece.b.z).length()+.01,"A track too steep")
			for c: Vector2i in V.CORNERS:
				var at := Vector2(bay+c)*V.BAY
				var gap := Geometry2D.get_closest_point_to_segment(at,Vector2(piece.a.x,piece.a.z),Vector2(piece.b.x,piece.b.z)).distance_to(at)-Metro.HALF-.6
				if v.cores.has(bay+c): check(gap>V.Core.RADIUS+1.,"Core %.1f m away"%gap)
				elif v.posts.has(bay+c): check(gap>20.,"Column %.1f m away"%gap)
	# Whatever ends does so at a wall or meets another piece.
	var tips := {}
	for bay: Vector2i in metro.bays(): for piece: Metro.Piece in metro.pieces(bay): for p: Vector3 in [piece.a,piece.b]: tips[Vector3i((p*2.).round())] = tips.get(Vector3i((p*2.).round()),0)+1
	for bay: Vector2i in metro.bays():
		for piece: Metro.Piece in metro.pieces(bay):
			for n in 2:
				var p: Vector3 = piece.b if n else piece.a
				if p.x<1. or p.z<1. or p.x>V.SPAN-1. or p.z>V.SPAN-1.: continue
				check((tips[Vector3i((p*2.).round())]==1)==(piece.ends[n]==1),"A tunnel that stops at %s without a wall"%p)
	for s in metro.stations:
		var huts := metro.huts(s.key())
		check(huts.size()==4,"Four ways out")
		for r in huts:
			for site in city.sites:
				if site.key.y==s.level: check(not r.grow(-.2).intersects(Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z)),"An entrance in a building at %s"%s.key())
			for lot in city.special.get(s.key(),[]): check(not lot.area.intersects(r),"An entrance in a lot at %s"%s.key())
			check(not city.viaducts.ways.on_pier(r,s.level),"An entrance in a pier at %s"%s.key())
		if s.key().x<0 or s.key().z<0 or s.key().x>=V.SIDE or s.key().z>=V.SIDE or h.fallen.has(s.key()): continue
		check(Terrace.new(city,s.key(),h).openings.is_empty(),"A station beside an opening")
		var slab := Terrace.new(city,s.key(),h)
		for r in huts:
			for tree in slab.trunks: check(not r.has_point(Vector2(tree.origin.x,tree.origin.z)),"A tree in an entrance at %s"%s.key())
			check(Geometry2D.is_point_in_polygon(r.get_center(),slab.plan),"An entrance beyond the edge")
		if not city.grown.field_at(s.key(),Vector2i(1,1)): continue
		var part := city.grown.slice(city,s.key())
		for house in part.houses:
			for r in huts: check(Geometry2D.intersect_polygons(house.corners(),PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])).is_empty(),"A house in an entrance at %s"%s.key())
	# From the next window.
	var next := Metro.new(V.new(V.Ring.new(place[0]),v.x+2048,v.z))
	var seen := {}
	for bay: Vector2i in next.bays(): for piece: Metro.Piece in next.pieces(bay): seen[Vector3i((piece.a+piece.b+Vector3(4096,0,0)).round())] = true
	var known := 0
	for bay: Vector2i in metro.bays():
		if bay.x<9 or bay.x>14 or bay.y<1 or bay.y>14: continue
		for piece: Metro.Piece in metro.pieces(bay):
			known += 1
			check(seen.has(Vector3i((piece.a+piece.b).round())),"Track missing from the next window at %s"%piece.a)
	for s in metro.stations:
		if s.key().x<8 or s.key().x>15: continue
		check(next.stations.any(func(t: Metro.Station) -> bool: return t.id==s.id and t.at.distance_to(s.at-Vector3(2048,0,0))<.1),"The same station")
	# A far tier leaves parts out and moves none.
	var far := 0
	for bay: Vector2i in metro.bays():
		var slabs := {}
		if not Rect2i(0,0,V.SIDE,V.SIDE).has_point(bay): continue
		for y in v.cell_at(bay.x,bay.y).floors: if not h.fallen.has(Vector3i(bay.x,y,bay.y)): slabs[y] = Terrace.new(city,Vector3i(bay.x,y,bay.y),h,false).plan
		var tiers := [{},{},{}]
		for n in 3: View.new(metro,bay,true,n,slabs,func(a: Vector3,b: Vector3,w: float,high: float,_ink: String,_finish: int,_solid: bool): tiers[n][[a,b,w,high]] = true)
		far += tiers[2].size()
		check(tiers[0].has_all(tiers[1].keys()) and tiers[1].has_all(tiers[2].keys()),"A far part that is not there near by")
	drive(metro)
	print(place," stations ",metro.stations.size()," pieces ",count," shared ",known," far parts ",far)


# Before anything fell a train could go everywhere: nothing solid stands in
# the way, not where lines part or cross either.
func drive(metro: Metro) -> void:
	var solid := {}
	for bay: Vector2i in metro.bays():
		if not Rect2i(0,0,V.SIDE,V.SIDE).has_point(bay): continue
		var slabs := {}
		for y in metro._volume.cell_at(bay.x,bay.y).floors: slabs[y] = Transform2D(0.,Vector2(bay)*V.BAY)*metro._volume.outline_at(Vector3i(bay.x,y,bay.y))
		View.new(metro,bay,false,1,slabs,func(a: Vector3,b: Vector3,w: float,high: float,_ink: String,_finish: int,block: bool) -> void:
			if not block: return
			var way := b-a
			var t := Transform3D(Basis.looking_at(way,Vector3.UP if absf(way.normalized().y)<.999 else Vector3.RIGHT),(a+b)*.5)
			var half := Vector3(w,high,way.length())*.5
			var box := t*AABB(-half,half*2.)
			for k in range(floori(box.position.z/16.),floori(box.end.z/16.)+1): for i in range(floori(box.position.x/16.),floori(box.end.x/16.)+1): solid.get_or_add(Vector2i(i,k),[]).append([t.affine_inverse(),half]))
	var places := 0
	var hit := 0
	for bay: Vector2i in metro.bays():
		if not Rect2i(1,1,V.SIDE-2,V.SIDE-2).has_point(bay): continue
		for piece: Metro.Piece in metro.pieces(bay):
			var d := (piece.b-piece.a).normalized()
			var side := Vector3(-d.z,0.,d.x).normalized()
			var long := piece.a.distance_to(piece.b)
			for n in ceili(long/2.):
				var at := piece.a+d*(n*2.+.5)
				if piece.ends.x and n<3 or piece.ends.y and long-n*2.<6.: continue
				for u: float in [-3.7,-.8,.8,3.7]:
					for y: float in [.5,2.,4.]:
						var p := at+side*u+Vector3.UP*y
						places += 1
						for one: Array in solid.get(Vector2i(floori(p.x/16.),floori(p.z/16.)),[]):
							var q: Vector3 = one[0]*p
							if absf(q.x)<one[1].x and absf(q.y)<one[1].y and absf(q.z)<one[1].z:
								hit += 1
								check(false,"Something in the way of a train at %s"%p)
								break
	print("  places on the tracks ",places," blocked ",hit)


# Down one stair, along the platform, over the tracks and up another.
func visit(data: Dictionary) -> void:
	var h: Arrival.History = data.history
	var metro := h.city.viaducts.metro
	var done := 0
	for s in metro.stations:
		if done>2: break
		var key := s.key()
		if key.x<0 or key.z<0 or key.x>=V.SIDE or key.z>=V.SIDE or h.fallen.has(key): continue
		var bay := Bay.new()
		var ground := Bay.Deck.Ground.new()
		ground.update_patch(data.terrain,Rect2(Vector2(key.x,key.z)*V.BAY,Vector2.ONE*V.BAY))
		bay.build_patch(h,ground,null,true,s.level)
		ground.free()
		root.add_child(bay)
		await physics_frame
		await physics_frame
		var u := s.MIDDLE
		var low := Metro.PLATFORM
		var from := Metro.BOX-Metro.STAIR.y
		var strip := (Metro.EDGE+Metro.STAIR.x)*.5
		var route := PackedVector3Array([s.to(37.,u),s.to(34.,u),s.to(24.,u,-5.75),s.to(14.,u,low),s.to(12.3,u,low),s.to(12.3,11.,low),
			s.to(20.,6.5,low),s.to(from-3.,6.5,low),s.to(from-1.5,strip,low),s.to(Metro.BOX-.6,strip,Metro.BED),s.to(Metro.BOX-.6,0.,Metro.BED),
			s.to(-Metro.BOX+.6,0.,Metro.BED),s.to(-Metro.BOX+.6,-strip,Metro.BED),s.to(-from+1.5,-strip,low),s.to(-from+3.,-6.5,low),s.to(-20.,-6.5,low),
			s.to(-12.3,-11.,low),s.to(-12.3,-u,low),s.to(-14.,-u,low),s.to(-24.,-u,-5.75),s.to(-34.,-u),s.to(-37.,-u)])
		check(await walk(route),"The way through %s"%key)
		bay.free()
		done += 1
	check(done>0,"A station to visit")
	print("walked ",done)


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
	body.position = points[0]+Vector3.UP*.12
	await physics_frame
	var ok := true
	var count := 0
	for target in points:
		var budget := 40+ceili(body.position.distance_to(target)/.2)
		while Vector2(body.position.x-target.x,body.position.z-target.z).length()>.3 and budget>0:
			var d := (target-body.position)*Vector3(1,0,1)
			body.velocity = d.limit_length(.3)*Engine.physics_ticks_per_second-Vector3.UP*3.
			body.move_and_slide()
			body.apply_floor_snap()
			budget -= 1
			count += 1
			if count%400==0: await physics_frame
		if budget<=0 or absf(body.position.y-target.y)>.6:
			print("Stopped at ",body.position," heading to ",target)
			ok = false
			break
	body.queue_free()
	return ok
