extends RefCounted
## Where a bomb broke the upper skin of a deck and stopped in the rooms below.
## One slab still hangs from the rim and reaches the floor, so that whoever falls
## in walks out over it. Plan-local metres, heights below the pavement.
const HALF := 15. # Of the room that lies open.
const SKIN := 5. # As in deck_section.gd,
const FLOOR := 14. # where the first storey has the same level.
const EDGE := 35. # Kept from every side of the deck, which may lie open as well.
const WIDE := 5.6 # Of the slab that leads out.
var hit # Of war_strikes.gd.
var center: Vector2
var ring := PackedVector2Array() # The opening, always convex.
var way: Vector2 # The slab falls that way,
var rim: float # The opening begins here at the earliest. A plate closes the notch
var top: float # up to where the slab begins,
var foot: float # and here it ends, in metres along `way`.


func _init(from, origin: Vector2) -> void:
	hit = from
	center = origin+from.at()
	var luck := func(i: int) -> float: return (hash(Vector2i(from.salt,i+90))&0xffff)/65536.
	way = [Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT,Vector2.UP][int(luck.call(0)*4.)]
	var points := PackedVector2Array()
	for i in 11:
		var p: Vector2 = Vector2.from_angle((i+lerpf(-.3,.3,luck.call(i+1)))*TAU/11.)*from.radius*lerpf(.88,1.08,luck.call(i+20))
		# Eighths of a metre are exact in local metres.
		points.append(((center+p)*8.).round()/8.)
	ring = Geometry2D.convex_hull(points)
	ring.remove_at(ring.size()-1)
	# The slab is as wide as the straight part of the rim it hangs from.
	top = -INF
	rim = INF
	for v: float in [-.5,-.25,0.,.25,.5]:
		top = maxf(top,_rim(v*WIDE))
		rim = minf(rim,_rim(v*WIDE))
	foot = minf(top+20.5,HALF-.7)


# Where the opening begins along `way`, some metres to the side of its middle.
func _rim(v: float) -> float:
	var a := at(-40.,v)
	var b := at(0.,v)
	for i in ring.size():
		var q = Geometry2D.segment_intersects_segment(a,b,ring[i-1],ring[i])
		if q!=null: return (q-center).dot(way)
	return 0.


func at(s: float, v: float) -> Vector2: return center+way*s+way.orthogonal()*v


## Whether the deck round it is whole.
func fits(outline: PackedVector3Array) -> bool:
	var plan := PackedVector2Array()
	for p in outline: plan.append(Vector2(p.x,p.z))
	if not Geometry2D.is_point_in_polygon(center,plan): return false
	for i in range(1,plan.size()): if Geometry2D.get_closest_point_to_segment(center,plan[i-1],plan[i]).distance_to(center)<EDGE: return false
	return true


func area(margin := 0.) -> Rect2:
	var box := Rect2(ring[0],Vector2.ZERO)
	for p in ring: box = box.expand(p)
	return box.grow(margin)


## Height of the slab below the pavement.
func slope(s: float) -> float: return -FLOOR*clampf((s-top)/(foot-top),0.,1.)


## What is left of a convex shape round a convex hole, in convex pieces.
static func around(shape: PackedVector2Array,ring: PackedVector2Array) -> Array[PackedVector2Array]:
	var kept: Array[PackedVector2Array] = []
	var middle := Vector2.ZERO
	for p in ring: middle += p/ring.size()
	var rest := shape
	for i in ring.size():
		var out := (ring[i]-ring[i-1]).orthogonal()
		if out.dot(ring[i]-middle)<0.: out = -out
		var outside := PackedVector2Array()
		var inside := PackedVector2Array()
		for j in rest.size():
			var p := rest[j-1]
			var q := rest[j]
			var from := (p-ring[i]).dot(out)
			var to := (q-ring[i]).dot(out)
			if (from>0.)!=(to>0.):
				var on := p.lerp(q,from/(from-to))
				outside.append(on)
				inside.append(on)
			if to>0.: outside.append(q)
			else: inside.append(q)
		if outside.size()>2: kept.append(outside)
		rest = inside
		if rest.size()>2: continue
		if kept.size()<2: kept = [shape]
		break
	return kept


## An outline that also runs round a hole and back, along a seam without width.
static func pierce(plan: PackedVector2Array, hole: PackedVector2Array) -> PackedVector2Array:
	var best := INF
	var edge := 0
	var from := 0
	var on := Vector2.ZERO
	for i in plan.size():
		var a := plan[i]
		var b := plan[(i+1)%plan.size()]
		for j in hole.size():
			var p := Geometry2D.get_closest_point_to_segment(hole[j],a,b)
			if p.distance_to(hole[j])>=best: continue
			best = p.distance_to(hole[j])
			edge = i
			from = j
			on = p
	var ring := hole.duplicate()
	if Geometry2D.is_polygon_clockwise(ring)==Geometry2D.is_polygon_clockwise(plan):
		ring.reverse()
		from = ring.size()-1-from
	var whole := plan.slice(0,edge+1)
	whole.append(on)
	for j in ring.size()+1: whole.append(ring[(from+j)%ring.size()])
	whole.append(on)
	whole.append_array(plan.slice(edge+1))
	return whole
