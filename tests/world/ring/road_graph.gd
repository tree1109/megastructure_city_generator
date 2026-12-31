extends SceneTree
## Road graph on the ground: the same junctions in every window, side roads
## that meet at a fair angle, a surface without holes and nothing standing on it.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Volume := Terrain.Volume
const Graph := Terrain.Graph
const Carpet := preload("res://scripts/world/view/road_carpet.gd")
# A village street, a skewed crossing, two with slip roads that land on a highway and
# the end of a branch with its streets.
const SPOTS := [[61223,2359005,-122533],[114514,1946761,-301038],[114514,1608017,177873],[114514,1576064,64842],[114514,1617664,-1363840]]
const WINDOW := Rect2(0,0,4096,4096)
var failures := 0
var shared := 0
var rays := 0
var feet := 0
var doors := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<30: printerr(label)


func _initialize() -> void: run.call_deferred()


func run() -> void:
	_plain()
	var chosen := OS.get_cmdline_user_args()
	for i in SPOTS.size():
		if not chosen.is_empty() and not str(i) in chosen: continue
		var spot: Array = SPOTS[i]
		var world := Terrain.Ring.new(spot[0])
		var x := floori(spot[1]/4096.)*4096+2048
		var z := floori(spot[2]/4096.)*4096+2048
		var volume := Volume.new(world,x,z)
		var land := Terrain.new(volume,Terrain.sample_corners(volume))
		var graph := land.roads(volume)
		_shape(graph)
		_clear(graph,volume)
		_down(volume,land)
		for post in volume.cores.values():
			if not post.access: continue
			doors += 1
			var gate := Vector2(post.cell*Volume.BAY)+Vector2.ONE*64.
			check(graph.nodes.any(func(n): return n.p==gate and n.arms.any(func(arm): return arm.edge.kind==Graph.GATE)),"Core without a road to its door at %s"%gate)
		for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
			var next := Volume.new(world,x+d.x*4096,z+d.y*4096)
			_seam(graph,Terrain.new(next,Terrain.sample_corners(next)).roads(next),d)
		await _surface(graph,land)
	if chosen.is_empty():
		check(shared>0,"No junction near a seam was compared")
		check(feet>0,"No slip road lands on a highway")
		check(doors>0,"No door of a core was compared")
	print("Road graph failures: ",failures,", shared junctions ",shared,", rays ",rays,", slip roads ",feet)
	quit(int(failures>0))


# Known layouts, without a world.
func _plain() -> void:
	var tee := Graph.new([Vector4(0,0,1000,0),Vector4(500,0,800,300)],[],[])
	var hubs := tee.nodes.filter(func(n): return n.arms.size()>2)
	check(hubs.size()==1 and hubs[0].arms.size()==3,"Tee has one junction")
	for arm in hubs[0].arms:
		if not arm.main: check(absf(arm.way.angle_to(Vector2.RIGHT))>=Graph.SQUARE-.001,"Side road turned square")
	var cross := Graph.new([Vector4(0,0,1000,0),Vector4(500,-500,500,500)],[],[])
	check(cross.edges.size()==4,"Crossing splits both roads")
	var bend := Graph.new([Vector4(0,0,500,0),Vector4(500,0,800,300)],[],[])
	check(bend.edges.size()==2 and bend.nodes.all(func(n): return n.arms.size()<3),"A bend is no junction")
	check(bend.edges[0].points[-1].distance_to(bend.edges[1].points[0])<.01,"Both halves of a bend touch")
	var blend := Graph.new([Vector4(0,0,1000,0)],[],[[Vector2(640,40),Vector2(500,0),1.]])
	var slip: Graph.Edge = blend.edges.filter(func(e): return e.kind==Graph.RAMP)[0]
	check(slip.merge!=null and absf(slip.points[-1].y-7.)<.01,"A flat slip road ends kerb to kerb")
	check(absf((slip.points[-1]-slip.points[-2]).normalized().y)<.05,"It runs out along the main road")
	check(Graph.new([],[],[]).edges.is_empty(),"Empty land")
	# Service roads: pieces of one line are one road, a corner close to a highway
	# moves onto it and the door of a core gets an arm of its own.
	var works := Graph.new([],[],[],[Vector4(0,64,256,64),Vector4(256,64,512,64)])
	check(works.edges.size()==1 and works.edges[0].kind==Graph.WORKS,"Service road in one piece")
	var near := Graph.new([Vector4(-1000,40,1000,40)],[],[],[Vector4(0,0,600,0),Vector4(0,-600,0,0),Vector4(0,0,0,600)])
	check(near.nodes.filter(func(n): return n.junction()).size()==1,"No second junction beside a highway")
	check(near.nodes.all(func(n): return n.p.distance_to(Vector2.ZERO)>30.),"The old corner is gone")
	var gate := Graph.new([],[],[],[Vector4(64,64,400,64),Vector4(64,64,64,400)],[Vector2.ZERO])
	var door := gate.edges.filter(func(e): return e.kind==Graph.GATE)
	check(door.size()==1 and door[0].a.arms.size()==3,"Door of a core on the corner")
	check(door[0].a.arms.all(func(arm): return arm.main==(arm.edge.kind!=Graph.GATE)),"The service road is the main one")


func _shape(graph: Graph) -> void:
	for node in graph.nodes:
		if not node.junction() or not WINDOW.has_point(node.p): continue
		for arm in node.arms:
			# The road leaves the junction where its mouth is, and the same way.
			var edge := arm.edge
			var s := arm.mouth if arm.first else edge.length-arm.mouth
			check(edge.at(s).distance_to(node.p+arm.way*arm.mouth)<.2,"Road misses the mouth at %s"%node.p)
			var ahead := edge.at(s+(2. if arm.first else -2.))-edge.at(s)
			check(absf(ahead.angle_to(arm.way))<.06,"Road leaves the mouth askew at %s"%node.p)
		check(node.arms.filter(func(arm): return arm.main).size()==2,"One through road")
	for edge in graph.edges:
		if edge.kind==Graph.RAMP: feet += 1
		check(edge.cuts.x+edge.cuts.y<edge.length,"Road between two junctions")
	# Distant ground paints the same bends.
	for wide: bool in [true,false]:
		var painted := graph.outlines(2.,wide)
		for edge in graph.edges:
			if (edge.kind==Graph.HIGHWAY)!=wide: continue
			for p in edge.points: check(Volume.Routes.distance_sq(p,painted)<4.1,"Distant road strays at %s"%p)


# No slip road dips into the ground before the road takes over.
func _down(volume: Volume,land: Terrain) -> void:
	for section in volume.trunks.sections:
		if not section.line.link or section.line.foot<0.: continue
		for n in range(section.first,section.last+1):
			var p: Vector3 = section.line.points[n]+section.shift
			if n*section.line.step>section.line.foot or not WINDOW.has_point(Vector2(p.x,p.z)): continue
			check(p.y>land.height(p.x,p.z)-.05,"Slip road %.2f m under the ground at %s"%[land.height(p.x,p.z)-p.y,p])


func _clear(graph: Graph,volume: Volume) -> void:
	for yard in volume.routes.works.yards:
		var plinth := Rect2(Vector2(yard.cell*256)+Vector2.ONE*82.,Vector2.ONE*140.)
		for edge in graph.edges:
			var near := plinth.grow(edge.half()-.5)
			if not edge.box.intersects(near): continue
			var s := 0.
			while s<edge.length:
				check(not near.has_point(edge.at(s)),"Road through a yard at %s"%edge.at(s))
				s += 4.
	for piece in volume.pieces:
		if not piece.kind in [Volume.PRIMARY,Volume.SECONDARY]: continue
		var c := piece.box.get_center()
		var p := Vector2(c.x,c.z)
		if not WINDOW.has_point(p) or piece.box.position.y>volume.data.ground_at(volume.x-2048+int(p.x),volume.z-2048+int(p.y))+30.: continue
		check(not graph.blocks(p,piece.box.size.x*.5),"Column on a road at %s"%p)
	for k in 16:
		for i in 16:
			for tree: Vector3 in volume.cell_at(i,k).growth.trees: check(not graph.blocks(Vector2(tree.x,tree.z),1.),"Tree on a road")


func _seam(a: Graph,b: Graph,d: Vector2i) -> void:
	var shift := Vector2(d)*4096.
	for node in a.nodes:
		var q := node.p-shift
		if node.arms.size()<3 or absf(q.x if d.x else q.y)>200.: continue
		if (q.y if d.x else q.x)<0. or (q.y if d.x else q.x)>4096.: continue
		shared += 1
		var fits := false
		for other in b.nodes:
			if other.p.distance_to(q)>.1 or other.arms.size()!=node.arms.size(): continue
			fits = true
			for i in node.arms.size():
				if absf(other.arms[i].mouth-node.arms[i].mouth)>.05 or other.arms[i].way.distance_to(node.arms[i].way)>.001: fits = false
		check(fits,"Seam junction at %s"%node.p)


# Rays down on every road, across junctions and bay edges.
func _surface(graph: Graph,land: Terrain) -> void:
	var body := StaticBody3D.new()
	for k in 16:
		for i in 16:
			var carpet := Carpet.new(graph,land,Rect2(i*256,k*256,256,256))
			if carpet.vertices.is_empty(): continue
			var solid := CollisionShape3D.new()
			solid.shape = carpet.shape()
			solid.position = Vector3(i*256,0,k*256)
			body.add_child(solid)
			for post in carpet.posts: check(not graph.blocks(post[0],.3) ,"Post on a road at %s"%post[0])
	root.add_child(body)
	await physics_frame
	await physics_frame
	var space := body.get_world_3d().direct_space_state
	for edge in graph.edges:
		var s := .5
		while s<edge.length:
			var p := edge.at(s)
			var side := (edge.at(minf(s+2.,edge.length))-edge.at(maxf(s-2.,0.))).normalized().orthogonal()
			s += 5.3
			if not WINDOW.grow(-8.).has_point(p): continue
			# The window of a junction draws its mouths.
			if s<edge.cuts.x+6. and not WINDOW.has_point(edge.a.p) or s>edge.length-edge.cuts.y-6. and not WINDOW.has_point(edge.b.p): continue
			for x: float in [-.6,0.,.6]:
				var q := p+side*x*edge.half()
				var y := land.height(q.x,q.y)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x,y+60.,q.y),Vector3(q.x,y-3.,q.y)))
				# A ray may slip exactly between two triangles.
				if hit.is_empty(): hit = space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x+.05,y+60.,q.y+.03),Vector3(q.x+.05,y-3.,q.y+.03)))
				rays += 1
				check(not hit.is_empty(),"Hole in the road at %s"%q)
				if not hit.is_empty() and edge.kind!=Graph.RAMP: check(hit.position.y-y>-.1 and hit.position.y-y<.6,"Road %.2f m off the ground at %s"%[hit.position.y-y,q])
	body.free()
