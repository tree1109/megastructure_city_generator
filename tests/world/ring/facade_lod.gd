extends SceneTree
## Every tier has to put the same windows in the same walls. Reads what each
## one hands to its shader, back into windows in plan-local metres.
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const Lod := preload("res://scripts/world/view/lod.gd")
const Bay := Stage.Bay
const Facade := Bay.Facade
const Interior := preload("res://scripts/world/ring/interior_plan.gd")
const City := Bay.Space.City
const Street := Bay.StreetView
const RANGES := "res://shaders/viewer/lod_ranges.gdshaderinc"
var failures := 0


# Keeps the boxes that a bay would upload.
class Recorder extends "res://scripts/viewer/structure/walkthrough_mesh.gd":
	var places: Array[Transform3D] = []
	var inks := PackedColorArray()
	var kinds := PackedColorArray()

	func _batch(transforms: Array[Transform3D], colors_in: PackedColorArray, luminous: bool, vessel: CylinderMesh = null) -> MultiMeshInstance3D:
		if not luminous and not vessel:
			places.append_array(transforms)
			inks.append_array(colors_in)
			kinds.append_array(surfaces)
			surfaces.clear()
		transforms.clear()
		colors_in.clear()
		return null

	func finish_of(i: int) -> int: return int(kinds[i].r)%64%16


func check(ok: bool, note: String) -> void:
	if ok: return
	failures += 1
	if failures<12: printerr(note)


# Middle of a window to its width. Rounded, as the tiers add up differently.
func add(list: Dictionary, at: Vector3, width: float) -> void:
	list[Vector3i((at*10.).round())] = width


func same(a: Dictionary, b: Dictionary, note: String, gaps := 0) -> void:
	var lost := 0
	for key: Vector3i in a:
		var found := false
		for x in [0,-1,1]:
			for y in [0,-1,1]:
				for z in [0,-1,1]:
					var width: float = b.get(key+Vector3i(x,y,z),-9.)
					found = found or absf(width-a[key])<.05
		if not found: lost += 1
	check(lost<=gaps,"%s: %d of %d windows missing"%[note,lost,a.size()])


# The channels of shaders/world/facade.gdshaderinc, spelled out as single
# windows. `low` and `high` are the storeys at the foot and the top of the box.
func windows(list: Dictionary, frame: Transform3D, size: Vector3, front: int, side: int, count: int, back: int, facing: int, low: float, high: float) -> void:
	var style := count&31
	var form: Vector3i = Facade.FORMS[0 if style==15 else style/4-3] if style>14 else Vector3i(Facade.OPENING[style%5],Facade.LIGHTS[style/5].x,Facade.LIGHTS[style/5].y)
	var blank := style&3 if style>15 else 0
	var middle := (form.y+form.z)/64.
	var out: Vector3 = [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT][facing]
	var across := Vector3.UP.cross(out)
	var broad := absf(across.dot(size))
	var deep := absf(out.dot(size))
	var hall := Vector2(front&255,front>>8&255)/255.
	var corridor := Vector2(side&255,side>>8&255)/255.
	for wall in [[out,across,broad,hall,front>>16&7,count>>12&7],[-out,across,broad,Vector2.ONE,side>>16&15,0],
		[across,out,deep,corridor,back,count>>15&7],[-across,out,deep,corridor,back,count>>15&7]]:
		var lines: Vector2 = wall[3]
		for stretch: Vector3 in [Vector3(0,lines.x,wall[4]),Vector3(lines.x,lines.y,1),Vector3(lines.y,1,wall[5])]:
			if stretch.y<=stretch.x: continue
			var pitch: float = (stretch.y-stretch.x)/maxf(stretch.z,1.)
			for i in int(stretch.z):
				var u: float = (stretch.x+(i+.5)*pitch-.5)*wall[2]
				for j in range(blank,count>>5&127):
					if j+middle<low or j+middle>high: continue
					var y := size.y*((j+middle-low)/(high-low)-.5)
					add(list,frame*(wall[0]*absf(wall[0].dot(size))*.5+wall[1]*u+Vector3.UP*y),pitch*wall[2]*form.x/32.)


func boxes(list: Dictionary, bay: Recorder, bounds: AABB) -> void:
	for i in bay.places.size():
		var bits := int(bay.kinds[i].r)
		if bits<2048 or not bounds.has_point(bay.places[i].origin): continue
		var front := roundi(bay.inks[i].a*16777216.)
		var side := int(bay.kinds[i].b)
		check(bits<1<<24 and front<1<<24 and side<1<<24,"Channel overflows a float")
		windows(list,bay.places[i].orthonormalized(),bay.places[i].basis.get_scale(),front,side,bits>>6,side>>22&3,side>>20&3,
			0.,(bits>>11&127)-(front>>19&31)/32.)


func page_boxes(list: Dictionary, page: Page, bounds: AABB) -> int:
	var found := 0
	var i := 0
	while i<page.surfaces.size():
		if page.surfaces[i].x<3.5:
			i += 1
			continue
		var a := page.vertices[i]
		var o := page.vertices[i+7]
		var middle := (a+o)*.5
		if bounds.has_point(middle):
			found += 1
			var bits := int(page.surfaces[i].x)-3
			# Eight corners in the order of AABB.get_endpoint().
			var z := page.vertices[i+1]-a
			var y := page.vertices[i+2]-a
			var x := page.vertices[i+4]-a
			var frame := Transform3D(Basis(x.normalized(),y.normalized(),z.normalized()),middle)
			# The first corner lies at -X and -Z of the box. Its place in the
			# frame of the building gives the quarter turns away.
			var turn: int = {0:0,1:1,3:2,2:3}[bits>>20&3]
			var share := Vector2(fposmod(page.owners[i].x,1.),fposmod(page.owners[i].y,1.))
			windows(list,frame,Vector3(x.length(),y.length(),z.length()),roundi(share.x*524288.),roundi(share.y*1048576.),
				bits,bits>>18&3,turn,page.surfaces[i].y,page.surfaces[i+7].y)
		i += 8
	return found


# Every window belongs to a single room, corridor or service bay of the floor
# behind it, and every room has one.
func rooms(plan: Interior, wall: Facade, label: String) -> int:
	var r := plan.local
	var seen := 0
	var lit := {}
	for normal: Vector3 in [Vector3.BACK,Vector3.FORWARD,Vector3.RIGHT,Vector3.LEFT]:
		var faces := normal.z!=0.
		var span := r.size.x if faces else r.size.y
		var b := Vector3.UP.cross(normal)
		wall.facing = 0 # The plan has its front at +Z.
		var spaces: Array[Rect2] = []
		if normal==Vector3.FORWARD: spaces.append(Rect2(r.position,Vector2(r.size.x,plan.cross.position.y-r.position.y)))
		else:
			for room in plan.rooms: spaces.append(room.area)
			if faces: spaces.append(plan.hall)
			else: spaces.append_array([plan.cross,Rect2(r.position,Vector2(r.size.x,plan.cross.position.y-r.position.y))])
		for bay in wall.openings(normal,span):
			var at := r.get_center()+Vector2(b.x,b.z)*bay.x+Vector2(normal.x,normal.z)*r.size*.5
			var inside := false
			for space in spaces:
				var low := space.position.x if faces else space.position.y
				var high := space.end.x if faces else space.end.y
				var u := at.x if faces else at.y
				# The end rooms of a side view are those at that side.
				if not faces and space.size.x<r.size.x-.1 and absf(at.x-space.get_center().x)>space.size.x*.5+Interior.DEPTH+.01: continue
				if u-bay.y*.5>=low+Interior.PARTITION*.5 and u+bay.y*.5<=high-Interior.PARTITION*.5:
					inside = true
					lit[space] = true
			check(inside,"Window across a partition %s %s %.1f"%[label,normal,bay.x])
			seen += 1
	for room in plan.rooms: check(lit.has(room.area),"Room without a window "+label)
	return seen


func ranges() -> void:
	var text := FileAccess.get_file_as_string(RANGES)
	for key: String in Lod.FADES:
		var fade: Vector2 = Lod.FADES[key]
		check(text.contains("const vec2 %s = vec2(%s.,%s.);"%[key,int(fade.x),int(fade.y)]),"Shader disagrees on "+key)
	check(text.count("const vec2")==Lod.FADES.size(),"Unexplained shader range")
	var low := Lod.LAYER_NEAR+Lod.LAYER_FOOT
	check(Lod.FADES.CLOSE_FADE.y<=Lod.NEAR,"Street furniture vanishes with its bay")
	check(Lod.FADES.CLOSE_DROP.y<=low,"Street furniture vanishes with its deck")
	check(Lod.FADES.LOCAL_FADE.y<=Lod.LAYER_MID and Lod.FADES.LOCAL_FADE.y<=Lod.MID,"Street blocks vanish with their bay")
	check(Lod.FADES.LIT_FADE.y<=Lod.MID,"Light jumps at the skyline")
	check(Lod.FADES.PANE_FADE.y<=Lod.INDOORS,"A room opens behind clear glass")
	check(Lod.INDOORS<Lod.INDOORS_KEPT and Lod.NEAR<Lod.MID and Lod.MID<Lod.SKYLINE,"Order of tiers")


func bay_at(history: Bay.Space.History, key: Vector3i, tier: int, net = null, open := {}) -> Recorder:
	var bay := Recorder.new()
	bay.add_child(bay.solids)
	bay.detail = tier
	bay.occupied = open
	bay.layout = net if tier==Bay.Detail.NEAR else null
	bay.level = key.y
	bay._floor_mesh(history,key,net)
	return bay


func _initialize() -> void:
	ranges()
	var shader := FileAccess.get_file_as_string("res://shaders/world/facade.gdshaderinc")
	for line in ["FACADE_BAND = .1","FACADE_BAND_TONE = .7","FACADE_OPENING[5] = {16.,11.,19.,13.,15.}",
		"FACADE_LIGHTS[3] = {vec2(10.,22.),vec2(6.,22.),vec2(10.,20.)}","FACADE_FORMS[4] = {vec3(26.,10.,24.),vec3(18.,9.,23.),vec3(20.,10.,21.),vec3(17.,10.,22.)}"]: check(shader.contains(line+";"),"Shader disagrees on "+line)
	check(Facade.BAND==.1 and Facade.BAND_TONE==.7 and Facade.OPENING==[16,11,19,13,15] and Facade.LIGHTS==[Vector2i(10,22),Vector2i(6,22),Vector2i(10,20)]
		and Facade.FORMS==[Vector3i(26,10,24),Vector3i(18,9,23),Vector3i(20,10,21),Vector3i(17,10,22)],"Facade disagrees with its shader")
	var a := Stage.Grid.Arrival.generate(61223,2361344,-129024)
	var history: Bay.Space.History = a.history
	var chunk := Stage.Grid.Ring.Chunk.new(61223,2361344,-129024,Bay.Volume.SPAN)
	var page := Page.new()
	page.build(chunk,a,false)
	var kinds := {}
	var decks := 0
	var total := 0
	var panes := 0
	var housed := 0
	for key: Vector3i in history.city.sites_at:
		var sites: Array = history.city.sites_at[key].filter(func(s): return Facade.USES.has(s.kind))
		if sites.is_empty() or (sites.all(func(s): return kinds.get(s.kind*8+s.variant,0)>=1) and decks>=6): continue
		decks += 1
		var net := Bay.Routes.new(Bay.Space.new(history,key))
		var middle := bay_at(history,key,Bay.Detail.MID,net)
		var near := bay_at(history,key,Bay.Detail.NEAR,net)
		for site: City.Site in sites:
			kinds[site.kind*8+site.variant] = kinds.get(site.kind*8+site.variant,0)+1
			var label := "%s %d%s"%[key,site.kind,String.chr(65+site.variant)]
			# The record itself, part by part.
			var plan := {}
			for i in site.parts.size():
				var wall: Facade = Facade.block(site,i)
				var part := site.parts[i]
				if not wall: continue
				check(absf(wall.storeys*wall.rise-part.size.y)<.01,"Storeys fill the wall "+label)
				windows(plan,Transform3D(Basis.IDENTITY,part.get_center()),part.size,wall._front_bits(),wall._side_bits(),wall._count_bits(),wall.sides.x,wall.facing,0.,wall.storeys)
			total += plan.size()
			check(plan.size()>8,"Hardly any windows "+label)
			var far := {}
			check(page_boxes(far,page,site.bounds)>=site.parts.size()-1,"Building missing from the skyline "+label)
			var mid := {}
			boxes(mid,middle,site.bounds)
			var close := {}
			boxes(close,near,site.bounds)
			for tier in [["skyline",far],["middle",mid],["near",close]]:
				same(plan,tier[1],tier[0]+" "+label)
				same(tier[1],plan,tier[0]+" invents "+label)
			# Open storeys: bottom, middle and top.
			var index := -1
			for i in net.deck.plots.size(): if net.deck.plots[i].site==site: index = i
			var plot: Bay.Space.Plot = net.deck.plots[index]
			for focus in [0,plot.floors.size()/2,plot.floors.size()-1]:
				housed += rooms(Interior.new(net,index,focus,true),Facade.block(site,plot.floors[focus].part),label)
				var inside := bay_at(history,key,Bay.Detail.NEAR,net,{index:focus})
				var cut := {}
				boxes(cut,inside,site.bounds)
				var doors := 1
				for link in net.bridges: doors += int(link.a.plot==index)+int(link.b.plot==index)
				for i in inside.places.size():
					if inside.finish_of(i)!=Bay.Finish.PANE or not site.bounds.grow(.1).has_point(inside.places[i].origin): continue
					var t := inside.places[i]
					panes += 1
					add(cut,t.origin+t.basis.z.normalized()*Facade.RECESS,t.basis.x.length())
				same(cut,plan,"open storeys invent "+label)
				same(plan,cut,"open storeys "+label,doors*3)
				inside.free()
		middle.free()
		near.free()
	check(kinds.size()>=12,"Too few styles "+str(kinds.keys()))
	check(housed>300,"Too few rooms checked")
	check(panes>500,"Openings of the walk-in storeys")
	# Small houses repeat the rows of their outline as well.
	for style in 4:
		var house := Bay.Volume.Routes.House.new()
		house.style = style
		house.size = Vector3(14+style*3,[6,10,14,25][style],12+style*2)
		house.basis = Basis(Vector3.UP,.7*style)
		var bay := Recorder.new()
		bay.add_child(bay.solids)
		bay.roadside_house(house,20.)
		bay._batch(bay.geometry,bay.colors,false)
		var close := {}
		var around := AABB(Vector3(-40,-5,-40),Vector3(80,80,80))
		boxes(close,bay,around)
		var frame := Transform3D(house.basis,Vector3(0,20,0))
		var skyline := Page.new()
		skyline.roofs.append(20.)
		skyline._box(AABB(-house.size*Vector3(.5,0,.5)-Vector3.UP*2.,house.size+Vector3.UP*2.),Vector2.ZERO,Color.WHITE,3.,frame,0,Facade.house(house.size,2.))
		var far := {}
		page_boxes(far,skyline,around)
		check(close.size()>=8,"House without windows")
		same(close,far,"House %d in the skyline"%style)
		same(far,close,"House %d close by"%style)
		bay.free()
	for style in [Street.Plan.SHOP,Street.Plan.FLATS,Street.Plan.ARCADE]:
		var size := Vector3(10,11.4,13)
		var foot := Vector3(3,50,7)
		var b := Basis(Vector3.UP,.4)
		var bay := Recorder.new()
		bay.add_child(bay.solids)
		Street.building(bay,foot,b,size,style,3,1)
		var outline := Recorder.new()
		outline.add_child(outline.solids)
		outline._box(foot+Vector3.UP*size.y*.5,size,"ffffff",false,false,b,Bay.Finish.FACADE,Street.facade(size,style))
		var lists := [{},{}]
		for i in 2:
			var node: Recorder = [bay,outline][i]
			node._batch(node.geometry,node.colors,false)
			boxes(lists[i],node,AABB(Vector3(-40,0,-40),Vector3(90,90,90)))
			node.free()
		check(lists[0].size()>=4,"Street block without windows")
		same(lists[0],lists[1],"Street style %d from afar"%style)
		same(lists[1],lists[0],"Street style %d close by"%style)
	print("Facades: ",decks," decks, ",kinds.size()," styles, ",total," windows, ",panes," panes, ",housed," checked against rooms, failures ",failures)
	quit(int(failures>0))
