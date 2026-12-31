extends RefCounted
## Geometry of one unit of a treatment plant, on the pad of its bay. Water
## passes six units in turn. Local axes follow the grid. Y is zero on the pad.
const Plan := preload("res://scripts/world/ring/sewage_plan.gd")
const Yard := preload("res://scripts/world/ring/industrial_yard.gd")
const UP := Vector3.UP
const METAL := 1
const GLASS := 3
const SHUTTER := 5
const CONCRETE := "8a8f8a"
const DARK := "4b5150"
const STEEL := "43565b"
const OXIDE := "8a4f38"
const MAIN := "6b4a34" # As the mains inside the city.
const YELLOW := "b98a3c"
const FOUL := "3f4630"
const MURK := "4c5a3c"
const CLEAN := "35565a"
const BUBBLE := "67735a"
const NAMES := ["進水站","初沉池","曝氣池","二沉池","消化槽","污泥與控制站"]
const TITLES := ["進水站","初沉池","曝氣池","二沉池","消化槽","控制站"]
const BASIN := 6.4 # Walls of the open tanks.
var _yard # IndustrialYard collecting the parts.
var _detail: bool
var _old: bool
var _rng: RandomNumberGenerator


func _init(yard,unit: Plan.Unit,evolved: bool,details: bool) -> void:
	_yard = yard
	_detail = details
	_old = evolved
	_rng = yard._rng
	match unit.step:
		0: _intake()
		1: _clarifiers(FOUL,50.)
		2: _aeration()
		3: _clarifiers(CLEAN,56.)
		4: _digesters()
		5: _control()
	_ramp(unit.drop)
	if unit.next.is_finite(): _transfer(unit.next)


func _box(at: Vector3,size: Vector3,ink: String,finish := 0,solid := true,turn := Basis.IDENTITY) -> void:
	_yard._piece(at,size,ink,finish,solid,turn)


func _drum(at: Vector3,d: float,h: float,ink: String,solid := false) -> void:
	_yard._drum(at,d,h,ink,solid)


# Round section between two points.
func _pipe(a: Vector3,b: Vector3,d: float,ink := MAIN) -> void:
	_yard._piece((a+b)*.5,Vector3(d,a.distance_to(b),d),ink,METAL,false,upright(b-a),true)


# A basis whose Y axis runs along a pipe.
static func upright(axis: Vector3) -> Basis:
	var y := axis.normalized()
	var x := y.cross(UP).normalized() if absf(y.y)<.99 else Vector3.RIGHT
	return Basis(x,y,x.cross(y))


func _rail(a: Vector3,b: Vector3) -> void:
	if not _detail: return
	var turn := Basis.looking_at(b-a,UP)
	for h: float in [.58,1.12]: _box((a+b)*.5+UP*h,Vector3(.09,.09,a.distance_to(b)),YELLOW,METAL,false,turn)
	var n := maxi(1,roundi(a.distance_to(b)/6.))
	for i in n+1: _box(a.lerp(b,float(i)/n)+UP*.56,Vector3(.09,1.12,.09),YELLOW,METAL,false)


# From the pad to the ground on the road side. The foot runs on below grade.
func _ramp(drop: float) -> void:
	var fall := maxf(drop,1.)+1.5
	var run := clampf(fall*3.4,9.,40.)
	var slope := atan2(fall,run)
	var turn := Basis(Vector3.RIGHT,-slope)
	var half := Vector2(run,fall).length()*.5
	var middle := Vector3(48,-fall*.5,-70.-run*.5)
	_box(middle-turn.y*.6,Vector3(9,1.2,half*2.+.6),CONCRETE,0,true,turn)


# Elevated main to the next unit, high enough for the roads between them.
func _transfer(next: Vector3) -> void:
	var d := Vector3(next.x,0,next.z).normalized()
	var side := UP.cross(d)
	var y := 17.5
	var a := d*66.+side*58.
	var b := d*190.+side*58.
	var end := UP*(next.y+y)
	_pipe(a+UP*2.,a+UP*(y+2.),5.)
	_pipe(a+UP*y,b+end,5.)
	_pipe(b+end+UP*2.,b+UP*(next.y+2.),5.)
	for t: float in [.06,.5,.94]:
		# Clear of a collector 64 m off the lattice on either side.
		var p := (a+UP*y).lerp(b+end,t)
		for k: float in [-1.,1.]: _box(p+side*k*4.4-UP*19.,Vector3(1.8,40.,1.8),STEEL,METAL)
		_box(p-UP*3.4,Vector3.ONE*1.5+Vector3(absf(side.x),0,absf(side.z))*9.,STEEL,METAL,false)
	if _detail:
		for i in 9:
			var p := (a+UP*y).lerp(b+end,(i+.5)/9.)
			var axis := (a+UP*y).direction_to(b+end)*.35
			_pipe(p-axis,p+axis,5.7,OXIDE)


func _intake() -> void:
	# The main drops into a stilling tower, then runs through the screens.
	_box(Vector3(-52,16,-52),Vector3(27,32,27),CONCRETE)
	_box(Vector3(-52,32.4,-52),Vector3(29,1.4,29),DARK)
	for k: float in [-1.,1.]: _box(Vector3(-52+k*9,20,-38.4),Vector3(4,12,.5),"293538",GLASS,false)
	_box(Vector3(-30,9,-52),Vector3(24,8,14),CONCRETE)
	# Four inclined screw pumps lift the sewage to the hall.
	for i in 4:
		var x := -47.+i*11.
		var a := Vector3(x,2,-29)
		var b := Vector3(x,16.5,8)
		_pipe(a,b,6.6,STEEL)
		_box(Vector3(x-4.4,6.4,-10),Vector3(1.1,13,38),CONCRETE)
		_box(b+Vector3(0,1,4),Vector3(7.4,7,7),OXIDE,METAL)
	_box(Vector3(-2.4,6.4,-10),Vector3(1.1,13,38),CONCRETE)
	_box(Vector3(-28,10,30),Vector3(62,20,36),"797c77")
	_box(Vector3(-28,20.6,30),Vector3(64,1.4,38),DARK)
	for i in 4: _box(Vector3(-50+i*15,12.5,48.2),Vector3(9.6,5,.5),"293538",GLASS,false)
	_box(Vector3(-28,3.4,48.2),Vector3(9,6.8,.4),OXIDE,SHUTTER,false)
	# Grit chambers.
	for z: float in [-24.,28.]:
		_drum(Vector3(38,4.6,z),40.,9.2,CONCRETE,true)
		_drum(Vector3(38,9.4,z),36.5,.3,FOUL)
		_drum(Vector3(38,9.,z),6.,8.,STEEL)
		_box(Vector3(38,11.2,z),Vector3(41,1.,3.2),DARK,METAL)
		for k: float in [-1.,1.]: _rail(Vector3(18,11.7,z+k*1.5),Vector3(58,11.7,z+k*1.5))
	_pipe(Vector3(4,14,-24),Vector3(19,8,-24),5.)
	_pipe(Vector3(4,14,28),Vector3(19,8,28),5.)


# Round settling tanks with a bridge that once swept them.
func _clarifiers(ink: String,d: float) -> void:
	for x: float in [-32.,32.]:
		for z: float in [-32.,32.]:
			var foot := Vector3(x,0,z)
			var dry := _old and _rng.randf()<.35
			_drum(foot+UP*BASIN*.5,d,BASIN,CONCRETE,true)
			_drum(foot+UP*(BASIN+.1),d-2.6,.3,DARK if dry else ink)
			if not dry: _drum(foot+UP*(BASIN+.2),d*.28,.3,"5c6549")
			_drum(foot+UP*BASIN*.8,5.4,BASIN*1.6,STEEL)
			var turn := Basis(UP,_rng.randf()*TAU)
			var lost := _old and _rng.randf()<.3
			if lost:
				# One end of the bridge lies in the tank.
				_box(foot+turn*Vector3(0,BASIN+1.8,d*.25),Vector3(3.2,1.1,d*.5),OXIDE,METAL,true,turn*Basis(Vector3.RIGHT,.12))
				continue
			_box(foot+turn*Vector3(0,BASIN+3.4,d*.25),Vector3(3.2,1.1,d*.52),DARK,METAL,true,turn)
			_box(foot+turn*Vector3(0,BASIN+1.8,d*.49),Vector3(4.2,3.,2.4),YELLOW,METAL,true,turn)
			for k: float in [-1.5,1.5]: _rail(foot+turn*Vector3(k,BASIN+3.95,0),foot+turn*Vector3(k,BASIN+3.95,d*.5))
			_rail(foot+turn*Vector3(-1.5,BASIN+3.95,-.6),foot+turn*Vector3(1.5,BASIN+3.95,-.6))
	# Splitter box in the middle, and the pipes to each tank.
	_box(UP*5.,Vector3(11,10,11),CONCRETE)
	for x: float in [-1.,1.]:
		for z: float in [-1.,1.]: _pipe(Vector3(x*3,2.4,z*3),Vector3(x*13,2.4,z*13),3.2)
	_box(Vector3(60,4.4,0),Vector3(10,8.8,15),"737f86")
	_box(Vector3(60,9,0),Vector3(11,.8,16),DARK)


# Long lanes, some still bubbling. Air comes down from the blower hall.
func _aeration() -> void:
	const N := 5
	var wide := 116./N
	_box(Vector3(-4,BASIN*.5,6),Vector3(118,BASIN,112),CONCRETE)
	for i in N:
		var x := -62.+wide*(i+.5)
		var dry := _old and _rng.randf()<.3
		_box(Vector3(x,BASIN+.05,6),Vector3(wide-3.4,.3,107),DARK if dry else MURK,0,false)
		if not dry:
			for j in 7: _box(Vector3(x+_rng.randf_range(-3.,3.),BASIN+.12,-42.+j*16.),Vector3(_rng.randf_range(7.,wide-6.),.3,_rng.randf_range(4.,11.)),BUBBLE,0,false)
		_pipe(Vector3(x,BASIN+2.6,-46),Vector3(x,BASIN+2.6,58),1.5,YELLOW if i==1 else STEEL)
		if _detail:
			for j in 8: _pipe(Vector3(x,BASIN+2.4,-40.+j*13.),Vector3(x,BASIN,-40.+j*13.),.7,STEEL)
	for i in N+1:
		var x := -62.+wide*i
		_box(Vector3(x,BASIN+.5,6),Vector3(2.4,1.,112),"a0a49d")
		_rail(Vector3(x,BASIN+1.,-49),Vector3(x,BASIN+1.,61))
	_box(Vector3(-4,7,-59),Vector3(112,14,16),"6f777a")
	_box(Vector3(-4,14.5,-59),Vector3(114,1.2,18),DARK)
	for i in 8: _box(Vector3(-53+i*14,9.4,-67.2),Vector3(8,3,.4),"293538",GLASS,false)
	_pipe(Vector3(-60,BASIN+4.6,-48.5),Vector3(54,BASIN+4.6,-48.5),3.4,STEEL)
	for x: float in [-45.,-15.,15.,45.]:
		_drum(Vector3(x,17,-59),5.,5.,OXIDE)
		_drum(Vector3(x,19.8,-59),6.4,.9,DARK)


func _digesters() -> void:
	for x: float in [-32.,32.]:
		for z: float in [-30.,34.]:
			var foot := Vector3(x,0,z)
			_drum(foot+UP*15.,46.,30.,"9a9c90",true)
			_drum(foot+UP*2.5,48.5,5.,CONCRETE)
			_drum(foot+UP*22.,46.8,1.6,OXIDE)
			var burst := _old and x>0. and z>0.
			if burst:
				# Gas lifted this roof long ago.
				_drum(foot+UP*30.1,42.,.4,"1c201d")
				_yard._piece(foot+Vector3(9,31.5,6),Vector3(44,1.4,44),OXIDE,METAL,true,Basis(Vector3(1,0,-.7).normalized(),.2),true)
				continue
			for i in 5:
				var t := (i+1.)/5.
				_drum(foot+UP*(30.+i*1.9+.95),46.*sqrt(1.-t*t*.82),1.9,"868a80")
			_drum(foot+UP*41.,5.,4.,STEEL)
			if not _detail: continue
			for i in 14:
				var turn := Basis(UP,i*TAU/14.)
				_box(foot+turn*Vector3(0,14,23.3),Vector3(1.,28,.8),DARK,METAL,false,turn)
	# Service tower and bridges to the four roofs.
	_box(Vector3(0,19,2),Vector3(11,38,13),"6c7779")
	for i in 4: _box(Vector3(5.6,8.+i*8.,2),Vector3(.3,3,7),"293538",GLASS,false)
	for x: float in [-1.,1.]:
		for z: float in [-1.,1.]:
			var a := Vector3(x*4,31.,2+z*5)
			var b := Vector3(x*18.,31.,2+z*18.)
			_box((a+b)*.5,Vector3(2.8,.7,a.distance_to(b)),DARK,METAL,true,Basis.looking_at(b-a,UP))
	_pipe(Vector3(0,3,-56),Vector3(0,3,58),3.)
	# Flare stack.
	_box(Vector3(60,24,-60),Vector3(2.2,48,2.2),STEEL,METAL)
	_drum(Vector3(60,49,-60),4.,3.,OXIDE)
	_pipe(Vector3(0,5,-56),Vector3(60,5,-60),1.4,YELLOW)


func _control() -> void:
	_box(Vector3(-24,11,-28),Vector3(78,22,38),"7f8583")
	_box(Vector3(-24,22.6,-28),Vector3(80,1.2,40),DARK)
	for level in 3:
		_box(Vector3(-24,5.2+level*6.2,-47.3),Vector3(70,2.4,.4),"293538",GLASS,false)
		_box(Vector3(-24,5.2+level*6.2,-8.7),Vector3(70,2.4,.4),"293538",GLASS,false)
	_box(Vector3(30,17,-28),Vector3(15,34,17),"737b78")
	_box(Vector3(30,30.5,-36.8),Vector3(12,4,.4),"293538",GLASS,false)
	# Sludge silos over a truck lane.
	for i in 4:
		var foot := Vector3(-50.+i*20.,0,34)
		_drum(foot+UP*22.,16.,24.,"8f8a7c" if i%2 else "7d7468",true)
		_drum(foot+UP*8.4,9.,4.,STEEL)
		for x: float in [-6.,6.]:
			for z: float in [-6.,6.]: _box(foot+Vector3(x,5,z),Vector3(1.3,10.5,1.3),STEEL,METAL)
		_drum(foot+UP*34.6,16.8,1.2,DARK)
	_box(Vector3(-20,37.4,34),Vector3(72,2.6,4.6),OXIDE,METAL)
	var a := Vector3(16,37,34)
	var b := Vector3(58,2,34)
	_box((a+b)*.5,Vector3(4.4,3.4,a.distance_to(b)),STEEL,METAL,true,Basis.looking_at(b-a,UP))
	# Clean water leaves through a box culvert.
	_box(Vector3(50,4,62),Vector3(24,8,16),CONCRETE)
	_box(Vector3(50,3,70.2),Vector3(16,5,.4),"171a17",0,false)
	_box(Vector3(50,.9,69.),Vector3(15,.4,3.),CLEAN,0,false)


# One length of the main from the core, on trestles between posts and roads.
static func conduit(run: Plan.Conduit,detail: bool) -> Array[Yard.Part]:
	var result: Array[Yard.Part] = []
	var d := run.a.direction_to(run.b)
	var length := run.a.distance_to(run.b)
	var turn := upright(d)
	_add(result,(run.a+run.b)*.5,Vector3(6.8,length+2.4,6.8),MAIN,turn,true)
	if detail:
		var n := maxi(1,roundi(length/21.))
		for i in n: _add(result,run.a.lerp(run.b,(i+.5)/n),Vector3(7.6,.9,7.6),OXIDE,turn,true)
	if not run.post: return result
	var flat := Basis.looking_at(Vector3(d.x,0,d.z).normalized() if absf(d.y)<.99 else Vector3.FORWARD,UP)
	for k: float in [-1.,1.]: _add(result,run.a+flat.x*k*2.9-UP*27.,Vector3(1.7,48.,2.2),STEEL,flat,false,true)
	_add(result,run.a-UP*4.3,Vector3(9.4,1.9,3.),STEEL,flat)
	return result


static func _add(list: Array[Yard.Part],at: Vector3,size: Vector3,ink: String,turn: Basis,tube := false,solid := false) -> void:
	var part := Yard.Part.new()
	part.frame = Transform3D(turn,at)
	part.size = size
	part.ink = ink
	part.finish = METAL
	part.solid = solid
	part.round_body = tube
	list.append(part)
