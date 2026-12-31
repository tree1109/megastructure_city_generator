extends SceneTree
## Stations of the high-speed railway on foot: every window agrees on their place,
## the ground and the paths, nothing stands in the way, and a traveller walks
## from the road to the lifts of a viaduct, or from the street to both platforms of a hall.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Shore := preload("res://scripts/world/ring/shore_relief.gd")
const Remains := preload("res://scripts/world/ring/collapse_remains.gd")
const Carpet := preload("res://scripts/world/view/road_carpet.gd")
const View := preload("res://scripts/world/view/trunk_view.gd")
const Site := View.Site
const Ways := Site.Ways
const SEED := 114514
const VIADUCTS := [Vector2i(2703793,-66353),Vector2i(2737333,-77696),Vector2i(1966388,-294656),Vector2i(3909261,270464)]
const HALLS := [Vector2i(52455254,1358976),Vector2i(3293217,-52096)]
const HEIGHT := 1.8
const RADIUS := .3
var failures := 0
var body: StaticBody3D
var walker: CharacterBody3D


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func _initialize() -> void: run.call_deferred()


func run() -> void:
	var began := Time.get_ticks_msec()
	var world := Volume.Ring.new(SEED)
	walker = CharacterBody3D.new()
	var capsule := CollisionShape3D.new()
	capsule.shape = CapsuleShape3D.new()
	capsule.shape.radius = RADIUS
	capsule.shape.height = HEIGHT
	capsule.position.y = HEIGHT*.5
	walker.add_child(capsule)
	root.add_child(walker)
	for spot: Vector2i in VIADUCTS:
		var here := Volume.new(world,spot.x,spot.y)
		var stand := _nearest(here,spot,false)
		if not stand: continue
		var land := Terrain.new(here,Terrain.sample_corners(here))
		_same(here,Volume.new(world,spot.x+1280,spot.y-1024),land)
		_level(here,stand,land)
		_bare(here,stand,land)
		_hollow(here,stand)
		await _arrive(here,stand,land)
	for spot: Vector2i in HALLS:
		var here := Volume.new(world,spot.x,spot.y)
		var stand := _nearest(here,spot,true)
		if not stand: continue
		_same(here,Volume.new(world,spot.x+1280,spot.y-1024),null)
		await _climb(here,stand)
	print("ms ",Time.get_ticks_msec()-began)
	print("stations: %d failures"%failures)
	quit(mini(failures,1))


func _nearest(v: Volume,spot: Vector2i,hall: bool) -> Site.Stand:
	var p := Vector2(Volume.Ring.along(spot.x-v.x+Volume.HALF),spot.y-v.z+Volume.HALF)
	for stand in v.trunks.stands():
		if stand.hall==hall and Vector2(stand.frame.origin.x,stand.frame.origin.z).distance_to(p)<3.: return stand
	check(false,"No station at %s"%spot)
	return null


# --- Every window finds the same ----------------------------------------------------

func _same(a: Volume,b: Volume,land: Terrain) -> void:
	var shift := Vector2(Volume.Ring.along(b.x-a.x),b.z-a.z)
	var both := Rect2(-800,-800,5696,5696).intersection(Rect2(shift-Vector2.ONE*800.,Vector2.ONE*5696.))
	var shared := 0
	for one in a.trunks.stands():
		var p := Vector2(one.frame.origin.x,one.frame.origin.z)
		if not both.has_point(p): continue
		var found := false
		for other in b.trunks.stands():
			if other.line.key!=one.line.key or other.hall!=one.hall: continue
			found = true
			var away := other.frame.origin+Vector3(shift.x,0,shift.y)-one.frame.origin
			check(away.length()<.02 and absf(other.slide-one.slide)<.001 and absf(other.foot-one.foot)<.001,"Station moved by %s, lifts by %.2f, ground by %.2f"%[away,other.slide-one.slide,other.foot-one.foot])
			for post in b.trunks.posts():
				if post.section.line==other.line and absf(post.s-other.s+other.slide)<.1: check(post.p.distance_to(other.lifts())<.05,"Lifts beside their pier")
		check(found,"%s has a station in one window only"%one.line.key)
		shared += 1
	check(shared>0,"A station that both windows know")
	# Paths that touch what both draw.
	both = Rect2(0,0,4096,4096).intersection(Rect2(shift,Vector2.ONE*4096.))
	for k in 2:
		var from := a if k==0 else b
		var to := b if k==0 else a
		var by := -shift if k==0 else shift
		var area := both if k==0 else Rect2(both.position-shift,both.size)
		for way in from.trunks.paths:
			if not area.intersects(Rect2(way.x,way.y,0,0).expand(Vector2(way.z,way.w)).grow(.1)): continue
			var near := INF
			for other in to.trunks.paths: near = minf(near,(other-way-Vector4(by.x,by.y,by.x,by.y)).length())
			check(near<.02,"Path %s in one window only"%way)
	if not land: return
	var next := Terrain.new(b,Terrain.sample_corners(b))
	for stand in a.trunks.stands():
		if stand.hall or not both.grow(-140.).has_point(stand.lifts()): continue
		var most := 0.
		for k in 300:
			var p := stand.lifts()+Vector2.from_angle(k*2.4)*130.*sqrt(k/300.)
			most = maxf(most,absf(land.height(p.x,p.y)-next.height(p.x-shift.x,p.y-shift.y)))
		check(most<.02,"Ground differs by %.2f m between two windows"%most)


# --- The ground at the lifts --------------------------------------------------------

func _level(v: Volume,stand: Site.Stand,land: Terrain) -> void:
	var worst := 0.
	for k in 500:
		var p := stand.lifts()+Vector2.from_angle(k*2.4)*26.*sqrt(k/500.)
		worst = maxf(worst,absf(land.height(p.x,p.y)-stand.foot))
	check(worst<.05,"Ground %.2f m off the foot of %s"%[worst,stand.line.key])
	# A page of the skyline draws its own ground where it lies near the sea.
	var page := Shore.new(v.data,v.x-Volume.HALF,v.z-Volume.HALF,func(x: int,z: int) -> float: return v.height_at(x,z)-stand.foot+4.,Terrain.DIV,v)
	var bay := Vector2i((stand.lifts()/256.).floor())
	check(not page.bays.has(bay) or absf(page.height(bay,stand.lifts())-stand.foot)<.05,"Ground of a distant page")
	var steep := 0.
	for k in 32:
		var way := Vector2.from_angle(k*TAU/32.)
		for r in range(24,140,8):
			var p := stand.lifts()+way*r
			var q := p+way*8.
			steep = maxf(steep,absf(land.height(p.x,p.y)-land.height(q.x,q.y))/8.)
	check(steep<.45,"Slope %.2f around %s"%[steep,stand.line.key])
	print("%s  slide %.0f  foot %.2f, flat to %.3f m, slope around %.2f"%[stand.line.key,stand.slide,stand.foot,worst,steep])


# Places on the ground that belong to a station and to its paths.
func _inside(v: Volume,stand: Site.Stand,p: Vector2,room: float) -> bool:
	var q := (stand.frame.affine_inverse()*Vector3(p.x,0,p.y)-Vector3(0,0,stand.slide)).abs()
	return q.x<Ways.HALL.x+room and q.z<Ways.HALL.y+room or Volume.Routes.distance_sq(p,v.trunks.paths)<pow(Ways.WIDE+room,2.)


func _bare(v: Volume,stand: Site.Stand,land: Terrain) -> void:
	check(not v.trunks.paths.is_empty(),"No path from %s"%stand.line.key)
	for corner in v.posts:
		check(not _inside(v,stand,Vector2(corner)*256.,v.posts[corner].box.size.x*.5+2.),"Column in the way at %s"%corner)
	for corner in v.cores:
		var p := Vector2(corner)*256.
		# Only the gate may be nearer.
		var gate := p+Vector2.ONE.normalized()*72.
		for way in v.trunks.paths:
			for k in 20:
				var q := Vector2(way.x,way.y).lerp(Vector2(way.z,way.w),k/19.)
				check(q.distance_to(p)>85. or q.distance_to(gate)<20.,"Path through a core at %s"%q)
	for house in v.routes.houses: check(not _inside(v,stand,house.point,maxf(house.size.x,house.size.z)*.5),"House in the way at %s"%house.point)
	for yard in v.routes.works.yards:
		var p := Vector2(yard.cell)*256.+Vector2.ONE*152.
		for k in 9:
			for i in 9: check(not _inside(v,stand,p+Vector2(i-4,k-4)*20.,0.),"Yard in the way at %s"%yard.cell)
	for lot in v.factories.lots:
		if lot.deck: continue
		check(not lot.rect.has_point(stand.lifts()) and Volume.Routes.within(v.trunks.paths,lot.rect,3.).is_empty(),"Factory in the way at %s"%lot.cell)
	for post in v.trunks.posts():
		if post.deck>=0 or absf(post.s-stand.s+stand.slide)<1. and post.section.line==stand.line: continue
		for offset: float in post.legs(): check(not _inside(v,stand,post.side(offset),3.),"Pier in the way at %s"%post.p)
	for k in 16:
		for i in 16:
			for tree: Vector3 in v.cell_at(i,k).growth.trees: check(not _inside(v,stand,Vector2(tree.x,tree.z),1.),"Tree in the way")
			for tile: Vector4 in v.cell_at(i,k).growth.canopy: check(not _inside(v,stand,Vector2(tile.x,tile.y),14.),"Forest in the way")
	# Every deck above came down.
	var deep := 0
	for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		var cell := Vector2i((stand.lifts()/256.).floor())+d
		if not Rect2i(0,0,16,16).has_point(cell): continue
		var rubble: Dictionary[Vector2i,int] = {}
		for i in 9: rubble[cell+Vector2i(i%3-1,int(i/3.)-1)] = 5
		var heap := Remains.new(v)
		heap.on_ground(cell,rubble,func(p: Vector2) -> float: return land.height(p.x,p.y))
		for p in heap.vertices:
			if not _inside(v,stand,Vector2(p.x,p.z),0.): deep += int(p.y>land.height(p.x,p.z)+1.)
			else: check(p.y<land.height(p.x,p.z)+.05,"Rubble in the way at %s"%p)
	check(deep>100,"Rubble elsewhere")


# --- The shafts ---------------------------------------------------------------------

func _parts(v: Volume,p: Vector2,reach: float) -> Array:
	var found := []
	var low := Vector2i(((p-Vector2.ONE*reach)/256.).floor())
	var high := Vector2i(((p+Vector2.ONE*reach)/256.).floor())
	for k in range(low.y,high.y+1): for i in range(low.x,high.x+1): found.append_array(View.new(v,Vector2i(i,k),true,0).parts)
	return found


func _hollow(v: Volume,stand: Site.Stand) -> void:
	var at := stand.frame.translated_local(Vector3(0,0,stand.slide))
	var parts := _parts(v,stand.lifts(),64.)
	var deep := stand.frame.origin.y-stand.foot
	var free: Array[Vector3] = []
	for side: float in [-1.,1.]:
		for x: float in [-1.2,0.,1.2]: for z: float in [-1.7,0.,1.7]:
			for k in 40: free.append(Vector3(side*8.+x,lerpf(-deep+.1,5.6,k/39.),z))
		for x: float in [9.5,10.4,11.3,12.4,13.4,16.,19.]: for z: float in [-.8,0.,.8]:
			for y: float in [.1,1.2,2.2]: free.append(Vector3(side*x,-deep+y,z))
		for x: float in [9.5,10.2,11.4,13.]: for y: float in [1.2,2.2,3.2]: free.append(Vector3(side*x,y,0.))
	var stuck := 0
	for p in free:
		var q := at*p
		for part in parts: if part.solid and AABB(-Vector3.ONE*.5,Vector3.ONE).has_point(part.t.affine_inverse()*q): stuck += 1
	check(stuck==0,"%d places in the shafts of %s are not free"%[stuck,stand.line.key])
	# The platforms and the shaft around the holes are still there.
	var whole := 0
	for p: Vector3 in [Vector3(6.,.9,0),Vector3(13.5,.9,0),Vector3(-6.,.9,0),Vector3(8.,.9,4.),Vector3(8.,-20.,3.),Vector3(-8.,-20.,-3.)]:
		for part in parts:
			if part.solid and AABB(-Vector3.ONE*.5,Vector3.ONE).has_point(part.t.affine_inverse()*(at*p)):
				whole += 1
				break
	check(whole==6,"Walls around the shafts")


# --- On foot ------------------------------------------------------------------------

func _ground(v: Volume,parts: Array,origin: Vector3) -> void:
	if body: body.free()
	body = StaticBody3D.new()
	for part in parts:
		if not part.solid: continue
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = part.t.basis.get_scale()
		shape.transform = Transform3D(part.t.basis.orthonormalized(),part.t.origin-origin)
		body.add_child(shape)
	root.add_child(body)


# Straight on from place to place at a walk, without a jump. True on arrival.
func _walk(way: Array[Vector3],label: String) -> bool:
	walker.position = way[0]+Vector3.UP*.3
	walker.velocity = Vector3.ZERO
	for i in 20: _tick(Vector3.ZERO)
	for n in range(1,way.size()):
		var last := INF
		var still := 0
		while true:
			var d := (way[n]-walker.position)*Vector3(1,0,1)
			if d.length()<.25: break
			still = still+1 if d.length()>last-.01 else 0
			last = d.length()
			if still>30 or walker.position.y<way[n].y-60.: break
			_tick(d.normalized()*4.)
		var off := walker.position-way[n]
		if (off*Vector3(1,0,1)).length()>.3 or absf(off.y)>.4:
			check(false,"%s: stopped %s short of place %d of %d"%[label,off,n,way.size()-1])
			return false
	return true


func _tick(way: Vector3) -> void:
	walker.velocity = Vector3(way.x,walker.velocity.y-.2 if not walker.is_on_floor() else -.1,way.z)
	walker.move_and_slide()


# From the road along the path to the door of a lift on either side.
func _arrive(v: Volume,stand: Site.Stand,land: Terrain) -> void:
	var origin := Vector3(stand.lifts().x,stand.foot,stand.lifts().y)
	_ground(v,_parts(v,stand.lifts(),200.),origin)
	var graph := land.roads(v)
	var bays := {}
	for way in v.trunks.paths:
		for k in 65: bays[Vector2i((Vector2(way.x,way.y).lerp(Vector2(way.z,way.w),k/64.)/256.).floor())] = true
	for d: Vector2i in [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,Vector2i.ONE,-Vector2i.ONE,Vector2i(1,-1),Vector2i(-1,1)]: bays[Vector2i((stand.lifts()/256.).floor())+d] = true
	for bay: Vector2i in bays:
		var faces := PackedVector3Array()
		for j in 8:
			for i in 8:
				var c := []
				for q: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
					var p := land.points[land.index(bay.x*8+i+q.x,bay.y*8+j+q.y)]
					c.append(p-origin)
				faces.append_array(PackedVector3Array([c[0],c[1],c[2],c[1],c[3],c[2]]))
		var soil := CollisionShape3D.new()
		soil.shape = ConcavePolygonShape3D.new()
		soil.shape.backface_collision = true
		soil.shape.set_faces(faces)
		body.add_child(soil)
		var carpet := Carpet.new(graph,land,Rect2(Vector2(bay)*256.,Vector2.ONE*256.))
		if carpet.vertices.is_empty(): continue
		var paved := CollisionShape3D.new()
		paved.shape = carpet.shape()
		paved.position = Vector3(bay.x*256.,0,bay.y*256.)-origin
		body.add_child(paved)
	await physics_frame
	await physics_frame
	# Paths as a net of places a few metres apart.
	var at := stand.frame.translated_local(Vector3(0,0,stand.slide))
	var doors := []
	for side: float in [-1.,1.]: doors.append(at*Vector3(side*17.,0,0))
	var roads := 0
	var gates := 0
	var steepest := 0.
	for way in v.trunks.paths:
		var ends := [Vector2(way.x,way.y),Vector2(way.z,way.w)]
		steepest = maxf(steepest,absf(land.height(way.x,way.y)-land.height(way.z,way.w))/ends[0].distance_to(ends[1]))
		for p: Vector2 in ends:
			if graph.blocks(p,.5): roads += 1
			for corner in v.cores: if p.distance_to(Vector2(corner)*256.)<76.: gates += 1
		if not Rect2(0,0,4096,4096).has_point(ends[0]) or not Rect2(0,0,4096,4096).has_point(ends[1]): continue
		var line: Array[Vector3] = []
		var count := ceili(ends[0].distance_to(ends[1])/8.)
		for k in count+1:
			var p: Vector2 = ends[0].lerp(ends[1],float(k)/count)
			line.append(Vector3(p.x,land.height(p.x,p.y),p.y)-origin)
		_walk(line,"Along %s of %s"%[way,stand.line.key])
		line.reverse()
		_walk(line,"Back along %s of %s"%[way,stand.line.key])
	check(roads>0,"%s has no road"%stand.line.key)
	check(steepest<.2,"Path with a grade of %.2f"%steepest)
	# From one end of the hall to both doors, and in.
	for side: float in [-1.,1.]:
		var line: Array[Vector3] = []
		for p: Vector2 in [Vector2(-side*24.,3.),Vector2(-side*14.,6.),Vector2(side*14.,6.),Vector2(side*14.,0.),Vector2(side*8.,0.)]:
			var q := at*Vector3(p.x,0,p.y)
			line.append(Vector3(q.x,stand.foot,q.z)-origin)
		_walk(line,"Hall of %s"%stand.line.key)
	print("  paths %d, %d ends at a road, %d at a core, steepest %.3f"%[v.trunks.paths.size(),roads,gates,steepest])


# From the street of a deck to the edges of both platforms, wherever stairs go up.
func _climb(v: Volume,stand: Site.Stand) -> void:
	var at := stand.frame
	var level := stand.level-at.origin.y
	var parts := _parts(v,Vector2(at.origin.x,at.origin.z),380.)
	var origin := at.origin
	_ground(v,parts,origin)
	var street := CollisionShape3D.new()
	street.shape = WorldBoundaryShape3D.new()
	street.shape.plane = Plane(Vector3.UP,level)
	body.add_child(street)
	await physics_frame
	await physics_frame
	# Flights and bridges in the frame of the station.
	var flights := []
	var bridges := []
	var beside := 0
	for part in parts:
		if not part.solid: continue
		var p: Vector3 = at.affine_inverse()*part.t.origin
		var size: Vector3 = part.t.basis.get_scale()
		var tilt: float = (part.t.basis.orthonormalized()*Vector3.UP).y
		if absf(size.x-7.)<.01 and absf(absf(p.x)-33.)<.01 and tilt<.9: flights.append(Vector2(signf(p.x),p.z))
		if absf(size.x-5.2)<.01 and absf(absf(p.x)-23.5)<.01: bridges.append(Vector2(signf(p.x),p.z))
		# Beside the rails nothing stands on the platforms.
		if absf(p.z)<Site.Plan.HALL and absf(p.x)>4.95 and absf(p.x)<9. and p.y+size.y*.5>1.15 and p.y<4. and size.x<3.: beside += 1
	check(not flights.is_empty() and not bridges.is_empty(),"Stairs and bridges in %s"%stand.line.key)
	check(beside==0,"%d things stand beside the rails of %s"%[beside,stand.line.key])
	for one in flights:
		for other in flights: check(one==other or one.x!=other.x or absf(one.y-other.y)>30.,"Two flights in a row")
	for side: float in [-1.,1.]:
		check(flights.any(func(f: Vector2) -> bool: return f.x==side),"No stairs on side %d of %s"%[side,stand.line.key])
		for flight: Vector2 in flights:
			if flight.x!=side: continue
			for bridge: Vector2 in bridges:
				if bridge.x!=side or absf(bridge.y-flight.y)>140.: continue
				# Along the shops, over the bridge and to the edge.
				var top := 1.1
				var line: Array[Vector3] = []
				for p: Vector3 in [Vector3(33.,level,flight.y+20.),Vector3(33.,level,flight.y+16.5),Vector3(33.,top,flight.y-15.),Vector3(38.5,top,flight.y-16.),
					Vector3(38.5,top,bridge.y),Vector3(24.,top,bridge.y),Vector3(15.,top,bridge.y),Vector3(5.3,top,bridge.y)]: line.append(at.basis*Vector3(side*p.x,p.y,p.z))
				_walk(line,"Stairs at %s, bridge at %s of %s"%[flight,bridge,stand.line.key])
				# Down again.
				line.reverse()
				_walk(line,"Down the stairs at %s of %s"%[flight,stand.line.key])
	# Panes stand along the trench, the openings and the outer edge.
	var falls := 0
	for z in range(-339,341,13):
		for side: float in [-1.,1.]:
			for run: Array in [[16.,22.],[32.,24.],[38.5,42.5],[38.5,30.],[48.4,52.]]:
				var spot: Vector3 = at.basis*Vector3(side*run[0],1.2,z)
				var goal: Vector3 = at.basis*Vector3(side*run[1],1.2,z)
				walker.position = spot
				if walker.test_move(Transform3D(Basis.IDENTITY,spot),Vector3.ZERO): continue
				# Only from where there is a floor.
				if not walker.test_move(Transform3D(Basis.IDENTITY,spot),Vector3.DOWN*.4): continue
				walker.velocity = Vector3.ZERO
				for i in 120:
					var d := (goal-walker.position)*Vector3(1,0,1)
					if d.length()<.2: break
					_tick(d.normalized()*4.)
				falls += int(walker.position.y<.6)
	check(falls==0,"%d falls into the trench or off %s"%[falls,stand.line.key])
	print("%s  hall level %d, %d flights, %d bridges"%[stand.line.key,stand.level,flights.size(),bridges.size()])
