extends RefCounted
## The streets of one superblock as points and the ways between them, for whoever
## looks for a way on foot. Bends are points too. Worked out along with the
## streets, see street_weave.gd, in the same metres of the plan.
const BAY := 256.
const BEND := 2. # What a way may cut off.
var points := PackedVector2Array()
var rooms := PackedFloat32Array() # Half the width of the widest way there.
var ranks := PackedByteArray() # Class of that way.
var heights := PackedFloat32Array() # Above the deck.
var ways: Array[Vector2i] = []
var hubs: Dictionary[Vector2i,int] = {} # Crossings of the plan, by bay.
var laid: Array[int] = [] # Other points on streets of the plan. Neighbours share those.
var _nodes := {}
var _graph: AStar2D


func _init(roads: Array) -> void:
	for road in roads:
		var line: PackedVector2Array = road.line
		if road.given: line = _by_hubs(line)
		else: line = _by_climb(road)
		var last := _point(line[0],road,road.ends.x)
		for i in range(1,line.size()):
			var next := _point(line[i],road,road.ends.y if i==line.size()-1 else -1)
			if next!=last: ways.append(Vector2i(last,next))
			last = next
	_nodes.clear()


# With the places where a raised street begins to climb or levels out.
static func _by_climb(road) -> PackedVector2Array:
	if road.climb.is_empty(): return trim(road.line,BEND)
	var result := PackedVector2Array()
	var part := PackedVector2Array()
	var next := 0
	var s := 0.
	var row: PackedVector2Array = road.risen()
	for i in row.size():
		if i: s += row[i].distance_to(row[i-1])
		part.append(row[i])
		while next<road.climb.size() and road.climb[next].x<s-.02: next += 1
		if i<row.size()-1 and (next==road.climb.size() or absf(road.climb[next].x-s)>.02): continue
		if part.size()>1:
			part = trim(part,BEND)
			if not result.is_empty(): part.remove_at(0)
			result.append_array(part)
			part = PackedVector2Array([row[i]])
	return result


# Streets of the plan are straight and only change hands where they cross.
static func _by_hubs(line: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array([line[0]])
	for i in range(1,line.size()-1): if hub_at(line[i])!=Vector2i.MAX: result.append(line[i])
	result.append(line[-1])
	return result


## The bay whose middle this is, or MAX.
static func hub_at(p: Vector2) -> Vector2i:
	var bay := Vector2i((p/BAY).floor())
	return bay if p.distance_squared_to((Vector2(bay)+Vector2.ONE*.5)*BAY)<.04 else Vector2i.MAX


# Nodes of the lattice stand for one place, however many roads end there.
func _point(p: Vector2,road,node: int) -> int:
	var hub := hub_at(p)
	var index: int = hubs.get(hub,-1) if hub!=Vector2i.MAX else _nodes.get(node,-1)
	if index<0:
		index = points.size()
		points.append(p)
		rooms.append(road.half)
		ranks.append(road.rank)
		heights.append(0. if road.climb.is_empty() else road.height(_along(road.line,p)))
		if hub!=Vector2i.MAX: hubs[hub] = index
	elif road.half>rooms[index]:
		rooms[index] = road.half
		ranks[index] = road.rank
	if node>=0: _nodes[node] = index
	if road.given and hub==Vector2i.MAX and not index in laid: laid.append(index)
	return index


static func _along(line: PackedVector2Array,p: Vector2) -> float:
	var best := INF
	var found := 0.
	var s := 0.
	for i in range(1,line.size()):
		var on := Geometry2D.get_closest_point_to_segment(p,line[i-1],line[i])
		if on.distance_to(p)<best:
			best = on.distance_to(p)
			found = s+on.distance_to(line[i-1])
		s += line[i].distance_to(line[i-1])
	return found


## Without the points that lie within `slack` of the rest.
static func trim(p: PackedVector2Array,slack: float) -> PackedVector2Array:
	if p.size()<3: return p
	var far := slack
	var at := 0
	for i in range(1,p.size()-1):
		var d := p[i].distance_to(Geometry2D.get_closest_point_to_segment(p[i],p[0],p[-1]))
		if d>far:
			far = d
			at = i
	if at==0: return PackedVector2Array([p[0],p[-1]])
	var result := trim(p.slice(0,at+1),slack)
	result.remove_at(result.size()-1)
	result.append_array(trim(p.slice(at),slack))
	return result


## Ways that lead where a deck came down or lost an edge, by number. `field` is
## the superblock of these streets.
func gone(history,field) -> Dictionary:
	var left := {} # What remains of such decks, by bay.
	for k in 5:
		for i in 5:
			var key: Vector3i = field.key+Vector3i(i,0,k)
			if history.fallen.has(key): left[Vector2i(key.x,key.z)] = PackedVector2Array()
			elif history.decks.has(key) and history.city.plan.parcels.has(key):
				var form = preload("res://scripts/world/ring/terrace.gd").new(history.city,key,history)
				if form.broken: left[Vector2i(key.x,key.z)] = form.plan
	var found := {}
	if left.is_empty(): return found
	for i in ways.size():
		var a := points[ways[i].x]
		var b := points[ways[i].y]
		var n := ceili(a.distance_to(b)/6.)
		for j in n+1:
			var p := a.lerp(b,float(j)/maxi(n,1))
			var bay := Vector2i((p/BAY).floor())
			if not left.has(bay) or (not left[bay].is_empty() and Geometry2D.is_point_in_polygon(p,left[bay])): continue
			found[i] = true
			break
	return found


## The nearest place on any way but the `closed` ones: number of the way, or -1.
func nearest(p: Vector2,closed := {}) -> int:
	var best := INF
	var found := -1
	for i in ways.size():
		if closed.has(i): continue
		var far := p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,points[ways[i].x],points[ways[i].y]))
		if far>=best: continue
		best = far
		found = i
	return found


func on(way: int,p: Vector2) -> Vector2:
	return Geometry2D.get_closest_point_to_segment(p,points[ways[way].x],points[ways[way].y])


## Along the streets from one place to another, around the `closed` ways. Empty
## if they do not meet.
func path(from: Vector2,to: Vector2,closed := {}) -> PackedVector2Array:
	if not _graph:
		_graph = AStar2D.new()
		_graph.reserve_space(points.size()+2)
		for i in points.size(): _graph.add_point(i,points[i])
		for way in ways: _graph.connect_points(way.x,way.y)
	var legs := [nearest(from,closed),nearest(to,closed)]
	if legs[0]<0: return []
	for i: int in closed: _graph.disconnect_points(ways[i].x,ways[i].y)
	for i in 2:
		_graph.add_point(points.size()+i,on(legs[i],[from,to][i]))
		_graph.connect_points(points.size()+i,ways[legs[i]].x)
		_graph.connect_points(points.size()+i,ways[legs[i]].y)
	if legs[0]==legs[1]: _graph.connect_points(points.size(),points.size()+1)
	var result := _graph.get_point_path(points.size(),points.size()+1)
	for i in 2: _graph.remove_point(points.size()+i)
	for i: int in closed: _graph.connect_points(ways[i].x,ways[i].y)
	if result.is_empty(): return result
	result.insert(0,from)
	result.append(to)
	return result


static func metres(line: PackedVector2Array) -> float:
	var sum := 0.
	for i in range(1,line.size()): sum += line[i].distance_to(line[i-1])
	return sum
