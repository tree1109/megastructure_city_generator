extends "res://tests/world/ring/park.gd"
## The parks that park_survey.gd draws: each of them passes the checks of the
## first one, lies on whole decks that are free, and comes out the same again.
const Survey := preload("res://scripts/world/ring/park_survey.gd")
const WINDOWS := [[114514,-96256,59392],[61223,2358656,-131200],[114514,2004992,-489472]]


func _initialize() -> void:
	var only := OS.get_cmdline_user_args() # Numbers of windows, all without any.
	var count := 0
	for n in WINDOWS.size():
		if not only.is_empty() and str(n) not in only: continue
		var w: Array = WINDOWS[n]
		var chunk := Arrival.Ring.Chunk.new(w[0],w[1],w[2],V.SPAN)
		var h: Arrival.History = Arrival.generate(w[0],chunk.center_x(),chunk.center_z()).history
		var v := h.city.plan.volume
		var before := v.parks.duplicate()
		var sites := {}
		for key in v.parks: sites[v.parks[key]] = true
		_decks(h)
		var again := Survey.new(h)
		check(again.parks.size()==sites.size(),"Another number of parks")
		var fresh := {}
		for site in again.parks: fresh[site.bays[0]+Vector2i(0,site.level*100)] = site
		for i: int in sites:
			var site := Site.of(i)
			check(str(fresh[site.bays[0]+Vector2i(0,site.level*100)])==str(site),"%s came out different"%site.name)
			var plan: Plan = Plan.of(i)
			count += 1
			_joints(plan)
			_water(plan)
			_ways(plan)
			_places(plan)
		Survey.open(h)
		check(v.parks==before,"Other numbers for the same parks")
	check(count>12 or not only.is_empty(),"Only %d parks"%count)
	print("PARKS ","FAIL %d"%failures if failures else "OK"," ",count)
	quit(1 if failures else 0)


func _decks(h: Arrival.History) -> void:
	var city := h.city
	var v := city.plan.volume
	for key: Vector3i in v.parks:
		check(city.plan.parcels[key].kind==city.Plan.NATURE and not h.fallen.has(key) and not v.is_partial(key),"%s has no whole planted slab"%key)
		check(city.special.get(key,[]).is_empty() and not v.factories.holds(key) and not city.street_arms.has(key),"%s is taken"%key)
		var box := Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.)
		check(not city.viaducts.fills(box,key.y-Site.DEPTH-2.,key.y+4.),"Tunnels or roads in the soil of %s"%key)
		# The road along the outer edge stays on the pavement.
		var site := Site.of(v.parks[key])
		for s in city.edge_roads.pieces.get(key,[]):
			var p := Vector2(s.a.x+s.b.x,s.a.z+s.b.z)*.5
			check(site.shelves.any(func(c: Array) -> bool: return (p-c[2]).dot(c[4])<-s.half),"A road over the soil of %s"%key)


func _places(plan: Plan) -> void:
	var g := {}
	for place in plan.places:
		var c := plan.bay_at(place.at)
		check(plan.cells.has(c),"%s: %s outside"%[plan.site.name,place.kind])
		if not plan.cells.has(c) or place.kind in ["dock","drain","pump"]: continue
		var ground: Plan.Ground = plan.ground(c)
		var r := Plan.size_of(place.kind)
		check(ground.read(ground.wet,place.at)>r-1.,"%s: %s in the water"%[plan.site.name,place.kind])
		for way in plan.ways:
			if way.kind!=Plan.ROAD: continue
			for p in way.p: check(p.distance_to(place.at)>r*.7,"%s: a road through the %s"%[plan.site.name,place.kind])
