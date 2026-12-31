extends RefCounted
## One structural bay. A bridge joins two corridor ends. A tower replaces
## the abstract vertical segment of an existing road riser with switchbacks.
const Vertical := preload("res://scripts/world/ring/vertical_routes.gd")
const Space := Vertical.Space
const Net := Space.Net
const Volume := Space.Volume
const WIDTH := 2.4
const HEIGHT := 2.6
const MAX_GRADE := .12
const MAX_SPAN := 108.
var deck: Space
var bridges: Array[Bridge] = []
var towers: Array[Tower] = []
var interiors := {}


class Portal:
	var plot: int
	var floor_id: int
	var door: Vector3
	var normal: Vector3


class Bridge:
	var a: Portal
	var b: Portal
	var span: float
	var grade: float


class Tower:
	var lo: Vector3i
	var hi: Vector3i
	var center: Vector3
	var path := PackedVector3Array()
	var flights: Array[Vertical.Flight] = []
	var pads: Array[AABB] = []
	var damaged := false

	func other(key: Vector3i) -> Vector3i:
		return hi if key==lo else lo


func _init(data: Space) -> void:
	deck = data
	if not data.record or not data.history.city.plan.parcels.has(data.key): return
	var center := data.history.built_roads.position(data.key)
	for i in data.plots.size():
		var a := data.plots[i].site.bounds.get_center()-center
		for j in range(i+1,data.plots.size()):
			var b := data.plots[j].site.bounds.get_center()-center
			var normal := Vector3(signf(b.x)-signf(a.x),0,signf(b.z)-signf(a.z))*.5
			if normal.length_squared()==1.: _bridge(i,j,normal)
	# The built network is immutable. Rebuild the same riser even if the
	# present-day network no longer contains it after collapse.
	var plan := data.history.city.plan
	if not plan.parcels[data.key].core: return
	for edge in data.history.built_roads.edges:
		if edge.a.y==edge.b.y or data.key not in [edge.a,edge.b]: continue
		_tower(edge)


func _portal(i: int, n: int, normal: Vector3) -> Portal:
	var p := deck.plots[i]
	var f := p.floors[n]
	var d := Vector2(normal.x,normal.z)
	var facing := d.dot(p.direction)
	if facing<0. or f.y-deck.key.y<6. or f.clearance<HEIGHT: return null
	var r := f.routes[0 if facing>0. else 1]
	var point := r.get_center()+r.size*d*.5
	if absf(r.size.dot(d.orthogonal()))<WIDTH: return null
	var port := Portal.new()
	port.plot = i
	port.floor_id = n
	port.door = Vector3(point.x,f.y,point.y)
	port.normal = normal
	return port


func _bridge(i: int, j: int, normal: Vector3) -> void:
	# Prefer low shared storeys. Restrict the diagonal so each threshold
	# still opens into the full width of its corridor.
	for n in range(1,deck.plots[i].floors.size()):
		var a := _portal(i,n,normal)
		if not a: continue
		for m in range(1,deck.plots[j].floors.size()):
			var b := _portal(j,m,-normal)
			if not b: continue
			var delta := b.door-a.door
			if delta.y>MAX_SPAN*MAX_GRADE: break
			var span := Vector2(delta.x,delta.z).length()
			if span<6. or span>MAX_SPAN or delta.dot(normal)<span*.87: continue
			if absf(delta.y)>span*MAX_GRADE: continue
			if not _clear(a,b): continue
			var bridge := Bridge.new()
			bridge.a = a
			bridge.b = b
			bridge.span = span
			bridge.grade = absf(delta.y)/span
			bridges.append(bridge)
			return


func _clear(a: Portal, b: Portal) -> bool:
	for link: AABB in deck.history.city.galleries.get(deck.key,[]):
		var clearance := link.grow(WIDTH*.5)
		clearance.position.y = link.position.y-HEIGHT
		clearance.size.y = link.size.y+HEIGHT+.45
		if clearance.intersects_segment(a.door,b.door)!=null: return false
	for i in deck.plots.size():
		for part in deck.plots[i].site.parts:
			# The first and last walls become doorways. Check setbacks and
			# lower roofs immediately outside the thresholds too.
			var bounds := part.grow(WIDTH*.5)
			bounds.position.y = part.position.y-HEIGHT
			bounds.size.y = part.size.y+HEIGHT+.45
			var start := a.door
			var end := b.door
			if i==a.plot: start += a.normal*(WIDTH*.5+.05)
			if i==b.plot: end += b.normal*(WIDTH*.5+.05)
			if bounds.intersects_segment(start,end)!=null: return false
	for other in bridges:
		var near := Geometry3D.get_closest_points_between_segments(a.door,b.door,other.a.door,other.b.door)
		if near[0].distance_to(near[1])<4.: return false
	var box := AABB(a.door,Vector3.ZERO).expand(b.door).grow(WIDTH*.5)
	return not deck.history.city.viaducts.fills(Rect2(box.position.x,box.position.z,box.size.x,box.size.z),box.position.y,box.end.y+HEIGHT)


func _tower(edge: Net.Link) -> void:
	var cell := deck.history.city.plan.volume.cell_at(edge.a.x,edge.a.z)
	if cell.floors.find(edge.b.y)!=cell.floors.find(edge.a.y)+1: return
	var t := Tower.new()
	t.lo = edge.a
	t.hi = edge.b
	t.center = edge.points[1]
	# A little deeper than the riser, or a corner shows through a round shaft.
	var post := (t.center/256.).round()*256.
	if not deck.history.city.plan.volume.cores.has(Vector2i(roundi(post.x/256.),roundi(post.z/256.))):
		t.center += Vector3(signf(post.x-t.center.x),0,signf(post.z-t.center.z))*1.5
	t.damaged = deck.history.fallen.has(t.lo) or deck.history.fallen.has(t.hi)
	var forward := Vector3(0,0,signf(edge.points[0].z-t.center.z))
	var near := t.center+forward*4.
	var far := t.center-forward*4.
	var rise := t.hi.y-t.lo.y
	var count := 2*ceili(rise/(2.*floorf(8./Vertical.TREAD)*Vertical.RISER))
	var step_count := ceili(float(rise)/(count*Vertical.RISER))
	var turn := forward*1.5
	# The 64 m structural core has 16 m from the riser to the closest
	# bay edge. All flights and landings stay inside that reserved shaft.
	var apron := near+turn
	for p: Vector3i in [t.lo,t.hi]:
		var end := apron+Vector3.UP*(p.y-t.lo.y)
		var hub := deck.history.networks[Net.ROAD].position(p)
		for site in deck.history.city.sites:
			if site.key==p and site.bounds.grow(WIDTH*.5).intersects_segment(hub,end)!=null: return
	var shaft := Rect2(t.center.x-3.,t.center.z-7.,6.,14.)
	if deck.history.city.viaducts.fills(shaft,t.lo.y,t.hi.y+HEIGHT): return
	t.path.append(edge.points[0])
	t.path.append(apron)
	for i in count:
		var side := Vector3.RIGHT*(1.4 if i%2 else -1.4)
		var a := (far if i%2 else near)+side+Vector3.UP*(float(i)*rise/count)
		var b := (near if i%2 else far)+side+Vector3.UP*(float(i+1)*rise/count)
		var pad := (a-side)+(turn if i%2==0 else -turn)
		t.pads.append(AABB(pad-Vector3(2.8,.28,1.5),Vector3(5.6,.28,3)))
		t.path.append(pad+side)
		t.flights.append(Vertical.Flight.new(a,b,step_count))
		t.path.append(a)
		t.path.append(b)
		t.path.append(b+(turn if i%2 else -turn))
	var upper := apron+Vector3.UP*rise
	t.pads.append(AABB(upper-Vector3(2.8,.28,1.5),Vector3(5.6,.28,3)))
	t.path.append(upper)
	t.path.append(edge.points[-1])
	towers.append(t)


func bridge_route(bridge: Bridge, profile: int, after: bool, reverse := false) -> Dictionary:
	var points := PackedVector3Array()
	for portal: Portal in [bridge.a,bridge.b]:
		if not interiors.has(portal.plot): interiors[portal.plot] = Vertical.new(deck.plots[portal.plot])
		var net: Vertical = interiors[portal.plot]
		var result := net.route(0,portal.floor_id,profile,after)
		if result.reason!="": return {"reason":result.reason}
		var leg: PackedVector3Array = result.path
		leg.append(portal.door)
		if portal==bridge.b: leg.reverse()
		points.append_array(leg)
	if reverse: points.reverse()
	return {"reason":"","path":points}


# Route between the street junctions, optionally continuing into a building
# on either deck. The direction follows the deck being inspected.
func tower_route(t: Tower, after: bool, start: Space.Plot = null, finish: Space.Plot = null) -> Dictionary:
	if after and t.damaged: return {"reason":"交通塔端點坍塌"}
	var path := t.path.duplicate()
	if deck.key==t.hi: path.reverse()
	if start:
		if start.site.key!=deck.key: return {"reason":"起點樓板不符"}
		if after and (start.road_cut or start.collapsed): return {"reason":"起點接道中斷"}
		path.insert(0,start.site.tap)
		path.insert(0,start.site.entry)
	if finish:
		if finish.site.key!=t.other(deck.key): return {"reason":"終點樓板不符"}
		if after and (finish.road_cut or finish.collapsed): return {"reason":"終點接道中斷"}
		path.append(finish.site.tap)
		path.append(finish.site.entry)
	return {"reason":"","path":path}
