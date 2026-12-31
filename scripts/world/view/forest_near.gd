extends Node3D
## The close mesh of every tree around the viewer. Few trees stand within reach
## at a time, so their batches are filled again after every few metres. The
## shader fades each tree over from the fine mesh, which keeps the shadow.
const Trees := preload("res://scripts/world/view/flora_mesh.gd")
const Lod := preload("res://scripts/world/view/lod.gd")
const STRIDE := 20 # Of forest_stand.gd.
const MARGIN := 12. # Metres of reach beyond the fade.
const STEP := 6. # Movement that fills the batches again.
var buffers: Dictionary[int,PackedFloat32Array]
var batches: Dictionary[int,MultiMesh] = {}
var _at := Vector3.INF


func _init(all: Dictionary[int,PackedFloat32Array]) -> void:
	buffers = all
	process_priority = 1000 # After whatever moves the camera.


func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera: return
	var p := to_local(camera.global_position)
	if p.distance_to(_at)<STEP: return
	fill(p)


func fill(p: Vector3) -> void:
	_at = p
	var reach: float = Lod.FADES.TREE_FADE.y+MARGIN
	for kind in buffers:
		var near := gather(buffers[kind],p,reach)
		if near.is_empty():
			if batches.has(kind): batches[kind].visible_instance_count = 0
			continue
		if not batches.has(kind): _open(kind)
		var batch := batches[kind]
		batch.instance_count = near.size()/STRIDE
		batch.visible_instance_count = -1
		batch.buffer = near


# Instances whose foot lies within reach, marked for the shader.
static func gather(all: PackedFloat32Array, p: Vector3, reach: float) -> PackedFloat32Array:
	var near := PackedFloat32Array()
	for i in range(0,all.size(),STRIDE):
		if Vector3(all[i+3],all[i+7],all[i+11]).distance_squared_to(p)>reach*reach: continue
		var one := all.slice(i,i+STRIDE)
		one[STRIDE-1] = 1.
		near.append_array(one)
	return near


func _open(kind: int) -> void:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = Trees.close(kind)
	batches[kind] = batch
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = Trees.swap_material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
