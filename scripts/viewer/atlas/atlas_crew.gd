extends RefCounted
## Work behind the trunk layer of the map: plans the sections in view on threads
## and puts their lines together into one chart. It may outlive the layer.
const Net := preload("res://scripts/world/ring/trunk_network.gd")
const Ring := Net.Ring
const NEAR_LINE := 14000. # Metres from a line within which a town is on it.
var _strips: Dictionary[int,Strip] = {} # By section. Shared, see _lock.
var _strip_seed := -1
var _lock := Mutex.new()
var _nets: Array[Net] = []


# Sections in view and how closely.
class Area:
	var world_seed: int
	var first: int
	var last: int
	var level: int # Doublings of the metres per pixel.

	func same(other: Area) -> bool:
		return other!=null and world_seed==other.world_seed and first==other.first and last==other.last and level==other.level


# Lines of one section, with the ground below every point.
class Strip:
	var lines: Array[Net.Line] = []
	var heights: Array[PackedFloat32Array] = []
	var cities := []


class Route:
	var kind: int
	var points: PackedVector3Array # Metres from the chart's corner. Below zero at sea.


# Everything to draw, once ready.
class Chart:
	var area: Area
	var x: int
	var ready := 0 # Sections in it.
	var routes: Array[Route] = []
	var cities := [] # Point, major, on a rail, on a main line, place in Net.cities().
	var forks := PackedVector3Array()


class Job:
	var area: Area
	var gate := Mutex.new()
	var stopped := false
	var chart: Chart

	func stop() -> void:
		gate.lock()
		stopped = true
		gate.unlock()

	func halted() -> bool:
		gate.lock()
		var value := stopped
		gate.unlock()
		return value

	func post(value: Chart) -> void:
		gate.lock()
		chart = value
		gate.unlock()

	func take() -> Chart:
		gate.lock()
		var value := chart
		chart = null
		gate.unlock()
		return value


func network(region: Net.Urban) -> Net: return Net.new(region)


# World position of each marker of a section, and whether it is a major one.
func places(net: Net,s: int) -> Array: return net.cities(s)


func build(job: Job) -> void:
	var area := job.area
	if _strip_seed!=area.world_seed or _strips.size()>120:
		_strips.clear()
		_nets.clear()
	_strip_seed = area.world_seed
	var middle := (area.first+area.last)*.5
	var open := []
	for s in range(area.first,area.last+1): if not _strips.has(s): open.append(s)
	open.sort_custom(func(a,b): return absf(a-middle)<absf(b-middle))
	var count := -1
	# Threads of its own: sections take seconds, and the terrain needs the pool.
	var helpers: Array[Thread] = []
	for n in mini(open.size(),clampi(OS.get_processor_count()>>2,1,4)):
		helpers.append(Thread.new())
		helpers[-1].start(_survey.bind(open,job),Thread.PRIORITY_LOW)
	while true:
		var done := helpers.all(func(helper): return not helper.is_alive())
		_lock.lock()
		var strips := {}
		for s in range(area.first,area.last+1): if _strips.has(s): strips[s] = _strips[s]
		_lock.unlock()
		if strips.size()!=count and not job.halted():
			count = strips.size()
			if count: job.post(_assemble(area,strips))
		if done: break
		OS.delay_msec(60)
	for helper in helpers: helper.wait_to_finish()


func _survey(open: Array,job: Job) -> void:
	_lock.lock()
	var net: Net = _nets.pop_back() if not _nets.is_empty() else null
	_lock.unlock()
	if not net: net = network(Net.Urban.new(Ring.new(job.area.world_seed)))
	while not job.halted():
		_lock.lock()
		var s = open.pop_front()
		_lock.unlock()
		if s==null: break
		var strip := Strip.new()
		strip.lines = net.lines(s)
		strip.cities = places(net,s)
		for line in strip.lines:
			var heights := PackedFloat32Array()
			for p in line.points: heights.append(net.region.world.height_at(line.x+roundi(p.x),line.z+roundi(p.y)))
			strip.heights.append(heights)
		_lock.lock()
		_strips[s] = strip
		_lock.unlock()
	_lock.lock()
	_nets.append(net)
	_lock.unlock()


static func _assemble(area: Area,strips: Dictionary) -> Chart:
	var chart := Chart.new()
	chart.area = area
	chart.ready = strips.size()
	@warning_ignore("integer_division")
	chart.x = ((area.first+area.last)/2)*Net.SECTION
	var pixel := pow(2.,area.level)
	var tips := {} # Lines at every cell.
	var pieces := []
	for s in strips:
		var strip: Strip = strips[s]
		for n in strip.lines.size():
			var line := strip.lines[n]
			var points := PackedVector3Array()
			var dx := posmod(line.x-chart.x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
			for k in line.points.size(): points.append(Vector3(dx+line.points[k].x,strip.heights[n][k],line.z+line.points[k].y))
			for far in 2:
				if not tips.has(line.ends[far]): tips[line.ends[far]] = []
				tips[line.ends[far]].append([pieces.size(),far])
			pieces.append([line,points])
	# Put lines that go on into each other together again.
	var used := {}
	var onward := func(piece: int,far: int) -> Array:
		var line: Net.Line = pieces[piece][0]
		var arms: Array = tips[line.ends[far]]
		if arms.size()!=2: return []
		var other: Array = arms[1] if arms[0][0]==piece and arms[0][1]==far else arms[0]
		return other if pieces[other[0]][0].kind==line.kind and not used.has(other[0]) else []
	for start in pieces.size():
		if used.has(start): continue
		used[start] = true
		var points: PackedVector3Array = pieces[start][1]
		for far in 2:
			# Both ways from the first piece. Turned round for the second.
			var at := [start,1-far]
			while true:
				var next: Array = onward.call(at[0],at[1])
				if next.is_empty(): break
				used[next[0]] = true
				var more: PackedVector3Array = pieces[next[0]][1].duplicate()
				if next[1]: more.reverse()
				points.append_array(more.slice(1))
				at = [next[0],1-next[1]]
			points.reverse()
		var route := Route.new()
		route.kind = pieces[start][0].kind
		route.points = simplify(steady(points,pixel*9.),pixel*.4,pixel*.0096)
		chart.routes.append(route)
	for cell in tips:
		if tips[cell].size()<3: continue
		var tip: Array = tips[cell][0]
		chart.forks.append(pieces[tip[0]][1][-tip[1]])
	for s in strips:
		for city in strips[s].cities:
			var dx := posmod(city[0]-chart.x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
			var home := Vector3(dx,0.,city[1])
			var best := NEAR_LINE
			var spot := home
			var rail := false
			var main := false
			for piece in pieces:
				var points: PackedVector3Array = piece[1]
				if absf(points[0].x-home.x)+absf(points[0].z-home.z)>140000.: continue
				for p in points:
					var away := Vector2(p.x-home.x,p.z-home.z).length()
					if away>=NEAR_LINE: continue
					if piece[0].kind&Net.RAIL: rail = true
					if piece[0].kind&(Net.ROAD|Net.RAIL): main = true
					if away<best:
						best = away
						spot = p
			if best<NEAR_LINE: chart.cities.append([spot,city[2],rail,main,Vector2i(city[0],city[1])])
	return chart


# The relief is much exaggerated on wide views. Lines pass over its bumps.
static func steady(points: PackedVector3Array,reach: float) -> PackedVector3Array:
	var chain := PackedFloat32Array([0.])
	var sums := PackedFloat64Array([0.])
	for n in points.size():
		if n: chain.append(chain[n-1]+points[n].distance_to(Vector3(points[n-1].x,points[n].y,points[n-1].z)))
		sums.append(sums[n]+maxf(points[n].y,0.))
	var result := points.duplicate()
	var low := 0
	var high := 0
	for n in points.size():
		# Ends stay on the ground, where other lines meet them.
		var r := minf(reach,minf(chain[n],chain[-1]-chain[n]))
		while chain[n]-chain[low]>r+.1: low += 1
		while high<points.size()-1 and chain[high+1]-chain[n]<=r+.1: high += 1
		var mean := (sums[high+1]-sums[low])/(high+1-low)
		result[n].y = -1. if points[n].y<0. else maxf(mean,.01)
	return result


# Drop the points that lie within some metres of the line without them. Shores
# stay. Heights count as much as they show.
static func simplify(source: PackedVector3Array,slack: float,lift: float) -> PackedVector3Array:
	if source.size()<3: return source
	var keep := PackedByteArray()
	keep.resize(source.size())
	keep[0] = 1
	keep[-1] = 1
	var tall := source.duplicate()
	for n in tall.size(): tall[n].y = maxf(tall[n].y,0.)*lift
	var open := []
	var from := 0
	for n in range(1,source.size()):
		if n<source.size()-1 and (source[n].y<0.)==(source[n-1].y<0.) and (source[n].y<0.)==(source[n+1].y<0.): continue
		keep[n] = 1
		open.append(Vector2i(from,n))
		from = n
	while not open.is_empty():
		var part: Vector2i = open.pop_back()
		var worst := slack*slack
		var at := -1
		for n in range(part.x+1,part.y):
			var away := Geometry3D.get_closest_point_to_segment(tall[n],tall[part.x],tall[part.y]).distance_squared_to(tall[n])
			if away>worst:
				worst = away
				at = n
		if at<0: continue
		keep[at] = 1
		open.append(Vector2i(part.x,at))
		open.append(Vector2i(at,part.y))
	var result := PackedVector3Array()
	for n in source.size(): if keep[n]: result.append(source[n])
	return result


# Sees a worker off after the map is gone, so that nobody has to wait for it.
class Rest extends Node:
	var worker: Thread
	var crew: RefCounted

	func _init() -> void: process_mode = PROCESS_MODE_ALWAYS

	func take(worker_: Thread,crew_: RefCounted) -> void:
		worker = worker_
		crew = crew_

	func _process(_delta: float) -> void: if worker and not worker.is_alive(): queue_free()

	func _exit_tree() -> void: if worker: worker.wait_to_finish()
