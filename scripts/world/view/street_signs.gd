extends RefCounted
## Entrance plates and the location text shared with the traveller map.
const Prop := preload("res://scripts/world/view/prop_material.gd")
const Parks := preload("res://scripts/world/ring/park_site.gd")
const Grid := preload("res://scripts/world/ring/stream_grid.gd")
const Arrival := Grid.Arrival
const Space := Arrival.Space
const District := preload("res://scripts/viewer/structure/district_overlay.gd")
const UP := Vector3.UP
const INK := Color("becdc6")
const MINT := Color("84c2b1")
const GOLD := Color("e8b269")
const RANGE := 115.
const GROUP := &"Wayfinding"
var font := SystemFont.new()
var metal := {}
var _eye := Vector3.INF
var _revision := -1
var departure := ""
var origin := Vector3.INF
var goal: Space.City.Site


func _init() -> void:
	font.font_names = ["Microsoft JhengHei","Noto Sans CJK TC","Noto Sans CJK"]
	font.font_weight = 650


static func code(k: Vector3i) -> String:
	return "%s%02d"%[String.chr(65+posmod(k.x,Grid.SIDE)),posmod(k.z,Grid.SIDE)+1]


static func building(deck: Space, plot: Space.Plot) -> String:
	return "%s %s棟"%[Space.City.NAMES[plot.site.kind],String.chr(65+deck.plots.find(plot))]


static func district(deck: Space) -> String:
	var parcel := deck.history.city.plan.parcels.get(deck.key) as Space.History.Plan.Parcel
	return District.NAMES[parcel.primary] if parcel else "未分區"


static func address(deck: Space) -> String:
	# Count the original slabs in this column, including any lost to collapse.
	var key := deck.key
	var floors := deck.history.city.plan.volume.cell_at(key.x,key.z).floors
	var rank := floors.find(key.y)
	var storey := "   第 %d 層"%(rank+1) if rank>=0 else ""
	var park := Parks.at(deck.history.city.plan.volume,key)
	return "樓板 %s%s   %d m   %s"%[code(key),storey,key.y,Parks.of(park).name if park>=0 else district(deck)]


static func _face(normal: Vector3) -> Basis:
	return Basis(UP.cross(normal),UP,normal)


func _box(parent: Node3D, p: Vector3, size: Vector3, paint: String) -> void:
	if not metal.has(paint):
		var mesh := BoxMesh.new()
		mesh.size = Vector3.ONE
		mesh.material = Prop.solid(Color(paint),.72)
		metal[paint] = mesh
	var part := MeshInstance3D.new()
	part.mesh = metal[paint]
	part.transform = Transform3D(Basis.from_scale(size),p)
	part.visibility_range_end = RANGE
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)


func _line(board: Node3D, words: String, at: Vector2, width: float, height: float, color: Color) -> void:
	var text := Label3D.new()
	text.font = font
	text.text = words
	text.font_size = 80
	text.pixel_size = minf(height/80.,width/maxf(1.,font.get_string_size(words,HORIZONTAL_ALIGNMENT_LEFT,-1,80).x))
	text.modulate = color
	text.outline_size = 3
	text.double_sided = false
	text.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	text.visibility_range_end = RANGE
	text.position = Vector3(at.x,at.y,.096)
	board.add_child(text)


func _panel(parent: Node3D, name: String, at: Vector3, b: Basis, width: float, height: float, accent: String) -> Node3D:
	var board := Node3D.new()
	board.name = name
	board.transform = Transform3D(b,at)
	parent.add_child(board)
	_box(board,Vector3.ZERO,Vector3(width,height,.16),"17333c")
	_box(board,UP*(height*.5-.025),Vector3(width+.03,.06,.18),accent)
	return board


func _entrance(group: Node3D, deck: Space, plot: Space.Plot) -> void:
	var out := Vector3(plot.direction.x,0,plot.direction.y)
	# The metal awning projects 1.675 m from the wall. Its lip supports the sign.
	var at := plot.site.entry+out*1.76+UP*3.73
	var width := plot.floors[0].width+.8
	var board := _panel(group,"Entrance"+str(deck.plots.find(plot)),at,_face(out),width,1.08,"70baaa")
	_box(board,Vector3(-width*.245,0,.083),Vector3(.021,.78,.01),"709590")
	_line(board,code(deck.key),Vector2(-width*.37,.15),width*.21,.38,MINT)
	_line(board,"%d m"%deck.key.y,Vector2(-width*.37,-.23),width*.21,.2,INK)
	_line(board,building(deck,plot),Vector2(width*.04,0),width*.52,.45,INK)
	_line(board,"入口",Vector2(width*.39,0),width*.18,.34,GOLD)


# The verified route supplies the brief arrival hint. Nothing is built along it.
func set_departure(area: Arrival) -> void:
	var plot := area.shelter_plot
	var deck := area.window[plot.site.key].deck
	origin = area.spawn
	goal = plot.site
	departure = "%s  %s   步行約 %d m"%[code(deck.key),building(deck,plot),roundi(area.shelter)]


# Other streets may have taken the building that the first walk leads to.
func _leads(city: Space.City) -> bool:
	return goal!=null and city.sites_at.get(goal.key,[]).any(func(site): return site.entry==goal.entry)


static func standing_deck(stream, eye: Vector3) -> Space:
	var bay = stream.tiles.get(stream.grid.key_at(eye))
	if not bay or not bay.visible: return null
	var local: Vector3 = eye-bay.position
	var floor_at: Space
	for layer in bay.layers.values():
		if not layer.layout or eye.y>maxf(layer.level+4.,layer.roof): continue
		# The soil of a park lies below the pavement of its storey.
		var sunk := Parks.DEPTH if layer.level>eye.y+.5 and Parks.at(layer.layout.deck.history.city.plan.volume,layer.layout.deck.key)>=0 else 0
		if layer.level>eye.y+.5+sunk: continue
		if not layer.layout.deck.record or (stream.present and layer.layout.deck.record.broken): continue
		if not bay.deck_outlines.has(layer.level) or not Geometry2D.is_point_in_polygon(Vector2(local.x,local.z),bay.deck_outlines[layer.level]): continue
		if not floor_at or layer.level>floor_at.key.y: floor_at = layer.layout.deck
	return floor_at


func location(stream, eye: Vector3, welcome: bool) -> String:
	var bay = stream.tiles.get(stream.grid.key_at(eye))
	if not bay or not bay.visible: return ""
	var floor_at := standing_deck(stream,eye)
	if not floor_at: return "地面層" if absf(eye.y-stream.ground_at(eye))<2. else ""
	var here := address(floor_at)
	if welcome and departure!="" and stream.grid.base==Vector2i.ZERO and origin.distance_to(eye)<12. and _leads(floor_at.history.city):
		here += "\n"+departure
	return here


# Register on the main thread, after a bay (possibly built by a worker) has
# entered the space. Swapping a storey or evicting the bay frees its signs.
func sync(stream, eye: Vector3) -> void:
	if _revision==stream.revision and _eye.distance_squared_to(eye)<64.: return
	_revision = stream.revision
	_eye = eye
	var key: Vector2i = stream.grid.key_at(eye)
	for x in range(key.x-1,key.x+2):
		for z in range(key.y-1,key.y+2):
			var k := Vector2i(x,z)
			var bay = stream.tiles.get(k)
			if not bay or not bay.visible: continue
			if stream.ready_at[k]>Engine.get_physics_frames():
				_revision = -1
				continue
			for layer in bay.layers.values():
				if not layer.layout or absf(eye.y-layer.level)>RANGE+8. or layer.has_node(^"Wayfinding"): continue
				var deck: Space = layer.layout.deck
				if not deck.record or (stream.present and deck.record.broken): continue
				var group := Node3D.new()
				group.name = GROUP
				layer.add_child(group)
				for plot in deck.plots:
					if plot.floors.is_empty() or not plot.floors[0].entry.is_finite(): continue
					_entrance(group,deck,plot)
