extends Node3D
## What a pump changes in one bay of a park: the water of its streams, the bed
## below, the lake, the jets and the lamp of its box. The bay is built once.
const Pumps := preload("res://scripts/world/ring/park_pumps.gd")
const Plan := Pumps.Plan
const BOX := AABB(Vector3(-.65,.1,-.36),Vector3(1.3,1.85,.72))
const RUNS := Color("8ff0c4")
const STOPS := Color("ffb067")
static var _lamps: Dictionary[Color,StandardMaterial3D] = {}
var plan: Plan
var bed: ShaderMaterial
var lakes: Array[Node3D] = []
var jets: Array[Node3D] = [] # With their pump as meta, like the rest.
var streams: Array[GeometryInstance3D] = []
var pools: Array[Node3D] = [] # What a lake leaves in the mouth of a dry stream.
var boxes: Array[Node3D] = []


func _init(of: Plan) -> void:
	plan = of


## A box for pump `n`, with its foot at `at`. The cabinet itself is concrete work of the bay.
func add_box(n: int, at: Transform3D, near: bool) -> void:
	var box := Node3D.new()
	box.transform = at
	box.set_meta(&"pump",n)
	add_child(box)
	var lamp := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = .13
	ball.height = .26
	ball.radial_segments = 12
	ball.rings = 6
	lamp.mesh = ball
	lamp.position = Vector3(.5,3.12,0.)
	lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	box.add_child(lamp)
	box.set_meta(&"lamp",lamp)
	if near:
		var label := Label3D.new()
		label.font_size = 56
		label.pixel_size = .0021
		label.outline_size = 9
		label.position = Vector3(0.,1.5,.375)
		label.visibility_range_end = 40.
		box.add_child(label)
		box.set_meta(&"label",label)
	boxes.append(box)


func refresh(pumps: Pumps) -> void:
	var ebb := pumps.ebb(plan)
	for lake in lakes: lake.position.y = -ebb
	var fronts := PackedFloat32Array()
	for i in plan.streams.size(): fronts.append(minf(1e6,pumps.front(plan,i)))
	fronts.resize(8)
	if bed: bed.set_shader_parameter("fronts",fronts)
	for node in streams:
		var front := fronts[node.get_meta(&"stream")]
		node.visible = front>0.
		node.set_instance_shader_parameter(&"front",front)
	for node in pools:
		var i: int = node.get_meta(&"stream")
		node.visible = fronts[i]<plan.streams[i].p.size()*Plan.RUN
		node.position.y = -ebb
	for jet in jets: jet.visible = pumps.left(plan,jet.get_meta(&"pump"))==0
	for box in boxes:
		var left := pumps.left(plan,box.get_meta(&"pump"))
		var ink := STOPS if left else RUNS
		box.get_meta(&"lamp").material_override = _lamp(ink)
		if not box.has_meta(&"label"): continue
		var label: Label3D = box.get_meta(&"label")
		label.text = "水泵\n"+status(left)
		label.modulate = ink


static func status(left: int) -> String:
	return "運轉中" if left==0 else ("停電" if left & Pumps.CABLE else "葉輪卡住")


static func _lamp(ink: Color) -> StandardMaterial3D:
	if not _lamps.has(ink):
		var made := StandardMaterial3D.new()
		made.albedo_color = ink
		made.emission_enabled = true
		made.emission = ink
		made.emission_energy_multiplier = 1.6
		_lamps[ink] = made
	return _lamps[ink]


## Where a ray meets a box, by the number of its pump.
func hit(eye: Vector3, ray: Vector3, limit: float) -> Dictionary:
	for box in boxes:
		var pose := box.global_transform.affine_inverse()
		var point = BOX.intersects_ray(pose*eye,pose.basis*ray)
		if point==null: continue
		var p := box.global_transform*Vector3(point)
		if eye.distance_to(p)<limit: return {"kind":"pump","id":Pumps.key(plan,box.get_meta(&"pump")),"flow":self,"box":box,"point":p,"pos":box.global_position,"distance":eye.distance_to(p)}
	return {}
