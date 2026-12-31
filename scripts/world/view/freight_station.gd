extends Node3D
## A stop of the giant freight line, in the frame of the straight bridge: a
## platform as long as the train, cranes that unload it, a goods lift to the
## ground and the substation that feeds the track.
const Kit := preload("res://scripts/world/view/freight_kit.gd")
const Track := preload("res://scripts/world/view/freight_track.gd")
const Train := preload("res://scripts/world/view/freight_train.gd")
const Lift := preload("res://scripts/world/view/ground_lift.gd")
const Run := Train.Run
const UP := Vector3.UP
const LONG := 1280.
const EDGE := Track.LANE+6.1 # Where the platform begins,
const BACK := 40. # and ends.
const FLOOR := Train.FLOOR
const LIFT := Vector3(44.1,0.,0.)
const BELT := 33. # Where the carriers of the boxes go.
const ROUND := 72. # Seconds for one box.
const PLACE := Vector3(25.6,FLOOR,-52.) # The switch of the substation.


class Crane:
	var trolley: Node3D
	var grab: Node3D
	var boxed: Node3D
	var carrier: Node3D
	var cargo: Node3D
	var ropes: Array[MeshInstance3D] = []
	var time := 0.


var title := ""
var lift: Lift
var _cranes: Array[Crane] = []
var _rail: CollisionShape3D
var _bar: Node3D
var _boards: Array[Label3D] = []
var _state: Label3D
var _lamp: MeshInstance3D
var lamps := [] # Lights, with how bright they are.
var switches: Array[Node3D] = [] # Buttons of the lift.
var _low := 0. # Of the lift.
var _across := false
var _deep := func(_at: Vector3) -> float: return -Track.HIGH


## `ground` tells how high the ground lies below a point, in the frame of the
## station. Without it the ground is flat and as deep as in the yard. Where
## another one stands `across` the track, the cranes of both are one gantry.
func setup(name_: String,fed: bool,ground := Callable(),across := false) -> void:
	title = name_
	_across = across
	if ground.is_valid(): _deep = ground
	var body := Kit.body(self)
	var kit := Kit.new()
	var wide := BACK-EDGE
	var middle := (BACK+EDGE)*.5
	kit.box(Vector3(middle,FLOOR-.45,0.),Vector3(wide,.9,LONG),"9a9d96",Kit.CAST,true)
	kit.box(Vector3(EDGE+.25,FLOOR+.01,0.),Vector3(.5,.02,LONG),"d6a23c")
	kit.box(Vector3(EDGE+3.4,FLOOR+.008,0.),Vector3(.14,.016,LONG),"c9c4b2")
	for n in 21:
		var z := -LONG*.5+n*64.
		kit.loft([[z-1.6,[Vector2(BACK-2.,FLOOR-.9),Vector2(21.,FLOOR-.9),Vector2(27.5,-4.),Vector2(33.5,-4.)]],[z+1.6,[Vector2(BACK-2.,FLOOR-.9),Vector2(21.,FLOOR-.9),Vector2(27.5,-4.),Vector2(33.5,-4.)]]],["8b8e87"],Kit.CAST)
		var foot: float = _deep.call(Vector3(30.5,0.,z))-1.
		if foot< -5.: kit.box(Vector3(30.5,(foot-4.)*.5,z),Vector3(4.6,-4.-foot,3.2),"94978f",Kit.CAST,true)
	# Railing at the back, open where the lift arrives.
	for way: float in [-1.,1.]:
		var long := LONG*.5-5.2
		var z := way*(5.2+long*.5)
		for y: float in [.55,1.1]: kit.box(Vector3(BACK-.12,FLOOR+y,z),Vector3(.09,.09,long),"5a6466",Kit.STEEL)
		kit.box(Vector3(BACK-.12,FLOOR+.08,z),Vector3(.14,.16,long),"d6a23c")
		for n in int(long/8.): kit.box(Vector3(BACK-.12,FLOOR+.55,way*(5.4+n*8.)),Vector3(.12,1.1,.12),"5a6466",Kit.STEEL)
		kit.solids.append([Vector3(BACK-.1,FLOOR+1.,z),Vector3(.3,2.,long),Basis.IDENTITY])
		kit.box(Vector3(middle,FLOOR+1.,way*(LONG*.5-.1)),Vector3(wide,2.,.2),"5a6466",Kit.STEEL,true)
	# Posts with lamps, and marks of the doors on the ground.
	for n in 40:
		var z := -LONG*.5+16.+n*32.
		kit.box(Vector3(BACK-1.4,FLOOR+4.,z),Vector3(.26,8.,.26),"4b5557",Kit.STEEL,true)
		kit.box(Vector3(BACK-3.4,FLOOR+7.9,z),Vector3(4.2,.18,.3),"4b5557",Kit.STEEL)
		kit.box(Vector3(BACK-5.,FLOOR+7.78,z),Vector3(1.4,.08,.36),"ffe2b0",Kit.GLOW)
	for i: int in Train.HOLDS:
		var z := -(i-(Train.CARS-1)*.5)*Train.CAR
		for n in 5: kit.box(Vector3(EDGE+1.3+n*.62,FLOOR+.012,z),Vector3(.26,.02,8.4-n*1.5),"d6a23c")
	# Rows of boxes that wait, never in front of the doors.
	for n in 60:
		var z := -LONG*.5+30.+(n/3)*20.6+(n%3)*.0
		if absf(z)<74. or absf(z)>LONG*.5-30.: continue
		var x := 22.4+(n%3)*2.55
		var pile := 1+absi(hash(Vector2i(n,7)))%3
		for k in pile: Train.container(kit,Vector3(x,FLOOR+k*2.9,z),Train.BOXES[absi(hash(Vector3i(n,k,3)))%Train.BOXES.size()])
		kit.solids.append([Vector3(x,FLOOR+pile*1.45,z),Vector3(2.5,pile*2.9,12.2),Basis.IDENTITY])
	# A roof and seats where people wait.
	kit.box(Vector3(24.5,FLOOR+5.6,26.),Vector3(13.,.3,26.),"596164",Kit.PAINT)
	for z: float in [12.94,39.06]: kit.box(Vector3(24.5,FLOOR+6.9,z),Vector3(7.,2.3,.16),"22383f")
	kit.box(Vector3(24.5,FLOOR+5.36,26.),Vector3(.5,.1,20.),"ffe6bd",Kit.GLOW)
	for x: float in [20.,29.]: for z: float in [15.,37.]: kit.box(Vector3(x,FLOOR+2.75,z),Vector3(.4,5.5,.4),"4b5557",Kit.STEEL,true)
	for z: float in [20.,26.,32.]:
		kit.box(Vector3(28.4,FLOOR+.45,z),Vector3(.7,.1,4.),"6f6450",Kit.PAINT,true)
		for t: float in [-1.6,1.6]: kit.box(Vector3(28.4,FLOOR+.2,z+t),Vector3(.5,.4,.12),"3a4244",Kit.STEEL)
	kit.box(Vector3(29.,FLOOR+1.9,26.),Vector3(.14,3.8,22.),"66706f",Kit.PAINT,true)
	# The shaft of the lift and a landing on the ground.
	_landing(kit)
	for x: float in [-1.,1.]: for z: float in [-1.,1.]: kit.box(Vector3(LIFT.x+x*4.2,(FLOOR+5.+_low)*.5,z*5.35),Vector3(.5,FLOOR+5.-_low,.5),"4b5557",Kit.STEEL,true)
	for n in maxi(1,ceili((FLOOR+4.-_low)/5.4)):
		var y := _low+5.4+n*5.4
		for z: float in [-5.35,5.35]: kit.box(Vector3(LIFT.x,y,z),Vector3(8.4,.3,.3),"4b5557",Kit.STEEL)
		if y<FLOOR-3. or y>FLOOR+4.: for x: float in [-4.2,4.2]: kit.box(Vector3(LIFT.x+x,y,0.),Vector3(.3,.3,10.7),"4b5557",Kit.STEEL)
	for z: float in [-5.,5.]: kit.box(Vector3(LIFT.x+4.6,_low+4.7,z),Vector3(.3,.16,1.),"ffe2b0",Kit.GLOW)
	kit.box(Vector3(LIFT.x+4.45,_low+6.6,0.),Vector3(.16,1.9,8.),"22383f")
	kit.box(Vector3(LIFT.x,FLOOR+5.2,0.),Vector3(9.4,.5,11.6),"596164",Kit.PAINT)
	kit.harden(body)
	Kit.look(self,kit.commit())
	_rail = Kit.solid(body,Vector3(BACK-.1,FLOOR+1.2,0.),Vector3(.2,2.4,10.4))
	_bar = Node3D.new()
	add_child(_bar)
	var bar := Kit.new()
	bar.box(Vector3(BACK-.12,FLOOR+1.,0.),Vector3(.1,.12,10.2),"d6a23c")
	Kit.look(_bar,bar.commit())
	lift = Lift.new()
	add_child(lift)
	lift.position = LIFT
	lift.dress = func(extent: Vector3,ink: Color,steel: bool) -> Mesh:
		var part := Kit.new()
		part.box(Vector3.ZERO,extent,ink.to_html(false),Kit.STEEL if steel else Kit.PAINT)
		return part.commit()
	lift.setup(Vector2(8.,10.),_low,FLOOR)
	_switch(lift,Vector3(-1.,0.,4.72),PI)
	_switch(self,Vector3(BACK-1.2,FLOOR,5.9),-PI*.5)
	_switch(self,Vector3(LIFT.x+5.6,_low,5.4),PI*.5)
	for way: float in [-1.,1.]: _board(Vector3(EDGE+4.,FLOOR+4.6,way*62.),way)
	_sign(Vector3(24.5,FLOOR+6.9,39.16),0.,title,1.7)
	_sign(Vector3(24.5,FLOOR+6.9,12.84),PI,title,1.7)
	_sign(Vector3(LIFT.x+4.56,_low+6.6,0.),PI*.5,title,1.3)
	for i in [2,8,15,21]: _crane(-(i-(Train.CARS-1)*.5)*Train.CAR)
	for n in 40: _lamp_at(Vector3(BACK-5.,FLOOR+7.4,-LONG*.5+16.+n*32.),42.,6.,320.)
	for z: float in [-5.,5.]: _lamp_at(Vector3(LIFT.x+5.6,_low+4.4,z),26.,4.,260.)
	_lamp_at(LIFT+UP*(FLOOR+4.6),18.,3.,160.)
	for i in [2,8,15,21]: for x: float in [-6.,24.]: _lamp_at(Vector3(x,26.6,-(i-(Train.CARS-1)*.5)*Train.CAR),80.,16.,1400.)
	if fed: _substation()


# A slab on the ground below the lift, level whatever the ground does, with a
# ramp that a vehicle can climb.
func _landing(kit: Kit) -> void:
	var least := INF
	_low = -INF
	for x: float in [-6.,0.,6.,10.]: for z: float in [-7.,0.,7.]:
		var y: float = _deep.call(LIFT+Vector3(x,0.,z))
		_low = maxf(_low,y)
		least = minf(least,y)
	_low += .06
	kit.box(Vector3(LIFT.x+1.5,(_low+least-1.)*.5,0.),Vector3(15.,_low-least+1.,13.),"868a83",Kit.CAST,true)
	var edge := Vector3(LIFT.x+9.,_low,0.)
	var foot := edge+Vector3.RIGHT*6.
	foot.y = _deep.call(foot)-.1
	if edge.y-foot.y>.9:
		foot.x = edge.x+(edge.y-foot.y)*8.
		foot.y = _deep.call(foot)-.1
	var way := (foot-edge).normalized()
	var turn := Basis(way,way.cross(Vector3.FORWARD).normalized(),Vector3.BACK)
	kit.box((edge+foot)*.5-turn.y*.2,Vector3(edge.distance_to(foot),.4,9.),"7f837c",Kit.CAST,true,turn)


# Nothing of it casts shadows, there are many.
func _lamp_at(at: Vector3,wide: float,energy: float,seen: float) -> void:
	var lamp := OmniLight3D.new()
	lamp.position = at
	lamp.light_color = Color("ffe2b0")
	lamp.omni_range = wide
	lamp.light_energy = energy
	lamp.distance_fade_enabled = true
	lamp.distance_fade_begin = seen
	lamp.distance_fade_length = seen*.35
	add_child(lamp)
	lamps.append([lamp,energy])


# A post with buttons for the lift, facing along its local -Z.
func _switch(parent: Node3D,at: Vector3,yaw: float) -> void:
	var kit := Kit.new()
	kit.box(UP*.6,Vector3(.12,1.2,.12),"3a4244",Kit.STEEL)
	kit.box(UP*1.25,Vector3(.34,.46,.16),"d6a23c")
	for y: float in [1.16,1.34]: kit.box(Vector3(0.,y,-.09),Vector3(.12,.1,.04),"8fd6b0",Kit.GLOW)
	var post := Kit.look(parent,kit.commit())
	post.position = at
	post.rotation.y = yaw
	switches.append(post)


func _sign(at: Vector3,yaw: float,text: String,high: float) -> Label3D:
	var label := Label3D.new()
	var face := SystemFont.new()
	face.font_names = PackedStringArray(["Microsoft JhengHei","Noto Sans CJK TC"])
	label.font = face
	label.text = text
	label.font_size = 96
	label.pixel_size = high/96.
	label.outline_size = 0
	label.modulate = Color("ece4cf")
	label.double_sided = false
	label.position = at
	label.rotation.y = yaw
	add_child(label)
	return label


func _board(at: Vector3,way: float) -> void:
	var kit := Kit.new()
	kit.box(at,Vector3(7.4,2.,.24),"16262b")
	for x: float in [-3.4,3.4]: kit.box(at+Vector3(x,-2.8,0.),Vector3(.2,3.6,.2),"3a4244",Kit.STEEL)
	Kit.look(self,kit.commit())
	for face: float in [-1.,1.]:
		var label := _sign(at+Vector3(0.,0.,face*.14),0. if face>0. else PI,"",.46)
		label.modulate = Color("ffd07a")
		label.visibility_range_end = 220.
		_boards.append(label)


func _crane(z: float) -> void:
	var kit := Kit.new()
	var left := -Track.HALF-5.
	var right := BACK+4.
	var ink := "b58a35"
	for x: float in ([right] if _across else [left,right]):
		for t: float in [-6.,6.]:
			var foot: float = _deep.call(Vector3(x,0.,z+t))
			kit.box(Vector3(x,(26.5+foot)*.5,z+t),Vector3(1.6,27.5-foot,1.6),ink,Kit.PAINT)
		for n in 6:
			var y := 20.5-n*9.
			if y<_deep.call(Vector3(x,0.,z))+1.: continue
			kit.beam(Vector3(x,y,z-6.),Vector3(x,y+7.,z+6.),.4,.4,ink,Kit.PAINT)
			kit.box(Vector3(x,y,z),Vector3(.8,.6,12.),ink)
	for t: float in [-3.4,3.4]:
		kit.box(Vector3((left+right)*.5,29.,z+t),Vector3(right-left+4.,2.8,1.2),ink)
		for n in 16: kit.box(Vector3(left+n*(right-left)/15.,29.,z+t),Vector3(.3,3.,1.4),"8d6c2a")
	if not _across: kit.box(Vector3(left,28.5,z),Vector3(1.6,2.,14.),ink)
	kit.box(Vector3(right,28.5,z),Vector3(1.6,2.,14.),ink)
	Kit.look(self,kit.commit())
	var crane := Crane.new()
	crane.time = fposmod(z*.37,ROUND)
	crane.trolley = Node3D.new()
	crane.trolley.position = Vector3(BELT,30.6,z)
	add_child(crane.trolley)
	kit = Kit.new()
	kit.box(Vector3.ZERO,Vector3(5.,1.2,8.4),"4b5557",Kit.STEEL)
	kit.box(Vector3(0.,1.,0.),Vector3(3.,1.4,3.6),"6a7476")
	kit.box(Vector3(2.8,-1.6,-3.),Vector3(1.8,2.2,2.2),"2f6a72")
	Kit.look(crane.trolley,kit.commit())
	crane.grab = Node3D.new()
	add_child(crane.grab)
	kit = Kit.new()
	kit.box(Vector3(0.,.2,0.),Vector3(1.2,.4,11.6),"4b5557",Kit.STEEL)
	for t: float in [-5.8,5.8]: kit.box(Vector3(0.,.1,t),Vector3(2.4,.3,.4),"d6a23c")
	kit.box(Vector3(0.,.8,0.),Vector3(1.8,.8,2.4),"d6a23c")
	Kit.look(crane.grab,kit.commit())
	for x: float in [-.6,.6]:
		var rope := MeshInstance3D.new()
		rope.mesh = BoxMesh.new()
		rope.mesh.size = Vector3(.08,1.,.08)
		rope.mesh.material = Kit.paint(Kit.STEEL)
		rope.set_meta(&"x",x)
		add_child(rope)
		crane.ropes.append(rope)
	var ink_: String = Train.BOXES[absi(hash(int(z)))%Train.BOXES.size()]
	kit = Kit.new()
	Train.container(kit,Vector3.DOWN*2.9,ink_)
	var box := kit.commit()
	crane.boxed = Kit.look(crane.grab,box)
	crane.carrier = Node3D.new()
	add_child(crane.carrier)
	kit = Kit.new()
	kit.box(Vector3(0.,.85,0.),Vector3(2.8,.5,13.),"59646a",Kit.STEEL)
	for t in 4: for x: float in [-1.1,1.1]: kit.box(Vector3(x,.45,-4.5+t*3.),Vector3(.5,.9,.9),"22272a",Kit.STEEL)
	for t: float in [-6.4,6.4]: kit.box(Vector3(0.,.9,t),Vector3(2.,.24,.1),"fff1d2",Kit.GLOW)
	Kit.look(crane.carrier,kit.commit())
	crane.cargo = Kit.look(crane.carrier,box)
	crane.cargo.position.y = 4.
	# The shed it brings the boxes to.
	kit = Kit.new()
	var shed := Vector3(BELT+.6,FLOOR,z+58.)
	kit.box(shed+UP*6.,Vector3(7.4,.4,18.),"596164")
	for x: float in [-3.6,3.6]: kit.box(shed+Vector3(x,3.,0.),Vector3(.3,6.,18.),"6a736f",Kit.PAINT,true)
	kit.box(shed+Vector3(0.,3.,8.9),Vector3(7.,6.,.3),"22282a",Kit.PAINT,true)
	kit.box(shed+Vector3(0.,2.8,-8.4),Vector3(6.9,5.6,.05),"101416")
	Kit.look(self,kit.commit())
	kit.harden(get_child(0))
	_cranes.append(crane)
	_work(crane,z)


# One round: down to the train, across, down to the carrier and off with it.
func _work(crane: Crane,z: float) -> void:
	var t := crane.time
	var ramp := func(a: float,b: float) -> float: return smoothstep(a,b,t)
	var over: float = 1.-ramp.call(0.,9.)+ramp.call(27.,37.)
	var deep: float = ramp.call(9.,17.)-ramp.call(20.,28.)+ramp.call(37.,46.)-ramp.call(49.,58.)
	var x := lerpf(Track.LANE,BELT,over)
	var floor_: float = Train.ROOF-.3 if t<30. else FLOOR+4.
	var y := lerpf(26.,floor_,deep)
	crane.trolley.position.x = x
	crane.grab.position = Vector3(x,y,z)
	crane.boxed.visible = t>18.5 and t<47.5
	crane.cargo.visible = t>=47.5 and t<62.
	for rope in crane.ropes:
		rope.position = Vector3(x+rope.get_meta(&"x"),(y+30.)*.5,z)
		rope.scale.y = 30.-y
	var away: float = 58.*(ramp.call(50.,60.)-ramp.call(63.,72.))
	crane.carrier.position = Vector3(BELT,FLOOR,z+away)


func _substation() -> void:
	var kit := Kit.new()
	var c := Vector3(32.5,FLOOR,-58.)
	kit.box(c+UP*3.,Vector3(12.,6.,20.),"8a8f88",Kit.CAST,true)
	kit.box(c+UP*6.2,Vector3(13.,.4,21.),"596164")
	for n in 5: kit.box(c+Vector3(-6.06,2.6,-7.6+n*3.),Vector3(.12,3.6,1.8),"4f5a5c",Kit.STEEL)
	for n in 4:
		var at := c+Vector3(-3.+(n%2)*6.,6.4,-5.+(n/2)*10.)
		kit.box(at+UP*1.4,Vector3(3.6,2.8,4.6),"6a7476",Kit.STEEL)
		for k in 3:
			kit.box(at+Vector3(-1.1+k*1.1,3.6,0.),Vector3(.32,1.6,.32),"7a4a30")
			kit.box(at+Vector3(-1.1+k*1.1,4.5,0.),Vector3(.5,.2,.5),"c5bb8b",Kit.STEEL)
		for k in 6: kit.box(at+Vector3(0.,1.4,-1.9+k*.76),Vector3(4.1,2.2,.12),"59646a",Kit.STEEL)
	# Cables to the coils in the walls of the track.
	for k in 3: kit.beam(Vector3(26.4,FLOOR+.12,-49.6+k*.4),Vector3(EDGE+.6,FLOOR+.12,-49.6+k*.4),.22,.2,"33393b",Kit.PAINT)
	kit.box(Vector3(26.3,FLOOR+1.2,PLACE.z),Vector3(.7,2.4,1.8),"2f6a72",Kit.PAINT,true)
	kit.box(Vector3(25.92,FLOOR+1.15,PLACE.z-.4),Vector3(.12,.7,.18),"d2522c")
	kit.box(Vector3(25.93,FLOOR+1.75,PLACE.z),Vector3(.06,.6,1.4),"16262b")
	Kit.look(self,kit.commit())
	kit.harden(get_child(0))
	_state = _sign(Vector3(25.88,FLOOR+1.75,PLACE.z),-PI*.5,"",.15)
	_state.modulate = Color("ffd07a")
	_sign(Vector3(26.44,FLOOR+5.1,-58.),-PI*.5,"軌道牽引變電所",1.)
	_lamp = MeshInstance3D.new()
	_lamp.mesh = BoxMesh.new()
	_lamp.mesh.size = Vector3(.3,.3,.3)
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_lamp.mesh.material = glow
	_lamp.position = Vector3(26.3,FLOOR+2.6,PLACE.z)
	add_child(_lamp)


func supply(on: bool,megawatts: float) -> void:
	for one: Array in lamps: one[0].light_energy = one[1]*(1. if on else .15)
	if not _state: return
	_state.text = "軌道供電  %d MW"%roundi(megawatts) if on else "軌道已斷電"
	(_lamp.mesh.material as StandardMaterial3D).albedo_color = Color("57e08a") if on else Color("d2522c")


## The cranes work while a train stands here and there is current.
func step(dt: float,busy: bool,actor: CharacterBody3D,vehicles: Array) -> void:
	lift.step(dt,actor,vehicles)
	var there := lift.upstairs()
	_rail.disabled = there
	_bar.visible = not there
	for crane in _cranes:
		# What hangs in the air is still set down before the train leaves.
		if not busy and (crane.time<9. or crane.time>60.): continue
		crane.time = fposmod(crane.time+dt,ROUND)
		_work(crane,crane.trolley.position.z)


## No box may be down in the train when it wants to go.
func clear() -> bool:
	return _cranes.all(func(crane: Crane) -> bool: return crane.time<9. or crane.time>28.)


func write(text: String) -> void:
	for board in _boards: if board.text!=text: board.text = text
