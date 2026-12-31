extends Node3D
## Lawn, weeds and reeds of one park bay, written by a worker like the open
## grassland and drawn with the same tufts.
const Meadow := preload("res://scripts/world/view/meadow.gd")
const Plan := preload("res://scripts/world/ring/park_plan.gd")
const COUNT := 90000
const PARTS := 8 # Squares per side, culled on their own.
const SPARE := 24. # A range is measured to the middle of a square.
static var _turf: ArrayMesh
const LUSH := Color(.055,.108,.032)
const DRY := Color(.19,.195,.068)
const REED := Color(.10,.145,.048)
var buffers: Array[PackedFloat32Array] = []
var task := -1


func _init(plan: Plan, cell: Vector2i, origin: Vector3) -> void:
	for i in PARTS*PARTS*3: buffers.append(PackedFloat32Array())
	turf() # All three meshes and the material, while one thread is here.
	task = WorkerThreadPool.add_task(_grow.bind(plan,cell,origin),false,"Park grass")


func _ready() -> void:
	set_process(task>=0)


func _grow(plan: Plan, cell: Vector2i, origin: Vector3) -> void:
	var g := plan.ground(cell)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(cell.x,cell.y,plan.salt))
	var low := Vector2(cell)*Plan.BAY
	var bare: Array[Vector3] = []
	for place in plan.places:
		var r: float = {"plaza":31.,"play":12.3,"stage":9.2,"pavilion":5.4,"toilet":6.,"drain":7.}.get(place.kind,0.)
		if r>0. and Rect2(low,Vector2.ONE*Plan.BAY).grow(r).has_point(place.at): bare.append(Vector3(place.at.x,place.at.y,r*r))
	for gate in plan.gates:
		if gate.plain: continue
		if Rect2(low,Vector2.ONE*Plan.BAY).grow(2.).has_point(gate.at):
			for k in range(-2,3): bare.append(Vector3(gate.at.x+gate.dir.x*3.-gate.dir.y*k*5.,gate.at.y+gate.dir.y*3.+gate.dir.x*k*5.,36.))
	var arid: float = plan.site.get("arid",0.)
	var hurt: Array = plan.wounds.get(cell,[])
	for i in roundi(COUNT*(1.-.7*arid)*(1.-.5*plan.site.get("cold",0.))):
		var u := Vector2(rng.randf(),rng.randf())
		var dice := rng.randf()
		var p := low+u*Plan.BAY
		var patch := sin(p.x*.11+2.*sin(p.y*.05))+sin(p.y*.13+2.*sin(p.x*.043))
		if patch<-2.7+2.2*dice: continue
		var wet := g.read(g.wet,p)
		var lake := g.read(g.lake,p)<3.
		var reed := wet<(1.6 if lake else .7) and wet>(-2.4 if lake else -.5) and sin(p.x*.17+sin(p.y*.11)*2.)+sin(p.y*.19)>(.1 if lake else .5)
		if wet<.6 and not reed: continue
		if g.read(g.path,p)<.25 or g.read(g.road,p)<.8 or g.read(g.d,p)<.8 or g.read(g.core,p)<1.: continue
		# Little has grown yet where the ground slid.
		if not hurt.is_empty() and Plan.Wounds.hurt(hurt,p) and (dice>.18 or minf(minf(u.x,u.y),1.-maxf(u.x,u.y))*Plan.BAY<1.6
				or hurt.any(func(w: Dictionary) -> bool: return w.kind!=Plan.Wounds.SINK and Plan.Wounds.away(w,p)<.8)): continue
		var y := g.height(p)
		var deep := plan.wood(p.x,p.y,y)>.12
		if deep and dice>.4 and not reed: continue
		if bare.any(func(b: Vector3) -> bool: return Vector2(b.x,b.y).distance_squared_to(p)<b.z): continue
		var h := rng.randf_range(1.5,2.4)*(1. if lake else .6) if reed else rng.randf_range(.30,.72)*(.8 if deep else 1.)
		var wide := h*(.55 if reed else 1.05)*rng.randf_range(.8,1.2)
		var a := rng.randf()*TAU
		var c := cos(a)*wide
		var s := sin(a)*wide
		var ink := REED*(.8+.5*dice) if reed else LUSH.lerp(DRY,rng.randf_range(.3,1.)*lerpf(.35 if deep else .8,1.3,arid))
		var square := mini(int(u.y*PARTS),PARTS-1)*PARTS+mini(int(u.x*PARTS),PARTS-1) # randf() may give 1.
		if not reed and i%4:
			# Low turf between the tufts.
			square += PARTS*PARTS*2
		elif not reed and Meadow.is_weed(p): square += PARTS*PARTS
		buffers[square].append_array(PackedFloat32Array([c,0,s,origin.x+p.x,0,h,0,origin.y+y-.04,-s,0,c,origin.z+p.y,ink.r,ink.g,ink.b,1.]))


func _process(_delta: float) -> void:
	if not WorkerThreadPool.is_task_completed(task): return
	finish()


func finish() -> void:
	set_process(false)
	if task<0: return
	WorkerThreadPool.wait_for_task_completion(task)
	task = -1
	for i in buffers.size():
		if buffers[i].is_empty(): continue
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.mesh = [Meadow.tuft(),Meadow.weed(),turf()][i/(PARTS*PARTS)]
		batch.instance_count = buffers[i].size()/16
		batch.buffer = buffers[i]
		var node := MultiMeshInstance3D.new()
		node.multimesh = batch
		node.material_override = Meadow._material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		Meadow.thin(node,SPARE)
		add_child(node)
	buffers.clear()


func _enter_tree() -> void:
	add_to_group(Meadow.Quality.TUFTS)
	trim()


## After the player asked for more or less grass.
func trim() -> void:
	for node: MultiMeshInstance3D in get_children(): Meadow.thin(node,SPARE)


func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE and task>=0: WorkerThreadPool.wait_for_task_completion(task)


## Five bunches of simple blades, a metre and a half across.
static func turf() -> ArrayMesh:
	if _turf: return _turf
	Meadow.weed()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for j in 5:
		var middle := Vector3.FORWARD.rotated(Vector3.UP,j*2.39996)*(.25+.30*j)*.95
		for k in 5:
			var out := Vector3.FORWARD.rotated(Vector3.UP,k*1.2566+j*.9)
			var high := .62+.34*fposmod(j*.618+k*.37,1.)
			var side := out.cross(Vector3.UP)*.055
			var root := middle+out*.05-Vector3.UP*.05
			Meadow._tri(st,[root-side,root+side,root+out*(.16+.14*fposmod(k*.71+j*.3,1.))+Vector3.UP*high],out)
	_turf = st.commit()
	return _turf
