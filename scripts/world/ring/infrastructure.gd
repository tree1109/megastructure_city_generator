extends RefCounted
## L2 networks in local bay coordinates (X,Z) and absolute metres (Y).
## Each service is a separate undirected graph; external stubs never supply it.
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const B := Volume.BAY
const DIR := [Vector3i.RIGHT,Vector3i.LEFT,Vector3i.BACK,Vector3i.FORWARD]
enum { ROAD, FREIGHT, WATER, POWER }
# Half widths of a local street and of an arterial with a median.
const LOCAL := 7.
const ARTERIAL := 11.
# From the deck centre, between the street and the diagonal ramp exit.
const BESIDE := Vector3(28,0,88)
var plan: Plan
var kind: int
var adjacency: Dictionary[Vector3i,Array] = {}
var edges: Array[Link] = []
var ports: Array[Link] = []
var sources: Array[Vector3i] = []
var toward: Dictionary[Vector3i,Vector3i] = {}
var external: Dictionary[Vector3i,bool] = {}
var vertical := 0
# Every edge is ranked from up to three squares. Only kept while planning.
var _ranks := {}
var _usable: Dictionary[Vector3i,bool] = {}
var _salt: int


class Link:
	var a: Vector3i
	var b: Vector3i
	var points: PackedVector3Array

	func _init(start: Vector3i, end: Vector3i, path: PackedVector3Array) -> void:
		a = start
		b = end
		points = path


func _init(zones: Plan, service: int, original = null, failed: Dictionary = {}) -> void:
	plan = zones
	kind = service
	_salt = zones.volume.data.sub_seed(260+kind,B)
	if original!=null:
		assert(original.plan==zones and original.kind==kind)
		_recover(original,failed)
		_trace()
		return
	for p in plan.parcels:
		var lot := plan.parcels[p]
		if not _open(p): continue
		adjacency[p] = []
		if _source(p,lot): sources.append(p)
	for p in adjacency:
		for d in DIR:
			var q: Vector3i = p+d
			if plan.volume.crosses_wall(p.x,q.x): continue
			if adjacency.has(q) and q<p: continue
			if not _open(q) or _closed(p,q) or _redundant(p,q): continue
			if adjacency.has(q):
				_join(Link.new(p,q,PackedVector3Array([position(p),position(q)])))
			else:
				ports.append(Link.new(p,q,PackedVector3Array([position(p),position(p).lerp(position(q),.5)])))
		_riser(p)
	_ranks.clear()
	_usable.clear()
	_trace()


# Preserve the original routes, including the exact riser locations. Links
# are immutable, but adjacency and reachability belong to this snapshot.
func _recover(original, failed: Dictionary) -> void:
	for p in original.adjacency:
		if not failed.has(p): adjacency[p] = []
	for p in original.sources:
		if adjacency.has(p): sources.append(p)
	for link: Link in original.edges:
		if not adjacency.has(link.a) or not adjacency.has(link.b): continue
		_join(link)
		if link.a.y!=link.b.y: vertical += 1
	for port: Link in original.ports:
		if adjacency.has(port.a) and not failed.has(port.b): ports.append(port)


func _lot(p: Vector3i) -> Plan.Parcel:
	return plan.parcels.get(p) if plan.parcels.has(p) else plan.rim.get(p)


func _active(lot: Plan.Parcel) -> bool:
	if not lot or lot.kind in [Plan.RESERVE,Plan.NATURE]: return false
	# Local delivery can use roads; the freight grid serves industry, terminals
	# and transfer bays beside the cores.
	return kind!=FREIGHT or lot.kind!=Plan.HOME or lot.core


# Streets and mains go round an automated works, never through it.
func _open(p: Vector3i) -> bool:
	if _usable.has(p): return _usable[p]
	var open := _active(_lot(p)) and not plan.volume.factories.covers(p)
	_usable[p] = open
	return open


func _closed(p: Vector3i, q: Vector3i) -> bool:
	return plan.volume.factories.closes(p,q-p)


func global_key(p: Vector3i) -> Vector3i:
	var v := plan.volume
	# 4,194,304,000 longitudinal bays exceed the positive range of Vector3i.
	# A signed interval centred on the seam keeps every ID in range.
	var x := posmod((v.x>>8)-(Volume.SIDE>>1)+p.x,Volume.PERIOD)
	if x>=Volume.PERIOD>>1: x -= Volume.PERIOD
	return Vector3i(x,p.y,(v.z>>8)-(Volume.SIDE>>1)+p.z)


func _source(p: Vector3i, lot: Plan.Parcel) -> bool:
	if kind==ROAD or kind==FREIGHT: return lot.kind==Plan.HUB
	var roll := (hash(global_key(p)) ^ _salt) & 65535
	if kind==POWER:
		# Generation/transformer sites on connected industrial platforms.
		return lot.kind==Plan.INDUSTRY and lot.links>=2 and roll<4800
	# Collectors on humid open decks and intake pumps at the lowest served tier.
	var bottom := plan.volume.cell_at(p.x,p.z).floors[0]
	return lot.moisture>=25. and (lot.light>=.85 or p.y==bottom) and roll<lot.moisture*55.


# Arterials follow every fourth line of the world lattice. Each storey has
# its own set, so stacked decks do not repeat one plan.
func arterial(p: Vector3i, d: Vector3i) -> bool:
	if d.y: return false
	var key := global_key(p)
	var storey := hash(Vector2i(p.y,_salt))
	return posmod(key.z+storey,4)==0 if d.x else posmod(key.x+(storey>>4),4)==0


func half_width(p: Vector3i, d: Vector3i) -> float:
	return ARTERIAL if arterial(p,d) else LOCAL


func _priority(p: Vector3i, q: Vector3i) -> int:
	# Corners of an edge add up to a number no other edge shares.
	var edge := p+q
	if _ranks.has(edge): return _ranks[edge]
	var rank := _rank(p,q)
	_ranks[edge] = rank
	return rank


func _rank(p: Vector3i, q: Vector3i) -> int:
	var start := global_key(p.min(q))
	var horizontal := p.x!=q.x
	var preferred := horizontal if kind in [ROAD,WATER] else not horizontal
	var key := Vector3i(start.x,start.y^_salt,start.z^(733 if horizontal else 0))
	var importance := 0
	for lot in [_lot(p),_lot(q)]:
		if lot.kind==Plan.HUB: importance += 3
		if kind==FREIGHT and lot.kind==Plan.INDUSTRY: importance += 1
		if kind==ROAD and lot.kind==Plan.HOME: importance += 1
	# Pruning only drops the lowest edge of a square. Ranking arterials above
	# all others keeps them whole without cutting anything off.
	if kind==ROAD and arterial(p,q-p): importance += 16
	return importance*131072+(32768 if preferred else 0)+(hash(key)&65535)


func _redundant(a: Vector3i, b: Vector3i) -> bool:
	# Remove an edge only when three strictly higher-ranked edges go around
	# a complete square. This preserves reachability and needs only one halo.
	var side := Vector3i.RIGHT if a.x==b.x else Vector3i.BACK
	var score := _priority(a,b)
	for d in [side,-side]:
		var c: Vector3i = a+d
		var e: Vector3i = b+d
		if plan.volume.crosses_wall(a.x,c.x): continue
		if not _open(c) or not _open(e): continue
		if _closed(a,c) or _closed(c,e) or _closed(e,b): continue
		if score<_priority(a,c) and score<_priority(c,e) and score<_priority(e,b): return true
	return false


func position(p: Vector3i) -> Vector3:
	return Vector3((p.x+.5)*B,p.y,(p.z+.5)*B)


func _riser(p: Vector3i) -> void:
	var lot := plan.parcels[p]
	if not lot.core or lot.floors<2: return
	var cell := plan.volume.cell_at(p.x,p.z)
	for y in cell.floors:
		if y<=p.y: continue
		var q := Vector3i(p.x,y,p.z)
		if not adjacency.has(q): continue
		# Travel from the deck centre into the 64 m core. A 16 m inset
		# keeps the shaft inside both its supporting core and the same bay.
		# A ramp barrel fills that corner completely, so people and freight
		# change floors on the deck beside it. Pipes and cables use the well.
		for corner in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
			if not plan.volume.has_riser(p.x+corner.x,p.z+corner.y): continue
			if plan.volume.factories.quarter(q,Vector3i(corner.x*2-1,0,corner.y*2-1)): continue
			var offset := Vector3(112,0,112)
			if kind in [ROAD,FREIGHT] and plan.volume.cores.has(Vector2i(p.x,p.z)+corner): offset = BESIDE
			var inset := offset*Vector3(corner.x*2-1,0,corner.y*2-1)
			_join(Link.new(p,q,PackedVector3Array([position(p),position(p)+inset,position(q)+inset,position(q)])))
			vertical += 1
			return


func _join(edge: Link) -> void:
	edges.append(edge)
	adjacency[edge.a].append(edge.b)
	adjacency[edge.b].append(edge.a)


func _trace() -> void:
	# Multi-source BFS, shortest by number of connections inside this window.
	var queue := sources.duplicate()
	for p in sources: toward[p] = p
	var i := 0
	while i<queue.size():
		var p: Vector3i = queue[i]
		i += 1
		for q in adjacency[p]:
			if toward.has(q): continue
			toward[q] = p
			queue.append(q)
	queue.clear()
	for port in ports:
		if toward.has(port.a) or external.has(port.a): continue
		external[port.a] = true
		queue.append(port.a)
	i = 0
	while i<queue.size():
		var p: Vector3i = queue[i]
		i += 1
		for q in adjacency[p]:
			if not external.has(q):
				external[q] = true
				queue.append(q)


func path_to_source(start: Vector3i) -> Array[Vector3i]:
	var path: Array[Vector3i] = []
	if not toward.has(start): return path
	var p := start
	while true:
		path.append(p)
		if p==toward[p]: break
		p = toward[p]
	return path
