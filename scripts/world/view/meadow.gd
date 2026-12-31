extends Node3D
## Grass tufts of one open bay. A worker writes the instance buffer, so
## walking across grassland never waits for thousands of blades.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Routes := Terrain.Volume.Routes
const Flora := preload("res://scripts/world/ring/flora.gd")
const Quality := preload("res://scripts/world/view/scene_quality.gd")
const COUNT := 22000
const PARTS := 4 # Squares per side, culled on their own.
const WEEDS := .13 # Share of broad-leaved plants among the tufts.
const RANGE := 110. # Tufts shrink into the ground before this distance.
const SPARE := 46. # A range is measured to the middle of a square.
static var _tuft: ArrayMesh
static var _weed: ArrayMesh
static var _material: ShaderMaterial
var task := -1
var buffers: Array[PackedFloat32Array] = [] # Grass of every square, then weeds.
var _share: float
var _heat := Vector4.ZERO # Of an old front, at the corners of the bay.


func _init(terrain: Terrain, region: Rect2, macro: PackedFloat32Array) -> void:
	var w := Flora.weights(macro[1],macro[2])
	for area: int in Flora.MEADOW: _share += w[area]*Flora.MEADOW[area]
	if terrain.field: _heat = terrain.warmth(Vector2i(region.position)/Terrain.Volume.BAY)
	if maxf(_share,_heat[_heat.max_axis_index()])<.05: return
	for i in PARTS*PARTS*2: buffers.append(PackedFloat32Array())
	var ground := Flora.ground(macro[1],macro[2])
	var tall := .55+.35*w[Flora.GRASSLAND]+.5*w[Flora.SAVANNA]+.12*w[Flora.COLD_STEPPE]
	task = WorkerThreadPool.add_task(_grow.bind(terrain,region,ground,tall),false,"Grass")


# Entering the tree switches processing on again, so sort it out there.
func _ready() -> void:
	set_process(task>=0)


func _grow(terrain: Terrain, region: Rect2, ground: Array[Color], tall: float) -> void:
	var routes := terrain.routes
	var graph := terrain.graph
	var roads := Routes.within(graph.courses(),region,20.)
	var lanes := Routes.within(routes.lanes,region,40.)
	var service := Routes.within(routes.works.lines,region,16.)
	var paths := Routes.within(routes.paths,region,8.)
	var scars := terrain.broken(Vector2i(region.position)/Terrain.Volume.BAY) if terrain.field else null
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2i(region.position))^routes.region.world.world_seed
	var lush := [Color(.03,.072,.012),Color(.08,.142,.026)] # Where the rain gathers.
	var dense := maxf(_share,1.4 if scars and not scars.tones.is_empty() else 0.)
	for i in roundi(COUNT*dense):
		var u := Vector2(rng.randf(),rng.randf())
		var p := region.position+u*region.size
		# Bunches leave bare ground between them.
		var patch := sin(p.x*.11+2.*sin(p.y*.05))+sin(p.y*.13+2.*sin(p.x*.043))
		if (not scars or scars.tones.is_empty()) and patch<rng.randf_range(-2.6,-.2): continue
		if Routes.distance_sq(p,roads)<17.*17. or Routes.distance_sq(p,lanes)<36.*36. or graph.inside(p,3.) or Routes.distance_sq(p,service)<13.*13. or Routes.distance_sq(p,paths)<4.6*4.6: continue
		var y := terrain.height(p.x,p.y)
		if y<2. or terrain.drowned(p.x,p.y): continue
		var h := tall*rng.randf_range(.6,1.35)
		var damp := 0.
		if scars and not scars.tones.is_empty():
			# Silt at the bottom of a crater keeps the rain. Rims stay thin.
			var tone := terrain.tone(p.x,p.y)
			damp = clampf(maxf(tone.b,1.3-2.1*tone.a),0.,1.)
			var cover := lerpf(_share/dense*smoothstep(-2.6,-.2,patch),clampf(.42+.13*patch+.62*damp-.22*tone.r,.05,1.),minf(1.,tone.g*3.))
			if rng.randf()>cover: continue
			h = lerpf(h,rng.randf_range(.45,.85)*lerpf(.8,1.5,damp),minf(1.,tone.g*3.))
		var wide := h*rng.randf_range(.8,1.15)
		var a := rng.randf()*TAU
		var c := cos(a)*wide
		var s := sin(a)*wide
		var shine := rng.randf_range(.35,1.)
		var ink := ground[0].lerp(ground[1],shine)
		if scars and not scars.tones.is_empty(): ink = ink.lerp(lush[0].lerp(lush[1],shine),minf(1.,terrain.tone(p.x,p.y).g*3.)*(.72+.25*damp))
		var square := mini(int(u.y*PARTS),PARTS-1)*PARTS+mini(int(u.x*PARTS),PARTS-1) # randf() may give 1.
		if is_weed(p): square += PARTS*PARTS
		buffers[square].append_array(PackedFloat32Array([c,0,s,p.x,0,h,0,y,-s,0,c,p.y,ink.r,ink.g,ink.b,1.]))


# Read from the place, so the tufts keep theirs.
static func is_weed(p: Vector2) -> bool:
	return fposmod(sin(p.x*12.9898+p.y*78.233)*4375.85453,1.)<WEEDS


func _process(_delta: float) -> void:
	if not WorkerThreadPool.is_task_completed(task): return
	_finish()
	for i in buffers.size():
		var buffer := buffers[i]
		if buffer.is_empty(): continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = tuft() if i<PARTS*PARTS else weed()
		batch.instance_count = buffer.size()/16
		batch.buffer = buffer
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.material_override = _material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		thin(node,SPARE)
		add_child(node)
	buffers.clear()


func _finish() -> void:
	set_process(false)
	if task<0: return
	WorkerThreadPool.wait_for_task_completion(task)
	task = -1


func _enter_tree() -> void:
	add_to_group(Quality.TUFTS)
	trim()


## After the player asked for more or less grass.
func trim() -> void:
	for node: MultiMeshInstance3D in get_children(): thin(node,SPARE)


# Tufts are sown in no order, so any first part of them is spread evenly.
static func thin(node: MultiMeshInstance3D, spare: float) -> void:
	var batch := node.multimesh
	batch.visible_instance_count = -1 if Quality.grass.x>=1. else roundi(batch.instance_count*Quality.grass.x)
	var reach := RANGE*Quality.grass.y
	node.visibility_range_end = reach+spare
	_material.set_shader_parameter("reach",reach)


func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE and task>=0: WorkerThreadPool.wait_for_task_completion(task)


# Twelve arching blades. The outer ones hang, some have dried.
static func tuft() -> ArrayMesh:
	if _tuft: return _tuft
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 12:
		var t := j/11.
		var out := Vector3.FORWARD.rotated(Vector3.UP,j*2.39996)
		var high := (1.-.42*t)*(.82+.18*fposmod(j*.618,1.))
		_blade(st,out*(.03+.42*t),out,high,.10+.46*t,.054-.010*t)
	# A seed head on a thin stalk.
	var way := Vector3.FORWARD.rotated(Vector3.UP,1.)
	var side := way.cross(Vector3.UP)
	var top := way*.17+Vector3.UP*1.16
	_tri(st,[way*.03-side*.01,way*.03+side*.01,top],way)
	for k: float in [-1.,1.]:
		_tri(st,[top-Vector3.UP*.17,top-Vector3.UP*.06+side*.035*k,top+way*.03+Vector3.UP*.05],way)
	_tuft = st.commit()
	_material = ShaderMaterial.new()
	_material.shader = preload("res://shaders/world/tuft.gdshader")
	_material.set_shader_parameter("reach",RANGE*Quality.grass.y)
	return _tuft


## Broad leaves and flower heads that stand between the grass.
static func weed() -> ArrayMesh:
	if _weed: return _weed
	tuft()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 4:
		var out := Vector3.FORWARD.rotated(Vector3.UP,j*1.7+.4)
		var top := out*(.10+.05*j)+Vector3.UP*(1.02-.13*j)
		var root := out*.03
		var side := out.cross(Vector3.UP)
		_tri(st,[root-side*.014,root+side*.014,top],out)
		for k in 5:
			var at := root.lerp(top,.16+.15*k)
			var way := side.rotated(Vector3.UP,k*2.4)
			var long := .30-.04*k
			var across := way.cross(Vector3.UP)*long*.24
			var belly := at+way*long*.5+Vector3.UP*long*.30
			var tip := at+way*long+Vector3.UP*long*.06
			_tri(st,[at,belly-across,tip],way)
			_tri(st,[at,tip,belly+across],way)
		for k in 3:
			var spoke := side.rotated(Vector3.UP,k*TAU/6.)*.055
			_tri(st,[top-spoke,top+spoke,top+Vector3.UP*.07],out)
	_weed = st.commit()
	return _weed


static func _blade(st: SurfaceTool, root: Vector3, out: Vector3, high: float, lean: float, wide: float) -> void:
	var across := out.cross(Vector3.UP)*wide
	var low := root+out*lean*.16+Vector3.UP*high*.48
	var knee := root+out*lean*.52+Vector3.UP*high*.86
	var tip := root+out*lean+Vector3.UP*high*(.98-lean*.55)
	_tri(st,[root-across,root+across,low+across*.8],out)
	_tri(st,[low-across*.8,low+across*.8,knee],out)
	_tri(st,[knee-across*.5,knee+across*.5,tip],out)


static func _tri(st: SurfaceTool, p: Array, out: Vector3) -> void:
	for at: Vector3 in p:
		st.set_uv(Vector2(0,maxf(0.,at.y)))
		st.set_normal((Vector3.UP+out*.3).normalized())
		st.add_vertex(at)
