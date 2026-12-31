extends Node3D
## Burning street lamps of one storey up close, or of one structure on a page
## of the skyline. Shown while its substation is live.
const Plan := preload("res://scripts/world/ring/boulevard_plan.gd")
const Receiving := preload("res://scripts/world/ring/receiving_state.gd")
enum Kind { HEAD, STREET, COLUMN }
var site: Plan.Receiving.Site
var heads := PackedVector3Array()
static var _glow := _look() # Ready before any builder thread asks.


static func material() -> ShaderMaterial: return _glow


static func _look() -> ShaderMaterial:
	var look := ShaderMaterial.new()
	look.shader = preload("res://shaders/world/street_lamp.gdshader")
	return look


func _init(source: Plan.Receiving.Site) -> void:
	site = source
	hide()


func follow(stations: Receiving) -> void: visible = stations.live(site)


func lay(points: PackedVector3Array,kind: Kind) -> void:
	if points.is_empty(): return
	if kind==Kind.HEAD: heads.append_array(points)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = points.size()
	var bounds := AABB(points[0],Vector3.ZERO)
	for i in points.size():
		bounds = bounds.expand(points[i])
		batch.set_instance_transform(i,Transform3D(Basis.IDENTITY,points[i]))
		batch.set_instance_custom_data(i,Color(kind,0.,0.,0.))
	batch.custom_aabb = bounds.grow(60.)
	var view := MultiMeshInstance3D.new()
	view.multimesh = batch
	view.material_override = material()
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)
