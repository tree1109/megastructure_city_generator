extends RefCounted
## Shared geometry for streamed and batched ground works. All dimensions
## include an embedded plinth. The front edge faces the freight road.
const District := preload("res://scripts/world/ring/service_district.gd")
const UP := Vector3.UP
const METAL := 1
const GLASS := 3
const SHUTTER := 5
const PIPE := 6
const STEEL := "43565b"
const OXIDE := "ac5833"
const BRASS := "d9994b"
const GRIME := "353b38"

class Part:
	var frame: Transform3D
	var size: Vector3
	var ink: String
	var finish: int
	var solid: bool
	var round_body: bool

var parts: Array[Part] = []
var _base: Transform3D
var _detail: bool
var _rng := RandomNumberGenerator.new()


func _init(yard: District.Yard, ground: float, evolved: bool, details: bool) -> void:
	var p := yard.cell*256+Vector2i(152,152)
	_base = Transform3D(Basis(UP,0. if yard.front else PI*.5),Vector3(p.x,ground+1.,p.y))
	_rng.seed = yard.seed_id
	if yard.unit: _base.origin.y = yard.unit.level
	_detail = details
	var h := yard.height-2.
	_piece(Vector3(0,-14,0),Vector3(140,28,140),"646867")
	if yard.kind in [District.Kind.TANKS,District.Kind.DEPOT]: _pipe_rack()
	match yard.kind:
		District.Kind.TANKS: _farm(h)
		District.Kind.DEPOT: _workshop(h)
		District.Kind.RUINS: _derelict(h,evolved)
		District.Kind.SEWAGE: load("res://scripts/world/ring/sewage_works.gd").new(self,yard.unit,evolved,details)


func _piece(at: Vector3,size: Vector3,ink: String,finish := 0,solid := true,orientation := Basis.IDENTITY,drum := false) -> void:
	var part := Part.new()
	part.frame = _base*Transform3D(orientation,at)
	part.size = size
	part.ink = ink
	part.finish = finish
	part.solid = solid
	part.round_body = drum
	parts.append(part)


func _drum(at: Vector3,d: float,h: float,ink: String,solid := false) -> void:
	_piece(at,Vector3(d,h,d),ink,METAL,solid,Basis.IDENTITY,true)


func _pipe_rack() -> void:
	# High pipe bridge over the 16 m carriageway. Supports stand beyond
	# both shoulders, with service shafts on the opposite side.
	for z in [-126,-106,-68]:
		for x in [-42,-30]:
			_piece(Vector3(x,4,z),Vector3(2.6,30,2.6),STEEL,METAL)
		_piece(Vector3(-36,18,z),Vector3(17,2,4),STEEL,METAL,false)
	_piece(Vector3(-36,6,-125),Vector3(18,28,11),"606768")
	for x in [-40,-35,-31]:
		_piece(Vector3(x,20,-81),Vector3(3,3,86),OXIDE if x==-40 else STEEL,PIPE,false)
		if not _detail: continue
		for z in range(-116,-46,8):
			_piece(Vector3(x,20,z),Vector3(3.5,3.5,.65),BRASS,METAL,false)
		_piece(Vector3(x,10,-118),Vector3(3,20,3),OXIDE,PIPE,false)


func _farm(h: float) -> void:
	var color: String = ["9eaa9e","839493","b6ad96","738e88"][_rng.randi_range(0,3)]
	var diameter := _rng.randf_range(51.,60.)
	var bar := h*.55
	for x in [-35,35]:
		for z in [-35,35]:
			var foot := Vector3(x,0,z)
			var tall := h*_rng.randf_range(.68,.94)
			_drum(foot+UP*tall*.5,diameter,tall,color,true)
			_drum(foot+UP*tall*.85,diameter+.4,4.1,OXIDE)
			_drum(foot+UP*tall,diameter+1.,1.6,STEEL)
			_drum(foot+UP*(tall+1.4),diameter*.58,1.7,"7b837e")
			if not _detail: continue
			for i in range(4,int(tall)-3,8):
				_drum(foot+UP*i,diameter+.56,.46,GRIME)
			var face := foot-Vector3.BACK*(diameter*.5+.78)
			for side in [-1,1]:
				_drum(face+Vector3(side*2,tall*.5,0),1.25,tall+2.,BRASS if side>0 else STEEL)
			for i in range(1,int(tall),4):
				_piece(face+UP*i,Vector3(5.7,.42,1.6),STEEL,METAL,false)
		_piece(Vector3(x,bar,0),Vector3(4,2.6,21),OXIDE,PIPE,false)
	_piece(Vector3(0,bar,-35),Vector3(23,2.7,4),STEEL,PIPE,false)
	_piece(Vector3(0,5,-54),Vector3(8,10,18),OXIDE,METAL)


func _workshop(h: float) -> void:
	var body := minf(.63*h,51.)
	var c: String = ["797c77","737f86","908678"][_rng.randi_range(0,2)]
	_piece(Vector3(-11,body*.5,0),Vector3(108,body,119),c)
	_piece(Vector3(-11,body,0),Vector3(111,2,122),STEEL,METAL)
	_piece(Vector3(39,h*.41,26),Vector3(37,h*.82,69),"5c7173",METAL)
	_piece(Vector3(39,h*.82,26),Vector3(39,1.6,71),OXIDE,METAL)
	for x in [-46,-21,4]:
		_piece(Vector3(x,body+2,0),Vector3(14,5,106),"425762",GLASS)
		_piece(Vector3(x,body+5,0),Vector3(16,1,109),"a1a398",METAL,false,Basis(Vector3.BACK,.13))
	for z in [-48,-23]:
		_drum(Vector3(56,h*.47,z),12.,h*.94,"7a6351",true)
		_drum(Vector3(56,h*.82,z),12.5,h*.06,"cec1a0")
		_drum(Vector3(56,h*.94,z),13.5,1.1,GRIME)
		_piece(Vector3(48,body*.62,z),Vector3(13,5,6),OXIDE,PIPE,false)
	for x in [-45,-10,25]:
		_piece(Vector3(x,body*.31,-60),Vector3(24,body*.62,1.4),GRIME,SHUTTER,false)
		_piece(Vector3(x,body*.64,-63),Vector3(29,1.4,9),OXIDE,METAL,false)
	if not _detail: return
	for i in range(-56,60,12):
		_piece(Vector3(-66,body*.5,i),Vector3(2.2,body,2.4),STEEL,METAL)
		_piece(Vector3(-66,body*.76,i+5),Vector3(.7,body*.25,9),STEEL,GLASS,false)
	for i in range(-61,45,17):
		_piece(Vector3(i,body*.5,-60),Vector3(2.7,body,2),STEEL,METAL)
	_piece(Vector3(-11,body*.83,-60),Vector3(108,body*.2,.7),STEEL,GLASS,false)
	for z in [3,14,25,36,47]:
		_drum(Vector3(60,h*.38,z),3.6,h*.76,BRASS if z==14 else OXIDE,true)
		_piece(Vector3(57,h*.76,z),Vector3(10,3.6,3.6),OXIDE,PIPE,false)


func _derelict(h: float,evolved: bool) -> void:
	for i in 3:
		var foot: Vector3 = [Vector3(-39,0,-32),Vector3(32,0,-32),Vector3(1,0,32)][i]
		var depth := 34.
		var width := 40. if i!=2 else 78.
		var tall := h*_rng.randf_range(.62,.89)
		var angle := _rng.randf_range(.16,.43)*(-1. if i==0 else 1.)
		if not evolved: angle = 0.
		var rot := Basis(Vector3.BACK,angle)*Basis(UP,.09*i)
		var col: String = ["887c6e","757a75","96927f"][i]
		# Broken open floors: tilted shear core plus surviving floor plates.
		_piece(foot+rot*Vector3(0,tall*.38,7),Vector3(width*.78,tall*.94,13),col,0,true,rot)
		for x in [-.42,.42]:
			var post := tall*(.56 if evolved and x>0. else .92)
			_piece(foot+rot*Vector3(x*width,post*.4,-12),Vector3(3,post*1.2,3),STEEL,0,true,rot)
		for level in range(4,int(tall),9):
			var broken := evolved and level>tall*.5 and (level+i)%4!=0
			var scale_x := .61 if broken else 1.
			var at := Vector3(width*(scale_x-1.)*.5,level,0)
			_piece(foot+rot*at,Vector3(width*scale_x,1.8,depth),col,0,true,rot)
			if not _detail: continue
			_piece(foot+rot*Vector3(0,level+3.8,.25),Vector3(width*.67,5.,.65),GRIME,GLASS,false,rot)
			if broken:
				_piece(foot+rot*(at+Vector3(width*.29,1,-11)),Vector3(6,1,8),OXIDE,METAL,false,rot*Basis(Vector3.BACK,-.54))
	if not evolved: return
	for i in 11:
		var r := Basis(UP,_rng.randf_range(-.5,.5))*Basis(Vector3.RIGHT,_rng.randf_range(-.8,.8))
		_piece(Vector3(_rng.randf_range(-54.,54.),1.,_rng.randf_range(-60.,-52.)),Vector3(15,4,10),"817569",0,true,r)
