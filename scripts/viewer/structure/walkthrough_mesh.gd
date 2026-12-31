extends Node3D
## One independently removable bay in plan-local coordinates.
const Deck := preload("res://scripts/viewer/structure/deck_patch.gd")
const Routes := Deck.Routes
const Interior := preload("res://scripts/world/view/interior_view.gd")
const StreetPlan := preload("res://scripts/world/ring/street_infill.gd")
const Perimeter := preload("res://scripts/world/view/edge_road_view.gd")
const Viaduct := preload("res://scripts/world/view/viaduct_view.gd")
const Metro := preload("res://scripts/world/view/metro_view.gd")
const Closure := preload("res://scripts/world/view/road_closure.gd")
const Broken := preload("res://scripts/world/view/street_break_view.gd")
const Overhangs := preload("res://scripts/world/ring/overhangs.gd")
const OverhangView := preload("res://scripts/world/view/overhang_view.gd")
const BackWays := preload("res://scripts/world/view/back_way_view.gd")
const Trunk := preload("res://scripts/world/view/trunk_view.gd")
const Sewers := preload("res://scripts/world/view/sewer_view.gd")
const Quarter := preload("res://scripts/world/view/edge_quarter_view.gd")
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Square := preload("res://scripts/world/view/street_square.gd")
const StreetView := preload("res://scripts/world/view/street_infill_view.gd")
const OldQuarter := preload("res://scripts/world/view/grown_street_view.gd")
const Dwelling := preload("res://scripts/world/view/house_interior.gd")
var infill: StreetPlan
const Space := Deck.Space
const Facade := Space.Facade
const Lod := preload("res://scripts/world/view/lod.gd")
const Volume := Deck.Volume
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Section := preload("res://scripts/world/view/deck_section_view.gd")
const Soffit := preload("res://scripts/world/ring/deck_soffit.gd")
const TornFrame := preload("res://scripts/world/view/torn_frame_view.gd")
const Industry := preload("res://scripts/world/ring/industrial_yard.gd")
const Works := preload("res://scripts/world/ring/works_exterior.gd")
const SpecialWorks := preload("res://scripts/world/ring/special_works.gd")
const SewageWorks := preload("res://scripts/world/ring/sewage_works.gd")
const Supports := preload("res://scripts/world/ring/support_frame.gd")
const CoreLift := preload("res://scripts/world/view/core_lift.gd")
const CoreWorks := preload("res://scripts/world/view/core_works_view.gd")
var service_lift: CoreLift
var flows: Array = [] # Of its parks, see park_flow.gd.
var ponds: Array = [] # Water in the craters of an old front, see war_pond.gd.
const ReceivingHall := preload("res://scripts/world/view/receiving_hall.gd")
var receiving: ReceivingHall # In the middle bay of a receiving substation.
const Column := preload("res://scripts/world/ring/column_form.gd")
const Remains := preload("res://scripts/world/ring/collapse_remains.gd")
const Gate := preload("res://scripts/world/ring/freight_gate.gd")
var torn: Array[TornFrame.Plan.Frame] = []
var foliage: Array[Transform3D] = []
var leaves := PackedColorArray()
const Flora := preload("res://scripts/world/ring/flora.gd")
const TowerTrim := preload("res://scripts/world/view/tower_trim.gd")
const ParkView := preload("res://scripts/world/view/park_view.gd")
const Stand := preload("res://scripts/world/view/forest_stand.gd")
const Scrub := preload("res://scripts/world/view/scrub.gd")
const Bits := preload("res://scripts/world/view/close_bits.gd")
const Bombed := preload("res://scripts/world/view/bomb_pit_view.gd")
const Pocked := preload("res://scripts/world/view/pocked_deck.gd")
const UP := Vector3.UP
var region: Rect2
var surfaces_material := ShaderMaterial.new()
var foliage_material: ShaderMaterial
var ground_material := ShaderMaterial.new()
var coats := {} # By shader. The stage hands all its bays the same ones.
var solids := StaticBody3D.new()
var geometry: Array[Transform3D] = []
var colors := PackedColorArray()
var lit: Array[Transform3D] = []
var lights := PackedColorArray()
enum Finish { STONE, STEEL, ROAD, WINDOW, PAINT, SHUTTER, PIPE, DRUM, FACADE, WING, OXIDIZED, PANE }
const LOCAL_DETAIL := 16 # Extra geometry absent from the merged skyline.
const CLOSE_DETAIL := 32 # Absent from the middle distance as well.
var lamps := PackedVector3Array()
var speakers := PackedVector3Array()
var surfaces := PackedColorArray()
var fittings: StaticBody3D # On the small buildings of a NEAR bay.
var _kept := false
var street # Streets and small houses of a NEAR storey, a part of their own.
var doors := {} # Of it: houses that can be entered, with what hides their rooms.
var opened := {} # Those that stand open, by house.
var _begun: Dwelling # The one that is being built, still behind its walls.
enum Visit { NONE, WORK, DONE }
var visit := Visit.NONE # What the last change of a bay did to a house, if it was one.
var _boxes: MultiMeshInstance3D
var _outlines := {} # Surfaces that stay in the distance, while the streets are drawn.
var _looked := Vector3.INF
const LOOK := Lod.INDOORS+12. # To the middle of a house that may be in reach.
var _host # The storey that such a part belongs to.
const SHAPES := 64 # A body with thousands of them takes long to free.
var boxes := 0
var _body: StaticBody3D # Takes the next ones.
var weather := Color(0,0,0,0)
var powered := false
var present := false
var road_count := 0
var bridge_count := 0
var buildings := 0
var layout: Routes
var occupied := {}
var roof := 0.


enum Detail { NEAR, MID, FAR }
var detail := Detail.NEAR
const SHELL := -1 # Level of a bay that shows all of its storeys as from afar.
var level: int
var layers := {}
var deck_outlines: Dictionary[int,PackedVector2Array] = {}
var column: Vector2i
var layer_changes := 0
var tree_count := 0
var stand: Stand
var _growing := false
const Boulevard := preload("res://scripts/world/view/boulevard_lights.gd")
var boulevard: Boulevard # Lamps of the arterial streets of a storey.
var _stations: Boulevard.Receiving
var _heads := PackedVector3Array()


## Lights the main streets of the storeys their substation feeds.
func power(stations: Boulevard.Receiving) -> void:
	_stations = stations
	for layer in layers.values():
		if layer.street and layer.street.boulevard: layer.street.boulevard.follow(stations)


func street_lamps() -> PackedVector3Array:
	var found := PackedVector3Array()
	for layer in layers.values():
		if layer.street and layer.street.boulevard and layer.street.boulevard.visible: found.append_array(layer.street.boulevard.heads)
	return found


const Carpet := preload("res://scripts/world/view/road_carpet.gd")
var _carpet: Carpet


# `eye` is the height of the traveller, if the other storeys shall be as detailed
# as seen from there. May wait for old streets, so only for the builder thread.
func build_patch(history: Space.History, patch: Deck.Ground, net: Routes, evolved: bool, elevation: int, eye := NAN) -> void:
	level = elevation
	region = patch.region
	present = evolved
	solids.collision_layer = 3 # Traveller, spring arm and fabric ground probes.
	add_child(solids)
	var land := MeshInstance3D.new()
	land.mesh = patch.mesh
	land.position = patch.position
	land.material_override = ground_material
	add_child(land)
	Deck.Ground.RoadSurface.patch(land,patch.terrain.routes,region)
	_carpet = Carpet.new(patch.terrain.roads(history.city.plan.volume),patch.terrain,region)
	var paving: MeshInstance3D
	if not _carpet.vertices.is_empty():
		paving = MeshInstance3D.new()
		paving.mesh = _carpet.mesh()
		paving.position = patch.position
		paving.material_override = ground_material
		add_child(paving)
		Deck.Ground.RoadSurface.patch(paving,patch.terrain.routes,region)
		paving.set_instance_shader_parameter("carpet",1.)
	var volume := history.city.plan.volume
	column = Vector2i(region.position)/Volume.BAY
	var cell := volume.cell_at(column.x,column.y)
	var ceiling := cell.terrain
	for y in cell.floors:
		if not present or not history.fallen.has(Vector3i(column.x,y,column.y)): ceiling = y
	land.set_instance_shader_parameter("bay_origin",Vector3(region.position.x,ceiling,region.position.y))
	if paving: paving.set_instance_shader_parameter("bay_origin",Vector3(region.position.x,ceiling,region.position.y))
	if patch.scarred:
		land.set_instance_shader_parameter("war",1.)
		if paving: paving.set_instance_shader_parameter("verge_heat",patch.terrain.warmth(column))
		_snags(patch.terrain)
	_forest(patch.terrain,volume,cell)
	var trial := volume.data.land
	var bare := trial!=null and trial.barren(volume.x-Volume.HALF+int(region.position.x)+128,volume.z-Volume.HALF+int(region.position.y)+128)>.5
	if detail==Detail.NEAR and cell.floors.is_empty() and not bare:
		add_child(preload("res://scripts/world/view/meadow.gd").new(patch.terrain,region,cell.environment))
	_roadside(patch.terrain)
	_industry(patch.terrain,volume)
	_factory(volume)
	_ruins(patch.terrain)
	if detail==Detail.NEAR:
		for lot in volume.factories.lots:
			if lot.airport is ReceivingHall.Station and column==lot.cell+Vector2i.ONE and not (present and history.fallen.has(Vector3i(column.x,int(lot.y),column.y))):
				receiving = ReceivingHall.new(lot.airport)
				add_child(receiving)
	if volume.cores.has(column):
		var ramp: Volume.Ramp = history.city.ramps.get(column)
		var fallen: Dictionary = history.fallen if present else {}
		var stops: Array[Vector3i] = []
		if ramp: stops = ramp.active(history.city,fallen)
		var shell := Supports.new()
		var trunk := history.city.sewer.trunks[column]
		var cut: float = history.cores.get(column,INF) if present else INF
		shell.core(volume.cores[column],fallen,ramp,stops,history.networks if present else history.city.built_networks,detail!=Detail.FAR,cut)
		if detail!=Detail.FAR and cut<INF:
			var works := CoreWorks.Works.new(volume,trunk,fallen,present)
			works.behead(cut)
			CoreWorks.furnish(self,works,detail==Detail.NEAR)
		elif detail!=Detail.FAR:
			var sewer := Sewers.new(trunk,shell.access,detail==Detail.NEAR,fallen)
			sewer.open_gallery(shell)
			sewer.install(self,solids,fallen)
			CoreWorks.furnish(self,CoreWorks.Works.new(volume,trunk,fallen,present),detail==Detail.NEAR)
		_supports(shell)
		if detail==Detail.NEAR and cut==INF and Boulevard.Plan.main(volume.factories.supplies(column)):
			var post := volume.cores[column]
			for p in Boulevard.Plan.column(post):
				var n := Vector3(p.x-post.center.x,0.,p.z-post.center.z).normalized()
				_box(p-n*.95,Vector3(2.4,.9,1.3),"414449",false,false,Basis.looking_at(-n,UP),Finish.STEEL)
		if detail==Detail.NEAR and shell.access.levels.size()>1:
			service_lift = CoreLift.new()
			add_child(service_lift)
			service_lift.setup(shell.access,self)
		if present:
			var torn := Remains.new(volume)
			torn.around_core(volume.cores[column],fallen,cut)
			_remains(torn)
		if not stops.is_empty():
			var road := preload("res://scripts/world/view/ramp_surface.gd").new(ramp,stops,detail==Detail.NEAR)
			road.install(self,solids)
			for beam in ramp.supports(stops): _member(beam,"71675c",Finish.STEEL)
			if detail!=Detail.FAR:
				var levels := PackedStringArray()
				for stop in stops:
					levels.append(str(stop.y))
					var branch := ramp.arms[stop]
					_ramp_sign(branch[0]+(branch[1]-branch[0]).normalized()*14.6,branch[1]-branch[0],"Y  %d m"%stop.y)
				_ramp_sign(ramp.start.lerp(ramp.path[0],.52),ramp.path[0]-ramp.start,"↑  "+" / ".join(levels)+" m")
	if detail==Detail.NEAR:
		var terrain: ConcavePolygonShape3D
		if patch.scarred:
			terrain = ConcavePolygonShape3D.new()
			var faces := patch.faces
			patch.terrain.Ponds.shallow(patch.terrain.lakes(column),faces,Vector2(land.position.x,land.position.z))
			terrain.set_faces(faces)
		else: terrain = land.mesh.create_trimesh_shape()
		terrain.backface_collision = true
		var ground := CollisionShape3D.new()
		ground.shape = terrain
		# Says what it is as well, or the sides of a crater would be stairs.
		var earth := shelf(solids)
		earth.set_meta(&"surface",&"soil")
		earth.position = land.position
		earth.add_child(ground)
		if paving:
			var solid := CollisionShape3D.new()
			solid.shape = _carpet.shape()
			solid.position = land.position
			solids.add_child(solid)
	if volume.wall_x>=region.position.x and volume.wall_x<=region.end.x:
		_box(Vector3(volume.wall_x,patch.low+1100.,region.get_center().y),
			Vector3(3,2400,region.size.y),"6c7779",true)
	if present:
		var heap := Remains.new(volume)
		heap.close = detail==Detail.NEAR
		heap.snapped_posts = history.stumps
		heap.on_ground(column,history.rubble,func(p: Vector2) -> float: return patch.terrain.height(p.x,p.y))
		_remains(heap)
	var form: Terrace
	var plates := Section.Batch.new()
	var metro := history.city.viaducts.metro
	var slabs := {}
	for piece in volume.pieces:
		var r := piece.box
		var mid := r.get_center()
		if piece.kind in [Volume.SECONDARY,Volume.PRIMARY]:
			# Each corner belongs to the bay starting there, even across plan seams.
			if not region.has_point(Vector2(mid.x,mid.z)): continue
			# Columns span multiple levels. Do not inherit the last deck's vegetation.
			_weather(null)
			var corner := Vector2i((Vector2(mid.x,mid.z)/Volume.BAY).round())
			var damage: Column.Damage = history.columns[corner] if present else null
			var gate = Gate.over(volume,corner,piece)
			_column(gate.post if gate else piece,damage)
			if gate and not (damage and damage.cut<gate.post.box.position.y+30.):
				for part: Transform3D in gate.boxes: _box(part.origin,part.basis.get_scale().abs(),Supports.CONCRETE,true,false,part.basis.orthonormalized())
			if damage and not damage.lost.is_empty():
				var torn := Remains.new(volume)
				torn.around(piece,corner,damage)
				_remains(torn)
			var elevator := Supports.new()
			var shaft: float = damage.cut if damage else INF
			# A lift ends below the soil of a park.
			if ParkView.Site.buries(volume,corner,piece.stops[-1]): shaft = minf(shaft,piece.stops[-1]-Volume.UNDERSIDE+16.)
			elevator.lift(gate.hoist if gate else piece,detail!=Detail.FAR,history.fallen if present else {},shaft)
			_supports(elevator)
			continue
		if not region.has_point(Vector2(mid.x,mid.z)): continue
		var y := roundi(r.end.y)+(0 if piece.kind==Volume.DECK else int(Volume.DECK_DEPTH))
		var key := Vector3i(int(mid.x)/Volume.BAY,y,int(mid.z)/Volume.BAY)
		if present and history.fallen.has(key): continue
		_weather(history.decks.get(key))
		# Girders lie between the two skins of the box deck.
		if piece.kind==Volume.DECK:
			var park := history.city.plan.parcels[key].kind==Space.History.Plan.NATURE
			form = Terrace.new(history.city,key,history if present else null)
			var meadow := park and (not present or form.growth>.48) or present and history.strikes!=null and form.growth>.48
			for hole in form.openings: hole.build()
			slabs[y] = form.plan
			if form.basin>=0:
				_section(history,key,form,plates,Color(Color("687474"),weather.a),[])
				Perimeter.draw(self,history.city,key,form)
				if detail==Detail.NEAR: deck_outlines[y] = form.plan
				ParkView.new(self,form.basin,key,volume,plates)
				continue
			var cuts: Array[Rect2] = []
			if detail!=Detail.FAR: cuts = metro.holes(key)
			if present and detail!=Detail.FAR:
				var breaks := StreetPlan.Breaks.new(history,key)
				cuts.append_array(breaks.holes())
				for pit in breaks.pits: Broken.pit(self,pit)
				cuts.append_array(BackWays.Ways.holes(history,key))
				BackWays.pits(self,history,key)
			_section(history,key,form,plates,Color(Color("778c59" if meadow else "687474"),weather.a),cuts)
			for pit in form.pits:
				Bombed.shell(plates,pit,key.y,weather)
				if detail!=Detail.FAR: Scrub.climbers(self,Bombed.furnish(self,pit,key.y),detail==Detail.NEAR)
			for hole in form.openings:
				_opening(hole)
				if detail!=Detail.FAR: Sewers.cross(self,history.city.sewer,key,hole)
			Perimeter.draw(self,history.city,key,form)
			if present: Sewers.leak(self,history.city.sewer,key,history.fallen,volume)
			if detail==Detail.NEAR:
				# Keep the same cutouts and broken edges for the traveller's address.
				deck_outlines[y] = form.plan
				for steel in form.bars:
					_box(steel.origin,steel.basis.get_scale(),"643f2b",false,false,steel.basis.orthonormalized(),Finish.STEEL)
			if present and history.decks[key].debris:
				var heap := Remains.new(volume)
				heap.on_deck(history.city,history,key,form)
				_remains(heap)
			_grove(form)
	# The skeleton between decks that are both gone.
	if present:
		_weather(null)
		var spans := TornFrame.Plan.between(history.city,history,column)
		if detail==Detail.FAR: plates.append_frames(spans,weather)
		else:
			var scraps: Array[Section.Plan.Piece] = []
			for frame in spans: TornFrame.Plan.litter(frame,scraps,detail==Detail.NEAR)
			Section.place(self,scraps)
			_reach_out(spans)
	if not plates.vertices.is_empty():
		var skin := MeshInstance3D.new()
		skin.mesh = plates.build()
		skin.material_override = surfaces_material
		add_child(skin)
		if detail==Detail.NEAR:
			var solid := CollisionShape3D.new()
			solid.shape = skin.mesh.create_trimesh_shape()
			solids.add_child(solid)
	for part in Viaduct.new(history.city.viaducts,column,present,detail!=Detail.FAR).parts:
		_box(part.t.origin,part.t.basis.get_scale().abs(),part.ink,part.solid,false,part.t.basis.orthonormalized(),part.finish,part.facade)
	Metro.new(metro,column,present,detail,slabs,func(a: Vector3,b: Vector3,width: float,high: float,ink: String,finish: int,solid: bool) -> void:
		_box((a+b)*.5,Vector3(width,high,a.distance_to(b)),ink,solid,finish<0,Basis.looking_at(b-a,UP if absf((b-a).normalized().y)<.999 else Vector3.RIGHT),maxi(0,finish)))
	if detail==Detail.NEAR: Metro.furnish(self,metro,column,present)
	for part in Trunk.new(volume,column,present,detail).parts:
		_box(part.t.origin,part.t.basis.get_scale().abs(),part.ink,part.solid,part.finish==Trunk.GLOW,part.t.basis.orthonormalized(),maxi(0,part.finish))
	if present and detail!=Detail.FAR: Closure.draw(self,history.city.viaducts,volume.trunks,region)
	TornFrame.hang(self,torn)
	torn.clear()
	_batch(geometry,colors,false)
	_batch(lit,lights,true)
	_finish_fittings()
	_leaves()
	var tiers := storeys(history,column,level,detail,present,eye)
	for y: int in tiers:
		var key := Vector3i(column.x,y,column.y)
		var route := net if y==level else null
		if not route and tiers[y]!=Detail.FAR: route = Routes.new(Space.new(history,key))
		_replace_layer(history,key,tiers[y],route)


# How a new bay draws its storeys. Without a height only `at` is drawn in full.
static func storeys(history: Space.History, cell: Vector2i, at: int, bay: Detail, evolved: bool, eye: float) -> Dictionary[int,Detail]:
	var tiers: Dictionary[int,Detail] = {}
	for y in history.city.plan.volume.cell_at(cell.x,cell.y).floors:
		var key := Vector3i(cell.x,y,cell.y)
		if evolved and history.fallen.has(key): continue
		tiers[y] = bay if y==at else Detail.FAR
		if y!=at and is_finite(eye): tiers[y] = _tier(bay,y,top_of(history.city,key),eye,Detail.FAR)
	return tiers


# How a storey is drawn from a height, `old` until now. A tall crown must
# retain collision all the way to its upper floors.
static func _tier(bay: Detail, y: int, top: float, eye: float, old: Detail) -> Detail:
	var d := absf(eye-clampf(eye,y+Lod.LAYER_FOOT,maxf(y+Lod.LAYER_FOOT,top)))
	if bay==Detail.NEAR and d<Lod.LAYER_NEAR+(Lod.LAYER_NEAR_SLACK if old==Detail.NEAR else 0.): return Detail.NEAR
	return Detail.MID if d<Lod.LAYER_MID+(Lod.LAYER_MID_SLACK if old!=Detail.FAR else 0.) else Detail.FAR


# What `roof` will be, before anything is drawn. Cranes and masts on a cut plate
# are left out, as finding them means planning the whole plate.
static func top_of(city: Space.City, key: Vector3i) -> float:
	var top := 0.
	for site: Space.City.Site in city.sites_at.get(key,[]): top = maxf(top,site.bounds.end.y)
	if city.special.has(key): top = maxf(top,key.y+40.)
	if city.quarantine.faces.has(key): top = maxf(top,key.y+26.)
	var airport := city.plan.volume.factories.airport(key)
	if airport: top = maxf(top,key.y+airport.height)
	return top


func _leaves() -> void:
	if foliage.is_empty(): return
	var leaf := SphereMesh.new()
	leaf.radial_segments = 7
	leaf.rings = 4
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = leaf
	batch.instance_count = foliage.size()
	for i in foliage.size():
		batch.set_instance_transform(i,foliage[i])
		batch.set_instance_color(i,leaves[i])
	var grove := MultiMeshInstance3D.new()
	grove.multimesh = batch
	# Standalone asset previews do not have a streamed city or a roof atlas.
	if not foliage_material:
		foliage_material = ShaderMaterial.new()
		foliage_material.shader = preload("res://shaders/viewer/terrace_foliage.gdshader")
	grove.material_override = foliage_material
	add_child(grove)
	foliage.clear()
	leaves.clear()


# Frames of all storeys are drawn together, once the bay is complete.
func _reach_out(frames: Array[TornFrame.Plan.Frame]) -> void:
	for frame in frames: frame.wear = weather
	torn.append_array(frames)


# The deck itself. From close by, its cut sides open into the rooms inside.
func _section(history: Space.History, key: Vector3i, form: Terrace, plates: Section.Batch, tint: Color, cuts: Array[Rect2]) -> void:
	var volume := history.city.plan.volume
	var stress := history.decks[key].stress if present else 0.
	var rings: Array[PackedVector2Array] = []
	for pit in form.pits: rings.append(pit.ring)
	if detail==Detail.FAR:
		plates.append(form,tint,weather,cuts,{},rings)
		plates.append_bands(Section.Plan.bands(history.city,key,form),weather)
		plates.append_patches(Soffit.patches(volume,key,form,stress),key,weather)
		plates.append_frames(TornFrame.Plan.plan(history.city,key,form),weather)
		return
	var section := Section.Plan.new(history.city,key,form,detail==Detail.NEAR,not present)
	Soffit.add(section,volume,key,form,stress)
	var first := plates.vertices.size()
	var frames := TornFrame.Plan.plan(history.city,key,form)
	for frame in frames: TornFrame.Plan.litter(frame,section.parts,detail==Detail.NEAR)
	plates.append(form,tint,weather,cuts,section.dropped,rings)
	plates.append_section(section,tint,weather)
	# Every bay has walls all round, also where trains run on into the next.
	plates.bore(first,history.city.viaducts.metro.bores(key,form.plan,present),Metro.Metro.HALF+.3,-.3,Metro.Metro.TALL+.2)
	# These stuck out of the solid face that is gone.
	if section.runs.any(func(run): return run.torn): form.bars.clear()
	Section.furnish(self,section)
	_reach_out(frames)


func _opening(hole: Terrace.Truss) -> void:
	var tubes: Array[Transform3D] = []
	var inks := PackedColorArray()
	for part in hole.parts:
		if detail==Detail.FAR and not part.coarse: continue
		if part.finish>=0:
			_box(part.t.origin,part.t.basis.get_scale().abs(),part.ink,part.solid,false,part.t.basis.orthonormalized(),part.finish)
			continue
		tubes.append(part.t*Transform3D(Basis(Vector3.RIGHT,PI*.5),Vector3.ZERO))
		inks.append(Color(part.ink))
	_tubes(tubes,inks)
	if detail==Detail.FAR: return
	for lamp in hole.lights: _box(lamp.origin,lamp.basis.get_scale().abs(),"ffd9a0",false,true,lamp.basis.orthonormalized())


func _column(post: Volume.Member,damage: Column.Damage = null) -> void:
	var form := Column.new(post,detail!=Detail.FAR,damage,false,0,detail==Detail.NEAR)
	var ink := Color(Color(Supports.CONCRETE if post.kind==Volume.PRIMARY else "898d8b"),weather.a)
	var inks := PackedColorArray()
	inks.resize(form.vertices.size())
	for i in form.vertices.size(): inks[i] = form.tint(i,ink)
	_solid_mesh(form,inks)
	_steel(form.bars,Column.RUST)
	if detail==Detail.NEAR: _steel(form.cracks,Column.CRACK)


# Torn slabs and rubble are walkable ground wherever a deck used to be.
func _remains(form: Remains) -> void:
	if form.vertices.is_empty(): return
	var inks := PackedColorArray()
	inks.resize(form.vertices.size())
	for i in inks.size(): inks[i] = Color(form.tint(i),weather.a)
	_solid_mesh(form,inks)
	_reach_out(form.frames)
	for t in form.webs: _box(t.origin,t.basis.get_scale().abs(),Section.Plan.INNER,true,false,t.basis.orthonormalized())
	Section.pipes(self,form.mains)
	_steel(form.bars,Remains.RUST)


func _steel(rods: Array[Transform3D],ink: String) -> void:
	if detail==Detail.FAR and rods.size()>60: return
	for t in rods: _box(t.origin,t.basis.get_scale().abs(),ink,false,false,t.basis.orthonormalized(),Finish.STEEL)


func _solid_mesh(form: Remains.Loft,inks: PackedColorArray) -> void:
	var wear := PackedVector2Array()
	wear.resize(form.vertices.size())
	wear.fill(Vector2(2.+weather.g,weather.b))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = form.vertices
	arrays[Mesh.ARRAY_NORMAL] = form.normals
	arrays[Mesh.ARRAY_COLOR] = inks
	arrays[Mesh.ARRAY_TEX_UV] = form.uv
	arrays[Mesh.ARRAY_TEX_UV2] = wear
	arrays[Mesh.ARRAY_INDEX] = form.indices
	var skin := MeshInstance3D.new()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	skin.mesh = mesh
	skin.material_override = surfaces_material
	add_child(skin)
	if detail!=Detail.NEAR: return
	var solid := CollisionShape3D.new()
	solid.shape = mesh.create_trimesh_shape()
	solids.add_child(solid)


func _supports(frame: Supports) -> void:
	var tubes: Array[Transform3D] = []
	var inks := PackedColorArray()
	for part in frame.parts:
		var t := part.t
		var size := t.basis.get_scale()
		if part.tube:
			tubes.append(t)
			inks.append(Color(part.ink))
			if part.solid and detail==Detail.NEAR:
				_collider(t.origin,size,t.basis.orthonormalized())
		else:
			var finish := Finish.STONE
			if part.ink in [Supports.RUST,Supports.RUST_DARK]: finish = Finish.OXIDIZED
			elif part.ink in [Supports.STEEL,Supports.CAR]: finish = Finish.STEEL
			_box(t.origin,size,part.ink,part.solid,false,t.basis.orthonormalized(),finish)
	_tubes(tubes,inks)


func _tubes(tubes: Array[Transform3D],inks: PackedColorArray) -> void:
	if tubes.is_empty(): return
	var pipe := CylinderMesh.new()
	pipe.height = 1.
	pipe.top_radius = .5
	pipe.bottom_radius = .5
	pipe.radial_segments = 16
	pipe.rings = 1
	_batch(tubes,inks,false,pipe)


func _ramp_sign(at: Vector3, travel: Vector3, message: String) -> void:
	var b := Basis.looking_at(travel,UP)
	var p := at+UP*8.3
	for side in [-1,1]:
		_box(at+b.x*7.8*side+UP*4.3,Vector3(.38,9.8,.38),"444e4c",true,false,b,Finish.STEEL)
	_box(p,Vector3(16.2,2.9,.48),"23404a",false,false,b,Finish.PAINT)
	_box(p-UP*1.36,Vector3(16.3,.19,.52),"dea450",false,false,b,Finish.PAINT)
	var label := Label3D.new()
	label.text = message
	label.font_size = 96
	label.pixel_size = minf(.018,14./label.font.get_string_size(message,HORIZONTAL_ALIGNMENT_LEFT,-1,96).x) if label.font else .013
	label.outline_size = 3
	label.modulate = Color("f0e8ce")
	label.double_sided = false
	label.transform = Transform3D(b,p+b.z*.28)
	add_child(label)


func _industry(terrain: Deck.Ground.Terrain,volume: Volume) -> void:
	for plant in terrain.routes.works.sewage.plants:
		for run in plant.conduits:
			if run.cell==column: _works(SewageWorks.conduit(run,detail!=Detail.FAR))
	for yard in volume.yards():
		if yard.cell!=column: continue
		var pos := column*256+Vector2i(152,152)
		_works(Industry.new(yard,terrain.height(pos.x,pos.y),present,detail!=Detail.FAR).parts)
		break


func _works(parts: Array[Industry.Part],worn := Color(-1,0,0)) -> void:
	var drums: Array[Transform3D] = []
	var paint := PackedColorArray()
	var old := weather
	weather = Color(0,.32,.76,.13) if present else Color(0,.13,.12,0)
	if worn.r>=0.: weather = worn
	for part in parts:
		var t := part.frame
		if not part.round_body:
			_box(t.origin,part.size,part.ink,part.solid,false,t.basis,part.finish)
			continue
		drums.append(t.scaled_local(part.size))
		paint.append(Color(part.ink))
		if part.solid and detail==Detail.NEAR:
			var shape := CylinderShape3D.new()
			shape.radius = part.size.x*.5
			shape.height = part.size.y
			var collider := CollisionShape3D.new()
			collider.shape = shape
			collider.transform = t
			solids.add_child(collider)
	if not drums.is_empty():
		var vessel := CylinderMesh.new()
		vessel.height = 1.
		vessel.top_radius = .5
		vessel.bottom_radius = .5
		vessel.radial_segments = 32 if detail==Detail.NEAR else 16
		vessel.rings = 1
		_batch(drums,paint,false,vessel)
	weather = old


func _factory(volume: Volume) -> void:
	for lot in volume.factories.lots:
		var parts: Array = lot.pieces.get(column,[])
		if not parts.is_empty(): factory_parts(parts,Color(0,.5,.95,.72) if lot.burnt and present else Color(-1,0,0,0))
	if detail==Detail.FAR: return
	for lot in volume.factories.lots:
		for lamp in lot.lamps:
			if Vector2i((Vector2(lamp.origin.x,lamp.origin.z)/Volume.BAY).floor())==column:
				_box(lamp.origin,lamp.basis.get_scale().abs(),"ffd9a0",false,true,lamp.basis.orthonormalized())


# Towns that an old front went over. Nothing in them is lit, painted or glazed.
func _ruins(terrain: Deck.Ground.Terrain) -> void:
	if not terrain.field or not present: return
	const Ruins := Deck.Ground.Terrain.Ruins
	var ground := func(p: Vector2) -> float: return terrain.height(p.x,p.y)
	var parts := []
	var green: Array[Transform3D] = []
	for r: Ruins.Ruin in terrain.ruins(column):
		var ruin := Ruins.new(r,ground,detail==Detail.NEAR)
		parts.append_array(ruin.parts)
		green.append_array(ruin.green)
	if detail!=Detail.FAR: Scrub.climbers(self,green,detail==Detail.NEAR)
	if detail!=Detail.FAR:
		for s: Ruins.Slab in terrain.paving(column):
			var slab := Ruins.lay(s,ground)
			# Those over a crater fell in and are gone.
			if slab.t.basis.y.normalized().y<.985: continue
			parts.append(slab)
			if s.id%23==0: parts.append_array(Ruins.hulk(s,ground))
	_ruin_parts(parts)


# What the bombs left of houses on a deck.
func _wrecks(list: Array,y: float) -> void:
	const Ruins := Deck.Ground.Terrain.Ruins
	if list.is_empty(): return
	var parts := []
	var green: Array[Transform3D] = []
	for r: Ruins.Ruin in list:
		var ruin := Ruins.new(r,func(_p: Vector2) -> float: return y,detail==Detail.NEAR)
		parts.append_array(ruin.parts)
		green.append_array(ruin.green)
	if detail!=Detail.FAR: Scrub.climbers(self,green,detail==Detail.NEAR)
	_ruin_parts(parts)


func _ruin_parts(parts: Array) -> void:
	const WORN := Color(0,.42,.85,.8)
	factory_parts(parts.filter(func(part) -> bool: return not part.fine),WORN)
	if detail!=Detail.NEAR: return
	var frames: Array[Transform3D] = []
	var inks := PackedColorArray()
	var wear := PackedColorArray()
	for part in parts:
		if not part.fine: continue
		frames.append(part.t)
		inks.append(Color(part.ink))
		wear.append(Color(part.finish,WORN.g,WORN.b,WORN.a))
	Bits.scatter(self,frames,inks,wear,surfaces_material)


func factory_parts(parts: Array, worn := Color(-1,0,0,0)) -> void:
	var old := weather
	weather = Color(0,.3,.55,.05) if present else Color(0,.12,.1,0)
	if worn.r>=0.: weather = worn
	var drums: Array[Transform3D] = []
	var paint := PackedColorArray()
	for part in parts:
		if detail==Detail.FAR and not part.coarse: continue
		if not part.drum:
			_box(part.t.origin,part.t.basis.get_scale().abs(),part.ink,part.solid,false,part.t.basis.orthonormalized(),part.finish)
			continue
		drums.append(part.t)
		paint.append(Color(part.ink))
		if part.solid and detail==Detail.NEAR:
			var shape := CylinderShape3D.new()
			shape.radius = part.t.basis.x.length()*.5
			shape.height = part.t.basis.y.length()
			var collider := CollisionShape3D.new()
			collider.shape = shape
			collider.transform = part.t.orthonormalized()
			solids.add_child(collider)
	_tubes(drums,paint)
	weather = old


func _roadside(terrain: Deck.Ground.Terrain) -> void:
	var network := terrain.routes
	for house in network.houses:
		if not region.has_point(house.point): continue
		var y := terrain.height(house.point.x,house.point.y)
		if y<2.: continue
		roadside_house(house,y)
	for post in _carpet.posts:
		var p: Vector2 = post[0]
		if Volume.Routes.distance_sq(p,network.works.lines)<144.: continue
		var h := terrain.road_height(p.x,p.y)
		if h<5.: continue
		var foot := Vector3(p.x,h,p.y)
		var axis := Basis.looking_at(Vector3(post[1].x,0,post[1].y).cross(UP),UP)
		if post[2]:
			_box(foot+UP*5.,Vector3(.38,10.6,.38),"484e4a",true,false,axis,Finish.STEEL)
			var lean := Vector3(post[1].x,0,post[1].y)
			_span(foot+UP*10.,foot+UP*10.+lean*4.,.5,.3,"8d8779",false,Finish.STEEL)
		elif detail==Detail.NEAR:
			_box(foot+UP*.43,Vector3(.36,1.4,.38),"b3a78f",true,false,axis)
			_box(foot+UP*.88,Vector3(.38,.24,.41),"c27732",false,false,axis,Finish.PAINT)


func roadside_house(house: Volume.Routes.House, y: float) -> void:
	var pos := Vector3(house.point.x,y,house.point.y)
	var b := house.basis
	var s := house.size
	_box(pos+UP*(s.y*.5-1.),s+UP*2.,Space.City.FACADE[house.style],true,false,b,Finish.FACADE,Facade.house(s,2.))
	var roof: String = Volume.Routes.ROOFS[house.style]
	# The house looks along -Z of its own frame.
	var front := b*Basis(UP,PI)
	StreetView.Trim.draw(self,pos,front,StreetView.Trim.house_bodies(s,Space.City.FACADE[house.style],roof,house.style,house.tower),true)
	if detail!=Detail.NEAR: return
	fit(StreetView.Trim.house.bind(pos,front,s,Facade.house(s),house.style,roof,house.tower))


func _member(t: Transform3D, ink: String, finish: int) -> void:
	_box(t.origin,t.basis.get_scale().abs(),ink,true,false,t.basis.orthonormalized(),finish)


func _crown(crown: Transform3D) -> void:
	foliage.append(crown)
	leaves.append(Color("#3f5533"))
	if detail==Detail.FAR: return
	for i in (9 if detail==Detail.NEAR else 3):
		var a := i*2.4
		var size := .5+.14*cos(a)
		var offset := Vector3(cos(a)*.41,sin(1.8*a)*.26,sin(a)*.41)
		foliage.append(crown*Transform3D(Basis.from_scale(Vector3(size,size*.81,size)),offset))
		leaves.append(Color("#526c3b").lightened(maxf(0.,offset.y)*.47))


# Dead trunks that the fighting left on open ground, snapped or leaning.
# Rain in the craters. Middle distance is as far as the smaller ones show.
func _ponds(terrain: Deck.Ground.Terrain) -> void:
	const Ponds := Deck.Ground.Terrain.Ponds
	var v := PackedVector3Array()
	var ink := PackedColorArray()
	var index := PackedInt32Array()
	ponds = terrain.ponds(column)
	for pond in ponds:
		if detail==Detail.FAR and pond.kind<Deck.Ground.Terrain.Field.BUSTER: continue
		Ponds.lay(pond,terrain,column,v,ink,index)
	if index.is_empty(): return
	var up := PackedVector3Array()
	up.resize(v.size())
	up.fill(UP)
	var uv := PackedVector2Array()
	uv.resize(v.size())
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = v
	arrays[Mesh.ARRAY_NORMAL] = up
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = ink
	arrays[Mesh.ARRAY_INDEX] = index
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var node := MeshInstance3D.new()
	node.mesh = made
	node.material_override = ParkView.water()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func _snags(terrain: Deck.Ground.Terrain) -> void:
	_ponds(terrain)
	if detail==Detail.FAR: return
	add_child(Scrub.new(terrain,column,detail==Detail.NEAR))
	for tree in terrain.snags(column):
		var foot := Vector3(tree.x,terrain.height(tree.x,tree.z),tree.z)
		if foot.y<2.: continue
		var roll := fposmod(tree.x*.37+tree.z*.61,1.)
		var lean := Vector3(sin(tree.x),0.,cos(tree.z*1.3))*(.1+.4*roll*roll)
		var up := (UP+lean).normalized()
		var girth := .2+.045*tree.y
		var ink: String = ["a89a86","b8ab97","8f8372"][int(roll*2.99)]
		var knee := foot+up*tree.y*.4
		var neck := knee+(up+lean*.5).normalized()*tree.y*.32
		_limb(foot-up*.7,knee,girth,ink,true)
		_limb(knee-up*.1,neck,girth*.78,ink,true)
		_limb(neck-up*.1,neck+(up-lean*.6).normalized()*tree.y*.28,girth*.5,ink)
		if detail!=Detail.NEAR or tree.y<3.: continue
		for k in 2:
			var from := foot+up*tree.y*(.55+.22*k)
			var out := Vector3(sin(tree.x*3.+k*2.4),.55,cos(tree.x*3.+k*2.4)).normalized()
			_limb(from,from+out*(.5+.9*fposmod(roll*7.+k*.4,1.)),girth*.34,ink)


func _limb(a: Vector3, b: Vector3, width: float, ink: String, solid := false) -> void:
	_box((a+b)*.5,Vector3(width,width,a.distance_to(b)),ink,solid,false,Basis.looking_at(b-a,Vector3.RIGHT),Finish.STONE)


# Trees come from a worker. Only a near bay waits for them, as they collide.
func _forest(terrain: Deck.Ground.Terrain, volume: Volume, cell: Volume.Cell) -> void:
	# The skyline draws every tree this far away.
	if detail==Detail.FAR: return
	if not stand: stand = Stand.new(terrain,volume,cell)
	if detail==Detail.MID and not stand.ready():
		_growing = true
		return
	stand.finish()
	_plant()


func _plant() -> void:
	tree_count = stand.count
	stand.draw(self,detail==Detail.NEAR)
	if detail!=Detail.NEAR or not stand.shape(): return
	var collider := CollisionShape3D.new()
	collider.shape = stand.shape()
	solids.add_child(collider)


func _ready() -> void:
	set_process(detail==Detail.MID and stand!=null)


func _process(_delta: float) -> void:
	if not stand.ready(): return
	if _growing:
		_growing = false
		_plant()
		return
	if level!=SHELL: stand.shape() # A shell is gone before anybody walks there.
	set_process(false)


func _grove(form: Terrace) -> void:
	for stem in form.trunks: _member(stem,"544238",Finish.STONE)
	for crown in form.crowns: _crown(crown)
	for vine in form.vines:
		# A low mass at the root, then separate strands with visible gaps.
		var w := vine.basis.x.length()
		var lip := vine.origin+vine.basis.y*.45-Vector3.UP*1.5
		foliage.append(Transform3D(Basis.from_scale(Vector3(w,w*.44,w)),lip))
		leaves.append(Color("#455d2e"))
		var count := 13 if detail==Detail.NEAR else 4
		for i in count:
			var length := .18+.78*pow(absf(cos(i*1.72)),2.6)
			var offset := Vector3(cos(i*2.4)*.39,.42-length*.5,sin(i*2.4)*.39)
			var width := (.09+.12*sin(i*1.27)*sin(i*1.27)) if detail==Detail.NEAR else .29
			foliage.append(vine*Transform3D(Basis.from_scale(Vector3(width,length,width)),offset))
			leaves.append(Color("#526831" if i%2 else "#344827",.5))


func _nearby(net: Routes, eye: Vector3) -> Dictionary:
	var selected := {}
	if not net or (present and net.deck.record and net.deck.record.broken): return selected
	for i in net.deck.plots.size():
		var plot := net.deck.plots[i]
		var bounds := plot.site.bounds
		var dist := eye.distance_to(eye.clamp(bounds.position,bounds.end))
		if dist>(Lod.INDOORS_KEPT if occupied.has(i) else Lod.INDOORS): continue
		var n := 0
		for j in plot.floors.size():
			if plot.floors[j].y>eye.y: break
			n = j
		var prev: int = occupied.get(i,n)
		selected[i] = prev if absi(n-prev)<=1 else n
	return selected


# Opening rooms rebuilds a storey. Who only passes by leaves them as they are.
func update_layers(history: Space.History, at: Vector3, rooms := true, houses := true) -> bool:
	var eye := at.y
	# Keep the structural slab and ground stable across altitude changes.
	# Upgrade the closest storey before releasing the one just left.
	visit = Visit.NONE
	var near := [] # Streets with houses that may open, after everything else.
	var pick := -1
	var target := Detail.FAR
	var best := INF
	for y: int in layers:
		var d := absf(eye-clampf(eye,y+Lod.LAYER_FOOT,maxf(y+Lod.LAYER_FOOT,layers[y].roof)))
		var old: Detail = layers[y].detail
		var tier := _tier(detail,y,layers[y].roof,eye,old)
		if rooms and tier==old and tier==Detail.NEAR:
			var layer = layers[y]
			var next: Dictionary = layer._nearby(layer.layout,at)
			if next!=layer.occupied:
				_replace_layer(history,Vector3i(column.x,y,column.y),tier,layer.layout,next,true)
				return true
			if layer.street and houses: near.append(layer.street)
		if tier==old or d>=best: continue
		best = d
		pick = y
		target = tier
	var key := Vector3i(column.x,pick,column.y)
	# Workers find the way of the old streets. Until then the storey stays.
	if pick<0 or (target!=Detail.FAR and not history.city.grown.ready(history.city,key)):
		for street in near:
			if not street._visit(at): continue
			visit = Visit.WORK if street._begun else Visit.DONE
			return true
		return false
	var route := Routes.new(Space.new(history,key)) if target!=Detail.FAR else null
	_replace_layer(history,key,target,route,_nearby(route,at) if rooms and target==Detail.NEAR else {})
	return true


## The storey that should be drawn otherwise from there, for somebody who falls
## past: the ones to be landed on first, what lies behind her last. In x its
## level, in y the detail it should have, in z how far off it is. x is -1 if
## there is none.
func due(eye: float) -> Vector3i:
	var result := Vector3i(-1,Detail.FAR,1<<20)
	for y: int in layers:
		var old: Detail = layers[y].detail
		var tier := _tier(detail,y,layers[y].roof,eye,old)
		if tier==old: continue
		var d := int(absf(eye-clampf(eye,y+Lod.LAYER_FOOT,maxf(y+Lod.LAYER_FOOT,layers[y].roof))))
		if tier>old: d += 1<<16
		if tier<result.y or tier==result.y and d<result.z: result = Vector3i(y,tier,d)
	return result


## A storey that is not in place yet. Runs on the builder, and touches nothing in the tree.
static func storey(history: Space.History, key: Vector3i, tier: Detail, part) -> void:
	var route: Routes = Routes.new(Space.new(history,key)) if tier!=Detail.FAR else null
	part.layout = route if tier==Detail.NEAR else null
	part._floor_mesh(history,key,route)


## How many of the storeys that show detail from here do so already, 0 to 1.
func settled(eye: float) -> float:
	var due := 0
	var done := 0
	for layer in layers.values():
		var tier := _tier(detail,layer.level,layer.roof,eye,layer.detail)
		if tier==Detail.FAR and layer.detail==Detail.FAR: continue
		due += 1
		if tier==layer.detail: done += 1
	return float(done)/due if due else 1.


# Finishes other than surfaces_material that stand below the same roofs.
func coat(shader: Shader) -> ShaderMaterial:
	if not coats.has(shader):
		coats[shader] = ShaderMaterial.new()
		coats[shader].shader = shader
	return coats[shader]


func blank(key: Vector3i, tier: Detail) -> Node3D:
	var part = get_script().new()
	part.level = key.y
	part.detail = tier
	part.present = present
	part.surfaces_material = surfaces_material
	part.foliage_material = foliage_material
	part.coats = coats
	part.solids.collision_layer = 3
	part.add_child(part.solids)
	return part


func _replace_layer(history: Space.History, key: Vector3i, tier: Detail, route: Routes, nearby := {}, keep := false) -> void:
	var part = blank(key,tier)
	part.occupied = nearby
	part.layout = route if tier==Detail.NEAR else null
	# Doors opening nearby leave the outside of the other buildings alone.
	if keep and layers[key.y].fittings:
		part.fittings = layers[key.y].fittings
		layers[key.y].remove_child(part.fittings)
		part.add_child(part.fittings)
		part._kept = true
	# So do the streets.
	if keep and layers[key.y].street:
		part.street = layers[key.y].street
		layers[key.y].remove_child(part.street)
		part.add_child(part.street)
		part.street._host = part
	part._floor_mesh(history,key,route)
	part._kept = false
	install(key,part)


## Puts a finished storey in the place of the one that is there.
func install(key: Vector3i, part) -> void:
	if layers.has(key.y):
		var prior: Node3D = layers[key.y]
		remove_child(prior)
		prior.queue_free()
		layer_changes += 1
	add_child(part)
	layers[key.y] = part
	if _stations: power(_stations)
	buildings = 0
	road_count = 0
	bridge_count = 0
	lamps.clear()
	speakers.clear()
	for layer in layers.values():
		buildings += layer.buildings
		road_count += layer.road_count
		bridge_count += layer.bridge_count
		lamps.append_array(layer.lamps)
		speakers.append_array(layer.speakers)


func append_plant(plant: Works, site: Space.City.Site) -> void:
	plant.append(site,detail==Detail.NEAR,detail==Detail.FAR)
	if detail!=Detail.NEAR: _hall(site)
	for i in range(site.main_count,site.parts.size()):
		var wing := site.parts[i]
		_box(wing.get_center(),wing.size,Works.STEEL,detail==Detail.NEAR,false,Basis.IDENTITY,Finish.WING)


func _floor_mesh(history: Space.History, key: Vector3i, net: Routes) -> void:
	_weather(history.decks.get(key))
	for link: AABB in history.city.galleries.get(key,[]):
		_box(link.get_center(),link.size,"a06c4b",true,false,Basis.IDENTITY,Finish.STEEL)
		if detail!=Detail.FAR:
			_box(link.get_center()+UP*2.6,link.size*Vector3(1,0,1)+Vector3(.65,.4,.65),"48575c")
	var plant: Works
	for site: Space.City.Site in history.city.sites_at.get(key,[]):
		if present and history.gutted.has(site):
			_wrecks([history.gutted[site]],float(key.y))
			roof = maxf(roof,site.bounds.end.y)
			continue
		if site.kind==Space.City.WORKS or site.low_rise():
			if not plant: plant = Works.new()
			var from := plant.parts.size()
			append_plant(plant,site)
			TowerTrim.part_from(plant.parts,from,_neighbours(site,net))
		elif detail!=Detail.NEAR:
			roof = maxf(roof,site.bounds.end.y)
			for i in site.parts.size():
				var part := site.parts[i]
				var finish := Finish.WING if i==0 or i>=site.main_count else Finish.FACADE
				_box(part.get_center(),part.size,Space.City.FACADE[site.variant],false,false,Basis.IDENTITY,finish,Facade.block(site,i))
	if plant: _works(plant.parts,weather)
	if detail!=Detail.NEAR:
		for site: Space.City.Site in history.city.sites_at.get(key,[]):
			if present and history.gutted.has(site): continue
			if Facade.USES.has(site.kind) or site.kind in [Space.City.MARKET,Space.City.CIVIC]: _trimmings(site)
	if not (present and history.fallen.has(key)):
		var stress := history.decks[key].stress if present and history.decks.has(key) else 0.
		var slab: Terrace = null
		if present and history.city.special.has(key) and Volume.SIDES.any(func(d: Vector3i) -> bool: return history.fallen.has(key+d)): slab = Terrace.new(history.city,key,history)
		for lot in history.city.special.get(key,[]):
			var wreck: SpecialWorks.Wreck = SpecialWorks.Wreck.of(history,key,slab,lot) if present else null
			_works(SpecialWorks.new(lot,stress,present,detail!=Detail.FAR,wreck).parts,weather)
			roof = maxf(roof,key.y+40.)
		if history.city.quarantine.faces.has(key):
			_works(history.city.quarantine.standing(key,Terrace.new(history.city,key,history if present else null),present,detail==Detail.FAR),weather)
			roof = maxf(roof,key.y+26.)
		var airport := history.city.plan.volume.factories.airport(key)
		if airport:
			_works(airport.standing(Vector2i(key.x,key.z),Terrace.new(history.city,key,history if present else null),detail==Detail.FAR),weather)
			roof = maxf(roof,key.y+airport.height)
	if history.city.plan.volume.is_partial(key) and not (present and history.fallen.has(key)):
		var form := Terrace.new(history.city,key,history if present else null)
		var quarter := Quarter.Quarter.new(history.city,key,form)
		var from := surfaces.size()
		if detail!=Detail.FAR: Quarter.furnish(self,quarter)
		for i in range(from,surfaces.size()): surfaces[i].r += LOCAL_DETAIL
		var lived := detail==Detail.NEAR and net and net.deck.record and not (present and net.deck.record.broken)
		if lived and not street: _pave(history,key,net,history.built_roads.position(key),quarter,form)
		Quarter.draw(self,quarter,lived)
		for lot in quarter.lots: roof = maxf(roof,key.y+lot.size.y)
	if not net:
		# From far above only the carriageways remain legible.
		if not history.city.street_arms.get(key,[]).is_empty():
			var ways: Paving.Graph = Paving.Graph.bay(history.city,key,history.fallen if present else {})
			Paving.far(self,ways,key.y,ways.spurs)
		Square.draw(self,history,key)
	if net and net.deck.record and not (present and net.deck.record.broken):
		var data := net.deck
		_weather(data.record)
		powered = history.networks[Space.Net.POWER].toward.has(data.key)
		var center := history.built_roads.position(data.key)
		if detail==Detail.NEAR:
			if not street: _pave(history,key,net,center)
			infill = street.infill
			road_count = street.road_count
			lamps.append_array(street.lamps)
			speakers.append_array(OldQuarter.speakers(infill))
			for i in data.plots.size():
				_building(data.plots[i],i)
		else: _streets(history,key,net,center)
		var first := surfaces.size()
		for link in net.bridges: _bridge(link)
		for tower in net.towers:
			if present and tower.damaged: continue
			_tower(tower)
		for i in range(first,surfaces.size()): surfaces[i].r += LOCAL_DETAIL
	if detail==Detail.NEAR and present: _overhang(history,key)
	_batch(geometry,colors,false)
	_batch(lit,lights,true)
	_finish_fittings()
	_leaves()


# Where somebody used to look down from the edge.
func _overhang(history: Space.History,key: Vector3i) -> void:
	if history.fallen.has(key) or not history.decks.has(key) or not history.city.plan.parcels.has(key): return
	var form := Terrace.new(history.city,key,history)
	var quarter = Quarter.Quarter.new(history.city,key,form) if history.city.plan.volume.is_partial(key) else null
	var place := Overhangs.of(history,key,form,infill,quarter)
	if place: OverhangView.draw(self,place,float(key.y))


# Up close the streets are a part of their own. A door that opens nearby makes
# the storey anew, and takes them over as they are.
func _pave(history: Space.History, key: Vector3i, net: Routes, center: Vector3, quarter: Quarter.Quarter = null, form: Terrace = null) -> void:
	street = get_script().new()
	street._host = self
	street.layout = net
	street.level = level
	street.column = column
	street.detail = detail
	street.present = present
	street.powered = powered
	street.weather = weather
	street.surfaces_material = surfaces_material
	street.foliage_material = foliage_material
	street.coats = coats
	street.solids.collision_layer = solids.collision_layer
	street.add_child(street.solids)
	var main := history.city.plan.volume.factories.feeding(key)
	if main: street.boulevard = Boulevard.new(main)
	street._streets(history,key,net,center)
	if quarter: Quarter.settle(street,quarter,form)
	if main:
		street.boulevard.lay(street._heads,Boulevard.Kind.HEAD)
		street.add_child(street.boulevard)
	street._boxes = street._batch(street.geometry,street.colors,false)
	street._batch(street.lit,street.lights,true)
	street._leaves()
	add_child(street)


# --- Small houses ---------------------------------------------------------

# Boxes since `from` and a body make way for the rooms of `home`.
func veil(home: StreetPlan.Home, from: int, body: CollisionShape3D = null) -> void:
	var parts: Array = doors.get_or_add(home,[{},[]])
	for i in range(from,geometry.size()): parts[0][i] = geometry[i]
	if body: parts[1].append(body)


# Opens the next house around `at`, or shuts one that was left behind.
func _visit(at: Vector3) -> bool:
	if _begun:
		if not _begun.step(): return true
		var home: StreetPlan.Home = _begun.house
		opened[home] = _begun.take()
		_begun = null
		_clear_way(home,true)
		add_child(opened[home])
		return true
	if doors.is_empty() or at.distance_squared_to(_looked)<1.: return false
	_looked = Vector3.INF # Until there is nothing left to do here.
	var pick: StreetPlan.Home
	var best := Lod.INDOORS
	for home: StreetPlan.Home in doors:
		if at.distance_squared_to(home.frame.origin)>LOOK*LOOK and not opened.has(home): continue
		var d := home.away(at)
		if opened.has(home):
			if d<=Lod.INDOORS_KEPT: continue
			_clear_way(home,false)
			opened[home].queue_free()
			opened.erase(home)
			return true
		if d<best:
			best = d
			pick = home
	if not pick:
		_looked = at
		return false
	_begun = Dwelling.new()
	_begun.begin(self,pick,layout.deck)
	return true


func _clear_way(home: StreetPlan.Home, open: bool) -> void:
	var hidden: Dictionary = doors[home][0]
	for i: int in hidden: _boxes.multimesh.set_instance_transform(i,Transform3D(Basis.from_scale(Vector3.ZERO),hidden[i].origin) if open else hidden[i])
	for body: CollisionShape3D in doors[home][1]: body.disabled = open


## Nodes that can have rooms: the storeys and the houses that stand open. With
## a point on this tile only the houses within `reach` of it.
func indoors(near := Vector3.INF, reach := 0.) -> Array[Node3D]:
	var list: Array[Node3D] = []
	for layer in layers.values():
		list.append(layer)
		if not layer.street: continue
		for home: StreetPlan.Home in layer.street.opened:
			if not near.is_finite() or home.away(near)<=reach: list.append(layer.street.opened[home])
	return list


func _streets(history: Space.History, key: Vector3i, net: Routes, center: Vector3) -> void:
	infill = StreetPlan.new(net,present)
	var first := surfaces.size()
	StreetView.draw(self,infill,detail==Detail.NEAR)
	OldQuarter.draw(self,infill,detail==Detail.NEAR)
	if present: BackWays.draw(self,infill,history,detail==Detail.NEAR)
	_wrecks(infill.wrecks,float(key.y))
	for i in range(first,surfaces.size()): if not _outlines.has(i): surfaces[i].r += LOCAL_DETAIL
	_outlines.clear()
	if infill.ways:
		var ways := infill.ways
		for road in net.deck.roads:
			if not (present and road.broken): _road(center,road.end,_width(history,key,road.direction),ways.clear(road.direction))
		var carpet := Paving.new(key.y,weather)
		var lanes: Paving.Lanes = Paving.Lanes.block(infill.streets,center,infill.halves())
		carpet.gates(lanes.gates)
		carpet.lanes(lanes)
		OldQuarter.pave(carpet,infill,net.deck,detail==Detail.NEAR)
		if infill.breaks: Broken.stubs(carpet,infill)
		carpet.bay(ways,ways.spurs,_lost(history,key,ways))
		if present and history.strikes: Pocked.draw(self,carpet,infill,net.deck)
		if infill.breaks: carpet.cut(infill.breaks.holes(),infill.pits)
		carpet.install(self)
		if infill.breaks: Broken.close(self,infill,history)
	Square.draw(self,history,key)


# Spurs whose first stretch fell with the slab.
func _lost(history: Space.History,key: Vector3i,ways: Paving.Graph) -> Array:
	var gone := []
	if ways.spurs.is_empty(): return gone
	var slab := Terrace.new(history.city,key,history if present else null)
	for spur in history.city.edge_roads.spurs_at[key]:
		if not Perimeter.holds(slab,spur.segments[0]): gone.append(ways.reach[spur.direction])
	return gone


func _weather(record: Space.History.Record) -> void:
	if not record:
		weather = Color(0,0,0,0)
		return
	var s := record.after if present else record.before
	weather = Color(0,clampf(s.rain+s.leak,0.,1.),s.wear,s.green)


# What was drawn since `from` also stands in the skyline, see skyline_quarter.gd.
func outline_from(from: int) -> void:
	for i in range(from,surfaces.size()): _outlines[i] = true


# Mark what was drawn since `from` as missing in the middle distance.
func close_from(from: int) -> void:
	for i in range(from,surfaces.size()): if surfaces[i].r<CLOSE_DETAIL: surfaces[i].r += CLOSE_DETAIL


## Leaves a drawing job for the fittings of this bay. See fittings.gd.
func fit(job: Callable) -> void:
	if _host:
		_host.fit(job)
		return
	if _kept: return # Those of the layer it replaces still stand.
	if not fittings:
		fittings = load("res://scripts/world/view/fittings.gd").new(self)
		add_child(fittings)
	fittings.add(job,weather)


# The builder thread has the time to put them up at once.
func _finish_fittings() -> void:
	if fittings and not _kept and OS.get_thread_caller_id()!=OS.get_main_thread_id(): fittings.finish()


func _batch(transforms: Array[Transform3D], inks: PackedColorArray, luminous: bool, vessel: CylinderMesh = null) -> MultiMeshInstance3D:
	if transforms.is_empty(): return null
	var instance := MultiMeshInstance3D.new()
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = not luminous
	batch.mesh = vessel if vessel else BoxMesh.new()
	batch.instance_count = transforms.size()
	for i in transforms.size():
		batch.set_instance_transform(i,transforms[i])
		batch.set_instance_color(i,inks[i])
		if vessel: batch.set_instance_custom_data(i,Color(Finish.DRUM,weather.g,weather.b,weather.a))
		elif not luminous: batch.set_instance_custom_data(i,surfaces[i])
	instance.multimesh = batch
	if luminous:
		var glow := StandardMaterial3D.new()
		glow.vertex_color_use_as_albedo = true
		glow.emission_enabled = true
		glow.emission = Color("#ffab5f")
		glow.emission_energy_multiplier = 2.2
		instance.material_override = glow
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		instance.material_override = surfaces_material
	add_child(instance)
	if not luminous and not vessel: surfaces.clear()
	transforms.clear()
	inks.clear()
	return instance


func _box(p: Vector3, size: Vector3, tint: String, solid := false, glow := false, basis3 := Basis.IDENTITY, finish := Finish.STONE, wall: Facade = null) -> void:
	var t := Transform3D(basis3*Basis.from_scale(size),p)
	if wall:
		_walls(p,size,Color(tint),basis3,finish,wall)
	elif glow:
		lit.append(t)
		lights.append(Color(tint))
	else:
		geometry.append(t)
		colors.append(Color(tint))
		surfaces.append(Color(finish,weather.g,weather.b,weather.a))
	if solid and detail==Detail.NEAR: _collider(p,size,basis3)


# Windows repeat over whole storeys. A foundation and a parapet are boxes of
# their own, so that the pattern starts and ends with the first and last one.
func _walls(p: Vector3, size: Vector3, tint: Color, basis3: Basis, finish: int, wall: Facade) -> void:
	var low := -size.y*.5
	var foot := minf(low+wall.lift,size.y*.5)
	var top := minf(foot+wall.storeys*wall.rise,size.y*.5)
	for piece: Vector3 in [Vector3(low,foot,0),Vector3(foot,top,1),Vector3(top,size.y*.5,0)]:
		if piece.y-piece.x<.01: continue
		var body := Vector3(size.x,piece.y-piece.x,size.z)
		var ink := tint
		var look := Color(finish,weather.g,weather.b,weather.a)
		if piece.z:
			ink.a = wall.box_alpha(body.y)
			look = Color(wall.box_finish(finish),wall.box_weather(weather.g,weather.b),wall.box_sides(),weather.a)
		geometry.append(Transform3D(basis3*Basis.from_scale(body),p+basis3.y*(piece.x+piece.y)*.5))
		colors.append(ink)
		surfaces.append(look)


func _collider(p: Vector3, size: Vector3, basis3: Basis) -> CollisionShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.transform = Transform3D(basis3,p)
	if boxes and boxes%SHAPES==0: _body = shelf(solids)
	(_body if _body else solids).add_child(collider)
	boxes += 1
	return collider


## A body that tells feet what it is made of. Without that a slope is taken for
## stairs, see motion/slope.gd.
func hold(surface: StringName,shape: Shape3D,pose: Transform3D) -> void:
	if detail!=Detail.NEAR: return
	var body := shelf(solids)
	body.set_meta(&"surface",surface)
	var part := CollisionShape3D.new()
	part.shape = shape
	part.transform = pose
	body.add_child(part)


# Another body for the same purpose, held by the first.
static func shelf(first: StaticBody3D) -> StaticBody3D:
	var next := StaticBody3D.new()
	next.collision_layer = first.collision_layer
	next.collision_mask = first.collision_mask
	first.add_child(next)
	return next


func shapes() -> int:
	var more := maxi(0,boxes-SHAPES)
	return solids.get_child_count()+more-ceili(more/float(SHAPES))+(street.shapes() if street else 0)


func _span(a: Vector3, b: Vector3, width: float, thickness: float, ink: String, solid := false, finish := Finish.STEEL) -> void:
	var forward := (b-a).normalized()
	var side := UP.cross(forward).normalized()
	_box((a+b)*.5,Vector3(width,thickness,a.distance_to(b)),ink,solid,false,Basis(side,forward.cross(side),forward),finish)


func _at_entrance(p: Vector3, radius: float) -> bool:
	for lane in infill.streets:
		if lane.bounds().grow(radius).has_point(Vector2(p.x,p.z)): return true
	for mouth in infill.mouths: if mouth.grow(radius*.5).has_point(Vector2(p.x,p.z)): return true
	for plot in layout.deck.plots:
		var delta := p-plot.site.entry
		if not plot.approach.grow(radius).has_point(Vector2(p.x,p.z)): continue
		if absf(Vector2(delta.x,delta.z).dot(plot.across))<plot.floors[0].width*.5+radius:
			return true
	return false


# A lamp reaches 7 m, higher than the lowest footbridges.
func _under_bridge(a: Vector3, b: Vector3) -> bool:
	for link in layout.bridges:
		if link.a.door.y>a.y+9.: continue
		var near := Geometry2D.get_closest_points_between_segments(Vector2(a.x,a.z),Vector2(b.x,b.z),Vector2(link.a.door.x,link.a.door.z),Vector2(link.b.door.x,link.b.door.z))
		if near[0].distance_to(near[1])<Routes.WIDTH*.5+.6: return true
	return false


func _width(history: Space.History, key: Vector3i, d: Vector3i) -> float:
	return history.built_roads.half_width(key,d)


# Furniture of one street. Junctions keep their corners clear.
func _road(center: Vector3, end: Vector3, half: float, clear: Array[Vector2]) -> void:
	road_count += 1
	if detail!=Detail.NEAR: return
	var first := surfaces.size()
	var dir := (end-center).normalized()
	var side := UP.cross(dir)
	for k: float in [-1.,1.]:
		# Breaks between rail sections keep crossings open.
		for i in range(14,123,12):
			if not _inside(clear,i-1.,i+6.): continue
			var a := center+dir*i+side*k*(half+.52)
			var b := a+dir*5.
			if _at_entrance((a+b)*.5,2.8): continue
			for h in [.51,1.]:
				_span(a+UP*h,b+UP*h,.075,.08,"604d40")
			for q: Vector3 in [a,b]:
				_box(q+UP*.51,Vector3(.09,1.05,.09),"414449",false,false,Basis.IDENTITY,Finish.STEEL)
			_collider((a+b)*.5+UP*.5,Vector3(absf(dir.x)*5.+.08,1.,absf(dir.z)*5.+.08),Basis.IDENTITY)
		for j in range(12,128,24):
			var p := center+dir*j+side*k*(half+.5)
			if not _inside(clear,j-.5,j+.5): continue
			if _at_entrance(p,.5) or _under_bridge(p,p-side*k*2.6): continue
			_box(p+UP*3.5,Vector3(.16,7,.16),"2c404a",true)
			_span(p+UP*7,p+UP*7-side*k*2.6,.25,.2,"35464b")
			_span(p+UP*6.85-side*k,p+UP*6.85-side*k*2.6,.24,.12,"485159")
			if boulevard and half>Space.Net.LOCAL: _heads.append(Boulevard.Plan.head(p,side*k))
	close_from(first)
	if half<=Space.Net.LOCAL: return
	# A low planted median divides two carriageways of two lanes each.
	var ways := layout.deck.history.city.viaducts.ways
	for part in clear:
		var count := floori((part.y-part.x-2.)/18.)
		for i in count:
			var a := center+dir*(part.x+3.+i*18.)
			var b := a+dir*14.
			var bed := Rect2(a.x,a.z,0.,0.).expand(Vector2(b.x,b.z)).grow(1.2)
			if ways.merges(bed.get_center(),roundi(center.y),7.) or not ways.parts(bed,center.y-.5,center.y+1.,.3).is_empty(): continue
			_span(a+UP*.13,b+UP*.13,2.3,.12,"7b807b",false,Finish.STONE)
			_span(a+dir*.6+UP*.42,b-dir*.6+UP*.42,1.3,.34,"4d6136",false,Finish.STONE)
			for j in [1,2]: surfaces[-j].r += CLOSE_DETAIL
			_collider((a+b)*.5+UP*.3,(dir*12.8+side*1.3).abs()+UP*.6,Basis.IDENTITY)


static func _inside(parts: Array[Vector2], from: float, to: float) -> bool:
	for part in parts: if from>=part.x and to<=part.y: return true
	return false


func _hall(site: Space.City.Site) -> void:
	roof = maxf(roof,site.bounds.end.y)
	var box := site.parts[0]
	_box(box.get_center(),box.size,Works.wall(site),true)


func _building(plot: Space.Plot, index: int) -> void:
	buildings += 1
	var site := plot.site
	roof = maxf(roof,site.bounds.end.y)
	var open := occupied.has(index)
	if open: Interior.new().build(self,layout,index,occupied[index])
	var first := surfaces.size()
	if site.kind==Space.City.WORKS or site.low_rise():
		if not open: _hall(site)
		first = surfaces.size()
		_gate(site.entry,Vector3(plot.direction.x,0,plot.direction.y),plot.floors[0].width)
		close_from(first)
		if site.kind in [Space.City.MARKET,Space.City.CIVIC]: _trimmings(site,_ways(plot,index))
		return
	for i in site.parts.size():
		var part := site.parts[i]
		if open and i<site.main_count and minf(part.size.x,part.size.z)>=12.: continue
		var tint: String = Space.City.FACADE[site.variant]
		var finish := Finish.WING if i==0 or i>=site.main_count else Finish.FACADE
		_box(part.get_center(),part.size,tint,true,false,Basis.IDENTITY,finish,Facade.block(site,i))
		if i==0 and site.kind in [Space.City.PUMP,Space.City.SUBSTATION]:
			# Put intake grilles on the service face opposite the entrance.
			var n := -Vector3(plot.direction.x,0,plot.direction.y)
			var b := Basis.looking_at(-n,UP)
			var p := part.get_center()+n*absf(n.dot(part.size))*.5
			first = surfaces.size()
			p.y = part.position.y+6.
			_box(p+n*.6,Vector3(10,5,1.2),"414847",false,false,b,Finish.STEEL)
			for j in 6:
				_box(p+n*1.3+UP*(j*.72-1.8),Vector3(9,.19,.52),"757774",false,false,b,Finish.STEEL)
			close_from(first)
	first = surfaces.size()
	_gate(site.entry,Vector3(plot.direction.x,0,plot.direction.y),plot.floors[0].width)
	_doorways(plot,index)
	close_from(first)
	_trimmings(site,_ways(plot,index))


# What the trimmings of a building keep clear of.
func _ways(plot: Space.Plot, index: int) -> Array[TowerTrim.Door]:
	var list := TowerTrim.doors(plot,layout.bridges if layout else [],index)
	list.append_array(_neighbours(plot.site,layout))
	return list


func _neighbours(site: Space.City.Site, net: Routes) -> Array[TowerTrim.Door]:
	if detail!=Detail.NEAR or not net: return []
	var city := net.deck.history.city
	return TowerTrim.neighbours(site,city.grown.slice(city,net.deck.key).houses,float(net.deck.key.y))


# Parapets, piers and roof plant, and close by all that hangs on the walls.
func _trimmings(site: Space.City.Site, ways: Array[TowerTrim.Door] = []) -> void:
	for part in TowerTrim.bodies(site,ways):
		if part.minor and detail==Detail.FAR: continue
		var first := surfaces.size()
		_box(part.center,part.size,part.ink,part.size.y>.4 and part.size.y<4.,false,part.basis,Finish.STEEL if part.steel else Finish.STONE)
		if part.minor: surfaces[first].r += LOCAL_DETAIL
	if detail!=Detail.NEAR: return
	for job in TowerTrim.jobs(site,ways): fit(job)


# Bays of a wall that make way for a door or a bridge.
func _doorways(plot: Space.Plot, index: int) -> void:
	var doors := [[0,plot.site.entry,Vector3(plot.direction.x,0,plot.direction.y),plot.floors[0].width]]
	if layout:
		for link in layout.bridges:
			for port: Routes.Portal in [link.a,link.b]:
				if port.plot==index: doors.append([port.floor_id,port.door,port.normal,Routes.WIDTH])
	for door in doors:
		# The walk-in storeys cut their own doors.
		if occupied.has(index) and Interior.shows(plot,occupied[index],door[0]): continue
		var level: Space.Floor = plot.floors[door[0]]
		var wall := Facade.block(plot.site,level.part)
		if not wall: continue
		var part := plot.site.parts[level.part]
		var normal: Vector3 = door[2]
		var b := Basis(UP.cross(normal),UP,normal)
		var span := absf(b.x.dot(part.size))
		var middle := part.get_center()+normal*absf(normal.dot(part.size))*.5
		var offset: float = b.x.dot(door[1]-middle)
		var high: float = wall.head_height()-wall.sill_height()
		for bay: Vector2 in wall.openings(normal,span):
			if absf(bay.x-offset)>(bay.y+door[3])*.5+Facade.PIER: continue
			# With the panels above and below it.
			var low := maxf(part.position.y,level.y+wall.sill_height()-(wall.rise-high)+.05)
			var top := minf(part.end.y,level.y+wall.head_height()+(wall.rise-high)-.05)
			var at := Vector3(middle.x,(low+top)*.5,middle.z)+b.x*bay.x
			_box(at,Vector3(bay.y+.1,top-low,.06),Space.City.FACADE[plot.site.variant],false,false,b,Finish.FACADE)


func _gate(p: Vector3, normal: Vector3, width: float) -> void:
	var b := Basis(UP.cross(normal),UP,normal)
	for k: float in [-1.,1.]:
		_box(p+normal*.21+UP*1.58+b.x*k*(width*.5+.12),Vector3(.24,3.16,.44),"4d5350",false,false,b,Finish.STEEL)
	_box(p+normal*.8+UP*3.32,Vector3(width+.8,.2,1.75),"655344",true,false,b,Finish.STEEL)
	# Maintenance indicators only. No occupied windows or powered boulevards.
	var on := powered and hash(Vector3i(p))%(23 if present else 7)==0
	var fixture := p+normal*1.1+UP*3.13
	_box(fixture,Vector3(.74,.14,.26),"c79355" if on else "343c40",false,on,b,Finish.STEEL)
	if on: lamps.append(fixture-UP*.35+normal*.44)
	if hash([Vector3i(p),"speaker"])%2==0: 
		var top := p+normal*1.45+UP*4.4+b.x*(width*.5+.1)
		_box(top-UP*.48,Vector3(.07,1.,.07),"4d5350",false,false,b,Finish.STEEL)
		OldQuarter.horns(self,top,normal)
		speakers.append(top)



func _bridge(link: Routes.Bridge) -> void:
	bridge_count += 1
	var a := link.a.door
	var b := link.b.door
	var side := UP.cross(b-a).normalized()
	_span(a-UP*.24,b-UP*.24,Routes.WIDTH,.48,"45565f",true)
	if detail!=Detail.NEAR: return
	var first := surfaces.size()
	for portal in [link.a,link.b]: _gate(portal.door,portal.normal,Routes.WIDTH)
	for k: float in [-1.,1.]:
		var edge := side*k*(Routes.WIDTH*.5+.07)
		_span(a+edge+UP*.3,b+edge+UP*.3,.14,.65,"354a53",true)
		_span(a+edge+UP*1.05,b+edge+UP*1.05,.12,.12,"be733b",true)
		_span(a+edge*.8+UP*.012,b+edge*.8+UP*.012,.055,.016,"ecb862")
		var steps := ceili(link.span/2.4)
		for j in steps:
			var p := a.lerp(b,float(j)/steps)+edge
			_box(p+UP*.58,Vector3(.1,1.,.1),"283a41")
			if j%3==1: _box(p+UP*1.15,Vector3(.14,.09,.14),"414045")
		# Truss and service cables live outside the clear walking envelope.
		var post := edge*1.13
		_span(a+post+UP*3.22,b+post+UP*3.22,.23,.28,"4d4946")
		_span(a+post-UP*.49,b+post-UP*.49,.27,.38,"494444")
		var bays := 2*ceili(link.span/9.)
		for i in bays:
			var p := a.lerp(b,float(i)/bays)+post
			var q := a.lerp(b,float(i+1)/bays)+post
			_box(p+UP*1.48,Vector3(.18,3.6,.2),"4c4542",false,false,Basis.IDENTITY,Finish.STEEL)
			_span(p+UP*(3.2 if i%2 else 0.),q+UP*(0. if i%2 else 3.2),.16,.17,"534d49")
			if k>0: _span(p+UP*3.25,p-post*2.+UP*3.25,.21,.21,"3c4145")
		var last := a+post-UP*.51
		for j in range(1,bays*4+1):
			var t := float(j)/(bays*4)
			var q := a.lerp(b,t)+post-UP*(.51+minf(1.8,link.span*.046)*absf(sin(t*PI*(2. if k>0 else 3.))))
			_span(last,q,.073,.073,"242d32")
			last = q
	close_from(first)


func _tower(tower: Routes.Tower) -> void:
	var height := float(tower.hi.y-tower.lo.y)
	var center := tower.center+UP*height*.5
	_box(center,Vector3(7,height,15),"344550",true)
	if detail!=Detail.NEAR: return
	var first := surfaces.size()
	for x in [-3.5,3.5]:
		for z in [-7.5,7.5]:
			_box(center+Vector3(x,0,z),Vector3(.7,height,.7),"aa6441")
	for pad in tower.pads:
		_box(Vector3(center.x,pad.end.y,center.z),Vector3(7.2,.25,15.2),"ad9066")
	close_from(first)
