extends Node3D
## A schematic of a single service, shared by the orbit camera and vertical section.
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
const LABELS := ["道路","運輸通道","供水","供電"]
const FACILITIES := ["交通樞紐","貨運樞紐","供水站","電站"]
const COLORS := [Color("#7cdcb1"),Color("#f8a971"),Color("#46ccff"),Color("#f8da62")]
const SOURCE := Color("#fff7d2")
const PORT := Color("#bd98ed")
const BROKEN := Color("#ff6864")
const TRACE := Color("#ff6389")
const LIFT := Vector3(0,18,0)
var graph: Net
var path: Array[Vector3i] = []
var chain := {}
var selection := ""
var material := ShaderMaterial.new()
var pipes := MultiMeshInstance3D.new()
var dots := MultiMeshInstance3D.new()
var slice_nodes: Dictionary[Vector3i,Vector2] = {}
var limit := INF
var axis := 2
var cut := false
signal inspected(text: String)


func _init() -> void:
	material.shader = preload("res://shaders/viewer/network_links.gdshader")
	for node in [pipes,dots]:
		node.material_override = material
		add_child(node)


func display(network: Net) -> void:
	graph = network
	var v := graph.plan.volume
	material.set_shader_parameter("bottom",v.bottom)
	material.set_shader_parameter("height",v.top-v.bottom)
	slice_nodes.clear()
	clear_path()


func section(id: int, direction: int, distance: float) -> void:
	axis = direction
	cut = id==1
	limit = distance+.25 if cut else Volume.SPAN+100.
	material.set_shader_parameter("limit",limit)
	material.set_shader_parameter("axis",axis)


func _color(key: Vector3i) -> Color:
	if graph.toward.has(key): return COLORS[graph.kind]
	if graph.external.has(key): return PORT
	return BROKEN


func _traced(edge: Net.Link) -> bool:
	return chain.get(edge.a)==edge.b or chain.get(edge.b)==edge.a


func _line_color(edge: Net.Link) -> Color:
	if path.is_empty(): return _color(edge.a)
	return TRACE if _traced(edge) else Color("#385467")


func _dot_color(key: Vector3i) -> Color:
	if chain.has(key): return SOURCE if key==path[0] or key==path[-1] else TRACE
	if graph.toward.get(key)==key: return SOURCE
	return _color(key) if path.is_empty() else Color("#385467")


func _batch(shape: Mesh, count: int) -> MultiMesh:
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = shape
	mesh.instance_count = count
	return mesh


func _update_mesh() -> void:
	if graph.adjacency.is_empty():
		pipes.multimesh = null
		dots.multimesh = null
		return
	var lines := _batch(BoxMesh.new(),graph.edges.size()+graph.ports.size()+2*graph.vertical)
	var ball := SphereMesh.new()
	ball.radial_segments = 10
	ball.rings = 5
	var nodes := _batch(ball,graph.adjacency.size()+graph.ports.size())
	var count := 0
	for edge in graph.edges+graph.ports:
		var width := 13. if path.is_empty() else (31. if _traced(edge) else 6.)
		for j in range(1,edge.points.size()):
			var a := edge.points[j-1]+LIFT
			var b := edge.points[j]+LIFT
			var up := Vector3.UP if a.y==b.y else Vector3.RIGHT
			var basis := Basis.looking_at(b-a,up)*Basis.from_scale(Vector3(width,width,a.distance_to(b)+1.))
			lines.set_instance_transform(count,Transform3D(basis,(a+b)*.5))
			lines.set_instance_color(count,_line_color(edge))
			count += 1
	pipes.multimesh = lines if count>0 else null
	count = 0
	for key in graph.adjacency:
		var size := 30. if path.is_empty() else 13.
		if graph.toward.get(key)==key: size = 86. if path.is_empty() else 42.
		if chain.has(key): size = 104. if key in [path[0],path[-1]] else 52.
		nodes.set_instance_transform(count,Transform3D(Basis.from_scale(Vector3.ONE*size),graph.position(key)+LIFT))
		nodes.set_instance_color(count,_dot_color(key))
		count += 1
	for port in graph.ports:
		nodes.set_instance_transform(count,Transform3D(Basis.from_scale(Vector3.ONE*42.),port.points[-1]+LIFT))
		nodes.set_instance_color(count,PORT if path.is_empty() else PORT.darkened(.8))
		count += 1
	dots.multimesh = nodes


func clear_path() -> void:
	selection = ""
	path.clear()
	chain.clear()
	_update_mesh()
	inspected.emit("")


func select(key: Vector3i) -> void:
	path = graph.path_to_source(key)
	chain.clear()
	var use: String = Overlay.NAMES[graph.plan.parcels[key].primary]
	selection = "%s  Y %d m    ·    "%[use,key.y]
	if path.is_empty():
		selection += "僅接區外，待確認" if graph.external.has(key) else "未連到區內設施或跨區接點"
	else:
		var transfers := 0
		for i in path.size():
			chain[path[i]] = graph.toward[path[i]]
			if path[i].y!=chain[path[i]].y: transfers += 1
		selection += "%s  Y %d m    ·    %d 段，跨層 %d 次"%[FACILITIES[graph.kind],path[-1].y,path.size()-1,transfers]
	_update_mesh()
	inspected.emit(selection)


func example() -> void:
	var best := -1
	var origin := Vector3i.ZERO
	for key in graph.toward:
		var route := graph.path_to_source(key)
		var score := route.size()+absi(key.y-route[-1].y)
		if score>best:
			origin = key
			best = score
	if best>=0: select(origin)


func pick(camera: Camera3D, point: Vector2) -> void:
	var hits: Dictionary[Vector3i,Vector2] = {}
	for key in graph.adjacency:
		var p := graph.position(key)+LIFT
		if p[axis]<=limit: hits[key] = camera.unproject_position(p)
	_nearest(point,hits)


func _nearest(point: Vector2, hits: Dictionary[Vector3i,Vector2]) -> void:
	var best := 14.
	var selected := Vector3i.ZERO
	for key in hits:
		var distance := point.distance_to(hits[key])
		if distance<best:
			best = distance
			selected = key
	if best<14.: select(selected)
	else: clear_path()


func pick_slice(point: Vector2) -> void:
	_nearest(point,slice_nodes)


# Project a single bay of depth so a 1 m slider cannot miss a thin pipe.
# Links crossing into the next row are clipped to the selected slab.
func draw_slice(view: Control, row: int, base: Vector2, ratio: float) -> void:
	var along := 0 if axis==2 else 2
	var start := row*Volume.BAY
	var end := start+Volume.BAY
	slice_nodes.clear()
	for edge in graph.edges+graph.ports:
		if edge.a[axis]!=row and edge.b[axis]!=row: continue
		var traced := _traced(edge)
		for j in range(1,edge.points.size()):
			var a := edge.points[j-1]+LIFT
			var b := edge.points[j]+LIFT
			if minf(a[axis],b[axis])>=end or maxf(a[axis],b[axis])<start: continue
			var u := base+Vector2(a[along],-a.y)*ratio
			var v := base+Vector2(b[along],-b.y)*ratio
			if u==v:
				view.draw_arc(u,6.,0.,TAU,16,_line_color(edge),1.5,true)
			else:
				view.draw_line(u,v,_line_color(edge),4.5 if traced else 2.5,true)
		if not graph.adjacency.has(edge.b):
			var p := edge.points[-1]+LIFT
			view.draw_circle(base+Vector2(p[along],-p.y)*ratio,5.,PORT)
	for key in graph.adjacency:
		if key[axis]!=row: continue
		var p := graph.position(key)+LIFT
		var screen := base+Vector2(p[along],-p.y)*ratio
		slice_nodes[key] = screen
		var size := 5. if graph.toward.get(key)==key or chain.has(key) else 3.
		view.draw_circle(screen,size,_dot_color(key),true,-1.,true)
