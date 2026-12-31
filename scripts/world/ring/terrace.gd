extends RefCounted
## Plan-local geometry shared by the deck picker, solid terrain and distant pages.
## Each bay extrudes its cut of the megastructure drawing. A bay owns its
## apron, including the portion reaching into an empty neighbour. A plate is
## a box girder with flat faces. Its frame only shows inside open edge blocks.
const History := preload("res://scripts/world/ring/site_history.gd")
const City := History.City
const V := History.Volume
const Column := preload("res://scripts/world/ring/column_form.gd")
const HALF := V.BAY/2
const UP := Vector3.UP
const DEPTH := float(V.UNDERSIDE)
const Truss := preload("res://scripts/world/ring/edge_truss.gd")
const Parks := preload("res://scripts/world/ring/park_site.gd")
const Wounds := preload("res://scripts/world/ring/park_wounds.gd")
const Pit := preload("res://scripts/world/ring/bomb_pit.gd")
var plan := PackedVector2Array()
var vertices := PackedVector3Array()
var indices := PackedInt32Array()
var fractures := PackedVector3Array()
var openings: Array[Truss] = []
var bars: Array[Transform3D] = []
var cap_vertices := 0
var walls := PackedInt32Array() # First index of each edge's wall, then the end.
var _recess := {}
const RAMP_ROOM := 7.
var trunks: Array[Transform3D] = []
var crowns: Array[Transform3D] = []
var vines: Array[Transform3D] = []
var out := Vector3.ZERO
var broken := false
var reach := 0.
var diagonal_edges := 0 # Macro edges crossing this bay.
var partial := false
var basin := -1 # Park site whose soil lies on this deck instead of pavement.
var shafts: Array[PackedVector2Array] = [] # Holes right through a trough, like `plan`.
var growth := 0.
var craters: Array[Crater] = [] # Holes that bombs left, joined to the outline.
var pits: Array[Pit] = [] # Where only the upper skin gave way.
var lost := {} # Collapsed decks, so that shared edges know their neighbour.
var outline := PackedVector3Array()
var _center: Vector3
var _roads: City.EdgeRoads
var _works: V.Factories
var _grown: City.Grown
var _volume: V
var _lots: Array = []
var _key: Vector3i
var _along: Vector3
var _rng := RandomNumberGenerator.new()


# The outline runs round the hole and back along a seam without any width, so
# that everything that asks for the outline sees the hole as well.
class Crater:
	var hit: History.Strikes.Hit
	var center: Vector2
	var ring := PackedVector2Array()
	var seam: Array[Vector3] = [] # On the old outline, on the rim.


func _init(city: City, key: Vector3i, history: History, planting := true) -> void:
	if history and history.fallen.has(key): return
	if history: lost = history.fallen
	var v := city.plan.volume
	var lot := city.plan.parcels[key]
	var park := lot.kind==History.Plan.NATURE
	_center = Vector3(key.x*V.BAY+HALF,key.y,key.z*V.BAY+HALF)
	basin = Parks.at(v,key)
	if basin>=0:
		_trough(v,key,history!=null)
		return
	var salt := v.sampler._corner((v.x>>8)+key.x-V.SIDE/2,key.y,(v.z>>8)+key.z-V.SIDE/2,V.PERIOD,2913)
	_perimeter(city,key,history,roundi(salt*65535.))
	if not planting: return
	_roads = city.edge_roads
	_works = v.factories
	_grown = city.grown
	_volume = v
	_lots = city.special.get(key,[])
	_key = key
	_rng.seed = roundi(salt*65535.)^82493
	if history:
		var s := history.decks[key].after
		growth = clampf(s.green*1.55,0.,1.)
	elif park:
		# Maintained roof gardens before abandonment, no wild hanging growth.
		growth = lot.light*lot.moisture*.009
	if growth>.06: _plant(park,history!=null,city.street_arms.has(key))


# A trough keeps the underside and the outer walls of the box. The view of the
# park lays the soil, and nothing closes the joint to the next bay of it.
func _trough(v: V,key: Vector3i,aged: bool) -> void:
	var origin := Vector2(key.x,key.z)*V.BAY
	for p in v.deck_outline(key): _append(Vector3(p.x+origin.x,key.y,p.y+origin.y))
	if outline[-1]!=outline[0]: outline.append(outline[0])
	var cell := Parks.cell(v,key,basin)
	for w: Dictionary in Wounds.of(Parks.of(basin),cell) if aged else []:
		if w.kind==Wounds.SINK: continue
		var line := PackedVector2Array()
		for p: Vector2 in w.line: line.append(p-Vector2(cell)*V.BAY+origin)
		if w.kind==Wounds.HOLE: shafts.append(line)
		else: _bite(line)
	var n := outline.size()-1
	for i in n:
		plan.append(Vector2(outline[i].x,outline[i].z))
		vertices.append(outline[i])
	for i in n: vertices.append(outline[i]-UP*DEPTH)
	var lips := {}
	for i in n:
		if not is_torn(i): continue
		# The soil slid out here, so the edge begins at the floor of the trough.
		for j: int in [i,(i+1)%n]:
			if lips.has(j): continue
			lips[j] = vertices.size()
			vertices.append(outline[j]-UP*Parks.DEPTH)
	var cap := Geometry2D.triangulate_polygon(plan)
	if shafts.is_empty(): for i in range(0,cap.size(),3): indices.append_array(PackedInt32Array([cap[i+2]+n,cap[i+1]+n,cap[i]+n]))
	else: _pierce(origin)
	for i in n:
		var j := (i+1)%n
		walls.append(indices.size())
		var side := _face(plan[i]-origin,plan[j]-origin)
		if side>=0 and Parks.at(v,key+Vector3i(V.SIDES[side]))==basin: continue
		if is_torn(i): _quad(lips[i],lips[j],i+n,j+n)
		else: _quad(i,j,i+n,j+n)
	walls.append(indices.size())
	cap_vertices = 2*n


# Puts a torn edge into the side it lies on.
func _bite(line: PackedVector2Array) -> void:
	for i in outline.size()-1:
		var a := Vector2(outline[i].x,outline[i].z)
		var b := Vector2(outline[i+1].x,outline[i+1].z)
		var ends := [line[0],line[-1]]
		if not ends.all(func(p: Vector2) -> bool: return Geometry2D.get_closest_point_to_segment(p,a,b).distance_to(p)<.01): continue
		if a.distance_to(line[-1])<a.distance_to(line[0]): line.reverse()
		var along := (b-a).normalized()
		for k in line.size():
			var p := Vector3(line[k].x,outline[i].y,line[k].y)
			outline.insert(i+1+k,p)
			if k==0 or k==line.size()-1: continue
			_recess[p] = Vector3(-along.y,0.,along.x)
			fractures.append(outline[i+k])
			fractures.append(p)
		broken = true
		out = Vector3(along.y,0.,-along.x)
		return


# The underside round the holes. Bands through the middle of every hole keep
# each piece free of holes of its own.
func _pierce(origin: Vector2) -> void:
	var rest: Array[PackedVector2Array] = [PackedVector2Array()]
	for p in plan: rest[0].append(p-origin)
	for shaft in shafts:
		var hole := PackedVector2Array()
		var middle := Vector2.ZERO
		for p in shaft:
			hole.append(p-origin)
			middle += (p-origin)/shaft.size()
		var next: Array[PackedVector2Array] = []
		for piece in rest:
			for side: float in [-1.,1.]:
				var x := middle.x+side*2000.
				var half := PackedVector2Array([Vector2(middle.x,-2000.),Vector2(x,-2000.),Vector2(x,2000.),Vector2(middle.x,2000.)])
				for part in Geometry2D.intersect_polygons(piece,half): next.append_array(Geometry2D.clip_polygons(part,hole))
		rest = next
	for piece in rest:
		if Geometry2D.is_polygon_clockwise(piece): piece.reverse()
		var first := vertices.size()
		for p in piece: vertices.append(Vector3(p.x+origin.x,_center.y-DEPTH,p.y+origin.y))
		var cap := Geometry2D.triangulate_polygon(piece)
		for i in range(0,cap.size(),3):
			var a := cap[i]
			var b := cap[i+1]
			var c := cap[i+2]
			if (piece[b]-piece[a]).cross(piece[c]-piece[a])<0.:
				var d := b
				b = c
				c = d
			indices.append_array(PackedInt32Array([c+first,b+first,a+first]))


func _free_air(v: V, p: Vector3i) -> bool:
	var cell := v.surrounding_cell(p.x,p.z)
	if cell.environment.is_empty() or cell.shaft or cell.terrain+130.>p.y: return false
	# Do not roof a lower tower, a reserved shaft or a vertical connection.
	for y in cell.floors:
		if y>=p.y: continue
		if p.y-y<460: return false
	return true


func _beam(a: Vector3, b: Vector3, w: float, h: float) -> Transform3D:
	var reference := Vector3.RIGHT if absf((b-a).normalized().y)>.999 else UP
	return Transform3D(Basis.looking_at(b-a,reference)*Basis.from_scale(Vector3(w,h,a.distance_to(b))),(a+b)*.5)


# The drawing owns the uninterrupted beam lines. This bay only receives its
# share of them, then history removes material. A neighbour lost later can
# chip an edge, but never creates a new cantilever or bearing.
func _perimeter(city: City,key: Vector3i,history: History,salt: int) -> void:
	var v := city.plan.volume
	var mask := v.perimeters[key]
	var built := city.street_arms.has(key)
	var bay := Vector2i(key.x,key.z)
	var core := v.corner_core(bay)
	var socket := V.CORNERS.find(core.cell-bay) if core else -1
	var shape := v.outline_at(key)
	partial = v.is_partial(key)
	var base := PackedVector2Array()
	var origin := Vector2(bay*V.BAY)
	for p in shape: base.append(p+origin)
	# Tag each edge with the bay face it lies on. Macro edges have none.
	var count := shape.size()
	var faces := PackedInt32Array()
	for n in count: faces.append(_face(shape[n],shape[(n+1)%count]))
	var apron := -1
	var chips := PackedInt32Array()
	var rank := .72
	for n in count:
		var i := faces[n]
		if i<0:
			diagonal_edges += 1
			chips.append(n)
			continue
		if not (mask & (1<<i)): continue
		var p := key+Vector3i(V.SIDES[i])
		if not v.corner_core(Vector2i(p.x,p.z)): chips.append(n)
		# Small balconies hang from straight outer walls, never from the
		# principal contour or beside a macro edge.
		if partial or v.crosses_wall(key.x,p.x) or v.corner_core(Vector2i(p.x,p.z)) or not _straight(v,key,i): continue
		var value := float(hash(Vector2i(salt+19,i))%1000)*.001
		if value>rank and _free_air(v,p):
			rank = value
			apron = n
	_open_blocks(v,key,salt,base,chips,apron,city,history.decks[key].opening if history else city.plan.parcels[key].opening,history.decks[key].stress if history else 0.)
	if city.sewer:
		for hole in openings: hole.route(city.sewer.exposed(key,hole))
	var chip := -1
	if history and history.decks[key].stress>History.CHIP and not chips.is_empty():
		chip = chips[salt%chips.size()]
	for n in count:
		var i := faces[n]
		var a := Vector3(base[n].x,key.y,base[n].y)
		var b := Vector3(base[(n+1)%count].x,key.y,base[(n+1)%count].y)
		var along := (b-a).normalized() if i<0 else Vector3(V.SIDES[i]).cross(UP)
		var face := UP.cross(along)
		var hinge := a
		if n==socket: a += along*V.Core.RADIUS
		if (n+1)%count==socket: b -= along*V.Core.RADIUS
		if n==socket:
			# Quarter of a 32-sided barrel. Do not close the spiral with
			# either a deck cap or the standard straight perimeter beams.
			for j in V.Core.QUARTER:
				_append(hinge+V.Core.rim_offset(n,j))
		_append(a)
		var open := i<0 or bool(mask & (1<<i))
		var damaged := n==chip or (i>=0 and history!=null and history.fallen.has(key+V.SIDES[i]))
		if damaged and openings.any(func(hole): return hole.edge==n): damaged = false
		# A cut bay is too slender for bites from several directions.
		if damaged and partial and (broken or a.distance_to(b)<90.): damaged = false
		if damaged:
			_rng.seed = hash(Vector2i(salt,17+n))
			var middle := (a+b)*.5 if partial else (hinge+along*HALF)
			_break_edge(middle,face,along,built,a,b,base if partial else PackedVector2Array())
			broken = true
			out = face
		elif n==apron:
			# A projection stays inside its half-diagonal in the empty bay,
			# leaving room for the other three independently generated lips.
			var edge := hinge+along*HALF
			var length := float(76+salt%30)
			var width := 118.-length
			var left := edge-along*minf(118.,edge.distance_to(a)-_seat_clearance(v,a))
			var right := edge+along*minf(118.,edge.distance_to(b)-_seat_clearance(v,b))
			_append(left)
			_append(edge+face*length-along*width)
			_append(edge+face*length+along*width)
			_append(right)
			reach = length
			if not broken: out = face
		elif open and out==Vector3.ZERO:
			out = face
		for hole in openings:
			if hole.edge!=n: continue
			_append(hole.at(0.,0.))
			for q in hole.profile: _append(hole.at(q.x,q.y))
			_append(hole.at(hole.width,0.))
		_append(b)
	if outline[-1]!=outline[0]: outline.append(outline[0])
	_wrap_columns(v,key)
	if history: for hit: History.Strikes.Hit in history.holes.get(key,[]): _blast(origin,hit)
	if history:
		for hit: History.Strikes.Hit in history.pits.get(key,[]):
			var pit := Pit.new(hit,origin)
			if outline.size()>3 and pit.fits(outline) and pits.all(func(other: Pit) -> bool: return other.center.distance_to(pit.center)>Pit.HALF*2.+4.): pits.append(pit)
	_along = out.cross(UP) if out!=Vector3.ZERO else Vector3.RIGHT
	_extrude()


# Counter-clockwise in XZ, starting with the +X,+Z sector. A corner
# can be split between bays in different streaming windows. Assign empty
# quarters to the closest surveyed bay, breaking ties in the same direction.
const QUARTERS := [0,1,3,2]


static func _share(mask: int, quadrant: int) -> int:
	for offset: int in [0,-1,1,2]:
		var n: int = QUARTERS[posmod(quadrant+offset,4)]
		if mask & (1<<n): return n
	return -1


# Keep balcony returns clear of the bearing even when a balcony later falls.
static func _seat_clearance(v: V,p: Vector3) -> float:
	var corner := Vector2i(roundi(p.x/V.BAY),roundi(p.z/V.BAY))
	var post: V.Member = v.posts.get(corner)
	if post and post.stops[-1]==p.y and Vector2(corner*V.BAY)==Vector2(p.x,p.z):
		return Column.bearing_radius(post)+8.
	return 0.


static func _shoulder(post: V.Member, owner: int, y: int) -> PackedVector2Array:
	var q := QUARTERS.find(owner)
	var mask: int = post.loads[y]
	var start := q
	var count := 1
	while count<4 and _share(mask,start-1)==owner:
		start -= 1
		count += 1
	while count<4 and _share(mask,start+count)==owner: count += 1
	var reach := Column.bearing_radius(post)+5.
	# A rounded return around circular shafts, chamfers on the other moulds.
	var arc := [Vector2(1,0),Vector2(.924,.383),Vector2(.707,.707),Vector2(.383,.924)]
	if post.style!=V.ROUND: arc = [Vector2(1,0),Vector2(1,.68),Vector2(.68,1)]
	var shape := PackedVector2Array()
	if count<4: shape.append(Vector2.ZERO)
	for i in range(start,start+count):
		var axis := Vector2.from_angle(i*PI*.5).round()
		for p: Vector2 in arc:
			shape.append((axis*p.x-axis.orthogonal()*p.y)*reach)
	if count<4: shape.append(Vector2.from_angle((start+count)*PI*.5).round()*reach)
	# Cut the lift clearance out of the extension before joining the bay.
	if post.lift_face!=Vector3.ZERO:
		var normal := Vector2(post.lift_face.x,post.lift_face.z)
		var clipped := PackedVector2Array()
		for i in shape.size():
			var a := shape[i-1]
			var b := shape[i]
			var da := a.dot(normal)-post.lift_reach+1.
			var db := b.dot(normal)-post.lift_reach+1.
			if (da>0.)!=(db>0.): clipped.append(a.lerp(b,da/(da-db)))
			if db<=0.: clipped.append(b)
		shape = clipped
	for i in shape.size(): shape[i] = shape[i].snappedf(1./256.)
	return shape


# Like the fracture endpoints, return intersections must lie exactly on the
# original survey line, including when only part of that line survives.
static func _survey_join(p: Vector2,survey: PackedVector2Array,corner: Vector2) -> Vector2:
	var n := survey.find(corner)
	if n<0: return p
	for j: int in [n-1,(n+1)%survey.size()]:
		var edge := survey[j]-corner
		if edge.x==0. or edge.y==0.: continue
		var t := p.dot(edge)/edge.length_squared()
		if t>0. and t<1. and p.distance_squared_to(edge*t)<.000001:
			return edge*snappedf(t,1./512.)
	return p


func _wrap_columns(v: V,key: Vector3i) -> void:
	var bay := Vector2i(key.x,key.z)
	for d in V.CORNERS:
		var post: V.Member = v.posts.get(bay+d)
		if not post or post.stops[-1]!=key.y: continue
		var owner: int = d.x+2*d.y
		var mask: int = post.loads[key.y]
		if mask==15 or not (mask & (1<<owner)): continue
		if not partial and _share(mask,QUARTERS.find(owner)-1)!=owner and _share(mask,QUARTERS.find(owner)+1)!=owner: continue
		var center := Vector2((bay+d)*V.BAY)
		var base := PackedVector2Array()
		for i in outline.size()-1:
			var p := outline[i]
			base.append(Vector2(p.x,p.z)-center)
		var joined := Geometry2D.merge_polygons(base,_shoulder(post,owner,key.y))
		if joined.size()!=1: continue
		var shape := joined[0]
		if Geometry2D.is_polygon_clockwise(shape): shape.reverse()
		var survey := v.outline_at(key) if partial else PackedVector2Array()
		outline.clear()
		for p in shape:
			# Preserve surveyed openings and exact fracture keys through the union.
			var existing := false
			for saved in base:
				if p.distance_squared_to(saved)<.000001:
					p = saved
					existing = true
					break
			if partial and not existing: p = _survey_join(p,survey,Vector2(d*V.BAY))
			var at := p+center
			_append(Vector3(at.x,key.y,at.y))
		_append(outline[0])


static func _face(a: Vector2,b: Vector2) -> int:
	if a.y==0. and b.y==0.: return 0
	if a.x==V.BAY and b.x==V.BAY: return 1
	if a.y==V.BAY and b.y==V.BAY: return 2
	if a.x==0. and b.x==0.: return 3
	return -1


# Both neighbours along the wall continue the same straight face.
func _straight(v: V,key: Vector3i,side: int) -> bool:
	var step: Vector3i = V.SIDES[(side+1)%4]
	for n: Vector3i in [step,-step]:
		var other := v.outline_at(key+n)
		if other.is_empty() or v.is_partial(key+n) or not v.outline_at(key+n+V.SIDES[side]).is_empty(): return false
	return v.outline_at(key+V.SIDES[side]).is_empty()


func _append(p: Vector3) -> void:
	if outline.is_empty() or outline[-1]!=p: outline.append(p)


# Whole blocks along the outer edge stay open from top to bottom. The box
# around them closes on all sides and its trusses run on into the gap. Built-up
# frontage reaches the edge, so only the reserve along a contour has room.
func _open_blocks(v: V,key: Vector3i,salt: int,base: PackedVector2Array,chips: PackedInt32Array,apron: int,city: City,style: int,stress: float) -> void:
	if not city.plan.parcels.has(key): return
	var lot := city.plan.parcels[key]
	if lot.frame==History.Plan.Frame.WHOLE:
		_open_bay(v,key,salt,base,chips,apron,city,style,stress)
		return
	if lot.kind!=History.Plan.RESERVE: return
	var part := lot.frame==History.Plan.Frame.PART
	var rng := RandomNumberGenerator.new()
	for n: int in chips.duplicate():
		if n==apron or not openings.is_empty(): continue
		rng.seed = hash(Vector2i(salt^77291,n))
		if rng.randf()>(.9 if part else .62): continue
		var a := Vector3(base[n].x,key.y,base[n].y)
		var end := base[(n+1)%base.size()]
		var b := Vector3(end.x,key.y,end.y)
		var length := a.distance_to(b)
		if length<150.: continue
		var width := roundf(rng.randf_range(56.,112.)/8.)*8.
		var depth := roundf(rng.randf_range(48.,88.)/4.)*4.
		if part:
			width = length-60.
			depth = 212.
		for attempt in 24 if part else 16:
			# Slide along the edge first, then settle for a smaller block.
			var start := lerpf(34.,length-34.-width,rng.randf())
			var hole := Truss.new(n,a,b,start,width,depth,rng.seed,style)
			hole.lay_out(_form(salt+n*13),false)
			if start>=34. and _clear(v,key,base,hole) and _bridged(city,key,hole):
				if _ruined(salt,stress): hole.lay_out(_form(salt+n*13),true)
				openings.append(hole)
				chips.remove_at(chips.find(n))
				break
			if part:
				# Take the largest block the cut bay can frame.
				if attempt%2: width = maxf(56.,roundf(width*.88/8.)*8.)
				else: depth = maxf(44.,roundf(depth*.84/4.)*4.)
				continue
			if attempt%3!=2: continue
			depth = maxf(44.,depth-8.)
			width = maxf(48.,width-12.)


# Plain blocks stay the most common on small gaps, which fall back to them.
static func _form(salt: int) -> int:
	var pick := posmod(hash(Vector2i(salt,6151)),100)
	for entry: Array in [[14,Truss.Form.BLOCK],[31,Truss.Form.ELL],[46,Truss.Form.TEE],[60,Truss.Form.STEPS],[72,Truss.Form.CHAMFER],[83,Truss.Form.ARC]]:
		if pick<entry[0]: return entry[1]
	return Truss.Form.PATCH


static func _ruined(salt: int,stress: float) -> bool:
	return stress>0. and (stress>.68 or posmod(hash(Vector2i(salt,3391)),100)<26)


# The frame of a whole bay, from its bearings on one side to the side shared
# with the bay it pairs up with. A rim carries walkers round it.
func _open_bay(v: V,key: Vector3i,salt: int,base: PackedVector2Array,chips: PackedInt32Array,apron: int,city: City,style: int,stress: float) -> void:
	if partial or city.street_arms.has(key) or v.corner_core(Vector2i(key.x,key.z)): return
	var side := city.plan.frame_side(key)
	var rim := 30.
	for c in V.CORNERS:
		var post: V.Member = v.posts.get(Vector2i(key.x,key.z)+c)
		if post: rim = maxf(rim,ceilf(Column.bearing_radius(post)+8.))
	for n in base.size():
		var end := base[(n+1)%base.size()]
		if n==apron or _face(base[n]-Vector2(key.x,key.z)*V.BAY,end-Vector2(key.x,key.z)*V.BAY)!=side: continue
		var hole := Truss.new(n,Vector3(base[n].x,key.y,base[n].y),Vector3(end.x,key.y,end.y),rim,V.BAY-rim*2.,V.BAY-rim,salt^77291,style)
		hole.lay_out(_form(salt),false)
		if not _bridged(city,key,hole): return
		if _ruined(salt,stress): hole.lay_out(_form(salt),true)
		var other := key+Vector3i(V.SIDES[side])
		var lot = city.plan.parcels.get(other,city.plan.rim.get(other))
		# The deck across a joint has no parapet of its own.
		hole.fenced = lot!=null and lot.frame!=History.Plan.Frame.WHOLE
		openings.append(hole)
		if n in chips: chips.remove_at(chips.find(n))
		return


# The perimeter road may cross a gap on its own bridge, at its usual distance
# from the edge. A spur or a bend round a column needs solid ground.
func _bridged(city: City,key: Vector3i,hole: Truss) -> bool:
	for u: float in [0.,.25,.5,.75,1.]:
		var p := hole.at(hole.width*u,4.)
		if city.viaducts.landing(key,Vector2(p.x,p.z),hole.width*.125+8.): return false
	for p: Vector3 in city.viaducts.ways.stands(key): if hole.contains(p,RAMP_ROOM): return false
	for s in city.edge_roads.near(key):
		for t: float in [0.,.25,.5,.75,1.]:
			var p: Vector3 = s.a.lerp(s.b,t)
			if not hole.contains(p,s.half+3.): continue
			var w := (p-hole.origin).dot(hole.inward)
			if s.out==Vector3.ZERO or absf(w-city.EdgeRoads.INSET)>.6: return false
			hole.road = true
	return true


# The box keeps a solid rim behind the gap and full bearings on its columns.
func _clear(v: V,key: Vector3i,base: PackedVector2Array,hole: Truss) -> bool:
	# A cut bay may be concave, so follow the whole outline.
	for i in range(1,hole.profile.size()):
		var a := hole.profile[i-1]
		var b := hole.profile[i]
		var n := maxi(1,ceili(a.distance_to(b)/24.))
		for j in n+1:
			var q := a.lerp(b,float(j)/n)
			for off: Vector2 in [Vector2(0.,16.),Vector2(12.,0.),Vector2(-12.,0.)]:
				var p := hole.at(q.x+off.x,q.y+off.y)
				if not Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),base): return false
	for u: float in [-12.,hole.width+12.]:
		var p := hole.at(u,2.)
		if not Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),base): return false
	for c in V.CORNERS:
		var post := (Vector2(key.x,key.z)+Vector2(c))*V.BAY
		var d := Vector3(post.x,key.y,post.y)-hole.origin
		var near := Vector2(d.dot(hole.along),d.dot(hole.inward))
		var room := V.Core.RADIUS+22. if v.cores.has(Vector2i(key.x,key.z)+c) else 44.
		if near.distance_to(near.clamp(Vector2.ZERO,Vector2(hole.width,hole.depth)))>=room: continue
		if Geometry2D.is_point_in_polygon(near,hole.shape): return false
		for i in hole.shape.size():
			if near.distance_to(Geometry2D.get_closest_point_to_segment(near,hole.shape[i-1],hole.shape[i]))<room: return false
	return true


func _break_edge(edge: Vector3,face: Vector3,along: Vector3,built: bool,a: Vector3,b: Vector3,limit: PackedVector2Array) -> void:
	var depth := _rng.randf_range(18.,32. if built else 66.)
	if not openings.is_empty(): depth = minf(depth,12.) # Only a rim is left.
	var offset := _rng.randf_range(-27.,27.)
	var start := maxf(9.-edge.distance_to(a),offset-_rng.randf_range(35.,83.))
	var finish := minf(edge.distance_to(b)-9.,offset+_rng.randf_range(35.,83.))
	# Keep collinear fracture endpoints exactly representable in local
	# metres. Diagonal panel depths use eighths, so 64 divisions fit FP32.
	var oblique := face.x!=0. and face.z!=0.
	var last := a.lerp(b,roundf(32.+start*64./a.distance_to(b))/64.) if oblique else edge+along*start
	_append(last)
	var divisions := _rng.randi_range(6,11)
	for j in range(1,divisions):
		var t := (j+_rng.randf_range(-.34,.34))/divisions
		var delta := depth*_rng.randf_range(.36,1.)*minf(1.,sin(PI*t)*2.2)
		var root := edge+along*lerpf(start,finish,t)
		if not limit.is_empty():
			# Leave two thirds of a slender piece behind every bite.
			for k in 8:
				var probe := root-face*(delta*3.+2.)
				if Geometry2D.is_point_in_polygon(Vector2(probe.x,probe.z),limit): break
				delta *= .6 if k<7 else 0.
			if delta<.5: continue
		var tip := root-face*delta
		_append(tip)
		_recess[tip] = -face
		fractures.append(last)
		fractures.append(tip)
		last = tip
	var end := a.lerp(b,roundf(32.+finish*64./a.distance_to(b))/64.) if oblique else edge+along*finish
	fractures.append(last)
	fractures.append(end)
	_append(end)


func _extrude() -> void:
	# Positive XZ winding faces upwards in Godot. Share the exact triangle
	# indices between the collision mesh, near surface, and skyline page.
	var n := outline.size()-1
	for i in n:
		var p := outline[i]
		plan.append(Vector2(p.x,p.z))
		vertices.append(p)
	for i in n: vertices.append(outline[i]-UP*DEPTH)
	var cap := triangles(plan) if craters else Geometry2D.triangulate_polygon(plan)
	for i in range(0,cap.size(),3):
		var a := cap[i]
		var b := cap[i+1]
		var c := cap[i+2]
		indices.append_array(PackedInt32Array([a,b,c,c+n,b+n,a+n]))
	cap_vertices = vertices.size()
	# A chipped wall is part of the solid. The two ridges inside the cut
	# share endpoints with adjoining faces, without loose floating shards.
	var ridges := {}
	var closed := {} # Both ends of the rim of a hole.
	for i in n:
		var p := outline[i]
		if not _recess.has(p): continue
		if closed.has(p):
			ridges[i] = closed[p]
			continue
		closed[p] = vertices.size()
		var inward: Vector3 = _recess[p]
		ridges[i] = vertices.size()
		vertices.append(p-UP*_rng.randf_range(4.,14.)+inward*_rng.randf_range(.3,3.))
		vertices.append(p-UP*_rng.randf_range(20.,37.)+inward*_rng.randf_range(1.,5.))
	for i in n:
		var j := (i+1)%n
		walls.append(indices.size())
		if is_seam(i): continue
		if not ridges.has(i) and not ridges.has(j):
			_quad(i,j,i+n,j+n)
			continue
		var a: int = ridges.get(i,i)
		var b: int = ridges.get(j,j)
		var c := a+1 if ridges.has(i) else i+n
		var d := b+1 if ridges.has(j) else j+n
		_quad(i,j,a,b)
		_quad(a,b,c,d)
		_quad(c,d,i+n,j+n)
		var along := (outline[j]-outline[i]).normalized()
		var face := UP.cross(along)
		if _rng.randf()<.64:
			var length := outline[i].distance_to(outline[j])
			for k in _rng.randi_range(2,5):
				# Follow the broken ridge, which is neither level nor straight.
				var root := vertices[a].lerp(vertices[b],minf(.5+k*.96/length,.94))-face*2.
				var tip := root+face*_rng.randf_range(4.,10.)-UP*_rng.randf_range(1.,5.)
				bars.append(_beam(root,tip,.28,.28))
				bars.append(_beam(tip,tip-UP*_rng.randf_range(2.,8.)+along*_rng.randf_range(-2.,2.),.28,.28))
	walls.append(indices.size())


# Did this edge break off? Its two ends may still lie on the surveyed line.
func is_torn(i: int) -> bool: return not is_seam(i) and (_recess.has(outline[i]) or _recess.has(outline[(i+1)%(outline.size()-1)]))


func is_seam(i: int) -> bool:
	if craters.is_empty(): return false
	var a := outline[i]
	var b := outline[(i+1)%(outline.size()-1)]
	for crater in craters: if a==crater.seam[0] and b==crater.seam[1] or a==crater.seam[1] and b==crater.seam[0]: return true
	return false


## The hole whose rim this edge belongs to.
func crater_at(i: int) -> Crater:
	for crater in craters:
		if not is_seam(i) and _on_rim(crater,outline[i]) and _on_rim(crater,outline[(i+1)%(outline.size()-1)]): return crater
	return null


static func _on_rim(crater: Crater,p: Vector3) -> bool: return Vector2(p.x,p.z) in crater.ring


# Punches a ragged hole and joins it to the nearest straight edge.
func _blast(origin: Vector2,hit: History.Strikes.Hit) -> void:
	var crater := Crater.new()
	crater.hit = hit
	crater.center = origin+hit.at()
	var n := 26 if hit.radius>30. else 14
	var y := outline[0].y
	var luck := func(i: int) -> float: return (hash(Vector2i(hit.salt,i))&0xffff)/65536.
	for i in n:
		# Against the way of the outline.
		var angle := -(i+lerpf(-.3,.3,luck.call(i)))*TAU/n
		var r := hit.radius*lerpf(.8,1.06,luck.call(i+40))*(1.+.05*sin(angle*3.+hit.salt%6))
		# Eighths of a metre are exact in local metres.
		crater.ring.append(((crater.center+Vector2.from_angle(angle)*r)*8.).round()/8.)
	var best := INF
	var edge := -1
	var from := 0
	var on := Vector2.ZERO
	for i in outline.size()-1:
		var a := outline[i]
		var b := outline[i+1]
		if a.x!=b.x and a.z!=b.z or _recess.has(a) or _recess.has(b) or is_seam(i) or a.distance_to(b)<24.: continue
		var p := Vector2(a.x,a.z)
		var q := Vector2(b.x,b.z)
		for j in n:
			var t := clampf((crater.ring[j]-p).dot(q-p)/(q-p).length_squared(),.05,.95)
			var spot := (p.lerp(q,t)*8.).round()/8.
			if a.x==b.x: spot.x = p.x
			else: spot.y = p.y
			if spot.distance_to(crater.ring[j])>=best: continue
			best = spot.distance_to(crater.ring[j])
			edge = i
			from = j
			on = spot
	if edge<0: return
	# Nothing may lie across the seam or touch the rim.
	var whole := PackedVector2Array()
	for i in outline.size()-1: whole.append(Vector2(outline[i].x,outline[i].z))
	for p in crater.ring: if not Geometry2D.is_point_in_polygon(p,whole): return
	for i in whole.size():
		var a := whole[i]
		var b := whole[(i+1)%whole.size()]
		if i!=edge and Geometry2D.segment_intersects_segment(on,crater.ring[from],a,b)!=null: return
		if Geometry2D.get_closest_point_to_segment(crater.center,a,b).distance_to(crater.center)<hit.radius*1.12+3. and not is_seam(i): return
	var foot := Vector3(on.x,y,on.y)
	var path: Array[Vector3] = [foot]
	for j in n+1:
		var p := crater.ring[(from+j)%n]
		path.append(Vector3(p.x,y,p.y))
	path.append(foot)
	for j in path.size(): outline.insert(edge+1+j,path[j])
	for j in range(1,path.size()-1):
		var way := Vector2(path[j].x,path[j].z)-crater.center
		_recess[path[j]] = Vector3(way.x,0.,way.y).normalized()
		if j>1:
			fractures.append(path[j-1])
			fractures.append(path[j])
	crater.seam = [foot,path[1]]
	craters.append(crater)
	broken = true


## Triangles of a ring that touches itself along a seam.
static func triangles(ring: PackedVector2Array) -> PackedInt32Array:
	var cap := Geometry2D.triangulate_polygon(ring)
	if not cap.is_empty(): return cap
	# Part the two sides of every seam by a hair.
	var apart := ring.duplicate()
	var n := ring.size()
	for i in n:
		var a := ring[posmod(i-1,n)]
		var b := ring[(i+1)%n]
		var twin := false
		for j in n: if j!=i and ring[j]==ring[i]: twin = true
		if not twin: continue
		var into := ((ring[i]-a).normalized().orthogonal()+(b-ring[i]).normalized().orthogonal())
		apart[i] = ring[i]-into.normalized()*.004
	cap = Geometry2D.triangulate_polygon(apart)
	if not cap.is_empty(): return cap
	for i in n: if apart[i]!=ring[i]: apart[i] = ring[i]*2.-apart[i]
	return Geometry2D.triangulate_polygon(apart)


func _quad(a: int,b: int,c: int,d: int) -> void:
	if b!=d: indices.append_array(PackedInt32Array([a,d,b]))
	if a!=c: indices.append_array(PackedInt32Array([a,c,d]))


func hits(origin: Vector3,ray: Vector3) -> float:
	var distance := INF
	for i in range(0,indices.size(),3):
		var p = Geometry3D.ray_intersects_triangle(origin,ray,vertices[indices[i]],vertices[indices[i+1]],vertices[indices[i+2]])
		if p!=null: distance = minf(distance,origin.distance_squared_to(p))
	return distance


# Lanes and houses of an old quarter leave room for trees only along the edge.
func _crowded(p: Vector3) -> bool:
	if not _grown.field_at(_key,Vector2i(1 if p.x>_center.x else -1,1 if p.z>_center.z else -1)): return false
	# And around the foot of a core, where no lane comes.
	var core := _volume.bearing_at(_key)
	if core and Vector2(p.x-core.center.x,p.z-core.center.z).length()<City.Grown.Weave.COLUMN-10.: return false
	for d: Vector2 in [Vector2.RIGHT,Vector2.LEFT,Vector2.DOWN,Vector2.UP]:
		var q := Vector2(p.x,p.z)+d*(City.Grown.Weave.RIM-6.)
		var bay := Vector2i((q/V.BAY).floor())
		if not Geometry2D.is_point_in_polygon(q-Vector2(bay)*V.BAY,_volume.outline_at(Vector3i(bay.x,_key.y,bay.y))): return false
	return true


func _plant(park: bool, wild: bool, built: bool) -> void:
	var face := out if out!=Vector3.ZERO else Vector3.BACK
	# Roots stay on a strip, outside streets, tower access and building footprints.
	var n := ceili(growth*(24 if park else 8))
	for i in n:
		var u := _rng.randf_range(36.,88.)*(_rng.randi_range(0,1)*2-1)
		var root := _center+_along*u
		var edge := INF
		for j in range(1,outline.size()):
			var a := outline[j-1]-root
			var d := outline[j]-outline[j-1]
			var run := d.dot(_along)
			if absf(run)<.001: continue
			var t := -a.dot(_along)/run
			if t<0. or t>1.: continue
			var length := (a+d*t).dot(face)
			if length>0.: edge = minf(edge,length)
		if not is_finite(edge): continue
		var setback := _rng.randf_range(5.,15.) if built or i%3==0 else _rng.randf_range(8.,edge+72.)
		var p := root+face*maxf(94. if built else -80.,edge-setback)
		var h := _rng.randf_range(10.,32.)*(.57+.74*growth)
		var width := h*_rng.randf_range(.58,.87)
		if not Geometry2D.is_point_in_polygon(Vector2(p.x,p.z),plan): continue
		if _roads.hits(_key,Vector2(p.x,p.z),3.): continue
		if pits.any(func(pit: Pit) -> bool: return pit.center.distance_to(Vector2(p.x,p.z))<pit.hit.radius+3.): continue
		if _works.quarter(_key,Vector3i(1 if p.x>_center.x else -1,0,1 if p.z>_center.z else -1)): continue
		if _lots.any(func(lot): return not (park and lot.planted()) and lot.area.has_point(Vector2(p.x,p.z))): continue
		if not _crowded(p):
			trunks.append(Transform3D(Basis.from_scale(Vector3(h*.068,h*.76,h*.068)),p+UP*h*.38))
			crowns.append(Transform3D(Basis(UP,u)*Basis.from_scale(Vector3(width,h*.67,width*.87)),p+UP*h*.79))
		if wild and out!=Vector3.ZERO and _rng.randf()<.84:
			var drop := _rng.randf_range(23.,88.)*(.35+growth*.88)
			var lip := root+face*(edge+.9)+UP*2.
			vines.append(Transform3D(Basis.from_scale(Vector3(width*.85,drop,width*.85)),lip-UP*drop*.45))
