extends RefCounted
## Every tree of one bay, ready to draw and to walk into. A worker expands the
## canopy tiles, and a bay changing its detail hands the result on, so walking
## into a forest never waits for thousands of trees.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Volume := Terrain.Volume
const Flora := preload("res://scripts/world/ring/flora.gd")
const Trees := preload("res://scripts/world/view/flora_mesh.gd")
const Near := preload("res://scripts/world/view/forest_near.gd")
const STRIDE := 20 # Transform, colour and custom data of an instance.
var buffers: Dictionary[int,PackedFloat32Array] = {}
var count := 0
var faces := PackedVector3Array()
var task := -1
var _shape: ConcavePolygonShape3D


func _init(terrain: Terrain, volume: Volume, cell: Volume.Cell) -> void:
	if cell.growth.trees.is_empty() and cell.growth.canopy.is_empty(): return
	task = WorkerThreadPool.add_task(_grow.bind(terrain,volume,cell.growth),false,"Forest")


func ready() -> bool:
	if task>=0 and WorkerThreadPool.is_task_completed(task): finish()
	return task<0


func finish() -> void:
	if task<0: return
	WorkerThreadPool.wait_for_task_completion(task)
	task = -1


func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE and task>=0: WorkerThreadPool.wait_for_task_completion(task)


func _grow(terrain: Terrain, volume: Volume, growth: Flora.Growth) -> void:
	for i in growth.trees.size():
		var tree := growth.trees[i]
		_plant(terrain,tree,growth.kinds[i],Flora.tile_at(Vector2(tree.x,tree.z)))
	for tile in growth.canopy:
		var single := Flora.expand(volume.data,tile,volume.x-Volume.HALF,volume.z-Volume.HALF)
		var id := Flora.tile_at(Vector2(tile.x,tile.y))
		for i in single.trees.size(): _plant(terrain,single.trees[i],single.kinds[i],id)


func _plant(terrain: Terrain, tree: Vector3, kind: int, tile: Vector2i) -> void:
	var y := terrain.height(tree.x,tree.z)
	if y<2.: return
	var turn := fposmod(tree.x*1.7+tree.z*2.3,TAU)
	var wide := tree.y*(.88+.24*fposmod(tree.x*.37+tree.z*.61,1.))
	var c := cos(turn)*wide
	var s := sin(turn)*wide
	var shade := .84+.3*fposmod(tree.x*.53+tree.z*.29,1.)
	# The way to the middle of the tile and its hand-over distance.
	var way := (Vector2(tile)+Vector2.ONE*.5)*Flora.TILE-Vector2(tree.x,tree.z)
	if not buffers.has(kind): buffers[kind] = PackedFloat32Array()
	buffers[kind].append_array(PackedFloat32Array([c,0,s,tree.x,0,tree.y,0,y,-s,0,c,tree.z,
		shade,shade,shade*.96,1.,way.x,way.y,Flora.reach(tile),0.]))
	count += 1
	# Two crossed panels stop a capsule as well as a round trunk does, for a
	# fraction of the time spent on building the shape.
	var r := tree.y*Trees.girth(kind)*.5
	var base := Vector3(tree.x,y,tree.z)
	for side: Vector3 in [Vector3(r,0,0),Vector3(0,0,r)]:
		var a := base-side-Vector3.UP
		var b := base+side-Vector3.UP
		var up := Vector3.UP*9.
		faces.append_array(PackedVector3Array([a,b,a+up,b,b+up,a+up]))


# Building the shape takes a while, so middle bays prepare it a frame later.
func shape() -> ConcavePolygonShape3D:
	if not _shape and not faces.is_empty():
		_shape = ConcavePolygonShape3D.new()
		_shape.backface_collision = true
		_shape.set_faces(faces)
		faces.clear()
	return _shape


func draw(bay: Node3D, fine: bool) -> void:
	for kind in buffers:
		var node := _batch(bay,kind,fine)
		if not fine: continue
		# The simple mesh casts the shadow of the fine one.
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.material_override = Trees.swap_material()
		_batch(bay,kind,false).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	if fine and not buffers.is_empty(): bay.add_child(Near.new(buffers))


func _batch(bay: Node3D, kind: int, fine: bool) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = Trees.of(kind,fine)
	batch.instance_count = buffers[kind].size()/STRIDE
	batch.buffer = buffers[kind]
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = Trees.material()
	bay.add_child(node)
	return node
