extends Node3D
## Switches of a power station that somebody can walk up to and press. They
## answer to the same calls as those of a maintenance lift. A station says what
## each of them does now in `action`, and does it in `operate`.
const Prop := preload("res://scripts/world/view/prop_material.gd")
const Lift := preload("res://scripts/world/view/core_lift.gd")
const UP := Vector3.UP
const KEY := Vector3(.62,.42,.14)
const REACH := 2.6
const AMBER := Color("ffd07a")
const GREEN := Color("9bf6ce")
const RED := Color("ff8461")
var feedback := ""
var posts: Array = [] # Foot of each switch, and the way its face looks.
var labels: Array[Label3D] = []


func action(_i: int) -> String: return ""


func operate(_i: int) -> String: return ""


# Whether the switches know what they belong to.
func powered() -> bool: return true


func _mesh(parent: Node3D,at: Vector3,size: Vector3,ink: String) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := Prop.solid(Color(ink),.7)
	mesh.material = mat
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.position = at
	parent.add_child(part)
	return part


func _label(parent: Node3D,at: Vector3,words: String,scale_m: float) -> Label3D:
	var label := Label3D.new()
	label.text = words
	label.font_size = 56
	label.pixel_size = scale_m
	label.outline_size = 0
	label.position = at
	label.double_sided = false
	parent.add_child(label)
	return label


static func _turn(post: Array) -> Transform3D:
	return Transform3D(Basis.looking_at(-post[1],UP),post[0])


# The face of a switch, in the plan of the station.
static func face(post: Array) -> AABB:
	var t := _turn(post)
	return t*AABB(Vector3(0,1.15,.24)-KEY*.5,KEY)


func _post(post: Array,title: String) -> void:
	posts.append(post)
	var desk := StaticBody3D.new()
	desk.collision_layer = 3
	desk.transform = _turn(post)
	add_child(desk)
	for part: Array in [[Vector3(0,.8,0),Vector3(1.1,1.6,.34),"445055"],[Vector3(0,1.62,.02),Vector3(1.2,.1,.44),"b97b32"],[Vector3(0,.09,0),Vector3(1.3,.18,.6),"283032"]]:
		_mesh(desk,part[0],part[1],part[2])
		var solid := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = part[1]
		solid.shape = shape
		solid.position = part[0]
		desk.add_child(solid)
	_mesh(desk,Vector3(0,1.15,.23),KEY,"51392d")
	_label(desk,Vector3(0,1.47,.18),title,.0018)
	labels.append(_label(desk,Vector3(0,1.15,.31),"",.0021))


# What each switch does now. Those that cannot be used are `refused`.
func _relabel(refused: Array) -> void:
	for i in labels.size():
		labels[i].text = action(i)
		labels[i].modulate = RED if labels[i].text in refused else AMBER


func pick(actor: CharacterBody3D,eye: Vector3,ray: Vector3,limit: float) -> Dictionary:
	if not powered() or actor.get("mount"): return {}
	for i in posts.size():
		var box := global_transform*face(posts[i])
		var hit = box.grow(.014).intersects_ray(eye,ray)
		if hit==null or eye.distance_to(hit)>=limit: continue
		var command := {"kind":"lift","lift":self,"switch":i,"button":box,"point":hit,"distance":eye.distance_to(hit),"label":action(i)}
		if reachable(command,actor) and _clear(eye,hit,actor): return command
	return {}


func _clear(from: Vector3,to: Vector3,actor: CharacterBody3D) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from,to-from.direction_to(to)*.06,1|8,[actor.get_rid()])
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func reachable(command: Dictionary,actor: CharacterBody3D) -> bool:
	if not is_inside_tree() or command.label!=action(command.switch): return false
	var chest := Lift._chest(actor)
	return chest.distance_to(command.point)<REACH and _clear(chest,command.point,actor)


func use(command: Dictionary,actor: CharacterBody3D) -> bool:
	if not reachable(command,actor): return false
	feedback = operate(command.switch)
	return true
