extends RefCounted
## Draws the places of back_ways.gd. Everything big enough to matter is a solid
## box, sloped ones too, so that feet and hands find it. What moves by itself or
## answers to the traveller goes to back_way_life.gd.
const Ways := preload("res://scripts/world/ring/back_ways.gd")
const Life := preload("res://scripts/world/view/back_way_life.gd")
const Loose := preload("res://scripts/world/view/loose_view.gd")
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Lots := preload("res://scripts/world/view/back_lot_view.gd")
const HERE := Transform3D.IDENTITY # Laid out in metres of the plan.
const UP := Vector3.UP
const HUT := 2.05 # Low enough to pull oneself up in a long skirt.
const RIM := "8a8d86"
const HOLLOW := "565b58"
const SLAB := "6f736e"
const PALE := Lots.PALE
const RUST := Lots.RUST
const DARK := Lots.DARK
const DRESS := Lots.DRESS


# --- The hollow -----------------------------------------------------------

static func _yard(key: Vector3i) -> Vector3: return Ways.corner(key)+Vector3(Ways.YARD_AT.x,0.,Ways.YARD_AT.y)


## Walls, floor and what fell in. Drawn with the deck, like a sunken street.
static func pits(target,history,key: Vector3i) -> void:
	if not Ways.YARD in Ways.on(history,key): return
	var stone: int = target.Finish.STONE
	var steel: int = target.Finish.STEEL
	var c := _yard(key)
	var half := Ways.HALF
	var deep := Ways.DEEP
	var first: int = target.surfaces.size()
	for side: float in [-1.,1.]:
		# Flush, or the upper band would be in the way of who pulls herself out.
		for band: Array in [[0.,.42,RIM],[.42,deep+.4,HOLLOW]]:
			var h: float = band[1]-band[0]
			target._box(c+Vector3(side*(half.x+.15),-band[0]-h*.5,0.),Vector3(.3,h,half.y*2.+.6),band[2],true,false,Basis.IDENTITY,stone)
			target._box(c+Vector3(0.,-band[0]-h*.5,side*(half.y+.15)),Vector3(half.x*2.,h,.3),band[2],true,false,Basis.IDENTITY,stone)
	target._box(c-UP*(deep+.15),Vector3(half.x*2.,.3,half.y*2.),HOLLOW,true,false,Basis.IDENTITY,stone)
	# The skin hangs down from the near end, gently enough to walk on.
	Lots.slope(target,HERE,c+Vector3(7.14,.06,-2.5),c+Vector3(-.9,-deep-.02,-2.5),4.3,.3,SLAB)
	# A wall panel fell in from the other side and leans on the hut.
	var foot := c+Vector3(-1.15,-deep-.03,1.46)
	var head := c+Vector3(-1.15,HUT,7.43)
	Lots.slope(target,HERE,foot,head,4.1,.22,PALE)
	var way := (head-foot).normalized()
	for s: float in [1.6,3.2,4.8,6.4]: Lots.slope(target,HERE,foot+way*s+UP*.012,foot+way*(s+.09)+UP*.012,4.1,.03,"8f8e84",false)
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	# Rubble in the far corner, out of the way of feet. Under the girder there is
	# only gravel along the wall, or it would hold those who fall in there.
	for i in 15:
		var heap := i<10
		var size := rng.randf_range(.3,.95)*(1. if heap else .4)
		var spot := Vector3(rng.randf_range(2.4,6.4),0.,rng.randf_range(1.6,4.2)) if heap else Vector3(rng.randf_range(-6.95,-6.7),0.,rng.randf_range(-4.2,4.2))
		target._box(c+spot-UP*(deep-size*.2),Vector3(size,size*.55,size*.8),[RIM,HOLLOW,SLAB][i%3],heap,false,Basis.from_euler(Vector3(rng.randf_range(-.4,.4),rng.randf()*TAU,rng.randf_range(-.35,.35))),stone)
	# Layers of the broken edge, and the steel in it.
	for i in 34:
		var end := i%2==0
		var side := 1. if rng.randf()<.5 else -1.
		var s := rng.randf_range(-.95,.95)
		var q := c+(Vector3(s*half.x,0.,side*half.y) if end else Vector3(side*half.x,0.,s*half.y))
		# Not under the girder, the slab or the panel.
		var on := q-c
		if absf(on.x+5.2)<.8 or (on.x>6. and on.z<0.) or (on.z>4. and absf(on.x+1.15)<2.5): continue
		var inward := Vector3(0,0,-side) if end else Vector3(-side,0,0)
		var size := Vector3(rng.randf_range(.4,1.1),.09,rng.randf_range(.35,.8))
		target._box(q+inward*size.z*.18-UP*.14,size,[RIM,SLAB][i%2],false,false,Basis(inward.cross(UP),-rng.randf_range(.2,.5))*Basis(UP,rng.randf()*TAU),stone)
		if i%3: target._box(q+inward*.3-UP*.28,Vector3(.025,.025,rng.randf_range(.5,1.2)),RUST,false,false,Basis.looking_at(inward+inward.cross(UP)*rng.randf_range(-.4,.4)-UP*rng.randf_range(0.,.7),UP),steel)
	# A water main broke with it.
	target._box(c+Vector3(5.3,-1.,3.6),Vector3(.4,.4,1.9),RUST,false,false,Basis.IDENTITY,steel)
	# Two flanges and a web: somebody laid it across.
	var long := half.y*2.+1.7
	var beam := c+Vector3(-5.2,0.,0.)
	target._box(beam+UP*.035,Vector3(.34,.03,long),RUST,false,false,Basis.IDENTITY,steel)
	target._box(beam-UP*.10,Vector3(.05,.24,long),"5b3a29",false,false,Basis.IDENTITY,steel)
	target._box(beam-UP*.235,Vector3(.34,.03,long),RUST,false,false,Basis.IDENTITY,steel)
	target.hold(&"metal",Lots.block(Vector3(.34,.30,long)),Transform3D(Basis.IDENTITY,beam-UP*.10))
	for i in range(first,target.surfaces.size()): target.surfaces[i].r += target.LOCAL_DETAIL


# --- On the street --------------------------------------------------------

static func draw(target,infill: Plan,history,near: bool) -> void:
	var kinds := Ways.on(history,infill._key) if infill.grown else []
	if kinds.is_empty() and infill.lots.is_empty(): return
	var life := Life.new() if near else null
	var loose := Loose.new() if near else null
	if Ways.YARD in kinds: _hut(target,_yard(infill._key),life,loose)
	if Ways.PASSAGE in kinds: _passage(target,Ways.corner(infill._key),life,loose)
	if Ways.GAP in kinds: _gap(target,Ways.corner(infill._key),life,loose)
	if Ways.MOUND in kinds: _mound(target,Ways.corner(infill._key),life,loose)
	for lot in infill.lots: Lots.draw(target,lot,float(infill._key.y),life,loose)
	if near: Lots.settle(target,life,loose)


static func _hut(target,c: Vector3,life,loose) -> void:
	var stone: int = target.Finish.STONE
	var steel: int = target.Finish.STEEL
	# The hut that the panel leans on.
	var hut := c+Vector3(-1.15,0.,9.42)
	target._box(hut+UP*HUT*.5,Vector3(4.5,HUT,4.),"9b9a8f",true)
	# What stands of a shed: a pale screen for shadows from the hollow.
	for part: Array in [[-.55,3.2,5.4],[2.65,2.7,4.9],[5.35,2.1,4.1],[7.45,1.4,2.1]]:
		target._box(c+Vector3(-11.2,part[2]*.5,part[0]+part[1]*.5),Vector3(.26,part[2],part[1]),PALE,true)
	# Steps for those who do not want to hang.
	for step: Array in [[Vector3(1.72,0.,10.6),1.1,0],[Vector3(2.9,0.,10.6),.55,1]]: Lots.crate(target,HERE,c+step[0],Vector3(1.16,step[1],1.2),step[2])
	if not life: return
	var first: int = target.surfaces.size()
	for x: float in [-.62,.62]: target._box(hut+Vector3(x,.94,2.03),Vector3(1.16,1.8,.07),"5d6a66",false,false,Basis.IDENTITY,steel)
	target._box(hut+Vector3(0.,HUT-.07,0.),Vector3(4.62,.08,4.12),"77776d",false,false,Basis.IDENTITY,stone)
	target._box(hut+Vector3(2.28,1.35,-.9),Vector3(.09,.7,1.),DARK,false,false,Basis.IDENTITY,steel)
	target._box(hut+Vector3(1.55,1.45,2.06),Vector3(.34,.34,.03),"d0a13c",false,false,Basis.IDENTITY,target.Finish.PAINT)
	# Its lamp, on a pole at the far corner.
	var pole := hut+Vector3(-1.9,HUT,1.7)
	target._box(pole+UP*1.2,Vector3(.07,2.4,.07),DARK,false,false,Basis.IDENTITY,steel)
	target._box(pole+Vector3(.3,2.4,-.3),Vector3(.5,.1,.5),DARK,false,false,Basis(UP,PI*.25),steel)
	target._box(pole+Vector3(.34,2.33,-.34),Vector3(.3,.05,.3),"ffcf8a",false,true,Basis(UP,PI*.25))
	target.lamps.append(pole+Vector3(.45,2.1,-.45))
	# Plates where the girder lies on the deck.
	for side: float in [-1.,1.]: target._box(c+Vector3(-5.2,.012,side*(Ways.HALF.y+.62)),Vector3(.9,.03,.8),"5f5148",false,false,Basis(UP,.05*side),steel)
	target.close_from(first)
	# Low on the ground behind the start of the girder: whoever crosses it sees
	# herself walk ahead along the pale wall, larger with every step.
	Lots.flood(target,HERE,c+Vector3(-1.1,.55,-5.75),Vector3(-1.,.10,.72),52.,4.,life)
	# One more at the bottom, or it would be a black hole.
	var deep := c+Vector3(-6.72,-.62,-4.3)
	target._box(deep+Vector3(-.2,.12,0.),Vector3(.2,.05,.05),DARK,false,false,Basis.IDENTITY,steel)
	target._box(deep,Vector3(.14,.2,.14),"ffd9a0",false,true)
	target.lamps.append(deep+Vector3(.2,-.1,.2))
	life.girder(c+Vector3(-5.2,.05,0.),Vector3.BACK,Ways.HALF.y)
	life.scree(c+Vector3(-1.15,-Ways.DEEP-.03,1.46),c+Vector3(-1.15,HUT,7.43),2.05)
	# To kick, some of it over the edge.
	for i in 3: loose.add(Loose.CONE,Transform3D(Basis(UP,i*.7),c+Vector3(-6.4+i*1.55+.5*float(i>0),0.,-5.5-.25*(i%2))))
	for i in 5: loose.add(Loose.CAN,Transform3D(Basis(UP,i*1.9)*(Basis(Vector3.BACK,PI*.5) if i%2 else Basis.IDENTITY),c+Vector3(-3.6+i*.42,-Ways.DEEP+(.038 if i%2 else 0.),-1.+.5*(i%3))),[Color("b9c4c0"),Color("d8b48a"),Color("c9968a")][i%3],i%2==0)
	loose.add(Loose.OPEN,Transform3D(Basis(UP,.5),c+Vector3(-2.3,-Ways.DEEP,-3.6)))
	loose.add(Loose.CARTON,Transform3D(Basis(UP,-.3),c+Vector3(3.9,0.,9.6)))


# What came out of the station below. Each side of it asks for another way up or
# down: at a walk, with an effort, on all fours, or not at all.
static func _mound(target,o: Vector3,life,loose) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 60606
	var at := o+Vector3(Ways.MOUND_AT.x,0.,Ways.MOUND_AT.y)
	Lots.heap(target,Transform3D(Basis(Vector3.BACK,UP,Vector3.LEFT),at),Ways.MOUND_HIGH,Vector2(2.2,2.6),life,loose,rng)


# --- Behind the houses ----------------------------------------------------

# Between two sheds: curtains across the whole way, and things on the ground.
static func _passage(target,o: Vector3,life,loose) -> void:
	if not life: return
	var x := 252.9
	Lots.line(target,HERE,o+Vector3(x,2.75,182.35),o+Vector3(x,2.75,186.85))
	for i in 10: life.cloth(o+Vector3(x,2.72,182.72+i*.42),Vector3.BACK,.40,1.75+.12*(i*7%3),Vector2(.32+i*.42,4.08-i*.42),Color(DRESS[i*3%5]))
	Lots.flood(target,HERE,o+Vector3(249.6,.55,185.6),Vector3(1.,.10,-.10),46.,5.,life)


static func _gap(target,o: Vector3,life,loose) -> void:
	var steel: int = target.Finish.STEEL
	# Casings on both walls leave just enough for a shoulder first.
	target._box(o+Vector3(17.6,1.15,182.42),Vector3(3.,2.3,.2),"5f6d6c",true,false,Basis.IDENTITY,steel)
	target._box(o+Vector3(17.6,1.05,183.26),Vector3(3.,2.1,.2),"6d6256",true,false,Basis.IDENTITY,steel)
	if not life: return
	var x := 3.6
	Lots.line(target,HERE,o+Vector3(x,2.9,182.),o+Vector3(x,2.9,187.))
	for i in 3: life.cloth(o+Vector3(x,2.87,183.+i*1.35),Vector3.BACK,1.05,1.5+.15*(i%2),Vector2(.88+i*1.35,3.9-i*1.35),Color(DRESS[(i*2+1)%5]))
	for i in 7: loose.add(Loose.CAN,Transform3D(Basis(UP,i*1.7)*(Basis(Vector3.BACK,PI*.5) if i%3 else Basis.IDENTITY),o+Vector3(1.2+i*.62,.038 if i%3 else 0.,183.9+.55*(i%3))),[Color("b9c4c0"),Color("d8b48a"),Color("c9968a")][i%3],i%3==0)
	for i in 3: loose.add([Loose.CARTON,Loose.OPEN,Loose.CARTON][i],Transform3D(Basis(UP,.3-.4*i),o+Vector3(5.2+i*.85,0.,182.75+.25*(i%2))))
	loose.add(Loose.BOX,Transform3D(Basis(UP,.5),o+Vector3(5.25,.45,182.8)),Color.WHITE,false)
	for i in 3: loose.add(Loose.CARTON,Transform3D(Basis(UP,.1*i),o+Vector3(2.4+i*.74,0.,186.35)))
	# Lamps on the wall before the narrow part and before the ledge, and one that
	# shows from afar that the way goes on up there.
	for spot: Vector3 in [Vector3(13.9,2.62,182.16),Vector3(23.4,3.1,182.16)]:
		var at := o+spot
		target._box(at,Vector3(.12,.16,.3),DARK,false,false,Basis.IDENTITY,steel)
		target._box(at+Vector3(0.,-.03,.2),Vector3(.14,.2,.14),"ffcf8a",false,true)
		target.lamps.append(at+Vector3(0.,-.12,.5))
	var foot := o+Vector3(25.8,1.5,184.6)
	target._box(foot+UP*1.7,Vector3(.09,3.4,.09),DARK,false,false,Basis.IDENTITY,steel)
	target._box(foot+Vector3(.35,3.35,0.),Vector3(.8,.08,.14),DARK,false,false,Basis.IDENTITY,steel)
	target._box(foot+Vector3(.6,3.3,0.),Vector3(.3,.05,.12),"ffcf8a",false,true)
	target.lamps.append(foot+Vector3(.6,3.05,0.))
