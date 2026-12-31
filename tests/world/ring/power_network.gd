extends SceneTree
## The power grid: two wall substations to a square, a line to every great city
## and town, a tree on either side and one tie, the same in every order.
## Args: seed and part, to look at another part of the ring.
const Net := preload("res://scripts/world/ring/power_network.gd")
const Ring := Net.Ring
const SPOTS := [Vector2i(114514,0),Vector2i(61223,-1)]
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func digest(part: Net.Part) -> int:
	return hash([part.lines.map(func(l): return [l.key,l.kind,l.x,l.z,l.points,l.ends]),part.marks.map(func(m): return [m.kind,m.x,m.z,m.side])])


func fresh(value: int) -> Net:
	Net._kept.clear()
	return Net.new(Net.Urban.new(Ring.new(value)))


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for spot: Vector2i in ([Vector2i(int(args[0]),int(args[1]))] if args.size()>1 else SPOTS):
		var net := fresh(spot.x)
		var west := spot.y*Ring.WIDTH
		var towns := {}
		var great := {}
		for s in range(floori(float(west)/Net.SECTION),floori(float(west+Ring.WIDTH-1)/Net.SECTION)+1):
			for city in net.cities(s): towns[Vector2i(city[0]-west,city[1])] = true
			for town in net._towns(s,0,Net.COLUMNS,Net.LEAD,Net.LEAST): great[Vector2i((s*Net.COLUMNS+town[1].x)*Net.CELL+4096-west,town[1].y*Net.CELL+4096)] = true
		var start := Time.get_ticks_msec()
		var part := net.part(spot.y)
		var spent := Time.get_ticks_msec()-start
		var own := digest(part)
		# Marks.
		var count := [0,0,0]
		var known := {}
		for mark in part.marks:
			count[mark.kind] += 1
			known[Vector2i(mark.x-west,mark.z)] = mark.kind
			check(mark.x>=west and mark.x<west+Ring.WIDTH,"Marks lie in their part")
			if mark.kind==Net.WALL: check(absi(mark.z)==Ring.HALF and mark.side==(Net.LOW if mark.z<0 else Net.HIGH),"A substation in either wall")
		check(count[Net.WALL]==2,"Two wall substations")
		for at in great: if at.x>=0 and at.x<Ring.WIDTH: check(known.get(at,-1)==Net.RECEIVING,"A great city has a receiving station: %s"%at)
		# Every line hangs on one of the walls, and either side is a tree.
		var total := [0.,0.,0.]
		var pieces := {}
		var tips := {}
		for line in part.lines:
			check(not pieces.has(line.key),"Unique keys")
			pieces[line.key] = true
			check(line.points.size()>1,"A line has a length")
			var length := 0.
			for n in range(1,line.points.size()): length += line.points[n].distance_to(line.points[n-1])
			total[0 if line.kind<Net.FEEDER else 1 if line.kind==Net.FEEDER else 2] += length*.001
			for n in line.points.size():
				check(absf(line.z+line.points[n].y)<=Ring.HALF and line.x+line.points[n].x>=west and line.x+line.points[n].x<=west+Ring.WIDTH,"Lines stay in their part")
			for far in 2: tips.get_or_add(line.ends[far],[]).append([line,far])
		for cell in tips:
			var first = null
			for arm in tips[cell]:
				var at: Vector2 = Vector2(arm[0].x-west,arm[0].z)+(arm[0].points[-1] if arm[1] else arm[0].points[0])
				check(first==null or at.distance_to(first)<2.,"Lines meet in one point")
				first = at
		var reached := []
		for mark in part.marks: if mark.kind==Net.WALL: reached.append(mark.side)
		var near := func(at: Vector2,kinds: int,reach: float) -> bool:
			for line in part.lines:
				if not line.kind&kinds: continue
				for n in range(1,line.points.size()):
					var o := Vector2(line.x-west,line.z)
					if Geometry2D.get_closest_point_to_segment(at,o+line.points[n-1],o+line.points[n]).distance_to(at)<=reach: return true
			return false
		for mark in part.marks:
			var at := Vector2(mark.x-west,mark.z)
			check(near.call(at,mark.side if mark.side else 15,2. if mark.kind==Net.WALL else Net.STEP*1.),"A line reaches the mark %d at %s"%[mark.kind,at])
		for side: int in [Net.LOW,Net.HIGH]:
			var root := {}
			var lead := func(c):
				while root[c]!=c: c = root[c]
				return c
			var edges := 0
			for line in part.lines:
				if line.kind!=side: continue
				for e in line.ends: if not root.has(e): root[e] = e
				check(lead.call(line.ends[0])!=lead.call(line.ends[1]),"No loop on one side")
				root[lead.call(line.ends[0])] = lead.call(line.ends[1])
				edges += 1
			check(edges==root.size()-1,"One tree on each side")
		check(part.lines.any(func(l): return l.kind==Net.TIE),"A tie between the sides")
		for line in part.lines:
			if line.kind!=Net.FEEDER: continue
			for far in 2:
				if tips[line.ends[far]].size()>1: continue
				var at := Vector2(line.x-west,line.z)+(line.points[-1] if far else line.points[0])
				check(known.keys().any(func(k): return Vector2(k).distance_to(at)<Net.STEP*1.5) or near.call(at,3,2.),"A feeder ends in a town or on a line: %s"%at)
		# Sections of the map share out the same lines.
		var shared := 0
		for s in range(floori(float(west)/Net.SECTION),floori(float(west+Ring.WIDTH-1)/Net.SECTION)+1):
			for line in net.lines(s): if pieces.has(line.key): shared += 1
		check(shared==part.lines.size(),"Sections share out all lines: %d of %d"%[shared,part.lines.size()])
		net = fresh(spot.x)
		net.part(spot.y+1)
		check(digest(net.part(spot.y))==own,"Order does not matter")
		print(spot," stations ",count," km ",total.map(func(v): return roundi(v))," in ",spent," ms")
	# Both ends of the ring stop at the dividing wall.
	check(Net._parts(-(Net.PERIOD>>1))[0]==-(Net.PARTS>>1) and Net._parts((Net.PERIOD>>1)-1)[-1]==(Net.PARTS>>1)-1,"Parts end at the dividing wall")
	print("Power network failures: ",failures)
	quit(failures)
