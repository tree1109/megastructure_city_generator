extends RefCounted
## Geometry of one quadrant of a special bay. X runs away from the junction
## along one street, Z along the other, Y up from the deck.
const Deck := preload("res://scripts/world/ring/special_deck.gd")
const Wreck := preload("res://scripts/world/ring/special_wreck.gd")
const Part := preload("res://scripts/world/ring/industrial_yard.gd").Part
const UP := Vector3.UP
const STONE := 0
const METAL := 1
const GLASS := 3
const CONCRETE := "8a8f8a"
const DARK := "4b5150"
const STEEL := "43565b"
const OXIDE := "8a4f38"
const YELLOW := "b98a3c"
const WATER := "2f5660"
const SILT := "5c5646"
const LEAF := ["4d6b35","5f7d3c","6c7a3a","46603a"]
const WALL := 5.2 # Height of a basin.
var parts: Array[Part] = []
var _base: Transform3D
var _size: Vector2
var _detail: bool
var _wear: float
var _old: bool
var _seed: int
var _wreck: Wreck
var _rng := RandomNumberGenerator.new()


# `stress` is the condition of the slab today, zero as built. `wreck` says
# what fell here, see special_wreck.gd.
func _init(lot: Deck.Lot,stress: float,evolved: bool,details: bool,wreck: Wreck = null) -> void:
	# Mirrored quadrants turn instead, so that no part is inside out.
	var turn := 0
	for n in 4: if (Vector2(1,1).rotated(n*PI*.5)-lot.corner).length()<.1: turn = n
	var b := Basis(UP,-turn*PI*.5)
	var near := Vector3(lot.area.get_center().x,lot.key.y,lot.area.get_center().y)
	var size := lot.area.size
	if turn&1: size = Vector2(size.y,size.x)
	_base = Transform3D(b,near-b*Vector3(size.x*.5,0,size.y*.5))
	_size = size
	_seed = lot.seed_id
	_rng.seed = _seed
	_detail = details
	_old = evolved
	_wear = stress
	_wreck = wreck if evolved else null
	match lot.kind:
		Deck.RESERVOIR: _reservoir()
		Deck.FARM: _farm(lot.height)
		Deck.UNFINISHED: _unfinished(lot.height)
		Deck.RECYCLING:
			_fence()
			match lot.role:
				0: _receiving(lot.height)
				1: _scrapyard()
				2: _sorting()
				3: _bales()
		Deck.DATA:
			match lot.role:
				0,3: _machines(lot.height)
				1: _cooling()
				2: _reserve_power()
		Deck.MEMORIAL:
			_hedge()
			match lot.role:
				0: _monument(lot.height)
				1,3: _graves()
				2: _niches()
	if _wreck: parts = _wreck.break_up(parts,details,lot.height)


func _box(at: Vector3,size: Vector3,ink: String,finish := STONE,solid := true,turn := Basis.IDENTITY,tube := false) -> void:
	var part := Part.new()
	part.frame = _base*Transform3D(turn,at)
	part.size = size
	part.ink = ink
	part.finish = finish
	part.solid = solid
	part.round_body = tube
	parts.append(part)


func _beam(a: Vector3,b: Vector3,wide: float,high: float,ink := STEEL,solid := true) -> void:
	_box((a+b)*.5,Vector3(wide,high,a.distance_to(b)),ink,METAL,solid,Basis.looking_at(b-a,UP if absf(a.direction_to(b).y)<.99 else Vector3.RIGHT))


func _rail(a: Vector3,b: Vector3) -> void:
	if not _detail: return
	for h: float in [.58,1.12]: _beam(a+UP*h,b+UP*h,.09,.09,YELLOW,false)
	var n := maxi(1,roundi(a.distance_to(b)/6.))
	for i in n+1: _box(a.lerp(b,float(i)/n)+UP*.56,Vector3(.09,1.12,.09),YELLOW,METAL,false)


# An open basin with a walk along its rim and a stair on the street side.
func _reservoir() -> void:
	var x := _size.x
	var z := _size.y
	# Nothing holds in a broken basin.
	var dry := _old and _wear>.68 or _wreck!=null
	for side: Array in [[Vector3(x*.5,0,2),Vector3(x,WALL,3)],[Vector3(x*.5,0,z-2),Vector3(x,WALL,3)],[Vector3(2,0,z*.5),Vector3(3,WALL,z-7)],[Vector3(x-2,0,z*.5),Vector3(3,WALL,z-7)]]:
		_box(side[0]+UP*WALL*.5,side[1],CONCRETE)
	var level := WALL*.82 if not _old else WALL*_rng.randf_range(.35,.72)
	if dry:
		# The slab cracked and let the water through to the storey below.
		_box(Vector3(x*.5,.12,z*.5),Vector3(x-7,.24,z-7),SILT,STONE,false)
		for i in 7 if _detail else 0:
			var p := Vector3(_rng.randf_range(10,x-10),.3,_rng.randf_range(10,z-10))
			_box(p,Vector3(_rng.randf_range(5,13),.16,_rng.randf_range(4,9)),"3f3c33",STONE,false,Basis(UP,_rng.randf()*TAU))
	else: _box(Vector3(x*.5,level*.5,z*.5),Vector3(x-7,level,z-7),WATER,GLASS,false)
	# Dividing wall with the sluices.
	_box(Vector3(x*.5,WALL*.5,z*.5+14),Vector3(x-7,WALL,2.6),CONCRETE)
	for i in 3 if _detail else 0: _box(Vector3(x*(.25+i*.25),WALL+1.6,z*.5+14),Vector3(5,3.2,1.4),OXIDE,METAL)
	# Valve house and the main to the storeys below.
	_box(Vector3(15,5.5,13),Vector3(18,11,14),"797c77")
	_box(Vector3(15,11.4,13),Vector3(19.4,.9,15.4),DARK)
	_box(Vector3(15,7.4,5.8),Vector3(11,2.6,.4),"293538",GLASS,false)
	_box(Vector3(28,3.4,13),Vector3(4.2,12,4.2),"496470",METAL,false,Basis(Vector3.BACK,PI*.5),true)
	_box(Vector3(34,1.7,13),Vector3(4.6,3.4,4.6),"496470",METAL,true,Basis.IDENTITY,true)
	# Rain funnel over the far corner.
	_box(Vector3(x-20,11.,z-20),Vector3(4,22,4),STEEL,METAL,true,Basis.IDENTITY,true)
	for i in range(0 if _detail else 2,3): _box(Vector3(x-20,19.+i*1.6,z-20),Vector3(12+i*9,1.6,12+i*9),"6b7578",METAL,false,Basis.IDENTITY,true)
	_climb(Vector3(x*.62,0,.5),WALL)
	# One way back out of each half. Nobody can climb the bare walls.
	_climb(Vector3(x*.62,0,3.5),WALL,1.)
	_climb(Vector3(x*.35,0,z-3.5),WALL)
	for gap: Vector2 in [Vector2(x*.62,3.4),Vector2(x*.35,z-3.4)]:
		_rail(Vector3(3.6,WALL,gap.y),Vector3(gap.x-.1,WALL,gap.y))
		_rail(Vector3(gap.x+2.9,WALL,gap.y),Vector3(x-3.6,WALL,gap.y))
	_rail(Vector3(3.4,WALL,3.6),Vector3(3.4,WALL,z-3.6))
	_rail(Vector3(x-3.4,WALL,3.6),Vector3(x-3.4,WALL,z-3.6))


# A flight along a wall. `at` is the face below its top, `side` points off it.
# The landing starts where the slope reaches it, a body cannot step up.
func _climb(at: Vector3,rise: float,side := -1.) -> void:
	var run := rise*1.9
	var slope := atan2(rise,run)
	var turn := Basis(Vector3.BACK,slope)
	_box(at+Vector3(-run*.5,rise*.5,side*1.2)-turn.y*.25,Vector3(Vector2(run,rise).length()+.4,.5,2.4),DARK,METAL,true,turn)
	_box(at+Vector3(1.5,rise-.25,side*.9),Vector3(3.,.5,3.),DARK,METAL)
	_rail(at+Vector3(-run,0,side*2.3),at+Vector3(0,rise,side*2.3))


# Open racks of planted trays, stacked as high as the side light reaches.
func _farm(room: float) -> void:
	var x := _size.x
	var z := _size.y
	var tiers := clampi(floori((room-6.)/7.),2,5)
	var rows := floori((z-14.)/19.)
	var length := x-22.
	for row in rows:
		var at := 14.+row*19.
		_rng.seed = hash([_seed,row])
		var high := tiers-(row+_rng.randi()%2)%2
		for i in range(0,5,1 if _detail else 4):
			var u := 8.+length*i/4.
			for k: float in ([-5.4,5.4] if _detail else [0.]): _box(Vector3(u,(high*7.+1.)*.5,at+k),Vector3(.8,high*7.+1.,.8),"6c7779",METAL)
		for tier in high:
			# The same losses at every level of detail.
			_rng.seed = hash([_seed,row,tier])
			var y := 1.4+tier*7.
			var fallen := _old and tier>0 and _rng.randf()<.16+_wear*.2
			# A dropped tray rests on the one below without cutting through it.
			var turn := Basis(Vector3.BACK,_rng.randf_range(-1.,1.)*minf(.16,asin(3.1/(length*.5+1.)))) if fallen else Basis.IDENTITY
			if fallen: y -= 2.6
			# From afar the planting stands for its tray.
			if _detail: _box(Vector3(8.+length*.5,y,at),Vector3(length+2.,.7,12.),"7f8583",METAL,true,turn)
			for n in (3 if _detail else 1):
				var wild := _old and _rng.randf()<.45
				if _old and not wild and _rng.randf()<.4: continue # Bare soil.
				var deep := 12./(3 if _detail else 1)
				var tall := _rng.randf_range(1.6,3.2) if wild else _rng.randf_range(.8,1.3)
				_box(Vector3(8.+length*.5,y+.35+tall*.5,at-6.+deep*(n+.5)),Vector3(length*_rng.randf_range(.7,.98),tall,deep*.72),LEAF[_rng.randi()%4],STONE,false,turn)
			# Lamps hang under a tray and light the one below.
			if _detail and tier>0 and not fallen: _box(Vector3(8.+length*.5,y-.44,at),Vector3(length,.18,.5),"d9cfa8",GLASS,false)
	# Clean water comes back up from the treatment plant.
	for i in 2: _box(Vector3(x-8.,6.5,16.+i*17.),Vector3(12,13,12),"738e88",METAL,true,Basis.IDENTITY,true)
	_box(Vector3(x-8.,1.2,z*.5),Vector3(1.6,z-12.,1.6),"496470",METAL,false,Basis(Vector3.RIGHT,PI*.5),true)
	_box(Vector3(x-12.,4.,z-11.),Vector3(17,8,14),"797c77")
	_box(Vector3(x-12.,8.4,z-11.),Vector3(18,.8,15),DARK)


# A frame that was never clad. Beams are the only way across the upper levels.
func _unfinished(room: float) -> void:
	const STOREY := 8.
	var x := _size.x-14.
	var z := _size.y-14.
	var levels := clampi(floori((room-8.)/STOREY),2,5)
	var nx := 4
	var nz := 4
	var tops := []
	for i in nx+1:
		for k in nz+1:
			# The far corner is the tallest.
			var n := clampi(roundi(lerpf(1.,levels,(i+k)/float(nx+nz))+_rng.randf_range(-.6,.8)),1,levels)
			tops.append(n)
			var p := Vector3(7.+x*i/nx,0,7.+z*k/nz)
			if _detail or i%nx==0 or k%nz==0: _box(p+UP*n*STOREY*.5,Vector3(2.,n*STOREY,2.),CONCRETE)
			if _detail:
				for c: Vector2 in [Vector2(-.6,-.6),Vector2(.6,-.6),Vector2(.6,.6),Vector2(-.6,.6)]: _box(p+Vector3(c.x,n*STOREY+1.3,c.y),Vector3(.14,2.6,.14),"7a4327",METAL,false)
	for i in nx+1:
		for k in nz+1:
			var n: int = tops[i*(nz+1)+k]
			var p := Vector3(7.+x*i/nx,0,7.+z*k/nz)
			for side: Vector2i in [Vector2i(1,0),Vector2i(0,1)]:
				if i+side.x>nx or k+side.y>nz: continue
				var other: int = tops[(i+side.x)*(nz+1)+k+side.y]
				var q := Vector3(7.+x*(i+side.x)/nx,0,7.+z*(k+side.y)/nz)
				for level in range(1,mini(n,other)+1):
					if level>1 and _old and _rng.randf()<.12: continue
					# From across the city only the outer faces and tops read.
					var outer := k%nz==0 if side.x else i%nx==0
					if not _detail and (not outer or level<mini(n,other)): continue
					_beam(p+UP*(level*STOREY-.7),q+UP*(level*STOREY-.7),1.5,1.4,OXIDE)
			# Some panels of the lower floors were already cast.
			if i==nx or k==nz: continue
			var least := mini(mini(n,tops[(i+1)*(nz+1)+k]),mini(tops[i*(nz+1)+k+1],tops[(i+1)*(nz+1)+k+1]))
			for level in range(1,least+1):
				var cast := _rng.randf()<=(.8 if level==1 else .42)
				# Head room over the site ramp, and a floor where it arrives.
				if level==1 and i==3 and k in [1,2]: cast = k==2
				if not cast: continue
				_box(p+Vector3(x/nx*.5,level*STOREY-.2,z/nz*.5),Vector3(x/nx-1.4,.4,z/nz-1.4),"8f948e")
	# A site ramp up to the first floor.
	var run := z*.5-2.7 # Up to the edge of the beam.
	var fall := atan2(STOREY,run)
	_box(Vector3(10.4+x*.75,STOREY*.5-.2,9.+run*.5),Vector3(4.2,.4,Vector2(STOREY,run).length()),DARK,METAL,true,Basis(Vector3.RIGHT,-fall))
	for i in 5 if _detail else 0:
		var p := Vector3(_rng.randf_range(12,x),0,_rng.randf_range(12,z))
		for n in _rng.randi_range(2,4): _box(p+UP*(.5+n*.9),Vector3(9,.7,2.6),"9b7b4f" if i%2 else STEEL,METAL,true,Basis(UP,i*.6))
	# Tower crane, if there is air above it.
	var mast := minf(room-4.,levels*STOREY+24.)
	if mast<levels*STOREY+10.: return
	var root := Vector3(_size.x-6.,0,_size.y-6.)
	var knee := levels*STOREY+1.2 if _wreck else mast
	_box(root+UP*knee*.5,Vector3(2.6,knee,2.6),YELLOW,METAL)
	_rng.seed = _seed^77
	var jib := Basis(UP,PI*1.25+_rng.randf_range(-.5,.5))
	if _wreck:
		# The crane buckled above the frame and came down across it.
		var over := jib*Basis(Vector3.RIGHT,.1)
		_box(root+UP*(knee+.6)+over*Vector3(0,0,15.),Vector3(2.4,2.4,33.),YELLOW,METAL,true,over)
		var across := over*Basis(UP,.9)*Basis(Vector3.RIGHT,.05)
		_box(root+UP*(knee+2.6)+over*Vector3(0,0,24.),Vector3(1.8,2.,30.),YELLOW,METAL,false,across)
		return
	_box(root+UP*mast+jib*Vector3(0,0,20),Vector3(1.8,2.,58),YELLOW,METAL,false,jib)
	_box(root+UP*(mast-1.5)-jib*Vector3(0,0,7),Vector3(4,3,4),CONCRETE,STONE,false,jib)
	_box(root+UP*(mast-9.)+jib*Vector3(0,0,36),Vector3(.12,18,.12),DARK,METAL,false)


# Loose material. The core carries weight, the pieces on it are only seen.
func _heap(at: Vector3,wide: Vector2,high: float,inks: Array) -> void:
	for i in 4:
		var f := 1.-i*.23
		_box(at+UP*high*(i+.5)*.25,Vector3(wide.x*f,high*.25,wide.y*f),inks[i%inks.size()],STONE,true,Basis(UP,_rng.randf_range(-.22,.22)))
	for i in 26 if _detail else 0:
		var u := _rng.randf()
		var way := Basis(UP,_rng.randf()*TAU)*Vector3.BACK
		var p := at+Vector3(way.x*wide.x,0,way.z*wide.y)*.5*(1.-u*.8)+UP*high*(u*.92+.06)
		_box(p,Vector3(_rng.randf_range(1.,5.),_rng.randf_range(.3,1.4),_rng.randf_range(.8,2.6)),inks[_rng.randi()%inks.size()],METAL,false,Basis.from_euler(Vector3(_rng.randf_range(-.7,.7),_rng.randf()*TAU,_rng.randf_range(-.6,.6))))


const SCRAP := ["6d4a38","59605f","7d5a3f","4a5152"]
const RUBBLE := ["7f7d74","6b6a64","8c887c"]
const RAGS := ["6b6f78","7a6250","55606a","85795f"]


# Plates on the two street sides, with a way in beside the junction corner.
func _fence() -> void:
	for along: Array in [[Vector3.RIGHT,_size.x],[Vector3.BACK,_size.y]]:
		var way: Vector3 = along[0]
		var turn := Basis.IDENTITY if way.x>0. else Basis(UP,-PI*.5)
		for span: Array in [[2.,.3],[.58,1.]]:
			var from: float = span[0] if span[0]>1. else span[0]*along[1]
			var to: float = span[1]*along[1]
			_box(way*(from+to)*.5+UP*1.7,Vector3(to-from,3.4,.5),OXIDE if _seed&1 else "5e6c6c",METAL,true,turn)
			for i in ceili((to-from)/9.)+1 if _detail else 0: _box(way*minf(from+i*9.,to)+UP*1.9,Vector3(.6,3.8,.9),DARK,METAL,false,turn)


# Waste of the upper storeys falls down a chute into the receiving hall.
func _receiving(room: float) -> void:
	var x := _size.x
	var z := _size.y
	var at := Vector3(x*.56,0,z*.58)
	# Three walls and a roof. The street side stands open.
	_box(at+Vector3(0,9,23),Vector3(64,18,2),"747a76",METAL)
	for side: float in [-1.,1.]: _box(at+Vector3(side*31,9,0),Vector3(2,18,48),"747a76",METAL)
	for side: float in [-1.,1.]: _box(at+Vector3(side*20.5,18.6,0),Vector3(23,1.2,50),DARK,METAL)
	for side: float in [-1.,1.]: _box(at+Vector3(0,18.6,side*16.5),Vector3(18,1.2,17),DARK,METAL)
	for i in range(-2,3) if _detail else []: _box(at+Vector3(i*15.,9,-23.6),Vector3(1.2,18,1.2),STEEL,METAL)
	# The deck above ends eight metres over the usable height.
	var high := room+8. if room<192. else 64.
	_box(at+UP*(high+20.)*.5,Vector3(9,high-20.,9),OXIDE,METAL)
	for i in 3: _box(at+UP*(20.+i*2.2),Vector3(17-i*2.8,2.2,17-i*2.8),"6f7774",METAL)
	for n in range(1,ceili((high-20.)/14.)) if _detail else []: _box(at+UP*(20.+n*14.),Vector3(10.6,.8,10.6),STEEL,METAL,false)
	_heap(at+Vector3(0,0,3),Vector2(40,34),14.,SCRAP+RAGS)
	_heap(at+Vector3(-14,0,-30),Vector2(26,16),6.,SCRAP)
	_box(Vector3(12,3.4,14),Vector3(14,6.8,10),"8b8c80")
	_box(Vector3(12,4.2,8.9),Vector3(10,2.,.3),"293538",GLASS,false)


# Three open bunkers under a travelling crane.
func _scrapyard() -> void:
	var x := _size.x
	var z := _size.y
	var wide := (x-14.)/3.
	_box(Vector3(x*.5,3.5,z-6),Vector3(x-12,7,2),CONCRETE)
	for i in 4: _box(Vector3(7.+i*wide,3.5,z*.62),Vector3(1.8,7,z*.76-14.),CONCRETE)
	for i in 3: _heap(Vector3(7.+(i+.5)*wide,0,z*.66),Vector2(wide-5.,z*.5),_rng.randf_range(9.,13.5),[SCRAP,RUBBLE,RAGS][i])
	var gantry := z*_rng.randf_range(.45,.72)
	for side: float in [4.,x-4.]:
		_beam(Vector3(side,17.,8),Vector3(side,17.,z-4),1.6,1.8,YELLOW)
		for i in 4: _box(Vector3(side,8.,10.+i*(z-16.)/3.),Vector3(1.5,16.2,1.5),YELLOW,METAL)
	for k: float in [-2.2,2.2]: _beam(Vector3(3,18.6,gantry+k),Vector3(x-3,18.6,gantry+k),1.1,2.,YELLOW)
	var trolley := x*_rng.randf_range(.3,.7)
	_box(Vector3(trolley,20.2,gantry),Vector3(6,2,6),DARK,METAL)
	if _detail:
		for k: float in [-.8,.8]: _box(Vector3(trolley+k,15.8,gantry),Vector3(.14,7,.14),DARK,METAL,false)
		for i in 4: _box(Vector3(trolley,11.4,gantry)+Basis(UP,i*PI*.5)*Vector3(0,0,1.4),Vector3(2.,3.4,.5),OXIDE,METAL,false,Basis(UP,i*PI*.5)*Basis(Vector3.RIGHT,.4))


# Shredder, inclined belts, magnet drum and the bins they fill.
func _sorting() -> void:
	var x := _size.x
	var z := _size.y
	_box(Vector3(17,6,z*.5),Vector3(18,12,20),"5e6c6c",METAL)
	for i in 3: _box(Vector3(17,12.6+i*1.5,z*.5),Vector3(12+i*3.,1.5,12+i*3.),OXIDE,METAL)
	_heap(Vector3(17,0,z*.82),Vector2(26,24),9.,SCRAP)
	_heap(Vector3(20,0,z*.2),Vector2(28,22),8.,RAGS)
	_belt(Vector3(26,3,z*.5),Vector3(x*.62,17,z*.5))
	_box(Vector3(x*.66,8,z*.5),Vector3(12,16,14),"747a76",METAL)
	_box(Vector3(x*.66,18.4,z*.5),Vector3(5,13,5),DARK,METAL,false,Basis(Vector3.RIGHT,PI*.5),true)
	for side: float in [-1.,1.]:
		_belt(Vector3(x*.66,14,z*.5+side*7.),Vector3(x*.66,13.6,z*.5+side*26.))
		for i in range(-1,2):
			var p := Vector3(x*.66+i*13.,0,z*.5+side*32.)
			_box(p+UP*6.,Vector3(11,12,11),"7f8a84",METAL,true,Basis.IDENTITY,true)
			if _detail: _box(p+UP*12.4,Vector3(11.8,.8,11.8),DARK,METAL,false,Basis.IDENTITY,true)


func _belt(a: Vector3,b: Vector3) -> void:
	_beam(a,b,3.4,1.2,STEEL)
	if not _detail: return
	_beam(a+UP*.75,b+UP*.75,2.4,.3,"2c3132",false)
	for i in range(1,4):
		var p := a.lerp(b,i/4.)
		_box(p*Vector3(1,0,1)+UP*p.y*.5,Vector3(.7,p.y,.7),STEEL,METAL,false)


# Pressed blocks wait in rows for a load that never left.
func _bales() -> void:
	var x := _size.x
	var z := _size.y
	const BALE := Vector3(5.6,3.4,3.8)
	var across := floori((x-24.)/14.)
	for i in across:
		_rng.seed = hash([_seed,i])
		var ink: String = (SCRAP+RAGS)[_rng.randi()%8]
		var lines := floori((z-34.)/BALE.z)
		var high := _rng.randi_range(3,6)
		var at := Vector3(14.+i*14.,0,8.)
		if not _detail:
			_box(at+Vector3(0,high*BALE.y*.5,lines*BALE.z*.5),Vector3(BALE.x,high*BALE.y,lines*BALE.z),ink)
			continue
		for n in lines:
			var stack := high-int(_rng.randf()<.3)-int(_old and _rng.randf()<.25)
			for h in stack: _box(at+Vector3(_rng.randf_range(-.4,.4),(h+.5)*BALE.y,(n+.5)*BALE.z),BALE-Vector3(.2,.12,.2),ink if (n+h)%3 else SCRAP[(n+h)%4],STONE,true,Basis(UP,_rng.randf_range(-.05,.05)))
	# The press stands at the back.
	_box(Vector3(x*.5,5,z-13),Vector3(34,10,15),"5e6c6c",METAL)
	_box(Vector3(x*.5+9,12.5,z-13),Vector3(10,5,11),OXIDE,METAL)
	_box(Vector3(x*.5-26,2,z-13),Vector3(18,4,6),STEEL,METAL)


const SHELL := "59636a"
const PANEL := "6d777c"
const RACK := "4c565a"
const PILOT := "7fc7bd"

# A blind block. The ground floor holds the racks and is open to the street.
func _machines(room: float) -> void:
	const FLOOR := 10.
	var wide := _size.x-10.
	var deep := _size.y-12.
	var at := Vector3(5.+wide*.5,0,6.+deep*.5)
	var top := minf(room-12.,30.+(_seed&3)*7.)
	var door := 5.
	var front := at.z-deep*.5
	_box(at+Vector3(0,FLOOR*.5,deep*.5-1.),Vector3(wide,FLOOR,2),SHELL)
	for side: float in [-1.,1.]:
		_box(at+Vector3(side*(wide*.5-1.),FLOOR*.5,0),Vector3(2,FLOOR,deep-4.),SHELL)
		_box(Vector3(at.x+side*(wide*.25+door*.5),FLOOR*.5,front+1.),Vector3(wide*.5-door,FLOOR,2),SHELL)
	_box(Vector3(at.x,8.,front+1.),Vector3(door*2.,4.,2),DARK,METAL)
	_box(at+UP*(FLOOR+top)*.5,Vector3(wide,top-FLOOR,deep),SHELL)
	# Ribs and louvres. Every wall is closed, there is nobody to look out.
	var ribs := roundi(wide/12.)
	# Bands stand for the louvres from afar.
	for n in 0 if _detail else 2: _box(at+UP*lerpf(FLOOR,top,.3+n*.42),Vector3(wide+1.4,(top-FLOOR)*.2,deep+1.4),PANEL,METAL,false)
	for side: float in [-1.,1.] if _detail else []:
		for i in ribs+1: _box(Vector3(at.x-wide*.5+wide*i/ribs,(FLOOR+top)*.5,at.z+side*deep*.5),Vector3(1.6,top-FLOOR,1.6),DARK,METAL,false)
		for i in ribs+1: _box(Vector3(at.x+side*wide*.5,(FLOOR+top)*.5,at.z-deep*.5+deep*i/ribs),Vector3(1.6,top-FLOOR,1.6),DARK,METAL,false)
	for n in range(1,floori((top-FLOOR)/9.)+1) if _detail else []:
		var y: float = FLOOR+n*9.-4.
		for i in ribs:
			for side: float in [-1.,1.]:
				# Loose panels went first. The frame behind them stays dark.
				var open := _old and _rng.randf()<.08+_wear*.2
				var ink := "1f2527" if open else PANEL
				_box(Vector3(at.x-wide*.5+wide*(i+.5)/ribs,y,at.z+side*deep*.5),Vector3(wide/ribs-2.6,5.6,.7 if open else 1.3),ink,METAL,false)
				_box(Vector3(at.x+side*wide*.5,y,at.z-deep*.5+deep*(i+.5)/ribs),Vector3(.7 if open else 1.3,5.6,deep/ribs-2.6),ink,METAL,false)
	# A strip over the entrance is the only sign on the building.
	_box(Vector3(at.x,8.,front-.2),Vector3(door*2.-1.,.5,.4),"3b4b4b" if _old else PILOT,GLASS,false)
	_box(at+UP*(top+.6),Vector3(wide+1.2,1.2,deep+1.2),DARK,METAL)
	var fans := floori(wide/17.)
	for i in fans:
		for k: float in [-.27,.27]:
			var p := Vector3(at.x-wide*.5+wide*(i+.5)/fans,top+3.6,at.z+deep*k)
			_box(p,Vector3(12,4.8,16),PANEL,METAL)
			if not _detail: continue
			for m: float in [-4.,4.]:
				_box(p+Vector3(0,2.9,m),Vector3(6.6,1.2,6.6),DARK,METAL,false,Basis.IDENTITY,true)
	if _detail: _racks(at,wide,deep,FLOOR)


# Rows of cabinets under cable trays, with an aisle behind the entrance.
func _racks(at: Vector3,wide: float,deep: float,high: float) -> void:
	var rows := floori((wide-14.)/7.)
	var from := at.z-deep*.5+12.
	var bays := floori((deep-20.)/8.)
	for i in rows:
		var x := at.x+(i-(rows-1)*.5)*7.
		for k in bays:
			var p := Vector3(x,2.2,from+k*8.+4.)
			var gone := _old and _rng.randf()<.14
			var tilt := _old and not gone and _rng.randf()<.07+_wear*.1
			var turn := Basis(Vector3.BACK,.32) if tilt else Basis.IDENTITY
			if not gone:
				_box(p,Vector3(2.2,4.4,7.4),RACK,METAL,true,turn)
				# One row in a while still answers to nobody.
				var lit := not _old or _rng.randf()<.05
				for side: float in [-1.12,1.12]: _box(p+turn*Vector3(side,.9,0),Vector3(.08,.12,6.6),PILOT if lit else "3a4443",GLASS if lit else METAL,false,turn)
		_box(Vector3(x,6.4,from+bays*4.),Vector3(1.4,.3,bays*8.),STEEL,METAL,false)
		for k in range(0,bays+1,2): _box(Vector3(x,(6.5+high)*.5,from+minf(k*8.+.2,bays*8.-.2)),Vector3(.12,high-6.5,.12),STEEL,METAL,false)
	for i in range(1,4):
		for k: float in [-.3,.3]: _box(at+Vector3(wide*(i*.25-.5)+3.5,high*.5,deep*k),Vector3(1.5,high,1.5),CONCRETE)
	_box(Vector3(at.x,high-.4,from-5.),Vector3(wide-8.,.2,.7),"58625f" if _old else "cfe0dc",GLASS,false)


# Cooling cells over a common basin, joined by two headers.
func _cooling() -> void:
	var x := _size.x
	var z := _size.y
	for side: float in [5.,z-5.]: _box(Vector3(x*.5,1.1,side),Vector3(x-8.,2.2,1.4),CONCRETE)
	for side: float in [5.,x-5.]: _box(Vector3(side,1.1,z*.5),Vector3(1.4,2.2,z-11.),CONCRETE)
	_box(Vector3(x*.5,.45,z*.5),Vector3(x-11.,.9 if not _old else .5,z-11.),SILT if _old else WATER,STONE if _old else GLASS,false)
	var nx := floori((x-16.)/22.)
	for i in nx:
		for k in 2:
			var p := Vector3(8.+(x-16.)*(i+.5)/nx,0,z*(.27+k*.46))
			for c: Vector2 in [Vector2(-8,-9),Vector2(8,-9),Vector2(8,9),Vector2(-8,9)] if _detail else []: _box(p+Vector3(c.x,3.,c.y),Vector3(1.4,6,1.4),CONCRETE)
			_box(p+UP*(13. if _detail else 10.),Vector3(18,14 if _detail else 20,20),PANEL,METAL)
			for n in 4 if _detail else 0:
				for side: float in [-1.,1.]: _box(p+Vector3(0,8.+n*3.,side*10.2),Vector3(16.4,1.5,.8),DARK,METAL,false,Basis(Vector3.RIGHT,side*.35))
			_box(p+UP*22.2,Vector3(15,4.4,15),SHELL,METAL,true,Basis.IDENTITY,true)
			if not _detail: continue
			_box(p+UP*24.5,Vector3(13,.2,13),"1f2527",METAL,false,Basis.IDENTITY,true)
			var lost := _old and _rng.randf()<.3
			for n in 0 if lost else 3: _box(p+UP*24.7,Vector3(12.4,.2,1.3),"8c9696",METAL,false,Basis(UP,n*PI/3.+_rng.randf()))
	for k: float in [-2.6,2.6]: _box(Vector3(x*.5,4.6,z*.5+k),Vector3(3,x-12.,3),"496470",METAL,false,Basis(Vector3.BACK,PI*.5),true)
	for i in nx*2 if _detail else 0: _box(Vector3(8.+(x-16.)*(i+.5)/(nx*2),1.6,z*.5),Vector3(1.4,3.2,8),STEEL,METAL)


# Standby engines, their fuel and the battery house. No line leaves the
# district from here, which tells it apart from a substation.
func _reserve_power() -> void:
	var x := _size.x
	var z := _size.y
	var n := floori((x-14.)/15.)
	for i in n:
		var p := Vector3(7.+(x-14.)*(i+.5)/n,0,z*.28)
		_box(p+UP*4.4,Vector3(9,7.6,30),"6b6f5c",METAL)
		_box(p+UP*.4,Vector3(10,.8,32),CONCRETE)
		_box(p+Vector3(0,14.,9.),Vector3(2.6,12,2.6),DARK,METAL,true,Basis.IDENTITY,true)
		if not _detail: continue
		_box(p+Vector3(0,9.2,-6.),Vector3(6.5,2.,11.),STEEL,METAL,false)
		var ajar := _old and _rng.randf()<.35
		_box(p+Vector3(-2.2,4.2,-15.2),Vector3(3.6,6.4,.3),"1f2527" if ajar else YELLOW,METAL,false)
		for side: float in [-1.,1.]:
			for m in 3: _box(p+Vector3(side*4.6,5.,-8.+m*8.),Vector3(.4,3.6,5.6),DARK,METAL,false)
	for i in 2:
		var p := Vector3(18.,5.2,z*.62+i*15.)
		_box(p,Vector3(8.4,24,8.4),"8f938a",METAL,true,Basis(Vector3.BACK,PI*.5),true)
		for side: float in [-7.,7.]: _box(p+Vector3(side,-3.4,0),Vector3(2,3.6,7),CONCRETE)
	_box(Vector3(x*.5+17.,7.,z*.76),Vector3(x-46.,14,z*.34),SHELL)
	_box(Vector3(x*.5+17.,14.5,z*.76),Vector3(x-44.5,1,z*.34+1.5),DARK,METAL)
	for i in 4 if _detail else 0: _box(Vector3(38.+(x-52.)*(i+.5)/4.,9.5,z*.59-.1),Vector3((x-52.)/4.-2.,2.6,.7),PANEL,METAL,false)
	# Covered cable run between the engines and the battery house.
	_box(Vector3(x*.5,10.8,z*.53),Vector3(x-10.,1.6,3.4),STEEL,METAL,false)
	for i in 5 if _detail else 0: _box(Vector3(6.+(x-12.)*i/4.,5.,z*.53),Vector3(1,10,1),STEEL,METAL)


const GRANITE := ["7d817e","6a6e6d","8d8c84","5b6162"]
const MARBLE := "a5a69d"
const HEDGE := ["8fae5e","7f9c55"]

# Low hedges leave ways in from the paved cross between the four yards.
func _hedge() -> void:
	for along: Array in [[Vector3.RIGHT,_size.x],[Vector3.BACK,_size.y]]:
		var way: Vector3 = along[0]
		var side := Vector3(way.z,0,way.x)
		var length: float = along[1]
		_box(way*(length*.5-2.)-side*2.5+UP*.05,way*(length+4.)+side*5.+UP*.1,"858880",STONE,false)
		if not _detail:
			_box(way*length*.5+side*1.3+UP*.7,way*length*.94+side*1.5+UP*1.4,HEDGE[0])
			continue
		for i in 8:
			# Clipped once, by now some of it died and the rest grew out.
			var high := 1. if not _old else _rng.randf_range(.8,1.9)
			if i==4 or (_old and _rng.randf()<.2): continue
			_box(way*length*(i+.55)/8.+side*1.3+UP*high*.5,way*length*.112+side*_rng.randf_range(1.2,1.8)+UP*high,HEDGE[_rng.randi()&1])
	if not _detail: return
	_box(Vector3(_size.x*.46,.06,_size.y*.5),Vector3(6,.12,_size.y-4.),"858880",STONE,false)
	_box(Vector3(_size.x*.5,.05,_size.y*.46),Vector3(_size.x-4.,.1,6),"858880",STONE,false)


# Slab with its upper face from a to b, let into the ground at the foot.
func _walkway(a: Vector3,b: Vector3,wide: float) -> void:
	var way := (b-a).normalized()
	var turn := Basis.looking_at(way,UP)
	var foot := a-way*1.2
	_box((foot+b)*.5-turn.y*.2,Vector3(wide,.4,foot.distance_to(b)),MARBLE,STONE,true,turn)
	for side: float in [-1.,1.]:
		_box((a+b)*.5+turn.x*side*(wide*.5+.2)+turn.y*.02,Vector3(.4,.5,a.distance_to(b)),GRANITE[1],STONE,true,turn)


# Two slabs with a gap between them stand on a stepped base.
func _monument(room: float) -> void:
	var at := Vector3(_size.x*.5,0,_size.y*.58)
	for i in 5: _box(at+UP*(.25+i*.5),Vector3(46-i*3.2,.5,34-i*3.2),MARBLE if i%2 else GRANITE[0])
	# The steps are for the eye. Gentle paths lie across them on two sides.
	# On a short plot the one in front stops before the pool.
	_walkway(at-Vector3.BACK*clampf(_size.y*.38-10.5,19.,24.8),at+Vector3(0,2.5,-10.6),7.)
	_walkway(at+Vector3.BACK*24.8,at+Vector3(0,2.5,10.6),7.)
	var high := minf(room-8.,38.)
	for side: float in [-1.,1.]:
		_box(at+Vector3(side*5.2,2.5+high*.5-side*2.,0),Vector3(6.4,high-side*4.,5),GRANITE[3])
		if _detail:
			for n in 6: _box(at+Vector3(side*5.2,5.+n*1.7,-2.6),Vector3(4.6,.5,.3),MARBLE,STONE,false)
	# A shallow pool before it, and the walls of names around it.
	var pool := Vector3(_size.x*.5,.3,_size.y*.2)
	_box(pool,Vector3(30,.6,14),GRANITE[1])
	_box(pool+UP*.32,Vector3(28,.1,12),SILT if _old else WATER,STONE if _old else GLASS,false)
	for side: float in [7.,_size.x-7.]:
		for k in 5 if _detail else 0:
			var p := Vector3(side,2.2,_size.y*(.28+k*.145))
			var fell := _old and _rng.randf()<.12+_wear*.15
			var turn := Basis(Vector3.BACK,PI*.46) if fell else Basis.IDENTITY
			_box(p*Vector3(1,.35 if fell else 1.,1),Vector3(1.2,4.4,_size.y*.145-1.6),GRANITE[3],STONE,true,turn)
			for n in 5 if _detail and not fell else 0: _box(p+Vector3(-signf(side-9.)*.65,1.4-n*.7,0),Vector3(.1,.22,_size.y*.145-3.),MARBLE,STONE,false)
	_box(Vector3(_size.x*.5,2.6,_size.y-4.),Vector3(_size.x-20.,5.2,1.4),GRANITE[1])


# Ranks of plain stones, a few taller ones and the marks of the years.
func _graves() -> void:
	var rows := floori((_size.y-16.)/6.4)
	var plots := floori((_size.x-14.)/4.)
	for row in rows:
		var z := 9.+(row+.5)*6.4
		if absf(z-_size.y*.46)<5.: continue
		_rng.seed = hash([_seed,row])
		if not _detail:
			for half: Array in [[7.,_size.x*.46-5.],[_size.x*.46+5.,_size.x-7.]]:
				_box(Vector3((half[0]+half[1])*.5,.7,z),Vector3(half[1]-half[0],1.4,.6),GRANITE[row%4],STONE,false)
			continue
		for i in plots:
			var x := 7.+(i+.5)*4.
			if absf(x-_size.x*.46)<5.: continue
			var ink: String = GRANITE[_rng.randi()%4]
			var pick := _rng.randf()
			var high := _rng.randf_range(1.3,1.8) if pick<.88 else _rng.randf_range(2.4,3.6)
			var fate := _rng.randf()
			var lean := _rng.randf_range(-.12,.12)
			var turn := Basis.IDENTITY
			var y := high*.5
			if _old:
				if fate<.09: continue
				if fate<.2:
					turn = Basis(Vector3.RIGHT,PI*.47)
					y = .28
				else: turn = Basis(Vector3.BACK,lean)*Basis(Vector3.RIGHT,lean*.7)
			_box(Vector3(x,y,z),Vector3(1.7 if pick<.88 else 1.,high,.45),ink,STONE,true,turn)
			_box(Vector3(x,.12,z-1.9),Vector3(1.9,.24,3.),GRANITE[2] if not _old or fate<.6 else LEAF[2],STONE,false)


# High walls of niches. Ground is scarce, so most ashes rest above it.
func _niches() -> void:
	const TIER := 1.7
	var lines := floori((_size.x-10.)/13.)
	var deep := _size.y-18.
	for i in lines:
		var x := 9.+(i+.5)*(_size.x-14.)/lines
		var tiers := 5+(hash([_seed,i])&3)
		for half: Array in [[.0,.40],[.52,1.]]:
			var long: float = deep*(half[1]-half[0])
			var at := Vector3(x,0,9.+deep*(half[0]+half[1])*.5)
			var high := tiers*TIER+1.2
			_box(at+UP*high*.5,Vector3(2.8,high,long),GRANITE[1])
			if not _detail: continue
			_box(at+UP*(high+.3),Vector3(4.4,.6,long+1.2),GRANITE[3])
			_box(at+UP*.3,Vector3(4.6,.6,long+1.),MARBLE)
			var columns := maxi(1,roundi(long/2.4))
			for side: float in [-1.,1.]:
				for n in tiers+1: _box(at+Vector3(side*1.45,.9+n*TIER,0),Vector3(.5,.18,long),MARBLE,STONE,false)
				for k in columns+1: _box(at+Vector3(side*1.45,.9+tiers*TIER*.5,long*(float(k)/columns-.5)),Vector3(.46,tiers*TIER,.16),MARBLE,STONE,false)
				for m in 9:
					var p := at+Vector3(side*1.42,.9+(_rng.randi()%tiers+.5)*TIER,long*((_rng.randi()%columns+.5)/columns-.5))
					# Some plates were taken away, others got a small offering.
					_box(p,Vector3(.16,TIER-.3,long/columns-.3),"1d2122" if m%3 or not _old else "8a7a55",STONE,false)
