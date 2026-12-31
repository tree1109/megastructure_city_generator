extends "res://scripts/assets/environment_assets.gd".Factory
## Closed exterior of an automated factory filling two to eight street blocks.
## The origin is the centre of the footprint at street level, X runs along the
## longer side. Every part is a closed body that sinks into its neighbour, so
## no view shows a gap. City distance keeps the same silhouette with fewer parts.
const BLOCK := 256.
const MARGIN := 34. # Street centre to wall: carriageway, pavement and apron.
const UP := Vector3.UP
# Finish numbers shared with walkthrough_mesh.
const STONE := 0
const METAL := 1
const GLASS := 3
const PAINT := 4
const SHUTTER := 5
const PIPE := 6
const WALLS := ["a39d8f","9b9a93","a99d88","8f9390"]
const DARK := "3f484a"
const STEEL := "56666a"
const OXIDE := "8f5136"
const SIGN := "c9bfa4"
const SHADOW := "2a3032"
const FACES := [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]


class Part:
	var t: Transform3D # Unit body scaled into place.
	var ink: String
	var finish: int
	var drum := false
	var solid := false
	var coarse := false # Also drawn at city distance.


# One painted digit, a unit square scaled to its wall.
class Mark:
	var t: Transform3D
	var digit: int
	var worn: float


var parts: Array[Part] = []
var marks: Array[Mark] = []
var lamps: Array[Transform3D] = []
var beacons := PackedVector3Array()
var plumes := PackedVector4Array() # Mouth position and radius of working vents.
var size: Vector3 # Main body above the street.
var top := 0. # Highest part, for clearance checks.
var number := 0 # Zero where no number was ever painted.
var running: bool
var _rng := RandomNumberGenerator.new()
var _wall: String
var _tall_end: float # Far end of the full-height body along X.


# Height follows the footprint, so a larger works never reads as a flat slab.
static func body(blocks: Vector2i,seed_id: int) -> Vector3:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_id
	var w := maxi(blocks.x,blocks.y)*BLOCK-MARGIN*2.
	var d := mini(blocks.x,blocks.y)*BLOCK-MARGIN*2.
	return Vector3(w,roundf(lerpf(170.,250.,rng.randf())+26.*blocks.x*blocks.y),d)


# `deep` is how far the foundation reaches below the street.
func _init(blocks: Vector2i,style: Style,seed_id: int,deep := 12.) -> void:
	_rng.seed = seed_id
	size = body(blocks,seed_id)
	_wall = WALLS[_rng.randi_range(0,WALLS.size()-1)]
	var tint := _rng.randi_range(2,98)
	running = _rng.randf()<.3
	var h := size.y
	_tall_end = size.x*.5
	match style:
		Style.COOLING: h = roundf(h*.72)
		Style.TWIN: h = roundf(h*.94)
	if style==Style.TWIN: _twin(h,deep)
	else:
		_block(Vector3(0,(h-deep)*.5,0),Vector3(size.x,h+deep,size.z),_wall,STONE,true)
		_dress(Vector3.ZERO,Vector3(size.x,h,size.z),style)
	match style:
		Style.MONOLITH: _roof_low(h)
		Style.COOLING: _towers(h)
		Style.PIPEWORK:
			_roof_low(h)
			_pipes(h)
	size.y = h
	_number(style)
	if running:
		for x: float in [-size.x*.5,_tall_end]:
			for z: float in [-.5,.5]: beacons.append(Vector3(x,h+5.,z*size.z))
	_gates(tint)
	for part in parts:
		var b := part.t.basis
		top = maxf(top,part.t.origin.y+(absf(b.x.y)+absf(b.y.y)+absf(b.z.y))*.5)


func _add(t: Transform3D,ink: String,finish: int,coarse: bool,solid: bool,drum := false) -> void:
	var part := Part.new()
	part.t = t
	part.ink = ink
	part.finish = finish
	part.coarse = coarse
	part.solid = solid
	part.drum = drum
	parts.append(part)


## What a front left of the works: the bare concrete with holes in it, rusty steel,
## no glass, paint or light. `way` points to where the shells came from.
func gut(way: Vector2) -> void:
	lamps.clear()
	plumes.clear()
	beacons.clear()
	marks.clear()
	running = false
	number = 0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(_rng.seed,1945))
	var left: Array[Part] = []
	for part in parts:
		var thin := not part.solid
		if part.finish==PAINT or (thin and rng.randf()<.16): continue
		match part.finish:
			GLASS:
				part.ink = SHADOW
				part.finish = STONE
			STONE:
				var c := Color(part.ink)
				var grey := lerpf(c.get_luminance(),.5,.25)
				part.ink = c.lerp(Color(grey,grey*.985,grey*.94),.75).to_html(false)
			_: part.ink = ["7a4327","8f5136","643f2b","84492c"][rng.randi()%4]
		left.append(part)
	parts = left
	for n: Vector3 in FACES:
		var facing := n.x*way.x+n.z*way.y
		var wide := absf(UP.cross(n).dot(size))
		for i in roundi(wide/90.*clampf(.5+facing,.15,1.5)):
			# Steps of a ragged hole, wider than high, with dark floors behind it.
			var u := rng.randf_range(-.42,.42)*wide
			var y := size.y*rng.randf_range(.12,.85)
			var r := rng.randf_range(4.,8.)+9.*maxf(facing,0.)*rng.randf()
			for k in 7:
				var t := (k-3)/3.6
				_on_face(n,Vector3.ZERO,size,u+rng.randf_range(-.2,.2)*r,y+t*r,2.*r*sqrt(1.-t*t)*rng.randf_range(.84,1.12),r*.42,7.4+.05*(k%2),["262a2a","2f3332"][k%2],STONE,true)
			for k in 4: # Bars that were bent outwards.
				var along := UP.cross(n)
				var from := n*(absf(n.dot(size))*.5+7.)+along*(u+rng.randf_range(-.9,.9)*r)+UP*(y+rng.randf_range(-.8,.8)*r)
				_tube(from,from+n*rng.randf_range(2.,4.)+along*rng.randf_range(-2.,2.)-UP*rng.randf_range(0.,3.),.35,"5e3521",false)


func _block(at: Vector3,extent: Vector3,ink: String,finish := STONE,solid := false,coarse := true) -> void:
	_add(Transform3D(Basis.from_scale(extent),at),ink,finish,coarse,solid)


func _drum(at: Vector3,d: float,h: float,ink: String,finish := METAL,coarse := true,solid := false) -> void:
	_add(Transform3D(Basis.from_scale(Vector3(d,h,d)),at),ink,finish,coarse,solid,true)


# A pipe between two points. Its ends reach into whatever they meet.
func _tube(a: Vector3,b: Vector3,d: float,ink: String,coarse := true) -> void:
	var along := (b-a).normalized()
	var side := along.cross(UP if absf(along.y)<.9 else Vector3.RIGHT).normalized()
	_add(Transform3D(Basis(side*d,along*a.distance_to(b),side.cross(along)*d),(a+b)*.5),ink,PIPE,coarse,false,true)


# A box lying against one face. `u` runs along the wall, `out` leaves it.
func _on_face(n: Vector3,center: Vector3,extent: Vector3,u: float,y: float,w: float,h: float,out: float,ink: String,finish := STONE,coarse := true,solid := false) -> void:
	var along := UP.cross(n)
	var face := center+n*absf(n.dot(extent))*.5
	var sunk := 2.
	var s := (along*w+n*(out+sunk)).abs()+UP*h
	_block(face+along*u+UP*y+n*(out-sunk)*.5,s,ink,finish,solid,coarse)


func _dress(center: Vector3,extent: Vector3,style: Style) -> void:
	var h := extent.y
	# A battered base and a heavy cornice close the block top and bottom.
	_block(center+UP*5.,Vector3(extent.x+9.,18.,extent.z+9.),DARK,STONE,true)
	_block(center+UP*(h-5.),Vector3(extent.x+7.,16.,extent.z+7.),_shade(.86))
	var bands: Array[float] = []
	var steps := roundi(h/38.)
	for n in range(1,steps): bands.append(roundf(h*n/steps))
	for i in bands.size():
		var main := i%2==1
		_block(center+UP*bands[i],Vector3(extent.x+(5. if main else 1.6),4.4 if main else 1.8,extent.z+(5. if main else 1.6)),_shade(.70 if main else .8))
	for side in 4:
		var n: Vector3 = FACES[side]
		var width := absf(UP.cross(n).dot(extent))
		# Every third rib is a full pier. Thin ribs keep the true scale readable.
		var count := maxi(2,roundi(width/66.))*3
		var pitch := width/count
		for i in count+1:
			var end := i==0 or i==count
			var u := (i-count*.5)*pitch
			if end: u -= signf(u)*7.
			var pier := i%3==0
			_on_face(n,center,extent,u,h*.5+2.,15. if end else (8. if pier else 2.4),h-8.,7. if end else (5. if pier else 1.8),_shade(.96 if pier else .86))
		_panels(n,center,extent,pitch,count,bands,side)
		_slits(n,center,extent,pitch,count)


# Slabs cast in another season differ in tone. One closed run of intake
# louvres sits under the cornice, in wall colour so it never reads as glazing.
func _panels(n: Vector3,center: Vector3,extent: Vector3,pitch: float,count: int,bands: Array[float],side: int) -> void:
	for k in count*bands.size()/9:
		var wide := _rng.randi_range(1,2)
		var i := _rng.randi_range(0,count-wide)
		var j := _rng.randi_range(0,bands.size()-2)
		var tall := bands[j+1]-bands[j]-3.
		_on_face(n,center,extent,(i+wide*.5-count*.5)*pitch,(bands[j]+bands[j+1])*.5,pitch*wide-3.,tall,.9+.1*(k%5),_shade(_rng.randf_range(.74,1.1)))
	if side==_rng.randi_range(0,3): return
	var length := _rng.randi_range(2,maxi(3,count/4))
	var first := _rng.randi_range(count/3,count-length)
	var y := bands[-1]+9.
	var u := (first+length*.5-count*.5)*pitch
	_on_face(n,center,extent,u,y,length*pitch-4.,14.,1.4,_shade(.45),METAL)
	for k in 5: _on_face(n,center,extent,u,y-5.4+k*2.7,length*pitch-5.,1.1,2.3,_shade(.72),METAL,k%2==0)


# A works without a crew. A handful of small lookouts, most faces have none.
func _slits(n: Vector3,center: Vector3,extent: Vector3,pitch: float,count: int) -> void:
	for i in _rng.randi_range(0,3):
		var u := (_rng.randi_range(0,count-1)-count*.5+.5)*pitch+_rng.randf_range(-6.,6.)
		var y := roundf(extent.y*_rng.randf_range(.12,.88))
		_on_face(n,center,extent,u,y,6.4,4.,2.2,DARK,METAL)
		_on_face(n,center,extent,u,y,4.6,2.2,2.5,"6f8b90",GLASS,false)
		if running:
			var face := center+n*(absf(n.dot(extent))*.5+2.62)+UP.cross(n)*u+UP*y
			lamps.append(Transform3D(Basis.from_scale((UP.cross(n)*4.2+n*.2).abs()+UP*1.8),face))


func _shade(gain: float) -> String:
	var c := Color(_wall)
	return Color(minf(c.r*gain,1.),minf(c.g*gain,1.),minf(c.b*gain,1.)).to_html(false)


# Works number painted straight onto one or two walls, a digit to each bay
# between piers. Many works never had one, or lost it long ago.
func _number(style: Style) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(_rng.seed,7741))
	if rng.randf()<.4: return
	number = rng.randi_range(2,9) if rng.randf()<.15 else rng.randi_range(10,98)
	if size.x>700. and rng.randf()<.4: number = rng.randi_range(101,489)
	var h := size.y
	var center := Vector3.ZERO
	var extent := Vector3(size.x,h,size.z)
	if style==Style.TWIN:
		extent.x = _tall_end+size.x*.5
		center.x = (_tall_end-size.x*.5)*.5
	var faces := [Vector3.BACK,Vector3.FORWARD]
	if rng.randi()&1: faces.reverse()
	if rng.randf()<.5: faces.resize(1)
	for n: Vector3 in faces:
		var count := maxi(2,roundi(extent.x/66.))
		var pitch := extent.x/count
		var digits := str(number)
		# The hoist shaft bounds the free wall at the low X end of both faces.
		if digits.length()*pitch>size.x*.36-8.: continue
		var steps := roundi(h/38.)
		var first := maxi(1,steps-3)
		if first%2==1 and first>1: first -= 1
		var low := roundf(h*first/steps)
		var high := roundf(h*(first+2)/steps)
		var along := UP.cross(n)
		for i in digits.length():
			var bay := i if n.z>0. else count-digits.length()+i
			var u := (bay+.5-count*.5)*pitch
			# A flush cast panel covers the thin ribs, so the paint lies flat.
			_on_face(n,center,extent,u,(low+high)*.5,pitch-6.,high-low-2.,2.9,_shade(.98))
			var mark := Mark.new()
			mark.digit = int(digits[i])
			mark.worn = rng.randf_range(.25,.8)
			var tall := high-low-12.
			var at := center+n*(extent.z*.5+3.1)+along*u+UP*(low+high)*.5
			mark.t = Transform3D(Basis(along*tall,UP*tall,n),at)
			marks.append(mark)


func _docks() -> int: return clampi(roundi(size.x/150.),3,7)


func _gates(tint: int) -> void:
	for n: Vector3 in [Vector3.BACK,Vector3.FORWARD]:
		# Freight docks in one closed row. People were never expected here.
		var count := _docks()
		var start := size.x*.5-60.-count*36.
		_on_face(n,Vector3.ZERO,size,start+(count-1)*18.,17.,count*36.+10.,34.,9.,DARK,STONE,true,true)
		_on_face(n,Vector3.ZERO,size,start+(count-1)*18.,33.,count*36.+16.,2.4,22.,STEEL,METAL)
		for i in count:
			var u := start+i*36.
			_on_face(n,Vector3.ZERO,size,u,13.,24.,24.,9.8,OXIDE if i==tint%count else STEEL,SHUTTER)
			for side in [-1.,1.]: _on_face(n,Vector3.ZERO,size,u+13.5*side,2.,1.4,4.,13.,SIGN,PAINT,false,true)
			if running: lamps.append(Transform3D(Basis.from_scale(Vector3(5.,.7,.7)),n*(size.z*.5+17.)+UP.cross(n)*u+UP*31.4))
		# Inspection walks for the machines, with a hoist shaft at one end.
		var turn := n.z # Both faces share one shaft line, seen from either side.
		var shaft := -size.x*.5+size.x*.36
		_on_face(n,Vector3.ZERO,size,shaft*turn,size.y*.5+4.,13.,size.y+8.,11.,_shade(.8),STONE,true,true)
		for i in range(1,maxi(2,int(size.y/110.))+1):
			var y := roundf(size.y*i/(maxi(2,int(size.y/110.))+1.))+7.
			var reach := _tall_end-20.-shaft
			_on_face(n,Vector3.ZERO,size,(shaft+reach*.5)*turn,y,reach,.9,8.,STEEL,METAL)
			_on_face(n,Vector3.ZERO,size,(shaft+reach*.5)*turn,y+1.3,reach,.3,8.1,DARK,METAL,false)


func _roof_low(h: float) -> void:
	# Long plant ridges and a few short stacks, all well inside the parapet.
	var rows := maxi(1,roundi(size.z/210.))
	for r in rows:
		var z := (r-(rows-1)*.5)*size.z/rows
		var span := size.x*_rng.randf_range(.45,.66)
		var x := _rng.randf_range(-.1,.1)*size.x
		var rise := _rng.randf_range(14.,24.)
		_block(Vector3(x,h+rise*.5-2.,z),Vector3(span,rise+4.,70.),_shade(.84),STONE,true)
		_block(Vector3(x,h+rise+1.,z),Vector3(span-12.,4.,40.),STEEL,METAL)
		for i in int(span/64.):
			var at := Vector3(x-span*.5+36.+i*64.,h+rise+4.,z)
			_drum(at,24.,9.,DARK)
			_drum(at+UP*4.6,19.,1.2,SHADOW,METAL,false)
	_stacks(h,_rng.randi_range(2,3))


func _stacks(h: float,count: int,edge := 0.) -> void:
	var side := 1. if edge>0. or _rng.randi()&1 else -1.
	for i in count:
		var tall := _rng.randf_range(58.,104.)
		var at := Vector3(side*(size.x*.5-34.-i*34.),h,size.z*.5-34.)
		_drum(at+UP*(tall*.5-3.),15.,tall+6.,_shade(.8),STONE,true,true)
		_drum(at+UP*(tall-7.),16.2,5.,OXIDE)
		_drum(at+UP*(tall+.4),12.,1.6,SHADOW,METAL,false)
		if running and i<2: plumes.append(Vector4(at.x,h+tall,at.z,7.))
		if running: beacons.append(at+UP*(tall+2.)+Vector3.RIGHT*7.)


func _towers(h: float) -> void:
	# Two courses of cooling towers with a waist, stacked from closed rings.
	var d := minf(112.,size.z*.42)
	var rows := 1 if size.z<260. else 2
	var count := maxi(2,int((size.x-60.)/(d+26.)))
	var tall := size.y*.46
	_block(Vector3(0,h+4.,0),Vector3(size.x-24.,14.,size.z-24.),_shade(.8),STONE,true)
	for r in rows:
		for i in count:
			var at := Vector3((i-(count-1)*.5)*(size.x-40.)/count,h+8.,(r-(rows-1)*.5)*size.z*.47)
			if _rng.randf()<.1: continue # A tower taken down, only its basin is left.
			var rings := 7
			for k in rings:
				var u := (k+.5)/rings
				var w := lerpf(.80,1.,pow(absf(u-.7)/.7,1.7))
				_drum(at+UP*tall*u,d*w,tall/rings+1.5,_shade(1.06 if k%2 else 1.),STONE,true,true)
			_drum(at+UP*(tall+1.),d*.87,3.,DARK)
			_drum(at+UP*(tall+2.7),d*.75,1.,SHADOW)
			if running and _rng.randf()<.5: plumes.append(Vector4(at.x,at.y+tall,at.z,d*.34))


func _pipes(h: float) -> void:
	# Bundles climb the long faces, run below the cornice and drop again.
	for n: Vector3 in [Vector3.BACK,Vector3.FORWARD]:
		var along := UP.cross(n)
		var face := n*size.z*.5
		# Keep clear of the number at one end and the docks at the other.
		var from := -size.x*.5+size.x*.36+16.
		var to := size.x*.5-60.-_docks()*36.-100.
		var count := maxi(1,roundi((to-from)/190.))
		for bundle in count:
			var u := lerpf(from,to,(bundle+.5)/count)+_rng.randf_range(-14.,14.)
			var reach := _rng.randf_range(80.,130.)
			if u+reach>size.x*.5-40.: reach = 50.
			var high := h*_rng.randf_range(.62,.9)
			for i in 4:
				var r: float = [6.5,6.5,4.,4.][i]
				var ink: String = [OXIDE,STEEL,STEEL,_shade(.8)][i]
				var foot := face+n*(9.+r)+along*(u+i*17.)
				var bend := foot+UP*(high-i*18.)
				_tube(foot+UP*-4.,bend+UP*r,r*2.,ink)
				var turn := bend+along*(reach-i*34.*signf(reach)*.5)
				_tube(bend-along*signf(reach)*r,turn,r*2.,ink)
				_tube(turn+n*r,turn-n*(12.+r*2.),r*2.,ink)
				for y in range(30,int(high),42):
					_on_face(n,Vector3.ZERO,size,u+i*17.,y,r*2.+5.,4.,12.+r*2.,DARK,METAL,i%2==0)
	# One inclined conveyor feeds the short side from its own pit head.
	var a := Vector3(size.x*.5-6.,h*.66,size.z*.18)
	var b := Vector3(size.x*.5+6.,14.,-size.z*.40)
	var d := b-a
	_add(Transform3D(Basis.looking_at(d,UP)*Basis.from_scale(Vector3(15.,13.,d.length()+8.)),(a+b)*.5+Vector3.RIGHT*8.),STEEL,METAL,true,false)
	_block(Vector3(size.x*.5+8.,14.,-size.z*.40),Vector3(24.,34.,34.),_shade(.8),STONE,true)


func _twin(h: float,deep: float) -> void:
	# Two blocks of unequal height face each other across a dark slot. Transfer
	# bridges tie them together and a recessed core closes the gap behind.
	var slot := clampf(size.x*.085,30.,76.)
	var share := .5 if _rng.randf()<.35 else .62
	var first := (size.x-slot)*share
	var second := size.x-slot-first
	_tall_end = first-size.x*.5
	var low := roundf(h*.80)
	for i in 2:
		var wide := first if i==0 else second
		var tall := h if i==0 else low
		var at := Vector3(-size.x*.5+first*.5 if i==0 else size.x*.5-second*.5,0,0)
		_block(at+UP*(tall-deep)*.5,Vector3(wide,tall+deep,size.z),_wall,STONE,true)
		_dress(at,Vector3(wide,tall,size.z),Style.TWIN)
	var middle := -size.x*.5+first+slot*.5
	_block(Vector3(middle,(low-26.-deep)*.5,0),Vector3(slot+8.,low-26.+deep,size.z-64.),SHADOW,STONE,true)
	var count := maxi(3,int(h/64.))
	for i in count:
		var y := low*(i+.8)/(count+.4)
		for side in [-1.,1.]:
			_block(Vector3(middle,y,side*(size.z*.5-14.-(i%3)*5.)),Vector3(slot+10.,13.,15.),OXIDE if i%3==1 else STEEL,METAL)
	_block(Vector3(middle,low-9.,0),Vector3(slot+10.,16.,size.z*.42),_shade(.8))
	_stacks(low,3,size.x*.5)


