extends StaticBody3D
## A plain goods lift between two heights, big enough for a vehicle. E inside
## sends it, E outside calls it. The yard steps it before the traveller moves.
const Prop := preload("res://scripts/world/view/prop_material.gd")
const Along := preload("res://scripts/world/view/ride_along.gd")
const Voice := preload("res://scripts/audio/lift_voice.gd")
const UP := Vector3.UP
const SPEED := 3.2
const PUSH := 1.4
var size: Vector2
var low := 0.
var high := 0.
var pace := 0.
var goal := 0.
var dress := Callable() # Size, colour and whether it is steel, to a mesh of its own finish.
var _gates := []
var _voice: Voice


## `width` along X and Z. Its floor is flush at both heights. The open sides
## face along local X.
func setup(width: Vector2,bottom: float,top: float) -> void:
	size = width
	low = bottom
	high = top # The way out there is towards local -X.
	goal = bottom
	position.y = bottom
	collision_layer = 3
	set_meta(&"no_item_drop",true)
	var steel := Prop.solid(Color("4b5557"),.6,.5)
	var bright := Prop.solid(Color("d6a23c"),.6)
	_box(Vector3(0.,-.15,0.),Vector3(size.x,.3,size.y),steel,true)
	for z: float in [-1.,1.]:
		_box(Vector3(0.,.55,z*(size.y*.5-.08)),Vector3(size.x,1.1,.12),bright,true)
		_box(Vector3(0.,1.9,z*(size.y*.5-.08)),Vector3(size.x,.1,.1),steel)
		for x: float in [-1.,1.]: _box(Vector3(x*(size.x*.5-.1),1.6,z*(size.y*.5-.1)),Vector3(.18,3.2,.18),steel)
	for x: float in [-1.,1.]: _box(Vector3(x*(size.x*.5-.1),3.2,0.),Vector3(.2,.2,size.y),steel)
	# Bars that are down while it moves.
	for x: float in [-1.,1.]:
		var gate := _box(Vector3(x*(size.x*.5-.12),.9,0.),Vector3(.08,.12,size.y-.3),bright)
		var wall := CollisionShape3D.new()
		wall.shape = BoxShape3D.new()
		wall.shape.size = Vector3(.1,2.4,size.y)
		wall.position = Vector3(x*(size.x*.5-.05),1.2,0.)
		wall.disabled = true
		add_child(wall)
		_gates.append([gate,wall])


func _box(at: Vector3,extent: Vector3,paint: ShaderMaterial,solid := false) -> MeshInstance3D:
	var look := MeshInstance3D.new()
	if dress.is_valid(): look.mesh = dress.call(extent,paint.get_shader_parameter("tint"),paint.get_shader_parameter("metal")>0.)
	else:
		look.mesh = BoxMesh.new()
		look.mesh.size = extent
		look.mesh.material = paint
	look.position = at
	add_child(look)
	if solid:
		var part := CollisionShape3D.new()
		part.shape = BoxShape3D.new()
		part.shape.size = extent
		part.position = at
		add_child(part)
	return look


func holds(p: Vector3) -> bool:
	var q := global_transform.affine_inverse()*p
	return absf(q.x)<size.x*.5 and absf(q.z)<size.y*.5 and q.y>-.3 and q.y<3.


func moving() -> bool: return absf(position.y-goal)>.0005


func send() -> void:
	if moving(): return
	goal = low if position.y>(low+high)*.5 else high
	if not _voice and is_inside_tree(): _voice = Voice.hang(self,SPEED)


## Has it wait at one end from the start.
func rest(above: bool) -> void:
	goal = high if above else low
	position.y = goal
	_edge()


## Whether it stands at its upper end, and a gate there may open.
func upstairs() -> bool: return not moving() and goal==high


## Words for E, for somebody at this point.
func words(p: Vector3) -> String:
	if moving(): return ""
	if holds(p+UP*.3): return "搭升降梯"+("下去" if position.y>(low+high)*.5 else "上去")
	return "叫升降梯" if absf(p.y-global_position.y)>3. else ""


func step(delta: float,actor: CharacterBody3D,vehicles: Array) -> void:
	if not moving(): return
	var left := goal-position.y
	pace = minf(minf(pace+PUSH*delta,SPEED),sqrt(2.*PUSH*absf(left))+.02)
	var rise := signf(left)*minf(absf(left),pace*delta)
	if absf(left)<=pace*delta: pace = 0.
	Along.carry(Transform3D(Basis.IDENTITY,UP*rise),holds,actor,vehicles)
	position.y = goal if pace==0. else position.y+rise
	force_update_transform()
	if _voice: _voice.follow(pace,moving())
	for gate: Array in _gates:
		gate[0].position.y = .9 if moving() else 3.
		gate[1].disabled = not moving()
	_edge()


# Upstairs nobody walks off the far side, into the air.
func _edge() -> void:
	if moving() or position.y<(low+high)*.5: return
	_gates[1][0].position.y = .9
	_gates[1][1].disabled = false
