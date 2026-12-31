extends Node3D
## Rivers, lakes and waterfalls of the trial land around the observer, one light mesh
## for every page. Their level is sharp at any distance, the ground of all pages is dug
## for it. Also what one hears of them.
const Trial := preload("res://scripts/world/ring/trial_land.gd")
const Grid := preload("res://scripts/world/ring/stream_grid.gd")
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Mix := preload("res://scripts/audio/sound_mix.gd")
const RADIUS := 6 # Pages, as far as horizon.gd.
const SPRAY := 5000. # Metres at which the spray of a fall has faded.
var material := ShaderMaterial.new()
var spray := ShaderMaterial.new()
var pages: Dictionary[Vector2i,MeshInstance3D] = {} # Null where nothing flows.
var level := {"river":0.,"falls":0.}
var _loops := {}
var _wait := 0.
var _goal := Vector3.ZERO
var _pace := 1.
var _ring: Grid.Ring
var _grid: Grid


func _init() -> void:
	material.shader = preload("res://shaders/world/ring_sea.gdshader")
	material.set_shader_parameter("river",true)
	spray.shader = preload("res://shaders/world/fall_spray.gdshader")
	spray.set_shader_parameter("reach",SPRAY)


func _ready() -> void:
	Mix.ensure()
	for title: String in level:
		var player := AudioStreamPlayer.new()
		player.stream = Mix.clip(title,true)
		player.bus = Mix.OUTSIDE
		player.volume_linear = 0.
		add_child(player)
		_loops[title] = player


func dress(params: Dictionary) -> void:
	for param: StringName in params:
		material.set_shader_parameter(param,params[param])
		if param==&"lift_day" or param==&"lift": spray.set_shader_parameter(param,params[param])


func select_pages(grid: Grid) -> void:
	var land := Trial.shared() as Trial
	_grid = grid
	if not _ring: _ring = Grid.Ring.new(grid.origin.seed_value)
	var center := Grid.parent(grid.center)
	var kept := {}
	for z in range(-RADIUS,RADIUS+1):
		for x in range(-RADIUS,RADIUS+1):
			var id := center+Vector2i(x,z)
			if not grid.valid(id*Grid.SIDE): continue
			kept[id] = true
			if pages.has(id): continue
			var chunk := grid.origin.neighbour(id)
			var mesh := land.water_mesh(chunk.start_x,chunk.start_z,ground(_ring,chunk.start_x,chunk.start_z))
			pages[id] = null
			if not mesh: continue
			var node := MeshInstance3D.new()
			node.mesh = mesh
			node.material_override = material
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			node.position = grid.local_offset(id)
			pages[id] = node
			add_child(node)
			_mist(node,land.plunges(chunk.start_x,chunk.start_z))
	for id: Vector2i in pages.keys():
		if kept.has(id): continue
		if pages[id]: pages[id].queue_free()
		pages.erase(id)


# Height of the open ground of a page, on the triangles that are drawn there.
static func ground(ring: Grid.Ring, x: int, z: int) -> Callable:
	const STEP := Terrain.STEP
	var key := Terrain.relief_key(ring)
	var known := {}
	var corner := func(i: int, j: int) -> float:
		var at := Vector2i(i,j)
		if not known.has(at):
			var wx := Grid.Ring.along(x+i*STEP)
			var wz := z+j*STEP
			known[at] = Terrain.dig(ring,wx,wz,ring.ground_at(wx,wz)+Terrain.bumps(ring,wx,wz+Grid.Ring.HALF,key),1.)
		return known[at]
	return func(p: Vector2) -> float:
		var i := floori(p.x/STEP)
		var j := floori(p.y/STEP)
		var u := p.x/STEP-i
		var v := p.y/STEP-j
		if u+v<=1.: return corner.call(i,j)*(1.-u-v)+corner.call(i+1,j)*u+corner.call(i,j+1)*v
		return corner.call(i+1,j+1)*(u+v-1.)+corner.call(i+1,j)*(1.-v)+corner.call(i,j+1)*(1.-u)


# Clouds of spray that rise from the foot of each fall.
func _mist(page: Node3D, feet: Array[Transform3D]) -> void:
	if feet.is_empty(): return
	var puffs: Array[Transform3D] = []
	for t in feet:
		var drop := t.basis.y.y
		var wide := t.basis.x.length()
		var size := clampf(drop*.55,14.,50.)
		var count := clampi(ceili(wide*2./size*3.),5,16)
		for i in count:
			var u := (i+.5)/count*2.-1.
			var own := fposmod(i*.618,1.)
			puffs.append(Transform3D(Basis.from_scale(Vector3.ONE*size*(.8+.5*own)),t.origin+t.basis.x*u*.9+t.basis.z*(own-.3)*size*.8+Vector3.UP*size*.25))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.mesh = quad
	batch.instance_count = puffs.size()
	for i in puffs.size(): batch.set_instance_transform(i,puffs[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = batch
	node.material_override = spray
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.extra_cull_margin = 60.
	page.add_child(node)


func relocate(grid: Grid) -> void:
	_grid = grid
	for id in pages: if pages[id]: pages[id].position = grid.local_offset(id)


# The loudness of the water follows the closest river and waterfall.
func _process(delta: float) -> void:
	delta /= maxf(.01,Engine.time_scale)
	_wait -= delta
	if _wait<=0. and _grid:
		_wait = .25
		var eye := get_viewport().get_camera_3d()
		_goal = (Trial.shared() as Trial).murmur(_grid.world_x(eye.global_position),eye.global_position.y,_grid.world_z(eye.global_position)) if eye else Vector3.ZERO
		if _goal.x>0.: _pace = _goal.y
	var follow := 1.-exp(-delta*2.5)
	level.river = lerpf(level.river,_goal.x*lerpf(.16,.8,smoothstep(1.2,6.5,_pace)),follow)
	level.falls = lerpf(level.falls,_goal.z*.95,follow)
	for title: String in level:
		var player: AudioStreamPlayer = _loops[title]
		if not player.stream: continue
		player.volume_linear = level[title]
		if title=="river": player.pitch_scale = lerpf(.92,1.1,smoothstep(1.2,6.5,_pace))
		if level[title]>.0008 and not player.playing: player.play(randf()*player.stream.get_length())
		elif level[title]<=.0008 and player.playing: player.stop()
