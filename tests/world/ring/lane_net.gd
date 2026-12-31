extends SceneTree
## Back lanes as one paving: no gaps, nothing twice, an edge only where the
## paving ends, and open ends exactly at a street or a bay border.
const Net := preload("res://scripts/world/ring/lane_net.gd")
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Quarter := preload("res://scripts/world/ring/edge_quarter.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Arrival := preload("res://scripts/world/ring/arrival.gd")
var failures := 0
var seen := {}


func check(ok: bool,text: String) -> void:
	if ok: return
	if failures<16: printerr(text)
	failures += 1


func _initialize() -> void:
	_plain()
	var drawn := []
	for spot in [[114514,1542272,149120],[61223,2361344,-122880]]:
		var history: Arrival.History = Arrival.new(spot[0],spot[1],spot[2]).history
		for key: Vector3i in history.city.plan.parcels:
			if history.fallen.has(key): continue
			var net: Net
			if history.city.plan.volume.is_partial(key):
				net = Net.quarter(Quarter.new(history.city,key,Terrace.new(history.city,key,history)))
				if not net.lanes.is_empty(): count("quarter")
				if net.gates.size(): count("driveway")
			else:
				var plan := Plan.new(Plan.Routes.new(Plan.Space.new(history,key)),true)
				net = Net.block(plan.streets,plan._center,plan.halves())
				for s in plan.streets: if s.port: count("port")
			if net.lanes.is_empty(): continue
			count("bay")
			_whole(net,str(key))
			if OS.get_cmdline_user_args().has("draw"): drawn.append([str(key),net.parts.map(_plot),net.rims.map(_plot),net.lanes.map(func(l): return [l.a.x,l.a.y,l.b.x,l.b.y,l.width]),net.gates.map(func(g): return [g.position.x,g.position.y,g.end.x,g.end.y])])
	for what in ["bay","port","mouth","quarter","driveway","corner"]: check(seen.has(what),"Nothing checked: "+what)
	if not drawn.is_empty(): FileAccess.open("/tmp/lanes.json",FileAccess.WRITE).store_string(JSON.stringify(drawn))
	print("Lane net failures: ",failures," ",seen)
	quit(mini(failures,1))


static func _plot(row: PackedVector2Array) -> Array: return Array(row).map(func(p): return [p.x,p.y])


func count(what: String) -> void: seen[what] = seen.get(what,0)+1


func _net(rows: Array) -> Net:
	var net := Net.new()
	for r in rows:
		var lane := Net.Lane.new(r[0],r[1],r[2])
		lane.ends = r[3]
		net.lanes.append(lane)
	net._build()
	return net


# Known layouts, without a world.
func _plain() -> void:
	var bend := _net([[Vector2(0,0),Vector2(0,30),6.,Vector2i(Net.MOUTH,Net.SHUT)],[Vector2(0,30),Vector2(40,30),6.,Vector2i(Net.SHUT,Net.ON)]])
	check(bend.parts.size()==1 and bend.rims.size()==2,"A bend has two kerbs")
	check(bend.gates.size()==1 and absf(bend.gates[0].size.x-10.)<.01,"The mouth is wider than the lane")
	check(_cover(bend,Vector2(-1.5,31.5))==1 and _cover(bend,Vector2(-2.9,32.9))==0,"The outside of a bend is round")
	check(_cover(bend,Vector2(3.4,26.6))==1,"So is the inside")
	check(_cover(bend,Vector2(3.6,.3))==1 and _cover(bend,Vector2(4.4,2.))==0,"Fillets at the mouth")
	_whole(bend,"bend")
	var round := _net([[Vector2(0,0),Vector2(40,0),4.,Vector2i.ZERO],[Vector2(40,0),Vector2(40,40),4.,Vector2i.ZERO],[Vector2(40,40),Vector2(0,40),4.,Vector2i.ZERO],[Vector2(0,40),Vector2(0,0),4.,Vector2i.ZERO]])
	check(round.rims.size()==2 and _cover(round,Vector2(20,20))==0,"Houses inside a block stay clear")
	_whole(round,"block")


func _cover(net: Net,p: Vector2) -> int:
	return net.parts.filter(func(part): return _inside(p,part)).size()


# Geometry2D casts a ray that may slip through a corner.
static func _inside(p: Vector2,ring: PackedVector2Array) -> bool:
	var odd := false
	for i in ring.size():
		var a := ring[i-1]
		var b := ring[i]
		if (a.y>p.y)!=(b.y>p.y) and p.x<a.x+(b.x-a.x)*(p.y-a.y)/(b.y-a.y): odd = not odd
	return odd


func _whole(whole: Net,name: String) -> void:
	# Near the origin, where a single float is good enough to tell the sides of
	# an edge apart.
	var net := Net.new()
	var home := Transform2D(0.,-whole.lanes[0].a)
	for part in whole.parts: net.parts.append(home*part)
	for rim in whole.rims: net.rims.append(home*rim)
	for lane in whole.lanes:
		var moved := Net.Lane.new(home*lane.a,home*lane.b,lane.width)
		moved.ends = lane.ends
		net.lanes.append(moved)
	for part in net.parts:
		var area := 0.
		for i in part.size(): area += (part[i-1]-part[0]).cross(part[i]-part[0])*.5
		var index := Geometry2D.triangulate_polygon(part)
		var sum := 0.
		for i in range(0,index.size(),3): sum += absf((part[index[i+1]]-part[index[i]]).cross(part[index[i+2]]-part[index[i]]))*.5
		check(absf(sum-absf(area))<.05,"Paving cannot be filled in %s"%name)
	for lane in net.lanes:
		var length := lane.a.distance_to(lane.b)
		var way := (lane.b-lane.a)/length
		var s := 1.317
		while s<length-1.3:
			for x: float in [-.43,.017,.41]:
				var p := lane.a+way*s+way.orthogonal()*x*lane.width
				# Rounded only at its very end.
				if absf(x)>.1 and (s<3. or s>length-3.): continue
				var layers := _cover(net,p)
				# A stub behind the last crossing was cut off.
				if layers==0 and (s<Net.STUB+5. or s>length-Net.STUB-5.) and lane.ends[int(s>length*.5)]==Net.SHUT: continue
				check(layers==1,"%d layers of paving at %s in %s"%[layers,p,name])
			s += 2.71
		for end in 2: if lane.ends[end]==Net.MOUTH: count("mouth")
	for rim in net.rims:
		count("corner" if rim.size()>4 else "side")
		for i in range(1,rim.size()):
			var d := rim[i]-rim[i-1]
			if d.length()<.05: continue
			var n := Vector2(d.y,-d.x).normalized()*.012
			var p := (rim[i]+rim[i-1])*.5
			check(_cover(net,p-n)>0 and _cover(net,p+n)==0,"Edge inside the paving at %s in %s"%[p,name])
