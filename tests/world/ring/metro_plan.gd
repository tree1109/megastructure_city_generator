extends SceneTree
## Lines below the streets: the same from every window, clear of the cores,
## with stations on straight track in whole bays that no other line cuts.
const Plan := preload("res://scripts/world/ring/metro_plan.gd")
const Towns := Plan.Towns
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<20: printerr("FAIL: ",label)


func _initialize() -> void:
	for place: Array in [[114514,2004992,-489472],[61223,2359296,-131072],[114514,-97280,60416]]: examine(place[0],place[1]>>8,place[2]>>8)
	print("Metro plan failures: ",failures)
	quit(int(failures>0))


func examine(value: int,x: int,z: int) -> void:
	var world := Plan.Volume.Ring.new(value)
	var plan := Plan.new(world,Towns.new(world))
	var window := Rect2i(x-8,z-8,16,16)
	var t := Time.get_ticks_msec()
	plan.stops(window)
	print("Seed ",value,": ",plan.lines(window).size()," lines and ",plan.stops(window).size()," stations in the window, ",Time.get_ticks_msec()-t," ms")
	var area := window.grow(24)
	var all := plan.lines(area)
	var km := 0.
	var over := 0
	var least := 99
	var unbuilt := 0
	for l in all:
		var e := plan.extent(l)
		if e.x<0:
			unbuilt += 1
			continue
		least = mini(least,l.stops.size())
		km += Plan._length(l,e.x,e.y)/1000.
		for i in range(1,l.bays.size()):
			var d := l.bays[i]-l.bays[i-1]
			check(maxi(absi(d.x),absi(d.y))==1,"Step by step")
			if d.x and d.y: check(not Towns.core_corner(maxi(l.bays[i].x,l.bays[i-1].x),maxi(l.bays[i].y,l.bays[i-1].y)),"Beside the cores")
			over += int(not plan.towns.whole(l.bays[i],l.level))
	var stops := plan.stops(area)
	var hubs := 0
	var shared := 0
	for s in stops:
		hubs += int(s.hub)
		shared += int(s.lines.size()>1)
		check(plan.towns.whole(s.at,s.level),"A station has a slab")
	var levels := {}
	for l in all: levels[l.level] = levels.get(l.level,0)+1
	print("  region: ",all.size()," lines, ",snappedf(km,.1)," km, ",stops.size()," stations, ",hubs," at centres, ",shared," shared, ",over," bays in the open, levels ",levels,", centres ",plan.towns.near(area).size(),", fewest stops ",least,", never built ",unbuilt)
	check(unbuilt*8<all.size(),"Most lines are built")
	var dives := 0
	for l in all: for p in l.bays: dives += int(plan.dips(p,l.level,all)>=0)
	print("  passages below another line ",dives)
	var other := Plan.new(world,Towns.new(world))
	other.stops(Rect2i(x+10,z+6,12,12))
	other.stops(Rect2i(x-22,z-14,12,12))
	var again := {}
	for l in other.lines(area): again[l.id] = l.bays
	check(again.size()==all.size(),"As many lines")
	for l in all: check(again.get(l.id)==l.bays,"The same line")
	var names := {}
	for s in other.stops(area): names[[s.at,s.level]] = [s.x,s.hub,s.lines.size()]
	check(names.size()==stops.size(),"As many stations")
	for s in stops: check(names.get([s.at,s.level])==[s.x,s.hub,s.lines.size()],"The same station")
	for one in stops:
		if not window.has_point(one.at): continue
		var seen := plan.stops(Rect2i(one.at,Vector2i.ONE))
		check(seen.any(func(s: Plan.Stop) -> bool: return s.id==one.id),"A station seen from its own bay")
