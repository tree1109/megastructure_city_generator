extends RefCounted
## Streets of one superblock that was never built to plan, or was built over
## since: the 1024 m field between four arterials of one storey. The arterials
## stay. Between them every door, stair and plot looked for its own way to the
## road that was there before it, so width follows from use and nothing is
## square. Large buildings and columns came first and are never touched.
##
## Everything follows from the seed, the storey and the number of the field in
## the world. Neighbours share the arterial and its ports, which come from the
## name of that edge. Costs are integers and all names come from places, never
## from the order of a list. See grown_streets.gd for what the city leaves here.
##
## The window of a city may end inside a superblock, always along the edge of its
## bays. Each window then works out its own piece. No house stands across that
## line, and streets cross it square, at places that both sides know.
const VERSION := 1
const Walk := preload("res://scripts/world/ring/street_walk.gd")
const BAY := 256.
const SPAN := 1024.
const CELL := 16.
const N := 65
const COUNT := N*N
enum Kind { PLANNED, MIXED, OLD }
enum Class { ARTERIAL, STREET, LANE, ALLEY, WALK, PASSAGE }
const HALF := [11.,7.,4.1,2.9,1.5,1.]
const DOOR := .48 # Where houses have it, as a share of half their width.
const FRONT := [5.,2.6,2.6,1.1,.8,0.] # From the kerb to the first wall.
const FREE := 0
const SHUT := 1 # Off the deck, or something stands there for good.
const BUILT := 2 # Under a building that stays.
const NEAR: Array[Vector2i] = [Vector2i(1,0),Vector2i(0,1),Vector2i(1,1),Vector2i(1,-1),Vector2i(2,1),Vector2i(1,2),Vector2i(2,-1),Vector2i(1,-2)]
const STEP := [100,100,141,141,224,224,224,224]
const RIM := 40. # The perimeter road runs along every open edge.
const COLUMN := 86. # From the axis of a main column with its ramp.
const LANDING := 85. # From the same axis to where the footbridge of a lift ends.
const SQUARE := 26. # Around a turning circle.
const STOREY := 3.8
const SECOND := 17. # Between the first row of houses and the one behind it.
const SEARCHES := 9000
const YARDS := [0,3,7] # Small squares in a whole superblock, by kind.
const APART := 130. # From one of them to the next.

class Road:
	var line: PackedVector2Array
	var rank: int
	var half: float
	var year: int
	var flow: int
	var name: int
	var tone: int # Of its paving, one for all of a class.
	var area: Rect2 # With its width.
	var given: bool # Drawn as part of the street grid.
	var ends: Vector2i # Nodes.
	var clear := Vector2.ZERO # Metres its other roads take at both ends.
	var climb := PackedVector2Array() # Metres along it and above the deck, if it was ever raised.
	var stairs := false # Or ramps.
	var tip := 0 # The end that it stays high up to: 1 the last one, -1 the first.
	var lined: Array[PackedVector2Array] = [[],[]] # From where to where houses stand as high as it, by side.

	func height(s: float) -> float:
		if climb.is_empty(): return 0.
		if s<=climb[0].x: return climb[0].y
		for i in range(1,climb.size()): if s<climb[i].x: return lerpf(climb[i-1].y,climb[i].y,(s-climb[i-1].x)/(climb[i].x-climb[i-1].x))
		return climb[-1].y

	# Its line, with a point wherever the slope changes.
	func risen() -> PackedVector2Array:
		if climb.is_empty(): return line
		var row := PackedVector2Array()
		var s := 0.
		var next := 0
		for i in line.size():
			var on := line[i].distance_to(line[i-1]) if i else 0.
			while i and next<climb.size() and climb[next].x<s+on-.01:
				if climb[next].x>s+.01: row.append(line[i-1].lerp(line[i],(climb[next].x-s)/on))
				next += 1
			s += on
			row.append(line[i])
		return row

	# Half the width of what carries it, with the strip in front of the houses.
	func body() -> float: return half+FRONT[rank]-.02

class House:
	var center: Vector2
	var front: Vector2
	var half: Vector2 # Along the street and away from it.
	var floors: int
	var rank: int
	var row: int
	var name: int
	var free := false # Nothing stands on the step of its door.
	var ways := 0 # Sides with room for a door, see _ways().
	var road: Road # It was built along this one,
	var s := 0. # so far from its beginning.
	var side := 0. # Of that road.
	var base := 0. # Of its ground floor above the deck.
	var step := 0. # From its front to what carries a raised road.
	var level := true # Whether the road in front is as high all along.

	func corners() -> PackedVector2Array:
		var a := front.orthogonal()*half.x
		var b := front*half.y
		return PackedVector2Array([center-a-b,center+a-b,center+a+b,center-a+b])

# Timber pole at the edge of a lane. The wire goes on to the next one.
class Pole:
	var at: Vector2
	var out: Vector2 # Away from the road.
	var tall: float
	var next := Vector2.INF
	var beyond := 0. # Its height.
	var base := 0. # Where it stands, above the deck.
	var name: int

# Open ground beside a lane that nobody built on, with houses around it.
class Yard:
	var center: Vector2
	var front: Vector2 # Towards the lane.
	var half: Vector2
	var use: int # A tree with benches, a market or a place for the neighbours.
	var name: int

	func corners() -> PackedVector2Array:
		var a := front.orthogonal()*half.x
		var b := front*half.y
		return PackedVector2Array([center-a-b,center+a-b,center+a+b,center-a+b])

# What touches one bay. Houses belong to the bay that their middle stands on.
class Part:
	var roads: Array[Road] = []
	var houses: Array[House] = []
	var poles: Array[Pole] = []
	var trees: Array[Vector3] = []
	var yards: Array[Yard] = []
	var lots: Array = []

class Bay:
	var key: Vector3i
	var slab := false
	var open := false
	var room := 0.
	var outline := PackedVector2Array()
	var shut: Array[Vector2i] = [] # Quarters of a works.
	var sealed := false # Behind walls. Its streets stay as they were laid out.
	var beyond := false # In the next window.

var level: int
var cell: Vector2i # Bay of the window whose centre is the low corner.
var kind: int
var origin: Vector2 # Low corner in the plan of the window.
var roads: Array[Road] = []
var houses: Array[House] = []
var poles: Array[Pole] = []
var trees: Array[Vector3] = [] # Place and height, in the courts behind the houses.
var yards: Array[Yard] = []
var lots: Array = [] # Of back_lots.gd.
var parts: Dictionary[Vector2i,Part] = {} # By bay of the window.
var walk: Walk
var demands := 0
var served := 0
var missed: Array[Vector2] = []
var _seed: int
var _at: Vector2i # The low bay in the world.
var _bays: Dictionary[Vector2i,Bay] = {}
var _pos := PackedVector2Array()
var _state := PackedByteArray()
var _plots := PackedByteArray() # Where no house may stand.
var _noise := PackedInt32Array()
var _road := PackedByteArray()
var _bias := PackedInt32Array() # Percent for each step off the grain.
var _hop := PackedInt32Array() # From a node to those around it,
var _hop_x := PackedInt32Array()
var _half := PackedInt32Array() # and to the two that a long step passes.
var _other := PackedInt32Array()
var _posts: Array = []
var _rects: Array[Rect2] = [] # Large buildings, yards and stairs.
var _yards: Array[PackedVector2Array] = [] # Houses keep off, roads do not.
var _links: Dictionary[int,PackedInt32Array] = {}
var _year: Dictionary[int,int] = {}
var _fixed: Dictionary[int,int] = {} # Class of an edge the plan already had.
var _given: Dictionary[int,bool] = {}
var _banned: Dictionary[int,bool] = {}
var _barred := PackedByteArray() # Nodes at either end of those.
var _inward := false
var _mouths := PackedInt32Array()
var _span := Rect2(Vector2.ZERO,Vector2.ONE*SPAN) # What is worked out here.
var _gates: Dictionary[int,bool] = {} # Nodes on the line where a window ends,
var _behind: Array = [[],[],[],[]] # and the next ones, by side.
var _wants: Array = []
var _stops: Dictionary[int,PackedVector2Array] = {} # Lift landings by the node they lead to.
var _ranks: Dictionary[int,int] = {} # Class of that way.
var _walls: Array[House] = [] # They close a street of the plan.
var _grid := {} # Outlines of solid things by 32 m cell, with their bounds,
var _pieces := {} # and pieces of road.
var _best := PackedInt64Array() # Of the search for a way, by node.
var _came := PackedInt32Array()
var _met := PackedInt32Array() # Number of the search that reached a node,
var _done := PackedInt32Array() # or was through with it.
var _search := 0
var _hit := [] # What was last in the way of something, and how far off it had to be.
var _hit_gap := 0.
var _floors := 0 # That the last plot had the height for.
var _low_sky := false # Something passes overhead or comes down here.
var _city


# `closed` lists streets of the plan that were built over: junction and axis.
func _init(city,key: Vector3i,style: int,at: Vector2i,seed_id: int,closed: Array[Vector3i]) -> void:
	_city = city
	level = key.y
	cell = Vector2i(key.x,key.z)
	kind = style
	_at = at
	_seed = seed_id
	origin = (Vector2(cell)+Vector2.ONE*.5)*BAY
	var turn := hash([city.plan.volume.data.world_seed,VERSION,level,at,"grain"])
	# Along the structure, square to it, or a little off the grid.
	var grain := Vector2(2,-1).normalized() if turn%5<3 else Vector2.RIGHT.rotated(deg_to_rad([12.,-14.][turn%5-3]))
	for j in 16:
		var d := NEAR[j&7] if j<8 else -NEAR[j&7]
		_hop.append(d.y*N+d.x)
		_hop_x.append(d.x)
		# What lies between the ends of a long step, on either side of it.
		var half := (d.y>>1 if absi(d.y)==2 else 0)*N+(d.x>>1 if absi(d.x)==2 else 0)
		_half.append(half)
		_other.append(half+(0 if absi(d.x)==2 else d.x)+(0 if absi(d.y)==2 else d.y*N))
	for d in NEAR: _bias.append(roundi(100.+(62. if kind==Kind.OLD else 40.)*absf(sin(2.*grain.angle_to(Vector2(d))))))
	_survey()
	_lattice()
	_skeleton()
	_build_over(closed)
	_corners()
	_crossings()
	_through()
	_wanted()
	_grow()
	_unite()
	_loops()
	_classify()
	_frontage()
	_courts()
	_wires()
	_meetings()
	_raise()
	_ways()
	lots = load("res://scripts/world/ring/back_lots.gd").new(self).found
	_finish()


# --- What was there first -------------------------------------------------

func _survey() -> void:
	var v = _city.plan.volume
	var side: int = _city.plan.SIDE
	for axis in 2:
		var low := (.5+cell[axis])*BAY
		if cell[axis]<0:
			_span.position[axis] = .1-low
			_span.size[axis] = SPAN-_span.position[axis]
		if cell[axis]+4>=side: _span.size[axis] = side*BAY-low-.1-_span.position[axis]
	for k in 5:
		for i in 5:
			var bay := Bay.new()
			bay.key = Vector3i(cell.x+i,level,cell.y+k)
			_bays[Vector2i(i,k)] = bay
			var middle := Vector2(i,k)*BAY
			bay.slab = _city.plan.parcels.has(bay.key)
			if not bay.slab:
				# Only the land right behind the line is known.
				bay.beyond = _city.plan.rim.has(bay.key)
				bay.slab = bay.beyond
			if not bay.slab: continue
			if v.is_partial(bay.key): bay.outline = Transform2D(0.,middle-Vector2.ONE*BAY*.5)*v.outline_at(bay.key)
			if bay.beyond: continue
			bay.sealed = _city.grown.sealed.has(bay.key)
			bay.open = _city.grown.planned.has(bay.key) and not bay.sealed
			bay.room = _city._headroom(bay.key)
			for q in QUARTERS: if v.factories.quarter(bay.key,Vector3i(q.x,0,q.y)): bay.shut.append(q)
			for site in _city.sites_at.get(bay.key,[]):
				var r := _flat(site.bounds)
				if not _inside(r.get_center()): continue
				_rects.append(r)
				var a := Vector2(site.entry.x,site.entry.z)-origin
				var b := Vector2(site.tap.x,site.tap.z)-origin
				_yards.append(box((a+b)*.5,(b-a).normalized(),Vector2(a.distance_to(b)*.5,6.)))
			for lot in _city.special.get(bay.key,[]):
				if _inside(lot.area.get_center()-origin): _rects.append(Rect2(lot.area.position-origin,lot.area.size))
			if _city.plazas.has(bay.key):
				var q := Vector2(_city.plazas[bay.key].x,_city.plazas[bay.key].z)
				if _inside(middle+q*50.): _rects.append(Rect2(middle+q*12.,Vector2.ZERO).expand(middle+q*92.))
			if _city.roundabouts.has(bay.key): _yards.append(_ring(Rect2(middle,Vector2.ZERO).grow(SQUARE)))
			for stair: Vector2 in _city.grown.stairs.get(bay.key,[]):
				var p := stair-origin
				if not _inside(p): continue
				_rects.append(Rect2(p,Vector2.ZERO).grow_individual(5.,9.,5.,9.))
				var foot := p+(middle-p).sign()*24.
				_yards.append(box((p+foot)*.5,(foot-p).normalized(),Vector2(p.distance_to(foot)*.5,2.5)))
			var ramp = _city.ramp_at(bay.key)
			if ramp:
				var way: PackedVector2Array = ramp.paving(bay.key)
				for j in range(1,way.size()): _yards.append(box((way[j]+way[j-1])*.5-origin,(way[j]-way[j-1]).normalized(),Vector2(way[j].distance_to(way[j-1])*.5+2.,9.)))
				_yards.append(_ring(Rect2(way[-1]-origin,Vector2.ZERO).grow(20.)))
	for k in 6:
		for i in 6:
			var corner := cell+Vector2i(i,k)
			var p := Vector2(corner)*BAY-origin
			var post = v.posts.get(corner)
			if post and post.stops[-1]>=level:
				_posts.append([p,post.box.size.x])
				if post.lift_face!=Vector3.ZERO: _hoist(p,post)
			post = v.cores.get(corner)
			if post and post.stops[-1]>=level: _posts.append([p,-1.])
	var whole := Rect2(origin,Vector2.ONE*SPAN)
	_low_sky = _city.viaducts.on_pier(whole,level) or _city.viaducts.ceiling(whole,level)<80.
	for part: PackedVector2Array in _city.viaducts.parts(whole,level-.5,level+24.,2.): _yards.append(Transform2D(0.,-origin)*part)


# The freight hoist outside a column needs its landing kept open.
func _hoist(p: Vector2,post) -> void:
	var d := Vector2(post.lift_face.x,post.lift_face.z).normalized()
	_yards.append(box(p+d*(post.lift_reach+5.),d,Vector2(7.,9.)))


const QUARTERS: Array[Vector2i] = [Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(1,1)]


func _flat(b: AABB) -> Rect2: return Rect2(b.position.x-origin.x,b.position.z-origin.y,b.size.x,b.size.z)


func _inside(p: Vector2) -> bool: return p.x>_span.position.x and p.y>_span.position.y and p.x<_span.end.x and p.y<_span.end.y


static func _ring(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])


# A rectangle at any angle.
static func box(c: Vector2,d: Vector2,h: Vector2) -> PackedVector2Array:
	var n := Vector2(-d.y,d.x)
	return PackedVector2Array([c-d*h.x-n*h.y,c+d*h.x-n*h.y,c+d*h.x+n*h.y,c-d*h.x+n*h.y])


func _bay(p: Vector2) -> Bay: return _bays[Vector2i(((p+Vector2.ONE*BAY*.5)/BAY).floor()).clampi(0,4)]


func _slab(p: Vector2) -> bool:
	var bay := _bay(p)
	return bay.slab and (bay.outline.is_empty() or Geometry2D.is_point_in_polygon(p,bay.outline))


func _open_ground(p: Vector2) -> bool:
	var bay := _bay(p)
	if not bay.open: return false
	if bay.shut.is_empty(): return true
	var q := p-Vector2(bay.key.x-cell.x,bay.key.z-cell.y)*BAY
	return not Vector2i(1 if q.x>0. else -1,1 if q.y>0. else -1) in bay.shut


const CROSS: Array[Vector2] = [Vector2.RIGHT,Vector2.LEFT,Vector2.DOWN,Vector2.UP]


func _lattice() -> void:
	_pos.resize(COUNT)
	_state.resize(COUNT)
	_noise.resize(COUNT)
	_road.resize(COUNT)
	_best.resize(COUNT)
	_came.resize(COUNT)
	_met.resize(COUNT)
	_done.resize(COUNT)
	_barred.resize(COUNT)
	var plain := _bays.values().all(func(bay: Bay) -> bool: return bay.open and bay.outline.is_empty() and bay.shut.is_empty())
	# noise() for every node. Its own lattice is five times as wide, so its corners
	# are looked up once.
	var low_x := floori(_at.x*16/5.3) # Too large for a Vector2i far along the ring.
	var low_y := floori(_at.y*16/5.3)
	var wide := floori((_at.x*16+N-1)/5.3)-low_x+2
	var rough := PackedFloat64Array()
	for k in floori((_at.y*16+N-1)/5.3)-low_y+2:
		for i in wide: rough.append(_dot(level,41,low_x+i,low_y+k))
	var east := PackedInt32Array()
	var ease_x := PackedFloat64Array()
	for u in N:
		var x := (_at.x*16+u)/5.3
		east.append(floori(x)-low_x)
		ease_x.append(smoothstep(0.,1.,x-floori(x)))
	for v in N:
		var y := (_at.y*16+v)/5.3
		var ease_y := smoothstep(0.,1.,y-floori(y))
		var row := (floori(y)-low_y)*wide
		for u in N:
			var n := v*N+u
			var h := hash(Vector4i(_at.x*16+u,_at.y*16+v,level,77))
			var p := Vector2(u,v)*CELL
			# Nodes on the old street lines stay put, the rest are shaken.
			if u%16: p.x += ((h & 255)/255.-.5)*8.6
			if v%16: p.y += ((h>>8 & 255)/255.-.5)*8.6
			_pos[n] = p
			# Property lines, pipes and stacked goods: some ways are harder.
			var g := lerpf(lerpf(rough[row+east[u]],rough[row+east[u]+1],ease_x[u]),lerpf(rough[row+wide+east[u]],rough[row+wide+east[u]+1],ease_x[u]),ease_y)
			_noise[n] = roundi(82+96*g*g)+(h>>16 & 15)
			var free := plain or _open_ground(p)
			if free and not plain:
				for d in CROSS:
					if _open_ground(p+d*8.) and _slab(p+d*RIM): continue
					free = false
					break
			_state[n] = FREE if free else SHUT
	for post: Array in _posts:
		var reach: float = COLUMN if post[1]<0. else post[1]*.5+7.
		var a := Vector2i(((post[0]-Vector2.ONE*(reach+5.))/CELL).floor()).clampi(0,N-1)
		var b := Vector2i(((post[0]+Vector2.ONE*(reach+5.))/CELL).ceil()).clampi(0,N-1)
		for v in range(a.y,b.y+1): for u in range(a.x,b.x+1):
			var away: Vector2 = (_pos[v*N+u]-post[0]).abs()
			if away.length()<reach if post[1]<0. else maxf(away.x,away.y)<reach: _state[v*N+u] = SHUT
	_plots = _state.duplicate()
	for r in _rects: _mark(r.grow(5.5),BUILT)
	# Ramps, hoists and piers are in the way of a road as well.
	var trunks: Array[PackedVector2Array] = []
	for part: PackedVector2Array in _city.viaducts.parts(Rect2(origin,Vector2.ONE*SPAN),level-.5,level+6.,5.): trunks.append(Transform2D(0.,-origin)*part)
	for bay: Bay in _bays.values():
		var ramp = _city.ramp_at(bay.key)
		if not ramp: continue
		var way: PackedVector2Array = ramp.paving(bay.key)
		for j in range(1,way.size()): trunks.append(box((way[j]+way[j-1])*.5-origin,(way[j]-way[j-1]).normalized(),Vector2(way[j].distance_to(way[j-1])*.5+4.,13.)))
	for ring in trunks:
		var r := bounds(ring)
		var a := Vector2i((r.position/CELL).floor()).clampi(0,N-1)
		var b := Vector2i((r.end/CELL).ceil()).clampi(0,N-1)
		for v in range(a.y,b.y+1): for u in range(a.x,b.x+1):
			if Geometry2D.is_point_in_polygon(_pos[v*N+u],ring): _state[v*N+u] = SHUT
	if not _low_sky: return
	for n in COUNT: if _state[n]==FREE and _city.viaducts.on_pier(Rect2(_pos[n]+origin,Vector2.ZERO).grow(4.),level): _state[n] = SHUT


func _mark(r: Rect2,value: int) -> void:
	var a := Vector2i((r.position/CELL).floor()).clampi(0,N-1)
	var b := Vector2i((r.end/CELL).ceil()).clampi(0,N-1)
	for v in range(a.y,b.y+1): for u in range(a.x,b.x+1):
		var n := v*N+u
		if _state[n]==FREE and r.has_point(_pos[n]): _state[n] = value


# Smooth value noise. Same formula as the district fields.
static func noise(value: int,x: float,y: float,stream: int) -> float:
	var i := floori(x)
	var k := floori(y)
	var u := smoothstep(0.,1.,x-i)
	var v := smoothstep(0.,1.,y-k)
	var a := lerpf(_dot(value,stream,i,k),_dot(value,stream,i+1,k),u)
	return lerpf(a,lerpf(_dot(value,stream,i,k+1),_dot(value,stream,i+1,k+1),u),v)


static func _dot(value: int,stream: int,i: int,k: int) -> float:
	return (hash([value,VERSION,stream,i,k]) & 65535)/65535.


static func edge_id(a: int,b: int) -> int: return mini(a,b)*COUNT+maxi(a,b)


func _join(a: int,b: int,year: int,rank := -1,given := false) -> void:
	var e := edge_id(a,b)
	if _year.has(e): return
	_year[e] = year
	if rank>=0: _fixed[e] = rank
	if given: _given[e] = true
	for pair: Vector2i in [Vector2i(a,b),Vector2i(b,a)]:
		if not _links.has(pair.x): _links[pair.x] = PackedInt32Array()
		_links[pair.x].append(pair.y)
		_road[pair.x] = 1


static func _node(p: Vector2i) -> int: return p.y*N+p.x


# What the city still draws: arterials around the field, streets that kept
# their place, the exits of ramps and spurs to the perimeter road.
func _skeleton() -> void:
	for k in 5:
		for i in 5:
			var bay := _bays[Vector2i(i,k)]
			if not bay.open and not bay.sealed: continue
			var hub := Vector2i(i,k)*16
			var ways := {}
			for d: Vector3i in _city.street_arms[bay.key]: ways[Vector2i(d.x,d.z)] = true
			for spur in _city.edge_roads.spurs_at.get(bay.key,[]): ways[Vector2i(spur.direction.x,spur.direction.z)] = false
			for d: Vector2i in [Vector2i(-1,0),Vector2i(0,-1),Vector2i(0,1),Vector2i(1,0)]:
				if not ways.has(d): continue
				var rim := (d.x!=0 and k%4==0) or (d.y!=0 and i%4==0)
				for s in 8:
					var p := hub+d*s
					var q := p+d
					if mini(q.x,q.y)<0 or maxi(q.x,q.y)>=N: break
					_join(_node(p),_node(q),0 if rim else 1,Class.ARTERIAL if rim and ways[d] else Class.STREET,true)
					# Nobody broke through the wall of a sealed district.
					if not bay.sealed:
						_state[_node(p)] = FREE
						if s<7 or not _bays[Vector2i(i,k)+d].sealed: _state[_node(q)] = FREE
				if bay.sealed: continue
				# Whoever built the exit of a ramp or a spur also led it on.
				if not rim and kind==Kind.OLD: _wants.append([3,_node(hub),24,-2])
			# The way in where no arterial passes. Both sides of it know the place.
			if not bay.sealed and (i%4==0 or k%4==0) and not _road[_node(hub)]:
				_road[_node(hub)] = 1
				_state[_node(hub)] = FREE
				_mouths.append(_node(hub))
				_wants.append([2,_node(hub),8,-2])


# Some streets of the plan ended up behind a wall. Both stubs still want to
# reach each other, and growth finds the way round.
func _build_over(closed: Array[Vector3i]) -> void:
	for item in closed:
		var d := Vector2i(1,0) if item.z==0 else Vector2i(0,1)
		var hub := Vector2i(item.x,item.y)*16
		for s in 16:
			if s<5 or s>10: _join(_node(hub+d*s),_node(hub+d*(s+1)),1,Class.STREET)
			elif s>5: _state[_node(hub+d*s)] = BUILT
		_wants.append([5,_node(hub+d*5),8,_node(hub+d*11)])
		for side: int in [-1,1]:
			var house := House.new()
			house.front = Vector2(d)*side
			house.half = Vector2(8.4,6.5)
			house.center = Vector2(hub+d*8)*CELL+house.front*(3.*CELL-9.-house.half.y)
			house.floors = 2+posmod(hash([_seed,item,side]),3)
			house.rank = Class.STREET
			house.name = hash([_seed,item,side,"wall"])
			_walls.append(house)


# Nothing joins a crossing of two arterials.
func _corners() -> void:
	for c: Vector2i in [Vector2i(0,0),Vector2i(64,0),Vector2i(0,64),Vector2i(64,64)]:
		if _links.get(_node(c),PackedInt32Array()).size()<2: continue
		for s in 3:
			_state[_node(Vector2i(absi(c.x-s),c.y))] = SHUT
			_state[_node(Vector2i(c.x,absi(c.y-s)))] = SHUT


# Streets over the line where a window ends. The other window works out the same
# list. A side that has no room behind the line leaves a dead end there.
func _crossings() -> void:
	var road = _city.built_networks[_city.Net.ROAD]
	for side in 4:
		var axis := 1-side/2 # Of the way across.
		var high := side&1
		var last: int = _city.plan.SIDE-1
		var row: int = last-cell[axis] if high else -cell[axis]
		if row<0 or row>4 or (row==4 and high) or (row==0 and not high): continue
		var line := row*16+(8 if high else -8)
		var out := Vector2i.ZERO
		out[axis] = 1 if high else -1
		var turn := Vector2i(out.y,out.x).abs()
		for n in 5:
			var here := Vector2i.ZERO
			here[axis] = row
			here[1-axis] = n
			var bay := _bays[here]
			if not bay.slab or bay.beyond: continue
			var next: Bay = _bays[here+out]
			var d := Vector3i(out.x,0,out.y)
			for way: int in [0,-1,1]:
				# The planned street, and one more on either side of it.
				var h := hash([_city.plan.volume.data.world_seed,VERSION,level,_at+here+out*(1-high),axis,way,"gate"])
				var at := n*16+way*(3+posmod(h,3))
				if at<=0 or at>=64: continue
				if way==0 and not (_city.grown.planned.has(bay.key) and d in _city.grown.planned[bay.key]): continue
				if way and (posmod(h>>4,8)>4 or not next.beyond or not road._active(road._lot(next.key))): continue
				var spot := Vector2i.ZERO
				spot[axis] = line
				spot[1-axis] = at
				var gate := _node(spot)
				if way==0 and _road[gate]:
					_gates[gate] = true
					_state[gate] = SHUT
					continue
				_pos[gate][axis] = line*CELL
				var p := _pos[gate]
				if way and not _passable(p,bay.key,next.key,Vector2i(turn)*way): continue
				var inner := _node(spot-out)
				if not bay.open or _state[inner]!=FREE or _road[inner]: continue
				_pos[inner][1-axis] = p[1-axis]
				if not _clear(p,_pos[inner],3.4): continue
				_gates[gate] = true
				_state[gate] = SHUT
				_behind[side].append(inner)
				_mouths.append(gate)
				_join(gate,inner,1,Class.LANE if way==0 or posmod(h>>8,5)<2 else Class.ALLEY)
				_wants.append([2,inner,8,-2])


# What both windows can tell about a place on the line between them.
func _passable(p: Vector2,a: Vector3i,b: Vector3i,q: Vector2i) -> bool:
	var v = _city.plan.volume
	for key: Vector3i in [a,b]:
		var other := b if key==a else a
		var corner := Vector3i(q.x,0,q.y)+(other-key)
		if v.factories.covers(key) or v.factories.quarter(key,corner) or _city.Quarantine.zoned(_city.plan,key): return false
	for d in CROSS: if not _slab(p+d*RIM): return false
	for post: Array in _posts:
		var away: Vector2 = (p-post[0]).abs()
		if away.length()<COLUMN if post[1]<0. else maxf(away.x,away.y)<post[1]*.5+7.: return false
	return true


# --- Growth ---------------------------------------------------------------

# Cheapest way from one node to a goal, or to the first road found.
func _way(from: int,goal: int,avoid: Dictionary,limit: int) -> PackedInt32Array:
	_search += 1
	_best[from] = 0
	_met[from] = _search
	var heap := PackedInt64Array([from])
	while not heap.is_empty():
		var top := heap[0]
		var tail := heap[-1]
		var size := heap.size()-1
		heap.resize(size)
		if size:
			var i := 0
			var c := 1
			while c<size:
				var child := heap[c]
				if c+1<size and heap[c+1]<child:
					c += 1
					child = heap[c]
				if child>=tail: break
				heap[i] = child
				i = c
				c = 2*i+1
			heap[i] = tail
		var n := top & 0xffff
		if _done[n]==_search: continue
		_done[n] = _search
		var cost := top>>16
		if cost>limit: break
		var paved := _road[n]
		if n!=from and (n==goal or (goal<0 and paved and not avoid.has(n))):
			var path := PackedInt32Array([n])
			while n!=from:
				n = _came[n]
				path.append(n)
			path.reverse()
			return path
		var u := n%N
		# Only the outermost three rows have to look where a step ends.
		var inner := u>2 and u<N-3 and n>=3*N and n<COUNT-3*N
		for j in 16:
			var m := n+_hop[j]
			if not inner:
				var a := u+_hop_x[j]
				if a<0 or a>=N or m<0 or m>=COUNT: continue
				# The border belongs to both sides. Only what both know may touch it.
				if (a==0 or a==N-1 or m<N or m>=COUNT-N) and not _road[m]: continue
			if _state[m]!=FREE or _done[m]==_search: continue
			if _barred[n] and _banned.has(edge_id(n,m)): continue
			if j&7>3:
				# A long step must not jump a corner.
				if _state[n+_half[j]]!=FREE or _state[n+_other[j]]!=FREE: continue
			var price := _noise[m]
			var both := paved and _road[m]
			var id := mini(n,m)*COUNT+maxi(n,m) if both else 0
			if both and _year.has(id): price = 150 if _inward and _fixed.get(id,-1)==Class.ARTERIAL else 38
			elif both and goal>=0: price += 160 # No second road beside the first.
			else: price = price*_bias[j&7]/100
			var next: int = cost+STEP[j&7]*price/100
			if _met[m]==_search and next>=_best[m]: continue
			_met[m] = _search
			_best[m] = next
			_came[m] = n
			var item := (next<<16)|m
			var i := heap.size()
			heap.append(item)
			while i>0:
				var c := (i-1)>>1
				var above := heap[c]
				if above<=item: break
				heap[i] = above
				i = c
			heap[i] = item
	return PackedInt32Array()


func _lay(path: PackedInt32Array,year: int) -> void:
	for i in path.size()-1: _join(path[i],path[i+1],year)


# The lattice is coarse. Measure what it found, and look again where a stretch
# would scrape a column or a wall.
func _find(from: int,goal := -1,avoid := {},limit := SEARCHES) -> PackedInt32Array:
	for turn in 6:
		var path := _way(from,goal,avoid,limit)
		var sound := true
		for i in path.size()-1:
			if _year.has(edge_id(path[i],path[i+1])) or _clear(_pos[path[i]],_pos[path[i+1]],3.4): continue
			_banned[edge_id(path[i],path[i+1])] = true
			_barred[path[i]] = 1
			_barred[path[i+1]] = 1
			sound = false
		if sound: return path
	return PackedInt32Array()


# Ports on one side of the field. Both sides of an arterial read the same list,
# so an old street goes straight on across it.
static func ports(value: int,y: int,a: Vector2i,along_x: bool) -> PackedInt32Array:
	var h := hash([value,VERSION,y,a,along_x,"ports"])
	var result := PackedInt32Array([9+h%16,34+(h>>8)%20])
	if (h>>16)&1: result.remove_at((h>>17)&1)
	return result


# The oldest ways cross the whole field, from one arterial to another.
func _through() -> void:
	var sides := []
	for s in 4:
		var list := []
		var along := s<2
		var a := _at+(Vector2i(0,4*(s&1)) if along else Vector2i(4*(s&1),0))
		for p in ports(_city.plan.volume.data.world_seed,level,a,along):
			var n := (64*(s&1))*N+p if along else p*N+64*(s&1)
			if _road[n] and _state[n]==FREE: list.append(n)
		list.append_array(_behind[s])
		sides.append(list)
	var year := 2
	_inward = true # Not round the block along the arterials.
	var pairs := [[0,1],[2,3],[0,3],[1,2],[0,2],[1,3]]
	for j in pairs.size():
		var a: Array = sides[pairs[j][0]]
		var b: Array = sides[pairs[j][1]]
		if a.is_empty() or b.is_empty(): continue
		var odds: int = [900,900,420,420,260,260][j] if kind==Kind.OLD else [430,430,160,160,90,90][j]
		var h := hash([_seed,j,"through"])
		if h&1023>=odds: continue
		var path := _find(a[(h>>10)%a.size()],b[(h>>14)%b.size()],{},60000)
		if path.is_empty(): continue
		_lay(path,year)
		year += 1
	_inward = false


# The lifts of the main columns let a vehicle out on any side that has a deck.
# Every landing keeps a straight way out, and a street begins there.
func _landings() -> void:
	for k in range(1,5):
		for i in range(1,5):
			var post = _city.plan.volume.cores.get(cell+Vector2i(i,k))
			if not post: continue
			for q in QUARTERS:
				var bay := _bays[Vector2i(i+mini(q.x,0),k+mini(q.y,0))]
				if not bay.open or not post.seats.has(bay.key): continue
				var d := Vector2(q).normalized()
				_lead((Vector2(i,k)-Vector2.ONE*.5)*BAY+d*LANDING,d,Class.ALLEY)
	# Slip roads of a highway end on a deck in the same way, for faster traffic.
	for section in _city.plan.volume.trunks.sections:
		var line = section.line
		if not line.link or line.passes.is_empty() or line.passes[0].level!=level: continue
		var foot: Vector3 = line.points[-1]+section.shift
		var way: Vector3 = foot-line.points[-3]-section.shift
		_lead(Vector2(foot.x,foot.z)-origin,Vector2(way.x,way.z).normalized(),Class.LANE)

	for way in _city.viaducts.ways.list:
		if not way.ramp or way.level!=level: continue
		var foot: Vector3 = way.points[-1]
		var d: Vector3 = foot-way.points[-2]
		_lead(Vector2(foot.x,foot.z)-origin,Vector2(d.x,d.z).normalized(),Class.LANE)
	# People come up from below as well.
	for s in _city.viaducts.metro.stations:
		if s.level!=level: continue
		for way: Vector2 in s.exits():
			var top: Vector3 = s.to(way.x*s.HEAD,way.y*s.MIDDLE)
			_lead(Vector2(top.x,top.z)-origin,Vector2(s.along.x,s.along.z)*way.x,Class.ALLEY)


# A straight way from `at` to the first good node ahead, and a want there.
func _lead(at: Vector2,d: Vector2,rank: int) -> void:
	if not _inside(at) or not _bay(at).open: return
	var goal := at+d*22.
	var c := Vector2i((goal/CELL).round())
	var near := []
	for v in range(maxi(0,c.y-3),mini(N,c.y+4)):
		for u in range(maxi(0,c.x-3),mini(N,c.x+4)):
			var n := v*N+u
			if _state[n]==FREE and (_pos[n]-at).dot(d)>9. and not ((u%64==0 or v%64==0) and not _road[n]): near.append([_pos[n].distance_squared_to(goal),n])
	near.sort()
	for one: Array in near:
		var to := _pos[one[1]]
		var way := box((at+to)*.5,(to-at).normalized(),Vector2(at.distance_to(to)*.5,HALF[rank]+.6))
		if _stops.has(one[1]) or not _rects.all(func(r: Rect2) -> bool: return apart(way,_ring(r),0.)): continue
		_yards.append(way)
		_stops[one[1]] = PackedVector2Array([at,to])
		_ranks[one[1]] = rank
		_wants.append([5,one[1],12,-1])
		return


# Doors, stairs, ramps and plots that need a street, in the order they came.
func _wanted() -> void:
	_landings()
	for k in 5:
		for i in 5:
			var bay := _bays[Vector2i(i,k)]
			if not bay.open: continue
			var middle := Vector2(i,k)*BAY
			for stair: Vector2 in _city.grown.stairs.get(bay.key,[]):
				var p := stair-origin
				if _inside(p): _want(p+(middle-p).sign()*24.,8,5)
			for site in _city.sites_at.get(bay.key,[]):
				if not _inside(_flat(site.bounds).get_center()): continue
				_want(Vector2(site.tap.x,site.tap.z)-origin,10+hash([_seed,_at+Vector2i(i,k),Vector2i(site.tap.x-origin.x,site.tap.z-origin.y)])%20,6)
	# Plots without a plan, by dart throwing on a coarse lattice.
	var pitch := 3 if kind==Kind.OLD else 4
	for v in range(2,N-2,pitch):
		for u in range(2,N-2,pitch):
			var h := hash([_seed,u,v,"plot"])
			if (h&255)>(235 if kind==Kind.OLD else 190): continue
			var n := (v+(h>>8)%3-1)*N+u+(h>>10)%3-1
			if _state[n]!=FREE or _road[n]: continue
			var p := _pos[n]
			var rim := minf(minf(p.x,SPAN-p.x),minf(p.y,SPAN-p.y))
			_wants.append([20+roundi(rim*.22)+(h>>12)%90,n,1,-1])
	_wants.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0] or (a[0]==b[0] and a[1]<b[1]))


func _want(p: Vector2,year: int,weight: int) -> void:
	if p.x<0. or p.y<0. or p.x>SPAN or p.y>SPAN: return
	var c := Vector2i((p/CELL).round())
	var best := -1
	var near := INF
	for v in range(maxi(0,c.y-3),mini(N,c.y+4)):
		for u in range(maxi(0,c.x-3),mini(N,c.x+4)):
			var n := v*N+u
			if _state[n]!=FREE or ((u%64==0 or v%64==0) and not _road[n]): continue
			var d := _pos[n].distance_squared_to(p)
			if d<near:
				near = d
				best = n
	if best>=0: _wants.append([year,best,weight,-1])


func _grow() -> void:
	for w: Array in _wants:
		demands += 1
		var n: int = w[1]
		var goal: int = w[3]
		var path := PackedInt32Array()
		if goal==-1 and (_road[n] or (w[2]==1 and _beside(n))):
			served += 1
			continue
		if goal==-2: path = _find(n,-1,_street(n))
		else: path = _find(n,goal,{},SEARCHES if goal<0 else 40000)
		if path.is_empty():
			missed.append(_pos[n]+origin)
			continue
		served += 1
		_lay(path,w[0])


# A plot that already lies on a road needs no new one.
func _beside(n: int) -> bool:
	for v in range(maxi(0,n/N-1),mini(N,n/N+2)):
		for u in range(maxi(0,n%N-1),mini(N,n%N+2)):
			if _road[v*N+u]: return true
	return false


# Nodes of the planned street that a junction lies on.
func _street(n: int) -> Dictionary:
	var found := {n:true}
	var queue := [n]
	while not queue.is_empty():
		var a: int = queue.pop_back()
		for b in _links.get(a,PackedInt32Array()):
			if found.has(b) or _fixed.get(edge_id(a,b),-1)<Class.STREET: continue
			found[b] = true
			queue.append(b)
	return found


# Pieces that grew apart meet wherever there is a way between them.
func _unite() -> void:
	var group: Dictionary[int,int] = {}
	var starts := _links.keys()
	starts.append_array(_mouths)
	starts.sort()
	var parts: Array[Dictionary] = []
	for n: int in starts:
		if group.has(n): continue
		var part := {n:true}
		var queue := [n]
		while not queue.is_empty():
			for b in _links.get(queue.pop_back(),PackedInt32Array()):
				if part.has(b): continue
				part[b] = true
				queue.append(b)
		for b: int in part: group[b] = parts.size()
		parts.append(part)
	var alone: Array[int] = []
	alone.assign(range(parts.size()))
	alone.sort_custom(func(a: int,b: int) -> bool: return parts[a].size()<parts[b].size() or (parts[a].size()==parts[b].size() and a<b))
	for i in alone.slice(0,-1):
		var part := parts[i]
		var nodes := part.keys()
		nodes.sort()
		var path := PackedInt32Array()
		for n: int in [nodes[0],nodes[nodes.size()/2],nodes[-1]]:
			if _state[n]!=FREE: continue
			path = _find(n,-1,part,60000)
			if not path.is_empty(): break
		if path.is_empty(): continue
		_lay(path,300)
		var into := group[path[-1]]
		var home := parts[into]
		# The new way is a street as well. A later piece may end anywhere on it.
		for n in path: part[n] = true
		for n: int in part:
			home[n] = true
			group[n] = into


# People cut through where the way round is long. Every second dead end stays.
func _loops() -> void:
	var ends := []
	for n in _links:
		if _links[n].size()==1 and n%N%64 and n/N%64 and _state[n]==FREE and not _gates.has(n): ends.append(n)
	ends.sort()
	for n: int in ends:
		if _links[n].size()!=1: continue
		var h := hash([_seed,n,"loop"])
		if h&1023>560: continue
		# Everything within a short walk already is near enough.
		var around: Dictionary[int,int] = {n:0}
		var queue := PackedInt32Array([n])
		var head := 0
		while head<queue.size():
			var a := queue[head]
			head += 1
			var far := around[a]+1
			if far>17: break
			for b in _links[a]:
				if around.has(b): continue
				around[b] = far
				queue.append(b)
		var path := _find(n,-1,around,1500)
		if path.size()>1: _lay(path,400+(h>>12)%60)


# --- Classes and lines ----------------------------------------------------

# Follow everybody to the nearest arterial. The more people share a stretch,
# the wider it was made.
func _classify() -> void:
	for n in _links:
		var l := _links[n]
		l.sort()
		_links[n] = l
	var seen: Dictionary[int,bool] = {}
	var parent: Dictionary[int,int] = {}
	var queue := PackedInt32Array()
	for e in _fixed: if _fixed[e]==Class.ARTERIAL: for n: int in [e/COUNT,e%COUNT]: queue.append(n)
	queue.append_array(_mouths)
	queue.sort()
	var order := PackedInt32Array()
	for n in queue:
		if seen.has(n): continue
		seen[n] = true
		order.append(n)
	var head := 0
	while head<order.size():
		var n := order[head]
		head += 1
		for m in _links.get(n,PackedInt32Array()):
			if seen.has(m): continue
			seen[m] = true
			parent[m] = n
			order.append(m)
	var load: Dictionary[int,int] = {}
	for w: Array in _wants:
		var n: int = w[1]
		if not _road[n]:
			for v in range(maxi(0,n/N-1),mini(N,n/N+2)):
				for u in range(maxi(0,n%N-1),mini(N,n%N+2)):
					if not _road[n] and _road[v*N+u]: n = v*N+u
		load[n] = load.get(n,0)+int(w[2])
	var flow: Dictionary[int,int] = {}
	for i in range(order.size()-1,-1,-1):
		var n := order[i]
		if not parent.has(n): continue
		var f: int = load.get(n,0)
		load[parent[n]] = load.get(parent[n],0)+f
		flow[edge_id(n,parent[n])] = f
	# Chains between junctions share one class, the busiest of their parts.
	var used := {}
	var starts := _links.keys()
	starts.sort()
	for turn in 2:
		for n: int in starts:
			if turn==0 and _links[n].size()==2 and not _turns(n): continue
			for m in _links[n]:
				if used.has(edge_id(n,m)): continue
				var chain := PackedInt32Array([n])
				var a := n
				var b := m
				var busy := 0
				var year := 0
				while true:
					var e := edge_id(a,b)
					used[e] = true
					busy = maxi(busy,flow.get(e,0))
					year = maxi(year,_year[e])
					chain.append(b)
					if _links[b].size()!=2 or _turns(b) or b==n: break
					var c := _links[b][0] if _links[b][0]!=a else _links[b][1]
					a = b
					b = c
				_trace(chain,busy,year)
	for n in _stops:
		if not _links.has(n): continue
		var road := Road.new()
		road.rank = _ranks[n]
		road.half = HALF[road.rank]
		road.year = 5
		road.flow = 12
		road.name = hash([n,"landing"])
		road.ends = Vector2i(COUNT+n,n)
		road.line = _stops[n]
		roads.append(road)


# Classes meet here, even without a third road.
func _turns(n: int) -> bool:
	if _stops.has(n): return true
	var l := _links[n]
	if l.size()!=2: return true
	var a := edge_id(n,l[0])
	var b := edge_id(n,l[1])
	return _fixed.get(a,-1)!=_fixed.get(b,-1) or _given.has(a)!=_given.has(b)


func _trace(chain: PackedInt32Array,busy: int,year: int) -> void:
	var road := Road.new()
	var first := edge_id(chain[0],chain[1])
	var fixed: int = _fixed.get(first,-1)
	road.year = year
	road.flow = busy
	road.given = _given.has(first)
	road.rank = fixed
	if fixed<0:
		if year<20 and year>1 and busy<30: road.rank = Class.LANE
		elif busy>=34: road.rank = Class.STREET
		elif busy>=12: road.rank = Class.LANE
		elif busy>=3: road.rank = Class.ALLEY
		else: road.rank = Class.WALK
	road.half = HALF[road.rank]
	road.name = hash([chain[0],chain[1],chain[-1]])
	road.ends = Vector2i(chain[0],chain[-1])
	var line := PackedVector2Array()
	for n in chain: line.append(_pos[n])
	if fixed<0:
		line = _simplify(line,6.5,road.half+1.5)
		for turn in 3: line = _chaikin(line)
		# Busy or not, a road is never wider than the place it goes through.
		var room := _room(line)
		if room<1.6: road.rank = Class.PASSAGE
		if road.rank==Class.PASSAGE: road.half = HALF[Class.PASSAGE]
		elif road.rank<Class.WALK: road.half = clampf(room-.8,1.5,road.half)
	road.line = line
	roads.append(road)


func _simplify(p: PackedVector2Array,slack: float,room: float) -> PackedVector2Array:
	if p.size()<3: return p
	var far := 0.
	var at := 1
	for i in range(1,p.size()-1):
		var d := p[i].distance_to(Geometry2D.get_closest_point_to_segment(p[i],p[0],p[-1]))
		if d>far:
			far = d
			at = i
	if far<=slack and _clear(p[0],p[-1],room): return PackedVector2Array([p[0],p[-1]])
	var result := _simplify(p.slice(0,at+1),slack,room)
	result.remove_at(result.size()-1)
	result.append_array(_simplify(p.slice(at),slack,room))
	return result


static func _chaikin(p: PackedVector2Array) -> PackedVector2Array:
	if p.size()<3: return p
	var r := PackedVector2Array([p[0]])
	for i in p.size()-1:
		# Round the corners only, up to 14 m from each.
		var cut := minf(.3,14./maxf(1.,p[i].distance_to(p[i+1])))
		if i>0: r.append(p[i].lerp(p[i+1],cut))
		if i<p.size()-2: r.append(p[i].lerp(p[i+1],1.-cut))
	r.append(p[-1])
	return r


static func _gap(r: Rect2,a: Vector2,b: Vector2) -> float:
	if r.has_point(a) or r.has_point(b): return 0.
	var best := INF
	var c := _ring(r)
	for i in 4:
		if Geometry2D.segment_intersects_segment(a,b,c[i],c[(i+1)%4])!=null: return 0.
		best = minf(best,c[i].distance_to(Geometry2D.get_closest_point_to_segment(c[i],a,b)))
	best = minf(best,(a-a.clamp(r.position,r.end)).length())
	return minf(best,(b-b.clamp(r.position,r.end)).length())


func _room(line: PackedVector2Array) -> float:
	var best := 20.
	for i in line.size()-1:
		var area := Rect2(line[i],Vector2.ZERO).expand(line[i+1]).grow(20.)
		for post: Array in _posts:
			if post[1]<0.: best = minf(best,Geometry2D.get_closest_point_to_segment(post[0],line[i],line[i+1]).distance_to(post[0])-72.)
			elif area.intersects(Rect2(post[0],Vector2.ZERO).grow(post[1]*.5)): best = minf(best,_gap(Rect2(post[0],Vector2.ZERO).grow(post[1]*.5),line[i],line[i+1]))
		for r in _rects: if area.intersects(r): best = minf(best,_gap(r,line[i],line[i+1]))
	return best


# No shortcut may brush a column or a building.
func _clear(a: Vector2,b: Vector2,room: float) -> bool:
	var area := Rect2(a,Vector2.ZERO).expand(b).grow(room)
	for post: Array in _posts:
		var r := Rect2(post[0],Vector2.ZERO).grow(72. if post[1]<0. else post[1]*.5)
		if not area.intersects(r): continue
		if post[1]<0.:
			if Geometry2D.get_closest_point_to_segment(post[0],a,b).distance_to(post[0])<72.+room: return false
		elif _gap(r,a,b)<room: return false
	for r in _rects: if area.intersects(r) and _gap(r,a,b)<room: return false
	return true


# --- Small houses ---------------------------------------------------------

static func apart(a: PackedVector2Array,b: PackedVector2Array,gap: float) -> bool:
	for shape: PackedVector2Array in [a,b]:
		for i in shape.size():
			var axis := (shape[(i+1)%shape.size()]-shape[i]).normalized()
			axis = Vector2(-axis.y,axis.x)
			var p := Vector2(INF,-INF)
			var q := Vector2(INF,-INF)
			for v in a:
				var t := v.dot(axis)
				p = Vector2(minf(p.x,t),maxf(p.y,t))
			for v in b:
				var t := v.dot(axis)
				q = Vector2(minf(q.x,t),maxf(q.y,t))
			if p.x>=q.y+gap or q.x>=p.y+gap: return true
	return false


static func _cells(r: Rect2) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var a := Vector2i((r.position/32.).floor())
	var b := Vector2i((r.end/32.).floor())
	for v in range(a.y,b.y+1): for u in range(a.x,b.x+1): result.append(Vector2i(u,v))
	return result


static func bounds(p: PackedVector2Array) -> Rect2:
	var r := Rect2(p[0],Vector2.ZERO)
	for q in p: r = r.expand(q)
	return r


# A shape with its bounds, and its sides once somebody asks for them. The cells
# it touches share the entry.
static func _enter(all: Dictionary,shape: PackedVector2Array) -> void:
	var r := bounds(shape)
	var entry := [r,shape,null,null]
	for c in _cells(r.grow(1.)):
		if not all.has(c): all[c] = []
		all[c].append(entry)


func _solid(shape: PackedVector2Array) -> void: _enter(_grid,shape)


# Directions across the sides of a shape, and from where to where it reaches
# along each of them.
static func _sides(shape: PackedVector2Array) -> Array[PackedVector2Array]:
	var axes := PackedVector2Array()
	var spans := PackedVector2Array()
	if shape.size()==4:
		var a := shape[0]
		var b := shape[1]
		var c := shape[2]
		var d := shape[3]
		for side: Vector2 in [b-a,c-b,d-c,a-d]:
			side = side.normalized()
			var axis := Vector2(-side.y,side.x)
			var p := a.dot(axis)
			var q := b.dot(axis)
			var r := c.dot(axis)
			var s := d.dot(axis)
			axes.append(axis)
			spans.append(Vector2(minf(minf(p,q),minf(r,s)),maxf(maxf(p,q),maxf(r,s))))
		return [axes,spans]
	for i in shape.size():
		var side := (shape[(i+1)%shape.size()]-shape[i]).normalized()
		var axis := Vector2(-side.y,side.x)
		var low := INF
		var high := -INF
		for v in shape:
			var t := v.dot(axis)
			low = minf(low,t)
			high = maxf(high,t)
		axes.append(axis)
		spans.append(Vector2(low,high))
	return [axes,spans]


# Whether a shape lies wholly beyond one side of the one whose sides these are.
# apart() asks this for both, one after the other.
static func _beyond(axes: PackedVector2Array,spans: PackedVector2Array,shape: PackedVector2Array,gap: float) -> bool:
	if shape.size()==4:
		var a := shape[0]
		var b := shape[1]
		var c := shape[2]
		var d := shape[3]
		for i in axes.size():
			var axis := axes[i]
			var p := a.dot(axis)
			var q := b.dot(axis)
			var r := c.dot(axis)
			var s := d.dot(axis)
			var span := spans[i]
			if span.x>=maxf(maxf(p,q),maxf(r,s))+gap or minf(minf(p,q),minf(r,s))>=span.y+gap: return true
		return false
	for i in axes.size():
		var axis := axes[i]
		var low := INF
		var high := -INF
		for v in shape:
			var t := v.dot(axis)
			low = minf(low,t)
			high = maxf(high,t)
		if spans[i].x>=high+gap or low>=spans[i].y+gap: return true
	return false


# apart() for an entry of the cells, which keeps its sides for the next one. So
# does the caller, in `sides`, which is empty as long as nobody needed them.
static func _off(sides: Array[PackedVector2Array],shape: PackedVector2Array,entry: Array,gap: float) -> bool:
	if entry[2]==null:
		var own := _sides(entry[1])
		entry[2] = own[0]
		entry[3] = own[1]
	if _beyond(entry[2],entry[3],shape,gap): return true
	if sides.is_empty(): sides.append_array(_sides(shape))
	return _beyond(sides[0],sides[1],entry[1],gap)


# Whether something in the same cells comes nearer than `gap`. Far things are
# told by their bounds, with room for a corner that points at the other.
func _meets(cells: Array[Vector2i],all: Dictionary,shape: PackedVector2Array,r: Rect2,gap: float,sides: Array[PackedVector2Array] = []) -> bool:
	var reach := r.grow(maxf(0.,gap)*1.42+.01)
	for c in cells:
		for other: Array in all.get(c,EMPTY):
			if not reach.intersects(other[0]) or _off(sides,shape,other,gap): continue
			_hit = other
			_hit_gap = gap
			return true
	return false


const EMPTY := []


func _frontage() -> void:
	for r in _rects: _solid(_ring(r))
	for yard in _yards: _solid(yard)
	for post: Array in _posts:
		if post[1]>0.:
			_solid(_ring(Rect2(post[0],Vector2.ZERO).grow(post[1]*.5+3.)))
			continue
		var ring := PackedVector2Array()
		for i in 16: ring.append(post[0]+Vector2.from_angle(TAU*i/16.)*76.)
		_solid(ring)
	for road in roads:
		for i in road.line.size()-1:
			var a := road.line[i]
			var b := road.line[i+1]
			if a.distance_to(b)<.01: continue
			# The ends are round.
			var way := (b-a).normalized()*road.half*.8
			if i==0: a -= way
			if i==road.line.size()-2: b += way
			_enter(_pieces,box((a+b)*.5,(b-a).normalized(),Vector2(a.distance_to(b)*.5,road.half+.45)))
	for house in _walls:
		var at := house.center
		for step in 10:
			# Further in, where the way round leaves the old street.
			house.center = at-house.front*(step%5)*4.
			if step==5: house.half *= .7
			var floors := _fits(house.center,house.front,house.half,house.floors)
			house.floors = _floors # Also for the next try.
			if not floors: continue
			houses.append(house)
			_solid(house.corners())
			break
	_open_yards()
	var order := range(roads.size())
	order.sort_custom(func(a: int,b: int) -> bool: return roads[a].rank<roads[b].rank or (roads[a].rank==roads[b].rank and a<b))
	var density := .96 if kind==Kind.OLD else .8
	var rng := RandomNumberGenerator.new()
	for row in 2: # A second row stands behind the first where there is room.
		for index: int in order:
			var road := roads[index]
			if road.rank==Class.PASSAGE or (row and road.rank>=Class.WALK): continue
			var length := 0.
			for i in road.line.size()-1: length += road.line[i].distance_to(road.line[i+1])
			var wide := 1.25 if road.rank<=Class.STREET else 1.
			for side: float in [-1.,1.]:
				rng.seed = hash([_seed,road.name,side,row,"front"])
				var s := 5.
				var count := 0
				while s<length-4.:
					var w := rng.randf_range(6.5,13.5)*wide
					var d := rng.randf_range(8.,15.)*(1.2 if road.rank<=Class.STREET else 1.)
					var gap := rng.randf_range(.3,1.4) if rng.randf()<.8 else rng.randf_range(3.,7.)
					var skip := rng.randf()>density
					var floors := rng.randi_range(1,3 if road.rank>=Class.ALLEY else 5)
					var at := along(road.line,s+w*.5)
					var out := Vector2(-at[1].y,at[1].x)*side
					var placed := false
					count += 1
					if not skip:
						for shrink: float in [1.,.72,.5]:
							var half := Vector2(w*(.6+.4*shrink),maxf(d*shrink,4.8))*.5
							var center: Vector2 = at[0]+out*(road.half+FRONT[road.rank]+half.y+row*SECOND+rng.randf()*.8)
							var allowed := _fits(center,-out,half,floors)
							if not allowed: continue
							var house := House.new()
							house.half = half
							house.front = -out
							house.center = center
							house.floors = allowed
							house.rank = road.rank
							house.row = row
							house.road = road
							house.s = s+w*.5
							house.side = side
							house.name = hash([_seed,road.name,side,row,count])
							houses.append(house)
							_solid(house.corners())
							placed = true
							break
					s += w+gap if placed or skip else 4.


# In a few places the first houses stood back from the lane, and what they left
# free stayed free. The houses around it face it.
func _open_yards() -> void:
	var limit := roundi(YARDS[kind]*_span.get_area()/(SPAN*SPAN))
	var order: Array[Vector2i] = []
	for i in roads.size():
		if not roads[i].given and roads[i].rank in [Class.LANE,Class.ALLEY]: order.append(Vector2i(hash([_seed,roads[i].name,"yard"])&0x3fffffff,i))
	order.sort()
	var rng := RandomNumberGenerator.new()
	for one in order:
		if yards.size()>=limit: return
		var road := roads[one.y]
		var length := 0.
		for i in road.line.size()-1: length += road.line[i].distance_to(road.line[i+1])
		rng.seed = one.x
		var size := Vector2(rng.randf_range(8.5,13.),rng.randf_range(6.5,10.))
		var hand := 1. if rng.randf()<.5 else -1.
		var found: Yard
		# Rather on a corner than halfway.
		for s: float in [size.x+5.,length-size.x-5.,length*.5]:
			if s<size.x or s>length-size.x or found: continue
			for side: float in [hand,-hand]:
				var at := along(road.line,s)
				var out := Vector2(-at[1].y,at[1].x)*side
				var yard := Yard.new()
				yard.half = size
				yard.front = -out
				yard.center = at[0]+out*(road.half+.5+size.y)
				if yards.any(func(other: Yard) -> bool: return other.center.distance_to(yard.center)<APART) or not _level(yard): continue
				found = yard
				break
		if not found: continue
		found.name = hash([_seed,road.name,"yard"])
		found.use = rng.randi_range(0,2)
		yards.append(found)
		_enter(_pieces,found.corners())
		_around(found,road.rank,rng)
		# One in the middle, or in the corners at the back.
		for i in [1,1,2][found.use]:
			var p := found.center
			if found.use: p += found.front.orthogonal()*[.72,-.72][i]*found.half.x-found.front*.62*found.half.y
			trees.append(Vector3(p.x,rng.randf_range(7.,8.6) if found.use==0 else rng.randf_range(4.8,6.2),p.y))


# Whether all of it lies open. A house on it would have to fit as well.
func _level(yard: Yard) -> bool:
	if not _fits(yard.center,yard.front,yard.half,2): return false
	var a := yard.front.orthogonal()*yard.half.x
	var b := yard.front*yard.half.y
	for q: Vector2 in [Vector2.ZERO,Vector2(-1,0),Vector2(1,0),Vector2(0,-1),Vector2(0,1)]:
		var p := yard.center+a*q.x+b*q.y
		if _plots[clampi(roundi(p.y/CELL),0,N-1)*N+clampi(roundi(p.x/CELL),0,N-1)]!=FREE: return false
	return true


func _around(yard: Yard,rank: int,rng: RandomNumberGenerator) -> void:
	var across := yard.front.orthogonal()
	var count := 0
	for out: Vector2 in [-yard.front,across,-across]:
		var deep := yard.half.y if out==-yard.front else yard.half.x
		var wide := yard.half.x if out==-yard.front else yard.half.y
		var way := out.orthogonal()
		var s := -wide
		while s<wide-3.:
			var w := rng.randf_range(6.4,11.)
			var d := rng.randf_range(7.5,12.)
			var floors := rng.randi_range(1,3)
			var placed := false
			count += 1
			for shrink: float in [1.,.75]:
				var house := House.new()
				house.half = Vector2(w*shrink,d*shrink)*.5
				house.front = -out
				house.center = yard.center+out*(deep+.5+house.half.y)+way*(s+w*.5)
				house.floors = _fits(house.center,house.front,house.half,floors)
				if not house.floors: continue
				house.rank = rank
				house.name = hash([yard.name,count])
				houses.append(house)
				_solid(house.corners())
				placed = true
				break
			s += w+rng.randf_range(.3,1.2) if placed else 3.


# Behind the rows somebody added a shed or a small house, set like the nearest
# one. The rest are courts, a few with a tree.
func _courts() -> void:
	var near := {}
	for house in houses:
		var c := Vector2i((house.center/32.).floor())
		if not near.has(c): near[c] = []
		near[c].append(house)
	var rng := RandomNumberGenerator.new()
	var open: Array[Vector2] = []
	for n in COUNT:
		if _state[n]!=FREE or _road[n]: continue
		rng.seed = hash([_seed,n,"court"])
		var at := _pos[n]+Vector2(rng.randf_range(-5.,5.),rng.randf_range(-5.,5.))
		var best: House
		var c := Vector2i((at/32.).floor())
		for v in range(c.y-1,c.y+2):
			for u in range(c.x-1,c.x+2):
				for house: House in near.get(Vector2i(u,v),[]):
					if not best or house.center.distance_squared_to(at)<best.center.distance_squared_to(at): best = house
		if not best: continue
		if rng.randf()>(.78 if kind==Kind.OLD else .4):
			open.append(at)
			continue
		var house := House.new()
		house.front = best.front.rotated(rng.randf_range(-.09,.09))*(1. if rng.randf()<.5 else -1.)
		if rng.randf()<.3: house.front = house.front.orthogonal()
		house.center = at
		house.floors = 1 if rng.randf()<.6 else 2
		house.rank = Class.PASSAGE
		house.row = 2
		house.name = hash([_seed,n,"back"])
		var size := Vector2(rng.randf_range(5.5,10.5),rng.randf_range(5.,8.5))*.5
		var placed := false
		for shrink: float in [1.,.75]:
			house.half = size*shrink
			var floors := _fits(house.center,house.front,house.half,house.floors)
			house.floors = _floors # Also for the next try.
			if not floors: continue
			houses.append(house)
			_solid(house.corners())
			placed = true
			break
		if not placed: open.append(at)
	# See street_infill.gd for the place of the door.
	for house in houses:
		var step := box(house.center+house.front.orthogonal()*house.half.x*DOOR+house.front*(house.half.y+.675),house.front,Vector2(.625,.75))
		var r := bounds(step)
		house.free = not _meets(_cells(r.grow(1.)),_grid,step,r,0.)
	for at in open:
		var h := hash([_seed,Vector2i(at),"tree"])
		if h&255<150 and _vacant(at,2.2):
			trees.append(Vector3(at.x,4.5+(h>>8)%50*.09,at.y))
			_solid(_ring(Rect2(at,Vector2.ZERO).grow(1.)))


# Power came to these streets on poles along one side of them.
func _wires() -> void:
	var tall := {} # Whatever a wire would run into, by cell.
	for house in houses: if house.floors>1: _enter(tall,house.corners())
	for r in _rects: _enter(tall,_ring(r))
	var spans: Array[Rect2] = []
	for road in roads: spans.append(bounds(road.line).grow(road.half+.1))
	for road in roads:
		if road.given or road.rank<Class.LANE or road.rank>Class.ALLEY: continue
		var length := 0.
		for i in road.line.size()-1: length += road.line[i].distance_to(road.line[i+1])
		var h := hash([_seed,road.name,"poles"])
		var side := 1. if h&1 else -1.
		var before: Pole
		var s := 6.+(h>>1)%8
		var last := s
		while s<length-5.:
			var spot := along(road.line,s)
			var out := Vector2(-spot[1].y,spot[1].x)*side
			var at := spot[0]+out*(road.half+.42)
			if not _vacant(at,.3) or _driven(at,spans):
				s += 3.
				continue
			var pole := Pole.new()
			pole.at = at
			pole.out = out
			pole.name = hash([_seed,road.name,poles.size()])
			pole.tall = 7.6+posmod(pole.name,5)*.28
			poles.append(pole)
			if before and s-last<48. and _airy(before.at,at,tall):
				before.next = at
				before.beyond = pole.tall
			before = pole
			last = s
			s += 25.+posmod(pole.name>>8,7)


# On the way of any road, also where two pieces of it meet.
func _driven(at: Vector2,spans: Array[Rect2]) -> bool:
	for i in roads.size():
		if not spans[i].has_point(at): continue
		var line := roads[i].line
		for k in range(1,line.size()): if Geometry2D.get_closest_point_to_segment(at,line[k-1],line[k]).distance_to(at)<roads[i].half+.1: return true
	return false


# A wire goes straight, so on a sharp bend it may not cut through a house.
static func _airy(a: Vector2,b: Vector2,tall: Dictionary) -> bool:
	var reach := Rect2(a,Vector2.ZERO).expand(b).grow(.1)
	var wire := PackedVector2Array([a,b])
	for c in _cells(reach):
		for thing: Array in tall.get(c,EMPTY):
			if reach.intersects(thing[0]) and not Geometry2D.intersect_polyline_with_polygon(wire,thing[1]).is_empty(): return false
	return true


func _vacant(at: Vector2,room: float) -> bool:
	var shape := _ring(Rect2(at,Vector2.ZERO).grow(room))
	for p in shape: if not _inside(p): return false
	if _plots[clampi(roundi(at.y/CELL),0,N-1)*N+clampi(roundi(at.x/CELL),0,N-1)]!=FREE: return false
	var r := bounds(shape)
	var cells := _cells(r.grow(1.))
	if _meets(cells,_grid,shape,r,.05) or _meets(cells,_pieces,shape,r,-.5): return false
	var bay := _bay(at)
	return _city.edge_roads.near(bay.key).is_empty() or not _city.edge_roads.crosses(bay.key,Rect2(at+origin,Vector2.ZERO).grow(room+.5))


static func along(p: PackedVector2Array,s: float) -> Array[Vector2]:
	for i in p.size()-1:
		var d := p[i].distance_to(p[i+1])
		if s<=d or i==p.size()-2: return [p[i].lerp(p[i+1],minf(1.,s/d)),(p[i+1]-p[i])/d]
		s -= d
	return [p[-1],Vector2.RIGHT]


# How many storeys a house may have on a plot, up to `floors`, or 0 if something
# is in the way.
func _fits(center: Vector2,front: Vector2,half: Vector2,floors: int) -> int:
	_floors = floors
	var a := front.orthogonal()*half.x
	var b := front*half.y
	var shape := PackedVector2Array([center-a-b,center+a-b,center+a+b,center-a+b])
	var sides: Array[PackedVector2Array] = []
	# The next try is only a few metres on, so mostly the same thing is in its way.
	if _hit and not _off(sides,shape,_hit,_hit_gap): return 0
	for p in shape:
		if not _inside(p): return 0
		if _plots[clampi(roundi(p.y/CELL),0,N-1)*N+clampi(roundi(p.x/CELL),0,N-1)]!=FREE: return 0
	var r := bounds(shape)
	var cells := _cells(r.grow(1.))
	if _meets(cells,_grid,shape,r,.35,sides) or _meets(cells,_pieces,shape,r,0.,sides): return 0
	var bay := _bay(center)
	var limit := bay.room-1.
	var area := Rect2(r.position+origin,r.size)
	if _low_sky:
		if _city.viaducts.on_pier(area,level): return 0
		limit = minf(limit,_city.viaducts.ceiling(area,level)-1.)
	floors = mini(floors,floori(limit/STOREY))
	_floors = floors
	if floors<1: return 0
	return floors if _city.edge_roads.near(bay.key).is_empty() or not _city.edge_roads.crosses(bay.key,area.grow(1.)) else 0


# --- Ups and downs --------------------------------------------------------

const RISER := .15
const TREAD := .3
# Too low for anybody to end up inside of one.
const HIGHEST := 2.25
const RAMP := 10. # Metres for one up. Whatever drives gets up there.
const RAISED := {Class.ALLEY:700,Class.WALK:760} # In a thousand, where there is room.

# Debris of the site was levelled, not carried away, and whoever came first
# built on top. Alleys got ramps up there, walks got stairs. What drives a lot
# stayed down. Nothing moves in the plan: only one road, and the houses along
# it, stand higher than the deck. Both its ends come down again.
func _raise() -> void:
	var laid := {} # Strips of all roads by cell, with the road.
	var met := {} # How many roads end at a node.
	for road in roads:
		met[road.ends.x] = met.get(road.ends.x,0)+1
		if road.ends.y!=road.ends.x: met[road.ends.y] = met.get(road.ends.y,0)+1
		for i in range(1,road.line.size()):
			var a := road.line[i-1]
			var b := road.line[i]
			if a.distance_to(b)<.01: continue
			var strip := box((a+b)*.5,(b-a).normalized(),Vector2(a.distance_to(b)*.5+road.half*.5,road.half))
			var r := bounds(strip)
			var entry := [r,strip,null,null,road]
			for c in _cells(r.grow(1.)): laid.get_or_add(c,[]).append(entry)
	var along_it := {}
	for house in houses: if house.road and house.row==0: along_it.get_or_add(house.road,[]).append(house)
	# Large buildings keep the way to their door, and shafts the ground around them.
	var keep := []
	for bay: Bay in _bays.values():
		for site in _city.sites_at.get(bay.key,[]): keep.append([Vector2(site.tap.x,site.tap.z)-origin,Vector2(site.entry.x,site.entry.z)-origin,6.])
		for stair: Vector2 in _city.grown.stairs.get(bay.key,[]): keep.append([stair-origin,stair-origin,14.])
	for road in roads:
		if road.given or not RAISED.has(road.rank) or road.ends.x>=COUNT: continue
		var h := hash([_seed,road.name,"rise"])
		if posmod(h,1000)>=RAISED[road.rank]: continue
		_lift(road,h,laid,met,along_it.get(road,[]),keep)
	var spans := {}
	for road in roads: spans[road] = bounds(road.line)
	var risen := roads.filter(func(road: Road) -> bool: return not road.climb.is_empty())
	for pole in poles:
		for road: Road in risen:
			if not spans[road].grow(road.body()).has_point(pole.at): continue
			var at := beside(road.line,pole.at)
			if at.y<road.body(): pole.base = maxf(pole.base,road.height(at.x))
	var tops := {}
	for pole in poles: tops[pole.at] = pole.base
	for pole in poles: if pole.next.is_finite(): pole.beyond += tops.get(pole.next,0.)
	# The way to a house behind the first row is shut where the road went up.
	# Roads by cell, as far as a house may look for one.
	var close := {}
	for road in roads: for c in _cells(spans[road].grow(60.+road.half+1.)): close.get_or_add(c,[]).append(road)
	for house in houses:
		if house.row==0 or not house.free: continue
		var around: Array = close.get(Vector2i((house.center/32.).floor()),EMPTY)
		var about := Rect2(house.center,Vector2.ZERO).grow(60.)
		var beneath := false
		for road: Road in around:
			if road.climb.is_empty() or not about.grow(road.half).intersects(spans[road]): continue
			beneath = true
			break
		if not beneath: continue
		var best := INF
		var high := 0.
		for road: Road in around:
			if not Rect2(house.center,Vector2.ZERO).grow(minf(best,60.)+road.half).intersects(spans[road]): continue
			var at := beside(road.line,house.center)
			if at.y-road.half>=best: continue
			best = at.y-road.half
			high = road.height(at.x)
		if high>.3: house.free = false


# Metres along a line to the place nearest to `p`, and how far away that is.
static func beside(line: PackedVector2Array,p: Vector2) -> Vector2:
	var best := Vector2(0.,INF)
	var s := 0.
	for i in range(1,line.size()):
		var on := Geometry2D.get_closest_point_to_segment(p,line[i-1],line[i])
		var d := on.distance_to(p)
		if d<best.y: best = Vector2(s+on.distance_to(line[i-1]),d)
		s += line[i].distance_to(line[i-1])
	return best


# How far a street at p stands above its deck.
static func height_at(all: Array,p: Vector2) -> float:
	var high := 0.
	for road: Road in all:
		if road.climb.is_empty() or not road.area.grow(3.).has_point(p): continue
		var at := beside(road.line,p)
		if at.y<road.body(): high = maxf(high,road.height(at.x))
	return high


# --- Doors ----------------------------------------------------------------

## Where a wall as wide as this has its door, from its middle. Both leaves need
## room to slide away inside of it.
static func door(wide: float) -> float: return minf(wide*.5*DOOR,wide*.5-1.2)


# On which sides somebody can step out: a bit for the front, one for the side to
# the right of who looks at it, and on round the house. Four more tell where
# there is at least room to stand.
func _ways() -> void:
	var risen := roads.filter(func(road: Road) -> bool: return not road.climb.is_empty())
	var near := {}
	for road: Road in risen: for c in _cells(bounds(road.line).grow(road.half+4.)): near.get_or_add(c,[]).append(road)
	for house in houses:
		for side in 4:
			var out: Vector2 = [house.front,house.front.orthogonal(),-house.front,-house.front.orthogonal()][side]
			var half := Vector2(house.half.y,house.half.x) if side&1 else house.half
			var at := house.center+out.orthogonal()*door(half.x*2.)+out*half.y
			# A raised street has its houses level with it. Everybody else looks
			# at the wall below, unless it is no more than a step.
			if side or house.base==0.:
				if house.base>.15 or _sunk(near,at+out*.7): continue
			for deep: float in [1.4,1.]:
				var step := box(at+out*(deep*.5-.03),out,Vector2(.625,deep*.5))
				var r := bounds(step)
				if _meets(_cells(r.grow(1.)),_grid,step,r,0.): continue
				house.ways |= (1 if deep>1. else 16)<<side
				break
		# The front of one along a street was looked at before that was raised.
		if house.free: house.ways |= 1


# Whether a street stands above the deck there.
func _sunk(near: Dictionary,p: Vector2) -> bool:
	for road: Road in near.get(Vector2i((p/32.).floor()),EMPTY):
		var at := beside(road.line,p)
		if at.y<road.body()+.6 and road.height(at.x)>.3: return true
	return false


# Where people step out of a house, along its road.
static func _door(house: House) -> float:
	return beside(house.road.line,house.center+house.front.orthogonal()*house.half.x*DOOR+house.front*house.half.y).x


func _lift(road: Road,h: int,laid: Dictionary,met: Dictionary,own: Array,keep: Array) -> void:
	var length := 0.
	for i in range(1,road.line.size()): length += road.line[i].distance_to(road.line[i-1])
	var alone := Vector2i(1,1) # Whether nothing else meets it there.
	if road.ends.x==road.ends.y: return
	for end in 2: if met[road.ends[end]]>1: alone[end] = 0
	for end in 2: if _gates.has(road.ends[end]) or _stops.has(road.ends[end]): alone[end] = 0
	var mine := {}
	for house: House in own: mine[bounds(house.corners())] = true
	var from := road.clear.x+1.5
	var to := length-road.clear.y-1.5
	if alone.x: from = 0.
	if alone.y: to = length
	var stairs := road.rank==Class.WALK
	var rate := TREAD/RISER if stairs else RAMP
	var flat := 7. if stairs else 12.
	# The longest part with nothing in the way. A shorter one than `least` is no
	# use, so look at its far end first.
	var best := Vector2(0.,0.)
	var least := maxi(1,floori(flat+(.9 if stairs else 1.2)*rate*(1 if alone.x or alone.y else 2))-2)
	var count := floori(to-from+.01)
	if count<least: return
	var span := bounds(road.line).grow(road.half+20.)
	var near := keep.filter(func(way: Array) -> bool: return span.intersects(bounds(PackedVector2Array([way[0],way[1]])).grow(way[2]+1.)))
	var free_of := yards.filter(func(yard) -> bool: return span.intersects(bounds(yard.corners())))
	var start := 0
	while start+least<=count:
		var k := start+least
		while k>=start and _spare(road,from+k,length,laid,mine,near,free_of): k -= 1
		if k>=start:
			start = k+1
			continue
		k = start+least
		while k<count and _spare(road,from+k+1.,length,laid,mine,near,free_of): k += 1
		best = Vector2(from+start,from+k)
		least = k-start+1
		start = k+2
	if to-best.y<1.01: best.y = to
	var ends := Vector2i(int(alone.x and best.x==0.),int(alone.y and best.y==length))
	if ends.x and ends.y: ends.x = 0
	var room := best.y-best.x
	var flights := 1 if ends.x or ends.y else 2
	var tall := minf(minf(RISER*(8+(h>>10)%8),HIGHEST),(room-flat)/(flights*rate))
	tall = floorf(tall/RISER)*RISER
	if tall<(.9 if stairs else 1.2): return
	var doors := PackedFloat32Array()
	for house: House in own: if house.free: doors.append(_door(house))
	var up := best.x
	var down := best.y
	if not ends.x: up = _flight(best.x,best.y-flat,tall*rate,1.,doors if stairs else PackedFloat32Array())
	if not ends.y: down = _flight(best.y,best.x+flat,tall*rate,-1.,doors if stairs else PackedFloat32Array())
	if is_nan(up) or is_nan(down): return
	var climb := PackedVector2Array()
	if ends.x: climb.append(Vector2(0.,tall))
	else: climb.append_array([Vector2(up,0.),Vector2(up+tall*rate,tall)])
	if ends.y: climb.append(Vector2(length,tall))
	else: climb.append_array([Vector2(down-tall*rate,tall),Vector2(down,0.)])
	var last := climb.size()-(1 if ends.y else 2)
	if climb[last].x-climb[last-1].x<flat-1.: return
	# A long one goes up once more on the way.
	if stairs and climb[last].x-climb[last-1].x>24. and (ends.x or ends.y) and (h>>16)%3:
		var more := minf(RISER*(6+(h>>18)%5),HIGHEST-tall)
		var middle := (climb[last].x+climb[last-1].x-more*rate)*.5
		var next := _flight(middle,climb[last].x-6.,more*rate,1.,doors)
		if more>.6 and not is_nan(next):
			var high := tall+more
			if ends.y:
				climb.insert(last,Vector2(next,tall))
				climb.insert(last+1,Vector2(next+more*rate,high))
				climb[-1].y = high
			else:
				climb.insert(last,Vector2(next,high))
				climb.insert(last+1,Vector2(next+more*rate,tall))
				climb[0].y = high
	road.climb = climb
	road.stairs = stairs
	road.tip = ends.y-ends.x
	for house: House in own:
		var at := _door(house)
		house.base = road.height(at)
		# Not halfway up a flight. Rather a step down to the road than one up.
		if stairs and not house.free:
			for i in range(1,climb.size()):
				if at>climb[i-1].x and at<climb[i].x and climb[i].y!=climb[i-1].y: house.base = maxf(climb[i-1].y,climb[i].y)
		var face := house.center+house.front*house.half.y
		var reach := Vector2(INF,-INF)
		for x: float in [-1.,0.,1.]:
			var spot := beside(road.line,face+house.front.orthogonal()*house.half.x*x)
			reach = Vector2(minf(reach.x,spot.x),maxf(reach.y,spot.x))
			house.step = maxf(house.step,spot.y-road.body())
			house.level = house.level and is_equal_approx(road.height(spot.x),house.base)
		if house.base>.3: road.lined[int(house.side>0.)].append(reach)
	var line := road.line
	var s := climb[0].x
	while s<climb[-1].x:
		var spot := along(line,minf(s+1.,climb[-1].x))
		_solid(box(spot[0],spot[1],Vector2(1.,road.body())))
		s += 2.


# Where a flight begins so that no door opens on it, or NAN.
static func _flight(from: float,limit: float,run: float,way: float,doors: PackedFloat32Array) -> float:
	var s := from
	while (s+way*run-limit)*way<=0. and absf(s-from)<16.:
		var free := true
		for door in doors: if door>minf(s,s+way*run)-.8 and door<maxf(s,s+way*run)+.8: free = false
		if free: return s
		s += way*.5
	return NAN


# Whether the road could be higher here without burying anything.
func _spare(road: Road,s: float,length: float,laid: Dictionary,mine: Dictionary,keep: Array,open: Array) -> bool:
	var spot := along(road.line,s)
	var p := spot[0]
	var wide := road.body()
	# With what goes on behind the end of a dead one.
	var on := .6+(road.half if s<.6 or s>length-.6 else 0.)
	var shape := box(p,spot[1],Vector2(on,wide))
	for way: Array in keep: if Geometry2D.get_closest_point_to_segment(p,way[0],way[1]).distance_to(p)<way[2]+wide: return false
	for q in shape: if not _inside(q): return false
	if _plots[clampi(roundi(p.y/CELL),0,N-1)*N+clampi(roundi(p.x/CELL),0,N-1)]!=FREE: return false
	var bay := _bay(p)
	if not bay.open or bay.room<12.: return false
	var r := bounds(shape)
	var area := Rect2(r.position+origin,r.size)
	if _low_sky and (_city.viaducts.on_pier(area,level) or _city.viaducts.ceiling(area,level)<18.): return false
	if not _city.edge_roads.near(bay.key).is_empty() and _city.edge_roads.crosses(bay.key,area.grow(1.)): return false
	var reach := r.grow(1.)
	var sides: Array[PackedVector2Array] = []
	for c in _cells(reach):
		for one: Array in laid.get(c,EMPTY):
			if reach.intersects(one[0]) and one[4]!=road and not _off(sides,shape,one,.25): return false
		for one: Array in _grid.get(c,EMPTY):
			if reach.intersects(one[0]) and not mine.has(one[0]) and not _off(sides,shape,one,.1): return false
	for yard in open: if not apart(shape,yard.corners(),.3): return false
	return true


# Metres that the other roads at a junction take from the end of each one.
func _meetings() -> void:
	var meet := {}
	for road in roads:
		for end in 2:
			var n: int = road.ends[end]
			if not meet.has(n): meet[n] = []
			var way := (road.line[1]-road.line[0] if end==0 else road.line[-2]-road.line[-1]).normalized()
			meet[n].append([road,end,way])
	for n: int in meet:
		for one: Array in meet[n]:
			var road: Road = one[0]
			for other: Array in meet[n]:
				if one==other: continue
				var g: float = other[0].half
				var c: float = one[2].dot(other[2])
				var s := absf(one[2].cross(other[2]))
				var reach := sqrt(maxf(0.,g*g-road.half*road.half))
				if s>.12: reach = maxf(reach,(g+road.half*c)/s)
				elif c>0.: reach = 24.
				road.clear[one[1]] = maxf(road.clear[one[1]],minf(reach,24.))


func _finish() -> void:
	var place := Transform2D(0.,origin)
	for road in roads:
		road.line = place*road.line
		road.area = bounds(road.line).grow(road.half+.1)
		road.tone = posmod(hash([_seed,road.rank,"paving"]),3)
	walk = Walk.new(roads)
	for house in houses: house.center += origin
	for yard in yards: yard.center += origin
	for lot in lots: lot.at += origin
	for i in trees.size(): trees[i] += Vector3(origin.x,0,origin.y)
	for pole in poles:
		pole.at += origin
		pole.next += origin
	for k in 5:
		for i in 5:
			var part := Part.new()
			var bay := Rect2(Vector2(cell+Vector2i(i,k))*BAY,Vector2.ONE*BAY)
			parts[cell+Vector2i(i,k)] = part
			for road in roads: if road.area.intersects(bay): part.roads.append(road)
			for yard in yards: if bounds(yard.corners()).intersects(bay): part.yards.append(yard)
	for house in houses:
		var part := _part(house.center)
		if part: part.houses.append(house)
	for lot in lots:
		var part := _part(lot.at)
		if part: part.lots.append(lot)
	for pole in poles:
		var part := _part(pole.at)
		if part: part.poles.append(pole)
	for tree in trees:
		var part := _part(Vector2(tree.x,tree.z))
		if part: part.trees.append(tree)
	# Only what was built is kept.
	for list in [_pos,_state,_plots,_noise,_road,_bias,_posts,_rects,_yards,_links,_year,_fixed,_given,_banned,_barred,_hop,_hop_x,_half,_other,_mouths,_gates,_behind,_wants,_stops,_ranks,_walls,_grid,_pieces,_best,_came,_met,_done,_bays]: list.clear()
	_hit = []
	_city = null


func _part(p: Vector2) -> Part: return parts.get(Vector2i((p/BAY).floor()))


# One line for comparing two runs.
func digest() -> int:
	var parts := [kind,houses.size()]
	for r in roads: parts.append_array([r.rank,r.year,r.flow,r.half,r.line,r.climb])
	for h in houses: parts.append_array([h.center,h.front,h.half,h.floors,h.base])
	for p in poles: parts.append_array([p.at,p.next,p.tall,p.base])
	parts.append_array(trees)
	for y in yards: parts.append_array([y.center,y.front,y.half,y.use])
	return hash(parts)
