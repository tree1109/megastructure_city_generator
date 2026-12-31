extends RefCounted
## A high-speed car, inside and out, with its solid parts and doors. Its
## middle stands on the rails and -Z looks along the line. What is seen of it
## is made in Blender, see car_model.gd.
const MODEL := preload("res://assets/vehicles/express_train.glb")
const Model := preload("res://scripts/world/view/car_model.gd")
const UP := Vector3.UP
const END := 12.4 # Half length of the body.
const HIGH := 3.92 # Top of the roof.
const FLOOR := 1.1 # As high as a platform.
const DOORS := [-10.9,10.9]
const DOOR := Vector2(1.1,1.96)
const SALOON := 9.86 # From the middle to the walls before the doors.
const ROW := 1.06
const ROWS := 9 # On either side of the middle, all looking away from it.
const SEATS := [.68,1.21] # From the middle of the aisle.
const NOSE := -2.6 # A front car narrows from here
const TIP := -12.6 # to here.
const BOW := -6.35 # Nobody gets further than this.
const VIEW := [Vector2(-.68,-4.9),Vector2(.68,-4.9)] # Seats behind the windscreen.
enum { REAR, MIDDLE, FRONT } # A rear car is a front car turned about.
enum { MATT, METAL, GLOW, GLASS }
const LAMP := "ffe6bd"
const FADING := Vector2(55.,80.) # Metres over which the lamps inside stop being real ones.
const ROUGH := {MATT:.62,METAL:.42,GLASS:.08}
static var _meshes: Dictionary[StringName,Mesh] = {}


## Triangles by finish, flat or with normals of their own.
class Shape:
	var tools := {}

	func _tool(finish: int) -> SurfaceTool:
		if not tools.has(finish):
			tools[finish] = SurfaceTool.new()
			tools[finish].begin(Mesh.PRIMITIVE_TRIANGLES)
		return tools[finish]

	## Corners run clockwise as seen from outside.
	func quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,ink: String,finish := MATT,n := []) -> void:
		var tool := _tool(finish)
		tool.set_color(Color(ink))
		var flat := (c-a).cross(b-a)
		if flat.is_zero_approx(): flat = (d-a).cross(c-a)
		flat = flat.normalized()
		var p := [a,b,c,d]
		for i: int in [0,1,2,0,2,3]:
			tool.set_normal(n[i] if n.size()>0 else flat)
			tool.add_vertex(p[i])

	func box(at: Vector3,size: Vector3,ink: String,finish := MATT,lie := Basis.IDENTITY) -> void:
		var h := size*.5
		for axis in 3:
			for way: float in [-1.,1.]:
				var n := Vector3.ZERO
				n[axis] = way
				var u := Vector3.ZERO
				u[(axis+1)%3] = way
				var v := n.cross(u)
				quad(at+lie*((n-u-v)*h),at+lie*((n-u+v)*h),at+lie*((n+u+v)*h),at+lie*((n+u-v)*h),ink,finish)

	func done(paints: Callable) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		for finish: int in tools:
			tools[finish].set_material(paints.call(finish))
			tools[finish].commit(mesh)
		return mesh


static func _paint(finish: int) -> Material: return Model.paint(finish,ROUGH)


static func _single(name_: String) -> Mesh:
	if _meshes.is_empty(): _meshes = Model.meshes(MODEL,ROUGH,FADING)
	return _meshes[StringName(name_)]


static func _mesh(name_: String,front: bool) -> Mesh: return _single(name_+("_FRONT" if front else "_MIDDLE"))


## What is seen of a middle or a front car: from close by, inside, from some
## hundred metres on and from kilometres away.
static func outside(front: bool) -> Mesh: return _mesh("OUT",front)
static func inside(front: bool) -> Mesh: return _mesh("IN",front)
static func distant(front: bool) -> Mesh: return _mesh("FAR",front)
static func skyline(front: bool) -> Mesh: return _mesh("SKY",front)
static func lamps(front: bool) -> Mesh: return _mesh("LAMPS",front)
## Lamps on the nose, a door on the right with its middle at the origin of the
## car, and what stands on the roof of some cars.
static func beams() -> Mesh: return _single("BEAMS")
static func leaf() -> Mesh: return _single("LEAF")
static func collector() -> Mesh: return _single("COLLECTOR")


## Middles of the doors of a car along Z.
static func doors(front: bool) -> Array: return [DOORS[1]] if front else DOORS


## Places to sit on, in the car. They stand on the floor and look along -Z.
static func seats(front: bool) -> Array[Transform3D]:
	var found: Array[Transform3D] = []
	for way: float in [-1.,1.]:
		for row in ROWS:
			var z := way*(row+.5)*ROW
			if front and z<NOSE+.6: continue
			# Those in a front car all look ahead.
			var turn := Basis.IDENTITY if way<0. or front else Basis(UP,PI)
			for x: float in [-SEATS[1],-SEATS[0],SEATS[0],SEATS[1]]: found.append(Transform3D(turn,Vector3(x,FLOOR,z)))
	if front: for spot: Vector2 in VIEW: found.append(Transform3D(Basis.IDENTITY,Vector3(spot.x,FLOOR,spot.y)))
	return found


# --- Solid parts --------------------------------------------------------------

## Boxes that carry and stop people, [middle, size].
static func solids(front: bool) -> Array:
	var list := []
	var low := BOW if front else -END
	var add := func(at: Vector3,size: Vector3) -> void: list.append([at,size])
	# Down to the rails, which gives somebody on the bridge a sill to climb.
	add.call(Vector3(0,FLOOR*.5,(low-.5+END)*.5 if front else 0.),Vector3(3.4,FLOOR,END-low+(.5 if front else 0.)))
	add.call(Vector3(0,3.62,(low+END)*.5),Vector3(3.,.5,END-low)) # Roof.
	var edges := [low]
	for z: float in doors(front): edges.append_array([z-DOOR.x*.5,z+DOOR.x*.5])
	edges.append(END)
	for x: float in [-1.,1.]:
		for i in range(0,edges.size(),2):
			add.call(Vector3(x*1.64,2.22,(edges[i]+edges[i+1])*.5),Vector3(.12,2.3,edges[i+1]-edges[i]))
		for z: float in doors(front): add.call(Vector3(x*1.6,3.2,z),Vector3(.2,.24,DOOR.x))
		# Seats as one block on either side, so that nobody is caught between them.
		var from := NOSE+.6 if front else -ROWS*ROW
		add.call(Vector3(x*1.17,FLOOR+.56,(from+ROWS*ROW)*.5),Vector3(1.4,1.12,ROWS*ROW-from))
	for way: float in ([1.] if front else [-1.,1.]):
		for x: float in [-1.,1.]:
			add.call(Vector3(x*1.07,2.06,way*(END-.05)),Vector3(1.04,2.,.1))
			add.call(Vector3(x*1.05,2.06,way*SALOON),Vector3(1.1,2.,.1))
			add.call(Vector3(x*.63,2.06,way*(END+.19)),Vector3(.12,2.,.46))
			add.call(Vector3(x*1.63,2.1,way*(END+.17)),Vector3(.1,3.,.34)) # Rubber ring on the outside.
		add.call(Vector3(0,3.2,way*SALOON),Vector3(3.2,.32,.1))
		add.call(Vector3(0,FLOOR-.08,way*(END+.2)),Vector3(1.3,.14,.5))
		add.call(Vector3(0,3.14,way*(END+.19)),Vector3(1.3,.14,.46))
	if front:
		for spot: Vector2 in VIEW:
			add.call(Vector3(spot.x,FLOOR+.24,spot.y+.05),Vector3(.52,.48,.56))
			add.call(Vector3(spot.x,FLOOR+.8,spot.y+.32),Vector3(.5,.72,.14))
		add.call(Vector3(0,2.2,BOW-.2),Vector3(3.2,2.4,.3))
		# The nose, for those outside.
		for part: Array in [[-6.8,-8.4,3.,2.95],[-8.4,-9.8,2.76,2.65],[-9.8,-11.1,2.3,2.3],[-11.1,-12.5,1.44,1.9]]:
			add.call(Vector3(0,(.5+part[3])*.5,(part[0]+part[1])*.5),Vector3(part[2],part[3]-.5,part[0]-part[1]))
	return list
