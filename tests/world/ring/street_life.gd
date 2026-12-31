extends SceneTree
const Life := preload("res://scripts/world/ring/street_life.gd")
const Models := preload("res://scripts/world/view/street_props.gd")
const Plan := Life.Plan
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const SIDE := Arrival.Volume.SIDE
const SPAN := Arrival.Volume.SPAN
var failures := 0
var counts := {}
var samples := 0
var seams := 0
var overrides_checked := false


func check(ok: bool, message: String) -> void:
	if ok: return
	if failures<8: printerr(message)
	failures += 1


func border(h: Arrival.History, dir: Vector3i, offset: Vector3) -> Dictionary:
	var result := {}
	for edge in h.networks[Plan.Space.Net.ROAD].ports:
		if edge.b-edge.a!=dir: continue
		var net := Plan.Routes.new(Plan.Space.new(h,edge.a))
		for lane in Plan.new(net,true).streets:
			if lane.port.is_empty() or (lane.b-lane.a).normalized()!=Vector3(dir): continue
			result[lane.port] = [lane.b+offset,lane.width]
	return result


func props(net: Plan.Routes, after: bool) -> void:
	var layout := Plan.new(net,after)
	var life := Life.new(layout,net,after)
	if life.props.is_empty(): return
	if not overrides_checked and life.props.any(func(p): return p.kind==Life.VAN):
		for key in ["traffic","freight"]: Life.Pools.apply(key,[0,1])
		Life.Pools.apply("paint",[0,0,0,0,1])
		var changed := Life.new(layout,net,after)
		check(changed.props.any(func(p): return p.kind==Life.CAR),"No cars after override")
		for p in changed.props:
			check(p.kind!=Life.VAN and (p.kind!=Life.CAR or p.variant==4),"Vehicle pool did not apply")
		for key in ["traffic","freight","paint"]: Life.Pools.apply(key,Life.Pools.POOLS[key].weights)
		overrides_checked = true
	samples += 1
	var c := net.deck.history.built_roads.position(net.deck.key)
	var prev: Array[Rect2] = []
	for p in life.props:
		counts[p.kind] = counts.get(p.kind,0)+1
		if not after: check(p.kind not in [Life.CAR,Life.VAN,Life.PARCELS,Life.BARRIER],"Premature ruin")
		for old in prev: check(not old.intersects(p.area),"Overlapping props")
		prev.append(p.area)
		for plot in net.deck.plots:
			check(not p.area.intersects(plot.approach),"Entry")
			var box := plot.site.bounds
			check(not p.area.intersects(Rect2(box.position.x,box.position.z,box.size.x,box.size.z)),"Inside primary")
		for lane in layout.streets:
			var path := lane.bounds()
			var dir := (lane.b-lane.a).normalized()
			var trim := Vector2(dir.z,dir.x).abs()*(lane.width-2.6)*.5
			check(not p.area.intersects(path.grow_individual(-trim.x,-trim.y,-trim.x,-trim.y)),"Footpath blocked")
		for road in net.deck.roads:
			var d := Vector3(road.direction)
			var w := Vector2(d.z,d.x).abs()*3.4
			var line := Rect2(Vector2(c.x,c.z),Vector2(d.x,d.z)*Plan.HALF).abs()
			check(not p.area.intersects(line.grow_individual(w.x,w.y,w.x,w.y)),"Centre blocked")
	if samples<=4:
		var again := Life.new(Plan.new(net,after),net,after)
		check(again.props.size()==life.props.size(),"Order-dependent prop count")
		for i in again.props.size():
			check(life.props[i].pose==again.props[i].pose and life.props[i].kind==again.props[i].kind,"Unstable placement")


# The close shape and the plain one share a mesh, an outline and a budget.
func detail(kind: int, variant: int) -> void:
	var mesh := Models.model(kind,variant)
	var close := Models.Detail.new()
	close.make(kind,variant)
	var plain := Models.new()
	plain._build(kind,variant)
	var name := "%s %d"%[Life.IDS[kind],variant]
	check(mesh.surface_get_array_index_len(0)==close.indices.size(),"Close mesh first "+name)
	check(close.indices.size()>plain.indices.size() and close.indices.size()/3<7000,"Budget "+name)
	for n in close.normals: check(n.is_finite() and absf(n.length()-1.)<.01,"Normal "+name)
	var spans: Array[AABB] = []
	for kit in [close,plain]:
		var box := AABB(kit.vertices[0],Vector3.ZERO)
		for v in kit.vertices: box = box.expand(v)
		spans.append(box)
	for end in [spans[0].position-spans[1].position,spans[0].end-spans[1].end]:
		check(end.abs()[end.abs().max_axis_index()]<.16,"Outline %s %s"%[name,end])


func _initialize() -> void:
	for i in Life.SIZES.size():
		var s: Vector3 = Life.SIZES[i]
		var bounds := AABB(Vector3(-s.x*.5,-.05,-s.z*.5),s+Vector3.UP*.05).grow(.005)
		var mesh := Models.model(i,0).get_aabb()
		check(bounds.encloses(mesh),"Invalid bounds %d %s"%[i,mesh])
		for variant in (Life.PAINT.size() if i in [Life.CAR,Life.VAN] else 1): detail(i,variant)
	var x := 2361344
	var z := -129024
	var h: Arrival.History = Arrival.generate(61223,x,z).history
	for dir: Vector3i in [Vector3i.RIGHT,Vector3i.BACK]:
		var adjacent: Arrival.History = Arrival.generate(61223,x+dir.x*SPAN,z+dir.z*SPAN).history
		var a := border(h,dir,Vector3.ZERO)
		var b := border(adjacent,-dir,Vector3(dir)*SPAN)
		check(a==b,"Seam mismatch %s %d vs %d"%[dir,a.size(),b.size()])
		seams += a.size()
	for k in h.city.plan.parcels:
		if hash(k)%8 or h.fallen.has(k): continue
		var net := Plan.Routes.new(Plan.Space.new(h,k))
		props(net,true)
		props(net,false)
	check(overrides_checked and samples>10 and seams>0 and counts.size()==Life.SIZES.size(),"Missing samples")
	print("Street life: ",samples," bays, props ",counts," matched external ports ",seams," failures ",failures)
	quit(int(failures>0))
