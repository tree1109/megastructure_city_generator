extends SceneTree
## The elevated roads of real windows: whole from end to end, clear of columns,
## buildings and trunks, on piers off the crossings, and every gate comes down.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Ways := preload("res://scripts/world/ring/expressways.gd")
const V := Ways.V
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const View := preload("res://scripts/world/view/expressway_view.gd")
const Closure := preload("res://scripts/world/view/road_closure.gd")
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void:
	for place: Array in [[114514,2004992,-489472],[61223,2359296,-131072],[61223,2355200,-131072]]: examine(place)
	print("Expressway failures: ",failures)
	quit(int(failures>0))


func examine(place: Array) -> void:
	var t := Time.get_ticks_msec()
	var city: V = null
	var history = Arrival.generate(place[0],place[1],place[2]).history
	city = history.city.plan.volume
	print(place," made in ",Time.get_ticks_msec()-t," ms")
	var ways: Ways = history.city.viaducts.ways
	var levels := {}
	var ramps := 0
	var metres := 0.
	var piers := 0
	for way in ways.list:
		levels[way.level] = true
		ramps += int(way.ramp)
		metres += way.length()
		piers += way.piers.size()
		if way.ramp:
			var foot := way.points[-1]
			check(absf(foot.y-way.level)<.01,"Ramp reaches the street")
			check(absf(way.points[0].y-way.level-Ways.RISE)<.01,"Ramp leaves the road")
		var s := 0.
		while s<way.length():
			var p := way.at(s)
			s += 8.
			if p.x<0. or p.z<0. or p.x>V.SPAN or p.z>V.SPAN: continue
			var bay := Vector2i(floori(p.x/V.BAY),floori(p.z/V.BAY))
			for c: Vector2i in V.CORNERS:
				var at := Vector2(bay+c)*V.BAY
				var gap := at.distance_to(Vector2(p.x,p.z))-way.half
				if city.cores.has(bay+c): check(gap>V.Core.RADIUS+4.,"Core %.1f m away"%gap)
				elif city.posts.has(bay+c): check(gap>20.,"Column %.1f m away"%gap)
			if s>16. and s<way.length()-16. and way.half>Ways.SLIP: check(city.trunks.ceiling(Rect2(p.x,p.z,0,0).grow(way.half),way.level)>=V.UNDERSIDE+60.,"Trunk overhead")
		for post in way.piers:
			var p := way.at(post)
			for site in history.city.sites:
				if site.key.y==way.level and site.bounds.grow(1.5).has_point(Vector3(p.x,way.level+2.,p.z)): check(false,"Pier in a building")
	for site in history.city.sites:
		for part in site.parts:
			var low := ways.ceiling(Rect2(part.position.x,part.position.z,part.size.x,part.size.z),site.key.y)
			check(part.position.y+part.size.y-site.key.y<=low,"Building below the road: %.1f of %.1f"%[part.end.y-site.key.y,low])
	# The same roads and piers from the next window, wherever both know them.
	var other := V.new(V.Ring.new(place[0]),city.x+2048,city.z)
	var next := Ways.new(other)
	var seen := {}
	for way in next.list: for post in way.piers:
		var p := way.at(post)
		seen[Vector3i(((p+Vector3(2048.,0.,0.))/2.).round())] = true
	var known := 0
	for way in ways.list:
		for post in way.piers:
			var p := way.at(post)
			if p.x<2100. or p.x>4050. or p.z<0. or p.z>4096.: continue
			known += 1
			check(seen.has(Vector3i((p/2.).round())),"Pier missing from the next window at %s"%p)
	var lost := 0
	for way in ways.list: for i in way.points.size()-1: lost += int(ways.lost(way,(way.run[i]+way.run[i+1])*.5))
	print("  shared piers ",known," lost pieces ",lost," masts ",ways.masts.size()," edges ",Closure.edges(history.city.viaducts,null).size())
	for v in history.city.viaducts.list:
		for way in ways.list:
			for i in way.points.size()-1:
				if absf(way.points[i].y-v.low())<60. and Geometry2D.segment_intersects_segment(v.a,v.b,Vector2(way.points[i].x,way.points[i].z),Vector2(way.points[i+1].x,way.points[i+1].z))!=null: check(false,"Meets a bridge between two structures")
	# No pier over an opening in its deck.
	for key: Vector3i in history.city.plan.parcels:
		var stands := ways.stands(key)
		if stands.is_empty(): continue
		for after: bool in [false,true]:
			if after and history.fallen.has(key): continue
			for hole in Terrace.new(history.city,key,history if after else null).openings: for p in stands: check(not hole.contains(p,2.),"Pier over an opening at %s"%p)
	# A far tier leaves parts out and moves none. Nothing solid is left to it.
	var drawn := 0
	for i in V.SIDE:
		for k in V.SIDE:
			for after: bool in [false,true]:
				var tiers := [{},{}]
				for n in 2: View.new(ways,Vector2i(i,k),after,n==0,func(a: Vector3,b: Vector3,w: float,h: float,_ink: String,_finish: int,solid: bool): tiers[n][[a,b,w,h]] = solid)
				drawn += tiers[1].size()
				check(tiers[0].has_all(tiers[1].keys()),"A far part that is not there near by")
				for part in tiers[0]: check(not tiers[0][part] or tiers[1].has(part),"A solid part that is missing far away")
	print("  parts ",drawn)
	print("  ways ",ways.list.size()," levels ",levels.keys()," km ",snappedf(metres/1000.,.1)," ramps ",ramps," gates without ",ways.closed," piers ",piers," sites ",history.city.sites.size()," works ",city.factories.lots.size())
	for way in ways.list: if way.ramp: print("   ramp ",way.level," top ",way.points[0]," foot ",way.points[-1]) 
