extends SceneTree
## Trunk roads and railways: same line in every window, clear of cores and
## slabs, slip roads that meet their carriageways, and a steady timetable.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Site := preload("res://scripts/world/ring/trunk_site.gd")
const Plan := Site.Plan
const Train := preload("res://scripts/world/view/trunk_train.gd")
const SEED := 114514
# A station in a city, an interchange, rails leaving a road, a passage between
# two storeys, and the deep sea.
const SPOTS := [Vector2i(1946013,-295808),Vector2i(1334400,390272),Vector2i(1378554,-233347),Vector2i(1483904,156840)]
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func _initialize() -> void:
	var world := Plan.Ring.new(SEED)
	for spot in SPOTS:
		var x := floori(spot.x/4096.)*4096+2048
		var z := floori(spot.y/4096.)*4096+2048
		var here := Volume.new(world,x,z)
		check(not here.trunks.sections.is_empty(),"No trunk near %s"%spot)
		_clear(here)
		for d: Vector2i in [Vector2i(4096,0),Vector2i(0,4096)]: _seam(here,Volume.new(world,x+d.x,z+d.y))
	var plan := Plan.new(Plan.Urban.shared(world))
	var found := 0
	var deep := 0
	for plain in plan.net.lines(2):
		var line := plan.trunk(plain)
		if line.alive and line.halt>=0. and found<2:
			found += 1
			_timetable(line)
		for span in line.spans: if span.kind==Plan.DEEP: deep += span.posts.size()
	check(found>0,"A running railway with a station")
	check(deep>0,"Towers in the deep sea")
	_meetings(plan)
	print("trunks: %d failures"%failures)
	quit(mini(failures,1))


func _clear(v: Volume) -> void:
	var inside := Rect2i(0,0,Volume.SIDE,Volume.SIDE)
	for section in v.trunks.sections:
		var line := section.line
		for n in range(section.first,section.last):
			var p := line.points[n]+section.shift
			for core in v.cores.values():
				check(Vector2(core.cell*Volume.BAY).distance_to(Vector2(p.x,p.z))>=70.+line.half,"Core beside %s at %s"%[line.key,p])
			var cell := Vector2i(floori(p.x/Volume.BAY),floori(p.z/Volume.BAY))
			if not inside.has_point(cell): continue
			for y in v.cell_at(cell.x,cell.y).floors:
				if y!=line.level_at(n*line.step): check(p.y<y-46. or p.y>y+10.,"Slab %d across %s at %s"%[y,line.key,p])


# Two windows place the piers in the ground they share alike.
func _seam(a: Volume,b: Volume) -> void:
	var shift := Vector2(b.x-a.x,b.z-a.z)
	var both := Rect2(-600,-600,5296,5296).intersection(Rect2(shift-Vector2.ONE*600.,Vector2.ONE*5296.))
	for post in a.trunks.posts():
		if not both.has_point(post.p): continue
		var near := INF
		for other in b.trunks.posts():
			if other.section.line.id==post.section.line.id: near = minf(near,(other.p+shift).distance_to(post.p)+absf(other.road-post.road))
		check(near<.2,"Pier moved at %s of %s"%[post.p,post.section.line.key])


# Lines end where the network says, at one height, and slip roads touch both.
func _meetings(plan: Plan) -> void:
	var tips := {}
	for plain in plan.net.lines(2):
		var line := plan.trunk(plain)
		for far in 2:
			var node := plan.node(plain,far)
			var arm := node.arm(plain,far)
			var p := line.points[-1] if far else line.points[0]
			var at := Vector3(Plan.Ring.along(line.x-node.x)+p.x,p.y,line.z-node.z+p.z)
			var wish := -arm.way*arm.tail
			var level := node.arms.size()==1 or absf(at.y-node.base-arm.high)<.2
			check(level and Vector2(at.x,at.z).distance_to(wish)<1.5,"%s ends beside its meeting point: %s"%[line.key,at])
			var way := line.along(line.length if far else 0.)*(-1. if far else 1.)
			check(Vector2(way.x,way.z).normalized().dot(arm.way)>.998,"%s leaves its meeting point askew"%line.key)


func _timetable(line: Plan.Line) -> void:
	var most := 0.
	var least := INF
	for forward: bool in [true,false]:
		for t in 540:
			var now := Train.places(line,forward,t)
			for s in now: check(s>=-.1 and s<=line.length+.1,"Train off its line")
			for n in range(1,now.size()): least = minf(least,absf(now[n]-now[n-1]))
			# Every train moves no faster than its limit.
			for s in Train.places(line,forward,t+1.):
				var near := INF
				for q in now: near = minf(near,absf(s-q))
				if s>100. and s<line.length-100. and absf(s-Train.STORE)>1. and absf(line.length-Train.STORE-s)>1.: most = maxf(most,near)
	check(least>Train.CARS*Train.CAR+100.,"Trains too close: %.0f m"%least)
	check(most<Train.SPEED*1.03,"Train jumps %.1f m in a second"%most)
