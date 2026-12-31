extends SceneTree
## The underside of the box decks: smooth on most, with loose sheets on some of
## the worn ones, closed behind them, and the same from every planning window.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Soffit := preload("res://scripts/world/ring/deck_soffit.gd")
const Remains := preload("res://scripts/world/ring/collapse_remains.gd")
const Section := Soffit.Section
const Form := Soffit.Terrace
const Batch := preload("res://scripts/world/view/deck_surface_batch.gd")
const V := Arrival.Volume
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<12: push_error(label)
	failures += 1


func _initialize() -> void:
	var h: Arrival.History = Arrival.generate(61223,2359296,-131072).history
	var city := h.city
	var v := city.plan.volume
	var count := {"decks":0,"worn":0,"patches":0,"open":0,"rays":0,"behind":0}
	for key: Vector3i in city.plan.parcels:
		if h.fallen.has(key): continue
		count.decks += 1
		var form := Form.new(city,key,h)
		var stress: float = h.decks[key].stress
		var found := Soffit.patches(v,key,form,stress)
		check(Soffit.patches(v,key,form,0.).is_empty(),"Sound deck with loose sheets")
		if found.is_empty():
			if count.decks%10==0: _plain(city,key,form,stress)
			continue
		count.worn += 1
		count.patches += found.size()
		count.open += found.filter(func(patch): return not patch.hole.is_empty()).size()
		if count.worn%2: _deck(city,key,form,stress,found,count)
	print("Soffits ",count)
	var share: float = float(count.worn)/count.decks
	check(share>.1 and share<.4,"Most undersides stay smooth, some are worn")
	check(count.open>10 and count.behind>1000,"Coverage")
	_window()
	_remnants(h)
	print("Deck soffit failures: ",failures)
	quit(int(failures>0))


# Nothing at all is added to a smooth underside.
func _plain(city: Section.City,key: Vector3i,form: Form,stress: float) -> void:
	var section := Section.new(city,key,form)
	var before := [section.faces.size(),section.parts.size(),section.dropped.size()]
	Soffit.add(section,city.plan.volume,key,form,stress)
	check(before==[section.faces.size(),section.parts.size(),section.dropped.size()],"Smooth underside changed %s"%key)


func _deck(city: Section.City,key: Vector3i,form: Form,stress: float,found: Array[Soffit.Patch],count: Dictionary) -> void:
	var section := Section.new(city,key,form)
	var first := section.parts.size()
	Soffit.add(section,city.plan.volume,key,form,stress)
	for patch in found:
		check(Array(patch.sheets).any(func(kind): return kind in [Soffit.Sheet.WARPED,Soffit.Sheet.LOOSE]),"Patch without a warped sheet %s"%key)
		for c in V.CORNERS:
			var post: V.Member = city.plan.volume.posts.get(Vector2i(key.x,key.z)+c)
			var at := Vector2(c)*V.BAY
			if post: check(at.distance_to(at.clamp(patch.box.position,patch.box.end))>Section.Column.bearing_radius(post)+3.,"Loose sheets at a column %s"%key)
		if not patch.hole.is_empty():
			for room in section.rooms: check(Geometry2D.intersect_polygons(patch.hole,room).is_empty(),"Hole under a room %s"%key)
		for entry in Soffit.coarse(patch,key):
			var q: PackedVector3Array = entry[0]
			check((q[2]-q[0]).cross(q[1]-q[0]).y<0. and q[2].y>key.y-Soffit.LOWEST,"Distant sheet faces up %s"%key)
	for i in range(first,section.parts.size()):
		var t := section.parts[i].t
		var half := (absf(t.basis.x.y)+absf(t.basis.y.y)+absf(t.basis.z.y))*.5
		check(key.y-t.origin.y+half<Soffit.LOWEST,"Part hangs too low %s"%key)
	var skin := Batch.new()
	skin.append(form,Color.WHITE,Color.TRANSPARENT,[],section.dropped)
	skin.append_section(section,Color.WHITE,Color.TRANSPARENT)
	for p in skin.vertices: check(p.y>key.y-Soffit.LOWEST,"Sheet hangs too low")
	var mesh := TriangleMesh.new()
	mesh.create_from_faces(skin.vertices)
	# Only faces that look down are drawn from below.
	var lower := PackedVector3Array()
	for i in range(0,skin.vertices.size(),3): if skin.normals[i].y<-.01: lower.append_array(skin.vertices.slice(i,i+3))
	var drawn := TriangleMesh.new()
	drawn.create_from_faces(lower)
	var ring := PackedVector2Array()
	for p in form.plan: ring.append(p-section._origin)
	var wrong := 0
	for i in 600:
		var p := Vector2(fmod((i+.37)*.61803,1.),(i+.41)/600.)*V.BAY
		if i>=300: # Half of them where the sheets are loose.
			var box := found[i%found.size()].box
			p = box.position+p/V.BAY*box.size
		var clear := INF
		for j in ring.size(): clear = minf(clear,Geometry2D.get_closest_point_to_segment(p,ring[j-1],ring[j]).distance_to(p))
		if clear<.1: continue
		var hit := mesh.intersect_ray(section._point(p,60.),Vector3.UP)
		if not Geometry2D.is_point_in_polygon(p,ring):
			check(hit.is_empty(),"Sheet outside of the deck %s %s"%[key,p])
			continue
		count.rays += 1
		if hit.is_empty():
			check(false,"Gap in the underside %s %s"%[key,p])
			continue
		var down: float = key.y-hit.position.y
		if found.any(func(patch): return patch.box.has_point(p)):
			count.behind += int(down<Section.DEPTH-.05)
			check(down>Soffit.HOLLOW-.02 and down<Soffit.LOWEST,"Loose sheet at %.2f m %s %s"%[down,key,p])
		else: check(absf(down-Section.DEPTH)<.02,"Smooth part at %.2f m %s %s"%[down,key,p])
		var seen := drawn.intersect_ray(section._point(p,60.),Vector3.UP)
		if seen.is_empty() or absf(seen.position.y-hit.position.y)>.02: wrong += 1
	# A ray may meet the narrow edge of a sheet, but no more than that.
	check(wrong<=6,"Underside faces up %s: %d rays"%[key,wrong])


func _window() -> void:
	var data := Arrival.generate(114514,-96256,59392)
	var other := Arrival.generate(114514,-96256+1024,59392)
	var v: V = data.history.city.plan.volume
	var next: V = other.history.city.plan.volume
	var bays := Vector3i(v.x-next.x,0,v.z-next.z)/V.BAY
	var same := 0
	for key: Vector3i in data.history.city.plan.parcels:
		var twin := key+bays
		if mini(key.x,key.z)<5 or maxi(key.x,key.z)>10 or not other.history.city.plan.parcels.has(twin): continue
		if v.parks.has(key) or next.parks.has(twin): continue
		var a := Soffit.patches(v,key,Form.new(data.history.city,key,null),.78)
		var b := Soffit.patches(next,twin,Form.new(other.history.city,twin,null),.78)
		check(a.size()==b.size(),"Loose sheets differ between windows")
		for i in mini(a.size(),b.size()): check(a[i].box==b[i].box and a[i].sheets==b[i].sheets and a[i].drops==b[i].drops and a[i].hole==b[i].hole,"Loose sheet differs between windows")
		same += a.size()
	print("Compared patches ",same)
	check(same>5,"Windows overlap")


# From afar the torn slab round a column still shows its floors.
func _remnants(h: Arrival.History) -> void:
	var v := h.city.plan.volume
	var seen := 0
	for corner: Vector2i in v.posts:
		var damage = h.columns.get(corner)
		if not damage or damage.lost.is_empty(): continue
		var far := Remains.new(v,true)
		var near := Remains.new(v)
		far.around(v.posts[corner],corner,damage)
		near.around(v.posts[corner],corner,damage)
		check(far.vertices.is_empty()==near.vertices.is_empty(),"Remnant in one tier only")
		if far.vertices.is_empty(): continue
		seen += 1
		var a := AABB(far.vertices[0],Vector3.ZERO)
		var b := AABB(near.vertices[0],Vector3.ZERO)
		for p in far.vertices: a = a.expand(p)
		for p in near.vertices: b = b.expand(p)
		check(absf(a.position.y-b.position.y)<.1 and absf(a.end.y-b.end.y)<.1 and b.grow(4.).encloses(a),"Remnant changes its size")
		check(far.indices.size()*2<near.indices.size(),"Remnant is as heavy as the near one")
		var levels := {}
		for p in far.vertices: levels[roundi((v.posts[corner].stops[-1]-p.y)*2.)] = true
		check(levels.size()>=8,"Remnant without floors")
		if seen>=60: break
	print("Remnants ",seen)
	check(seen>10,"Remnants found")
