extends SceneTree
## Openings, doors and cracks decide how much winter reaches a room.
const Climate := preload("res://scripts/world/ring/room_climate.gd")
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Plan := Climate.Plan
const City := Climate.City
const NIGHT := {"temperature":-11.,"wind":Vector3(7,0,0),"humidity":.8,"precipitation":.6,"kind":"snow"}
const MEAN := -4.
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<12: printerr(label)
	failures += 1


func _initialize() -> void:
	var history: Arrival.History = Arrival.generate(61223,2361344,-129024).history
	var rooms := {}
	var leaks := 0
	var total := 0
	for site in history.city.sites:
		if history.fallen.has(site.key) or rooms.get(site.kind,[]).size()>30: continue
		var net := Plan.Routes.new(Plan.Space.new(history,site.key))
		for i in net.deck.plots.size():
			var plot := net.deck.plots[i]
			if plot.site!=site: continue
			for level in mini(2,plot.floors.size()):
				var plan := Plan.new(net,i,level,true)
				var side := Vector3(plot.across.x,0,plot.across.y)
				var front := Vector3(plot.direction.x,0,plot.direction.y)
				var frame := Transform3D(Basis(side,Vector3.UP,front),Vector3(plot.entrance.x,plan.floor_data.y,plot.entrance.y))
				var zones := Climate.zones(plan,frame,.4)
				check(zones.size()==plan.rooms.size()+1 and zones[-1].passage,"One zone per room and the passages")
				for j in plan.rooms.size():
					var c := plan.rooms[j].area.get_center()
					var inside := frame*Vector3(c.x,1.,c.y)
					check(zones[j].has(inside) and zones[-1].has(inside) and not zones[j].has(inside+Vector3.UP*30.),"Room bounds")
					rooms.get_or_add(site.kind,[]).append(zones[j])
					total += 1
					leaks += int(zones[j].leak>0.)
				if level==0: check(zones[-1].gap()>=plan.floor_data.width*2.,"Street entrance is an opening")
	check(leaks>total*.1 and leaks<total*.6,"Some worn rooms leak")
	for kind in rooms:
		var gaps: Array = rooms[kind].map(func(z): return z.gap())
		if kind==City.WORKS or kind>=City.MARKET: check(gaps.max()==0.,"Solid walls %s"%City.IDS[kind])
		if kind==City.HOUSING: check(gaps.min()>1.,"Homes have broken windows")
		var z: Climate.Zone = rooms[kind][0]
		var a := Climate.sample(z,NIGHT,MEAN)
		print(City.IDS[kind]," gap %.1f / %.0f m2  share %.2f  %.1f C  wind %.1f  "%[z.gap(),z.area.get_area(),a.share,a.temperature,a.wind.length()],Climate.describe(a))
	var shut: Climate.Zone = rooms[City.WORKS][0]
	var windy: Climate.Zone = rooms[City.HOUSING][0]
	var closed := Climate.sample(shut,NIGHT,MEAN)
	var ajar := Climate.sample(shut,NIGHT,MEAN,true)
	var home := Climate.sample(windy,NIGHT,MEAN)
	check(closed.temperature>-6. and closed.wind.length()<.5,"Sealed room is mild and still")
	check(ajar.temperature<closed.temperature and ajar.wind.length()>closed.wind.length(),"Shut the door")
	check(home.temperature<closed.temperature and home.wind.length()>closed.wind.length(),"Windows let winter in")
	check(closed.precipitation==0. and closed.kind=="clear","Snow stays outside")
	# The same window is worse when the wind blows against it.
	var o: Vector3 = windy.openings[0]
	check(Climate.draught(windy,Vector3(-o.x,0,-o.y)*7.,false)>Climate.draught(windy,Vector3(o.x,0,o.y)*7.,false),"Windward side")
	var noon := NIGHT.duplicate()
	noon.temperature = 2.
	check(Climate.sample(shut,noon,MEAN).temperature<2.,"Concrete stays cool at noon")
	var storm := {"temperature":9.,"wind":Vector3(9,0,0),"humidity":.95,"precipitation":.8,"kind":"rain"}
	shut.leak = .5
	var drip := Climate.sample(shut,storm,6.)
	check(drip.kind=="rain" and drip.precipitation>.3 and Climate.describe(drip).contains("漏水"),"Rain finds the cracks")
	shut.leak = 0.
	check(Climate.sample(shut,storm,6.).precipitation==0.,"Sound ceiling")
	_repairs(storm)
	print("Room climate failures: ",failures)
	quit(int(failures>0))


func _repairs(storm: Dictionary) -> void:
	var zone := Climate.Zone.new()
	zone.area = Rect2(0,0,6,5)
	zone.openings.append(Vector3(-1,0,4.))
	zone.windows.append(AABB(Vector3(0,1,1),Vector3(0,2,2)))
	zone.leak = .35
	var patched := Climate.Repair.LEAK
	var covered := Climate.Repair.WINDOWS
	var full := patched | covered | Climate.Repair.DOOR
	var windy := Climate.sample(zone,storm,6.,false,patched)
	check(windy.precipitation>0. and windy.leak==0. and Climate.describe(windy).contains("飄雨"),"Patching alone leaves wind-driven rain")
	var lee := storm.duplicate()
	lee.wind = -storm.wind
	check(Climate.sample(zone,lee,6.,false,patched).precipitation==0.,"A leeward window stays dry")
	var dry := Climate.sample(zone,storm,6.,false,full)
	check(dry.precipitation==0. and dry.share<.04 and dry.wind.length()<windy.wind.length(),"All repairs seal a closed room")
	check(Climate.sample(zone,storm,6.,true,full).share>dry.share,"Open repaired door")
	var hot := storm.duplicate()
	hot.temperature = 32.
	check(Climate.sample(zone,hot,14.,false,full).temperature<Climate.sample(zone,hot,14.).temperature,"Insulation keeps a hot afternoon cooler")
	check(Climate.sample(zone,storm,6.).precipitation>windy.precipitation,"Sampling never changes the source room")
	zone.openings.insert(0,Vector3(0,1,3.))
	check(Climate.draught(zone,storm.wind,false,full)>dry.share,"Boards never block a portal")
