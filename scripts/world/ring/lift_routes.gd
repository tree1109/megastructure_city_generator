extends RefCounted
## From every bay of a plan, the way along standing streets to the nearest lift
## landing on the same level. Distances follow the middle of the streets. Where
## the plan gave way to streets that grew, the table holds an estimate, as only
## the quarter around a board is sure to be worked out. See way().
const Access := preload("res://scripts/world/ring/core_access.gd")
const Walk := preload("res://scripts/world/ring/street_walk.gd")
const Volume := Access.V
const BAY := Volume.BAY
const LANDING := 85. # From the middle of the core, on the deck beside the footbridge.
const WINDING := 1.35 # Streets that grew against the straight line.
var doors: Dictionary[Vector3i,Vector3] = {}
var next: Dictionary[Vector3i,Vector3i] = {} # The bay itself where the landing is.
var metres: Dictionary[Vector3i,float] = {}
var _history: WeakRef
var _gone := {} # Ways of old quarters that came down, by superblock.


# What a traveller does at a crossing.
class Way:
	var heading: Vector3
	var length: float
	var rough := false # Part of the length is an estimate.


func _init(history) -> void:
	_history = weakref(history)
	var city = history.city
	var streets := {}
	for link in history.networks[0].edges:
		if link.a.y!=link.b.y: continue
		var length: float = BAY*(1. if straight(city,link.a,link.b) else WINDING)
		streets.get_or_add(link.a,{})[link.b] = length
		streets.get_or_add(link.b,{})[link.a] = length
	for post: Volume.Core in history.city.plan.volume.cores.values():
		var ramp: Volume.Ramp = history.city.ramps.get(post.cell)
		var stops: Array[Vector3i] = []
		if ramp: stops = ramp.active(history.city,history.fallen)
		var way := Access.new(post,history.fallen,ramp,stops)
		for y in way.portals:
			var at: Vector3 = post.center*Vector3(1,0,1)+Vector3.UP*y+way.portals[y]*LANDING
			var key := Vector3i(floori(at.x/BAY),y,floori(at.z/BAY))
			if not streets.has(key): continue
			var far := at.distance_to(middle(key))
			if _field(city,key,at): far *= WINDING
			if metres.get(key,INF)<=far: continue
			doors[key] = at
			metres[key] = far
			next[key] = key
	# The nearest first, and of equals the one found first.
	var queue := []
	var start := doors.keys()
	start.sort_custom(func(a,b): return metres[a]<metres[b])
	for key in start: queue.append([metres[key],queue.size(),key])
	var head := 0
	while head<queue.size():
		var key: Vector3i = queue[head][2]
		var far: float = queue[head][0]
		head += 1
		if far>metres[key]: continue
		for other: Vector3i in streets[key]:
			var sum: float = far+streets[key][other]
			if metres.get(other,INF)<=sum: continue
			metres[other] = sum
			next[other] = key
			var item := [sum,queue.size(),other]
			queue.insert(queue.bsearch(item,true) if queue.back()>item else queue.size(),item)


static func middle(key: Vector3i) -> Vector3:
	return Vector3((key.x+.5)*BAY,key.y,(key.z+.5)*BAY)


## Whether the street of the plan is still there.
static func straight(city,a: Vector3i,b: Vector3i) -> bool:
	return b-a in city.street_arms.get(a,[]) or not b-a in city.grown.planned.get(a,[])


# Of the streets that grew at a place in this bay.
static func _field(city,key: Vector3i,at: Vector3):
	var p := at-middle(key)
	return city.grown.field_at(key,Vector2i(1 if p.x>0. else -1,1 if p.z>0. else -1))


# Where to head from the crossing of this bay.
func toward(key: Vector3i) -> Vector3:
	return doors[key] if next[key]==key else middle(next[key])


# Whether the table only guesses the length of some part.
func _rough(city,key: Vector3i) -> bool:
	while next[key]!=key:
		if not straight(city,key,next[key]): return true
		key = next[key]
	return _field(city,key,doors[key])!=null


## Seen from a board at the crossing of this bay. The first streets that grew are
## worked out here, unless somebody did before, which takes a moment.
func way(city,key: Vector3i,from: Vector3) -> Way:
	var on := middle(key)
	if next[key]==key:
		var field = _field(city,key,doors[key])
		if field: return _through(city,field,key,on)
		var short := Way.new()
		short.heading = doors[key]-from
		short.length = Vector2(short.heading.x,short.heading.z).length()
		return short
	if not straight(city,key,next[key]):
		var d := next[key]-key
		return _through(city,city.grown.field_at(key,Vector2i(d.x if d.x else 1,d.z if d.z else 1)),next[key],on)
	var result := Way.new()
	result.heading = middle(next[key])-on
	result.length = metres[key]
	result.rough = _rough(city,key)
	return result


## Seen from a street of an old quarter, or null anywhere else. The crossing of
## the bay may lie behind, so compare it with the next one and with every
## landing in the quarter.
func between(city,key: Vector3i,from: Vector3) -> Way:
	var field = _field(city,key,from)
	if field==null: return null
	var best := _through(city,field,key,from)
	var ways := []
	if next[key]!=key and city.grown.weave(city,field).walk.hubs.has(Vector2i(next[key].x,next[key].z)): ways.append(_through(city,field,next[key],from))
	for k in 5:
		for i in 5:
			var at: Vector3i = field.key+Vector3i(i,0,k)
			if doors.has(at) and _field(city,at,doors[at])==field: ways.append(_along_streets(city,field,from,doors[at]))
	for one: Way in ways: if one.length<best.length: best = one
	return best


# Along streets that grew, to the landing or to where the plan goes on.
func _through(city,field,at: Vector3i,from: Vector3) -> Way:
	while next[at]!=at and city.street_arms.get(at,[]).is_empty(): at = next[at]
	if next[at]==at and _field(city,at,doors[at])==field: return _along_streets(city,field,from,doors[at])
	var result := _along_streets(city,field,from,middle(at))
	result.length += metres[at]
	result.rough = result.rough or _rough(city,at)
	return result


func _along_streets(city,field,from: Vector3,goal: Vector3) -> Way:
	var walk: Walk = city.grown.weave(city,field).walk
	var history = _history.get_ref()
	if not _gone.has(field): _gone[field] = walk.gone(history,field) if history else {}
	var line := walk.path(Vector2(from.x,from.z),Vector2(goal.x,goal.z),_gone[field])
	var result := Way.new()
	if line.is_empty():
		result.heading = goal-from
		result.length = from.distance_to(goal)*WINDING
		result.rough = true
		return result
	var p := _along(line,30.)
	result.heading = Vector3(p.x-from.x,0,p.y-from.z)
	result.length = Walk.metres(line)
	return result


static func _along(line: PackedVector2Array,far: float) -> Vector2:
	for i in range(1,line.size()):
		var leg := line[i].distance_to(line[i-1])
		if leg>=far: return line[i-1].lerp(line[i],far/leg)
		far -= leg
	return line[-1]


static func label(length: float) -> String:
	return "%d m"%(roundi(length/10.)*10) if length<1000. else "%.1f km"%(length/1000.)
