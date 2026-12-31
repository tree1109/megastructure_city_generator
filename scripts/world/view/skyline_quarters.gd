extends Node3D
## Streets and small houses of the old quarters on the pages of the skyline that
## are near enough to tell a house. Works from the nearest block outwards on one
## thread of its own, with the plans of the stream or, beyond those, its own.
## Further out the shader of the page paints them, see QUARTER_FADE there.
const Quarter := preload("res://scripts/world/ring/skyline_quarter.gd")
const Page := Quarter.Page
const Grid := Page.Grid
const Lod := preload("res://scripts/world/view/lod.gd")
const Urban := Grid.Volume.Routes.Urban
const SPAN := Grid.Volume.SPAN
const SIDE := Quarter.SIDE
const SLACK := 200. # A block stays that much longer.
const STEP := 128. # The observer moves so far before anything is looked up again.

class Block:
	var node: MeshInstance3D
	var near := 0 # Bays the stream draws itself, see ring_skyline.gdshader.
	var old := false # Belongs to streets that have been laid out anew.

var blocks := {} # By plan, low bay and storey.
var builds := 0
var changed := false # A block has come that nobody has compared with the stream.
var _cities := {} # Plans the stream does not have.
var _queue := [] # Names in the order they are wanted.
var _at := Vector3.INF
var _known := 0 # Plans at the last look.
var _worker := Thread.new()
var moving := false
var _job: Quarter
var _name := []
var _late := false
var _leaving := [] # Filled when nobody waits for the worker any more.
var _urban := StringName("quarters%d"%get_instance_id())


static func _survey(queue: StringName,chunk: Grid.Ring.Chunk,leaving: Array) -> Page.History:
	Urban.join(queue)
	var made := Page.lay_out(Grid.Volume.new(Grid.Ring.new(chunk.seed_value),chunk.center_x(),chunk.center_z()))
	Urban.leave()
	return Page.History.new(made[0],made[1]) if leaving.is_empty() else null


# `pages` are those of the skyline. Only a finished one can carry houses.
func tick(grid: Grid,p: Vector3,pages: Dictionary,evolved: bool) -> void:
	if _worker.is_started():
		if _worker.is_alive(): return
		_finish(grid,pages)
	if p.distance_squared_to(_at)>STEP*STEP or _known!=hash([grid.plans.keys(),pages.keys(),grid.base]): _look(grid,p,pages)
	while not _queue.is_empty():
		var name: Array = _queue.pop_front()
		if blocks.has(name) and not blocks[name].old: continue
		if not pages.has(name[0]) or pages[name[0]].old: continue
		_name = name
		_late = false
		var history := _history(grid,name[0])
		var task: Callable
		if history:
			_job = Quarter.new()
			task = _job.build.bind(history,name[1],evolved)
		else:
			_queue.push_front(name)
			_job = null
			task = _survey.bind(_urban,grid.origin.neighbour(name[0]),_leaving)
		if _worker.start(task,Thread.PRIORITY_LOW)!=OK: _name = []
		return


func _history(grid: Grid,id: Vector2i) -> Page.History:
	return grid.plans[id].history if grid.plans.has(id) else _cities.get(id)


func _finish(grid: Grid,pages: Dictionary) -> void:
	var made = _worker.wait_to_finish()
	var id: Vector2i = _name[0]
	if _late or not pages.has(id): return
	if not _job:
		_cities[id] = made
		_at = Vector3.INF
		return
	var job := _job
	_job = null
	builds += 1
	if blocks.has(_name): _drop(_name)
	var block := Block.new()
	blocks[_name] = block
	if job.fine.is_empty(): return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = job.vertices
	arrays[Mesh.ARRAY_INDEX] = job.fine
	arrays[Mesh.ARRAY_TEX_UV] = job.owners
	arrays[Mesh.ARRAY_TEX_UV2] = job.surfaces
	arrays[Mesh.ARRAY_COLOR] = job.colors
	var batch := ArrayMesh.new()
	batch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{} if job.coarse.is_empty() else {Quarter.COARSE:job.coarse})
	block.node = MeshInstance3D.new()
	block.node.mesh = batch
	block.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	block.node.position = grid.local_offset(id)
	block.node.material_override = pages[id].material
	block.node.set_instance_shader_parameter("near_bays",0)
	changed = true
	add_child(block.node)


# Everything within reach that has old quarters, nearest first.
func _look(grid: Grid,p: Vector3,pages: Dictionary) -> void:
	_at = p
	_known = hash([grid.plans.keys(),pages.keys(),grid.base])
	var found := []
	var kept := {}
	for id: Vector2i in pages:
		var low := grid.local_offset(id)
		if _gap(p,low,SPAN)>Lod.QUARTERS+SLACK: continue
		var history := _history(grid,id)
		if not history:
			found.append([_gap(p,low,SPAN),[id,Vector3i.ZERO]])
			continue
		kept[id] = true
		var seen := {}
		for field in history.city.grown.fields.values():
			for z: int in [field.key.z,field.key.z+SIDE]:
				for x: int in [field.key.x,field.key.x+SIDE]:
					var spot := Vector3i(floori(x/float(SIDE))*SIDE,field.key.y,floori(z/float(SIDE))*SIDE)
					if mini(spot.x,spot.z)<0 or maxi(spot.x,spot.z)>=Grid.SIDE or seen.has(spot): continue
					seen[spot] = true
					var name := [id,spot]
					var gap := Vector2(_gap(p,low+Vector3(spot.x,0,spot.z)*Grid.BAY,SIDE*Grid.BAY),p.y-spot.y).length()
					if gap<Lod.QUARTERS+(SLACK if blocks.has(name) else 0.): found.append([gap,name])
	for id in _cities.keys(): if not kept.has(id) or grid.plans.has(id): _cities.erase(id)
	found.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0] or (a[0]==b[0] and a[1]<b[1]))
	_queue = found.map(func(one: Array) -> Array: return one[1])
	var wanted := {}
	for name in _queue: wanted[name] = true
	for name in blocks.keys():
		if not wanted.has(name) and not (pages.has(name[0]) and pages[name[0]].old): _drop(name)


static func _gap(p: Vector3,low: Vector3,side: float) -> float:
	var at := Vector2(p.x-low.x,p.z-low.z)
	return at.distance_to(at.clamp(Vector2.ZERO,Vector2.ONE*side))


func _drop(name: Array) -> void:
	if blocks[name].node: blocks[name].node.queue_free()
	blocks.erase(name)


# A page was drawn again, for example with the terrain of the streamed plan.
func dress(id: Vector2i,material: ShaderMaterial) -> void:
	for name in blocks.keys():
		if name[0]!=id: continue
		if blocks[name].old: _drop(name)
		elif blocks[name].node: blocks[name].node.material_override = material


func drop_page(id: Vector2i) -> void:
	for name in blocks.keys(): if name[0]==id: _drop(name)


# Cities were laid out anew. What stands here stays as long as its page does.
func renew() -> void:
	_late = true
	if _job: _job.cancelled = true
	_cities.clear()
	_queue.clear()
	_at = Vector3.INF
	for name in blocks: blocks[name].old = true


func relocate(grid: Grid) -> void:
	_at = Vector3.INF
	for name in blocks: if blocks[name].node: blocks[name].node.position = grid.local_offset(name[0])


# The stream draws storeys near the observer itself. Bays far above or below
# stay with their block, whatever stands on the other storeys there.
func sync(tiles: Dictionary) -> void:
	changed = false
	var near := {}
	for k: Vector2i in tiles:
		var tile = tiles[k]
		if not tile.visible or tile.detail==tile.Detail.FAR: continue
		var q := Grid.local(k)
		for y: int in tile.layers:
			if tile.layers[y].detail==tile.Detail.FAR: continue
			var name := [Grid.parent(k),Vector3i(q.x-q.x%SIDE,y,q.y-q.y%SIDE)]
			near[name] = near.get(name,0)|1<<(q.x%SIDE+q.y%SIDE*SIDE)
	for name in blocks:
		var block: Block = blocks[name]
		var bays: int = near.get(name,0)
		if not block.node or block.near==bays: continue
		block.near = bays
		block.node.set_instance_shader_parameter("near_bays",bays)


func _exit_tree() -> void:
	if moving: return
	if _job: _job.cancelled = true
	_leaving.append(true)
	if _worker.is_started(): _worker.wait_to_finish()
