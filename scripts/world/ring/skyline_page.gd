extends RefCounted
## One draw surface per 4096 m plan. All arrays are built on a worker.
## Mesh UV encodes ownership so nearer bays can replace the same footprint.
const Grid := preload("res://scripts/world/ring/stream_grid.gd")
const Volume := Grid.Volume
const Ring := Grid.Ring
const Column := preload("res://scripts/world/ring/column_form.gd")
const Remains := preload("res://scripts/world/ring/collapse_remains.gd")
const Gate := preload("res://scripts/world/ring/freight_gate.gd")
var vertices := PackedVector3Array()
var indices := PackedInt32Array()
var owners := PackedVector2Array()
var colors := PackedColorArray()
var surfaces := PackedVector2Array()
var exact := false
var roofs := PackedFloat32Array()
var light_bounds := PackedVector2Array() # Lowest sunlit surface, highest surviving slab.
var site_count := 0
var wing_count := 0
var gallery_count := 0
const City := Grid.Arrival.Space.City
const History := Grid.Arrival.History
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Section := preload("res://scripts/world/ring/deck_section.gd")
const Soffit := preload("res://scripts/world/ring/deck_soffit.gd")
const TornFrame := preload("res://scripts/world/ring/torn_frame.gd")
const Industry := preload("res://scripts/world/ring/industrial_yard.gd")
const Works := preload("res://scripts/world/ring/works_exterior.gd")
const SpecialWorks := preload("res://scripts/world/ring/special_works.gd")
const SewageWorks := preload("res://scripts/world/ring/sewage_works.gd")
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const Flora := preload("res://scripts/world/ring/flora.gd")
const Trees := preload("res://scripts/world/view/flora_mesh.gd")
const Viaduct := preload("res://scripts/world/view/viaduct_view.gd")
const Metro := preload("res://scripts/world/view/metro_view.gd")
const Trim := preload("res://scripts/world/view/house_trim.gd")
const TowerTrim := preload("res://scripts/world/view/tower_trim.gd")
const Trunk := preload("res://scripts/world/view/trunk_view.gd")
const Quarter := preload("res://scripts/world/view/edge_quarter_view.gd")
const Facade := preload("res://scripts/world/ring/facade.gd")
const Shore := preload("res://scripts/world/ring/shore_relief.gd")
const Boulevard := preload("res://scripts/world/ring/boulevard_plan.gd")
const UNIT := AABB(-Vector3.ONE*.5,Vector3.ONE)
var cantilevers := 0
var damaged_edges := 0
var tree_count := 0
var canopy_count := 0
var forest := Forest.new()
var _stands := {} # By kind and turn.
var vine_count := 0
var routes: Volume.Routes
var feet := [] # Slip roads on the ground.
var plumes := PackedVector4Array() # Working vents, position and radius.
var marks: Array[Transform3D] = [] # Painted digits of the works,
var strokes := PackedColorArray() # their digit, wear and salt.
var glows := PackedVector4Array() # Night lights, position and kind.
var boulevards: Dictionary[int,Boulevard.Lights] = {} # Lamps on the trunk line.
# The terrain comes first in the index list.
var ground_end := 0
# Pairs of index ranges that never reach a roof: walls, shafts and struts.
var shafts := PackedInt32Array()
var _water: Grid.Arrival.Terrain.Ponds.Pond # Of a hydrogen crater.
var shore: Shore # Bays at the waterline of a page without exact terrain.


# A tapered crown with a broad shoulder costs only eight triangles.
func _foliage(t: Transform3D, owner: Vector2, hanging: bool, ink := Color("#6b823e")) -> void:
	var start := vertices.size()
	var tint := Color("#596833") if hanging else ink
	for p: Vector3 in [Vector3(0,.5,0),Vector3(.54,0,0),Vector3(0,0,.56),Vector3(-.54,0,0),Vector3(0,0,-.56),Vector3(0,-.5,0)]:
		if hanging and p.y==0.: p.y = .36
		var at := t*p
		vertices.append(at)
		owners.append(owner)
		surfaces.append(Vector2(-1.,0.))
		colors.append(Color(tint.lightened(.16) if p.y==.5 else tint,fposmod(t.origin.x*.137+t.origin.z*.219,1.)))
	for n: int in [0,1,2,0,2,3,0,3,4,0,4,1,5,2,1,5,3,2,5,4,3,5,1,4]: indices.append(start+n)


# Distant forest in its own surface. `fine` and `coarse` index the same points.
class Forest:
	var vertices := PackedVector3Array()
	var owners := PackedVector2Array()
	var colors := PackedColorArray()
	var surfaces := PackedVector2Array()
	var fine := PackedInt32Array()
	var coarse := PackedInt32Array()

	func _add(p: Vector3, owner: Vector2, ink: Color, own: float, habit: int, up: float) -> void:
		vertices.append(p)
		owners.append(owner)
		# The fraction holds how far the rounded surface faces up.
		surfaces.append(Vector2(-1.,habit+.05+.9*up))
		colors.append(Color(ink,own))

	# An open crown: one peak over a ring. Alpha tells single trees apart.
	func crown(peak: Vector3, rim: float, r: float, sides: int, turn: float, owner: Vector2, ink: Color, shade: float, habit: int, up: float, into: PackedInt32Array) -> void:
		var start := vertices.size()
		var own := fposmod(peak.x*.137+peak.z*.219,1.)
		_add(peak,owner,ink.lightened(.06),own,habit,lerpf(up,1.,.8))
		for i in sides:
			var a := turn+i*TAU/sides
			_add(Vector3(peak.x+cos(a)*r,rim,peak.z+sin(a)*r),owner,ink.darkened(shade),own,habit,up)
			into.append_array(PackedInt32Array([start,start+1+i,start+1+(i+1)%sides]))

	# A closed round crown for a tree standing alone. Heights are absolute.
	func dome(foot: Vector3, top: float, low: float, r: float, owner: Vector2, ink: Color, habit: int) -> void:
		const SIDES := 6
		var start := vertices.size()
		var own := fposmod(foot.x*.137+foot.z*.219,1.)
		var tall := top-low
		_add(Vector3(foot.x,top,foot.z),owner,ink.lightened(.06),own,habit,1.)
		for ring: Vector3 in [Vector3(.74,.80,.72),Vector3(1.,.42,.12)]:
			for i in SIDES:
				var a := own*TAU+i*TAU/SIDES
				_add(Vector3(foot.x+cos(a)*r*ring.x,low+tall*ring.y,foot.z+sin(a)*r*ring.x),owner,ink.darkened(.2*(1.-ring.z)),own,habit,ring.z)
		_add(Vector3(foot.x,low,foot.z),owner,ink.darkened(.3),own,habit,0.)
		for i in SIDES:
			var n := (i+1)%SIDES
			var a := start+1+i
			var b := start+1+n
			fine.append_array(PackedInt32Array([start,a,b,a,a+SIDES,b,b,a+SIDES,b+SIDES,a+SIDES,start+13,b+SIDES]))
			if i%2==0: coarse.append_array(PackedInt32Array([start,a+SIDES,start+7+(i+2)%SIDES]))

	# Three sides are enough for a trunk some pixels wide.
	func trunk(foot: Vector3, top: float, r: float, owner: Vector2, ink: Color) -> void:
		var start := vertices.size()
		for i in 3:
			var out := Vector3(cos(i*TAU/3.),0,sin(i*TAU/3.))*r
			for y: float in [foot.y-1.,top]: _add(Vector3(foot.x,y,foot.z)+out,owner,ink,0.,0,.3)
			var a := start+i*2
			var b := start+(i+1)%3*2
			fine.append_array(PackedInt32Array([a,a+1,b,b,a+1,b+1]))


# The lake of a hydrogen crater, before its bays are streamed.
func _lake(front: Grid.Arrival.Terrain.Field, shift: Vector2i, bay: Vector2i) -> void:
	var middle := front.zero-Vector2(shift)
	if middle.distance_to((Vector2(bay)+Vector2.ONE*.5)*Grid.BAY)>front.crater.radius: return
	if not _water: _water = Grid.Arrival.Terrain.Ponds.basin(front,middle)
	for k in 16:
		for piece in _water.within(bay*4+Vector2i(k&3,k>>2),64):
			var from := vertices.size()
			for p in piece:
				var deep := (1.-p.distance_to(middle)/_water.edge((p-middle).angle()))*24.
				vertices.append(Vector3(p.x,_water.level,p.y))
				owners.append(Vector2(bay))
				surfaces.append(Vector2.ZERO)
				colors.append(Color(Color("6f8b93").lerp(Color("3f5f68"),clampf(deep,0.,1.)),0.))
			for n in _water.faces(piece): indices.append(from+n)


# Soil, water and half the trees of a park, before its bays are streamed.
func _park(v: Volume, site: int, key: Vector3i, roof: float) -> void:
	const STEP := 16.
	const SIDE := 17
	const Plan := preload("res://scripts/world/ring/park_plan.gd")
	var plan := Plan.of(site) as Plan
	var cell := Plan.Site.cell(v,key,site)
	var owner := Vector2(key.x,key.z)
	var shift := (owner-Vector2(cell))*Volume.BAY
	var start := vertices.size()
	var heights := plan.outline(cell,STEP)
	var arid: float = plan.site.get("arid",0.)
	for i in heights.size():
		var h := heights[i]
		var p := Vector3((key.x*SIDE+i%SIDE-key.x)*STEP,key.y+h.x,(key.z*SIDE+i/SIDE-key.z)*STEP)
		var ink := Color("666f4a").lerp(Color("4a5636"),smoothstep(-.05,.2,h.z)).lerp(Color("8a7355"),smoothstep(3.,0.,h.y)*.6)
		ink = ink.lerp(Color("95845c"),arid*.8)
		if h.y<=0.: ink = Color("3f5f68")
		if h.z==Plan.PAVED: ink = Color("687474")
		if h.z==Plan.Wounds.GONE: ink = Color("4a3d30")
		vertices.append(p)
		owners.append(owner)
		surfaces.append(Vector2.ZERO)
		colors.append(Color(ink,clampf((roof-p.y)/760.,0.,1.)))
		if i%SIDE and i>=SIDE:
			if h.z==Plan.Wounds.GONE and heights[i-1].z==h.z and heights[i-SIDE].z==h.z and heights[i-SIDE-1].z==h.z: continue
			var k := start+i
			indices.append_array(PackedInt32Array([k-SIDE-1,k-SIDE,k,k-SIDE-1,k,k-1]))
	for tree in plan.trees(cell,true):
		var foot := Vector3(tree[0]+shift.x,key.y+tree[2],tree[1]+shift.y)
		var h := tree[3]
		var kind := int(tree[4])
		tree_count += 1
		forest.dome(foot,foot.y+h,foot.y+h*.36,h*.42,owner,far_ink(kind).lerp(Color("8d9a72"),.45).darkened(.1),Flora.HABIT[kind])


# Pigment before the distant shader darkens every crown by .55.
static func far_ink(kind: int) -> Color:
	return _lift(Flora.LEAF[kind],Flora.GAIN[kind])


static func _lift(c: Color, share: float) -> Color:
	var gain := pow(.55/share,-1./2.2)
	return Color(minf(1.,c.r*gain),minf(1.,c.g*gain),minf(1.,c.b*gain))


# Bay of a tree with its canopy tile in the fraction.
static func _plot(p: Vector2) -> Vector2:
	return (Vector2(Flora.tile_at(p))+Vector2.ONE*.5)/Flora.STEP


func _altitude(v: Volume, source: Dictionary, p: Vector2) -> float:
	if exact: return source.terrain.broad(p.x,p.y)
	var x := clampi(int(p.x/Grid.BAY),0,Grid.SIDE-1)
	var z := clampi(int(p.y/Grid.BAY),0,Grid.SIDE-1)
	if shore.bays.has(Vector2i(x,z)): return shore.height(Vector2i(x,z),p)
	var rel := p/Grid.BAY-Vector2(x,z)
	return lerpf(lerpf(v.height_at(x,z),v.height_at(x+1,z),rel.x),lerpf(v.height_at(x,z+1),v.height_at(x+1,z+1),rel.x),rel.y)


# Everything about a tile of closed forest that follows from its kind and its
# turn. The near crowns come first, then those that replace them far away.
class Stand:
	var turn: float
	var crowns: int
	var sides: int
	var far_sides: int
	var away := PackedVector2Array() # Peak of each crown from the middle.
	var rise := PackedFloat64Array() # Height of each near crown.
	var rims := PackedFloat64Array() # Offsets of all corners, X before Z.
	var tops := PackedColorArray()
	var edges := PackedColorArray()
	var facing := PackedVector2Array()

	func _init(kind: int, step: int, ink: Color) -> void:
		turn = float(step)/1023.*TAU
		var spire := kind==Flora.CONIFER
		var up := .2 if spire else .45
		var shade := .24 if spire else .2
		crowns = 9 if spire else 4
		sides = 3 if spire else 5
		far_sides = 3 if spire else 4
		for i in crowns:
			var own := fposmod(turn*1.7+i*.618,1.)
			var a := turn+i*TAU/crowns
			var spot := Vector2(cos(a),sin(a))
			away.append((Vector2(i%3,i/3)-Vector2.ONE)*10.5+spot*3.5 if spire else spot*(10.+3.*own))
			rise.append(.72+.34*own)
			_crown(ink.lightened(.09*own),shade,a,4.3+own if spire else 9.+2.6*own,sides)
		# Beyond a few pixels per tile half the outline is enough.
		for i in 2 if spire else 1:
			var a := turn+i*PI
			away.append(Vector2(cos(a)*8.,sin(a)*8.) if spire else Vector2.ZERO)
			_crown(ink.lightened(.04),shade,a,11. if spire else 19.,far_sides)
		var habit: int = Flora.HABIT[kind]
		for i in away.size():
			facing.append(Vector2(-1.,habit+.05+.9*lerpf(up,1.,.8)))
			for side in sides if i<crowns else far_sides: facing.append(Vector2(-1.,habit+.05+.9*up))

	func _crown(tint: Color, shade: float, a: float, r: float, corners: int) -> void:
		tops.append(tint.lightened(.06))
		edges.append(tint.darkened(shade))
		for side in corners:
			var b := a+side*TAU/corners
			rims.append(cos(b)*r)
			rims.append(sin(b)*r)


# One tile of closed forest without trunks. A page holds some ten thousand, so
# all crowns are written in place, in the shape of Forest.crown.
func _canopy(at: Vector3, h: float, kind: int, owner: Vector2) -> void:
	canopy_count += 1
	# Loosen the tile grid, or a closed forest reads as an orchard.
	var salt := hash(Vector2i(roundi(at.x),roundi(at.z)))
	var key := kind<<10|salt&1023
	if not _stands.has(key): _stands[key] = Stand.new(kind,salt&1023,far_ink(kind))
	var stand: Stand = _stands[key]
	at += Vector3(((salt>>18)&63)/63.-.5,0,((salt>>24)&63)/63.-.5)*13.
	var spire := kind==Flora.CONIFER
	var rim := .1 if spire else (.80 if kind==Flora.EMERGENT else .60)
	var crowns := stand.crowns
	var sides := stand.sides
	var away := stand.away
	var rise := stand.rise
	var rims := stand.rims
	var tops := stand.tops
	var edges := stand.edges
	var size := stand.facing.size()
	var points := PackedVector3Array()
	points.resize(size)
	var tints := PackedColorArray()
	tints.resize(size)
	var order := PackedInt32Array()
	order.resize((size-away.size())*3)
	var start := forest.vertices.size()
	var low := at.y+h*rim
	var n := 0
	var m := 0
	var k := 0
	for i in away.size():
		var tall: float
		if i<crowns:
			tall = h*rise[i]
			if not spire: low = at.y+tall*rim
		else:
			tall = h*.96 if spire else (Vector3.UP*h*.96).y
			low = at.y+h*rim
			sides = stand.far_sides
		var spot := away[i]
		var peak := at+Vector3(spot.x,tall,spot.y)
		var x := peak.x
		var z := peak.z
		var own := fposmod(x*.137+z*.219,1.)
		var edge := Color(edges[i],own)
		var top := start+n
		points[n] = peak
		tints[n] = Color(tops[i],own)
		n += 1
		for side in sides:
			points[n] = Vector3(x+rims[k],low,z+rims[k+1])
			tints[n] = edge
			n += 1
			k += 2
			order[m] = top
			order[m+1] = top+1+side
			order[m+2] = top+2+side
			m += 3
		order[m-1] = top+1
	var grounds := PackedVector2Array()
	grounds.resize(size)
	grounds.fill(owner)
	forest.vertices.append_array(points)
	forest.colors.append_array(tints)
	forest.owners.append_array(grounds)
	forest.surfaces.append_array(stand.facing)
	var near := crowns*stand.sides*3
	forest.fine.append_array(order.slice(0,near))
	forest.coarse.append_array(order.slice(near))


func _box(box: AABB, owner: Vector2, color: Color, kind := 0., beam := Transform3D.IDENTITY, roads := 0, wall: Facade = null) -> void:
	var roof := roofs[int(owner.y)*Grid.SIDE+int(owner.x)]
	var start := vertices.size()
	var points := PackedVector3Array()
	for i in 8: points.append(box.get_endpoint(i))
	if wall:
		var middle := box.get_center()
		owner += wall.owner_share()
		for p in points: surfaces.append(wall.corner_uv(Vector3(signf(p.x-middle.x),float(p.y>middle.y),signf(p.z-middle.z))))
	if beam!=Transform3D.IDENTITY: points = beam*points
	vertices.append_array(points)
	var foot := box.position.y
	var lift := roads*32
	for at in points:
		if not wall: surfaces.append(Vector2(kind,at.y-foot+lift))
		owners.append(owner)
		color.a = clampf((roof-at.y)/760.,0.,1.)
		colors.append(color)
	var first := indices.size()
	# Written out, as a city page draws some fifteen thousand boxes.
	indices.append_array(PackedInt32Array([
		start,start+2,start+1,start+1,start+2,start+3,start+4,start+5,start+6,start+5,start+7,start+6,
		start,start+4,start+2,start+4,start+6,start+2,start+1,start+3,start+5,start+3,start+7,start+5,
		start,start+1,start+4,start+1,start+5,start+4,start+2,start+6,start+3,start+6,start+7,start+3]))
	# Only the last two triangles of an upright box look at the sky.
	var axes := beam.basis
	if axes.x.y==0. and axes.z.y==0. and axes.y.x==0. and axes.y.z==0. and axes.y.y>0. and axes.determinant()>0.:
		shafts.append(first)
		shafts.append(first+30)


func _remains(form: Remains, owner: Vector2) -> void:
	var first := vertices.size()
	var roof := roofs[int(owner.y)*Grid.SIDE+int(owner.x)]
	for i in form.vertices.size():
		var p := form.vertices[i]
		vertices.append(p)
		owners.append(owner)
		surfaces.append(Vector2.ZERO)
		colors.append(Color(form.tint(i),clampf((roof-p.y)/760.,0.,1.)))
	for i in form.indices: indices.append(first+i)
	for frame in form.frames: _frame(frame,owner,roof)


# What reaches out of a break, as strips.
func _frame(frame: TornFrame.Frame, owner: Vector2, roof: float) -> void:
	var strips := TornFrame.coarse(frame)
	var steel := strips.size()
	strips.append_array(TornFrame.shell(frame))
	for i in strips.size():
		var q := strips[i]
		var ink := Color(TornFrame.AFAR if i<steel else TornFrame.HAZE)
		var first := vertices.size()
		for p in q:
			vertices.append(p)
			owners.append(owner)
			colors.append(Color(ink,clampf((roof-p.y)/760.,0.,1.)))
			surfaces.append(Vector2.ZERO)
		indices.append_array(PackedInt32Array([first,first+1,first+2,first,first+2,first+3]))


func _sheet(sheet: Terrace.Truss.Sheet, owner: Vector2, kind: float) -> void:
	var n := sheet.shape.size()
	var roof := roofs[int(owner.y)*Grid.SIDE+int(owner.x)]
	var start := vertices.size()
	var ink := Color(Color("#627076"),clampf((roof-sheet.top)/760.,0.,1.))
	for down: float in [0.,sheet.depth]:
		for p in sheet.shape:
			vertices.append(Vector3(p.x,sheet.top-down,p.y))
			owners.append(owner)
			surfaces.append(Vector2(kind,sheet.depth-down))
			colors.append(ink)
	var cap := Geometry2D.triangulate_polygon(sheet.shape)
	for i in range(0,cap.size(),3):
		var a := start+cap[i]
		var b := start+cap[i+1]
		var c := start+cap[i+2]
		indices.append_array(PackedInt32Array([a,b,c,c+n,b+n,a+n]))
	shafts.append(indices.size())
	for i in n:
		var a := start+i
		var b := start+(i+1)%n
		indices.append_array(PackedInt32Array([a,b+n,b,a,a+n,b+n]))
	shafts.append(indices.size())


func _strip(s: City.EdgeRoads.Segment, owner: Vector2) -> void:
	var side := Vector3.UP.cross(s.b-s.a).normalized()*s.half
	var roof := roofs[int(owner.y)*Grid.SIDE+int(owner.x)]
	var start := vertices.size()
	for p: Vector3 in [s.a-side,s.a+side,s.b-side,s.b+side]:
		vertices.append(p+Vector3.UP*.5)
		owners.append(owner)
		surfaces.append(Vector2.ZERO)
		colors.append(Color(Color("#414a51"),clampf((roof-p.y)/760.,0.,1.)))
	for q: int in [0,1,2,1,3,2]: indices.append(start+q)


# Decks and piers where the roads of the trial land cross water, see road_carpet.gd.
func _bridges(v: Volume, source: Dictionary) -> void:
	const PIECE := 20.
	var land := v.data.land
	var corner := Vector2i(v.x-Volume.HALF,v.z-Volume.HALF)
	var crossed := false
	for i in Grid.SIDE*Grid.SIDE:
		var bay := Vector2i(i%Grid.SIDE,i/Grid.SIDE)*Volume.BAY
		var rect := Rect2(bay,Vector2.ONE*Volume.BAY)
		if land.flows(corner.x+bay.x,corner.y+bay.y) and not (Volume.Routes.within(routes.highways,rect,40.).is_empty() \
				and Volume.Routes.within(routes.lanes,rect,40.).is_empty() and Volume.Routes.within(routes.works.lines,rect,40.).is_empty()): crossed = true
	if not crossed: return
	# The graph of an exact page belongs to the stream, which may still be at it.
	var graph := Grid.Arrival.Terrain.Graph.new(routes.highways,routes.lanes,feet,routes.works.lines)
	var road := func(p: Vector2) -> float:
		if exact: return source.terrain.road_height(p.x,p.y)
		var cell := Vector2i(p/Volume.BAY).clamp(Vector2i.ZERO,Vector2i.ONE*(Grid.SIDE-1))
		var rel := p/Volume.BAY-Vector2(cell)
		var base := lerpf(lerpf(v.height_at(cell.x,cell.y),v.height_at(cell.x+1,cell.y),rel.x),lerpf(v.height_at(cell.x,cell.y+1),v.height_at(cell.x+1,cell.y+1),rel.x),rel.y)
		return maxf(base,land.deck(corner.x+int(p.x),corner.y+int(p.y)))
	for edge in graph.edges:
		if edge.kind==graph.RAMP or edge.kind==graph.GATE: continue
		var count := maxi(1,roundi(edge.length/PIECE))
		var wide: float = edge.half()*2.+9.
		for i in count:
			var a := edge.at(edge.length*i/count)
			var b := edge.at(edge.length*(i+1)/count)
			var p := (a+b)*.5
			if not Rect2(0,0,Volume.SPAN,Volume.SPAN).has_point(p) or not land.flows(corner.x+int(p.x),corner.y+int(p.y)): continue
			var low := _altitude(v,source,p)
			var from := Vector3(a.x,road.call(a),a.y)
			var to := Vector3(b.x,road.call(b),b.y)
			var middle := (from+to)*.5
			if middle.y-low<1.2 or from.distance_to(to)<1.: continue
			var owner := Vector2(Vector2i(p)/Volume.BAY)
			var turn := Basis.looking_at(to-from,Vector3.UP)
			_box(UNIT,owner,Color("#5b605f"),0.,Transform3D(turn*Basis.from_scale(Vector3(wide,1.6,from.distance_to(to)+.6)),middle-Vector3.UP*.7))
			for side: float in [-1.,1.]:
				_box(UNIT,owner,Color("#8b8c86"),0.,Transform3D(turn*Basis.from_scale(Vector3(.6,2.3,from.distance_to(to)+.6)),middle+turn.x*side*wide*.5))
			if i%2==0 and middle.y-low>3.:
				var flat := Basis.looking_at(Vector3(to.x-from.x,0,to.z-from.z),Vector3.UP)
				_box(UNIT,owner,Color("#7d7f7a"),0.,Transform3D(flat*Basis.from_scale(Vector3(edge.half()*1.4,middle.y-low,2.2)),Vector3(p.x,(middle.y+low)*.5-1.5,p.y)))


func _drum(part: Industry.Part, owner: Vector2, sides := 12) -> void:
	var roof := roofs[int(owner.y)*Grid.SIDE+int(owner.x)]
	var start := vertices.size()
	var color := Color(part.ink)
	for i in sides:
		var dir := Vector2.from_angle(TAU*i/sides)
		for side in [-.5,.5]:
			var p := part.frame*(part.size*Vector3(dir.x*.5,side,dir.y*.5))
			vertices.append(p)
			owners.append(owner)
			surfaces.append(Vector2.ZERO)
			colors.append(Color(color,clampf((roof-p.y)/760.,0.,1.)))
		var a := start+i*2
		var b := start+((i+1)%sides)*2
		indices.append_array(PackedInt32Array([a,b,a+1,b,b+1,a+1]))
		if i>0 and i<sides-1:
			indices.append_array(PackedInt32Array([start+1,a+1,b+1,start,b,a]))


func _within(at: Vector3) -> bool: return at.x>=0. and at.z>=0. and at.x<Volume.SPAN and at.z<Volume.SPAN


# Bare walls and skeletons of the towns on an old front.
func _ruins(v: Volume, source: Dictionary) -> void:
	var front: Volume.Routes.Field = v.routes.front(Rect2(0,0,Volume.SPAN,Volume.SPAN))
	if not front: return
	const Ruins := preload("res://scripts/world/ring/war_ruins.gd")
	var origin := front.shift(v.x-Volume.HALF,v.z-Volume.HALF)
	var ground := func(p: Vector2) -> float: return _altitude(v,source,p)
	for r in Ruins.find(front,Rect2(origin,Vector2.ONE*Volume.SPAN),origin,v.standing(front)):
		var owner := Vector2(Vector2i(r.at)/Volume.BAY)
		for part in Ruins.new(r,ground,false).parts:
			if not part.coarse: continue
			if part.drum: _barrel(part,owner)
			else: _box(UNIT,owner,Color(part.ink).darkened(.24 if part.finish else .14),0.,part.t)


func _barrel(part,owner: Vector2) -> void:
	var tube := Industry.Part.new()
	tube.frame = part.t
	tube.size = Vector3.ONE
	tube.ink = part.ink
	_drum(tube,owner)


## Keep identical parcel, street and structure decisions beyond the physics
## window. Skip fine terrain, interiors and live objects.
static func lay_out(v: Volume) -> Array:
	var plan := History.Plan.new(v)
	var networks := {}
	for i in 4: networks[i] = City.Net.new(plan,i)
	return [City.new(plan,networks),networks]


func build(chunk: Ring.Chunk, source: Dictionary, evolved: bool) -> void:
	exact = not source.is_empty()
	var v: Volume = source.history.city.plan.volume if exact else Volume.new(Ring.new(chunk.seed_value),chunk.center_x(),chunk.center_z())
	var city: City
	routes = v.routes
	feet = v.trunks.feet()
	var history: History
	if exact:
		city = source.history.city
		if evolved: history = source.history
	else:
		var made := lay_out(v)
		city = made[0]
		# Which bays became a park follows from what still stands.
		var past := History.new(city,made[1])
		if evolved: history = past
	var fallen: Dictionary = history.fallen if history else {}
	if not exact: shore = Shore.new(v.data,v.x-Volume.HALF,v.z-Volume.HALF,v.height_at,Grid.Arrival.Terrain.DIV,v)
	var front: Grid.Arrival.Terrain.Field = Grid.Arrival.Terrain.Field.reaching(v.data,v.x-Volume.HALF,v.z-Volume.HALF,Volume.SPAN)
	var shift := front.shift(v.x-Volume.HALF,v.z-Volume.HALF) if front else Vector2i.ZERO
	for z in Grid.SIDE:
		for x in Grid.SIDE:
			var owner := Vector2(x,z)
			var roof := v.cell_at(x,z).terrain
			for y in v.cell_at(x,z).floors:
				if not fallen.has(Vector3i(x,y,z)):
					roof = y
			roofs.append(roof)
			light_bounds.append(Vector2(-INF,roof if roof>v.cell_at(x,z).terrain else -INF))
			var start := vertices.size()
			# Use the source terrain's actual edge vertices in a streamed plan.
			var fine: PackedFloat32Array = PackedFloat32Array() if exact else shore.bays.get(Vector2i(x,z),PackedFloat32Array())
			var steps := Grid.Arrival.Terrain.DIV if exact or not fine.is_empty() else 1
			for j in steps+1:
				for i in steps+1:
					var point: Vector3
					if exact:
						var t: Grid.Arrival.Terrain = source.terrain
						point = t.points[t.index(x*steps+i,z*steps+j)]
					elif steps>1:
						point = Vector3(x*Grid.BAY+i*shore.step,fine[j*(steps+1)+i],z*Grid.BAY+j*shore.step)
					else:
						point = Vector3((x+i)*Grid.BAY,v.height_at(x+i,z+j),(z+j)*Grid.BAY)
					vertices.append(point)
					surfaces.append(Vector2(-2,front.heat(shift.x+point.x,shift.y+point.z) if front else 0.))
					owners.append(owner)
					colors.append(Color(Color("#516454") if point.y>=0. else Color("#244357"),clampf((roof-point.y)/760.,0.,1.)))
					if i==steps or j==steps: continue
					var a := start+j*(steps+1)+i
					var b := a+steps+1
					indices.append_array(PackedInt32Array([a,a+1,b,a+1,b+1,b]))
			if front and front.crater and front.wet: _lake(front,shift,Vector2i(x,z))
			var growth := v.cell_at(x,z).growth
			for tile in growth.canopy:
				var at := Vector3(tile.x,_altitude(v,source,Vector2(tile.x,tile.y)),tile.y)
				if at.y>=4.: _canopy(at,tile.z,int(tile.w),_plot(Vector2(tile.x,tile.y)))
			for i in growth.trees.size():
				var tree := growth.trees[i]
				var kind := growth.kinds[i]
				var altitude := _altitude(v,source,Vector2(tree.x,tree.z))
				if altitude<2.: continue
				var base := Vector3(tree.x,altitude,tree.z)
				var h := tree.y
				var habit: int = Flora.HABIT[kind]
				var ink := far_ink(kind)
				var plot := _plot(Vector2(tree.x,tree.z))
				if kind==Flora.CONIFER:
					forest.crown(base+Vector3.UP*h,base.y+h*.1,h*.17,4,.6,plot,ink,.24,habit,.2,forest.fine)
					forest.crown(base+Vector3.UP*h,base.y+h*.1,h*.17,3,.6,plot,ink,.24,habit,.2,forest.coarse)
					continue
				forest.trunk(base,base.y+h*.8,h*Trees.girth(kind)*.6,plot,_lift(Flora.BARK[kind],1.))
				if kind==Flora.UMBRELLA:
					forest.crown(base+Vector3.UP*h,base.y+h*.80,h*.66,6,h,plot,ink,.12,habit,.55,forest.fine)
					forest.crown(base+Vector3.UP*h,base.y+h*.80,h*.66,4,h,plot,ink,.12,habit,.55,forest.coarse)
				elif kind==Flora.EMERGENT: forest.dome(base,base.y+h,base.y+h*.66,h*.36,plot,ink,habit)
				else: forest.dome(base,base.y+h,base.y+h*.40,h*(.33 if kind==Flora.DRYLEAF else .40),plot,ink,habit)
	ground_end = indices.size()
	for post in v.cores.values():
		var ramp: Volume.Ramp = city.ramps.get(post.cell)
		var stops: Array[Vector3i] = []
		if ramp: stops = ramp.active(city,fallen)
		var owner := Vector2(post.cell)
		var shell := Supports.new()
		var cut: float = history.cores.get(post.cell,INF) if history else INF
		shell.core(post,fallen,ramp,stops,{},false,cut)
		for part in shell.parts: _box(UNIT,owner,Color(part.ink),0.,part.t)
		if history:
			var torn := Remains.new(v,true)
			torn.around_core(post,fallen,cut)
			_remains(torn,owner)
		if stops.is_empty(): continue
		for beam in ramp.supports(stops):
			_box(UNIT,owner,Color("#71675c"),0.,beam)
		for run in ramp.runs(stops,true):
			for i in range(1,run.size()):
				var d := run[i]-run[i-1]
				var b := Basis.looking_at(d,Vector3.UP)*Basis.from_scale(Vector3(14,3.6,d.length()+1.5))
				var span := Transform3D(b,run[i-1]+d*.5-Vector3.UP*.65)
				_box(UNIT,owner,Color("#988677"),0.,span)
	if history:
		for index in Grid.SIDE*Grid.SIDE:
			var cell := Vector2i(index%Grid.SIDE,index/Grid.SIDE)
			var heap := Remains.new(v,true)
			heap.snapped_posts = history.stumps
			heap.on_ground(cell,history.rubble,func(p: Vector2) -> float: return _altitude(v,source,p))
			_remains(heap,Vector2(cell))
	for z in Grid.SIDE:
		for x in Grid.SIDE:
			for part in Viaduct.new(city.viaducts,Vector2i(x,z),evolved,false).parts: _box(UNIT,Vector2(x,z),Color(part.ink),3. if part.finish==Viaduct.FACADE else 0.,part.t,0,part.facade)
			for part in Trunk.new(v,Vector2i(x,z),evolved,2).parts: _box(UNIT,Vector2(x,z),Color(part.ink),0.,part.t)
	for yard in v.yards():
		var p: Vector2i = yard.cell*256+Vector2i(152,152)
		var h := _altitude(v,source,Vector2(p))
		var works := Industry.new(yard,h,evolved,false)
		for part in works.parts:
			if part.round_body: _drum(part,Vector2(yard.cell))
			else: _box(AABB(-part.size*.5,part.size),Vector2(yard.cell),Color(part.ink),0.,part.frame)
	for plant in routes.works.sewage.plants:
		for run in plant.conduits:
			if run.cell.x<0 or run.cell.y<0 or run.cell.x>=Grid.SIDE or run.cell.y>=Grid.SIDE: continue
			for part in SewageWorks.conduit(run,false):
				if part.round_body: _drum(part,Vector2(run.cell))
				else: _box(AABB(-part.size*.5,part.size),Vector2(run.cell),Color(part.ink),0.,part.frame)
	for z in Grid.SIDE:
		for x in Grid.SIDE:
			for part in v.factories.parts_in(Vector2i(x,z)):
				if not part.coarse: continue
				if part.drum: _barrel(part,Vector2(x,z))
				else: _box(UNIT,Vector2(x,z),Color(part.ink),0.,part.t)
	if evolved: _ruins(v,source)
	for lot in v.factories.lots:
		for plume in lot.plumes:
			if plume.x>=0. and plume.z>=0. and plume.x<Volume.SPAN and plume.z<Volume.SPAN: plumes.append(plume)
		for mark in lot.marks:
			if not _within(mark.t.origin): continue
			marks.append(mark.t)
			strokes.append(Color(mark.digit,mark.worn,fposmod(lot.id*.0137+marks.size()*.618,1.),0.))
		for at in lot.beacons:
			if _within(at): glows.append(Vector4(at.x,at.y,at.z,1.))
		for lamp in lot.lamps:
			if _within(lamp.origin): glows.append(Vector4(lamp.origin.x,lamp.origin.y,lamp.origin.z,0.))
	if v.data.land: _bridges(v,source)
	boulevards = Boulevard.survey(city,fallen)
	for house in routes.houses:
		var p := house.point
		if not Rect2(0,0,Volume.SPAN,Volume.SPAN).has_point(p): continue
		var cell := Vector2i(p)/Volume.BAY
		var h := _altitude(v,source,p)
		if h<2.: continue
		var pos := Vector3(p.x,h,p.y)
		var frame := Transform3D(house.basis,pos)
		_box(AABB(-house.size*Vector3(.5,0,.5)-Vector3.UP*2.,house.size+Vector3.UP*2.),Vector2(cell),Color(City.FACADE[house.style]),3.,frame,0,Facade.house(house.size,2.))
		var turn := Basis(Vector3.UP,PI)
		for part in Trim.house_bodies(house.size,City.FACADE[house.style],Volume.Routes.ROOFS[house.style],house.style,house.tower):
			if not part.minor: _box(AABB(-part.size*.5,part.size),Vector2(cell),Color(part.ink),0.,frame*Transform3D(turn*part.basis,turn*part.center))
	# Volume emits each floor immediately followed by its four girders.
	var form: Terrace
	var slabs := {} # What is left of them, for the tunnels inside.
	for piece in v.pieces:
		if piece.kind==Volume.GIRDER: continue # Inside the box deck.
		var at := piece.box.get_center()
		var k := Grid.cell(at)
		if k.x>=Grid.SIDE or k.y>=Grid.SIDE: continue
		var slab := piece.kind==Volume.DECK
		if evolved and slab and fallen.has(Vector3i(k.x,roundi(piece.box.end.y),k.y)): continue
		if slab:
			var key := Vector3i(k.x,roundi(piece.box.end.y),k.y)
			var park := city.plan.parcels[key].kind==History.Plan.NATURE
			var roads := 0
			for d: Vector3i in city.street_arms.get(key,[]):
				if fallen.has(key+d): continue
				roads |= 1<<City.Net.DIR.find(d)
				if v.crosses_wall(key.x,key.x+d.x): continue
				if city.built_networks[City.Net.ROAD].arterial(key,d): roads |= 16 if d.x else 32
			if city.roundabouts.has(key): roads |= 64
			# Quarters with small houses, drawn one by one where they are near.
			if city.grown.planned.has(key) and not city.special.has(key):
				for i in 4: if city.grown.field_at(key,City.Grown.Weave.QUARTERS[i]): roads |= 128<<i
			form = Terrace.new(city,key,history)
			var owner := Vector2(k)
			if form.reach>0.: cantilevers += 1
			if form.broken: damaged_edges += 1
			tree_count += form.crowns.size()
			vine_count += form.vines.size()
			var meadow := (park and not evolved) or form.growth>.48
			var start := vertices.size()
			var roof := roofs[k.y*Grid.SIDE+k.x]
			for i in form.vertices.size():
				var p := form.vertices[i]
				vertices.append(p)
				owners.append(owner)
				var debris := i>=form.cap_vertices
				colors.append(Color(Color("#485459" if debris else "#627076"),clampf((roof-p.y)/760.,0.,1.)))
				# Reserve the low 8 m for thin sheets. The box itself is 42 m deep.
				surfaces.append(Vector2.ZERO if debris else Vector2(2. if meadow else 1.,key.y-p.y+8.+roads*64))
			for idx in form.indices: indices.append(start+idx)
			for band in Section.bands(city,key,form):
				var first := vertices.size()
				for p: Vector3 in [Vector3(band[0].x,band[2],band[0].y),Vector3(band[1].x,band[2],band[1].y),Vector3(band[0].x,band[3],band[0].y),Vector3(band[1].x,band[3],band[1].y)]:
					vertices.append(p)
					owners.append(owner)
					colors.append(Color(Section.SHADE,clampf((roof-p.y)/760.,0.,1.)))
					surfaces.append(Vector2.ZERO)
				indices.append_array(PackedInt32Array([first,first+3,first+1,first,first+2,first+3]))
			for patch in Soffit.patches(v,key,form,history.decks[key].stress if history else 0.):
				for entry in Soffit.coarse(patch,key):
					var first := vertices.size()
					for p: Vector3 in entry[0]:
						vertices.append(p)
						owners.append(owner)
						colors.append(Color(entry[1],clampf((roof-p.y)/760.,0.,1.)))
						surfaces.append(Vector2.ZERO)
					indices.append_array(PackedInt32Array([first,first+1,first+2,first,first+2,first+3]))
			for frame in TornFrame.plan(city,key,form): _frame(frame,owner,roof)
			slabs.get_or_add(k,{})[key.y] = form.plan
			if form.basin>=0:
				_park(v,form.basin,key,roof)
				for s in city.edge_roads.pieces.get(key,[]): _strip(s,owner)
				continue
			for hole in form.openings:
				hole.build()
				for sheet in hole.sheets: _sheet(sheet,owner,2. if meadow else 1.)
				for part in hole.parts:
					if part.coarse: _box(UNIT,owner,Color(part.ink),0.,part.t)
			for s in city.edge_roads.pieces.get(key,[]):
				if preload("res://scripts/world/view/edge_road_view.gd").holds(form,s): _strip(s,owner)
			if history and history.decks[key].debris:
				var heap := Remains.new(v,true)
				heap.on_deck(city,history,key,form)
				_remains(heap,owner)
			for lot in city.special.get(key,[]):
				var wreck: SpecialWorks.Wreck = SpecialWorks.Wreck.of(history,key,form,lot) if history and evolved else null
				for part in SpecialWorks.new(lot,history.decks[key].stress if history else 0.,evolved,false,wreck).parts:
					if part.round_body: _drum(part,owner)
					else: _box(AABB(-part.size*.5,part.size),owner,Color(part.ink),0.,part.frame)
			if city.quarantine.faces.has(key):
				for part in city.quarantine.standing(key,form,evolved,true): _box(AABB(-part.size*.5,part.size),owner,Color(part.ink),0.,part.frame)
			var airport := v.factories.airport(key)
			if airport:
				for part in airport.standing(k,form,true):
					if part.round_body: _drum(part,owner)
					else: _box(AABB(-part.size*.5,part.size),owner,Color(part.ink),0.,part.frame)
			if form.partial:
				for lot in Quarter.Quarter.new(city,key,form).lots:
					for body in Quarter.bodies(lot): _box(UNIT,owner,Color(body.ink),3. if body.facade else 0.,body.t,0,body.facade)
			for trunk in form.trunks: _box(UNIT,owner,Color("#463f32"),0.,trunk)
			for crown in form.crowns: _foliage(crown,owner,false)
			for vine in form.vines: _foliage(vine,owner,true)
		elif piece.kind in [Volume.PRIMARY,Volume.SECONDARY]:
			var ink := Color(Supports.CONCRETE if piece.kind==Volume.PRIMARY else "898d8b")
			var corner := Vector2i((Vector2(at.x,at.z)/Volume.BAY).round())
			var damage: Column.Damage = history.columns[corner] if history else null
			var gate = Gate.over(v,corner,piece)
			var post := Column.new(gate.post if gate else piece,false,damage,true,vertices.size())
			var cover := roofs[k.y*Grid.SIDE+k.x]
			vertices.append_array(post.vertices)
			var bay := PackedVector2Array()
			bay.resize(post.vertices.size())
			bay.fill(Vector2(k))
			owners.append_array(bay)
			var foot := piece.box.position.y
			var torn_ink := ink.darkened(.27)
			for i in post.vertices.size():
				var y := post.vertices[i].y
				surfaces.append(Vector2(0.,y-foot))
				colors.append(Color(torn_ink if post.raw[i] else ink,clampf((cover-y)/760.,0.,1.)))
			var skipped := shafts.size()
			var first := indices.size()
			indices.append_array(post.indices)
			var elevator := Supports.new()
			elevator.lift(gate.hoist if gate else piece,false,{},damage.cut if damage else INF)
			if gate and not (damage and damage.cut<gate.post.box.position.y+30.):
				for part: Transform3D in gate.boxes: _box(UNIT,Vector2(k),Color(Supports.CONCRETE),0.,part)
			for part in elevator.parts: _box(UNIT,Vector2(k),Color(part.ink),0.,part.t)
			for bar in post.bars: _box(UNIT,Vector2(k),Color(Column.RUST),0.,bar)
			# One range instead of those of the boxes inside.
			shafts.resize(skipped)
			shafts.append(first)
			shafts.append(indices.size())
			if damage and not damage.lost.is_empty():
				var torn := Remains.new(v,true)
				torn.around(piece,corner,damage)
				_remains(torn,Vector2(k))
	for z in Grid.SIDE: for x in Grid.SIDE:
		var bay := Vector2i(x,z)
		if history:
			for frame in TornFrame.between(city,history,bay): _frame(frame,Vector2(bay),roofs[z*Grid.SIDE+x])
		Metro.new(city.viaducts.metro,bay,evolved,Metro.Tier.FAR,slabs.get(bay,{}),func(a: Vector3,b: Vector3,width: float,high: float,ink: String,_finish: int,_solid: bool) -> void:
			var way := b-a
			var turn := Basis.looking_at(way,Vector3.UP if absf(way.normalized().y)<.999 else Vector3.RIGHT)
			_box(UNIT,Vector2(bay),Color(ink),0.,Transform3D(turn*Basis.from_scale(Vector3(width,high,way.length())),(a+b)*.5)))
	for site in city.sites:
		if fallen.has(site.key): continue
		site_count += 1
		var owner := Vector2(site.key.x,site.key.z)
		if history and history.gutted.has(site):
			var y := float(site.key.y)
			for part in preload("res://scripts/world/ring/war_ruins.gd").new(history.gutted[site],func(_p: Vector2) -> float: return y,false).parts:
				if part.coarse: _box(UNIT,owner,Color(part.ink).darkened(.14),0.,part.t)
			continue
		# Stair heads and tanks. Bridges only cut the parts that are left out here.
		if exact and (Facade.USES.has(site.kind) or site.kind in [City.MARKET,City.CIVIC]):
			for part in TowerTrim.bodies(site):
				if not part.minor: _box(Transform3D(part.basis,part.center)*AABB(-part.size*.5,part.size),owner,Color(part.ink))
		if site.kind==City.WORKS or site.low_rise():
			_box(site.parts[0],owner,Color(Works.wall(site)))
			for i in range(1,site.main_count):
				_drum(Works.vessel(site,i),owner,8)
			for i in range(site.main_count,site.parts.size()):
				_box(site.parts[i],owner,Color(Works.STEEL))
				wing_count += 1
			continue
		var tint := Color(City.FACADE[site.variant])
		for i in site.parts.size():
			var part := site.parts[i]
			if i>=site.main_count:
				if part.position.y==site.key.y:
					wing_count += 1
				elif not exact and part.size.y<24.:
					# Omit minor rooftop equipment, but keep even low wings.
					continue
			_box(part,owner,tint.darkened(.24 if i==0 or i>=site.main_count else 0.),3.,Transform3D.IDENTITY,0,Facade.block(site,i))
	for key: Vector3i in city.galleries:
		if fallen.has(key): continue
		for link: AABB in city.galleries[key]:
			_box(link,Vector2(key.x,key.z),Color("#ad7350"))
			gallery_count += 1
