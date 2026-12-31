extends "res://scripts/world/view/freight_track.gd"
## The bridge of one line of the great freight network in the world. Only what
## lies around the traveller is there. Piers reach down to the ground wherever
## it is, step apart or stay out where a road or a building is in the way.
const Way := preload("res://scripts/world/ring/freight_way.gd")
const SEEN := 9000.
const KEPT := 9800.
const FINE := 1700. # Beyond, the bridge is drawn plainly.
const STANCES := [6.6,13.,18.5,24.,30.] # Of the legs, from the middle.
const CAP := 7. # Top of the legs below the deck.
static var _plain: ArrayMesh
static var _shaft: ArrayMesh
static var _foot: ArrayMesh
static var _beam: ArrayMesh
var strip: Way.Strip
var _stream
var _chunks := {} # Number, to its node.
var _near := NAN
var _wait := 0.


func open(what: Way.Strip,stream) -> void:
	strip = what
	_stream = stream
	var way := Way.new(strip)
	way.lay(stream.grid.world_x(Vector3.ZERO),stream.grid.world_z(Vector3.ZERO))
	guide = way
	spans = ceili(strip.line.length/SPAN) # Half a span may reach into the next line.
	for stop in strip.stops:
		for n in range(floori((stop.s-640.)/SPAN),ceili((stop.s+640.)/SPAN)): _under[n] = stop.across
	if not _deck: _shape()
	if not _plain: _shape_far()


static func _shape_far() -> void:
	var long := SPAN+.02
	var kit := Kit.new()
	kit.box(Vector3(0.,-.5,0.),Vector3(HALF*2.,1.,long),STONE,Kit.CAST)
	kit.box(Vector3(0.,.55,0.),Vector3(HALF*2.,1.1,long-.4),PALE,Kit.CAST)
	for side: float in [-1.,1.]:
		kit.box(Vector3(side*LANE,-3.,0.),Vector3(8.6,4.,long),"7c8079",Kit.CAST)
		for flank: float in [-1.,1.]: kit.box(Vector3(side*LANE+flank*(WALL.x+.4),WALL.y*.5,0.),Vector3(.8,WALL.y,long),PALE,Kit.CAST)
	kit.box(Vector3(0.,-7.,SPAN*.5),Vector3(HALF*2.-12.,4.,5.),"9da098",Kit.CAST)
	_plain = kit.commit()
	# One metre high, to be stretched.
	kit = Kit.new()
	kit.box(Vector3(0.,-.5,0.),Vector3(5.,1.,4.8),"9da098",Kit.CAST)
	_shaft = kit.commit()
	kit = Kit.new()
	kit.box(Vector3(0.,-1.5,0.),Vector3(8.,4.,9.),"868a83",Kit.CAST)
	_foot = kit.commit()
	# One metre wide.
	kit = Kit.new()
	kit.box(Vector3.ZERO,Vector3(1.,2.6,4.),"9da098",Kit.CAST)
	_beam = kit.commit()


func shift(delta: Vector3) -> void:
	(guide as Way).shift(delta)
	for child: Node3D in get_children(): child.position += delta


## Metres along the line next to a point.
func beside(p: Vector3) -> float:
	_near = (guide as Way).along(p,_near)
	return _near


func hidden(n: int) -> bool:
	return n*SPAN<strip.shared.x-SPAN or (n+1)*SPAN>strip.line.length-strip.shared.y+SPAN


## Lays what comes into sight, a few chunks at a time.
func tend(delta: float,eye: Vector3) -> void:
	var s := beside(eye)
	var middle := floori(s/(SPAN*CHUNK))
	for k: int in _chunks.keys():
		if absf((k+.5)*CHUNK*SPAN-s)<KEPT: continue
		_chunks[k].queue_free()
		_chunks.erase(k)
	var most := ceili(SEEN/(SPAN*CHUNK))
	var left := 3
	for r in most+1:
		for k: int in ([middle] if r==0 else [middle-r,middle+r]):
			if _chunks.has(k) or k<0 or k*CHUNK>=spans: continue
			_lay(k)
			left -= 1
			if left==0: return
	_wait -= delta
	if _wait>0.: return
	_wait = .5
	# Piers find their place once the ground around them is known.
	for r in 6:
		for k: int in [middle-r,middle+r]:
			if _chunks.has(k) and not _chunks[k].get_meta(&"settled") and _known(k):
				_stand(k)
				return


func _lay(k: int) -> void:
	var root := Node3D.new()
	add_child(root)
	_chunks[k] = root
	root.position = guide.place((k+.5)*CHUNK*SPAN)
	var deck: Array[Transform3D] = []
	var trim: Array[Transform3D] = []
	var bare: Array[Transform3D] = []
	var between: Array[Transform3D] = []
	for n in range(k*CHUNK,mini(spans,(k+1)*CHUNK)):
		if hidden(n): continue
		var at := pose(n)
		at.origin -= root.position
		deck.append(at)
		(trim if not _under.has(n) else between if _under[n] else bare).append(at)
	_many(root,_deck,deck,0.,FINE)
	_many(root,_plain,deck,FINE,0.)
	_many(root,_trim,trim,0.,1100.)
	_many(root,_bare,bare,0.,1100.)
	_many(root,_between,between,0.,1100.)
	_stand(k)


func _many(root: Node3D,mesh: Mesh,places: Array[Transform3D],from: float,to: float) -> void:
	if places.is_empty(): return
	var row := MultiMeshInstance3D.new()
	row.multimesh = MultiMesh.new()
	row.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	row.multimesh.mesh = mesh
	row.multimesh.instance_count = places.size()
	for i in places.size(): row.multimesh.set_instance_transform(i,places[i])
	row.visibility_range_begin = from
	row.visibility_range_end = to
	if from>0. or to<FINE and to>0.: row.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(row)


## Lamps along the walks around a place.
func lamps(p: Vector3,reach: float,into: Array[Vector3]) -> void:
	if is_nan(_near) or guide.place(_near).distance_to(p)>reach+60.: return
	for n in range(maxi(0,floori((_near-reach)/SPAN)),mini(spans,ceili((_near+reach)/SPAN))):
		if hidden(n): continue
		for side: float in ([-1.,1.] if not _under.has(n) else [] if _under[n] else [-1.]): for z: float in [-.25,.25]:
			var at := pose(n)*Vector3(side*(HALF-1.35),4.2,z*SPAN)
			if at.distance_to(p)<reach: into.append(at)


# --- Piers ------------------------------------------------------------------

func _plan_at(p: Vector3) -> Dictionary:
	var grid = _stream.grid
	return grid.plans.get(grid.parent(grid.key_at(p)),{})


func _known(k: int) -> bool:
	return not _plan_at(guide.place(k*CHUNK*SPAN)).is_empty() and not _plan_at(guide.place((k+1)*CHUNK*SPAN)).is_empty()


# The ground where a plan is loaded, else as it was surveyed.
func ground(p: Vector3,s: float) -> float:
	var y: float = _stream.ground_at(p)
	if y> -1e6: return y
	var line := strip.line
	return line.ground[clampi(roundi(s/line.step),0,line.ground.size()-1)]


## How far apart the legs of a pier stand, or 0 where there is none.
func stance(n: int) -> float:
	if n<=0 or n>=spans or hidden(n) and hidden(n-1): return 0.
	var at := guide.place(n*SPAN)
	var data := _plan_at(at)
	if data.is_empty(): return STANCES[0]
	var side := Basis(UP,guide.heading(n*SPAN)).x
	for wide: float in STANCES:
		var clear := true
		for way: float in [-1.,1.]: clear = clear and _free(at+side*wide*way,data)
		if clear: return wide
	return 0.


func _free(p: Vector3,data: Dictionary) -> bool:
	var q: Vector3 = p-_stream.grid.local_offset(_stream.grid.parent(_stream.grid.key_at(p)))
	var at := Vector2(q.x,q.z)
	var volume = data.history.city.plan.volume
	var routes = volume.routes
	if routes.distance_sq(at,routes.highways)<pow(17.,2.) or routes.distance_sq(at,routes.lanes)<pow(11.,2.): return false
	var works = routes.works
	if works:
		if routes.distance_sq(at,works.lines)<pow(13.,2.): return false
		if works.sewage:
			for plant in works.sewage.plants:
				for run in plant.conduits:
					if Geometry2D.get_closest_point_to_segment(at,Vector2(run.a.x,run.a.z),Vector2(run.b.x,run.b.z)).distance_to(at)<9.: return false
	# Nor on a railway or a road that passes below.
	if volume.trunks.fills(Rect2(at,Vector2.ZERO).grow(3.),-INF,q.y-CAP): return false
	return not volume.trunks.on_post(Rect2(at,Vector2.ZERO).grow(5.),q.y-40.)


func _stand(k: int) -> void:
	var root: Node3D = _chunks[k]
	var old := root.get_node_or_null(^"Piers")
	if old:
		root.remove_child(old)
		old.queue_free()
	root.set_meta(&"settled",_known(k))
	var piers := Node3D.new()
	piers.name = "Piers"
	root.add_child(piers)
	var shafts: Array[Transform3D] = []
	var feet: Array[Transform3D] = []
	var beams: Array[Transform3D] = []
	for n in range(k*CHUNK,mini(spans,(k+1)*CHUNK)):
		var wide := stance(n)
		if wide==0.: continue
		var at := guide.place(n*SPAN)
		var turn := Basis(UP,guide.heading(n*SPAN))
		var deepest := INF
		for way: float in [-1.,1.]:
			var top := at+turn.x*wide*way+Vector3.DOWN*CAP
			var foot := ground(top,n*SPAN)
			deepest = minf(deepest,top.y-foot)
			if top.y-foot<1.: continue
			shafts.append(Transform3D(turn.scaled_local(Vector3(1.,top.y-foot+1.,1.)),top-root.position))
			feet.append(Transform3D(turn,Vector3(top.x,foot,top.z)-root.position))
		if deepest>9.: beams.append(Transform3D(turn.scaled_local(Vector3(wide*2.,1.,1.)),at+Vector3.DOWN*(CAP+deepest*.45)-root.position))
		if wide>STANCES[0]: beams.append(Transform3D(turn.scaled_local(Vector3(wide*2.+5.,1.6,1.1)),at+Vector3.DOWN*(CAP+1.8)-root.position))
	_many(piers,_shaft,shafts,0.,0.)
	_many(piers,_foot,feet,0.,2600.)
	_many(piers,_beam,beams,0.,0.)
	for n: int in _bodies: if n>=k*CHUNK and n<(k+1)*CHUNK: _brace(n)


# --- What can be bumped into ------------------------------------------------

func harden(places: Array) -> void:
	var keep := {}
	for s: float in places:
		var middle := floori(s/SPAN)
		for n in range(maxi(0,middle-NEAR),mini(spans,middle+NEAR+1)): if not hidden(n): keep[n] = true
	for n: int in _bodies.keys():
		if keep.has(n): continue
		_bodies[n].process_mode = Node.PROCESS_MODE_DISABLED
		_spare.append(_bodies[n])
		_bodies.erase(n)
	for n: int in keep:
		if _bodies.has(n): continue
		var body: StaticBody3D
		if _spare.is_empty():
			body = Kit.body(self)
			for one: Array in _solids: Kit.solid(body,one[0],one[1],one[2])
			for side: float in [-1.,1.]: Kit.solid(body,Vector3(side*(HALF-.15),1.,0.),Vector3(.3,2.,SPAN+.02))
			body.set_meta(&"legs",[Kit.solid(body,Vector3.ZERO,Vector3.ONE),Kit.solid(body,Vector3.ZERO,Vector3.ONE)])
		else: body = _spare.pop_back()
		body.transform = pose(n)
		body.process_mode = Node.PROCESS_MODE_INHERIT
		body.force_update_transform()
		_bodies[n] = body
		_brace(n)


func _brace(n: int) -> void:
	var wide := stance(n)
	var legs: Array = _bodies[n].get_meta(&"legs")
	for i in 2:
		var leg: CollisionShape3D = legs[i]
		leg.disabled = wide==0.
		if wide==0.: continue
		var turn := Basis(UP,guide.heading(n*SPAN))
		var top := guide.place(n*SPAN)+turn.x*wide*(i*2.-1.)+Vector3.DOWN*CAP
		var high := maxf(1.,top.y-ground(top,n*SPAN)+1.)
		leg.shape.size = Vector3(5.,high,4.8)
		leg.transform = _bodies[n].transform.affine_inverse()*Transform3D(turn,top+Vector3.DOWN*high*.5)
