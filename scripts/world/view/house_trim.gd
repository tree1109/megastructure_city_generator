extends RefCounted
## What street blocks and roadside houses carry on their walls and roofs.
##
## bodies() lists the parts that change the outline. Every tier draws the same
## list, the skyline without the minor ones. The other functions add what only
## NEAR shows. They draw into fittings.gd, which takes anything as thin as a
## pipe through trim() and ends it much sooner. Walls and windows stay with facade.gd: a
## fitting reads the openings from there and never stands for one.
##
## All positions are local: the origin is the middle of the footprint on the
## ground, +Z the way the front looks.
const Facade := preload("res://scripts/world/ring/facade.gd")
const UP := Vector3.UP
const CLEARANCE := 1.5 # Greatest height on a street block, below ducts and bridges.
const EAVES := .9
const PITCH := .42 # Slope of a house roof, rise over run.
const SHED_PITCH := .13
const SHED_RISE := .85 # Wide sheds are flatter, see CLEARANCE.
const THIN := .45 # Parts below this in two directions are trim.
const SLATE := .22 # Thickness of a roof plate.
const PARAPET := .72
const GRILLE := "6d7271"
const FRAME := "b9b6a8"
const PALE := "a7aaa3"
const DARK := "343c3f"
const RAIL := "58605f"
const PIPE := "59676a"
const TIMBER := "715b46"


class Part:
	var center: Vector3
	var size: Vector3
	var ink: String
	var steel: bool
	var minor := false # Left out of the skyline.
	var basis: Basis # May be sheared, for the wall below a gable.

	func _init(at: Vector3, span: Vector3, paint: String, metal := true, turn := Basis.IDENTITY) -> void:
		center = at
		size = span
		ink = paint
		steel = metal
		basis = turn


# Boxes in the frame of one building.
class Pen:
	var target
	var frame: Transform3D
	var chance := RandomNumberGenerator.new()
	var worn: bool # As found today, not as built.
	var way := AABB() # Kept free, for whoever wants to go in.

	func _init(canvas, foot: Vector3, b: Basis, key: Array) -> void:
		target = canvas
		frame = Transform3D(b,foot)
		chance.seed = hash(key)
		worn = canvas.present

	func box(at: Vector3, size: Vector3, ink: String, finish := 0, turn := Basis.IDENTITY, solid := false) -> void:
		if way.has_volume():
			var reach := Transform3D(turn,at)*AABB(-size*.5,size)
			if reach.intersects(way):
				_around(reach,ink,finish,turn,solid)
				return
		_put(at,size,ink,finish,turn,solid)

	# What is left of a part above the way in and on both sides of it. One that
	# does not stand upright and square goes altogether.
	func _around(reach: AABB, ink: String, finish: int, turn: Basis, solid: bool) -> void:
		for axis: Vector3 in [turn.x,turn.y,turn.z]: if axis.abs()[axis.abs().max_axis_index()]<.999: return
		var along := 0 if way.size.x>way.size.z else 2
		var wide := reach.position[along]
		for cut: Vector2 in [Vector2(wide,way.position[along]),Vector2(way.end[along],wide+reach.size[along])]:
			if cut.y-cut.x<.05: continue
			var part := reach
			part.position[along] = cut.x
			part.size[along] = cut.y-cut.x
			_put(part.get_center(),part.size,ink,finish,Basis.IDENTITY,solid)
		var over := reach.intersection(AABB(way.position,Vector3(way.size.x,1e3,way.size.z)))
		if over.end.y-way.end.y<.05: return
		_put(Vector3(over.get_center().x,(over.end.y+way.end.y)*.5,over.get_center().z),Vector3(over.size.x,over.end.y-way.end.y,over.size.z),ink,finish,Basis.IDENTITY,solid)

	func _put(at: Vector3, size: Vector3, ink: String, finish: int, turn: Basis, solid: bool) -> void:
		var broad := size.x+size.y+size.z-size[size.max_axis_index()]-size[size.min_axis_index()]
		if solid or broad>=THIN: target._box(frame*at,size,ink,solid,false,frame.basis*turn,finish)
		else: target.trim(frame*at,size,ink,frame.basis*turn,finish)

	func steel(at: Vector3, size: Vector3, ink: String, turn := Basis.IDENTITY, solid := false) -> void:
		box(at,size,ink,target.Finish.STEEL,turn,solid)

	# Eight sides out of four slabs.
	func drum(at: Vector3, axis: Vector3, width: float, length: float, ink: String) -> void:
		var side := Vector3.RIGHT if absf(axis.x)<.5 else Vector3.UP
		for i in 4:
			var x := side.rotated(axis,i*PI*.25)
			steel(at,Vector3(width,width*.414,length),ink,Basis(x,axis.cross(x),axis))


# What nothing may hang across, in the frame of the house.
static func gap(home) -> AABB:
	var out: Transform3D = home.frame.affine_inverse()*home.gate()
	return out*AABB(Vector3(-.7,.0,-.05),Vector3(1.4,2.2,1.3))


static func draw(target, foot: Vector3, b: Basis, parts: Array[Part], solid := false) -> void:
	for part in parts:
		target._box(foot+b*part.center,part.size,part.ink,solid and part.size.y>.4,false,b*part.basis,
			target.Finish.STEEL if part.steel else target.Finish.STONE)


# Two plates that meet above the middle, along X, and the walls below them.
# `reach` is half of the span between the walls, `length` their length.
static func _gable(parts: Array[Part], reach: float, length: float, h: float, pitch: float, eaves: float, roof: String, wall: String, steel: bool) -> void:
	var tilt := atan(pitch)
	var plate := (reach+eaves)/cos(tilt)
	for k: float in [-1.,1.]:
		# Sheared, so that its top follows the slope and its ends stay upright.
		# The lower corner hides inside the walls, clear of their faces.
		parts.append(Part.new(Vector3(0,h-.25,k*reach*.5),Vector3(length-.03,reach*pitch+.5,reach-.03),wall,steel,
			Basis(Vector3.RIGHT,UP,Vector3(0,-k*pitch,1))))
		var turn := Basis(Vector3.RIGHT,k*tilt)
		var middle := Vector3(0,h+reach*pitch,0)+turn*Vector3(0,SLATE*.5,k*plate*.5)
		parts.append(Part.new(middle,Vector3(length+eaves*1.3,SLATE,plate),roof,true,turn))


static func _quarter() -> Basis: return Basis(UP,PI*.5)


# Turns a gable so that its ridge runs from the front to the rear.
static func _turned(parts: Array[Part]) -> void:
	for part in parts:
		part.center = _quarter()*part.center
		part.basis = _quarter()*part.basis


static func shop_bodies(size: Vector3, ink: String, variant: int) -> Array[Part]:
	var parts: Array[Part] = []
	var w := size.x
	var d := size.z
	var h := size.y
	for k: float in [-1.,1.]:
		parts.append(Part.new(Vector3(0,h+PARAPET*.5,k*(d*.5-.12)),Vector3(w,PARAPET,.24),ink,false))
		parts.append(Part.new(Vector3(k*(w*.5-.12),h+PARAPET*.5,0),Vector3(.24,PARAPET,d-.48),ink,false))
	# The head of the stairs and a water tank beside it.
	var side := -1. if variant%2 else 1.
	parts.append(Part.new(Vector3(side*w*.24,h+.62,-d*.22),Vector3(w*.3,1.24,d*.26),"7d8482",false))
	parts.append(Part.new(Vector3(side*w*.24,h+1.29,-d*.22),Vector3(w*.3+.35,.12,d*.26+.35),"59615f",false))
	parts.append(Part.new(Vector3(-side*w*.22,h+.78,-d*.24),Vector3(1.5,1.05,2.4),"6c7777"))
	return parts


static func _pitch(width: float) -> float: return minf(SHED_PITCH,SHED_RISE*2./width)


# Flats have two tanks on a frame instead of one.
static func flats_bodies(size: Vector3, ink: String, variant: int) -> Array[Part]:
	var parts := shop_bodies(size,ink,variant)
	var side := -1. if variant%2 else 1.
	parts[-1].center.z = -size.z*.3
	parts[-1].size.z = minf(2.,size.z*.2)
	parts.append(Part.new(Vector3(-side*size.x*.22,size.y+.78,-size.z*.02),Vector3(1.5,1.05,minf(2.,size.z*.2)),"65706d"))
	return parts


# A raised front with room for a sign, and a duct across the roof.
static func garage_bodies(size: Vector3, ink: String) -> Array[Part]:
	var parts: Array[Part] = []
	var h := size.y
	parts.append(Part.new(Vector3(0,h+.24,size.z*.5-.13),Vector3(size.x,.48,.26),ink))
	parts.append(Part.new(Vector3(0,h+.86,size.z*.5-.13),Vector3(size.x*.6,.76,.26),ink))
	for k: float in [-1.,1.]: parts.append(Part.new(Vector3(k*(size.x*.5-.12),h+.16,-.13),Vector3(.24,.32,size.z-.26),ink))
	parts.append(Part.new(Vector3(-size.x*.18,h+.5,-size.z*.16),Vector3(1.8,1.,2.4),"6d7775"))
	parts.append(Part.new(Vector3(size.x*.14,h+.36,-size.z*.16),Vector3(size.x*.4,.6,.7),"7c8684"))
	return parts


# Rooflights in a row behind a low parapet.
static func depot_bodies(size: Vector3, ink: String) -> Array[Part]:
	var parts: Array[Part] = []
	var h := size.y
	parts.append(Part.new(Vector3(0,h+.36,size.z*.5-.13),Vector3(size.x,.72,.26),ink))
	parts.append(Part.new(Vector3(0,h+.2,-size.z*.5+.13),Vector3(size.x,.4,.26),ink))
	for k: float in [-1.,1.]: parts.append(Part.new(Vector3(k*(size.x*.5-.13),h+.28,0),Vector3(.26,.56,size.z-.52),ink))
	var rows := clampi(roundi(size.z/5.),1,4)
	for i in rows:
		var z := ((i+.5)/rows-.5)*(size.z-2.)
		parts.append(Part.new(Vector3(0,h+.42,z),Vector3(size.x*.66,.84,1.5),"76827f"))
	return parts


static func shed_bodies(size: Vector3, ink: String) -> Array[Part]:
	var parts: Array[Part] = []
	var pitch := _pitch(size.x)
	_gable(parts,size.x*.5,size.z,size.y,pitch,.14,"46565a",ink,true)
	_turned(parts)
	# Ventilator along the ridge.
	var top := size.y+size.x*.5*pitch
	parts.append(Part.new(Vector3(0,top+.18,0),Vector3(.95,.46,size.z*.62),"59676a"))
	parts.append(Part.new(Vector3(0,top+.45,0),Vector3(1.35,.1,size.z*.62+.3),"3e4d51"))
	return parts


static func house_bodies(size: Vector3, ink: String, roof: String, style: int, tower: bool) -> Array[Part]:
	var parts: Array[Part] = []
	var w := size.x
	var d := size.z
	var h := size.y
	if tower:
		_rim(parts,size,roof,.9)
		parts.append(Part.new(Vector3(0,h+2.4,0),Vector3(8,4.8,8),"5e7169"))
		parts.append(Part.new(Vector3(0,h+4.9,0),Vector3(8.7,.3,8.7),"4f5d58"))
		parts.append(Part.new(Vector3(0,h+11.,0),Vector3(.5,12,.5),"534741"))
	elif style%2:
		_rim(parts,size,roof,.8)
		parts.append(Part.new(Vector3(w*.24,h+1.15,-d*.2),Vector3(3.6,2.3,4.2),ink,false))
		parts.append(Part.new(Vector3(w*.24,h+2.38,-d*.2),Vector3(4.2,.2,4.8),roof))
		parts.append(Part.new(Vector3(-w*.24,h+1.5,-d*.22),Vector3(2.,1.6,2.),"6c7777"))
	else:
		_gable(parts,d*.5,w,h,PITCH,EAVES,roof,ink,false)
		var stack := Vector3(w*.27,h+d*.5*PITCH*.62,-d*.19)
		parts.append(Part.new(stack+UP*.9,Vector3(1.05,2.9,1.05),"6f5a50",false))
		parts.append(Part.new(stack+UP*2.4,Vector3(1.3,.16,1.3),"57504a",false))
		parts[-1].minor = true
	# Porch, which carries a balcony on houses with an upper storey.
	parts.append(Part.new(Vector3(0,3.42,d*.5+1.),Vector3(5.2,.24,2.),"77766f",false))
	parts[-1].minor = true
	return parts


# Roof slab with a low wall round it.
static func _rim(parts: Array[Part], size: Vector3, roof: String, height: float) -> void:
	var out := size+Vector3(.7,0,.7)
	parts.append(Part.new(Vector3(0,size.y+.04,0),Vector3(out.x,.36,out.z),roof))
	for k: float in [-1.,1.]:
		parts.append(Part.new(Vector3(0,size.y+height*.5+.2,k*(size.z*.5-.1)),Vector3(size.x+.1,height,.24),roof))
		parts.append(Part.new(Vector3(k*(size.x*.5-.1),size.y+height*.5+.2,0),Vector3(.24,height,size.z-.44),roof))


# Sill, hood and jambs round one opening, `at` in the middle of its sill.
static func _surround(pen: Pen, at: Vector3, width: float, height: float, turn: Basis, ink: String) -> void:
	pen.box(at+turn*Vector3(0,-.06,.1),Vector3(width+.34,.12,.24),ink,0,turn)
	pen.box(at+turn*Vector3(0,height+.05,.06),Vector3(width+.24,.1,.14),ink,0,turn)
	for k: float in [-1.,1.]:
		pen.box(at+turn*Vector3(k*(width*.5+.045),height*.5,.03),Vector3(.09,height,.08),ink,0,turn)


# A burglar grille with a shelf, the way flats above a shop gain some room.
static func _cage(pen: Pen, at: Vector3, width: float, height: float, turn: Basis) -> void:
	var deep := .46
	pen.steel(at+turn*Vector3(0,-.04,deep*.5),Vector3(width+.2,.06,deep),GRILLE,turn)
	pen.steel(at+turn*Vector3(0,height+.12,deep*.55),Vector3(width+.34,.045,deep+.16),"74807c",turn*Basis(Vector3.RIGHT,.16))
	for y: float in [.34,.67]:
		pen.steel(at+turn*Vector3(0,height*y,deep),Vector3(width+.16,.035,.035),GRILLE,turn)
	var bars := maxi(4,roundi(width/.32))
	for i in bars+1:
		pen.steel(at+turn*Vector3((float(i)/bars-.5)*(width+.13),height*.5,deep),Vector3(.03,height+.06,.03),GRILLE,turn)
	for k: float in [-1.,1.]:
		pen.steel(at+turn*Vector3(k*(width*.5+.07),height*.5,deep*.5),Vector3(.03,.035,deep),GRILLE,turn)
	# Things left on the shelf.
	pen.box(at+turn*Vector3(-width*.24,.13,.24),Vector3(.42,.26,.26),"7b5a46",0,turn)
	pen.box(at+turn*Vector3(width*.1,.1,.26),Vector3(.24,.2,.24),"74786a",0,turn)


# Outdoor unit of an air conditioner on two brackets, with its hose.
static func _cooler(pen: Pen, at: Vector3, turn: Basis, drop: float) -> void:
	pen.steel(at+turn*Vector3(0,0,.27),Vector3(.86,.58,.32),"8f9188",turn)
	var fan := at+turn*Vector3(-.13,0,.435)
	for i in 2:
		pen.box(fan,Vector3(.44,.2,.012),DARK,0,turn*Basis(Vector3.BACK,i*PI*.5))
		pen.box(fan,Vector3(.44,.2,.012),DARK,0,turn*Basis(Vector3.BACK,PI*.25+i*PI*.5))
	for k: float in [-1.,1.]:
		pen.steel(at+turn*Vector3(k*.3,-.32,.22),Vector3(.045,.045,.44),RAIL,turn)
	pen.box(at+turn*Vector3(.5,-drop*.5,.04),Vector3(.05,drop,.05),"8f8d80",0,turn)


static func _downpipe(pen: Pen, at: Vector3, height: float, turn := Basis.IDENTITY) -> void:
	pen.steel(at+UP*height*.5,Vector3(.13,height,.13),PIPE,turn)
	for i in int(height/2.4):
		pen.steel(at+UP*(1.2+i*2.4),Vector3(.21,.06,.17),RAIL,turn)
	pen.steel(at+UP*.12+turn*Vector3(0,0,.1),Vector3(.13,.13,.26),PIPE,turn)


# Everything on an upper storey towards the street. Flats have one
# column of balconies.
static func _storeys(pen: Pen, size: Vector3, wall: Facade, variant: int, balconies := false) -> void:
	var w := size.x
	var d := size.z
	var face := Vector3(0,0,d*.5)
	var sill := wall.sill_height()
	var tall := wall.head_height()-sill
	var bays := wall.openings(Vector3.BACK,w)
	var deep := (variant+1)%maxi(1,bays.size())
	for storey in range(wall.blank(),wall.storeys):
		var y := storey*wall.rise
		pen.box(face+Vector3(0,y-.12,.05),Vector3(w,.2,.12),"7a817d")
		for i in bays.size():
			var at := face+Vector3(bays[i].x,y+sill,0)
			_surround(pen,at,bays[i].y,tall,Basis.IDENTITY,FRAME)
			if balconies and i==deep:
				_balcony(pen,face+Vector3(bays[i].x,y,0),bays[i].y+.7,(storey+variant)%3)
				continue
			match (i+storey+variant)%3:
				0: _cage(pen,at,bays[i].y,tall,Basis.IDENTITY)
				1: _cooler(pen,at+Vector3(bays[i].y*.22,-.56,0),Basis.IDENTITY,1.1)
		for bay in wall.openings(Vector3.FORWARD,w):
			_surround(pen,Vector3(bay.x,y+sill,-d*.5),bay.y,tall,Basis(UP,PI),PALE)
		for k: float in [-1.,1.]:
			for bay in wall.openings(Vector3(k,0,0),d):
				_surround(pen,Vector3(k*w*.5,y+sill,-k*bay.x),bay.y,tall,Basis(UP,k*PI*.5),PALE)


# A narrow balcony. Its look tells whether anything was built onto it.
static func _balcony(pen: Pen, at: Vector3, width: float, look: int) -> void:
	pen.box(at+Vector3(0,.02,.5),Vector3(width,.16,1.),"7d827d")
	if look==0:
		pen.box(at+Vector3(0,.56,.96),Vector3(width,.94,.09),PALE)
		for k: float in [-1.,1.]: pen.box(at+Vector3(k*(width*.5-.045),.56,.48),Vector3(.09,.94,.92),PALE)
		pen.box(at+Vector3(0,1.06,.96),Vector3(width+.08,.07,.17),"7d827d")
	else:
		pen.steel(at+Vector3(0,1.08,.95),Vector3(width,.06,.07),RAIL)
		var bars := roundi(width/.27)
		for i in bars+1: pen.steel(at+Vector3((float(i)/bars-.5)*(width-.05),.58,.95),Vector3(.03,.96,.03),RAIL)
		for k: float in [-1.,1.]:
			pen.steel(at+Vector3(k*(width*.5-.03),1.08,.48),Vector3(.06,.06,.94),RAIL)
			for i in 3: pen.steel(at+Vector3(k*(width*.5-.03),.58,.2+i*.27),Vector3(.03,.96,.03),RAIL)
	if look==1:
		# Washing on a pole.
		pen.steel(at+Vector3(0,2.1,.8),Vector3(width,.035,.035),RAIL)
		for i in 3: pen.box(at+Vector3((i-1)*width*.27,1.66,.8),Vector3(width*.2,.85,.02),["8f8a7a","6f7d86","94877f"][i],0,Basis(Vector3.RIGHT,.05*(i-1)))
	pen.box(at+Vector3(width*.3,.28,.4),Vector3(.46,.36,.4),"7b5a46")


# Coping, tanks, hatch door, vents and aerial.
static func _terrace(pen: Pen, size: Vector3, variant: int, tanks: Array[Part]) -> void:
	var w := size.x
	var d := size.z
	var h := size.y
	for k: float in [-1.,1.]:
		pen.box(Vector3(0,h+PARAPET+.04,k*(d*.5-.12)),Vector3(w+.14,.09,.38),"686f6d")
		pen.box(Vector3(k*(w*.5-.12),h+PARAPET+.04,0),Vector3(.38,.09,d-.4),"686f6d")
	var side := -1. if variant%2 else 1.
	for body in tanks:
		var tank := body.center
		var long := body.size.z
		for i in 3: pen.steel(tank+Vector3(0,0,(i-1)*long*.36),Vector3(1.56,1.11,.07),"6f7c7d")
		for x: float in [-.6,.6]:
			for z: float in [-.4,.4]: pen.steel(Vector3(tank.x+x,h+.13,tank.z+z*long),Vector3(.12,.27,.12),RAIL)
		pen.steel(tank+Vector3(0,.55,.2*long),Vector3(.5,.08,.5),"6f7c7d")
		pen.steel(Vector3(tank.x+.9,h+.4,tank.z),Vector3(.09,.8,.09),PIPE)
	pen.steel(Vector3(side*w*.24,h+.52,-d*.22+d*.13+.03),Vector3(.8,1.02,.07),"6d4a3b")
	for i in 3:
		var vent := Vector3(side*w*(.1+.13*i),h+.3,d*.24)
		pen.steel(vent,Vector3(.24,.6,.24),"7b8584")
		pen.steel(vent+UP*.34,Vector3(.38,.09,.38),"5c6564")
	var lean := Basis(Vector3.BACK,.12 if pen.worn else 0.)
	var mast := Vector3(-side*w*.38,h+.7,d*.3)
	pen.steel(mast,Vector3(.045,1.4,.045),RAIL,lean)
	for i in 3: pen.steel(mast+UP*(.62-.2*i),Vector3(.9-.2*i,.025,.025),RAIL,lean)


# Party walls and the yard side. Neighbours may stand .28 m away. The lowest
# storey starts `walk` metres behind the front.
static func _outer_walls(pen: Pen, size: Vector3, walk := 0.) -> void:
	var w := size.x
	var d := size.z
	var h := size.y
	for k: float in [-1.,1.]:
		var turn := Basis(UP,k*PI*.5)
		var at := Vector3(k*w*.5,0,0)
		if pen.worn:
			for i in 3: _bricks(pen,at+Vector3(0,pen.chance.randf_range(1.2,2.9 if i else maxf(1.3,h-1.8)),pen.chance.randf_range(-d*.36,minf(d*.36,d*.5-walk-.7))),turn)
		_downpipe(pen,at+Vector3(k*.065,0,-d*.5+.4),h-.06,turn)
		pen.steel(at+Vector3(k*.06,1.55,d*.5-walk-.7),Vector3(.62,.8,.12),"5f6864",turn)
		pen.box(at+Vector3(k*.04,2.6,d*.5-walk-.7),Vector3(.05,1.4,.05),"8f8d80",0,turn)
	# Back door and the drains of the kitchens.
	var back := Basis(UP,PI)
	pen.steel(Vector3(w*.24,1.1,-d*.5-.04),Vector3(1.,2.2,.1),"58645f",back)
	pen.box(Vector3(w*.24,2.36,-d*.5-.3),Vector3(1.5,.09,.6),"767c78",0,back)
	for i in 2: _downpipe(pen,Vector3(-w*.02-i*.3,0,-d*.5-.09),h-.06-.4*i,back)
	_cooler(pen,Vector3(-w*.36,2.6,-d*.5),back,2.3)


# Kerb along the front. It leaves the way free where one can enter, and the
# posts of the door stand there.
static func _plinth(pen: Pen, face: Vector3, w: float, at: float) -> void:
	if is_nan(at):
		pen.box(face+Vector3(0,.07,.32),Vector3(w-.6,.14,.62),"8a8b84")
		return
	for run: Vector2 in [Vector2(.3-w*.5,at-.83),Vector2(at+.83,w*.5-.3)]:
		if run.y-run.x>.1: pen.box(face+Vector3((run.x+run.y)*.5,.07,.32),Vector3(run.y-run.x,.14,.62),"8a8b84")
	var way := pen.way
	pen.way = AABB()
	doorway(pen,face+Vector3(at,0,0))
	pen.way = way


static func doorway(pen: Pen, at: Vector3) -> void:
	for k: float in [-1.,1.]: pen.box(at+Vector3(k*.75,1.17,.09),Vector3(.16,2.34,.2),PALE)
	pen.box(at+Vector3(0,2.27,.09),Vector3(1.34,.14,.2),PALE)


# Pilasters with a tiled foot frame a shop or an entrance.
static func _pilasters(pen: Pen, size: Vector3) -> void:
	for k: float in [-1.,1.]:
		var at := Vector3(k*(size.x*.5-.24),0,size.z*.5)
		pen.box(at+Vector3(0,1.5,.07),Vector3(.48,3.,.18),PALE)
		pen.box(at+Vector3(0,.36,.08),Vector3(.52,.72,.2),"5d6a68") # Behind the posts of a door.


# Sloping awning of corrugated sheet on struts. Today one sheet is gone.
static func _awning(pen: Pen, face: Vector3, width: float, paint: String) -> void:
	var lean := Basis(Vector3.RIGHT,.3)
	var sheets := floori((width-.2)/.62)
	for i in sheets:
		if pen.worn and i==sheets-2: continue
		var sag := .05 if pen.worn and i==sheets-3 else 0.
		var ink := Color(paint).lightened(.1*float(i%2)).to_html(false)
		pen.steel(face+Vector3((i-(sheets-1)*.5)*.62,3.2-sag,.68),Vector3(.6,.04+.025*float(i%2),1.34),ink,lean*Basis(Vector3.BACK,sag))
	pen.steel(face+Vector3(0,2.99,1.28),Vector3(width-.3,.05,.05),RAIL)
	for i in 4:
		var x := (i/3.-.5)*(width-.8)
		pen.steel(face+Vector3(x,3.,.66),Vector3(.045,.045,1.32),RAIL)
		pen.steel(face+Vector3(x,2.72,.36),Vector3(.045,.045,.9),RAIL,Basis(Vector3.RIGHT,-.7))


# The shutter and the signs of a shop come from street_infill_view.gd.
static func shop(target, foot: Vector3, b: Basis, size: Vector3, wall: Facade, variant: int, paint: String, door := NAN, way := AABB()) -> void:
	var pen := Pen.new(target,foot,b,["shop",size,variant])
	pen.way = way
	var w := size.x
	var face := Vector3(0,0,size.z*.5)
	_storeys(pen,size,wall,variant)
	_pilasters(pen,size)
	pen.steel(face+Vector3(0,3.,.19),Vector3(w-1.,.34,.36),"6a7170")
	_plinth(pen,face,w,door)
	_awning(pen,face,w,paint)
	_terrace(pen,size,variant,shop_bodies(size,PALE,variant).slice(-1))
	_outer_walls(pen,size)
	_downpipe(pen,face+Vector3(-w*.5+.62,3.35,.12),size.y-3.41)


# Flats: balconies, and an entrance unless a shop takes the ground floor.
static func flats(target, foot: Vector3, b: Basis, size: Vector3, wall: Facade, variant: int, paint: String, way_in := NAN, way := AABB()) -> void:
	var pen := Pen.new(target,foot,b,["flats",size,variant])
	pen.way = way
	var w := size.x
	var face := Vector3(0,0,size.z*.5)
	_storeys(pen,size,wall,variant,true)
	_pilasters(pen,size)
	_plinth(pen,face,w,way_in)
	if variant==0: _awning(pen,face,w,paint)
	else:
		# Canopy, letter boxes, a bell panel and a lamp round the front door.
		var door := face+Vector3(w*.24 if is_nan(way_in) else way_in,0,0)
		pen.box(door+Vector3(0,2.95,.62),Vector3(2.2,.14,1.24),"767d79")
		pen.box(door+Vector3(0,2.84,1.2),Vector3(2.2,.12,.08),paint)
		if is_nan(way_in):
			for k: float in [-1.,1.]: pen.box(door+Vector3(k*.75,1.4,.17),Vector3(.16,2.8,.22),PALE)
			pen.box(door+Vector3(0,.18,.62),Vector3(1.9,.1,.9),"7d7f78")
			pen.box(door+Vector3(0,1.35,.21),Vector3(.96,2.2,.06),"5a4a3f")
			pen.box(door+Vector3(0,1.85,.25),Vector3(.62,.7,.03),DARK)
			pen.steel(door+Vector3(-.36,1.2,.27),Vector3(.05,.3,.06),"9a937a")
		for x in 3:
			for y in 2: pen.steel(door+Vector3(-1.62-x*.36,1.2+y*.36,.13),Vector3(.32,.31,.16),["626a66","5d594e","6a706a"][(x+y)%3])
		pen.box(door+Vector3(0,2.7,.5),Vector3(.3,.1,.3),"a8a48c")
	_terrace(pen,size,variant,flats_bodies(size,PALE,variant).slice(-2))
	_outer_walls(pen,size)
	_downpipe(pen,face+Vector3(-w*.5+.62,3.35 if variant==0 else .1,.12),size.y-(3.41 if variant==0 else .16))


# Storeys over a covered walk. The lowest beam stands at 3.12 m.
static func arcade(target, foot: Vector3, b: Basis, size: Vector3, wall: Facade, variant: int, paint: String, way := AABB()) -> void:
	var pen := Pen.new(target,foot,b,["arcade",size,variant])
	pen.way = way
	var w := size.x
	var face := Vector3(0,0,size.z*.5)
	_storeys(pen,size,wall,variant)
	for k: float in [-1.,1.]:
		# Tiled feet of the pillars and brackets below the beam.
		pen.box(face+Vector3(k*(w*.5-.26),.42,-.25),Vector3(.56,.84,.58),"5d6a68")
		pen.box(face+Vector3(k*(w*.5-.72),2.94,-.25),Vector3(.5,.36,.3),PALE)
	# Sign board on the beam, with panels of the shops above each other.
	pen.steel(face+Vector3(0,3.3,.1),Vector3(w-.2,.74,.2),paint)
	pen.steel(face+Vector3(0,3.7,.16),Vector3(w,.07,.32),RAIL)
	for i in 5:
		if pen.worn and i==3: continue
		pen.box(face+Vector3((i-2)*w*.17,3.3,.215),Vector3(w*(.1 if i%2 else .13),.34 if i%2 else .14,.03),"c6bd9e")
	# Joists and lamps under the ceiling, a kerb at the edge.
	for i in 3: pen.box(face+Vector3(0,3.04,-.55-i*.75),Vector3(w-.1,.16,.16),"858a84")
	for k: float in [-1.,1.]: pen.box(face+Vector3(k*w*.22,2.92,-1.3),Vector3(1.1,.08,.14),"b3b09c")
	pen.box(face+Vector3(0,.07,-1.1),Vector3(w,.14,2.6),"8a8b84")
	# A sign hung across the walk and crates left at the shutter.
	pen.steel(face+Vector3(-w*.27,2.55,-1.25),Vector3(.08,.62,1.1),paint)
	pen.box(face+Vector3(-w*.27-.045,2.55,-1.25),Vector3(.02,.3,.7),"c6bd9e")
	for i in 3: pen.box(face+Vector3(w*.33+.05*i,.34+.36*(i/2),-2.05+.05*i-.5*float(i==1)),Vector3(.52,.36,.44),["7b5a46","6f7466","836a4d"][i],0,Basis(UP,.2*i))
	_terrace(pen,size,variant,shop_bodies(size,PALE,variant).slice(-1))
	_outer_walls(pen,size,2.5)
	_downpipe(pen,face+Vector3(-w*.5+.62,3.75,.12),size.y-3.81)


# Upright ribs of sheet metal on one wall, `wide` metres long.
static func _ribs(pen: Pen, at: Vector3, wide: float, low: float, high: float, turn: Basis, ink: String, step := .55) -> void:
	var count := int(wide/step)
	for i in count: pen.steel(at+turn*Vector3((i-(count-1)*.5)*step,0,.015)+UP*(low+high)*.5,Vector3(.09,high-low,.045),ink,turn)


static func _louvre(pen: Pen, at: Vector3, turn: Basis) -> void:
	pen.steel(at+turn*Vector3(0,0,.03),Vector3(1.7,.95,.07),DARK,turn)
	for j in 5: pen.steel(at+turn*Vector3(0,(j-2)*.18,.08),Vector3(1.62,.04,.13),"77827f",turn*Basis(Vector3.RIGHT,.6))


# Rails, bars and guard posts of a rolling gate, `x` metres from the middle.
static func _gate(pen: Pen, face: Vector3, wide: float, gate: float) -> void:
	for k: float in [-1.,1.]:
		pen.steel(face+Vector3(k*(wide*.5+.1),gate*.5,.1),Vector3(.18,gate,.22),RAIL)
		var turn := Basis(Vector3.BACK,.05*k if pen.worn else 0.)
		pen.steel(face+Vector3(k*(wide*.5+.4),.5,.75),Vector3(.18,1.,.18),"a58a48",turn,true)
		pen.box(face+Vector3(k*(wide*.5+.4),.72,.75),Vector3(.19,.16,.19),DARK,0,turn)
	for i in 3: pen.steel(face+Vector3(0,gate*(.25+.25*i),.13),Vector3(wide,.06,.05),"4b5759")
	pen.box(face+Vector3(0,.04,.55),Vector3(wide+.7,.08,1.1),"83847d")


# A stencilled number: as many strokes as it says.
static func _number(pen: Pen, at: Vector3, count: int, share := 1.) -> void:
	pen.box(at,Vector3(.95*share,.95*share,.04),"bdb595",pen.target.Finish.PAINT)
	for i in count: pen.box(at+Vector3((i-(count-1)*.5)*.24*share,0,.03),Vector3(.11*share,.62*share,.02),"4c5759")


# Repair garage: plastered walls, a high window band and what stands outside.
static func garage(target, foot: Vector3, b: Basis, size: Vector3, variant: int, gate: float, wide: float, way := AABB()) -> void:
	var pen := Pen.new(target,foot,b,["garage",size,variant])
	pen.way = way
	var w := size.x
	var d := size.z
	var h := size.y
	var face := Vector3(0,0,d*.5)
	_gate(pen,face,wide,gate)
	# Sign on the raised front: a spanner between two stripes.
	pen.steel(Vector3(0,h+.62,d*.5+.05),Vector3(w*.52,.8,.1),"96603f")
	pen.box(Vector3(0,h+.62,d*.5+.115),Vector3(.95,.13,.03),"c6bd9e",0,Basis(Vector3.BACK,.5))
	for k: float in [-1.,1.]:
		pen.box(Vector3(k*.42,h+.62+k*.23,d*.5+.115),Vector3(.3,.3,.03),"c6bd9e",0,Basis(Vector3.BACK,.5))
		pen.box(Vector3(k*w*.17,h+.62,d*.5+.115),Vector3(w*.12,.1,.03),"c6bd9e")
	# Copings.
	pen.steel(Vector3(0,h+1.27,d*.5-.13),Vector3(w*.6+.12,.07,.38),"4c595b")
	for k: float in [-1.,1.]:
		pen.steel(Vector3(k*w*.4,h+.51,d*.5-.13),Vector3(w*.2+.08,.07,.38),"4c595b")
		var turn := Basis(UP,k*PI*.5)
		var at := Vector3(k*w*.5,0,0)
		pen.box(at+Vector3(k*.02,.5,0),Vector3(d,1.,.1),"6f6a60",0,turn)
		var piers := maxi(2,roundi(d/4.))
		for i in piers+1: pen.box(at+Vector3(k*.04,h*.5-.05,(float(i)/piers-.5)*(d-.4)),Vector3(.4,h-.1,.14),"83796d",0,turn)
		for i in piers: _louvre(pen,at+Vector3(0,h-1.35,((i+.5)/piers-.5)*(d-.4)),turn)
		pen.steel(at+Vector3(k*.1,h-.25,0),Vector3(d,.09,.09),"8a7544",turn)
		_downpipe(pen,at+Vector3(k*.1,0,-d*.5+.5),h-.1,turn)
		if pen.worn: _bricks(pen,at+Vector3(0,pen.chance.randf_range(1.6,2.8),pen.chance.randf_range(-d*.3,d*.3)),turn)
	# Canopy, hoist beam and lamp above the gate.
	pen.steel(face+Vector3(0,gate+.4,.6),Vector3(wide+.8,.08,1.2),"96603f",Basis(Vector3.RIGHT,.14))
	for k: float in [-1.,0.,1.]: pen.steel(face+Vector3(k*wide*.45,gate+.12,.5),Vector3(.06,.06,.95),RAIL,Basis(Vector3.RIGHT,-.42))
	# Tyres, an oil drum and a bench by the wall.
	var yard := Vector3(-minf(wide*.5+1.1,w*.5-.4),0,d*.5+.5)
	for i in 4: pen.drum(yard+Vector3(.03*(i%2),.13+i*.24,0),UP,.72,.22,"2d3233" if i%2 else "363b3b")
	var drum := Vector3(minf(wide*.5+1.1,w*.5-.4),.45,d*.5+.42)
	pen.drum(drum,UP,.58,.9,"6a4c3c")
	for y: float in [-.15,.15]: pen.drum(drum+UP*y,UP,.62,.04,"55402f")
	var back := Basis(UP,PI)
	pen.steel(Vector3(w*.25,1.1,-d*.5-.05),Vector3(1.05,2.2,.12),"5f5145",back)
	_louvre(pen,Vector3(-w*.2,h*.62,-d*.5),back)
	_cooler(pen,Vector3(-w*.36,1.1,-d*.5),back,.7)
	pen.drum(Vector3(w*.4,h*.5+.4,-d*.5-.22),UP,.3,h+.8,"6b5b50")


# Warehouse: insulated panels, docks and a ladder to the roof.
static func depot(target, foot: Vector3, b: Basis, size: Vector3, variant: int, gate: float, wide: float, ink: String, way := AABB()) -> void:
	var pen := Pen.new(target,foot,b,["depot",size,variant])
	pen.way = way
	var w := size.x
	var d := size.z
	var h := size.y
	var rib := Color(ink).darkened(.13).to_html(false)
	for j: float in [-1.,1.]:
		var face := Vector3(j*w*.25,0,d*.5)
		_gate(pen,face,wide,gate)
		pen.steel(face+Vector3(0,gate+.4,.8),Vector3(wide+.6,.1,1.6),"adb5ad",Basis(Vector3.RIGHT,.1))
		for k: float in [-1.,1.]:
			# Rods hold the canopy, rubber keeps lorries off the wall.
			pen.steel(face+Vector3(k*wide*.45,gate+.78,.72),Vector3(.05,.05,1.6),RAIL,Basis(Vector3.RIGHT,.5))
			pen.box(face+Vector3(k*(wide*.5+.1),.75,.27),Vector3(.26,.5,.14),"2d3233")
		_number(pen,face+Vector3(j*w*.215,gate*.62,.06),1 if j<0. else 2,.55)
	_ribs(pen,Vector3(0,0,d*.5),w,gate+.5,h+.7,Basis.IDENTITY,rib)
	var back := Basis(UP,PI)
	_ribs(pen,Vector3(0,0,-d*.5),w,.3,h+.36,back,rib)
	# Stripe under the parapet, right round.
	for i in 4:
		var turn := Basis(UP,i*PI*.5)
		var span := w if i%2==0 else d
		pen.steel(turn*Vector3(0,0,(d if i%2==0 else w)*.5+.04)+UP*(h-.2),Vector3(span+.1,.3,.06),"9a6a43",turn)
	pen.steel(Vector3(0,h+.75,d*.5-.13),Vector3(w+.1,.07,.38),"4c595b")
	for k: float in [-1.,1.]:
		var turn := Basis(UP,k*PI*.5)
		var at := Vector3(k*w*.5,0,0)
		pen.steel(Vector3(k*(w*.5-.13),h+.59,0),Vector3(.38,.07,d-.3),"4c595b")
		_ribs(pen,at,d,.6,h+.5,turn,rib)
		pen.box(at+Vector3(k*.02,.3,0),Vector3(d+.05,.6,.12),"85867e",0,turn)
		var posts := maxi(2,roundi(d/5.))
		for i in posts+1: pen.steel(at+Vector3(k*.05,h*.5-.03,(float(i)/posts-.5)*(d-.2)),Vector3(.24,h-.06,.14),"4c595b",turn)
		for i in posts: _louvre(pen,at+Vector3(0,h*.78,((i+.5)/posts-.5)*(d-.2)),turn)
		_downpipe(pen,at+Vector3(k*.1,0,d*.5-.6),h-.1,turn)
		if pen.worn: pen.steel(at+Vector3(k*.05,1.7,-d*.2),Vector3(1.9,1.35,.03),"8b7f6d",turn*Basis(Vector3.BACK,.05*k))
	# Ladder with its cage on the rear wall, beside the fans.
	var foothold := Vector3(-w*.36,0,-d*.5-.22)
	for k: float in [-1.,1.]: pen.steel(foothold+Vector3(k*.24,h*.5+.7,0),Vector3(.06,h+.6,.06),"8a7544")
	for i in int((h+.4)/.32): pen.steel(foothold+Vector3(0,.5+i*.32,0),Vector3(.46,.035,.035),"8a7544")
	for i in int((h-2.2)/.9): pen.steel(foothold+Vector3(0,2.6+i*.9,-.5),Vector3(.7,.05,.05),"8a7544")
	for k: float in [-1.,1.]: pen.steel(foothold+Vector3(k*.33,h*.5+1.5,-.5),Vector3(.05,h-1.8,.05),"8a7544")
	for i in 2: _fan(pen,Vector3(w*(.02+.24*i),h*.66,-d*.5),back)
	pen.steel(Vector3(w*.36,1.1,-d*.5-.05),Vector3(1.05,2.2,.12),"5f5145",back)


static func _fan(pen: Pen, at: Vector3, turn: Basis) -> void:
	pen.steel(at+turn*Vector3(0,0,.1),Vector3(1.2,1.2,.2),"64706f",turn)
	for i in 4: pen.steel(at+turn*Vector3(0,0,.22),Vector3(1.,.2,.03),DARK,turn*Basis(Vector3.BACK,i*PI*.25))


# A place where the plaster came off.
static func _bricks(pen: Pen, at: Vector3, turn: Basis) -> void:
	for row in 5:
		var count: int = [2,3,4,3,2][row]
		var shift: float = pen.chance.randf_range(-.12,.12)
		for i in count:
			var tint: String = ["7d5a4b","86634f","6e5147"][pen.chance.randi()%3]
			pen.box(at+turn*Vector3(shift+(i-(count-1)*.5)*.31,(row-2)*.145,.012),Vector3(.29,.125,.03),tint,0,turn)


# Workshop of corrugated sheet on steel posts.
static func shed(target, foot: Vector3, b: Basis, size: Vector3, variant: int, gate: float, wide: float, ink: String, way := AABB()) -> void:
	var pen := Pen.new(target,foot,b,["shed",size,variant])
	pen.way = way
	var w := size.x
	var d := size.z
	var h := size.y
	var pitch := _pitch(w)
	var rib := Color(ink).darkened(.13).to_html(false)
	for k: float in [-1.,1.]:
		# Posts divide the long walls, two rails run along them.
		var turn := Basis(UP,k*PI*.5)
		var at := Vector3(k*w*.5,0,0)
		var posts := maxi(2,roundi(d/3.2))
		for i in posts+1:
			pen.steel(at+Vector3(k*.06,h*.5-.03,(float(i)/posts-.5)*(d-.2)),Vector3(.2,h-.06,.16),"4c595b",turn)
		for j in 2: pen.steel(at+Vector3(k*.03,h*(.36+.36*j),0),Vector3(d,.1,.08),rib,turn)
		_ribs(pen,at,d,.05,h-.05,turn,rib)
		pen.box(at+Vector3(k*.05,.3,0),Vector3(d+.1,.6,.14),"85867e",0,turn)
		pen.steel(at+Vector3(k*.15,h-.1,0),Vector3(d+.3,.16,.16),PIPE,turn)
		_downpipe(pen,at+Vector3(k*.15,0,d*.5-.45),h-.1,turn)
		for i in 2: _louvre(pen,at+Vector3(k*.03,h*.8,(i-.5)*d*.46),turn)
		if pen.worn: pen.steel(at+Vector3(k*.08,1.7,-d*.2),Vector3(1.9,1.35,.03),"8b7f6d",turn*Basis(Vector3.BACK,.05*k))
	# The gables, beside and above the gate.
	var ribs := int(w/.55)
	for i in ribs:
		var x := (i-(ribs-1)*.5)*.55
		var low := gate+.45 if absf(x)<wide*.5+.2 else .3
		var top := h+(w*.5-absf(x))*pitch
		pen.steel(Vector3(x,(low+top)*.5,d*.5+.015),Vector3(.09,top-low,.045),rib)
		pen.steel(Vector3(x,(.3+top)*.5,-d*.5-.015),Vector3(.09,top-.3,.045),rib)
	for z: float in [-1.,1.]:
		for k: float in [-1.,1.]:
			pen.steel(Vector3(k*(w*.5-.06),h*.5-.03,z*(d*.5+.05)),Vector3(.24,h-.06,.14),"4c595b")
			# Edge of the roof.
			pen.steel(Vector3(k*w*.25,h+w*.25*pitch+.06,z*(d*.5+.13)),Vector3(w*.5/cos(pitch)+.2,.3,.07),"3e4d51",Basis(Vector3.BACK,-k*atan(pitch)))
	var face := Vector3(0,0,d*.5)
	_gate(pen,face,wide,gate)
	var lean := Basis(Vector3.RIGHT,.16)
	pen.steel(face+Vector3(0,gate+.42,.75),Vector3(wide+1.1,.07,1.5),"96603f",lean)
	pen.steel(face+Vector3(0,gate+.3,1.47),Vector3(wide+1.1,.16,.05),"7d513a",lean)
	for i in 4: pen.steel(face+Vector3((i/3.-.5)*(wide+.4),gate+.06,.52),Vector3(.06,.06,1.),RAIL,Basis(Vector3.RIGHT,-.42))
	_number(pen,Vector3(w*.5-.95,h-1.,d*.5+.06),variant%3+1)
	# Fan and flue on the rear wall, a gas pipe along it.
	var back := Basis(UP,PI)
	_fan(pen,Vector3(w*.2,h*.66,-d*.5),back)
	pen.drum(Vector3(-w*.28,h*.5+.5,-d*.5-.3),UP,.42,h+1.,"6b5b50")
	pen.steel(Vector3(0,2.7,-d*.5-.12),Vector3(w-.6,.11,.11),"8a7544",back)


# A house with porch and balcony below a tiled or a flat roof, or a tower with
# a column of balconies.
static func house(target, foot: Vector3, b: Basis, size: Vector3, wall: Facade, style: int, roof: String, tower: bool) -> void:
	var pen := Pen.new(target,foot,b,["house",size,style])
	var w := size.x
	var d := size.z
	var h := size.y
	var sill := wall.sill_height()
	var tall := wall.head_height()-sill
	var shutter: String = ["5b6d65","6e5947","55666f","74634f"][style]
	for side in 4:
		var turn := Basis(UP,side*PI*.5)
		var normal := turn.z.round()
		var span := w if side%2==0 else d
		var out := normal*(d if side%2==0 else w)*.5
		var bays := wall.openings(normal,span)
		pen.box(out+UP*.25+normal*.05,Vector3(span+.2,.5,.14),"77766e",0,turn)
		for k: float in [-1.,1.]:
			pen.box(out+turn*Vector3(k*(span*.5-.2),h*.5,.03),Vector3(.44,h-.2,.08),PALE,0,turn)
		for storey in wall.storeys:
			for i in bays.size():
				var at := out+turn*Vector3(bays[i].x,storey*wall.rise+sill,0)
				# The porch covers the middle one below.
				if side==0 and storey==0 and absf(bays[i].x)<2.2: continue
				_surround(pen,at,bays[i].y,tall,turn,FRAME)
				if tower and side%2==0 and storey and absf(bays[i].x)<2.2:
					if side or storey>1: _tower_balcony(pen,out+UP*storey*wall.rise,turn,bays[i].y+.9,storey+side)
					continue
				if side%2==1 or side==0 and absf(bays[i].x)<2.2: continue
				if style%2 or tower:
					if (i+storey+style)%3==0: _cage(pen,at,bays[i].y,tall,turn)
					elif tower and (i+storey+style)%3==1: _cooler(pen,at+turn*Vector3(bays[i].y*.22,-.56,0),turn,1.1)
					continue
				# Folded back beside the window. One hangs from its last hinge.
				var leaf := minf(.62,bays[i].y*.27)
				for k: float in [-1.,1.]:
					var loose := pen.worn and pen.chance.randf()<.09
					if pen.worn and not loose and pen.chance.randf()<.14: continue
					var hang := turn*Basis(Vector3.BACK,.2*k if loose else 0.)
					var p := at+turn*Vector3(k*(bays[i].y*.5+leaf*.5+.12),tall*.5-(.12 if loose else 0.),.06)
					pen.box(p,Vector3(leaf,tall+.1,.05),shutter,0,hang)
					for j in 5: pen.box(p+hang*Vector3(0,(j-2)*tall*.18,.035),Vector3(leaf-.14,.05,.03),Color(shutter).lightened(.12).to_html(false),0,hang)
	if tower or style%2: _flat_roof(pen,size,roof,tower)
	else: _roof(pen,size,roof)
	_porch(pen,size,shutter)
	# East side: air conditioners and gas bottles. West side: meters.
	var side := wall.openings(Vector3.RIGHT,d)
	var pier := -(side[0].x+side[1].x)*.5 if side.size()>1 else d*.5-.8
	for i in mini(wall.storeys,3): _cooler(pen,Vector3(w*.5,2.5+i*wall.rise,pier),Basis(UP,PI*.5),1.9)
	for i in 2:
		var at := Vector3(w*.5+.38,.62,pier-.25+i*.5)
		pen.drum(at,UP,.38,1.2,["7e8a86","8a7a55"][i])
		pen.steel(at+UP*.68,Vector3(.16,.18,.16),RAIL)
	pen.steel(Vector3(-w*.5-.12,1.5,d*.12),Vector3(.24,.9,.7),"7d8580")
	pen.box(Vector3(-w*.5-.05,h*.5+1.,d*.12),Vector3(.06,h-2.,.06),"8f8d80")
	if pen.worn:
		for i in 2: _bricks(pen,Vector3(-w*.5,.95+i*2.75,-d*(.22-.4*i)),Basis(UP,-PI*.5))
		_bricks(pen,Vector3(-w*.36,.84,d*.5),Basis.IDENTITY)
	pen.steel(Vector3(-w*.2,1.1,-d*.5-.05),Vector3(1.05,2.2,.12),"5f5145")
	pen.box(Vector3(-w*.2,.1,-d*.5-.5),Vector3(1.6,.2,1.),"83837b")
	pen.steel(Vector3(-w*.2,2.45,-d*.5-.45),Vector3(1.7,.06,.95),"6f7a77",Basis(Vector3.RIGHT,-.18))


static func _tower_balcony(pen: Pen, at: Vector3, turn: Basis, width: float, look: int) -> void:
	var inner := Pen.new(pen.target,(pen.frame*Transform3D(turn,at)).origin,pen.frame.basis*turn,[])
	_balcony(inner,Vector3.ZERO,width,look%3)


# Coping, rails and pipes round a flat roof with its tank or plant room.
static func _flat_roof(pen: Pen, size: Vector3, roof: String, tower: bool) -> void:
	var w := size.x
	var d := size.z
	var h := size.y
	var top := h+(1.1 if tower else 1.)
	var coping := Color(roof).darkened(.2).to_html(false)
	for k: float in [-1.,1.]:
		pen.steel(Vector3(0,top+.04,k*(d*.5-.1)),Vector3(w+.26,.08,.4),coping)
		pen.steel(Vector3(k*(w*.5-.1),top+.04,0),Vector3(.4,.08,d-.3),coping)
		pen.steel(Vector3(0,top+.5,k*(d*.5-.1)),Vector3(w-.2,.05,.05),RAIL)
		pen.steel(Vector3(k*(w*.5-.1),top+.5,0),Vector3(.05,.05,d-.2),RAIL)
		var posts := roundi(w/2.)
		for i in posts+1: pen.steel(Vector3((float(i)/posts-.5)*(w-.2),top+.28,k*(d*.5-.1)),Vector3(.05,.46,.05),RAIL)
		posts = roundi(d/2.)
		for i in posts+1: pen.steel(Vector3(k*(w*.5-.1),top+.28,(float(i)/posts-.5)*(d-.2)),Vector3(.05,.46,.05),RAIL)
		for x: float in [-1.,1.]:
			_downpipe(pen,Vector3(x*(w*.5-.35),0,k*(d*.5+.1)),h-.2,Basis.IDENTITY if k>0. else Basis(UP,PI))
	for i in 3:
		var vent := Vector3(w*(-.1+.09*i),h+.6,d*.3)
		pen.steel(vent,Vector3(.28,.8,.28),"7b8584")
		pen.steel(vent+UP*.44,Vector3(.46,.1,.46),"5c6564")
	if tower:
		# Plant room: louvres, a door, rings and guys of the mast.
		for i in 4:
			var turn := Basis(UP,i*PI*.5)
			for k: float in [-1.,1.]: _louvre(pen,turn*Vector3(k*2.,0,4.)+UP*(h+3.2),turn)
			pen.steel(turn*Vector3(0,0,4.04)+UP*(h+2.4),Vector3(.3,4.8,.1),"4f5d58",turn)
			pen.steel(turn*Vector3(0,0,1.9)+UP*(h+8.4),Vector3(.05,8.05,.05),RAIL,turn*Basis(Vector3.RIGHT,-.49))
		pen.steel(Vector3(-2.,h+1.3,4.06),Vector3(1.1,2.2,.1),"6d4a3b")
		for i in 5: pen.steel(Vector3(0,h+6.5+i*2.1,0),Vector3(.8,.1,.8),"453a35")
		for i in 3: pen.steel(Vector3(0,h+12.+i*1.5,.5),Vector3(.5,1.1,.16),"a7aaa3",Basis(UP,i*.7))
		return
	var tank := Vector3(-w*.24,h+1.5,-d*.22)
	for y: float in [-.55,0.,.55]: pen.steel(tank+UP*y,Vector3(2.08,.07,2.08),"6f7c7d")
	for x: float in [-.8,.8]:
		for z: float in [-.8,.8]: pen.steel(tank+Vector3(x,-1.05,z),Vector3(.14,.6,.14),RAIL)
	pen.steel(Vector3(w*.24,h+1.22,-d*.2+2.13),Vector3(1.,2.,.08),"6d4a3b")
	pen.box(Vector3(w*.24-1.83,h+1.5,-d*.2),Vector3(.06,.8,1.4),DARK)
	# A washing line between the tank and the stairs.
	pen.steel(Vector3(0,h+2.1,-d*.2),Vector3(w*.24,.025,.025),RAIL)
	for i in 3: pen.box(Vector3((i-1)*1.1,h+1.68,-d*.2),Vector3(.8,.8,.02),["8f8a7a","6f7d86","94877f"][i],0,Basis(Vector3.RIGHT,.06*(i-1)))


static func _roof(pen: Pen, size: Vector3, roof: String) -> void:
	var w := size.x
	var d := size.z
	var tilt := atan(PITCH)
	var slope := (d*.5+EAVES)/cos(tilt)
	var length := w+EAVES*1.3
	var ridge := Vector3(0,size.y+d*.5*PITCH,0)
	var courses := int(slope/.62)
	for k: float in [-1.,1.]:
		var turn := Basis(Vector3.RIGHT,k*tilt)
		# Courses of tiles, a few of them broken off at one end.
		for i in courses:
			var gap := pen.chance.randf_range(.8,3.4) if pen.worn and pen.chance.randf()<.24 else 0.
			var ink := Color(roof).lightened(pen.chance.randf_range(-.07,.09)).to_html(false)
			var side := 1. if pen.chance.randf()<.5 else -1.
			pen.steel(ridge+turn*Vector3(side*gap*.5,SLATE+.02,k*(slope-(i+.45)*.62)),Vector3(length-gap,.05,.5),ink,turn*Basis(Vector3.RIGHT,k*.05))
		# Sheets over the place where the roof leaked.
		var patch := ridge+turn*Vector3(-k*w*.2,SLATE+.09,k*slope*.52)
		for i in 3 if pen.worn else 0: pen.steel(patch+Vector3((i-1)*.98,0,0),Vector3(.96,.05,2.6),["737f7f","69625a","7f8784"][i],turn*Basis(UP,.04*(i-1)))
		if pen.worn: pen.steel(patch+turn*Vector3(0,.07,k*.5),Vector3(3.3,.08,.16),TIMBER,turn)
		# Fascia, gutter and its pipes; bargeboards at the gables.
		var edge := ridge+turn*Vector3(0,SLATE*.5,k*slope)
		pen.box(edge+Vector3(0,-.05,0),Vector3(length,.26,.07),"857f70")
		pen.steel(edge+Vector3(0,-.08,k*.11),Vector3(length+.1,.13,.17),PIPE)
		for x: float in [-1.,1.]:
			_downpipe(pen,Vector3(x*(w*.5-.35),0,k*(d*.5+.1)),size.y-.35,Basis.IDENTITY if k>0. else Basis(UP,PI))
			pen.steel(Vector3(x*(w*.5-.35),size.y-.32,k*(d*.5+.48)),Vector3(.12,.12,.95),PIPE,Basis(Vector3.RIGHT,-k*.1))
			pen.box(ridge+turn*Vector3(x*(length*.5+.03),.03,k*slope*.5),Vector3(.08,.36,slope),"857f70",0,turn)
	for i in int(length/.8):
		pen.steel(ridge+Vector3((i-(int(length/.8)-1)*.5)*.8,SLATE+.03,0),Vector3(.74,.17,.42),Color(roof).darkened(.14+.06*float(i%2)).to_html(false))
	# Louvre in either gable, flashing and pots of the chimney.
	for x: float in [-1.,1.]:
		var turn := Basis(UP,x*PI*.5)
		var at := Vector3(x*w*.5,size.y+d*.5*PITCH*.42,0)
		pen.box(at+turn*Vector3(0,0,.03),Vector3(1.5,1.,.08),FRAME,0,turn)
		pen.box(at+turn*Vector3(0,0,.05),Vector3(1.26,.78,.09),DARK,0,turn)
		for j in 5: pen.box(at+turn*Vector3(0,(j-2)*.16,.09),Vector3(1.26,.04,.12),PALE,0,turn*Basis(Vector3.RIGHT,.6))
	var stack := Vector3(w*.27,size.y+d*.5*PITCH*.62+2.4,-d*.19)
	for i in 2: pen.drum(stack+Vector3((i-.5)*.5,.3,0),UP,.27,.5,"7c5546")


static func _porch(pen: Pen, size: Vector3, paint: String) -> void:
	var face := Vector3(0,0,size.z*.5)
	# Steps, posts and the front door with its panels and a high light.
	for i in 2: pen.box(face+Vector3(0,.14-.07*i,1.05+.2*i),Vector3(5.2-.2*float(i==0),.28-.14*i,2.1+.4*i-.1),"8b8a82")
	for k: float in [-1.,1.]:
		pen.box(face+Vector3(k*2.36,1.72,1.76),Vector3(.26,3.2,.26),PALE,0,Basis.IDENTITY,true)
		pen.box(face+Vector3(k*2.36,.46,1.76),Vector3(.4,.62,.4),"77766e")
	# Boarding round the door closes what is left of the middle opening.
	pen.box(face+Vector3(0,1.62,.03),Vector3(3.7,2.8,.12),PALE)
	for i in 6: pen.box(face+Vector3((-1 if i<3 else 1)*(1.36+.2*(i%3)),1.62,.095),Vector3(.02,2.76,.02),"77796f")
	pen.box(face+Vector3(0,1.55,.05),Vector3(2.5,2.62,.16),FRAME)
	for k: float in [-1.,1.]:
		pen.box(face+Vector3(k*.55,1.4,.12),Vector3(1.04,2.24,.1),"54433a")
		for j in 2: pen.box(face+Vector3(k*.55,.86+j*1.02,.18),Vector3(.7,.78,.03),"63503f")
		pen.steel(face+Vector3(k*.12,1.32,.2),Vector3(.05,.26,.06),"8f8a72")
	pen.box(face+Vector3(0,2.67,.12),Vector3(2.1,.22,.1),"2a3336",pen.target.Finish.SHUTTER)
	if pen.worn: pen.box(face+Vector3(.35,1.62,.23),Vector3(2.3,.17,.05),"8a7557",0,Basis(Vector3.BACK,.24))
	pen.box(face+Vector3(-1.62,1.7,.1),Vector3(.42,.34,.2),"8c4c3b") # Letters.
	pen.box(face+Vector3(1.7,2.5,.12),Vector3(.18,.3,.2),"a8a48c")
	if size.y<8.: return
	# Balustrade, with a missing stretch, and what was put out to dry.
	var floor_y := 3.54
	pen.steel(face+Vector3(0,floor_y+1.02,1.92),Vector3(5.2,.07,.09),RAIL)
	pen.steel(face+Vector3(0,floor_y+.14,1.92),Vector3(5.2,.05,.05),RAIL)
	for i in 21:
		if pen.worn and i in [15,16,18]: continue
		pen.steel(face+Vector3((i-10)*.255,floor_y+.55,1.92),Vector3(.035,.88,.035),RAIL)
	for k: float in [-1.,1.]:
		pen.steel(face+Vector3(k*2.55,floor_y+1.02,.98),Vector3(.07,.07,1.9),RAIL)
		for i in 7: pen.steel(face+Vector3(k*2.55,floor_y+.55,.22+i*.26),Vector3(.035,.88,.035),RAIL)
	pen.box(face+Vector3(-1.3,floor_y+.62,1.97),Vector3(1.25,.85,.03),"8c8a7c",0,Basis(Vector3.RIGHT,.03))
	pen.box(face+Vector3(1.9,floor_y+.2,.5),Vector3(.5,.4,.5),"7c5a48")
	pen.box(face+Vector3(1.2,floor_y+.16,.4),Vector3(.38,.32,.38),"737768")
