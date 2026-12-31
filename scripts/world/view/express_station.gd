extends Node3D
## Fittings that make a station of trunk_view.gd usable: an edge that reaches out
## to the trains, signs and departure boards, and on a viaduct also lifts in the
## middle shafts, a roof at their feet and railings. It stands on the rails in the
## middle of the platforms and looks along the line with -Z, like the cars.
const View := preload("res://scripts/world/view/trunk_view.gd")
const Car := preload("res://scripts/world/view/express_car.gd")
const Train := preload("res://scripts/world/view/express_train.gd")
const Service := Train.Service
const Metro := preload("res://scripts/world/view/metro_train.gd")
const Lift := preload("res://scripts/world/view/ground_lift.gd")
const Cut := preload("res://scripts/world/view/station_cut.gd")
const UP := Vector3.UP
const LONG := View.Plan.PLATFORM
const TOP := Car.FLOOR # Platforms above the rails.
const EDGE := Vector2(4.42,5.24) # Between a train and the platform.
const WALL := 14.2 # The glass behind the platforms.
const SHAFT := Cut.SHAFT
const CABIN := Vector2(2.4,3.4)
const HOLE := Cut.HOLE
const HEAD := Cut.HEAD
const DOOR := Cut.DOOR
const QUICK := 2. # The lifts are faster than one for goods.
const DARK := "2a3135"
const STEEL := "6d6a62"
const GREEN := "2f5a4c"
const YELLOW := "d6a23c"
const NONE := -(1<<40) # Number of a station that no train calls at.
const INNER := 4.94 # Where the platform begins in a hall between two storeys,
const HANG := 9.4 # and how far from the rails its boards stand.


class Shaft:
	var side: int
	var lift: Lift
	var gates := [] # Two leaves and a barrier for the upper and the lower door.
	var open := [0.,0.]


var stop := 0
var deep := 76. # Ground below the rails.
var hall := false # Between two storeys, with stairs of its own.
var slide := 0. # Along the platforms to the lifts.
var closed := false # No trains run here any more.
var named := "" # For one that no timetable knows.
var live := true # Has current.
var boxes: Array[Node3D] = [] # Switches, where the current failed.
var shafts: Array[Shaft] = []
var _trains: Train
var _body := StaticBody3D.new()
var _boards := {-1:[],1:[]}
var _signs := [] # Text, the stop it names beside this one, and the room for it.
var _ways := {} # Texts over the lifts, by side.
var _lamps := Node3D.new()
var _mid := Node3D.new() # Around the lifts.
var _fitted := false # The walls around it were built dark.
var _wait := 0.


# --- Fittings ---------------------------------------------------------------------

func setup(trains: Train,number: int,ground: float) -> void:
	_trains = trains
	stop = number
	deep = ground
	_body.collision_layer = 3
	add_child(_body)
	add_child(_lamps)
	var shape := Car.Shape.new()
	var inner := INNER if hall else EDGE.y
	for side: float in [-1.,1.]:
		_block(shape,Vector3(side*(EDGE.x+inner)*.5,TOP-.07,0.),Vector3(inner-EDGE.x,.13,LONG*2.-2.),"8b8a82",Car.METAL,true)
		shape.box(Vector3(side*(EDGE.x+.05),TOP+.002,0.),Vector3(.1,.012,LONG*2.-2.),YELLOW)
		# Closed below, so that somebody on the rails can climb back up.
		_block(shape,Vector3(side*(EDGE.x+.05),TOP*.5-.22,0.),Vector3(.1,TOP+.17,LONG*2.-2.),DARK,Car.METAL,true)
		if not hall: for way: float in [-1.,1.]: _end(shape,side,way)
		_marks(shape,side)
	if not hall:
		# The lifts stand where the pier does.
		var other := _body
		_mid.position.z = slide
		add_child(_mid)
		_body = StaticBody3D.new()
		_body.collision_layer = 3
		_mid.add_child(_body)
		var tall := Car.Shape.new()
		_hall(tall)
		for side: int in [-1,1]: _shaft(tall,side)
		_mesh(tall,_mid)
		_body = other
	for side: int in [-1,1]:
		_names(side)
		# Clear of the shafts, wherever those are.
		for z: float in [-144.,-80.,-16.,16.,80.,144.]: if hall or absf(z-slide)>4.: _board(shape,side,z)
	var service := _trains.service
	if service and stop==0 and not service.stops.is_empty(): _crossing(shape,1)
	if service and stop==service.stops.size()-1: _crossing(shape,-1)
	_mesh(shape,self)
	rename()
	light(live)


## Switches for a station whose current failed. `fitted` when the lamps around it
## were built dark, and have to be hung anew once it is mended.
func wire(id: int,fitted: bool) -> void:
	_fitted = fitted
	var places: Array[Transform3D] = []
	if hall: for side: float in [-1.,1.]: places.append(Transform3D(Basis(UP,PI),Vector3(side*17.6,TOP,30.)))
	else: places.append(Transform3D(Basis.IDENTITY,Vector3(0.,-deep+.02,slide-4.38)))
	for at in places:
		var box := Metro.switch_box(id,at)
		add_child(box)
		boxes.append(box)


func light(on: bool) -> void:
	live = on
	for box in boxes: Metro.show_current(box,on)
	for one in _lamps.get_children(): one.queue_free()
	_wait = 0.
	if not on or closed: return
	var glow := Car.Shape.new()
	if not hall: for z: float in [-7.,7.]:
		glow.box(Vector3(0,-deep+5.1,slide+z),Vector3(30.,.08,.3),Car.LAMP,Car.GLOW)
		_lamp(Vector3(0,-deep+4.4,slide+z),32.,2.4)
	for side: float in [-1.,1.]:
		for z in range(-140,141,40): _lamp(Vector3(side*8.6,TOP+5.6,z),28.,1.9)
		# The shops, and the street with the stairs to them.
		if hall: for z in range(-336,337,48): _lamp(Vector3(side*36.,TOP+6.,z),34.,2.)
		if hall: for z in range(-288,289,96): _lamp(Vector3(side*33.,8.-deep,z),34.,1.8)
		if not _fitted: continue
		for k in 11 if not hall else 30: # As in trunk_view.gd.
			if hall:
				var z := (k-15)*24.+12.
				glow.box(Vector3(side*10.5,TOP+6.6,z),Vector3(.44,.2,10.02),Car.LAMP,Car.GLOW)
				glow.box(Vector3(side*39.7,TOP+4.6,z),Vector3(.3,.7,15.),"ffcf98",Car.GLOW)
				if k%2==0: glow.box(Vector3(side*12.,TOP+5.2,z-2.),Vector3(.36,.3,4.6),"cfe8d8",Car.GLOW)
			else: glow.box(Vector3(side*8.,7.9,(k-5)*32.),Vector3(.52,.22,26.02),Car.LAMP,Car.GLOW)
	_mesh(glow,_lamps)


func _lamp(at: Vector3,far: float,strong: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = Color(Car.LAMP)
	lamp.light_energy = strong
	lamp.omni_range = far
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = 110.
	lamp.distance_fade_length = 50.
	_lamps.add_child(lamp)


## Once the names of the stops are known.
func rename() -> void:
	for one: Array in _signs:
		var words := title(one[1])
		if words!="" and one[1]: words = "← "+words if one[2]<0. else words+" →"
		one[0].text = words
		one[0].pixel_size = minf(one[3]/72.,absf(one[2])/(maxf(1.,words.length())*72.))
	_wait = 0.


func title(beside := 0) -> String:
	if stop==NONE or not _trains.service: return "" if beside else named
	return "" if beside and _trains.service.turns_at(stop+beside) else _trains.title(stop+beside)


func _mesh(shape: Car.Shape,on: Node3D) -> MeshInstance3D:
	var look := MeshInstance3D.new()
	look.mesh = shape.done(Car._paint)
	look.set_instance_shader_parameter("open_air",1.)
	on.add_child(look)
	return look


func _block(shape: Car.Shape,at: Vector3,size: Vector3,ink: String,finish := Car.MATT,solid := false) -> void:
	shape.box(at,size,ink,finish)
	if solid: _solid(at,size)


func _solid(at: Vector3,size: Vector3,lie := Basis.IDENTITY) -> CollisionShape3D:
	var part := Train._solid(_body,at,size)
	part.basis = lie
	return part


# Rails from one track to the other, where trains leave a last stop.
func _crossing(shape: Car.Shape,ahead: int) -> void:
	var from := Service.SWITCH.x
	var long := Service.SWITCH.y-from
	var at := func(d: float,side: float) -> Vector3: return Vector3(ahead*Service.LANE*(2.*smoothstep(0.,long,d)-1.)+side,.004,-ahead*(from+d))
	var number := 40
	for k in number:
		for rail: float in [-.72,.72]:
			var a: Vector3 = at.call(long*k/number,rail)
			var b: Vector3 = at.call(long*(k+1)/number,rail)
			shape.box((a+b)*.5,Vector3(.09,.18,a.distance_to(b)),"b3aea2",Car.METAL,Basis.looking_at(b-a,UP))
	shape.box(Vector3(0,-.182,-ahead*(from+long*.5)),Vector3(2.7,.24,long),"77766f")
	for k in int(long/2.46):
		var p: Vector3 = at.call(k*2.46+1.2,0.)
		if absf(p.x)<2.2: shape.box(Vector3(0,-.062,p.z),Vector3(2.9,.14,.3),"8b8a82")
	# Point machines beside both ends.
	for d: float in [6.,long-6.]:
		var p: Vector3 = at.call(d,0.)
		shape.box(Vector3(p.x+signf(p.x)*1.6,.06,p.z),Vector3(.5,.34,1.2),DARK,Car.METAL)


# A railing across the end of a platform, and steps down to the walk beside the rails.
func _end(shape: Car.Shape,side: float,way: float) -> void:
	var z := way*(LONG-.3)
	var from := 6.32
	var wide := WALL-from
	for y: float in [.55,1.1]: shape.box(Vector3(side*(from+wide*.5),TOP+y,z),Vector3(wide,.07,.07),STEEL,Car.METAL)
	for k in 6: shape.box(Vector3(side*(from+wide*k/5.),TOP+.55,z),Vector3(.07,1.1,.07),STEEL,Car.METAL)
	_solid(Vector3(side*(from+wide*.5),TOP+.65,z),Vector3(wide,1.3,.12))
	var fall := 1.4
	for k in 4: shape.box(Vector3(side*5.78,TOP-.28*(k+1)-.04,way*(LONG+.2+k*.4)),Vector3(.88,.08,.42),"8b8a82",Car.METAL)
	var slope := atan2(fall,2.2)
	_solid(Vector3(side*5.78,TOP-fall*.5-.08,way*(LONG+1.1)),Vector3(.88,.16,2.2/cos(slope)+.1),Basis(Vector3.RIGHT,way*slope))
	shape.box(Vector3(side*6.18,TOP+.35,way*(LONG+1.1)),Vector3(.05,.05,2.6),STEEL,Car.METAL,Basis(Vector3.RIGHT,way*slope))
	_solid(Vector3(side*6.3,TOP+.35,way*(LONG+1.1)),Vector3(.1,2.,2.8))


# Where the doors of a standing train will be.
func _marks(shape: Car.Shape,side: float) -> void:
	for n in Service.CARS:
		var middle := -(n-(Service.CARS-1)*.5)*Service.CAR
		var kind := Train._kind(n)
		for door: float in Car.doors(kind!=Car.MIDDLE):
			var z := middle+(-door if kind==Car.REAR else door)
			for t: float in [-.66,.66]: shape.box(Vector3(side*5.05,TOP+.004,z+t),Vector3(1.2,.012,.07),YELLOW)
			var text := _text("%d 車"%(n+1),.3)
			text.transform = Transform3D(Basis(UP,side*PI*.5)*Basis(Vector3.RIGHT,-PI*.5),Vector3(side*6.2,TOP+.02,z))
			text.modulate = Color("5b5146")
			text.visibility_range_end = 40.
			add_child(text)


func _text(words: String,height: float) -> Label3D:
	var text := Label3D.new()
	text.text = words
	text.font_size = 72
	text.pixel_size = height/72.
	text.outline_size = 0
	text.double_sided = false
	text.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return text


# The green boxes under the roof bear the name, with the neighbours to either side.
func _names(side: int) -> void:
	for z: float in (range(-158,159,48) if hall else range(-160,161,64)):
		for face: float in [-1.,1.]:
			var at := Transform3D(Basis(UP,face*PI*.5),Vector3(side*9.4+face*.17,5.9,z))
			if hall: at.origin = Vector3(side*12.+face*.2,TOP+5.2,z)
			_sign(at.translated_local(Vector3(0,.2,0)),.62,0,5.,160.)
			# Seen from this side the line runs to the right, or to the left.
			_sign(at.translated_local(Vector3(-1.45,-.42,0)),.27,-int(face),-2.5,90.)
			_sign(at.translated_local(Vector3(1.45,-.42,0)),.27,int(face),2.5,90.)


func _sign(at: Transform3D,high: float,beside: int,wide: float,seen: float) -> void:
	var text := _text("",high)
	text.transform = at
	text.visibility_range_end = seen
	add_child(text)
	_signs.append([text,beside,wide,high])


func _board(shape: Car.Shape,side: int,z: float) -> void:
	var at := Vector3(side*(HANG if hall else 7.9),TOP+3.35,z)
	shape.box(at,Vector3(4.3,.98,.16),"16262b")
	# From the roof, or on feet where that is too high.
	var middle := -(.49+1.43) if hall else .49+1.65
	for x: float in [-1.8,1.8]: shape.box(at+Vector3(x,middle,0.),Vector3(.06,2.86 if hall else 3.3,.06),"16262b",Car.METAL)
	for face: float in [-1.,1.]:
		var text := _text("",.27)
		text.modulate = Color("ffd07a")
		text.transform = Transform3D(Basis(UP,0. if face>0. else PI),at+Vector3(0,0,face*.09))
		text.visibility_range_end = 110.
		add_child(text)
		_boards[side].append(text)


# --- Lifts --------------------------------------------------------------------------

func _shaft(shape: Car.Shape,side: int) -> void:
	var shaft := Shaft.new()
	shaft.side = side
	shaft.lift = Lift.new()
	_mid.add_child(shaft.lift)
	# It opens away from the rails, and a hair above the ground.
	shaft.lift.position = Vector3(side*SHAFT,0.,0.)
	if side>0: shaft.lift.rotation.y = PI
	shaft.lift.setup(CABIN,-deep+.03,TOP)
	shafts.append(shaft)
	# Glass around the head of the shaft, with a door on the far side.
	var middle := TOP+HEAD*.5
	var out := side*(HOLE.x*.5+.06)
	var wide := HOLE.y+.24
	for wall: Array in [[Vector3(side*SHAFT-out,middle,0.),Vector3(.1,HEAD,wide)],
		[Vector3(side*SHAFT,middle,-wide*.5),Vector3(HOLE.x+.2,HEAD,.1)],[Vector3(side*SHAFT,middle,wide*.5),Vector3(HOLE.x+.2,HEAD,.1)]]:
		shape.box(wall[0],wall[1],"8fb0b2",Car.GLASS)
		_solid(wall[0],wall[1])
	var beside := (wide-DOOR.x)*.5
	for way: float in [-1.,1.]:
		var at := Vector3(side*SHAFT+out,middle,way*(DOOR.x+beside)*.5)
		shape.box(at,Vector3(.1,HEAD,beside),"8fb0b2",Car.GLASS)
		_solid(at,Vector3(.1,HEAD,beside))
	var over := Vector3(side*SHAFT+out,TOP+(HEAD+DOOR.y)*.5,0.)
	shape.box(over,Vector3(.1,HEAD-DOOR.y,DOOR.x),"8fb0b2",Car.GLASS)
	_solid(over,Vector3(.1,HEAD-DOOR.y,DOOR.x))
	for x: float in [-1.,1.]: for z: float in [-1.,1.]:
		shape.box(Vector3(side*SHAFT+x*(HOLE.x*.5+.06),middle,z*wide*.5),Vector3(.14,HEAD,.14),STEEL,Car.METAL)
	_block(shape,Vector3(side*SHAFT,TOP+HEAD+.08,0.),Vector3(HOLE.x+.3,.16,wide+.1),STEEL,Car.METAL,true)
	shape.box(Vector3(side*SHAFT+out*1.03,TOP+DOOR.y+.05,0.),Vector3(.14,.1,DOOR.x+.2),GREEN)
	var sill := side*(SHAFT+HOLE.x*.5)
	_block(shape,Vector3(sill-side*.06,TOP-.06,0.),Vector3(.14,.12,DOOR.x),YELLOW,Car.METAL,true)
	for floor_ in 2:
		var x := side*SHAFT+out*1.06 if floor_==0 else side*(SHAFT+3.26)
		var y := (TOP if floor_==0 else -deep)+DOOR.y*.5
		var leaves := []
		for way: float in [-1.,1.]:
			var leaf := Car.Shape.new()
			leaf.box(Vector3.ZERO,Vector3(.05,DOOR.y,DOOR.x*.5),"8fb0b2",Car.GLASS)
			for t: float in [-1.,1.]: leaf.box(Vector3(0,0,t*(DOOR.x*.25-.04)),Vector3(.07,DOOR.y,.08),GREEN,Car.METAL)
			for t: float in [-1.,1.]: leaf.box(Vector3(0,t*(DOOR.y*.5-.05),0),Vector3(.07,.1,DOOR.x*.5),GREEN,Car.METAL)
			var look := _mesh(leaf,_mid)
			look.position = Vector3(x,y,way*DOOR.x*.25)
			leaves.append(look)
		shaft.gates.append([leaves,_solid(Vector3(x,y,0.),Vector3(.12,DOOR.y,DOOR.x))])


# A roof over the foot of the shafts, open on all sides.
func _hall(shape: Car.Shape) -> void:
	var y := -deep
	shape.box(Vector3(0,y+.012,0),Vector3(38.,.02,24.),"8d8a80")
	# It leaves out the shafts, through which the lifts pass.
	for face: float in [-1.,1.]: _block(shape,Vector3(0,y+5.4,face*8.75),Vector3(40.,.5,8.5),"7f8a86",Car.METAL,true)
	for part: Vector2 in [Vector2(-15.6,8.8),Vector2(0.,9.6),Vector2(15.6,8.8)]:
		_block(shape,Vector3(part.x,y+5.4,0),Vector3(part.y,.5,9.),"7f8a86",Car.METAL,true)
	for x: float in [-18.,-6.,6.,18.]: for z: float in [-11.,11.]:
		_block(shape,Vector3(x,y+2.6,z),Vector3(.4,5.2,.4),DARK,Car.METAL,true)
	for z: float in [-7.,7.]: shape.box(Vector3(0,y+5.17,z),Vector3(30.1,.06,.4),DARK,Car.METAL)
	# Its switches, or a map, stand against this wall.
	_block(shape,Vector3(0,y+1.6,-4.5),Vector3(5.2,3.2,.24),"8d8a80",Car.MATT,true)
	for face: float in [-1.,1.]:
		shape.box(Vector3(0,y+5.4,face*13.1),Vector3(13.,1.5,.2),GREEN)
		_sign(Transform3D(Basis(UP,0. if face>0. else PI),Vector3(0,y+5.4,face*13.22+slide)),1.05,0,11.5,0.)
	for side: int in [-1,1]:
		var text := _text("",.3)
		text.transform = Transform3D(Basis(UP,side*PI*.5),Vector3(side*(SHAFT+3.24),y+DOOR.y+.55,0.))
		_ways[side] = text
		_mid.add_child(text)


## Last stop of the trains that leave from one platform, or -1.
func bound_for(side: int) -> int:
	if not _trains.service: return -1
	for leg in _trains.service.legs:
		if leg.to==stop and leg.way==side: return _trains.service.bound(_trains.service.after(leg))
	return -1


# --- Every tick ----------------------------------------------------------------------

func step(delta: float,actor: CharacterBody3D,vehicles := []) -> void:
	for shaft in shafts:
		shaft.lift.step(delta*QUICK,actor,vehicles)
		for floor_ in 2:
			var here: bool = not shaft.lift.moving() and shaft.lift.upstairs()==(floor_==0)
			var open := move_toward(shaft.open[floor_],float(here),delta*1.6)
			if open==shaft.open[floor_]: continue
			shaft.open[floor_] = open
			for k in 2: shaft.gates[floor_][0][k].position.z = (k*2-1)*DOOR.x*(.25+.49*open)
			shaft.gates[floor_][1].disabled = open>.6
	_wait -= delta
	if _wait>0.: return
	_wait = .5
	if actor and actor.global_position.distance_to(global_position)>400.: return
	for side: int in _boards:
		var words := says(side)
		for text: Label3D in _boards[side]: if text.text!=words: text.text = words
		if _ways.has(side):
			words = "升降梯  ·  "+_platform_of(side)
			if _ways[side].text!=words: _ways[side].text = words


## What the boards of one platform say.
func says(side: int) -> String:
	if closed: return "停止營運\n本站沒有列車"
	if not live: return "車站停電\n列車不開門"
	return "班次查詢中" if stop==NONE or not _trains.service else _trains.departures(stop,side)


func _platform_of(side: int) -> String:
	if closed: return "月台"
	if stop==NONE or not _trains.service: return "月台"
	for one: Array in _trains.service.arrivals(stop,side):
		var next := _trains.service.after(one[1])
		if next: return "終點月台" if _trains.service.turns(next) else _trains.service.toward(next)+"月台"
	return "本側月台沒有列車"


## What E does beside or in a lift, see rail_service.gd.
func near(p: Vector3) -> Dictionary:
	var found := lift_near(p)
	if found.is_empty() or found[0].distance_to(p)>2.4: return {}
	var lift: Lift = found[1]
	var words := lift.words(p)
	if words=="": return {}
	var use := func() -> String:
		lift.send()
		return ""
	return {"verb":words,"point":found[0]+UP*1.2,"part":["lift",stop,global_position.snappedf(1.),lift.position.x],"use":use,"drive":true}


## The door of a lift nearest to somebody, or the lift around them.
func lift_near(p: Vector3) -> Array:
	var best := INF
	var found := []
	for shaft in shafts:
		if shaft.lift.holds(p+UP*.3): return [shaft.lift.global_position,shaft.lift]
		for floor_ in 2:
			var x := SHAFT+HOLE.x*.5+.7 if floor_==0 else SHAFT+3.9
			var at := global_transform*Vector3(shaft.side*x,TOP if floor_==0 else -deep,slide)
			var d := at.distance_to(p)
			if d>=best: continue
			best = d
			found = [at,shaft.lift]
	return found


## A place to stand on a platform, looking at the rails.
func platform(side: int,along := 0.) -> Transform3D:
	return global_transform*Transform3D(Basis(UP,side*PI*.5),Vector3(side*6.4,TOP,along))
