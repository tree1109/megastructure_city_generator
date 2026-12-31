extends SceneTree
## Airports: one per large structure, whole deck below, clear airspace, no
## street, column or building on the field, same strip from every window.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const V := Arrival.Volume
const Plans := V.Factories.Runways
const Airport := V.Factories.Airport
const SITES := [Vector2i(2340864,-182272),Vector2i(2357248,-178176),Vector2i(2365440,-223232),Vector2i(2369536,-202752)]
var failures := 0
var near_cores := 0


func check(value: bool,message: String) -> void:
	if value: return
	failures += 1
	if failures<20: push_error("FAILED "+message)


func _initialize() -> void:
	_siting()
	var known := {}
	var shared := 0
	var lost := 0
	for at: Vector2i in SITES:
		for shift: Vector2i in [Vector2i.ZERO,Vector2i(1024,-512)]:
			var h: Arrival.History = Arrival.generate(61223,at.x+shift.x,at.y+shift.y).history
			var v := h.city.plan.volume
			var low := Vector2i((v.x>>8)-(V.SIDE>>1),(v.z>>8)-(V.SIDE>>1))
			var found := 0
			for lot in v.factories.lots:
				if not lot.airport: continue
				found += 1
				lost += _field(h,lot)
				for bay: Vector2i in lot.airport.pieces:
					if not Rect2i(1,1,14,14).has_point(bay): continue
					var key := Vector3i(bay.x,int(lot.y),bay.y)
					var world := Vector3i(bay.x+low.x,key.y,bay.y+low.y)
					var form := Terrace.new(h.city,key,h)
					var sign := [h.fallen.has(key),form.broken,lot.id,lot.airport.standing(bay,form,true).map(func(p): return [(p.frame.origin-Vector3(bay.x,0,bay.y)*256.).snappedf(.01),p.size.snappedf(.01),p.ink])]
					if known.has(world):
						shared += 1
						check(known[world]==sign,"Same field from another window at %s"%world)
					known[world] = sign
			check(found>0,"An airport near %s"%at)
			_airspace(h)
	check(shared>40 and lost>0,"Windows share bays and some runway is broken")
	check(near_cores>0,"Main columns beside a runway")
	print("Shared bays ",shared," lost ",lost)
	print("Airport failures: ",failures)
	quit(int(failures>0))


func _siting() -> void:
	var region := V.Routes.Urban.new(V.Ring.new(61223))
	var large := 0
	var served := 0
	for j in range(-12,0,3):
		for i in range(142,148):
			for plan: Plans.Plate.Structure in region.structures(i,j):
				plan.engineer(region.world)
				var strip := Plans.of(plan,region)
				if plan.scale<Plans.Plate.LARGE: check(strip==null,"No airport on a small structure")
				else: large += 1
				if not strip: continue
				served += 1
				var r := strip.bays()
				for s in plan.storeys:
					for k in range(r.position.y,r.end.y):
						for n in range(r.position.x,r.end.x):
							var inside := s.contains(Vector2(n+.5,k+.5))
							if s.y==strip.y: check(inside,"Whole deck below the field")
							elif s.y>strip.y: check(not inside,"Open sky above the field")
	print("Large structures ",large," with an airport ",served)
	check(served*2>large and served<large,"Most large structures have one")


func _field(h: Arrival.History,lot) -> int:
	var v := h.city.plan.volume
	var body: Rect2 = lot.rect.grow(-Airport.MARGIN)
	for corner in v.cores:
		var p := Vector2(corner*V.BAY)
		check(p.distance_to(p.clamp(body.position,body.end))>V.Core.OUTER+10.,"Clear of core %s"%corner)
	for corner in v.posts:
		var box: AABB = v.posts[corner].box
		if box.end.y>lot.y+1.: check(not body.intersects(Rect2(box.position.x,box.position.z,box.size.x,box.size.z)),"No column on the field")
		if v.posts[corner].stops[-1]>=lot.y and body.has_point(Vector2(corner*V.BAY)): check(v.posts[corner].lift_face==Vector3.ZERO,"No lift on the field")
	for site in h.city.sites:
		if site.key.y==int(lot.y): check(not body.intersects(Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z)),"No building on the field")
	for net in h.networks.values() if h.networks is Dictionary else h.networks:
		for edge in net.edges:
			for i in edge.points.size()-1:
				var mid: Vector3 = (edge.points[i]+edge.points[i+1])*.5
				if absf(mid.y-lot.y)<8.: check(not body.has_point(Vector2(mid.x,mid.z)),"No street over the field")
	for road in h.city.viaducts.list:
		for i in 21:
			var p: Vector3 = road.at(road.length*i/20.)
			if p.y>lot.y: check(not body.has_point(Vector2(p.x,p.z)),"No viaduct above the runway")
	var lost := 0
	for bay: Vector2i in lot.airport.pieces:
		for part in lot.airport.pieces[bay]:
			check(part.frame.is_finite() and part.frame.basis.determinant()>0. and part.size.min_axis_index()>=0,"Sound part")
			check(part.frame.origin.y<lot.y+Plans.CEILING,"Below its own ceiling")
			check(body.grow(4.).has_point(Vector2(part.frame.origin.x,part.frame.origin.z)),"Inside the fence")
		var key := Vector3i(bay.x,int(lot.y),bay.y)
		if not Rect2i(0,0,V.SIDE,V.SIDE).has_point(bay): continue
		check(v.outline_at(key).size()==4 and not v.is_partial(key),"Whole bay")
		if h.fallen.has(key):
			lost += 1
			continue
		var form := Terrace.new(h.city,key,h)
		for part in lot.airport.standing(bay,form,false):
			if part.finish in [Airport.ROAD,Airport.PAINT] and form.broken:
				for side: Vector2 in [Vector2(-.4,-.4),Vector2(.4,.4),Vector2(-.4,.4),Vector2(.4,-.4)]:
					var p := Vector2(part.frame.origin.x+side.x*part.size.x,part.frame.origin.z+side.y*part.size.z)
					check(Geometry2D.is_point_in_polygon(p,form.plan),"Paving on its slab")
	return lost


func _airspace(h: Arrival.History) -> void:
	var factories := h.city.plan.volume.factories
	var cores := h.city.plan.volume.cores
	for c in cores:
		var level := factories.summit(c)
		if level==INF: continue
		near_cores += 1
		check(cores[c].box.end.y<=maxf(level,cores[c].stops[-1]+24.)+.5,"Low crown beside a runway %s"%c)
	for site in h.city.sites: check(site.bounds.size.y<=factories.headroom(site.key)+.5,"Low roofs beside a runway %s"%site.key)
	for key in h.city.special:
		for lot in h.city.special[key]: check(lot.height<=factories.headroom(key),"Low works beside a runway")
	for lot in factories.lots:
		if lot.airport or not lot.deck: continue
		for k in lot.blocks.y+1:
			for i in lot.blocks.x+1: check(factories.headroom(Vector3i(lot.cell.x+i,int(lot.y),lot.cell.y+k))==INF,"No works in the airspace")
