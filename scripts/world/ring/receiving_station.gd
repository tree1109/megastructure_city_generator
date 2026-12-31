extends "res://scripts/world/ring/power_works.gd"
## Geometry of one receiving substation. Seen from above, the trunk line comes
## in over the side of low Z as direct current. Two converter halls turn it into
## alternating current, transformers bring it down, and cables leave for the
## main column on the side of high Z. Rooms that can be entered lie in the
## middle bay, so they are never cut off from their own walls.
const Plan := preload("res://scripts/world/ring/receiving_plan.gd")
const HALL := Vector3(108,46,108) # Outside. The floor is the deck.
const HALLS := [Vector3(-64,0,-10),Vector3(64,0,-10)] # In service, and stripped for parts.
const DOOR := Vector2(9,8)
const DOOR_Z := 24. # Both doors face the lane between the halls.
const THICK := 1.4
const ROOM := Rect2(-31,88,62,26) # Control building.
const ENGINE := Vector3(-92,0,101) # Standby generator.
const EDGE := 218. # Fence.
const VALVES := [Vector3(-26,0,-26),Vector3(0,0,-26),Vector3(26,0,-26),Vector3(-26,0,16),Vector3(0,0,16),Vector3(26,0,16)]
const BROKEN := 4 # Tower that failed.
const SHELL := "8d9490"
const RIB := "6d7775"
const RED := "8a4a38"
const SOOT := "2a2a28"
const FLOOR := "8b8d84" # Of the halls.
var site: Plan.Site


# `rect` covers whole street blocks in plan metres.
func _init(rect: Rect2,y: float,plan: Plan.Site) -> void:
	site = plan
	height = 60.
	super(rect,y,plan.id)


# Middle and direction in the plan. X and Z are those of this drawing.
func frame() -> Transform3D: return _base


func _draw() -> void:
	# The line decides the front, not a throw of the dice.
	_base.basis = Basis.IDENTITY if site.north else Basis(UP,PI).orthonormalized()
	_ground()
	_fence()
	_incoming()
	for n in 2: _hall(n)
	_transformers()
	_control()
	_generator()
	_yard()
	_side()


# Large bodies are cut along the bay lines, like the walls of a works.
func _box(at: Vector3,size: Vector3,ink: String,finish := STONE,coarse := true,solid := true,turn := Basis.IDENTITY,tube := false) -> void:
	if turn==Basis.IDENTITY and not tube:
		for axis: int in [0,2]:
			for line: float in [-128.,128.]:
				var low := at[axis]-size[axis]*.5
				var high := at[axis]+size[axis]*.5
				if low>line-.01 or high<line+.01: continue
				for part: Array in [[low,line],[line,high]]:
					var p := at
					var s := size
					p[axis] = (part[0]+part[1])*.5
					s[axis] = part[1]-part[0]
					_box(p,s,ink,finish,coarse,solid)
				return
	super(at,size,ink,finish,coarse,solid,turn,tube)


# Lanes lie on the paving like paint, but wear like a road.
func _own(at: Vector3,part: Piece) -> void:
	if part.ink in [ASPHALT,FLOOR]: part.finish = ROAD
	super(at,part)


func _ground() -> void:
	_flat(Vector2(-EDGE,-EDGE),Vector2(EDGE,EDGE),"74776f")
	# Lanes for trucks, wide enough for a transformer.
	_line(0,-131,EDGE*2.-8.,11.,ASPHALT)
	_line(0,EDGE-13.,EDGE*2.-8.,11.,ASPHALT)
	_flat(Vector2(-8,-131),Vector2(8,84),ASPHALT,LINES)
	for x: float in [-140.,140.]: _flat(Vector2(x-6,-131),Vector2(x+6,EDGE-13.),ASPHALT,LINES)
	_flat(Vector2(-140,76),Vector2(140,84),ASPHALT,LINES)
	_flat(Vector2(-8,EDGE-13.),Vector2(8,EDGE+2.),ASPHALT,LINES)


# Gates in the middle of the side towards the column, and on both flanks.
func _fence() -> void:
	for side in 4:
		var way: Vector3 = [Vector3.BACK,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD][side]
		var along := Vector3(absf(way.z),0,absf(way.x))
		var gate: float = [0.,-131.,-131.,INF][side]
		var spans := [[-EDGE,EDGE]] if gate==INF else [[-EDGE,gate-8.],[gate+8.,EDGE]]
		for span: Array in spans:
			var long: float = span[1]-span[0]
			var middle: Vector3 = way*EDGE+along*(span[0]+span[1])*.5
			_box(middle+UP*.4,along*long+way.abs()*.7+UP*.8,CONCRETE,STONE)
			_box(middle+UP*2.,along*long+way.abs()*.12+UP*2.6,FRAME,METAL)
			_box(middle+UP*3.4,along*long+way.abs()*.5+UP*.2,DARK,METAL,false,false)
			for i in ceili(long/12.)+1:
				_box(way*EDGE+along*minf(span[0]+i*12.,span[1])+UP*1.9,Vector3(.5,3.8,.5),DARK,METAL,false,false)
		if gate!=INF:
			# One leaf stands open, the other was never closed again.
			for k: float in [-1.,1.]:
				_box(way*EDGE+along*(gate+k*8.6)+UP*2.4,Vector3(1.2,4.8,1.2),RED,STONE)
				_box(way*(EDGE-4.2)+along*(gate+k*8.)+UP*1.9,along*.16+way.abs()*7.6+UP*3.,FRAME,METAL,false)


# The line ends on a gantry at the edge. Reactors and filters smooth it.
func _incoming() -> void:
	for x: float in [-78.,0.,78.]:
		for k: float in [-3.,3.]:
			_box(Vector3(x+k,21,-206),Vector3(1.4,42,1.4),FRAME,METAL)
		for n in 7:
			_wire(Vector3(x-3,n*6.,-206),Vector3(x+3,n*6.+6.,-206),.5,FRAME)
			_wire(Vector3(x+3,n*6.,-206),Vector3(x-3,n*6.+6.,-206),.5,FRAME)
		_box(Vector3(x,.6,-206),Vector3(10,1.2,6),CONCRETE)
		_box(Vector3(x,46.,-206),Vector3(.5,8,.5),FRAME,METAL,false,false)
	for k: float in [-1.6,1.6]: _box(Vector3(0,42.6+k*.5,-206+k),Vector3(164,1.1,1.1),FRAME,METAL)
	for pole: float in [-1.,1.]:
		var x := pole*39.
		var yoke := Vector3(x,33,-204)
		for k: float in [-2.2,2.2]:
			_wire(Vector3(x+k,42,-206),yoke+Vector3(k,0,0),.4,PORCELAIN)
			for n in 7: _box(Vector3(x+k,41.-n*1.15,-205.8+n*.25),Vector3(1.2,.3,1.2),PORCELAIN,METAL,false,false,Basis.IDENTITY,true)
		_box(yoke,Vector3(6,.5,.5),STEEL,METAL,false,false)
		# Down from the gantry, over the reactor and through the wall.
		for k: float in [-1.8,1.8]: _span(yoke+Vector3(k,0,0),Vector3(x+k,15.6,-176),2.)
		_box(Vector3(x,2,-172),Vector3(15,4,15),CONCRETE)
		for c: Vector2 in [Vector2(-5,-5),Vector2(5,-5),Vector2(5,5),Vector2(-5,5)]: _insulator(Vector3(x+c.x,4,-172+c.y),5.,1.)
		_box(Vector3(x,12.2,-172),Vector3(13,6.4,13),COPPER,METAL,true,true,Basis.IDENTITY,true)
		for y: float in [9.2,15.4]: _box(Vector3(x,y,-172),Vector3(14.4,.7,14.4),STEEL,METAL,false,false,Basis.IDENTITY,true)
		for z: float in [-152.,-122.,-92.]:
			_box(Vector3(x,1.2,z),Vector3(3,2.4,3),CONCRETE,STONE,false)
			_insulator(Vector3(x,2.4,z),10.,1.3)
		_wire(Vector3(x,15.6,-166),Vector3(x,13.2,-152),.7,STEEL)
		_wire(Vector3(x,13.2,-153),Vector3(x,13.2,-78),.9,STEEL,true)
		_insulator(Vector3(x,13.2,-64),14.,1.8,Basis(Vector3.RIGHT,-PI*.5))
	# Filter banks on both sides, racks of small cans.
	for side: float in [-1.,1.]:
		for i in 3:
			var p := Vector3(side*(86.+i*36.),0,-172)
			_box(p+UP*.4,Vector3(24,.8,18),CONCRETE)
			for c: Vector2 in [Vector2(-9,-6),Vector2(9,-6),Vector2(9,6),Vector2(-9,6)]: _insulator(p+Vector3(c.x,.8,c.y),4.,.9)
			for n in 4:
				_box(p+UP*(5.4+n*3.4),Vector3(20,.4,13),FRAME,METAL,false)
				for m: float in [-3.4,3.4]: _box(p+Vector3(0,6.8+n*3.4,m),Vector3(18,2.2,3.4),MODULE,METAL,true)


func _hall(n: int) -> void:
	var at: Vector3 = HALLS[n]
	var w := HALL.x
	var d := HALL.z
	var h := HALL.y
	var lane := 1. if n==0 else -1. # Direction of the wall with the door.
	_box(at+Vector3(0,h*.5,(THICK-d)*.5),Vector3(w,h,THICK),SHELL,METAL)
	_box(at+Vector3(0,h*.5,(d-THICK)*.5),Vector3(w,h,THICK),SHELL,METAL)
	_box(at+Vector3(-lane*(w-THICK)*.5,h*.5,0),Vector3(THICK,h,d-THICK*2.),SHELL,METAL)
	var wall := at.x+lane*(w-THICK)*.5
	var low := at.z-d*.5+THICK
	var high := at.z+d*.5-THICK
	for span: Array in [[low,DOOR_Z-DOOR.x*.5],[DOOR_Z+DOOR.x*.5,high]]:
		_box(Vector3(wall,h*.5,(span[0]+span[1])*.5),Vector3(THICK,h,span[1]-span[0]),SHELL,METAL)
	_box(Vector3(wall,(DOOR.y+h)*.5,DOOR_Z),Vector3(THICK,h-DOOR.y,DOOR.x),SHELL,METAL)
	# The leaf hangs beside its opening on a rail.
	_box(Vector3(wall+lane*1.1,4.1,DOOR_Z-DOOR.x-.4),Vector3(.4,DOOR.y+.2,DOOR.x+.6),RED if n else STEEL,SHUTTER,false)
	_box(Vector3(wall+lane*1.1,DOOR.y+.7,DOOR_Z-DOOR.x*.5),Vector3(.6,.4,DOOR.x*2.4),DARK,METAL,false,false)
	# Roof, and ribs outside. No windows, the valves were never to be seen.
	_box(at+UP*(h+.7),Vector3(w+2.,1.4,d+2.),RIB,METAL)
	_box(at+UP*(h+2.4),Vector3(w*.24,2.,d*.8),RIB,METAL,true,false)
	_box(at+Vector3(0,3,-d*.5-.3),Vector3(w+1.,6,.8),DARK,STONE)
	for i in 10:
		var x := at.x-w*.5+w*i/9.
		for k: float in [-1.,1.]: _box(Vector3(x,h*.5+3.,at.z+k*(d*.5+.4)),Vector3(1.4,h-6.,1.),RIB,METAL,false,false)
		var z := at.z-d*.5+d*i/9.
		_box(Vector3(at.x-lane*(w*.5+.4),h*.5+3.,z),Vector3(1.,h-6.,1.4),RIB,METAL,false,false)
		if absf(z-DOOR_Z)>DOOR.x*2.: _box(Vector3(wall+lane*1.2,h*.5+3.,z),Vector3(1.,h-6.,1.4),RIB,METAL,false,false)
	for k: float in [-1.,1.]: _box(at+Vector3(0,30,k*(d*.5+.5)),Vector3(w-3.,3.4,1.2),RED,METAL,true,false)
	for i in 4: _box(at+Vector3(-36.+i*24.,h+3.6,d*.32),Vector3(9,4.6,12),TANK,METAL,true,false)
	_inside(n,at)


# Steel towers hang from the roof, away from the floor and from the earth.
func _inside(n: int,at: Vector3) -> void:
	var h := HALL.y
	_flat(Vector2(at.x-HALL.x*.5+2.,at.z-HALL.z*.5+2.),Vector2(at.x+HALL.x*.5-2.,at.z+HALL.z*.5-2.),FLOOR,LINES,false)
	_line(at.x,at.z,HALL.x-20.,1.,YELLOW,false)
	for i in 7:
		var z := at.z-46.+i*15.4
		_box(Vector3(at.x,h-1.4,z),Vector3(HALL.x-THICK*2.,2.2,.9),FRAME,METAL,false,false)
		for side: float in [-1.,1.]:
			var foot := DOOR.y+1. if absf(z-DOOR_Z)<6. and side*at.x<0. else 0.
			_box(Vector3(at.x+side*(HALL.x*.5-THICK-.6),(h+foot)*.5,z),Vector3(1.2,h-foot,1.),FRAME,METAL,false,false)
	# Rail trolley and hoist along the middle.
	for k: float in [-3.,3.]: _box(Vector3(at.x,.12,at.z-5.+k),Vector3(HALL.x-14.,.24,.3),DARK,METAL,false,false)
	for i in VALVES.size():
		var foot: Vector3 = at+VALVES[i]
		# The second hall gave most of its modules to the first.
		var lost := n==1 and i in [0,3,4]
		var dead := n==0 and i==BROKEN and site.state==Plan.FAULT
		_tower(foot,h,lost,dead)
	if n==1:
		# One tower came down with its rods.
		var p := at+Vector3(-24,0,18)
		for k in 5: _box(p+Vector3(k*2.8-6.,1.1+(k%2)*.8,k*1.3),Vector3(6.4,1.8,5.),SOOT if k==2 else MODULE,METAL,false,true,Basis.from_euler(Vector3(.12*k,.5*k,.2-.1*k)))
	# Direct current along the outer row, the phases along the inner one.
	for z: float in [-26.,16.]:
		_box(at+Vector3(0,40.4,z),Vector3(62,.5,.5),COPPER,METAL,false,false)
	for x: float in [-26.,0.,26.]:
		_wire(at+Vector3(x,38.,16),at+Vector3(x,32.,HALL.z*.5-2.),.5,COPPER)
		_insulator(at+Vector3(x,32.,HALL.z*.5-9.),9.,1.5,Basis(Vector3.RIGHT,PI*.5))
	_wire(at+Vector3(0,40.,-26),Vector3(39.*signf(at.x),14.,at.z-HALL.z*.5+4.),.5,COPPER)
	# Cooling water for the valves runs round the walls.
	for y: float in [3.,4.4]: _box(at+Vector3(0,y,-HALL.z*.5+THICK+1.),Vector3(HALL.x-8.,.7,.7),TANK if y<4. else RED,METAL,false,false)
	for i in 5: _box(at+Vector3(-36.+i*16.,1.7,-HALL.z*.5+THICK+3.2),Vector3(7,3.4,2.6),STEEL,METAL,false)


const LEVELS := 8

func _tower(foot: Vector3,h: float,lost: bool,dead: bool) -> void:
	for c: Vector2 in [Vector2(-3.6,-2.6),Vector2(3.6,-2.6),Vector2(3.6,2.6),Vector2(-3.6,2.6)]:
		var low := 12. if not lost else 30.
		_box(foot+Vector3(c.x,(low+h-2.4)*.5,c.y),Vector3(.32,h-2.4-low,.32),PORCELAIN,METAL,false,false)
	for k in LEVELS:
		var y := 13.4+k*3.2
		if lost and k<6: continue
		var burnt := dead and k<3
		if burnt and k==0: continue # Lies on the floor, see ReceivingHall.
		_box(foot+UP*y,Vector3(8.4,.35,6.4),STEEL if not burnt else SOOT,METAL,false)
		for m: float in [-2.1,2.1]: _box(foot+Vector3(m,y+1.,0),Vector3(3.6,1.6,5.4),SOOT if burnt else MODULE,METAL,false)
		_box(foot+Vector3(0,y+.9,3.),Vector3(7.6,.5,.4),COPPER,METAL,false,false)
	for y: float in ([11.7,39.4] if not lost else [39.4]):
		_box(foot+UP*y,Vector3(9.8,.6,7.8),STEEL,METAL,false,false)


# Six units against the halls. Walls between them keep a fire to one.
func _transformers() -> void:
	for n in 2:
		for i in 3:
			var p: Vector3 = Vector3(HALLS[n].x+VALVES[i].x,0,57)
			_box(p+UP*.5,Vector3(15,1,17),CONCRETE)
			_box(p+UP*5.4,Vector3(9,8.8,11.4),TANK,METAL)
			for side: float in [-1.,1.]: _box(p+Vector3(side*5.7,5.,0),Vector3(2.2,6.4,10),RIB,METAL,false)
			_box(p+Vector3(0,12.2,2.4),Vector3(2.8,8,2.8),TANK,METAL,true,false,Basis(Vector3.BACK,PI*.5),true)
			_insulator(p+Vector3(0,9.8,-4.),14.,1.6,Basis(Vector3.RIGHT,-.62))
			_insulator(p+Vector3(0,9.8,4.4),8.,1.3)
			_span(p+Vector3(0,17.8,4.4),p+Vector3(0,20.,42),1.4)
		for i in 4: _box(Vector3(HALLS[n].x-39.+i*26.,8,57),Vector3(1.2,16,20),CONCRETE)


func _control() -> void:
	var c := Vector3(ROOM.get_center().x,0,ROOM.get_center().y)
	var w := ROOM.size.x
	var d := ROOM.size.y
	const H := 5.2
	# The door is on the side of the halls, between two windows.
	_box(c+Vector3(0,H*.5,d*.5-.3),Vector3(w,H,.6),WALL)
	for side: float in [-1.,1.]:
		_box(c+Vector3(side*(w*.5-.3),H*.5,0),Vector3(.6,H,d-1.2),WALL)
		_box(c+Vector3(side*(w*.25+1.),.6,.3-d*.5),Vector3(w*.5-2.,1.2,.6),WALL)
		_box(c+Vector3(side*(w*.25+1.),4.3,.3-d*.5),Vector3(w*.5-2.,1.8,.6),WALL)
		_box(c+Vector3(side*(w*.25+1.),2.3,.3-d*.5),Vector3(w*.5-2.,2.2,.16),"344b50",GLASS,true)
		for i in 5: _box(c+Vector3(side*(2.3+i*7.),2.3,.3-d*.5),Vector3(.5,2.2,.7),WALL,STONE,false)
	_box(c+Vector3(0,4.25,.3-d*.5),Vector3(4.,1.9,.6),WALL)
	_box(c+UP*(H+.35),Vector3(w+1.6,.7,d+1.6),DARK)
	# Offices above. Nobody has the key.
	_box(c+Vector3(0,H+4.2,2),Vector3(w-10.,7,d-6.),WALL)
	_box(c+Vector3(0,H+4.6,1.-d*.5+4.),Vector3(w-14.,2.2,.5),"344b50",GLASS,true,false)
	_box(c+Vector3(0,H+8.,2),Vector3(w-8.6,.7,d-4.6),DARK)
	_box(c+Vector3(-16,H+14.,4),Vector3(.7,12,.7),STEEL,METAL,true,false)
	_box(c+Vector3(-16,H+15.,4),Vector3(4.,4.,.7),MODULE,METAL,true,false,Basis(UP,.5))
	# Desks face the board on the far wall.
	_box(c+Vector3(0,2.6,d*.5-1.),Vector3(38,3.6,.7),STEEL,METAL,false)
	_box(c+Vector3(0,.55,d*.5-1.),Vector3(38,1.1,1.1),DARK,METAL,false)
	for i in 2:
		for side: float in [-1.,1.]:
			var p := c+Vector3(side*9.5,0,3.4-i*6.)
			_box(p+UP*.45,Vector3(13,.9,1.5),FRAME,METAL,false)
			_box(p+Vector3(0,1.1,.3),Vector3(12.4,.5,.7),DARK,METAL,false,false,Basis(Vector3.RIGHT,.5))
			for k in 3:
				if _rng.randf()<.25: continue
				_box(p+Vector3(-4.4+k*4.3,.45,-1.7-_rng.randf()*.6),Vector3(.55,.9,.55),RED,METAL,false,true,Basis(UP,_rng.randf()*TAU))
	for i in 8: _box(c+Vector3(-w*.5+1.3,1.2,-9.+i*2.6),Vector3(1.1,2.4,2.2),FRAME,METAL,false)
	for i in 6: _box(c+Vector3(w*.5-1.3,1.2,-7.+i*2.6),Vector3(1.1,2.4,2.2),FRAME,METAL,false)


func _generator() -> void:
	var p := ENGINE
	_box(p+UP*.4,Vector3(36,.8,16),CONCRETE)
	_box(p+Vector3(-3,4.4,0),Vector3(24,7.2,10),"6b6f5c",METAL)
	_box(p+Vector3(-3,8.6,0),Vector3(16,1.4,6),STEEL,METAL,true,false)
	_box(p+Vector3(-11,12.,0),Vector3(2.,9,2.),DARK,METAL,true,false,Basis.IDENTITY,true)
	for i in 4: _box(p+Vector3(-11.+i*5.3,4.4,-5.1),Vector3(4,4.6,.4),DARK,METAL,false,false)
	_box(p+Vector3(14,3.4,0),Vector3(5.2,11,5.2),"8f938a",METAL,true,true,Basis(Vector3.RIGHT,PI*.5),true)
	for k: float in [-3.4,3.4]: _box(p+Vector3(14,1.,k),Vector3(5,1.2,1.4),CONCRETE,STONE,false)


# Busbars on both sides of the cable house. Phases hang between portals.
func _yard() -> void:
	for side: float in [-1.,1.]:
		for z: float in [140.,186.]:
			for x: float in [28.,74.,120.]:
				_box(Vector3(side*x,11,z),Vector3(1.4,22,1.4),FRAME,METAL)
				_box(Vector3(side*x,.5,z),Vector3(4,1,4),CONCRETE,STONE,false)
			_box(Vector3(side*74.,22.4,z),Vector3(94,1.2,1.4),FRAME,METAL)
		for i in 6:
			var x := side*(35.+i*15.5)
			_span(Vector3(x,20.4,140),Vector3(x,20.4,186),1.8)
			for z: float in [140.,186.]:
				var out := 1. if z<160. else -1.
				for n in 3: _box(Vector3(x,20.6,z+out*(1.+n)),Vector3(1.,.3,1.),PORCELAIN,METAL,false,false,Basis(Vector3.RIGHT,PI*.5),true)
			# A breaker and a switch under each phase.
			_box(Vector3(x,1.6,156),Vector3(2.4,3.2,2.4),TANK,METAL,true)
			for k: float in [-1.,1.]: _insulator(Vector3(x,3.2,156+k),6.,.8,Basis(Vector3.RIGHT,k*.3))
			for z: float in [167.,173.]:
				_box(Vector3(x,1.2,z),Vector3(.8,2.4,.8),FRAME,METAL,false)
				_insulator(Vector3(x,2.4,z),4.6,.7)
			_wire(Vector3(x,7.2,167),Vector3(x,7.2,173),.3,COPPER)
			_wire(Vector3(x,19.,163),Vector3(x,7.2,167),.2)
	# Cable house. Its trench runs under the street to the column.
	_box(Vector3(0,4.5,172),Vector3(30,9,20),WALL)
	_box(Vector3(0,9.4,172),Vector3(32,.8,22),DARK)
	_box(Vector3(0,3.,161.8),Vector3(7,6,.5),STEEL,SHUTTER,true,false)
	for side: float in [-1.,1.]:
		for i in 3:
			var x := side*(17.+i*3.4)
			_box(Vector3(x,1.,172),Vector3(1.6,2,1.6),CONCRETE,STONE,false)
			_insulator(Vector3(x,2,172),6.4,.9)
			_wire(Vector3(x,8.4,172),Vector3(side*(35.+i*15.5),19.4,180),.2)
	for i in 5: _box(Vector3(18.5+i*3.,.25,191),Vector3(2.8,.5,14),CONCRETE,STONE,false)


# Coolers for the valve water on one flank, a spare transformer on the other.
func _side() -> void:
	for i in 5:
		var p := Vector3(-178,0,-92.+i*32.)
		for c: Vector2 in [Vector2(-9,-9),Vector2(9,-9),Vector2(9,9),Vector2(-9,9)]: _box(p+Vector3(c.x,2.5,c.y),Vector3(1.,5,1.),FRAME,METAL,false)
		_box(p+UP*7.,Vector3(22,4,24),RIB,METAL)
		for k: float in [-5.5,5.5]:
			_box(p+Vector3(0,9.8,k),Vector3(9.6,1.6,9.6),STEEL,METAL,true,false,Basis.IDENTITY,true)
			for m in 2: _box(p+Vector3(0,10.7,k),Vector3(8.8,.2,1.1),MODULE,METAL,false,false,Basis(UP,m*PI*.5+_rng.randf()))
	for z: float in [58.,74.]: _box(Vector3(-178,5,z+16.),Vector3(12,10,12),TANK,METAL,true,true,Basis.IDENTITY,true)
	_box(Vector3(-152,5.4,-28),Vector3(1.2,1.2,130),TANK,METAL,true,false)
	for i in 6: _box(Vector3(-152,2.4,-88.+i*24.),Vector3(.7,4.8,.7),FRAME,METAL,false)
	_wire(Vector3(-152,5.4,-28),Vector3(-119,5.4,-28),1.2,TANK,true)
	# It waited on its rails for a day that never came.
	for k: float in [-3.6,3.6]: _box(Vector3(178,.3,-20.+k),Vector3(64,.6,.6),DARK,METAL,false,false)
	_box(Vector3(170,6.4,-20),Vector3(12,9.6,9.4),TANK,METAL)
	for c: Vector2 in [Vector2(-4,-3.6),Vector2(4,-3.6),Vector2(4,3.6),Vector2(-4,3.6)]: _box(Vector3(170+c.x,1.2,-20.+c.y),Vector3(1.8,1.2,1.2),DARK,METAL,false,false)
	for k: float in [-2.6,0.,2.6]: _insulator(Vector3(170+k,11.2,-20),5.,1.1)
	# Workshop with an open front.
	var w := Vector3(180,0,52)
	_box(w+Vector3(20,6,0),Vector3(1.2,12,50),SHELL,METAL)
	for k: float in [-1.,1.]: _box(w+Vector3(0,6,k*24.4),Vector3(40,12,1.2),SHELL,METAL)
	_box(w+UP*12.6,Vector3(44,1.2,53),RIB,METAL)
	for i in 3: _box(w+Vector3(-19.,6,-12.+i*12.),Vector3(1.,12,1.),FRAME,METAL,false)
	for i in 4: _box(w+Vector3(13,.9+(i%2)*.3,-17.+i*11.),Vector3(6,1.8,3.4),MODULE if i%2 else RED,METAL,false)

