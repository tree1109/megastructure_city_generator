extends RefCounted
## Perimeter road with a parapet towards the drop, and its spurs.
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Roads := Terrace.City.EdgeRoads
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Quarter := preload("res://scripts/world/ring/edge_quarter.gd")
const Graph := Paving.Graph
const UP := Vector3.UP


# A stretch is lost with the slab under either kerb.
static func holds(form: Terrace, s: Roads.Segment) -> bool:
	var side := UP.cross(s.b-s.a).normalized()*(s.half-.4)
	for t: float in [.05,.5,.95]:
		var p := s.a.lerp(s.b,t)
		for q: Vector3 in [p-side,p+side]: if not _stands(form,q,s.key): return false
	return true


static func _stands(form: Terrace,q: Vector3,key: Vector3i) -> bool:
	if Geometry2D.is_point_in_polygon(Vector2(q.x,q.z),form.plan): return true
	for hole in form.openings: if hole.road and hole.contains(q,.5): return true
	# The piece may end in the next bay, as long as that slab still stands.
	var bay := Vector3i(floori(q.x/256.),key.y,floori(q.z/256.))
	return bay!=key and not form.lost.has(bay)


static func draw(target, city: Terrace.City, key: Vector3i, form: Terrace) -> void:
	var roads := city.edge_roads
	var near: bool = target.detail==target.Detail.NEAR
	var far: bool = target.detail==target.Detail.FAR
	var index := 0
	var carpet := Paving.new(key.y,target.weather)
	if not far and city.plan.volume.is_partial(key) and roads.pieces.has(key):
		var quarter := Quarter.new(city,key,form)
		if not quarter.lanes.is_empty(): carpet.gates(Paving.Lanes.quarter(quarter).gates,quarter.frame())
	var row := PackedVector2Array()
	var across := PackedVector2Array()
	var kind := -1
	var sides := []
	for s: Roads.Segment in roads.pieces.get(key,[]):
		index += 1
		if not holds(form,s): continue
		var dir := (s.b-s.a).normalized()
		var side := UP.cross(dir)
		var spur := s.out==Vector3.ZERO
		if far:
			var lap := dir*.9
			target._span(s.a-lap+UP*(.03 if spur else .035),s.b+lap+UP*(.03 if spur else .035),s.half*2.,.05,"414a51",false,target.Finish.ROAD)
			continue
		for strip in s.strips:
			if strip.closed!=Vector2.ZERO:
				var last := strip.closed.dot(strip.b-strip.a)>0.
				var p := strip.b if last else strip.a
				var n := (strip.nb if last else strip.na)*s.half
				carpet.kerb(PackedVector2Array([p-n,p+n]),PackedVector2Array([strip.closed,strip.closed]))
			var a := strip.a
			if spur and s.from<60.:
				# The first metres belong to the crossing it starts from.
				var d := Vector3i(dir.round())
				var ways: Graph = Graph.bay(city,key,form.lost)
				if ways.reach.has(d): a = strip.a.lerp(strip.b,clampf((ways.reach[d].cuts.x-(strip.a-ways.hub.p).dot(Vector2(d.x,d.z)))/strip.a.distance_to(strip.b),0.,1.))
				if a.distance_to(strip.b)<.05: continue
			if row.is_empty() or row[-1].distance_to(a)>.02 or kind!=(Graph.STREET if spur else Graph.RIM):
				if not row.is_empty(): carpet.strip(row,across,kind,sides)
				row = PackedVector2Array([a])
				across = PackedVector2Array([strip.na])
				kind = Graph.STREET if spur else Graph.RIM
				sides = _kerbed(city,key,strip) if spur else [-signf(strip.na.dot(Vector2(s.out.x,s.out.z)))]
			row.append(strip.b)
			across.append(strip.nb)
		if spur: continue
		var middle := (s.a+s.b)*.5
		var outer := side if side.dot(s.out)>0. else -side
		var bridge := false
		for hole in form.openings:
			if hole.road and hole.contains(middle): bridge = true
		if bridge or roads._viaducts.landing(key,Vector2(middle.x,middle.z)+Vector2(outer.x,outer.z)*7.,8.): continue
		# Concrete barrier with a rail on top, gapped where slabs were lost.
		var wall := outer*(s.half+.55)
		for part in s.walls:
			var a := s.a.lerp(s.b,part.x)+wall
			var b := s.a.lerp(s.b,part.y)+wall
			target._span(a+UP*.58,b+UP*.58,.42,1.18,"858a86",true,target.Finish.STONE)
			if near or index%2==0: target._span(a+UP*1.16,b+UP*1.16,.1,.1,"604d40",false)
		if index%2 or s.walls.is_empty() or s.walls[0].x>0.: continue
		var post := s.a+wall+outer*.5
		target._box(post+UP*4.,Vector3(.18,8.,.18),"2c404a",true)
		target._span(post+UP*7.9,post+UP*7.9-outer*3.4,.25,.2,"35464b")
	if far: return
	if not row.is_empty(): carpet.strip(row,across,kind,sides)
	for meeting: Roads.Meeting in roads.meetings.get(key,[]): _meeting(carpet,meeting,form)
	carpet.install(target)


# Lanes of an old quarter open onto a spur anywhere, so it has no kerb there.
static func _kerbed(city: Terrace.City, key: Vector3i, strip) -> Array:
	return [-1.,1.].filter(func(side: float) -> bool:
		var p: Vector2 = strip.b+strip.nb*side*20.-Vector2(key.x+.5,key.z+.5)*256.
		return city.grown.field_at(key,Vector2i(1 if p.x>0. else -1,1 if p.y>0. else -1))==null)


static func _meeting(carpet: Paving,meeting: Roads.Meeting,form: Terrace) -> void:
	var node := _standing(meeting,form)
	if meeting.twin:
		var other := _standing(meeting.twin,form)
		if node and other: carpet.merge([meeting.graph,meeting.twin.graph],[node,other])
		elif other: carpet.junction(meeting.twin.graph,other,false)
		if other: return
	if not node: return
	# A parapet stands along the straight side of a junction with a street.
	var bare := []
	if not meeting.bridge and not meeting.fork:
		for i in node.arms.size():
			var a := node.arms[i]
			var b := node.arms[(i+1)%node.arms.size()]
			if a!=b and not meeting.side in [a.edge,b.edge] and a.way.orthogonal().dot(meeting.side.points[1]-meeting.side.points[0])>0.: bare.append(i)
	carpet.junction(meeting.graph,node,false,bare)


# Arms without a slab are left out and the rest is closed.
static func _standing(meeting: Roads.Meeting,form: Terrace) -> Graph.Joint:
	var graph := meeting.graph
	if not _stands(form,Vector3(graph.hub.p.x,meeting.key.y,graph.hub.p.y),meeting.key): return null
	var gone := []
	for arm in graph.hub.arms:
		var edge := arm.edge
		var tip := graph.hub.p+arm.way*edge.cuts.x*.95
		var half := arm.way.orthogonal()*(edge.half()-.4)
		var lost: bool = form.lost.has(meeting.bays[graph.edges.find(edge)])
		if edge!=meeting.side or not meeting.bridge:
			for q: Vector2 in [tip-half,tip+half]: lost = lost or not _stands(form,Vector3(q.x,meeting.key.y,q.y),meeting.key)
		if lost: gone.append(edge)
	if gone.size()==graph.edges.size(): return null
	return graph.without(gone) if not gone.is_empty() else graph.hub
