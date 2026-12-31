extends RefCounted
## What carries an old street that stands higher than its deck: a body of rubble
## behind walls, with ramps or stairs at its ends, and what the houses along it
## stand on. See street_weave.gd for where. The top goes into the same mesh as
## the paving. A bay draws what lies on it, cut where its deck ends, and so does
## the next one: no piece is left to the other side.
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const UP := Vector3.UP
const PIECE := 2. # Metres along the street.
const TURN := .35 # Sharper corners get a fan of pieces, each turning no more than this.
const RAIL := .95
const DROP := .4 # Nobody falls over less.
const WHOLE: PackedVector2Array = [] # No edge of the deck runs through a piece.
const WALLS := ["6d6a60","66675f","716b5e"]
const CURB := "7a766a"
const IRON := ["4d5a58","5f4f41","46525c"]

# A stretch between two heights.
class Slab:
	var a: Vector2
	var b: Vector2
	var out_a: Vector2 # Across it, one metre,
	var out_b: Vector2
	var off_a: Vector2 # and the same for the other side. They differ at a corner.
	var off_b: Vector2
	var low: float # Height at `a`
	var high: float # and at `b`.
	var from: float
	var to: float
	var here := false # On this bay, and on what is left of it,
	var cut := false # but not with all of it.

	func at(end: int,side: float,wide: float) -> Vector2:
		var v := side*wide
		if end==0: return a+(out_a if v>0. else off_a)*v
		return b+(out_b if v>0. else off_b)*v

	func ring(wide: float) -> PackedVector2Array: return PackedVector2Array([at(0,-1.,wide),at(1,-1.,wide),at(1,1.,wide),at(0,1.,wide)])


static func slabs(road: Weave.Road,bay: Rect2,ground: PackedVector2Array,whole: bool) -> Array[Slab]:
	var all: Array[Slab] = []
	var corners := _corners(road.line)
	for i in range(1,road.climb.size()):
		var p := road.climb[i-1]
		var q := road.climb[i]
		var count := ceili((q.x-p.x)/PIECE)
		for n in count:
			var s := lerpf(p.x,q.x,float(n)/count)
			var t := lerpf(p.x,q.x,float(n+1)/count)
			var low := lerpf(p.y,q.y,float(n)/count)
			var high := lerpf(p.y,q.y,float(n+1)/count)
			var from := s
			var foot := low
			for corner in corners:
				if corner.x<=s+.02 or corner.x>=t-.02: continue
				var y := lerpf(low,high,(corner.x-s)/(t-s))
				_slab(all,road,from,corner.x,foot,y)
				_bend(all,corner.y)
				from = corner.x
				foot = y
			_slab(all,road,from,t,foot,high)
	if road.tip:
		# Room to turn around, as far as the paving of a dead end goes.
		var last := all[-1] if road.tip>0 else all[0]
		var cap := Slab.new()
		var way := (last.b-last.a).normalized()*road.half
		cap.low = last.high if road.tip>0 else last.low
		cap.high = cap.low
		if road.tip>0:
			cap.a = last.b
			cap.b = last.b+way
			cap.out_a = last.out_b
			cap.off_a = last.off_b
			cap.out_b = way.normalized().orthogonal()
			cap.off_b = cap.out_b
			cap.from = last.to
			cap.to = last.to+road.half
			all.append(cap)
		else:
			cap.b = last.a
			cap.a = last.a-way
			cap.out_b = last.out_a
			cap.off_b = last.off_a
			cap.out_a = way.normalized().orthogonal()
			cap.off_a = cap.out_a
			cap.from = -road.half
			all.insert(0,cap)
	for slab in all:
		var ring := slab.ring(road.body())
		var area := Weave.bounds(ring)
		if not area.intersects(bay): continue
		slab.here = true
		if whole and bay.encloses(area): continue
		# By halves, as it is drawn. In a sharp bend its sides cross.
		var left := 0.
		var full := 0.
		for half: PackedVector2Array in [PackedVector2Array([ring[0],ring[1],ring[2]]),PackedVector2Array([ring[0],ring[2],ring[3]])]:
			full += _size(half)
			for part in Geometry2D.intersect_polygons(half,ground): left += _size(part)
		slab.here = left>.001
		slab.cut = left<full-.001
	return all


static func _size(ring: PackedVector2Array) -> float:
	var sum := 0.
	for i in ring.size(): sum += (ring[i-1]-ring[0]).cross(ring[i]-ring[0])
	return absf(sum)*.5


# Where a line turns sharply, and by how much.
static func _corners(line: PackedVector2Array) -> PackedVector2Array:
	var found := PackedVector2Array()
	var s := 0.
	for i in range(1,line.size()-1):
		s += line[i].distance_to(line[i-1])
		var turn := (line[i]-line[i-1]).angle_to(line[i+1]-line[i])
		if absf(turn)>TURN*.5: found.append(Vector2(s,turn))
	return found


# Round the outer side of a corner, as wide as before. On the inner side both
# streets end at one point: on a slope the next one would be a ledge there.
static func _bend(all: Array[Slab],turn: float) -> void:
	var last := all[-1]
	var first := (last.b-last.a).normalized().orthogonal()
	var middle := first.rotated(turn*.5)
	last.out_b = first if turn>0. else middle
	last.off_b = middle if turn>0. else first
	var count := ceili(absf(turn)/TURN)
	for n in count:
		var slab := Slab.new()
		slab.a = last.b
		slab.b = last.b
		var next := first.rotated(turn*(n+1)/count)
		slab.out_a = all[-1].out_b
		slab.off_a = all[-1].off_b
		slab.out_b = next if turn>0. else middle
		slab.off_b = middle if turn>0. else next
		slab.low = last.high
		slab.high = last.high
		slab.from = last.to
		slab.to = last.to
		all.append(slab)


static func _slab(all: Array[Slab],road: Weave.Road,s: float,t: float,low: float,high: float) -> void:
	var slab := Slab.new()
	var p := Weave.along(road.line,s)
	var q := Weave.along(road.line,t)
	slab.a = p[0]
	slab.b = q[0]
	slab.out_b = (q[1]+Weave.along(road.line,t+.02)[1]).normalized().orthogonal()
	slab.off_b = slab.out_b
	slab.out_a = all[-1].out_b if not all.is_empty() else p[1].orthogonal()
	slab.off_a = all[-1].off_b if not all.is_empty() else slab.out_a
	slab.low = low
	slab.high = high
	slab.from = s
	slab.to = t
	all.append(slab)


static func pave(carpet: Paving,road: Weave.Road,bay: Rect2,ground: PackedVector2Array,whole: bool,lift: float,ink: Color,finish: int) -> void:
	if not road.area.grow(4.).intersects(bay): return
	var wide := road.body()
	var wall := Color(WALLS[posmod(road.name,3)])
	var all := slabs(road,bay,ground,whole)
	for n in all.size():
		var slab := all[n]
		if not slab.here: continue
		var edge := ground if slab.cut else WHOLE
		var steps := absf(slab.high-slab.low)>.001 if road.stairs else false
		if steps: _flight(carpet,road,slab,bay,edge,ink,finish)
		else:
			_top(carpet,slab,-road.half,road.half,lift,edge,ink,finish)
			# A little lower, since the inner sides of a bend may overlap.
			for side: float in [-1.,1.]: _top(carpet,slab,side*road.half,side*wide,lift-.004,edge,Color(CURB),Paving.STONE)
			_section(carpet,_lid(carpet,slab,-wide,wide,lift),bay,edge,wall)
		# What one walks on. Stairs are a slope to the feet.
		_sheet(carpet,_lid(carpet,slab,-wide,wide,lift),edge,ink,finish,false,true)
		for side: float in [-1.,1.]:
			var a := slab.at(0,side,wide)
			var b := slab.at(1,side,wide)
			_panel(carpet,a,b,Vector2.ZERO,Vector2(slab.low+lift,slab.high+lift),(b-a).orthogonal()*side,edge,wall)
		if n==0 and slab.low>.05: _panel(carpet,slab.at(0,-1.,wide),slab.at(0,1.,wide),Vector2.ZERO,Vector2.ONE*(slab.low+lift),slab.a-slab.b,edge,wall)
		if n==all.size()-1 and slab.high>.05: _panel(carpet,slab.at(1,1.,wide),slab.at(1,-1.,wide),Vector2.ZERO,Vector2.ONE*(slab.high+lift),slab.b-slab.a,edge,wall)


static func _quad(carpet: Paving,a: Vector3,b: Vector3,c: Vector3,d: Vector3,out: Vector3,ink: Color,finish: int,solid := false) -> void:
	if (c-a).cross(b-a).dot(out)<0.:
		var swap := b
		b = d
		d = swap
	carpet._triangle(a,b,c,ink,finish)
	carpet._triangle(a,c,d,ink,finish)
	if solid: carpet.faces.append_array(PackedVector3Array([a,b,c,a,c,d]))


# Corners of what lies on top, from one distance beside the middle to another.
static func _lid(carpet: Paving,slab: Slab,from: float,to: float,lift: float) -> PackedVector3Array:
	return PackedVector3Array([carpet._up(slab.at(0,1.,from),slab.low+lift),carpet._up(slab.at(1,1.,from),slab.high+lift),carpet._up(slab.at(1,1.,to),slab.high+lift),carpet._up(slab.at(0,1.,to),slab.low+lift)])


static func _top(carpet: Paving,slab: Slab,from: float,to: float,lift: float,edge: PackedVector2Array,ink: Color,finish: int) -> void:
	_sheet(carpet,_lid(carpet,slab,from,to,lift),edge,ink,finish)


# Four corners seen from above, as far as the deck goes. `edge` is empty where
# it goes on all around.
static func _sheet(carpet: Paving,p: PackedVector3Array,edge: PackedVector2Array,ink: Color,finish: int,seen := true,solid := false) -> void:
	for half: Array in [[p[0],p[1],p[2]],[p[0],p[2],p[3]]]:
		var faces := PackedVector3Array(half)
		var flat := PackedVector2Array()
		for q in faces: flat.append(Vector2(q.x,q.z))
		if _size(flat)<.0001: continue
		if not edge.is_empty():
			faces.clear()
			var plane := Plane(half[0],half[1],half[2])
			for part in Geometry2D.intersect_polygons(flat,edge):
				var cap := Geometry2D.triangulate_polygon(part)
				# It gives up on very small ones. Those are convex.
				if cap.is_empty(): for i in range(2,part.size()): cap.append_array(PackedInt32Array([0,i-1,i]))
				for i in cap: faces.append(Vector3(part[i].x,(plane.d-plane.normal.x*part[i].x-plane.normal.z*part[i].y)/plane.normal.y,part[i].y))
		for i in range(0,faces.size(),3):
			var a := faces[i]
			var b := faces[i+1]
			var c := faces[i+2]
			if (c-a).cross(b-a).y<0.:
				b = faces[i+2]
				c = faces[i+1]
			if seen: carpet._triangle(a,b,c,ink,finish)
			if solid: carpet.faces.append_array(PackedVector3Array([a,b,c]))


# A wall between two heights at `a` and two at `b`.
static func _panel(carpet: Paving,a: Vector2,b: Vector2,low: Vector2,high: Vector2,out: Vector2,edge: PackedVector2Array,ink: Color,solid := true) -> void:
	if a.distance_to(b)<.001: return
	for t in _left(a,b,edge):
		var p := a.lerp(b,t.x)
		var q := a.lerp(b,t.y)
		_quad(carpet,carpet._up(p,lerpf(low.x,low.y,t.x)),carpet._up(q,lerpf(low.x,low.y,t.y)),carpet._up(q,lerpf(high.x,high.y,t.y)),carpet._up(p,lerpf(high.x,high.y,t.x)),Vector3(out.x,0,out.y),ink,Paving.STONE,solid)


# What the deck still carries of a line, as shares of its length.
static func _left(a: Vector2,b: Vector2,edge: PackedVector2Array) -> Array[Vector2]:
	var whole: Array[Vector2] = [Vector2(0.,1.)]
	if edge.is_empty(): return whole
	whole.clear()
	var length := a.distance_to(b)
	for part in Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a,b]),edge):
		var s := a.distance_to(part[0])/length
		var t := a.distance_to(part[-1])/length
		if absf(t-s)*length>.001: whole.append(Vector2(minf(s,t),maxf(s,t)))
	return whole


# What fills it shows where the deck broke off. Between two bays nobody sees
# it, unless the other one fell, and no foot may catch on it.
static func _section(carpet: Paving,p: PackedVector3Array,bay: Rect2,edge: PackedVector2Array,ink: Color) -> void:
	if edge.is_empty(): return
	var ring := PackedVector2Array()
	for q in p: ring.append(Vector2(q.x,q.z))
	var area := Weave.bounds(ring).grow(.01)
	var turn := -1. if Geometry2D.is_polygon_clockwise(edge) else 1.
	var run := ring[1]-ring[0]
	for i in edge.size():
		var a := edge[i-1]
		var b := edge[i]
		if not area.intersects(Rect2(a,Vector2.ZERO).expand(b).grow(.01)): continue
		var seam := false
		for axis in 2: for side: float in [bay.position[axis],bay.end[axis]]: seam = seam or (absf(a[axis]-side)<.01 and absf(b[axis]-side)<.01)
		for t in _left(a,b,ring):
			var heights := Vector2.ZERO
			for end in 2: heights[end] = lerpf(p[0].y,p[1].y,clampf((a.lerp(b,t[end])-ring[0]).dot(run)/maxf(run.length_squared(),1e-6),0.,1.))-carpet._y
			_panel(carpet,a.lerp(b,t.x),a.lerp(b,t.y),Vector2.ZERO,heights,(b-a).orthogonal()*turn,WHOLE,ink,not seam)


# Steps rise by the same amount wherever the flight is cut into pieces.
static func _flight(carpet: Paving,road: Weave.Road,slab: Slab,bay: Rect2,edge: PackedVector2Array,ink: Color,finish: int) -> void:
	var wide := road.body()
	var up := slab.high>slab.low
	var foot := minf(slab.low,slab.high)
	var head := maxf(slab.low,slab.high)
	var run := slab.to-slab.from
	var first := floori(foot/Weave.RISER+.001)
	var last := ceili(head/Weave.RISER-.001)
	var out := (slab.a-slab.b)*(1. if up else -1.)
	var wall := Color(WALLS[posmod(road.name,3)])
	for k in range(first,last):
		# A tread is level over the part of the slope it stands for.
		var t0 := clampf((k*Weave.RISER-foot)/(head-foot),0.,1.)
		var t1 := clampf(((k+1)*Weave.RISER-foot)/(head-foot),0.,1.)
		if t1-t0<.001: continue
		var y := (k+1)*Weave.RISER+.01
		var from := t0 if up else 1.-t0
		var to := t1 if up else 1.-t1
		var row := []
		for t: float in [from,to]: for side: float in [-1.,1.]: row.append(slab.at(0,side,wide).lerp(slab.at(1,side,wide),t))
		var tread := PackedVector3Array([carpet._up(row[0],y),carpet._up(row[2],y),carpet._up(row[3],y),carpet._up(row[1],y)])
		_sheet(carpet,tread,edge,ink if k%2 else ink.lightened(.05),finish)
		_section(carpet,tread,bay,edge,wall)
		if absf(k*Weave.RISER-foot)<.02 or t0>0.: _panel(carpet,row[0],row[1],Vector2.ONE*(y-Weave.RISER),Vector2.ONE*y,out,edge,Color(CURB),false)
		for side in 2:
			var a: Vector2 = row[side]
			var b: Vector2 = row[2+side]
			var off := (slab.b-slab.a).orthogonal()*(1. if side else -1.)
			_panel(carpet,a,b,Vector2.ONE*(y-Weave.RISER*2.),Vector2.ONE*y,off,edge,wall,false)
	assert(run>0.)


# Fences along the drop, where no house of the same height closes it.
static func rails(target,infill: Plan) -> void:
	var bay := Rect2(infill._center.x,infill._center.z,0,0).grow(Plan.HALF)
	for road in infill.grown.roads:
		if road.climb.is_empty() or not road.area.grow(4.).intersects(bay): continue
		var wide := road.body()-.1
		var all := slabs(road,bay,infill.ground,infill.whole)
		var steps := _steps(infill,road.area.grow(4.))
		var ink: String = IRON[posmod(road.name>>4,3)]
		var y := infill._center.y
		for n in all.size():
			var slab := all[n]
			if not slab.here: continue
			for side: float in [-1.,1.]:
				if maxf(slab.low,slab.high)<DROP: continue
				var middle := (slab.from+slab.to)*.5
				var closed := false
				# Sides are counted the other way there.
				for part in road.lined[int(side<0.)]: closed = closed or (middle>part.x-.2 and middle<part.y+.2)
				if closed: continue
				var a := slab.at(0,side,wide)
				var b := slab.at(1,side,wide)
				# On the inner side of a sharp corner it would stand in the way.
				var t := _outside(road.line,a,b,wide-.1)
				if t.x<t.y: _fence(target,Vector3(a.x,y+slab.low,a.y).lerp(Vector3(b.x,y+slab.high,b.y),t.x),Vector3(a.x,y+slab.low,a.y).lerp(Vector3(b.x,y+slab.high,b.y),t.y),infill.ground if slab.cut else WHOLE,steps,ink)
			for end in 2:
				if (n!=0 or road.tip>=0) if end==0 else (n!=all.size()-1 or road.tip<=0): continue
				var a := slab.at(end,-1.,wide)
				var b := slab.at(end,1.,wide)
				for k in 3: _fence(target,Vector3(lerpf(a.x,b.x,k/3.),y+slab.low,lerpf(a.y,b.y,k/3.)),Vector3(lerpf(a.x,b.x,(k+1)/3.),y+slab.low,lerpf(a.y,b.y,(k+1)/3.)),infill.ground if slab.cut else WHOLE,steps,ink)


# The part of a side, as shares, that keeps this far from the middle of a street.
static func _outside(line: PackedVector2Array,a: Vector2,b: Vector2,room: float) -> Vector2:
	var free := Vector2(1.,0.)
	for n in 9:
		if Weave.beside(line,a.lerp(b,n/8.)).y<room: continue
		free = Vector2(minf(free.x,n/8.),maxf(free.y,n/8.))
	return free


# In front of the doors along a raised street there is no railing. Beside its
# end a door may look past it.
static func _steps(infill: Plan,near: Rect2) -> Array[PackedVector2Array]:
	var list: Array[PackedVector2Array] = []
	for home in infill.homes:
		if home.enters() and near.intersects(home.area): list.append(home.doorstep(maxf(1.3,home.step+.4),1.3))
	return list


static func _fence(target,a: Vector3,b: Vector3,edge: PackedVector2Array,steps: Array[PackedVector2Array],ink: String) -> void:
	var p := Vector2(a.x,a.z)
	var q := Vector2(b.x,b.z)
	var runs := _left(p,q,edge)
	var reach := Rect2(p,Vector2.ZERO).expand(q).grow(.05)
	for step in steps:
		if not Weave.bounds(step).intersects(reach): continue
		for gap in _left(p,q,step):
			var rest: Array[Vector2] = []
			for run in runs:
				if gap.y<=run.x or gap.x>=run.y: rest.append(run)
				else: for part: Vector2 in [Vector2(run.x,gap.x),Vector2(gap.y,run.y)]: if (part.y-part.x)*p.distance_to(q)>.2: rest.append(part)
			runs = rest
	for t in runs: _rail(target,a.lerp(b,t.x),a.lerp(b,t.y),ink)


static func _rail(target,a: Vector3,b: Vector3,ink: String) -> void:
	var steel: int = target.Finish.STEEL
	target._box(a+UP*RAIL*.5,Vector3(.06,RAIL,.06),ink,false,false,Basis.IDENTITY,steel)
	for h: float in [RAIL,RAIL*.55]: target._span(a+UP*h,b+UP*h,.05,.05,ink,false,steel)
	var way := (b-a)*Vector3(1,0,1)
	if way.length_squared()<.01: return
	target._collider((a+b)*.5+UP*.5,Vector3(.08,1.+absf(b.y-a.y),way.length()),Basis.looking_at(way,UP))


# Up to the level of the ground floor, and forward to the street.
static func plinth(target,home: Plan.Home) -> void:
	var b := home.frame.basis
	var deep := home.size.z+home.step+.1
	var ink: String = WALLS[posmod(home.name>>5,3)]
	target._box(home.frame.origin-UP*(home.base*.5+.01)+b.z*(home.step+.1)*.5,Vector3(home.size.x,home.base,deep),ink,true,false,b,target.Finish.STONE)
