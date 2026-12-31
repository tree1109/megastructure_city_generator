extends RefCounted
## What people left where an elevated road came down: a row of blocks close to
## the torn edge that no vehicle fits through but a traveller on foot does,
## and boards on the way there. Listed by bay like the roads themselves.
const Viaducts := preload("res://scripts/world/ring/viaducts.gd")
const Site := preload("res://scripts/world/ring/trunk_site.gd")
const UP := Vector3.UP
const PASSAGE := .92 # Between two blocks. The narrowest vehicle hull is wider.
const BLOCK := 2.3
const SETBACK := 4.5 # From the blocks to the edge.
const BOARDS := [120.,50.] # Metres to the blocks.
const NEAREST := 26. # No board closer than this.
const STONE := "9a9b93"
const AMBER := "d49234"
const DARK := "252c30"

# One end of a stretch that is gone, seen by whoever drives towards it.
class Edge:
	var s: float
	var way: float # 1 along the road, -1 against it.
	var lanes: Array[Vector2] = [] # Free widths between kerbs and median.
	var from: float # Where a driver turns on to this road.
	var kerb: float # The boards stand here, to the right.
	var setback := SETBACK
	var at: Callable

	func blocks() -> float: return s-way*setback


static func edges(viaducts: Viaducts, trunks: Site) -> Array[Edge]:
	var result: Array[Edge] = []
	for road in viaducts.list:
		var pieces := preload("res://scripts/world/view/viaduct_view.gd").pieces(road)
		for i in range(1,pieces.size()):
			var before := road.lost((pieces[i-1].x+pieces[i-1].y)*.5)
			if before==road.lost((pieces[i].x+pieces[i].y)*.5): continue
			var edge := _edge(result,pieces[i].x,-1. if before else 1.,road.at)
			edge.lanes = [Vector2(-Viaducts.HALF-.5,Viaducts.HALF+.5)]
			edge.kerb = Viaducts.HALF+.75
			edge.from = 5. if edge.way>0. else road.length-5.
	if viaducts.ways:
		for way in viaducts.ways.list:
			for i in range(1,way.points.size()-1):
				var before := viaducts.ways.lost(way,(way.run[i-1]+way.run[i])*.5)
				if before==viaducts.ways.lost(way,(way.run[i]+way.run[i+1])*.5): continue
				var edge := _edge(result,way.run[i],-1. if before else 1.,way.at)
				var half := way.half
				if half==viaducts.ways.HALF: edge.lanes = [Vector2(-half+.15,-.3),Vector2(.3,half-.15)]
				else: edge.lanes = [Vector2(-half+.15,half-.15)]
				edge.kerb = half+.35
				edge.from = 14. if edge.way>0. else way.length()-14.
	if not trunks: return result
	for section in trunks.sections:
		var line := section.line
		if line.breaks.is_empty() or not line.road or line.link: continue
		for n in range(section.first+1,section.last):
			var before := section.lost((n-.5)*line.step)
			if before==section.lost((n+.5)*line.step): continue
			var edge := _edge(result,n*line.step,-1. if before else 1.,section.at)
			edge.lanes = [Vector2(-line.half+.6,-.93),Vector2(.93,line.half-.6)]
			edge.kerb = line.half-.35
			edge.from = edge.s-edge.way*420.
	return result


static func _edge(all: Array[Edge], s: float, way: float, at: Callable) -> Edge:
	var edge := Edge.new()
	edge.s = s
	edge.way = way
	edge.at = at
	all.append(edge)
	return edge


static func draw(target, viaducts: Viaducts, trunks: Site, area: Rect2) -> void:
	var first: int = target.surfaces.size()
	for edge in edges(viaducts,trunks):
		var middle: Vector3 = edge.at.call(edge.blocks())
		if area.has_point(Vector2(middle.x,middle.z)): _barrier(target,edge,middle)
		for metres in boards(edge):
			var p: Vector3 = edge.at.call(edge.blocks()-edge.way*metres,edge.way*edge.kerb)
			if area.has_point(Vector2(p.x,p.z)): _board(target,p,_facing(edge),metres)
	for i in range(first,target.surfaces.size()): target.surfaces[i].r += target.LOCAL_DETAIL


# At the turn on to the road, then again on the way.
static func boards(edge: Edge) -> Array[float]:
	var room := (edge.blocks()-edge.from)*edge.way
	var result: Array[float] = []
	if room>=NEAREST: result.append(room)
	for metres: float in BOARDS: if metres<room-30.: result.append(metres)
	return result


static func _facing(edge: Edge) -> Basis:
	var ahead: Vector3 = edge.at.call(edge.s)-edge.at.call(edge.s-edge.way*8.)
	return Basis.looking_at(ahead*Vector3(1.,0.,1.),UP)


static func _barrier(target, edge: Edge, middle: Vector3) -> void:
	var b := _facing(edge)
	var steel: int = target.Finish.STEEL
	var stone: int = target.Finish.STONE
	for lane in edge.lanes:
		var width := lane.y-lane.x
		var count := ceili((width-PASSAGE)/(BLOCK+PASSAGE))
		var pitch := width/count
		for i in count:
			var p: Vector3 = edge.at.call(edge.blocks(),lane.x+pitch*(i+.5))
			var long := pitch-PASSAGE
			target._box(p+UP*.17,Vector3(long,.34,.62),STONE,false,false,b,stone)
			target._box(p+UP*.58,Vector3(long-.04,.5,.3),STONE,false,false,b,stone)
			target._box(p+UP*.86,Vector3(long,.1,.38),AMBER,false,false,b,target.Finish.PAINT)
			if target.detail==target.Detail.NEAR: target._collider(p+UP*.46,Vector3(long,.92,.6),b)
			if i%2: continue
			# A striped plank on two posts above every other block.
			for x: float in [-.42,.42]: target._box(p+b.x*long*x+UP*1.2,Vector3(.08,.72,.08),DARK,false,false,b,steel)
			for k in 6: target._box(p+b.x*long*((k+.5)/6.-.5)+UP*1.4,Vector3(long/6.,.3,.05),DARK if k%2 else AMBER,false,false,b,target.Finish.PAINT)
			target._box(p+UP*1.64,Vector3(.16,.16,.12),"ffb35c",false,true,b)


static func _board(target, foot: Vector3, b: Basis, metres: float, words := "前方斷橋") -> void:
	var p := foot+UP*3.7-b.x*.5+b.z*.13
	target._box(foot+UP*2.1,Vector3(.14,4.2,.14),DARK,false,false,b,target.Finish.STEEL)
	target._box(p,Vector3(3.5,1.7,.1),AMBER,false,false,b,target.Finish.PAINT)
	for y: float in [-.8,.8]: target._box(p+UP*y,Vector3(3.5,.1,.14),DARK,false,false,b,target.Finish.PAINT)
	var text := Label3D.new()
	text.text = "%s\n%d m"%[words,roundi(metres/10.)*10]
	text.font_size = 72
	text.pixel_size = .0086
	text.line_spacing = -8.
	text.outline_size = 0
	text.modulate = Color("1c2226")
	text.double_sided = false
	text.visibility_range_end = 160.
	text.transform = Transform3D(b,p+b.z*.07)
	target.add_child(text)
