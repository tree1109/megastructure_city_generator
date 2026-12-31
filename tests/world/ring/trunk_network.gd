extends SceneTree
## The trunk never ends: roads and rails hang together all along the ring, and
## every section and window finds the same lines.
const Net := preload("res://scripts/world/ring/trunk_network.gd")
const Ring := Net.Ring
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func digest(lines: Array) -> int:
	return hash(lines.map(func(l): return [l.key,l.kind,l.x,l.z,l.points,l.ends,l.gates]))


func _init() -> void:
	for value: int in [114514,61223]:
		var net := Net.new(Net.Urban.new(Ring.new(value)))
		var all: Array[Net.Line] = []
		var before := []
		for s in range(2,7):
			before.append(digest(net.lines(s)))
			all.append_array(net.lines(s))
		# Again from nothing, on several threads.
		Net._kept.clear()
		net = Net.new(Net.Urban.new(Ring.new(value)))
		net.hurry = true
		net.near(4*Net.SECTION+Net.SECTION/2,0,Vector2.ONE)
		for s in [3,4,5]: check(net.section(s).rails.size()==2 and net.section(s).rails.all(func(cell): return net.section(s).gates.has(cell)),"Rails know their gates")
		for s: int in [5,3,4]: check(digest(net.lines(s))==before[s-2],"Order does not matter")
		var keys := {}
		for line in all:
			check(not keys.has(line.key),"Unique keys")
			keys[line.key] = true
			check(line.points[0].length()<1. and line.points.size()>8,"Points start at the origin of a line")
		for kind: int in [Net.ROAD,Net.RAIL]:
			var root := {}
			var arms := {}
			var lead := func(c):
				while root[c]!=c: c = root[c]
				return c
			for line in all:
				if not line.kind&kind: continue
				for cell in line.ends:
					if not root.has(cell): root[cell] = cell
					arms[cell] = arms.get(cell,0)+1
				root[lead.call(line.ends[0])] = lead.call(line.ends[1])
			# Lines cut off by the edge of this sample join up beyond it.
			var inside := {}
			for cell: Vector2i in root:
				if cell.x<3*Net.COLUMNS or cell.x>=6*Net.COLUMNS: continue
				inside[lead.call(cell)] = true
				check(arms[cell]>1,"No dead end on a main line %s kind %d"%[cell,kind])
			check(inside.size()==1,"One connected network of kind %d"%kind)
		# Smooth at every plain meeting of two lines.
		var worst := 1.
		for joint in Net.joints(all): check(joint.arms.size()>0,"Arms")
		var tips := {}
		for line in all:
			for far in 2:
				var p := line.points[-1] if far else line.points[0]
				var away := line.points[-2]-line.points[-1] if far else line.points[1]-line.points[0]
				var known: Array = tips.get(line.ends[far],[])
				known.append([line.x+roundi(p.x),line.z+roundi(p.y),away.normalized()])
				tips[line.ends[far]] = known
		for cell: Vector2i in tips:
			var known: Array = tips[cell]
			for other in known: check(absi(other[0]-known[0][0])<=1 and absi(other[1]-known[0][1])<=1,"Lines meet in one point")
			if known.size()==2 and cell.x>=3*Net.COLUMNS and cell.x<6*Net.COLUMNS: worst = minf(worst,-known[0][2].dot(known[1][2]))
		check(worst>.95,"No kink where a line goes on")
		print(value," lines ",all.size()," worst kink ",rad_to_deg(acos(clampf(worst,-1.,1.))))
		var at: Net.Line = all[all.size()>>1]
		var few := net.near(at.x-20000,at.z-20000,Vector2(40000,40000))
		check(few.any(func(l): return l.key==at.key),"Window finds its line")
	# Either side of the seam of X.
	var seam := Net.new(Net.Urban.new(Ring.new(7)))
	var east := seam.near(Ring.X_LIMIT-400000,-Ring.HALF,Vector2(300000,Ring.WIDTH)).map(func(l): return l.key)
	var wide := seam.near(Ring.X_LIMIT-400000,-Ring.HALF,Vector2(800000,Ring.WIDTH))
	check(wide.size()>east.size() and wide.any(func(l): return l.x<0) and wide.any(func(l): return l.x>0),"Lines cross the seam")
	print("Trunk network failures: ",failures)
	quit(failures)
