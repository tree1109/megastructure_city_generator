extends RefCounted
## Elevated trunk roads and railways across the whole ring, drawn from the
## seed, the terrain and the construction drawings alone. Every window therefore
## finds the same line. The network says which places a line joins and roughly
## where. In open country it is followed as it is. A city is crossed along the
## street axes or their diagonals, so that a line passes between all columns,
## below the lowest slab, or between two storeys of a few giants.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Urban := preload("res://scripts/world/ring/urban_region.gd")
const Plate := Urban.Plate
const Runways := preload("res://scripts/world/ring/airport_plan.gd")
const Receiving := preload("res://scripts/world/ring/receiving_plan.gd")
const Net := preload("res://scripts/world/ring/trunk_network.gd")
const GRID := 1024
const TAIL := 150. # A road that ends at another one crosses it this far.
const STEP := 32. # Between surveyed points.
const HALF := 15.5
const HALL := 360. # Half length of a central station,
const VAULT := 50. # and half its width.
const RISE := 76. # Carriageway above grade.
const GRADE := .03
const BESIDE := 54. # Columns stay this far from the axis.
const OVER := 34. # Between two trunks crossing at a junction.
const BYPASS := 600. # A meeting point this close to another road goes above it.
const RAIL := 16. # Rails below the carriageway.
const PLATFORM := 176. # Half length of a station on a viaduct,
const APRON := 14.5 # and half its width.
const TRACKS := 7. # Half width of a railway on a viaduct of its own.
const ABYSS := -170. # Deeper water is crossed on floating towers
const LEAP := 2048. # this far apart.
const TOP := 125. # Metres a second at which trains run where nothing slows them, see trunk_train.gd.
const INTERVAL := TOP*270. # Metres between two trains of one direction.
const SWAY := 2.35 # Hardest pull to the side in a curve,
const SOFT := .45 # and change of speed on the way.
const GATE := .8 # Part of TOP at which trains pass from one section of the network to the next.
const PATCH := 128. # Metres between two speeds that a line knows.
# Where stations stand does not hang on how fast trains are, or they would move
# with every change of the timetable. By the cells of the network instead:
const YARD := 12800. # From a station to an end where trains turn back, and to any other if there is room,
const NEAR := 6263. # and at least, in such metres as make a whole number of
const SPREAD := 22410. # these between two gates.
const NOBODY := -9999
const SHED := 190. # From an end where they turn back.
const LEVEL := 6 # Points to both sides of a station that lie flat and straight.
const RIDE := 35. # Carriageway above the street of a deck.
const ROOM := 95. # Clear height needed for a passage between two storeys.
const DIRS := [Vector2i(1,0),Vector2i(1,1),Vector2i(0,1),Vector2i(-1,1),Vector2i(-1,0),Vector2i(-1,-1),Vector2i(0,-1),Vector2i(1,-1)]


# A passage between two storeys, in metres along the trunk.
class Pass:
	var from: float
	var to: float
	var level: int
	var station := -1. # Middle of a central station.


enum { PLAIN, TALL, CABLE, STREET, SLIP, DEEP, HALT }

# A stretch carried in one way. Posts are metres along the trunk.
class Span:
	var from: float
	var to: float
	var kind: int
	var posts := PackedFloat32Array()
	var reach := 0. # Of the cables on either side of a pylon.


class Line:
	var id: int
	var key: Vector4i
	var x: int # World metres of the local origin.
	var z: int
	var rail := false
	var road := true # Otherwise a railway alone, its rails at the height of the points.
	var ends := Vector2i.ONE # Do trains turn back at the first and at the last point?
	# Trains are timed by a way on which all run equally fast.
	var start := 0. # Of it before the first point,
	var pace := 1. # and metres of it to one along this line, on the whole.
	var tempo := PackedFloat32Array() # Speed at every PATCH and at the last point, as a part of TOP.
	var way := PackedFloat64Array() # Metres of it from the first point to there.
	var timed := false
	var spread := 1. # Metres by the network's cells to one along this line.
	var link := false # A slip road of an interchange.
	var foot := -1. # Metres along from which it lies on the ground.
	var half := HALF
	var step := STEP
	var points := PackedVector3Array()
	var ground := PackedFloat32Array()
	var cover := PackedFloat32Array() # Lowest slab overhead, or INF.
	var passes: Array[Pass] = []
	var spans: Array[Span] = []
	var alive := false # Trains still run by themselves, and nothing has fallen.
	var breaks: Array[Vector2] = [] # Stretches lost since.
	var tube := Vector2.ZERO # An older sealed line beside this one, from and to.
	var halt := -1. # Middle of a station on the viaduct itself.
	var stranded := -1. # Front of a train that never arrived.
	var bounds: Rect2
	var length: float
	var strained := 0 # Points that miss a clearance.

	func at(s: float) -> Vector3:
		var u := clampf(s/step,0.,points.size()-1.001)
		return points[int(u)].lerp(points[int(u)+1],u-int(u))

	func along(s: float) -> Vector3:
		var i := clampi(int(s/step),1,points.size()-2)
		return (points[i+1]-points[i-1]).normalized()

	# Metres of the trains' way from the first point to a place.
	func way_to(s: float) -> float:
		var n := clampi(int(s/PATCH),0,way.size()-2)
		return way[n]+(s-n*PATCH)*2./(tempo[n]+tempo_at(s))

	# The place there.
	func place_of(u: float) -> float:
		var n := clampi(way.bsearch(u)-1,0,way.size()-2)
		var t := (u-way[n])/(way[n+1]-way[n])
		return n*PATCH+(tempo[n]+(tempo[n+1]-tempo[n])*t*.5)*(u-way[n])

	func take(other: Line) -> void:
		alive = other.alive
		ends = other.ends
		start = other.start
		pace = other.pace
		spread = other.spread
		tempo = other.tempo
		way = other.way
		timed = true

	func tempo_at(s: float) -> float:
		var n := clampi(int(s/PATCH),0,way.size()-2)
		return sqrt(lerpf(tempo[n]*tempo[n],tempo[n+1]*tempo[n+1],clampf((s-n*PATCH)/(minf(length,(n+1)*PATCH)-n*PATCH),0.,1.)))

	# From the points down to the rails, and to the lowest part.
	func drop() -> float: return RAIL if road else 0.

	func depth() -> float: return 3. if link else (6. if not road else (RAIL+6. if rail else 7.))

	# Half width of whatever is up there.
	func half_at(s: float) -> float: return APRON if halt>=0. and absf(s-halt)<PLATFORM+step else half

	func level_at(s: float) -> int:
		for p in passes:
			if s>=p.from and s<=p.to: return p.level
		return -1


static var _kept := {}
static var _gate := Mutex.new()
var region: Urban
var net: Net
# Another kind of line may set these for itself.
var margin := 6 # Grid cells a line may stray from its course in a city.
var bend := 5000. # Length of a transition between two courses.
var swing := 1.6 # It takes this many times longer out of a side road.
var drift := 9000. # A meeting point that moves takes the course along this far.
var suburb := 10000. # Beyond this distance from a meeting point cities do not bind its axes.
var lead := 1300. # Straight before an interchange.
var between := 11000. # Cities closer than this are crossed in one go.
var hold := 0. # Straight left at both ends of a way along streets.
var leg := 4 # Fewest grid cells between two turns.
var widest := 4900. # Radius of a curve below a city.
var dodge := 1500. # Metres before and after a core over which a line gives way.
var least := 48. # Carriageway above grade where a city hangs low.
var under := 58. # Carriageway below a slab: girders, signs and lamps.
var elbow := HALF+22. # Between the axis and the rim of a core.
var crowd := 1.5 # Price of a street that already has a trunk.
var _cells := {}
var _tiles := {}
var _heights: Dictionary[Vector2i,float] = {}
var _frames := {} # Outer frames of the storeys of each project, for a quick look.
var lost := 0 # Cities crossed without regard to their streets.
var _overhead := [] # Storeys above every second point of the trunk being drawn.


func _init(source: Urban) -> void:
	region = source
	net = Net.new(source)
	net.hurry = true


# A meeting point of the network, with the course of every line that leaves it.
class Meeting:
	var x: int # World metres.
	var z: int
	var cell: Vector2i # Of the survey.
	var way := Vector2.RIGHT # Axis of the main road.
	var city := false
	var base := 0.
	var arms: Array[Arm] = []
	var roads := 0

	func arm(line: Net.Line,far: int) -> Arm:
		for a in arms: if a.line.key==line.key and a.far==far: return a
		return null


class Arm:
	var line: Net.Line
	var far: int
	var way: Vector2 # Unit, away from the node.
	var high := 0. # Above its base.
	var side := false # Ends at or crosses the main road.
	var tail := 0. # Starts this far behind the node.


# Trunks near an area given in world metres.
func near(x: int,z: int,size: Vector2,reach := 0.) -> Array[Line]:
	var found: Array[Line] = []
	for plain in net.near(x,z,size,reach+margin*GRID+1000.):
		var line := trunk(plain)
		var shift := Vector2(Ring.along(line.x-x),line.z-z)
		if Rect2(line.bounds.position+shift,line.bounds.size).grow(reach+40.).intersects(Rect2(Vector2.ZERO,size)): found.append(line)
	return found


func _keep(token: Array,make: Callable) -> Variant:
	_gate.lock()
	var known = _kept.get(token)
	_gate.unlock()
	if known!=null: return known
	known = make.call()
	_gate.lock()
	if _kept.size()>900: _kept.clear()
	_kept[token] = known
	_gate.unlock()
	return known


func trunk(plain: Net.Line) -> Line:
	var line := _shape(plain)
	if not line.rail or not line.road: return line
	# The timetable asks for the shape of other lines, so a road gets its trains last.
	var trains: Line = _keep([region.world.world_seed,"times",plain.key],_times.bind(plain,line))
	_gate.lock()
	if not line.timed: line.take(trains)
	_gate.unlock()
	return line


func _shape(plain: Net.Line) -> Line: return _keep([region.world.world_seed,plain.key],_plan.bind(plain))


func _times(plain: Net.Line,shape: Line) -> Line:
	var line := Line.new()
	line.points = shape.points
	line.length = shape.length
	_service(line,plain,node(plain,0),node(plain,1))
	return line


# Any line that ends there says where to look.
func node(line: Net.Line,far: int) -> Meeting:
	return _keep([region.world.world_seed,line.ends[far]],_meet.bind(line,far))


func _meet(from: Net.Line,far: int) -> Meeting:
	var cell := from.ends[far]
	var p := from.points[-1] if far else from.points[0]
	var node := Meeting.new()
	node.x = Ring.along(from.x+roundi(p.x))
	node.z = from.z+roundi(p.y)
	var roads: Array[Arm] = []
	var rails: Array[Arm] = []
	for line in net.near(node.x-8,node.z-8,Vector2(16,16)):
		for end in 2:
			if line.ends[end]!=cell: continue
			var arm := Arm.new()
			arm.line = line
			arm.far = end
			arm.way = (line.points[-2]-line.points[-1] if end else line.points[1]-line.points[0]).normalized()
			(rails if line.kind==Net.RAIL else roads).append(arm)
	var order := func(a: Arm,b: Arm) -> bool: return a.line.key<b.line.key if a.line.key!=b.line.key else a.far<b.far
	roads.sort_custom(order)
	rails.sort_custom(order)
	node.arms.append_array(roads)
	node.arms.append_array(rails)
	node.roads = roads.size()
	if roads.size()>2: _settle(node)
	node.city = _near_city(node.x,node.z)
	node.cell = Vector2i(floori(float(node.x)/GRID),floori(float(node.z)/GRID))
	# The two that go on most nearly straight make the main road.
	var main := _pair(roads if not roads.is_empty() else rails)
	node.way = _axis(main,node.city,node.arms.size()<3)
	if node.city:
		var spot := _lane(node.cell,node.way)
		node.x = spot.x
		node.z = spot.y
	var ground := maxf(region.world.height_at(node.x,node.z),0.)
	node.base = ground+RISE
	var low := INF
	for slab in slabs(node.x,node.z): low = minf(low,slab[0])
	node.base = maxf(minf(node.base,low-under),ground+least)
	if roads.size()==2: node.base = _step_over(node,low-under)
	if not roads.is_empty():
		var taken := {}
		for arm in main: _face(arm,node.way,taken)
		for arm in roads:
			if arm in main: continue
			var across := node.way.orthogonal()
			_face(arm,across if arm.way.dot(across)>=0. else -across,taken)
			arm.side = true
			arm.high = OVER
		if roads.size()==3: for arm in roads: if arm.side: arm.tail = TAIL
	if roads.is_empty(): node.base = minf(node.base,_road_at(node)-RAIL)
	if not rails.is_empty():
		var through := _through(node.arms)
		var axis := Vector2.ZERO
		var high := -RAIL if not roads.is_empty() else 0.
		for arm in roads:
			if arm.line.kind&Net.RAIL:
				axis = arm.way
				high = arm.high-RAIL
				break
		if axis==Vector2.ZERO: axis = _axis(through if through else _pair(rails),node.city,node.arms.size()<3)
		for arm in rails:
			arm.way = axis if arm.way.dot(axis)>=0. else -axis
			arm.high = high
		# Trains do not turn round here, whatever the network looks like.
		if through.size()==2 and through[0].way.dot(through[1].way)>.99:
			var last := through[1] if through[1] in rails else through[0]
			if last in rails: last.way = -last.way
	return node


# Lowest road that passes where only railways meet. They stay below it here too.
func _road_at(node: Meeting) -> float:
	var low := INF
	for other in net.near(node.x,node.z,Vector2.ZERO,margin*GRID*2.):
		if other.kind==Net.RAIL: continue
		var line := _shape(other)
		var p := Vector2(Ring.along(node.x-line.x),node.z-line.z)
		if not line.bounds.grow(100.).has_point(p): continue
		for q in line.points:
			if Vector2(q.x,q.z).distance_squared_to(p)<pow(HALF+TRACKS+14.,2.): low = minf(low,q.y)
	return low


# The two arms by which trains go on through a meeting point, if there are two.
func _through(arms: Array[Arm]) -> Array[Arm]:
	var found: Array[Arm] = []
	for arm in arms: if arm.line.kind&Net.RAIL and _runs_on(arm.line)!=NOBODY: found.append(arm)
	return found if found.size()==2 else ([] as Array[Arm])


# Two roads that go on from each other close to a third climb above it here, as
# there is no room left to do so on the way. Only roads with an earlier key
# count, or two could wait for each other.
func _step_over(node: Meeting,limit: float) -> float:
	var base := node.base
	for plain in net.near(node.x,node.z,Vector2.ZERO,3000.):
		if plain.kind==Net.RAIL or not plain.key<node.arms[0].line.key: continue
		if self.node(plain,0).arm(plain,0).side or self.node(plain,1).arm(plain,1).side: continue
		var line := _shape(plain)
		var shift := Vector2(Ring.along(line.x-node.x),line.z-node.z)
		if not line.bounds.grow(BYPASS).has_point(-shift): continue
		var best := BYPASS
		for p in line.points:
			var away := (Vector2(p.x,p.z)+shift).length()
			if away>=best: continue
			best = away
			if p.y+OVER<=limit: base = maxf(node.base,p.y+OVER)
	return base


static func _face(arm: Arm,way: Vector2,taken: Dictionary) -> void:
	for turn: float in [0.,PI,PI*.25,-PI*.25,PI*.75,-PI*.75]:
		var wish := way.rotated(turn)
		var slot := roundi(wish.angle()*32./PI)&63
		if taken.has(slot): continue
		taken[slot] = true
		arm.way = wish
		return


static func _pair(arms: Array[Arm]) -> Array[Arm]:
	var best: Array[Arm] = [arms[0]]
	var score := INF
	for i in arms.size():
		for k in i:
			var value := arms[i].way.dot(arms[k].way)
			for arm: Arm in [arms[i],arms[k]]: value -= (.3 if arm.line.kind&Net.ROAD else 0.)+(.4 if arm.line.kind&Net.RAIL else 0.)
			if value<score:
				score = value
				best = [arms[k],arms[i]]
	return best


static func _axis(pair: Array[Arm],city: bool,slant: bool) -> Vector2:
	var way := (pair[0].way-pair[-1].way if pair.size()>1 else pair[0].way).normalized()
	if way==Vector2.ZERO: way = pair[0].way
	return _street(way,slant) if city else way


# The nearest direction a line may take between the columns.
static func _street(way: Vector2,slant := true) -> Vector2:
	if slant: return Vector2(DIRS[_heading(way)]).normalized()
	return Vector2(signf(way.x),0) if absf(way.x)>=absf(way.y) else Vector2(0,signf(way.y))


# Where a line with some direction passes through a cell, in world metres: in
# the middle of a street, or on the one diagonal of every four that is free.
static func _lane(cell: Vector2i,way: Vector2) -> Vector2i:
	var at := cell*GRID+Vector2i(128,128)
	if absf(way.x*way.y)<.01: return at
	var sum := 1 if way.x*way.y<0. else -1
	var here := (256 if sum>0 else 0)
	return at+Vector2i(roundi(snappedf(here-640.,1024.)+640.)-here,0)


# An interchange wants room: open, dry and even land not far away.
func _settle(node: Meeting) -> void:
	var middle := Vector2i(floori(float(node.x)/GRID),floori(float(node.z)/GRID))
	var best := middle
	var score := INF
	for dz in range(-5,6):
		for dx in range(-5,6):
			var away := Vector2(dx,dz).length()
			if away>5.5 or away*.35>=score: continue
			var value := away*.35
			for side: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				var spot := _cell(middle+Vector2i(dx,dz)+side)
				value += minf(spot.cost,20.)-1.+(0. if spot.slab==INF else 1.5)
				if value>=score: break
			if value<score:
				score = value
				best = middle+Vector2i(dx,dz)
	node.x = best.x*GRID+128
	node.z = best.y*GRID+128


func _near_city(x: int,z: int) -> bool:
	var at := Vector2i(floori(float(x)/GRID),floori(float(z)/GRID))
	var r := ceili(suburb/GRID)
	for dz in range(-r,r+1):
		for dx in range(-r,r+1):
			if dx*dx+dz*dz<=r*r and _cell(at+Vector2i(dx,dz)).slab<INF: return true
	return false


# One square kilometre of the survey: price of passing, terrain, lowest slab.
class Spot:
	var cost: float
	var ground: float
	var slab := INF


func _cell(at: Vector2i) -> Spot:
	if _cells.has(at): return _cells[at]
	var spot := Spot.new()
	_cells[at] = spot
	var x := at.x*GRID+128
	var z := at.y*GRID+128
	spot.cost = 1.
	if absi(z)>Ring.HALF-3072 or absi(Ring.wall_offset(x))<4096:
		spot.cost = INF
		return spot
	var h := _height(at)
	spot.ground = h
	if h<0.: spot.cost += .5-h/80.+(8. if h<-170. else 0.)
	elif h>1800.: spot.cost += (h-1800.)/400.
	var slope := Vector2(_height(at+Vector2i.RIGHT)-h,_height(at+Vector2i.DOWN)-h).length()/GRID
	spot.cost += maxf(0.,slope-.03)*50.
	for slab in slabs(x,z): spot.slab = minf(spot.slab,slab[0])
	if spot.slab-under-maxf(h,0.)<least+20.: spot.cost += 12.
	return spot


func _height(at: Vector2i) -> float:
	if not _heights.has(at): _heights[at] = region.world.height_at(at.x*GRID+128,at.y*GRID+128)
	return _heights[at]


# Projects whose drawings may reach a point, by blocks of 8 km.
func _over(x: int,z: int) -> Array:
	var tile := Vector2i(x>>13,z>>13)
	if _tiles.has(tile): return _tiles[tile]
	var found := []
	_tiles[tile] = found
	var low := Vector2i(tile.x*32-1,tile.y*32-1)
	var area := Rect2i(low,Vector2i.ONE*34)
	var at := tile*8192
	for b in range((at.y-29000)>>14,((at.y+8192+29000)>>14)+1):
		for a in range((at.x-29000)>>14,((at.x+8192+29000)>>14)+1):
			for plan in region.structures(a,b):
				if not Rect2i(plan.anchor+plan.reach.position,plan.reach.size).intersects(area): continue
				plan.engineer(region.world)
				if plan.storeys.is_empty(): continue
				found.append(plan)
				if _frames.has(plan): continue
				var frames: Array[Rect2] = []
				var whole := Rect2()
				for storey in plan.storeys:
					var frame := Rect2(storey.loops[0][0],Vector2.ZERO)
					for p in storey.loops[0]: frame = frame.expand(p)
					frames.append(frame.grow(.01))
					whole = frames[0] if frames.size()==1 else whole.merge(frame.grow(.01))
				frames.append(whole)
				_frames[plan] = frames
	return found


# Storeys over one point, as pairs of elevation and project.
func slabs(x: int,z: int) -> Array:
	var found := []
	for plan: Plate.Structure in _over(x,z):
		var p := Vector2(posmod(x-plan.anchor.x*Plate.BAY+Ring.X_LIMIT,Ring.LENGTH)-Ring.X_LIMIT,z-plan.anchor.y*Plate.BAY)/Plate.BAY
		var frames: Array[Rect2] = _frames[plan]
		if not frames[-1].has_point(p): continue
		for n in plan.storeys.size():
			if frames[n].has_point(p) and plan.storeys[n].contains(p): found.append([plan.storeys[n].y,plan])
	return found


func _plan(plain: Net.Line) -> Line:
	var a := node(plain,0)
	var b := node(plain,1)
	var out := a.arm(plain,0)
	var back := b.arm(plain,1)
	var line := Line.new()
	line.key = plain.key
	line.id = absi(hash([line.key,region.world.sub_seed(612,GRID)]))
	line.road = plain.kind!=Net.RAIL
	line.rail = plain.kind&Net.RAIL!=0
	line.half = HALF if line.road else TRACKS
	line.x = a.x
	line.z = a.z
	var others: Array[Line] = []
	if not line.road: others = _roads(plain)
	else:
		if out.side: others = _mains(a)
		if back.side: others.append_array(_mains(b))
		for twin in _twins(plain,a,b): others.append(twin)
	if others.is_empty() and line.rail: # The timetable has asked already.
		var known := _outline(plain)
		line.points = known.points.duplicate()
		line.length = known.length
		line.bounds = known.bounds
	else: _trace(line,plain,a,b,out,back,others)
	line.alive = line.rail and _runs_on(plain)!=NOBODY
	if line.rail and not line.road: _service(line,plain,a,b)
	_grade(line,a.base+out.high,b.base+back.high)
	var pins := _pin(line,others,[a.arms.size()>1,b.arms.size()>1],[line.road and not out.side,line.road and not back.side])
	_climb(line,pins)
	_halt(line)
	_spans(line)
	return line


# Of two roads between the same two meetings that each give way at one of them,
# the later one passes above the other in between.
func _twins(plain: Net.Line,a: Meeting,b: Meeting) -> Array[Line]:
	var found: Array[Line] = []
	if a.arm(plain,0).side==b.arm(plain,1).side: return found
	for arm in a.arms:
		var other := arm.line
		if other.kind!=Net.RAIL and other.key<plain.key and other.ends==plain.ends and node_of(other,0).side!=node_of(other,1).side: found.append(_shape(other))
	return found


# The main road of a fork, for the other one to pass above it wherever they meet
# again. A road that gives way elsewhere is left out, or two could wait for each other.
func _mains(node: Meeting) -> Array[Line]:
	var found: Array[Line] = []
	for arm in node.arms:
		if arm.side or arm.line.kind==Net.RAIL or node_of(arm.line,1-arm.far).side: continue
		found.append(_shape(arm.line))
	return found


func node_of(line: Net.Line,far: int) -> Arm: return node(line,far).arm(line,far)


# Roads that a railway may meet. They never ask back.
func _roads(plain: Net.Line) -> Array[Line]:
	var box := Rect2(plain.points[0],Vector2.ZERO)
	for p in plain.points: box = box.expand(p)
	var found: Array[Line] = []
	for other in net.near(plain.x+floori(box.position.x),plain.z+floori(box.position.y),box.size,margin*GRID*2.): if other.kind!=Net.RAIL: found.append(_shape(other))
	return found


# The network's course, with its ends moved to the meeting points.
class Guide:
	var points: PackedVector2Array
	var along := PackedFloat32Array([0.])
	var length := 0.

	func _init(source: PackedVector2Array,shift: Vector2,to: Vector2,far: float) -> void:
		var total := 0.
		for n in range(1,source.size()): total += source[n].distance_to(source[n-1])
		var ease_ := minf(far,total*.5)
		var walked := 0.
		for n in source.size():
			if n: walked += source[n].distance_to(source[n-1])
			points.append(source[n]+shift-shift*smoothstep(ease_,0.,walked)+(to-source[-1]-shift)*smoothstep(ease_,0.,total-walked))
			if n:
				length += points[n].distance_to(points[n-1])
				along.append(length)

	func at(s: float) -> Vector2:
		var n := clampi(along.bsearch(s),1,points.size()-1)
		return points[n-1].lerp(points[n],clampf((s-along[n-1])/maxf(.001,along[n]-along[n-1]),0.,1.))

	func way(s: float) -> Vector2: return (at(minf(length,s+500.))-at(maxf(0.,s-500.))).normalized()


# Where a line runs, as a dense path from its first point to its last.
func _course(line: Line,plain: Net.Line,a: Meeting,b: Meeting,out: Arm,back: Arm,from: Vector2,to: Vector2,others: Array[Line]) -> PackedVector2Array:
	var guide := Guide.new(plain.points,Vector2(Ring.along(plain.x-a.x),plain.z-a.z),Vector2(Ring.along(b.x-a.x),b.z-a.z),drift)
	# Stretches below cities, joined and with some room before and after.
	var runs: Array[Vector2] = []
	for n in ceili(guide.length/256.)+1:
		var s := minf(n*256.,guide.length)
		var p := guide.at(s)
		if slabs(line.x+roundi(p.x),line.z+roundi(p.y)).is_empty(): continue
		if not runs.is_empty() and s-runs[-1].y<between: runs[-1].y = s
		else: runs.append(Vector2(s,s))
	var ends: Array[Array] = [[from,out.way,0.]] # Point, heading and place on the guide.
	var towns: Array[PackedVector2Array] = []
	for run in runs:
		var s := run.x-2500.
		var t := run.y+2500.
		var first := s<bend+2000.
		var last := t>guide.length-bend-2000.
		if first and not a.city or last and not b.city: continue
		if first: s = 0.
		if last: t = guide.length
		# Where the streets do not lead up to a meeting point, only as far as they do.
		var path: PackedVector2Array
		var u: Vector2
		var v: Vector2
		for attempt in 4:
			if attempt==1 and not last or attempt==2 and not first or attempt==3 and not (first and last): continue
			var head := first and not attempt&2
			var tail := last and not attempt&1
			var s_ := s if head or not first else bend+1000.
			var t_ := t if tail or not last else guide.length-bend-1000.
			if t_-s_<6000.: continue
			u = out.way if head else _street(guide.way(s_))
			v = -back.way if tail else _street(guide.way(t_))
			path = _streets(line,guide,a.cell if head else _corner(line,guide.at(s_)),u,b.cell if tail else _corner(line,guide.at(t_)),v,tail,others,s_,t_)
			if path.is_empty(): continue
			first = head
			last = tail
			s = s_
			t = t_
			break
		if path.is_empty():
			lost += 1
			continue
		if first: path[0] = from
		if last: path[-1] = to
		towns.append(path)
		ends.append([path[0],_entry(path,u),s])
		ends.append([path[-1],_exit(path,v),t])
	ends.append([to,-back.way,guide.length])
	var path := PackedVector2Array([from])
	for n in ends.size()/2:
		var p: Array = ends[2*n]
		var q: Array = ends[2*n+1]
		if p[2]<q[2]:
			var u: Vector2 = p[0]+p[1]*(lead+out.tail if n==0 and a.roads>2 else 0.)
			var v: Vector2 = q[0]-q[1]*(lead+back.tail if n==ends.size()/2-1 and b.roads>2 else 0.)
			path.append(u)
			_open(path,guide,u,p[1],p[2],v,q[1],q[2],bend*(swing if n==0 and out.side or n==ends.size()/2-1 and back.side else 1.))
			path.append(q[0])
		if n<towns.size(): path.append_array(towns[n])
	return path


# Which way a line enters and leaves the streets.
func _entry(_path: PackedVector2Array,way: Vector2) -> Vector2: return way


func _exit(_path: PackedVector2Array,way: Vector2) -> Vector2: return way


# Where the streets were left a core column may stand in the way. The line
# swings round it, in a curve too wide to notice.
func _dodge(line: Line,path: PackedVector2Array) -> PackedVector2Array:
	var need := line.half+22.
	for turn in 6:
		var along := PackedFloat32Array([0.])
		for n in range(1,path.size()): along.append(along[-1]+path[n].distance_to(path[n-1]))
		var length := along[-1]
		var pushes := [] # Place, sideways.
		for n in range(1,path.size()):
			var a := path[n-1]
			var b := path[n]
			var core := _core_beside(line.x+roundi(b.x),line.z+roundi(b.y),need+90.)
			if core==Vector2i.MAX or slabs(line.x+roundi(b.x),line.z+roundi(b.y)).is_empty(): continue
			var c := Vector2(core.x-line.x,core.y-line.z)
			var foot := Geometry2D.get_closest_point_to_segment(c,a,b)
			var away := foot.distance_to(c)-70.
			if away>=need: continue
			var side := (b-a).normalized().orthogonal()
			var sign_ := 1. if side.dot(foot-c)>=0. else -1.
			pushes.append([along[n-1]+foot.distance_to(a),(need+2.-away)*sign_,core])
		if pushes.is_empty(): break
		# The nearest approach to each core counts.
		var most := {}
		for push in pushes: if not most.has(push[2]) or absf(push[1])>absf(most[push[2]][1]): most[push[2]] = push
		var result := path.duplicate()
		for push in most.values():
			var room := clampf(minf(push[0],length-push[0]),1.,dodge)
			for n in range(1,path.size()-1):
				var w := smoothstep(room,0.,absf(along[n]-push[0]))
				if w>0.: result[n] += (path[n+1]-path[n-1]).normalized().orthogonal()*push[1]*w
		path = result
	return path


static func _core_beside(x: int,z: int,within: float) -> Vector2i:
	var i := floori(x/256.+.5)
	var k := floori(z/256.+.5)
	for dk in range(-1,2):
		for di in range(-1,2):
			if posmod(k+dk,4)==2 and posmod(i+di,4)==2+(((k+dk)>>2)&1) and Vector2(x-(i+di)*256,z-(k+dk)*256).length()<within+70.: return Vector2i(i+di,k+dk)*256
	return Vector2i.MAX


# Open country: follow the guide, with an easy curve into and out of it.
func _open(path: PackedVector2Array,guide: Guide,u: Vector2,way: Vector2,s: float,v: Vector2,on: Vector2,t: float,ease_: float) -> void:
	ease_ = minf(ease_,maxf(bend,(t-s)*.4))
	var s1 := s+ease_+u.distance_to(guide.at(s))
	var t1 := t-ease_-v.distance_to(guide.at(t))
	if t1-s1<1000.:
		_curve(path,u,way,v,on)
		return
	_curve(path,u,way,guide.at(s1),guide.way(s1))
	_along(path,guide,s1,t1)
	_curve(path,guide.at(t1),guide.way(t1),v,on)


# The guide itself has corners every kilometre, too slight to see.
static func _along(path: PackedVector2Array,guide: Guide,s1: float,t1: float) -> void:
	var count := ceili((t1-s1)/500.)
	for n in count: _curve(path,guide.at(lerpf(s1,t1,float(n)/count)),guide.way(lerpf(s1,t1,float(n)/count)),guide.at(lerpf(s1,t1,float(n+1)/count)),guide.way(lerpf(s1,t1,float(n+1)/count)))


static func _curve(path: PackedVector2Array,p: Vector2,u: Vector2,q: Vector2,v: Vector2) -> void:
	var reach := p.distance_to(q)
	var count := maxi(1,ceili(reach/64.))
	for n in range(1,count+1):
		var t := float(n)/count
		var s := 1.-t
		path.append(p*(s*s*(1.+2.*t))+u*reach*(s*s*t)+q*(t*t*(3.-2.*t))-v*reach*(t*t*s))


static func _corner(line: Line,p: Vector2) -> Vector2i:
	return Vector2i(roundi((line.x+p.x-128.)/GRID),roundi((line.z+p.y-128.)/GRID))


# A way through a city, from the first point of the line. It ends in a given
# cell, or at one side of it if nothing is there to meet. Empty if there is none.
func _streets(line: Line,guide: Guide,a: Vector2i,u: Vector2,b: Vector2i,v: Vector2,exact: bool,others: Array[Line],s: float,t: float) -> PackedVector2Array:
	b.x = a.x+Ring.along((b.x-a.x)*GRID)/GRID
	var marks := PackedVector2Array()
	var from := Vector2(Ring.along(line.x-a.x*GRID)-128,line.z-128)
	var count := maxi(1,ceili((t-s)/1500.))
	for n in count+1: marks.append((guide.at(lerpf(s,t,float(n)/count))+from)/GRID+Vector2(a.x,0))
	var busy := {}
	for other in others:
		var shift := Ring.along(other.x-a.x*GRID)-128.
		for n in range(0,other.points.size(),16):
			var o := other.points[n]
			busy[Vector2i(a.x+roundi((shift+o.x)/GRID),roundi((other.z+o.z-128.)/GRID))] = true
	var route := _search(a,b,_heading(u),_heading(v),exact,marks,busy)
	if route.is_empty(): return PackedVector2Array()
	var path := _arcs(route,a)
	var length := 0.
	for n in range(1,path.size()): length += path[n].distance_to(path[n-1])
	if length>(t-s)*1.3+3000.: return PackedVector2Array() # Round and round.
	var shift_ := Vector2(Ring.along(a.x*GRID+128-line.x),a.y*GRID+128-line.z)
	for n in path.size(): path[n] += shift_
	return path


static func _heading(way: Vector2) -> int: return posmod(roundi(way.angle()*4./PI),8)


# Shortest way over the survey grid that keeps to its course. A turn is one
# eighth and is followed by a straight of leg cells, so that wide curves always fit.
func _search(a: Vector2i,b: Vector2i,heading: int,arrive: int,exact: bool,marks: PackedVector2Array,busy: Dictionary) -> Array:
	var box := Rect2i(a,Vector2i.ONE).expand(b)
	for mark in marks: box = box.expand(Vector2i(mark.round()))
	box = box.grow(margin)
	# Leave straight, for the first curve to fit.
	var start := Vector3i(a.x+DIRS[heading].x*leg,a.y+DIRS[heading].y*leg,heading)
	var cost := {start:0.}
	var via := {}
	var closed := {}
	var stray := {}
	var heap := [[0.,start]]
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var at: Vector3i = top[1]
		if closed.has(at): continue
		closed[at] = true
		var off := Vector2i(at.x-b.x,at.y-b.y)
		if at.z==arrive and (off==Vector2i.ZERO or not exact and off.length_squared()<=10 and off.x*DIRS[arrive].x+off.y*DIRS[arrive].y>=0):
			var route := [at]
			while at!=start:
				at = via[at]
				route.append(at)
			route.append(Vector3i(a.x,a.y,heading))
			route.reverse()
			return route
		for turn: int in [0,-1,1]:
			var dir := posmod(at.z+turn,8)
			var way: Vector2i = DIRS[dir]
			var total: float = cost[at]+(0. if turn==0 else 2.2)
			var p := Vector2i(at.x,at.y)
			var length := 1.414 if dir&1 else 1.
			for n in (1 if turn==0 else leg):
				p += way
				if not box.has_point(p):
					total = INF
					break
				if not stray.has(p):
					var far := INF
					for mark in marks: far = minf(far,mark.distance_squared_to(p))
					stray[p] = far*.05+(crowd if busy.has(p) else 0.) if far<(margin+1)*(margin+1) else INF
				var spot := _cell(p)
				total += (spot.cost+stray[p])*length
				if dir&1 and spot.slab<INF: total += .3 # Streets rather than diagonals.
				if turn and n<2 and spot.slab<INF: total += 4.
				if total==INF: break
			if total==INF: continue
			var next := Vector3i(p.x,p.y,dir)
			if closed.has(next) or total>=cost.get(next,INF): continue
			cost[next] = total
			via[next] = at
			var left := (Vector2(b-p)).abs()
			_push(heap,[total+maxf(left.x,left.y)+.414*minf(left.x,left.y),next])
	return []


static func _push(heap: Array,item: Array) -> void:
	heap.append(item)
	var n := heap.size()-1
	while n>0:
		var up := (n-1)>>1
		if heap[up][0]<=item[0]: break
		heap[n] = heap[up]
		n = up
	heap[n] = item


static func _pop(heap: Array) -> Array:
	var top: Array = heap[0]
	var last: Array = heap.pop_back()
	if heap.is_empty(): return top
	var n := 0
	while true:
		var child := 2*n+1
		if child>=heap.size(): break
		if child+1<heap.size() and heap[child+1][0]<heap[child][0]: child += 1
		if heap[child][0]>=last[0]: break
		heap[n] = heap[child]
		n = child
	heap[n] = last
	return top


# Straights and curves along a route, in metres from its first cell. Core columns
# stand on lattice rows 2 and columns 2 and 3 of every four, clear of all lanes.
func _arcs(route: Array,a: Vector2i) -> PackedVector2Array:
	var legs := [] # Point and direction, metres from the first junction.
	for n in range(1,route.size()):
		var s: Vector3i = route[n]
		if not legs.is_empty() and legs[-1][2]==s.z: continue
		var p := (Vector2(s.x,s.y)-Vector2(a))*GRID
		var way := Vector2(DIRS[s.z]).normalized()
		p += Vector2(_lane(Vector2i.ZERO,way)-Vector2i(128,128))
		legs.append([p,way,s.z])
	var corners := PackedVector2Array([Vector2(_lane(Vector2i.ZERO,legs[0][1])-Vector2i(128,128))])
	for n in range(1,legs.size()):
		var hit = Geometry2D.line_intersects_line(legs[n-1][0],legs[n-1][1],legs[n][0],legs[n][1])
		if hit!=null: corners.append(hit)
	var last: Vector3i = route[-1]
	corners.append(Vector2(_lane(Vector2i(last.x,last.y)-a,legs[-1][1])-Vector2i(128,128)))
	var origin := a*GRID+Vector2i(128,128)
	var raw := PackedVector2Array([corners[0]])
	for n in range(1,corners.size()-1):
		var p := corners[n]
		var u := (p-corners[n-1]).normalized()
		var v := (corners[n+1]-p).normalized()
		var turn := u.angle_to(v)
		var room := minf(p.distance_to(corners[n-1])-hold if n==1 else p.distance_to(corners[n-1])*.5,p.distance_to(corners[n+1])-hold if n==corners.size()-2 else p.distance_to(corners[n+1])*.5)
		var radius := _radius(origin,p,u,v,room/tan(absf(turn)*.5))
		var tangent := radius*tan(absf(turn)*.5)
		var from := p-u*tangent
		var center := from+u.orthogonal()*radius*-signf(turn)
		var count := maxi(4,ceili(absf(turn)*radius/STEP))
		for k in count+1: raw.append(center+(from-center).rotated(turn*k/count))
	raw.append(corners[-1])
	return raw


# Even stations along a path, before heights are known.
static func _even(line: Line,raw: PackedVector2Array) -> void:
	var total := 0.
	for n in range(1,raw.size()): total += raw[n].distance_to(raw[n-1])
	var steps := roundi(total/STEP)
	line.length = steps*STEP
	var walked := 0.
	var k := 0
	line.bounds = Rect2(raw[0],Vector2.ZERO)
	for n in range(1,raw.size()):
		var piece := raw[n].distance_to(raw[n-1])
		while k<=steps and (k*total/steps<=walked+piece or n==raw.size()-1):
			var p := raw[n-1].lerp(raw[n],clampf((k*total/steps-walked)/maxf(piece,.001),0.,1.))
			line.points.append(Vector3(p.x,0,p.y))
			line.bounds = line.bounds.expand(p)
			k += 1
		walked += piece


# The widest curve that clears every core. Ordinary columns give way to a trunk
# as they do to a highway, yet each one displaced speaks against a curve.
func _radius(origin: Vector2i,p: Vector2,u: Vector2,v: Vector2,most: float) -> float:
	var best := most
	var score := -INF
	for step in 48:
		var radius := minf(widest,most)*(1.-step*.018)
		if radius<=score: break # Narrower curves can only be worse.
		var turn := u.angle_to(v)
		var tangent := radius*tan(absf(turn)*.5)
		var from := p-u*tangent
		var center := from+u.orthogonal()*radius*-signf(turn)
		var free := INF
		var displaced := {}
		var count := ceili(absf(turn)*radius/48.)
		for k in count+1:
			var q := center+(from-center).rotated(turn*k/count)
			var x := origin.x+roundi(q.x)
			var z := origin.y+roundi(q.y)
			if slabs(x,z).is_empty(): continue
			free = minf(free,core_clear(x,z))
			var post := Vector2i(floori(x/256.+.5),floori(z/256.+.5))
			if Vector2(x-post.x*256,z-post.y*256).length()<BESIDE: displaced[post] = true
			if radius-450.*displaced.size()-maxf(0.,elbow-free)*1000.<=score: break
		var value := radius-450.*displaced.size()-maxf(0.,elbow-free)*1000.
		if value>score:
			score = value
			best = radius
	return best


# Distance to the rim of the nearest place reserved for a core column.
static func core_clear(x: int,z: int) -> float:
	var i := floori(x/256.+.5)
	var k := floori(z/256.+.5)
	var free := INF
	for dk in range(-2,3):
		for di in range(-2,3):
			if posmod(k+dk,4)==2 and posmod(i+di,4)==2+(((k+dk)>>2)&1): free = minf(free,Vector2(x-(i+di)*256,z-(k+dk)*256).length()-70.)
	return free


func _grade(line: Line,fixed_a: float,fixed_b: float) -> void:
	var count := line.points.size()
	var target := PackedFloat32Array()
	_overhead.clear()
	for n in count:
		var x := line.x+roundi(line.points[n].x)
		var z := line.z+roundi(line.points[n].z)
		var h := region.world.height_at(x,z)
		line.ground.append(h)
		var low := INF
		if n&1 and n<count-1: low = line.cover[-1]
		else:
			var above := slabs(x,z)
			if n&1==0: _overhead.append(above)
			for slab in above: low = minf(low,slab[0])
		line.cover.append(low)
		target.append(maxf(h,0.)+RISE)
	target[0] = fixed_a
	target[count-1] = fixed_b
	target = _envelope(target,GRADE)
	target = _smooth(target,24)
	for n in count:
		var u := minf(1.,minf(n,count-1-n)*STEP/2600.)
		var y := lerpf(fixed_a if n<count/2 else fixed_b,target[n],smoothstep(0.,1.,u))
		line.points[n].y = y
		if y>line.cover[n]-under or y<maxf(line.ground[n],0.)+least: line.strained += 1


static func _envelope(target: PackedFloat32Array,grade: float) -> PackedFloat32Array:
	for n in range(1,target.size()): target[n] = maxf(target[n],target[n-1]-grade*STEP)
	for n in range(target.size()-2,-1,-1): target[n] = maxf(target[n],target[n+1]-grade*STEP)
	return target


static func _smooth(source: PackedFloat32Array,radius: int) -> PackedFloat32Array:
	for turn in 2:
		var sums := PackedFloat64Array([0.])
		for v in source: sums.append(sums[-1]+v)
		var result := PackedFloat32Array()
		for n in source.size():
			var r := mini(radius,mini(n,source.size()-1-n))
			result.append((sums[n+r+1]-sums[n-r])/(2*r+1))
		source = result
	return source


# Where a railway meets a road it passes below, as if the two shared a bridge.
# A road passes above another one.
func _pin(line: Line,others: Array[Line],hold: Array[bool],main: Array[bool]) -> Dictionary:
	var pins := {}
	if others.is_empty(): return pins
	var grid := {}
	for other in others:
		var shift := Vector3(Ring.along(other.x-line.x),0,other.z-line.z)
		if not Rect2(other.bounds.position+Vector2(shift.x,shift.z),other.bounds.size).grow(100.).intersects(line.bounds): continue
		for p in other.points:
			var q := p+shift
			var cell := Vector2i(floori(q.x/64.),floori(q.z/64.))
			if not grid.has(cell): grid[cell] = []
			grid[cell].append(q)
	var last := line.points.size()-1
	var pull := PackedFloat32Array()
	pull.resize(last+1)
	var wish := PackedFloat32Array()
	wish.resize(last+1)
	for n in last+1:
		if main[0] and n*STEP<lead or main[1] and (last-n)*STEP<lead: continue # The others give way.
		var p := line.points[n]
		var best := HALF+line.half+14.
		var cell := Vector2i(floori(p.x/64.),floori(p.z/64.))
		for dz in range(-1,2):
			for dx in range(-1,2):
				for q: Vector3 in grid.get(cell+Vector2i(dx,dz),[]):
					var away := Vector2(q.x-p.x,q.z-p.z).length()
					if away>=best: continue
					best = away
					pins[n] = q.y+(OVER if line.road else -RAIL)
	for n: int in pins:
		for k in range(maxi(0,n-60),mini(last,n+60)+1):
			var w := smoothstep(60.,0.,maxf(0.,absf(k-n)-3.))
			if w<=pull[k]: continue
			pull[k] = w
			wish[k] = pins[n]
	# Ends keep the height every arm of their meeting agrees on. A lone end is free.
	for n in last+1:
		var free := pull[n]*smoothstep(0.,16.,minf(n if hold[0] else last,last-n if hold[1] else last))
		if free>0.: line.points[n].y = lerpf(line.points[n].y,wish[n],free)
	return pins


# Look for a level whose streets the trunk can follow for a long way below
# another storey, with room for the ramps on both sides.
func _climb(line: Line,pins: Dictionary) -> void:
	var count := line.points.size()
	var over := [] # Every second point: level to clear height, all levels.
	for n in range(0,count,2):
		var p := line.points[n]
		var way := line.along(n*STEP)
		var side := Vector3(-way.z,0,way.x)*26.
		var levels := {}
		for slab in _overhead[n>>1]: levels[slab[0]] = true
		var wide := {}
		if levels.size()>1 and absf(way.x*way.z)<.002: # Along a street, below another storey.
			var a := {}
			var b := {}
			for slab in slabs(line.x+roundi(p.x+side.x),line.z+roundi(p.z+side.z)): a[slab[0]] = true
			for slab in slabs(line.x+roundi(p.x-side.x),line.z+roundi(p.z-side.z)): b[slab[0]] = true
			for y in levels: if a.has(y) and b.has(y): wide[y] = true
		over.append([levels,wide])
	var options := {}
	for o in over: for y in o[1]: options[y] = true
	var best := []
	for y: int in options:
		# Runs on this level, joined across gaps a great bridge can span.
		var from := -1
		var last := -1
		var on := 0
		for n in over.size()+1:
			var good: bool = n<over.size() and over[n][1].has(y) and _room_over(over[n][0],y)>=ROOM
			var broken: bool = n==over.size() or (over[n][0].has(y) and not good) or (last>=0 and (n-last)*2.*STEP>2100.)
			if good:
				if from<0: from = n
				last = n
				on += 1
			elif broken and from>=0:
				if on*2.*STEP>=3000.:
					var run := Pass.new()
					run.level = y
					run.from = from*2.*STEP
					run.to = last*2.*STEP
					var fit := _ramped(line,run,over)
					for pin: int in pins: if not fit.is_empty() and absf(fit[pin].y-line.points[pin].y)>.5: fit.clear()
					if not fit.is_empty() and (best.is_empty() or on>best[2]): best = [run,fit,on]
				from = -1
				last = -1
				on = 0
	if best.is_empty(): return
	var run: Pass = best[0]
	line.passes.append(run)
	line.points = best[1]
	line.strained = 0
	for n in count:
		var y := line.points[n].y
		var s := n*STEP
		if s>=run.from-96. and s<=run.to+96.: continue
		for level in over[mini(n>>1,over.size()-1)][0]:
			if y>level-under and y<level+24.: line.strained += 1
	if line.rail: _station(line,run,over)


static func _room_over(levels: Dictionary,y: int) -> float:
	var room := 0.
	for other: int in levels:
		if other>y and (room==0. or other-42-y<room): room = other-42-y
	return room


# Heights with ramps to the passage, or nothing where a slab is in the way.
func _ramped(line: Line,run: Pass,over: Array) -> PackedVector3Array:
	var high := PackedFloat32Array()
	var top := run.level+RIDE-(0. if line.road else RAIL)
	for n in line.points.size():
		var s := n*STEP
		var away := maxf(0.,maxf(run.from-64.-s,s-run.to-64.))
		high.append(maxf(line.points[n].y,top-GRADE*away) if away>0. else top)
	if high[0]>line.points[0].y or high[-1]>line.points[-1].y: return PackedVector3Array()
	for n in range(0,line.points.size(),8):
		if high[n]>line.points[n].y+.5 and _under_flight(line.x+roundi(line.points[n].x),line.z+roundi(line.points[n].z),high[n]): return PackedVector3Array()
	var soft := _smooth(high,6)
	var result := line.points.duplicate()
	for n in line.points.size():
		var s := n*STEP
		var y := soft[n]
		if s>=run.from-96. and s<=run.to+96.: y = high[n]
		elif s>run.from-500. and s<run.to+500.: y = maxf(soft[n],minf(high[n],top))
		result[n].y = y
		if absf(y-line.points[n].y)<.5 or (s>=run.from-96. and s<=run.to+96.): continue
		for level: int in over[mini(n>>1,over.size()-1)][0]:
			if y>level-under and y<level+24.: return PackedVector3Array()
	return result


# Is a point in the airspace of a runway on a lower deck?
func _under_flight(x: int,z: int,y: float) -> bool:
	for plan: Plate.Structure in _over(x,z):
		for strip: Runways.Strip in [Runways.of(plan,region),Receiving.of(plan,region)]:
			if not strip or strip.y>y+40.: continue
			var p := Vector2(posmod(x-plan.anchor.x*Plate.BAY+Ring.X_LIMIT,Ring.LENGTH)-Ring.X_LIMIT,z-plan.anchor.y*Plate.BAY)/Plate.BAY
			if Rect2(strip.airspace()).grow(1.).has_point(p): return true
	return false


# A central station fills three blocks, half way through the longest city.
func _station(line: Line,run: Pass,over: Array) -> void:
	var best := 0.
	var from := -1
	for n in over.size()+1:
		var s := n*2.*STEP
		var good: bool = n<over.size() and s>=maxf(run.from+300.,YARD) and s<=minf(run.to-300.,line.length-YARD) and over[n][1].has(run.level) and _room_over(over[n][0],run.level)>=100.
		if good and from<0: from = n
		elif not good and from>=0:
			var length := (n-from)*2.*STEP
			if length>best and length>=1500.:
				best = length
				run.station = (from+n)*STEP
			from = -1


# Trains of a section pass from its western to its eastern gate. The way is
# stretched to a whole number of intervals, for the next section to take over.
func _service(line: Line,plain: Net.Line,a: Meeting,b: Meeting) -> void:
	line.ends = Vector2i.ZERO
	var own := _served(plain)
	if own.is_empty(): return
	line.alive = true
	line.start = own[0]
	line.pace = (own[1]-own[0])/line.length
	line.spread = own[4]/line.length
	_hasten(line,absf(own[1]-own[0]),own[2],own[3])
	line.ends = Vector2i(int(_last_stop(a,plain,own[0])),int(_last_stop(b,plain,own[1])))


# Trains turn back where no other line takes them over in time.
func _last_stop(node: Meeting,plain: Net.Line,place: float) -> bool:
	for arm in node.arms:
		if arm.line.key==plain.key or not arm.line.kind&Net.RAIL: continue
		var other := _served(arm.line)
		if not other.is_empty() and absf(wrapf(other[arm.far]-place,-INTERVAL*.5,INTERVAL*.5))<1.: return false
	return true


# Section whose trains take a line, or NOBODY.
func _runs_on(plain: Net.Line) -> int:
	var home := floori(float(plain.ends[0].x)/Net.COLUMNS)
	for index: int in [home,home-1,home+1]:
		var way: Dictionary = _keep([region.world.world_seed,"R",posmod(index,Net.PERIOD)],_passage.bind(index))
		var at := Vector2i(index*Net.COLUMNS,0)
		if way.has(plain.ends[0]-at) and way.has(plain.ends[1]-at) and way.has(plain.key-Vector4i(at.x,0,0,0)): return index
	return NOBODY


# Both ends of a line on the way of the trains, their speeds there and the
# metres in between by the cells of the network, or nothing.
func _served(plain: Net.Line) -> PackedFloat64Array:
	var index := _runs_on(plain)
	if index==NOBODY: return PackedFloat64Array()
	var at := Vector2i(index*Net.COLUMNS,0)
	var times: Dictionary = _keep([region.world.world_seed,"T",posmod(index,Net.PERIOD)],_timetable.bind(index))
	return times[[plain.ends[0]-at,plain.ends[1]-at,Vector2i(plain.key.z,plain.key.w)]]


func _runs(index: int) -> bool: return absi(hash([posmod(index,Net.PERIOD),region.world.sub_seed(613,GRID)]))%5<3


# Cells between the gates of a section that its trains pass, to how far they
# are, and the steps from each to the next, either way.
func _passage(index: int) -> Dictionary:
	if not _runs(index): return {}
	var part := net.section(index)
	var beside: Dictionary[Vector2i,Array] = {}
	for link in part.links:
		if not part.links[link]&Net.RAIL: continue
		var a := Vector2i(link.x,link.y)
		var b := Vector2i(link.z,link.w)
		beside.get_or_add(a,[]).append(b)
		beside.get_or_add(b,[]).append(a)
	var gates := part.rails
	if not beside.has(gates[0]) or not beside.has(gates[1]): return {}
	var cost := {gates[0]:0.}
	var via := {}
	var heap := [[0.,gates[0]]]
	while not heap.is_empty():
		var top: Array = _pop(heap)
		var at: Vector2i = top[1]
		if top[0]>cost[at]: continue
		for next: Vector2i in beside[at]:
			var total: float = cost[at]+(next-at).length()*Net.CELL
			if total>=cost.get(next,INF): continue
			cost[next] = total
			via[next] = at
			_push(heap,[total,next])
	if not via.has(gates[1]): return {}
	var cells: Array[Vector2i] = [gates[1]]
	while cells[-1]!=gates[0]: cells.append(via[cells[-1]])
	cells.reverse()
	var whole: float = cost[gates[1]]
	var way := {}
	for n in cells.size():
		way[cells[n]] = cost[cells[n]]/whole*maxf(1.,roundf(whole/SPREAD))*SPREAD
		if n==0: continue
		var a := cells[n-1]
		var b := cells[n]
		way[Vector4i(a.x,a.y,b.x-a.x,b.y-a.y)] = true
		way[Vector4i(b.x,b.y,a.x-b.x,a.y-b.y)] = true
	return way


# When trains pass both ends of each line, as metres of a way on which all run
# equally fast, and how fast they do. The whole of it is a number of intervals,
# for the next section to take over.
func _timetable(index: int) -> Dictionary:
	var way: Dictionary = _keep([region.world.world_seed,"R",posmod(index,Net.PERIOD)],_passage.bind(index))
	var shift := Vector2i(index*Net.COLUMNS,0)
	var legs := []
	for section in range(index-1,index+2):
		for plain in net.lines(section):
			if not plain.kind&Net.RAIL or _runs_on(plain)!=index: continue
			var a := plain.ends[0]-shift
			var b := plain.ends[1]-shift
			var name := [a,b,Vector2i(plain.key.z,plain.key.w)]
			# The course decides, near enough: which streets it avoids is not known yet.
			var line := _outline(plain)
			var leg := Leg.new()
			leg.rank = minf(way[a],way[b])
			leg.cells = absf(way[a]-way[b])
			leg.name = name
			leg.length = line.length
			leg.limits = _limits(line)
			leg.back = way[a]>way[b]
			if leg.back: leg.limits.reverse()
			legs.append(leg)
	legs.sort_custom(func(a: Leg,b: Leg) -> bool: return a.rank<b.rank)
	if legs.is_empty(): return {}
	var due := maxf(1.,roundf(_paced(legs,1.)/INTERVAL))*INTERVAL
	var low := .7
	var high := 1.2
	for turn in 14:
		var top := (low+high)*.5
		if _paced(legs,top)>due: low = top
		else: high = top
	var stretch := due/_paced(legs,(low+high)*.5)
	var times := {}
	var u := 0.
	for leg: Leg in legs:
		var v := u+leg.spent()*stretch
		var from := leg.speeds[0]
		var to := leg.speeds[-1]
		times[leg.name] = PackedFloat64Array([v,u,to,from,leg.cells] if leg.back else [u,v,from,to,leg.cells])
		u = v
	return times


# A line as part of that way, seen in its direction.
class Leg:
	var rank: float # Place among the others,
	var cells: float # and metres by the cells.
	var name: Array
	var length: float
	var limits: PackedFloat32Array
	var back: bool # The line itself runs the other way.
	var speeds: PackedFloat32Array

	# Metres between a speed and the one after it. The last one of a line may be closer.
	func patch(n: int) -> float: return length-(limits.size()-2)*PATCH if n==(0 if back else limits.size()-2) else PATCH

	func cap(top: float) -> void:
		speeds = limits.duplicate()
		for n in speeds.size(): speeds[n] = minf(speeds[n]*maxf(1.,top),top)

	# Nobody speeds up or slows down hard.
	func ease_up() -> void: for n in range(1,speeds.size()): speeds[n] = minf(speeds[n],sqrt(speeds[n-1]*speeds[n-1]+2.*SOFT*patch(n-1)/(TOP*TOP)))

	func ease_down() -> void: for n in range(speeds.size()-2,-1,-1): speeds[n] = minf(speeds[n],sqrt(speeds[n+1]*speeds[n+1]+2.*SOFT*patch(n)/(TOP*TOP)))

	# Metres of the trains' way.
	func spent() -> float:
		var sum := 0.
		for n in speeds.size()-1: sum += patch(n)*2./(speeds[n]+speeds[n+1])
		return sum


# Lets trains run over lines one after another, no faster than some part of TOP.
static func _paced(legs: Array,top: float) -> float:
	for n in legs.size():
		legs[n].cap(top)
		legs[n].speeds[0] = minf(legs[n].speeds[0],legs[n-1].speeds[-1] if n else GATE)
		legs[n].ease_up()
	var sum := 0.
	for n in range(legs.size()-1,-1,-1):
		legs[n].speeds[-1] = minf(legs[n].speeds[-1],legs[n+1].speeds[0] if n<legs.size()-1 else GATE)
		legs[n].ease_down()
		sum += legs[n].spent()
	return sum


func _trace(line: Line,plain: Net.Line,a: Meeting,b: Meeting,out: Arm,back: Arm,others: Array[Line]) -> void:
	var from := -out.way*out.tail
	var to := Vector2(Ring.along(b.x-a.x),b.z-a.z)-back.way*back.tail
	_even(line,_dodge(line,_course(line,plain,a,b,out,back,from,to,others)))


# Where a line runs, seen from above and as if it were alone.
func _outline(plain: Net.Line) -> Line: return _keep([region.world.world_seed,"O",plain.key],_sketch.bind(plain))


func _sketch(plain: Net.Line) -> Line:
	var a := node(plain,0)
	var b := node(plain,1)
	var out := a.arm(plain,0)
	var back := b.arm(plain,1)
	var line := Line.new()
	line.half = HALF if plain.kind!=Net.RAIL else TRACKS
	line.x = a.x
	line.z = a.z
	_trace(line,plain,a,b,out,back,[])
	return line


# How fast curves let trains run, at every PATCH and at the end, as a part of TOP.
static func _limits(line: Line) -> PackedFloat32Array:
	var found := PackedFloat32Array()
	var stride := int(PATCH/STEP)
	var last := line.points.size()-1
	for k in ceili(float(last)/stride)+1:
		var n := clampi(k*stride,stride,last-stride)
		var p := line.points[n]
		var u := p-line.points[n-stride]
		var v := line.points[n+stride]-p
		var turn := absf(Vector2(u.x,u.z).angle_to(Vector2(v.x,v.z)))
		found.append(minf(1.,sqrt(SWAY*PATCH/maxf(turn,1e-6))/TOP))
	return found


# Speeds that bring a train over a line in the time it has.
static func _hasten(line: Line,due: float,from: float,to: float) -> void:
	var leg := Leg.new()
	leg.length = line.length
	leg.limits = _limits(line)
	var low := .2
	var high := 1.4
	for turn in 18:
		var top := (low+high)*.5
		leg.cap(top)
		leg.speeds[0] = from
		leg.speeds[-1] = to
		leg.ease_up()
		leg.ease_down()
		leg.speeds[0] = from
		leg.speeds[-1] = to
		if leg.spent()>due: low = top
		else: high = top
	# What is left is too little to notice.
	var rest := leg.spent()/due
	for n in leg.speeds.size(): leg.speeds[n] *= rest
	line.tempo = leg.speeds
	line.way = PackedFloat64Array([0.])
	for n in line.tempo.size()-1: line.way.append(line.way[-1]+leg.patch(n)*2./(line.tempo[n]+line.tempo[n+1]))
	line.way[-1] = due


# A railway that found no hall between two storeys stops on the viaduct, in the
# middle of the city, where it runs straight for long enough. Closer to an end
# there is still room as long as no train of the next line brakes there as well.
func _halt(line: Line) -> void:
	if line.road or line.passes.any(func(run): return run.station>=0.): return
	var covered := 0
	var city := Vector2i.ZERO # The longest stretch below one.
	var open := 0
	for n in line.points.size():
		if line.cover[n]==INF: open = n+1
		else: covered += 1
		if n-open>city.y-city.x: city = Vector2i(open,n)
	if covered*STEP<2500.: return
	var middle := (city.x+city.y)*.5*STEP
	var at := _seek(line,_apart(line,line.ends.x),_apart(line,line.ends.y),middle)
	if at<0 and line.alive: at = _seek(line,_apart(line,line.ends.x,0.),_apart(line,line.ends.y,0.),middle)
	if at<0: return
	line.halt = (at+.5)*STEP
	_flatten(line,at)


# Metres between a station and an end of its line.
static func _apart(line: Line,shed: int,least_ := YARD) -> float:
	return maxf(YARD,SHED+2.*NEAR/line.spread) if shed else maxf(least_,NEAR/line.spread+100.)


# The step that suits a station best, so many metres from both ends, or -1.
func _seek(line: Line,from: float,to: float,middle: float) -> int:
	var best := INF
	var found := -1
	var side := LEVEL+3
	for n in range(maxi(ceili(from/STEP),side),mini(floori((line.length-to)/STEP),line.points.size()-1-side),4):
		if line.cover[n]==INF or line.level_at(n*STEP)>=0: continue
		var a := line.points[n-LEVEL]
		var b := line.points[n+LEVEL+1]
		# A slope is levelled, and a core column leaves no room for the way there.
		var p := line.points[n]
		var price := absf((n+.5)*STEP-middle)+absf(a.y-b.y)*300.+(2500. if core_clear(line.x+roundi(p.x),line.z+roundi(p.z))<110. else 0.)
		if price>=best or absf(a.y-b.y)>7.: continue
		var fine := true
		for k in range(n-LEVEL-1,n+LEVEL+3):
			var q := a.lerp(b,(k-n+LEVEL)/(LEVEL*2.+1.))
			fine = fine and q.distance_to(line.points[k])<.6 and line.ground[k]>2. and line.points[k].y-line.ground[k]<140. and line.cover[k]-line.points[k].y>28.
		if not fine: continue
		best = price
		found = n
	return found


# Platforms stand square to a straight and level track.
static func _flatten(line: Line,at: int) -> void:
	var from := at-LEVEL
	var to := at+LEVEL+1
	var a := line.points[from]
	var b := line.points[to]
	var y := (a.y+b.y)*.5
	var ease_ := 60
	for k in range(from,to+1):
		var p := a.lerp(b,float(k-from)/(to-from))
		line.points[k] = Vector3(p.x,y,p.z)
	for k in range(1,mini(ease_,from)): line.points[from-k].y += (y-a.y)*smoothstep(mini(ease_,from),0.,k)
	var rest := line.points.size()-1-to
	for k in range(1,mini(ease_,rest)): line.points[to+k].y += (y-b.y)*smoothstep(mini(ease_,rest),0.,k)


# Choose how each stretch is carried: piers, tall piers, cables over water and
# between cities, or portals along a street.
func _spans(line: Line) -> void:
	var kinds := PackedByteArray()
	for n in line.points.size():
		var p := line.points[n]
		var s := n*STEP
		var kind := PLAIN
		var level := line.level_at(s)
		if line.halt>=0. and absf(s-line.halt)<PLATFORM: kind = HALT
		elif level>=0:
			var on := false
			for slab in slabs(line.x+roundi(p.x),line.z+roundi(p.z)): on = on or slab[0]==level
			kind = STREET if on else CABLE
		elif line.ground[n]<ABYSS: kind = DEEP
		elif line.ground[n]<-22.: kind = CABLE
		elif p.y-line.ground[n]>125.: kind = TALL
		kinds.append(kind)
	var n := 0
	var runs := []
	while n<kinds.size():
		var m := n
		while m+1<kinds.size() and kinds[m+1]==kinds[n]: m += 1
		runs.append([n,m,kinds[n]])
		n = m+1
	# A narrow trench keeps ordinary pylons, a shoal between two deeps floats too.
	for r in runs: if r[2]==DEEP and (r[1]-r[0]+1)*STEP<LEAP*.5: r[2] = CABLE
	for k in range(1,runs.size()-1):
		if runs[k][2]==CABLE and runs[k-1][2]==DEEP and runs[k+1][2]==DEEP and (runs[k][1]-runs[k][0]+1)*STEP<LEAP*.5: runs[k][2] = DEEP
	# A puddle needs no pylons, a short bank between two waters no piers.
	for r in runs:
		var length: float = (r[1]-r[0]+1)*STEP
		if r[2]==CABLE and length<250. and line.level_at(r[0]*STEP)<0: r[2] = PLAIN
	for k in range(1,runs.size()-1):
		if runs[k][2]==PLAIN and runs[k-1][2]==CABLE and runs[k+1][2]==CABLE and (runs[k][1]-runs[k][0]+1)*STEP<500.: runs[k][2] = CABLE
	for r in runs:
		var span: Span
		if not line.spans.is_empty() and line.spans[-1].kind==r[2]: span = line.spans[-1]
		else:
			span = Span.new()
			span.kind = r[2]
			span.from = maxf(0.,r[0]*STEP-(STEP*.5 if r[0] else 0.))
			line.spans.append(span)
		span.to = minf(line.length,(r[1]+.5)*STEP)
	for k in line.spans.size():
		if line.spans[k].kind!=HALT: continue
		line.spans[k].from = line.halt-PLATFORM
		line.spans[k].to = line.halt+PLATFORM
		if k: line.spans[k-1].to = line.spans[k].from
		if k+1<line.spans.size(): line.spans[k+1].from = line.spans[k].to
	for span in line.spans:
		var length := span.to-span.from
		match span.kind:
			CABLE, DEEP:
				var number := maxi(1,roundi(length/(560. if span.kind==CABLE else LEAP)))
				span.reach = length/number*.5
				for k in number: span.posts.append(span.from+length*(k+.5)/number)
			HALT:
				for k in [-1,0,1]: span.posts.append(line.halt+k*120.)
			STREET:
				# Between crossings: 32 or 96 m from the middle of a bay.
				var p := line.at(span.from)
				var way := line.along(span.from)
				var along := p.x*way.x+p.z*way.z
				var s := span.from+fposmod(32.-along,64.)
				while s<span.to-1.:
					span.posts.append(s)
					s += 64.
			_:
				var number := maxi(1,roundi(length/(64. if span.kind==PLAIN else 128.)))
				for k in number: span.posts.append(span.from+length*(k+.5)/number)
	if line.rail and line.id%3==0: _tube(line)
	if line.alive: return
	if line.rail: line.stranded = 2400.+absi(hash(line.id))%maxi(1,int(line.length)-5200)
	# A few stretches came down, never on a street or close to a junction.
	for span in line.spans:
		if span.kind>TALL: continue
		var next := 0.
		for k in range(1,span.posts.size()-2):
			var s := span.posts[k]
			var roll := absi(hash(Vector3i(line.id,k,int(span.from))))
			if s<next or s<700. or s>line.length-900. or roll%1000>=(26 if span.kind==PLAIN else 14): continue
			var last := mini(k+1+(roll>>10)%3,span.posts.size()-2)
			line.breaks.append(Vector2(s+7.+(roll>>13)%9,span.posts[last]-7.-(roll>>17)%9))
			next = s+2600.


# The longest open stretch away from both junctions, over dry land.
func _tube(line: Line) -> void:
	var from := -1
	for n in line.points.size()+1:
		var s := n*STEP
		var good: bool = s>2200. and s<line.length-2200. and line.cover[n]==INF and line.ground[n]>4. and line.points[n].y-line.ground[n]>40.
		if good and from<0: from = n
		elif not good and from>=0:
			if (n-from)*STEP>maxf(1800.,line.tube.y-line.tube.x): line.tube = Vector2(from,n-1)*STEP
			from = -1
	# Most of it was pulled down long ago.
	var kept := minf(line.tube.y-line.tube.x,5200.)
	line.tube.x += floorf(fposmod(line.id*.37,1.)*(line.tube.y-line.tube.x-kept)/STEP)*STEP
	line.tube.y = line.tube.x+kept
