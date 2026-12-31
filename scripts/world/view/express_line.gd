extends Node3D
## The high-speed railway of the world, as one of the rides of ring_stream.gd.
## The trains around the traveller follow one timetable, express_route.gd, that
## is laid on a thread and laid anew as they get on. Stations close by are
## fitted out by express_station.gd. All trains that are in view on other lines
## are left to trunk_train.gd.
const Route := preload("res://scripts/world/ring/express_route.gd")
const Station := preload("res://scripts/world/view/express_station.gd")
const Train := Station.Train
const Car := Station.Car
const Trunk := Route.Trunk
const Plan := Route.Plan
const Ring := Plan.Ring
const Metro := Station.Metro
const Climate := preload("res://scripts/world/ring/room_climate.gd")
const Power := preload("res://scripts/world/ring/express_power.gd")
const FLOOR := Car.FLOOR
const UP := Vector3.UP
const FITTED := 900. # Metres to the stations that are fitted out,
const FITTED_KEPT := 1100.
const KEEP := 6000. # and to a line that is still the one of the traveller.
const LOOK := 128. # Metres between two points of the track ahead,
const BACK := 256. # from behind the traveller
const AHEAD := 6144.
const COMING := 8000. # Before a stop, when its surroundings are due.
signal said(text: String)
signal carried(moved: Transform3D,holds: Callable)
signal departed(holds: Callable)

var riding := false
var route: Route
var trains := Train.new()
var stations: Dictionary[Vector4i,Station] = {} # By line.
var now := 0. # Seconds on the clock of this railway, which waits for people.
var power: Power:
	get: return _stream.rail_halts
var _stream
var _task := Thread.new()
var _next: Route
var _plan: Plan # Belongs to the thread while that runs.
var _survey := 0.
var _notice := 0.
var _mount := 0.


func setup(stream) -> void:
	_stream = stream
	add_child(trains)
	trains.reach = Trunk.SIGHT
	trains.opens = _opens
	trains.dark = func(number: int) -> bool: return not _live(number)
	trains.said.connect(func(text: String) -> void: said.emit(text))
	trains.carried.connect(func(moved: Transform3D,holds: Callable) -> void: carried.emit(moved,holds))
	trains.departed.connect(func(holds: Callable) -> void: departed.emit(holds))
	_stream.feed.rail_supply_changed.connect(func(on: bool,megawatts: float) -> void: if route: trains.set_supply(on,megawatts))


# --- The timetable ------------------------------------------------------------

func _exit_tree() -> void: _join()


func _join() -> void:
	if _next: _next.stopped = true
	if _task.is_started(): _task.wait_to_finish()
	_next = null


# World metres of the origin of the scene.
func _here() -> Vector2i: return Vector2i(_stream.grid.world_x(Vector3.ZERO),_stream.grid.world_z(Vector3.ZERO))


func _base(way: Route) -> Vector3:
	var here := _here()
	return Vector3(Ring.along(here.x-way.anchor.x),0.,here.y-way.anchor.y)


# Where the scene has the track of the route.
func _spot(p: Vector3) -> Vector3: return route.track.find(p+trains.origin)


func _follow(eye: Vector3,delta: float) -> void:
	if _next:
		if _task.is_alive(): return
		var laid: bool = _task.wait_to_finish()
		var made := _next
		_next = null
		if laid: _take(made)
		return
	_survey -= delta
	if _survey>0.: return
	_survey = 1.
	if route:
		var place := _spot(eye)
		var away := Vector2(place.y,place.z).length()
		if riding or away<KEEP:
			if route.room(place.x)<Route.EDGE: _lay(_part(place.x).plain.key,eye,route)
			return
	var closest := _closest(eye)
	if closest and not (route and route.home==closest.key and route.parts.is_empty()): _lay(closest.key,eye,null)


# Line of the route at a place on its track.
func _part(x: float) -> Route.Part:
	for part in route.parts: if x<part.x+part.line.length: return part
	return route.parts[-1]


# The nearest railway with trains in the plans that are there.
func _closest(eye: Vector3) -> Plan.Line:
	var best := INF
	var found: Plan.Line = null
	for id: Vector2i in _stream.grid.plans:
		var at: Vector3 = eye-_stream.grid.local_offset(id)
		for section in _stream.grid.plans[id].history.city.plan.volume.trunks.sections:
			if not section.line.alive: continue
			for n in range(section.first,section.last+1,4):
				var d: float = (section.line.points[n]+section.shift).distance_squared_to(at)
				if d>=best: continue
				best = d
				found = section.line
	return found


func _lay(key: Vector4i,eye: Vector3,before: Route) -> void:
	var made := Route.new()
	var world: Ring = _stream.grid.plans.values()[0].history.city.plan.volume.data
	if _task.start(_work.bind(made,world.world_seed,key,_stream.grid.world_x(eye),_stream.grid.world_z(eye),before),Thread.PRIORITY_LOW)==OK: _next = made


func _work(made: Route,seed_: int,key: Vector4i,x: int,z: int,before: Route) -> bool:
	if not _plan or _plan.region.world.world_seed!=seed_: _plan = Plan.new(Plan.Urban.new(Ring.new(seed_)))
	for plain in _plan.net.lines(floori(float(key.x)/Plan.Net.COLUMNS)): if plain.key==key: return made.build(_plan,plain,x,z,before)
	return false


# From now on the trains follow the new timetable.
func _take(made: Route) -> void:
	made.now = now
	if route: trains.adopt(made,_base(made))
	else:
		trains.setup(made)
		trains.origin = _base(made)
		trains.callv("set_supply",_stream.feed.rail_supply())
	route = made
	var known := {}
	for part in route.parts: known[part.plain.key] = true
	_stream.trains.others = known
	_name()
	for key in stations:
		stations[key].stop = _number(key)
		stations[key].rename()


# Names take their time. Until then a station goes without.
func _name() -> void:
	if not route: return
	var changed := false
	for stop in route.halts:
		if stop.shed or stop.name!="": continue
		stop.name = _stream.names.name_of(_plan_seed(),stop.line.key)
		changed = changed or stop.name!=""
	if changed: for key in stations: stations[key].rename()


func _plan_seed() -> int: return _stream.grid.plans.values()[0].history.city.plan.volume.data.world_seed


func _number(key: Vector4i) -> int:
	if route: for stop in route.halts: if stop.line.key==key and not stop.shed: return stop.number
	return Station.NONE


# --- Stations -----------------------------------------------------------------

## Fits out the stations around a place. Also while nothing moves yet, for a
## traveller who wakes up on a platform.
func attend(p: Vector3) -> void:
	var frame := Engine.get_process_frames()
	if frame<_mount: return
	_mount = frame+20
	var close := {}
	for id: Vector2i in _stream.grid.plans:
		var trunks = _stream.grid.plans[id].history.city.plan.volume.trunks
		for stand in trunks.stands():
			var at := Transform3D(stand.frame.basis,stand.frame.origin+_stream.grid.local_offset(id))
			var key: Vector4i = stand.line.key
			var away := Vector2(at.origin.x-p.x,at.origin.z-p.z).length()
			if away<(FITTED_KEPT if stations.has(key) else FITTED): close[key] = [stand,at]
			elif not close.has(key) and stations.has(key): close[key] = null
	for key: Vector4i in stations.keys():
		if close.get(key)==null and (close.has(key) or stations[key].position.distance_to(p)>FITTED_KEPT):
			stations[key].queue_free()
			stations.erase(key)
	for key: Vector4i in close: if close[key] and not stations.has(key): _fit(close[key][0],close[key][1],p)


func _fit(stand,at: Transform3D,p: Vector3) -> void:
	var line: Plan.Line = stand.line
	if stand.section.lost(stand.s): return
	var station := Station.new()
	station.hall = stand.hall
	station.slide = stand.slide
	station.closed = not line.alive
	station.named = _called(line)
	add_child(station)
	station.transform = at
	station.setup(trains,_number(line.key),at.origin.y-stand.foot)
	if line.alive and _stream.present and Power.dead(line.id): station.wire(line.id,true)
	station.light(line.alive and _powered(line.id))
	# Whoever woke up in a cabin or on a platform finds the lifts there.
	if p.y>at.origin.y-20.: for shaft in station.shafts: shaft.lift.rest(true)
	stations[line.key] = station


func _called(line: Plan.Line) -> String:
	var name_: String = _stream.names.name_of(_plan_seed(),line.key)
	return name_+"站" if name_!="" else ""


func _powered(id: int) -> bool: return not _stream.present or power.live(id)


func _live(number: int) -> bool:
	var stop := route.stop(number) if route else null
	return stop!=null and (stop.shed or _powered(stop.line.id))


# Doors open where there is current, and ground to step out on.
func _opens(t: Station.Service.Train) -> bool:
	if not _live(t.leg.to): return false
	var mine := trains.riding()
	return not mine or mine.n!=t.n or _stream.settled(_rider)


## Lamps and boards after a station was mended.
func relight() -> void:
	for station in stations.values(): if not station.boxes.is_empty(): station.light(power.live(station.boxes[0].get_meta(&"station")))


func switches() -> Array:
	var found := []
	for station in stations.values(): found.append_array(station.boxes)
	return found


func box_at(eye: Vector3,ray: Vector3,limit: float) -> Dictionary: return Metro.aim(switches(),eye,ray,limit)


# --- Every tick ---------------------------------------------------------------

var _rider := Vector3.ZERO


func step(delta: float,actor: CharacterBody3D,vehicles := []) -> void:
	if not _stream or not _stream.grid or _stream.grid.plans.is_empty(): return
	var lens := get_viewport().get_camera_3d()
	if not actor and not lens: return
	_rider = actor.global_position if actor else lens.global_position
	_follow(_rider,delta)
	if route:
		trains.limit = _stream.clear_ahead() if riding else 1.
		trains.step(delta,actor,lens.global_position if lens else _rider,vehicles)
		now = route.now
	else: now += delta
	riding = route!=null and trains.riding()!=null
	_stream.trains.clock = now
	for station: Station in stations.values(): station.step(delta,actor,vehicles)
	_notice -= delta
	if _notice>0.: return
	_notice = .5
	_name()
	for key in stations:
		if stations[key].named!="" or stations[key].stop!=Station.NONE: continue
		for stand_line in _lines(key): stations[key].named = _called(stand_line)
		if stations[key].named!="": stations[key].rename()


func _lines(key: Vector4i) -> Array:
	for id: Vector2i in _stream.grid.plans:
		for section in _stream.grid.plans[id].history.city.plan.volume.trunks.sections: if section.line.key==key: return [section.line]
	return []


func shift(delta: Vector3) -> void:
	trains.shift(delta)
	for station: Station in stations.values(): station.position += delta


## The city was laid out anew.
func renew() -> void:
	for station: Station in stations.values(): station.queue_free()
	stations.clear()
	_mount = 0.


## What the stream has to have ready, see ring_stream.gd.
func outlook() -> Dictionary:
	var t := trains.riding()
	if not t: return {}
	var way := t.way()
	var place := t.place(trains.car)
	var path := PackedVector3Array()
	for n in int((BACK+AHEAD)/LOOK)+1:
		var s := place+way*(n*LOOK-BACK)
		if s>=0. and s<=route.track.length: path.append(route.track.at(s)-trains.origin)
	var landing := Vector3.INF
	if t.stood()>=0.: landing = _rider
	elif absf(t.leg.b-t.middle())<COMING and not route.turns(t.leg): landing = route.track.at(t.leg.b+place-t.middle())-trains.origin+UP*FLOOR
	return {"pace":trains.speed(t),"path":path,"landing":landing}


# --- For the traveller --------------------------------------------------------

func owns(body: Node) -> bool: return trains.is_ancestor_of(body) or stations.values().any(func(station: Station) -> bool: return station.shafts.any(func(shaft) -> bool: return shaft.lift==body))


func subject():
	var about := trains.subject() if riding else null
	if about: about.ground = maxf(0.,_stream.ground_at(_rider))
	return about


func near(actor: CharacterBody3D) -> Dictionary:
	var p := actor.global_position
	for station: Station in stations.values():
		if station.global_position.distance_to(p)>400.: continue
		var lift := station.near(p)
		if lift: return lift.merged({"first":true})
	if not riding: return {}
	var handle := trains.handle(p)
	if not handle.is_empty(): return {"verb":trains.handle_text(p),"point":handle[0]+UP,"part":["door",handle[1],handle[2]],"use":func() -> String:
		trains.use_handle(p)
		return "","first":true}
	return {}


func air(at: Vector3,outside: Dictionary) -> Dictionary:
	var share := trains.airing(at+UP*.3)
	return Climate.cabin(outside,19. if trains.powered else outside.temperature,share) if share<1. else {}


func caption() -> String:
	var t := trains.riding()
	if not t: return ""
	var why := trains.waits()
	var words := "高鐵第 %d 車  ·  "%(trains.car+1)
	if route.turns(t.leg):
		words += "車庫折返中，%d 秒後開車"%ceili(trains.due(t.left())) if t.stood()>=0. else "往車庫折返  ·  %d km/h"%roundi(trains.speed(t)*3.6)
	elif t.stood()>=0.: words += "停靠 %s  ·  %s"%[trains.title(t.leg.to),"%d 秒後開車"%ceili(trains.due(t.left())) if trains.rate>0. else "等候中"]
	else:
		var when := Train.clock(trains.due(-t.stood()))
		if trains.rate==0.: when = "暫停行駛"
		elif not trains.powered: when = "減速中"
		words += "下一站 %s  ·  %s  ·  %d km/h"%[trains.title(t.leg.to),when,roundi(trains.speed(t)*3.6)]
	return words+("  ·  "+why if why!="" else "")
