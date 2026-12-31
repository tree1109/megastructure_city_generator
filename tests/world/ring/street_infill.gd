extends SceneTree
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
var failures := 0
var samples := 0
var total := 0
var peak := 0
var alleys := 0
var ends := {}
var pairs := 0
var seams := 0
var edited := {}
var max_key: Vector3i
var buckets := [Vector2i.ZERO,Vector2i.ZERO,Vector2i.ZERO]


func check(ok: bool, text: String) -> void:
	if ok: return
	if failures<8: printerr(text)
	failures += 1


func validate(net: Plan.Routes, after: bool) -> void:
	var deck := net.deck
	var k := deck.key
	var parcel := deck.history.city.plan.parcels[k]
	var plan := Plan.new(net,after)
	if edited.size()<2 and plan.blocks:
		Plan.Pools.apply("housing",[0,0,1,0,0])
		Plan.Pools.apply("retail",[0,1,0,0,0])
		var forced := Plan.new(net,after)
		for pool in ["housing","retail"]: Plan.Pools.apply(pool,Plan.Pools.POOLS[pool].weights)
		check(forced.blocks.size()==plan.blocks.size(),"Changing frontage shifted parcels")
		for i in mini(forced.blocks.size(),plan.blocks.size()):
			var block := forced.blocks[i]
			check(block.box==plan.blocks[i].box,"Changing frontage moved a building")
			if block.style==Plan.FLATS:
				edited.housing = true
				check(block.variant==2,"Housing override")
			if block.style in [Plan.SHOP,Plan.ARCADE]:
				edited.retail = true
				var wide := absf(block.front.cross(Vector3.UP).dot(block.box.size))>7.
				check(block.variant==1 and (block.style==Plan.ARCADE)==wide,"Arcade width limit")
	if (after and deck.record.broken) or parcel.kind in [Plan.Zones.NATURE,Plan.Zones.RESERVE] or deck.roads.is_empty():
		check(plan.blocks.is_empty() and plan.streets.is_empty(),"Forbidden development "+str(k))
		return
	for street in plan.streets:
		if street.port.is_empty(): continue
		var dir := (street.b-street.a).normalized()
		var other := k+Vector3i(dir)
		check(not after or not deck.history.fallen.has(other),"Port to fallen deck")
		if not deck.history.city.plan.parcels.has(other):
			seams += 1
			continue
		var id := str(after)+street.port
		if ends.has(id):
			var opposite: Plan.Street = ends[id]
			check(street.b==opposite.b and street.width==opposite.width and dir==(opposite.a-opposite.b).normalized(),"Misaligned "+id)
			ends.erase(id)
			pairs += 1
		else: ends[id] = street
	if plan.density==0.: return
	samples += 1
	var count := plan.blocks.size()
	var index := 0 if plan.density<.52 else (1 if plan.density<.7 else 2)
	buckets[index] += Vector2i(1,count)
	total += count
	if after and count>peak:
		peak = count
		max_key = k
	var terrace := Terrace.new(deck.history.city,k,deck.history if after else null,false)
	for street in plan.streets:
		if street.width<4.: alleys += 1
		for plot in deck.plots:
			var b := plot.site.bounds
			check(not Rect2(b.position.x,b.position.z,b.size.x,b.size.z).intersects(street.bounds()),"Lane in main building "+str(k))
	for i in count:
		var unit := plan.blocks[i]
		check(parcel.uses.has(unit.use_id),"Frontage outside local use mix")
		match unit.use_id:
			Plan.Zones.TRADE: check(unit.style in [Plan.SHOP,Plan.ARCADE],"Retail frontage")
			Plan.Zones.LIGHT: check(unit.style==Plan.GARAGE,"Workshop frontage")
			Plan.Zones.LOGISTICS: check(unit.style==Plan.DEPOT,"Warehouse frontage")
			Plan.Zones.INDUSTRY: check(unit.style==Plan.SHED,"Works frontage")
		var b := plan.blocks[i].box
		var area := Rect2(b.position.x,b.position.z,b.size.x,b.size.z)
		for j in 4:
			var p := area.position+area.size*Vector2(j&1,j>>1)
			check(Geometry2D.is_point_in_polygon(p,terrace.plan),"Unsupported "+str(k))
		for plot in deck.plots:
			check(not plot.site.bounds.intersects(b) and not plot.approach.intersects(area),"Blocks main site "+str(k))
		for j in i:
			check(not plan.blocks[j].box.intersects(b),"Overlapping lots "+str(k))
		for s in plan.streets:
			check(not s.bounds().intersects(area),"Occupied alley %s %s %s"%[k,s.bounds(),area])
		for link in net.bridges:
			check(not b.grow(1.25).intersects_segment(link.a.door,link.b.door) is Vector3,"Bridge clearance "+str(k))
		for tower in net.towers:
			var apron := 1 if tower.lo==k else tower.path.size()-2
			var hub := 0 if tower.lo==k else tower.path.size()-1
			check(b.grow(3.).intersects_segment(tower.path[hub],tower.path[apron])==null,"Tower approach "+str(k))


func check_roofs() -> void:
	var foot := Vector3(112.,368.,59.)
	for style in [Plan.SHOP,Plan.FLATS,Plan.ARCADE,Plan.SHED,Plan.GARAGE,Plan.DEPOT]:
		for floors: int in [1,3]:
			var bay := Bay.new()
			bay.add_child(bay.solids)
			var size := Vector3(10.,floors*3.8,12.)
			var b := Basis(Vector3.UP,.48 if floors==3 else 0.)
			Bay.StreetView.building(bay,foot,b,size,style,floors,1)
			var top := foot.y+size.y
			var faces := 0
			for t in bay.geometry:
				if is_equal_approx(t.origin.y+t.basis.y.length()*.5,top): faces += 1
			var hulls := 0
			for collider in bay.solids.get_children():
				var span: Vector3 = collider.shape.size
				if is_equal_approx(collider.position.y+span.y*.5,top) and span.x==size.x and span.z==size.z:
					hulls += 1
			var label := "style %d, %d storeys"%[style,floors]
			check(faces==1,"Expected one roof surface, got %d for %s"%[faces,label])
			check(hulls==1,"Roof collision must match lot height and footprint for "+label)
			bay.free()


func _initialize() -> void:
	check_roofs()
	check(Plan.demand(.7,.9,false)>Plan.demand(.7,.2,false),"Access affects infill")
	check(Plan.demand(.9,.6,false)>Plan.demand(.2,.6,false),"Development affects infill")
	var history: Arrival.History = Arrival.generate(61223,2361344,-129024).history
	for k in history.city.plan.parcels:
		var net := Plan.Routes.new(Plan.Space.new(history,k))
		validate(net,true)
		validate(net,false)
	print("Lots ",total," / bays ",samples," peak ",peak," at ",max_key," alleys ",alleys," density [bays,lots] ",buckets)
	check(peak>=12 and alleys>0,"Missing dense streets")
	check(edited.size()==2,"Missing frontage tests")
	print("Connected street pairs ",pairs," open boundary ports ",seams," unmatched ",ends.size())
	check(ends.is_empty() and pairs>0 and seams>0,"Unpaired streets")
	print("Street infill failures: ",failures)
	quit(int(failures>0))
