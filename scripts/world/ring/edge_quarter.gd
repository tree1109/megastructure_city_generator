extends RefCounted
## Use of a deck cut by the slanted or offset outline of its plate. Full bays
## follow the street grid. This one follows the edge: rows face the perimeter
## road and turn with it. Bays along the same stretch share one theme, and the
## room left by the cut decides what is built. Street nodes, sites and access
## are unchanged. Every slot is anchored to the world, never to the window.
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const City := Terrace.City
const V := Terrace.V
const Infill := preload("res://scripts/world/ring/street_infill.gd")
const UP := Vector3.UP
const FRONT := 36. # First building line, behind the perimeter road.
const CLEAR := 1.63 # From any kerb to a wall.
# Odd values, so that no slot on whole metres ends exactly on a limit. Two
# windows would round that differently.
const RIM := 3.13 # Around an open block.
const STRETCH := 900. # Length of edge sharing a theme.
const LANE := 6.
const STOREY := 3.8
const ATRIUM := 12. # Only low uses under a reserved atrium.

enum Use { LIVING, TRADE, FARM, WORKS }
const THEMES := ["斜街住宅","板緣市集","板緣農場","未完工區"]
enum Room { TIP, HALF, WIDE }
enum { HOUSE, SCHOOL, STALL, GREENHOUSE, BED, FRAME, STACK, PAD, MAST, CRANE, TANK, LOOKOUT }
const NAMES := ["斜街建築","學校","攤位","溫室","菜圃","未完工建築","建材堆","起降坪","天線","吊臂","水塔","觀景台"]

class Lot:
	var kind: int
	var frame: Transform3D # Middle of its foot. Z points to the street.
	var size: Vector3
	var style := 0
	var floors := 1
	var variant := 0
	var area: Rect2 # Along the edge and behind it.
	var name := 0 # Of a house, the same in every window.

var key: Vector3i
var theme := -1
var room := Room.TIP
var lots: Array[Lot] = []
var lanes: Array[Rect2] = []
var along: Vector3
var inward: Vector3
var origin: Vector3 # On the edge line, at a round distance along it.
var _line: int
var _u := 0. # World distance of the origin along the edge.
var _shape := PackedVector2Array() # Surveyed outline, along and behind.
var _bounds: Rect2
var _roads: Array[PackedVector2Array] = []
var _widths := PackedFloat32Array()
var _holes: Array[PackedVector2Array] = []
var _spans: Array[Rect2] = [] # Bounds of the holes.
var _posts: Array[Vector3] = []
var _taken: Array[Rect2] = []
var _city: City
var _height: float


# `form` is the present or original slab of the same bay.
func _init(city: City,bay: Vector3i,form: Terrace) -> void:
	var v := city.plan.volume
	if form.plan.is_empty() or not v.is_partial(bay) or v.cell_at(bay.x,bay.z).shaft: return
	key = bay
	_city = city
	if not _survey(v): return
	_height = city._headroom(key)
	if _height==0.: _height = ATRIUM
	_height = minf(_height,city.viaducts.ceiling(Rect2(Vector2(key.x,key.z)*V.BAY,Vector2.ONE*V.BAY),key.y))-1.
	if _height<STOREY: return
	_obstacles(v,form)
	var middle := 0.
	for p in _shape: middle += p.x/_shape.size()
	theme = _hash([floori((_u+middle)/STRETCH),"theme"])%Use.size()
	_promenade()
	match room:
		Room.WIDE: _wide()
		Room.HALF: _half()
		Room.TIP: _tip()
	_present(form)


func _hash(parts: Array) -> int:
	return hash([_city.plan.volume.data.world_seed,_line,key.y,parts])


# Name the edge by its line in the world, so that every bay it crosses
# derives the same frame. Components stay in doubles.
func _survey(v: V) -> bool:
	var shape := v.outline_at(key)
	var best := 0.
	var a := Vector2.ZERO
	var b := Vector2.ZERO
	for i in shape.size():
		var p := shape[i]
		var q := shape[(i+1)%shape.size()]
		if Terrace._face(p,q)>=0 or p.distance_to(q)<=best: continue
		best = p.distance_to(q)
		a = p
		b = q
	if best<60.: return false
	var d := b-a
	var steep := absf(d.y)>absf(d.x)
	# Plate edges run at 1:0, 3:1, 2:1 or 1:1.
	var slope := roundf((d.x/d.y if steep else d.y/d.x)*6.)/6.
	var length := sqrt(1.+slope*slope)
	var ax := (slope if steep else 1.)/length
	var az := (1. if steep else slope)/length
	var turn := signf(d.x*ax+d.y*az)
	ax *= turn
	az *= turn
	along = Vector3(ax,0,az)
	inward = -UP.cross(along)
	var wx := float(posmod((v.x>>8)-(V.SIDE>>1)+key.x,V.PERIOD)*V.BAY)
	var wz := float(((v.z>>8)-(V.SIDE>>1)+key.z)*V.BAY)
	var cut := (wx+a.x)*-az+(wz+a.y)*ax
	_line = hash([steep,roundi(slope*6.),roundi(turn),roundi(cut)])
	var from := Vector2(key.x,key.z)*V.BAY
	var first := (wx+a.x)*ax+(wz+a.y)*az
	_u = floorf(first)
	origin = Vector3(from.x+a.x,key.y,from.y+a.y)-along*(first-_u)
	for p in shape: _shape.append(_flat(p+from))
	_bounds = Rect2(_shape[0],Vector2.ZERO)
	for p in _shape: _bounds = _bounds.expand(p)
	var area := 0.
	for i in shape.size(): area += shape[i-1].cross(shape[i])*.5
	var share := absf(area)/(V.BAY*V.BAY)
	room = Room.WIDE if share>.62 else (Room.HALF if share>.4 else Room.TIP)
	return true


func _flat(p: Vector2) -> Vector2:
	var d := Vector3(p.x-origin.x,0,p.y-origin.z)
	return Vector2(d.dot(along),d.dot(inward)).snappedf(1./64.)


func at(u: float,w: float,rise := 0.) -> Vector3:
	return origin+along*u+inward*w+UP*rise


# Near kerb of the perimeter road where it runs straight past a lane, or NAN.
func kerb(u: float) -> float:
	var found := NAN
	for x: float in [u-LANE*.5-2.5,u,u+LANE*.5+2.5]:
		var side := NAN
		for i in _roads.size():
			var a := _roads[i][0]
			var b := _roads[i][1]
			if absf(a.y-b.y)>.04 or x<minf(a.x,b.x) or x>maxf(a.x,b.x): continue
			side = a.y+_widths[i]-CLEAR
		if is_nan(side) or side>FRONT-1.5 or (not is_nan(found) and absf(side-found)>.04): return NAN
		found = side
	return found


# From distances along and behind the edge to the plan, seen from above.
func frame() -> Transform2D:
	return Transform2D(Vector2(along.x,along.z),Vector2(inward.x,inward.z),Vector2(origin.x,origin.z))


func _obstacles(v: V,form: Terrace) -> void:
	for s in _city.edge_roads.near(key):
		_roads.append(PackedVector2Array([_flat(Vector2(s.a.x,s.a.z)),_flat(Vector2(s.b.x,s.b.z))]))
		_widths.append(s.half+CLEAR)
	for hole in form.openings:
		# As it was built. Slab lost since then is left to _present.
		var whole := Terrace.Truss.new(hole.edge,hole.origin,hole.origin+hole.along,0.,hole.width,hole.depth,hole._rng.seed,hole.style)
		whole.lay_out(hole.form,false)
		var ring := PackedVector2Array()
		for p in Geometry2D.offset_polygon(whole.shape,RIM,Geometry2D.JOIN_MITER)[0]:
			var q := hole.at(p.x,p.y)
			ring.append(_flat(Vector2(q.x,q.z)))
		_holes.append(ring)
		var span := Rect2(ring[0],Vector2.ZERO)
		for p in ring: span = span.expand(p)
		_spans.append(span.grow(.5))
	for c in V.CORNERS:
		var cell: Vector2i = Vector2i(key.x,key.z)+c
		var p := _flat(Vector2(cell)*V.BAY)
		if v.cores.has(cell): _posts.append(Vector3(p.x,p.y,V.Core.RADIUS+22.))
		elif v.posts.has(cell): _posts.append(Vector3(p.x,p.y,v.posts[cell].box.size.x*.62+6.))


static func _ring(r: Rect2) -> PackedVector2Array:
	return PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)])


# Both the slab under a rectangle and everything already standing on it.
func _free(r: Rect2) -> bool:
	if not _bounds.encloses(r): return false
	for c in _posts:
		var p := Vector2(c.x,c.y)
		if p.distance_to(p.clamp(r.position,r.end))<c.z: return false
	if not _held(r.grow(1.07),_shape): return false
	var wide := r.grow(.23)
	for other in _taken:
		if other.intersects(wide): return false
	for i in _roads.size():
		var road := _roads[i]
		if _meets(r.grow(_widths[i]),road[0],road[1]): return false
	for i in _holes.size():
		if not _spans[i].intersects(r): continue
		if not Geometry2D.intersect_polygons(_holes[i],_ring(r)).is_empty(): return false
	if _city.viaducts.list.is_empty() and _city.plan.volume.trunks.sections.is_empty(): return true
	var box := Rect2(_ground(r.position),Vector2.ZERO)
	for p in _ring(r): box = box.expand(_ground(p))
	if _city.plan.volume.trunks.blocks(box,key.y): return false
	return not _city.viaducts.on_pier(box,key.y) and not _city.viaducts.landing(key,box.get_center(),r.size.length()*.5)


func _ground(p: Vector2) -> Vector2:
	var q := at(p.x,p.y)
	return Vector2(q.x,q.z)


static func _held(r: Rect2,shape: PackedVector2Array) -> bool:
	if not Geometry2D.is_point_in_polygon(r.position,shape) or not Geometry2D.is_point_in_polygon(r.end,shape): return false
	if not Geometry2D.is_point_in_polygon(Vector2(r.end.x,r.position.y),shape): return false
	if not Geometry2D.is_point_in_polygon(Vector2(r.position.x,r.end.y),shape): return false
	for p in shape:
		if r.has_point(p): return false
	return true


static func _meets(r: Rect2,a: Vector2,b: Vector2) -> bool:
	if r.has_point(a) or r.has_point(b): return true
	if maxf(a.x,b.x)<r.position.x or minf(a.x,b.x)>r.end.x or maxf(a.y,b.y)<r.position.y or minf(a.y,b.y)>r.end.y: return false
	var ring := _ring(r)
	for i in 4:
		if Geometry2D.segment_intersects_segment(a,b,ring[i-1],ring[i])!=null: return true
	return false


# Losses since the survey: a broken lip or a tree that took root. The others
# keep their place, so the past and the present agree.
func _present(form: Terrace) -> void:
	var slab := PackedVector2Array()
	for p in form.plan: slab.append(_flat(p))
	lots = lots.filter(func(lot: Lot) -> bool:
		if not _held(lot.area.grow(.4),slab): return false
		for trunk in form.trunks:
			if lot.area.grow(1.5).has_point(_flat(Vector2(trunk.origin.x,trunk.origin.z))): return false
		return true)
	lanes = lanes.filter(func(r: Rect2) -> bool: return _held(r,slab))


func _add(kind: int,r: Rect2,height: float,face := -1.) -> Lot:
	if height>_height or not _free(r): return null
	var lot := Lot.new()
	lot.kind = kind
	lot.area = r
	var middle := r.get_center()
	var front := inward*face
	lot.frame = Transform3D(Basis(UP.cross(front),UP,front),at(middle.x,middle.y))
	lot.size = Vector3(r.size.x,height,r.size.y)
	lot.variant = _hash([roundi(_u+middle.x),roundi(middle.y),"variant"])%5
	lots.append(lot)
	_taken.append(r)
	return lot


# A house as something one can enter, by the first side that can be reached.
func home(lot: Lot,form: Terrace) -> Infill.Home:
	var it := Infill.Home.new()
	it.planned = true
	it.name = lot.name
	it.frame = lot.frame
	it.size = lot.size
	it.style = lot.style
	it.floors = lot.floors
	it.variant = lot.variant
	if it.style==Infill.ARCADE: it.recess = Infill.WALKWAY
	var slab := PackedVector2Array()
	for p in form.plan: slab.append(_flat(p))
	for side: int in [0,1,3,2]:
		if side and it.recess>0.: break
		it.turn = side
		it.door = City.Grown.Weave.door(it.span().x)
		var step := Rect2(_flat(it.doorstep()[0]),Vector2.ZERO)
		for p in it.doorstep(): step = step.expand(_flat(p))
		if it.recess>0. or _stands(step,slab,lot): return it
	it.turn = 0
	it.door = NAN
	return it


func _stands(r: Rect2,slab: PackedVector2Array,own: Lot) -> bool:
	if not _held(r,slab): return false
	for lot in lots: if lot!=own and lot.area.intersects(r): return false
	for i in _holes.size(): if _spans[i].intersects(r) and not Geometry2D.intersect_polygons(_holes[i],_ring(r)).is_empty(): return false
	return true


# One slot in every `pitch` metres of the edge. The survey clips the row.
func _row(kind: int,back: float,pitch: float,depth: Vector2,storeys: Vector2i,face := -1.,share := .9) -> void:
	var rng := RandomNumberGenerator.new()
	var first := _bounds.position.x
	var last := _bounds.end.x
	for i in range(floori((_u+first)/pitch),ceili((_u+last)/pitch)):
		rng.seed = _hash([i,roundi(back),roundi(pitch),"row"])
		var gap := rng.randf_range(.5,1.6) if i%4 else 4.2
		var deep := rng.randf_range(depth.x,depth.y)
		var floors := rng.randi_range(storeys.x,storeys.y)
		if rng.randf()>share: continue
		floors = mini(floors,floori(_height/STOREY))
		if floors<1: continue
		var start := i*pitch-_u
		var r := Rect2(start,back if face<0. else back-deep,pitch-gap,deep)
		var lot := _add(kind,r,STOREY*floors,face)
		if not lot: continue
		lot.floors = floors
		if kind!=HOUSE: continue
		lot.name = _hash([i,roundi(back),roundi(pitch),"house"])
		lot.style = Infill.SHOP
		if theme==Use.TRADE: lot.style = Infill.ARCADE if lot.variant<2 else Infill.SHOP
		elif floors>2: lot.style = Infill.FLATS
		if theme==Use.WORKS: lot.style = Infill.SHED


# A single large piece takes the place nearest to the middle of the bay.
func _place(kind: int,sizes: Array,from := FRONT,face := -1.) -> Lot:
	var middle := Vector2.ZERO
	for p in _shape: middle += p/_shape.size()
	var box := _bounds
	for size: Vector3 in sizes:
		if size.y>_height: continue
		var best := INF
		var spot := Rect2()
		var w := from
		while w+size.z<box.end.y:
			var u := ceilf((_u+box.position.x)/8.)*8.-_u
			while u+size.x<box.end.x:
				var r := Rect2(u,w,size.x,size.z)
				var away := r.get_center().distance_squared_to(middle)
				if away<best and _free(r):
					best = away
					spot = r
				u += 8.
			w += 6.
		if best<INF: return _add(kind,spot,size.y,face)
	return null


# Free stretches of a strip parallel to the edge, in steps of 8 m.
func _stretches(back: float) -> Array[Rect2]:
	var first := _bounds.position.x
	var last := _bounds.end.x
	var from := ceilf((_u+first)/8.)*8.-_u
	var run: Array[Rect2] = []
	while from+8.<last:
		var r := Rect2(from,back,8.,LANE)
		from += 8.
		if not _free(r): continue
		if not run.is_empty() and is_equal_approx(run[-1].end.x,r.position.x): run[-1] = run[-1].merge(r)
		else: run.append(r)
	return run.filter(func(r: Rect2) -> bool: return r.size.x>=24.)


func _pave(r: Rect2) -> void:
	lanes.append(r)
	_taken.append(r)


# Where no perimeter road was built, the front row still has its own street.
func _promenade() -> void:
	for s in _city.edge_roads.near(key):
		if s.key==key and s.out!=Vector3.ZERO: return
	for r in _stretches(FRONT-LANE-2.): _pave(r)


# A back street parallel to the edge, reached between two buildings.
func _lane(back: float) -> void:
	for r in _stretches(back):
		var door := roundf((_u+r.get_center().x)/8.)*8.-_u-LANE*.5
		var link := Rect2(door,FRONT-1.5,LANE,back-FRONT+1.)
		if not _free(link): continue
		_pave(r)
		_pave(link)


func _wide() -> void:
	match theme:
		Use.LIVING:
			_lane(FRONT+17.)
			_place(SCHOOL,[Vector3(62,11.4,17),Vector3(46,11.4,15)],FRONT+44.)
			_row(HOUSE,FRONT,15.,Vector2(11,15),Vector2i(2,4))
			_row(HOUSE,FRONT+25.,17.,Vector2(12,16),Vector2i(3,7))
			_row(HOUSE,FRONT+60.,17.,Vector2(11,15),Vector2i(3,6),1.)
		Use.TRADE:
			_lane(FRONT+19.)
			_row(HOUSE,FRONT,18.,Vector2(13,17),Vector2i(2,3))
			_row(STALL,FRONT+27.,7.,Vector2(4,4.6),Vector2i(1,1),-1.,.7)
			_row(HOUSE,FRONT+38.,22.,Vector2(15,20),Vector2i(1,3))
		Use.FARM:
			_lane(FRONT+24.)
			_place(TANK,[Vector3(12,19,12)],FRONT+30.)
			_row(HOUSE,FRONT,40.,Vector2(12,14),Vector2i(1,2),-1.,.5)
			_row(GREENHOUSE,FRONT,12.,Vector2(22,23),Vector2i(1,1))
			_row(GREENHOUSE,FRONT+31.,12.,Vector2(30,30),Vector2i(1,1))
			_row(BED,FRONT+64.,10.,Vector2(28,34),Vector2i(1,1))
		Use.WORKS:
			_lane(FRONT+34.)
			_place(CRANE,[Vector3(10,74,10),Vector3(10,46,10)],FRONT+44.)
			_row(FRAME,FRONT,48.,Vector2(24,30),Vector2i(2,5))
			_row(FRAME,FRONT+42.,48.,Vector2(24,24),Vector2i(1,3))
			_row(STACK,FRONT+70.,14.,Vector2(8,11),Vector2i(1,1),-1.,.7)


func _half() -> void:
	match theme:
		Use.LIVING:
			_place(LOOKOUT,[Vector3(26,4,18)],FRONT+20.)
			_row(HOUSE,FRONT,14.,Vector2(10,14),Vector2i(2,4))
		Use.TRADE:
			_lane(FRONT+17.)
			_row(HOUSE,FRONT,16.,Vector2(11,15),Vector2i(1,3))
			_row(STALL,FRONT+25.,7.,Vector2(4,4.6),Vector2i(1,1),-1.,.8)
			_row(STALL,FRONT+36.,7.,Vector2(4,4.6),Vector2i(1,1),1.,.6)
		Use.FARM:
			_place(TANK,[Vector3(12,19,12)],FRONT+24.)
			_row(GREENHOUSE,FRONT,12.,Vector2(20,21),Vector2i(1,1))
			_row(BED,FRONT+25.,10.,Vector2(18,22),Vector2i(1,1))
		Use.WORKS:
			_place(FRAME,[Vector3(44,15.2,24),Vector3(32,11.4,20)])
			_row(STACK,FRONT,14.,Vector2(8,11),Vector2i(1,1),-1.,.7)
			_row(STACK,FRONT+18.,14.,Vector2(8,11),Vector2i(1,1),-1.,.6)


func _tip() -> void:
	match theme:
		Use.LIVING:
			_place(LOOKOUT,[Vector3(34,4,22),Vector3(22,4,14)])
			_row(HOUSE,FRONT,13.,Vector2(9,11),Vector2i(1,2),-1.,.6)
		Use.TRADE:
			_place(PAD,[Vector3(34,1.2,34),Vector3(24,1.2,24)])
			_row(STALL,FRONT,7.,Vector2(4,4.6),Vector2i(1,1),-1.,.6)
		Use.FARM:
			_place(MAST,[Vector3(9,58,9),Vector3(9,34,9)])
			_row(BED,FRONT,10.,Vector2(14,18),Vector2i(1,1))
		Use.WORKS:
			_place(CRANE,[Vector3(10,74,10),Vector3(10,46,10)])
			_row(STACK,FRONT,14.,Vector2(8,11),Vector2i(1,1),-1.,.7)
