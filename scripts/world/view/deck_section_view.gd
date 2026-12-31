extends RefCounted
## Hangs the frames, mains and plant of an open deck into its bay.
const Plan := preload("res://scripts/world/ring/deck_section.gd")
const Lod := preload("res://scripts/world/view/lod.gd")
const Batch := preload("res://scripts/world/view/deck_surface_batch.gd")


static func furnish(target,section: Plan) -> void: place(target,section.parts)


static func place(target,parts: Array[Plan.Piece]) -> void:
	var mains: Array[Array] = []
	var small: Array[Array] = []
	var boxes: Array[Plan.Piece] = []
	for part in parts:
		if part.round_body: (small if part.close else mains).append([part.t,part.ink])
		elif part.close and not part.glow: boxes.append(part)
		else: target._box(part.t.origin,part.t.basis.get_scale().abs(),part.ink,part.solid,part.glow,part.t.basis.orthonormalized(),part.finish)
	pipes(target,mains)
	_near(pipes(target,small))
	if boxes.is_empty(): return
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = BoxMesh.new()
	batch.instance_count = boxes.size()
	var w: Color = target.weather
	for i in boxes.size():
		var part := boxes[i]
		batch.set_instance_transform(i,part.t)
		batch.set_instance_color(i,Color(part.ink))
		batch.set_instance_custom_data(i,Color(part.finish+target.CLOSE_DETAIL,w.g,w.b,w.a))
		if part.solid: target._collider(part.t.origin,part.t.basis.get_scale().abs(),part.t.basis.orthonormalized())
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = target.surfaces_material
	target.add_child(node)
	_near(node)


# Rails, cables and brackets have faded out where they are left away.
static func _near(node: MultiMeshInstance3D) -> void:
	if not node: return
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end = Lod.FADES.CLOSE_FADE.y+node.multimesh.get_aabb().size.length()*.5


# Each pipe is a transform along Z and an ink. There are many, so they are plain.
static func pipes(target,tubes: Array[Array]) -> MultiMeshInstance3D:
	if tubes.is_empty(): return null
	var body := CylinderMesh.new()
	body.height = 1.
	body.top_radius = .5
	body.bottom_radius = .5
	body.radial_segments = 10
	body.rings = 0
	var at: Array[Transform3D] = []
	var inks := PackedColorArray()
	for tube in tubes:
		at.append(tube[0]*Transform3D(Basis(Vector3.RIGHT,PI*.5),Vector3.ZERO))
		inks.append(Color(tube[1]))
	return target._batch(at,inks,false,body)
