extends RefCounted
## Draws the frames and mains in the well of a core. Everything repeats a box or
## a cylinder, so that a whole shaft stays at a few draw calls.
const Works := preload("res://scripts/world/ring/core_works.gd")
const Lod := preload("res://scripts/world/view/lod.gd")
const LENGTH := 96.


# How far a length of small parts has to be drawn. The shell hides them from
# everywhere but the inside of the well.
static func reach() -> float:
	return Vector2(Works.LINING,Lod.FADES.CLOSE_DROP.y+LENGTH*.5).length()


static func furnish(target,works: Works,near: bool) -> void:
	for close: bool in ([false,true] if near else [false]):
		var boxes: Array[Works.Piece] = []
		var tubes: Array[Works.Piece] = []
		var discs: Array[Works.Piece] = []
		for part in works.parts:
			if part.close!=close: continue
			if not part.round_body: boxes.append(part)
			elif part.t.basis.z.length()<3. or part.solid and part.t.basis.z.length()<LENGTH: discs.append(part)
			else: tubes.append(part)
			if near and part.solid: target._collider(part.t.origin,part.t.basis.get_scale().abs(),part.t.basis.orthonormalized())
		_batch(target,boxes,BoxMesh.new(),target.Finish.STEEL,close)
		# Long pipes end in a wall, a joint or another pipe.
		_batch(target,tubes,_cylinder(6 if close else 12,false),target.Finish.DRUM,close)
		_batch(target,discs,_cylinder(6 if close else 12,true),target.Finish.DRUM,close)


static func _cylinder(sides: int,capped: bool) -> CylinderMesh:
	var pipe := CylinderMesh.new()
	pipe.height = 1.
	pipe.top_radius = .5
	pipe.bottom_radius = .5
	pipe.radial_segments = sides
	pipe.rings = 0
	pipe.cap_top = capped
	pipe.cap_bottom = capped
	return pipe


# A shaft is a thousand metres high. In lengths of it, most is out of the view.
static func _batch(target,parts: Array[Works.Piece],mesh: Mesh,finish: int,close: bool) -> void:
	var lengths := {}
	for part in parts:
		var z := part.t.basis.z
		var n := -1 if absf(z.y)>LENGTH or part.t.basis.y.length()>LENGTH else floori(part.t.origin.y/LENGTH)
		if not lengths.has(n): lengths[n] = [] as Array[Works.Piece]
		lengths[n].append(part)
	for n in lengths: _length(target,lengths[n],mesh,finish,close)


static func _length(target,parts: Array[Works.Piece],mesh: Mesh,finish: int,close: bool) -> void:
	var stand := Transform3D(Basis(Vector3.RIGHT,PI*.5),Vector3.ZERO)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = mesh
	batch.instance_count = parts.size()
	var w: Color = target.weather
	var look := Color(finish+(target.CLOSE_DETAIL if close else 0),w.g,w.b,w.a)
	var inks := {}
	for i in parts.size():
		var part := parts[i]
		if not inks.has(part.ink): inks[part.ink] = Color(part.ink)
		batch.set_instance_transform(i,part.t*stand if part.round_body else part.t)
		batch.set_instance_color(i,inks[part.ink])
		batch.set_instance_custom_data(i,look)
	var node := MultiMeshInstance3D.new()
	node.name = "CoreFittings" if close else "CoreWorks"
	node.multimesh = batch
	node.material_override = target.surfaces_material
	# The shell keeps the sun out. Shadows of thousands of bars cost too much.
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if close:
		node.visibility_range_end = reach()
	target.add_child(node)
