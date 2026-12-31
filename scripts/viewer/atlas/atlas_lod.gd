extends TextureRect
## Render the departing band at the moving camera's scale. Only the terrain
## is blended. The pointer, controls and labels stay on the live viewport.
const Edges := preload("res://scripts/viewer/atlas/atlas_edges.gd")
const DURATION := .20
var buffer := SubViewport.new()
var previous := Camera3D.new()
var terrain := MeshInstance3D.new()
var edges := Edges.new()
var towers := MultiMeshInstance3D.new()
var _ratio := 1.
var _offset := Vector3.ZERO
var _elapsed := 0.


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	buffer.own_world_3d = true
	buffer.render_target_update_mode = SubViewport.UPDATE_DISABLED
	buffer.gui_disable_input = true
	add_child(buffer)
	buffer.add_child(previous)
	previous.projection = Camera3D.PROJECTION_ORTHOGONAL
	buffer.add_child(terrain)
	buffer.add_child(edges)
	buffer.add_child(towers)
	texture = buffer.get_texture()
	hide()


func begin(band: Edges.Band, center: MeshInstance3D, neighbours: Edges, columns: MultiMeshInstance3D, camera: Camera3D, ratio: float) -> void:
	# Share uploaded meshes. Only the shader parameters of the old frame
	# must be isolated from updates to the new grid and its urban overlay.
	terrain.mesh = center.mesh
	terrain.material_override = center.material_override.duplicate()
	edges.shade = neighbours.shade.duplicate()
	for d in edges.sides:
		var live := neighbours.sides[d].material_override
		edges.sides[d].material_override = edges.shade if live==neighbours.shade else live.duplicate()
	edges.display(band)
	for tile in edges.fragments:
		var live := neighbours.fragments[tile].material_override
		edges.fragments[tile].material_override = edges.shade if live==neighbours.shade else live.duplicate()
	edges.set_relief(neighbours.shade.get_shader_parameter("relief"))
	towers.multimesh = columns.multimesh if columns.visible else null
	towers.material_override = columns.material_override
	previous.environment = camera.environment
	_ratio = ratio
	_offset = camera.position
	_elapsed = 0.
	buffer.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	show()


func align(camera: Camera3D) -> void:
	# Translation between the old and new camera origins includes the
	# difference in sampled height at the cursor, not just the XZ shift.
	_offset -= camera.position*_ratio
	advance(camera,0.)


func advance(camera: Camera3D, delta: float) -> void:
	if not visible: return
	_elapsed += delta
	if _elapsed>=DURATION:
		finish()
		return
	buffer.size = camera.get_viewport().size
	previous.basis = camera.basis
	previous.position = _offset+camera.position*_ratio
	previous.size = camera.size*_ratio
	modulate.a = 1.-smoothstep(0.,DURATION,_elapsed)


func finish() -> void:
	if not visible: return
	hide()
	buffer.render_target_update_mode = SubViewport.UPDATE_DISABLED
	terrain.mesh = null
	terrain.material_override = null
	towers.multimesh = null
	for side in edges.sides.values():
		side.mesh = null
		side.material_override = null
	for patch in edges.fragments.values(): patch.queue_free()
	edges.fragments.clear()
	edges.shade = null
