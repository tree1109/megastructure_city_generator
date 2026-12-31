extends RefCounted
## Draws the places that back_lots.gd found room for. All of them are lit from
## behind or from the side, and each asks for one thing only: to go sideways, to
## push through cloth, to climb, to balance, or to get up a slope.
##
## Everything is laid out in the frame of the lot: Z leads from the street to
## what is behind the houses, X lies across.
const Lots := preload("res://scripts/world/ring/back_lots.gd")
const Life := preload("res://scripts/world/view/back_way_life.gd")
const Loose := preload("res://scripts/world/view/loose_view.gd")
const Sheet := preload("res://scripts/world/view/deck_surface_batch.gd")
const UP := Vector3.UP
const NARROW := .64 # What is left between the casings. See motion/squeeze.gd.
const TIGHT := 3. # Metres of it. She needs about three seconds.
const STACKS := [1.15,1.5,2.] # Heights to climb, the last one with a jump.
const FLOOR := 1.9 # Of the torn house. A fall from it harms nobody.
const MOUTH := 3. # Of a vent, metres behind the middle of its lot.
const PALE := "b3b2a6"
const CONCRETE := "8a8d86"
const RUST := "7a4a31"
const DARK := "3c4345"
const LAMP := "ffcf8a"
const SOIL := "655a4c"
const CRATE := ["8a7355","7c6549","94805f"]
const DRESS := ["8f4a3e","6c7f86","b79a5e","8d8a80","55707a"] # Of the cloths.
const TINS := ["b9c4c0","d8b48a","c9968a"]
# Slopes of a heap, by side: toward the street, away from it, right and left.
const SIDES := [22.,47.,35.,58.]


static func draw(target,lot: Lots.Lot,height: float,life: Life,loose: Loose) -> void:
	var t := lot.frame(height)
	var rng := RandomNumberGenerator.new()
	rng.seed = lot.name
	match lot.kind:
		Lots.SQUEEZE: _squeeze(target,t,lot.half,life,loose,rng)
		Lots.CURTAIN: _curtain(target,t,lot.half,life,loose,rng)
		Lots.CLIMB: _climb(target,t,lot.half,life,loose,rng)
		Lots.GIRDER: _girder(target,t,life,loose,rng)
		Lots.HEAP: heap(target,t,3.2,Vector2(1.8,2.2),life,loose,rng)
		Lots.VENT: _vent(target,t,life,loose,rng)
		Lots.GLASS: load("res://scripts/world/view/shopfront_view.gd").draw(target,t,life,loose,rng)


## Adds what moves in some places of one storey, once all of them are laid out.
static func settle(target,life: Life,loose: Loose) -> void:
	var wear: Color = target.weather
	wear.r = target.Finish.STEEL+target.CLOSE_DETAIL
	for part: Node3D in [life,loose]: target.add_child(part)
	life.flush(target.surfaces_material,Color(target.Finish.STONE+target.CLOSE_DETAIL,wear.g,wear.b,wear.a))
	loose.flush(target.surfaces_material,wear)


# --- Parts ----------------------------------------------------------------

static func _box(target,t: Transform3D,at: Vector3,size: Vector3,ink: String,finish := 0,solid := false,turn := Basis.IDENTITY) -> void:
	target._box(t*at,size,ink,solid,false,t.basis*turn,finish)


static func _glow(target,t: Transform3D,at: Vector3,size: Vector3,ink := LAMP) -> void:
	target._box(t*at,size,ink,false,true,t.basis)


static func block(size: Vector3) -> BoxShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	return shape


## A slab whose top runs from one point to another. With a mark, feet take it for
## a slope and not for stairs. See motion/slope.gd.
static func slope(target,t: Transform3D,a: Vector3,b: Vector3,wide: float,thick: float,ink: String,holds := true) -> void:
	var way := (b-a).normalized()
	var over := UP.slide(way).normalized()
	var turn := Basis(over.cross(way),over,way)
	var at := (a+b)*.5-over*thick*.5
	var size := Vector3(wide,thick,a.distance_to(b))
	_box(target,t,at,size,ink,target.Finish.STONE,false,turn)
	if holds: target.hold(&"concrete",block(size),t*Transform3D(turn,at))


static func crate(target,t: Transform3D,foot: Vector3,size: Vector3,n: int,holds := true) -> void:
	var ink: String = CRATE[posmod(n,3)]
	_box(target,t,foot+UP*size.y*.5,size-Vector3(.04,.02,.04),ink)
	if target.detail!=target.Detail.NEAR: return
	if holds: target.hold(&"wood",block(size),t*Transform3D(Basis.IDENTITY,foot+UP*size.y*.5))
	var first: int = target.surfaces.size()
	var dark := Color(ink).darkened(.28).to_html(false)
	for y: float in [.07,size.y-.07]: _box(target,t,foot+UP*y,Vector3(size.x,.1,size.z),dark)
	for x: float in [-1.,1.]: for z: float in [-1.,1.]: _box(target,t,foot+Vector3(x*(size.x*.5-.05),size.y*.5,z*(size.z*.5-.05)),Vector3(.1,size.y,.1),dark)
	target.close_from(first)


# On the wall at `x`, throwing its light into the gap.
static func _wall_lamp(target,t: Transform3D,x: float,y: float,z: float) -> void:
	var out := -signf(x)
	_box(target,t,Vector3(x+out*.05,y,z),Vector3(.1,.16,.3),DARK,target.Finish.STEEL)
	_glow(target,t,Vector3(x+out*.17,y-.03,z),Vector3(.14,.2,.14))
	target.lamps.append(t*Vector3(x+out*.42,y-.12,z))


## A flood lamp on three legs and the light from it.
static func flood(target,t: Transform3D,at: Vector3,toward: Vector3,angle: float,energy: float,life: Life) -> void:
	var first: int = target.surfaces.size()
	var way := (t.basis*toward).normalized()
	var from := t*at
	var b := Basis.looking_at(-way,UP)
	target._box(from-b.z*.10,Vector3(.36,.26,.14),"b9852f",false,false,b,target.Finish.STEEL)
	target._box(from-b.z*.02,Vector3(.30,.20,.02),"ffe2b0",false,true,b)
	for i in 3:
		var out := Vector3.FORWARD.rotated(UP,i*TAU/3.)*(.12+at.y*.16)
		target._span(from-b.z*.1-UP*.1,from-b.z*.1+out-UP*at.y,.025,.025,DARK)
	target.close_from(first)
	life.lamp(from+way*.12,way,30.,angle,energy)


static func line(target,t: Transform3D,a: Vector3,b: Vector3) -> void:
	var first: int = target.surfaces.size()
	target._span(t*a,t*b,.03,.03,DARK)
	target.close_from(first)


static func _tin(loose: Loose,t: Transform3D,at: Vector3,turn: float,n: int) -> void:
	var lies := n%3>0
	loose.add(Loose.CAN,t*Transform3D(Basis(UP,turn)*(Basis(Vector3.BACK,PI*.5) if lies else Basis.IDENTITY),at+UP*(.038 if lies else 0.)),Color(TINS[n%3]),not lies)


# --- Between two houses ---------------------------------------------------

# Casings on both walls leave just enough for somebody sideways.
static func _squeeze(target,t: Transform3D,half: Vector2,life: Life,loose: Loose,rng: RandomNumberGenerator) -> void:
	var steel: int = target.Finish.STEEL
	var thick := half.y-NARROW*.5
	var z := clampf(-half.x*.25,-half.x+TIGHT*.5+.6,half.x-TIGHT*.5-.6)
	for side: float in [-1.,1.]:
		var tall := 2.3 if side>0. else 2.05
		_box(target,t,Vector3(side*(half.y-thick*.5),tall*.5,z),Vector3(thick,tall,TIGHT),"5f6d6c" if side>0. else "6d6256",steel,true)
	if not life: return
	var first: int = target.surfaces.size()
	for side: float in [-1.,1.]:
		for i in 3: _box(target,t,Vector3(side*(NARROW*.5+.004),1.05,z+(i-1)*TIGHT*.32),Vector3(.012,1.5,.03),DARK,steel)
		line(target,t,Vector3(side*(half.y-.06),2.62,-half.x+.3),Vector3(side*(half.y-.06),2.62,half.x-.3))
	# One at her back, one that waits behind.
	_wall_lamp(target,t,half.y,2.62,maxf(z-TIGHT*.5-.7,-half.x+.3))
	_wall_lamp(target,t,-half.y,2.62,minf(z+TIGHT*.5+1.4,half.x-.4))
	target.close_from(first)
	for i in rng.randi_range(3,6): _tin(loose,t,Vector3(rng.randf_range(-.32,.32),0.,z+TIGHT*.5+.5+i*.5),rng.randf()*TAU,i)
	loose.add(Loose.CARTON,t*Transform3D(Basis(UP,rng.randf_range(-.5,.5)),Vector3(-half.y+.4,0.,half.x+.7)))


# Strips across the whole way, and washing on a line behind them.
static func _curtain(target,t: Transform3D,half: Vector2,life: Life,loose: Loose,rng: RandomNumberGenerator) -> void:
	if not life: return
	var first: int = target.surfaces.size()
	var side := t.basis.x
	var wide := half.y*2.
	var z := -half.x*.1
	line(target,t,Vector3(-half.y,2.75,z),Vector3(half.y,2.75,z))
	var count := floori((wide-.1)/.42)
	var ink := rng.randi()%5
	for i in count:
		var x := (i-(count-1)*.5)*.42
		life.cloth(t*Vector3(x,2.72,z),side,.40,1.75+.12*(i*7%3),Vector2(half.y+x,half.y-x),Color(DRESS[(ink+i*3)%5]))
	var back := minf(z+2.6,half.x-.6)
	line(target,t,Vector3(-half.y,2.95,back),Vector3(half.y,2.95,back))
	var sheets := maxi(1,floori((wide-.3)/1.3))
	for i in sheets:
		var x := (i-(sheets-1)*.5)*1.3
		life.cloth(t*Vector3(x,2.92,back),side,minf(1.05,wide-.5),1.45+.15*(i%2),Vector2(half.y+x,half.y-x),Color(DRESS[(ink+i*2+1)%5]))
	# Low at the side, so that she goes ahead of herself on the cloth.
	var foot := Vector3(-half.y+.38,.55,maxf(z-4.6,-half.x+.4))
	flood(target,t,foot,Vector3(half.y*.25,1.35,z)-foot,44.,4.,life)
	target.close_from(first)
	for i in rng.randi_range(4,7): _tin(loose,t,Vector3(rng.randf_range(-half.y+.3,half.y-.3),0.,z+.6+i*.45),rng.randf()*TAU,i)
	loose.add(Loose.OPEN,t*Transform3D(Basis(UP,rng.randf()),Vector3(half.y-.4,0.,z+1.3)))


# Somebody piled up what he had, to keep others out.
static func _climb(target,t: Transform3D,half: Vector2,life: Life,loose: Loose,rng: RandomNumberGenerator) -> void:
	var high: float = STACKS[rng.randi()%STACKS.size()]
	var deep := rng.randf_range(1.5,1.9)
	var z := -half.x*.15
	var wide := half.y*2.-.04
	var count := maxi(1,roundi(wide/1.3))
	# One body for all of it, without joints to catch a hand.
	target.hold(&"wood",block(Vector3(wide,high,deep)),t*Transform3D(Basis.IDENTITY,Vector3(0.,high*.5,z)))
	for row in (1 if high<1.3 else 2):
		var tall := high if high<1.3 else high*.5
		for i in count: crate(target,t,Vector3((i-(count-1)*.5)*wide/count,tall*row,z),Vector3(wide/count,tall,deep),i+row,false)
	# The way back up is a step lower.
	var step := wide if wide<2.2 else 1.1
	if high>1.3: crate(target,t,Vector3((wide-step)*.5,0.,z+deep*.5+.48),Vector3(step,high-.85,.92),2)
	if not life: return
	var first: int = target.surfaces.size()
	_wall_lamp(target,t,-half.y,high+1.75,minf(z+deep*.5+1.,half.x-.3))
	_wall_lamp(target,t,half.y,2.5,maxf(z-deep*.5-1.5,-half.x+.3))
	target.close_from(first)
	for i in 2: _tin(loose,t,Vector3(-wide*.3+i*.22,high,z+.1+i*.3),i*1.3,i*3)
	loose.add(Loose.CARTON,t*Transform3D(Basis(UP,.3),Vector3(-half.y+.45,0.,z+deep*.5+1.7)))


# --- On open ground -------------------------------------------------------

# What is left of a house: a wall, and its raised floor in two pieces. Somebody
# laid a girder from one to the other, and her shadow crosses with her.
static func _girder(target,t: Transform3D,life: Life,loose: Loose,rng: RandomNumberGenerator) -> void:
	var stone: int = target.Finish.STONE
	var steel: int = target.Finish.STEEL
	for end: float in [-1.,1.]:
		_box(target,t,Vector3(-1.4,FLOOR*.5,end*4.6),Vector3(3.6,FLOOR,2.9),CONCRETE,stone,true)
		_box(target,t,Vector3(-1.4,FLOOR+.012,end*4.6),Vector3(3.6,.03,2.9),"9b9a8f",stone)
	# Too high to get on from the floor.
	for part: Array in [[-4.9,2.3,3.1],[-2.5,2.5,4.3],[.1,2.7,4.9],[2.55,2.2,4.5],[4.85,2.4,3.2]]:
		_box(target,t,Vector3(-3.35,part[2]*.5,part[0]),Vector3(.28,part[2],part[1]),PALE,stone,true)
	# One slab slid off and leads up. At the other end one climbs, or jumps down.
	slope(target,t,Vector3(3.95,-.03,-4.6),Vector3(.36,FLOOR+.02,-4.6),2.5,.24,"8b8c82")
	crate(target,t,Vector3(1.02,0.,4.3),Vector3(1.1,.95,1.2),1)
	# Let into both pieces, or its end would stop a foot.
	var beam := Vector3(.05,FLOOR-.10,0.)
	_box(target,t,beam+UP*.135,Vector3(.34,.03,7.7),RUST,steel)
	_box(target,t,beam+UP*.0,Vector3(.05,.24,6.3),"5b3a29",steel)
	_box(target,t,beam+UP*-.12,Vector3(.34,.03,6.2),RUST,steel)
	target.hold(&"metal",block(Vector3(.34,.27,7.7)),t*Transform3D(Basis.IDENTITY,beam+UP*.015))
	for i in 9:
		var size := rng.randf_range(.25,.7)
		_box(target,t,Vector3(rng.randf_range(-3.,-1.9),size*.18,rng.randf_range(-2.6,2.6)),Vector3(size,size*.55,size*.8),[CONCRETE,PALE,"6f736e"][i%3],stone,false,Basis.from_euler(Vector3(rng.randf_range(-.4,.4),rng.randf()*TAU,rng.randf_range(-.3,.3))))
	if not life: return
	var first: int = target.surfaces.size()
	# Steel that still sticks out where the floor broke.
	for i in 14:
		var end := 1. if i%2 else -1.
		_box(target,t,Vector3(rng.randf_range(-3.,.2),FLOOR-rng.randf_range(.1,.3),end*(3.15-rng.randf_range(.1,.4))),Vector3(.022,.022,rng.randf_range(.4,.9)),RUST,steel,false,Basis.from_euler(Vector3(rng.randf_range(-.5,.3),rng.randf_range(-.4,.4),0.)))
	_box(target,t,Vector3(-3.19,FLOOR+.02,0.),Vector3(.05,.22,11.4),"8f8e84",stone)
	flood(target,t,Vector3(3.9,1.75,-1.4),Vector3(-7.2,.95,1.7),50.,1.6,life)
	_glow(target,t,Vector3(-3.1,.9,2.4),Vector3(.14,.2,.14),"ffd9a0")
	target.lamps.append(t*Vector3(-2.8,.8,2.2))
	target.close_from(first)
	life.girder(t*(beam+UP*.15),t.basis.z,3.2)
	loose.add(Loose.CONE,t*Transform3D(Basis(UP,.4),Vector3(2.2,0.,-2.6)))
	loose.add(Loose.CARTON,t*Transform3D(Basis(UP,-.3),Vector3(-2.3,FLOOR+.03,4.9)))
	for i in 4: _tin(loose,t,Vector3(-.9+i*.34,0. if i<3 else FLOOR+.03,-.8+i*.4 if i<3 else 4.4),i*1.9,i)


## Spoil that somebody dug out and never took away, as steep on each side as
## what it was tipped from. `top` is what is level up there.
static func heap(target,t: Transform3D,high: float,top: Vector2,life: Life,loose: Loose,rng: RandomNumberGenerator) -> void:
	var run := SIDES.map(func(angle: float) -> float: return high/tan(deg_to_rad(angle)))
	# Its foot fills the lot evenly.
	var mid := Vector3((run[3]-run[2])*.5,0.,(run[0]-run[1])*.5)
	var foot := PackedVector3Array()
	var head := PackedVector3Array()
	for i in 4:
		# Corners between the sides, cut off in one plane from foot to head.
		var sx := -1. if i in [0,3] else 1.
		var sz := -1. if i<2 else 1.
		var h := mid+Vector3(sx*top.x*.5,high,sz*top.y*.5)
		var f := Vector3(h.x+sx*run[2 if sx>0. else 3],0.,h.z+sz*run[0 if sz<0. else 1])
		var cut := [Vector3(-sx*rng.randf_range(.4,.7),0.,0.),Vector3(0.,0.,-sz*rng.randf_range(.4,.7))]
		if i%2==0: cut.reverse()
		for one: Vector3 in cut:
			foot.append(f+one*high)
			head.append(h+one*.8)
	var hull := ConvexPolygonShape3D.new()
	var points := foot+head
	for p in foot: points.append(p-UP*.3)
	hull.points = points
	target.hold(&"soil",hull,t)
	var skin := Sheet.new()
	var rim: Array[Vector3] = []
	for i in 8: _face(skin,t,[foot[i],foot[(i+1)%8],head[(i+1)%8],head[i]],rim,rng,target.weather)
	var peak := t*(mid+UP*(high+.03))
	for i in rim.size(): _facet(skin,rim[i-1],rim[i],peak,rng,target.weather)
	# What slid down to its foot lies flat.
	for i in 8:
		var out := UP.cross(foot[(i+1)%8]-foot[i]).normalized()
		var parts := maxi(1,roundi(foot[i].distance_to(foot[(i+1)%8])/1.4))
		for k in parts:
			var ends := [foot[i].lerp(foot[(i+1)%8],float(k)/parts)-out*.12,foot[i].lerp(foot[(i+1)%8],float(k+1)/parts)-out*.12]
			var tip: Vector3 = (ends[0] as Vector3).lerp(ends[1],rng.randf_range(.1,.9))+out*rng.randf_range(.4,1.1)
			_facet(skin,t*(ends[0]+UP*.09),t*(ends[1]+UP*.09),t*(tip+UP*.012),rng,target.weather)
	var node := MeshInstance3D.new()
	node.mesh = skin.build()
	node.material_override = target.surfaces_material
	target.add_child(node)
	# Clods and stones that rolled further.
	for i in 22:
		var k := i%8
		var out := UP.cross(foot[(k+1)%8]-foot[k]).normalized()
		var at := foot[k].lerp(foot[(k+1)%8],rng.randf_range(.05,.95))
		var size := rng.randf_range(.12,.42)
		_box(target,t,at+out*rng.randf_range(.1,.9)+UP*size*.12,Vector3(size,size*.6,size*.85),["675c4e","544a3f","85857c"][i%3],target.Finish.STONE,false,Basis.from_euler(Vector3(rng.randf_range(-.4,.4),rng.randf()*TAU,rng.randf_range(-.4,.4))))
	if not life: return
	var first: int = target.surfaces.size()
	for i in 8:
		var j := (i+1)%8
		# Straight down from the middle of the upper edge.
		var up := (head[i]+head[j])*.5
		var low := up+(foot[i]-up).project(UP.cross(foot[j]-foot[i]).normalized())
		life.scree(t*Vector3(low.x,0.,low.z),t*up,(foot[i].distance_to(foot[j])+head[i].distance_to(head[j]))*.25,Color("7a6c58"))
	# From the corner between the two gentler sides, across both of them.
	var corner := (foot[2]+foot[3])*.5+Vector3(.6,.7,-.6)
	flood(target,t,corner,mid+Vector3(-.3,high*.75,0.)-corner,56.,3.2,life)
	# A lantern where the way up begins, and a lamp on top for the steep sides.
	var stake := (foot[1]+foot[2])*.5+Vector3(1.5,0.,-1.)
	_box(target,t,stake+UP*.5,Vector3(.05,1.,.05),"8a7355")
	_glow(target,t,stake+UP*1.08,Vector3(.13,.18,.13),"ffb35c")
	target.lamps.append(t*(stake+UP*1.2))
	var pole := mid+Vector3(-top.x*.5+.3,high,top.y*.5-.45)
	_box(target,t,pole+UP*1.1,Vector3(.07,2.3,.07),DARK,target.Finish.STEEL)
	_box(target,t,pole+Vector3(-.1,2.25,.1),Vector3(.44,.08,.3),DARK,target.Finish.STEEL)
	_glow(target,t,pole+Vector3(-.12,2.19,.12),Vector3(.3,.05,.2))
	target.lamps.append(t*(pole+Vector3(-.5,1.9,.5)))
	# What it was dug with.
	var spade := mid+Vector3(top.x*.5-.35,high,-top.y*.5+.5)
	_box(target,t,spade+UP*.42,Vector3(.035,1.,.035),"8a7355",0,false,Basis(Vector3.BACK,.18))
	_box(target,t,spade+Vector3(.075,-.03,0.),Vector3(.2,.24,.02),"5d6a66",target.Finish.STEEL,false,Basis(Vector3.BACK,.18))
	target.close_from(first)
	for i in 3: loose.add(Loose.CONE,t*Transform3D(Basis(UP,i*.8),(foot[1]+foot[2])*.5+Vector3(-1.+i*1.2,0.,-.8-.2*(i%2))))


# Air from the depth of the slab comes out here, cold and damp, and turns the fan
# on its way. Somebody left a lamp behind that. Who comes from the street walks
# into the wind and the light, past a wall that takes the shadow of the blades.
static func _vent(target,t: Transform3D,life: Life,loose: Loose,rng: RandomNumberGenerator) -> void:
	var stone: int = target.Finish.STONE
	var steel: int = target.Finish.STEEL
	var at := Vector3(0.,1.32,MOUTH) # Middle of the opening.
	# The housing is hollow to the eye only.
	target.hold(&"concrete",block(Vector3(3.3,2.95,2.4)),t*Transform3D(Basis.IDENTITY,Vector3(0.,1.475,MOUTH+1.2)))
	for side: float in [-1.,1.]: _box(target,t,Vector3(side*1.375,1.475,MOUTH+1.2),Vector3(.55,2.95,2.4),CONCRETE,stone)
	_box(target,t,Vector3(0.,2.66,MOUTH+1.2),Vector3(2.2,.58,2.4),CONCRETE,stone)
	_box(target,t,Vector3(0.,.14,MOUTH+1.2),Vector3(2.2,.28,2.4),"6f736e",stone)
	_box(target,t,Vector3(0.,1.32,MOUTH+2.3),Vector3(2.2,2.1,.2),"2c3231",stone)
	_box(target,t,Vector3(0.,3.0,MOUTH+1.2),Vector3(3.6,.14,2.7),"9b9a8f",stone)
	# What is left of the wall that kept the wind off the houses.
	for part: Array in [[-4.55,1.6,1.25],[-3.05,1.4,1.9],[-1.1,2.5,2.45],[1.4,2.5,2.7]]:
		_box(target,t,Vector3(2.4,part[2]*.5,part[0]),Vector3(.26,part[2],part[1]),PALE,stone,true)
	if not life: return
	var first: int = target.surfaces.size()
	for side: float in [-1.,1.]:
		_box(target,t,Vector3(side*1.06,1.32,MOUTH-.03),Vector3(.1,2.2,.12),RUST,steel)
		_box(target,t,Vector3(0.,1.32+side*1.06,MOUTH-.03),Vector3(2.2,.1,.12),RUST,steel)
	for i in 5: _box(target,t,Vector3((i-2)*.36,1.32,MOUTH-.05),Vector3(.026,2.1,.026),DARK,steel)
	# A duct goes down beside it.
	_box(target,t,Vector3(-2.05,1.25,MOUTH+1.3),Vector3(.8,2.5,.9),"5f6d6c",steel,true)
	for y: float in [.5,1.4,2.3]: _box(target,t,Vector3(-2.05,y,MOUTH+1.3),Vector3(.86,.07,.96),RUST,steel)
	_box(target,t,Vector3(0.,.33,MOUTH+1.75),Vector3(.3,.1,.24),DARK,steel)
	_glow(target,t,Vector3(0.,.98,MOUTH+1.78),Vector3(.26,.2,.06),"ffe2b0")
	_box(target,t,Vector3(0.,.68,MOUTH+1.82),Vector3(.05,.6,.05),DARK,steel)
	target.close_from(first)
	var out := -t.basis.z
	life.lamp(t*Vector3(0.,1.0,MOUTH+1.55),(out+UP*.03).normalized(),24.,43.,5.)
	life.stream(t*at,out,rng.randf()*TAU)
	for i in 5: life.flag(t*Vector3((i-2)*.36,[2.2,1.95,2.3,1.75,2.1][i],MOUTH-.08),out,[.95,.7,1.15,.6,.85][i],.055,Color(DRESS[i]),true)
	loose.add(Loose.CONE,t*Transform3D(Basis(UP,.4),Vector3(-1.75,0.,1.2)))
	loose.add(Loose.CARTON,t*Transform3D(Basis(UP,rng.randf_range(-.4,.4)),Vector3(1.85,0.,-4.1)))
	for i in 4: _tin(loose,t,Vector3(1.95-.13*(i%2),0.,-3.2+i*.32),rng.randf()*TAU,i)


# One side of the heap. Its skin sank a little here and there, but feet and hands
# find all of it in one plane. `rim` collects its upper edge.
static func _face(skin: Sheet,t: Transform3D,ring: Array,rim: Array[Vector3],rng: RandomNumberGenerator,weather: Color) -> void:
	const ROWS := 5
	var columns := clampi(roundi((ring[0] as Vector3).distance_to(ring[1])/1.1),2,9)
	var grid: Array[Vector3] = []
	for j in ROWS+1: for i in columns+1:
		var u := float(i)/columns
		var v := float(j)/ROWS
		if i>0 and i<columns and j>0 and j<ROWS:
			u += rng.randf_range(-.3,.3)/columns
			v += rng.randf_range(-.3,.3)/ROWS
		var p := (ring[0] as Vector3).lerp(ring[1],u).lerp((ring[3] as Vector3).lerp(ring[2],u),v)
		# The same on both sides of an edge.
		if j>0: p.y += (hash(Vector3i((p*50.).round()))%100)*.0014-.08
		grid.append(t*p)
	for i in columns: rim.append(grid[ROWS*(columns+1)+i])
	for j in ROWS: for i in columns:
		var n := j*(columns+1)+i
		var m := n+columns+1
		if (i+j)%2:
			_facet(skin,grid[n],grid[n+1],grid[m+1],rng,weather)
			_facet(skin,grid[n],grid[m],grid[m+1],rng,weather)
		else:
			_facet(skin,grid[n],grid[n+1],grid[m],rng,weather)
			_facet(skin,grid[n+1],grid[m],grid[m+1],rng,weather)


# Seen from above.
static func _facet(skin: Sheet,a: Vector3,b: Vector3,c: Vector3,rng: RandomNumberGenerator,weather: Color) -> void:
	var first := skin.vertices.size()
	var ink := Color(SOIL).lerp(Color("85796a"),rng.randf()*.4).darkened(rng.randf()*.10)
	ink.a = weather.a
	if (c-a).cross(b-a).y>0.: skin._triangle(a,b,c,ink)
	else: skin._triangle(a,c,b,ink)
	for i in range(first,skin.vertices.size()): skin.exposure[i] = Vector2(2.+weather.g,weather.b)
