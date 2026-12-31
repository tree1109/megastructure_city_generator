extends Node3D
## The great freight line in the world: its bridges around the traveller, the
## stations on them, and trains to ride. One train at a time calls at the stops
## near the traveller. Once it is out of sight, the next one comes in from the
## other side. Others pass on the second track without a stop.
const Way := preload("res://scripts/world/ring/freight_way.gd")
const Bridge := preload("res://scripts/world/view/freight_bridge.gd")
const Lane := preload("res://scripts/world/ring/freight_lane.gd")
const Gate := preload("res://scripts/world/ring/freight_gate.gd")
const Station := preload("res://scripts/world/view/freight_station.gd")
const Train := preload("res://scripts/world/view/freight_train.gd")
const Run := Train.Run
const Plan := Way.Plan
const Net := Plan.Net
const Climate := preload("res://scripts/world/ring/room_climate.gd")
const UP := Vector3.UP
const LOOK := 9000. # Metres to a line that gets a bridge,
const LOOK_KEPT := 11000.
const AGAIN := 1500. # and between two looks for others.
const SHOWN := 3600. # The same for stations.
const SHOWN_KEPT := 4400.
const NEAR := 6000. # No trains run further from the traveller than this.
const OUT := 6500. # A train this far beyond the traveller is gone,
const IN := 8000. # and the next one starts from here.
const PAUSE := 20.
const DWELL := 60.
const PASSING := 1500. # Metres before a stop until it can still be left out.
const REACH := 1.7 # Metres to a button.
const LOOK_STEP := 128. # Metres between two points of the track ahead,
const BACK := 256. # from behind the traveller
const AHEAD := 11000.
const COMING := 8000. # Before a stop, when its surroundings are due.
const FLOOR := Train.FLOOR

signal said(text: String)
signal carried(moved: Transform3D, holds: Callable)
signal departed(holds: Callable)


# One line surveyed on a thread, or all of an area named.
class Job:
	var plan: Plan
	var at: Vector2i
	var plain: Net.Line
	var strip: Way.Strip
	var plains := []

	func work() -> void:
		if plain:
			strip = Way.survey(plan,plain)
			return
		var reach := int(LOOK)
		for line in plan.net.near(at.x-reach,at.y-reach,Vector2(reach,reach)*2.,plan.margin*Plan.GRID+1000.):
			var best := INF
			var shift := Vector2(Plan.Ring.along(line.x-at.x),line.z-at.y)
			for n in range(1,line.points.size()): best = minf(best,Geometry2D.get_closest_point_to_segment(Vector2.ZERO,line.points[n-1]+shift,line.points[n]+shift).length())
			plains.append([best,line])
		plains.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0])


var _coats: Array[ShaderMaterial] = []
static var _loose: Array[int] = [] # Jobs that outlived their world.
var riding := false
var bridges: Array[Bridge] = []
var stations := {} # Strip and number of the stop, to the station.
var train: Train
var run: Run
var passing: Train
var feed := 0.
var powered := false
var leaving := false
var express := false # Asked to run past the next stop.
var _way: Way
var _stops := [] # Of the train: [metres, stop].
var _home: Bridge
var _s := 0. # Of the traveller, along the line close by.
var _stream
var _plan: Plan
var _strips := {}
var _queue: Array = []
var _job: Job
var _task := -1
var _seen := Vector2i.MAX
var _next := 0. # Seconds until another train,
var _next_fast := 30.
var _dir := -1
var _spoken := ""
var _a := NAN # Of the traveller, along the way of the train.
var _saved := {}


func setup(stream) -> void:
	_stream = stream
	stream.feed.rail_supply_changed.connect(set_supply)
	set_supply.callv(stream.feed.rail_supply())
	_coats = Bridge.Kit.shelter(true)
	for coat in _coats: stream.skyline.roof.bind(coat)


## What the sky does, see deck_atmosphere.gd.
func share(param: StringName,value: Variant) -> void: for coat in _coats: coat.set_shader_parameter(param,value)


func _exit_tree() -> void:
	# The paints stay bound while the stage only changes parents.
	if not _stream.moving:
		for coat in _coats: _stream.skyline.roof.release(coat)
		_coats.clear()
		Bridge.Kit.shelter(false)
	# A survey takes seconds. Whoever leaves does not wait for it.
	if _task>=0: _loose.append(_task)
	_task = -1


static func _sweep() -> void:
	for id: int in _loose.duplicate():
		if not WorkerThreadPool.is_task_completed(id): continue
		WorkerThreadPool.wait_for_task_completion(id)
		_loose.erase(id)


func shift(delta: Vector3) -> void:
	for bridge in bridges: bridge.shift(delta)
	for station: Node3D in stations.values(): station.position += delta
	var ways := []
	for one: Train in [train,passing]:
		if not one: continue
		if not one.guide in ways: ways.append(one.guide)
		for child: Node3D in one.get_children(): child.position += delta
	if _way and not _way in ways: ways.append(_way)
	for way: Way in ways: way.shift(delta)


## The streets of the cities were laid out anew. The line stays, but stands on
## other ground.
func renew() -> void:
	for bridge in bridges: bridge.queue_free()
	for station: Node3D in stations.values(): station.queue_free()
	bridges.clear()
	stations.clear()
	_home = null


func set_supply(on: bool,megawatts: float) -> void:
	powered = on and megawatts>0.
	feed = megawatts if powered else 0.
	for one: Train in [train,passing]: if one: one.run.set_supply(powered,feed)
	for station: Station in stations.values(): station.supply(powered,feed)


# --- What is around ---------------------------------------------------------

func _survey(eye: Vector3) -> void:
	_sweep()
	var here := Vector2i(_stream.grid.world_x(eye),_stream.grid.world_z(eye))
	if _task>=0:
		if not WorkerThreadPool.is_task_completed(_task): return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		if _job.strip:
			_strips[_job.strip.key] = _job.strip
			_stream.give_way(_job.strip.line)
		else:
			for one: Array in _job.plains: if not _strips.has(one[1].key): _queue.append(one[1])
		_job = null
	for strip: Way.Strip in _strips.values():
		if bridges.any(func(b: Bridge) -> bool: return b.strip==strip): continue
		var shift_ := Vector2(Plan.Ring.along(strip.line.x-here.x),strip.line.z-here.y)
		if not Rect2(strip.line.bounds.position+shift_,strip.line.bounds.size).grow(LOOK).has_point(Vector2.ZERO): continue
		var way := Way.new(strip)
		way.lay(_stream.grid.world_x(Vector3.ZERO),_stream.grid.world_z(Vector3.ZERO))
		if way.place(way.along(eye)).distance_to(eye)>LOOK: continue
		var bridge := Bridge.new()
		add_child(bridge)
		bridge.open(strip,_stream)
		bridges.append(bridge)
	var job: Job
	if not _queue.is_empty():
		job = Job.new()
		job.plain = _queue.pop_front()
		if _strips.has(job.plain.key): return
	elif _seen==Vector2i.MAX or Vector2(Plan.Ring.along(here.x-_seen.x),here.y-_seen.y).length()>AGAIN:
		job = Job.new()
		job.at = here
		_seen = here
	if not job: return
	if not _plan: _plan = Plan.new(Plan.Urban.new(Plan.Ring.new(_stream.grid.origin.seed_value)))
	job.plan = _plan
	_job = job
	_task = WorkerThreadPool.add_task(job.work,false,"Freight line")


func _around(delta: float,eye: Vector3) -> void:
	var least := INF
	_home = null
	for bridge: Bridge in bridges.duplicate():
		var s := bridge.beside(eye)
		var pose := bridge.guide.frame(s)
		var away := pose.origin.distance_to(eye)
		if away>LOOK_KEPT:
			bridges.erase(bridge)
			bridge.queue_free()
			continue
		bridge.tend(delta,eye)
		# Of two lines on one track, the one that has its platforms on this side.
		if (pose.affine_inverse()*eye).x>0.: away -= 5.
		if away<least and s>0. and s<bridge.strip.line.length:
			least = away
			_home = bridge
			_s = s
	for id: Array in stations.keys():
		if stations[id].position.distance_to(eye)<SHOWN_KEPT and bridges.any(func(b: Bridge) -> bool: return b.strip.key==id[0]): continue
		stations[id].queue_free()
		stations.erase(id)
	for bridge in bridges:
		for n in bridge.strip.stops.size():
			var stop := bridge.strip.stops[n]
			if stop.lent or stations.has([bridge.strip.key,n]): continue
			var pose := bridge.guide.frame(stop.s)
			if pose.origin.distance_to(eye)>SHOWN or bridge._plan_at(pose*Station.LIFT).is_empty(): continue
			_build(bridge,n,pose)
			return # One at a time.


func _build(bridge: Bridge,n: int,pose: Transform3D) -> void:
	var station := Station.new()
	stations[[bridge.strip.key,n]] = station
	station.transform = pose
	var back := pose.affine_inverse()
	station.setup(bridge.strip.stops[n].title,true,func(at: Vector3) -> float:
		var p := pose*at
		p.y = bridge.ground(p,bridge.strip.stops[n].s-at.z)
		return (back*p).y,bridge.strip.stops[n].across)
	add_child(station)
	station.supply(powered,feed)


## The station at a stop of the train, if it stands. One on the other side of the
## track belongs to the trains of another line.
func _station(at: float) -> Station:
	if not _way: return null
	var pose := _way.frame(at)
	for station: Station in stations.values(): if station.position.distance_to(pose.origin)<60. and station.basis.x.dot(pose.basis.x)>0.: return station
	return null


# --- Trains -----------------------------------------------------------------

func _new_run() -> Run:
	var made := Run.new()
	made.top = Way.FULL
	made.rated = Way.FULL
	made.need = Way.NEED
	made.push = Way.PULL
	made.brake = Way.PULL
	made.harsh = Way.PULL
	made.store = 1.
	made.dwell = DWELL
	made.doors_take = 4.
	made.set_supply(powered,feed)
	made.bounds = func(s: float) -> float: return _pace(made,s)
	return made


func _pace(of: Run,s: float) -> float:
	for one: Train in [train,passing]: if one and one.run==of: return (one.guide as Way).pace(s)
	return Way.FULL


func _drop_train() -> void:
	if not train: return
	train.queue_free()
	train = null
	run = null
	riding = false
	_way = null
	_stops = []


# The next train comes in towards the stop closest to the traveller.
func _dispatch(eye: Vector3) -> void:
	_drop_train()
	_next = PAUSE
	var way := Way.new(_strips.get(_saved.line,_home.strip) if _saved else _home.strip)
	way.lay(_stream.grid.world_x(Vector3.ZERO),_stream.grid.world_z(Vector3.ZERO))
	var stops := way.stops()
	if stops.is_empty(): return
	var here := way.along(eye)
	var goal := 0
	for n in stops.size(): if absf(stops[n][0]-here)<absf(stops[goal][0]-here): goal = n
	var at: float = stops[goal][0]
	_dir = -_dir
	var from := at
	for turn in 2:
		from = clampf((minf(at,here) if _dir>0 else maxf(at,here))-_dir*IN,way.first+700.,way.last-700.)
		if (at-from)*_dir>3000.: break
		_dir = -_dir
	run = _new_run()
	run.stops = PackedFloat32Array(stops.map(func(one: Array) -> float: return one[0]))
	_way = way
	_a = NAN
	_stops = stops
	train = Train.new()
	add_child(train)
	run.start(goal)
	run.way = _dir
	if absf(at-from)>3000.:
		run.place = from
		run.phase = Run.RUNNING
		run.open = 0.
		run.speed = minf(run.limit(),minf(way.pace(from),sqrt(run.brake*absf(at-from))))
	train.setup(way,run,Station.Track.LANE,true)
	train.carrying.connect(carried.emit)
	leaving = false


func _runs(delta: float,actor: CharacterBody3D,vehicles: Array,eye: Vector3) -> void:
	var close := _home!=null and _home.guide.place(_s).distance_to(eye)<NEAR
	if train:
		_a = _way.along(eye,_a)
		var a := _a
		var gone := (run.place-a)*_heading()
		if not riding and (gone>OUT or absf(gone)>IN*2. or not close): _drop_train()
	if not train:
		_next -= delta
		if close and (_next<=0. or _saved) and not _early():
			_dispatch(eye)
			if _saved: _resume()
	if train: _serve(delta,actor,vehicles,eye)
	riding = train!=null and train.riding>=0
	if passing:
		passing.step(delta,null,[],eye)
		var way: Way = passing.guide
		var a := way.along(eye,clampf(passing.run.place,way.first,way.last))
		if a-passing.run.place>IN or passing.run.place<way.first+700. or not close:
			passing.queue_free()
			passing = null
			_next_fast = randf_range(80.,200.)
	elif close and not riding:
		_next_fast -= delta
		if _next_fast<=0. and powered: _pass_by()


# A saved train waits until its line is known, and any train until one that
# passes on the other of two lines is gone. That may be on the same track.
func _early() -> bool:
	if _saved and not _strips.has(_saved.line) and (_task>=0 or not _queue.is_empty() or _seen==Vector2i.MAX): return true
	return passing!=null and (passing.guide as Way).parts[0].strip!=_home.strip


func _heading() -> int: return int(run.way_to_goal()) if run.phase!=Run.WAITING else run.way


func _pass_by() -> void:
	var way := Way.new(_home.strip)
	way.lay(_stream.grid.world_x(Vector3.ZERO),_stream.grid.world_z(Vector3.ZERO))
	_next_fast = 60.
	var from := minf(_s+IN,way.last-700.)
	if from-_s<3500. or _s-way.first<3500.: return
	if train and _way.parts.all(func(part: Way.Part) -> bool: return part.strip!=_home.strip): return
	var made := _new_run()
	made.way = -1
	made.phase = Run.RUNNING
	made.open = 0.
	made.place = from
	made.speed = minf(made.limit(),way.pace(from))
	passing = Train.new()
	add_child(passing)
	passing.setup(way,made,-Station.Track.LANE,false)


func _serve(delta: float,actor: CharacterBody3D,vehicles: Array,eye: Vector3) -> void:
	var here := _station(run.stops[run.goal]) if run.phase==Run.WAITING else null
	if run.phase==Run.WAITING:
		express = false
		var clear := here==null or here.clear()
		var ready := _onward()
		if run.left<=0. and run.open==1. and not (clear and ready and not _alone()): run.left = .1
		elif leaving and clear and ready: run.depart()
		# The platform has to be there before anybody steps out.
		run.sealed = run.open==0. and riding and (here==null or not _stream.settled(actor.global_position))
		if (run.left<=0. or run.called) and run.open>.9 and not run.kept: _clear_out(actor,vehicles)
	else:
		if express: _run_past()
		leaving = false
		run.sealed = false
	# The train is no faster than the world can be made around the traveller.
	var free: float = _stream.clear_ahead() if riding and run.phase==Run.RUNNING else 1.
	train.rate = move_toward(train.rate,free,delta*.5)
	train.step(delta,actor,vehicles,eye)
	for station: Station in stations.values(): station.step(delta,station==here and run.left>12. and run.powered and not leaving,actor,vehicles)


# Whether the train knows where to go next. At the last stop of a line another
# one may go on.
func _onward() -> bool:
	var end := run.stops.size()-1 if run.way>0 else 0
	if run.goal!=end: return true
	if run.stops.size()==1 and not _way.beyond(run.way) and _way.beyond(-run.way): run.way = -run.way
	var line := _way.beyond(run.way)
	if not line: return true
	if not _strips.has(line.key):
		if not riding: return true # It turns back here.
		if not _queue.has(line) and not (_job and _job.plain==line): _queue.push_front(line)
		return false
	_way.trim(run.place,run.way)
	_way.extend(run.way,_strips[line.key])
	var at := run.stops[run.goal]
	_stops = _way.stops()
	run.stops = PackedFloat32Array(_stops.map(func(one: Array) -> float: return one[0]))
	for n in run.stops.size(): if absf(run.stops[n]-at)<1.: run.goal = n
	# Some lines have no stop. Then the one after it has to be known as well.
	return run.goal!=(run.stops.size()-1 if run.way>0 else 0) or not _way.beyond(run.way)


# Whether there is nowhere to go from the only stop.
func _alone() -> bool: return run.stops.size()==1 and not _way.beyond(1) and not _way.beyond(-1)


# Goes on to the stop after the next one, as soon as it is known.
func _run_past() -> void:
	if run.phase!=Run.RUNNING or not riding:
		express = false
		return
	var ahead := _ahead()
	run.way = ahead
	if not _onward(): return
	express = false
	var n := run.goal+ahead
	if n<0 or n>=run.stops.size():
		said.emit("%s是終點，列車會停。"%_title(run.goal))
		return
	said.emit("%s不停，直達%s。"%[_title(run.goal),_title(n)])
	run.goal = n
	_spoken = "下一站"


# What was left in the hold goes back to the platform when the train leaves
# without the traveller.
func _clear_out(actor: CharacterBody3D,vehicles: Array) -> void:
	if riding or actor==null: return
	var n := 0
	for hold in train.holds:
		var pose := hold.body.global_transform
		for vehicle in vehicles:
			if not train._inside(vehicle.global_position+UP*.3,hold): continue
			vehicle.place(Transform3D(pose.basis,pose*Vector3(16.,Train.FLOOR,n*6.-3.)),pose.basis.get_euler().y)
			n += 1
		carried.emit(Transform3D(Basis.IDENTITY,pose.basis.x*12.),func(p: Vector3) -> int: return 0 if train._inside(p,hold) else -1)
	if n: said.emit("載具還留在貨艙裡，已經移到月台上。")


# Sets whoever is in the way down beside the track.
func _guard(actor: CharacterBody3D) -> void:
	if not actor or riding: return
	for one: Train in [train,passing]:
		if not one or not one.hit(actor): continue
		var way: Way = one.guide
		var pose := way.frame(way.along(actor.global_position,one.run.place))
		var out := Vector3(20.,Train.FLOOR+.05,0.) if _platform(pose,one.side) else Vector3(17.6,.05,0.)
		out.x *= signf(one.side)
		actor.global_position = pose*out
		actor.velocity = Vector3.ZERO
		said.emit("列車來了，已移到軌道旁邊。")
		return


# Whether there is a platform beside a place on the way, on one side of it.
func _platform(pose: Transform3D,side: float) -> bool:
	return stations.values().any(func(station: Station) -> bool:
		var q := station.transform.affine_inverse()*pose.origin
		return absf(q.x)<Station.EDGE and absf(q.z)<Station.LONG*.5 and station.basis.x.dot(pose.basis.x)*side>0.)


# --- Every tick -------------------------------------------------------------

func step(delta: float,actor: CharacterBody3D,vehicles := []) -> void:
	if not _stream or not _stream.grid: return
	var lens := get_viewport().get_camera_3d()
	if not actor and not lens: return
	var eye := actor.global_position if actor else lens.global_position
	_survey(eye)
	_around(delta,eye)
	if not train: for station: Station in stations.values(): station.step(delta,false,actor,vehicles)
	_runs(delta,actor,vehicles,eye)
	_guard(actor)
	# Where two lines part, a train crosses the walls of the other track. They must
	# not push whoever stands in the hold.
	for bridge in bridges:
		if riding: bridge.harden([])
		elif bridge.guide.place(bridge._near).distance_to(eye)<400.: bridge.harden([bridge._near])
	_words()
	_tell()


func depart() -> String:
	if not run or run.phase!=Run.WAITING or leaving: return ""
	leaving = true
	var here := _station(run.stops[run.goal])
	return "" if here==null or here.clear() else "起重機吊走這個貨櫃後就發車。"


## What the stream has to have ready, see ring_stream.gd.
func outlook() -> Dictionary:
	if not riding or is_nan(_a): return {}
	var ahead := _ahead()
	var path := PackedVector3Array()
	for n in int((BACK+AHEAD)/LOOK_STEP)+1:
		var s := _a+ahead*(n*LOOK_STEP-BACK)
		if s>=_way.first and s<=_way.last: path.append(_way.place(s))
	# The traveller gets off as far from the middle of the train as they stand.
	var landing := Vector3.INF
	if run.phase!=Run.RUNNING: landing = _way.frame(_a,Station.Track.LANE)*(UP*FLOOR)
	elif run.remaining()<COMING: landing = _way.frame(run.stops[run.goal]+_a-run.place,Station.Track.LANE)*(UP*FLOOR)
	return {"pace":run.speed*train.rate,"path":path,"landing":landing}


# The way it goes, or will go once it leaves.
func _ahead() -> int:
	if run.phase==Run.WAITING: return signi(_coming()-run.goal) if _coming()!=run.goal and _coming()>=0 and _coming()<run.stops.size() else run.way
	return 1 if run.stops[run.goal]>run.place else -1


func subject(): return train.subject() if riding else null


# --- Words ------------------------------------------------------------------

func _title(n: int) -> String: return _stops[n][1].title


func _coming() -> int:
	if run.phase!=Run.WAITING: return run.goal
	for n: int in [run.goal+run.way,run.goal-run.way]: if n>=0 and n<run.stops.size(): return n
	return run.goal


func _clock(seconds: float) -> String:
	var left := ceili(seconds/5.)*5
	return "%d 秒"%left if left<60 else "%d 分 %02d 秒"%[left/60,left%60]


func _words() -> void:
	for station: Station in stations.values(): station.write(_board(station))
	if not train: return
	var text := "軌道斷電"
	if run.powered:
		if run.phase==Run.WAITING: text = _title(run.goal)+("   往 "+_title(_coming()) if _coming()!=run.goal else "")
		else: text = "下一站 %s   %d km/h"%[_title(run.goal),roundi(run.speed*train.rate*3.6)]
	for hold in train.holds: if hold.board.text!=text: hold.board.text = text


func _board(station: Station) -> String:
	if not powered: return station.title+"\n軌道斷電，暫停行駛"
	if train and _station(run.stops[run.goal])==station:
		if run.phase==Run.WAITING and _coming()==run.goal: return station.title+("\n終點站，列車不再前進" if _alone() else "\n停靠中")
		if run.phase==Run.WAITING: return "往 %s\n%s"%[_title(_coming()),"即將發車" if run.left<=0. or leaving else "停靠中，約 %s後發車"%_clock(run.left)]
		return "列車進站\n約 %s後到達"%_clock(run.arrival())
	return station.title+"\n下一班列車約 5 分鐘後到達"


# What somebody on board has to know, once.
func _tell() -> void:
	if not riding:
		_spoken = ""
		return
	var words := ""
	if run.phase==Run.STRANDED: words = "列車沒有電，停在橋上。到右側艙門邊可以用手推開門。" if not run.powered else "供電恢復，艙門關好就會繼續行駛。"
	elif run.phase==Run.WAITING: words = "%s到了。"%_title(run.goal) if _spoken.begins_with("即將") or _spoken.begins_with("下一站") else "上車了，往%s。"%_title(_coming()) if _coming()!=run.goal else "上車了。這裡是終點，列車不再前進。" if _alone() else "上車了。"
	elif not run.powered: words = "軌道斷電，列車正在煞車。"
	elif run.arrival()<25.: words = "即將抵達%s。"%_title(run.goal)
	else: words = "下一站%s，約 %s。"%[_title(run.goal),_clock(run.arrival())]
	if words==_spoken or run.phase==Run.WAITING and (_spoken.ends_with("到了。") or _spoken.begins_with("上車了")): return
	if words.begins_with("下一站") and _spoken.begins_with("下一站"): return
	_spoken = words
	said.emit(words)


# --- What E does, see rail_service.gd ---------------------------------------

func near(actor: CharacterBody3D) -> Dictionary:
	var p := actor.global_position
	for station: Station in stations.values():
		var lift := station.lift
		if lift.global_position.distance_to(p)>60.: continue
		var words := lift.words(p)
		if words=="": continue
		for post in station.switches:
			# In the lift itself, any place will do.
			if not (lift.holds(p+UP*.3) and post.get_parent()==lift) and _flat(post.global_position,p)>REACH: continue
			if absf(post.global_position.y-p.y)<2.: return {"verb":words,"point":post.to_global(UP*1.25),"part":[station.get_instance_id(),"lift",words],"use":func() -> String:
				lift.send()
				return "","drive":true}
	if not train: return {}
	for hold in train.holds:
		var pose := hold.body.global_transform
		if pose.origin.distance_to(p)>30.: continue
		if run.phase==Run.WAITING and run.powered and not leaving and run.left>5. and not _alone():
			var box := pose*Vector3(5.46,Train.FLOOR+1.4,-5.)
			if _flat(box,p)<REACH and riding: return {"verb":"請列車發車","point":box,"part":[hold.get_instance_id(),"go"],"use":func() -> String: return depart()}
		if run.phase==Run.RUNNING and run.powered and not express and run.remaining()>PASSING:
			var box := pose*Vector3(5.46,Train.FLOOR+1.4,-5.)
			if _flat(box,p)<REACH and riding: return {"verb":"請列車下一站不停","point":box,"part":[hold.get_instance_id(),"past",run.goal],"use":func() -> String:
				express = true
				return ""}
		if run.phase==Run.STRANDED:
			var door := pose*Vector3(5.6,Train.FLOOR+1.4,0.)
			if _flat(door,p)<REACH*2. and riding: return {"verb":"關上艙門" if run.open>.5 else "手動推開艙門","point":door,"part":[hold.get_instance_id(),"door",run.open>.5],"use":func() -> String:
				train.force_doors()
				return ""}
	return {}


func _flat(a: Vector3,b: Vector3) -> float: return Vector2(a.x-b.x,a.z-b.z).length()


func owns(body: Node) -> bool: return train!=null and body.get_parent()==train


## In a hold there is no wind, but only little warmth.
func air(at: Vector3,outside: Dictionary) -> Dictionary:
	var share := train.airing(at+UP*.1) if train else 1.
	return Climate.cabin(outside,9.,share) if share<1. else {}


func caption() -> String:
	match run.phase:
		Run.WAITING: return "貨運列車   停靠 "+_title(run.goal)
		Run.STRANDED: return "貨運列車   軌道斷電"
	if train.rate<.05: return "貨運列車   下一站 %s   前方載入中"%_title(run.goal)
	return "貨運列車   下一站 %s   %d km/h"%[_title(run.goal),roundi(run.speed*train.rate*3.6)]


## Lamps on the bridge around a place, see deck_atmosphere.gd.
func lights(p: Vector3,reach: float) -> Array[Vector3]:
	var found: Array[Vector3] = []
	for bridge in bridges: bridge.lamps(p,reach,found)
	return found


# --- Going on another day ---------------------------------------------------

## Where the train is, so that it is there again after loading.
func capture() -> Dictionary:
	if not train or riding: return {}
	var part := _way.part_at(run.place)
	var goal := run.stops[run.goal]
	if _way.part_at(goal)!=part: return {}
	return {"line":part.strip.key,"place":Way._along(part,run.place),"goal":Way._along(part,goal),"way":run.way,"phase":run.phase,"left":run.left,"open":run.open,"speed":run.speed}


func restore(data: Dictionary) -> void: _saved = data


func _resume() -> void:
	var data := _saved
	if not train or _way.parts[0].strip.key!=data.line:
		_saved = {}
		return
	_saved = {}
	for n in run.stops.size(): if absf(run.stops[n]-data.goal)<1.: run.goal = n
	run.place = data.place
	run.way = data.way
	run.phase = data.phase
	run.left = data.left
	run.open = data.open
	run.speed = data.speed
	if run.phase==Run.WAITING: run.place = run.stops[run.goal]
