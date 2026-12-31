extends "res://scripts/world/view/interior_view.gd"
## The rooms of a small house, in a node of their own with its door at the
## origin. It takes the place of the closed walls while someone is near. What
## hangs on the house and its roof stays where it is.
const House := preload("res://scripts/world/ring/house_plan.gd")
const Belongings := preload("res://scripts/world/ring/house_contents.gd")
const Outside := preload("res://scripts/world/view/street_infill_view.gd")
const Lod := preload("res://scripts/world/view/lod.gd")
const PALE := "b1ab9b" # Plaster inside.
const SKIRTING := "6b5a48"
const DECKING := "6a7374" # Under the roof of a shed.
const BOARDS := ["8a6b4c","9b9166","7d8472","8c7a63","6f7f80"] # Planks, mats, linoleum.
const TILES := ["9a978a","8b9490","a08f7c","8d8f86","96907f"]
const SCREED := ["7f807a","77797a","858078"] # The floor of a hall.
const LAMPS := 7. # Metres that one of them is enough for.


var house: House.Street.Home
var _record: Space.History.Record
var _levels := []
var _next := 0 # Storey that is built with the next step.
var _things := Furnishings.new()
var _spots := []
var _zones := []
var _given := false


# `street` is the part of the storey that shows the house from outside.
static func open(street, home: House.Street.Home, deck: Space) -> Node3D:
	var work := new()
	work.begin(street,home,deck)
	while not work.step(): pass
	return work.take()


# One storey at a time, as a tall house would hold up a frame.
func begin(street, home: House.Street.Home, deck: Space) -> void:
	house = home
	_record = deck.record
	var node: Node3D = street.get_script().new()
	node.detail = street.detail
	node.present = street.present
	node.weather = street.weather
	node.surfaces_material = street.surfaces_material
	node.solids.collision_layer = street.solids.collision_layer
	node.add_child(node.solids)
	node.transform = home.inside()
	node.set_meta(&"house",home)
	mesh = node
	side = Vector3.RIGHT
	front = Vector3.BACK
	axes = Basis.IDENTITY
	paint = Outside.TRIM[home.variant]
	concrete = Outside._shed_color(home.style) if home.hall() else Outside.CONCRETE[home.variant]
	coat = mesh.Finish.STEEL if home.hall() else mesh.Finish.STONE
	_levels = House.storeys(home,deck)
	plot = _levels[0].plot


# Whether the house is complete.
func step() -> bool:
	if _next<_levels.size():
		_storey(_levels[_next],house)
		_next += 1
		if _levels.size()>2 or _next<_levels.size(): return false
	mesh.set_meta(&"interaction_spots",_spots)
	mesh.set_meta(&"climate_zones",_zones)
	mesh._batch(mesh.geometry,mesh.colors,false)
	_things.flush(mesh,Lod.BELONGINGS)
	return true


func take() -> Node3D:
	_given = true
	return mesh


func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE and mesh and not _given: mesh.free()


func _storey(plan: House, home: House.Street.Home) -> void:
	var leaf: Node3D = _leaf() if plan.index==0 else null
	var f := plan.floor_data
	base = UP*f.y
	height = f.clearance
	for r in plan.slabs: _slab(r,f.outline,f.y)
	if plan==_levels[-1]:
		_roof(home,plan)
		if not home.hall() and _levels.size()<home.floors: _above(home,plan)
	if plan.index==0 and home.recess>0.: _soffit(home,f)
	_outside(plan,home)
	_screen(plan)
	if home.hall(): _hangar(plan,home)
	else: _lining(plan,home)
	_steps(plan)
	var contents := Belongings.new(plan,_record,mesh.present)
	var frame := Transform3D(axes,base+UP*_boards(plan))
	var first := _spots.size()
	Interactions.append(_spots,plan,contents,frame)
	if leaf: _spots[first].stand = leaf
	_things.add(mesh,contents,frame)
	_zones.append_array(Climate.zones(plan,Transform3D(axes,base),contents.wear))


# The stair may stand at any angle to the way in.
func _steps(plan: House) -> void:
	if plan.stairway==null: return
	var whole := plot
	plot = plan.stairway
	side = Vector3(plot.across.x,0,plot.across.y)
	front = Vector3(plot.direction.x,0,plot.direction.y)
	axes = Basis(side,UP,front)
	for edge in plan.wells: _guard(edge)
	for edge in plan.climbs: _climb(edge)
	plot = whole
	side = Vector3.RIGHT
	front = Vector3.BACK
	axes = Basis.IDENTITY


# The street door from afar. The one that slides exists only within reach.
func _leaf() -> Node3D:
	var size := House.Street.DOOR
	base = Vector3.ZERO
	_box(0.,size.y*.5,House.LEAF,size.x,size.y,.1,Outside.LEAF,false,mesh.Finish.STEEL)
	return mesh._batch(mesh.geometry,mesh.colors,false)


# Under the cap of the houses at the street. The others have only this.
func _roof(home: House.Street.Home, plan: House) -> void:
	var f := plan.floor_data
	var top := f.y+f.rise
	if home.hall():
		var r := f.outline.grow(-WALL)
		mesh._box(Vector3(r.get_center().x,top-House.ROOF-SLAB*.5,r.get_center().y),Vector3(r.size.x,SLAB,r.size.y),DECKING,true,false,Basis.IDENTITY,mesh.Finish.STEEL)
	else: _slab(f.outline,f.outline,top-House.ROOF)
	if home.row==0 or f.storey<home.floors-1 and not home.hall(): return
	var c := f.outline.get_center()
	mesh._box(Vector3(c.x,top-.06,c.y),Vector3(f.outline.size.x-.02,.12,f.outline.size.y-.02),concrete,true,false,Basis.IDENTITY,coat)


# Storeys of a house that is too small for a stair. They stay shut.
func _above(home: House.Street.Home, plan: House) -> void:
	var f := plan.floor_data
	var low := f.y+f.rise-House.ROOF
	var high := home.size.y-(.12 if home.row==0 else 0.)
	var wall: Facade = plan.wall().slice(plan.index+1,home.floors)
	wall.lift = House.ROOF
	var c := plan.plot.site.bounds.get_center() # With what lies over the covered walk.
	mesh._box(Vector3(c.x,(low+high)*.5,c.z),Vector3(home.size.x,high-low,home.size.z),concrete,true,false,plan.facing.inverse(),mesh.Finish.FACADE,wall)


# What carries the storeys over the covered walk of an arcade, as high as it is
# from outside.
func _soffit(home: House.Street.Home, f: Space.Floor) -> void:
	var low := Outside.SOFFIT
	var high := f.rise
	var middle := (low+high)*.5
	var x := f.outline.get_center().x
	var w := f.outline.size.x
	mesh._box(Vector3(x,middle,WALL*.5-home.recess),Vector3(w,high-low,WALL),concrete,true)
	for k: float in [-1.,1.]: mesh._box(Vector3(x+k*(w-WALL)*.5,middle,(WALL-home.recess)*.5),Vector3(WALL,high-low,home.recess-WALL),concrete,true)
	mesh._box(Vector3(x,low+.14,(WALL-home.recess)*.5),Vector3(w-2.*WALL,.28,home.recess-WALL),"858681",true)


func _outside(plan: House, home: House.Street.Home) -> void:
	var r := plan.local
	var wall := plan.wall()
	var top: bool = plan.index==home.floors-1
	var middle := base+side*r.get_center().x+front*r.get_center().y
	for normal: Vector3 in [front,-front,side,-side]:
		var b := Basis(UP.cross(normal),UP,normal)
		var along := normal in [front,-front]
		var span := r.size.x if along else r.size.y
		var center := middle+normal*(((r.size.y if along else r.size.x)-WALL)*.5)
		var windows := PackedVector2Array()
		if wall:
			if plan.floor_data.storey>=wall.blank(): windows = wall.openings(plan.aspect(normal),span)
			var course: float = wall.rise*Facade.BAND
			var ink := Color(concrete)*pow(Facade.BAND_TONE,1./2.2)
			mesh._box(center+normal*(WALL*.5+.005)+UP*(wall.rise-course*.5-(.06 if top else 0.)),Vector3(span+.02,course-(.12 if top else 0.),.02),ink.to_html(false),false,false,b)
		if plan.index or normal!=-front:
			_wall(center,b,-span*.5,span*.5,windows,wall)
			continue
		var offset := (base-center).dot(b.x)
		var size := House.Street.DOOR
		var rise := height+SLAB
		_wall(center,b,-span*.5,offset-size.x*.5,windows,wall)
		_wall(center,b,offset+size.x*.5,span*.5,windows,wall)
		mesh._box(center+b.x*offset+UP*(rise+size.y)*.5,Vector3(size.x,rise-size.y,WALL),concrete,true,false,b,coat)


# Height of the floor above the slab. Paving can run on below the house.
func _boards(plan: House) -> float: return .026 if plan.index==0 else .004


# What makes rooms of a shell: something underfoot, boards along the walls, a
# lamp, and what still hangs there.
func _lining(plan: House, home: House.Street.Home) -> void:
	var r := plan.local.grow(-WALL)
	var well := plan.floor_data.shaft
	var beside := well.has_area() and well.end.x>r.end.x-.2 # The stair stands at that wall.
	var shop := plan.plot.site.kind==Space.City.MARKET and plan.index==0
	var ink: String = (TILES if shop else BOARDS)[posmod(home.name>>5,5)]
	var top := _boards(plan)
	var floors: Array[Rect2] = [r]
	for edge in plan.wells: floors = Plan.cut(floors,edge.opening)
	for part in floors: _box(part.get_center().x,top-.01,part.get_center().y,part.size.x,.02,part.size.y,ink,plan.index==0,mesh.Finish.STONE)
	var tint := Color(paint).lerp(Color("8f8a7c"),.45).to_html(false)
	for k: float in [-1.,1.]:
		var x := r.get_center().x+k*(r.size.x*.5-.012)
		var run := r.size.y
		if k>0. and beside: run = well.position.y-r.position.y-.1
		var z := r.position.y+run*.5
		_box(x,.5,z,.024,1.,run,tint,false)
		_box(x,1.03,z,.05,.06,run,SKIRTING,false)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([plot.id,plan.index,"walls"])
	for room in plan.rooms:
		var c := room.area.get_center()
		var count := maxi(1,ceili(room.area.size.x/LAMPS-.25)) if room.area.size.x>10. else 1
		for i in count:
			var at := Vector2(room.area.position.x+room.area.size.x*(i+.5)/count,c.y)
			for edge in plan.climbs: at = _aside(at,room.area,edge.opening)
			_box(at.x,height-.09,at.y,.1,.18,.1,SKIRTING,false,mesh.Finish.STEEL)
			_box(at.x,height-.23,at.y,.46,.1,.46,"b7b19a",false)
		# A picture, a calendar or a clock on one side.
		if rng.randf()<.35: continue
		var size: Vector2 = [Vector2(.62,.46),Vector2(.34,.5),Vector2(.3,.3)][rng.randi()%3]
		var z := rng.randf_range(room.area.position.y+.8,room.area.end.y-.8)
		if beside and z>well.position.y-.6 or room.area.end.x<r.end.x-.2: continue
		var x := r.end.x-.02
		_box(x,1.78,z,.03,size.y,size.x,SKIRTING,false)
		_box(x-.018,1.78,z,.012,size.y-.07,size.x-.07,["c9c0a4","8fa0a0","b08a5e"][rng.randi()%3],false)


# There is no ceiling for a lamp above a stair. It moves to where the most is.
static func _aside(at: Vector2, room: Rect2, hole: Rect2) -> Vector2:
	if not hole.grow(.3).has_point(at): return at
	var best := 0.
	var spot := at
	for side: Array in [[hole.position.x-room.position.x,Vector2((hole.position.x+room.position.x)*.5,at.y)],[room.end.x-hole.end.x,Vector2((hole.end.x+room.end.x)*.5,at.y)],
			[hole.position.y-room.position.y,Vector2(at.x,(hole.position.y+room.position.y)*.5)],[room.end.y-hole.end.y,Vector2(at.x,(hole.end.y+room.end.y)*.5)]]:
		if side[0]<=best: continue
		best = side[0]
		spot = side[1]
	return spot


# The hall behind a gate: posts and rails on its walls, beams, lamps between
# them, and the shutter seen from behind.
func _hangar(plan: House, home: House.Street.Home) -> void:
	var r := plan.local.grow(-WALL)
	var c := r.get_center()
	var top := _boards(plan)
	var steel: int = mesh.Finish.STEEL
	_box(c.x,top-.01,c.y,r.size.x,.02,r.size.y,SCREED[posmod(home.name>>5,3)],true)
	var frames := maxi(2,roundi(r.size.y/4.))
	var deep := clampf(height*.07,.2,.42)
	for i in frames+1:
		var z := lerpf(r.position.y+.1,r.end.y-.1,float(i)/frames)
		_box(c.x,height-deep*.5,z,r.size.x,deep,.16,"4c595b",false,steel)
		for k: float in [-1.,1.]: _box(c.x+k*(r.size.x*.5-.09),height*.5,z,.18,height,.16,"4c595b",false,steel)
	for k: float in [-1.,1.]:
		for y: float in [1.1,height*.55]: _box(c.x+k*(r.size.x*.5-.03),y,c.y,.06,.12,r.size.y,"58646a",false,steel)
		_box(c.x+k*(r.size.x*.5-.02),.24,c.y,.04,.48,r.size.y,"85867e",false)
	_box(0.,.031,c.y,.1,.012,r.size.y-2.6,"b09a55",false,mesh.Finish.PAINT)
	var across := maxi(1,roundi(r.size.x/LAMPS))
	for i in frames:
		var z := lerpf(r.position.y,r.end.y,(i+.5)/frames)
		for j in across:
			var x := r.position.x+r.size.x*(j+.5)/across
			_box(x,height-deep-.3,z,.03,.6,.03,"4a5254",false,steel)
			_box(x,height-deep-.66,z,.5,.14,.5,"7d8a86",false,steel)
			_box(x,height-deep-.74,z,.34,.03,.34,"b7b19a",false)
	if home.turn or home.row: return
	# Where the gate is, on this side of it.
	var gate := Outside.gate(home.size)
	for bay: Vector2 in Outside.bays(home.size,home.style):
		var a := home.door-bay.x-bay.y*.5
		var b := home.door-bay.x+bay.y*.5
		for run: Vector2 in [Vector2(a,-House.Street.DOOR.x*.5-.1),Vector2(maxf(a,House.Street.DOOR.x*.5+.1),b)]:
			if a>0.: run.x = maxf(run.x,a)
			run.y = minf(run.y,b)
			if run.y-run.x<.2: continue
			_box((run.x+run.y)*.5,minf(gate,height-deep)*.5,r.position.y+.03,run.y-run.x,minf(gate,height-deep),.05,"41494b",false,mesh.Finish.SHUTTER)


# Plaster partitions with their doorways.
func _screen(plan: House) -> void:
	var t := Plan.PARTITION
	var tall := House.Street.DOOR.y
	for wall in plan.screens:
		var length := wall.from.distance_to(wall.to)
		var way := (wall.to-wall.from)/length
		var b := Basis(Vector3(way.x,0,way.y),UP,Vector3(-way.y,0,way.x))
		var runs: Array[Vector2] = []
		var edge := 0.
		for door in wall.doors:
			var half := door.y*.5
			_panel(wall,b,door.x,(height+tall)*.5,door.y,height-tall,t,PALE)
			runs.append(Vector2(edge,door.x-half))
			edge = door.x+half
			for k: float in [-1.,1.]: _panel(wall,b,door.x+k*(half+.05),tall*.5,.1,tall,t+.06,SKIRTING,false)
			_panel(wall,b,door.x,tall+.05,door.y+.2,.1,t+.06,SKIRTING,false)
		runs.append(Vector2(edge,length))
		for run in runs:
			_panel(wall,b,(run.x+run.y)*.5,height*.5,run.y-run.x,height,t,PALE)
			_panel(wall,b,(run.x+run.y)*.5,.09,run.y-run.x,.18,t+.03,SKIRTING,false)


func _panel(wall: House.Screen,b: Basis,s: float,y: float,wide: float,tall: float,thick: float,ink: String,solid := true) -> void:
	var p := wall.from+Vector2(b.x.x,b.x.z)*s
	mesh._box(base+Vector3(p.x,y,p.y),Vector3(wide,tall,thick),ink,solid,false,b)
