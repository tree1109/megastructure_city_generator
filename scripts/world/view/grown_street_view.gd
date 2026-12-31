extends RefCounted
## Streets and houses of an old quarter, from the part of it that crosses one
## bay. Paving goes into the same mesh as the streets of the plan. Each class of
## road lies a few millimetres above the next smaller one, so that where they
## meet the wider one is seen.
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Houses := preload("res://scripts/world/view/street_infill_view.gd")
const Things := preload("res://scripts/world/ring/grown_life.gd")
const Props := preload("res://scripts/world/view/street_props.gd")
const Trim := preload("res://scripts/world/view/house_trim.gd")
const Raised := preload("res://scripts/world/view/raised_street.gd")
const UP := Vector3.UP
const LIFT := [0.,Paving.TOP,.034,.030,.026,.022]
const INK := {
	Weave.Class.LANE:["4e5858","53595a","4a5355"],
	Weave.Class.ALLEY:["615f57","5a5d5a","686356"],
	Weave.Class.WALK:["6f6a5d","66655d","757062"],
	Weave.Class.PASSAGE:["5f5d55","5f5d55","5f5d55"]
}
const YARD := ["6f695a","6a6760","75695a"] # By use.
const EDGE := Color("938a70")
const DOOR := 4.4 # Half width of the paving in front of a large building.
const CABLE := "2b3032"
const HORN := 4.9 # Height of a loudspeaker on its pole.


static func pave(carpet: Paving, infill: Plan, data: Plan.Space, near: bool) -> void:
	if not infill.grown: return
	carpet.gates(infill.mouths,Transform2D.IDENTITY,true)
	var bay := Rect2(infill._center.x,infill._center.z,0,0).grow(Plan.HALF)
	var whole := infill.whole
	for yard in infill.grown.yards:
		var ring := yard.corners()
		# Over the kerb of its lane.
		for i in [2,3]: ring[i] += yard.front*.6
		_lay(carpet,ring,bay,infill.ground,whole,.02,Color(YARD[yard.use]),Paving.ROAD+Paving.SMALL)
		if near: for side: float in [-1.,0.,1.]: _border(carpet,yard,side,bay if whole else Rect2(),infill.ground)
	for road in infill.grown.roads:
		if road.given: continue
		var rank: int = road.rank
		var lift: float = LIFT[rank]
		var main := rank==Weave.Class.STREET
		var ink := Paving.ASPHALT if main else Color(INK[rank][road.tone])
		var finish := Paving.ROAD if rank<=Weave.Class.ALLEY else Paving.ROAD+Paving.SMALL
		var row := road.line
		var low: Array[PackedVector2Array] = [row] # What lies on the deck.
		var ends: Array[Vector2] = [row[0],row[-1]]
		var raised: bool = not road.climb.is_empty()
		if raised:
			low.clear()
			if road.climb[0].x>.1: low.append(Paving.Graph.between(row,0.,road.climb[0].x)[0])
			if road.tip<1: low.append(Paving.Graph.between(row,road.climb[-1].x,INF)[0])
			if road.tip: ends = [row[0] if road.tip>0 else row[-1]]
			Raised.pave(carpet,road,bay,infill.ground,whole,lift,ink,finish)
		for piece in low:
			if piece.size()<2: continue
			var across := Paving.Graph.sides(piece)
			for i in range(1,piece.size()):
				var a := piece[i-1]
				var b := piece[i]
				_lay(carpet,PackedVector2Array([a-across[i-1]*road.half,b-across[i]*road.half,b+across[i]*road.half,a+across[i-1]*road.half]),bay,infill.ground,whole,lift,ink,finish)
		for p in ends:
			var ring := PackedVector2Array()
			for i in 12: ring.append(p+Vector2.from_angle(TAU*i/12.)*road.half)
			_lay(carpet,ring,bay,infill.ground,whole,lift,ink,finish)
		if not near or raised: continue
		var length := 0.
		for i in range(1,row.size()): length += row[i].distance_to(row[i-1])
		if length-road.clear.x-road.clear.y<2.: continue
		var part := Paving.Graph.between(row,road.clear.x,length-road.clear.y)
		row = part[0]
		if row.size()<2: continue
		for piece in _within(row,bay if whole else Rect2(),infill.ground):
			var off := Paving.Graph.sides(piece)
			if main:
				carpet.along(piece,off,0.,.16,Paving.WHITE,3.,3.)
				for side: float in [-1.,1.]:
					var rim := PackedVector2Array()
					var out := PackedVector2Array()
					for i in piece.size():
						rim.append(piece[i]+off[i]*side*road.half)
						out.append(off[i]*side)
					carpet.kerb(rim,out)
			elif rank<=Weave.Class.ALLEY:
				for side: float in [-1.,1.]: _gutter(carpet,piece,off,side*(road.half-.2),lift+.012)
	_porches(carpet,infill,data)


# A piece of paving, cut where the bay or its deck ends.
static func _lay(carpet: Paving, ring: PackedVector2Array, bay: Rect2, ground: PackedVector2Array, whole: bool, lift: float, ink: Color, finish: int) -> void:
	var area := Weave.bounds(ring)
	if not area.intersects(bay): return
	if whole and bay.encloses(area):
		_ring(carpet,ring,lift,ink,finish)
		return
	for part in Geometry2D.intersect_polygons(ring,ground):
		# A torn edge leaves notches that a fan would bridge.
		var cap := Geometry2D.triangulate_polygon(part)
		for i in range(0,cap.size(),3): _ring(carpet,PackedVector2Array([part[cap[i]],part[cap[i+1]],part[cap[i+2]]]),lift,ink,finish)


static func _ring(carpet: Paving, ring: PackedVector2Array, lift: float, ink: Color, finish: int) -> void:
	# Strips and discs are convex.
	for i in range(2,ring.size()): carpet._flat(ring[0],ring[i-1],ring[i],lift,ink,finish)
	if finish!=Paving.ROAD: for i in range(2,ring.size()): _tread(carpet,ring[0],ring[i-1],ring[i],lift)


static func _tread(carpet: Paving, a: Vector2, b: Vector2, c: Vector2, lift: float) -> void:
	carpet.faces.append_array(PackedVector3Array([carpet._up(a,lift),carpet._up(b,lift),carpet._up(c,lift)]))


static func _gutter(carpet: Paving, row: PackedVector2Array, across: PackedVector2Array, shift: float, lift: float) -> void:
	for i in range(1,row.size()):
		var a := row[i-1]+across[i-1]*(shift-.08)
		var b := row[i]+across[i]*(shift-.08)
		carpet.quad(a,b,b+across[i]*.16,a+across[i-1]*.16,lift,EDGE,Paving.PAINT+Paving.SMALL)


# A course of kerbstones on the three sides away from the lane.
static func _border(carpet: Paving, yard: Weave.Yard, side: float, bay: Rect2, ground: PackedVector2Array) -> void:
	var ring := yard.corners()
	var row := PackedVector2Array([ring[0],ring[1]] if side==0. else ([ring[3],ring[0]] if side<0. else [ring[1],ring[2]]))
	for piece in _within(row,bay,ground): _gutter(carpet,piece,Paving.Graph.sides(piece),0.,.032)


static func _within(row: PackedVector2Array, bay: Rect2, ground: PackedVector2Array) -> Array[PackedVector2Array]:
	if bay.has_area():
		var inside := true
		for p in row: inside = inside and bay.has_point(p)
		if inside: return [row]
	return Geometry2D.intersect_polyline_with_polygon(row,ground)


# The street in front of a large building is gone. Its forecourt still leads
# to whatever passes by now.
static func _porches(carpet: Paving, infill: Plan, data: Plan.Space) -> void:
	var streets: Array = data.history.city.street_arms.get(data.key,[])
	for plot in data.plots:
		var site := plot.site
		var delta := (site.tap-infill._center).normalized().round()
		if Vector3i(delta) in streets: continue
		var a := Vector2(site.entry.x,site.entry.z)
		var b := Vector2(site.tap.x,site.tap.z)
		var way := (b-a).normalized()
		var near := INF
		for road in infill.grown.roads:
			for i in range(1,road.line.size()): near = minf(near,Geometry2D.get_closest_point_to_segment(b,road.line[i-1],road.line[i]).distance_to(b)-road.half)
		var side := way.orthogonal()*DOOR
		_ring(carpet,PackedVector2Array([a-side,b-side,b+side,a+side]),.024,Color("6a6a62"),Paving.ROAD)
		var ring := PackedVector2Array()
		var reach := clampf(near+1.,DOOR,16.)
		for i in 16: ring.append(b+Vector2.from_angle(TAU*i/16.)*reach)
		_ring(carpet,ring,.018,Color("66675f"),Paving.ROAD)


static func draw(target, infill: Plan, near: bool) -> void:
	if not infill.grown: return
	if near: Raised.rails(target,infill)
	for home in infill.homes:
		var foot := home.frame.origin
		var b := home.frame.basis
		if home.base>0.: Raised.plinth(target,home)
		if near and home.row==0:
			Houses.building(target,foot,b,home.size,home.style,home.floors,home.variant,home)
			continue
		var industrial := home.style in [Plan.SHED,Plan.GARAGE,Plan.DEPOT]
		var ink: String = Houses._shed_color(home.style) if industrial else Houses.CONCRETE[home.variant]
		var wall := Houses.facade(home.size,home.style)
		var hull: int = target.geometry.size()
		target._box(foot+UP*home.size.y*.5,home.size,ink,false,false,b,target.Finish.FACADE if wall else target.Finish.STEEL,wall)
		target.outline_from(hull)
		if near:
			var body: CollisionShape3D = target._collider(foot+UP*home.size.y*.5,home.size,b)
			if home.enters(): target.veil(home,hull,body)
		Trim.draw(target,foot,b,Houses.roof_bodies(home.size,home.style,home.variant),near)
		if near: _back(target,home,infill)
	if not near: return
	var first: int = target.surfaces.size()
	Props.draw_props(target,Things.new(infill,target.layout.deck.history,target.present,target.layout.deck.plots).props)
	target.close_from(first)
	for tree in infill.courts:
		var foot := Vector3(tree.x,infill._center.y,tree.z)
		target._box(foot+UP*tree.y*.4,Vector3(.24,tree.y*.8,.24),"5b4d40",true,false,Basis(UP,tree.x))
		target._crown(Transform3D(Basis(UP,tree.z).scaled(Vector3(3.6,2.8,3.6)*tree.y/6.),foot+UP*(tree.y*.8+.6)))
	target.fit(_poles.bind(infill))


# The few things on a house nobody sees from the street.
static func _back(target, home: Plan.Home, infill: Plan) -> void:
	var foot := home.frame.origin
	var b := home.frame.basis
	var face := foot+b.z*home.size.z*.5
	var first: int = target.surfaces.size()
	var n := posmod(home.name>>4,997)
	var right := n&1 or home.enters()
	if home.enters(): Houses.way_in(target,home)
	else: target._box(face+b.x*home.size.x*(.22 if right else -.22)+UP*1.05,Vector3(1.,2.1,.1),["5a4a3c","46545a","6a5b4a"][n%3],false,false,b,target.Finish.STEEL)
	if n%4==0: target._box(foot+b.x*home.size.x*.2+UP*(home.size.y+.75),Vector3(1.3,1.3,1.3),"7c8788",false,false,b,target.Finish.STEEL)
	var shed := face+b.x*home.size.x*(-.2 if right else .2)+b.z*.55+UP*2.45
	if n%5<2 and _apart(shed,b,Vector2(home.size.x*.2,.5),home,infill): target._box(shed,Vector3(home.size.x*.42,.07,1.2),["7d5a43","56666c","8a8170"][n%3],false,false,b*Basis(Vector3.RIGHT,.14),target.Finish.STEEL)
	if n%3==0 and home.turn!=1: target._box(foot+b.x*(home.size.x*.5+.18)+UP*2.4,Vector3(.34,.6,.86),"a2a69d",false,false,b,target.Finish.STEEL)
	target.close_from(first)


# Whether this would not stick into the house behind.
static func _apart(at: Vector3, b: Basis, half: Vector2, home: Plan.Home, infill: Plan) -> bool:
	var ring := Weave.box(Vector2(at.x,at.z),Vector2(b.x.x,b.x.z),half)
	var area := Weave.bounds(ring)
	for other in infill.homes:
		if other!=home and other.area.intersects(area) and not Geometry2D.intersect_polygons(ring,other.corners()).is_empty(): return false
	return true


# --- Wires ----------------------------------------------------------------

static func _poles(target, infill: Plan) -> void:
	var y := infill._center.y
	var drops := {}
	for home in infill.homes:
		if home.row or home.floors<2: continue
		var front := home.frame*Vector3(0,0,home.size.z*.5)
		var best: Weave.Pole
		var near := 17.*17.
		for pole in infill.poles:
			var d := pole.at.distance_squared_to(Vector2(front.x,front.z))
			if d<near:
				near = d
				best = pole
		if best: drops[home] = best
	for pole in infill.poles:
		var foot := Vector3(pole.at.x,y+pole.base,pole.at.y)
		var out := Vector3(pole.out.x,0,pole.out.y)
		var b := Basis(UP.cross(out),UP,out)*Basis(Vector3.RIGHT,.012*(posmod(pole.name,7)-3)) if target.present else Basis(UP.cross(out),UP,out)
		target._box(foot+b.y*pole.tall*.5,Vector3(.24,pole.tall,.24),"4a4038",true,false,b)
		var top := foot+b.y*pole.tall
		target._box(top-b.y*.55,Vector3(.12,.13,1.7),"4a4038",false,false,b)
		target._box(top-b.y*1.25,Vector3(.1,.1,1.1),"4a4038",false,false,b)
		var h := posmod(pole.name>>6,97)
		if h%3==0: target._box(top-b.y*1.7+b.z*.42,Vector3(.62,.95,.55),"6e7774",false,false,b,target.Finish.STEEL)
		# A lamp over the lane, and what people nailed to the pole.
		if h%2==0:
			target.trim(top-b.y*2.1-b.z*.7,Vector3(.06,.06,1.4),CABLE,b,target.Finish.STEEL)
			target._box(top-b.y*2.16-b.z*1.45,Vector3(.24,.12,.5),"8b9290",false,false,b,target.Finish.STEEL)
		if _loud(pole): horns(target,foot+b.y*HORN,-out)
		if h%5<2: target.trim(foot+b.y*1.7-b.z*.14,Vector3(.3,.42,.02),["b7ad92","8c4c3b","6f7d86"][h%3],b,0)
		if not pole.next.is_finite(): continue
		var goal := Vector3(pole.next.x,y+pole.beyond,pole.next.y)
		if infill.loose.has(pole):
			# Torn off. What is left hangs down to the kerb.
			var way := (goal-top)*Vector3(1,0,1)
			_span(target,top-b.y*.5,foot+way.normalized()*1.6+UP*.05,.12,3)
			continue
		for k: float in [-.75,.75]: _span(target,top+b.z*k-b.y*.47,goal+out*k-UP*.47,.035,5)
		_span(target,top-b.y*1.2+b.z*.4,goal-UP*1.2+out*.4,.055,5)
		_span(target,top-b.y*1.2-b.z*.4,goal-UP*1.2-out*.4,.045,5)
	for home: Plan.Home in drops:
		var pole: Weave.Pole = drops[home]
		var side := .34 if home.name&1 else -.34
		var hook := home.frame*Vector3(side*home.size.x,minf(home.size.y-.4,6.2),home.size.z*.5+.05)
		if hook.distance_to(Vector3(pole.at.x,hook.y,pole.at.y))>2.: _span(target,Vector3(pole.at.x,y+pole.base+pole.tall-1.3,pole.at.y),hook,.05,4)


# Every ninth pole carries the horns of the street loudspeakers.
static func _loud(pole: Weave.Pole) -> bool:
	return posmod(pole.name>>14,9)==0


static func speakers(infill: Plan) -> PackedVector3Array:
	var result := PackedVector3Array()
	for pole in infill.poles:
		if _loud(pole): result.append(Vector3(pole.at.x,infill._center.y+pole.base+HORN,pole.at.y))
	return result


# Two of them, turned to both sides of the street.
static func horns(target, at: Vector3, normal: Vector3) -> void:
	var side := UP.cross(normal)
	for k: float in [-1.,1.]:
		var way := (normal+side*k*1.6).normalized()
		var b := Basis(UP.cross(way),UP,way)
		target._box(at+way*.2,Vector3(.15,.15,.26),"5d625c",false,false,b,target.Finish.STEEL)
		for i in 3: target._box(at+way*(.37+i*.12),Vector3(.2+i*.13,.17+i*.1,.12),"a8a28c",false,false,b,target.Finish.STEEL)
		target._box(at+way*.678,Vector3(.36,.27,.02),"2b2e2c",false,false,b,target.Finish.STEEL)


static func _span(target, a: Vector3, b: Vector3, sag: float, steps: int) -> void:
	var length := a.distance_to(b)
	var last := a
	for i in range(1,steps+1):
		var t := float(i)/steps
		var p := a.lerp(b,t)-UP*4.*t*(1.-t)*length*sag
		var way := (p-last).normalized()
		var side := UP.cross(way).normalized()
		target.trim((p+last)*.5,Vector3(.032,.032,p.distance_to(last)+.01),CABLE,Basis(side,way.cross(side),way),0)
		last = p
