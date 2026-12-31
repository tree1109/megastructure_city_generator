extends RefCounted
## Where the plan of a storey gave way to streets that grew. Takes effect while
## a city is made, so everything that reads it agrees: large buildings that made
## room are gone, and so are the streets nobody kept. The streets that took
## their place are worked out per superblock when somebody first comes close,
## see street_weave.gd, and are the same whoever asks first.
##
## The window is a fixed part of the world, never centred on the traveller. A
## superblock on its edge is worked out in pieces, one by each window. What both
## have to agree on comes from the place alone.
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const Slice := Weave.Part
const Expressway := preload("res://scripts/world/ring/expressway_plan.gd")
const SIDE := 4 # Bays between two arterials.
const NONE := Vector3i(-1,-1,-1)
const RAGGED := 25.
const USUALLY := true # Whether a city has old quarters unless somebody says so.
const USUAL := .3 # Share of ragged land, where a window cannot see all of it.
static var _lock := Mutex.new()
static var _on := USUALLY
static var _tasks := {} # Of all cities, by field: the task and whose it is.
static var _known := {} # Those that some city still holds, for others like it.

class Field:
	var key: Vector3i # Low bay, in the window.
	var at: Vector2i # The same in the world.
	var kind: int
	var seed_id: int
	var cut := false # The window ends inside it.
	var closed: Array[Vector3i] = [] # Junction and axis of streets built over.
	var made: Weave
	var gate := Mutex.new()

var active := false
var _leaving := false
var planned := {} # Streets of every bay as they were first laid out.
var stairs := {} # Shafts beside the columns, by the bay they stand in.
var sealed := {} # Bays that keep the streets their walls were built for.
var fields: Dictionary[Vector3i,Field] = {}
var _lines: Dictionary[int,Vector2i] = {} # First arterials of a storey.


## Whether cities made from now on have old quarters. One in the making keeps
## what it began with.
static func enabled() -> bool:
	_lock.lock()
	var on := _on
	_lock.unlock()
	return on


static func enable(on := USUALLY) -> void:
	_lock.lock()
	_on = on
	_lock.unlock()
	Expressway.enable(on) # Both belong to the city as it became.


func _init(city) -> void:
	planned = city.street_arms
	active = enabled()
	if active: _claim(city)


# Kind of a superblock. Old quarters settled before the plan reached them, and
# late ones filled the ragged land along the edge of a plate.
static func kind_of(value: int,level: int,at: Vector2i,ragged: float) -> int:
	var x := at.x*.25
	var z := at.y*.25
	var v := .62*Weave.noise(value^level,x/2.1,z/2.1,31)+.38*Weave.noise(value^level,x/.93,z/.93,32)+.16*ragged
	return Weave.Kind.PLANNED if v<.44 else (Weave.Kind.MIXED if v<.595 else Weave.Kind.OLD)


func _claim(city) -> void:
	var road = city.built_networks[city.Net.ROAD]
	var value: int = city.plan.volume.data.world_seed
	for link in road.edges:
		if link.a.y==link.b.y: continue
		for key: Vector3i in [link.a,link.b]:
			var p := Vector2(link.points[1].x,link.points[1].z)
			if not stairs.has(key): stairs[key] = []
			if not p in stairs[key]: stairs[key].append(p)
	var levels := {}
	for key: Vector3i in planned:
		levels[key.y] = true
		if city.Quarantine.member(city.plan,key): sealed[key] = true
	for y: int in levels:
		var first := Vector2i.ZERO
		while not road.arterial(Vector3i(first.x,y,0),Vector3i.BACK): first.x += 1
		while not road.arterial(Vector3i(0,y,first.y),Vector3i.RIGHT): first.y += 1
		_lines[y] = first
		for z in range(first.y-SIDE,city.plan.SIDE,SIDE):
			for x in range(first.x-SIDE,city.plan.SIDE,SIDE):
				var field := _field(city,road,value,Vector3i(x,y,z))
				if field: fields[field.key] = field
	if fields.is_empty(): return
	planned = {}
	for key in city.street_arms: planned[key] = city.street_arms[key].duplicate()
	for field: Field in fields.values(): _clear(city,field)
	_settle(city)


func _field(city,road,value: int,low: Vector3i) -> Field:
	var ragged := 0
	var open := 0
	var cut: bool = mini(low.x,low.z)<0 or maxi(low.x,low.z)+SIDE>=city.plan.SIDE
	for k in SIDE+1:
		for i in SIDE+1:
			var key := low+Vector3i(i,0,k)
			if not city.plan.parcels.has(key) or city.plan.volume.is_partial(key): ragged += 1
			if planned.has(key) and not sealed.has(key): open += 1
	if open<(1 if cut else 3): return null
	var name: Vector3i = road.global_key(low)
	var at := Vector2i(name.x,name.z)
	var kind := kind_of(value,low.y,at,USUAL if cut else ragged/RAGGED)
	if kind==Weave.Kind.PLANNED: return null
	var field := Field.new()
	field.key = low
	field.at = at
	field.kind = kind
	field.cut = cut
	field.seed_id = hash([value,Weave.VERSION,low.y,at])
	return field


# Large buildings along the arterials mostly stay. The ones inside gave way,
# unless they were built to last. Streets nobody kept go with them.
func _clear(city,field: Field) -> void:
	var corner := (Vector2(field.key.x,field.key.z)+Vector2.ONE*.5)*Weave.BAY
	var old := field.kind==Weave.Kind.OLD
	for k in SIDE+1:
		for i in SIDE+1:
			var key := field.key+Vector3i(i,0,k)
			var bay := field.at+Vector2i(i,k)
			for site in city.sites_at.get(key,[]).duplicate() if not sealed.has(key) else []:
				var c: Vector3 = site.bounds.get_center()
				var p := Vector2(c.x,c.z)-corner
				if p.x<0. or p.y<0. or p.x>Weave.SPAN or p.y>Weave.SPAN: continue
				var rim := minf(minf(p.x,Weave.SPAN-p.x),minf(p.y,Weave.SPAN-p.y))<95.
				var odds := (.62 if rim else .17) if old else (.92 if rim else .66)
				if site.kind in [city.STATION,city.PUMP,city.SUBSTATION]: odds = 1.
				if (hash([field.seed_id,bay,Vector2i(site.entry.x-corner.x,site.entry.z-corner.y),"keep"]) & 1023)/1024.>=odds: _drop(city,key,site)
			for turn in 2:
				var d := Vector3i(1,0,0) if turn==0 else Vector3i(0,0,1)
				if (turn==0 and (k%SIDE==0 or i==SIDE)) or (turn==1 and (i%SIDE==0 or k==SIDE)): continue
				# Where the window ends, only one half is there.
				var here: bool = planned.has(key) and d in planned[key]
				var there: bool = planned.has(key+d) and -d in planned[key+d]
				if not here and not there: continue
				if sealed.has(key) or sealed.has(key+d): continue
				# Only a zone can be told from both sides of the line.
				if here!=there and (city.Quarantine.zoned(city.plan,key) or city.Quarantine.zoned(city.plan,key+d)): continue
				# The exit of a ramp keeps its street.
				if _exits(city,key,d) or _exits(city,key+d,-d): continue
				if not old:
					if not here or not there or (hash([field.seed_id,i,k,turn,"closed"]) & 255)>70: continue
					field.closed.append(Vector3i(i,k,turn))
				if here: city.street_arms[key].erase(d)
				if there: city.street_arms[key+d].erase(-d)


static func _exits(city,key: Vector3i,d: Vector3i) -> bool:
	var ramp = city.ramp_at(key)
	return ramp!=null and ramp.exits[key]==d


func _drop(city,key: Vector3i,site) -> void:
	city.sites_at[key].erase(site)
	if city.sites_at[key].is_empty(): city.sites_at.erase(key)
	city.counts[site.kind] -= 1
	for i in range(site.main_count,site.parts.size()): if site.parts[i].position.y==key.y: city.wings -= 1
	site.key = NONE
	# Ducts end on two walls. One is not enough.
	if not city.galleries.has(key): return
	city.galleries[key] = city.galleries[key].filter(func(duct: AABB) -> bool: return not duct.grow(.5).intersects(site.bounds))
	if city.galleries[key].is_empty(): city.galleries.erase(key)


func _settle(city) -> void:
	city.sites.assign(city.sites.filter(func(site) -> bool: return site.key!=NONE))
	var road = city.built_networks[city.Net.ROAD]
	var gone := {}
	for key: Vector3i in planned:
		for d: Vector3i in planned[key]:
			if not d in city.street_arms[key]: gone[(road.position(key)+Vector3(d)*(Weave.BAY*.25)).round()] = true
	city.streets.assign(city.streets.filter(func(strip: AABB) -> bool: return not gone.has(strip.get_center().round())))


## The superblock that one quarter of a bay belongs to, or null if it kept its
## plan, as quarantined bays do. `q` points from the middle of the bay into it.
func field_at(key: Vector3i,q: Vector2i) -> Field:
	if not active or sealed.has(key) or not _lines.has(key.y): return null
	var first := _lines[key.y]
	var low := Vector2i(key.x-int(q.x<0),key.z-int(q.y<0))-first
	return fields.get(Vector3i(floori(low.x/float(SIDE))*SIDE+first.x,key.y,floori(low.y/float(SIDE))*SIDE+first.y))


func around(key: Vector3i) -> Array[Field]:
	var found: Array[Field] = []
	for q in Weave.QUARTERS:
		var field := field_at(key,q)
		if field and not field in found: found.append(field)
	return found


## Streets of one superblock. The first caller works them out, others wait. The
## skyline lays out the same city once more, which shares what is still there.
func weave(city,field: Field) -> Weave:
	field.gate.lock()
	if not field.made:
		var v = city.plan.volume
		var name := [v.data.world_seed,v.x,v.z,field.key,city.pools]
		_lock.lock()
		var other: WeakRef = _known.get(name)
		_lock.unlock()
		field.made = other.get_ref() if other else null
		if not field.made:
			field.made = Weave.new(city,field.key,field.kind,field.at,field.seed_id,field.closed)
			_lock.lock()
			if _known.size()>400:
				for old in _known.keys(): if not _known[old].get_ref(): _known.erase(old)
			_known[name] = weakref(field.made)
			_lock.unlock()
	field.gate.unlock()
	return field.made


## The same if they are worked out by now. Only for the main thread.
func done(field: Field) -> Weave: return null if field in _tasks else field.made


## The same for several bays, each of them started at once. Behind a loading
## screen `urgent` work may use every worker, not just the few for slow jobs.
func all_ready(city,keys: Array,urgent := false) -> bool:
	var whole := true
	for key: Vector3i in keys: if not ready(city,key,urgent): whole = false
	return whole


## Whether slice() returns at once. If not, workers start on what is missing.
## Only for the main thread, which must not wait half a second for a street.
func ready(city,key: Vector3i,urgent := false) -> bool:
	for field in _tasks.keys():
		if not WorkerThreadPool.is_task_completed(_tasks[field][0]): continue
		WorkerThreadPool.wait_for_task_completion(_tasks[field][0])
		_tasks.erase(field)
	var whole := true
	for field in around(key):
		if done(field): continue
		if not field in _tasks: _tasks[field] = [WorkerThreadPool.add_task(func() -> void: if not _leaving: weave(city,field),urgent,"Streets"),self]
		whole = false
	return whole


## Nobody waits for these streets any more. Finishes what has begun.
func leave() -> void:
	_leaving = true
	for field in _tasks.keys():
		if _tasks[field][1]!=self: continue
		WorkerThreadPool.wait_for_task_completion(_tasks[field][0])
		_tasks.erase(field)
	_leaving = false


## The program ends.
static func leave_all() -> void:
	for task in _tasks.values(): if task[1]: task[1].leave()


## What touches one bay, in metres of the plan.
func slice(city,key: Vector3i) -> Slice:
	var whole := Slice.new()
	for field in around(key):
		var part: Slice = weave(city,field).parts[Vector2i(key.x,key.z)]
		whole.roads.append_array(part.roads)
		whole.houses.append_array(part.houses)
		whole.poles.append_array(part.poles)
		whole.trees.append_array(part.trees)
		whole.yards.append_array(part.yards)
		whole.lots.append_array(part.lots)
	return whole
