extends Node3D
## Distant structure and ground use one mesh per plan without physics.
const Trial := preload("res://scripts/world/ring/trial_land.gd")
const Rivers := preload("res://scripts/world/view/river_view.gd")
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const Grid := Page.Grid
const Roof := preload("res://scripts/world/view/roof_shade.gd")
const Horizon := preload("res://scripts/world/view/horizon.gd")
const Urban := Grid.Volume.Routes.Urban
const SPAN := Grid.Volume.SPAN
const REACH := preload("res://scripts/world/view/lod.gd").SKYLINE
const FOREST_ERROR := 3.
const RISE := .8 # Seconds.
const Trees := preload("res://scripts/world/view/flora_mesh.gd")
var pages := {}
var quarters := preload("res://scripts/world/view/skyline_quarters.gd").new()
var sea_surface: MeshInstance3D
var wanted: Array[Vector2i] = []
var first: Array[Vector2i] = [] # Pages below the way of a train, nearest first.
# Every lane builds one page at a time. Lanes share nothing but the plans.
class Lane:
	var worker := Thread.new()
	var queue: StringName
	var pending: Vector2i
	var job: Page
	var job_kept := false # Installed even outside the wanted window.
	var late := false # Its plan was replaced in the meantime.

var lanes: Array[Lane] = []
var moving := false: # See ring_stream.gd.
	set(value):
		moving = value
		horizon.moving = value
		quarters.moving = value
var anchor := Vector2i.MAX
var daylight := 1.
var dirty := true
var builds := 0
var roof := Roof.new()
var horizon := Horizon.new()
var clouds := {}
## Fog density against its value at ground level, for shaders with their own air.
var thin := 1.
var _melt := {}
var rivers: Rivers # Only in the trial land.
static var _dissolving: Shader
# Shared by all automated works.
var steam := ShaderMaterial.new()
var paint := ShaderMaterial.new()
var lamps := ShaderMaterial.new()
const Boulevard := preload("res://scripts/world/view/boulevard_lights.gd")
var stations := Boulevard.Receiving.new() # Of the stream, which replaces it.


## A substation was switched.
func power() -> void:
	for page in pages.values(): for view: Boulevard in page.streets: view.follow(stations)


# Blend pages and the sea into the map of the distant ground. Kept apart from
# the cloud parameters, which the sea doesn't take.
func melt(params: Dictionary) -> void:
	var next := {}
	for param: StringName in params:
		if not _melt.has(param) or _melt[param]!=params[param]: next[param] = params[param]
	if next.is_empty(): return
	_melt.merge(next,true)
	if next.has(&"lift_rim"):
		horizon.visible = next[&"lift_rim"]<1.
		horizon.material.set_shader_parameter("lift_rim",next[&"lift_rim"])
		for id in pages: _variant(id)
	for page in pages.values(): _dress(page.material,next)
	if next.has(&"lift"):
		for shared in [steam,paint,lamps,horizon.material,Boulevard.material()]: shared.set_shader_parameter("lift",next[&"lift"])
	if sea_surface: _dress(sea_surface.material_override,next)
	if rivers: rivers.dress(next)


# Only the outer pages and the transition to the aerial chart need to
# discard pixels. Keep the plain shader and early depth for nearby streets.
func _variant(id: Vector2i) -> void:
	var material: ShaderMaterial = pages[id].material
	var shader := _surface(horizon.pages.has(id) or _melt.get(&"lift_rim",0.)>0.)
	if material.shader!=shader: material.shader = shader


static func _surface(rim: bool) -> Shader:
	var plain := preload("res://shaders/viewer/ring_skyline.gdshader")
	if not rim: return plain
	if not _dissolving:
		_dissolving = Shader.new()
		_dissolving.code = plain.code.replace("shader_type spatial;","shader_type spatial;\n#define DISSOLVE")
	return _dissolving


static func _dress(material: ShaderMaterial, params: Dictionary) -> void:
	for param: StringName in params: material.set_shader_parameter(param,params[param])


# Both sides of the hand-off must see exactly the same threshold each frame.
func _pair(id: Vector2i) -> void:
	var detail: Dictionary = pages.get(id,{})
	var outer := horizon.pages.get(id) as MeshInstance3D
	var near_share := 0. if detail.is_empty() else smoothstep(0.,1.,detail.fresh)
	var far_share := smoothstep(0.,1.,horizon.fading.get(id,1.)) if outer else 0.
	if outer:
		outer.set_instance_shader_parameter("ready",far_share)
		outer.set_instance_shader_parameter("detail",near_share)
	if not detail.is_empty():
		detail.material.set_shader_parameter("fresh",near_share)
		detail.material.set_shader_parameter("horizon_ready",far_share)


func _process(delta: float) -> void:
	for id: Vector2i in horizon.fading.keys():
		horizon.fading[id] += delta/RISE
		if horizon.fading[id]>=1.: horizon.fading.erase(id)
		_pair(id)
	for id in pages:
		var page: Dictionary = pages[id]
		if page.fresh>=1.: continue
		page.fresh = minf(1.,page.fresh+delta/RISE)
		_pair(id)


func light(sun: float) -> void:
	if is_equal_approx(daylight,sun): return
	daylight = sun
	for shared in [steam,lamps,horizon.material,Boulevard.material()]: shared.set_shader_parameter("daylight",sun)
	if sea_surface: sea_surface.material_override.set_shader_parameter("lift_day",sun)
	if rivers: rivers.dress({&"lift_day":sun})
	for leaves in Trees.materials(): leaves.set_shader_parameter("daylight",sun)
	for page in pages.values():
		page.material.set_shader_parameter("daylight",sun)


# Drifting cloud shade continues from the streamed bays onto the skyline.
func share(param: StringName, value: Variant) -> void:
	clouds[param] = value
	for leaves in Trees.materials(): leaves.set_shader_parameter(param,value)
	for page in pages.values(): page.material.set_shader_parameter(param,value)


# A coarse page and a detailed neighbour sample the shared border at different
# steps. Hang a strip below both edges so no sky shows through the gap.
static func _skirt(page: Page) -> void:
	for i in range(0,page.ground_end,3):
		if page.surfaces[page.indices[i]].x> -1.5: continue
		for j in 3:
			var a := page.indices[i+j]
			var b := page.indices[i+(j+1)%3]
			var p := page.vertices[a]
			var q := page.vertices[b]
			if not ((p.x==q.x and (p.x==0. or p.x==SPAN)) or (p.z==q.z and (p.z==0. or p.z==SPAN))): continue
			var start := page.vertices.size()
			for n: int in [a,b]:
				for drop: float in [0.,60.]:
					page.vertices.append(page.vertices[n]-Vector3.UP*drop)
					page.owners.append(page.owners[n])
					page.colors.append(page.colors[n])
					page.surfaces.append(Vector2(-3.,page.surfaces[n].y))
			page.indices.append_array(PackedInt32Array([start,start+1,start+2,start+1,start+3,start+2]))


static func _bake(queue: StringName, page: Page, chunk: Grid.Ring.Chunk, source: Dictionary, evolved: bool) -> Image:
	# Pages discard their plan, so the next one may take the region over.
	Urban.join(queue)
	page.build(chunk,source,evolved)
	Urban.leave()
	_skirt(page)
	return Roof.rasterize(page.vertices,page.indices,page.surfaces,page.forest,page.ground_end,page.shafts,page.light_bounds)


func _install(grid: Grid, lane: Lane) -> void:
	var shade: Image = lane.worker.wait_to_finish()
	var job := lane.job
	var pending := lane.pending
	lane.job = null
	if lane.late or (not wanted.has(pending) and not lane.job_kept): return
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = job.vertices
	arrays[Mesh.ARRAY_INDEX] = job.indices
	arrays[Mesh.ARRAY_TEX_UV] = job.owners
	arrays[Mesh.ARRAY_TEX_UV2] = job.surfaces
	arrays[Mesh.ARRAY_COLOR] = job.colors
	var batch := ArrayMesh.new()
	batch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var forest := job.forest
	if not forest.fine.is_empty():
		var trees := []
		trees.resize(Mesh.ARRAY_MAX)
		trees[Mesh.ARRAY_VERTEX] = forest.vertices
		trees[Mesh.ARRAY_INDEX] = forest.fine
		trees[Mesh.ARRAY_TEX_UV] = forest.owners
		trees[Mesh.ARRAY_TEX_UV2] = forest.surfaces
		trees[Mesh.ARRAY_COLOR] = forest.colors
		# The engine swaps to the coarse crowns once this many metres are a pixel.
		var lods := {} if forest.coarse.is_empty() else {FOREST_ERROR:forest.coarse}
		batch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,trees,[],lods)
	var material := ShaderMaterial.new()
	material.shader = _surface(horizon.pages.has(pending) or _melt.get(&"lift_rim",0.)>0.)
	preload("res://scripts/world/view/road_surface.gd").overview(material,job.routes,Rect2(0,0,SPAN,SPAN),job.feet)
	var land := job.routes.region.world.land as Trial
	if land:
		var chunk := grid.origin.neighbour(pending)
		land.bind(material,chunk.start_x,chunk.start_z)
	material.set_shader_parameter("daylight",daylight)
	var mask := Image.create_empty(Grid.SIDE,Grid.SIDE,false,Image.FORMAT_R8)
	var texture := ImageTexture.create_from_image(mask)
	material.set_shader_parameter("occupied",texture)
	var node := MeshInstance3D.new()
	node.mesh = batch
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = grid.local_offset(pending)
	node.material_override = material
	if not sea_surface and batch.get_aabb().position.y<0.: _add_sea()
	for param in clouds: material.set_shader_parameter(param,clouds[param])
	_dress(material,_melt)
	# A finer version of the same page replaces it without a fade.
	var fresh := 1. if pages.has(pending) or (_melt.is_empty() and not horizon.pages.has(pending)) else 0.
	material.set_shader_parameter("fresh",fresh)
	if not job.plumes.is_empty(): node.add_child(_steam(job.plumes))
	if not job.marks.is_empty(): node.add_child(_painted(job.marks,job.strokes))
	if not job.glows.is_empty(): node.add_child(_glowing(job.glows))
	var streets: Array[Boulevard] = []
	for part in job.boulevards.values():
		var view := Boulevard.new(part.site)
		view.lay(part.streets,Boulevard.Kind.STREET)
		view.lay(part.columns,Boulevard.Kind.COLUMN)
		view.follow(stations)
		node.add_child(view)
		streets.append(view)
	if pages.has(pending): _remove(pending)
	quarters.dress(pending,material)
	roof.bind(material)
	roof.install(pending,shade)
	pages[pending] = {"node":node,"material":material,"exact":job.exact,"old":false,"mask":mask,"texture":texture,"used":false,"fresh":fresh,"light_bounds":job.light_bounds,"streets":streets}
	_pair(pending)
	add_child(node)
	builds += 1
	dirty = true


# One plane beyond the camera in every rebase frame, including when the
# only water visible is in a distant coastal silhouette.
func _add_sea() -> void:
	sea_surface = MeshInstance3D.new()
	var surface := PlaneMesh.new()
	surface.size = Vector2.ONE*SPAN*20
	var sea := ShaderMaterial.new()
	sea.shader = preload("res://shaders/world/ring_sea.gdshader")
	sea.set_shader_parameter("lift_day",daylight)
	sea_surface.mesh = surface
	sea_surface.material_override = sea
	sea_surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_dress(sea,_melt)
	add_child(sea_surface,false,Node.INTERNAL_MODE_BACK)


const PUFFS := 16

func _steam(vents: PackedVector4Array) -> MultiMeshInstance3D:
	var places: Array[Transform3D] = []
	var data := PackedColorArray()
	for vent in vents:
		for i in PUFFS:
			places.append(Transform3D(Basis.IDENTITY,Vector3(vent.x,vent.y,vent.z)))
			data.append(Color(float(i)/PUFFS,fposmod(places.size()*.618034,1.),vent.w,0.))
	steam.shader = preload("res://shaders/world/works_steam.gdshader")
	return _quads(places,data,steam,700.)


func _painted(marks: Array[Transform3D],strokes: PackedColorArray) -> MultiMeshInstance3D:
	paint.shader = preload("res://shaders/world/works_number.gdshader")
	paint.render_priority = -105 # Behind the clouds, like its wall.
	return _quads(marks,strokes,paint,60.)


func _glowing(glows: PackedVector4Array) -> MultiMeshInstance3D:
	var places: Array[Transform3D] = []
	var data := PackedColorArray()
	for glow in glows:
		places.append(Transform3D(Basis.IDENTITY,Vector3(glow.x,glow.y,glow.z)))
		data.append(Color(glow.w,fposmod(places.size()*.618034,1.),0.,0.))
	lamps.shader = preload("res://shaders/world/works_lamp.gdshader")
	return _quads(places,data,lamps,60.)


func _quads(places: Array[Transform3D],data: PackedColorArray,look: ShaderMaterial,room: float) -> MultiMeshInstance3D:
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = places.size()
	var bounds := AABB(places[0].origin,Vector3.ZERO)
	for i in places.size():
		bounds = bounds.expand(places[i].origin)
		batch.set_instance_transform(i,places[i])
		batch.set_instance_custom_data(i,data[i])
	batch.custom_aabb = bounds.grow(room)
	var view := MultiMeshInstance3D.new()
	view.multimesh = batch
	view.material_override = look
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return view


func _remove(id: Vector2i) -> void:
	var node: Node = pages[id].node
	roof.release(pages[id].material)
	roof.remove(id)
	remove_child(node)
	node.queue_free()
	pages.erase(id)
	if horizon.pages.has(id): _pair(id)


func _select(grid: Grid, p: Vector3) -> void:
	anchor = grid.center
	var at := Vector2(p.x,p.z)
	var id := Grid.parent(anchor)
	wanted.clear()
	for z in range(-3,4):
		for x in range(-3,4):
			var key := id+Vector2i(x,z)
			if not grid.valid(key*Grid.SIDE): continue
			var r := Rect2(Vector2(key-grid.base)*SPAN,Vector2.ONE*SPAN)
			if at.distance_to(at.clamp(r.position,r.end))<REACH: wanted.append(key)
	var eye := at/SPAN-Vector2.ONE*.5
	wanted.sort_custom(func(a: Vector2i,b: Vector2i): return Vector2(a-grid.base).distance_squared_to(eye)<Vector2(b-grid.base).distance_squared_to(eye))
	for old: Vector2i in pages.keys():
		if wanted.has(old): continue
		_remove(old)
		quarters.drop_page(old)
	horizon.select_pages(grid,p,pages)
	if not rivers and grid.origin.seed_value & Grid.Volume.Ring.TRIAL:
		rivers = Rivers.new()
		rivers.dress(_melt)
		rivers.dress({&"lift_day":daylight})
		add_child(rivers,false,Node.INTERNAL_MODE_BACK)
	if rivers: rivers.select_pages(grid)
	for key in pages:
		_variant(key)
		_pair(key)


func _init() -> void:
	add_child(horizon,false,Node.INTERNAL_MODE_BACK)
	add_child(quarters,false,Node.INTERNAL_MODE_BACK)
	# Leave most of the processor to the frame and to the nearby bays.
	for i in clampi(OS.get_processor_count()/4,1,3):
		var lane := Lane.new()
		lane.queue = StringName("skyline%d/%d"%[get_instance_id(),i])
		lanes.append(lane)


func busy() -> bool:
	for lane in lanes: if lane.worker.is_started(): return true
	return horizon.worker.is_started()


func _ready() -> void:
	for leaves in Trees.materials(): roof.bind(leaves)
	for leaves in Trees.materials(): leaves.set_shader_parameter("daylight",daylight)


func _look(eye: Vector3) -> void:
	for leaves in Trees.materials(): leaves.set_shader_parameter("eye",eye)
	for page in pages.values(): page.material.set_shader_parameter("eye",eye)


func tick(grid: Grid, p: Vector3, evolved: bool) -> void:
	_look(Vector3(p.x,p.z,1.))
	if grid.center!=anchor: _select(grid,p)
	quarters.tick(grid,p,pages,evolved)
	dirty = dirty or quarters.changed
	var outer := horizon.pending
	horizon.tick(grid,evolved)
	if outer!=Vector2i.MAX and horizon.pages.has(outer):
		if pages.has(outer): _variant(outer)
		if horizon.water and not sea_surface: _add_sea()
	# At most one detailed page per frame.
	for lane in lanes:
		if not lane.worker.is_started() or lane.worker.is_alive(): continue
		_install(grid,lane)
		break
	for lane in lanes:
		if lane.worker.is_started(): continue
		var id := _next(grid)
		if id==Vector2i.MAX: return
		_start(lane,grid,id,evolved)


func _next(grid: Grid) -> Vector2i:
	var taken: Array[Vector2i] = []
	for lane in lanes: if lane.worker.is_started(): taken.append(lane.pending)
	# A hole on the way of a train is worse than coarse ground.
	for id in first: if wanted.has(id) and not pages.has(id) and not taken.has(id): return id
	# Promote the same urban layout to fine terrain when a plan streams in.
	for id: Vector2i in grid.plans:
		if wanted.has(id) and (not pages.has(id) or not pages[id].exact or pages[id].old) and not taken.has(id): return id
	# A plan on its way would replace a page built without it at once.
	var later := Vector2i.MAX
	for id in wanted:
		if (pages.has(id) and not pages[id].old) or taken.has(id): continue
		if not grid.expects(id): return id
		if later==Vector2i.MAX: later = id
	return later


func prime(grid: Grid,id: Vector2i,evolved: bool) -> void:
	if pages.has(id) or not grid.valid(id*Grid.SIDE): return
	var lane := lanes[0]
	_start(lane,grid,id,evolved)
	if not lane.worker.is_started(): return
	lane.job_kept = true
	while lane.worker.is_alive(): await get_tree().process_frame
	_install(grid,lane)
	lane.job_kept = false


func _start(lane: Lane, grid: Grid, id: Vector2i, evolved: bool) -> void:
	lane.pending = id
	lane.late = false
	lane.job = Page.new()
	var task := _bake.bind(lane.queue,lane.job,grid.origin.neighbour(id),grid.plans.get(id,{}),evolved)
	if lane.worker.start(task,Thread.PRIORITY_LOW)!=OK:
		push_error("Cannot start skyline worker")
		lane.job = null


# Cities were laid out anew. The pages stay until better ones are drawn.
func renew() -> void:
	for lane in lanes: lane.late = true
	for id in pages: pages[id].old = true
	quarters.renew()
	anchor = Vector2i.MAX


## Draws some pages anew, of ground that belongs to something else now.
func revise(ids: Dictionary) -> void:
	for lane in lanes: lane.late = true
	for id: Vector2i in ids: if pages.has(id): pages[id].old = true
	anchor = Vector2i.MAX


func relocate(grid: Grid) -> void:
	roof.relocate(grid.base)
	horizon.relocate(grid)
	if rivers: rivers.relocate(grid)
	quarters.relocate(grid)
	for id in pages: pages[id].node.position = grid.local_offset(id)


func sync_mask(tiles: Dictionary, home: Vector2i, center: Vector2i) -> void:
	# Update only plans touching close geometry. Terrain and structure
	# change ownership in the same frame without overlapping depth.
	dirty = false
	var refresh := {}
	for id in pages:
		var page: Dictionary = pages[id]
		if page.used:
			page.mask.fill(Color.BLACK)
			page.used = false
			refresh[id] = true
	for k: Vector2i in tiles:
		var tile = tiles[k]
		var delta := (k-center).abs()
		if k==home and maxi(delta.x,delta.y)>Grid.RADIUS: continue
		var id := Grid.parent(k)
		if not pages.has(id): continue
		var page: Dictionary = pages[id]
		if tile.detail==tile.Detail.FAR and page.exact:
			tile.hide()
			continue
		var q := Grid.local(k)
		page.mask.set_pixel(q.x,q.y,Color.WHITE)
		page.used = true
		refresh[id] = true
	for id in refresh:
		pages[id].texture.update(pages[id].mask)
	quarters.sync(tiles)


func _exit_tree() -> void:
	if moving: return
	for lane in lanes: if lane.worker.is_started(): lane.worker.wait_to_finish()
	_look(Vector3.ZERO)
	for leaves in Trees.materials(): roof.release(leaves)
