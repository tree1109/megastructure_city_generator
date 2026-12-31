extends RefCounted
## Construction drawings of a single megastructure. The sequence is fixed:
## master outline, inherited storeys, planned openings. Load bays, posts,
## buildings and age do not exist yet. The 256 m lattice only cuts the finished
## drawing into pieces for columns and streaming.
##
## An engineering axis is a small integer vector (a,b) on the bay lattice, its
## cross axis is (-b,a). Every surveyed vertex p*axis+q*cross is a bay corner,
## so each turn of the outline can stand on a column, and an edge runs dead
## straight through any number of bays with exact rational crossings.
const BAY := 256
const BLOCK := 8
const CLEARANCE := 132 # Lowest underside above sampled ground, with slack for relief between samples.
const DEEP := -60. # Foundations reach shallow water only.
const LAYER_OFFSETS := [0,32,-16,16]
enum { SMALL, MEDIUM, LARGE, GIANT }
const NAMES := ["小型","中型","大型","超大型"]
const AXES := [Vector2i(1,0),Vector2i(3,1),Vector2i(2,1),Vector2i(1,1),Vector2i(2,-1),Vector2i(3,-1)]
# Clockwise seen from above (X right, Z down): north-west corner first.
const FULL := [Vector2(0,0),Vector2(BAY,0),Vector2(BAY,BAY),Vector2(0,BAY)]
# Storeys including the principal plate.
const STOREYS := [Vector2i(1,3),Vector2i(2,5),Vector2i(3,8),Vector2i(5,10)]


# One floor of one structure. Loops hold bay corners relative to the anchor.
# Solid ground lies to the right of every directed edge, holes run backwards.
class Storey:
	var y: int
	var rect: Rect2i # Main body in modules, before corner cuts and wings.
	var loops: Array[PackedVector2Array] = []
	var bounds := Rect2i()
	var modules := PackedVector2Array() # Outer loop on the engineering axes.

	# Shared elevations let independent projects meet on the same level.
	static func datum(band: int) -> int:
		return band*192+LAYER_OFFSETS[posmod(band,4)]

	# Edges passing through the interior of bays in the half-open block.
	func edges_in(low: Vector2i,high: Vector2i) -> PackedVector4Array:
		var found := PackedVector4Array()
		for loop in loops:
			var a := loop[-1]
			for b in loop:
				if maxf(a.x,b.x)>low.x and minf(a.x,b.x)<high.x and maxf(a.y,b.y)>low.y and minf(a.y,b.y)<high.y:
					found.append(Vector4(a.x,a.y,b.x,b.y))
				a = b
		return found

	func contains(p: Vector2) -> bool:
		if not Geometry2D.is_point_in_polygon(p,loops[0]): return false
		for i in range(1,loops.size()):
			if Geometry2D.is_point_in_polygon(p,loops[i]): return false
		return true


class Opening:
	var rect: Rect2i
	var cut := false
	var shaft := false # Runs through every storey.


class Wing:
	var side: int
	var start: int
	var end: int
	var depth: int # Negative values are loading docks cut into the body.
	var first: int # Storey range relative to the principal plate.
	var last: int
	var splay := false


# Coverage of one 8 x 8 bay block. Most blocks are entirely inside or outside.
class Patch:
	var storey: Storey
	var edges: PackedVector4Array
	var solid := false


class Structure:
	var id: int
	var scale: int
	var anchor: Vector2i # World bay corner of module (0,0).
	var axis: Vector2i
	var cross: Vector2i
	var size: Vector2i # Modules along and across.
	var reach: Rect2i # Conservative bay bounds relative to the anchor.
	var cuts: Array[Vector2i] = [] # Along side j, along side j-1.
	var notched := PackedByteArray()
	var wings: Array[Wing] = []
	var openings: Array[Opening] = []
	var storeys: Array[Storey] = [] # Ascending elevation.
	var principal := -1
	var airport: RefCounted # Site of its runway, see AirportPlan.
	var airport_known := false
	var receiving: RefCounted # Where its trunk line ends, see ReceivingPlan.
	var receiving_known := false
	var _ready := false

	func _init(value: int,kind: int,center: Vector2i,direction: Vector2i,diameter: float,aspect: float) -> void:
		id = value
		scale = kind
		axis = direction
		cross = Vector2i(-axis.y,axis.x)
		var module := Vector2(axis).length()
		size = Vector2i(maxi(2,roundi(diameter/module)),maxi(2,roundi(diameter*aspect/module)))
		var middle := Vector2(axis*size.x+cross*size.y)*.5
		anchor = center-Vector2i(middle.round())
		_details()
		reach = Rect2i()
		var grow := Vector2i.ONE*_wing_depth()
		for p: Vector2i in [-grow,Vector2i(size.x+grow.x,-grow.y),size+grow,Vector2i(-grow.x,size.y+grow.y)]:
			reach = reach.expand(bay(p))


	func bay(p: Vector2i) -> Vector2i:
		return axis*p.x+cross*p.y


	func module_length() -> float:
		return Vector2(axis).length()


	func _roll(channel: int) -> float:
		return (hash(Vector2i(id,channel)) & 65535)/65536.


	func _wing_depth() -> int:
		return maxi(1,mini(size.x,size.y)/7) if mini(size.x,size.y)>=5 else 0


	# Decisions about the whole project. None of them reads terrain or a window.
	func _details() -> void:
		var shorter := mini(size.x,size.y)
		var limit := maxi(1,floori(shorter*.27))
		for j in 4:
			var c := Vector2i.ZERO
			if shorter>=3 and (_roll(10+j)<.68 or j==id%4):
				var n := maxi(1,roundi(limit*lerpf(.35,1.,_roll(20+j))))
				c = Vector2i(n,n)
				# Half of the larger chamfers follow a two-to-one line.
				if n>=2 and _roll(30+j)<.5:
					n = n/2
					c = Vector2i(2*n,n) if _roll(35+j)<.5 else Vector2i(n,2*n)
			cuts.append(c)
			notched.append(int(c!=Vector2i.ZERO and _roll(40+j)<.22))
		var depth := _wing_depth()
		if depth>0:
			for j in 4:
				var roll := _roll(50+j)
				if roll>.72: continue
				var span := size[j&1]
				var w := Wing.new()
				w.side = j
				var width := maxi(2,roundi(span*lerpf(.2,.42,_roll(60+j))))
				w.start = roundi(lerpf(span*.28,span*.72-width,_roll(70+j)))
				w.end = w.start+width
				w.depth = maxi(1,roundi(depth*lerpf(.5,1.,_roll(80+j))))
				if roll>.55: w.depth = -w.depth
				w.first = -9 if w.depth<0 else (floori(_roll(90+j)*3.)-1)
				w.last = 9 if w.depth<0 else w.first+1+floori(_roll(100+j)*3.)
				w.splay = _roll(110+j)<.5 and width>absi(w.depth)+1
				wings.append(w)
		_plan_openings()


	# Lightwells, freight shafts and plant bays have their own survey lattice.
	# On a giant plate it is spaced so whole 4 km districts stay uncut.
	func _plan_openings() -> void:
		var unit := module_length()
		var smallest := 1 if unit>1.9 else 2
		if scale==SMALL or mini(size.x,size.y)<smallest+4: return
		var pitch: int = maxi(smallest+4,roundi([0.,12.,18.,23.][scale]/unit))
		var count := Vector2i(maxi(1,size.x/pitch),maxi(1,size.y/pitch))
		for j in count.y:
			for i in count.x:
				var salt := 200+j*64+i
				if _roll(salt)>.72: continue
				var o := Opening.new()
				var most := maxi(smallest,roundi([0.,2.,4.,5.][scale]/unit))
				o.rect.size = Vector2i(smallest+floori(_roll(salt+4096)*(most-smallest+1)),smallest+floori(_roll(salt+8192)*(most-smallest+1)))
				var middle := (Vector2(i+.5,j+.5)+Vector2(_roll(salt+12288)-.5,_roll(salt+16384)-.5)*.2)*Vector2(size)/Vector2(count)
				o.rect.position = Vector2i((middle-Vector2(o.rect.size)*.5).round())
				o.cut = mini(o.rect.size.x,o.rect.size.y)>=2 and _roll(salt+20480)<.6
				o.shaft = _roll(salt+24576)<.62
				openings.append(o)


	# Survey the ground once, choose the principal plate above all of it, then
	# derive every other storey from that drawing.
	func engineer(world) -> void:
		if _ready: return
		_ready = true
		var step := maxi(1,roundi(8./module_length()))
		var grow := _wing_depth()
		var ps := _stations(-grow,size.x+grow,step)
		var qs := _stations(-grow,size.y+grow,step)
		var ground := {}
		for q in qs:
			for p in ps:
				var at := anchor+bay(Vector2i(p,q))
				var h := INF
				if absi(at.y)*BAY<=world.HALF and absi(at.x)*BAY<=world.X_LIMIT:
					h = world.height_at(at.x*BAY,at.y*BAY)
					if h<DEEP: h = INF
				ground[Vector2i(p,q)] = h
		var body := _trim(Rect2i(Vector2i.ZERO,size),ground,1e6)
		if not body.has_area(): return
		var high := -INF
		var low := INF
		for p: Vector2i in ground:
			if ground[p]==INF or not _on_rim(body.grow(grow),p): continue
			high = maxf(high,ground[p])
			low = minf(low,ground[p])
		high = maxf(high,0.)
		var band := ceili((high+CLEARANCE+16.)/192.)
		var spread: Vector2i = STOREYS[scale]
		var total := spread.x+floori(_roll(5)**2*(spread.y-spread.x+1))
		# Lower ground around a hill receives partial storeys below the
		# principal plate, each clipped by one straight retaining line.
		var below: Array[Storey] = []
		for n in range(1,total/2+1):
			var y := Storey.datum(band-n)
			if y<low+CLEARANCE: break
			var part := _trim(body,ground,y-CLEARANCE)
			if part.get_area()<body.get_area()*.22 or mini(part.size.x,part.size.y)<2: break
			var s := _storey(part,y,-n)
			if s: below.append(s)
		below.reverse()
		storeys.assign(below)
		principal = storeys.size()
		var rect := body
		var level := 0
		var skipped := false
		while storeys.size()<total:
			var y := Storey.datum(band+level)
			var gap := level>1 and not skipped and _roll(300+level)<.24
			skipped = gap
			if level>0 and not gap: rect = _setback(rect,level)
			if not gap:
				var s := _storey(rect,y,level)
				if s: storeys.append(s)
				else: break
			level += 1


	func _stations(first: int,last: int,step: int) -> PackedInt32Array:
		var result := PackedInt32Array(range(first,last,step))
		result.append(last)
		return result


	func _on_rim(r: Rect2i,p: Vector2i) -> bool:
		return p.x>=r.position.x and p.y>=r.position.y and p.x<=r.end.x and p.y<=r.end.y


	# Pull whole sides back until no surveyed point rises above the limit.
	# The result remains a rectangle on the engineering axes, never a
	# staircase of rejected bays.
	func _trim(body: Rect2i,ground: Dictionary,limit: float) -> Rect2i:
		var r := body
		var grow := _wing_depth()
		while r.size.x>=2 and r.size.y>=2:
			var worst := Vector2i.ZERO
			var excess := 0.
			for p: Vector2i in ground:
				if not _on_rim(r.grow(grow),p): continue
				var over: float = ground[p]-limit
				if over>excess:
					excess = over
					worst = p
			if excess<=0.: return r
			var best := Rect2i()
			var clear := grow+1
			for next: Rect2i in [
					Rect2i(worst.x+clear,r.position.y,r.end.x-worst.x-clear,r.size.y),
					Rect2i(r.position.x,r.position.y,worst.x-clear-r.position.x,r.size.y),
					Rect2i(r.position.x,worst.y+clear,r.size.x,r.end.y-worst.y-clear),
					Rect2i(r.position.x,r.position.y,r.size.x,worst.y-clear-r.position.y)]:
				if next.size.x>0 and next.size.y>0 and next.get_area()>best.get_area(): best = next
			r = best
		return Rect2i()


	# A storey keeps most lines of the one beneath. One or two sides step back.
	func _setback(r: Rect2i,level: int) -> Rect2i:
		if _roll(320+level)<.2: return r
		for n in 2:
			if n==1 and _roll(340+level)<.45: break
			var side := (id+level*3+n*2+int(_roll(360+level*2+n)*2.))%4
			var span := r.size[1-(side&1)]
			var d := maxi(1,roundi(span*lerpf(.09,.26,_roll(400+level*2+n))))
			if span-d<maxi(2,roundi(size[1-(side&1)]*.3)): continue
			match side:
				0: r = Rect2i(r.position.x,r.position.y+d,r.size.x,r.size.y-d)
				1: r = Rect2i(r.position,r.size-Vector2i(d,0))
				2: r = Rect2i(r.position,r.size-Vector2i(0,d))
				3: r = Rect2i(r.position.x+d,r.position.y,r.size.x-d,r.size.y)
		return r


	func _storey(r: Rect2i,y: int,level: int) -> Storey:
		if mini(r.size.x,r.size.y)<2: return null
		var s := Storey.new()
		s.y = y
		s.rect = r
		s.modules = _outline(r,level)
		s.loops.append(_surveyed(s.modules))
		var low := s.loops[0][0]
		var high := low
		for p in s.loops[0]:
			low = low.min(p)
			high = high.max(p)
		s.bounds = Rect2i(Vector2i(low),Vector2i(high-low))
		for o in openings:
			if not o.shaft and level<1: continue
			if not _surrounded(o.rect.grow(1),s.modules): continue
			var a := o.rect.position
			var b := o.rect.end
			var hole := PackedVector2Array([a,Vector2(a.x,b.y),b,Vector2(b.x,a.y)])
			if o.cut:
				hole = PackedVector2Array([a,Vector2(a.x,b.y),Vector2(b.x-1,b.y),Vector2(b.x,b.y-1),Vector2(b.x,a.y)])
			s.loops.append(_surveyed(hole))
		return s


	func _surveyed(points: PackedVector2Array) -> PackedVector2Array:
		var result := PackedVector2Array()
		for p in points: result.append(Vector2(bay(Vector2i(p))))
		return result


	func _surrounded(r: Rect2i,outer: PackedVector2Array) -> bool:
		var inner := Rect2(r).grow(-.01)
		for p: Vector2 in [inner.position,inner.end,Vector2(inner.position.x,inner.end.y),Vector2(inner.end.x,inner.position.y)]:
			if not Geometry2D.is_point_in_polygon(p,outer): return false
		for p in outer:
			if inner.has_point(p): return false
		return true


	# Walk the four sides clockwise, inserting corner cuts and wings. All
	# storeys share corner styles and wing stations, giving stacked joints.
	func _outline(r: Rect2i,level: int) -> PackedVector2Array:
		var corners := [r.position,Vector2i(r.end.x,r.position.y),r.end,Vector2i(r.position.x,r.end.y)]
		var along := [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
		var c := cuts.duplicate()
		for j in 4:
			# Small or heavily trimmed storeys keep a proportional cut.
			while c[j]!=Vector2i.ZERO and maxi(c[j].x,c[j].y)*3>mini(r.size.x,r.size.y): c[j] = c[j]/mini(c[j].x,c[j].y)*(mini(c[j].x,c[j].y)/2)
		var points := PackedVector2Array()
		for j in 4:
			var d: Vector2i = along[j]
			var inward: Vector2i = along[(j+1)%4]
			var start: Vector2i = corners[j]
			var span := r.size[j&1]
			if c[j]!=Vector2i.ZERO:
				points.append(start+inward*c[j].y)
				if notched[j]: points.append(start+inward*c[j].y+d*c[j].x)
			points.append(start+d*c[j].x)
			for w in wings:
				if w.side!=j or level<w.first or level>w.last: continue
				# Stations are fixed on the project axes, not on this side.
				var s0: int = [w.start-start.x,w.start-start.y,start.x-w.end,start.y-w.end][j]
				var s1 := s0+w.end-w.start
				if s0<=c[j].x or s1>=span-c[(j+1)%4].y: continue
				if w.depth<0 and -w.depth*3>r.size[1-(j&1)]: continue
				var lift := -inward*w.depth
				points.append(start+d*s0)
				points.append(start+d*(s0+(absi(w.depth) if w.splay else 0))+lift)
				points.append(start+d*s1+lift)
				points.append(start+d*s1)
		var clean := PackedVector2Array()
		for p in points:
			if clean.is_empty() or clean[-1]!=p: clean.append(p)
		if clean[0]==clean[-1]: clean.remove_at(clean.size()-1)
		return clean


	func patches(low: Vector2i) -> Array[Patch]:
		var result: Array[Patch] = []
		var high := low+Vector2i.ONE*BLOCK
		for s in storeys:
			if not s.bounds.intersects(Rect2i(low,high-low)): continue
			var patch := Patch.new()
			patch.storey = s
			patch.edges = s.edges_in(low,high)
			if patch.edges.is_empty():
				patch.solid = s.contains(Vector2(low)+Vector2.ONE*(BLOCK*.5-.37))
			result.append(patch)
		return result


	func in_shaft(p: Vector2) -> bool:
		if principal<0 or storeys.is_empty(): return false
		var at := Vector2(p.dot(Vector2(axis)),p.dot(Vector2(cross)))/axis.length_squared()
		for o in openings:
			if o.shaft and Rect2(o.rect).has_point(at) and _surrounded(o.rect.grow(1),storeys[principal].modules): return true
		return false


# Plate polygon inside one bay, in metres from its low corner. Empty means
# open air. A chord is the actual macro edge and never a separate module.
static func piece(patch: Patch,at: Vector2i) -> PackedVector2Array:
	if patch.edges.is_empty(): return PackedVector2Array(FULL) if patch.solid else PackedVector2Array()
	var shape := PackedVector2Array(FULL)
	var crossed := false
	for e in patch.edges:
		var a := Vector2i(int(e.x),int(e.y))-at
		var d := Vector2i(int(e.z-e.x),int(e.w-e.y))
		if maxi(a.x,a.x+d.x)<=0 or mini(a.x,a.x+d.x)>=1 or maxi(a.y,a.y+d.y)<=0 or mini(a.y,a.y+d.y)>=1: continue
		# Integer cross products decide which corners lie on the solid side.
		var low := INF
		var high := -INF
		for c: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN]:
			var side := d.x*(c.y-a.y)-d.y*(c.x-a.x)
			low = minf(low,side)
			high = maxf(high,side)
		if low>=0. or high<=0.: continue
		crossed = true
		shape = _clip(shape,a,d)
	if crossed: return shape
	return PackedVector2Array(FULL) if patch.storey.contains(Vector2(at)+Vector2.ONE*.5) else PackedVector2Array()


static func _clip(shape: PackedVector2Array,a: Vector2i,d: Vector2i) -> PackedVector2Array:
	var result := PackedVector2Array()
	var origin := Vector2(a*BAY)
	var previous := shape[-1]
	var before := d.x*(previous.y-origin.y)-d.y*(previous.x-origin.x)
	for p in shape:
		var side := d.x*(p.y-origin.y)-d.y*(p.x-origin.x)
		if (side>0. and before<0.) or (side<0. and before>0.):
			var hit := previous.lerp(p,before/(before-side))
			# Both neighbours evaluate the same rational crossing, then snap
			# it to an eighth of a metre. Bay faces stay exact.
			if previous.x==p.x: hit = Vector2(p.x,snappedf(origin.y+(p.x-origin.x)*d.y/d.x,.125))
			elif previous.y==p.y: hit = Vector2(snappedf(origin.x+(p.y-origin.y)*d.x/d.y,.125),p.y)
			else: hit = hit.snappedf(.125)
			if result.is_empty() or result[-1]!=hit: result.append(hit)
		if side>=0. and (result.is_empty() or result[-1]!=p): result.append(p)
		previous = p
		before = side
	if result.size()>1 and result[0]==result[-1]: result.remove_at(result.size()-1)
	return result if result.size()>2 else PackedVector2Array()


static func area(shape: PackedVector2Array) -> float:
	var total := 0.
	for i in shape.size(): total += shape[i-1].cross(shape[i])
	return total*.5


# Two projects meeting on one elevation share a joint. Remove the edge between
# them. An awkward pocket at the joint is cast solid.
static func merge(a: PackedVector2Array,b: PackedVector2Array) -> PackedVector2Array:
	if a.is_empty(): return b
	if b.is_empty() or a==b: return a
	var full := PackedVector2Array(FULL)
	if a==full or b==full: return full
	var joined := Geometry2D.merge_polygons(a,b)
	if joined.size()!=1: return full
	var shape := PackedVector2Array()
	for p in joined[0]:
		p = p.snappedf(.125)
		if shape.is_empty() or shape[-1]!=p: shape.append(p)
	if shape[0]==shape[-1]: shape.remove_at(shape.size()-1)
	# Drop collinear leftovers so a completed bay is recognised as whole.
	for i in range(shape.size()-1,-1,-1):
		var p := shape[i]
		if absf((p-shape[i-1]).cross(shape[(i+1)%shape.size()]-p))<.01: shape.remove_at(i)
	if shape.size()<3: return full
	if area(shape)<0.: shape.reverse()
	return full if area(shape)>=BAY*BAY-16. else shape
