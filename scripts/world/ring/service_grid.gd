extends RefCounted
## Live services in one plan. Geometry and the site's historical graphs stay
## immutable. Only the small set of player changes outlives a streamed plan.
const History := preload("res://scripts/world/ring/site_history.gd")
const Net := History.Net
const W := Net.WATER
const E := Net.POWER
const NONE := Vector3i.MAX
const GENERATION_KW := 180
const LIFT_KW := 24
const TRUNK_KW := 900 # What a column hands to each storey from the trunk line.
const Receiving := preload("res://scripts/world/ring/receiving_state.gd")
const PUMP_KW := 5
const BACKUP_SECONDS := 45.
const MIN_KPA := 60.
var power: Net
var water: Net
var feeds: Dictionary[Vector2i,Vector3i] = {}
var outlets: Dictionary[Vector2i,Dictionary] = {}
var damaged := {W:{}, E:{}}
var changes: Dictionary
var island: Dictionary[Vector3i,int] = {}
var spare: Array[int] = []
var pressure: Dictionary[Vector3i,float] = {}
var running: Dictionary[Vector2i,bool] = {}
var assigned: Dictionary[Vector2i,bool] = {}
var version := 0
# Taps of the high voltage cables in the columns, and the stations before them.
var stations: Receiving
var trunks: Dictionary[Vector2i,Array] = {}
var _taps: Dictionary[Vector2i,Array] = {}
var _fed: Dictionary[Vector3i,bool] = {}


func _init(history: History, evolved: bool, edits: Dictionary, receiving: Receiving = null) -> void:
	changes = edits
	stations = receiving
	var graphs: Dictionary = history.networks if evolved else history.city.built_networks
	power = graphs[E]
	water = graphs[W]
	var cables := _risers(power)
	var pipes := _risers(water)
	for post in history.city.plan.volume.cores.values():
		# Prefer an actual shaft takeoff. Without a riser, a horizontal
		# connection supplies only its own landing or the lift switchboard.
		var electric := _connections(post,power,cables)
		var taps := _connections(post,water,pipes)
		outlets[post.cell] = taps
		if not electric.is_empty():
			var feed: Vector3i = electric.values()[0]
			feeds[post.cell] = feed
			var supplies: Array = history.city.plan.volume.factories.supplies(post.cell) if stations else []
			if not supplies.is_empty():
				trunks[post.cell] = supplies
				_taps[post.cell] = electric.values()
			if evolved: _age(history,feed,E)
		if evolved:
			for key: Vector3i in taps.values(): _age(history,key,W)
	rebuild()


static func _risers(net: Net) -> Dictionary:
	# A parcel can carry a riser in a different corner. Use the actual
	# bend location when choosing the column's service connection.
	var taps := {}
	for edge in net.edges:
		if edge.a.y==edge.b.y or edge.points.size()!=4: continue
		var bend := edge.points[1]
		var corner := Vector2i(roundi(bend.x/Net.B),roundi(bend.z/Net.B))
		var core := net.plan.volume.cores.get(corner) as Net.Volume.Core
		if not core or not core.seats.has(edge.a) or not core.seats.has(edge.b): continue
		var at: Dictionary = taps.get_or_add(corner,{})
		at[edge.a] = true
		at[edge.b] = true
	return taps


static func _connections(post: Net.Volume.Core, net: Net, risers: Dictionary) -> Dictionary:
	var result := {}
	var ranks := {}
	var taps: Dictionary = risers.get(post.cell,{})
	for key in post.seats:
		if not net.adjacency.has(key): continue
		if not taps.has(key) and key not in net.sources and not net.adjacency[key].any(func(q): return q.y==key.y): continue
		var rank := 2*int(net.toward.has(key))+int(taps.has(key))
		if rank>ranks.get(key.y,-1):
			result[key.y] = key
			ranks[key.y] = rank
	# Feed the switchboard from the best connected tier, lowest first.
	var order := result.keys()
	order.sort_custom(func(a,b): return ranks[a]>ranks[b] if ranks[a]!=ranks[b] else a<b)
	var sorted := {}
	for y in order: sorted[y] = result[y]
	return sorted


func _age(history: History, key: Vector3i, kind: int) -> void:
	var roll := (hash(power.global_key(key)) ^ power.plan.volume.data.sub_seed(410+kind,256)) & 65535
	var chance := clampf(history.decks[key].stress*.56-.06,.05,.48)
	if roll<65536.*chance: damaged[kind][key] = true


func broken(kind: int, key: Vector3i) -> bool:
	return changes.get(kind,{}).get(key,damaged[kind].has(key))


func fault(kind: int, key: Vector3i, failed: bool) -> bool:
	if kind!=W and kind!=E: return false
	var net := water if kind==W else power
	if not net.adjacency.has(key) or broken(kind,key)==failed: return false
	changes.get_or_add(kind,{})[key] = failed
	rebuild()
	return true


func rebuild() -> void:
	# A failed junction isolates all of its incident links. Intact loops
	# still reroute through the rest of the same connected component.
	island.clear()
	spare.clear()
	_fed.clear()
	for c in trunks: if fed(c): for p in _taps[c]: _fed[p] = true
	for source: Vector3i in power.sources+_fed.keys():
		if island.has(source) or broken(E,source): continue
		var index := spare.size()
		var budget := 0
		var queue: Array[Vector3i] = [source]
		island[source] = index
		for p in queue:
			if p in power.sources: budget += GENERATION_KW
			if _fed.has(p): budget += TRUNK_KW
			budget -= 3 if power.plan.parcels[p].kind==Net.Plan.INDUSTRY else 1
			if p in water.sources and not broken(W,p): budget -= PUMP_KW
			for q: Vector3i in power.adjacency[p]:
				if not island.has(q) and not broken(E,q):
					island[q] = index
					queue.append(q)
		spare.append(budget)
	_water_pressure()
	_dispatch()


# Does the trunk line reach this column? Local stations carry on without it.
func fed(c: Vector2i) -> bool:
	return trunks.get(c,[]).any(func(site): return stations.live(site))


func _water_pressure() -> void:
	# Residual pressure after the best surviving route. A powered booster
	# offsets static lift at each riser. All links still have positive loss.
	pressure.clear()
	var queue: Array[Vector3i] = []
	for p in water.sources:
		if live(p) and not broken(W,p):
			pressure[p] = 420.
			queue.append(p)
	for p in queue:
		for q: Vector3i in water.adjacency[p]:
			if broken(W,q) or (q.y>p.y and not live(p)): continue
			var kpa := pressure[p]-8.-absf(q.y-p.y)*.08
			if kpa>pressure.get(q,0.):
				pressure[q] = kpa
				queue.append(q)


func live(point: Vector3i) -> bool:
	return island.has(point) and spare[island[point]]>=0


func _dispatch() -> void:
	assigned.clear()
	for c in running:
		if mains(c):
			assigned[c] = true
			spare[island[feeds[c]]] -= LIFT_KW
	version += 1


func motor(c: Vector2i, on: bool) -> void:
	if running.has(c)==on: return
	for assigned_cell in assigned:
		spare[island[feeds[assigned_cell]]] += LIFT_KW
	if on: running[c] = true
	else: running.erase(c)
	_dispatch()


func mains(c: Vector2i) -> bool:
	if changes.get("isolated",{}).get(c,false): return false
	var p := feeds.get(c,NONE) as Vector3i
	return assigned.has(c) or (island.has(p) and spare[island[p]]>=LIFT_KW)


func reserve(c: Vector2i) -> float:
	return changes.get("backup",{}).get(c,0.)


func activate(c: Vector2i) -> bool:
	if mains(c) or reserve(c)>0.: return false
	changes.get_or_add("backup",{})[c] = BACKUP_SECONDS
	version += 1
	return true


func consume(c: Vector2i, delta: float) -> void:
	if mains(c) or reserve(c)<=0.: return
	var old := reserve(c)
	var left := maxf(0.,old-delta)
	changes.backup[c] = left
	if ceili(old)!=ceili(left): version += 1


func switch_feed(c: Vector2i) -> void:
	if not feeds.has(c): return
	var key := feeds[c]
	if broken(E,key):
		fault(E,key,false)
	else:
		var switches: Dictionary = changes.get_or_add("isolated",{})
		switches[c] = not switches.get(c,false)
		rebuild()


func tap(c: Vector2i, y: int) -> Vector3i:
	return outlets.get(c,{}).get(y,NONE)


func flow(point: Vector3i) -> float:
	var kpa := pressure.get(point,0.) as float
	return clampf(kpa/1000.,.08,.5) if kpa>=MIN_KPA else 0.


func draw(point: Vector3i, now: float, receive: Callable) -> String:
	var rate := flow(point)
	if rate<=0.: return "無供水，請檢查水源、管路與泵站供電"
	var ready: Dictionary = changes.get("refill",{})
	if now<ready.get(point,0.): return "正在補水，請稍候"
	var reason: String = receive.call()
	if not reason.is_empty(): return reason
	changes.get_or_add("refill",{})[point] = now+.5/rate
	return "取得 0.5 L 生水，煮沸後再飲用"
