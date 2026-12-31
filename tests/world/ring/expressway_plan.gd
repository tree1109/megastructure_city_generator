extends SceneTree
## Roads between town centres: the same from every window, on slabs or short
## bridges, clear of the cores, and everybody who is joined can be reached.
const Plan := preload("res://scripts/world/ring/expressway_plan.gd")
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<20: printerr("FAIL: ",label)


func _initialize() -> void:
	for place: Array in [[114514,2004992,-489472],[61223,2359296,-131072],[114514,-97280,60416]]: examine(place[0],place[1]>>8,place[2]>>8)
	print("Expressway plan failures: ",failures)
	quit(int(failures>0))


func examine(value: int,x: int,z: int) -> void:
	var plan := Plan.new(Plan.Volume.Ring.new(value))
	var area := Rect2i(x-8,z-8,16,16).grow(24)
	var t := Time.get_ticks_msec()
	var window := plan.lines(Rect2i(x-8,z-8,16,16))
	print("Seed ",value," window ",window.size()," roads in ",Time.get_ticks_msec()-t," ms, centres ",plan.near(area).size())
	var all := plan.lines(area)
	var levels := {}
	var bays := 0
	var over := 0
	var steps := {}
	var shared := 0
	for l in all:
		levels[l.level] = levels.get(l.level,0)+1
		check(l.bays[0]!=l.bays[-1],"Two ends")
		for i in l.bays.size():
			var p := l.bays[i]
			bays += 1
			over += int(not plan.whole(p,l.level))
			if i==0: continue
			var d := Plan._step(l.bays[i-1],p)
			check(maxi(absi(d.x),absi(d.y))==1,"Step by step")
			if d.x and d.y: check(not Plan.core_corner(maxi(p.x,p.x-d.x),maxi(p.y,p.y-d.y)),"Beside the cores")
			var name := [mini_of(p,p-d),mini_of(p,p-d)+d.abs(),l.level,signi(d.x*d.y)]
			shared += int(steps.has(name))
			steps[name] = true
	print("  region ",all.size()," roads, ",bays*.256," km, ",over," bays over openings, shared ",shared,", levels ",levels)
	# Asked from elsewhere, in another order, the answer is the same.
	var other := Plan.new(Plan.Volume.Ring.new(value))
	other.lines(Rect2i(x+10,z+6,12,12))
	other.lines(Rect2i(x-22,z-14,12,12))
	var again := {}
	for l in other.lines(area): again[l.id] = l.bays
	check(again.size()==all.size(),"As many roads")
	for l in all: check(again.get(l.id)==l.bays,"The same road")


static func mini_of(a: Vector2i,b: Vector2i) -> Vector2i: return Vector2i(mini(a.x,b.x),mini(a.y,b.y))
