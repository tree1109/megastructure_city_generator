extends "res://scripts/world/ring/road_graph.gd"
## Junctions of the roads on one deck: the crossing in the middle of a bay, the
## exit of a spiral on a street beside it, and the places where a street or a
## viaduct joins the perimeter road. Plan-local metres, seen from above.
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const HALF := 128.
const CIRCLE := 22. # Outer kerb of a turning circle,
const FLARE := 8. # and the fillet between it and a street.
const APRON := 3. # Straight part of every mouth, with the crosswalk.
var hub: Joint
var tee: Joint # A spiral comes in here.
var circle := false
var spurs := [] # Edges that belong to the perimeter road.
var reach: Dictionary[Vector3i,Edge] = {} # Street that leaves the hub each way.
var beyond: Dictionary[Vector3i,Edge] = {} # Its other part, past the exit of a spiral.


func _init() -> void: super(PackedVector4Array(),PackedVector4Array(),[])


func _place(p: Vector2) -> Joint:
	var node := Joint.new()
	node.p = p
	nodes.append(node)
	return node


func _road(a: Joint,b: Joint,kind: int,points := PackedVector2Array()) -> Edge:
	_link(a,b,kind,NAN)
	var edge := edges[-1]
	edge.points = points if not points.is_empty() else PackedVector2Array([a.p,b.p])
	for i in range(1,edge.points.size()): edge.length += edge.points[i].distance_to(edge.points[i-1])
	for arm in a.arms: if arm.edge==edge: arm.line = (edge.points[1]-edge.points[0]).normalized()
	for arm in b.arms: if arm.edge==edge: arm.line = (edge.points[-2]-edge.points[-1]).normalized()
	for node: Joint in [a,b]: for arm in node.arms: arm.way = arm.line
	return edge


# Everything that meets in the middle of one bay, as it stands.
static func bay(city,key: Vector3i,fallen: Dictionary):
	var graph = new()
	graph._bay(city,key,fallen)
	return graph


func _bay(city,key: Vector3i,fallen: Dictionary) -> void:
	var roads: Net = city.built_networks[Net.ROAD]
	var c := roads.position(key)
	hub = _place(Vector2(c.x,c.z))
	var ramp = city.ramp_at(key)
	var path := PackedVector2Array()
	var exit := Vector3i.ZERO
	if ramp:
		exit = ramp.exits[key]
		path = ramp.paving(key)
		tee = _place(path[-1])
	var ends := {}
	if not city.street_arms.has(key): return
	for d: Vector3i in city.street_arms[key]: if not fallen.has(key+d): ends[d] = HALF
	for spur in city.edge_roads.spurs_at.get(key,[]): ends[spur.direction] = spur.length
	for d: Vector3i in ends:
		var kind := AVENUE if roads.arterial(key,d) and city.street_arms[key].has(d) else STREET
		var end := _place(hub.p+Vector2(d.x,d.z)*ends[d])
		if d==exit:
			reach[d] = _road(hub,tee,kind)
			beyond[d] = _road(tee,end,kind)
		else: reach[d] = _road(hub,end,kind)
		if not city.street_arms[key].has(d): spurs.append(reach[d])
	if ramp:
		if not ends.has(exit): # The street was lost behind the exit.
			reach[exit] = _road(hub,tee,AVENUE if roads.arterial(key,exit) and city.street_arms[key].has(exit) else STREET)
		var from := _place(path[0])
		_road(from,tee,SPIRAL,path)
	circle = city.roundabouts.has(key)
	for node: Joint in [hub,tee]: if node: _finish(node)


# Parts of a street that no junction takes, in metres from the middle.
func clear(d: Vector3i) -> Array[Vector2]:
	var parts: Array[Vector2] = []
	var from := 0.
	for road in [reach.get(d),beyond.get(d)]:
		if not road: continue
		parts.append(Vector2(from+road.cuts.x,from+road.length-road.cuts.y))
		from += road.length
	return parts


# A place on the perimeter road, with the ways that leave it.
static func rim(p: Vector2,ways: Array):
	var graph = new()
	graph.hub = graph._place(p)
	for way: Array in ways: graph._road(graph.hub,graph._place(p+way[0]*100.),way[1])
	graph._finish(graph.hub)
	return graph


# Four arms may be drawn after one of them was lost, with the same mouths.
func without(gone: Array) -> Joint:
	var rest := Joint.new()
	rest.p = hub.p
	for arm in hub.arms: if not arm.edge in gone: rest.arms.append(arm)
	return rest


func _finish(node: Joint) -> void:
	_settle(node)
	node.arms.sort_custom(func(a,b): return a.way.angle()<b.way.angle())
	if circle and node==hub:
		for arm in node.arms:
			var half := arm.edge.half()
			arm.mouth = sqrt(pow(CIRCLE+FLARE,2.)-pow(half+FLARE,2.))+APRON
			_cut(arm)
	elif node.arms.size()>2 or (node.arms.size()==2 and (absf(node.arms[0].way.dot(node.arms[1].way))<.95 or node.arms[0].edge.half()!=node.arms[1].edge.half())):
		_mouths(node)
		for arm in node.arms:
			if arm.mouth<4.: arm.mouth = 12.
			_cut(arm)


static func _cut(arm: Arm) -> void:
	if arm.first: arm.edge.cuts.x = arm.mouth
	else: arm.edge.cuts.y = arm.mouth


func outline(node: Joint) -> Array[PackedVector2Array]:
	if node.arms.is_empty(): return []
	if node.arms.size()==1: return [_cap(node)]
	if circle and node==hub: return _round(node)
	var rows := super(node)
	if node.arms.size()>2: return rows
	# The outer kerb of a bend.
	for i in 2:
		var a := node.arms[i]
		var b := node.arms[1-i]
		var row := rows[i]
		if row.size()>2 or absf(a.way.cross(b.way))<.2: continue
		var knee = Geometry2D.line_intersects_line(row[0],a.way,row[1],b.way)
		if knee==null: continue
		var bend := PackedVector2Array()
		for k in 9: bend.append(row[0].lerp(knee,k/8.).lerp(knee.lerp(row[1],k/8.),k/8.))
		rows[i] = bend
	return rows


# A street that ends in the middle of a deck.
static func _cap(node: Joint) -> PackedVector2Array:
	var arm := node.arms[0]
	var left := arm.way.orthogonal()*-arm.edge.half()
	var row := PackedVector2Array([node.p+arm.way*arm.mouth+left])
	for k in 13: row.append(node.p+left.rotated(PI*k/12.))
	row.append(node.p+arm.way*arm.mouth-left)
	return row


func _round(node: Joint) -> Array[PackedVector2Array]:
	var rows: Array[PackedVector2Array] = []
	for i in node.arms.size():
		var a := node.arms[i]
		var b := node.arms[(i+1)%node.arms.size()]
		var row := PackedVector2Array([node.p+a.way*a.mouth-a.way.orthogonal()*a.edge.half()])
		var first := _flare(node.p,a,-1.)
		row.append_array(first)
		var last := _flare(node.p,b,1.)
		last.reverse()
		var from := (first[-1]-node.p).angle()
		var sweep := fposmod((last[0]-node.p).angle()-from,TAU)
		var count := ceili(sweep/.2)
		for k in range(1,count): row.append(node.p+Vector2.from_angle(from+sweep*k/count)*CIRCLE)
		row.append_array(last)
		row.append(node.p+b.way*b.mouth+b.way.orthogonal()*b.edge.half())
		rows.append(row)
	return rows


# From the kerb of a street to that of the circle.
static func _flare(p: Vector2,arm: Arm,side: float) -> PackedVector2Array:
	var across := arm.way.orthogonal()*side
	var middle := p+arm.way*(arm.mouth-APRON)+across*(arm.edge.half()+FLARE)
	var from := -across
	var sweep := from.angle_to(p-middle)
	var row := PackedVector2Array()
	for k in 7: row.append(middle+from.rotated(sweep*k/6.)*FLARE)
	return row


# Centre line of a road between two mouths, with the way across at every point.
static func between(points: PackedVector2Array,from: float,to: float) -> Array:
	var row := PackedVector2Array()
	var s := 0.
	for i in range(1,points.size()):
		var length := points[i].distance_to(points[i-1])
		if s+length>from and s<to:
			if row.is_empty(): row.append(points[i-1].lerp(points[i],maxf(0.,from-s)/length))
			row.append(points[i-1].lerp(points[i],minf(length,to-s)/length))
		s += length
	return [row,sides(row)]


static func sides(row: PackedVector2Array) -> PackedVector2Array:
	var across := PackedVector2Array()
	for i in row.size():
		var a := (row[i]-row[i-1]).normalized() if i>0 else (row[1]-row[0]).normalized()
		var b := (row[i+1]-row[i]).normalized() if i<row.size()-1 else a
		across.append((a+b).orthogonal()/maxf(.3,1.+a.dot(b)))
	return across
