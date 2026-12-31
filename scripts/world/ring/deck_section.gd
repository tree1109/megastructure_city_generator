extends RefCounted
## What a box deck is made of, wherever its outline shows: the two skins, the
## floors and compartments between them, the mains and the plant they serve.
## Terrace stays the closed solid for picking, tests and distant pages. A near
## bay swaps the walls listed in `dropped` for the hollow described here. Far
## tiers paint the same stretches with bands(). Plan-local metres.
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const City := Terrace.City
const V := Terrace.V
const Column := Terrace.Column
const Metro := preload("res://scripts/world/ring/metro.gd")
const Sewer := preload("res://scripts/world/ring/sewer_plan.gd")
const UP := Vector3.UP
const DEPTH := Terrace.DEPTH
const SKIN := 5. # Upper slab. Potholes in a street are 3 m deep.
const SOIL := 15. # The same under the soil of a park.
const SOLE := 38. # Walking level on the lower slab.
const FLOORS := [14.,26.] # The second meets the inspection walks of open blocks.
const THICK := .8
const BAND := 15. # Depth of the rooms behind a finished wall
const RUIN := 20. # and behind a broken one.
const MODULE := 16.
const TUNNEL := Metro.HALF+.7
const CONCRETE := "737b78"
const INNER := "59615f"
const BACK := "3a4242" # Walls that daylight hardly reaches.
const STEEL := "71675c"
const DARK := "3d4545"
const RAIL := "be733b"
const WATER := "496470"
const RUST := "8a4f38"
const PALE := "8d8f82"
const SHADE := Color("364147")
enum Finish { STONE, STEEL, ROAD, WINDOW, PAINT }

# Mains along the wall: how far behind it, axis below the pavement, size, ink.
# They stay clear of the tunnels across and of the drains 21.7 m down.
const MAINS := [[4.2,7.4,2.6,WATER,true],[8.6,6.6,1.3,RUST,true],[11.6,7.,1.7,PALE,false],[17.5,7.6,2.2,WATER,true],[3.2,16.7,1.5,RUST,true],[6.,16.3,.7,WATER,false],[7.2,16.3,.7,WATER,false],[13.4,17.,1.6,PALE,true],[22.5,16.8,1.4,RUST,false],[4.6,29.4,2.4,WATER,true],[8.2,28.4,1.,RUST,false],[12.6,29.,1.8,PALE,true],[19.,29.4,2.2,RUST,true]]
const TRAYS := [[6.4,11.6],[10.2,18.6],[6.8,31.6],[15.6,31.4]] # Cable trays.

# A stretch of wall of one kind, from one corner to the next.
class Run:
	var line := PackedVector2Array()
	var edges := PackedInt32Array()
	var torn := false
	var open := false # Nothing was ever built in front of these rooms.
	var reach := 0.
	var spans: Array[Vector2] = [] # Open parts, in metres along the line.
	var salt := 0

	func along() -> Vector2: return (line[-1]-line[0]).normalized()
	func inward() -> Vector2:
		var d := along()
		return Vector2(-d.y,d.x)
	func at(u: float,v: float) -> Vector2: return line[0]+along()*u+inward()*v

	func part(from: float,to: float) -> PackedVector2Array:
		var r := PackedVector2Array()
		var done := 0.
		for i in range(1,line.size()):
			var a := line[i-1]
			var b := line[i]
			var size := a.distance_to(b)
			if done+size>from and done<to:
				if r.is_empty(): r.append(a.lerp(b,maxf(0.,from-done)/size))
				r.append(a.lerp(b,minf(1.,(to-done)/size)))
			done += size
		return r

class Piece:
	var t: Transform3D
	var ink: String
	var finish: int
	var solid: bool
	var round_body := false
	var glow := false
	var close := false # Small, and left out of the middle tier.

var runs: Array[Run] = []
var rooms: Array[PackedVector2Array] = []
var dropped: Dictionary[int,bool] = {} # Triangles of the solid, by first index.
var parts: Array[Piece] = []
var faces := PackedVector3Array() # Triangles of slabs and walls.
var inks := PackedColorArray()
var decks: Array[Array] = [] # Floors as [shape, walking level].
var stairs: Array[Array] = []
var entries := PackedVector3Array() # Where a walk from an open block comes in.
var _form: Terrace
var _key: Vector3i
var _top := SKIN
var _origin: Vector2 # Local to the bay, where Clipper is exact enough.
var _tunnels: Array[PackedVector2Array] = []
var _low: Array[PackedVector2Array] = []
var _keep: Array[PackedVector2Array] = []
var _drains: Array[PackedVector2Array] = []
var _close := true
var _lit := false


func _init(city: City,key: Vector3i,form: Terrace,near := true,lit := false) -> void:
	_form = form
	_key = key
	_close = near
	_lit = lit
	_origin = Vector2(key.x,key.z)*V.BAY
	if form.basin>=0: _top = SOIL
	runs = survey(city,key,form)
	if runs.is_empty(): return
	_reserve(city)
	for run in runs:
		var own: Array[PackedVector2Array] = []
		for span in run.spans: own.append_array(_hollow(run,span))
		_fit_out(run,own)
	_walls()
	_drain()


func level() -> float: return _key.y


# --- Where the inside shows -------------------------------------------------

static func survey(city: City,key: Vector3i,form: Terrace) -> Array[Run]:
	var found: Array[Run] = []
	var v := city.plan.volume
	var n := form.outline.size()-1
	if n<3: return found
	var origin := Vector2(key.x,key.z)*V.BAY
	var ring := PackedVector2Array()
	for i in n: ring.append(Vector2(form.outline[i].x,form.outline[i].z)-origin)
	var kinds := PackedInt32Array() # 0 hidden, 1 wall, 2 broken, 3 lost neighbour, 4 open block
	for i in n: kinds.append(_kind(city,key,form,ring[i],ring[(i+1)%n],i))
	var parts := _quarters(form)
	var first := 0
	for i in n:
		if parts.has(i) or not _joined(ring,kinds,posmod(i-1,n),i):
			first = i
			break
	var run: Run
	for step in n:
		var i := (first+step)%n
		if kinds[i]==0:
			run = null
			continue
		if run==null or step==0 or parts.has(i) or not _joined(ring,kinds,posmod(i-1,n),i):
			run = Run.new()
			run.line.append(ring[i])
			run.torn = kinds[i]==2
			run.open = kinds[i]>=3
			found.append(run)
		run.line.append(ring[(i+1)%n])
		run.edges.append(i)
	var world := Vector2(v.x-V.HALF,v.z-V.HALF)
	for r in found:
		var p := (world+origin+r.line[0]).round()
		r.salt = hash([posmod(roundi(p.x),V.Ring.LENGTH),roundi(p.y),key.y])
		r.reach = RUIN if r.torn else BAND
		if form.craters and form.crater_at(r.edges[0]):
			# Rooms round a hole end before they reach the next bay.
			for q in r.line:
				for i in n: if kinds[i]!=2 and not form.is_seam(i): r.reach = minf(r.reach,Geometry2D.get_closest_point_to_segment(q,ring[i],ring[(i+1)%n]).distance_to(q)-2.)
		_open(v,key,r)
	return found.filter(func(r: Run) -> bool: return not r.spans.is_empty())


# The rim of a hole is taken in several stretches, each with a direction.
static func _quarters(form: Terrace) -> Dictionary:
	var found := {}
	for crater in form.craters:
		var count := 6 if crater.ring.size()>20 else 4
		var own := PackedInt32Array()
		for i in form.outline.size()-1: if form.crater_at(i)==crater: own.append(i)
		for m in count: if own: found[own[m*own.size()/count]] = true
	return found


static func _joined(ring: PackedVector2Array,kinds: PackedInt32Array,a: int,b: int) -> bool:
	if kinds[a]!=kinds[b] or kinds[a]==0: return false
	if kinds[a]==2: return true
	var n := ring.size()
	return absf((ring[b]-ring[a]).angle_to(ring[(b+1)%n]-ring[b]))<.42


static func _kind(city: City,key: Vector3i,form: Terrace,a: Vector2,b: Vector2,i: int) -> int:
	if a.distance_to(b)<.05 or form.is_seam(i): return 0
	var v := city.plan.volume
	var out := (b-a).normalized()
	out = Vector2(out.y,-out.x)
	var lost := false
	for t: float in [.04,.5,.96]:
		var p := a.lerp(b,t)+out*.6
		var bay := key+Vector3i(floori(p.x/V.BAY),0,floori(p.y/V.BAY))
		if bay==key: continue
		if form.lost.has(bay):
			lost = true
			continue
		if form.basin>=0 and Terrace.Parks.at(v,bay)==form.basin: return 0
		if not city.plan.parcels.has(bay) and not city.plan.rim.has(bay): continue
		var shape := v.deck_outline(bay)
		if shape.is_empty() or Geometry2D.is_point_in_polygon(p-Vector2(bay.x-key.x,bay.z-key.z)*V.BAY,shape): return 0
	if form.is_torn(i): return 2
	var middle := form.outline[i].lerp(form.outline[i+1],.5)
	for hole in form.openings:
		if hole.contains(middle,.3): return 4
	return 3 if lost else 1


# Rooms come in modules. Finished walls alternate them with plain panels and
# keep their corners closed.
static func _open(v: V,key: Vector3i,run: Run) -> void:
	var size := 0.
	for i in range(1,run.line.size()): size += run.line[i].distance_to(run.line[i-1])
	if size<(9. if run.torn else 20.): return
	if run.torn:
		run.spans.append(Vector2(0.,size))
		return
	var count := maxi(1,roundi(size/MODULE))
	var unit := size/count
	var from := -1
	var left := 0
	var gap := false
	for m in count+1:
		if left==0:
			gap = not gap
			var roll := hash(Vector2i(run.salt,m))
			left = 2+posmod(roll,4) if gap else 1+posmod(roll>>3,2)
		left -= 1
		var free := m<count and (gap or run.open) and (run.open or count<4 or m>0 and m<count-1)
		if free:
			for t: float in [0.,.5,1.]: free = free and _bears(v,key,run.at((m+t)*unit,3.))>9.
		if free and from<0: from = m
		elif not free and from>=0:
			var lead := 2. if from==0 else 0.
			run.spans.append(Vector2(from*unit+lead,m*unit-(2. if m==count else 0.)))
			from = -1


# Clear distance to the nearest bearing of a column.
static func _bears(v: V,key: Vector3i,p: Vector2) -> float:
	var best := INF
	for c in V.CORNERS:
		var spot: Vector2i = Vector2i(key.x,key.z)+c
		var radius := 0.
		if v.cores.has(spot): radius = V.Core.OUTER
		elif v.posts.has(spot): radius = Column.bearing_radius(v.posts[spot])
		else: continue
		best = minf(best,p.distance_to(Vector2(c)*V.BAY)-radius)
	return best


# Quads as [a, b, high, low] for the tiers that keep the solid deck. The strips
# of wall between them read as its floors.
static func bands(city: City,key: Vector3i,form: Terrace) -> Array[Array]:
	var found: Array[Array] = []
	var origin := Vector2(key.x,key.z)*V.BAY
	var levels := _storeys(SOIL if form.basin>=0 else SKIN)
	for run in survey(city,key,form):
		for span in run.spans:
			var rows: Array[PackedVector2Array] = []
			var line := run.part(span.x,span.y)
			if run.torn or line.size()>2:
				for i in range(1,line.size()): rows.append(PackedVector2Array([line[i-1],line[i]]))
			else: # One by one between the posts.
				var n := maxi(1,roundi((span.y-span.x)/MODULE))
				var gap := (line[1]-line[0]).normalized()*.8
				for i in n: rows.append(PackedVector2Array([line[0].lerp(line[1],float(i)/n)+gap,line[0].lerp(line[1],float(i+1)/n)-gap]))
			for row in rows:
				var a := row[0]
				var b := row[1]
				if a.distance_to(b)<2. or _bears(city.plan.volume,key,(a+b)*.5)<2.: continue
				var out := (b-a).normalized()
				out = Vector2(out.y,-out.x)*.15
				for s in levels: found.append([a+origin+out,b+origin+out,key.y-s.x,key.y-s.y])
	return found


# Ceiling and walking level of every storey, below the pavement.
static func _storeys(top: float) -> Array[Vector2]:
	var r: Array[Vector2] = []
	var high := top
	for y: float in FLOORS:
		if y-high<4.: continue
		r.append(Vector2(high,y))
		high = y+THICK
	r.append(Vector2(high,SOLE))
	return r


# --- The hollow --------------------------------------------------------------

func _reserve(city: City) -> void:
	var v := city.plan.volume
	for c in V.CORNERS:
		var spot: Vector2i = Vector2i(_key.x,_key.z)+c
		var radius := 0.
		if v.cores.has(spot): radius = V.Core.OUTER+5.
		elif v.posts.has(spot):
			radius = Column.bearing_radius(v.posts[spot])+3.
			if v.posts[spot].lift_face!=Vector3.ZERO: radius = maxf(radius,v.posts[spot].lift_reach+7.)
		else: continue
		var ring := PackedVector2Array()
		for i in 16: ring.append(Vector2(c)*V.BAY+Vector2.from_angle(TAU*i/16.)*radius/cos(PI/16.))
		_keep.append(ring)
	var metro := city.viaducts.metro
	var bay := Vector2i(_key.x,_key.z)
	for dx in range(-1,2): for dz in range(-1,2):
		var s := metro.station(_key+Vector3i(dx,0,dz))
		if s: _keep.append(_strip(_plan(s.to(-Metro.BOX-3.,0.)),_plan(s.to(Metro.BOX+3.,0.)),Metro.WIDE+5.5))
		for piece: Metro.Piece in metro.pieces(bay+Vector2i(dx,dz)):
			if piece.level!=_key.y: continue
			var strip := _strip(_plan(piece.a),_plan(piece.b),TUNNEL)
			_tunnels.append(strip)
			if minf(piece.a.y,piece.b.y)-_key.y<Metro.BED-1.: _low.append(strip)
	# Skins stay whole round every opening in the pavement.
	for r in metro.holes(_key):
		var q := r.grow(2.)
		_keep.append(_rect(q.position-_origin,q.end-_origin))
	for line in city.sewer.runs(_key):
		var own := PackedVector2Array()
		for p in line: own.append(p-_origin)
		_drains.append(own)


func _plan(p: Vector3) -> Vector2: return Vector2(p.x,p.z)-_origin


static func _rect(a: Vector2,b: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)])


static func _strip(a: Vector2,b: Vector2,half: float) -> PackedVector2Array:
	var d := (b-a).normalized()
	var n := d.orthogonal()*half
	return PackedVector2Array([a-d*.2+n,b+d*.2+n,b+d*.2-n,a-d*.2-n])


static func _area(shape: PackedVector2Array) -> float:
	var sum := 0.
	for i in shape.size(): sum += shape[i-1].cross(shape[i])
	return sum*.5


# Remove shapes without ever leaving a hole inside a polygon.
static func _minus(from: Array[PackedVector2Array],cutters: Array[PackedVector2Array],least := 6.) -> Array[PackedVector2Array]:
	var rest := from
	for q in cutters:
		var next: Array[PackedVector2Array] = []
		for p in rest:
			var pieces := Geometry2D.clip_polygons(p,q)
			if pieces.any(func(s): return Geometry2D.is_polygon_clockwise(s)!=Geometry2D.is_polygon_clockwise(p)):
				pieces = []
				var middle := Vector2.ZERO
				for c in q: middle += c/q.size()
				for side: float in [-1.,1.]:
					var half := _rect(Vector2(middle.x,-2000.),Vector2(middle.x+side*4000.,2000.))
					for s in Geometry2D.intersect_polygons(p,half): pieces.append_array(Geometry2D.clip_polygons(s,q))
			for s: PackedVector2Array in pieces: if absf(_area(s))>least: next.append(s)
		rest = next
	return rest


func _hollow(run: Run,span: Vector2) -> Array[PackedVector2Array]:
	var ring := PackedVector2Array()
	for i in _form.outline.size()-1: ring.append(_plan(_form.outline[i]))
	var found: Array[PackedVector2Array] = []
	for strip in Geometry2D.offset_polyline(run.part(span.x,span.y),run.reach,Geometry2D.JOIN_MITER,Geometry2D.END_BUTT):
		for p in Geometry2D.intersect_polygons(strip,ring): if absf(_area(p))>20.: found.append(p)
	found = _minus(found,_keep,20.)
	var used: Array[PackedVector2Array] = []
	for room in rooms: used.append_array(Geometry2D.offset_polygon(room,.6,Geometry2D.JOIN_MITER))
	found = _minus(found,used,20.)
	var good: Array[PackedVector2Array] = []
	for p in found:
		if Geometry2D.is_polygon_clockwise(p): p.reverse()
		if Geometry2D.triangulate_polygon(p).is_empty(): continue
		good.append(p)
	rooms.append_array(good)
	return good


func _point(p: Vector2,down: float) -> Vector3: return Vector3(p.x+_origin.x,_key.y-down,p.y+_origin.y)


func _triangle(a: Vector3,b: Vector3,c: Vector3,ink: Color) -> void:
	faces.append_array(PackedVector3Array([a,b,c]))
	for i in 3: inks.append(ink)


# Seen from the side `out` points to.
func _wall(a: Vector2,b: Vector2,high: float,low: float,out: Vector2,ink: Color) -> void:
	if a.distance_squared_to(b)<.0001: return
	if (b-a).cross(out)>0.:
		var c := a
		a = b
		b = c
	var p := _point(a,high)
	var q := _point(b,high)
	var r := _point(a,low)
	var s := _point(b,low)
	_triangle(p,s,q,ink)
	_triangle(p,r,s,ink)


func _cap(shape: PackedVector2Array,down: float,up: bool,ink: Color) -> void:
	var cap := Geometry2D.triangulate_polygon(shape)
	for i in range(0,cap.size(),3):
		var a := _point(shape[cap[i]],down)
		var b := _point(shape[cap[i+1]],down)
		var c := _point(shape[cap[i+2]],down)
		if ((c-a).cross(b-a).y>0.)==up: _triangle(a,b,c,ink)
		else: _triangle(a,c,b,ink)


# The outline is a wall no more where a room touches it. What is left of an
# edge keeps its full height, and the skins run through.
func _walls() -> void:
	var n := _form.outline.size()-1
	var cuts: Array[Array] = []
	cuts.resize(n)
	for i in n: cuts[i] = []
	var seams := {}
	for i in n: if _form.is_seam(i): seams[i] = true
	for room in rooms:
		var inner := Color(INNER)
		_cap(room,_top,false,Color(BACK))
		_cap(room,SOLE,true,inner.lightened(.06))
		for j in room.size():
			var a := room[j-1]
			var b := room[j]
			var hit := false
			for i in n:
				if seams.has(i): continue
				var p := _plan(_form.outline[i])
				var q := _plan(_form.outline[i+1])
				var size := p.distance_to(q)
				if size<.01: continue
				var d := (q-p)/size
				if absf(d.cross(a-p))>.03 or absf(d.cross(b-p))>.03: continue
				var from := maxf(0.,minf(d.dot(a-p),d.dot(b-p)))
				var to := minf(size,maxf(d.dot(a-p),d.dot(b-p)))
				if to-from<.02: continue
				cuts[i].append(Vector2(from,to))
				hit = true
			if hit: continue
			var side := (b-a).orthogonal().normalized()
			if not Geometry2D.is_point_in_polygon((a+b)*.5+side*.05,room): side = -side
			_wall(a,b,_top,SOLE,side,Color(BACK))
	var skin := Color(CONCRETE)
	for i in n:
		if cuts[i].is_empty(): continue
		for t in range(_form.walls[i],_form.walls[i+1],3): dropped[t] = true
		var p := _plan(_form.outline[i])
		var q := _plan(_form.outline[i+1])
		var size := p.distance_to(q)
		var d := (q-p)/size
		var out := Vector2(d.y,-d.x)
		var last := 0.
		var row: Array = cuts[i]
		row.sort_custom(func(a: Vector2,b: Vector2) -> bool: return a.x<b.x)
		for cut: Vector2 in row:
			if cut.x-last>.02: _wall(p+d*last,p+d*cut.x,_lip(i),DEPTH,out,skin)
			var from := maxf(cut.x,last)
			if cut.y>from:
				_wall(p+d*from,p+d*cut.y,_lip(i),_top,out,skin)
				_wall(p+d*from,p+d*cut.y,SOLE,DEPTH,out,skin)
			last = maxf(last,cut.y)
		if size-last>.02: _wall(p+d*last,q,_lip(i),DEPTH,out,skin)


# Where a park tore open the soil slid off the floor of its trough.
func _lip(edge: int) -> float: return float(Terrace.Parks.DEPTH) if _form.basin>=0 and _form.is_torn(edge) else 0.


# --- What stands in it --------------------------------------------------------

func _bar(a: Vector3,b: Vector3,across: float,high: float,ink := STEEL,finish := Finish.STEEL,solid := false,close := false) -> void:
	if a.distance_squared_to(b)<.01 or close and not _close: return
	var part := Piece.new()
	var d := (b-a).normalized()
	part.t = Transform3D(Basis.looking_at(d,Vector3.RIGHT if absf(d.y)>.999 else UP)*Basis.from_scale(Vector3(across,high,a.distance_to(b))),(a+b)*.5)
	part.ink = ink
	part.finish = finish
	part.solid = solid
	part.close = close
	parts.append(part)


func _pipe(a: Vector3,b: Vector3,size: float,ink: String,close := false) -> void:
	if a.distance_squared_to(b)<.01 or close and not _close: return
	var part := Piece.new()
	var d := (b-a).normalized()
	part.t = Transform3D(Basis.looking_at(d,Vector3.RIGHT if absf(d.y)>.999 else UP)*Basis.from_scale(Vector3(size,size,a.distance_to(b))),(a+b)*.5)
	part.ink = ink
	part.round_body = true
	part.close = close
	parts.append(part)


static func _within(p: Vector2,shapes: Array[PackedVector2Array]) -> bool:
	for s in shapes: if Geometry2D.is_point_in_polygon(p,s): return true
	return false


# Pieces of a line inside the rooms, less whatever crosses them.
func _chords(a: Vector2,b: Vector2,own: Array[PackedVector2Array],cutters: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var found: Array[PackedVector2Array] = []
	var line := PackedVector2Array([a,b])
	for room in own:
		var pieces := Geometry2D.intersect_polyline_with_polygon(line,room)
		for q in cutters:
			var next: Array[PackedVector2Array] = []
			for p in pieces: next.append_array(Geometry2D.clip_polyline_with_polygon(p,q))
			pieces = next
		for p in pieces:
			var from := p[0]
			var to := p[-1]
			if (to-from).dot(b-a)<0.:
				from = p[-1]
				to = p[0]
			if from.distance_to(to)>1.5: found.append(PackedVector2Array([from,to]))
	return found


func _fit_out(run: Run,own: Array[PackedVector2Array]) -> void:
	if own.is_empty(): return
	var rng := RandomNumberGenerator.new()
	rng.seed = run.salt
	var storeys := _storeys(_top)
	var size := run.line[0].distance_to(run.line[-1])
	# Everything follows the straight line from the first corner to the last.
	var flight := Vector2(-1.,-1.)
	if not run.torn and run.line.size()==2 and storeys.size()==3: flight = _find_flight(run,own)
	for n in storeys.size()-1: _floor(run,own,storeys[n].y,flight,n,rng)
	if flight.x>=0.: _flight(run,flight)
	var count := maxi(1,roundi(size/MODULE))
	var unit := size/count
	for m in range(0,count+1):
		var u := m*unit
		if run.torn: u += rng.randf_range(-3.,3.)
		var solid := posmod(hash(Vector2i(run.salt,m+91)),5)<2
		var cutters := _tunnels
		if flight.x>=0. and u>flight.x-3. and u<flight.y+3.:
			# Nothing stands in the way of the stairs.
			solid = false
			cutters = _tunnels.duplicate()
			cutters.append(PackedVector2Array([run.at(flight.x-4.,run.reach-7.6),run.at(flight.y+4.,run.reach-7.6),run.at(flight.y+4.,run.reach+2.),run.at(flight.x-4.,run.reach+2.)]))
		for chord in _chords(run.at(u,-90.),run.at(u,110.),own,cutters):
			_frame(run,chord,solid,storeys,rng)
	if run.torn:
		var v := -70.
		while v<30.:
			for chord in _chords(run.at(-20.,v),run.at(size+20.,v),own,_tunnels):
				if chord[0].distance_to(chord[1])>12.: _truss(chord[0],chord[1],1.3,rng)
			v += 21.
		_shreds(run,own,storeys,rng)
	else:
		for span in run.spans: _front(run,span,own,storeys)
	_run_mains(run,own,size,rng)
	for m in count:
		for n in storeys.size():
			var u := (m+.5)*unit
			if flight.x>=0. and u>flight.x-8. and u<flight.y+8.: continue
			_plant(run,own,u,storeys[n],rng)


func _floor(run: Run,own: Array[PackedVector2Array],y: float,flight: Vector2,n: int,rng: RandomNumberGenerator) -> void:
	var rest: Array[PackedVector2Array] = own.duplicate()
	rest = _minus(rest,_low)
	var cutters: Array[PackedVector2Array] = []
	if run.torn:
		# Every floor broke off at a different place.
		var worn := PackedVector2Array()
		for p in run.line: worn.append(p+run.inward()*rng.randf_range(-1.5,2.5))
		for s in Geometry2D.offset_polyline(worn,rng.randf_range(2.2,6.)+n*1.2,Geometry2D.JOIN_MITER,Geometry2D.END_BUTT): cutters.append(s)
	else: cutters.append(_strip(run.at(-9.,0.),run.at(run.line[0].distance_to(run.line[-1])+9.,0.),.7))
	if flight.x>=0.: cutters.append(PackedVector2Array([run.at(flight.x,run.reach-(7. if n==0 else 3.4)),run.at(flight.y,run.reach-(7. if n==0 else 3.4)),run.at(flight.y,run.reach+2.),run.at(flight.x,run.reach+2.)]))
	rest = _minus(rest,cutters)
	var ink := Color(INNER).lightened(.1)
	for p in rest:
		if Geometry2D.triangulate_polygon(p).is_empty(): continue
		decks.append([p,y])
		_cap(p,y,true,ink)
		_cap(p,y+THICK,false,Color(BACK))
		for i in p.size():
			var side := (p[i]-p[i-1]).orthogonal().normalized()
			if Geometry2D.is_point_in_polygon((p[i]+p[i-1])*.5+side*.05,p): side = -side
			_wall(p[i-1],p[i],y,y+THICK,side,ink)


func _on_floor(p: Vector2,y: float) -> bool:
	if y==SOLE: return _within(p,rooms)
	for d in decks: if d[1]==y and Geometry2D.is_point_in_polygon(p,d[0]): return true
	return false


# A girder across the room, or the wall of a compartment with its doors.
func _frame(run: Run,chord: PackedVector2Array,solid: bool,storeys: Array[Vector2],rng: RandomNumberGenerator) -> void:
	var p := chord[0]
	var q := chord[1]
	var d := (q-p).normalized()
	var size := p.distance_to(q)
	if size<4.: return
	if run.torn: p += d*rng.randf_range(.8,minf(4.5,size*.3))
	else: p += d*.9
	size = p.distance_to(q)
	if not solid:
		_truss(p,q,1.5,rng)
		return
	for s in storeys:
		var from := p
		if run.torn and s.y!=SOLE: from = p+d*rng.randf_range(0.,minf(5.,size*.3))
		var left := from.distance_to(q)
		var door := left*.5
		if left<7.:
			_bar(_point(from,(s.x+s.y)*.5),_point(q,(s.x+s.y)*.5),.9,s.y-s.x,CONCRETE,Finish.STONE,true)
			continue
		var a := from+d*(door-1.4)
		var b := from+d*(door+1.4)
		for piece: Array in [[from,a,s.x,s.y],[b,q,s.x,s.y],[a,b,s.x,s.y-3.2]]:
			var h: float = (piece[2]+piece[3])*.5
			_bar(_point(piece[0],h),_point(piece[1],h),.9,piece[3]-piece[2],CONCRETE,Finish.STONE,true)
		for e: Vector2 in [a,b]: _bar(_point(e,s.y),_point(e,s.y-3.2),.28,1.1,RAIL,Finish.PAINT,false,true)
	# A stiffener frames the free end.
	_bar(_point(p,_top),_point(p,SOLE),1.5,1.5,CONCRETE,Finish.STONE,true)


func _truss(p: Vector2,q: Vector2,thick: float,rng: RandomNumberGenerator) -> void:
	var high := _top+.7
	var low := SOLE-.7
	var size := p.distance_to(q)
	_bar(_point(p,high),_point(q,high),thick,1.4)
	_bar(_point(p,low),_point(q,low),thick,1.4)
	for y: float in FLOORS: if y>_top+4.: _bar(_point(p,y+THICK+.4),_point(q,y+THICK+.4),.7,.8,DARK)
	for e: Vector2 in [p,q]: _bar(_point(e,_top),_point(e,SOLE),thick,thick,STEEL,Finish.STEEL,true)
	var n := maxi(1,roundi(size/11.))
	var up := rng.randf()<.5
	for i in n:
		var a := p.lerp(q,float(i)/n)
		var b := p.lerp(q,float(i+1)/n)
		_bar(_point(a,high if up else low),_point(b,low if up else high),thick*.72,thick*.72)
		if i: _bar(_point(a,high),_point(a,low),thick*.6,thick*.6)
		up = not up


# Finished walls: each room is glazed over with louvres, closed with a panel,
# or left open behind a rail.
func _front(run: Run,span: Vector2,own: Array[PackedVector2Array],storeys: Array[Vector2]) -> void:
	var size := run.line[0].distance_to(run.line[-1])
	var count := maxi(1,roundi(size/MODULE))
	var unit := size/count
	for m in range(maxi(0,floori(span.x/unit+.2)),mini(count,ceili(span.y/unit-.2))):
		var from := maxf(span.x,m*unit)
		var to := minf(span.y,(m+1)*unit)
		if not _within(run.at((from+to)*.5,1.),own): continue
		var a := run.at(from+.8,.55)
		var b := run.at(to-.8,.55)
		for n in storeys.size():
			var s := storeys[n]
			if s.y!=SOLE: _bar(_point(run.at(from,.8),s.y+THICK*.5),_point(run.at(to,.8),s.y+THICK*.5),1.1,1.5,CONCRETE,Finish.STONE)
			# A tunnel comes out here.
			if _tunnels.any(func(q): return (s.x<13. or q in _low and s.x<19.) and not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a,b]),q).is_empty()): continue
			var roll := posmod(hash(Vector3i(run.salt,m,n)),100)
			if not run.open and roll<22:
				_bar(_point(a,(s.x+s.y)*.5),_point(b,(s.x+s.y)*.5),.5,s.y-s.x,CONCRETE,Finish.STONE,true)
				# Its hatch.
				var c := a.lerp(b,.3)
				var e := a.lerp(b,.52)
				var o := -run.inward()*.3
				_bar(_point(c+o,s.y-2.6),_point(e+o,s.y-2.6),.14,2.6,DARK,Finish.STEEL,false,true)
			elif not run.open and roll<50:
				var y := s.x+.8
				while y<s.y-1.2:
					_bar(_point(a,y),_point(b,y),.8,.16,PALE,Finish.STEEL)
					y += 1.05
				for t: float in [.33,.67]: _bar(_point(a.lerp(b,t),s.x),_point(a.lerp(b,t),s.y),.3,.5,DARK,Finish.STEEL)
				_bar(_point(a,s.y-1.),_point(b,s.y-1.),.1,2.,DARK,Finish.STEEL,true)
			elif not (run.open and s.y==FLOORS[1] and _landing(run,from,to)): _rail(run.at(from+.8,1.3),run.at(to-.8,1.3),s.y)


func _rail(a: Vector2,b: Vector2,y: float) -> void:
	for h: float in [.55,1.1]: _bar(_point(a,y-h),_point(b,y-h),.1,.12,RAIL,Finish.PAINT,false,true)
	var n := maxi(1,roundi(a.distance_to(b)/4.))
	for i in n+1: _bar(_point(a.lerp(b,float(i)/n),y),_point(a.lerp(b,float(i)/n),y-1.1),.12,.12,RAIL,Finish.PAINT,false,true)
	_bar(_point(a,y-.55),_point(b,y-.55),.06,1.1,DARK,Finish.STEEL,true,true)


# The stair of an open block ends on a walk that leads into the second floor.
func _landing(run: Run,from: float,to: float) -> bool:
	for hole in _form.openings:
		if hole.landing==Vector3.ZERO: continue
		var p := _plan(hole.landing)-run.line[0]
		var u := p.dot(run.along())
		if u<from or u>=to or absf(p.dot(run.inward()))>9.: continue
		u = clampf(u,from+2.8,to-2.8)
		entries.append(_point(run.at(u,3.),FLOORS[1]))
		var y := _key.y-hole.landing.y # A short stair ends a little higher.
		_bar(_point(run.at(u,p.dot(run.inward())+1.25),y+.17),_point(run.at(u,1.2),FLOORS[1]+.2),2.8,.4,DARK,Finish.STEEL,true)
		_rail(run.at(from+.8,1.3),run.at(u-1.5,1.3),FLOORS[1])
		_rail(run.at(u+1.5,1.3),run.at(to-.8,1.3),FLOORS[1])
		return true
	return false


# Two flights beside each other along the back wall, between two frames.
func _find_flight(run: Run,own: Array[PackedVector2Array]) -> Vector2:
	for span in run.spans:
		var u := span.x+7.
		while u+27.<span.y:
			var free := true
			for a in 8: for v: float in [run.reach-8.,run.reach-4.,run.reach-.4]:
				var p := run.at(u-4.+a*4.,v)
				if not _within(p,own) or _within(p,_low) or _within(p,_tunnels): free = false
			for line in _drains:
				if not Geometry2D.intersect_polyline_with_polygon(line,_strip(run.at(u-3.,run.reach-3.5),run.at(u+23.,run.reach-3.5),7.)).is_empty(): free = false
			if free: return Vector2(u,u+19.5)
			u += 4.
	return Vector2(-1.,-1.)


func _flight(run: Run,span: Vector2) -> void:
	var r := run.reach
	for leg: Array in [[span.x,span.y,SOLE,FLOORS[1],r-1.7],[span.y,span.x,FLOORS[1],FLOORS[0],r-5.2]]:
		var a := _point(run.at(leg[0],leg[4]),leg[2])
		var ahead := signf(leg[1]-leg[0])
		var b := _point(run.at(leg[1]-ahead*.9,leg[4]),leg[3])
		stairs.append([a,b])
		# A plate laps over the lip of the floor.
		_bar(b-UP*.1,_point(run.at(leg[1]+ahead*.3,leg[4]),leg[3]+.1),2.6,.24,DARK,Finish.STEEL,true)
		_bar(a-UP*.14,b-UP*.14+(b-a).normalized()*.12,2.6,.3,DARK,Finish.STEEL,true)
		var n := roundi(a.distance_to(b)/.7)
		var side := Vector3(run.inward().x,0.,run.inward().y)
		for i in n:
			var p := a.lerp(b,(i+.5)/n)
			_bar(p-side*1.2+UP*.05,p+side*1.2+UP*.05,.34,.08,STEEL,Finish.STEEL,false,true)
		for e: float in [-1.35,1.35]:
			for h: float in [.55,1.1]: _bar(a+side*e+UP*h,b+side*e+UP*h,.1,.12,RAIL,Finish.PAINT,false,true)
	# Rails round both wells, open where a flight arrives or leaves.
	_rail(run.at(span.x-.2,r-7.2),run.at(span.y+.2,r-7.2),FLOORS[0])
	_rail(run.at(span.y+.2,r-7.),run.at(span.y+.2,r),FLOORS[0])
	_rail(run.at(span.x-.2,r-3.4),run.at(span.x-.2,r),FLOORS[0])
	_rail(run.at(span.x-.2,r-3.5),run.at(span.y,r-3.5),FLOORS[1])
	_rail(run.at(span.x-.2,r-3.4),run.at(span.x-.2,r),FLOORS[1])


func _run_mains(run: Run,own: Array[PackedVector2Array],size: float,rng: RandomNumberGenerator) -> void:
	var rows: Array = MAINS.duplicate()
	if run.torn: # The bites reach far behind the line.
		for m: Array in MAINS:
			var row := m.duplicate()
			row[0] += 25.
			rows.append(row)
	for m: Array in rows:
		var y: float = m[1]
		if y-m[2]*.5<_top+.2 or posmod(hash(Vector2i(run.salt,roundi(m[0]*10.+y))),10)<2: continue
		var cutters := _tunnels if y<14. else _low
		if y<20. and y>14.: cutters = _low
		elif y>20.: cutters = []
		for c in _chords(run.at(-30.,m[0]),run.at(size+30.,m[0]),own,cutters):
			var a := _point(c[0],y)
			var b := _point(c[1],y)
			var d := (b-a).normalized()
			if run.torn:
				# Broken ends hang down a little.
				for end: Array in [[a,-d],[b,d]]:
					var room := not _within(_plan(end[0]+end[1]*2.),_tunnels)
					if rng.randf()<.45 and room: _pipe(end[0]-end[1]*.4,end[0]+end[1]*rng.randf_range(1.,3.)-UP*rng.randf_range(.6,2.4),m[2]*.96,m[3])
			_pipe(a,b,m[2],m[3],not m[4])
			var n := maxi(1,roundi(a.distance_to(b)/MODULE))
			for i in n:
				var p := a.lerp(b,(i+.5)/n)
				_pipe(p-d*.3,p+d*.3,m[2]+.5,DARK,true)
				if y>_top+1.: _bar(p+UP*m[2]*.5,Vector3(p.x,_key.y-_ceiling(y),p.z),.16,.16,DARK,Finish.STEEL,false,true)
	for tray: Array in TRAYS:
		if tray[1]<_top+1.: continue
		var cutters := _tunnels if tray[1]<14. else _low
		if tray[1]>20.: cutters = []
		for c in _chords(run.at(-30.,tray[0]),run.at(size+30.,tray[0]),own,cutters):
			_bar(_point(c[0],tray[1]),_point(c[1],tray[1]),1.5,.14,DARK)
			for o: float in [-.42,-.05,.36]: _bar(_point(c[0]+run.inward()*o,tray[1]-.2),_point(c[1]+run.inward()*o,tray[1]-.2),.24,.24,"24292a",Finish.STEEL,false,true)


func _ceiling(y: float) -> float:
	for s in _storeys(_top): if y>s.x and y<s.y: return s.x
	return y


# Drains lie where the plan of the sewers has them.
func _drain() -> void:
	for line in _drains:
		for i in range(1,line.size()):
			for c in _chords(line[i-1],line[i],rooms,[]):
				var a := _point(c[0],Sewer.MAIN)
				var b := _point(c[1],Sewer.MAIN)
				var d := (b-a).normalized()
				_pipe(a-d*.6,b+d*.6,Sewer.PIPE,"6d6a5d")
				for t in maxi(1,roundi(a.distance_to(b)/12.)):
					var p := a+d*(4.+t*12.)
					if (p-a).length()<a.distance_to(b): _pipe(p-d*.35,p+d*.35,Sewer.PIPE+.7,RUST)


func _plant(run: Run,own: Array[PackedVector2Array],u: float,s: Vector2,rng: RandomNumberGenerator) -> void:
	var kind := rng.randi_range(0,8)
	var v := rng.randf_range(11.8,12.3) # Behind the doors of the compartments.
	if run.torn: v = rng.randf_range(9.,40.)
	var d := run.along()
	var into := run.inward()
	var c := run.at(u,v)
	for o: Vector2 in [Vector2(-4.6,-2.2),Vector2(4.6,-2.2),Vector2(-4.6,2.2),Vector2(4.6,2.2)]:
		var p := c+d*o.x+into*o.y
		if not _within(p,own) or not _on_floor(p,s.y) or _within(p,_low if s.y>15. else _tunnels): return
		for line in _drains:
			if s.y==FLOORS[1]:
				for i in range(1,line.size()):
					if Geometry2D.get_closest_point_to_segment(p,line[i-1],line[i]).distance_to(p)<Sewer.PIPE: return
	if s.y==FLOORS[0] and _within(c,_tunnels): return
	var g := func(x: float,y: float,h: float) -> Vector3: return _point(c+d*x+into*y,s.y-h)
	if not run.torn or rng.randf()<.4:
		var lamp := g.call(0.,-3.,s.y-s.x-.5) as Vector3
		_bar(lamp-Vector3(d.x,0.,d.y)*.9,lamp+Vector3(d.x,0.,d.y)*.9,.3,.16,"ffd9a0" if _lit else PALE,Finish.PAINT,false,true)
		if _lit and _close: parts[-1].glow = true
	match kind:
		0: # Tank on saddles.
			_pipe(g.call(-3.6,0.,2.5),g.call(3.6,0.,2.5),3.4,PALE)
			for x: float in [-2.3,2.3]: _bar(g.call(x,-1.4,.6),g.call(x,1.4,.6),.6,1.2,CONCRETE,Finish.STONE,true)
			_pipe(g.call(1.,0.,4.),g.call(1.,0.,s.y-s.x),.6,WATER)
		1: # Switchgear.
			for i in 6: _bar(g.call(-4.+i*1.42,.6,1.2),g.call(-2.68+i*1.42,.6,1.2),.9,2.4,"5e7169" if i%3 else "6b6257",Finish.PAINT,true,i%2==1)
			_bar(g.call(-4.,.6,2.55),g.call(4.4,.6,2.55),.5,.2,DARK)
		2,3: # Pumps on a plinth, with risers.
			_bar(g.call(-4.,0.,.3),g.call(4.,0.,.3),3.4,.6,CONCRETE,Finish.STONE,true)
			for x: float in [-2.6,0.,2.6]:
				_pipe(g.call(x,0.,.6),g.call(x,0.,2.7),1.7,WATER if kind==2 else RUST)
				_pipe(g.call(x,0.,2.6),g.call(x,0.,s.y-s.x),.5,DARK,true)
		4: # Fan housing and its duct.
			_bar(g.call(-2.6,0.,1.7),g.call(2.6,0.,1.7),3.4,3.4,"6f7a76",Finish.PAINT,true)
			_bar(g.call(0.,0.,3.4),g.call(0.,0.,s.y-s.x),1.8,1.8,PALE)
		5: # Upright vessels.
			for x: float in [-2.2,1.6]:
				_pipe(g.call(x,0.,.3),g.call(x,0.,6.2),2.7,PALE if x<0. else "7d6a52")
				_bar(g.call(x,0.,0.),g.call(x,0.,3.),2.2,2.2,DARK,Finish.STEEL,true)
		6: # Stores.
			for i in 4:
				var x := -3.+i*1.9
				_bar(g.call(x-.75,(i%2)*.6,.7),g.call(x+.75,(i%2)*.6,.7),1.4,1.4,["8a7a55","6b6257","5e7169"][i%3],Finish.PAINT,true,true)
			_bar(g.call(-2.,.2,2.),g.call(-.6,.2,2.),1.3,1.2,"8a7a55",Finish.PAINT,false,true)


# Reinforcement and torn plates along the lips of a fracture.
func _shreds(run: Run,own: Array[PackedVector2Array],storeys: Array[Vector2],rng: RandomNumberGenerator) -> void:
	var into := run.inward()
	for i in range(1,run.line.size()):
		var a := run.line[i-1]
		var b := run.line[i]
		if a.distance_to(b)<3. or not _within((a+b)*.5+into*1.,own): continue
		var d := (b-a).normalized()
		var out := Vector2(d.y,-d.x)
		var n := floori(a.distance_to(b)/1.7)
		for j in n:
			if rng.randf()<.42: continue
			var p := a+d*(j+.5)*1.7
			for y: float in [1.2,_top-.9,SOLE+1.]:
				if rng.randf()<.5 or y<2. and _form.basin>=0: continue
				var root := _point(p-out*1.2,y)
				var tip := _point(p+out*rng.randf_range(1.2,3.8),y+rng.randf_range(-.3,1.2))
				_bar(root,tip,.2,.2,"643f2b",Finish.STEEL,false,true)
				if y>30. or rng.randf()<.5: continue
				_bar(tip,tip-UP*rng.randf_range(1.,4.)+Vector3(d.x,0.,d.y)*rng.randf_range(-.8,.8),.2,.2,"643f2b",Finish.STEEL,false,true)
	# Floor plates that swung down and still hang on their bars.
	for deck in decks:
		var shape: PackedVector2Array = deck[0]
		if not _within((shape[0]+shape[1]+shape[2])/3.,own): continue
		for i in shape.size():
			var a := shape[i-1]
			var b := shape[i]
			var size := a.distance_to(b)
			if size<5. or rng.randf()<.35: continue
			var d := (b-a)/size
			var out := d.orthogonal()
			if Geometry2D.is_point_in_polygon((a+b)*.5+out*.05,shape): out = -out
			if out.dot(into)>-.3: continue
			var wide := minf(size*.7,rng.randf_range(4.,8.))
			var long := rng.randf_range(2.5,5.)
			var lean := rng.randf_range(.5,1.35)
			var root := (a+b)*.5
			var tip := _point(root+out*long*cos(lean),deck[1]+THICK*.5+long*sin(lean))
			_bar(_point(root,deck[1]+THICK*.5),tip,wide,THICK*.8,CONCRETE,Finish.STONE)
