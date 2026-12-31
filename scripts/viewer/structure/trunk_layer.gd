extends Node3D
## Elevated trunks, high-speed rail and the bridges between megastructures in
## the site viewer. Same parts as the live skyline, one batch per 4 km plan.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const View := preload("res://scripts/world/view/trunk_view.gd")
const Viaducts := preload("res://scripts/world/ring/viaducts.gd")
const Bridge := preload("res://scripts/world/view/viaduct_view.gd")
const Plan := View.Plan
const ROAD := Color("#f7b254") # Same marks as the terrain map.
const RAIL := Color("#60e2ec")
const IDLE := Color("#b9743c")
const SPAN := Color("#e052d0")
enum { TRUNK, LIVE, SEALED, BRIDGE }
const LABELS := ["高架公路","高速鐵路  ·  運行中","高速鐵路  ·  停駛","跨巨構大橋"]


class Batch:
	var transforms: Array[Transform3D] = []
	var colors := PackedColorArray()
	var kinds := PackedByteArray()
	var ways := PackedByteArray() # Carriageways and rails, also traced through the city. 2 hides below a road.
	var levels := PackedFloat32Array() # Deck that carries the part, or its own foot.

	func add(t: Transform3D,color: Color,kind: int,level: float,way := 0) -> void:
		transforms.append(t)
		colors.append(color)
		kinds.append(kind)
		levels.append(level)
		ways.append(way)

	func estimated_bytes() -> int: return transforms.size()*(80+48+16+1+1+4)


var boxes := MultiMeshInstance3D.new()
var traces := MultiMeshInstance3D.new()
var trace := ShaderMaterial.new()
var cuts: Array[PackedVector2Array] = [] # Along the section, height upwards.
var cut_ids := PackedInt32Array()
var _batch: Batch
var _only := -1
var _shown := PackedInt32Array()


func _init() -> void:
	add_child(boxes)
	add_child(traces)
	trace.shader = preload("res://shaders/viewer/trunk_trace.gdshader")
	traces.material_override = trace


# Safe on a worker while nothing else reads the volume.
static func collect(volume: Volume,after: bool) -> Batch:
	var batch := Batch.new()
	var site = volume.trunks
	var bays := {}
	for bay: Vector2i in site._steps: bays[bay] = true
	for bay: Vector2i in bays:
		if bay.x<0 or bay.y<0 or bay.x>=Volume.SIDE or bay.y>=Volume.SIDE: continue
		var decks := PackedInt32Array()
		for y in volume.cell_at(bay.x,bay.y).floors: if site.carried(Vector3i(bay.x,y,bay.y)): decks.append(y)
		for part in View.new(volume,bay,after,2).parts:
			var width: float = part.t.basis.x.length()
			var road: bool = absf(width-Plan.HALF*2.)<.01 or absf(width-View.Site.Links.HALF*2.)<.01
			batch.add(part.t,ROAD if road else Color(part.ink),TRUNK,_level(part.t,decks),int(road))
	for section in site.sections:
		var line = section.line
		if line.link or not line.rail: continue
		for n in range(section.first,section.last):
			var a: Vector3 = line.points[n]+section.shift
			var b: Vector3 = line.points[n+1]+section.shift
			var bay := Vector2i(floori((a.x+b.x)*.5/Volume.BAY),floori((a.z+b.z)*.5/Volume.BAY))
			if not Rect2i(0,0,Volume.SIDE,Volume.SIDE).has_point(bay) or (after and section.lost((n+.5)*line.step)): continue
			var down: Vector3 = Vector3.UP*(line.drop()+1.4)
			var t := Transform3D(Basis.looking_at(b-a)*Basis.from_scale(Vector3(13.,4.,a.distance_to(b))),(a+b)*.5-down)
			var level: int = line.level_at((n+.5)*line.step)
			batch.add(t,RAIL if line.alive else IDLE,LIVE if line.alive else SEALED,level if level>=0 else t.origin.y-2.,2 if line.road else 1)
	var roads := Viaducts.new(volume)
	if roads.list.is_empty(): return batch
	for z in Volume.SIDE:
		for x in Volume.SIDE:
			for part in Bridge.new(roads,Vector2i(x,z),after,false).parts:
				batch.add(part.t,Color(part.ink).lerp(SPAN,.55),BRIDGE,_foot(part.t),int(part.finish==Bridge.ASPHALT))
	return batch


static func _foot(t: Transform3D) -> float:
	return t.origin.y-.5*(absf(t.basis.x.y)+absf(t.basis.y.y)+absf(t.basis.z.y))


static func _level(t: Transform3D,decks: PackedInt32Array) -> float:
	var foot := _foot(t)
	for y in decks: if foot>y-8. and foot<y+Plan.ROOM+40.: return y
	return foot


# A single level keeps only what stands on it.
func rebuild(batch: Batch,level := -1) -> void:
	if batch==_batch and level==_only: return
	_only = level
	_batch = batch
	_shown.clear()
	cuts.clear()
	cut_ids.clear()
	for i in batch.transforms.size(): if level==-1 or absf(batch.levels[i]-level)<9.: _shown.append(i)
	boxes.multimesh = _mesh(_shown)
	var ways := PackedInt32Array()
	for i in _shown: if batch.ways[i]: ways.append(i)
	traces.multimesh = _mesh(ways,Plan.RAIL+4.)


# The trace lifts the rails to their carriageway, or they would hide below it.
func _mesh(ids: PackedInt32Array,lift := 0.) -> MultiMesh:
	if ids.is_empty(): return null
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = BoxMesh.new()
	mesh.instance_count = ids.size()
	for i in ids.size():
		var n := ids[i]
		var t := _batch.transforms[n]
		if _batch.ways[n]==2: t.origin.y += lift
		var corner := t.origin-(t.basis.x.abs()+t.basis.y.abs()+t.basis.z.abs())*.5
		mesh.set_instance_transform(i,t)
		mesh.set_instance_color(i,_batch.colors[n])
		# Negative kind: a level cap follows the supporting deck, as for facilities.
		mesh.set_instance_custom_data(i,Color(-2.,corner.x,corner.z,_batch.levels[n]))
	return mesh


func clip(axis: int,limit: float,ceiling: float) -> void:
	trace.set_shader_parameter("axis",axis)
	trace.set_shader_parameter("limit",limit)
	trace.set_shader_parameter("ceiling",ceiling if is_finite(ceiling) else 1e7)


func paint(material: Material) -> void: boxes.material_override = material


# Outline of every box where the section plane passes through it.
func section(axis: int,offset: float) -> void:
	cuts.clear()
	cut_ids.clear()
	if not _batch: return
	for n in _shown:
		var t := _batch.transforms[n]
		var b := t.basis
		if absf(t.origin[axis]-offset)>.5*(absf(b.x[axis])+absf(b.y[axis])+absf(b.z[axis])): continue
		var hits := PackedVector2Array()
		for i in 3:
			var edge := b[i]
			if absf(edge[axis])<.0001: continue
			for j in 4:
				var mid := t.origin+b[(i+1)%3]*((j&1)-.5)+b[(i+2)%3]*((j>>1)-.5)
				var s := (offset-mid[axis])/edge[axis]
				if absf(s)<=.5: hits.append(Vector2(mid[2-axis]+edge[2-axis]*s,mid.y+edge.y*s))
		if hits.size()<3: continue
		var hull := Geometry2D.convex_hull(hits)
		if hull.size()<4: continue
		hull.resize(hull.size()-1)
		cuts.append(hull)
		cut_ids.append(n)


func draw_cut(canvas: Control,base: Vector2,scale_m: float,hover: Vector2) -> String:
	var info := ""
	var frame := Transform2D(Vector2.RIGHT*scale_m,Vector2.UP*scale_m,base)
	for i in cuts.size():
		var shape := frame*cuts[i]
		if not Geometry2D.triangulate_polygon(shape).is_empty(): canvas.draw_colored_polygon(shape,_batch.colors[cut_ids[i]])
		# Thin girders stay visible when the whole height is fitted in.
		canvas.draw_polyline(shape,_batch.colors[cut_ids[i]],2.5)
		if Geometry2D.is_point_in_polygon(hover,shape): info = "%s    Y %.0f m"%[LABELS[_batch.kinds[cut_ids[i]]],_batch.transforms[cut_ids[i]].origin.y]
	return info
