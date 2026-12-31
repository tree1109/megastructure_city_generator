extends MultiMeshInstance3D
## Diagram geometry only. The plan is the single source of heights and reservations.
const Space := preload("res://scripts/world/ring/local_space.gd")
enum { SHAPE, ROUTE, DOOR, CORE, SERVICE, DAMAGE, LABEL }
const LABELS := ["建築輪廓","主通道","入口與連接道","跨層交通","設備與維修縫","坍塌與落石","標註與尺寸"]
const COLORS := [Color("#94bdce"),Color("#56e8ce"),Color("#ffb45f"),Color("#c4a2ff"),Color("#78baff"),Color("#ff7668"),Color("#dbe7f0")]
const WALL := Color("#7399b0")
const GROUND := Color("#325365")
const Routes := preload("res://scripts/world/ring/vertical_routes.gd")
const TONES := [Color("#b49bff"),Color("#efb056"),Color("#6ad8f5")]
const DeckRoutes := preload("res://scripts/world/ring/deck_routes.gd")
var deck_net: DeckRoutes
var openings: Array[Rect2] = []
var network: Routes
var inspect_edge: Routes.Link
var profile := 0
var slopes := PackedVector2Array()
var shown := [true,true,true,true,true,true,true]
var boxes: Array[AABB] = []
var tints := PackedColorArray()
var labels: Array[Dictionary] = []
var axis := -1
var limit := 0.
var plot: Space.Plot
var wear := 0.
var after := false
var section := false


func _ready() -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/viewer/local_space.gdshader")
	material_override = material
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.mesh = BoxMesh.new()
	multimesh = mesh


func _add(r: Rect2, y: float, height: float, color: Color, slope := Vector2.ZERO) -> void:
	if section and (r.position[axis]>limit or r.end[axis]<limit): return
	boxes.append(AABB(Vector3(r.position.x,y,r.position.y),Vector3(r.size.x,height,r.size.y)))
	tints.append(color)
	slopes.append(slope)


func _rim(r: Rect2, y: float, w: float, h: float, color: Color) -> void:
	for x in [r.position.x,r.end.x-w]: _add(Rect2(x,r.position.y,w,r.size.y),y,h,color)
	for z in [r.position.y,r.end.y-w]: _add(Rect2(r.position.x+w,z,r.size.x-w*2,w),y,h,color)


func _label(p: Vector2, y: float, text: String, layer: int, offset: Vector2) -> void:
	labels.append({"point":Vector3(p.x,y,p.y),"text":text,"color":COLORS[layer],"offset":offset})


func _wall(r: Rect2, y: float, h: float, color: Color) -> void:
	for gap in openings:
		if not r.intersects(gap): continue
		# Drop a post within a doorway. Split long facade sections at both jambs.
		if r.size.x<1. and r.size.y<1.: return
		var along := int(r.size.y>r.size.x)
		var each := r
		each.size[along] = gap.position[along]-r.position[along]
		if each.has_area(): _wall(each,y,h,color)
		each.position[along] = gap.end[along]
		each.size[along] = r.end[along]-gap.end[along]
		if each.has_area(): _wall(each,y,h,color)
		return
	_add(r,y,h,color)


func _walls(f: Space.Floor) -> void:
	for link in deck_net.bridges:
		for port: DeckRoutes.Portal in [link.a,link.b]:
			if deck_net.deck.plots[port.plot]!=plot or absf(port.door.y-f.y)>.001: continue
			var mid := Vector2(port.door.x,port.door.z)
			openings.append(Rect2(mid-Vector2.ONE*1.5,Vector2.ONE*3.))
			if not shown[DOOR]: continue
			var out := Vector2(port.normal.x,port.normal.z)
			var side := out.orthogonal()*DeckRoutes.WIDTH*.5
			_add(Rect2(mid-side,out*4.+side*2.).abs(),f.y,.12,COLORS[DOOR])
			var other := link.b if port==link.a else link.a
			_label(mid+out*4.,f.y+.2,"連橋至 %s 棟 %02dF"%[String.chr(65+other.plot),other.floor_id+1],DOOR,Vector2(0,64))
	var r := plot.footprint(AABB(Vector3(f.outline.position.x,0,f.outline.position.y),Vector3(f.outline.size.x,1,f.outline.size.y)))
	var e := r.end
	var h := minf(2.1,f.clearance*.55)
	for x in [r.position.x,e.x-.45]:
		_wall(plot.project(Rect2(x,r.position.y,.45,r.size.y)),f.y,h,WALL)
	for z in [r.position.y,e.y-.45]:
		if f.entry.is_finite() and z>r.position.y:
			_wall(plot.project(Rect2(r.position.x,z,-f.width*.5-r.position.x,.45)),f.y,h,WALL)
			_wall(plot.project(Rect2(f.width*.5,z,e.x-f.width*.5,.45)),f.y,h,WALL)
		else:
			_wall(plot.project(Rect2(r.position.x,z,r.size.x,.45)),f.y,h,WALL)
	for i in 2:
		var n := ceili(r.size[i]/7.)
		for j in n+1:
			var p := r.position
			p[i] += (r.size[i]-.7)*j/n
			for k in 2:
				p[1-i] = r.position[1-i]+(r.size[1-i]-.7)*k
				if i==0 and k==1 and f.entry.is_finite() and absf(p.x+.35)<f.width*.5+.35: continue
				_wall(plot.project(Rect2(p,Vector2.ONE*.7)),f.y,h+.32,COLORS[SHAPE])


func _route(r: Rect2, y: float, color: Color, along: int) -> void:
	_add(r,y,.09,color.darkened(.52))
	var stripe := r
	stripe.size[1-along] = .14
	for edge in 2:
		stripe.position[1-along] = r.position[1-along]+(r.size[1-along]-.14)*edge
		_add(stripe,y+.09,.055,color)
	stripe.position[1-along] = r.get_center()[1-along]-.07
	stripe.size[along] = 1.
	for i in floori(r.size[along]/2.):
		stripe.position[along] = r.position[along]+i*2.+.5
		_add(stripe,y+.09,.04,color.lightened(.2))


func _door(f: Space.Floor, detailed: bool) -> void:
	var color: Color = COLORS[DAMAGE] if after and plot.road_cut else COLORS[DOOR]
	var lane := int(plot.direction.y!=0)
	var start := plot.street_start
	var broken := after and plot.road_cut
	if not is_nan(start): _add(plot.project(Rect2(start,Space.City.ACCESS-7,Space.City.HALF,14)),f.y-.3,.32,Color("#4a3037") if broken else Color("#283f50"))
	if detailed and not broken and not is_nan(start):
		for i in 21:
			_add(plot.project(Rect2(start+6.*i,Space.City.ACCESS,3.,.16)),f.y+.025,.025,Color("#688397"))
	_route(plot.approach,f.y+.04,color,lane)
	for x in [-f.width*.5-.45,f.width*.5]:
		_add(plot.project(Rect2(x,-.6,.45,1.2)),f.y,3.2,color)
	_add(plot.project(Rect2(-f.width*.5-.45,-.6,f.width+.9,1.2)),f.y+3.2,.48,color)
	if detailed:
		for j in 5:
			_add(plot.project(Rect2(-f.width*.5,8.+j*.6,f.width,.23)),f.y+.2,.025,color)
		_label(plot.entrance,f.y+2.,"主入口" if not (after and plot.road_cut) else "入口 · 斷路",DOOR,Vector2(80,38))


# Only the upper slab has a hole. The apron at the corridor end remains solid.
func _slab(f: Space.Floor, n: int, tint: Color, grid: bool) -> void:
	var pieces: Array[Rect2] = [f.outline]
	if n>0:
		for edge: Routes.Link in network.links[n-1]:
			if edge.reason!="": continue
			var next: Array[Rect2] = []
			for r in pieces:
				var hole := r.intersection(edge.opening)
				if not hole.has_area():
					next.append(r)
					continue
				for strip: Rect2 in [
					Rect2(r.position.x,r.position.y,r.size.x,hole.position.y-r.position.y),
					Rect2(r.position.x,hole.end.y,r.size.x,r.end.y-hole.end.y),
					Rect2(r.position.x,hole.position.y,hole.position.x-r.position.x,hole.size.y),
					Rect2(hole.end.x,hole.position.y,r.end.x-hole.end.x,hole.size.y)]:
					if strip.has_area(): next.append(strip)
			pieces = next
	for r in pieces:
		_add(r,f.y-Space.SLAB,Space.SLAB,tint)
		if not grid: continue
		for j in 2:
			var at := f.outline.position[j]+5.
			while at<r.end[j]:
				if at>=r.position[j]:
					var tick := r
					tick.position[j] = at
					tick.size[j] = .075
					_add(tick,f.y,.018,tint.lightened(.11))
				at += 5.


func _flight(edge: Routes.Link, flight: Routes.Flight, color: Color) -> void:
	var a := flight.start
	var b := flight.finish
	var delta := b-a
	var p := Vector2(a.x,a.z)
	var step := Vector2(delta.x,delta.z)
	var half := plot.across*edge.width*.5
	if edge.kind==Routes.LADDER:
		var rung := p
		for side: float in [-1.,1.]:
			var post := rung+half*side*.86
			_add(Rect2(post-Vector2.ONE*.065,Vector2.ONE*.13),a.y,delta.y,color)
		for i in flight.steps:
			var v := half*.86+plot.direction*.06
			_add(Rect2(rung-v,v*2.).abs(),a.y+delta.y*i/flight.steps,.085,color.lightened(.28))
	elif edge.kind==Routes.STAIR:
		for i in flight.steps:
			var v := p+step*i/flight.steps
			var r := Rect2(v-half,step/flight.steps+half*2.).abs()
			_add(r,a.y+delta.y*(i+1)/flight.steps-.22,.22,color.lightened(.13*(i%2)))
	else:
		var bounds := Rect2(p-half,step+half*2.).abs()
		var gradient := step.normalized()*delta.y
		# A longitudinal cut shows the whole incline, a transverse cut
		# shows its elevation at the slicing plane only.
		if section and gradient[axis]!=0.:
			var t := (limit-p[axis])/step[axis]
			_add(bounds,a.y+t*delta.y-.2,.2,color)
		else:
			_add(bounds,(a.y+b.y)*.5-.2,.2,color,gradient)
			for side: float in [-1.,1.]:
				var edge_pos := p+half*side
				_add(Rect2(edge_pos-plot.across*.08,step+plot.across*.16).abs(),(a.y+b.y)*.5,.12,color.lightened(.38),gradient)


func _connection(edge: Routes.Link, selected: bool, annotate: bool) -> void:
	var color: Color = TONES[edge.kind]
	if edge.blocked(profile,after)!="": color = COLORS[DAMAGE]
	if not selected: color = color.darkened(.38)
	for pad in edge.landings:
		_add(Rect2(pad.position.x,pad.position.z,pad.size.x,pad.size.z),pad.position.y,pad.size.y,color.lightened(.15))
	for flight in edge.flights: _flight(edge,flight,color)
	if annotate:
		var middle := edge.opening.get_center()
		var y := plot.floors[edge.level].y
		var tag: String = Routes.NAMES[edge.kind]+"  %02d→%02d F"%[edge.level+1,edge.level+2]
		_label(middle,y+plot.floors[edge.level].rise*.55,tag,CORE,Vector2(83,-57) if edge.kind==Routes.STAIR else Vector2(-93,-70))
		labels[-1].color = color


func _detail(edge: Routes.Link) -> void:
	var bay := edge.well
	var lane := int(plot.direction.y!=0)
	var apron := bay
	apron.size[lane] = bay.size[lane]-edge.opening.size[lane]
	if plot.direction[lane]>0: apron.position[lane] = edge.opening.end[lane]
	var center := bay.get_center()
	var bottom := plot.floors[edge.level].y
	var top := plot.floors[edge.level+1].y
	for y: float in [bottom,top]:
		var r := apron
		if plot.direction[lane]<0.: r.position[lane] -= 1.6
		r.size[lane] += 1.6
		_add(r,y-.3,.3,GROUND)
		_rim(r,y,.09,.045,COLORS[ROUTE])
		var index := edge.level+int(y==top)
		_label(r.get_center(),y,"%02d F   %.1f m"%[index+1,y],ROUTE,Vector2(-64,-48) if y==top else Vector2(85,30))
	_connection(edge,true,false)
	_label(center,(bottom+top)*.5,Routes.NAMES[edge.kind],CORE,Vector2(-107,-34))
	labels[-1].color = TONES[edge.kind]


func _floor(n: int, selected: bool, single: bool) -> void:
	var f := plot.floors[n]
	var y := f.y
	var r := f.outline
	if shown[SHAPE]:
		var tint := GROUND if selected else Color("#1f384b")
		if after: tint = tint.lerp(Color("#82694e"),wear*.45)
		_slab(f,n,tint,single)
		if single: _walls(f)
		elif section:
			_rim(r,y,.35,f.clearance,COLORS[SHAPE] if selected else WALL.darkened(.32))
		else: _rim(r,y,.25,.19,COLORS[SHAPE] if selected else WALL.darkened(.3))
		if single:
			_label(Vector2(r.get_center().x,r.position.y),y,"%.1f m"%r.size.x,SHAPE,Vector2(0,-33))
			_label(Vector2(r.end.x,r.get_center().y),y,"%.1f m"%r.size.y,SHAPE,Vector2(48,15))
	if shown[ROUTE]:
		var lane := int(plot.direction.y!=0)
		for i in f.routes.size():
			var path := f.routes[i]
			if single: _route(path,y+.02,COLORS[ROUTE],1-lane if i==1 else lane)
			else: _add(path,y,.42,COLORS[ROUTE] if selected else COLORS[ROUTE].darkened(.42))
		if selected and not section:
			var anchor := f.routes[1].get_center()-plot.across*f.routes[1].size[1-lane]*.3
			_label(anchor,y+.2,"主通道  %.1f m"%f.width,ROUTE,Vector2(-69,-44))
	if shown[CORE]:
		if n<network.links.size():
			for edge: Routes.Link in network.links[n]:
				_connection(edge,selected,single and edge.kind!=Routes.LADDER)
		elif single and n>0:
			for edge: Routes.Link in network.links[n-1]:
				_connection(edge,true,edge.kind!=Routes.LADDER)
	if shown[SERVICE]:
		_add(f.service,y,.18,COLORS[SERVICE].darkened(.32))
		_add(f.equipment,y,1.9,COLORS[SERVICE])
		if single: _label(f.equipment.get_center(),y+2.,"設備",SERVICE,Vector2(-51,-37))
	if after and shown[DAMAGE] and f.debris.has_area():
		_add(f.debris,y,1.3,COLORS[DAMAGE])
		if single: _label(f.debris.get_center(),y+1.3,"落石",DAMAGE,Vector2(45,36))
	if shown[DOOR] and f.entry.is_finite(): _door(f,single)


func rebuild(data: Space, index: int, current: bool, number: int, mode: int, cut: float) -> void:
	openings.clear()
	if not deck_net or deck_net.deck!=data: deck_net = DeckRoutes.new(data)
	boxes.clear()
	tints.clear()
	slopes.clear()
	labels.clear()
	after = current
	section = mode in [3,4]
	axis = 1 if mode==3 else 0
	limit = cut
	var floors := data.floors_at(index,current)
	if floors.is_empty():
		var p := Vector2(data.key.x,data.key.z)*Space.Volume.BAY
		var rect := Rect2(p,Vector2.ONE*Space.Volume.BAY)
		var lost := current and data.record and data.record.broken
		if not lost and shown[SHAPE]: _add(rect,data.key.y-1.,1.,GROUND)
		if not lost or shown[DAMAGE]: _rim(rect,data.key.y,3.,1.,COLORS[DAMAGE] if lost else WALL)
	else:
		wear = data.record.after.wear
		plot = data.plots[index]
		if mode==5 and inspect_edge:
			if shown[CORE]: _detail(inspect_edge)
		elif mode<2:
			_floor(number,true,true)
		else:
			for i in floors.size():
				if i>number and not section: break
				_floor(i,i==number,false)
	multimesh.instance_count = boxes.size()
	for i in boxes.size():
		var box := boxes[i]
		var basis := Basis.from_scale(box.size)
		basis.x.y = slopes[i].x
		basis.z.y = slopes[i].y
		multimesh.set_instance_transform(i,Transform3D(basis,box.get_center()))
		multimesh.set_instance_color(i,tints[i])
