extends Node3D
## The outer ring has its own worker and no texture-array slots. A 4 km page
## can cross the detailed window without borrowing another district's shadow.
const Page := preload("res://scripts/world/ring/horizon_page.gd")
const Grid := preload("res://scripts/world/ring/stream_grid.gd")
const SPAN := Page.Volume.SPAN
const RADIUS := 6
const REACH := RADIUS*SPAN
const INNER := 7500. # Preload before the shader's 8100–10400 m hand-off.
var material := ShaderMaterial.new()
var pages: Dictionary[Vector2i,MeshInstance3D] = {}
var wanted: Array[Vector2i] = []
var fading := {}
var pending := Vector2i.MAX
var worker := Thread.new()
var moving := false
var water := false
var _survey: Page.Volume.Sampler
var _uses := 0


func _init() -> void:
	material.shader = preload("res://shaders/viewer/horizon.gdshader")


func select_pages(grid: Grid, p: Vector3, detailed: Dictionary = {}) -> void:
	var center := Grid.parent(grid.center)
	var eye := Vector2(p.x,p.z)
	var distances := {}
	wanted.clear()
	var gaze := Vector2.ZERO
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera:
		var forward := -camera.global_basis.z
		gaze = Vector2(forward.x,forward.z)
	var extent := Vector2.ONE*(SPAN*.5)
	for z in range(-RADIUS,RADIUS+1):
		for x in range(-RADIUS,RADIUS+1):
			var id := center+Vector2i(x,z)
			if not grid.valid(id*Grid.SIDE): continue
			var delta := (Vector2(id-grid.base)+Vector2.ONE*.5)*SPAN-eye
			var farthest := (delta.abs()+extent).length()
			# During a fast approach, retain an existing silhouette until
			# the detailed job has taken over or its fallback has faded out.
			if farthest<INNER:
				if not pages.has(id) or farthest<=3200.: continue
				if detailed.has(id) and detailed[id].fresh>=1.: continue
			var distance := (delta.abs()-extent).max(Vector2.ZERO).length()
			if distance>REACH: continue
			distances[id] = distance*(1.-.45*gaze.dot(delta.normalized()))
			wanted.append(id)
	wanted.sort_custom(func(a: Vector2i,b: Vector2i): return distances[a]<distances[b])
	for id: Vector2i in pages.keys():
		if distances.has(id): continue
		pages[id].queue_free()
		pages.erase(id)
		fading.erase(id)


func relocate(grid: Grid) -> void:
	for id in pages: pages[id].position = grid.local_offset(id)


# A single job at a time owns the sampler. Periodically release its cached
# districts on long journeys. Never build a full city for the outer tier.
func _bake(chunk: Page.Ring.Chunk, evolved: bool) -> Page:
	if not _survey or _survey.data.world_seed!=chunk.seed_value or _uses>=256:
		_survey = Page.Volume.Sampler.new(Page.Ring.new(chunk.seed_value))
		_uses = 0
	_uses += 1
	var page := Page.new()
	page.build(chunk,_survey,evolved)
	return page


func _install(grid: Grid, page: Page) -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = page.vertices
	arrays[Mesh.ARRAY_INDEX] = page.indices
	arrays[Mesh.ARRAY_COLOR] = page.colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = grid.local_offset(pending)
	pages[pending] = node
	fading[pending] = 0.
	water = water or page.water
	add_child(node)


func tick(grid: Grid, evolved: bool) -> void:
	if worker.is_started():
		if worker.is_alive(): return
		var page: Page = worker.wait_to_finish()
		if wanted.has(pending): _install(grid,page)
		pending = Vector2i.MAX
	if not visible or pages.size()==wanted.size(): return
	for id in wanted:
		if pages.has(id): continue
		pending = id
		if worker.start(_bake.bind(grid.origin.neighbour(id),evolved),Thread.PRIORITY_LOW)!=OK:
			push_error("Cannot start horizon worker")
		break


func _exit_tree() -> void:
	if moving: return
	if worker.is_started(): worker.wait_to_finish()
