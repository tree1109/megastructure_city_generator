extends SceneTree
## A chute of a recycling plant reaches the deck above.
## Special bays: same use from every window, clear of streets, perimeter
## roads, columns, viaducts and headroom, and no ordinary building beside.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Works := preload("res://scripts/world/ring/special_works.gd")
const Special := preload("res://scripts/world/ring/special_deck.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const V := Arrival.Volume
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<8: push_error(label)
	failures += 1


func _initialize() -> void:
	var known := {}
	var counts := [0,0,0,0,0,0]
	var shared := 0
	var hurt := 0
	for at: Array in [[2361344,-129024],[2362368,-129024],[2204908,-262744],[2355776,-142784],[2356800,-141760]]:
		var h: Arrival.History = Arrival.generate(61223,at[0],at[1]).history
		var city := h.city
		var v := city.plan.volume
		var low := Vector2i((v.x-2048)>>8,(v.z-2048)>>8)
		for key in city.special:
			var name := Vector3i(low.x+key.x,key.y,low.y+key.z)
			var inner := key.x>1 and key.z>1 and key.x<14 and key.z<14
			var sign: Array = city.special[key].map(func(l): return [l.kind,l.area.size,l.corner,l.height,l.seed_id])
			if inner and known.has(name):
				shared += 1
				check(known[name]==sign,"Bay changed with the window %s"%name)
			if inner: known[name] = sign
			check(not city.sites_at.has(key),"No ordinary building")
			check(not v.is_partial(key),"Whole bays only")
			if city.plan.parcels[key].kind==city.Plan.NATURE:
				for tree in Terrace.new(city,key,h).trunks:
					for lot: Special.Lot in city.special[key]: check(lot.planted() or not lot.area.has_point(Vector2(tree.origin.x,tree.origin.z)),"No tree inside a monument %s"%key)
			for lot: Special.Lot in city.special[key]:
				counts[lot.kind] += 1
				for s in city.streets:
					if absf(s.get_center().y-key.y)<8.: check(not lot.area.intersects(Rect2(s.position.x,s.position.z,s.size.x,s.size.z)),"Clear of streets %s"%key)
				for s in city.edge_roads.pieces.get(key,[]):
					var a := Vector2(s.a.x,s.a.z)
					var b := Vector2(s.b.x,s.b.z)
					var side: Vector2 = (b-a).normalized().orthogonal()*s.half
					check(Geometry2D.intersect_polygons(PackedVector2Array([a-side,b-side,b+side,a+side]),PackedVector2Array([lot.area.position,Vector2(lot.area.end.x,lot.area.position.y),lot.area.end,Vector2(lot.area.position.x,lot.area.end.y)])).is_empty(),"Clear of the perimeter road %s"%key)
				for c in V.CORNERS:
					var post: V.Member = v.posts.get(Vector2i(key.x,key.z)+c)
					if not post: continue
					var p := Vector2(Vector2i(key.x,key.z)+c)*256.
					var near := (p-p.clamp(lot.area.position,lot.area.end)).abs()
					check(maxf(near.x,near.y)>=post.box.size.x*.5 or post.stops[-1]<=key.y,"Clear of columns %s %s"%[key,near])
				for evolved: bool in [false,true]:
					var wreck: Works.Wreck = Works.Wreck.of(h,key,Terrace.new(city,key,h),lot) if evolved else null
					hurt += int(wreck!=null)
					for part in Works.new(lot,h.decks[key].stress if evolved else 0.,evolved,true,wreck).parts:
						check(part.frame.is_finite() and part.frame.basis.determinant()>0.,"Upright part")
						check(part.frame.origin.y+part.size.y*.5*absf(part.frame.basis.y.y)<key.y+lot.height+(8.6 if lot.kind==Special.RECYCLING else .6),"Below the next storey %s"%Special.NAMES[lot.kind])
						if part.solid and part.frame.origin.y<key.y+8.: check(lot.area.grow(2.5).has_point(Vector2(part.frame.origin.x,part.frame.origin.z)),"Inside its quadrant %s"%Special.NAMES[lot.kind])
	check(shared>4 and counts.min()>5,"Every use appears")
	check(hurt>20,"Some of them are damaged")
	print("Lots ",counts," bays seen twice ",shared," damaged ",hurt)
	print("Special deck failures: ",failures)
	quit(int(failures>0))
