extends RefCounted
## Makes the meshes of the freight line out of boxes and lofted hulls, all
## painted by vertex colours, one surface per finish.
const Prop := preload("res://scripts/world/view/prop_material.gd")
const COAT := preload("res://shaders/world/freight_paint.gdshader")
const UP := Vector3.UP
enum { CAST, STEEL, PAINT, GLASS, GLOW, LACQUER, PANE } # PANE is glass nobody looks through.
const CITY := preload("res://shaders/world/freight_city.gdshader")
static var _paints := {}
static var _town := false
var solids := [] # [middle, size, turn] of what can be bumped into.
var _tools := {}


static func paint(finish: int) -> Material:
	if _paints.has(finish): return _paints[finish]
	if finish==GLOW:
		var lamp := StandardMaterial3D.new()
		lamp.vertex_color_use_as_albedo = true
		lamp.vertex_color_is_srgb = true
		lamp.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_paints[finish] = lamp
	elif finish==GLASS:
		_paints[finish] = Prop.solid(Color("7fa0a238"),.1)
	else:
		var coat := ShaderMaterial.new()
		coat.shader = CITY if _town else COAT
		coat.set_shader_parameter("roughness",{CAST:.92,STEEL:.55,PAINT:.62,LACQUER:.48,PANE:.08}[finish])
		coat.set_shader_parameter("metallic",.55 if finish==STEEL else 0.)
		coat.set_shader_parameter("grime",{CAST:.55,STEEL:.4,PAINT:.34,LACQUER:.3,PANE:.06}[finish])
		_paints[finish] = coat
	return _paints[finish]


## Below a city the paint takes the light that its storeys leave. The yard has
## none above it. Returns what has to know about the sky.
static func shelter(on: bool) -> Array[ShaderMaterial]:
	_town = on
	var coats: Array[ShaderMaterial] = []
	for finish: int in [CAST,STEEL,PAINT,LACQUER,PANE]:
		var coat: ShaderMaterial = paint(finish)
		coat.shader = CITY if on else COAT
		coats.append(coat)
	# Clear glass has no way to ask how much sky there is.
	var pane: ShaderMaterial = paint(GLASS)
	pane.set_shader_parameter("tint",Color("16232640") if on else Color("7fa0a238"))
	pane.set_shader_parameter("covered",on)
	return coats


func _tool(finish: int,ink: String) -> SurfaceTool:
	if not _tools.has(finish):
		_tools[finish] = SurfaceTool.new()
		_tools[finish].begin(Mesh.PRIMITIVE_TRIANGLES)
	_tools[finish].set_color(Color(ink))
	return _tools[finish]


func box(at: Vector3,size: Vector3,ink: String,finish := PAINT,solid := false,turn := Basis.IDENTITY) -> void:
	if solid: solids.append([at,size,turn])
	if ink=="": return
	var tool := _tool(finish,ink)
	var h := size*.5
	for axis in 3:
		for way: float in [-1.,1.]:
			var n := Vector3.ZERO
			n[axis] = way
			var u := Vector3.ZERO
			u[(axis+1)%3] = way
			var v := n.cross(u)
			tool.set_normal(turn*n)
			for q: Vector2 in [Vector2(-1,-1),Vector2(1,1),Vector2(1,-1),Vector2(-1,-1),Vector2(-1,1),Vector2(1,1)]:
				tool.add_vertex(at+turn*((n+u*q.x+v*q.y)*h))


## A beam from point to point.
func beam(a: Vector3,b: Vector3,wide: float,high: float,ink: String,finish := STEEL,solid := false) -> void:
	var way := (b-a).normalized()
	box((a+b)*.5,Vector3(wide,high,a.distance_to(b)),ink,finish,solid,Basis.looking_at(way,UP if absf(way.y)<.99 else Vector3.RIGHT))


func _face(tool: SurfaceTool,ring: Array,away: Vector3) -> void:
	var n: Vector3 = (ring[2]-ring[0]).cross(ring[1]-ring[0]).normalized()
	var turned := n.dot(away)<0.
	tool.set_normal(-n if turned else n)
	for i in range(1,ring.size()-1):
		for k: int in ([0,i+1,i] if turned else [0,i,i+1]): tool.add_vertex(ring[k])


## A hull through cross sections: [z, outline], all outlines with as many
## points. `inks` colours the strips between the points in turn.
func loft(sections: Array,inks: Array,finish := PAINT,caps := true) -> void:
	for n in sections.size()-1:
		var a: Array = sections[n]
		var b: Array = sections[n+1]
		var middle := Vector3.ZERO
		for p: Vector2 in a[1]: middle += Vector3(p.x,p.y,a[0])/a[1].size()*.5
		for p: Vector2 in b[1]: middle += Vector3(p.x,p.y,b[0])/b[1].size()*.5
		for i in a[1].size():
			var k: int = (i+1)%a[1].size()
			var ink: String = inks[i%inks.size()]
			if ink=="": continue
			var ring := [Vector3(a[1][i].x,a[1][i].y,a[0]),Vector3(a[1][k].x,a[1][k].y,a[0]),Vector3(b[1][k].x,b[1][k].y,b[0]),Vector3(b[1][i].x,b[1][i].y,b[0])]
			if ring[0].distance_to(ring[1])<.001 and ring[2].distance_to(ring[3])<.001: continue
			var c: Vector3 = (ring[0]+ring[1]+ring[2]+ring[3])*.25
			_quad(_tool(finish,ink),ring,c-Vector3(middle.x,middle.y,c.z))
	if not caps: return
	for end: Array in [[sections[0],signf(sections[0][0]-sections[-1][0])],[sections[-1],signf(sections[-1][0]-sections[0][0])]]:
		var ring := []
		for p: Vector2 in end[0][1]: ring.append(Vector3(p.x,p.y,end[0][0]))
		_face(_tool(finish,inks[0] if inks[0]!="" else "2b3134"),ring,Vector3(0.,0.,end[1]))


# Two triangles, because a tapering strip is not flat.
func _quad(tool: SurfaceTool,ring: Array,away: Vector3) -> void:
	for three: Array in [[ring[0],ring[1],ring[2]],[ring[0],ring[2],ring[3]]]:
		var n: Vector3 = (three[2]-three[0]).cross(three[1]-three[0])
		if n.length_squared()<.000001: continue
		n = n.normalized()
		var turned := n.dot(away)<0.
		tool.set_normal(-n if turned else n)
		for p: Vector3 in ([three[0],three[2],three[1]] if turned else three): tool.add_vertex(p)


## The finishes of a mesh made in Blender, from the names of its materials.
static func coat(mesh: Mesh) -> Mesh:
	var known := {"STEEL":STEEL,"PAINT":PAINT,"GLOW":GLOW,"LACQUER":LACQUER,"PANE":PANE}
	for i in mesh.get_surface_count():
		var old := mesh.surface_get_material(i)
		if old and known.has(old.resource_name): mesh.surface_set_material(i,paint(known[old.resource_name]))
	return mesh


func commit() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	for finish: int in _tools:
		_tools[finish].set_material(paint(finish))
		_tools[finish].commit(mesh)
	_tools.clear()
	return mesh


static func look(parent: Node3D,mesh: Mesh) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	parent.add_child(node)
	return node


static func solid(body: Node3D,at: Vector3,size: Vector3,turn := Basis.IDENTITY) -> CollisionShape3D:
	var part := CollisionShape3D.new()
	part.shape = BoxShape3D.new()
	part.shape.size = size
	part.transform = Transform3D(turn,at)
	body.add_child(part)
	return part


## Gives a body all solid boxes of this kit.
func harden(body: Node3D) -> void:
	for one: Array in solids: solid(body,one[0],one[1],one[2])


static func body(parent: Node3D) -> StaticBody3D:
	var node := StaticBody3D.new()
	node.collision_layer = 3
	node.set_meta(&"no_item_drop",true)
	parent.add_child(node)
	return node
