extends RefCounted
## Back streets and alleys as one piece of paving. Lanes come in as plain
## rectangles. Where they meet, cross or turn they become one shape with
## rounded corners, and where one leaves a street it opens with a wider mouth.
## Coordinates are those of the plan the lanes were laid out in.
const TURN := 2. # Fillet between two lanes and at a mouth,
const ROUND := 2.4 # and the outer corner of a bend or a dead end.
const STUB := 4. # Shorter ends behind a crossing are left out.
const SAME := .02
enum { SHUT, MOUTH, ON } # How a lane ends. It goes on at a bay border.


class Lane:
	var a: Vector2
	var b: Vector2
	var width: float
	var ends := Vector2i(SHUT,SHUT)

	func _init(from: Vector2,to: Vector2,wide: float) -> void:
		a = from
		b = to
		width = wide

	func area() -> Rect2:
		var across := (b-a).normalized().orthogonal().abs()*width*.5
		return Rect2(a,b-a).abs().grow_individual(across.x,across.y,across.x,across.y)


var lanes: Array[Lane] = []
var parts: Array[PackedVector2Array] = [] # Convex or not, but without holes.
var rims: Array[PackedVector2Array] = [] # Edges, with the lanes on their right.
var gates: Array[Rect2] = [] # Kerbs of the streets that are lowered.


# `streets` as in street_infill.gd, `halves` the half width of each avenue.
static func block(streets: Array,center: Vector3,halves: Dictionary):
	var net = new()
	for s in streets:
		var lane := Lane.new(Vector2(s.a.x,s.a.z),Vector2(s.b.x,s.b.z),s.width)
		for end in 2:
			var p: Vector2 = lane.b if end else lane.a
			var way := (lane.b-lane.a).normalized()
			var at := p-Vector2(center.x,center.z)
			for d: Vector3 in halves:
				var ahead := Vector2(d.x,d.z)
				if at.dot(ahead)<0. or absf(way.dot(ahead))>.1: continue
				if absf(absf(at.dot(way))-halves[d])<SAME: lane.ends[end] = MOUTH
		if s.port: lane.ends.y = ON
		net.lanes.append(lane)
	net._build()
	return net


# Lanes of a cut bay, along its edge and behind it.
static func quarter(plan):
	var net = new()
	for r: Rect2 in plan.lanes:
		var c := r.get_center()
		if r.size.x>=r.size.y:
			net.lanes.append(Lane.new(Vector2(r.position.x,c.y),Vector2(r.end.x,c.y),r.size.y))
			continue
		var kerb: float = plan.kerb(c.x)
		var lane := Lane.new(Vector2(c.x,r.position.y-2. if is_nan(kerb) else kerb),Vector2(c.x,r.end.y+2.),r.size.x)
		if not is_nan(kerb): lane.ends.x = MOUTH
		net.lanes.append(lane)
	net._build()
	return net


func _build() -> void:
	if lanes.is_empty(): return
	var areas: Array[Rect2] = []
	var open := [] # From, to and kind.
	for lane in lanes: areas.append(_reach(lane))
	for lane in lanes:
		var way := (lane.b-lane.a).normalized()
		var side := way.orthogonal()*lane.width*.5
		for end in 2:
			if lane.ends[end]==SHUT: continue
			var p := lane.b if end else lane.a
			open.append([p-side,p+side,lane.ends[end]])
			if lane.ends[end]==ON: continue
			var wide := side.abs()*(1.+TURN/(lane.width*.5))+way.abs()*.7
			gates.append(Rect2(p-wide,wide*2.))
	var rings: Array[PackedVector2Array] = []
	var holes: Array[PackedVector2Array] = []
	for loop in _trace(areas):
		var ring := _soften(loop,open)
		var area := 0.
		for i in loop.size(): area += (loop[i-1]-loop[0]).cross(loop[i]-loop[0])
		if area>0.: rings.append(ring)
		else: holes.append(ring)
	for ring in rings: _fill(ring,holes)


# A lane runs on to the far side of the one it ends in, which closes a corner.
# One that ends just behind a crossing stops there as well.
func _reach(lane: Lane) -> Rect2:
	var r := lane.area()
	var way := (lane.b-lane.a).normalized()
	for end in 2:
		if lane.ends[end]!=SHUT: continue
		var p := lane.b if end else lane.a
		var out := way if end else -way
		var last := -INF # Far side of the last lane met, from the end.
		for other in lanes:
			if other==lane or absf((other.b-other.a).normalized().dot(way))>.1: continue
			var there := other.area()
			var side := maxf((there.position-p).dot(out),(there.end-p).dot(out))
			if side<-STUB or not there.grow(SAME).intersects(Rect2(p,Vector2.ZERO).expand(p-out*STUB).grow(SAME)): continue
			if there.grow(SAME).has_point(p) or side<=0.: last = maxf(last,side)
		if last==-INF: continue
		var tip := p+out*last
		var axis := out.abs().max_axis_index()
		if out[axis]>0.: r.end[axis] = tip[axis]
		else:
			r.size[axis] += r.position[axis]-tip[axis]
			r.position[axis] = tip[axis]
	return r


# Outline of all rectangles together. Lanes are always on the same hand.
static func _trace(areas: Array[Rect2]) -> Array[PackedVector2Array]:
	var xs := _marks(areas,0)
	var ys := _marks(areas,1)
	var w := xs.size()-1
	var taken := {}
	for r in areas:
		for j in range(_index(ys,r.position.y),_index(ys,r.end.y)):
			for i in range(_index(xs,r.position.x),_index(xs,r.end.x)): taken[j*w+i] = true
	var next := {} # Corner to the corners that follow it.
	for cell: int in taken:
		var i := cell%w
		var j := cell/w
		if not taken.has(cell-w): _step(next,Vector2i(i,j),Vector2i(i+1,j))
		if i==w-1 or not taken.has(cell+1): _step(next,Vector2i(i+1,j),Vector2i(i+1,j+1))
		if not taken.has(cell+w): _step(next,Vector2i(i+1,j+1),Vector2i(i,j+1))
		if i==0 or not taken.has(cell-1): _step(next,Vector2i(i,j+1),Vector2i(i,j))
	var loops: Array[PackedVector2Array] = []
	while not next.is_empty():
		var start: Vector2i = next.keys()[0]
		var at := start
		var way := Vector2i.ZERO
		var ring: Array[Vector2i] = []
		while true:
			var row: Array = next[at]
			var pick := 0
			# Two lanes that only touch at a corner stay apart.
			if row.size()>1 and (way.x*(row[1]-at).y-way.y*(row[1]-at).x)>0: pick = 1
			var to: Vector2i = row.pop_at(pick)
			if row.is_empty(): next.erase(at)
			if to-at!=way: ring.append(at)
			way = to-at
			at = to
			if at==start: break
		var first := ring[1]-ring[0]
		if signi(first.x)==way.x and signi(first.y)==way.y: ring.remove_at(0)
		var loop := PackedVector2Array()
		for p in ring: loop.append(Vector2(xs[p.x],ys[p.y]))
		loops.append(loop)
	return loops


static func _step(next: Dictionary,a: Vector2i,b: Vector2i) -> void:
	if next.has(a): next[a].append(b)
	else: next[a] = [b]


static func _marks(areas: Array[Rect2],axis: int) -> PackedFloat64Array:
	var all := PackedFloat64Array()
	for r in areas: all.append_array([r.position[axis],r.end[axis]])
	all.sort()
	var row := PackedFloat64Array()
	for v in all: if row.is_empty() or v-row[-1]>SAME: row.append(v)
	return row


static func _index(row: PackedFloat64Array,v: float) -> int:
	for i in row.size(): if absf(row[i]-v)<=SAME*1.01: return i
	return 0


# Round the corners and note every edge that is not open.
func _soften(loop: PackedVector2Array,open: Array) -> PackedVector2Array:
	var count := loop.size()
	var kinds := PackedByteArray()
	for i in count: kinds.append(_kind(loop[i],loop[(i+1)%count],open))
	var ring := PackedVector2Array()
	var shut := PackedByteArray() # Of the piece that starts at each point.
	for i in count:
		var p := loop[i]
		var before := p-loop[i-1]
		var after := loop[(i+1)%count]-p
		var a := before.normalized()
		var b := after.normalized()
		var ka := kinds[i-1]
		var kb := kinds[i]
		var from := p
		var to := p
		if ka==MOUTH or kb==MOUTH:
			# The mouth is wider than the lane.
			if ka==MOUTH: from = p+a*minf(TURN,after.length()*.45)
			else: from = p-a*minf(TURN,before.length()*.45)
			if kb==MOUTH: to = p-b*minf(TURN,before.length()*.45)
			else: to = p+b*minf(TURN,after.length()*.45)
		elif ka==SHUT and kb==SHUT:
			var r := minf(ROUND if a.cross(b)>0. else TURN,minf(before.length(),after.length())*.45)
			from = p-a*r
			to = p+b*r
		if from==to:
			ring.append(p)
			shut.append(int(kb==SHUT))
			continue
		for k in 7:
			ring.append(from.lerp(p,k/6.).lerp(p.lerp(to,k/6.),k/6.))
			shut.append(int(kb==SHUT) if k==6 else 1)
	_edges(ring,shut)
	return ring


static func _kind(a: Vector2,b: Vector2,open: Array) -> int:
	var middle := (a+b)*.5
	var way := (b-a).normalized()
	for o in open:
		if absf(way.cross(o[0]-a))>SAME or absf(way.cross(o[1]-a))>SAME: continue
		if Geometry2D.get_closest_point_to_segment(middle,o[0],o[1]).distance_to(middle)<SAME: return o[2]
	return SHUT


func _edges(ring: PackedVector2Array,shut: PackedByteArray) -> void:
	var first := maxi(0,shut.find(0))
	var row := PackedVector2Array()
	for k in ring.size()+1:
		var i := (first+k)%ring.size()
		if row.is_empty() or row[-1].distance_to(ring[i])>.005: row.append(ring[i])
		if shut[i] and k<ring.size(): continue
		if row.size()>1: rims.append(row)
		row = PackedVector2Array([ring[i]])


# Cut a shape into strips so that no block of houses stays inside one.
func _fill(ring: PackedVector2Array,holes: Array[PackedVector2Array]) -> void:
	var inside := holes.filter(func(h): return Geometry2D.is_point_in_polygon(h[0],ring))
	if inside.is_empty():
		parts.append(ring)
		return
	var box := _bounds(ring).grow(1.)
	var cuts := PackedFloat32Array([box.position.x,box.end.x])
	for hole in inside: cuts.append(_bounds(hole).get_center().x)
	cuts.sort()
	for i in range(1,cuts.size()):
		if cuts[i]-cuts[i-1]<.01: continue
		var strip := PackedVector2Array([Vector2(cuts[i-1],box.position.y),Vector2(cuts[i],box.position.y),Vector2(cuts[i],box.end.y),Vector2(cuts[i-1],box.end.y)])
		var left := Geometry2D.intersect_polygons(ring,strip)
		for hole in inside:
			var rest: Array[PackedVector2Array] = []
			for part in left: rest.append_array(Geometry2D.clip_polygons(part,hole))
			left = rest
		parts.append_array(left)


static func _bounds(ring: PackedVector2Array) -> Rect2:
	var box := Rect2(ring[0],Vector2.ZERO)
	for p in ring: box = box.expand(p)
	return box
