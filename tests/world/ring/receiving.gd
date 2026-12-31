extends SceneTree
## Receiving substations: one on every large structure, on whole bays under open
## sky, clear of columns, streets and buildings, the same from every window.
## The repair goes step by step, and the columns of the structure follow.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const V := Arrival.Volume
const Plans := V.Factories.Receiving
const Station := V.Factories.Station
const Grid := preload("res://scripts/world/ring/service_grid.gd")
const State := preload("res://scripts/world/ring/receiving_state.gd")
var failures := 0


func check(value: bool,message: String) -> void:
	if value: return
	failures += 1
	if failures<20: push_error("FAILED "+message)


func _initialize() -> void:
	_siting()
	var known := {}
	var shared := 0
	for place: Array in [[2394752,-186496],[2394752,-188416],[2447616,-192512]]:
		var h: Arrival.History = Arrival.generate(114514,place[0],place[1]).history
		var v := h.city.plan.volume
		var low := Vector2i((v.x>>8)-(V.SIDE>>1),(v.z>>8)-(V.SIDE>>1))
		var found := 0
		for lot in v.factories.lots:
			if not lot.airport is Station: continue
			found += 1
			_field(h,lot)
			for bay: Vector2i in lot.airport.pieces:
				var world := Vector3i(bay.x+low.x,int(lot.y),bay.y+low.y)
				var sign: Array = lot.airport.pieces[bay].map(func(p): return [(p.frame.origin-Vector3(bay.x,0,bay.y)*256.+Vector3.ONE*.013).snappedf(.1),p.size.snappedf(.1),p.ink])
				if known.has(world):
					shared += 1
					check(known[world]==sign,"Same station from another window at %s"%world)
				known[world] = sign
		check(found>0,"A station near %s"%[place])
		_supply(h)
	check(shared>=9,"Windows share a station")
	_repair()
	print("Shared bays ",shared)
	print("Receiving failures: ",failures)
	quit(int(failures>0))


func _siting() -> void:
	var states := [0,0,0]
	var large := 0
	var edges := 0
	for seed_value in [61223,114514]:
		var region := V.Routes.Urban.new(V.Ring.new(seed_value))
		for j in range(-14,0,4):
			for i in range(143,149):
				for plan: Plans.Plate.Structure in region.structures(i,j):
					plan.engineer(region.world)
					var site := Plans.of(plan,region)
					if plan.scale<Plans.Plate.LARGE:
						check(site==null,"None on a small structure")
						continue
					large += 1
					if not site: continue
					states[site.state] += 1
					var r := site.bays()
					for s in plan.storeys:
						for k in range(r.position.y,r.end.y):
							for n in range(r.position.x,r.end.x):
								var inside := s.contains(Vector2(n+.5,k+.5))
								if s.y==site.y: check(inside,"Whole deck below the station")
								elif s.y>site.y: check(not inside,"Open sky above the station")
					var strip := Plans.Runways.of(plan,region)
					if strip and site.y>=strip.y: check(not strip.airspace().intersects(r),"Clear of the runway")
					# The street lies between the outer middles of the bays and the column.
					check(site.core.y==(r.end.y if site.north else r.position.y),"Column across the street")
					check(posmod(plan.anchor.y+site.core.y,4)==2,"Column on its survey line")
					edges += 1
	print("Large structures ",large," stations by state ",states)
	check(edges>large*.9 and states.min()>0,"Nearly every large structure has one, in every state")


func _field(h: Arrival.History,lot) -> void:
	var v := h.city.plan.volume
	var body: Rect2 = lot.rect.grow(-Station.MARGIN)
	for key in v.cores:
		var p := Vector2(key*V.BAY)
		check(p.distance_to(p.clamp(body.position,body.end))>V.Core.OUTER+10.,"Clear of core %s"%key)
	for corner in v.posts:
		var box: AABB = v.posts[corner].box
		if box.end.y>lot.y+1.: check(not body.intersects(Rect2(box.position.x,box.position.z,box.size.x,box.size.z)),"No column in the yard")
	for site in h.city.sites:
		if site.key.y==int(lot.y): check(not body.intersects(Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z)),"No building in the yard")
	for net in h.networks.values() if h.networks is Dictionary else h.networks:
		for edge in net.edges:
			for i in edge.points.size()-1:
				var mid: Vector3 = (edge.points[i]+edge.points[i+1])*.5
				if absf(mid.y-lot.y)<8.: check(not body.has_point(Vector2(mid.x,mid.z)),"No street through the yard")
	var solid := {}
	for bay: Vector2i in lot.airport.pieces:
		if Rect2i(0,0,V.SIDE,V.SIDE).has_point(bay): check(not h.fallen.has(Vector3i(bay.x,int(lot.y),bay.y)),"A tended deck still stands")
		for part in lot.airport.pieces[bay]:
			check(part.frame.is_finite() and part.frame.basis.determinant()>0. and part.size[part.size.min_axis_index()]>0.,"Sound part")
			var top: float = part.frame.origin.y+(absf(part.frame.basis.x.y)*part.size.x+absf(part.frame.basis.y.y)*part.size.y+absf(part.frame.basis.z.y)*part.size.z)*.5
			check(top<lot.y+lot.airport.height,"Below its own height")
			check(body.grow(4.).has_point(Vector2(part.frame.origin.x,part.frame.origin.z)),"Inside the fence")
	# Ways on foot through the gate into both halls and the control room.
	var to: Transform3D = lot.airport.frame().affine_inverse()
	for bay: Vector2i in lot.airport.pieces:
		for part in lot.airport.pieces[bay]:
			if not part.solid: continue
			var box: AABB = to*(part.frame*AABB(-part.size*.5,part.size))
			if box.position.y>2.2 or box.end.y<.3: continue
			for way: Array in WAYS:
				check(not box.intersects(AABB(Vector3(minf(way[0].x,way[1].x)-.6,.3,minf(way[0].y,way[1].y)-.6),Vector3(absf(way[0].x-way[1].x)+1.2,1.9,absf(way[0].y-way[1].y)+1.2))),"Way %s is clear of %s"%[way,box])


const WAYS := [[Vector2(3,222),Vector2(3,206)],[Vector2(3,206),Vector2(140,206)],[Vector2(140,206),Vector2(140,80)],[Vector2(140,80),Vector2(-83,80)],[Vector2(-83,80),Vector2(-83,92)],
	[Vector2(0,80),Vector2(0,104)],[Vector2(0,80),Vector2(0,24)],[Vector2(-23,24),Vector2(23,24)],[Vector2(-23,24),Vector2(-23,34)],[Vector2(23,24),Vector2(23,34)]]


# Every column with a landing in the structure hangs on its station.
func _supply(h: Arrival.History) -> void:
	var state := State.new()
	var alone := Grid.new(h,true,{})
	var grid := Grid.new(h,true,{},state)
	check(alone.trunks.is_empty() and not grid.trunks.is_empty(),"Columns know their station")
	var sites := {}
	for c in grid.trunks:
		for site in grid.trunks[c]: sites[site] = true
	for on: bool in [false,true]:
		for site in sites: state.changes[site.id] = {"engine":false,"spare":false,"fitted":on,"closed":on}
		grid.rebuild()
		var worse := 0
		var more := 0
		for c in grid.feeds:
			if on and grid.fed(c) and not grid.broken(Grid.E,grid.feeds[c]): check(grid.mains(c),"Trunk line reaches column %s"%c)
			worse += int(alone.mains(c) and not grid.mains(c))
			more += int(grid.mains(c) and not alone.mains(c))
		check(worse==0,"Local stations are never worse off")
		if not on: check(more==0 and grid.spare==alone.spare,"Without the trunk line nothing changes")
		else: print("Columns ",grid.feeds.size()," on a trunk ",grid.trunks.size()," newly supplied ",more)


func _repair() -> void:
	var state := State.new()
	var site := Plans.Site.new()
	site.id = 77
	site.state = Plans.FAULT
	check(not state.lit(site) and state.take_spare(site)!="" and state.fit(site)!="" and state.switch_line(site)!="","Nothing works in the dark")
	check(state.toggle_engine(site)=="" and state.lit(site) and not state.live(site),"The engine lights the station only")
	check(state.fit(site)!="" and state.switch_line(site)!="","No module, no line")
	check(state.take_spare(site)=="" and state.take_spare(site)!="","One module is enough")
	check(state.fit(site)=="" and not state.live(site) and state.switch_line(site)=="" and state.live(site),"Fitted and closed")
	check(not state.get_part(site,"engine") and state.toggle_engine(site)!="","The engine rests")
	check(state.switch_line(site)=="" and not state.lit(site) and state.switch_line(site)!="","Opened again it takes the engine to close")
	var dark := Plans.Site.new()
	dark.id = 78
	dark.state = Plans.DARK
	check(state.toggle_engine(dark)=="" and state.switch_line(dark)!="" and not state.live(dark),"No repair here for a dead line")
	var sound := Plans.Site.new()
	sound.id = 79
	sound.state = Plans.LIVE
	check(state.live(sound) and state.switch_line(sound)=="" and not state.live(sound) and state.changes.size()==3,"A working station can be cut off")
