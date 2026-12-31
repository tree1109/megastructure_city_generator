extends SceneTree
const Form := preload("res://scripts/world/ring/terrace.gd")
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<5: push_error(label)
	failures += 1


func contains(form: Form, at: Vector3) -> bool:
	return Geometry2D.is_point_in_polygon(Vector2(at.x,at.z),form.plan)


func _initialize() -> void:
	run.call_deferred()


func check_shoulders(city: Form.City) -> void:
	var v := city.plan.volume
	var checked := 0
	for c in v.posts:
		var post := v.posts[c]
		var y: int = post.stops[-1]
		if post.loads[y]==15 or mini(c.x,c.y)==0 or maxi(c.x,c.y)==16: continue
		var plates: Array[Form] = []
		for d in Form.V.CORNERS:
			var key := Vector3i(c.x-d.x,y,c.y-d.y)
			if not city.plan.parcels.has(key): continue
			var plate := Form.new(city,key,null,false)
			for other in plates:
				check(Geometry2D.intersect_polygons(plate.plan,other.plan).is_empty(),"Overlapping column returns")
			plates.append(plate)
		for fine in [true,false]:
			for p in Form.Column.new(post,fine).vertices:
				if p.y<y-Form.DEPTH: continue
				check(plates.any(func(plate): return contains(plate,p)),"Exposed column top %s" % c)
		checked += 1
	print("Edge bearings checked ",checked)
	check(checked>0,"Exercise edge bearings")


func run() -> void:
	check_shoulders(Arrival.generate(61223,2205696,-264192).history.city)
	var data := Arrival.generate(61223,2351104,-122624)
	var h: Arrival.History = data.history
	var city := h.city
	var counts := Vector4i.ZERO
	var built := {}
	var shells := {}
	var overhang := 0.
	var projected := Vector3i.ZERO
	var fractured := Vector3i.ZERO
	var v := city.plan.volume
	check_shoulders(city)
	var roles := Vector2i.ZERO
	var cuts := 0
	var sockets := 0
	var chipped := 0
	var openings := 0
	var bridged := 0
	var styles := {}
	var wedge_key := Vector3i.ZERO
	var midpoint := Vector3.ZERO
	var normal := Vector3.ZERO
	for point in v.posts:
		var post := v.posts[point]
		check(post.primary_stops.is_empty()==(post.kind==Form.V.SECONDARY),"Column carries the highest demand")
		for y in post.stops:
			var mask := 0
			var cut := false
			for dz in 2:
				for dx in 2:
					var p := Vector3i(point.x-dx,y,point.y-dz)
					cut = cut or v.is_partial(p)
					if city.plan.parcels.has(p) or city.plan.rim.has(p): mask |= 1<<(dx+2*dz)
			if cut: continue
			if mask in [6,7,9,11,13,14]:
				check(post.primary_stops.has(y),"Turning beam needs a main bearing")
				roles.x += 1
			var anchor := v.anchors.has(Vector3i(point.x,y,point.y))
			if anchor: check(post.primary_stops.has(y),"Surveyed edge terminates at main support")
			if mask in [3,5,10,12] and not anchor and not v.has_riser(point.x,point.y):
				check(not post.primary_stops.has(y),"Straight span adds secondary demand")
				roles.y += 1
	check(roles.x>0 and roles.y>0,"Both kinds of beam supported")
	for key in city.plan.parcels:
		var original := Form.new(city,key,null)
		var core := v.bearing_at(key)
		if core:
			sockets += 1
			var toward := core.direction(key)
			var center := Vector3(core.center.x,key.y,core.center.z)
			check(not contains(original,center+toward*60.),"Spiral bore stays open")
			check(contains(original,center+toward*74.),"Plate touches the outside of its collar")
		if v.is_partial(key):
			cuts += 1
			check(original.partial and original.diagonal_edges>0,"Render surveyed edge")
			var corner := h.built_roads.position(key)-Vector3(128,0,128)
			var shape := v.outline_at(key)
			for j in shape.size():
				var a := corner+Vector3(shape[j-1].x,0,shape[j-1].y)
				var b := corner+Vector3(shape[j].x,0,shape[j].y)
				# Each corner is visited once. Wrapped post centres now lie inside.
				var c := Vector2i(roundi(a.x/Form.V.BAY),roundi(a.z/Form.V.BAY))
				var post: Form.V.Member = v.posts.get(c)
				if post and post.stops[-1]==key.y and Vector2(c*Form.V.BAY)==Vector2(a.x,a.z):
					check(contains(original,a),"Bearing centre inside plate")
				else: check(original.outline.has(a),"Exact endpoints on the macro edge")
				var inward := Vector3.UP.cross(b-a).normalized()*-1.
				if (b-a).length()<4.: continue
				check((contains(original,(a+b)*.5+inward) or original.openings.any(func(hole): return hole.contains((a+b)*.5+inward,.1))) and not contains(original,(a+b)*.5-inward),"Solid side of the macro edge")
		check(original.vertices.size()==original.cap_vertices and original.bars.is_empty() and original.vines.is_empty(),"Unexpected damage before ageing")
		var form := Form.new(city,key,h)
		if h.fallen.has(key):
			check(form.indices.is_empty() and form.crowns.is_empty(),"Floating remains")
			continue
		built[key] = form
		for hole in form.openings:
			openings += 1
			styles[hole.style] = true
			bridged += int(hole.road)
			check(hole.style==h.decks[key].opening and (v.is_partial(key) or (city.plan.parcels[key].frame==Form.History.Plan.Frame.WHOLE and not city.street_arms.has(key))),"Open block at the slab edge")
			var inside := hole.at((hole.stand.x+hole.stand.y)*.5,hole.back*.5)
			check(not contains(form,inside),"Open block leaves the plate")
			for u: float in [0.,hole.width]: check(contains(form,hole.at(u,20.)+(hole.at(u,0)-inside).slide(hole.inward).normalized()*2.),"Solid deck beside an open block")
		if original.diagonal_edges and form.broken: chipped += 1
		if not form.broken and v.is_partial(key) and mini(key.x,key.z)>0 and maxi(key.x,key.z)<15:
			var shape := v.outline_at(key)
			for j in shape.size():
				var a := shape[j-1]
				var b := shape[j]
				if a.x==b.x or a.y==b.y or a.distance_to(b)<60.: continue
				wedge_key = key
				normal = Vector3.UP.cross(Vector3(b.x-a.x,0,b.y-a.y)).normalized()
				midpoint = h.built_roads.position(key)+Vector3((a.x+b.x)*.5-128.,0,(a.y+b.y)*.5-128.)
		check(form.outline[0]==form.outline[-1],"Closed outline")
		check(form.outline==Form.new(city,key,h,false).outline,"Picking and collision agree")
		# A trough has no lid, and the bays of a park are open to each other.
		if form.basin>=0:
			var n := form.outline.size()-1
			var open := 0
			for d: Vector3i in v.SIDES: open += int(Form.Parks.at(v,key+d)==form.basin)
			check(form.walls[-1]-form.walls[0]==6*(n-open),"A wall on every other side")
			# The bottom covers all but the holes.
			var left := 0.
			for i in range(0,form.walls[0],3):
				var a := form.vertices[form.indices[i]]
				left += (form.vertices[form.indices[i+1]]-a).cross(form.vertices[form.indices[i+2]]-a).length()*.5
			var middle := Vector2(key.x,key.z)*256.
			for shape: PackedVector2Array in [form.plan]+form.shafts:
				var twice := 0.
				for i in shape.size(): twice += (shape[i-1]-middle).cross(shape[i]-middle)
				left -= absf(twice)*(.5 if shape==form.plan else -.5)
			check(absf(left)<1.,"The bottom of a trough is %.1f m2 off"%left)
		else: check(form.indices.size()==6*form.vertices.size()-12,"Closed triangular extrusion")
		check(Geometry2D.clip_polygons(form.plan,original.plan).is_empty(),"Ageing can only subtract")
		for p in form.vertices.slice(0,form.cap_vertices):
			check(is_equal_approx(p.y,key.y) or is_equal_approx(p.y,key.y-Form.DEPTH),"Consistent thickness")
		for p in form.vertices.slice(form.cap_vertices): check(p.y<key.y-2.,"Debris below walkable surface")
		for i in 4:
			var d: Vector3i = Form.V.SIDES[i]
			var touching := city.plan.parcels.has(key+d) or city.plan.rim.has(key+d)
			if v.is_partial(key) or v.is_partial(key+d): continue
			check(bool(v.perimeters[key] & (1<<i))!=touching,"Mask agrees with neighbouring plate")
			if not touching:
				for side: int in [-1,1]:
					var step := Vector3i(d.z,0,-d.x)*side
					var corner := Vector2i(key.x+(1+d.x+step.x)/2,key.z+(1+d.z+step.z)/2)
					var bearing: Form.V.Member = v.posts.get(corner,v.cores.get(corner))
					if bearing==null and not v._road_clear(corner): continue
					check(bearing!=null and bearing.stops.has(key.y),"Original edge bears on posts")
		var center := h.built_roads.position(key)
		for d: Vector3i in city.street_arms.get(key,[]):
			if h.fallen.has(key+d): continue
			check(contains(form,center+Vector3(d)*127.),"Cut street")
		for stem in form.trunks:
			check(contains(form,stem.origin-Vector3.UP*stem.basis.y.length()*.5),"Floating tree")
		if h.decks[key].after.light==0.: check(form.crowns.is_empty(),"No vegetation in the dark")
		counts += Vector4i(int(form.reach>0.),int(form.broken),form.trunks.size(),form.vines.size())
		if form.broken and form.vertices.size()>form.cap_vertices: fractured = key
		if form.reach>0.:
			if form.reach>overhang: projected = key
			var dir := Vector3.ZERO
			var origin := h.built_roads.position(key)
			for d in Form.V.SIDES:
				if contains(form,origin+Vector3(d)*150.): dir = Vector3(d)
			var other := key+Vector3i(dir)
			check(not city.plan.parcels.has(other) and not city.plan.rim.has(other),"Balcony over active neighbour")
			if not shells.has(other): shells[other] = []
			for prior in shells[other]:
				check(Geometry2D.intersect_polygons(form.plan,prior).is_empty(),"Cantilevers overlap")
			shells[other].append(form.plan)
			overhang = maxf(overhang,form.reach)
	check(sockets>0 and cuts>8,"Macro edges and corner cores")
	check(chipped>0,"Damaged macro contour")
	print("Open blocks ",openings," bridged ",bridged," styles ",styles.keys())
	check(openings>6 and bridged>0 and styles.size()>=3,"Several kinds of open edge blocks")
	print("Cut bays ",cuts," chipped ",chipped)
	for site in city.sites:
		if not built.has(site.key): continue
		for part in site.parts:
			if part.position.y!=site.key.y: continue
			for i in 8:
				var corner := part.get_endpoint(i)
				corner.y = site.key.y
				check(contains(built[site.key],corner),"Foundation over cut")
	print("Cantilevers, broken lips, trees, vines ",counts," longest ",overhang," fault losses ",h.fracture_losses)
	check(overhang>75. and counts.y>0 and counts.z>0 and counts.w>0 and h.fracture_losses>0,"Coverage")
	if projected!=Vector3i.ZERO and fractured!=Vector3i.ZERO:
		await probe(data,projected,built[projected],true)
		await probe(data,fractured,built[fractured],false)
	else: check(false,"Both kinds of lips required")
	check(wedge_key!=Vector3i.ZERO,"Intact macro edge")
	if wedge_key!=Vector3i.ZERO:
		await probe(data,wedge_key,built[wedge_key],true,midpoint,normal)
	print("Terrace failures: ",failures)
	quit(int(failures>0))


func probe(data: Dictionary, key: Vector3i, form: Form, overhang: bool, lip := Vector3.ZERO, outward := Vector3.ZERO) -> void:
	var bay := Bay.new()
	var ground := Bay.Deck.Ground.new()
	var region := Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.)
	ground.update_patch(data.terrain,region)
	bay.build_patch(data.history,ground,null,true,key.y)
	ground.free()
	root.add_child(bay)
	await physics_frame
	await physics_frame
	var world := bay.get_world_3d().direct_space_state
	var center := Vector3(region.get_center().x,key.y,region.get_center().y)
	if overhang and outward==Vector3.ZERO:
		for d in Form.V.SIDES:
			if contains(form,center+Vector3(d)*150.): outward = Vector3(d)
		lip = center+outward*(128.+form.reach)
	elif not overhang:
		var a := form.fractures[6]
		var b := form.fractures[7]
		lip = (a+b)*.5
		outward = Vector3.UP.cross(b-a).normalized()
	var start := lip-outward*2.
	var end := lip+outward*2.
	check(is_finite(form.hits(start+Vector3.UP,Vector3.DOWN)) and is_inf(form.hits(end+Vector3.UP,Vector3.DOWN)),"Picker matches broken lip")
	var support := world.intersect_ray(PhysicsRayQueryParameters3D.create(start+Vector3.UP,start-Vector3.UP))
	var gap := world.intersect_ray(PhysicsRayQueryParameters3D.create(end+Vector3.UP,end-Vector3.UP))
	check(not support.is_empty() and absf(support.position.y-key.y)<.01,"Solid lip underfoot")
	check(gap.is_empty(),"No invisible slab in gap")
	if form.reach>0. or not overhang: check(region.has_point(Vector2(start.x,start.z))!=(overhang and not form.partial),"Probe crosses bay for projecting slabs")
	bay.queue_free()
	await process_frame
