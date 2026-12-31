extends RefCounted
## Where a station on a viaduct meets the ground. Its piers make way for the
## roads below, the ground around its lifts lies level, and paths lead to the
## nearest road and to the nearest core whose lift goes up into the city. Planned
## once around each station, so every window finds the same.
const Plan := preload("res://scripts/world/ring/trunk_plan.gd")
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Graph := preload("res://scripts/world/ring/road_graph.gd")
const Ring := Plan.Ring
const BAY := 256
const SPAN := 4096
const HALF := 2048
const STREET := 700. # Longest way to a road,
const LIFT := 1500. # and to a core, as the crow flies.
const FAR := 1700. # No path reaches farther from its station.
const WIDE := 3. # Half width of a path.
const HALL := Vector2(22.,15.) # Half of what stands around the lifts.
const FLAT := 72. # Level from the lifts: 26 m, and the corners of the terrain around them.
const BLEND := 116.
const SOLE := Vector2(18.,72.5) # A path starts this far from the lifts, and ends this far from the middle of a core.
const YARD := 30. # First turn, metres from the lifts.
const ROWS := [48,64,128,208] # Between two lattice lines, clear of columns and yards. Service roads keep to the second one.
const FARTHER := [30.,-30.,36.,-36.,42.,-42.,48.,-48.,54.,-54.]
const COLUMN := 43. # Room beside a corner of the lattice,
const CORE := 89. # and beside a core.
const PAVED := .6 # Price of a metre on a road,
const TURN := 40. # and of a corner.


class Place:
	var x: int # World metres of the corner that the paths count from.
	var z: int
	var at: Vector2 # The lifts,
	var foot: float # and the ground there.
	var moves := PackedFloat32Array([0.,0.,0.]) # Of the three piers, along the line.
	var paths := PackedVector4Array()


# As much of a StructureVolume as the roads and piers below a city ask for. Its
# constants are those of the volume.
class Scout:
	var x: int
	var z: int
	var wall_x: int
	var data: Ring
	var routes: Routes
	var trunks
	var _volume
	var _sampler
	var _low: Vector2i # World bay of the corner.
	var _cells := {}

	func _init(volume,cx: int,cz: int) -> void:
		_volume = volume
		data = volume.data
		x = (Ring.along(cx+(BAY>>1))>>8)*BAY
		z = clampi(((cz+(BAY>>1))>>8)*BAY,-Ring.HALF+HALF,Ring.HALF-HALF)
		wall_x = Ring.wall_offset(x)+HALF
		_low = Vector2i((x-HALF)>>8,(z-HALF)>>8)
		routes = Routes.new(data,x-HALF,z-HALF,true,false,volume.routes.region)
		trunks = volume.Trunks.new(self,x-HALF,z-HALF,SPAN,true)
		routes.lanes.append_array(trunks.streets)
		_sampler = volume.Sampler.new(data,routes,x-HALF,z-HALF)
		var wide := Routes.new(data,x-HALF,z-HALF,true,true,volume.routes.region)
		routes.works = Routes.Works.new(self,wide,volume.Sampler.new(data,wide,x-HALF,z-HALF))

	func _get(name_: StringName) -> Variant: return _volume.get(name_)

	func cell_at(i: int,k: int):
		var at := Vector2i(i,k)
		if not _cells.has(at): _cells[at] = _sampler.cell_at(_low.x+i,_low.y+k)
		return _cells[at]

	func has_riser(i: int,k: int) -> bool: return _sampler._corner(_low.x+i,0,_low.y+k,_volume.PERIOD,225)>.87

	func height_at(i: int,k: int) -> float: return routes.works.sewage.height(_low+Vector2i(i,k)) if routes.works else data.ground_at((_low.x+i)*BAY,(_low.y+k)*BAY)

	# The same survey as for treatment plants.
	func core(i: int,k: int) -> bool: return routes.works.sewage.core(_low+Vector2i(i,k))


var place := Place.new()
var _scout: Scout
var _line: Plan.Line
var _side: Vector2 # Unit, across the line.
var _from := PackedVector2Array() # Roads as they are laid,
var _to := PackedVector2Array()
var _half := PackedFloat32Array() # with their half widths.
var _posts: Array[Vector3] = [] # Whatever else a path has to pass: place and room,
var _blocks: Array[PackedVector2Array] = [] # or outline.
var _roads_in := {} # All of these by bay.
var _posts_in := {}
var _blocks_in := {}
var _hall: PackedVector2Array
var _cols := PackedFloat32Array() # The net that paths follow.
var _rows := PackedFloat32Array()


static func around(plan: Plan,line: Plan.Line,volume) -> Place:
	return plan._keep([plan.region.world.world_seed,"W",line.key],func() -> Place: return new(line,volume).place)


func _init(line: Plan.Line,volume) -> void:
	var p := line.at(line.halt)
	_line = line
	_scout = Scout.new(volume,line.x+roundi(p.x),line.z+roundi(p.z))
	place.x = _scout.x-HALF
	place.z = _scout.z-HALF
	_stand()
	_level()
	_survey()
	_lead()
	_scout = null


# Piers as every window would set them, and the middle ones clear of all roads
# with their whole hall if there is room. Only a highway drives them far.
func _stand() -> void:
	var own: Array = _scout.trunks.posts().filter(func(post) -> bool: return post.section.line.key==_line.key and post.span.kind==Plan.HALT)
	for post in own: place.moves[clampi(roundi((post.s-_line.halt)/120.)+1,0,2)] = post.s-_line.halt-120.*roundi((post.s-_line.halt)/120.)
	for post in own:
		if absf(post.s-_line.halt)>60.: continue
		var best
		for wide: bool in [false,true]:
			for halls: bool in [true,false]:
				for move: float in FARTHER if wide else _scout.trunks.SHIFTS:
					if best: break
					var other = _scout.trunks._place(post.section,post.span,_line.halt+move)
					if _scout.trunks._free(other) and (not halls or _open(other)): best = other
		if not best: best = post
		place.moves[1] = best.s-_line.halt
		place.at = best.p
		_side = Vector2(-best.way.y,best.way.x)
		for other in own: if absf(other.s-_line.halt)>60.: _blocks.append(_outline(other.p,Vector2(16.,10.)))


# Has the hall around a pier no road in it?
func _open(post) -> bool:
	var side := Vector2(-post.way.y,post.way.x)
	for x in range(-2,3):
		for z in range(-1,2):
			var p: Vector2 = post.p+side*x*HALL.x*.5+post.way*z*HALL.y
			if Routes.distance_sq(p,_scout.routes.highways)<17.*17. or Routes.distance_sq(p,_scout.routes.lanes)<10.*10. or Routes.distance_sq(p,_scout.routes.works.lines)<13.*13.: return false
	return true


func _outline(p: Vector2,half: Vector2,room := 0.) -> PackedVector2Array:
	var side := _side*(half.x+room)
	var way := _side.orthogonal()*(half.y+room)
	return PackedVector2Array([p-side-way,p+side-way,p+side+way,p-side+way])


# The ground lies as it was surveyed, without its bumps, or as high as the core beside it.
func _level() -> void:
	var c := Vector2i((place.at/BAY).floor())
	var t := place.at/BAY-Vector2(c)
	place.foot = lerpf(lerpf(_scout.height_at(c.x,c.y),_scout.height_at(c.x+1,c.y),t.x),lerpf(_scout.height_at(c.x,c.y+1),_scout.height_at(c.x+1,c.y+1),t.x),t.y)
	for d: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		if place.at.distance_to(Vector2(c+d)*BAY)<FLAT+128. and _scout.core(c.x+d.x,c.y+d.y): place.foot = _scout.height_at(c.x+d.x,c.y+d.y)


# Everything that a path meets.
func _survey() -> void:
	var routes := _scout.routes
	var doors := PackedVector2Array()
	for c in _cores(): if _entered(c): doors.append(Vector2(c)*BAY)
	var graph := Graph.new(routes.highways,routes.lanes,_scout.trunks.feet(),routes.works.lines,doors)
	var near := Rect2(place.at,Vector2.ZERO).grow(FAR)
	for edge in graph.edges:
		if not edge.box.grow(20.).intersects(near): continue
		for i in range(1,edge.points.size()):
			_sort(_roads_in,Rect2(edge.points[i-1],Vector2.ZERO).expand(edge.points[i]).grow(14.),_from.size())
			_from.append(edge.points[i-1])
			_to.append(edge.points[i])
			_half.append(edge.half())
	for post in _scout.trunks.posts():
		if post.deck>=0 or not near.has_point(post.p): continue
		var own: bool = post.section.line.key==_line.key and absf(post.s-_line.halt)<60.
		if own: continue
		var room: float = 34. if post.span.kind in [Plan.CABLE,Plan.DEEP] else 12.
		for offset: float in post.legs():
			var p: Vector2 = post.side(offset)
			_posts.append(Vector3(p.x,p.y,room))
	for spot: Vector3 in _scout.trunks.low(): if near.has_point(Vector2(spot.x,spot.y)): _posts.append(spot+Vector3(0,0,WIDE+1.))
	for plant in routes.works.sewage.plants:
		for run in plant.conduits: if run.post: _posts.append(Vector3(run.a.x,run.a.z,7.))
	for yard in routes.works.yards:
		var area := Rect2(Vector2(yard.cell)*BAY+Vector2.ONE*152.,Vector2.ZERO).grow(82.)
		# The trunk itself has taken the place of some.
		if _scout.trunks.fills(area,-INF,_scout.height_at(yard.cell.x,yard.cell.y)+110.) or not Routes.within(_scout.trunks.streets,Rect2(Vector2(yard.cell)*BAY,Vector2.ONE*BAY),40.).is_empty(): continue
		area = area.grow(WIDE+1.)
		_blocks.append(PackedVector2Array([area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)]))
	for post in _posts: _sort(_posts_in,Rect2(post.x,post.y,0,0).grow(post.z),post)
	for ring in _blocks: _sort(_blocks_in,Rect2(ring[0],Vector2.ZERO).expand(ring[1]).expand(ring[2]).expand(ring[3]),ring)


static func _sort(into: Dictionary,box: Rect2,item: Variant) -> void:
	for k in range(floori(box.position.y/BAY),floori(box.end.y/BAY)+1):
		for i in range(floori(box.position.x/BAY),floori(box.end.x/BAY)+1): into.get_or_add(Vector2i(i,k),[]).append(item)


# What was sorted into the bays along a straight line. The net has a node in every one of them.
static func _beside(from: Dictionary,a: Vector2,b: Vector2) -> Array:
	var found := []
	var box := Rect2(a,Vector2.ZERO).expand(b)
	for k in range(floori(box.position.y/BAY),floori(box.end.y/BAY)+1):
		for i in range(floori(box.position.x/BAY),floori(box.end.x/BAY)+1): found.append_array(from.get(Vector2i(i,k),[]))
	return found


# Cores in reach. The gate of each looks to the corner of two service roads.
func _cores() -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for k in range(floori((place.at.y-LIFT)/BAY),ceili((place.at.y+LIFT)/BAY)+1):
		for i in range(floori((place.at.x-LIFT)/BAY),ceili((place.at.x+LIFT)/BAY)+1):
			if Vector2(i,k).distance_to(place.at/BAY)*BAY<LIFT and _scout.core(i,k): found.append(Vector2i(i,k))
	return found


func _entered(core: Vector2i) -> bool: return Routes.distance_sq(Vector2(core)*BAY+Vector2.ONE*ROWS[1],_scout.routes.works.lines)<.01


# --- The way ----------------------------------------------------------------------

# The shortest way over a net of straight lines between the columns, first to
# a road and then on to a core.
func _lead() -> void:
	if _side==Vector2.ZERO: return
	_hall = _outline(place.at,HALL,WIDE+1.)
	var starts := [place.at+_side*YARD,place.at-_side*YARD]
	for k in 2:
		_cols = _net(place.at.x,[starts[0].x,starts[1].x])
		_rows = _net(place.at.y,[starts[0].y,starts[1].y])
	var wide := _cols.size()
	var goals := {}
	for c in _cores():
		var g := Vector2(c)*BAY+Vector2.ONE*ROWS[1]
		goals[_rows.bsearch(g.y)*wide+_cols.bsearch(g.x)] = c
	var cost := {}
	var via := {}
	var heap := []
	var road := [STREET,-1,Vector2.ZERO] # Price, last node and place of the nearest road.
	for start: Vector2 in starts:
		var first := place.at+(start-place.at).normalized()*SOLE.x
		var node := _rows.bsearch(start.y)*wide+_cols.bsearch(start.x)
		if not _clear(first,start): continue
		var hit := _meet(first,start)
		if hit<INF:
			if hit>=0. and hit<road[0]: road = [hit,-2-node,first.lerp(start,hit/first.distance_to(start))]
			continue
		for axis in 2:
			cost[node*2+axis] = YARD-SOLE.x
			Plan._push(heap,[YARD-SOLE.x,node*2+axis])
	var core := -1
	while not heap.is_empty():
		var top: Array = Plan._pop(heap)
		var state: int = top[1]
		if top[0]>cost[state]: continue
		var node := state>>1
		if goals.has(node):
			core = state
			break
		var i := node%wide
		@warning_ignore("integer_division")
		var k := node/wide
		var a := Vector2(_cols[i],_rows[k])
		for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]:
			if i+d.x<0 or k+d.y<0 or i+d.x>=wide or k+d.y>=_rows.size(): continue
			var axis := absi(d.y)
			var next := ((k+d.y)*wide+i+d.x)*2+axis
			var b := Vector2(_cols[i+d.x],_rows[k+d.y])
			var paved := _paved(a,b)
			var price: float = top[0]+a.distance_to(b)*(PAVED if paved else 1.)+(TURN if axis!=state&1 else 0.)
			if price>=cost.get(next,FAR*1.5): continue
			if not paved:
				var hit := _meet(a,b)
				if hit<0. or _crosses(a,b,_hall) or not _clear(a,b): continue
				if hit<INF:
					if top[0]+hit<road[0]: road = [top[0]+hit,state,a.lerp(b,hit/a.distance_to(b))]
					price += TURN*.5
			cost[next] = price
			via[next] = state
			Plan._push(heap,[price,next])
	var known := {}
	if core>=0:
		var way := _trace(core,via)
		_lay(way,known)
		var c: Vector2 = Vector2(goals[core>>1])*BAY
		if not _entered(goals[core>>1]): _strip(way[-1],c+Vector2.ONE.normalized()*SOLE.y)
	if road[1]>=0: _lay(_trace(road[1],via)+PackedVector2Array([road[2]]),known)
	elif road[1]<-1: _strip(place.at+(road[2]-place.at).normalized()*SOLE.x,road[2])


func _net(middle: float,own: Array) -> PackedFloat32Array:
	var found := PackedFloat32Array(own)
	for n in range(floori((middle-FAR)/BAY),ceili((middle+FAR)/BAY)):
		for row: int in ROWS: found.append(n*BAY+row)
	found.sort()
	var kept := PackedFloat32Array([found[0]])
	for v in found: if v>kept[-1]: kept.append(v)
	return kept


# From the hall to a node.
func _trace(state: int,via: Dictionary) -> PackedVector2Array:
	var way := PackedVector2Array()
	while true:
		@warning_ignore("integer_division")
		way.append(Vector2(_cols[(state>>1)%_cols.size()],_rows[(state>>1)/_cols.size()]))
		if not via.has(state): break
		state = via[state]
	way.append(place.at+(way[-1]-place.at).normalized()*SOLE.x)
	way.reverse()
	return way


# Straight stretches of a way, without those of another one.
func _lay(way: PackedVector2Array,known: Dictionary) -> void:
	var from := 0
	while from+1<way.size() and known.has([way[from],way[from+1]]): from += 1
	for n in range(from,way.size()-1): known[[way[n],way[n+1]]] = true
	var a := way[from]
	for n in range(from+1,way.size()):
		if n+1<way.size() and absf((way[n]-a).normalized().cross((way[n+1]-way[n]).normalized()))<.001: continue
		_strip(a,way[n])
		a = way[n]


# One straight stretch, less what a road covers. Its ends lie a little below the edge of the road.
func _strip(a: Vector2,b: Vector2) -> void:
	var count := ceili(a.distance_to(b))
	if count<1: return
	var beside := _beside(_roads_in,a,b)
	var start := -1
	for k in count+2:
		var free := k<=count
		var p := a.lerp(b,float(k)/count)
		for n: int in beside:
			if not free: break
			free = Geometry2D.get_closest_point_to_segment(p,_from[n],_to[n]).distance_to(p)>_half[n]-1.5
		if free and start<0: start = k
		elif not free and start>=0:
			if k-start>3:
				var p0 := a.lerp(b,float(start)/count)
				var p1 := a.lerp(b,float(k-1)/count)
				place.paths.append(Vector4(p0.x,p0.y,p1.x,p1.y))
			start = -1


# Does a service road run from one place to the other?
func _paved(a: Vector2,b: Vector2) -> bool:
	if posmod(int(a.x if a.x==b.x else a.y),BAY)!=ROWS[1]: return false
	for n: int in _beside(_roads_in,a,b):
		var d := _to[n]-_from[n]
		if absf(d.normalized().cross(b-a))>4.: continue
		var on := true
		for p: Vector2 in [a,b,(a+b)*.5]: on = on and Geometry2D.get_closest_point_to_segment(p,_from[n],_to[n]).distance_to(p)<4.
		if on: return true
	return false


# Metres to the first road across, INF without one, or -1 where a road runs along here.
func _meet(a: Vector2,b: Vector2) -> float:
	var best := INF
	var way := (b-a).normalized()
	for n: int in _beside(_roads_in,a,b):
		var hit = Geometry2D.segment_intersects_segment(a-way*.5,b+way*.5,_from[n],_to[n])
		if hit==null: continue
		if absf(way.cross((_to[n]-_from[n]).normalized()))<.4: return -1.
		best = minf(best,a.distance_to(hit))
	return best


# May a path run here?
func _clear(a: Vector2,b: Vector2) -> bool:
	var data := _scout.data
	if (a.x<_scout.wall_x)!=(b.x<_scout.wall_x): return false
	var steps := ceili(a.distance_to(b)/12.) if data.land else 1
	for k in steps+1:
		var p := a.lerp(b,float(k)/steps)
		if absf(_scout.z-HALF+p.y)>Ring.HALF-60.: return false
		var x := Ring.along(place.x+roundi(p.x))
		var z := place.z+roundi(p.y)
		if data.height_at(x,z)<4. or data.land and data.land.drowned(x,z,12.): return false
	for post: Vector3 in _beside(_posts_in,a,b):
		var p := Vector2(post.x,post.y)
		if Geometry2D.get_closest_point_to_segment(p,a,b).distance_to(p)<post.z: return false
	for k in range(ceili((minf(a.y,b.y)-CORE)/BAY),floori((maxf(a.y,b.y)+CORE)/BAY)+1):
		for i in range(ceili((minf(a.x,b.x)-CORE)/BAY),floori((maxf(a.x,b.x)+CORE)/BAY)+1):
			var p := Vector2(i,k)*BAY
			var away := Geometry2D.get_closest_point_to_segment(p,a,b).distance_to(p)
			if away<COLUMN or away<CORE and _scout.core(i,k): return false
	for ring: PackedVector2Array in _beside(_blocks_in,a,b): if _crosses(a,b,ring): return false
	return true


static func _crosses(a: Vector2,b: Vector2,ring: PackedVector2Array) -> bool:
	return not Geometry2D.intersect_polyline_with_polygon(PackedVector2Array([a,b]),ring).is_empty()
