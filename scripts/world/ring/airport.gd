extends RefCounted
## Geometry of one airport, drawn once and handed out bay by bay. In the
## drawing X runs along the strip and Z from the runway to the terminal. The
## runway and its taxiway share one row of bays, so a lost deck breaks both.
const Part := preload("res://scripts/world/ring/industrial_yard.gd").Part
const UP := Vector3.UP
const BAY := 256.
const MARGIN := 34. # Street centre to the outermost paving.
const STONE := 0
const METAL := 1
const ROAD := 2
const GLASS := 3
const PAINT := 4
const SHUTTER := 5
const RUNWAY := -60. # Centre lines.
const TAXI := 60.
const HALF := 30.
const TILE := 16. # Paving breaks off in squares of this size.
const ASPHALT := "3f4547"
const SHOULDER := "565c5c"
const CONCRETE := "888b84"
const WALL := "a09c90"
const DARK := "444c4d"
const WHITE := "cfccbf"
const YELLOW := "b9943f"
const STEEL := "56666a"
const HULL := ["b7b8b2","a7aeb0","b3ab98"]
enum { BODY, PAVING, LINES }
# Bars of a painted digit: top, middle, bottom, then the uprights.
const SEGMENTS := {"0":"abcdef","1":"bc","2":"abged","3":"abgcd","6":"afgedc","7":"abc","8":"abcdefg","9":"abcdfg"}


class Piece extends Part:
	var layer := BODY
	var coarse := false # Also drawn at city distance.

var pieces: Dictionary[Vector2i,Array] = {}
var height := 45. # Above the deck.
var _base: Transform3D
var _half: float
var _rng := RandomNumberGenerator.new()


# `rect` covers whole street blocks in plan metres.
func _init(rect: Rect2,y: float,seed_id: int) -> void:
	_rng.seed = seed_id
	# The terminal stands on either side of the runway.
	var turn := (1 if rect.size.y>rect.size.x else 0)+(2 if _rng.randi()&1 else 0)
	_base = Transform3D(Basis(UP,turn*PI*.5).orthonormalized(),Vector3(rect.get_center().x,y,rect.get_center().y))
	_half = maxf(rect.size.x,rect.size.y)*.5-MARGIN
	_draw()


func _draw() -> void:
	_field()
	_terminal()
	for i in [-4,-3,3]: _hangar(Vector3(i*BAY,0,174))
	_service()
	_aircraft()


static func _digits(direction: Vector3) -> String:
	var heading := roundi(rad_to_deg(atan2(direction.x,-direction.z))/10.)
	return "%02d"%(posmod(heading-1,36)+1)


func _own(at: Vector3,part: Piece) -> void:
	var bay := Vector2i(floori(at.x/BAY),floori(at.z/BAY))
	if not pieces.has(bay): pieces[bay] = []
	pieces[bay].append(part)


func _box(at: Vector3,size: Vector3,ink: String,finish := STONE,coarse := true,solid := true,turn := Basis.IDENTITY,tube := false) -> void:
	var part := Piece.new()
	part.frame = _base*Transform3D(turn,at)
	part.size = size
	part.ink = ink
	part.finish = finish
	part.solid = solid
	part.round_body = tube
	part.coarse = coarse
	_own(part.frame.origin,part)


# Flat work is cut along the bay lines and lies in world axes.
func _flat(a: Vector2,b: Vector2,ink: String,layer := PAVING,coarse := true) -> void:
	var p := _base*Vector3(a.x,0,a.y)
	var q := _base*Vector3(b.x,0,b.y)
	var r := Rect2(p.x,p.z,0,0).expand(Vector2(q.x,q.z))
	for k in range(floori((r.position.y+.01)/BAY),ceili((r.end.y-.01)/BAY)):
		for i in range(floori((r.position.x+.01)/BAY),ceili((r.end.x-.01)/BAY)):
			var cut := r.intersection(Rect2(i*BAY,k*BAY,BAY,BAY))
			var part := Piece.new()
			part.size = Vector3(cut.size.x,.4 if layer==PAVING else .3,cut.size.y)
			var top := .05 if layer==PAVING else .075
			part.frame = Transform3D(Basis.IDENTITY,Vector3(cut.get_center().x,_base.origin.y+top-part.size.y*.5,cut.get_center().y))
			part.ink = ink
			part.finish = ROAD if layer==PAVING else PAINT
			part.solid = false
			part.layer = layer
			part.coarse = coarse
			_own(part.frame.origin,part)


func _line(x: float,z: float,length: float,width: float,ink := WHITE,coarse := true) -> void:
	_flat(Vector2(x-length*.5,z-width*.5),Vector2(x+length*.5,z+width*.5),ink,LINES,coarse)


func _field() -> void:
	for side: float in [-1.,1.]: _flat(Vector2(-_half,RUNWAY+side*HALF),Vector2(_half,RUNWAY+side*(HALF+8.)),SHOULDER)
	_flat(Vector2(-_half,RUNWAY-HALF),Vector2(_half,RUNWAY+HALF),ASPHALT)
	_flat(Vector2(-_half,TAXI-12.),Vector2(_half,TAXI+12.),SHOULDER)
	for x: float in [12.-_half,-768.,0.,768.,_half-12.]: _flat(Vector2(x-12.,RUNWAY+HALF+8.),Vector2(x+12.,TAXI-12.),SHOULDER)
	_flat(Vector2(-930,TAXI+12.),Vector2(930,142),CONCRETE)
	for side: float in [-1.,1.]: _line(0,RUNWAY+side*(HALF-1.5),_half*2.-60.,.9)
	var dashes := floori((_half-190.)/60.)
	for i in range(-dashes,dashes+1): _line(i*60.,RUNWAY,34.,.9)
	for end: float in [-1.,1.]:
		for n in 12: _line(end*(_half-55.),RUNWAY+(n-5.5)*4.4,40.,2.)
		_number(end)
		for side: float in [-1.,1.]:
			_line(end*(_half-400.),RUNWAY+side*11.,50.,7.)
			for n in 3: _line(end*(_half-250.),RUNWAY+side*(9.+n*3.6),24.,1.8,WHITE,false)
	_line(0,TAXI,_half*2.-20.,.35,YELLOW,false)
	# Stands along the edge of the apron.
	for i in range(-14,15): _flat(Vector2(i*60.-.2,96),Vector2(i*60.+.2,138),YELLOW,LINES,false)


# Read by a pilot on approach, so the foot of the digits faces the threshold.
func _number(end: float) -> void:
	var text := _digits(_base.basis*Vector3(-end,0,0))
	for n in 2:
		var middle := Vector2(end*(_half-115.),RUNWAY-end*(n*2-1)*9.)
		for bar in SEGMENTS[text[n]]:
			var at := Vector2.ZERO # Right and up, as read.
			var wide := 9.
			var tall := 2.6
			match bar:
				"a": at.y = 1
				"d": at.y = -1
				"b": at = Vector2(1,.5)
				"c": at = Vector2(1,-.5)
				"e": at = Vector2(-1,-.5)
				"f": at = Vector2(-1,.5)
			if absf(at.x)>.5:
				wide = 2.2
				tall = 13.
			at *= Vector2(3.6,10.)
			# Up on the paint points along the runway, away from its end.
			_line(middle.x-end*at.y,middle.y-end*at.x,tall,wide)


func _terminal() -> void:
	for i in [-1,0,1]:
		var x: float = i*BAY
		_box(Vector3(x,4.5,180),Vector3(BAY,9,54),DARK,STONE)
		_box(Vector3(x,14.,180),Vector3(BAY,10.4,48),"344347",GLASS)
		_box(Vector3(x,20.6,178),Vector3(BAY,3.2,66),WALL)
		for n in range(-3,4): _box(Vector3(x+n*36.,10.,152),Vector3(2.4,19.6,2.4),WALL,STONE,false)
		# A finger towards the stands, on legs above the apron.
		_box(Vector3(x,8.4,131),Vector3(11,5.4,46),"7f8481",METAL)
		_box(Vector3(x,8.8,131),Vector3(11.6,1.7,42),"26363b",GLASS,false,false)
		for z: float in [112.,132.]: _box(Vector3(x,2.9,z),Vector3(5,5.8,2),DARK,STONE,false)
		for side: float in [-1.,1.]: _box(Vector3(x+side*15.,6.6,113),Vector3(20,3.4,4),STEEL,METAL,false)
	# Control tower, one bay beside the terminal.
	var foot := Vector3(-2.*BAY,0,178)
	_box(foot+UP*4.,Vector3(44,8,34),WALL)
	_box(foot+UP*17.,Vector3(10,34,10),WALL,STONE,true,true,Basis.IDENTITY,true)
	_box(foot+UP*34.4,Vector3(20,2,20),DARK,STONE,true,true,Basis.IDENTITY,true)
	_box(foot+UP*37.6,Vector3(17,4.4,17),"2b3d42",GLASS,true,true,Basis.IDENTITY,true)
	_box(foot+UP*40.6,Vector3(20,1.6,20),DARK,STONE,true,true,Basis.IDENTITY,true)
	_box(foot+UP*43.,Vector3(.5,3.6,.5),STEEL,METAL,false,false)


func _hangar(at: Vector3) -> void:
	var ink: String = ["8d918b","7b8688","9a8f7c"][_rng.randi()%3]
	_box(at+Vector3(0,9,4),Vector3(118,18,64),ink,METAL)
	_box(at+Vector3(0,20,4),Vector3(98,4.6,65),ink,METAL)
	_box(at+Vector3(0,23.4,4),Vector3(62,3,66),DARK,METAL)
	_box(at+Vector3(0,7.6,-28.2),Vector3(92,15.2,.9),STEEL,SHUTTER,false)
	_box(at+Vector3(_rng.randf_range(-22.,22.),7.,-28.9),Vector3(30,14,.8),"1f2628",METAL,false,false)


# Fuel, radar and the fire station lie across the runway from the terminal.
func _service() -> void:
	for i in 3: _box(Vector3(3.*BAY-52.+i*44.,7,-178),Vector3(32,14,32),"9a9d96",METAL,true,true,Basis.IDENTITY,true)
	_box(Vector3(3.*BAY,1.,-178),Vector3(150,2,52),CONCRETE)
	_box(Vector3(-2.*BAY,5,-176),Vector3(62,10,28),"8a4a38",METAL)
	_box(Vector3(-2.*BAY,3.8,-161.7),Vector3(52,6.6,.8),STEEL,SHUTTER,false,false)
	var radar := Vector3(0,0,-184)
	_box(radar+UP*11.,Vector3(9,22,9),WALL)
	_box(radar+UP*23.,Vector3(13,2,13),DARK,METAL)
	_box(radar+UP*25.5,Vector3(1.8,3.4,1.8),STEEL,METAL,false,false)
	_box(radar+Vector3(0,28.4,0),Vector3(24,7.6,1.6),STEEL,METAL,true,false,Basis(UP,_rng.randf()*TAU)*Basis(Vector3.RIGHT,-.2))


# Nobody came back for these. One never made it off the taxiway.
func _aircraft() -> void:
	for i in [-3,-1,1,2]:
		if _rng.randf()<.2: continue
		_plane(Vector3(i*BAY+_rng.randf_range(38.,80.),0,_rng.randf_range(104.,112.)),PI+_rng.randf_range(-.12,.12),_rng.randf_range(.8,1.15),false)
	_plane(Vector3(_rng.randi_range(-4,4)*BAY+_rng.randf_range(-60.,60.),0,TAXI-8.),_rng.randf_range(.5,2.6),1.1,true)


# The nose points along the local -Z axis of its own frame.
func _plane(at: Vector3,yaw: float,scale: float,wrecked: bool) -> void:
	var ink: String = HULL[_rng.randi()%HULL.size()]
	var b := Basis(UP,yaw)*(Basis(Vector3.BACK,.13) if wrecked else Basis.IDENTITY)
	var root := at+UP*(2.7 if wrecked else 4.6)*scale
	var long := Basis(Vector3.RIGHT,PI*.5)
	_box(root,Vector3(5,36,5)*scale,ink,METAL,true,true,b*long,true)
	_box(root+b*Vector3(0,-.3,-19.6)*scale,Vector3(3.8,4,3.8)*scale,ink,METAL,true,false,b*long,true)
	_box(root+b*Vector3(0,.9,21)*scale,Vector3(3,8,3)*scale,ink,METAL,true,false,b*long*Basis(Vector3.RIGHT,-.1),true)
	_box(root+b*Vector3(0,.9,-17.2)*scale,Vector3(4.2,1.,3.)*scale,"20292c",GLASS,false,false,b)
	for side: float in [-1.,1.]:
		if wrecked and side>0.: continue
		var sweep := b*Basis(UP,-side*.42)
		_box(root+b*Vector3(side*11.5,-1.,3.6)*scale,Vector3(22,.7,5.6)*scale,ink,METAL,true,false,sweep)
		_box(root+b*Vector3(side*8.,-2.3,-.6)*scale,Vector3(2.5,5.4,2.5)*scale,DARK,METAL,true,false,b*long,true)
		_box(root+b*Vector3(side*4.4,1.4,22.6)*scale,Vector3(8,.4,3)*scale,ink,METAL,false,false,sweep)
	_box(root+b*Vector3(0,5.4,22.4)*scale,Vector3(.6,8.4,4.6)*scale,ink,METAL,true,false,b*Basis(Vector3.RIGHT,.35))
	if wrecked: return
	for p: Vector3 in [Vector3(0,-3.4,-14),Vector3(-2.6,-3.4,4),Vector3(2.6,-3.4,4)]: _box(root+b*p*scale,Vector3(.7,2.6,1.6)*scale,"25292a",METAL,false,false,b)


# What the bay still carries. Paving ends in a ragged line above a broken lip.
# Seen across the city, thin sheets lie higher to keep them apart.
func standing(bay: Vector2i,form,far: bool) -> Array[Part]:
	var result: Array[Part] = []
	# The planning view has an intact slab before the history pass exists.
	var broken: bool = form!=null and form.broken
	for part: Piece in pieces.get(bay,[]):
		if far and not part.coarse: continue
		if part.layer==BODY:
			if not broken or Geometry2D.is_point_in_polygon(Vector2(part.frame.origin.x,part.frame.origin.z),form.plan): result.append(part)
			continue
		var rise := UP*(.45 if part.layer==PAVING else .9) if far else Vector3.ZERO
		var size := part.size
		var low := part.frame.origin-size*.5+rise
		var tile := TILE*2. if far else TILE
		if not broken:
			result.append(_sheet(part,low,size))
			continue
		# Tiles follow the bay, not the sheet, so paint breaks with its paving.
		var corner := Vector2(bay)*BAY
		for k in range(floori((low.z-corner.y)/tile),ceili((low.z+size.z-corner.y)/tile)):
			for i in range(floori((low.x-corner.x)/tile),ceili((low.x+size.x-corner.x)/tile)):
				var cell := Rect2(corner+Vector2(i,k)*tile,Vector2.ONE*tile)
				if not _carried(cell,form.plan): continue
				var cut := cell.intersection(Rect2(low.x,low.z,size.x,size.z))
				if cut.has_area(): result.append(_sheet(part,Vector3(cut.position.x,low.y,cut.position.y),Vector3(cut.size.x,size.y,cut.size.y)))
	return result


static func _carried(cell: Rect2,plan: PackedVector2Array) -> bool:
	var r := cell.grow(-.1) # The edge of the bay is still on it.
	for p: Vector2 in [r.position,r.end,Vector2(r.position.x,r.end.y),Vector2(r.end.x,r.position.y)]:
		if not Geometry2D.is_point_in_polygon(p,plan): return false
	return true


static func _sheet(from: Piece,low: Vector3,size: Vector3) -> Part:
	var part := Part.new()
	part.size = size
	part.frame = Transform3D(Basis.IDENTITY,low+size*.5)
	part.ink = from.ink
	part.finish = from.finish
	part.solid = false
	return part
