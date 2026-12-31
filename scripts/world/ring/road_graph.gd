extends RefCounted
## One graph of every road that meets the ground in a window:
## highways, village lanes, service roads of the works and the feet of slip roads. Lines come in as they
## were drawn; nodes, bends and mouths are found here, alike in every window.
const NEAR := 34. # Crossings and ends this close are one node.
const TURN := 150. # An arm has joined its own line this far from its node.
const BLEND := deg_to_rad(40.) # A slip road flatter than this runs in beside the main road.
const TAPER := 70. # Longest half of the bend that brings it alongside.
const SQUARE := deg_to_rad(74.) # Least angle between a side road and the main one.
const SWING := 130. # Shorter side roads are not turned all the way.
const CLOSE := 75. # A corner of a service road this near a highway moves onto it.
const APART := 90. # Least distance between two junctions on one highway.
const DETOUR := 110. # Length of the piece that leads there.
const GATE_REACH := 26. # From a corner of the service roads to the door of a core.
enum { HIGHWAY, LANE, RAMP, STREET, AVENUE, RIM, SPIRAL, BRIDGE, WORKS, GATE } # Street to bridge lie on decks.
# Half width of the carriageway, fillet, bend of a joint and rank.
const PROFILE := {
	HIGHWAY: {"half":12.,"round":17.,"bend":90.,"rank":2},
	LANE: {"half":5.,"round":9.,"bend":30.,"rank":0},
	RAMP: {"half":5.,"round":14.,"bend":40.,"rank":1},
	STREET: {"half":7.,"round":9.,"bend":20.,"rank":1},
	AVENUE: {"half":11.,"round":10.,"bend":24.,"rank":2},
	RIM: {"half":5.5,"round":8.,"bend":20.,"rank":1},
	SPIRAL: {"half":7.,"round":9.,"bend":24.,"rank":0},
	BRIDGE: {"half":9.,"round":10.,"bend":24.,"rank":0},
	WORKS: {"half":8.,"round":12.,"bend":40.,"rank":1},
	GATE: {"half":7.,"round":12.,"bend":10.,"rank":0},
}


class Arm:
	var edge: Edge
	var first: bool # The edge starts here.
	var line: Vector2 # Unit, away from the node, as drawn.
	var way: Vector2 # The same after squaring up.
	var mouth := 0. # Metres from the node to the end of the junction.
	var main := false


class Joint:
	var p: Vector2
	var arms: Array[Arm] = []
	var merge: Arm # A slip road that runs in beside the main road.
	var beside: Arm # The main arm it comes along.

	func junction() -> bool: return arms.size()>2 and merge==null


class Edge:
	var kind: int
	# The graph owns its joints. A strong link back would keep both alive.
	var _a: WeakRef
	var _b: WeakRef
	var _merge: WeakRef
	var a: Joint:
		get: return _a.get_ref()
		set(node): _a = weakref(node)
	var b: Joint:
		get: return _b.get_ref()
		set(node): _b = weakref(node)
	var points := PackedVector2Array()
	var box: Rect2 # Of the centre line.
	var cuts := Vector2.ZERO # Metres taken by the junctions at both ends.
	var high := NAN # Height of a slip road at its far end.
	var length := 0.
	var merge: Joint: # Where a slip road blends in,
		get: return _merge.get_ref() if _merge else null
		set(node): _merge = weakref(node)
	var out := Vector2.ZERO # off the main road there, towards it.
	var taper := Vector2.ZERO # Metres of dashed edge line on the main road, each way.

	func half() -> float: return PROFILE[kind].half

	func at(s: float) -> Vector2:
		for i in range(1,points.size()):
			var d := points[i-1].distance_to(points[i])
			if s<=d or i==points.size()-1: return points[i-1].lerp(points[i],s/maxf(d,.001))
			s -= d
		return points[-1]


var nodes: Array[Joint] = []
var edges: Array[Edge] = []


func _init(highways: PackedVector4Array,lanes: PackedVector4Array,feet: Array,works := PackedVector4Array(),cores := PackedVector2Array()) -> void:
	var lines := []
	for l in highways: lines.append([Vector2(l.x,l.y),Vector2(l.z,l.w),HIGHWAY,NAN])
	for l in lanes: lines.append([Vector2(l.x,l.y),Vector2(l.z,l.w),LANE,NAN])
	for f in feet: lines.append([f[0],f[1],RAMP,f[2]])
	var gates := PackedVector2Array()
	for c in cores: gates.append(c+Vector2.ONE*64.)
	if not works.is_empty(): lines.append_array(_service(works,lines,gates))
	for gate in gates:
		# The road to a spiral leaves the corner of two service roads.
		lines.append([gate,gate-Vector2.ONE.normalized()*GATE_REACH,GATE,NAN])
	_split(lines)
	for node in nodes: _settle(node)
	for node in nodes: _open(node)
	for edge in edges: _lay(edge)


# Service roads come as pieces of a grid that knows nothing of the highways.
# Join them up and move what would crowd a highway or one of its junctions.
static func _service(works: PackedVector4Array,others: Array,gates: PackedVector2Array) -> Array:
	var rows := {}
	for l in works:
		var axis := 0 if l.y==l.w else 1
		var id := Vector2i(axis,roundi(l[1-axis]))
		if not rows.has(id): rows[id] = []
		rows[id].append(Vector2(minf(l[axis],l[axis+2]),maxf(l[axis],l[axis+2])))
	var runs := [] # Axis, place across it, from, to.
	for id: Vector2i in rows:
		var spans: Array = rows[id]
		spans.sort()
		var span: Vector2 = spans[0]
		for next: Vector2 in spans:
			if next.x>span.y+.01:
				runs.append([id.x,float(id.y),span.x,span.y])
				span = next
			span.y = maxf(span.y,next.y)
		runs.append([id.x,float(id.y),span.x,span.y])
	# Places where the highways already meet.
	var fixed := PackedVector2Array()
	for i in others.size():
		for k in i:
			var hit = Geometry2D.segment_intersects_segment(others[i][0],others[i][1],others[k][0],others[k][1])
			if hit!=null: fixed.append(hit)
	var place := func(run: Array,t: float) -> Vector2: return Vector2(t,run[1]) if run[0]==0 else Vector2(run[1],t)
	var crossings := [] # For every run: place along it, and where to cross instead.
	for run in runs:
		var row := []
		for other in others:
			var hit = Geometry2D.segment_intersects_segment(place.call(run,run[2]),place.call(run,run[3]),other[0],other[1])
			# The last road ends exactly on the highway.
			if hit==null:
				for t: float in [run[2],run[3]]:
					var p: Vector2 = place.call(run,t)
					if Geometry2D.get_closest_point_to_segment(p,other[0],other[1]).distance_to(p)<2.: hit = p
			if hit==null: continue
			var to: Vector2 = hit
			var best := APART
			for p in fixed:
				if p.distance_to(hit)>=best: continue
				best = p.distance_to(hit)
				to = p
			row.append([hit[run[0]],to])
		row.sort_custom(func(a,b): return a[0]<b[0])
		crossings.append(row)
	var corners := {} # Where two runs meet, and the highway close to it.
	var stops := []
	for run in runs: stops.append([])
	for i in runs.size():
		if runs[i][0]!=0: continue
		for k in runs.size():
			if runs[k][0]!=1 or runs[k][1]<runs[i][2] or runs[k][1]>runs[i][3] or runs[i][1]<runs[k][2] or runs[i][1]>runs[k][3]: continue
			var p := Vector2(runs[k][1],runs[i][1])
			stops[i].append(p)
			stops[k].append(p)
			if gates.has(p): continue # The door of a core stays where it is.
			var best := CLOSE
			for n: int in [i,k]:
				for cross in crossings[n]:
					var d := absf(cross[0]-p[runs[n][0]])
					if d>=best: continue
					best = d
					corners[p] = cross[1]
	# No stub sticks out just beyond a highway.
	for i in runs.size():
		var run: Array = runs[i]
		for end: int in [2,3]:
			var tip: Vector2 = place.call(run,run[end])
			if stops[i].has(tip) or gates.has(tip): continue
			for cross in crossings[i]:
				if absf(cross[0]-run[end])<CLOSE and not stops[i].any(func(p): return absf(p[run[0]]-run[end])<absf(cross[0]-run[end])):
					run[end] = cross[0]
					break
	var lines := []
	for i in runs.size():
		var run: Array = runs[i]
		var axis: int = run[0]
		var events := [] # Place, where it goes, and own crossings on both sides.
		for p: Vector2 in stops[i]:
			var event := [p[axis],corners.get(p,p),NAN,NAN]
			if corners.has(p):
				for cross in crossings[i]:
					if cross[0]<=event[0] and event[0]-cross[0]<CLOSE: event[2] = cross[0]
					elif cross[0]>event[0] and cross[0]-event[0]<CLOSE and is_nan(event[3]): event[3] = cross[0]
			events.append(event)
		for cross in crossings[i]:
			if not events.any(func(e): return corners.has(place.call(run,e[0])) and absf(e[0]-cross[0])<CLOSE): events.append([cross[0],cross[1],NAN,NAN])
		events.sort_custom(func(a,b): return a[0]<b[0])
		var from: float = run[2]
		for n in events.size():
			var event: Array = events[n]
			var to: Vector2 = event[1]
			if to.is_equal_approx(place.call(run,event[0])): continue
			# The highway takes over between this corner and its crossing.
			var before: float = event[2]
			if is_nan(before):
				before = maxf(event[0]-DETOUR,(event[0]+(events[n-1][0] if n>0 else run[2]))*.5 if event[0]>run[2] else event[0])
				if before<event[0]-1.: lines.append([place.call(run,before),to,WORKS,NAN])
			if before>from+1.: lines.append([place.call(run,from),place.call(run,before),WORKS,NAN])
			from = event[3]
			if is_nan(from):
				from = minf(event[0]+DETOUR,(event[0]+(events[n+1][0] if n<events.size()-1 else run[3]))*.5 if event[0]<run[3] else event[0])
				if from>event[0]+1.: lines.append([to,place.call(run,from),WORKS,NAN])
		if run[3]>from+1.: lines.append([place.call(run,from),place.call(run,run[3]),WORKS,NAN])
	return lines


func _node(p: Vector2) -> Joint:
	for n in nodes: if n.p.distance_squared_to(p)<NEAR*NEAR: return n
	var n := Joint.new()
	n.p = p
	nodes.append(n)
	return n


func _split(lines: Array) -> void:
	var stops := []
	for l in lines: stops.append([])
	for i in lines.size():
		for k in i:
			var hit = Geometry2D.segment_intersects_segment(lines[i][0],lines[i][1],lines[k][0],lines[k][1])
			if hit==null: continue
			var n := _node(hit)
			stops[i].append(n)
			stops[k].append(n)
	for i in lines.size():
		for end in 2:
			var p: Vector2 = lines[i][end]
			var n: Joint
			if end and lines[i][2]==GATE:
				# The door is a place of its own, close as it is.
				n = Joint.new()
				n.p = p
				nodes.append(n)
			else: n = _node(p)
			stops[i].append(n)
			# An end that only just touches another road still joins it.
			for k in lines.size():
				if k!=i and Geometry2D.get_closest_point_to_segment(n.p,lines[k][0],lines[k][1]).distance_to(n.p)<14.: stops[k].append(n)
	for i in lines.size():
		var from: Vector2 = lines[i][0]
		var row: Array = stops[i]
		row.sort_custom(func(a,b): return a.p.distance_squared_to(from)<b.p.distance_squared_to(from))
		for k in range(1,row.size()):
			if row[k]!=row[k-1]: _link(row[k-1],row[k],lines[i][2],lines[i][3])


func _link(a: Joint,b: Joint,kind: int,high: float) -> void:
	for arm in a.arms: if (arm.edge.b if arm.first else arm.edge.a)==b: return
	var edge := Edge.new()
	edge.kind = kind
	edge.a = a
	edge.b = b
	edge.high = high
	edges.append(edge)
	for end in 2:
		var arm := Arm.new()
		arm.edge = edge
		arm.first = end==0
		arm.line = (b.p-a.p if end==0 else a.p-b.p).normalized()
		arm.way = arm.line
		(b if end else a).arms.append(arm)


# Choose the main road, then turn side roads that meet it at a sharp angle.
func _settle(node: Joint) -> void:
	node.arms.sort_custom(func(a,b): return _bearing(a.line)<_bearing(b.line))
	if node.arms.size()<3: return
	var best := INF
	var pair := []
	for i in node.arms.size():
		for k in i:
			var a := node.arms[i]
			var b := node.arms[k]
			if a.edge.kind==GATE or b.edge.kind==GATE: continue
			var score: float = a.line.dot(b.line)-.6*(PROFILE[a.edge.kind].rank+PROFILE[b.edge.kind].rank)
			if score<best:
				best = score
				pair = [a,b]
	for arm: Arm in pair: arm.main = true
	if pair[0].line.dot(pair[1].line)>-.5: return # The main road turns here.
	var axis: Vector2 = (pair[0].line-pair[1].line).normalized()
	pair[0].way = axis
	pair[1].way = -axis
	for arm in node.arms:
		if arm.main or arm.edge.kind==GATE: continue
		var turn := axis.angle_to(arm.line)
		var side := 1. if turn>=0. else -1.
		var square := clampf(absf(turn),SQUARE,PI-SQUARE)
		# A short road has no room for a wide swing.
		var span := arm.edge.a.p.distance_to(arm.edge.b.p)
		if span<SWING: square = move_toward(absf(turn),square,deg_to_rad(maxf(0.,span-60.)*.6))
		arm.way = axis.rotated(side*square)
		if node.arms.size()!=3 or arm.edge.kind!=RAMP: continue
		for main: Arm in pair:
			if main.edge.kind!=HIGHWAY or absf(main.way.angle_to(arm.line))>BLEND: continue
			node.merge = arm
			node.beside = main
			arm.way = arm.line


# Centre line: straight out of each junction, then a curve onto its own line.
func _lay(edge: Edge) -> void:
	var need: float = edge.cuts.x+edge.cuts.y
	var span := edge.a.p.distance_to(edge.b.p)
	var tips := [PackedVector2Array(),PackedVector2Array()]
	for end in 2:
		var node := edge.b if end else edge.a
		var arm: Arm
		for other in node.arms: if other.edge==edge: arm = other
		var row: PackedVector2Array = tips[end]
		if node.arms.size()==1: row.append(node.p)
		elif node.merge==arm: row.append_array(_blend(node,edge,span))
		elif node.merge: row.append(node.p)
		elif node.arms.size()==2:
			var other := node.arms[1] if node.arms[0]==arm else node.arms[0]
			var bend := minf(PROFILE[edge.kind].bend,minf(span,other.edge.a.p.distance_to(other.edge.b.p))*.4)
			var from := node.p+other.line*bend
			var to := node.p+arm.line*bend
			for i in range(4,9): row.append(from.lerp(node.p,i/8.).lerp(node.p.lerp(to,i/8.),i/8.))
		else:
			# Straight through the mouth, whatever is left is for the bend.
			var own: float = edge.cuts.y if end else edge.cuts.x
			var room := minf(TURN-own,maxf(0.,span-need)*.48)
			var from := node.p+arm.way*(own+minf(5.,room*.1))
			var to := node.p+arm.line*(own+room)
			var knee := node.p+arm.way*(own+room*.38)
			row.append(node.p)
			for i in 11: row.append(from.lerp(knee,i/10.).lerp(knee.lerp(to,i/10.),i/10.))
	edge.points = tips[0]
	var back: PackedVector2Array = tips[1]
	back.reverse()
	edge.points.append_array(back)
	edge.box = Rect2(edge.points[0],Vector2.ZERO)
	for i in range(1,edge.points.size()):
		edge.length += edge.points[i].distance_to(edge.points[i-1])
		edge.box = edge.box.expand(edge.points[i])


# Bend a slip road until its outer kerb is the kerb of the main road. Points
# run from the end of the taper back up the slip road.
func _blend(node: Joint,edge: Edge,span: float) -> PackedVector2Array:
	var h := node.beside.way
	var line := node.merge.line
	var angle := absf(h.angle_to(line))
	var out := (line-h*line.dot(h)).normalized()
	var inset: float = PROFILE[HIGHWAY].half-edge.half()
	edge.merge = node
	edge.out = out
	var run := inset/tan(angle)
	var knee := node.p+h*run+out*inset
	var reach := minf(TAPER,(span-knee.distance_to(node.p))*.8)
	var from := knee-h*reach
	var to := knee+line*reach
	var row := PackedVector2Array()
	for i in 17: row.append(from.lerp(knee,i/16.).lerp(knee.lerp(to,i/16.),i/16.))
	edge.taper = Vector2((PROFILE[HIGHWAY].half+edge.half())/sin(angle),maxf(0.,reach-run))
	return row


# Where a circle is cut open must not matter to a road due west.
static func _bearing(way: Vector2) -> float: return fposmod(way.angle()+.01,TAU)


# Length of each arm that belongs to the junction: both corners are rounded.
func _open(node: Joint) -> void:
	if node.junction(): _mouths(node)


func _mouths(node: Joint) -> void:
	node.arms.sort_custom(func(a,b): return _bearing(a.way)<_bearing(b.way))
	for i in node.arms.size():
		var a := node.arms[i]
		var b := node.arms[(i+1)%node.arms.size()]
		var c := corner(node,a,b)
		a.mouth = maxf(a.mouth,c.y+3.)
		b.mouth = maxf(b.mouth,c.z+3.)
	for arm in node.arms:
		if arm.first: arm.edge.cuts.x = arm.mouth
		else: arm.edge.cuts.y = arm.mouth


# Fillet radius and the distances at which it leaves both kerbs. Zero radius
# where the kerb runs straight on.
static func corner(_node: Joint,a: Arm,b: Arm) -> Vector3:
	var angle := fposmod(a.way.angle_to(b.way),TAU)
	if angle>PI-.12: return Vector3.ZERO
	var ha := a.edge.half()
	var hb := b.edge.half()
	var radius: float = minf(PROFILE[a.edge.kind].round,PROFILE[b.edge.kind].round)
	if angle<PI*.3: radius = .5 # A door in the corner of two roads.
	var reach := radius/tan(angle*.5)
	return Vector3(radius,(hb+ha*cos(angle))/sin(angle)+reach,(ha+hb*cos(angle))/sin(angle)+reach)


# Kerb of a junction as one closed line, with a normal pointing off the road.
func outline(node: Joint) -> Array[PackedVector2Array]:
	var kerbs: Array[PackedVector2Array] = []
	for i in node.arms.size():
		var a := node.arms[i]
		var b := node.arms[(i+1)%node.arms.size()]
		var left := a.way.orthogonal()*-a.edge.half() # Towards the next arm.
		var right := b.way.orthogonal()*b.edge.half()
		var row := PackedVector2Array([node.p+a.way*a.mouth+left])
		var c := corner(node,a,b)
		if c.x>0.:
			var from := node.p+a.way*c.y+left
			var to := node.p+b.way*c.z+right
			var hub := from+left.normalized()*c.x
			var turn := (from-hub).angle_to(to-hub)
			for k in 9: row.append(hub+(from-hub).rotated(turn*k/8.))
		elif fposmod(a.way.angle_to(b.way),TAU)>PI+.12:
			# The outside of a main road that turns here.
			var angle := a.way.angle_to(b.way)
			var ha := a.edge.half()
			var hb := b.edge.half()
			var ta := (hb+ha*cos(angle))/sin(angle)
			var tb := (ha+hb*cos(angle))/sin(angle)
			var knee := node.p+a.way*ta+left
			var reach := minf(14.,minf(a.mouth-ta,b.mouth-tb)-1.)
			for k in 9: row.append((knee+a.way*reach).lerp(knee,k/8.).lerp(knee.lerp(knee+b.way*reach,k/8.),k/8.))
		row.append(node.p+b.way*b.mouth+right)
		kerbs.append(row)
	return kerbs


# Refined centre lines, for everything that keeps clear of a road.
func courses() -> PackedVector4Array:
	var lines := PackedVector4Array()
	for edge in edges:
		for i in range(1,edge.points.size()): lines.append(Vector4(edge.points[i-1].x,edge.points[i-1].y,edge.points[i].x,edge.points[i].y))
	return lines


# The same with as few lines as some error allows: highways, or the rest.
func outlines(slack: float,wide: bool) -> PackedVector4Array:
	var lines := PackedVector4Array()
	for edge in edges:
		if (edge.kind==HIGHWAY)!=wide: continue
		var from := 0
		for i in range(2,edge.points.size()+1):
			var last := i==edge.points.size()
			var fits := not last
			if fits:
				for k in range(from+1,i):
					if Geometry2D.get_closest_point_to_segment(edge.points[k],edge.points[from],edge.points[i]).distance_to(edge.points[k])>slack: fits = false
			if fits: continue
			lines.append(Vector4(edge.points[from].x,edge.points[from].y,edge.points[i-1].x,edge.points[i-1].y))
			from = i-1
	return lines


# Is this place within some metres of a junction?
func inside(p: Vector2,room: float) -> bool:
	for node in nodes:
		if not node.junction() or node.p.distance_squared_to(p)>6400.: continue
		var ring := PackedVector2Array()
		for row in outline(node): ring.append_array(row)
		if Geometry2D.is_point_in_polygon(p,ring): return true
		for i in ring.size():
			if Geometry2D.get_closest_point_to_segment(p,ring[i],ring[i-1]).distance_to(p)<room: return true
	return false


# Is it in the way of any road?
func blocks(p: Vector2,room: float) -> bool:
	if inside(p,room): return true
	for edge in edges:
		if not edge.box.grow(edge.half()+room+1.).has_point(p): continue
		for i in range(1,edge.points.size()):
			if Geometry2D.get_closest_point_to_segment(p,edge.points[i-1],edge.points[i]).distance_to(p)<edge.half()+room: return true
	return false
