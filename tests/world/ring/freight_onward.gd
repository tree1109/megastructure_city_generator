extends SceneTree
## Where a freight train goes from the last stop of a line: on over lines without
## a stop, out of the open end of one with a single stop, or nowhere.
const Line := preload("res://scripts/world/view/freight_line.gd")
const Way := Line.Way
const Plan := Way.Plan
const Run := Line.Run
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func strip(number: int,length: float,at: Array) -> Way.Strip:
	var made := Way.Strip.new()
	made.key = Vector4i(number,0,1,0)
	made.plain = Plan.Net.Line.new()
	made.plain.key = made.key
	made.line = Plan.Line.new()
	made.line.length = length
	for s: float in at:
		var stop := Way.Stop.new()
		stop.s = s
		stop.title = "K%d"%roundi(s/1000.)
		made.stops.append(stop)
	return made


func train(on: Way.Strip,goal: int,way: int) -> Line:
	var line := Line.new()
	line.run = line._new_run()
	line.run.bounds = Callable()
	line.run.set_supply(true,900.)
	line._way = Way.new(on)
	line._stops = line._way.stops()
	line.run.stops = PackedFloat32Array(line._stops.map(func(one: Array) -> float: return one[0]))
	line.run.start(goal)
	line.run.way = way
	line.riding = true
	line._strips = {on.key:on}
	return line


# The rider asks at once to leave. `due` tells after how many seconds a line is
# surveyed. Whether it left within a minute.
func leaves(line: Line,due := {}) -> bool:
	for i in 60*60:
		for one: Way.Strip in due: if i>=due[one]*60: line._strips[one.key] = one
		if line.run.phase!=Run.WAITING: return line.run.remaining()>1.
		if line._onward(): line.run.depart()
		line.run.step(1./60.)
	return false


func _initialize() -> void:
	var a := strip(1,60000.,[20000.,45000.])
	var b := strip(2,40000.,[])
	var c := strip(3,50000.,[25000.])
	a.ahead = [null,b.plain]
	b.ahead = [a.plain,c.plain]
	c.ahead = [b.plain,null]
	var line := train(a,1,1)
	check(leaves(line,{b:8.,c:16.}) and line.run.stops[line.run.goal]==125000.,"On over a line without a stop, to %.0f"%line.run.stops[line.run.goal])
	line.free()
	line = train(c,0,1)
	check(line._coming()==0 and not line._alone(),"Only one stop is known")
	check(leaves(line,{a:0.,b:0.}) and line.run.stops[line.run.goal]==-55000.,"Out of the end that goes on, to %.0f"%line.run.stops[line.run.goal])
	line.free()
	c.ahead = [null,null]
	for way: int in [-1,1]:
		line = train(c,0,way)
		check(line._alone() and line._coming()==0 and line._title(line._coming())=="K25","Nowhere to go, and nothing to trip over")
		line.free()
	print("Freight onward failures: ",failures)
	quit(failures)
