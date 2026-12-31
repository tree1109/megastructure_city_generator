extends Node3D
## High-speed trains that can be boarded, and the ride on them. Their places
## come from express_service.gd. The cars around the traveller are drawn in
## full and are solid, all others are one light mesh. Whoever stands in a car
## is taken along by the way it has moved.
const Service := preload("res://scripts/world/ring/express_service.gd")
const Car := preload("res://scripts/world/view/express_car.gd")
const Along := preload("res://scripts/world/view/ride_along.gd")
const Mix := preload("res://scripts/audio/sound_mix.gd")
const Views := preload("res://scripts/world/view/ride_views.gd")
const UP := Vector3.UP
const FULL := 190. # Metres within which a car is drawn in full,
const FULL_KEPT := 215.
const SOLID := 48. # and within which it is solid.
const SOLID_KEPT := 60.
const DIMLY := 1000. # Beyond that the simplest shape will do.
const CALM := 2500. # Trains beyond are only moved now and then.
const EASE := 1.2 # Comfortable braking.
const HARD := 2.6 # Somebody is on the track. Whoever steps out late is hit.
const NEED := 300. # Megawatts for all trains at full speed.
const AIR := .74 # Share of it that goes into the air.
const HAND := 1.4 # Seconds to pull a door open.
const AJAR := .55 # A door that is less open than this lets nobody through,
const SHUT := 5.3 # which it is so many seconds before the start.
const DIM := .75 # Share of the lamps that is out without power.
const COLLECTORS := [3,8]
const OUT := .085 # A door comes out of the wall by this much
const SLIDE := 1.08 # and moves this far along it.

signal said(text: String)
signal carried(moved: Transform3D,holds: Callable) # For each car, before it moves with the traveller aboard. `holds` gives a number, or -1.
signal departed(holds: Callable) # A train leaves without them.


## A car that is drawn in full.
class Coach:
	var kind: int
	var root := Node3D.new()
	var body := StaticBody3D.new()
	var doors := [] # Side, place along the car, leaf, barrier, how far it is open.
	var skins: Array[GeometryInstance3D] = []
	var strips: MeshInstance3D
	var beams: MeshInstance3D
	var beam: SpotLight3D
	var lights: Array[OmniLight3D] = []
	var screens: Array[Label3D] = []

	func solid() -> bool: return body.process_mode!=Node.PROCESS_MODE_DISABLED


class Unit:
	var train: Service.Train
	var coaches: Dictionary[int,Coach] = {} # By number, counted along the line.
	var far: Array[Transform3D] = [] # Places of the others,
	var ends: Array[Transform3D] = [] # with those of both noses,
	var tops: Array[Transform3D] = [] # and of the collectors,
	var lost: Array[Transform3D] = [] # and all of it once more where
	var tips: Array[Transform3D] = [] # little is left to see.

	func lists() -> Array: return [far,ends,tops,lost,tips]
	var pulled := {} # Doors opened by hand: car and door to [amount, wanted].
	var frames: Array[Transform3D] = [] # Of all cars, while some are drawn in full.
	var open := 0. # How far the doors at the platform are.
	var sealed := false # They stay shut at this stop.
	var rung := false
	var away := INF # Metres from the eye.
	var hum: AudioStreamPlayer3D
	var gust: AudioStreamPlayer3D # Air that the train throws aside.
	var bell: AudioStreamPlayer3D

	## Car that holds a point, or -1.
	func holds(p: Vector3) -> int:
		for n in coaches: if coaches[n].solid() and within(n,p): return n
		return -1

	## The same for things that lie in a car, however far away it is.
	func within(n: int,p: Vector3) -> bool:
		if frames.is_empty(): return false
		var q := frames[n].affine_inverse()*p
		# On the outside of a bend the cars stand a little apart. The nose has no inside.
		if absf(q.x)>1.74 or absf(q.z)>Service.CAR*.5+.03 or q.y<Car.FLOOR-.4 or q.y>3.4: return false
		return n>0 and n<Service.CARS-1 or (q.z if n else -q.z)>Car.BOW

	func lies(p: Vector3) -> int:
		for n in Service.CARS: if within(n,p): return n
		return -1


var service: Service
var origin := Vector3.ZERO # Point of the line's own metres that is the origin of the scene.
var rate := 1. # Of the clock. The line waits for people and for power.
var haste := 1. # For trying things out.
var limit := 1. # Share of the speed for which there is a world ahead.
var opens := Callable() # Asked at each stop with the train until its doors may open. Always, without it.
var dark := Callable() # Whether a stop is without power. None is, without it.
var reach := INF # Metres from the eye within which there are trains.
var powered := true
var units: Array[Unit] = []
var car := -1 # The traveller rides in it.
var _mine: Unit
var _share := 1. # Of the full speed that the power allows.
var _waits := "" # What holds the trains up,
var _held := false # and whether it is somebody in their way.
var _spare := [[],[],[]]
var _fleet: Array[MultiMeshInstance3D] = []
var _told := []
var _beat := 0
var _refresh := 0.
var _census := 0.
static var _dark: StandardMaterial3D
static var _ahead: StandardMaterial3D
static var _behind: StandardMaterial3D


func setup(plan: Service) -> void:
	service = plan
	if not _dark:
		_dark = _flat("55564f")
		_ahead = _flat("fff4dc")
		_behind = _flat("e0402c")
	for mesh: Mesh in [Car.distant(false),Car.distant(true),Car.collector(),Car.skyline(false),Car.skyline(true)]:
		var row := MultiMeshInstance3D.new()
		row.multimesh = MultiMesh.new()
		row.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		row.multimesh.use_custom_data = true
		row.multimesh.mesh = mesh
		row.multimesh.instance_count = plan.count*Service.CARS
		_tint(row.multimesh)
		row.multimesh.visible_instance_count = 0
		row.custom_aabb = AABB(Vector3(-4e4,-1e3,-4e4),Vector3(8e4,4e3,8e4))
		add_child(row)
		_fleet.append(row)
	Mix.ensure()


## Goes on with the timetable of a route around another place. `base` is the
## point of its own metres that is the origin of the scene.
func adopt(plan: Service,base: Vector3) -> void:
	plan.now = service.now
	service = plan
	origin = base
	_census = 0.


# Trains come into view and leave it.
func _count(eye: Vector3) -> void:
	var ids := service.near(service.track.find(eye+origin).x if reach<INF else 0.,reach)
	for n in range(units.size()-1,-1,-1):
		var unit := units[n]
		if unit.train.n in ids or unit==_mine or not unit.coaches.is_empty(): continue
		_dismiss(unit)
	for n in ids:
		if units.any(func(unit: Unit) -> bool: return unit.train.n==n): continue
		var unit := Unit.new()
		unit.train = service.train(n)
		if not unit.train: continue
		unit.sealed = opens.is_valid() and unit.train.stood()>=0.
		unit.open = 0. if unit.sealed else unit.train.doors()
		unit.hum = _speaker(Mix.clip("metro",true),260.)
		unit.gust = _speaker(Mix.clip("wind_gap",true),340.)
		unit.bell = _speaker(Mix.clip("metro_bell"),60.)
		units.append(unit)


# In the open air, and lit as far as there is power.
func _tint(many: MultiMesh) -> void:
	for i in many.instance_count: many.set_instance_custom_data(i,Color(1.,0. if powered else DIM,0.))


func _dismiss(unit: Unit) -> void:
	for n: int in unit.coaches.keys(): _drop(unit,n)
	unit.hum.queue_free()
	unit.gust.queue_free()
	unit.bell.queue_free()
	units.erase(unit)


static func _flat(ink: String) -> StandardMaterial3D:
	var paint := StandardMaterial3D.new()
	paint.albedo_color = Color(ink)
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return paint


func _speaker(stream: AudioStream,reach: float) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	player.bus = Mix.EFFECTS
	player.unit_size = 9.
	player.max_distance = reach
	add_child(player)
	return player


# --- Power --------------------------------------------------------------------

## What the feeder gives. Too little of it slows all trains down.
func set_supply(on: bool,megawatts: float) -> void:
	powered = on and megawatts>0.
	_share = 1.
	if not powered: _share = 0.
	elif megawatts<NEED:
		var low := 0.
		for i in 24:
			var middle := (low+_share)*.5
			if draw_at(middle)>megawatts: _share = middle
			else: low = middle
	for unit in units: for coach: Coach in unit.coaches.values(): _light(coach)
	for row in _fleet: _tint(row.multimesh)


static func draw_at(share: float) -> float: return NEED*(AIR*share*share*share+(1.-AIR)*share)


func share() -> float: return _share


## Everything stands still, so that doors may be opened by hand.
func halted() -> bool: return not powered and rate==0.


# --- Cars ---------------------------------------------------------------------

func _coach(kind: int) -> Coach:
	if not _spare[kind].is_empty():
		var again: Coach = _spare[kind].pop_back()
		again.root.show()
		for door: Array in again.doors: door[4] = -1.
		return again
	var coach := Coach.new()
	coach.kind = kind
	var front := kind!=Car.MIDDLE
	var turn := Transform3D(Basis(UP,PI),Vector3.ZERO) if kind==Car.REAR else Transform3D.IDENTITY
	add_child(coach.root)
	coach.root.add_child(coach.body)
	coach.body.collision_layer = 3
	coach.body.set_meta(&"no_item_drop",true)
	coach.body.process_mode = PROCESS_MODE_DISABLED
	_look(coach,Car.outside(front),turn,1.)
	_look(coach,Car.inside(front),turn,.42)
	coach.strips = _look(coach,Car.lamps(front),turn,1.)
	for box: Array in Car.solids(front): _solid(coach.body,turn*Vector3(box[0]),box[1])
	for z: float in Car.doors(front):
		for side: int in [-1,1]:
			var place: float = (turn*Vector3(0,0,z)).z
			var leaf := _look(coach,Car.leaf(),Transform3D.IDENTITY,1.)
			var gate := _solid(coach.body,Vector3(side*1.64,Car.FLOOR+Car.DOOR.y*.5,place),Vector3(.12,Car.DOOR.y,Car.DOOR.x))
			coach.doors.append([side,place,leaf,gate,-1.])
	for z: float in ([4.] if front else [-6.2,6.2]):
		var lamp := OmniLight3D.new()
		lamp.position = turn*Vector3(0,3.,z)
		lamp.light_color = Color(Car.LAMP)
		lamp.omni_range = 11.
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = Car.FADING.x
		lamp.distance_fade_length = Car.FADING.y-Car.FADING.x
		coach.root.add_child(lamp)
		coach.lights.append(lamp)
	for way: float in ([1.] if front else [-1.,1.]):
		var text := Label3D.new()
		text.font_size = 56
		text.pixel_size = .0019
		text.modulate = Color("ffd07a")
		text.outline_size = 0
		text.double_sided = false
		text.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		text.visibility_range_end = 26.
		text.transform = turn*Transform3D(Basis(UP,PI if way>0. else 0.),Vector3(0,3.18,way*(Car.SALOON-.065)))
		coach.root.add_child(text)
		coach.screens.append(text)
	if front:
		coach.beams = _look(coach,Car.beams(),turn,1.)
		coach.beam = SpotLight3D.new()
		coach.beam.transform = turn*Transform3D(Basis.IDENTITY,Vector3(0,1.4,Car.TIP-.4))
		coach.beam.light_color = Color("fff1d2")
		coach.beam.light_energy = 6.
		coach.beam.spot_range = 90.
		coach.beam.spot_angle = 22.
		coach.root.add_child(coach.beam)
	return coach


func _look(coach: Coach,mesh: Mesh,at: Transform3D,sky: float) -> MeshInstance3D:
	var looks := Car.Model.put(coach.root,mesh,at)
	for look in looks: look.set_instance_shader_parameter("open_air",sky)
	coach.skins.append_array(looks)
	return looks[0]


static func _solid(body: StaticBody3D,at: Vector3,size: Vector3) -> CollisionShape3D:
	var part := CollisionShape3D.new()
	part.shape = BoxShape3D.new()
	part.shape.size = size
	part.position = at
	body.add_child(part)
	return part


# Batteries keep a little light on when the wire is dead.
func _light(coach: Coach) -> void:
	coach.strips.material_override = null if powered else _dark
	for lamp in coach.lights: lamp.light_energy = 1.2*(1. if powered else 1.-DIM)
	for skin in coach.skins: skin.set_instance_shader_parameter("dark",0. if powered else DIM)


static func _kind(n: int) -> int: return Car.REAR if n==0 else (Car.FRONT if n==Service.CARS-1 else Car.MIDDLE)


# --- Every tick ---------------------------------------------------------------

func shift(delta: Vector3) -> void:
	origin -= delta
	for unit in units:
		for coach: Coach in unit.coaches.values(): coach.root.position += delta
		for list: Array[Transform3D] in unit.lists()+[unit.frames]:
			for i in list.size(): list[i].origin += delta


func step(delta: float,actor: CharacterBody3D,eye: Vector3,vehicles := []) -> void:
	_census -= delta
	if _census<=0.:
		_census = .5
		_count(eye)
	_mine = null
	car = -1
	if actor: for unit in units:
		var n := unit.holds(actor.global_position+UP*.3)
		if n<0: continue
		_mine = unit
		car = n
	_pull(delta,actor)
	_hold(delta,actor)
	service.now += delta*rate*(1. if _held else haste)
	_beat += 1
	for unit: Unit in units.duplicate():
		_move(unit,actor,eye,vehicles)
	_deal()
	_refresh -= delta
	for unit in units: _present(unit,eye)
	if _refresh<=0.: _refresh = .4
	_tell(actor)


# A clock that waits for people and follows the power.
func _hold(delta: float,actor: CharacterBody3D) -> void:
	var goal := minf(_share,limit)
	var pace := 0.
	var fall := 0. # What the rate has to lose in a second for people's sake.
	var spot = null
	_waits = "停電" if not powered else ("前方載入中" if limit<.05 else "")
	_held = false
	for unit in units:
		if not unit.pulled.is_empty():
			goal = 0.
			if powered: _waits = "等車門關好"
		if unit.away>CALM and unit!=_mine: continue
		var t := unit.train
		pace = maxf(pace,t.pace())
		_swing(unit,delta)
		if not actor: continue
		# Somebody lying in a car is not driven away.
		if unit==_mine and t.stood()>0. and t.left()<Service.CLOSES.x+.4 and actor.has_method("incapacitated") and actor.incapacitated():
			goal = 0.
			_held = true
			fall = INF
		if t.stood()>Service.OPENS.x and t.left()<Service.CLOSES.x+.1 and unit.open>AJAR and _between(unit,actor.global_position,t.side()):
			goal = 0.
			_held = true
			var time := t.left()-SHUT
			fall = INF if time<.1 else maxf(fall,rate*rate*.5/(time-.05))
			if powered: _waits = "有人在車門口"
		if unit==_mine: continue
		if spot==null: spot = service.track.find(actor.global_position+origin)
		var gap := _gap(t,spot)
		if gap==INF: continue
		goal = 0.
		_held = true
		fall = maxf(fall,HARD/maxf(t.pace(),.3))
		if powered: _waits = "軌道上有人"
	var flow := delta*(1. if _held else haste)
	if goal>rate: rate = move_toward(rate,goal,flow*Service.PUSH/maxf(pace,2.))
	elif pace*rate<.3: rate = goal
	else: rate = move_toward(rate,goal,flow*maxf(fall,EASE/maxf(pace,3.)))


# The doors follow the timetable, once there is something to step out on.
func _swing(unit: Unit,delta: float) -> void:
	var t := unit.train
	if t.stood()<0.: unit.sealed = opens.is_valid()
	elif unit.sealed and t.left()>Service.CLOSES.x+2.: unit.sealed = not opens.call(t)
	unit.open = move_toward(unit.open,0. if unit.sealed else t.doors(),delta*haste)


# Metres to somebody on the rails ahead, if it is time to brake for them.
func _gap(t: Service.Train,spot: Vector3) -> float:
	var standing := t.stood()>=0.
	if standing and t.left()>Service.CLOSES.x: return INF
	if spot.z<-1.2 or spot.z>Car.FLOOR-.15: return INF
	var leg := t.next if standing else t.leg
	if absf(spot.y-leg.lane(spot.x))>1.95: return INF
	var gap := (spot.x-t.middle())*leg.way-Service.HALF
	if gap<-Service.HALF*2.-1. or gap>maxf(60.,t.pace()*t.pace()/(2.*HARD)+12.): return INF
	return maxf(0.,gap)


# In a doorway on one side, or on any with 0.
func _between(unit: Unit,p: Vector3,side: int) -> bool:
	for coach: Coach in unit.coaches.values():
		if not coach.solid(): continue
		var q := coach.root.transform.affine_inverse()*p
		if absf(q.x)<1.34 or absf(q.x)>1.98 or absf(q.y-Car.FLOOR)>.7: continue
		if side and signf(q.x)!=side: continue
		for door: Array in coach.doors: if absf(q.z-door[1])<Car.DOOR.x*.5+.15: return true
	return false


func _move(unit: Unit,actor: CharacterBody3D,eye: Vector3,vehicles: Array) -> void:
	var before := unit.train
	unit.train = service.train(before.n)
	if not unit.train:
		_dismiss(unit)
		return
	if unit==_mine: _take_along(unit,actor,vehicles)
	elif before.stood()>=0. and unit.train.stood()<0. and not unit.frames.is_empty(): departed.emit(unit.lies)
	unit.away = (service.track.at(unit.train.middle())-origin).distance_to(eye)
	if unit!=_mine and unit.away>CALM and not unit.frames.is_empty() and (_beat+unit.train.n)%5 and haste==1.: return
	unit.frames.clear()
	for list: Array[Transform3D] in unit.lists(): list.clear()
	for n in Service.CARS:
		var at := service.frame(unit.train,n,origin)
		unit.frames.append(at)
		var kind := _kind(n)
		var d := at.origin.distance_to(eye)
		if n in COLLECTORS and d<DIMLY: unit.tops.append(at)
		# The eye may be at the other end of the train.
		if unit==_mine: d = minf(d,at.origin.distance_to(actor.global_position))
		var coach: Coach = unit.coaches.get(n)
		if coach and d>FULL_KEPT and not (unit==_mine and n==car):
			_drop(unit,n)
			coach = null
		elif not coach and d<FULL:
			coach = _coach(kind)
			unit.coaches[n] = coach
			_light(coach)
		if not coach:
			if kind==Car.MIDDLE: (unit.far if d<DIMLY else unit.lost).append(at)
			else: (unit.ends if d<DIMLY else unit.tips).append(at if kind==Car.FRONT else Transform3D(at.basis*Basis(UP,PI),at.origin))
			continue
		coach.root.transform = at
		var solid := d<(SOLID_KEPT if coach.solid() else SOLID)
		if solid!=coach.solid(): coach.body.process_mode = PROCESS_MODE_INHERIT if solid else PROCESS_MODE_DISABLED
		# The floor is in place before the traveller's own step of this tick.
		if solid: coach.body.force_update_transform()


# Each car takes along what is in it. In a bend they do not all turn alike.
func _take_along(unit: Unit,actor: CharacterBody3D,vehicles: Array) -> void:
	if unit.frames.is_empty(): return
	var moves: Array[Transform3D] = []
	for n in Service.CARS:
		moves.append(service.frame(unit.train,n,origin)*unit.frames[n].affine_inverse())
	if moves[0]==Transform3D.IDENTITY and moves[-1]==Transform3D.IDENTITY: return
	# From the front, or a thing that moved ahead would be taken for one of the next car.
	var order := range(Service.CARS)
	if unit.train.leg.way>0: order.reverse()
	for n: int in order:
		carried.emit(moves[n],func(p: Vector3) -> int: return n if unit.within(n,p) else -1)
		Along.carry(moves[n],func(p: Vector3) -> bool: return unit.within(n,p),actor if n==car else null,vehicles,speed(unit.train))


func _drop(unit: Unit,n: int) -> void:
	var coach := unit.coaches[n]
	unit.coaches.erase(n)
	coach.root.hide()
	coach.body.process_mode = PROCESS_MODE_DISABLED
	_spare[coach.kind].append(coach)


func _deal() -> void:
	var counts := [0,0,0,0,0]
	for k in _fleet.size():
		# More trains than there ever were.
		var many := _fleet[k].multimesh
		if many.instance_count>=units.size()*Service.CARS: continue
		many.instance_count = units.size()*Service.CARS+Service.CARS*4
		_tint(many)
	for unit in units:
		var lists := unit.lists()
		for k in _fleet.size():
			for at: Transform3D in lists[k]:
				_fleet[k].multimesh.set_instance_transform(counts[k],at)
				counts[k] += 1
	for k in _fleet.size(): _fleet[k].multimesh.visible_instance_count = counts[k]


# --- Doors --------------------------------------------------------------------

func _pull(delta: float,actor: CharacterBody3D) -> void:
	for unit in units:
		for key: Vector2i in unit.pulled.keys():
			var door: Array = unit.pulled[key]
			if powered: door[1] = false
			if not door[1] and door[0]>AJAR and actor and _between(unit,actor.global_position,0): continue
			door[0] = move_toward(door[0],1. if door[1] else 0.,delta/HAND)
			if door[0]==0. and not door[1]: unit.pulled.erase(key)


## Closed or opened door within reach that answers to a hand now, as
## [place, car, door, unit], or nothing.
func handle(p: Vector3) -> Array:
	if not halted(): return []
	var best := 1.7
	var found := []
	for unit in units:
		for n in unit.coaches:
			var coach := unit.coaches[n]
			if not coach.solid(): continue
			var q := coach.root.transform.affine_inverse()*p
			for i in coach.doors.size():
				var door: Array = coach.doors[i]
				if _ajar(unit,n,i)>.5 and not unit.pulled.has(Vector2i(n,i)): continue
				var d := Vector2(absf(q.x-door[0]*1.64),q.z-door[1]).length()
				if d>=best or q.y<-.8 or q.y>2.: continue
				best = d
				found = [coach.root.transform*Vector3(door[0]*1.64,q.y,door[1]),n,i,unit]
	return found


func handle_text(p: Vector3) -> String:
	var found := handle(p)
	if found.is_empty(): return ""
	return "關上車門" if found[3].pulled.get(Vector2i(found[1],found[2]),[0.,false])[1] else "手動拉開車門"


func use_handle(p: Vector3) -> void:
	var found := handle(p)
	if found.is_empty(): return
	var key := Vector2i(found[1],found[2])
	var door: Array = found[3].pulled.get_or_add(key,[0.,false])
	door[1] = not door[1]
	_sound("door_open" if door[1] else "door_close",found[0])


func _ajar(unit: Unit,n: int,i: int) -> float:
	var door: Array = unit.coaches[n].doors[i]
	var open := unit.open if door[0]==unit.train.side() else 0.
	return maxf(open,unit.pulled.get(Vector2i(n,i),[0.])[0])


# --- Views from around it -----------------------------------------------------

## The train that the traveller rides in, or else the closest one.
func subject() -> Views.Subject:
	var unit := _mine
	if units.is_empty(): return null
	if not unit:
		unit = units[0]
		for one in units: if one.away<unit.away: unit = one
	var about := Views.Subject.new()
	about.of = unit
	about.rail = _rail.bind(unit)
	about.way = func() -> int: return unit.train.way()
	about.speed = func() -> float: return speed(unit.train)
	about.half = Service.HALF-Service.CAR*.5-Car.TIP
	about.high = Car.HIGH
	about.cab = 2.4
	return about


func _rail(away: float,unit: Unit) -> Transform3D:
	var middle := unit.train.middle()
	var wanted := middle+away
	var s := clampf(wanted,4.,service.track.length-4.)
	# Farther off the lane of its ends goes on, whatever points lie there.
	var reach := Service.HALF+8.
	var a := service.track.at(s-4.,unit.train.leg.lane(clampf(s-4.,middle-reach,middle+reach)),origin)
	var b := service.track.at(s+4.,unit.train.leg.lane(clampf(s+4.,middle-reach,middle+reach)),origin)
	return Transform3D(Basis.looking_at(b-a,UP),(a+b)*.5+(b-a)*.125*(wanted-s))


# --- What is seen and heard ---------------------------------------------------

func _present(unit: Unit,eye: Vector3) -> void:
	var t := unit.train
	if unit.coaches.is_empty():
		if unit.hum.playing: unit.hum.stop()
		if unit.gust.playing: unit.gust.stop()
		return
	var near: Coach = null
	var least := INF
	for n in unit.coaches:
		var coach := unit.coaches[n]
		var d := coach.root.position.distance_squared_to(eye)
		if d<least:
			least = d
			near = coach
		for i in coach.doors.size():
			var door: Array = coach.doors[i]
			var open := _ajar(unit,n,i)
			if door[4]==open: continue
			if d<1600. and door[4]>=0. and unit.pulled.is_empty() and (door[4]==0. or door[4]==1.):
				_sound("door_open" if door[4]==0. else "door_close",coach.root.transform*Vector3(door[0]*1.6,2.,door[1]))
			door[4] = open
			var at := Vector3(door[0]*OUT*smoothstep(0.,.15,open),0.,door[1]-signf(door[1])*SLIDE*open)
			door[2].transform = Transform3D(Basis.IDENTITY if door[0]>0 else Basis(UP,PI),at)
			door[3].disabled = open>AJAR
		if coach.beams:
			var leads := (coach.kind==Car.FRONT)==(t.way()>0)
			coach.beams.material_override = _ahead if leads else _behind
			coach.beam.visible = leads and powered
	if _refresh<=0.:
		var text := title(t.leg.to) if t.stood()>=0. else "下一站  %s    %d km/h"%[title(t.leg.to),roundi(speed(t)*3.6)]
		if service.turns(t.leg): text = "折返中" if t.stood()>=0. else "往車庫折返    %d km/h"%roundi(speed(t)*3.6)
		if not powered: text = "停電，列車暫停行駛" if rate==0. else "停電，列車減速中"
		for coach: Coach in unit.coaches.values(): for screen in coach.screens: if screen.text!=text: screen.text = text
	unit.hum.position = near.root.position+UP
	unit.gust.position = unit.hum.position
	unit.bell.position = unit.hum.position
	if t.stood()<0.: unit.rung = false
	elif t.left()<Service.BELL and not unit.rung:
		unit.rung = true
		if unit.bell.stream and t.left()>Service.CLOSES.y: unit.bell.play()
	if unit.hum.stream:
		var fast := clampf(speed(t)/Service.SPEED,0.,1.)
		unit.hum.volume_linear = .12+.8*pow(fast,.7)
		unit.hum.pitch_scale = lerpf(.5,1.7,fast)
		if not unit.hum.playing: unit.hum.play(randf()*unit.hum.stream.get_length())
	if unit.gust.stream:
		var rush := pow(clampf(speed(t)/Service.SPEED,0.,1.),1.7)
		unit.gust.volume_linear = rush*(.22 if unit==_mine else 1.1)
		unit.gust.pitch_scale = lerpf(.8,1.35,rush)
		if not unit.gust.playing: unit.gust.play(randf()*unit.gust.stream.get_length())


func _sound(clip: String,at: Vector3) -> void:
	var stream := Mix.clip(clip)
	if not stream: return
	var player := _speaker(stream,28.)
	player.position = at
	player.volume_db = -8.
	player.finished.connect(player.queue_free)
	player.play()


# --- Words --------------------------------------------------------------------

func title(stop: int) -> String: return service.title(stop)


func speed(t: Service.Train) -> float: return t.pace()*rate


func riding() -> Service.Train: return _mine.train if _mine else null


## How much of the open air gets to a place: all of it outside, little in a car.
func airing(p: Vector3) -> float:
	for unit in units: if unit.holds(p)>=0: return lerpf(.04,.35,unit.open)
	return 1.


## Why the trains wait, or nothing.
func waits() -> String: return _waits


## How long so many seconds of the timetable take with the power there is.
func due(seconds: float) -> float: return seconds/maxf(_share,.05)


func _tell(actor: CharacterBody3D) -> void:
	if not actor or not _mine:
		_told = []
		return
	var t := _mine.train
	var stood := t.stood()
	var leg := t.next if stood>=0. else t.leg
	var toward := service.toward(leg) if leg else ""
	var there := title(t.leg.to)
	var doors := "車站停電，車門不會打開。" if dark.is_valid() and dark.call(t.leg.to) else "右側開門。"
	var key := [t.n,t.leg.to,t.leg.way]
	var news := []
	if service.turns(t.leg):
		if stood<0. and t.t>2. and powered: news = ["turn","列車往車庫折返。留在車上，稍後會回到剛才的車站。"]
	elif stood>=0. and t.left()>Service.CLOSES.y:
		var start := "%d 秒後開車"%ceili(due(t.left())) if powered else "停電中，等候發車"
		news = ["on","上車了，%s，%s。"%["這班車到此折返" if service.turns(leg) else toward,start]] if _told.is_empty() else ["at",there+"到了，"+doors]
	elif not powered: return
	elif stood<0. and stood>-25.: news = ["soon","即將抵達 "+there+"，"+doors]
	elif stood<0. and t.t>2.: news = ["next","%s，%s。"%[toward,"下一站是終點" if toward=="往 "+there else "下一站 "+there]]
	if news.is_empty() or (not _told.is_empty() and _told[1]==key and (_told[0]==news[0] or _told[0]=="on" and news[0]=="at")): return
	_told = [news[0],key]
	said.emit(news[1])


static func clock(seconds: float) -> String:
	var whole := ceili(seconds/5.)*5
	if whole<60: return "約 %d 秒"%whole
	return "約 %d 分 %02d 秒"%[whole/60,whole%60]


## What the board of one platform says.
func departures(stop: int,side: int) -> String:
	var due := service.arrivals(stop,side)
	if due.is_empty(): return "本月台無列車\n請到對面月台搭車"
	if not powered: return "停電\n列車暫停行駛"
	for one: Array in due:
		var next := service.after(one[1])
		if not next: continue
		var when := "即將進站"
		if one[0]<=0.:
			var left: float = service.dwell+one[0]
			if left<Service.CLOSES.x: continue
			when = "停靠中，%d 秒後開車"%ceili(due(left)) if rate>0. else "停靠中，等候發車"
		elif rate==0.: when = "暫停行駛"
		elif one[0]>=12.: when = clock(due(one[0]))
		if service.turns(next): return "本站終點    %s\n留在車上可隨車折返"%when
		var toward := service.toward(next)
		return "%s    %s"%[toward,when]+("" if toward=="往 "+title(next.to) else "\n下一站  "+title(next.to))
	return ""
