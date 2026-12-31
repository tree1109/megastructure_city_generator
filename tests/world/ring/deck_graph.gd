extends SceneTree
## Roads on the decks: every junction closes, meets its streets without a gap
## and is the same from another window.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Graph := Paving.Graph
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	if failures<8: push_error(label)
	failures += 1


func _initialize() -> void:
	var seen := {}
	for place: Array in [[114514,1542272,149120],[61223,2366656,-134656]]:
		var history: Arrival.History = Arrival.new(place[0],place[1],place[2]).history
		decks(history,seen)
		meetings(history,seen)
	for kind in ["circle","crossing","fork","corner","end","spiral","street","bridge"]: check(seen.has(kind),"No example of "+kind)
	print("Deck junctions ",seen)
	windows()
	released()
	print("Deck graph failures: ",failures)
	quit(int(failures>0))


func count(seen: Dictionary,kind: String) -> void: seen[kind] = seen.get(kind,0)+1


# Asphalt at a place, as the number of triangles over it.
func layers(carpet: Paving,p: Vector2) -> int:
	var n := 0
	for i in range(0,carpet.faces.size(),3):
		var a := carpet.faces[i]
		var b := carpet.faces[i+1]
		var c := carpet.faces[i+2]
		if Geometry2D.point_is_inside_triangle(p,Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(c.x,c.z)): n += 1
	return n


func closed(graph: Graph,node: Graph.Joint,label: String) -> void:
	var ring := PackedVector2Array()
	for row in graph.outline(node): for p in row: if ring.is_empty() or ring[-1].distance_to(p)>.01: ring.append(p)
	check(not Geometry2D.triangulate_polygon(ring).is_empty(),label+" is one closed shape")


func decks(history: Arrival.History,seen: Dictionary) -> void:
	var city := history.city
	var n := 0
	for key: Vector3i in city.street_arms:
		var graph: Graph = Graph.bay(city,key,history.fallen)
		var c := graph.hub.p
		check(c.distance_to(Vector2(key.x,key.z)*256.+Vector2.ONE*128.)<.1,"Hub lies in the middle of its bay")
		if graph.hub.arms.is_empty(): continue
		count(seen,"circle" if graph.circle else ["end","corner","fork","crossing"][graph.hub.arms.size()-1])
		if graph.hub.arms.size()!=2 or graph.hub.arms[0].mouth>0.: closed(graph,graph.hub,"Hub")
		if graph.tee:
			count(seen,"spiral")
			closed(graph,graph.tee,"Exit")
			var ramp = city.ramp_at(key)
			check(ramp.exits.has(key),"A street takes the spiral")
			for site in city.sites_at.get(key,[]):
				var box := Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z).grow(Graph.PROFILE[Graph.SPIRAL].half)
				for p in ramp.paving(key): check(not box.has_point(p),"Building on the way out of a spiral")
		for edge in graph.edges: check(edge.cuts.x+edge.cuts.y<edge.length,"Junctions leave a piece of road between them")
		n += 1
		if n%9 and not graph.tee: continue
		var carpet := Paving.new(key.y,Color.TRANSPARENT)
		carpet.bay(graph,[],[])
		for edge in graph.edges:
			var s := .37
			while s<edge.length:
				var p := edge.at(s)
				var d := (edge.at(minf(s+.5,edge.length))-edge.at(maxf(0.,s-.5))).normalized().orthogonal()
				# Corners are rounded, so inside a junction only its middle counts.
				var inside := s<edge.cuts.x or s>edge.length-edge.cuts.y
				for x: float in [.013] if inside else [-.93,-.31,.33,.95]:
					var over := layers(carpet,p+d*edge.half()*x)
					check(over>0,"Hole in the paving at %s of %s"%[p-c,key])
					check(over<3,"Paving lies twice at %s of %s"%[p-c,key])
				s += 2.9


func meetings(history: Arrival.History,seen: Dictionary) -> void:
	var roads := history.city.edge_roads
	for key in roads.meetings:
		for meeting in roads.meetings[key]:
			for one in [meeting,meeting.twin]:
				if not one: continue
				count(seen,"bridge" if one.bridge else "street")
				closed(one.graph,one.graph.hub,"Junction of the perimeter road")
	for run in roads.runs:
		var last: Vector2
		var going := false
		for s in run.segments:
			for strip in s.strips:
				# A strip goes on where the one before ended, or starts at a mouth.
				var mouth: bool = run.joined.any(func(m): return m.finish and m.finish.a.distance_to(strip.a)<.01)
				if going: check(strip.a.distance_to(last)<.01 or mouth,"Gap in the perimeter road")
				check((strip.b-strip.a).dot(Vector2(s.b.x-s.a.x,s.b.z-s.a.z))>-.5,"Perimeter road turns back")
				last = strip.b
				going = true
		for meeting in run.joined:
			for other in run.joined: if other!=meeting: check(meeting.cut.x>=other.cut.y or meeting.cut.y<=other.cut.x,"Two junctions overlap")
	for spur in roads.spurs:
		check(spur.stop<spur.length-5.,"Street ends in a junction")
		if spur.fork: count(seen,"spur fork")
		var strips := []
		for s in spur.segments: strips.append_array(s.strips)
		var jumps := 0
		for i in range(1,strips.size()): jumps += int(strips[i].a.distance_to(strips[i-1].b)>.02)
		check(jumps==int(spur.fork!=null and not spur.ends),"Street in one piece but for its junction")
		var meeting = spur.fork if spur.ends else spur.meeting
		if meeting:
			var arm = meeting.graph.hub.arms.filter(func(a): return a.edge==meeting.side)[0]
			check(strips[-1].b.distance_to(meeting.graph.hub.p+arm.way*arm.mouth)<.05,"Street misses its junction at %s"%strips[-1].b)
			check((strips[-1].b-strips[-1].a).normalized().dot(arm.way)<-.99,"Street arrives askew at %s"%strips[-1].b)
		for other in roads.spurs:
			if other==spur or other.key.y!=spur.key.y or other.key==spur.key: continue
			for s in strips:
				for t in other.segments: for u in t.strips: check(Geometry2D.segment_intersects_segment(s.a,s.b,u.a,u.b)==null,"Two streets cross without a junction at %s"%s.a)


# The same junctions from a window two bays away.
func windows() -> void:
	var a: Arrival.History = Arrival.new(114514,1542272,149120).history
	var b: Arrival.History = Arrival.new(114514,1542272+512,149120-256).history
	var va := a.city.plan.volume
	var vb := b.city.plan.volume
	var shift := Vector3i((va.x-vb.x)>>8,0,(va.z-vb.z)>>8)
	var move := Vector2(shift.x,shift.z)*256.
	var same := 0
	for key: Vector3i in a.city.street_arms:
		if key.x<4 or key.z<4 or key.x>11 or key.z>11: continue
		var other := key+shift
		if not b.city.street_arms.has(other):
			check(false,"Street missing from another window")
			continue
		var p: Graph = Graph.bay(a.city,key,{})
		var q: Graph = Graph.bay(b.city,other,{})
		check(p.edges.size()==q.edges.size() and p.circle==q.circle and (p.tee==null)==(q.tee==null),"Junction %s differs between windows"%key)
		if p.edges.size()!=q.edges.size(): continue
		for d in p.reach:
			check(q.reach.has(d) and p.reach[d].cuts.is_equal_approx(q.reach[d].cuts) and p.reach[d].kind==q.reach[d].kind,"Mouths of %s differ between windows"%key)
		same += 1
		if p.tee: check(p.tee.p.distance_to(q.tee.p-move)<.1,"Spiral comes out elsewhere")
	check(same>40,"Compared junctions")
	var known := []
	for key in b.city.edge_roads.meetings: for m in b.city.edge_roads.meetings[key]: known.append(Vector3(m.graph.hub.p.x-move.x,m.key.y,m.graph.hub.p.y-move.y))
	var met := 0
	for key: Vector3i in a.city.edge_roads.meetings:
		var there := key+shift
		if mini(key.x,mini(key.z,mini(there.x,there.z)))<2 or maxi(key.x,maxi(key.z,maxi(there.x,there.z)))>13: continue
		for m in a.city.edge_roads.meetings[key]:
			var at := Vector3(m.graph.hub.p.x,m.key.y,m.graph.hub.p.y)
			check(known.any(func(k): return k.distance_to(at)<.1),"Perimeter junction moves with the window")
			met += 1
	print("Compared ",same," hubs and ",met," perimeter junctions")


# Joints and edges refer to each other, but leave with their graph.
func released() -> void:
	var graph: Graph = Graph.rim(Vector2.ZERO,[[Vector2.LEFT,Graph.RIM],[Vector2.RIGHT,Graph.RIM],[Vector2.UP,Graph.STREET]])
	var parts := [weakref(graph.hub),weakref(graph.edges[0]),weakref(graph.hub.arms[0])]
	check(parts.all(func(part): return part.get_ref()!=null),"Graph holds its parts")
	graph = null
	check(parts.all(func(part): return part.get_ref()==null),"Graph releases its parts")
