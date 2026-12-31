extends RefCounted
## Boxes too small to see from afar, such as the steel that sticks out of broken
## concrete. Drawn square by square, and only near the traveller.
const SQUARE := 42.
const REACH := 84. # From the middle of a square.


static func scatter(parent: Node3D, frames: Array[Transform3D], inks: PackedColorArray, wear: PackedColorArray, material: Material) -> void:
	var squares := {}
	for i in frames.size():
		var at := frames[i].origin
		squares.get_or_add(Vector2i((Vector2(at.x,at.z)/SQUARE).floor()),PackedInt32Array()).append(i)
	for square: Vector2i in squares:
		var own: PackedInt32Array = squares[square]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = _box()
		batch.instance_count = own.size()
		for n in own.size():
			batch.set_instance_transform(n,frames[own[n]])
			batch.set_instance_color(n,inks[own[n]])
			batch.set_instance_custom_data(n,wear[own[n]])
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.material_override = material
		node.visibility_range_end = REACH
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)


static var _shape: BoxMesh
static func _box() -> BoxMesh:
	if not _shape: _shape = BoxMesh.new()
	return _shape
