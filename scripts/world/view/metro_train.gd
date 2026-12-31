extends Node3D
## Trains of the underground around the traveller, and the ride on them. Their
## places come from metro_service.gd. Close by they are solid, with doors and
## lights. Whoever stands in a car is taken along by the way it has moved, so
## walking about inside works like anywhere else.
const Service := preload("res://scripts/world/ring/metro_service.gd")
const Metro := Service.Metro
const Names := preload("res://scripts/world/view/metro_view.gd")
const MODEL := preload("res://assets/vehicles/metro_train.glb")
const Model := preload("res://scripts/world/view/car_model.gd")
const Power := preload("res://scripts/world/ring/metro_power.gd")
const Flow := preload("res://scripts/world/view/park_flow.gd")
const Mix := preload("res://scripts/audio/sound_mix.gd")
const UP := Vector3.UP
const BAY := Service.BAY
const SIDE := Service.Plan.Volume.SIDE
const HALF := 1.45 # Width of a car from the middle,
const LONG := 17.6 # its length,
const FLOOR := 1.1 # above the rails, as high as a platform,
const ROOF := 3.55
const DOORS := [-5.2,5.2] # Along a car, the same on both sides.
const DOOR := Vector2(1.5,2.1)
const SOLID := 200. # Metres within which trains have bodies,
const SOLID_KEPT := 240.
const SEEN := 900. # and within which they are drawn.
const BOARDS := 170.
const MOST := 4 # Solid trains at once.
const EASE := 1.2 # Comfortable braking.
const HARD := 2.6 # Somebody is on the track. Whoever steps out late is hit.
enum { MATT, METAL, GLOW, GLASS }
const ROUGH := {MATT:.8,METAL:.5,GLASS:.15}
const RUST := "71503c"
const BROW := 2.4 # Width of the front between its round corners.
const DARK := "2b3234"
const SIGN := 8.43 # Name of the next station over the windscreen, from the middle of an end car.
const FADING := Vector2(70.,100.) # Metres over which the lamp inside stops being a real one.
const LAMP := "ffe6bd"
const BOX := AABB(Vector3(-.6,.35,0.),Vector3(1.2,1.5,.36)) # Switches of a station, on the wall of a platform.
const BOX_AT := 7.9 # Along the platform, beside the way out.

signal said(text: String)
signal carried(moved: Transform3D, holds: Callable) # The traveller rides on.
signal departed(holds: Callable) # A train leaves without the traveller.

static var _meshes: Dictionary[StringName,Mesh] = {} # See car_model.gd.

class Unit:
	var train: Service.Train
	var flipped := false # The first car of the node is the last one of the train.
	var cars: Array[StaticBody3D] = []
	var gates := [] # Of each car: [side, shape] for every doorway,
	var leaves := [] # and the panels that slide.
	var plates: Array[Label3D] = []
	var lamps: Array[SpotLight3D] = []
	var hum: AudioStreamPlayer3D
	var bell: AudioStreamPlayer3D
	var skins := [] # What is painted, of each car,
	var air := [-1.,-1.,-1.] # and how much of it the sky can see.
	var ajar := -1.
	var rung := false

	func side() -> int: return -1 if flipped else 1 # Doors open on the right.
	func place(n: int) -> Transform3D:
		var car := train.car(Service.CARS-1-n if flipped else n)
		if flipped: car.basis = Basis(-car.basis.x,car.basis.y,-car.basis.z)
		return car

	## Car that holds a point, or -1.
	func holds(p: Vector3) -> int:
		for n in cars.size():
			var q := cars[n].transform.affine_inverse()*p
			if absf(q.x)<HALF+.02 and absf(q.z)<=Service.CAR*.5 and q.y>FLOOR-.4 and q.y<ROOF: return n
		return -1


var service: Service
var riding := false
var rate := 1. # Of the clock. The whole line waits for whoever holds up a train.
var units: Array[Unit] = []
var _spare: Array[Unit] = []
var _mine: Unit
var _stream
var _fleet: Array[MultiMeshInstance3D] = []
var _boards := {}
var _wait := 0.
var _told := []
# The survey runs beside the game.
var _task := -1
var _result := []
var _around := Vector2i.MAX
var _plans := []
var _stale := false


func setup(stream) -> void:
	_stream = stream
	if _meshes.is_empty(): _meshes = Model.meshes(MODEL,ROUGH,FADING)
	for last: bool in [false,true]:
		var row := MultiMeshInstance3D.new()
		row.multimesh = MultiMesh.new()
		row.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		row.multimesh.use_custom_data = true
		row.multimesh.mesh = _meshes[&"FAR_LAST" if last else &"FAR_MIDDLE"]
		row.custom_aabb = AABB(Vector3(-2e4,-1e3,-2e4),Vector3(4e4,8e3,4e4))
		add_child(row)
		_fleet.append(row)


# --- Shape ------------------------------------------------------------------

## What carries and stops people in a car, [middle, size], around the middle of
## its track at the height of the rails. The front of the last car is at -Z.
static func solids(last: bool) -> Array:
	var list := []
	var end := LONG*.5
	var front := -end+(.5 if last else 0.) # The corners of the front are round.
	# Floor, with sills that reach out to the platform and to the next car.
	list.append([Vector3(0,FLOOR-.11,(front+end)*.5),Vector3(HALF*2.,.22,end-front)])
	if last: list.append([Vector3(0,FLOOR-.11,(front-end)*.5),Vector3(BROW,.22,front+end)])
	for z: float in DOORS: list.append([Vector3(0,FLOOR-.04,z),Vector3(3.3,.07,DOOR.x)])
	for way: float in ([1.] if last else [-1.,1.]):
		list.append([Vector3(0,FLOOR-.075,way*(end+.2)),Vector3(1.4,.13,.8)])
		for x: float in [-.72,.72]: list.append([Vector3(x,FLOOR+1.05,way*(end+.16)),Vector3(.05,2.2,.4)])
	list.append([Vector3(0,ROOF+.1,0),Vector3(HALF*2.,.2,LONG)])
	# Walls between the doors, and over them.
	var spans := [[front,DOORS[0]-DOOR.x*.5],[DOORS[0]+DOOR.x*.5,DOORS[1]-DOOR.x*.5],[DOORS[1]+DOOR.x*.5,end]]
	for x: float in [-1.,1.]:
		var wall := x*(HALF-.05)
		for span: Array in spans: list.append([Vector3(wall,(FLOOR+ROOF)*.5,(span[0]+span[1])*.5),Vector3(.1,ROOF-FLOOR,span[1]-span[0])])
		for z: float in DOORS: list.append([Vector3(wall,(FLOOR+DOOR.y+ROOF)*.5,z),Vector3(.1,ROOF-FLOOR-DOOR.y,DOOR.x)])
		# Benches along the wall, and short ones by the ends.
		for bench: Vector2 in [Vector2(0.,7.8),Vector2(-7.3,1.9),Vector2(7.3,1.9)]:
			if last and bench.x<0.: continue
			list.append([Vector3(x*1.13,FLOOR+.42,bench.x),Vector3(.5,.09,bench.y)])
			list.append([Vector3(x*1.2,FLOOR+.19,bench.x),Vector3(.3,.38,bench.y)])
	# The way through to the next car, or the driver's empty stand.
	for way: float in [-1.,1.]:
		var z := way*(end-.05)
		if last and way<0.:
			list.append([Vector3(0,(FLOOR+ROOF)*.5,z),Vector3(BROW,ROOF-FLOOR,.1)])
			list.append([Vector3(0,FLOOR+.95,z+.4),Vector3(1.7,.12,.6)])
			list.append([Vector3(0,FLOOR+.45,z+.4),Vector3(1.5,.9,.4)])
			continue
		for x: float in [-1.,1.]: list.append([Vector3(x*(HALF+.68)*.5,(FLOOR+ROOF)*.5,z),Vector3(HALF-.68,ROOF-FLOOR,.1)])
		list.append([Vector3(0,(FLOOR+2.15+ROOF)*.5,z),Vector3(1.4,ROOF-FLOOR-2.15,.1)])
	return list


## A mesh of boxes, [middle, size, ink, finish].
static func _mesh(list: Array) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for finish in [MATT,METAL,GLOW,GLASS]:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var count := 0
		for box: Array in list:
			if box[3]!=finish: continue
			tool.set_color(Color(box[2]))
			count += 1
			_box(tool,box[0],box[1]*.5)
		if count==0: continue
		tool.set_material(Model.paint(finish,ROUGH))
		tool.commit(mesh)
	return mesh


static func _box(tool: SurfaceTool,c: Vector3,h: Vector3,lie := Basis.IDENTITY) -> void:
	for axis in 3:
		for way: float in [-1.,1.]:
			var n := Vector3.ZERO
			n[axis] = way
			var u := Vector3.ZERO
			u[(axis+1)%3] = way
			var v := n.cross(u)
			tool.set_normal(lie*n)
			for q: Vector2 in [Vector2(-1,-1),Vector2(1,1),Vector2(1,-1),Vector2(-1,-1),Vector2(-1,1),Vector2(1,1)]:
				tool.add_vertex(c+lie*((n+u*q.x+v*q.y)*h))


func _unit() -> Unit:
	if not _spare.is_empty(): return _spare.pop_back()
	var unit := Unit.new()
	for n in Service.CARS:
		var last := n!=1
		var body := StaticBody3D.new()
		body.collision_layer = 3
		body.set_meta(&"no_item_drop",true)
		add_child(body)
		unit.cars.append(body)
		# The last car looks the other way.
		var frame := Transform3D(Basis(UP,PI),Vector3.ZERO) if n==2 else Transform3D.IDENTITY
		var skins: Array[MeshInstance3D] = []
		for part: String in ["OUT","IN"]: skins.append_array(Model.put(body,_meshes[StringName(part+("_LAST" if last else "_MIDDLE"))],frame))
		for box: Array in solids(last): _solid(body,frame*Vector3(box[0]),box[1])
		var gates := []
		var leaves := []
		for side: int in [-1,1]:
			for z: float in DOORS:
				gates.append([side,_solid(body,Vector3(side*HALF,FLOOR+DOOR.y*.5,z),Vector3(.12,DOOR.y,DOOR.x))])
			for way in 2:
				# Turned about, a panel that slid forward slides back.
				var looks := Model.put(body,_meshes[[&"LEAF_A",&"LEAF_B"][way]],Transform3D(Basis(UP,PI),Vector3.ZERO) if side<0 else Transform3D.IDENTITY)
				skins.append_array(looks)
				leaves.append([side,(way*2-1)*side,looks[0]])
		unit.gates.append(gates)
		unit.leaves.append(leaves)
		unit.skins.append(skins)
		for way: float in [-1.,1.]:
			var plate := Label3D.new()
			plate.font_size = 64
			plate.pixel_size = .0021
			plate.modulate = Color("ffd07a")
			plate.outline_size = 0
			plate.double_sided = false
			plate.position = Vector3(0,ROOF-.12,way*(LONG*.5-.13)) if n==1 or way!=float(n-1) else Vector3(0,ROOF-.085,way*SIGN)
			if way>0.: plate.rotation.y = PI
			plate.visibility_range_end = 30.
			body.add_child(plate)
			unit.plates.append(plate)
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(0,ROOF-.5,0)
		lamp.light_color = Color(LAMP)
		lamp.light_energy = 1.1
		lamp.omni_range = 9.5
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = FADING.x
		lamp.distance_fade_length = FADING.y-FADING.x
		body.add_child(lamp)
	for n: int in [0,2]:
		var beam := SpotLight3D.new()
		beam.position = Vector3(0,FLOOR+.4,-LONG*.5-.9)*(1. if n==0 else -1.)+(Vector3.ZERO if n==0 else UP*(FLOOR+.4)*2.)
		if n==2: beam.rotation.y = PI
		beam.light_color = Color("fff1d2")
		beam.light_energy = 5.
		beam.spot_range = 60.
		beam.spot_angle = 26.
		unit.cars[n].add_child(beam)
		unit.lamps.append(beam)
	Mix.ensure()
	unit.hum = _speaker(unit.cars[1],Mix.clip("metro",true),120.)
	unit.bell = _speaker(unit.cars[1],Mix.clip("metro_bell"),45.)
	return unit


static func _solid(body: StaticBody3D,at: Vector3,size: Vector3) -> CollisionShape3D:
	var part := CollisionShape3D.new()
	part.shape = BoxShape3D.new()
	part.shape.size = size
	part.position = at
	body.add_child(part)
	return part


static func _speaker(body: Node3D,stream: AudioStream,reach: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = Mix.EFFECTS
	player.unit_size = 7.
	player.max_distance = reach
	player.position.y = 1.4
	body.add_child(player)
	return player


# --- Where everything is ----------------------------------------------------

# World bay at the origin of the scene.
func _origin() -> Vector2i:
	var grid = _stream.grid
	return Vector2i((grid.origin.start_x>>8)+grid.base.x*SIDE,(grid.origin.start_z>>8)+grid.base.y*SIDE)


func _offset(hop: Service.Hop) -> Vector3:
	var bay := Service.Towns._step(_origin(),hop.bays[0])
	return Vector3(bay.x+.5,0.,bay.y+.5)*BAY+UP*hop.level


## Names go by the square of the plan, like those on the walls.
func title(bay: Vector2i) -> String:
	var k := Service.Towns._step(_origin(),bay)
	return "%s%02d 站"%[String.chr(65+posmod(k.x,SIDE)),posmod(k.y,SIDE)+1]


func shift(delta: Vector3) -> void:
	for unit in units: for car in unit.cars: car.position += delta
	for board: Node3D in _boards.values(): board.position += delta


## The city was laid out anew.
func renew() -> void:
	_join()
	_result = []
	service = null
	riding = false
	_mine = null
	for unit in units.duplicate(): _drop(unit)
	for board: Node3D in _boards.values(): board.queue_free()
	_boards.clear()
	_around = Vector2i.MAX


## There is nothing to see of it from outside, in its tunnel.
func subject(): return null


func owns(body: Node) -> bool: return body.get_parent()==self
func near(_actor: CharacterBody3D) -> Dictionary: return {}
func air(_at: Vector3,_outside: Dictionary) -> Dictionary: return {}
func caption() -> String: return ""


func _exit_tree() -> void: _join()


func _join() -> void:
	if _task>=0: WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1


func _survey(eye: Vector3) -> void:
	var grid = _stream.grid
	if _task>=0:
		if not WorkerThreadPool.is_task_completed(_task): return
		_join()
		service.adopt(_result[0])
		for hop: Service.Hop in _result[1]: hop.state = _result[1][hop]
		_result = []
	var here: Vector2i = Service.Towns.around(_origin()+grid.cell(eye))
	var known: Array = grid.plans.keys()
	if known!=_plans:
		_plans = known
		_stale = true
	if not _stale and _around!=Vector2i.MAX and maxi(absi(here.x-_around.x),absi(here.y-_around.y))<3: return
	_around = here
	_stale = false
	# What the job reads must not change under it.
	var maps := []
	var first: Vector2i = _origin()-grid.base*SIDE
	for id: Vector2i in known: maps.append([Service.Towns.around(first+id*SIDE),grid.plans[id].history.city.viaducts.metro])
	var open: Array = service.hops.values().filter(func(hop: Service.Hop) -> bool: return hop.state==Service.UNKNOWN)
	var made := []
	_result = made
	_task = WorkerThreadPool.add_task(_look.bind(service,Rect2i(here,Vector2i.ONE).grow(9),maps,open,_stream.present,made),false,"Metro service")


static func _look(plan: Service,area: Rect2i,maps: Array,open: Array,evolved: bool,made: Array) -> void:
	var near := func(bay: Vector2i) -> Array:
		for map: Array in maps:
			var k := Service.Towns._step(map[0],bay)
			if Rect2i(0,0,SIDE,SIDE).has_point(k): return [map[1],k]
		return []
	var hops := plan.survey(area)
	var states := {}
	for hop: Service.Hop in hops+open:
		if hop.state==Service.UNKNOWN: states[hop] = plan.judge(hop,near) if evolved else Service.OPEN
	made.append(hops)
	made.append(states)


# Plans that decide where the trains close by can go.
func _want(eye: Vector3) -> void:
	var ids: Array[Vector2i] = []
	var grid = _stream.grid
	var first: Vector2i = _origin()-grid.base*SIDE
	for hop: Service.Hop in service.hops.values():
		if hop.state!=Service.UNKNOWN or hop.slot<0: continue
		var close := false
		for n in 2:
			var bay := Service.Towns._step(_origin(),hop.ends[n])
			var p := Vector3(bay.x+.5,0.,bay.y+.5)*BAY
			if Vector2(p.x-eye.x,p.z-eye.z).length()<700. and absf(hop.level-eye.y)<60.: close = true
			if _mine and hop.names[n]==_mine.train.hop.names[_mine.train.goal()]: close = true
		if not close: continue
		for bay in hop.bays:
			var id: Vector2i = grid.parent(Service.Towns._step(first,bay))
			if not id in ids and ids.size()<3 and grid.valid(id*SIDE): ids.append(id)
	ids.sort()
	grid.want(ids)


# --- Every tick -------------------------------------------------------------

func step(delta: float,actor: CharacterBody3D,_vehicles := []) -> void:
	if not _stream or not _stream.grid: return
	if not service:
		if not Service.Towns._on: return
		service = Service.new(Service.Plan.shared(_stream.grid.plans.values()[0].history.city.plan.volume.data))
	var lens := get_viewport().get_camera_3d()
	if not actor and not lens: return
	var eye := actor.global_position if actor else lens.global_position
	_survey(eye)
	_hold(delta,actor)
	service.now += delta*rate
	_advance(actor)
	_gather(eye)
	_wait -= delta
	if _wait<=0.:
		_wait = .5
		_want(eye)
		_notices(eye)
	for unit in units: _present(unit,delta)
	_tell(actor)


# The rider, and a clock that waits for people.
func _hold(delta: float,actor: CharacterBody3D) -> void:
	_mine = null
	if actor: for unit in units: if unit.holds(actor.global_position)>=0: _mine = unit
	riding = _mine!=null
	var goal := 1.
	var pace := 0.
	var strength := EASE
	if actor: for unit in units:
		var t := unit.train
		var stood := t.stood()
		var stop := false
		if unit==_mine:
			if stood<0.:
				if not _built(t): stop = true
			elif stood<Service.OPENS.x: stop = not _stream.supported(actor.global_position)
			elif stood<Service.CLOSES.x and stood>Service.CLOSES.x-.4:
				# Somebody lying in a car is not driven away.
				stop = not service.settled(t.hop,t.way) or not _stream.supported(actor.global_position) or (actor.has_method("incapacitated") and actor.incapacitated())
		if _opens(t) and stood>Service.CLOSES.x-.1 and stood<Service.CLOSES.y and _between(unit,actor.global_position): stop = true
		if unit!=_mine and _blocked(unit,actor.global_position):
			stop = true
			strength = HARD
		if stop:
			goal = 0.
			pace = maxf(pace,t.pace())
	if goal<rate and pace<.3: rate = 0.
	else: rate = move_toward(rate,goal,delta*strength/maxf(pace,3.))


# Whether the tunnel ahead is there to be seen.
func _built(t: Service.Train) -> bool:
	var base := _offset(t.hop)
	var far := Service.HALF+t.pace()*t.pace()/(2.*EASE)+44.
	var s := Service.HALF
	while s<far:
		var k: Vector2i = _stream.grid.key_at(base+t.place(s))
		if not _stream.tiles.has(k) or _stream.tiles[k].detail==_stream.Bay.Detail.FAR: return false
		s += 24.
	return true


# In a doorway of the open side.
func _between(unit: Unit,p: Vector3) -> bool:
	for car in unit.cars:
		var q := car.transform.affine_inverse()*p
		q.x *= unit.side()
		if q.x<1. or q.x>1.95 or absf(q.y-FLOOR)>.6: continue
		for z: float in DOORS: if absf(q.z-z)<DOOR.x*.5+.15: return true
	return false


# On the track ahead, too close to pass.
func _blocked(unit: Unit,p: Vector3) -> bool:
	var t := unit.train
	if t.stood()>=Service.CLOSES.x: t = service.after(t)
	elif t.stood()>=0.: return false
	var q := p-_offset(t.hop)
	if t.place(0.).distance_to(q)>140.: return false
	var far := Service.HALF+t.pace()*t.pace()/(2.*HARD)+7.
	var s := Service.HALF-1.
	while s<far:
		var d := q-t.place(s)
		if d.y>-1. and d.y<FLOOR-.15 and Vector2(d.x,d.z).length()<1.8: return true
		s += 1.5
	return false


func _advance(actor: CharacterBody3D) -> void:
	for unit in units:
		var old := unit.train
		unit.train = service.follow(old)
		if unit.train.key()!=old.key():
			if unit.train.hop==old.hop: unit.flipped = not unit.flipped
			if unit!=_mine: departed.emit(unit.holds)
		var base := _offset(unit.train.hop)
		if unit==_mine: _take_along(unit,base,actor)
		_set_down(unit,base)


# Each car takes along what is in it, before it has moved itself. In a bend
# they do not all turn alike.
func _take_along(unit: Unit,base: Vector3,actor: CharacterBody3D) -> void:
	var mine := unit.holds(actor.global_position)
	# From the front, or a thing that moved ahead would be taken for one of the next car.
	var order := range(Service.CARS)
	if unit.flipped: order.reverse()
	for n: int in order:
		var now := unit.place(n)
		now.origin += base
		var moved := now*unit.cars[n].transform.affine_inverse()
		carried.emit(moved,func(p: Vector3) -> int: return n if unit.holds(p)==n else -1)
		if n!=mine: continue
		if actor.has_method("carried"): actor.carried(moved,unit.train.pace()*rate)
		else: actor.global_position = moved*actor.global_position


func _set_down(unit: Unit,base: Vector3) -> void:
	for i in unit.cars.size():
		var place := unit.place(i)
		place.origin += base
		unit.cars[i].transform = place
		# Commit the moving floor before the traveller's own step of this tick.
		unit.cars[i].force_update_transform()


func _gather(eye: Vector3) -> void:
	var rows: Array = [[],[]]
	var near := []
	var solid := {}
	for unit in units.duplicate():
		if unit!=_mine and unit.cars[1].position.distance_to(eye)>SOLID_KEPT: _drop(unit)
		else: solid[unit.train.key()] = true
	for hop: Service.Hop in service.hops.values():
		if hop.state!=Service.OPEN or hop.slot<0: continue
		var base := _offset(hop)
		if hop.at(hop.length*.5).distance_to(eye-base)>hop.length*.6+SEEN: continue
		for t in service.trains(hop):
			if solid.has(t.key()): continue
			var d := (t.place(0.)+base).distance_to(eye)
			if d<SOLID: near.append([d,t,base])
			elif d<SEEN: _draw(t,base,rows)
	near.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0])
	for one: Array in near:
		if units.size()>=MOST:
			_draw(one[1],one[2],rows)
			continue
		var unit := _unit()
		unit.train = one[1]
		unit.flipped = false
		unit.ajar = -1.
		unit.rung = unit.train.stood()>Service.CLOSES.x-2.
		units.append(unit)
		for car in unit.cars:
			car.show()
			car.process_mode = Node.PROCESS_MODE_INHERIT
			car.collision_layer = 3
		_set_down(unit,one[2])
	for n in 2:
		var many: MultiMesh = _fleet[n].multimesh
		if many.instance_count<rows[n].size(): many.instance_count = rows[n].size()+12
		many.visible_instance_count = rows[n].size()
		for i in rows[n].size():
			many.set_instance_transform(i,rows[n][i][0])
			many.set_instance_custom_data(i,Color(rows[n][i][1],0.,0.))


func _draw(t: Service.Train,base: Vector3,rows: Array) -> void:
	for n in Service.CARS:
		var place := t.car(n)
		place.origin += base
		if n==2: place.basis = Basis(-place.basis.x,place.basis.y,-place.basis.z)
		rows[1 if n!=1 else 0].append([place,t.sky(n)])


func _drop(unit: Unit) -> void:
	units.erase(unit)
	_spare.append(unit)
	unit.hum.stop()
	for car in unit.cars:
		car.hide()
		car.collision_layer = 0


# --- What is seen and heard of a solid train --------------------------------

func _present(unit: Unit,_delta: float) -> void:
	var t := unit.train
	var stood := t.stood()
	var open := Service.doors(stood) if stood>0. and _opens(t) else 0.
	if open!=unit.ajar:
		if unit.ajar>=0.:
			if unit.ajar==0.: _sound("door_open",unit)
			elif unit.ajar==1.: _sound("door_close",unit)
		unit.ajar = open
		for n in unit.cars.size():
			for gate: Array in unit.gates[n]: gate[1].disabled = gate[0]==unit.side() and open>.35
			for leaf: Array in unit.leaves[n]:
				var slid: float = leaf[1]*open*DOOR.x*.48 if leaf[0]==unit.side() else 0.
				leaf[2].position = Vector3(leaf[0]*.035 if slid!=0. else 0.,0.,slid)
	for n in unit.cars.size():
		var air := t.sky(Service.CARS-1-n if unit.flipped else n)
		if air==unit.air[n]: continue
		unit.air[n] = air
		for skin: MeshInstance3D in unit.skins[n]: skin.set_instance_shader_parameter("open_air",air)
	if stood<0.: unit.rung = false
	elif stood>Service.CLOSES.x-2. and not unit.rung:
		unit.rung = true
		if unit.bell.stream: unit.bell.play()
	unit.lamps[0].visible = not unit.flipped
	unit.lamps[1].visible = unit.flipped
	var pace := t.pace()*rate
	if unit.hum.stream:
		unit.hum.volume_linear = .16+.75*pow(clampf(pace/20.,0.,1.),.8)
		unit.hum.pitch_scale = lerpf(.55,1.35,clampf(pace/20.,0.,1.))
		if not unit.hum.playing: unit.hum.play(randf()*unit.hum.stream.get_length())
	var text := "下一站  "+title(t.hop.ends[t.goal()]) if stood<0. else title(t.hop.ends[t.goal()])
	if unit.plates[0].text!=text: for plate in unit.plates: plate.text = text


func _sound(name_: String,unit: Unit) -> void:
	var stream := Mix.clip(name_)
	if not stream: return
	for n in unit.cars.size():
		var player := _speaker(unit.cars[n],stream,28.)
		player.volume_db = -8.
		player.finished.connect(player.queue_free)
		player.play()


# --- Words ------------------------------------------------------------------

func _tell(actor: CharacterBody3D) -> void:
	if not actor or not _mine:
		_told = []
		return
	var t := _mine.train
	var stood := t.stood()
	var news := []
	if stood>=0. and stood<Service.CLOSES.y: news = ["at",t.key(),title(t.hop.ends[t.goal()])+("到了。" if _opens(t) else "停電，車門不開。")] if not _told.is_empty() else ["on",t.key(),"上車了，"+_bound(t)+"。"]
	elif stood>-14. and stood<0.: news = ["soon",t.key(),"即將抵達 "+title(t.hop.ends[t.goal()])+"。"]
	elif stood<0. and t.age>1.: news = ["next",t.key(),"下一站 "+title(t.hop.ends[t.goal()])+"。"]
	if news.is_empty() or (not _told.is_empty() and _told[1]==news[1] and (_told[0]==news[0] or _told[0]=="on" and news[0]=="at")): return
	_told = news
	said.emit(news[2])


# Without current in the station the doors stay shut.
func _opens(t: Service.Train) -> bool: return live(t.hop.names[t.goal()])


## What has current, for whoever mends it.
var power: Power:
	get: return _stream.halts


func live(station: int) -> bool: return not _stream.present or _stream.halts.live(station)


func _bound(t: Service.Train) -> String:
	var stops := service.bound(t)
	if stops[0]==stops[1]: return "往 "+title(stops[0])
	return "往 "+title(stops[1])+"，下一站 "+title(stops[0])


# Boards above the platforms of the stations close by.
func _notices(eye: Vector3) -> void:
	var grid = _stream.grid
	var keep := {}
	var here: Vector2i = grid.key_at(eye)
	for i in range(-1,2):
		for k in range(-1,2):
			var bay := here+Vector2i(i,k)
			var id: Vector2i = grid.parent(bay)
			if not grid.plans.has(id): continue
			var metro: Metro = grid.plans[id].history.city.viaducts.metro
			for s in metro.on_deck(grid.local(bay)):
				var at: Vector3 = s.at+grid.local_offset(id)
				if (at+UP*Metro.PLATFORM).distance_to(eye)>BOARDS or (_stream.present and metro.fallen.has(s.key())): continue
				keep[s.id] = true
				if not _boards.has(s.id):
					_boards[s.id] = _board(s)
					add_child(_boards[s.id])
				_boards[s.id].position = at
				_write(_boards[s.id],s)
	for id: int in _boards.keys():
		if keep.has(id): continue
		_boards[id].queue_free()
		_boards.erase(id)


func _board(s: Metro.Station) -> Node3D:
	var board := Node3D.new()
	board.set_meta(&"hop",0)
	for u: int in [-1,1]:
		# Two across the platform, for those who walk along it, and two that
		# face whoever comes down the stairs.
		var texts: Array[Label3D] = []
		for t: float in [-32.5+6.5,32.5-6.5]:
			_panel(board,s.to(t,u*7.,Metro.PLATFORM+3.5)-s.at,s.along,texts)
		for t: float in [-12.3,12.3]:
			_panel(board,s.to(t,u*5.2,Metro.PLATFORM+3.5)-s.at,s.side(),texts)
		board.set_meta(&"left" if u<0 else &"right",texts)
	if _stream.present and Power.faulty(s.id):
		var pair := []
		for u: int in [-1,1]: pair.append(_switches(board,s,u))
		board.set_meta(&"boxes",pair)
		_light(board,s)
	return board


# --- Current of a station ---------------------------------------------------

func _switches(board: Node3D,s: Metro.Station,u: int) -> Node3D:
	var out := -s.side()*u
	var box := switch_box(s.id,Transform3D(Basis(UP.cross(out),UP,out),s.to(BOX_AT*u,u*Metro.WIDE,Metro.PLATFORM)-s.at))
	board.add_child(box)
	return box


## Switches that restore the current of a station, with their back to a wall.
static func switch_box(id: int,at: Transform3D) -> StaticBody3D:
	var box := StaticBody3D.new()
	box.collision_layer = 3
	box.transform = at
	box.set_meta(&"station",id)
	var look := MeshInstance3D.new()
	look.mesh = _mesh([[BOX.get_center(),BOX.size,"59666a",METAL],[Vector3(-.29,1.1,.37),Vector3(.54,1.36,.03),"6d7a78",METAL],
		[Vector3(.29,1.1,.37),Vector3(.54,1.36,.03),"6d7a78",METAL],[Vector3(.06,1.05,.4),Vector3(.04,.26,.05),DARK,METAL],
		[Vector3(0,1.9,.18),Vector3(1.26,.08,.42),"b97b32",MATT],[Vector3(-.4,3.2,.08),Vector3(.12,2.6,.12),DARK,MATT]])
	box.add_child(look)
	_solid(box,BOX.get_center(),BOX.size)
	var lamp := MeshInstance3D.new()
	lamp.mesh = SphereMesh.new()
	lamp.mesh.radius = .09
	lamp.mesh.height = .18
	lamp.position = Vector3(.4,2.04,.2)
	box.add_child(lamp)
	var words := Label3D.new()
	words.font_size = 56
	words.pixel_size = .0019
	words.outline_size = 9
	words.position = Vector3(0,1.45,.41)
	words.visibility_range_end = 40.
	box.add_child(words)
	box.set_meta(&"lamp",lamp)
	box.set_meta(&"label",words)
	return box


# The walls of a mended station were built dark. Its lamps hang on the board.
func _light(board: Node3D,s: Metro.Station) -> void:
	var on := live(s.id)
	for box: Node3D in board.get_meta(&"boxes"): show_current(box,on)
	board.set_meta(&"station",s)
	if not on: return
	var strips := []
	for u: int in [-1,1]:
		for n in 10:
			var t := -58.5+n*13.
			for x: float in [6.2,11.2]:
				strips.append([s.to(t+6.5,u*x,Metro.ROOF-.14)-s.at,(s.along*5.+s.side()*.32).abs()+UP*.16,LAMP,GLOW])
			if n%3: continue
			var lamp := OmniLight3D.new()
			lamp.position = s.to(-52.+n*13.,8.6*u,Metro.ROOF-.7)-s.at
			lamp.light_color = Color("ffdfb0")
			lamp.light_energy = 1.5
			lamp.omni_range = 16.
			lamp.distance_fade_enabled = true
			lamp.distance_fade_begin = 90.
			lamp.distance_fade_length = 40.
			board.add_child(lamp)
	var row := MeshInstance3D.new()
	row.name = "Lit"
	row.mesh = _mesh(strips)
	row.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board.add_child(row)


## After a repair.
static func show_current(box: Node3D,on: bool) -> void:
	var ink := Flow.RUNS if on else Flow.STOPS
	box.get_meta(&"lamp").material_override = Flow._lamp(ink)
	box.get_meta(&"label").modulate = ink
	box.get_meta(&"label").text = "車站配電箱\n"+("供電中" if on else "停電")


func relight() -> void:
	for board: Node3D in _boards.values():
		if board.has_meta(&"boxes") and not board.has_node("Lit") and live(board.get_meta(&"station").id): _light(board,board.get_meta(&"station"))
	_wait = 0.


func switches() -> Array:
	var found := []
	for board: Node3D in _boards.values(): if board.has_meta(&"boxes"): found.append_array(board.get_meta(&"boxes"))
	return found


## Where a ray meets the switches of a station.
func box_at(eye: Vector3,ray: Vector3,limit: float) -> Dictionary: return aim(switches(),eye,ray,limit)


static func aim(boxes: Array,eye: Vector3,ray: Vector3,limit: float) -> Dictionary:
	for box: Node3D in boxes:
		var pose := box.global_transform.affine_inverse()
		var point = BOX.grow(.06).intersects_ray(pose*eye,pose.basis*ray)
		if point==null: continue
		var p := box.global_transform*Vector3(point)
		if eye.distance_to(p)<limit: return {"kind":"power","id":box.get_meta(&"station"),"box":box,"point":p,"pos":box.global_position,"distance":eye.distance_to(p)}
	return {}


static func _panel(board: Node3D,at: Vector3,out: Vector3,texts: Array[Label3D]) -> void:
	var high := Metro.ROOF-Metro.PLATFORM-3.9
	var plate := MeshInstance3D.new()
	plate.mesh = _mesh([[Vector3.ZERO,Vector3(4.6,.82,.14),"16262b",MATT],[Vector3(-1.9,.4+high*.5,0.),Vector3(.05,high,.05),"16262b",MATT],[Vector3(1.9,.4+high*.5,0.),Vector3(.05,high,.05),"16262b",MATT]])
	plate.transform = Transform3D(Basis(UP.cross(out),UP,out),at)
	board.add_child(plate)
	for way: float in [-1.,1.]:
		var text := Label3D.new()
		text.font_size = 72
		text.pixel_size = .0036
		text.modulate = Color("ffd07a")
		text.outline_size = 0
		text.double_sided = false
		text.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		text.visibility_range_end = 90.
		text.position.z = way*.085
		if way<0.: text.rotation.y = PI
		plate.add_child(text)
		texts.append(text)


func _write(board: Node3D,s: Metro.Station) -> void:
	for u: int in [-1,1]:
		var words := departures(s.id,u)
		for text: Label3D in board.get_meta(&"left" if u<0 else &"right"): text.text = words
	_crossing(board,s)


## What the board of one platform says.
func departures(station: int,way: int) -> String:
	if not live(station): return "本站停電，列車不開門\n修好月台牆邊的配電箱"
	for one: Array in service.arrivals(station,way):
		var t: Service.Train = one[1]
		if t.stood()>=Service.CLOSES.x: continue
		var left: float = one[0]
		var when := "約 %d 秒"%(ceili(left/5.)*5)
		if t.stood()>=0.: when = "停靠中"
		elif left<12.: when = "即將進站"
		elif left>=60.: when = "約 %d 分 %02d 秒"%[ceili(left/5.)*5/60,ceili(left/5.)*5%60]
		var stops := service.bound(t)
		return ("往 %s    %s"%[title(stops[1]),when])+("" if stops[0]==stops[1] else "\n下一站  "+title(stops[0]))
	if service.arrivals(station,-way).is_empty():
		return "尚無列車資料" if service.at_station.get(station,[]).any(func(hop: Service.Hop) -> bool: return hop.state==Service.UNKNOWN) else "停止營運"
	return "本月台無列車\n請到對面月台搭車"


# Rails on which a train that turned back changes to its own track.
func _crossing(board: Node3D,s: Metro.Station) -> void:
	var turning := []
	for hop: Service.Hop in service.at_station.get(s.id,[]):
		if hop.state==Service.OPEN and hop.slot>=0 and not service.onward(hop,-Service._away(hop,s.id)): turning.append(hop)
	var mark := hash(turning.map(func(hop: Service.Hop) -> int: return hop.id))
	if board.get_meta(&"hop")==mark: return
	board.set_meta(&"hop",mark)
	if board.has_meta(&"rails"): board.get_meta(&"rails").queue_free()
	var rails := MeshInstance3D.new()
	board.set_meta(&"rails",rails)
	board.add_child(rails)
	if turning.is_empty(): return
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_color(Color(RUST))
	for hop: Service.Hop in turning:
		var way := Service._away(hop,s.id)
		var t := service._train(hop,way,0)
		t.age = 0.
		var bay := Service.Towns._step(hop.bays[0],hop.ends[0 if way>0 else 1])
		var shifted := Vector3(bay.x,0.,bay.y)*BAY
		for v: float in [-.72,.72]:
			var p := t.place(Service.SWITCH.x,v)-shifted
			for n in range(1,17):
				var q := t.place(lerpf(Service.SWITCH.x,Service.SWITCH.y,n/16.),v)-shifted
				var lie := Basis.looking_at(q-p,UP)
				_box(tool,(p+q)*.5+UP*.11,Vector3(.04,.085,p.distance_to(q)*.5+.01),lie)
				p = q
	tool.set_material(Model.paint(METAL,ROUGH))
	rails.mesh = tool.commit()
