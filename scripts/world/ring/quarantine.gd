extends RefCounted
## Sealed districts deep inside the stack. A wall follows the bay lines round a
## group of bays and closes their streets, except at a few checkpoints. The
## buildings inside are ordinary ones. Why they were sealed is not decided, so
## nothing here may hint at a cause. All sites follow from world coordinates.
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Part := preload("res://scripts/world/ring/industrial_yard.gd").Part
const UP := Vector3.UP
const BAY := 256.
const FIELD := 16 # Bays. At most one district per field and storey.
const SHARE := .3
const DEEP := .28 # Less light than any home needs.
const LINE := 126.5 # Wall axis, from the middle of the bay.
const HEIGHT := 18.
const LEAF := 16. # Length of one wall panel.
const GATE := .36 # Share of the streets with a checkpoint.
const STONE := 0
const METAL := 1
const GLASS := 3
const CONCRETE := "85877f"
const DARK := "454b4b"
const STEEL := "56666a"
const YELLOW := "b08c3e"

class Face:
	var side: Vector3i
	var opening := 0. # Half width of the street, or zero without one.
	var gate := false
	var seed_id: int

var faces: Dictionary[Vector3i,Array] = {}
var _road # Not the city: it holds this, and neither would ever be freed.


func _init(city) -> void:
	var plan: Plan = city.plan
	var v := plan.volume
	var road = city.built_networks[city.Net.ROAD]
	_road = road
	for key in plan.parcels:
		if not member(plan,key): continue
		var own: Array[Face] = []
		for d: Vector3i in Plan.Volume.SIDES:
			# Nothing to seal where the deck itself ends.
			if member(plan,key+d) or v.crosses_wall(key.x,key.x+d.x): continue
			if not plan.parcels.has(key+d) and not plan.rim.has(key+d): continue
			var face := Face.new()
			face.side = d
			face.seed_id = hash([road.global_key(key),d,"sealed"])
			if d in city.street_arms.get(key,[]):
				face.opening = road.half_width(key,d)+1.5
				face.gate = posmod(face.seed_id,1000)<GATE*1000.
			own.append(face)
		faces[key] = own


# A single file of bays would be all wall, so each needs company on both axes.
static func member(plan: Plan,key: Vector3i) -> bool:
	if not _suits(plan,key): return false
	return (_suits(plan,key+Vector3i.LEFT) or _suits(plan,key+Vector3i.RIGHT)) and (_suits(plan,key+Vector3i.FORWARD) or _suits(plan,key+Vector3i.BACK))


static func _suits(plan: Plan,key: Vector3i) -> bool:
	var v := plan.volume
	if not zoned(plan,key): return false
	var lot: Plan.Parcel = plan.parcels.get(key,plan.rim.get(key))
	if not lot or lot.kind in [Plan.NATURE,Plan.RESERVE] or lot.light>=DEEP: return false
	return not v.is_partial(key) and not v.factories.holds(key) and not v.corner_core(Vector2i(key.x,key.z))


# Whether a district was meant to stand here. Does not need the bays around it.
static func zoned(plan: Plan,key: Vector3i) -> bool:
	var v := plan.volume
	var i := (v.x>>8)-(Plan.SIDE>>1)+key.x
	var k := (v.z>>8)-(Plan.SIDE>>1)+key.z
	return _zone(v,i>>4,key.y,k>>4).has_point(Vector2i(i&(FIELD-1),k&(FIELD-1)))


# Bays of one field, or an empty rectangle.
static func _zone(v,i: int,y: int,k: int) -> Rect2i:
	var salt := hash(Vector3i(posmod(i,v.PERIOD/FIELD),y,k^v.data.sub_seed(491,256)))
	if posmod(salt,1000)>=SHARE*1000.: return Rect2i()
	var size := Vector2i(3+(salt>>12&1),3+(salt>>13&1))
	return Rect2i(Vector2i(posmod(salt>>14,FIELD-size.x),posmod(salt>>19,FIELD-size.y)),size)


# Wall of one bay. Panels stand only on what is left of the slab.
func standing(key: Vector3i,form,evolved: bool,far: bool) -> Array[Part]:
	var result: Array[Part] = []
	var middle: Vector3 = _road.position(key)
	for face: Face in faces.get(key,[]):
		var made := _wall(face,middle,evolved,far)
		if form.broken: made = made.filter(func(part): return Geometry2D.is_point_in_polygon(Vector2(part.frame.origin.x-face.side.x*4.,part.frame.origin.z-face.side.z*4.),form.plan))
		result.append_array(made)
	return result


# Ground covered by the panels that came down inwards.
func rubble(key: Vector3i) -> Array[Rect2]:
	var result: Array[Rect2] = []
	var middle: Vector3 = _road.position(key)
	for face: Face in faces.get(key,[]):
		for part in _wall(face,middle,true,true):
			if part.size.z!=HEIGHT: continue
			var box := part.frame*AABB(-part.size*.5,part.size)
			result.append(Rect2(box.position.x,box.position.z,box.size.x,box.size.z))
	return result


# Local X runs along the wall, Z points out of the district.
func _wall(face: Face,middle: Vector3,evolved: bool,far: bool) -> Array[Part]:
	var parts: Array[Part] = []
	var out := Vector3(face.side)
	var base := Transform3D(Basis(UP.cross(out),UP,out),middle+out*LINE)
	var add := func(at: Vector3,size: Vector3,ink: String,finish := STONE,solid := true,turn := Basis.IDENTITY) -> void:
		var part := Part.new()
		part.frame = base*Transform3D(turn,at)
		part.size = size
		part.ink = ink
		part.finish = finish
		part.solid = solid
		parts.append(part)
	var rng := RandomNumberGenerator.new()
	rng.seed = face.seed_id
	for side: float in [-1.,1.]:
		var length := BAY*.5-face.opening
		var count := roundi(length/LEAF)
		var wide := length/count
		for n in count:
			var x := side*(face.opening+(n+.5)*wide)
			# A few panels came down, never beside the frame of a street.
			if rng.randf()<.025 and n>0 and evolved:
				add.call(Vector3(x,.9,-HEIGHT*.46),Vector3(wide-.6,1.4,HEIGHT),CONCRETE,STONE,true,Basis(Vector3.RIGHT,.03))
				continue
			add.call(Vector3(x,HEIGHT*.5,0),Vector3(wide-(0. if far else .25),HEIGHT,1.6),CONCRETE if n%3 else "7a7d77")
			if far: continue
			add.call(Vector3(x,2.7,0),Vector3(wide-.25,.9,1.72),YELLOW,METAL,false)
			add.call(Vector3(x+side*wide*.5,HEIGHT*.5+.4,0),Vector3(1.1,HEIGHT+.8,2.4),DARK,METAL)
			add.call(Vector3(x+side*wide*.5,HEIGHT+1.1,.2),Vector3(.14,1.,.14),STEEL,METAL,false)
			for h: float in [.7,1.5]: add.call(Vector3(x,HEIGHT+h,.2),Vector3(wide,.12,.12),STEEL,METAL,false)
	if face.opening==0.:
		if not far: add.call(Vector3(0,HEIGHT*.5+.4,0),Vector3(1.1,HEIGHT+.8,2.4),DARK,METAL)
		return parts
	var w := face.opening
	for side: float in [-1.,1.]: add.call(Vector3(side*w,HEIGHT*.5+1.,0),Vector3(2.4,HEIGHT+2.,3.2),DARK,METAL)
	if not face.gate:
		# Street closed for good: plates above, blocks below on both sides.
		add.call(Vector3(0,HEIGHT*.5,0),Vector3(w*2.-2.,HEIGHT,.8),"6c5a48",METAL)
		if far: return parts
		for h in range(1,4): add.call(Vector3(0,h*HEIGHT/4.,-.55),Vector3(w*2.-2.,.7,.5),STEEL,METAL,false)
		for row in 2:
			for n in floori((w*2.-4.)/3.4)-row: add.call(Vector3(-w+4.+(n+row*.5)*3.4,.8+row*1.6,-2.6),Vector3(3.1,1.6,1.8),CONCRETE,STONE,true,Basis(UP,rng.randf_range(-.04,.04)))
		return parts
	add.call(Vector3(0,HEIGHT+1.,0),Vector3(w*2.,2.4,3.),DARK,METAL)
	var hand := 1. if rng.randf()<.5 else -1.
	# Watch post behind the wall, on the side of the booth.
	var post := Vector3(hand*(w+13.),0,-7.)
	add.call(post+UP*22.,Vector3(8,4.4,8),"6f7774",METAL)
	add.call(post+UP*24.8,Vector3(9.6,1.2,9.6),DARK,METAL)
	for c: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]: add.call(post+Vector3(c.x*3.2,10.,c.y*3.2),Vector3(.8,20,.8),STEEL,METAL)
	if far: return parts
	add.call(post+UP*22.6,Vector3(8.3,1.5,8.3),"26363b",GLASS,false)
	# A leaf of the gate was left half open, one lane still has its barrier.
	add.call(Vector3(-hand*(w*.5+.6),6.5,-2.2),Vector3(w-1.,12.,.7),"6c5a48",METAL)
	add.call(Vector3(hand*(w-3.),1.6,-3.2),Vector3(2.8,3.2,2.8),"8b8c80")
	add.call(Vector3(hand*(w-3.),2.1,-3.2),Vector3(2.9,1.,2.9),"293538",GLASS,false)
	add.call(Vector3(hand*(w-4.6)*.5,1.2,-6.),Vector3(w-5.,.25,.25),YELLOW,METAL,false,Basis(Vector3.BACK,hand*rng.randf_range(.1,.5)))
	for n in 2: add.call(Vector3((n*2-1)*w*.45,.6,-9.-n*6.),Vector3(w*.7,1.2,1.2),CONCRETE)
	# Stores of the guards, still stacked along the wall.
	for n in 3:
		var x := -hand*(w+12.+n*14.5)
		for h in rng.randi_range(1,2): add.call(Vector3(x,1.5+h*2.8,-6.5),Vector3(12.2,2.7,2.6),["6b6f62","6d5244","5b6970"][rng.randi()%3],METAL,true,Basis(UP,rng.randf_range(-.04,.04)))
	for side: float in [-1.,1.]:
		var foot := Vector3(side*(w+3.4),0,-3.4)
		add.call(foot+UP*11.,Vector3(.5,22,.5),STEEL,METAL,false)
		add.call(foot+UP*22.,Vector3(4.4,1.2,.8),"cfc8ae",GLASS,false,Basis(Vector3.RIGHT,.5))
	return parts
