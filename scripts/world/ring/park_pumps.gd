extends RefCounted
## Which pumps of the parks stand still, and how far the water has come since
## one of them runs again. The plan of a park never changes with it. Only what
## the traveller did outlives a streamed bay, under the number of the site and
## of the pump in it.
const Plan := preload("res://scripts/world/ring/park_plan.gd")
enum { CABLE = 1, WHEEL = 2 }
const JOBS := {
	CABLE:{"title":"換馬達並接電","done":"馬達換好了","cost":{"motor":1}},
	WHEEL:{"title":"清葉輪並換閥門","done":"葉輪轉得動了","cost":{"valve":1}}
}
const PACE := 4. # Metres a second that the water gains in a dry bed.
const EBB := .55 # Metres a lake falls when nothing feeds it.
const RISE := 40. # Seconds until it is full again.
const DRY := -1.
var now := 0.
var known := {} # Pumps whose box the traveller has read. The map shows these.
var _fixed := {} # Jobs done, by pump.
var _since := {} # When it began to run.
var _until := 0.


## A pump in any run of the game. The index of a park depends on the order in
## which the parks were found, so it cannot be saved.
static func key(plan: Plan, n: int) -> Vector2i: return Vector2i(plan.salt,n)


## Jobs that a pump needs before anybody came. Half of them run.
static func faults(plan: Plan, n: int) -> int:
	var flow: Dictionary = plan.site.flows.filter(func(f: Dictionary) -> bool: return f.has("core") or f.has("pump"))[n]
	if not flow.get("still",plan.unit(210,n)<.5): return 0
	return CABLE | (WHEEL if plan.unit(211,n)<.6 else 0)


## The pump at the head of a stream, or -1.
static func source(plan: Plan, i: int) -> int:
	if plan.streams[i].outlet: return -1
	var n := 0
	for k in i: n += int(not plan.streams[k].outlet)
	return n


func left(plan: Plan, n: int) -> int: return faults(plan,n) & ~int(_fixed.get(key(plan,n),0))


## Seconds since a pump came up: DRY, or INF where it always ran.
func running(plan: Plan, n: int) -> float:
	if left(plan,n)!=0: return DRY
	return INF if faults(plan,n)==0 else now-float(_since.get(key(plan,n),now))


func mend(plan: Plan, n: int, job: int) -> void:
	var id := key(plan,n)
	_fixed[id] = int(_fixed.get(id,0)) | job
	if left(plan,n)!=0 or _since.has(id): return
	_since[id] = now
	var way := 0.
	for s in plan.streams: way += s.p.size()*Plan.RUN
	_until = maxf(_until,now+way/PACE+RISE)


## Whether some water is still on its way.
func moving() -> bool: return now<_until


## Metres from its head that a stream has water: DRY, or INF where it always ran.
func front(plan: Plan, i: int) -> float:
	var n := source(plan,i)
	if n<0:
		if plan.streams[i].arrives: return INF # A canal between two lakes.
		var full := _filling(plan)
		return INF if full==-INF else maxf(DRY,(now-full-RISE)*PACE)
	if left(plan,n)!=0: return DRY
	return INF if faults(plan,n)==0 else (now-float(_since.get(key(plan,n),now)))*PACE


## How far the lake lies below its shore.
func ebb(plan: Plan) -> float: return EBB*(1.-clampf((now-_filling(plan))/RISE,0.,1.))


# When the first water reaches the lake again, -INF if it always did.
func _filling(plan: Plan) -> float:
	var first := INF
	for i in plan.streams.size():
		var n := source(plan,i)
		if n<0: continue
		if faults(plan,n)==0: return -INF
		if left(plan,n)==0: first = minf(first,float(_since.get(key(plan,n),now))+plan.streams[i].p.size()*Plan.RUN/PACE)
	return first if not plan.pumps.is_empty() else -INF


## Whether the traveller knows that a stream has no water.
func known_dry(plan: Plan, i: int) -> bool:
	if front(plan,i)>0.: return false
	var n := source(plan,i)
	if n>=0: return known.has(key(plan,n))
	return range(plan.pumps.size()).all(func(k: int) -> bool: return known.has(key(plan,k)))
