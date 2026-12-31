extends MultiMeshInstance3D
## One street batch per visible bay, plus a separate selected tower.
const Routes := preload("res://scripts/world/ring/deck_routes.gd")
const StreetPlan := preload("res://scripts/world/ring/street_infill.gd")
const Space := Routes.Space
const Blocks := preload("res://scripts/viewer/structure/building_view.gd")
const Volume := Space.Volume
const Terrace := preload("res://scripts/world/ring/terrace.gd")
var profiles: Dictionary[Vector3i,Terrace] = {}
const B := Volume.BAY
const MINT := Color("#56efce")
const GOLD := Color("#ffc56f")
const LIFT := Color("#c8a5ff")
const RED := Color("#ff786d")
var transforms: Array[Transform3D] = []
var colors := PackedColorArray()
var active: Routes
var after := false


func _ready() -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/viewer/local_space.gdshader")
	material_override = mat
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = BoxMesh.new()
	multimesh = batch


func _box(p: Vector3, size: Vector3, color: Color) -> void:
	transforms.append(Transform3D(Basis.from_scale(size),p))
	colors.append(color)


func _span(a: Vector3, b: Vector3, width: float, depth: float, color: Color) -> void:
	var forward := b-a
	if forward.length_squared()<.0001: return
	var side := Vector3.UP.cross(forward).normalized()
	var basis := Basis(side*width,Vector3.UP*depth,forward)
	transforms.append(Transform3D(basis,(a+b)*.5-Vector3.UP*depth*.5))
	colors.append(color)


func _building(i: int) -> void:
	var plot := active.deck.plots[i]
	var site := plot.site
	var tint: Color = Blocks.COLORS[site.kind].lerp(Color("#506980"),.35)
	for f in plot.floors:
		var c := f.outline.get_center()
		_box(Vector3(c.x,f.y+.34,c.y),Vector3(f.outline.size.x+.55,.48,f.outline.size.y+.55),tint.darkened(.57))
	_span(site.entry+Vector3.UP*.6,site.tap+Vector3.UP*.6,4.,.3,GOLD)
	_box(site.entry+Vector3.UP*2.,Vector3(5,4,5),GOLD)


func _bridge(b: Routes.Bridge) -> void:
	var a := b.a.door
	var end := b.b.door
	var side := Vector3.UP.cross(end-a).normalized()
	_span(a,end,Routes.WIDTH,.46,GOLD)
	for k: float in [-1.,1.]:
		var offset := side*k*(Routes.WIDTH*.5+.12)+Vector3.UP*1.1
		_span(a+offset,end+offset,.23,1.1,GOLD.darkened(.3))
	for p: Vector3 in [a,end]:
		_box(p+Vector3.UP*.45,Vector3(3.8,.45,3.8),GOLD)


func show_tower(t: Routes.Tower, present: bool) -> void:
	after = present
	_tower(t)
	_upload(multimesh)
	show()


func _tower(t: Routes.Tower) -> void:
	var start := t.center
	var height := float(t.hi.y-t.lo.y)
	var damaged := after and t.damaged
	var color := RED if damaged else LIFT
	for q in [Vector3(3.,0,7.2),Vector3(-3.,0,7.2),Vector3(3.,0,-7.2),Vector3(-3.,0,-7.2)]:
		_box(start+q+Vector3.UP*height*.5,Vector3(.55,height,.55),color.darkened(.38))
	if damaged: return
	for i in [0,-1]:
		var j := 1 if i==0 else -2
		_span(t.path[i]+Vector3.UP*.22,t.path[j]+Vector3.UP*.22,Routes.WIDTH,.3,color)
		_box(t.path[i]-Vector3.UP*.5,Vector3(12,1,12),MINT)
	for pad in t.pads: _box(pad.get_center(),pad.size,color)
	for flight in t.flights:
		var step := (flight.finish-flight.start)/flight.steps
		for i in flight.steps:
			var p := flight.start+step*(i+.5)
			_box(p+Vector3.UP*(step.y*.5-.12),Vector3(Routes.WIDTH,.24,absf(step.z)),color.lightened(.16*(i%2)))


func _form(history: Space.History, key: Vector3i) -> Terrace:
	if not profiles.has(key):
		profiles[key] = Terrace.new(history.city,key,history if after else null,false)
	return profiles[key]


# Call again with `lanes` once the old quarters around are worked out.
func populate(net: Routes, present: bool, shown: Array, lanes := false) -> void:
	active = net
	after = present
	_streets(net,shown,lanes)
	_upload(multimesh)


# Each bay draws its own part of a street.
func _lanes(infill: StreetPlan) -> void:
	var bay := Rect2(infill._center.x,infill._center.z,0,0).grow(B*.5)
	for road in infill.grown.roads:
		if road.given: continue
		var Weave := Space.City.Grown.Weave
		var line: PackedVector2Array = Weave.Walk.trim(road.line,1.) if road.climb.is_empty() else road.risen()
		for part in Geometry2D.intersect_polyline_with_polygon(line,PackedVector2Array([bay.position,Vector2(bay.end.x,bay.position.y),bay.end,Vector2(bay.position.x,bay.end.y)])):
			for i in range(1,part.size()):
				var ends: Array[Vector3] = []
				for p: Vector2 in [part[i-1],part[i]]: ends.append(Vector3(p.x,infill._center.y+.16+(road.height(Weave.beside(road.line,p).x) if road.climb.size() else 0.),p.y))
				_span(ends[0],ends[1],road.half*2.,.14,Color("#466077"))
	for home in infill.homes:
		transforms.append(home.frame*Transform3D(Basis.from_scale(home.size),Vector3.UP*home.size.y*.5))
		colors.append(Color("#7d8f86") if home.enters() else Color("#6b8189"))


func _streets(net: Routes, shown: Array, lanes: bool) -> void:
	var data := net.deck
	var k := data.key
	var c := data.history.built_roads.position(k)
	for road in data.roads:
		if after and road.broken: continue
		_span(c+Vector3.UP*.25,road.end+Vector3.UP*.25,2.*data.history.built_roads.half_width(k,road.direction),.24,Color("#547589"))
	var infill := StreetPlan.new(net,after,lanes)
	if infill.grown: _lanes(infill)
	for lane in infill.streets:
		_span(lane.a+Vector3.UP*.16,lane.b+Vector3.UP*.16,lane.width,.14,Color("#466077"))
	for unit in infill.blocks:
		_box(unit.box.get_center(),unit.box.size,Color("#6b8189"))
	for i in data.plots.size():
		if shown.is_empty() or shown[data.plots[i].site.kind]: _building(i)
	for b in net.bridges:
		if not shown.is_empty() and (not shown[data.plots[b.a.plot].site.kind] or not shown[data.plots[b.b.plot].site.kind]): continue
		_bridge(b)
	# In plan context only draw the local end. The complete switchback
	# and both approach roads are isolated when inspecting a tower.
	for t in net.towers:
		var color := RED if after and t.damaged else LIFT
		var end := t.center
		end.y = k.y
		var at := t.path[1] if k==t.lo else t.path[-2]
		if color!=RED: _span(c+Vector3.UP*.5,at+Vector3.UP*.5,Routes.WIDTH,.4,color)
		_box(end+Vector3.UP*2.,Vector3(8.,4.,16.),color)
		if k==t.hi: continue
		for h in 6:
			var p := end+Vector3.UP*(h*4.+4.)
			_box(p,Vector3(8.,.7,16.),color)
			_box(p+Vector3.UP*2.,Vector3(6.,3.5,14.),color.darkened(.46))


func _upload(batch: MultiMesh) -> void:
	batch.instance_count = transforms.size()
	for i in transforms.size():
		batch.set_instance_transform(i,transforms[i])
		batch.set_instance_color(i,colors[i])
	transforms.clear()
	colors.clear()
