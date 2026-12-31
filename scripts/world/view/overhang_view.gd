extends RefCounted
## Draws a place of overhangs.gd: a plank out over the drop with what is left of
## its railing, a net below for whoever goes too far, and what somebody left who
## used to sit here. At its end she stops by herself, looks down and leans back,
## see motion/brink.gd.
##
## Z leads out over the drop, X lies along the edge.
const Over := preload("res://scripts/world/ring/overhangs.gd")
const Lots := preload("res://scripts/world/view/back_lot_view.gd")
const Life := preload("res://scripts/world/view/back_way_life.gd")
const Loose := preload("res://scripts/world/view/loose_view.gd")
const UP := Vector3.UP
const HALF := .82 # Of the plank.
const LOW := 2.72 # Down to the net: too deep to step off, too low to be hurt.
const MESH := .42 # Between two ropes.
const RIM := .95 # The net turns up at its edges.
const RUST := Lots.RUST
const DARK := Lots.DARK
const ROPE := "8d8468"
const BOARDS := ["8a7355","7c6549","94805f"]


static func draw(target,place: Over.Place,height: float) -> void:
	var t := place.frame(height)
	var rng := RandomNumberGenerator.new()
	rng.seed = place.name
	var life := Life.new()
	var loose := Loose.new()
	var first: int = target.surfaces.size()
	_plank(target,t,rng)
	_net(target,t)
	_way_up(target,t)
	_seat(target,t,life,loose)
	for i in range(first,target.surfaces.size()): target.surfaces[i].r += target.LOCAL_DETAIL
	Lots.settle(target,life,loose)


static func _box(target,t: Transform3D,at: Vector3,size: Vector3,ink: String,finish := 0,solid := false,turn := Basis.IDENTITY) -> void:
	Lots._box(target,t,at,size,ink,finish,solid,turn)


# From one point to another, without a body.
static func _bar(target,t: Transform3D,a: Vector3,b: Vector3,thick: float,ink := DARK) -> void:
	var way := (b-a).normalized()
	var over := UP if absf(way.y)<.9 else Vector3.BACK
	_box(target,t,(a+b)*.5,Vector3(thick,thick,a.distance_to(b)+thick*.5),ink,target.Finish.STEEL,false,Basis.looking_at(way,over))


# Two channels let into the deck, boards across them. The outermost are gone.
static func _plank(target,t: Transform3D,rng: RandomNumberGenerator) -> void:
	var steel: int = target.Finish.STEEL
	var tip: float = Over.TIP
	target.hold(&"wood",Lots.block(Vector3(HALF*2.,.22,tip+1.3)),t*Transform3D(Basis.IDENTITY,Vector3(0.,-.09,(tip-1.3)*.5)))
	for side: float in [-1.,1.]:
		_box(target,t,Vector3(side*(HALF-.16),-.10,(tip-.75)*.5),Vector3(.12,.17,tip+.62),RUST,steel)
		# Struts back to the face of the slab.
		_bar(target,t,Vector3(side*(HALF-.16),-.2,tip*.72),Vector3(side*(HALF-.16),-1.55,.03),.09,RUST)
		_box(target,t,Vector3(side*(HALF-.16),-1.55,.04),Vector3(.3,.36,.06),DARK,steel)
	var z := -1.3
	var n := 0
	while z<tip-.02:
		var deep := minf(rng.randf_range(.19,.24),tip-z)
		var shift := rng.randf_range(-.03,.03)
		# The last ones split.
		var short := rng.randf_range(.0,.16) if z>tip-.7 else 0.
		_box(target,t,Vector3(shift-short*.5,-.005,z+deep*.5),Vector3(HALF*2.-short-.04,.05,deep-.018),BOARDS[n%3],0,false,Basis(UP,rng.randf_range(-.012,.012)))
		z += deep
		n += 1
	# Railings end half-way. Beyond them nothing holds her but herself.
	for side: float in [-1.,1.]:
		var last := 1.45 if side<0. else 1.0
		var x := side*(HALF+.03)
		for q: float in [-.9,.1,last]:
			_bar(target,t,Vector3(x,-.05,q),Vector3(x,1.05,q),.055)
		for y: float in [.55,1.04]: _bar(target,t,Vector3(x,y,-.9),Vector3(x,y,last),.045,"8a5a34" if y>1. else DARK)
		# Torn off, it bends down and away.
		_bar(target,t,Vector3(x,1.04,last),Vector3(x+side*.12,.82,last+.42),.045,"8a5a34")
		_bar(target,t,Vector3(x+side*.12,.82,last+.42),Vector3(x+side*.2,.38,last+.55),.045,"8a5a34")
		target.hold(&"metal",Lots.block(Vector3(.06,1.1,last+.95)),t*Transform3D(Basis.IDENTITY,Vector3(x,.5,(last-.9)*.5)))
	# Paint that says where it ends.
	for i in 4: _box(target,t,Vector3(-.6+i*.4,.024,tip-.42),Vector3(.2,.006,.12),"d8a93c",target.Finish.PAINT,false,Basis(UP,.7))


# Ropes on a frame of pipes, slung from the slab. One body carries all of it.
static func _net(target,t: Transform3D) -> void:
	var long: float = Over.NET.x
	var half: float = Over.NET.y
	target.hold(&"cloth",Lots.block(Vector3(half*2.,.3,long)),t*Transform3D(Basis.IDENTITY,Vector3(0.,-LOW-.15,long*.5)))
	target.hold(&"cloth",Lots.block(Vector3(half*2.,RIM,.14)),t*Transform3D(Basis.IDENTITY,Vector3(0.,-LOW+RIM*.5,long)))
	for side: float in [-1.,1.]:
		target.hold(&"cloth",Lots.block(Vector3(.14,RIM,long)),t*Transform3D(Basis.IDENTITY,Vector3(side*half,-LOW+RIM*.5,long*.5)))
		_bar(target,t,Vector3(side*half,-LOW,.02),Vector3(side*half,-LOW,long),.09,RUST)
		_bar(target,t,Vector3(side*half,-LOW+RIM,.02),Vector3(side*half,-LOW+RIM,long),.07,RUST)
		# Hangs from the edge of the deck.
		_bar(target,t,Vector3(side*half,-LOW+RIM,long*.82),Vector3(side*half,-.12,.02),.035,DARK)
		_box(target,t,Vector3(side*half,-.2,.04),Vector3(.26,.32,.07),DARK,target.Finish.STEEL)
		_box(target,t,Vector3(side*half,-LOW,.04),Vector3(.26,.32,.07),DARK,target.Finish.STEEL)
		for i in 5: _bar(target,t,Vector3(side*half,-LOW,long*(i+1)*.2),Vector3(side*half,-LOW+RIM,long*(i+1)*.2),.05,RUST)
	_bar(target,t,Vector3(-half,-LOW,long),Vector3(half,-LOW,long),.09,RUST)
	_bar(target,t,Vector3(-half,-LOW+RIM,long),Vector3(half,-LOW+RIM,long),.07,RUST)
	var across := roundi(half*2./MESH)
	var down := roundi(long/MESH)
	# It sags a little between the pipes, without a body of its own.
	var sag := func(x: float,z: float) -> float: return -.13*(1.-pow(x/half,2.))*(1.-pow(z/long*2.-1.,2.))
	for i in range(1,across):
		var x := lerpf(-half,half,float(i)/across)
		for k in 3:
			var a := long*k/3.
			var b := long*(k+1)/3.
			_bar(target,t,Vector3(x,-LOW+.02+sag.call(x,a),a),Vector3(x,-LOW+.02+sag.call(x,b),b),.022,ROPE)
		_bar(target,t,Vector3(x,-LOW,long),Vector3(x,-LOW+RIM,long),.02,ROPE)
	for i in range(1,down):
		var z := long*i/down
		for k in 3:
			var a := lerpf(-half,half,k/3.)
			var b := lerpf(-half,half,(k+1)/3.)
			_bar(target,t,Vector3(a,-LOW+.02+sag.call(a,z),z),Vector3(b,-LOW+.02+sag.call(b,z),z),.022,ROPE)
	for side: float in [-1.,1.]: _bar(target,t,Vector3(side*half,-LOW+RIM*.5,.05),Vector3(side*half,-LOW+RIM*.5,long),.02,ROPE)
	_bar(target,t,Vector3(-half,-LOW+RIM*.5,long),Vector3(half,-LOW+RIM*.5,long),.02,ROPE)


# A steel cage bolted to the slab, half as high as the way back.
static func _way_up(target,t: Transform3D) -> void:
	var steel: int = target.Finish.STEEL
	var high := LOW*.5
	var at := Vector3(Over.NET.y-.78,-LOW,.72)
	var size := Vector3(1.4,high,1.4)
	target.hold(&"metal",Lots.block(size),t*Transform3D(Basis.IDENTITY,at+UP*high*.5))
	_box(target,t,at+UP*(high-.04),Vector3(1.4,.08,1.4),"7a7f78",steel)
	_box(target,t,at+UP*high*.5,Vector3(1.3,high-.1,1.3),"49524f",steel)
	for x: float in [-1.,1.]: for z: float in [-1.,1.]: _box(target,t,at+Vector3(x*.67,high*.5,z*.67),Vector3(.08,high,.08),RUST,steel)
	for y: float in [.35,.8,1.2]: _box(target,t,at+Vector3(-.67,y,0.),Vector3(.05,.05,1.3),RUST,steel)


# Whoever came here every evening. His lamp still stands behind the chair.
static func _seat(target,t: Transform3D,life: Life,loose: Loose) -> void:
	var steel: int = target.Finish.STEEL
	# Low behind her, so that the plank shines and she stands dark before the sky.
	Lots.flood(target,t,Vector3(1.75,1.0,-4.6),Vector3(-1.75,-.25,6.6),46.,2.4,life)
	# A folding chair that looks out.
	var chair := Transform3D(Basis(UP,.22),Vector3(-2.1,0.,-1.6))
	var c := t*chair
	_box(target,c,Vector3(0.,.44,0.),Vector3(.48,.035,.44),"8f4a3e")
	_box(target,c,Vector3(0.,.80,-.27),Vector3(.48,.34,.03),"8f4a3e",0,false,Basis(Vector3.RIGHT,-.2))
	for x: float in [-1.,1.]:
		_bar(target,c,Vector3(x*.25,0.,.22),Vector3(x*.25,.98,-.31),.028)
		_bar(target,c,Vector3(x*.25,0.,-.28),Vector3(x*.25,.44,.2),.028)
	target.hold(&"wood",Lots.block(Vector3(.5,.46,.5)),c*Transform3D(Basis.IDENTITY,UP*.23))
	# A telescope on three legs.
	var eye := Vector3(-1.45,1.32,-.75)
	for i in 3:
		var out := Vector3.FORWARD.rotated(UP,i*TAU/3.+.4)*.38
		_bar(target,t,eye-UP*.05,Vector3(eye.x,0.,eye.z)+out,.03)
	_box(target,t,eye+Vector3(0.,.05,.1),Vector3(.1,.1,.62),"6d6256",steel,false,Basis(Vector3.RIGHT,.16))
	_box(target,t,eye+Vector3(0.,.0,.46),Vector3(.135,.135,.16),DARK,steel,false,Basis(Vector3.RIGHT,.16))
	# A pole with rags that show the wind, and a lantern on it.
	var pole := Vector3(1.55,0.,-.7)
	_bar(target,t,pole,pole+UP*3.1,.06)
	Lots._glow(target,t,pole+Vector3(-.16,1.9,0.),Vector3(.13,.18,.13),"ffb35c")
	_bar(target,t,pole+UP*2.05,pole+Vector3(-.2,2.05,0.),.03)
	target.lamps.append(t*(pole+Vector3(-.4,1.8,0.)))
	for i in 3: life.flag(t*(pole+UP*(3.02-i*.34)),t.basis.z.lerp(t.basis.x,.25*(i-1)).normalized(),.95-.12*i,.27,Color(["a5483a","b79a5e","6c7f86"][i]))
	for i in 5: Lots._tin(loose,t,Vector3(-2.75+i*.17,0.,-1.1-.23*(i%3)),i*1.7,i)
	loose.add(Loose.CARTON,t*Transform3D(Basis(UP,.5),Vector3(-2.75,0.,-2.35)))
