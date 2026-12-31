extends RefCounted
## Trunk, stair, footbridges and mains of a sewer. The bore and its collision
## share one surface, like the spiral road round it.
const Sewer := preload("res://scripts/world/ring/sewer_plan.gd")
const Lod := preload("res://scripts/world/view/lod.gd")
const UP := Vector3.UP
const STEPS := Sewer.STEPS
const CONCRETE := Color("7c7c72")
const LINING := Color("7a7b68",.5)
const SLIME := Color("566040",.5)
const TREAD := Color("6a6f6a")
const STAIR := Color("6a6f6a",.5)
const EDGE := Color("a5752f")
const NOSE := Color("a5752f",.5)
const FOUL := Color("66704a",0.)
const PIPE := "6b4a34"
const RUST := "8a4f38"
const RAIL := "be733b"
const WET := Color("3d4632",.5)
const IRON := Color("53514a",.5)
const RUSTED := Color("6e4a3a")
const IRONWORK := Color("5b5f5c")
const POOL := Color("4a5236",.3)
const HALF := 1.5 # Of a footbridge.
const LENGTH := 96. # Of the shaft, drawn at once.
const GAP := 6.1 # From a door axis to the next post of the gallery.
var trunk: Sewer.Trunk
var gates: Array[Sewer.Gate]
var near: bool
var positions := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var indices := PackedInt32Array()
var grid := PackedVector2Array() # Metres along and across a tread, else zero.
var faces := PackedVector3Array()
var outer := 0 # Vertices of the barrel and the bridges. They come first.
var inlets: Array[Sewer.Inlet] = []
var chambers: Array[Vector2] = [] # Lower and upper end of each.
var pipes: Array[Transform3D] = [] # Slim ones along the stair, on Z.
var bars: Array[Transform3D] = []


func _init(source: Sewer.Trunk,access,close: bool,fallen: Dictionary) -> void:
	trunk = source
	inlets = source.inlets(fallen)
	gates = source.gates(access)
	near = close
	_barrel()
	for gate in gates: _way(gate)
	outer = positions.size()
	_collectors(fallen)
	if near:
		_stair()
		_services()
		_mouths()
		_water()


func _quad(a: Vector3,b: Vector3,c: Vector3,d: Vector3,ink: Color,solid := false) -> void:
	var start := positions.size()
	positions.append_array(PackedVector3Array([a,b,c,d]))
	var normal := (c-a).cross(b-a).normalized()
	for i in 4:
		normals.append(normal)
		colors.append(ink)
		grid.append(Vector2.ZERO)
	indices.append_array(PackedInt32Array([start,start+1,start+2,start,start+2,start+3]))
	if solid and near: faces.append_array(PackedVector3Array([a,b,c,a,c,d]))


func _rim(j: int,radius: float,y: float) -> Vector3:
	var p := trunk.center+Sewer.OUT.rotated(UP,TAU*posmod(j,STEPS)/STEPS)*radius
	p.y = y
	return p


func top() -> float:
	return minf(trunk.rise[-1]+7.,trunk.post.box.end.y-2.)


func _barrel() -> void:
	var foot := trunk.center.y-8.
	for j in STEPS:
		var low := foot
		var front := j==0 or j==STEPS-1
		if front:
			for gate in gates:
				_panel(j,low,gate.y-.3)
				low = gate.y+Sewer.DOOR
				_jamb(j,gate.y)
		_panel(j,low,top())
		for y: float in [trunk.center.y,top()]:
			var c := trunk.center*Vector3(1,0,1)+UP*y
			_quad(c,_rim(j,Sewer.SHELL,y),_rim(j+1,Sewer.SHELL,y),c,SLIME if y<top() else CONCRETE,true)


func _panel(j: int,low: float,high: float) -> void:
	if high<=low: return
	_quad(_rim(j,Sewer.SHELL,low),_rim(j+1,Sewer.SHELL,low),_rim(j+1,Sewer.SHELL,high),_rim(j,Sewer.SHELL,high),CONCRETE,true)
	if near: _quad(_rim(j,Sewer.RADIUS,low),_rim(j+1,Sewer.RADIUS,low),_rim(j+1,Sewer.RADIUS,high),_rim(j,Sewer.RADIUS,high),LINING if j%6 else SLIME,true)


# Thickness of the wall round a door.
func _jamb(j: int,y: float) -> void:
	for h: float in [y,y+Sewer.DOOR]:
		_quad(_rim(j,Sewer.RADIUS-.1,h),_rim(j+1,Sewer.RADIUS-.1,h),_rim(j+1,Sewer.SHELL+.1,h),_rim(j,Sewer.SHELL+.1,h),EDGE if h>y else TREAD,true)
	var end := j if j else 1
	_quad(_rim(end,Sewer.RADIUS,y),_rim(end,Sewer.SHELL,y),_rim(end,Sewer.SHELL,y+Sewer.DOOR),_rim(end,Sewer.RADIUS,y+Sewer.DOOR),EDGE,true)


# The footbridge from a door to the gallery, with a parapet on both sides.
func _way(gate: Sewer.Gate) -> void:
	var a := gate.path[0]
	var b := gate.path[-1]
	var d := a.direction_to(b)
	var side := UP.cross(d)
	_deck(a+side*HALF,b+side*HALF,b-side*HALF,a-side*HALF)
	for k: float in [-1.,1.]:
		_guard(a+d*(Sewer.SHELL-Sewer.RADIUS)+side*k*HALF,b+side*k*HALF)
		# The gallery lost two lengths of its own railing here.
		var lip := b+d*.2
		_guard(b+side*k*HALF,lip+side*k*HALF)
		_guard(lip+side*k*HALF,lip+side*k*GAP-d*.62)


# The gallery round the well is fenced all the way. Open it at each door.
func open_gallery(shell) -> void:
	for gate in gates:
		var at := gate.path[-1]
		var kept: Array = []
		for part in shell.parts:
			var p: Vector3 = part.t.origin
			var rail: bool = p.y>gate.y+.3 and p.y<gate.y+1.6 and Vector2(p.x-at.x,p.z-at.z).length()<GAP*.6
			if not rail: kept.append(part)
		shell.parts.assign(kept)


func _deck(a: Vector3,b: Vector3,c: Vector3,d: Vector3) -> void:
	_quad(a,b,c,d,TREAD,true)
	var drop := UP*.35
	_quad(a-drop,d-drop,c-drop,b-drop,CONCRETE)
	_quad(a,a-drop,b-drop,b,EDGE)
	_quad(d,c,c-drop,d-drop,EDGE)


func _guard(a: Vector3,b: Vector3) -> void:
	if a.distance_to(b)<.1: return
	if near: faces.append_array(PackedVector3Array([a,b,b+UP*1.15,a,b+UP*1.15,a+UP*1.15]))
	var ink := Color(RAIL)
	for h: float in [.6,1.1]: _quad(a+UP*h,b+UP*h,b+UP*(h+.09),a+UP*(h+.09),ink)
	if not near: return
	var d := (b-a).normalized()*.05
	var count := maxi(1,roundi(a.distance_to(b)/2.4))
	for i in count+1:
		var p := a.lerp(b,float(i)/count)
		_quad(p-d,p+d,p+d+UP*1.1,p-d+UP*1.1,ink)


func _stair() -> void:
	var last := trunk.rise.size()-1
	# Level treads on past the top landing as far as the head of the flight.
	for n in last+2:
		var a := trunk.tread(n,Sewer.EYE)
		var b := trunk.tread(n,Sewer.RADIUS)
		var c := trunk.tread(n+1,Sewer.RADIUS)
		var d := trunk.tread(n+1,Sewer.EYE)
		_quad(a,b,c,d,STAIR,true)
		for i in 4: grid[grid.size()-4+i] = [Vector2(1.,1.),Vector2(1.,3.5),Vector2(2.,3.5),Vector2(2.,1.)][i]
		_quad(a-UP*.3,d-UP*.3,c-UP*.3,b-UP*.3,LINING)
		_quad(a-UP*.3,a+UP*.06,d+UP*.06,d-UP*.3,NOSE)
		# Checker strips across the slope.
		for t: float in [.25,.75]:
			var p := a.lerp(d,t)
			var q := b.lerp(c,t)
			var w := (d-a).normalized()*.07
			_quad(p-w+UP*.02,q-w+UP*.02,q+w+UP*.02,p+w+UP*.02,NOSE if n%6==0 else LINING)
		faces.append_array(PackedVector3Array([a,d,d+UP*1.15,a,d+UP*1.15,a+UP*1.15]))
		for h: float in [.6,1.1]: _quad(a+UP*h,d+UP*h,d+UP*(h+.07),a+UP*(h+.07),Color(RAIL,.5))
		if n%2==0:
			var e := (d-a).normalized()*.04
			_quad(a-e,a+e,a+e+UP*1.1,a-e+UP*1.1,Color(RAIL,.5))
	var head := trunk.tread(last+2,Sewer.EYE)
	var wall := trunk.tread(last+2,Sewer.RADIUS)
	_guard(head,wall)


# A band of quads round the axis, from one [radius, height] to the next.
func _lathe(profile: Array[Vector2],ink: Color,sides := STEPS) -> void:
	var c := trunk.center*Vector3(1,0,1)
	for i in range(1,profile.size()):
		var p := profile[i-1]
		var q := profile[i]
		for j in sides:
			var a := Sewer.OUT.rotated(UP,TAU*j/sides)
			var b := Sewer.OUT.rotated(UP,TAU*(j+1)/sides)
			_quad(c+a*p.x+UP*p.y,c+b*p.x+UP*p.y,c+b*q.x+UP*q.y,c+a*q.x+UP*q.y,ink)


# The mains of a storey meet in one thick ring outside the barrel. Between
# those rings the barrel shows the flanges of its castings.
func _collectors(fallen: Dictionary) -> void:
	var spans: Array[Vector2] = []
	for feed in trunk.feeds(fallen): spans.append(Vector2(feed.path[0].y-3.2,feed.path[0].y+3.2))
	spans.sort_custom(func(a: Vector2,b: Vector2) -> bool: return a.x<b.x)
	for span in spans:
		if not chambers.is_empty() and span.x<chambers[-1].y+2.: chambers[-1].y = maxf(chambers[-1].y,span.y)
		else: chambers.append(span)
	for c in chambers:
		_lathe([Vector2(Sewer.SHELL,c.x-1.4),Vector2(Sewer.CHAMBER,c.x),Vector2(Sewer.CHAMBER,c.y),Vector2(Sewer.SHELL,c.y+1.4)],CONCRETE)
		for y: float in [c.x+.2,c.y-.2]: _band(Sewer.CHAMBER,y,.22,.5,RUSTED)
	var y := trunk.center.y+4.5
	while y<top()-1.:
		var free := true
		for c in chambers:
			if y>c.x-1.8 and y<c.y+1.8: free = false
		for gate in gates:
			if y>gate.y-1. and y<gate.y+Sewer.DOOR+1.4: free = false
		if free: _band(Sewer.SHELL,y,.2,.42,IRONWORK)
		y += 6.
	# Splayed foot on the ground.
	var foot := trunk.center.y
	for j in range(2,STEPS-2): # Clear of the door.
		_quad(_rim(j,Sewer.SHELL+1.3,foot),_rim(j+1,Sewer.SHELL+1.3,foot),_rim(j+1,Sewer.SHELL,foot+2.6),_rim(j,Sewer.SHELL,foot+2.6),CONCRETE)

func _band(radius: float,y: float,proud: float,height: float,ink: Color) -> void:
	_lathe([Vector2(radius,y-height*.5),Vector2(radius+proud,y-height*.5),Vector2(radius+proud,y+height*.5),Vector2(radius,y+height*.5)],ink)


# Pipes, brackets and lamps that belong to the stair, and the cage of the eye.
func _services() -> void:
	var last := trunk.rise.size()-1
	for n in range(0,last,2):
		var y := trunk.rise[n]
		var open := false
		for gate in gates:
			if absf(y-gate.y)<2.4 or (y>gate.y-4. and y<gate.y+4. and (n%STEPS<4 or n%STEPS>STEPS-5)): open = true
		for inlet in inlets:
			var d := (trunk.tread(n+1,1.)-trunk.center)*Vector3(1,0,1)
			if d.dot(inlet.out)>.8 and absf(inlet.y-y-3.4)<2.4: open = true
		if not open:
			for row: Vector2 in [Vector2(3.25,.24),Vector2(3.6,.15),Vector2(3.85,.15)]:
				pipes.append(_rod(trunk.tread(n,5.74)+UP*row.x,trunk.tread(n+2,5.74)+UP*row.x,row.y))
			bars.append(_rod(trunk.tread(n,5.99)+UP*3.55,trunk.tread(n,5.6)+UP*3.55,.12))
		# A bracket under every other tread, from the wall to the edge.
		bars.append(_rod(trunk.tread(n,3.55)-UP*.42,trunk.tread(n,6.)-UP*.42,.16))
		bars.append(_rod(trunk.tread(n,4.6)-UP*.5,trunk.tread(n,6.)-UP*1.35,.1))
	# Ribs of the lining. They stand out less than a hand from the wall.
	var y := trunk.center.y+6.
	while y<top()-2.:
		var free := true
		for gate in gates:
			if y>gate.y-.8 and y<gate.y+Sewer.DOOR+1.4: free = false
		if free: _band(Sewer.RADIUS,y,-.13,.34,IRON)
		y += 6.
	# Four guides and light hoops keep the falling water off the stair.
	for i in 4:
		var d := Sewer.OUT.rotated(UP,(i+.5)*PI*.5)*3.1+trunk.center*Vector3(1,0,1)
		pipes.append(_rod(d+UP*trunk.center.y,d+UP*(top()-1.),.2))
	y = trunk.center.y+7.5
	while y<top()-2.:
		_lathe([Vector2(3.18,y),Vector2(3.18,y+.22),Vector2(3.04,y+.22),Vector2(3.04,y),Vector2(3.18,y)],IRON)
		y += 7.5


static func _rod(a: Vector3,b: Vector3,width: float) -> Transform3D:
	var d := b-a
	return Transform3D(Basis.looking_at(d,Vector3.RIGHT if absf(d.normalized().y)>.99 else UP)*Basis.from_scale(Vector3(width,width,d.length()+.04)),(a+b)*.5)


# Half pipes that carry each main over the stair.
func _mouths() -> void:
	const N := 10
	const R := Sewer.SPOUT*.5
	for inlet in inlets:
		var c := trunk.center*Vector3(1,0,1)+UP*inlet.y
		var side := UP.cross(inlet.out)
		for j in N:
			var a := TAU*j/N
			var b := TAU*(j+1)/N
			var p := side*cos(a)+UP*sin(a)
			var q := side*cos(b)+UP*sin(b)
			_quad(c+inlet.out*5.95+p*(R+.3),c+inlet.out*5.7+p*(R+.3),c+inlet.out*5.7+q*(R+.3),c+inlet.out*5.95+q*(R+.3),IRON)
			_quad(c+inlet.out*5.7+p*(R+.3),c+inlet.out*5.7+p*(R-.08),c+inlet.out*5.7+q*(R-.08),c+inlet.out*5.7+q*(R+.3),IRON)
			_quad(c+inlet.out*5.9,c+inlet.out*5.9+p*R,c+inlet.out*5.9+q*R,c+inlet.out*5.9,Color("14170f",.5))
			if j<N/2: continue # The upper half is open.
			_quad(c+inlet.out*5.9+p*R,c+inlet.out*3.25+p*R,c+inlet.out*3.25+q*R,c+inlet.out*5.9+q*R,WET)
			_quad(c+inlet.out*5.9+p*(R-.1),c+inlet.out*3.25+p*(R-.1),c+inlet.out*3.25+q*(R-.1),c+inlet.out*5.9+q*(R-.1),WET)
		for k: float in [-1.,1.]: bars.append(_rod(c+inlet.out*3.3+side*k*(R+.05),c+inlet.out*5.95+side*k*(R+.05),.14))
		if not inlet.live: continue
		var level := c-UP*R*.35
		_quad(level+inlet.out*5.9+side*R*.8,level+inlet.out*3.25+side*R*.8,level+inlet.out*3.25-side*R*.8,level+inlet.out*5.9-side*R*.8,POOL)


# What still comes in arches into the eye and falls as one column, which grows
# with every storey on the way down to the pool.
func _water() -> void:
	var ground := trunk.center.y
	var axis := trunk.center*Vector3(1,0,1)
	_lathe([Vector2(0.,ground+.07),Vector2(3.,ground+.07)],POOL)
	_lathe([Vector2(3.,ground),Vector2(3.,ground+.3),Vector2(3.35,ground+.3),Vector2(3.35,ground)],CONCRETE)
	var live: Array[Sewer.Inlet] = []
	for inlet in inlets:
		if inlet.live: live.append(inlet)
	if live.is_empty(): return
	live.sort_custom(func(a: Sewer.Inlet,b: Sewer.Inlet) -> bool: return a.y>b.y)
	for inlet in live:
		var side := UP.cross(inlet.out)
		var last := Vector3.ZERO
		for i in 7:
			var t := i/6.
			var p := axis+inlet.out*lerpf(3.25,.35,1.-pow(1.-t,1.7))+UP*(inlet.y-.3-t*t*9.)
			var w := side*lerpf(.68,.5,t)
			if i:
				var v := side*lerpf(.68,.5,(i-1)/6.)
				_quad(last-v,last+v,p+w,p-w,FOUL)
				_quad(last-v-UP*.28,last+v-UP*.28,p+w-UP*.28,p-w-UP*.28,FOUL)
			last = p
	for i in live.size():
		var high := live[i].y-7.
		var low := live[i+1].y-7. if i+1<live.size() else ground
		if high-low<.5: continue
		var r := minf(.5+.07*i,1.4)
		_lathe([Vector2(r,high),Vector2(r+.05,low)],FOUL,10)
		_lathe([Vector2(r*.55,high),Vector2(r*.55,low)],FOUL,7)
	var r := minf(.5+.07*live.size(),1.4)
	_lathe([Vector2(r,ground+4.),Vector2(r+.45,ground+.1)],FOUL,12)


func install(target: Node3D,solid: StaticBody3D,fallen: Dictionary) -> void:
	# The barrel and the bridges shade the well. What they enclose need not.
	target.add_child(_surface(target,positions.slice(0,outer),normals.slice(0,outer),colors.slice(0,outer),indices.slice(0,outer/4*6),grid.slice(0,outer)))
	var inside := indices.slice(outer/4*6)
	for i in inside.size(): inside[i] -= outer
	var fittings := _surface(target,positions.slice(outer),normals.slice(outer),colors.slice(outer),inside,grid.slice(outer))
	fittings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	target.add_child(fittings)
	if near:
		_rods(target,pipes,Color("6f7470"))
		_rods(target,bars,Color("4e5552"))
	var tubes: Array[Transform3D] = []
	var inks := PackedColorArray()
	for feed in trunk.feeds(fallen):
		for i in range(1,feed.path.size()):
			var a := feed.path[i-1]
			var b := feed.path[i]
			var lap := (b-a).normalized()*(.9 if i<feed.path.size()-1 else 0.)
			tubes.append(_tube(a,b+lap,Sewer.PIPE))
			inks.append(Color(PIPE))
			if i==1 or i==feed.path.size()-1:
				tubes.append(_tube(b-(b-a).normalized()*1.4,b,Sewer.PIPE+.7))
				inks.append(Color(RUST))
		if feed.cut:
			var end := feed.path[-1]
			var d := (end-feed.path[-2]).normalized()
			tubes.append(_tube(end-d*.2,end+d*.05,Sewer.PIPE*.86))
			inks.append(Color("171a17"))
	target._tubes(tubes,inks)
	if not near: return
	for gate in gates:
		var words := "汙水集水站  "+gate.title
		var head := trunk.center*Vector3(1,0,1)+UP*(gate.y+Sewer.DOOR+.75)
		_sign(target,head+Sewer.OUT*(Sewer.SHELL+.12),Sewer.OUT,words)
		_sign(target,head+Sewer.OUT*(Sewer.RADIUS-.12),-Sewer.OUT,words)
		var lamp := OmniLight3D.new()
		lamp.position = head+Sewer.OUT*2.6-UP*.55
		lamp.light_color = Color("ffd9a0")
		lamp.light_energy = 1.4
		lamp.omni_range = 11.
		lamp.distance_fade_enabled = true
		lamp.distance_fade_begin = 60.
		lamp.distance_fade_length = 30.
		target.add_child(lamp)
		# Twin girders carry the bridge across the well.
		var a := gate.path[0]
		var b := gate.path[-1]
		for k: float in [-1.,1.]:
			target._box((a+b)*.5+Vector3.BACK*k*1.1-UP*.8,Vector3(a.distance_to(b),.9,.3),"59615e",false,false,Basis.IDENTITY,target.Finish.STEEL)
	for n in range(4,trunk.rise.size(),12):
		var p := trunk.tread(n,Sewer.RADIUS-.12)+UP*2.7
		var b := Basis.looking_at(trunk.center*Vector3(1,0,1)-p*Vector3(1,0,1),UP)
		target._box(p,Vector3(.9,.16,.16),"ffd9a0",false,true,b)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var collider := CollisionShape3D.new()
	collider.name = "Sewer"
	collider.shape = shape
	solid.add_child(collider)


static func _surface(target,points: PackedVector3Array,facing: PackedVector3Array,inks: PackedColorArray,order: PackedInt32Array,uv := PackedVector2Array()) -> MeshInstance3D:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = facing
	arrays[Mesh.ARRAY_COLOR] = inks
	if not uv.is_empty(): arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = order
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var skin := MeshInstance3D.new()
	skin.mesh = mesh
	skin.name = "Sewer"
	skin.material_override = target.coat(preload("res://shaders/world/sewer_surface.gdshader"))
	return skin


# Hundreds of short round bars. They fade out long before the barrel does.
static func _rods(target,rods: Array[Transform3D],ink: Color) -> void:
	if rods.is_empty(): return
	var rod := CylinderMesh.new()
	rod.height = 1.
	rod.top_radius = .5
	rod.bottom_radius = .5
	rod.radial_segments = 6
	rod.rings = 0
	rod.cap_top = false
	rod.cap_bottom = false
	var stand := Transform3D(Basis(Vector3.RIGHT,PI*.5),Vector3.ZERO)
	var lengths := {}
	for rod_at in rods:
		var n := -1 if rod_at.basis.z.length()>LENGTH else floori(rod_at.origin.y/LENGTH)
		if not lengths.has(n): lengths[n] = [] as Array[Transform3D]
		lengths[n].append(rod_at)
	for n in lengths:
		var some: Array[Transform3D] = lengths[n]
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.use_colors = true
		batch.use_custom_data = true
		batch.mesh = rod
		batch.instance_count = some.size()
		for i in some.size():
			batch.set_instance_transform(i,some[i]*stand)
			batch.set_instance_color(i,ink)
			batch.set_instance_custom_data(i,Color(target.Finish.DRUM+target.CLOSE_DETAIL,0,.3,0))
		var node := MultiMeshInstance3D.new()
		node.name = "SewerRods"
		node.multimesh = batch
		node.material_override = target.surfaces_material
		if n>=0: node.visibility_range_end = Lod.FADES.CLOSE_DROP.y+LENGTH*.5+Sewer.CHAMBER
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		target.add_child(node)


static func _tube(a: Vector3,b: Vector3,width: float) -> Transform3D:
	var axis := (b-a).normalized()
	var across := axis.cross(UP).normalized() if absf(axis.y)<.99 else Vector3.RIGHT
	return Transform3D(Basis(across,axis,across.cross(axis))*Basis.from_scale(Vector3(width,a.distance_to(b),width)),(a+b)*.5)


static func _sign(target: Node3D,at: Vector3,front: Vector3,words: String) -> void:
	var b := Basis.looking_at(-front,UP)
	target._box(at,Vector3(3.,.72,.12),"23404a",false,false,b,target.Finish.PAINT)
	target._box(at-UP*.4,Vector3(3.05,.08,.14),"dea450",false,false,b,target.Finish.PAINT)
	var label := Label3D.new()
	label.text = words
	label.font_size = 64
	label.pixel_size = .0048
	label.outline_size = 2
	label.modulate = Color("f0e8ce")
	label.double_sided = false
	label.transform = Transform3D(b,at+front*.08)
	target.add_child(label)


# A main cut off at the lip of the slab, pouring onto whatever is below.
static func leak(target,plan: Sewer,key: Vector3i,fallen: Dictionary,volume: Sewer.V) -> void:
	if not plan.leaking(key,fallen): return
	var d := Vector3(plan.flow[key])
	var side := UP.cross(d)
	var lip := plan.joint(key)
	var tubes: Array[Transform3D] = [_tube(lip-d*6.,lip+d*3.4,Sewer.PIPE),_tube(lip+d*.2,lip+d*1.2,Sewer.PIPE+.8),_tube(lip+d*3.3,lip+d*3.45,Sewer.PIPE*.86)]
	target._tubes(tubes,PackedColorArray([Color(PIPE),Color(RUST),Color("171a17")]))
	if target.detail==target.Detail.FAR: return
	var next := key+plan.flow[key]
	var ground := -INF
	if next.x>=0 and next.z>=0 and next.x<volume.SIDE and next.z<volume.SIDE:
		var cell := volume.cell_at(next.x,next.z)
		ground = cell.terrain
		for y in cell.floors:
			if y<key.y and not fallen.has(Vector3i(next.x,y,next.z)): ground = maxf(ground,y)
	if ground==-INF: return
	var mouth := lip+d*4.1-UP*1.2
	var fall := mouth.y-ground
	# Three crossed sheets that spread as they fall.
	var points := PackedVector3Array()
	var facing := PackedVector3Array()
	var inks := PackedColorArray()
	var order := PackedInt32Array()
	for i in 3:
		var across := side.rotated(UP,(i-1)*.9)
		var n := across.cross(UP)
		var start := points.size()
		var low := mouth+d*3.-UP*fall
		points.append_array(PackedVector3Array([mouth-across*1.7,mouth+across*1.7,low+across*3.4,low-across*3.4]))
		for j in 4:
			facing.append(n)
			inks.append(FOUL)
		for j: int in [0,1,2,0,2,3]: order.append(start+j)
	target.add_child(_surface(target,points,facing,inks,order))
	target._box(mouth+d*3.-UP*(fall-.06),Vector3(11.,.05,9.),"39402f",false,false,Basis(side,UP,d),target.Finish.PAINT)


# Mains that cross an open block hang free between its walls.
static func cross(target,plan: Sewer,key: Vector3i,hole) -> void:
	var tubes: Array[Transform3D] = []
	var inks := PackedColorArray()
	for path in plan.exposed(key,hole):
		for i in range(1,path.size()):
			var a := path[i-1]
			var b := path[i]
			if a.distance_to(b)<.5: continue
			var d := a.direction_to(b)
			# Past the wall at an end, or round the corner at a bend.
			tubes.append(_tube(a-d*1.2,b+d*1.2,Sewer.PIPE))
			inks.append(Color(PIPE))
			var count := maxi(1,roundi(a.distance_to(b)/26.))
			for j in count+1:
				var p := a.lerp(b,float(j)/count)
				tubes.append(_tube(p-d*.35,p+d*.35,Sewer.PIPE+.7))
				inks.append(Color(RUST))
	if not tubes.is_empty(): target._tubes(tubes,inks)
