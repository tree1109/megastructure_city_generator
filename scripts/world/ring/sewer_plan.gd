extends RefCounted
## Foul drains of a megastructure. Every storey falls through mains inside its
## box deck to the nearest load-bearing core. A trunk on the axis of that core
## takes them down to the ground. It is wide enough for a stair, and leads to
## the maintenance gallery on every level the core serves.
## Plan-local metres. Nothing here carries load or changes the street graph.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Ramp := V.Ramp
const UP := Vector3.UP
const STEPS := 24 # Panels of the barrel and treads of one turn.
const RADIUS := 6. # Clear bore.
const SHELL := 6.5
const EYE := 3.5 # Open shaft inside the stair.
const RISE := 15.
const GALLERY := 30.3 # Inner lip of the maintenance gallery round the well.
const OUT := Vector3.LEFT # The lift stands on the other side of the well.
const DOOR := 3.
const PIPE := 4.4
const SPOUT := 1.7 # Of an inlet, inside the bore.
const HEAD := 2.9 # Clear height over the stair, with its slope.
const CHAMBER := 8. # Outer radius where the mains join.
const MAIN := 21.7 # Axis of the mains below the walking level.
const FEED := 26. # The same at a core, under its girders.
const BESIDE := 44. # From the middle of a joint, clear of posts and streets.
const FARTHEST := 8 # Bays drained by one core.

class Gate:
	var level: int # Index in the schedule of the core. The ground is zero.
	var y: float
	var title: String
	var path := PackedVector3Array() # From the door to the gallery.

class Feed:
	var key: Vector3i
	var path := PackedVector3Array()
	var cut := false # The slab it came from is gone.

# Where a main empties into the bore, over the stair and into the open eye.
class Inlet:
	var out: Vector3
	var y: float
	var live: bool

class Trunk:
	var post: V.Core
	var ramp: Ramp
	var center: Vector3
	var rise := PackedFloat32Array() # Height of every tread since the ground.
	var marks: Dictionary[int,int] = {} # Tread of the landing at a storey.

	func _init(core: V.Core,road: Ramp) -> void:
		post = core
		ramp = road
		center = core.center+UP*Ramp.LIFT
		rise.append(center.y)
		var last := center.y
		for y in core.stops:
			if y-last<3.: continue
			_climb(y+Ramp.LIFT)
			marks[y] = rise.size()-1
			last = y

	# Every landing lies in front, with two level treads on either side.
	func _climb(goal: float) -> void:
		var from := rise[-1]
		var count := STEPS
		while (count-4)*RISE/STEPS<goal-from: count += STEPS
		for i in range(1,count+1): rise.append(lerpf(from,goal,clampf(float(i-2)/(count-4),0.,1.)))

	func tread(n: int,radius: float) -> Vector3:
		var p := center+OUT.rotated(UP,TAU*(n%STEPS)/STEPS)*radius
		p.y = rise[n] if n<rise.size() else rise[-1]
		return p

	# One door for each level of the schedule the lift also follows. `access`
	# is the CoreAccess of this core today. The stair itself never moves.
	func gates(access) -> Array[Gate]:
		var result: Array[Gate] = []
		if access.levels.size()<2: return result # No gallery to lead to.
		for n: int in access.levels.size():
			var gate := Gate.new()
			gate.level = n
			gate.y = access.levels[n]
			if n>0 and not marks.has(roundi(gate.y-Ramp.LIFT)): continue
			gate.title = "地面" if n==0 else "Y  %d m"%roundi(gate.y-Ramp.LIFT)
			for r: float in [RADIUS,GALLERY]:
				var p := center+OUT*r
				p.y = gate.y
				gate.path.append(p)
			result.append(gate)
		return result

	# Branches from each corner slab. They leave the axis between the water
	# and power risers of that corner, then pass beside the inner bearing on
	# the power side and take the gap between two coils of the road.
	func feeds(fallen: Dictionary) -> Array[Feed]:
		var result: Array[Feed] = []
		for key in post.seats:
			var d := post.direction(key)
			var side := UP.cross(d)
			var y := _gap(key.y,d,side)
			if y==-INF: continue
			var feed := Feed.new()
			feed.key = key
			feed.cut = fallen.has(key)
			for q: Vector2 in RUN:
				var p := center+d*q.x+side*q.y
				p.y = y
				feed.path.append(p)
			if feed.cut: feed.path[-1] = feed.path[-2].lerp(feed.path[-1],.82)
			result.append(feed)
		return result

	# The chamber round the barrel lets the water in a little above or below
	# its main, wherever nobody on the stair has to duck.
	func inlets(fallen: Dictionary) -> Array[Inlet]:
		var result: Array[Inlet] = []
		for feed in feeds(fallen):
			var inlet := Inlet.new()
			inlet.out = (feed.path[0]-center)*Vector3(1,0,1)/RADIUS
			inlet.live = not feed.cut
			var turn := posmod(roundi(OUT.signed_angle_to(inlet.out,UP)*STEPS/TAU),STEPS)
			var best := -INF
			for shift: float in [0.,-1.,1.,-2.,2.,-3.,3.]:
				var at := feed.path[0].y+shift
				var room := INF
				for n in range(turn,rise.size()+STEPS,STEPS):
					var step: float = rise[mini(n,rise.size()-1)]
					room = minf(room,at-SPOUT*.5-step-HEAD if step<at else step-at-SPOUT*.5-1.)
				if room<=best: continue
				best = room
				inlet.y = at
				if room>=0.: break
			if best>=0.: result.append(inlet)
		return result

	const RUN: Array[Vector2] = [Vector2(RADIUS,0),Vector2(27.5,0),Vector2(33,-8.6),Vector2(66,-8.6)]

	func _gap(level: int,d: Vector3,side: Vector3) -> float:
		# Treads of the spiral that lie over or under the outer run.
		var near := PackedFloat32Array()
		if ramp:
			for p in ramp.path:
				var o := p-ramp.center
				var q := Vector2(o.dot(d),o.dot(side))
				if Geometry2D.get_closest_point_to_segment(q,RUN[2],RUN[3]).distance_to(q)<Ramp.HALF+PIPE: near.append(p.y)
		for step: float in [0.,-3.,3.,-6.,6.,-9.,9.,-12.]:
			var y := level-FEED+step
			var free := true
			for h in near:
				if y<h+8. and y>h-8.5: free = false
			for stop in post.stops:
				if y>stop-7. and y<stop+16.: free = false # Galleries and gates.
			var tie := posmod(roundi(y-post.center.y-8.),52)
			if ramp and (tie<5 or tie>47): free = false
			if free: return y
		return -INF

var trunks: Dictionary[Vector2i,Trunk] = {}
# Next bay on the way to a core. A core bay drains into its own corner.
var flow: Dictionary[Vector3i,Vector3i] = {}


func _init(city) -> void:
	var volume: V = city.plan.volume
	for cell in volume.cores:
		var post := volume.cores[cell]
		var road: Ramp = city.ramps.get(cell)
		trunks[cell] = Trunk.new(post,road)
	_drain(city,volume)


# Nearest core on the same storey, breadth first in a fixed order.
func _drain(city,volume: V) -> void:
	var queue: Array[Vector3i] = []
	var far := {}
	for cell in volume.cores:
		for key in volume.cores[cell].seats:
			if far.has(key): continue
			flow[key] = Vector3i.ZERO
			far[key] = 0
			queue.append(key)
	var head := 0
	while head<queue.size():
		var key := queue[head]
		head += 1
		if far[key]>=FARTHEST: continue
		for d: Vector3i in V.SIDES:
			var next := key+d
			if far.has(next) or not city.plan.parcels.has(next) or volume.is_partial(next) or volume.crosses_wall(key.x,next.x): continue
			flow[next] = -d
			far[next] = far[key]+1
			queue.append(next)


# The upstream end of a main that lost the next slab on its way.
func leaking(key: Vector3i,fallen: Dictionary) -> bool:
	return flow.get(key,Vector3i.ZERO)!=Vector3i.ZERO and not fallen.has(key) and fallen.has(key+flow[key])


# Where a main leaves a bay, on the side shared with the next one.
func joint(key: Vector3i) -> Vector3:
	var d := Vector3(flow[key])
	return Vector3(key.x*V.BAY+V.BAY*.5,key.y-MAIN,key.z*V.BAY+V.BAY*.5)+d*V.BAY*.5+UP.cross(d)*BESIDE


# Mains of one bay in plan, each turning once on its way to the outlet.
func runs(key: Vector3i) -> Array[PackedVector2Array]:
	var result: Array[PackedVector2Array] = []
	if not flow.has(key): return result
	var d := flow[key]
	var end := Vector2(key.x+.5,key.z+.5)*V.BAY
	if d!=Vector3i.ZERO:
		var p := joint(key)
		end = Vector2(p.x,p.z)
	for side: Vector3i in V.SIDES:
		var from := key-side
		if flow.get(from,Vector3i.ZERO)!=side: continue
		var p := joint(from)
		var a := Vector2(p.x,p.z)
		var line := PackedVector2Array([a])
		if d==Vector3i.ZERO: line.append(a+Vector2(side.x,side.z)*96.)
		elif d==side: line.append(end)
		else: line.append_array([Vector2(end.x,a.y) if side.x else Vector2(a.x,end.y),end])
		result.append(line)
	# A bay at the head of a branch has a main of its own.
	if result.is_empty() and d!=Vector3i.ZERO: result.append(PackedVector2Array([end-Vector2(d.x,d.z)*170.,end]))
	return result


# Lengths of those mains that show inside an open block of the deck.
func exposed(key: Vector3i,hole) -> Array[PackedVector3Array]:
	var result: Array[PackedVector3Array] = []
	var ring := PackedVector2Array()
	for q: Vector2 in hole.shape:
		var p: Vector3 = hole.at(q.x,q.y)
		ring.append(Vector2(p.x,p.z))
	# The collapse in the frame took its part of the pipe along.
	var gone := PackedVector2Array()
	if hole.wreck.z>0.:
		for i in 12:
			var p: Vector3 = hole.at(hole.wreck.x+cos(i*TAU/12.)*hole.wreck.z,hole.wreck.y+sin(i*TAU/12.)*hole.wreck.z)
			gone.append(Vector2(p.x,p.z))
	for line in runs(key):
		for part in Geometry2D.intersect_polyline_with_polygon(line,ring):
			var pieces := [part] if gone.is_empty() else Geometry2D.clip_polyline_with_polygon(part,gone)
			for piece: PackedVector2Array in pieces:
				var path := PackedVector3Array()
				for p in piece: path.append(Vector3(p.x,key.y-MAIN,p.y))
				if path.size()>1 and path[0].distance_to(path[-1])>1.: result.append(path)
	return result
