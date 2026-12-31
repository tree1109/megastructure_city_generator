extends RefCounted
## Surface of the road graph for one bay: strips between the
## junctions, and one shape per junction whatever number of roads meet there.
## Between and beside them run the paths that lead to the stations.
const Graph := preload("res://scripts/world/ring/road_graph.gd")
enum { FOUR, PLAIN, WHITE, YELLOW, VERGE, KERB, TWO, OPEN } # Open: four lanes, broken line at the edge.
const LIFT := .14
const PAINT := .02
const PIECE := 8.
const SHOULDER := 4.5
const TUCK := .3
const LAMP := 42.
# Bridges over the rivers and lakes of the trial land.
const THICK := 1.5
const RAIL := 1.05
const SPAN := 40. # Metres between two piers.
const Ways := preload("res://scripts/world/ring/station_ways.gd")
const TREAD := .11 # A path lies a little lower than a road and ends below its edge.
const SLOPE := .8 # Its sides run out into the ground.
var vertices := PackedVector3Array()
var uv := PackedVector2Array()
var kinds := PackedVector2Array()
var posts := [] # Place, direction towards the road, and whether it is a sign.
var _terrain
var _bay: Rect2
var _graph: Graph
var _spanned := false # Can a road here run above the ground?


func _init(graph: Graph,terrain,bay: Rect2) -> void:
	_graph = graph
	_terrain = terrain
	_bay = bay
	_spanned = not terrain.beds.is_empty()
	for edge in graph.edges: _strip(edge)
	for node in graph.nodes: if node.junction() and bay.has_point(node.p): _junction(node)
	for way in terrain.routes.paths: _path(way)


func _drape(p: Vector2,lift := LIFT) -> Vector3: return Vector3(p.x,_terrain.road_height(p.x,p.y)+lift,p.y)


func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,kind: int,half := 0.,ua := Vector2.ZERO,ub := Vector2.ZERO,uc := Vector2.ZERO,ud := Vector2.ZERO) -> void:
	vertices.append_array(PackedVector3Array([a,b,c,a,c,d]))
	uv.append_array(PackedVector2Array([ua,ub,uc,ua,uc,ud]))
	for i in 6: kinds.append(Vector2(half,kind))


func _strip(edge: Graph.Edge) -> void:
	var from := edge.cuts.x-(.5 if edge.cuts.x>0. else 0.)
	var to := edge.length-edge.cuts.y+(.5 if edge.cuts.y>0. else 0.)
	if not edge.box.grow(20.).intersects(_bay): return
	var count := maxi(1,roundi((to-from)/PIECE))
	var half := edge.half()
	var kind := FOUR if edge.kind==Graph.HIGHWAY else TWO
	var row := func(s: float) -> Array: # Place, side.
		var p := edge.at(s)
		return [p,(edge.at(minf(s+2.,edge.length))-edge.at(maxf(s-2.,0.))).normalized().orthogonal()*-1.]
	# Where a slip road runs in, it only fills what lies outside the main road,
	# tucked a little under its edge so that no gap shows.
	var place := func(r: Array,x: float) -> Vector2:
		var p: Vector2 = r[0]+r[1]*x
		if edge.merge: p += edge.out*maxf(0.,Graph.PROFILE[Graph.HIGHWAY].half-TUCK-(p-edge.merge.p).dot(edge.out))
		return p
	for i in count:
		var s0 := lerpf(from,to,float(i)/count)
		var s1 := lerpf(from,to,float(i+1)/count)
		var a: Array = row.call(s0)
		var b: Array = row.call(s1)
		if not _bay.has_point((a[0]+b[0])*.5): continue
		var high := func(p: Vector2,s: float) -> Vector3:
			var q := _drape(p)
			# A slip road comes down onto the surface over its last stretch.
			if not is_nan(edge.high): q.y = maxf(q.y,lerpf(edge.high+.07,q.y,smoothstep(0.,edge.length*.7,s)))
			if edge.merge and (p-edge.merge.p).dot(edge.out)<Graph.PROFILE[Graph.HIGHWAY].half-TUCK+.01: q.y = _drape(p,LIFT-.03).y
			return q
		for k in 4:
			var x0 := half*(k*.5-1.)
			var x1 := x0+half*.5
			var p: Array = [place.call(a,x0),place.call(b,x0),place.call(b,x1),place.call(a,x1)]
			var lines := kind
			if kind==FOUR and k in [0,3] and _open(edge,(a[0]+b[0])*.5,(a[0]+a[1]*(x0+x1)*.5)): lines = OPEN
			_quad(high.call(p[0],s0),high.call(p[1],s1),high.call(p[2],s1),high.call(p[3],s0),lines,half,
				Vector2((p[0]-a[0]).dot(a[1]),s0),Vector2((p[1]-b[0]).dot(b[1]),s1),Vector2((p[2]-b[0]).dot(b[1]),s1),Vector2((p[3]-a[0]).dot(a[1]),s0))
		for side: float in [-1.,1.]:
			if edge.kind==Graph.HIGHWAY and _open(edge,(a[0]+b[0])*.5,(a[0]+b[0])*.5+a[1]*side): continue
			var out := func(r: Array,s: float) -> Array:
				return [high.call(place.call(r,side*half),s),_drape(place.call(r,side*(half+SHOULDER)),.015)]
			var p: Array = out.call(a,s0)
			var q: Array = out.call(b,s1)
			_quad(p[0],q[0],q[1],p[1],_side(a[0]),half,Vector2(0,s0),Vector2(0,s1),Vector2(SHOULDER,s1),Vector2(SHOULDER,s0))
			if _spanned and is_nan(edge.high) and not edge.merge: _edge(q[1],p[1],b[1]*side,a[1]*side)
		if _spanned and is_nan(edge.high) and not edge.merge:
			var wide := half+SHOULDER
			_soffit([a[0]-a[1]*wide,b[0]-b[1]*wide,b[0]+b[1]*wide,a[0]+a[1]*wide])
			var pier := floori(s1/SPAN)
			if pier!=floori(s0/SPAN): _pier(edge.at(pier*SPAN),b[1],half)
	# Lamps and marker posts keep their rhythm between the junctions.
	if edge.kind!=Graph.HIGHWAY: return
	var room := to-from-12.
	var lamps := floori(room/LAMP)
	for i in lamps+1:
		var r: Array = row.call(from+6.+(room-lamps*LAMP)*.5+i*LAMP)
		for side: float in [-1.,1.]:
			var p: Vector2 = r[0]+r[1]*side*(half+2.)
			if _bay.has_point(p) and not _graph.blocks(p,.8) and Ways.Routes.distance_sq(p,_terrain.routes.paths)>25.: posts.append([p,-r[1]*side,i%4==0 and side>0.])


# Concrete slabs on the ground. Where two stretches meet, both go on to the far edge of the other.
func _path(way: Vector4) -> void:
	var a := Vector2(way.x,way.y)
	var b := Vector2(way.z,way.w)
	if not Rect2(a,Vector2.ZERO).expand(b).grow(8.).intersects(_bay): return
	var d := (b-a).normalized()
	var free := [true,true]
	for end in 2:
		var p := b if end else a
		for other: Vector4 in _terrain.routes.paths:
			if other!=way and Geometry2D.get_closest_point_to_segment(p,Vector2(other.x,other.y),Vector2(other.z,other.w)).distance_to(p)<.5: free[end] = false
	if not free[0]: a -= d*Ways.WIDE
	if not free[1]: b += d*Ways.WIDE
	var length := a.distance_to(b)
	var side := d.orthogonal()*-1.
	var stops := PackedFloat32Array([0.])
	if free[0]: stops.append(1.)
	var count := maxi(1,roundi(length*2./PIECE))
	for i in range(1,count): stops.append(length*i/count)
	if free[1]: stops.append(length-1.)
	stops.append(length)
	for i in range(1,stops.size()):
		var s0 := stops[i-1]
		var s1 := stops[i]
		if s1-s0<.01 or not _bay.has_point(a+d*(s0+s1)*.5): continue
		var row := func(s: float) -> Array:
			var high := 0. if free[0] and s<=0. or free[1] and s>=length else TREAD
			var p := a+d*s
			var points := []
			for x: float in [-Ways.WIDE-SLOPE,-Ways.WIDE,0.,Ways.WIDE,Ways.WIDE+SLOPE]: points.append(_drape(p+side*x,high if absf(x)<=Ways.WIDE else -.02))
			return points
		var p: Array = row.call(s0)
		var q: Array = row.call(s1)
		for k in 4: _quad(p[k],q[k],q[k+1],p[k+1],KERB)


# Is this edge of the main road crossed by a slip road running in?
func _open(edge: Graph.Edge,middle: Vector2,p: Vector2) -> bool:
	for node: Graph.Joint in [edge.a,edge.b]:
		if not node.merge: continue
		var slip := node.merge.edge
		if (p-middle).dot(slip.out)<0.: continue
		var s := (middle-node.p).dot(node.beside.way)
		if s<slip.taper.x and s>-slip.taper.y: return true
	return false


func _junction(node: Graph.Joint) -> void:
	var ring := PackedVector2Array()
	var kerbs := _graph.outline(node)
	for row in kerbs: ring.append_array(row)
	if Geometry2D.is_polygon_clockwise(ring): ring.reverse()
	var box := Rect2(node.p,Vector2.ZERO)
	for p in ring: box = box.expand(p)
	# The ground is not flat. Cut the shape into small cells to follow it.
	var low := (box.position/PIECE).floor()
	var high := (box.end/PIECE).ceil()
	for j in range(int(low.y),int(high.y)):
		for i in range(int(low.x),int(high.x)):
			var o := Vector2(i,j)*PIECE
			var cell := PackedVector2Array([o,o+Vector2(PIECE,0),o+Vector2(PIECE,PIECE),o+Vector2(0,PIECE)])
			for part in Geometry2D.intersect_polygons(ring,cell):
				if _spanned: _soffit(part)
				for index in Geometry2D.triangulate_polygon(part):
					vertices.append(_drape(part[index]))
					uv.append(part[index]-node.p)
					kinds.append(Vector2(0,PLAIN))
	var through := []
	for arm in node.arms: if arm.main: through.append(arm)
	for i in kerbs.size():
		var row := kerbs[i]
		var a := node.arms[i]
		var b := node.arms[(i+1)%kerbs.size()]
		for k in range(1,row.size()):
			var d := (row[k]-row[k-1]).normalized()
			if row[k].distance_to(row[k-1])<.05: continue
			var before := (row[k-1]-row[k-2]).normalized() if k>1 else d
			var after := (row[k+1]-row[k]).normalized() if k<row.size()-1 else d
			if before==Vector2.ZERO: before = d
			if after==Vector2.ZERO: after = d
			var n0 := (before+d).normalized().orthogonal()*-1.
			var n1 := (d+after).normalized().orthogonal()*-1.
			# The kerb goes from one arm to the next: open ground lies ahead of the turn.
			if n0.dot((a.way+b.way) if (a.way+b.way).length()>.3 else a.way.rotated(PI*.5))<0.: n0 = -n0
			if n1.dot(n0)<0.: n1 = -n1
			var steps := maxi(1,ceili(row[k].distance_to(row[k-1])/PIECE))
			for m in steps:
				var u := float(m)/steps
				var v := float(m+1)/steps
				var p := row[k-1].lerp(row[k],u)
				var q := row[k-1].lerp(row[k],v)
				var np := n0.lerp(n1,u).normalized()
				var nq := n0.lerp(n1,v).normalized()
				_quad(_drape(p),_drape(q),_drape(q+nq*SHOULDER,.015),_drape(p+np*SHOULDER,.015),_side(p),0.,Vector2.ZERO,Vector2(0,9),Vector2(SHOULDER,9),Vector2(SHOULDER,0))
				if _spanned: _edge(_drape(p+np*SHOULDER,.015),_drape(q+nq*SHOULDER,.015),np,nq)
				_line(p-np*1.3,q-nq*1.3,.17,WHITE)
	for arm in node.arms:
		var side := arm.way.orthogonal()*-1.
		var half := arm.edge.half()
		var tip := node.p+arm.way*arm.mouth
		if arm.main:
			# The through road keeps its line across a side road.
			if node.arms.size()==3 and arm.edge.kind==Graph.HIGHWAY:
				_line(node.p,tip,.17,YELLOW,.22)
				_line(node.p,tip,.17,YELLOW,-.22)
				for lane: float in [-5.45,5.45]:
					var s := 3.
					while s+3.<arm.mouth:
						_line(node.p+arm.way*s+side*lane,node.p+arm.way*(s+3.)+side*lane,.17,WHITE)
						s += 7.
				continue
		# A side road gives way: stop line on the incoming half, traffic keeps
		# to the right, and an island that splits both directions.
		var stop := tip-arm.way*1.2
		if not is_nan(arm.edge.high) or arm.edge.kind!=Graph.HIGHWAY:
			_line(stop-side*.2,stop-side*(half-.8),.45,WHITE)
			continue
		_line(stop-side*1.2,stop-side*(half-1.3),.55,WHITE)
		_island(tip+arm.way*1.5,arm,side)


# How far a road runs above the ground here.
func _gap(p: Vector2) -> float: return _terrain.road_height(p.x,p.y)-_terrain.height(p.x,p.y)


# Gravel beside the road, or concrete on a bridge.
func _side(p: Vector2) -> int: return KERB if _spanned and _gap(p)>1.2 else VERGE


# Outer edge of a road above the ground: side of the deck, and a parapet where one
# can fall off. `na` and `nb` point away from the road.
func _edge(a: Vector3,b: Vector3,na: Vector2,nb: Vector2) -> void:
	var ga := _gap(Vector2(a.x,a.z))
	var gb := _gap(Vector2(b.x,b.z))
	if maxf(ga,gb)<.2: return
	var down := func(g: float) -> Vector3: return Vector3.DOWN*minf(THICK,maxf(g,0.)+.6)
	_quad(a,b,b+down.call(gb),a+down.call(ga),KERB)
	if minf(ga,gb)<1.2: return
	var ia := a-Vector3(na.x,0,na.y)*.35
	var ib := b-Vector3(nb.x,0,nb.y)*.35
	var up := Vector3.UP*RAIL
	_quad(a,b,b+up,a+up,KERB)
	_quad(ia,ib,ib+up,ia+up,KERB)
	_quad(a+up,b+up,ib+up,ia+up,KERB)
	# Its ends.
	_quad(a,ia,ia+up,a+up,KERB)
	_quad(b,ib,ib+up,b+up,KERB)


# Underside of the deck.
func _soffit(ring: PackedVector2Array) -> void:
	for p in ring: if _gap(p)<THICK: return
	for index in Geometry2D.triangulate_polygon(ring):
		vertices.append(_drape(ring[index],-THICK))
		uv.append(Vector2.ZERO)
		kinds.append(Vector2(0,KERB))


func _pier(p: Vector2,side: Vector2,half: float) -> void:
	if not _bay.has_point(p) or _gap(p)<THICK+1.5: return
	var way := side.orthogonal()
	for shift: float in ([-half*.62,half*.62] if half>8. else [0.]):
		var foot := p+side*shift
		var ring := []
		for c: Vector2 in [Vector2(-1.1,-1.6),Vector2(1.1,-1.6),Vector2(1.1,1.6),Vector2(-1.1,1.6)]: ring.append(foot+way*c.x+side*c.y)
		for i in 4:
			var a: Vector2 = ring[i]
			var b: Vector2 = ring[(i+1)%4]
			var low := minf(_terrain.height(a.x,a.y),_terrain.height(b.x,b.y))-1.
			_quad(_drape(a,-THICK+.1),_drape(b,-THICK+.1),Vector3(b.x,low,b.y),Vector3(a.x,low,a.y),KERB)


func _line(a: Vector2,b: Vector2,width: float,kind: int,shift := 0.) -> void:
	var d := (b-a).normalized()
	var n := d.orthogonal()
	a += n*shift
	b += n*shift
	var count := maxi(1,ceili(a.distance_to(b)/6.))
	for i in count:
		var p := a.lerp(b,float(i)/count)
		var q := a.lerp(b,float(i+1)/count)
		_quad(_drape(p-n*width*.5,LIFT+PAINT),_drape(q-n*width*.5,LIFT+PAINT),_drape(q+n*width*.5,LIFT+PAINT),_drape(p+n*width*.5,LIFT+PAINT),kind)


func _island(at: Vector2,arm: Graph.Arm,side: Vector2) -> void:
	var ring := PackedVector2Array()
	for t: Array in [[0.,.95],[.5,1.35],[2.,1.45],[9.,.62],[12.,.2]]: ring.append(at+arm.way*t[0]+side*t[1])
	for t: Array in [[12.,-.2],[9.,-.62],[2.,-1.45],[.5,-1.35],[0.,-.95]]: ring.append(at+arm.way*t[0]+side*t[1])
	for index in Geometry2D.triangulate_polygon(ring):
		vertices.append(_drape(ring[index],LIFT+.2))
		uv.append(Vector2.ZERO)
		kinds.append(Vector2(0,KERB))
	for i in ring.size():
		var a := ring[i]
		var b := ring[(i+1)%ring.size()]
		_quad(_drape(a,LIFT),_drape(b,LIFT),_drape(b,LIFT+.2),_drape(a,LIFT+.2),KERB)


# Everything but paint, to walk on. A slip road runs above the ground here.
func shape() -> ConcavePolygonShape3D:
	var faces := PackedVector3Array()
	for i in range(0,vertices.size(),3):
		if int(kinds[i].y) in [WHITE,YELLOW]: continue
		for k in 3: faces.append(vertices[i+k]-Vector3(_bay.position.x,0,_bay.position.y))
	var solid := ConcavePolygonShape3D.new()
	solid.backface_collision = true
	solid.set_faces(faces)
	return solid


func mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var moved := vertices.duplicate()
	for i in moved.size(): moved[i] -= Vector3(_bay.position.x,0,_bay.position.y)
	arrays[Mesh.ARRAY_VERTEX] = moved
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = kinds
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return made
