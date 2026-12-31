extends SceneTree
## Uses of cut bays: supported, clear of roads and openings, alike in every
## streaming window and in both ages.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Quarter := preload("res://scripts/world/ring/edge_quarter.gd")
const View := preload("res://scripts/world/view/edge_quarter_view.gd")
const Terrace := Quarter.Terrace
const V := Arrival.Volume
var failures := 0
var kinds := {}
var themes := {}
var total := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<8: push_error(label)
	failures += 1


# Ground plan of a lot in window metres, from its transform alone.
func plan(lot: Quarter.Lot) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for c: Vector2 in [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)]:
		var p := lot.frame*Vector3(c.x*lot.size.x,0,c.y*lot.size.z)
		ring.append(Vector2(p.x,p.z))
	return ring


func signature(lot: Quarter.Lot,offset: Vector3) -> Array:
	return [lot.kind,Vector3i(((lot.frame.origin+offset)*4.).round()),Vector3i((lot.size*8.).round()),lot.floors,lot.variant,lot.style]


func survey(history: Arrival.History) -> void:
	var city := history.city
	var v := city.plan.volume
	var roads := city.edge_roads
	for key in city.plan.parcels:
		if not v.is_partial(key):
			check(Quarter.new(city,key,Terrace.new(city,key,null)).lots.is_empty(),"Quarter on a whole bay")
			continue
		if history.fallen.has(key): continue
		var before := Quarter.new(city,key,Terrace.new(city,key,null))
		var form := Terrace.new(city,key,history)
		var after := Quarter.new(city,key,form)
		var known := {}
		for lot in before.lots: known[signature(lot,Vector3.ZERO)] = true
		if after.theme>=0: themes[Vector2i(after.theme,after.room)] = true
		for i in after.lots.size():
			var lot := after.lots[i]
			var ring := plan(lot)
			total += 1
			kinds[lot.kind] = kinds.get(lot.kind,0)+1
			check(known.has(signature(lot,Vector3.ZERO)),"Lot missing before the fall %s"%key)
			check(Geometry2D.clip_polygons(ring,form.plan).is_empty(),"%s over the edge at %s"%[Quarter.NAMES[lot.kind],key])
			check(is_equal_approx(lot.frame.basis.determinant(),1.),"Mirrored lot")
			check(lot.size.y<=maxf(12.,city._headroom(key)),"Lot through the next storey")
			for s in roads.near(key):
				var a := Vector2(s.a.x,s.a.z)
				var b := Vector2(s.b.x,s.b.z)
				var side: Vector2 = (b-a).normalized().orthogonal()*s.half
				check(Geometry2D.intersect_polygons(ring,PackedVector2Array([a-side,b-side,b+side,a+side])).is_empty(),"%s in the carriageway %s"%[Quarter.NAMES[lot.kind],key])
			for hole in form.openings:
				var gap := PackedVector2Array()
				for p: Vector2 in hole.shape:
					var q: Vector3 = hole.at(p.x,p.y)
					gap.append(Vector2(q.x,q.z))
				check(Geometry2D.intersect_polygons(ring,gap).is_empty(),"%s over an opening %s"%[Quarter.NAMES[lot.kind],key])
			for j in i: check(Geometry2D.intersect_polygons(ring,plan(after.lots[j])).is_empty(),"Overlapping lots %s"%key)
			for c in v.cores:
				if v.cores[c].box.end.y<key.y: continue
				for p in ring: check(p.distance_to(Vector2(c*V.BAY))>V.Core.RADIUS+15.,"Lot against a core %s"%key)
			for lane in after.lanes: check(not lane.intersects(lot.area),"Lot in the back street %s"%key)
			check(lot.kind==Quarter.STALL or not View.bodies(lot).is_empty(),"%s has no mass"%Quarter.NAMES[lot.kind])


# Street nodes, plots and transfers must not know about the quarters.
func access(history: Arrival.History) -> void:
	var city := history.city
	for key in city.plan.parcels:
		if not city.plan.volume.is_partial(key): continue
		check(city.plan.parcels[key].kind==Arrival.History.Plan.RESERVE,"Cut bay left the reserve")
		check(not city.built_networks[0].adjacency.has(key),"Street node on a cut bay")
	for spur in city.edge_roads.spurs:
		for s in spur.segments:
			if not city.plan.volume.is_partial(s.key) or history.fallen.has(s.key): continue
			for lot in Quarter.new(city,s.key,Terrace.new(city,s.key,history)).lots:
				var p: Vector3 = (s.a+s.b)*.5
				check(not Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),plan(lot)),"Spur closed at %s"%s.key)


func windows(x: int,z: int) -> void:
	var a: Arrival.History = Arrival.generate(61223,x,z).history
	var b := Arrival.new(61223,x+512,z+256).history
	var va := a.city.plan.volume
	var vb := b.city.plan.volume
	var step := Vector3i((vb.x-va.x)>>8,0,(vb.z-va.z)>>8)
	var same := 0
	for key in a.city.plan.parcels:
		var other: Vector3i = key-step
		# Roads of a bay depend on loops passing up to two bays away.
		if not va.is_partial(key) or mini(mini(other.x,other.z),mini(key.x,key.z))<2 or maxi(maxi(other.x,other.z),maxi(key.x,key.z))>13: continue
		if not b.city.plan.parcels.has(other): continue
		var first := Quarter.new(a.city,key,Terrace.new(a.city,key,null))
		var second := Quarter.new(b.city,other,Terrace.new(b.city,other,null))
		check(first.theme==second.theme,"Theme moves with the window %s"%key)
		var found := {}
		for lot in second.lots: found[signature(lot,Vector3(step*V.BAY)*Vector3(1,0,1))] = true
		check(first.lots.size()==second.lots.size(),"Lots move with the window %s: %d and %d"%[key,first.lots.size(),second.lots.size()])
		for lot in first.lots:
			check(found.has(signature(lot,Vector3.ZERO)),"Lot moves with the window %s"%key)
			same += 1
	print("Compared lots between windows ",same)
	check(same>40,"Compared lots")


func _initialize() -> void:
	survey(Arrival.generate(61223,2361344,-129024).history)
	survey(Arrival.generate(61223,2204908,-262744).history)
	access(Arrival.generate(61223,2204908,-262744).history)
	survey(Arrival.generate(61223,2447486,-762160).history)
	windows(2204908,-262744)
	windows(2447486,-762160)
	var names := {}
	for k in kinds: names[Quarter.NAMES[k]] = kinds[k]
	print("Edge quarter lots ",total," ",names," themes ",themes.size())
	check(kinds.size()==Quarter.NAMES.size(),"Every use appears")
	check(themes.size()==12,"Every theme in every room")
	print("Edge quarter failures: ",failures)
	quit(int(failures>0))
