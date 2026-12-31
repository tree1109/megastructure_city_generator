extends Node3D
## The bridge of the giant freight line along a guideway: two troughs with
## coils in their walls on one deck, girders and piers. Y = 0 is the deck, on
## which people walk. Only what is close to somebody is solid.
const Kit := preload("res://scripts/world/view/freight_kit.gd")
const Guide := preload("res://scripts/world/ring/guideway.gd")
const UP := Vector3.UP
const SPAN := 64.
const HALF := 19. # Half of the deck,
const LANE := 9. # each track from the middle,
const HIGH := 31.5 # and the deck above the ground.
const WALL := Vector2(6.35,2.4) # Inner face of a trough and its height.
const CHUNK := 8 # Spans that are drawn together.
const NEAR := 5 # Solid spans to both sides.
const STONE := "8f938d"
const PALE := "a4a79f"
const DARK := "3f474a"
const COIL := "c9702f"
static var _deck: ArrayMesh
static var _trim: ArrayMesh
static var _bare: ArrayMesh # The same below a platform
static var _between: ArrayMesh # and below two.
static var _leg: ArrayMesh
static var _solids := []
var guide: Guide
var spans := 0
var _bodies := {}
var _under := {} # Spans below a platform. True where there is one on either side.
var _spare: Array[StaticBody3D] = []


func setup(way: Guide,platforms: Array) -> void:
	guide = way
	spans = int(guide.length/SPAN)
	for stretch: Vector2 in platforms:
		for n in range(floori(stretch.x/SPAN),ceili(stretch.y/SPAN)): _under[n] = false
	if not _deck: _shape()
	for first in range(0,spans,CHUNK):
		var places: Array[Transform3D] = []
		var feet: Array[Transform3D] = []
		for n in range(first,mini(spans,first+CHUNK)):
			places.append(pose(n))
			var foot := guide.place(n*SPAN)
			feet.append(Transform3D(Basis(UP,guide.heading(n*SPAN)),foot))
		_row(_deck,places,0.)
		for below: bool in [false,true]:
			var some: Array[Transform3D] = []
			for i in places.size(): if _under.has(first+i)==below: some.append(places[i])
			if not some.is_empty(): _row(_bare if below else _trim,some,1500.)
		_row(_leg,feet,0.)


func pose(n: int) -> Transform3D: return guide.chord((n+.5)*SPAN,SPAN*.5)


func _row(mesh: Mesh,places: Array[Transform3D],reach: float) -> void:
	var row := MultiMeshInstance3D.new()
	row.multimesh = MultiMesh.new()
	row.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	row.multimesh.mesh = mesh
	row.multimesh.instance_count = places.size()
	# Kept small around their own middle, so that ranges are measured from it.
	row.position = places[places.size()/2].origin
	for i in places.size(): row.multimesh.set_instance_transform(i,Transform3D(places[i].basis,places[i].origin-row.position))
	if reach>0.:
		row.visibility_range_end = reach
		row.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(row)


static func _outline(points: Array) -> Array:
	return points.map(func(p: Array) -> Vector2: return Vector2(p[0],p[1]))


static func _shape() -> void:
	var long := SPAN+.02
	var kit := Kit.new()
	kit.box(Vector3(0.,-.5,0.),Vector3(HALF*2.,1.,long),STONE,Kit.CAST,true)
	for side: float in [-1.,1.]:
		var x := side*LANE
		var girder := [Vector2(x-5.2,-1.),Vector2(x+5.2,-1.),Vector2(x+3.4,-5.),Vector2(x-3.4,-5.)]
		kit.loft([[-long*.5,girder],[long*.5,girder]],[STONE,"858981","7c8079","858981"],Kit.CAST,false)
		kit.solids.append([Vector3(x,-3.,0.),Vector3(8.6,4.,long),Basis.IDENTITY])
		for flank: float in [-1.,1.]:
			var wall := x+flank*(WALL.x+.4)
			kit.box(Vector3(wall,WALL.y*.5,0.),Vector3(.8,WALL.y,long),PALE,Kit.CAST,true)
			kit.box(Vector3(x+flank*(WALL.x-.02),1.3,0.),Vector3(.1,1.3,long),COIL,Kit.PAINT)
	kit.box(Vector3(0.,.45,0.),Vector3(2.6,.9,long),PALE,Kit.CAST,true)
	for side: float in [-1.,1.]: kit.box(Vector3(side*(HALF-.15),.6,0.),Vector3(.3,1.2,long),PALE,Kit.CAST)
	# The crosshead leans with the deck. It sits where the span begins.
	var head := [[-HALF+5.,-5.],[HALF-5.,-5.],[HALF-7.6,-9.],[-HALF+7.6,-9.]]
	kit.loft([[SPAN*.5-2.6,_outline(head)],[SPAN*.5+2.6,_outline(head)]],["9da098"],Kit.CAST)
	_solids = kit.solids
	_deck = kit.commit()

	_trim = _fittings([-1.,1.])
	_bare = _fittings([-1.])
	_between = _fittings([])

	var leg := Kit.new()
	var tall := HIGH-7.
	for x: float in [-6.6,6.6]:
		leg.loft([[-2.4,_outline([[x-2.4,-7.],[x+2.4,-7.],[x+2.7,-HIGH],[x-2.7,-HIGH]])],[2.4,_outline([[x-2.4,-7.],[x+2.4,-7.],[x+2.7,-HIGH],[x-2.7,-HIGH]])]],["9da098"],Kit.CAST)
	leg.box(Vector3(0.,-7.-tall*.55,0.),Vector3(9.,2.2,2.6),"9da098",Kit.CAST)
	leg.box(Vector3(0.,-HIGH+.5,0.),Vector3(22.,1.,9.),"868a83",Kit.CAST)
	_leg = leg.commit()


static func _fittings(sides: Array) -> ArrayMesh:
	var long := SPAN+.02
	var trim := Kit.new()
	for side: float in [-1.,1.]:
		var x := side*LANE
		# The seat of the train's wheels, joints of the coils and their boxes.
		for rail: float in [-3.6,3.6]: trim.box(Vector3(x+rail,.03,0.),Vector3(1.1,.06,long),"6d716c",Kit.CAST)
		trim.box(Vector3(x,.04,0.),Vector3(.5,.08,long),DARK,Kit.STEEL)
		for flank: float in [-1.,1.]:
			for n in 16:
				var z := -SPAN*.5+2.+n*4.
				trim.box(Vector3(x+flank*(WALL.x-.06),1.3,z-1.95),Vector3(.12,1.42,.14),DARK,Kit.STEEL)
				if n%2==0: trim.box(Vector3(x+flank*(WALL.x+.4),WALL.y+.08,z),Vector3(.5,.16,1.3),"5c6260",Kit.STEEL)
			trim.box(Vector3(x+flank*(WALL.x+.4),1.2,-SPAN*.5),Vector3(.86,2.42,.3),"6f736d",Kit.CAST)
	for side: float in sides:
		# Handrail over the parapet, a cable tray and lamps along the walks.
		trim.box(Vector3(side*(HALF-.15),1.32,0.),Vector3(.1,.07,long),DARK,Kit.STEEL)
		trim.box(Vector3(side*(HALF-2.5),.16,0.),Vector3(.55,.28,long),"6a6f6b",Kit.STEEL)
		trim.box(Vector3(side*(HALF+.2),-.7,0.),Vector3(.4,.35,long),"5c6260",Kit.STEEL)
		for n in 2:
			var z := -SPAN*.25+n*SPAN*.5
			trim.box(Vector3(side*(HALF-.45),2.9,z),Vector3(.14,3.4,.14),DARK,Kit.STEEL)
			trim.box(Vector3(side*(HALF-1.),4.6,z),Vector3(1.3,.12,.24),DARK,Kit.STEEL)
			trim.box(Vector3(side*(HALF-1.35),4.52,z),Vector3(.5,.06,.2),"ffe2b0",Kit.GLOW)
		trim.box(Vector3(side*(HALF-1.5),-1.6,SPAN*.5-.8),Vector3(.35,1.3,.35),DARK,Kit.STEEL)
	for n in 8: trim.box(Vector3(0.,.93,-SPAN*.5+4.+n*8.),Vector3(2.2,.05,.12),DARK,Kit.STEEL)
	return trim.commit()


## Metres along the line next to a point. `close` is a first guess, or below 0.
func along(p: Vector3,close := -1.) -> float:
	var best := close
	var d := INF
	if best<0. or guide.place(best).distance_to(p)>600.:
		for n in spans+1:
			var away := guide.place(n*SPAN).distance_squared_to(p)
			if away<d:
				d = away
				best = n*SPAN
	for i in 6: best += (p-guide.place(best)).dot(guide.frame(best).basis*Vector3.FORWARD)
	return best


## Makes the bridge solid around these places, metres along it.
func harden(places: Array) -> void:
	var keep := {}
	for s: float in places:
		var middle := floori(s/SPAN)
		for n in range(maxi(0,middle-NEAR),mini(spans,middle+NEAR+1)): keep[n] = true
	for n: int in _bodies.keys():
		if keep.has(n): continue
		_bodies[n].process_mode = Node.PROCESS_MODE_DISABLED
		_spare.append(_bodies[n])
		_bodies.erase(n)
	for n: int in keep:
		if _bodies.has(n): continue
		var body: StaticBody3D
		if _spare.is_empty():
			body = Kit.body(self)
			for one: Array in _solids: Kit.solid(body,one[0],one[1],one[2])
			for side: float in [-1.,1.]: Kit.solid(body,Vector3(side*(HALF-.15),1.,0.),Vector3(.3,2.,SPAN+.02))
			for x: float in [-6.6,6.6]: Kit.solid(body,Vector3(x,-18.,SPAN*.5),Vector3(5.,27.,4.8))
		else: body = _spare.pop_back()
		body.transform = pose(n)
		body.process_mode = Node.PROCESS_MODE_INHERIT
		body.force_update_transform()
		_bodies[n] = body
