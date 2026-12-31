extends SceneTree
## The freight line: one network all along the ring that reaches its hubs, the
## same in every order, and no change to the roads and railways beside it.
## Args: seed and first of five sections, to look at another part of the ring.
const Net := preload("res://scripts/world/ring/freight_network.gd")
const Ring := Net.Ring
const SPOTS := [Vector2i(114514,7),Vector2i(61223,-4)]
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func digest(lines: Array) -> int:
	return hash(lines.map(func(l): return [l.key,l.kind,l.x,l.z,l.points,l.ends,l.gates]))


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for spot: Vector2i in ([Vector2i(int(args[0]),int(args[1]))] if args.size()>1 else SPOTS):
		var value := spot.x
		var first := spot.y
		# Roads and railways first, from a network that knows of no freight.
		var roads := Net.Trunks.new(Net.Urban.new(Ring.new(value)))
		roads._prepare(first,first+4)
		var trunks := []
		for s in range(first+1,first+4): trunks.append(digest(roads.lines(s)))
		Net._kept.clear()
		var net := Net.new(Net.Urban.new(Ring.new(value)))
		for d in 3: net.trunks._prepare(first+d*3-2,first+d*3)
		net._prepare(first-1,first+5)
		var all: Array[Net.Line] = []
		var before := []
		var hubs := {}
		for s in range(first,first+5):
			before.append(digest(net.lines(s)))
			all.append_array(net.lines(s))
			for hub in net.hubs(s): hubs[Vector2i(floori(float(hub[0])/Net.CELL),floori(float(hub[1])/Net.CELL))] = hub[2]
		for s in range(first+1,first+4): check(digest(net.trunks.lines(s))==trunks[s-first-1],"Roads and railways stay as they were")
		# Again from nothing, one after another.
		Net._kept.clear()
		net = Net.new(Net.Urban.new(Ring.new(value)))
		for s: int in [first+2,first+1]: check(digest(net.lines(s))==before[s-first],"Order does not matter")
		var keys := {}
		var tips := {}
		var root := {}
		var lead := func(c):
			while root[c]!=c: c = root[c]
			return c
		var total := 0.
		for line: Net.Track in all:
			check(not keys.has(line.key),"Unique keys")
			keys[line.key] = true
			check(line.kind==Net.RAIL or line.kind==Net.BRANCH,"A main line or a spur")
			var length := 0.
			for n in range(1,line.points.size()): length += line.points[n].distance_to(line.points[n-1])
			total += length
			check(length>20000. and length<110000.,"Room for the curves of a line: %.0f km"%(length*.001))
			for far in 2:
				check(line.hubs[far]==hubs.has(line.ends[far]) or line.ends[far].x>=(first+5)*Net.COLUMNS,"Lines know their hubs")
				if not root.has(line.ends[far]): root[line.ends[far]] = line.ends[far]
				var p := line.points[-1] if far else line.points[0]
				var away := line.points[-2]-line.points[-1] if far else line.points[1]-line.points[0]
				tips.get_or_add(line.ends[far],[]).append([line.x+roundi(p.x),line.z+roundi(p.y),away.normalized(),line.kind])
			root[lead.call(line.ends[0])] = lead.call(line.ends[1])
		check(hubs.size()>=4,"Hubs: %d"%hubs.size())
		for hub in hubs:
			check(tips.has(hub),"A line reaches the hub %s"%hub)
			check(hubs[hub]>=Net.LEAST,"Hubs are great cities")
		# Lines cut off by the edge of this sample join up beyond it.
		var inside := {}
		var worst := 1.
		var sharpest := -1.
		for cell: Vector2i in tips:
			var known: Array = tips[cell]
			for other in known: check(absi(other[0]-known[0][0])<=1 and absi(other[1]-known[0][1])<=1,"Lines meet in one point")
			if cell.x<(first+1)*Net.COLUMNS or cell.x>=(first+4)*Net.COLUMNS: continue
			inside[lead.call(cell)] = true
			check(known.size()>1 or hubs.has(cell),"Only a hub ends a line: %s"%cell)
			var main := known.filter(func(arm): return arm[3]==Net.RAIL)
			check(main.is_empty() or main.size()==2,"The main line goes on: %s"%cell)
			if main.size()==2 and known.size()>2 and not hubs.has(cell): sharpest = maxf(sharpest,main[0][2].dot(main[1][2]))
			if known.size()==2 and not hubs.has(cell): worst = minf(worst,-known[0][2].dot(known[1][2]))
		check(inside.size()==1,"One connected network")
		check(worst>.95,"No kink where a line goes on")
		check(sharpest<.87,"The main line turns back at a fork")
		print(value," sections ",first," to ",first+4,": ",all.size()," lines, ",roundi(total*.001)," km, hubs ",hubs.size(),", worst kink ",roundi(rad_to_deg(acos(clampf(worst,-1.,1.)))),", sharpest turn at a fork ",roundi(180.-rad_to_deg(acos(clampf(sharpest,-1.,1.)))))
		var at: Net.Line = all[all.size()>>1]
		check(net.near(at.x-20000,at.z-20000,Vector2(40000,40000)).any(func(l): return l.key==at.key),"Window finds its line")
	# Either side of the seam of X.
	var seam := Net.new(Net.Urban.new(Ring.new(7)))
	seam.hurry = true
	var wide := seam.near(Ring.X_LIMIT-400000,-Ring.HALF,Vector2(800000,Ring.WIDTH))
	check(wide.any(func(l): return l.x<0) and wide.any(func(l): return l.x>0),"The line crosses the seam")
	print("Freight network failures: ",failures)
	quit(failures)
