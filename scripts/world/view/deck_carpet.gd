extends RefCounted
## Paving on a deck, drawn from its road graph as one flat mesh: strips between
## the junctions, one shape per junction, kerbs and road markings.
const Graph := preload("res://scripts/world/ring/deck_graph.gd")
const Lanes := preload("res://scripts/world/ring/lane_net.gd")
const Pit := preload("res://scripts/world/ring/bomb_pit.gd")
const ASPHALT := Color("414a51")
const LANE := Color("4e5858")
const EDGE := Color("938a70")
const KERB := Color("737876")
const CREAM := Color("b9a787")
const WHITE := Color("cdc5ad")
const TOP := .04
const MARK := .052
const LOW := .028 # Back lanes lie a little lower than a street.
const CURB := .32 # Width of a kerb,
const RISE := .14 # and its height.
const SMALL := 16 # Detail that a distant view leaves out, as in walkthrough_mesh.gd.
enum { STONE = 0, ROAD = 2, PAINT = 4 } # Finishes of deck_surface.gdshader.
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var exposure := PackedVector2Array()
var faces := PackedVector3Array()
var _gaps := [] # Mouths of lanes, where the kerb is lowered.
var _open := [] # Those where the edge line stops as well.
var _y: float
var _weather: Color


func _init(level: float,weather: Color) -> void:
	_y = level
	_weather = weather


func _up(p: Vector2,lift: float) -> Vector3: return Vector3(p.x,_y+lift,p.y)


func _triangle(a: Vector3,b: Vector3,c: Vector3,ink: Color,finish: int) -> void:
	var normal := (c-a).cross(b-a)
	if normal.length_squared()<1e-9: return
	normal = normal.normalized()
	for p: Vector3 in [a,b,c]:
		vertices.append(p)
		normals.append(normal)
		colors.append(Color(ink,_weather.a))
		# Negative tells the shader that these are not a slab's values.
		exposure.append(Vector2(-1.-finish-_weather.g*.9,_weather.b))


func _flat(a: Vector2,b: Vector2,c: Vector2,lift: float,ink: Color,finish: int) -> void:
	if (b-a).cross(c-a)<0.:
		var swap := b
		b = c
		c = swap
	_triangle(_up(a,lift),_up(b,lift),_up(c,lift),ink,finish)
	if finish==ROAD: faces.append_array(PackedVector3Array([_up(a,lift),_up(b,lift),_up(c,lift)]))


func quad(a: Vector2,b: Vector2,c: Vector2,d: Vector2,lift: float,ink: Color,finish: int) -> void:
	_flat(a,b,c,lift,ink,finish)
	_flat(a,c,d,lift,ink,finish)


func area(ring: PackedVector2Array,lift: float,ink: Color,finish: int) -> void:
	var cap := Geometry2D.triangulate_polygon(ring)
	for i in range(0,cap.size(),3): _flat(ring[cap[i]],ring[cap[i+1]],ring[cap[i+2]],lift,ink,finish)


func line(a: Vector2,b: Vector2,width: float,ink := WHITE) -> void:
	var n := (b-a).normalized().orthogonal()*width*.5
	quad(a-n,b-n,b+n,a+n,MARK,ink,PAINT+SMALL)


# A line, or dashes, beside a centre line.
func along(row: PackedVector2Array,across: PackedVector2Array,shift: float,width: float,ink: Color,dash := 0.,gap := 0.) -> void:
	var phase := gap*.5
	for i in range(1,row.size()):
		var a := row[i-1]+across[i-1]*shift
		var b := row[i]+across[i]*shift
		if dash<=0.:
			quad(a-across[i-1]*width*.5,b-across[i]*width*.5,b+across[i]*width*.5,a+across[i-1]*width*.5,MARK,ink,PAINT+SMALL)
			continue
		var length := a.distance_to(b)
		var s := -phase
		while s<length:
			var from := maxf(0.,s+gap)
			var to := minf(length,s+gap+dash)
			if to-from>.2: line(a.lerp(b,from/length),a.lerp(b,to/length),width,ink)
			s += dash+gap
		phase = fposmod(phase+length,dash+gap)


func pave(row: PackedVector2Array,across: PackedVector2Array,half: float,lift := TOP) -> void:
	for i in range(1,row.size()):
		quad(row[i-1]-across[i-1]*half,row[i]-across[i]*half,row[i]+across[i]*half,row[i-1]+across[i-1]*half,lift,ASPHALT,ROAD)


# Kerb stone along the edge of the asphalt. The normals point off the road.
func kerb(row: PackedVector2Array,off: PackedVector2Array) -> void:
	for i in range(1,row.size()):
		var a := row[i-1]
		var b := row[i]
		var length := a.distance_to(b)
		if length<.02: continue
		for part in _between(a+off[i-1]*.2,b+off[i]*.2,_gaps):
			if (part.y-part.x)*length<.1: continue
			var p := a.lerp(b,part.x)
			var q := a.lerp(b,part.y)
			var np := off[i-1].lerp(off[i],part.x)*CURB
			var nq := off[i-1].lerp(off[i],part.y)*CURB
			quad(p,q,q+nq,p+np,RISE,KERB,STONE+SMALL)
			_wall(p,q,-np)
			_wall(p+np,q+nq,np)
			if part.x>0.: _wall(p,p+np,p-q)
			if part.y<1.: _wall(q,q+nq,q-p)


# What the gates leave of a line, as shares of its length.
static func _between(a: Vector2,b: Vector2,gaps: Array) -> Array[Vector2]:
	var cuts: Array[Vector2] = [Vector2(0,1)]
	for gate in gaps:
		var hit := _inside(gate[1]*a,gate[1]*b,gate[0])
		if hit.x>=hit.y: continue
		var rest: Array[Vector2] = []
		for part in cuts:
			if hit.x>part.x: rest.append(Vector2(part.x,minf(part.y,hit.x)))
			if hit.y<part.y: rest.append(Vector2(maxf(part.x,hit.y),part.y))
		cuts = rest
	return cuts


# The line inside a kerb. `shift` is measured along `across`, as in along().
func _border(row: PackedVector2Array,across: PackedVector2Array,shift: float) -> void:
	if _open.is_empty():
		along(row,across,shift,.105,CREAM)
		return
	for i in range(1,row.size()):
		var a := row[i-1]+across[i-1]*shift
		var b := row[i]+across[i]*shift
		for part in _between(a,b,_open):
			if (part.y-part.x)*a.distance_to(b)<.1: continue
			var n := across[i-1].lerp(across[i],part.x)*.0525
			var m := across[i-1].lerp(across[i],part.y)*.0525
			quad(a.lerp(b,part.x)-n,a.lerp(b,part.y)-m,a.lerp(b,part.y)+m,a.lerp(b,part.x)+n,MARK,CREAM,PAINT+SMALL)


func _wall(a: Vector2,b: Vector2,out: Vector2) -> void:
	if (b-a).orthogonal().dot(out)>0.:
		var swap := a
		a = b
		b = swap
	_triangle(_up(a,0.),_up(b,RISE),_up(b,0.),KERB,STONE+SMALL)
	_triangle(_up(a,0.),_up(a,RISE),_up(b,RISE),KERB,STONE+SMALL)


# Lower the kerb inside these rectangles, and for a street of its own also stop
# the line beside it.
func gates(row: Array[Rect2],frame := Transform2D.IDENTITY,streets := false) -> void:
	for r in row:
		_gaps.append([r,frame.affine_inverse()])
		if streets: _open.append(_gaps[-1])


# Back lanes. The frame leads from their own plan to that of the deck.
func lanes(net: Lanes,frame := Transform2D.IDENTITY) -> void:
	for part in net.parts: area(frame*part,LOW,LANE,ROAD+SMALL)
	for rim in net.rims:
		var row: PackedVector2Array = frame*rim
		var off := Graph.sides(row)
		var out := frame.basis_xform((rim[0]-rim[1]).orthogonal())
		if off[0].dot(out)<0.: for i in off.size(): off[i] = -off[i]
		for i in range(1,row.size()): quad(row[i-1]-off[i-1]*.07,row[i]-off[i]*.07,row[i]-off[i]*.23,row[i-1]-off[i-1]*.23,LOW+.016,EDGE,PAINT+SMALL)


# Stretch of a line inside a rectangle, as shares of its length.
static func _inside(a: Vector2,b: Vector2,r: Rect2) -> Vector2:
	var hit := Vector2(0,1)
	for axis in 2:
		var d := b[axis]-a[axis]
		if absf(d)<1e-5:
			if a[axis]<r.position[axis] or a[axis]>r.end[axis]: return Vector2.ONE
			continue
		var u := (r.position[axis]-a[axis])/d
		var v := (r.end[axis]-a[axis])/d
		hit = Vector2(maxf(hit.x,minf(u,v)),minf(hit.y,maxf(u,v)))
	return hit


# One road between two junctions with everything painted on it.
func road(edge: Graph.Edge) -> void:
	var parts := Graph.between(edge.points,edge.cuts.x,edge.length-edge.cuts.y)
	if parts[0].size()<2: return
	strip(parts[0],parts[1],edge.kind)


func strip(row: PackedVector2Array,across: PackedVector2Array,kind: int,sides := [-1.,1.]) -> void:
	var half: float = Graph.PROFILE[kind].half
	pave(row,across,half)
	for side: float in [-1.,1.]: _border(row,across,side*(half-.28))
	for side: float in sides:
		var edge := PackedVector2Array()
		var off := PackedVector2Array()
		for i in row.size():
			edge.append(row[i]+across[i]*side*half)
			off.append(across[i]*side)
		kerb(edge,off)
	if kind!=Graph.AVENUE:
		along(row,across,0.,.16,WHITE,3.,3.)
		return
	for side: float in [-1.,1.]:
		along(row,across,side*1.5,.13,CREAM)
		along(row,across,side*half*.55,.16,WHITE,3.,3.)


# A junction with its corners. Zebra crossings lie in its mouths where
# pedestrians have their own, and roads that must give way get a stop line.
func junction(graph: Graph,node: Graph.Joint,crossings: bool,bare := []) -> void:
	if node.arms.is_empty() or node.arms.size()==2 and node.arms[0].mouth==0.: return # The road runs straight on.
	var rows := graph.outline(node)
	var ring := PackedVector2Array()
	for row in rows: for p in row: if ring.is_empty() or ring[-1].distance_to(p)>.01: ring.append(p)
	if ring[0].distance_to(ring[-1])<.01: ring.remove_at(ring.size()-1)
	area(ring,TOP,ASPHALT,ROAD)
	for i in rows.size():
		var row := PackedVector2Array()
		for p in rows[i]: if row.is_empty() or row[-1].distance_to(p)>.01: row.append(p)
		if row.size()<2: continue
		# The road lies to the left of a row that runs from one arm to the next.
		var off := Graph.sides(row)
		var a := node.arms[i].way.orthogonal()*-1.
		if off[0].dot(a)<0.: for k in off.size(): off[k] = -off[k]
		var inner := PackedVector2Array()
		for k in row.size(): inner.append(row[k]-off[k]*.28)
		_border(inner,off,0.)
		if not i in bare: kerb(row,off)
	if node.arms.size()<3: return
	for arm in node.arms:
		var side := arm.way.orthogonal()*-1.
		var half := arm.edge.half()
		var tip := node.p+arm.way*arm.mouth
		if not crossings and arm.main:
			if arm.edge.kind==Graph.AVENUE:
				for k: float in [-1.5,1.5]: line(node.p+side*k,tip+side*k,.13,CREAM)
			else:
				var s := 1.5
				while s+3.<arm.mouth:
					line(node.p+arm.way*s,node.p+arm.way*(s+3.),.16)
					s += 6.
			continue
		# Traffic keeps to the right.
		var stop := tip+arm.way*(.9 if crossings else -1.)
		line(stop-side*(1.7 if arm.edge.kind==Graph.AVENUE else .3),stop-side*(half-.7),.42)


# Two junctions on one road that are too close to be apart.
func merge(graphs: Array,nodes: Array) -> void:
	var link: Vector2 = nodes[1].p-nodes[0].p
	var shapes: Array[PackedVector2Array] = []
	var mouths := []
	for i in 2:
		var ring := PackedVector2Array()
		for row in graphs[i].outline(nodes[i]): ring.append_array(row)
		shapes.append(ring)
		for arm: Graph.Arm in nodes[i].arms:
			var tip: Vector2 = nodes[i].p+arm.way*arm.mouth
			var n := arm.way.orthogonal()*arm.edge.half()
			mouths.append([tip-n,tip+n])
			if arm.edge.kind==Graph.RIM: continue
			var stop: Vector2 = tip-arm.way
			line(stop+n.normalized()*.3,stop+n.normalized()*(arm.edge.half()-.7),.42)
	if link.length()>.5:
		var n := link.normalized().orthogonal()*Graph.PROFILE[Graph.RIM].half
		shapes.append(PackedVector2Array([nodes[0].p-n,nodes[1].p-n,nodes[1].p+n,nodes[0].p+n]))
	var whole: Array[PackedVector2Array] = [shapes[0]]
	for i in range(1,shapes.size()):
		var next := shapes[i]
		var apart: Array[PackedVector2Array] = []
		for shape in whole:
			var sum := Geometry2D.merge_polygons(shape,next).filter(func(p): return not Geometry2D.is_polygon_clockwise(p))
			if sum.size()==1: next = sum[0]
			else: apart.append(shape)
		apart.append(next)
		whole = apart
	for shape in whole:
		# Fill the notches between both, narrower than any corner of a road.
		for wide in Geometry2D.offset_polygon(shape,5.,Geometry2D.JOIN_ROUND):
			for ring in Geometry2D.offset_polygon(wide,-5.,Geometry2D.JOIN_ROUND):
				area(ring,TOP,ASPHALT,ROAD)
				_rim(ring,mouths)


# Kerb round a shape, but not across its mouths.
func _rim(ring: PackedVector2Array,mouths: Array) -> void:
	var count := ring.size()
	var open := PackedByteArray()
	var first := 0
	for i in count:
		var a := ring[i]
		var b := ring[(i+1)%count]
		open.append(int(mouths.any(func(m): return Geometry2D.get_closest_point_to_segment(a,m[0],m[1]).distance_to(a)<.1 and Geometry2D.get_closest_point_to_segment(b,m[0],m[1]).distance_to(b)<.1)))
		if open[i]: first = i+1
	var row := PackedVector2Array()
	for k in count:
		var i := (first+k)%count
		if row.is_empty() or row[-1].distance_to(ring[i])>.01: row.append(ring[i])
		if not open[i] and k<count-1: continue
		if not open[i]: row.append(ring[(i+1)%count])
		if row.size()>1:
			var off := Graph.sides(row)
			if Geometry2D.is_point_in_polygon((row[0]+row[1])*.5+off[0]*.1,ring): for n in off.size(): off[n] = -off[n]
			var inner := PackedVector2Array()
			for n in row.size(): inner.append(row[n]-off[n]*.28)
			along(inner,off,0.,.105,CREAM)
			kerb(row,off)
		row = PackedVector2Array()


# Everything a bay owns: streets, the exit of a spiral and the junctions.
# Roads that `gone` lists were lost. The perimeter road draws its own spurs.
func bay(graph: Graph,spurs: Array,gone: Array) -> void:
	for edge in graph.edges: if not edge in spurs: road(edge)
	junction(graph,graph.without(gone) if not gone.is_empty() else graph.hub,not graph.hub.arms.is_empty())
	if graph.tee: junction(graph,graph.tee,false)


# From far away only the carriageways remain legible.
static func far(target,graph: Graph,level: float,spurs: Array) -> void:
	for edge in graph.edges:
		var last := edge.cuts.x+1. if edge in spurs else edge.length
		var row: PackedVector2Array = Graph.between(edge.points,0.,last)[0]
		for i in range(1,row.size()):
			target._span(Vector3(row[i-1].x,level+.05,row[i-1].y),Vector3(row[i].x,level+.05,row[i].y),edge.half()*2.,.1,"414a51",false,target.Finish.ROAD)


# Takes these rectangles, and convex rings, out of everything that lies flat.
func cut(holes: Array[Rect2],rings: Array[PackedVector2Array] = []) -> void:
	if holes.is_empty() and rings.is_empty(): return
	var count := vertices.size()
	var kept := PackedInt32Array()
	for i in range(0,count,3):
		var row := PackedVector3Array([vertices[i],vertices[i+1],vertices[i+2]])
		if normals[i].y<=.9 and _over_ring(row,rings): continue
		var rest := _without(row,holes,rings) if normals[i].y>.9 else [row]
		if rest.size()==1 and rest[0]==row:
			for k in 3: kept.append(i+k)
			continue
		for shape: PackedVector3Array in rest:
			for k in range(1,shape.size()-1):
				for p: Vector3 in [shape[0],shape[k],shape[k+1]]:
					kept.append(vertices.size())
					vertices.append(p)
					normals.append(normals[i])
					colors.append(colors[i])
					exposure.append(exposure[i])
	var all := [vertices,normals,colors,exposure]
	vertices = PackedVector3Array()
	normals = PackedVector3Array()
	colors = PackedColorArray()
	exposure = PackedVector2Array()
	for i in kept:
		vertices.append(all[0][i])
		normals.append(all[1][i])
		colors.append(all[2][i])
		exposure.append(all[3][i])
	var solid := PackedVector3Array()
	for i in range(0,faces.size(),3):
		for shape: PackedVector3Array in _without(faces.slice(i,i+3),holes,rings):
			for k in range(1,shape.size()-1): solid.append_array(PackedVector3Array([shape[0],shape[k],shape[k+1]]))
	faces = solid


# Convex pieces of a triangle around the holes.
static func _without(shape: PackedVector3Array,holes: Array[Rect2],rings: Array[PackedVector2Array]) -> Array:
	var whole := [shape]
	for r in holes:
		var next := []
		for piece: PackedVector3Array in whole:
			var box := Rect2(piece[0].x,piece[0].z,0,0)
			for p in piece: box = box.expand(Vector2(p.x,p.z))
			if not box.intersects(r):
				next.append(piece)
				continue
			var rest := piece
			for side: Array in [[0,-1.,r.position.x],[0,1.,r.end.x],[2,-1.,r.position.y],[2,1.,r.end.y]]:
				var out := _half(rest,side[0],side[1],side[2])
				if out.size()>2: next.append(out)
				rest = _half(rest,side[0],-side[1],side[2])
				if rest.size()<3: break
		whole = next
	var plane := Plane(shape[0],shape[1],shape[2])
	if absf(plane.normal.y)<.05: return whole # A wall, which its own street cut to size.
	for ring in rings:
		var next := []
		for piece: PackedVector3Array in whole:
			var flat := PackedVector2Array()
			for p in piece: flat.append(Vector2(p.x,p.z))
			var rest := Pit.around(flat,ring)
			if rest.size()==1 and rest[0]==flat:
				next.append(piece)
				continue
			for part in rest:
				var lifted := PackedVector3Array()
				for p in part: lifted.append(Vector3(p.x,(plane.d-plane.normal.x*p.x-plane.normal.z*p.y)/plane.normal.y,p.y))
				next.append(lifted)
		whole = next
	return whole


# A kerb that would hang over a hole.
static func _over_ring(row: PackedVector3Array,rings: Array[PackedVector2Array]) -> bool:
	var middle := (row[0]+row[1]+row[2])/3.
	for ring in rings: if Geometry2D.is_point_in_polygon(Vector2(middle.x,middle.z),ring): return true
	return false


static func _half(shape: PackedVector3Array,axis: int,way: float,limit: float) -> PackedVector3Array:
	var kept := PackedVector3Array()
	for i in shape.size():
		var p := shape[i-1]
		var q := shape[i]
		var from := (p[axis]-limit)*way
		var to := (q[axis]-limit)*way
		if (from>0.)!=(to>0.): kept.append(p.lerp(q,from/(from-to)))
		if to>0.: kept.append(q)
	return kept


func install(target) -> void:
	if vertices.is_empty(): return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV2] = exposure
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var paving := MeshInstance3D.new()
	paving.name = "Paving"
	paving.mesh = mesh
	paving.material_override = target.surfaces_material
	paving.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	target.add_child(paving)
	if target.detail!=target.Detail.NEAR or faces.is_empty(): return
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var solid := CollisionShape3D.new()
	solid.shape = shape
	target.solids.add_child(solid)
