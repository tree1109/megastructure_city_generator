extends SceneTree
## Service lifts remain reachable over standing streets and through old quarters.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Lifts := preload("res://scripts/world/ring/lift_routes.gd")
const Grown := preload("res://scripts/world/ring/grown_streets.gd")
const SITES := [[61223,2362368,-129024],[61223,5437440,415744],[7,5376000,-1468416]]
var failures := 0


func check(ok: bool, what: String) -> void:
	if ok: return
	failures += 1
	push_error(what)


func _initialize() -> void:
	var usual := Grown.enabled()
	for on: bool in [false,true]:
		Grown.enable(on)
		for site in SITES: _plan(site,on)
	Grown.enable(false)
	_direct_routes()
	Grown.enable(usual)
	check(Lifts.label(84.)=="80 m" and Lifts.label(1430.)=="1.4 km","Readable distances")
	print("Lift route failures: ",failures)
	quit(int(failures>0))


func _plan(site: Array,on: bool) -> void:
	var history: Arrival.History = Arrival.generate(site[0],site[1],site[2]).history
	var city := history.city
	var start := Time.get_ticks_usec()
	var lifts := Lifts.new(history)
	var took := (Time.get_ticks_usec()-start)/1000.
	var streets := {}
	for link in history.networks[0].edges:
		streets[[link.a,link.b]] = true
		streets[[link.b,link.a]] = true
	var longest := 0.
	var guessed := 0
	for key in lifts.metres:
		var at: Vector3i = key
		var walked := 0.
		var rough := false
		while lifts.next[at]!=at and walked<lifts.metres[key]:
			var to: Vector3i = lifts.next[at]
			check(to.y==at.y and streets.has([at,to]),"A standing street on the same level")
			var open: bool = to-at in city.street_arms.get(at,[]) and at-to in city.street_arms.get(to,[])
			check(open or on and city.grown.field_at(at,Vector2i(1,1))!=null or city.grown.field_at(at,Vector2i(-1,-1))!=null,"Only old quarters replace a street")
			walked += Lifts.BAY*(1. if open else Lifts.WINDING)
			rough = rough or not open
			at = to
		check(lifts.doors.has(at),"The arrows end at a landing")
		if not lifts.doors.has(at): continue
		var last := lifts.doors[at].distance_to(Lifts.middle(at))
		if Lifts._field(city,at,lifts.doors[at]):
			last *= Lifts.WINDING
			rough = true
		walked += last
		check(absf(walked-lifts.metres[key])<.1,"The distance is the length of the way")
		check(lifts.toward(at)==lifts.doors[at],"The last arrow points at the landing")
		check(history.decks.has(at) and not history.fallen.has(at),"The landing is on a standing deck")
		check(lifts._rough(city,key)==rough and (on or not rough),"Estimates are called so")
		guessed += int(rough)
		longest = maxf(longest,walked)
	check(lifts.doors.size()>5,"Lifts found")
	print("%s old quarters %s: %d landings, %d of %d bays have a way, longest %s, %d estimated, %.1f ms"%[site,on,lifts.doors.size(),lifts.metres.size(),history.networks[0].adjacency.size(),Lifts.label(longest),guessed,took])
	if on: _winding(site,history,lifts)


# Where a route enters an old quarter, its heading follows the first street.
func _winding(site: Array,history: Arrival.History,lifts: Lifts) -> void:
	var city := history.city
	var keys := lifts.metres.keys().filter(func(key: Vector3i) -> bool:
		if city.street_arms.get(key,[]).is_empty(): return false
		return Lifts._field(city,key,lifts.doors[key])!=null if lifts.next[key]==key else not Lifts.straight(city,key,lifts.next[key]))
	keys.sort()
	var picked := []
	for i in range(0,keys.size(),maxi(1,keys.size()/10)): picked.append(keys[i])
	var most := 0.
	var least := INF
	for key: Vector3i in picked:
		var way := lifts.way(city,key,Lifts.middle(key)+Vector3(0,0,20))
		check(way.heading.length()>1. and way.heading.length()<=30.01 and way.heading.y==0.,"Along the first street: %s"%way.heading)
		var ratio := way.length/lifts.metres[key]
		most = maxf(most,ratio)
		least = minf(least,ratio)
		check(ratio>.55 and ratio<2.6,"%s %s: %d m against an estimate of %d m"%[site,key,way.length,lifts.metres[key]])
	print("  %d junctions beside old quarters, %d followed, %.2f to %.2f of the estimate"%[keys.size(),picked.size(),least,most])
	_corners(history,lifts)


# Routes from within a lane can reach a nearby landing directly.
func _corners(history: Arrival.History,lifts: Lifts) -> void:
	var city := history.city
	var samples := 0
	var direct := 0
	for field in city.grown.fields.values():
		if samples>400: break
		var doors := lifts.doors.keys().filter(func(at: Vector3i) -> bool: return at.y==field.key.y and Lifts._field(city,at,lifts.doors[at])==field)
		if doors.is_empty(): continue
		var walk = city.grown.weave(city,field).walk
		var gone: Dictionary = walk.gone(history,field)
		for i in range(0,walk.points.size(),9):
			var p: Vector2 = walk.points[i]
			var key := Vector3i(floori(p.x/Lifts.BAY),field.key.y,floori(p.y/Lifts.BAY))
			if history.fallen.has(key) or not lifts.metres.has(key): continue
			var at := Vector3(p.x,key.y,p.y)
			if Lifts._field(city,key,at)!=field: continue # On the arterial around it.
			var way := lifts.between(city,key,at)
			samples += 1
			for bay: Vector3i in doors:
				var line: PackedVector2Array = walk.path(p,Vector2(lifts.doors[bay].x,lifts.doors[bay].z),gone)
				if line.is_empty(): continue
				check(way.length<=Lifts.Walk.metres(line)+.1,"%s: %d m, but %d m to a landing"%[at,way.length,Lifts.Walk.metres(line)])
				direct += int(way.length>Lifts.Walk.metres(line)-.1)
	check(direct>0,"Routes near a landing")
	print("  %d places on lanes, %d with a landing in their quarter ahead"%[samples,direct])


# Keep testing the direction and distance data independently of street furniture.
func _direct_routes() -> void:
	var history: Arrival.History = Arrival.generate(SITES[0][0],SITES[0][1],SITES[0][2]).history
	var lifts := Lifts.new(history)
	var seen := 0
	for key: Vector3i in lifts.metres:
		if lifts.next[key]==key: continue
		var direction := Vector3(lifts.next[key]-key).normalized()
		var way := lifts.way(history.city,key,Lifts.middle(key)+direction*20.)
		check(way.heading.normalized().is_equal_approx(direction),"Head toward the next junction")
		check(is_equal_approx(way.length,lifts.metres[key]),"Use the verified distance")
		seen += 1
		if seen==12: break
	check(seen==12,"Direct lift routes checked")
