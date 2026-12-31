extends RefCounted
## Keys are relative to the initial 4096 m plan. Never put global metres in Vector2i.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Volume := Arrival.Volume
const Ring := Arrival.Ring
const SIDE := Volume.SIDE
const BAY := Volume.BAY
const RADIUS := 4
const CACHE_LIMIT := 6
var origin: Ring.Chunk
# Whole-plan displacement from the start. Subtract integers before converting
# to floats, including for the most distant signed ring coordinates.
var base := Vector2i.ZERO


var plans := {}
var desired: Array[Vector2i] = []
var center := Vector2i.MAX
var worker := Thread.new()
var pending: Vector2i
var generated := 0
var discarded := 0
var next_plan := false
var motion := Vector2.ZERO
var previous := Vector2.INF


func _init(history: Arrival.History, terrain: Arrival.Terrain) -> void:
	var v := history.city.plan.volume
	origin = Ring.Chunk.new(v.data.world_seed,v.x,v.z,Volume.SPAN)
	plans[Vector2i.ZERO] = {"history":history,"terrain":terrain}


func key_at(p: Vector3) -> Vector2i:
	return base*SIDE+cell(p)


func local_offset(id: Vector2i) -> Vector3:
	return offset(id-base)


# Round half-metres towards +infinity on both sides of the local zero.
# roundi(-0.5) would move the clock by a metre during a frame change.
func world_x(p: Vector3) -> int:
	return origin.start_x+base.x*Volume.SPAN+floori(p.x+.5)


func world_z(p: Vector3) -> int:
	return origin.start_z+base.y*Volume.SPAN+floori(p.z+.5)


static func cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x/BAY),floori(p.z/BAY))


static func local(k: Vector2i) -> Vector2i:
	return Vector2i(posmod(k.x,SIDE),posmod(k.y,SIDE))


static func parent(k: Vector2i) -> Vector2i:
	return (k-local(k))/SIDE


static func offset(id: Vector2i) -> Vector3:
	return Vector3(id.x,0,id.y)*Volume.SPAN


func valid(k: Vector2i) -> bool:
	var z := origin.start_z+k.y*BAY
	var x := origin.start_x+k.x*BAY
	return z>=-Ring.HALF and z<Ring.HALF and x>=-Ring.X_LIMIT and x<Ring.X_LIMIT


# Plans that something else has to know, though they are out of sight.
var wanted: Array[Vector2i] = []
var _wants := {} # By who asked for them.


## Every caller has a list of its own, nearest first. An empty one gives it up.
## Those without a name wait for the others.
func want(ids: Array[Vector2i], who := &"") -> void:
	if ids==_wants.get(who,[]): return
	_wants[who] = ids
	if ids.is_empty(): _wants.erase(who)
	wanted = []
	for name: StringName in _wants: if name!=&"": _merge(_wants[name])
	_merge(_wants.get(&"",[]))
	next_plan = true


func _merge(ids: Array) -> void:
	for id: Vector2i in ids: if not id in wanted: wanted.append(id)


func _needed(id: Vector2i) -> bool:
	if id in wanted: return true
	for k in desired:
		if parent(k)==id: return true
	return false


func expects(id: Vector2i) -> bool:
	return not plans.has(id) and _needed(id)


func remember(id: Vector2i, data: Dictionary) -> void:
	plans[id] = data
	# At most four plans intersect a 9 x 9 footprint. Retain the starting
	# plan for reset and a recently visited neighbour for rapid reversals.
	if plans.size()<=CACHE_LIMIT: return
	for old: Vector2i in plans.keys():
		if old!=Vector2i.ZERO and not _needed(old):
			plans.erase(old)
			break


func track(p: Vector3) -> void:
	var at := Vector2(p.x,p.z)
	if previous.is_finite() and at!=previous: motion = (at-previous).normalized()
	previous = at
	var next := key_at(p)
	if next!=center:
		next_plan = true
		center = next
		desired.clear()
		for z in range(-RADIUS,RADIUS+1):
			for x in range(-RADIUS,RADIUS+1):
				var k := center+Vector2i(x,z)
				if valid(k): desired.append(k)
		# Break distance ties in favour of travel, keeping the observer first.
		var lead := Vector2(center)+motion*.3
		desired.sort_custom(func(a: Vector2i,b: Vector2i): return Vector2(a).distance_squared_to(lead)<Vector2(b).distance_squared_to(lead))
		for id: Vector2i in plans.keys():
			if _needed(id):
				var hot: Dictionary = plans[id]
				plans.erase(id)
				plans[id] = hot
	if worker.is_started():
		if worker.is_alive(): return
		var result: Dictionary = worker.wait_to_finish()
		if _needed(pending):
			remember(pending,result)
			generated += 1
		else: discarded += 1
	if not next_plan: return
	next_plan = false
	var ids: Array[Vector2i] = []
	for k in desired: if not parent(k) in ids: ids.append(parent(k))
	for id in ids+wanted:
		if plans.has(id): continue
		var chunk := origin.neighbour(id)
		pending = id
		next_plan = true
		var job := _lay.bind(chunk.seed_value,chunk.center_x(),chunk.center_z())
		if worker.start(job,Thread.PRIORITY_LOW)!=OK:
			remember(id,job.call())
		break


# Joins up the roads as well, or the first bay of the plan would wait for that
# on the main thread.
static func _lay(value: int, x: int, z: int) -> Dictionary:
	var data := Arrival.generate(value,x,z)
	data.terrain.roads(data.history.city.plan.volume)
	return data


# Forget every plan but this new one. The worker may still finish an old one.
func renew(id: Vector2i, data: Dictionary) -> void:
	plans.clear()
	plans[id] = data
	data.erase("services") # Repairs since then are kept by the stream.
	pending = Vector2i.MAX
	center = Vector2i.MAX
	previous = Vector2.INF


func close() -> void:
	if worker.is_started(): worker.wait_to_finish()
