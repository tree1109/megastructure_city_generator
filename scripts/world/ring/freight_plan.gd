extends "res://scripts/world/ring/trunk_plan.gd"
## Course of the great freight maglev, metre by metre. It runs low above the
## ground, below the decks of the cities and below the trunk roads, in curves
## wide enough for its speed. Its piers and hubs keep clear of every core, and
## it goes round whatever the trunk roads have built. Points are at the rail.
const Freight := preload("res://scripts/world/ring/freight_network.gd")
const Trunks := preload("res://scripts/world/ring/trunk_plan.gd")
const Links := preload("res://scripts/world/ring/trunk_links.gd")
const Exits := preload("res://scripts/world/ring/ground_exits.gd")
const WIDTH := 38. # Of the deck.
const LOW := 32. # Rail above the ground
const LOWEST := 28. # and at the least.
const STEEPEST := .015 # Grade at full speed,
const ALPINE := .03 # and where the land itself falls faster, over WAIST metres.
const SPARE := .97 # Part of the grade planned with. Rounding off takes the rest.
const WAIST := 8192.
const HEAD := 20. # From the rail to whatever passes above.
const OVERPASS := 22. # From a carriageway to a rail above it.
const HUB := 1500 # Half length of the straight and level way through a hub,
const FLAT := 500. # and through any other meeting point.
const ROUND := 1536 # Metres over which one grade passes into another.
const FADE := 3000. # and over which lines leave the height of a track they share.
const FULL := 7800. # Radius of a curve for 550 km/h
const TIGHT := 5000. # and for 440.
const FORE := 16 # Points of the network that show where a line is heading, some twenty kilometres.
const HOPS := 2 # Lines beyond the next one that a meeting point looks at for its height.


# A line before its heights are known.
class Bed:
	var line: Line
	var low := PackedFloat32Array() # Least and greatest height of the rail.
	var high := PackedFloat32Array()
	var steps := PackedFloat32Array([0.]) # Most that it may come down from the point before,
	var fall := PackedFloat32Array() # and from the first one.

	func copy() -> Bed:
		var bed := Bed.new()
		bed.line = line
		for name: String in ["low","high","steps","fall"]: bed.set(name,get(name).duplicate())
		return bed

	func sum() -> void:
		fall = PackedFloat32Array([0.])
		for n in range(1,steps.size()): fall.append(fall[-1]+steps[n])

	# Come down sooner where a slab or a trunk would otherwise be in the way of a course.
	func hurry(course: PackedFloat32Array) -> bool:
		var late := false
		for n in range(0,course.size(),4):
			if course[n]<=high[n]: continue
			late = true
			for k in range(maxi(1,n-256),mini(course.size(),n+256)): if steps[k]>0.: steps[k] = ALPINE*SPARE*STEP
		if late: sum()
		return late

	func drop(n: int,far: int) -> float: return fall[-1]-fall[n] if far else fall[n]

	# The lowest line over all of these heights that is nowhere too steep.
	func over(heights: PackedFloat32Array) -> PackedFloat32Array:
		var result := heights.duplicate()
		for n in range(1,result.size()): result[n] = maxf(result[n],result[n-1]-fall[n]+fall[n-1])
		for n in range(result.size()-2,-1,-1): result[n] = maxf(result[n],result[n+1]-fall[n+1]+fall[n])
		return result


static var _own := {} # Kept apart, so that neither network pushes out what the other remembers.
static var _door := Mutex.new()
var trunks: Trunks


func _init(source: Urban) -> void:
	super(source)
	net = Freight.new(source)
	net.hurry = true
	trunks = Trunks.new(source)
	trunks._tiles = _tiles
	trunks._frames = _frames
	margin = 8
	bend = 9000.
	swing = 2.8
	drift = 30000.
	suburb = 14000.
	lead = HUB
	hold = HUB
	leg = 7
	widest = 12000.
	least = LOWEST
	under = 64.
	elbow = WIDTH*.5+22.
	crowd = 4.


func _keep(token: Array,make: Callable) -> Variant:
	_door.lock()
	var known = _own.get(token)
	_door.unlock()
	if known!=null: return known
	known = make.call()
	_door.lock()
	if _own.size()>900: _own.clear()
	_own[token] = known
	_door.unlock()
	return known


func trunk(plain: Net.Line) -> Line: return _keep([region.world.world_seed,"line",plain.key],_plan.bind(plain))


func node(line: Net.Line,far: int) -> Meeting: return _keep([region.world.world_seed,"node",line.ends[far]],_meet.bind(line,far))


# Where a line runs and the limits of its height, first by itself and then
# together with those beside it.
func _course_of(plain: Net.Line) -> Bed: return _keep([region.world.world_seed,"course",plain.key],_lay.bind(plain))


func _bed(plain: Net.Line) -> Bed: return _keep([region.world.world_seed,"bed",plain.key],_share.bind(plain))


func _heights_of(plain: Net.Line) -> PackedFloat32Array: return _keep([region.world.world_seed,"heights",plain.key],_grade_of.bind(plain))


func _meet(from: Net.Line,far: int) -> Meeting:
	var cell := from.ends[far]
	var p := from.points[-1] if far else from.points[0]
	var node := Meeting.new()
	node.x = Ring.along(from.x+roundi(p.x))
	node.z = from.z+roundi(p.y)
	for line in net.near(node.x-8,node.z-8,Vector2(16,16)):
		for end in 2:
			if line.ends[end]!=cell: continue
			var arm := Arm.new()
			arm.line = line
			arm.far = end
			var far_ := mini(FORE,line.points.size()-1)
			arm.way = (line.points[-1-far_]-line.points[-1] if end else line.points[far_]-line.points[0]).normalized()
			node.arms.append(arm)
	node.arms.sort_custom(func(a: Arm,b: Arm) -> bool: return a.line.key<b.line.key if a.line.key!=b.line.key else a.far<b.far)
	# The same place whichever line asks.
	var first := node.arms[0]
	p = first.line.points[-1] if first.far else first.line.points[0]
	node.x = Ring.along(first.line.x+roundi(p.x))
	node.z = first.line.z+roundi(p.y)
	node.way = _bearing(node.arms,32)
	if (from as Freight.Track).hubs[far]:
		node.roads = 3 # Straight on both sides.
		_berth(node)
	else:
		if node.arms.size()>2:
			node.roads = 3
			_settle(node)
		node.city = _near_city(node.x,node.z)
		node.cell = Vector2i(floori(float(node.x)/GRID),floori(float(node.z)/GRID))
		if node.city:
			node.way = _bearing(node.arms,4)
			var spot := _lane(node.cell,node.way)
			node.x = spot.x
			node.z = spot.y
	# At a fork the arms leave side by side.
	var ahead: Array = _sides(node.arms,node.way)[1]
	for n in node.arms.size():
		var arm := node.arms[n]
		var way := node.way if ahead[n] else -node.way
		arm.side = way.dot(arm.way)<.85 or node.arms.size()>2 # A long curve follows.
		arm.way = way
	return node


# What it costs the arms of a meeting point to turn onto an axis, one long turn
# more than two short ones, and which of them go along it. A line that goes on leaves on the other side.
static func _sides(arms: Array[Arm],way: Vector2) -> Array:
	var on := arms.filter(func(arm): return arm.line.kind==Net.RAIL)
	if on.size()!=2: on = arms if arms.size()==2 else []
	var back: Arm = null
	if on.size()==2 and (on[0].way.dot(way)>=0.)==(on[1].way.dot(way)>=0.): back = on[0] if absf(on[0].way.dot(way))<absf(on[1].way.dot(way)) else on[1]
	var cost := 0.
	var ahead := []
	for arm in arms:
		ahead.append((arm.way.dot(way)>=0.)!=(arm==back))
		cost += pow(acos(clampf(arm.way.dot(way if ahead[-1] else -way),-1.,1.)),4.)
	return [cost,ahead]


# The axis that asks for the least turning of all arms together.
static func _bearing(arms: Array[Arm],parts: int) -> Vector2:
	var best := arms[0].way
	var score := INF
	for n in parts:
		var way := Vector2.from_angle(PI*n/parts)
		var value: float = _sides(arms,way)[0]
		if value<score-1.e-6:
			score = value
			best = way
	return best


# A hub wants three kilometres of straight street between the cores, on dry and
# even ground, and nothing of the trunk roads along it. Where the city stands on
# a mountainside it looks further around.
func _berth(node: Meeting) -> void:
	var middle := Vector2i(floori(float(node.x)/GRID),floori(float(node.z)/GRID))
	var best := [INF,middle,_street(node.way,false)]
	# Neither line should have to turn round to get in.
	var turns: Array = [Vector2.RIGHT,Vector2.DOWN].map(func(axis): return _sides(node.arms,axis)[0])
	for part: Vector2i in [Vector2i(6,1),Vector2i(12,2)]:
		if best[0]<30.: break
		var reach := (part.x+3)*GRID
		var busy := _busy(node.x-reach,node.z-reach,reach*2)
		for dz in range(-part.x,part.x+1,part.y):
			for dx in range(-part.x,part.x+1,part.y):
				for n in 2:
					var axis: Vector2i = [Vector2i.RIGHT,Vector2i.DOWN][n]
					var more: float = turns[n]-minf(turns[0],turns[1])
					if more>2.5: continue
					var value := _dock(middle+Vector2i(dx,dz),axis,Vector2i(node.x,node.z),busy,Vector2(dx,dz).length()*.5+more*7.,best[0])
					if value<best[0]: best = [value,middle+Vector2i(dx,dz),Vector2(axis)]
	node.cell = best[1]
	node.x = node.cell.x*GRID+128
	node.z = node.cell.y*GRID+128
	node.city = true
	node.way = best[2] if node.way.dot(best[2])>=0. else -best[2]


# What speaks against a hub at a cell, on top of a value and up to another one.
func _dock(cell: Vector2i,axis: Vector2i,origin: Vector2i,busy: Array[Dictionary],value: float,most: float) -> float:
	if value>=most: return value
	for k in range(-4,5):
		var spot := _cell(cell+axis*k)
		value += minf(spot.cost,20.)-1.
		if absi(k)<3 and spot.slab==INF: value += .5
	# Even ground for the hub itself, and no steep way out of it.
	for part in [[2,1,10.],[5,1,40.]]:
		var low := INF
		var high := -INF
		for k in range(-part[0],part[0]+1,part[1]):
			var y := maxf(_height(cell+axis*k),0.)
			low = minf(low,y)
			high = maxf(high,y)
		value += maxf(0.,high-low-part[2])*.2
	if value>=most: return value
	# Below every slab that the way out has to pass.
	var ground := 0.
	var roof := INF
	for k in range(-3,4): ground = maxf(ground,_height(cell+axis*k))
	for k in range(-6,7): roof = minf(roof,_cell(cell+axis*k).slab-under+maxf(0.,absi(k)-2.5)*GRID*ALPINE)
	value += clampf(ground+LOW-roof,0.,40.)
	for s in range(-HUB*2,HUB*2+1,96):
		if value>=most: break
		var q := Vector2(cell*GRID+Vector2i(128,128)-origin)+Vector2(axis)*s
		if absi(s)<=HUB and _nearest(busy[0],q)<150. or _nearest(busy[1],q)<(150. if absi(s)<=HUB else 45.): value += 4.
	return value


# Points of the trunks and of their slip roads by blocks of 256 m, in metres from
# the middle of an area.
func _busy(x: int,z: int,side: int) -> Array[Dictionary]:
	var size_ := Vector2(side,side)
	var lines := trunks.near(x,z,size_,0.)
	var slips := Links.new(trunks).near(x,z,size_,0.,lines)
	slips.append_array(Exits.new(trunks).around(x,z,size_,0.))
	var result: Array[Dictionary] = [{},{}]
	for n in 2:
		for line: Line in (slips if n else lines):
			var shift := Vector2(Ring.along(line.x-x)-(side>>1),line.z-z-(side>>1))
			var last := Vector2.INF
			for p in line.points:
				var q := Vector2(p.x,p.z)+shift
				if q.distance_squared_to(last)<900.: continue
				last = q
				if maxf(absf(q.x),absf(q.y))<side*.5: result[n].get_or_add(Vector2i((q/256.).floor()),[]).append(q)
	return result


static func _nearest(busy: Dictionary,p: Vector2) -> float:
	var cell := Vector2i((p/256.).floor())
	var best := 256.
	for dz in range(-1,2):
		for dx in range(-1,2):
			for q: Vector2 in busy.get(cell+Vector2i(dx,dz),[]): best = minf(best,p.distance_to(q))
	return best


# Its place on the map, the ground below and everything it has to pass.
func _lay(plain: Net.Line) -> Bed:
	var a := node(plain,0)
	var b := node(plain,1)
	var out := a.arm(plain,0)
	var back := b.arm(plain,1)
	var bed := Bed.new()
	var line := Line.new()
	bed.line = line
	line.key = plain.key
	line.id = absi(hash([line.key,region.world.sub_seed(614,GRID)]))
	line.road = false
	line.half = WIDTH*.5
	line.x = a.x
	line.z = a.z
	var track := plain as Freight.Track
	var to := Vector2(Ring.along(b.x-a.x),b.z-a.z)
	var path := PackedVector2Array()
	var least_ := INF
	var box := Rect2(plain.points[0],Vector2.ZERO)
	for p in plain.points: box = box.expand(p)
	var others := trunks.near(plain.x+floori(box.position.x),plain.z+floori(box.position.y),box.size,margin*GRID)
	for gap: float in [20000.,11000.,40000.]:
		between = gap
		var way := _dodge(line,_course(line,plain,a,b,out,back,Vector2.ZERO,to,others))
		var slow := _slow(way)
		if slow>=least_: continue
		least_ = slow
		path = way
		if slow==0.: break
	_even(line,_aside(line,path,others,Vector2(HUB if track.hubs[0] else FLAT,HUB if track.hubs[1] else FLAT)))
	for n in line.points.size():
		var x := line.x+roundi(line.points[n].x)
		var z := line.z+roundi(line.points[n].z)
		line.ground.append(region.world.height_at(x,z))
		var over := INF
		for slab in slabs(x,z): over = minf(over,slab[0])
		line.cover.append(over)
		bed.low.append(maxf(line.ground[n],0.)+LOWEST)
		bed.high.append(over-under)
	# How steep it may be. The ways through both meeting points are level, with
	# some more beside a hub, so that the rounding does not reach into it.
	var apron := HUB+ROUND*2/3
	var level := Vector2(apron if track.hubs[0] else FLAT,apron if track.hubs[1] else FLAT)
	var count := line.points.size()
	var reach := roundi(WAIST*.5/STEP)
	for n in range(1,count):
		var from := maxi(0,n-reach)
		var to_ := mini(count-1,n+reach)
		var land := absf(maxf(line.ground[to_],0.)-maxf(line.ground[from],0.))/((to_-from)*STEP)
		var most := clampf(land*1.1,STEEPEST,ALPINE)*SPARE
		bed.steps.append(0. if n*STEP<=level.x or (count-n)*STEP<=level.y else most*STEP)
	bed.sum()
	_cross(bed,others)
	bed.hurry(bed.over(bed.low))
	return bed


# Other lines on the same track out of a meeting point: line, end, and points
# until the decks are apart.
func _along_with(plain: Net.Line,far: int) -> Array:
	return _keep([region.world.world_seed,"along",plain.key,far],func() -> Array:
		var found := []
		var place := node(plain,far)
		var own := place.arm(plain,far)
		var line := _course_of(plain).line
		for arm in place.arms:
			if arm==own or arm.way!=own.way: continue
			var other := _course_of(arm.line).line
			var shift := Vector3(Ring.along(other.x-line.x),0,other.z-line.z)
			var count := 0
			var most := mini(line.points.size(),other.points.size())
			while count<most:
				var p := line.points[-1-count] if far else line.points[count]
				var q := other.points[-1-count] if arm.far else other.points[count]
				if p.distance_to(q+shift)>WIDTH+4.: break
				count += 1
			found.append([arm.line,arm.far,count])
		return found)


# On a shared track each line heeds what the others need there.
func _share(plain: Net.Line) -> Bed:
	var bed := _course_of(plain).copy()
	var last := bed.low.size()-1
	for far in 2:
		for item in _along_with(plain,far):
			var other := _course_of(item[0])
			var need := other.over(other.low)
			var end := need.size()-1
			for k in item[2]:
				var n: int = last-k if far else k
				var m: int = end-k if item[1] else k
				bed.low[n] = maxf(bed.low[n],need[m])
				bed.high[n] = minf(bed.high[n],other.high[m])
				if k:
					var a := n+1 if far else n
					bed.steps[a] = minf(bed.steps[a],other.steps[m+1 if item[1] else m])
	bed.sum()
	return bed


# Give way to cores in a wide bend where that is enough, else in a tighter one.
func _dodge(line: Line,path: PackedVector2Array) -> PackedVector2Array:
	var way: PackedVector2Array
	for room: float in [2600.,2200.,1800.,1500.]:
		dodge = room
		way = super(line,path)
		var clear := true
		for p in _steps(way,64.):
			var x := line.x+roundi(p.x)
			var z := line.z+roundi(p.y)
			if core_clear(x,z)<elbow-1. and not slabs(x,z).is_empty(): clear = false
		if clear: break
	return way


# Step aside for slip roads, in the smallest bend that does. Nothing moves within
# rest metres of either end.
func _aside(line: Line,path: PackedVector2Array,others: Array[Line],rest: Vector2) -> PackedVector2Array:
	var slips := _slips(line,path,others)
	if slips.is_empty(): return path
	var need := line.half+15.
	var after := 0
	for turn in 8:
		var way := _steps(path,64.)
		var from := -1
		var to := -1
		for n in range(after,way.size()):
			if _nearest(slips,way[n])>=need: continue
			if from<0: from = n
			elif (n-to)*64.>3000.: break
			to = n
		if from<0: break
		# Wide curves for choice. Tighter ones will do where there is no room.
		var best := PackedVector2Array()
		for radius: float in [TIGHT,TIGHT*.6]:
			best = _swerve(line,way,slips,need,Vector2i(from,to),rest,radius)
			if not best.is_empty(): break
		if best.is_empty():
			after = to+1
			continue
		best.append(path[-1])
		path = best
	return path


# The smallest bend round what is in the way from one step to another, or nothing.
func _swerve(line: Line,way: PackedVector2Array,slips: Dictionary,need: float,hit: Vector2i,rest: Vector2,radius: float) -> PackedVector2Array:
	var middle := (hit.x+hit.y)*32.
	var length := (way.size()-1)*64.
	for size_ in range(60,1000,30):
		for most: float in [6000.,3500.]:
			var reach := minf(most,minf(middle-rest.x,length-middle-rest.y))
			if reach<(hit.y-hit.x)*32.+400.: continue
			for side: float in [size_,-size_]:
				var bent := _bent(line,way,slips,need,middle,reach,side,radius)
				if not bent.is_empty(): return bent
	return PackedVector2Array()


# A path with a bend to one side, or nothing where that is too tight or runs into something.
func _bent(line: Line,way: PackedVector2Array,slips: Dictionary,need: float,middle: float,reach: float,side: float,radius: float) -> PackedVector2Array:
	var result := way.duplicate()
	var first := maxi(1,ceili((middle-reach)/64.))
	var last := mini(way.size()-2,floori((middle+reach)/64.))
	for n in range(first,last+1):
		result[n] += (way[n+1]-way[n-1]).normalized().orthogonal()*side*(.5+.5*cos(PI*(n*64.-middle)/reach))
		if _nearest(slips,result[n])<need: return PackedVector2Array()
	for n in range(maxi(4,first-4),mini(way.size()-5,last+4)+1):
		var turn := absf((result[n]-result[n-4]).angle_to(result[n+4]-result[n]))*radius
		if turn>256. and turn>absf((way[n]-way[n-4]).angle_to(way[n+4]-way[n]))*radius+1.: return PackedVector2Array()
		var x := line.x+roundi(result[n].x)
		var z := line.z+roundi(result[n].y)
		if core_clear(x,z)<elbow and not slabs(x,z).is_empty(): return PackedVector2Array()
	return result


# Points of slip roads at the height of the line, by blocks of 256 m, wherever it
# comes close to a trunk.
func _slips(line: Line,path: PackedVector2Array,others: Array[Line]) -> Dictionary:
	var roads := {}
	for other in others:
		if not other.road: continue
		var shift := Vector2(Ring.along(other.x-line.x),other.z-line.z)
		for n in range(0,other.points.size(),8): roads[Vector2i(((Vector2(other.points[n].x,other.points[n].z)+shift)/1024.).floor())] = true
	var tiles := {}
	for p in _steps(path,512.):
		var cell := Vector2i((p/1024.).floor())
		for dz in range(-1,2):
			for dx in range(-1,2): if roads.has(cell+Vector2i(dx,dz)): tiles[Vector2i((p/4096.).floor())] = true
	var known := {}
	for tile: Vector2i in tiles:
		var x := line.x+tile.x*4096
		var z := line.z+tile.y*4096
		var size_ := Vector2(4096,4096)
		for slip in Links.new(trunks).near(x,z,size_,300.,trunks.near(x,z,size_,300.)): known[slip] = true
		for slip in Exits.new(trunks).around(x,z,size_,300.): known[slip] = true
	var result := {}
	for slip in known:
		var shift := Vector2(Ring.along(slip.x-line.x),slip.z-line.z)
		for p: Vector3 in slip.points:
			var above := p.y-maxf(region.world.height_at(slip.x+roundi(p.x),slip.z+roundi(p.z)),0.)
			if above<8. or above>70.: continue
			var q := Vector2(p.x,p.z)+shift
			result.get_or_add(Vector2i((q/256.).floor()),[]).append(q)
	return result


# Pass below every trunk. Where the ground is too high for that, pass above it.
func _cross(bed: Bed,others: Array[Line]) -> void:
	var line := bed.line
	var grid := {}
	for other in others:
		var shift := Vector3(Ring.along(other.x-line.x),0,other.z-line.z)
		for p in other.points:
			var q := p+shift
			if line.bounds.grow(100.).has_point(Vector2(q.x,q.z)): grid.get_or_add(Vector2i(floori(q.x/64.),floori(q.z/64.)),[]).append([q,other])
	var runs := [] # First and last point, greatest height below and least height above.
	var open := {} # The latest one of each trunk.
	for n in line.points.size():
		var p := line.points[n]
		var cell := Vector2i(floori(p.x/64.),floori(p.z/64.))
		for dz in range(-1,2):
			for dx in range(-1,2):
				for item in grid.get(cell+Vector2i(dx,dz),[]):
					var q: Vector3 = item[0]
					var other: Line = item[1]
					if Vector2(q.x-p.x,q.z-p.z).length()>line.half+maxf(other.half,APRON)+10.: continue
					if not open.has(other) or n>open[other][1]+4:
						open[other] = [n,n,INF,-INF]
						runs.append(open[other])
					var run: Array = open[other]
					run[1] = n
					run[2] = minf(run[2],q.y-other.depth()-HEAD)
					run[3] = maxf(run[3],q.y+OVERPASS)
	for turn in 3:
		var least_ := bed.over(bed.low)
		var left := []
		for run in runs:
			var ground := -INF
			var roof := INF
			for n in range(run[0],run[1]+1):
				ground = maxf(ground,least_[n])
				roof = minf(roof,bed.high[n])
			if ground<=run[2] or run[3]>roof: left.append(run)
			else: for n in range(run[0],run[1]+1): bed.low[n] = maxf(bed.low[n],run[3])
		if left.size()==runs.size(): break
		runs = left
	for run in runs: for n in range(run[0],run[1]+1): bed.high[n] = minf(bed.high[n],run[2])


# Wider curves are tried first, and longer ways round last. An end in open
# country may also be left at a slant. The way starts from the other one, whose
# place is given.
func _streets(line: Line,guide: Guide,a: Vector2i,u: Vector2,b: Vector2i,v: Vector2,exact: bool,others: Array[Line],s: float,t: float) -> PackedVector2Array:
	var bound := exact and s==0.
	var path := PackedVector2Array()
	for form: Vector2i in [Vector2i(7,8),Vector2i(5,8),Vector2i(5,14)]:
		leg = form.x
		margin = form.y
		for turn: float in ([0.] if bound else [0.,PI*.25,-PI*.25]):
			if exact and not bound:
				path = super(line,guide,b,-v,a,-u.rotated(turn),false,others,s,t)
				path.reverse()
			else: path = super(line,guide,a,u,b,v.rotated(turn),exact,others,s,t)
			if not path.is_empty(): break
		if not path.is_empty(): break
	margin = 8
	return path


# Points at even distances along a path, from its start.
static func _steps(path: PackedVector2Array,step: float) -> PackedVector2Array:
	var even := PackedVector2Array([path[0]])
	var left := step
	for n in range(1,path.size()):
		var from := path[n-1]
		while from.distance_to(path[n])>=left:
			from = from.move_toward(path[n],left)
			even.append(from)
			left = step
		left -= from.distance_to(path[n])
	return even


# Joins its course as soon as wide curves allow, from either end.
func _open(path: PackedVector2Array,guide: Guide,u: Vector2,way: Vector2,s: float,v: Vector2,on: Vector2,t: float,ease_: float) -> void:
	ease_ = minf(ease_,maxf(bend,(t-s)*.4))
	var on_ := _join(guide,u,way,s,ease_,(t-s)*.5,false)
	var off := _join(guide,v,on,t,ease_,(t-s)*.5,true)
	var joined := PackedVector2Array([u])
	if off[0]-on_[0]>=1000.:
		joined.append_array(on_[1])
		_along(joined,guide,on_[0],off[0])
		joined.append_array(off[1])
	if joined.size()<2 or _tightest(joined)<TIGHT:
		var straight := PackedVector2Array([u])
		_ramp(straight,u,way,v,on)
		if joined.size()<2 or _tightest(straight)>_tightest(joined): joined = straight
	path.append_array(joined.slice(1))


# Where on its course a line gets to from a point, and how.
func _join(guide: Guide,p: Vector2,way: Vector2,s: float,ease_: float,most: float,back: bool) -> Array:
	var best := []
	var widest_ := -1.
	for part: float in [1.,1.3,1.7,2.2,.75]:
		var far := ease_*part+p.distance_to(guide.at(s))
		if far>most and part>1.: continue
		var at := s-far if back else s+far
		var ramp := PackedVector2Array([guide.at(at) if back else p])
		if back: _ramp(ramp,guide.at(at),guide.way(at),p,way)
		else: _ramp(ramp,p,way,guide.at(at),guide.way(at))
		var radius := minf(_tightest(ramp),TIGHT)
		if radius<=widest_: continue
		widest_ = radius
		best = [at,ramp.slice(1)]
		if radius==TIGHT: break
	return best


# Where an easy curve would be too tight, two arcs and a straight line instead.
func _ramp(path: PackedVector2Array,p: Vector2,u: Vector2,q: Vector2,v: Vector2) -> void:
	var easy := PackedVector2Array([p])
	_curve(easy,p,u,q,v)
	var tight := _tightest(easy)
	if tight<TIGHT:
		for radius: float in [FULL,TIGHT,TIGHT*.8,TIGHT*.6]:
			if radius<tight: break
			var way := _arced(p,u,q,v,radius)
			if way.size()*64.<easy.size()*64.*1.25+1000.:
				easy = way
				break
	path.append_array(easy.slice(1))


# Least radius along a path with a point every 64 m or so.
static func _tightest(path: PackedVector2Array) -> float:
	var best := INF
	for n in range(4,path.size()-4):
		var u := path[n]-path[n-4]
		var v := path[n+4]-path[n]
		best = minf(best,(u.length()+v.length())*.5/maxf(absf(u.angle_to(v)),.00001))
	return best


# The shortest way from one course to another in arcs of a radius.
static func _arced(p: Vector2,u: Vector2,q: Vector2,v: Vector2,radius: float) -> PackedVector2Array:
	var best := []
	var least_ := INF
	for a: float in [1.,-1.]:
		for b: float in [1.,-1.]:
			var c := p+u.rotated(PI*.5)*a*radius
			var d := q+v.rotated(PI*.5)*b*radius
			var reach := c.distance_to(d)
			if reach<1. or a!=b and reach<radius*2.: continue
			var way := (d-c)/reach
			if a!=b: way = way.rotated(a*asin(radius*2./reach))
			var straight := reach if a==b else sqrt(reach*reach-radius*radius*4.)
			var turns := [fposmod(a*u.angle_to(way),TAU),fposmod(b*way.angle_to(v),TAU)]
			for k in 2: if turns[k]>TAU-.001: turns[k] = 0.
			var total: float = (turns[0]+turns[1])*radius+straight
			if total<least_:
				least_ = total
				best = [a,b,c,d,turns,straight,way]
	if best.is_empty(): return PackedVector2Array([p,q])
	var path := PackedVector2Array([p])
	var steps := ceili(best[4][0]*radius/64.)
	for n in range(1,steps+1): path.append(best[2]+(p-best[2]).rotated(best[0]*best[4][0]*n/steps))
	var from := path[-1]
	steps = ceili(best[5]/64.)
	for n in range(1,steps+1): path.append(from+best[6]*best[5]*n/steps)
	from = path[-1]
	steps = ceili(best[4][1]*radius/64.)
	for n in range(1,steps+1): path.append(best[3]+(from-best[3]).rotated(best[1]*best[4][1]*n/steps))
	path[-1] = q
	return path


# Metres of a path in curves for less than 550 km/h. Those for less than 440 count for more.
static func _slow(path: PackedVector2Array) -> float:
	var even := _steps(path,256.)
	var total := 0.
	for n in range(2,even.size()-2):
		var turn := absf((even[n]-even[n-2]).angle_to(even[n+2]-even[n]))
		if turn*TIGHT>512.: total += 256.*4.
		elif turn*FULL>512.: total += 256.
	return total


func _entry(path: PackedVector2Array,_way: Vector2) -> Vector2: return (path[1]-path[0]).normalized()


func _exit(path: PackedVector2Array,_way: Vector2) -> Vector2: return (path[-1]-path[-2]).normalized()


# Height of a meeting point: no line there may have to climb too steeply, nor
# the next ones after it.
func _level(line: Net.Line,far: int) -> float:
	return _keep([region.world.world_seed,"freight level",line.ends[far]],func() -> float:
		var level := -INF
		for arm in node(line,far).arms: level = maxf(level,_climb_from(arm.line,arm.far,HOPS))
		return level)


func _climb_from(plain: Net.Line,far: int,hops: int) -> float:
	var bed := _bed(plain)
	var level := -INF
	for n in bed.low.size(): level = maxf(level,bed.low[n]+LOW-LOWEST-bed.drop(n,far))
	if hops:
		for arm in node(plain,1-far).arms:
			if arm.line.key!=plain.key: level = maxf(level,_climb_from(arm.line,arm.far,hops-1)-bed.fall[-1])
	return level


func _grade_of(plain: Net.Line) -> PackedFloat32Array:
	var bed := _bed(plain).copy()
	var count := bed.low.size()
	var ends_ := Vector2(_level(plain,0),_level(plain,1))
	var target: PackedFloat32Array
	for turn in 2:
		target = PackedFloat32Array()
		for n in count:
			var y := maxf(bed.low[n],minf(bed.low[n]+LOW-LOWEST,bed.high[n]))
			for far in 2: y = maxf(y,ends_[far]-bed.drop(n,far))
			target.append(y)
		target = bed.over(target)
		if turn or not bed.hurry(target): break
	var y := _smooth(target,ROUND/STEP/2)
	# Rounding cuts the crests. Raise them first, as far as both ends allow, and
	# go lower where a slab is in the way.
	for turn in 12:
		var add := PackedFloat32Array()
		add.resize(count)
		var fine := true
		for n in range(1,count-1):
			var more := bed.low[n]-y[n]
			if more<=0.: more = minf(0.,bed.high[n]-y[n])
			if absf(more)<.05: continue
			fine = false
			for k in range(maxi(0,n-8),mini(count,n+9)): if more>add[k] and more>0. or add[k]<=0. and more<add[k]: add[k] = more
		if fine: break
		for n in count: if add[n]: target[n] = minf(target[n]+add[n]*1.5,minf(ends_.x+bed.drop(n,0),ends_.y+bed.drop(n,1)))
		target = bed.over(target)
		y = _smooth(target,ROUND/STEP/2)
	return y


func _plan(plain: Net.Line) -> Line:
	var bed := _bed(plain)
	var line := Line.new()
	for name: String in ["key","id","road","half","x","z","length","bounds","ground","cover"]: line.set(name,bed.line.get(name))
	line.points = bed.line.points.duplicate()
	var y := _heights_of(plain)
	var last := y.size()-1
	var up := PackedFloat32Array()
	up.resize(y.size())
	# Lines on one track are at one height, and part from it slowly.
	for far in 2:
		for item in _along_with(plain,far):
			var other := _heights_of(item[0])
			var more := 0.
			for k in y.size():
				var n: int = last-k if far else k
				if k<item[2]: more = maxf(0.,other[-1-k if item[1] else k]-y[n])
				var part := more*smoothstep(FADE/STEP,0.,k-item[2])
				if k>=item[2] and part<=0.: break
				up[n] = maxf(up[n],part)
	for n in y.size():
		line.points[n].y = y[n]+up[n]
		if line.points[n].y<bed.low[n]-1. or line.points[n].y>bed.high[n]+1. or n and absf(line.points[n].y-line.points[n-1].y)>ALPINE*STEP: line.strained += 1
	return line
