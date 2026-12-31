extends RefCounted
## Geometry for the occupied slice of one building. All boxes share the bay's
## concrete/steel batches and collision body; no per-step physics shapes.
const Plan := preload("res://scripts/world/ring/interior_plan.gd")
const Works := preload("res://scripts/world/ring/works_exterior.gd")
const Contents := preload("res://scripts/world/ring/furnishing_plan.gd")
const Interactions := preload("res://scripts/world/ring/interaction_plan.gd")
const Climate := preload("res://scripts/world/ring/room_climate.gd")
const Furnishings := preload("res://scripts/world/view/furnishing_view.gd")
const Space := Plan.Space
const Facade := Space.Facade
const AROUND := 2 # Storeys kept open above and below the traveller.
const Routes := Plan.Routes
const UP := Vector3.UP
const ACCENT := ["517e7e","ba7440","546e8b","458484","b58b47"]
const SLAB := Space.SLAB
const WALL := Plan.DEPTH
var mesh
var plot: Space.Plot
var side: Vector3
var front: Vector3
var axes: Basis
var base: Vector3
var paint: String
var concrete: String
var height: float
var coat := 0 # Finish of the outer walls.


## Whether a storey is among those cut open around `focus`.
static func shows(plot: Space.Plot, focus: int, level: int) -> bool:
	return level>=maxi(0,focus-AROUND) and level<=mini(plot.floors.size()-1,focus+AROUND)


func build(target, net: Routes, building: int, focus: int) -> void:
	mesh = target
	plot = net.deck.plots[building]
	side = Vector3(plot.across.x,0,plot.across.y)
	front = Vector3(plot.direction.x,0,plot.direction.y)
	axes = Basis(side,UP,front)
	paint = ACCENT[plot.site.profile()]
	concrete = Space.City.FACADE[plot.site.variant]
	if plot.site.kind==Space.City.WORKS or plot.site.low_rise(): concrete = Works.wall(plot.site)
	var first := maxi(0,focus-AROUND)
	var last := mini(plot.floors.size()-1,focus+AROUND)
	var bottom := plot.floors[first].y-SLAB
	var top := plot.floors[last].y+plot.floors[last].rise
	for i in plot.site.interior_count():
		var part := plot.site.parts[i]
		if minf(part.size.x,part.size.z)<12.: continue
		# Trim the far shell at actual storey heights, keeping roof setbacks.
		_shell(i,part.position.y,minf(bottom,part.end.y))
		_shell(i,maxf(top,part.position.y),part.end.y)
	var fittings := Furnishings.new()
	var spots: Array = mesh.get_meta(&"interaction_spots",[])
	var zones: Array = mesh.get_meta(&"climate_zones",[])
	for level in range(first,last+1):
		var plan := Plan.new(net,building,level,mesh.present)
		var f := plan.floor_data
		base = Vector3(plot.entrance.x,f.y,plot.entrance.y)
		height = f.clearance
		if level>0:
			var under := plot.floors[level-1].outline
			for r in plan.slabs: _slab(r,under,f.y)
			if level==first: _rim(under,f.y)
		if level==last: _slab(f.outline,f.outline,top)
		_exterior(plan)
		_partitions(plan)
		_hall(plan)
		for edge in plan.wells: _guard(edge)
		if level<last:
			for edge in plan.climbs: _climb(edge)
		_service(plan)
		var contents := Contents.new(plan,net.deck.record,mesh.present)
		var frame := Transform3D(axes,base)
		Interactions.append(spots,plan,contents,frame)
		fittings.add(mesh,contents,frame)
		zones.append_array(Climate.zones(plan,frame,contents.wear))
	mesh.set_meta(&"interaction_spots",spots)
	mesh.set_meta(&"climate_zones",zones)
	fittings.flush(mesh)


func _shell(index: int, low: float, high: float) -> void:
	if high-low<.001: return
	var part := plot.site.parts[index]
	var wall := Facade.block(plot.site,index)
	if wall:
		# Its first storey keeps the number it has from afar.
		var from := roundi((low-part.position.y)/wall.rise)
		var to := ceili((high-part.position.y)/wall.rise-.01)
		wall = wall.slice(from,to)
	part.position.y = low
	part.size.y = high-low
	mesh._box(part.get_center(),part.size,concrete,true,false,Basis.IDENTITY,mesh.Finish.FACADE if wall else mesh.Finish.STONE,wall)


# Floors end at the inner face of the walls, which run past them outside.
func _slab(r: Rect2, outline: Rect2, y: float) -> void:
	r = r.intersection(outline.grow(-WALL))
	if not r.has_area(): return
	var c := r.get_center()
	mesh._box(Vector3(c.x,y-SLAB*.5,c.y),Vector3(r.size.x,SLAB,r.size.y),"858681",true)


# The closed storeys below stop short of this floor. Finish their wall.
func _rim(outline: Rect2, y: float) -> void:
	var c := outline.get_center()
	var s := outline.size
	var shade := Color(concrete)*pow(Facade.BAND_TONE,1./2.2) if Space.Facade.block(plot.site,0) else Color(concrete)
	var course := shade.to_html(false)
	for k: float in [-1.,1.]:
		mesh._box(Vector3(c.x,y-SLAB*.5,c.y+k*(s.y-WALL)*.5),Vector3(s.x,SLAB,WALL),course,true)
		mesh._box(Vector3(c.x+k*(s.x-WALL)*.5,y-SLAB*.5,c.y),Vector3(WALL,SLAB,s.y-WALL*2.),course,true)


func _box(x: float, y: float, z: float, w: float, h: float, d: float, ink: String, solid := true, finish := 0) -> void:
	if minf(minf(w,h),d)<.001: return
	mesh._box(base+axes*Vector3(x,y,z),Vector3(w,h,d),ink,solid,false,axes,finish)


func _exterior(plan: Plan) -> void:
	# Faces in their own tangent frame. Bridge thresholds and the street
	# entrance use exactly the same centres as the route solver.
	var r := plan.local
	var wall := Facade.block(plot.site,plan.floor_data.part)
	var mid := base+side*r.get_center().x+front*r.get_center().y
	for normal: Vector3 in [front,-front,side,-side]:
		var b := Basis(UP.cross(normal),UP,normal)
		var span := r.size.x if normal==front or normal==-front else r.size.y
		var depth := r.size.y if normal==front or normal==-front else r.size.x
		var center := mid+normal*((depth-WALL)*.5)
		var offset := 0.
		var width := 0.
		if plan.index==0 and normal==front:
			offset = (plot.site.entry-center).dot(b.x)
			width = plan.floor_data.width
		for portal in plan.portals:
			if normal==portal.normal:
				offset = (portal.door-center).dot(b.x)
				width = Routes.WIDTH
		var windows := PackedVector2Array()
		if wall and plan.floor_data.storey>=wall.blank(): windows = wall.openings(normal,span)
		if wall:
			# The slab course of the painted storeys, a finger proud of the wall.
			var course: float = wall.rise*Facade.BAND
			var ink := Color(concrete)*pow(Facade.BAND_TONE,1./2.2)
			mesh._box(center+b.z*(WALL*.5+.005)+UP*(wall.rise-course*.5),Vector3(span+.02,course,.02),ink.to_html(false),false,false,b)
		if width==0.:
			_wall(center,b,-span*.5,span*.5,windows,wall)
			continue
		var clear := minf(3.15,height-.12)
		var door := center+b.x*offset
		mesh._box(door+UP*((height+SLAB+clear)*.5),Vector3(width,height+SLAB-clear,WALL),concrete,true,false,b)
		for sign_x: float in [-1.,1.]:
			var edge := offset+sign_x*width*.5
			if sign_x<0.: _wall(center,b,-span*.5,edge,windows,wall)
			else: _wall(center,b,edge,span*.5,windows,wall)
			mesh._box(door+b.x*sign_x*(width*.5+.09)+UP*clear*.5,Vector3(.18,clear,WALL+.18),paint,false,false,b,mesh.Finish.PAINT)


# Wall from `from` to `to`, measured from the middle of the whole side. Windows
# too close to either end give way, as _doorways does on the closed facade.
func _wall(c: Vector3, b: Basis, from: float, to: float, windows: PackedVector2Array, wall: Facade) -> void:
	if to-from<.001: return
	var open := Facade.between(windows,from,to)
	var middle := c+b.x*(from+to)*.5
	var rise := height+SLAB
	if open.is_empty():
		mesh._box(middle+UP*rise*.5,Vector3(to-from,rise,WALL),concrete,true,false,b,coat)
		return
	var sill := wall.sill_height()
	var head := wall.head_height()
	mesh._box(middle+UP*sill*.5,Vector3(to-from,sill,WALL),concrete,true,false,b)
	mesh._box(middle+UP*((rise+head)*.5),Vector3(to-from,rise-head,WALL),concrete,true,false,b)
	var edge := from
	for i in open.size()+1:
		var next := open[i].x-open[i].y*.5 if i<open.size() else to
		mesh._box(c+b.x*(edge+next)*.5+UP*((head+sill)*.5),Vector3(next-edge,head-sill,WALL),concrete,true,false,b)
		if i==open.size(): break
		var bay := open[i]
		edge = bay.x+bay.y*.5
		var at := c+b.x*bay.x
		mesh._box(at+UP*((head+sill)*.5),Vector3(Facade.MULLION,head-sill,.19),"465354",false,false,b,mesh.Finish.STEEL)
		mesh._box(at+UP*((head+sill)*.5)+b.z*(WALL*.5-Facade.RECESS),Vector3(bay.y,head-sill,.02),"8fa6a0",false,false,b,mesh.Finish.PANE)
		mesh._box(at+UP*(sill-.055),Vector3(bay.y,.11,.55),"54615f",false,false,b,mesh.Finish.STEEL)


func _partitions(plan: Plan) -> void:
	var t := Plan.PARTITION
	var cross := plan.cross
	var hall := plan.hall
	# Painted lines run through the lobby and turn along the cross passage.
	for k: float in [-1.,1.]:
		var x := hall.get_center().x+k*(hall.size.x*.5-.28)
		_box(x,.009,hall.get_center().y,.085,.015,hall.size.y,paint,false,mesh.Finish.PAINT)
		_box(cross.get_center().x,.009,cross.get_center().y+k*(cross.size.y*.5-.24),cross.size.x-.7,.015,.075,paint,false,mesh.Finish.PAINT)
	for room in plan.rooms:
		var r := room.area
		var door := room.door
		var clear := Interactions.door_height(room,height)
		var pier := (r.size.x-room.width)*.5
		# The outer walls close the end rooms, with their windows.
		if room.first and r.position.x>plan.local.position.x+WALL+.01:
			_box(r.position.x,height*.5,r.get_center().y,t,height,r.size.y,"a19f94")
		if r.end.x<plan.local.end.x-WALL-.01:
			_box(r.end.x,height*.5,r.get_center().y,t,height,r.size.y,"a19f94")
		_box(door.x,(height+clear)*.5,door.y,room.width,height-clear,t,"aaa99e")
		for k: float in [-1.,1.]:
			var x := door.x+k*(room.width+pier)*.5
			_box(x,height*.5,door.y,pier,height,t,"aaa99e")
			_box(x,.86,door.y,pier,.32,t+.022,paint,false,mesh.Finish.PAINT)
			_box(door.x+k*(room.width*.5+.055),clear*.5,door.y,.11,clear,t+.12,"445251",false,mesh.Finish.STEEL)
		_box(door.x,clear+.09,door.y,room.width+.22,.18,t+.12,paint,false,mesh.Finish.PAINT)


func _hall(plan: Plan) -> void:
	var hall := plan.hall
	if not hall.has_area() or hall.size.y<3.: return
	var w := hall.size.x
	var run := hall.size.y-WALL
	var x := hall.get_center().x
	var z := hall.get_center().y-WALL*.5
	var beam := minf(height-.23,4.15)
	var count := maxi(1,ceili(run/5.5))
	for k: float in [-1.,1.]:
		var edge := x+k*(w*.5-.10)
		_box(edge,.24,z,.13,.48,run,"47575a",false,mesh.Finish.STEEL)
		_box(edge,.92,z,.08,.17,run,paint,false,mesh.Finish.PAINT)
		_box(edge,beam-.29,z,.25,.26,run,"47595c",false,mesh.Finish.STEEL)
	for j in count:
		var at := hall.position.y+.35+run*j/count
		_box(x,beam,at,w,.32,.37,"596363",false,mesh.Finish.STEEL)
		for k: float in [-1.,1.]:
			_box(x+k*(w*.5-.1),height*.5,at,.22,height,.37,"606966",false,mesh.Finish.STEEL)
			_box(x+k*(w*.5-.1),1.,at,.25,.34,.39,paint,false,mesh.Finish.PAINT)
			if w>4.:
				var anchor := base+side*(x+k*(w*.5-.19))+front*at+UP*beam
				mesh._span(anchor-UP*.95,anchor-side*k*.95,.19,.18,"566367")
	# Two faces on a suspended sign, visible from the street and from the stairs.
	var sign_at := base+side*x+front*(hall.position.y+.35)+UP*(beam-.48)
	var width := minf(w-.3,3.15)
	mesh._box(sign_at,Vector3(width,.62,.12),"26393d",false,false,axes,mesh.Finish.PAINT)
	mesh._box(sign_at-UP*.27,Vector3(width,.075,.14),paint,false,false,axes,mesh.Finish.PAINT)
	var level := "%02d"%[plan.index+1]
	var target := "EXIT" if plan.index==0 else "HALL"
	for p in plan.portals:
		if p.normal==front: target = "BRIDGE"
	_label(sign_at+front*.073,axes,level+"   /   STAIRS",width-.22)
	_label(sign_at-front*.073,Basis(-side,UP,-front),level+"   /   "+target,width-.22)


func _label(p: Vector3, b: Basis, message: String, width: float) -> void:
	var label := Label3D.new()
	label.text = message
	label.modulate = Color("e2d8bf")
	label.font_size = 72
	label.pixel_size = minf(.0052,width/(message.length()*46.))
	label.outline_size = 0
	label.double_sided = false
	label.transform = Transform3D(b,p)
	mesh.add_child(label)


func _guard(edge: Plan.Vertical.Link) -> void:
	# Three protected sides. Keep the entire front apron open for turns.
	var rect := edge.opening
	var width := absf(rect.size.dot(plot.across))
	var length := absf(rect.size.dot(plot.direction))
	var c := rect.get_center()
	var far := Vector3(c.x,base.y,c.y)-front*(length*.5)
	for k: float in [-1.,1.]:
		var p := far+side*k*width*.5
		_rail(p,p+front*length)
	_rail(far-side*width*.5,far+side*width*.5)


func _rail(a: Vector3, b: Vector3) -> void:
	mesh._span(a+UP*.48,b+UP*.48,.08,.12,"485553")
	mesh._span(a+UP*.98,b+UP*.98,.09,.09,"bd8244",true)
	var segments := ceili(a.distance_to(b)/2.)
	for j in segments+1:
		mesh._box(a.lerp(b,float(j)/segments)+UP*.49,Vector3(.1,.99,.1),"445252",false,false,axes,mesh.Finish.STEEL)


func _service(plan: Plan) -> void:
	var f := plan.floor_data
	var c := f.equipment.get_center()
	var cabinet := Vector3(c.x,f.y,c.y)
	mesh._box(cabinet+UP*1.14,Vector3(2.45,2.28,2.4),"475758",true,false,axes,mesh.Finish.STEEL)
	for k: float in [-.32,.32]:
		_box(plan.cross.get_center().x,height-.26,plan.cross.get_center().y+k,plan.cross.size.x-WALL*2.,.21,.22,"665345" if k<0 else "43575a",false,mesh.Finish.STEEL)
	if plan.climbs.is_empty(): return
	var stair := plan.climbs[0]
	var point := stair.flights[0].start
	# A vertical wayfinding blade sits beside the first flight, outside the path.
	var mark := point-side*(stair.width*.5+.13)-front*.15
	mesh._box(mark+UP*1.18,Vector3(.19,2.36,.19),paint,false,false,axes,mesh.Finish.PAINT)
	mesh._box(mark+UP*2.24,Vector3(.2,.13,.2),"e6c797",false,false,axes,mesh.Finish.PAINT)


func _climb(edge: Plan.Vertical.Link) -> void:
	var center := edge.opening.get_center()
	var rear := Vector3(center.x,base.y,center.y)-front*absf(edge.opening.size.dot(plot.direction))*.5
	var width := absf(edge.opening.size.dot(plot.across))
	for k: float in [-1.,1.]:
		mesh._box(rear+side*k*(width*.5-.04)+UP*height*.5,Vector3(.2,height,.24),"495656",true,false,axes,mesh.Finish.STEEL)
	for pad in edge.landings:
		mesh._box(pad.get_center(),pad.size,"8a8780",true)
		var outer := front*signf((pad.get_center()-rear).dot(front)-absf(edge.opening.size.dot(plot.direction))*.5)
		var end := pad.get_center()+UP*.1+outer*absf(pad.size.dot(front))*.5
		_rail(end-side*width*.5,end+side*width*.5)
		for k: float in [-1.,1.]:
			var corner := end+side*k*width*.5
			_rail(corner,corner-outer*absf(pad.size.dot(front)))
	for flight in edge.flights:
		var a := flight.start
		var b := flight.finish
		var diff := b-a
		var along := diff.normalized()
		var lateral := UP.cross(along).normalized()
		var normal := along.cross(lateral)
		var slope := Basis(lateral,normal,along)
		# A continuous surface on the tread noses lets the same capsule walk
		# up and down without a jump or a special staircase controller.
		var mid := (a+b)*.5-normal*.085
		var size := Vector3(edge.width,.17,diff.length())
		mesh._collider(mid,size,slope)
		if flight.steps==0:
			mesh._box(mid,size,"737675",false,false,slope)
		else:
			var step := diff/flight.steps
			var depth := Vector2(step.x,step.z).length()
			for j in flight.steps:
				var p := a+step*(j+.5)-UP*.095
				mesh._box(p,Vector3(edge.width,.19+step.y,depth+.002),"85837c",false,false,axes)
				if j==0 or j==flight.steps-1:
					mesh._box(p+UP*(.104+step.y*.5),Vector3(edge.width,.018,depth*.42),"dba65e",false,false,axes,mesh.Finish.PAINT)
		for k: float in [-1.,1.]:
			var offset := lateral*k*edge.width*.5
			mesh._span(a+offset-UP*.1,b+offset-UP*.1,.11,.24,"465452")
			mesh._span(a+offset+UP*.91,b+offset+UP*.91,.065,.08,"bf8447",true)
			for t in [.05,.5,.95]:
				mesh._box(a.lerp(b,t)+offset+UP*.45,Vector3(.062,.90,.062),"3f5053",false,false,axes,mesh.Finish.STEEL)
