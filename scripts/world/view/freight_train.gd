extends Node3D
## The giant freight train: 24 cars of 52 m, 12 m wide and 15 m high. Two cars
## in its middle have a hold that people and vehicles can enter. Its place
## comes from shuttle_run.gd, the bodies follow, and whoever is in them.
const Kit := preload("res://scripts/world/view/freight_kit.gd")
const Guide := preload("res://scripts/world/ring/guideway.gd")
const Run := preload("res://scripts/world/ring/shuttle_run.gd")
const Along := preload("res://scripts/world/view/ride_along.gd")
const Mix := preload("res://scripts/audio/sound_mix.gd")
const Views := preload("res://scripts/world/view/ride_views.gd")
const MODEL := preload("res://assets/vehicles/freight_train.glb")
const UP := Vector3.UP
const CARS := 24
const CAR := 52.
const LONG := 51.4
const HOLDS := [11,12] # The cars to enter, counted from the rear.
const FLOOR := 3.4 # Above the deck, as high as a platform.
const HALF := 6.
const ROOF := 15.5
const DROP := .12 # It sinks onto its wheels without current.
const DOOR := Vector2(8.,5.)
const TOUCH := 17.
enum { NOSE, HULL, RACK, GAPS, HEAVY, RIDE }
const ORDER := [NOSE,RACK,RACK,HULL,GAPS,HEAVY,RACK,HULL,RACK,GAPS,HULL,RIDE,RIDE,HULL,RACK,RACK,HEAVY,GAPS,RACK,HULL,RACK,GAPS,RACK,NOSE]
const WALL := "7b8380" # Inside the hold.
const DEEP := "3f484b"
const RIB := "5f6a6d"
const STRIPE := "c02a1c"
const BOXES := ["8a5a44","5d7466","5f7488","a08c66","8f4c3a","a39a88"]
static var _meshes := {}
static var _hold_solids := []
static var _inner: ArrayMesh
static var _leaf: ArrayMesh
static var _stair: ArrayMesh


## Something to walk into, in one of the cars.
class Hold:
	var body: StaticBody3D
	var led := Transform3D.IDENTITY # Where everything in it was carried to so far.
	var leaves: Array[MeshInstance3D] = []
	var gate: CollisionShape3D
	var plate: Node3D
	var tread: CollisionShape3D
	var stair: Node3D
	var steps: Array[CollisionShape3D] = []
	var board: Label3D
	var lamps: Array[OmniLight3D] = []


signal carrying(moved: Transform3D, holds: Callable) # For each hold, with the traveller in one.

var run: Run
var rate := 1. # Share of its clock, below 1 while the world ahead is not there yet.
var guide: Guide
var side := 0.
var holds: Array[Hold] = []
var riding := -1 # The hold the traveller is in.
var solid := true
var _cars: Array[Node3D] = []
var _beams := [] # The headlights of both ends.
var _hum: AudioStreamPlayer3D
var _wind: AudioStreamPlayer3D


func setup(way: Guide,runs: Run,lane: float,enter: bool) -> void:
	guide = way
	run = runs
	side = lane
	solid = enter
	if _meshes.is_empty(): _shape()
	for i in CARS:
		var body: Node3D = Kit.body(self) if solid else Node3D.new()
		if not solid: add_child(body)
		_cars.append(body)
		var look := Kit.look(body,_meshes[ORDER[i]])
		if i==0: look.rotation.y = PI
		if not solid: continue
		_number(body,i)
		if ORDER[i]==RIDE: holds.append(_hold(body))
		else: Kit.solid(body,UP*(.5+(ROOF-.5)*.5),Vector3(HALF*2.,ROOF-.5,LONG))
	for i in [0,CARS-1]: _beams.append(_beam(_cars[i],PI if i==0 else 0.))
	Mix.ensure()
	_hum = _speaker(Mix.clip("metro",true),1400.,26.)
	_wind = _speaker(Mix.clip("wind_gap",true),900.,20.)
	_set_down()


# What the headlights throw on the track, and some of it back on the nose.
func _beam(body: Node3D,yaw: float) -> Array:
	var turn := Basis(UP,yaw)
	var beam := SpotLight3D.new()
	beam.spot_range = 220.
	beam.spot_angle = 24.
	beam.spot_attenuation = .7
	beam.light_energy = 16.
	beam.transform = Transform3D(turn*Basis(Vector3.RIGHT,-.03),turn*Vector3(0.,4.2,-LONG*.5-1.))
	var near := OmniLight3D.new()
	near.omni_range = 34.
	near.light_energy = 4.
	near.position = turn*Vector3(0.,9.,-LONG*.5-13.)
	for lamp: Light3D in [beam,near]:
		lamp.light_color = Color("fff1d2")
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 1500.
		lamp.distance_fade_length = 600.
		body.add_child(lamp)
	return [beam,near]


func _speaker(stream: AudioStream,reach: float,near: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = Mix.EFFECTS
	player.unit_size = near
	player.max_distance = reach
	add_child(player)
	return player


# --- Shape ------------------------------------------------------------------

static func _shape() -> void:
	var made := MODEL.instantiate()
	var kinds := {NOSE:^"NOSE",HULL:^"HULL",RACK:^"RACK",GAPS:^"GAPS",HEAVY:^"HEAVY",RIDE:^"RIDE"}
	for kind: int in kinds: _meshes[kind] = Kit.coat((made.get_node(kinds[kind]) as MeshInstance3D).mesh)
	made.free()
	var kit := _interior()
	_hold_solids = kit.solids
	_inner = kit.commit()
	kit = Kit.new()
	kit.box(Vector3(0.,.45,0.),Vector3(.2,.9,DOOR.x*.5),STRIPE)
	kit.box(Vector3(0.,3.8,0.),Vector3(.2,2.4,DOOR.x*.5),STRIPE)
	for z: float in [-1.,1.]: kit.box(Vector3(0.,1.75,z*(DOOR.x*.25-.2)),Vector3(.2,1.7,.4),STRIPE)
	kit.box(Vector3(0.,1.75,0.),Vector3(.05,1.7,DOOR.x*.5-.8),"",Kit.GLASS)
	kit.box(Vector3(0.,1.75,0.),Vector3(.05,1.7,DOOR.x*.5-.8),"9fc0bf",Kit.GLASS)
	for y: float in [3.,4.6]: kit.box(Vector3(0.,y,0.),Vector3(.3,.18,DOOR.x*.5-.2),"7d1c13")
	_leaf = kit.commit()
	kit = Kit.new()
	kit.box(Vector3(7.4,FLOOR-.06,-3.1),Vector3(3.2,.12,1.7),"6a6f6b",Kit.STEEL)
	# As wide as the door, with a rail where it is not the way down.
	kit.box(Vector3(6.85,FLOOR-.06,.85),Vector3(2.1,.12,6.2),"6a6f6b",Kit.STEEL)
	for y: float in [.5,1.]: kit.box(Vector3(7.86,FLOOR+y,.95),Vector3(.07,.07,6.),"d6a23c")
	for n in 4: kit.box(Vector3(7.86,FLOOR+.5,-2.05+n*2.),Vector3(.07,1.,.07),"d6a23c")
	kit.box(Vector3(6.85,FLOOR+1.,3.93),Vector3(2.1,.07,.07),"d6a23c")
	for n in 14: kit.box(Vector3(8.6,FLOOR-.1-n*.243,-2.05+n*.4),Vector3(1.4,.06,.38),"6a6f6b",Kit.STEEL)
	for x: float in [7.9,9.3]: kit.beam(Vector3(x,FLOOR-.2,-2.3),Vector3(x,-.02,3.3),.08,.3,"d6a23c")
	kit.beam(Vector3(9.3,FLOOR+.9,-2.3),Vector3(9.3,.95,3.3),.06,.06,"d6a23c")
	_stair = kit.commit()


## A box of 40 feet standing on a point.
static func container(kit: Kit,foot: Vector3,ink: String,ribs := true) -> void:
	kit.box(foot+UP*1.43,Vector3(2.4,2.84,12.16),ink)
	var dark := Color(ink).darkened(.22).to_html(false)
	for z: float in [-6.02,6.02]:
		for x: float in [-1.16,1.16]: kit.box(foot+Vector3(x,1.43,z),Vector3(.16,2.88,.18),dark)
	if ribs: for x: float in [-1.21,1.21]: for n in 9: kit.box(foot+Vector3(x,1.43,(n-4)*1.28),Vector3(.06,2.5,.5),dark)


# The inside of a car with a hold: a wide door on the right, windows at the
# height of the eyes and freight at both ends. The hull around it is a model,
# so the walls bump at their full thickness but only show their inner face.
static func _interior() -> Kit:
	var kit := Kit.new()
	var end := LONG*.5
	var both := func(at: Vector3,size: Vector3,shown_at: Vector3,shown: Vector3,ink: String,finish: int) -> void:
		kit.box(at,size,"",finish,true)
		kit.box(shown_at,shown,ink,finish)
	both.call(Vector3(0.,3.1,0.),Vector3(11.9,.6,LONG),Vector3(0.,3.1,0.),Vector3(11.5,.6,LONG-.3),"555b58",Kit.STEEL)
	both.call(Vector3(0.,13.6,0.),Vector3(11.8,.24,LONG),Vector3(0.,13.6,0.),Vector3(11.6,.24,LONG-.3),"596064",Kit.PAINT)
	for z: float in [-1.,1.]: both.call(Vector3(0.,8.,z*(end-.15)),Vector3(11.9,14.9,.3),Vector3(0.,8.5,z*(end-.2)),Vector3(11.6,10.2,.2),WALL,Kit.PAINT)
	for x: float in [-1.,1.]:
		var wall := func(from: float,to: float,low: float,top: float) -> void:
			var z := (from+to)*.5
			both.call(Vector3(x*5.86,(low+top)*.5,z),Vector3(.28,top-low,to-from),Vector3(x*5.79,(low+top)*.5,z),Vector3(.14,top-low,to-from),WALL,Kit.PAINT)
		var pane := func(from: float,to: float) -> void:
			kit.box(Vector3(x*5.86,5.15,(from+to)*.5),Vector3(.05,1.7,to-from),"9fc0bf",Kit.GLASS,true)
		wall.call(-end,-12.,2.9,13.6)
		wall.call(12.,end,2.9,13.6)
		wall.call(-12.,12.,2.9,FLOOR)
		if x<0.:
			wall.call(-12.,12.,FLOOR,4.3)
			wall.call(-12.,12.,6.,13.6)
			pane.call(-12.,12.)
			for z: float in [-12.,-6.,-4.28,4.28,6.,12.]: kit.box(Vector3(x*5.82,5.15,z),Vector3(.2,1.7,.24),RIB)
		else:
			for z: float in [-1.,1.]:
				wall.call(minf(z*4.,z*6.),maxf(z*4.,z*6.),FLOOR,13.6)
				wall.call(minf(z*6.,z*12.),maxf(z*6.,z*12.),FLOOR,4.3)
				wall.call(minf(z*6.,z*12.),maxf(z*6.,z*12.),6.,13.6)
				pane.call(minf(z*6.,z*12.),maxf(z*6.,z*12.))
				kit.box(Vector3(5.62,7.4,z*4.6),Vector3(.12,.5,.5),"fff1d2",Kit.GLOW)
			wall.call(-4.,4.,FLOOR+DOOR.y,13.6)
		for n in 7:
			var foot := 6.2 if x<0. or n!=3 else 9.9 # Over the door.
			kit.box(Vector3(x*5.6,(foot+13.6)*.5,-24.+n*8.),Vector3(.3,13.6-foot,.4),RIB)
	for n in 7: kit.box(Vector3(0.,13.3,-24.+n*8.),Vector3(11.2,.4,.4),RIB)
	for x: float in [-3.4,3.4]: for n in 3: kit.box(Vector3(x,13.05,-8.+n*8.),Vector3(.5,.14,3.),"ffe6bd",Kit.GLOW)
	# Freight, lashed to the floor.
	for z: float in [-1.,1.]:
		for a in 4: for b in 3:
			var roll := absi(hash(Vector3i(a,b,int(z)*3)))
			if b==2 and roll%3==0: continue
			container(kit,Vector3((a-1.5)*2.5,FLOOR,z*19.2)+UP*b*2.9,BOXES[roll%BOXES.size()],false)
		kit.solids.append([Vector3(0.,FLOOR+4.35,z*19.2),Vector3(10.,8.7,12.2),Basis.IDENTITY])
		for x: float in [-3.7,-1.25,1.25,3.7]: kit.beam(Vector3(x,FLOOR,z*11.6),Vector3(x,FLOOR+5.6,z*13.05),.07,.07,"c0a35a")
		kit.box(Vector3(0.,FLOOR+.012,z*11.3),Vector3(10.6,.024,.18),"d6a23c")
	for x: float in [-2.6,2.6]: kit.box(Vector3(x,FLOOR+.012,0.),Vector3(.12,.024,22.),"d6a23c")
	for n in 4: for x: float in [-4.2,4.2]: kit.box(Vector3(x,FLOOR+.02,-9.+n*6.),Vector3(.3,.04,.5),DEEP,Kit.STEEL)
	# Seats under the window for whoever comes along.
	kit.box(Vector3(-5.35,FLOOR+.42,0.),Vector3(.6,.1,9.),"6f6450",Kit.PAINT,true)
	kit.box(Vector3(-5.6,FLOOR+.7,0.),Vector3(.1,.36,9.),"6f6450")
	for n in 4: kit.box(Vector3(-5.35,FLOOR+.18,-3.9+n*2.6),Vector3(.5,.37,.12),DEEP,Kit.STEEL)
	# The box that sends the train off, beside the door.
	kit.box(Vector3(5.6,FLOOR+1.25,-5.),Vector3(.26,.8,.6),"59646a",Kit.STEEL,true)
	kit.box(Vector3(5.46,FLOOR+1.4,-5.),Vector3(.04,.24,.36),"8fd6b0",Kit.GLOW)
	return kit


func _hold(body: StaticBody3D) -> Hold:
	var hold := Hold.new()
	hold.body = body
	Kit.look(body,_inner)
	for one: Array in _hold_solids: Kit.solid(body,one[0],one[1],one[2])
	for way in 2: hold.leaves.append(Kit.look(body,_leaf))
	hold.gate = Kit.solid(body,Vector3(5.6,FLOOR+DOOR.y*.5,0.),Vector3(.3,DOOR.y,DOOR.x))
	hold.plate = Node3D.new()
	hold.plate.position = Vector3(5.72,FLOOR,0.)
	body.add_child(hold.plate)
	var kit := Kit.new()
	kit.box(Vector3(.5,0.,0.),Vector3(1.,.04,DOOR.x-.3),"7a7f7b",Kit.STEEL)
	for x: float in [.06,.94]: kit.box(Vector3(x,.024,0.),Vector3(.08,.01,DOOR.x-.3),"d6a23c")
	Kit.look(hold.plate,kit.commit())
	hold.tread = Kit.solid(body,Vector3.ZERO,Vector3(1.,.04,DOOR.x-.3))
	hold.stair = Node3D.new()
	body.add_child(hold.stair)
	Kit.look(hold.stair,_stair)
	hold.steps.append(Kit.solid(body,Vector3(7.4,FLOOR-.06,-3.1),Vector3(3.2,.12,1.7)))
	hold.steps.append(Kit.solid(body,Vector3(6.85,FLOOR-.06,.85),Vector3(2.1,.12,6.2)))
	hold.steps.append(Kit.solid(body,Vector3(7.86,FLOOR+.5,.95),Vector3(.08,1.1,6.)))
	hold.steps.append(Kit.solid(body,Vector3(6.85,FLOOR+.5,3.93),Vector3(2.1,1.1,.08)))
	var fall := Vector3(0.,-FLOOR,5.5)
	hold.steps.append(Kit.solid(body,Vector3(8.6,FLOOR*.5-.07,.5),Vector3(1.4,.12,fall.length()+.2),Basis.looking_at(fall.normalized(),UP)))
	hold.board = Label3D.new()
	hold.board.font_size = 72
	hold.board.pixel_size = .0045
	hold.board.modulate = Color("ffd07a")
	hold.board.outline_size = 0
	hold.board.double_sided = false
	hold.board.position = Vector3(5.55,FLOOR+DOOR.y+.85,0.)
	hold.board.rotation.y = -PI*.5
	hold.board.visibility_range_end = 60.
	body.add_child(hold.board)
	for z: float in [-7.,7.]:
		var lamp := OmniLight3D.new()
		lamp.position = Vector3(0.,11.5,z)
		lamp.light_color = Color("ffe6bd")
		lamp.light_energy = 2.2
		lamp.omni_range = 15.
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 160.
		lamp.distance_fade_length = 60.
		body.add_child(lamp)
		hold.lamps.append(lamp)
	return hold


# Its number, on both sides, and seen from the platform.
func _number(body: Node3D,i: int) -> void:
	var kind: int = ORDER[i]
	if kind==HEAVY: return
	var open := kind in [RACK,GAPS] # On the end posts there.
	var spot: Array = {NOSE:[22.5,8.9,2.7],HULL:[-21.6,9.3,3.2],RIDE:[-22.4,10.6,3.]}.get(kind,[-25.2,12.6,.62])
	for x: float in [-1.,1.]:
		var plate := Label3D.new()
		plate.text = "%02d" % (CARS-i)
		plate.font_size = 96
		plate.pixel_size = spot[2]/96.*(1. if open else 1.05)
		plate.modulate = Color("d9d6cc")
		plate.outline_size = 0
		plate.shaded = true
		plate.double_sided = false
		plate.position = Vector3(x*(5.99 if open else 6.075),spot[1],spot[0]*(-1. if i==0 else 1.))
		plate.rotation.y = x*PI*.5
		plate.visibility_range_end = 30. if open else 160.
		body.add_child(plate)


# --- On its way -------------------------------------------------------------

func car(i: int) -> Transform3D:
	return guide.chord(run.place+(i-(CARS-1)*.5)*CAR,TOUCH,side,(run.lifted-1.)*DROP)


# Inside a hold, for somebody's feet. With the stairs out, those as well.
func _inside(p: Vector3,hold: Hold) -> bool:
	var q := hold.body.transform.affine_inverse()*p
	if absf(q.z)>LONG*.5 or q.y<0. or q.y>13.4: return false
	if absf(q.x)<HALF+.25: return q.y>2.9
	return hold.stair.visible and q.x>0. and q.x<9.5 and absf(q.z)<4.


## How much of the open air gets to a place: all of it outside, less in a hold.
func airing(p: Vector3) -> float:
	return lerpf(.12,.7,run.open) if holds.any(func(hold: Hold) -> bool: return _inside(p,hold)) else 1.


# In the doorway, on its plate, or on the stairs.
func _between(hold: Hold,p: Vector3,wide: float) -> bool:
	var q := hold.body.transform.affine_inverse()*p
	if hold.stair.visible and q.x>4.9 and q.x<9.6 and absf(q.z)<4.6 and q.y>-.2 and q.y<6.: return true
	return q.x>5.6-wide and q.x<6.8+wide and absf(q.z)<DOOR.x*.5+wide and absf(q.y-FLOOR)<1.6


func step(dt: float,actor: CharacterBody3D,vehicles: Array,eye: Vector3) -> void:
	run.kept = false
	if solid: for hold in holds:
		if actor and _between(hold,actor.global_position,.45): run.kept = true
		for vehicle in vehicles: if _between(hold,vehicle.global_position,1.7): run.kept = true
	run.step(dt*rate)
	riding = -1
	if solid:
		var on := holds.any(func(hold: Hold) -> bool: return Along.aboard(_inside.bind(hold),actor))
		for n in holds.size():
			var place := car(HOLDS[n])
			var body := holds[n].body
			var hold := holds[n]
			# Many small steps far from the origin add up to a drift, unless
			# each one makes up for what the last ones missed.
			if hold.led.origin.distance_to(body.position)>.5: hold.led = body.transform
			var moved := place*hold.led.affine_inverse()
			hold.led = moved*hold.led
			# Things that lie in the car are found before it has moved.
			if on: carrying.emit(moved,func(p: Vector3) -> int: return 0 if _inside(p+UP*.1,hold) else -1)
			if Along.carry(moved,_inside.bind(hold),actor,vehicles,run.speed*rate): riding = n
	_set_down()
	for i in 2: for lamp: Light3D in _beams[i]: lamp.visible = run.powered and (_heads()>0)==(i==1)
	if solid: for hold in holds: _present(hold)
	_sound(eye)


func _set_down() -> void:
	for i in CARS:
		_cars[i].transform = car(i)
		if solid: _cars[i].force_update_transform()


func _present(hold: Hold) -> void:
	for way in 2: hold.leaves[way].position = Vector3(5.6,FLOOR,(way*2-1)*(DOOR.x*.25+run.open*(DOOR.x*.5-.1)))
	hold.gate.set_deferred(&"disabled",run.open>.6)
	var off := run.phase==Run.STRANDED
	var out := not off and run.open>.85
	hold.plate.visible = out
	hold.plate.rotation.z = (1.-run.lifted)*DROP/.95
	hold.tread.transform = Transform3D(hold.plate.basis,hold.plate.position+hold.plate.basis*Vector3(.5,-.005,0.))
	hold.tread.disabled = not out
	hold.stair.visible = off and run.open>.5
	for part in hold.steps: part.disabled = not hold.stair.visible
	for lamp in hold.lamps: lamp.light_energy = 2.2 if run.powered else .5


## Doors are pushed open by hand only where the train has come to a halt.
func force_doors() -> void:
	if run.phase==Run.STRANDED: run.open = 0. if run.open>.5 and not run.kept else 1.


## Whether somebody is on its track now, where nobody can stay while a
## kilometre of train goes past.
func hit(actor) -> bool:
	# Not before the front has gone by.
	return sweeps(actor.global_position,-.03)


## Where to lie or stand beside it, at the same place along the track.
func beside(p: Vector3) -> Vector3:
	var s := run.place
	for i in 3: s += (p-guide.place(s)).dot(guide.frame(s).basis*Vector3.FORWARD)
	var frame := guide.frame(s,side)
	var q := frame.affine_inverse()*p
	return frame*Vector3((HALF+1.3)*(signf(q.x) if side==0. else signf(side)),maxf(q.y,.3),q.z)


## Whether a train sweeps over a point within the next moments.
func sweeps(p: Vector3,dt: float) -> bool:
	if run.speed<1.: return false
	var s := run.place
	var way := run.way if run.stops.is_empty() else int(run.way_to_goal())
	for i in 3: s += (p-guide.place(s)).dot(guide.frame(s).basis*Vector3.FORWARD)
	var ahead := (s-run.place)*way
	if ahead<-CARS*CAR*.5 or ahead>CARS*CAR*.5+run.speed*dt: return false
	var q := guide.frame(s,side).affine_inverse()*p
	return absf(q.x)<HALF+.25 and q.y>-.5 and q.y<FLOOR-.5


# The train is long, so it is heard from its nearest part.
func _sound(eye: Vector3) -> void:
	var middle := guide.frame(run.place,side,4.)
	var near := clampf((eye-middle.origin).dot(middle.basis*Vector3.FORWARD),-CARS*CAR*.5,CARS*CAR*.5)
	if absf(near)<CARS*CAR*.5 and middle.origin.distance_to(eye)<2000.:
		for i in 2: near += (eye-guide.place(run.place+near)).dot(guide.frame(run.place+near).basis*Vector3.FORWARD)
		near = clampf(near,-CARS*CAR*.5,CARS*CAR*.5)
	var at := guide.frame(run.place+near,side,4.).origin
	var v := clampf(run.speed/167.,0.,1.2)
	for player: AudioStreamPlayer3D in [_hum,_wind]:
		if not player.stream: continue
		player.position = at
		if not player.playing: player.play()
	_hum.volume_linear = (.22+.8*pow(v,.7))*run.lifted
	_hum.pitch_scale = lerpf(.34,.95,v)
	_wind.volume_linear = pow(v,1.4)*1.4
	_wind.pitch_scale = lerpf(.7,1.3,v)


# --- Views from around it ---------------------------------------------------

## See ride_views.gd.
func subject() -> Views.Subject:
	var about := Views.Subject.new()
	about.of = self
	about.rail = func(away: float) -> Transform3D: return guide.frame(run.place+away,side)
	about.way = _heads
	about.speed = func() -> float: return run.speed*rate
	about.half = CARS*CAR*.5-(CAR-LONG)*.5
	about.high = ROOF
	about.cab = 4.8
	return about


# 1 or -1: the way it goes, at a stop the one it will go.
func _heads() -> int:
	if run.stops.is_empty(): return run.way
	if run.phase!=Run.WAITING: return int(run.way_to_goal())
	return run.way if run.goal+run.way>=0 and run.goal+run.way<run.stops.size() else -run.way
