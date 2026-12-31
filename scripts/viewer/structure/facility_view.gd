extends Node3D
## Exterior-only sites do not have a City.Site or an interior. Draw the same
## bay-owned parts as the live skyline, separately from the street plots.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const City := preload("res://scripts/world/ring/city_blocks.gd")
const History := preload("res://scripts/world/ring/site_history.gd")
const Terrace := preload("res://scripts/world/view/deck_surface_batch.gd").Terrace
const Yard := preload("res://scripts/world/ring/industrial_yard.gd")
const Sewage := preload("res://scripts/world/ring/sewage_works.gd")
const Special := preload("res://scripts/world/ring/special_works.gd")
const Form := preload("res://scripts/world/ring/autofactory.gd")
const Station := V.Factories.Station
const UNIT := AABB(-Vector3.ONE*.5,Vector3.ONE)
const WINDOW := Rect2i(0,0,V.SIDE,V.SIDE)
var boxes := MultiMeshInstance3D.new()
var drums := MultiMeshInstance3D.new()
var transforms: Array[Transform3D] = []
var bounds: Array[AABB] = []
var labels := PackedStringArray()
var colors := PackedColorArray()
var levels := PackedFloat32Array()
var round_ids := PackedInt32Array()
var box_ids := PackedInt32Array()
var highest := -INF
var kinds := PackedStringArray()
var section_kinds := PackedStringArray()
var section_ids := PackedInt32Array()


func _init() -> void:
	add_child(boxes)
	add_child(drums)


func paint(material: Material) -> void:
	boxes.material_override = material
	drums.material_override = material


func estimated_bytes() -> int:
	# One GPU instance, transform, bounds, colour and index per part.
	return transforms.size()*(80+48+24+16+4+4)


func _add(t: Transform3D, tube: bool, ink: String, label: String, base_y: float) -> void:
	if tube: round_ids.append(transforms.size())
	else: box_ids.append(transforms.size())
	transforms.append(t)
	levels.append(base_y)
	var box := t*UNIT
	bounds.append(box)
	highest = maxf(highest,box.end.y)
	colors.append(Color(ink))
	if labels.is_empty() or labels[-1]!=label:
		var kind := label.get_slice("  ·  ",0)
		if not kinds.has(kind): kinds.append(kind)
	labels.append(label)


func _parts(parts: Array, label: String, base_y: float) -> void:
	for part: Yard.Part in parts:
		_add(part.frame.scaled_local(part.size),part.round_body,part.ink,label,base_y)


func _batch(ids: PackedInt32Array, tube: bool) -> MultiMesh:
	if ids.is_empty(): return null
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	if tube:
		var shape := CylinderMesh.new()
		shape.height = 1.
		shape.radial_segments = 16
		shape.rings = 0
		mesh.mesh = shape
	else: mesh.mesh = BoxMesh.new()
	mesh.instance_count = ids.size()
	for i in ids.size():
		var j := ids[i]
		var p := bounds[j].position
		mesh.set_instance_transform(i,transforms[j])
		mesh.set_instance_color(i,colors[j])
		# Negative kind marks whole facilities. Fade by supporting deck, not roof height.
		mesh.set_instance_custom_data(i,Color(-1.,p.x,p.z,levels[j]))
	return mesh


func clear() -> void:
	boxes.multimesh = null
	drums.multimesh = null
	transforms.clear()
	levels.clear()
	bounds.clear()
	colors.clear()
	labels.clear()
	round_ids.clear()
	box_ids.clear()
	kinds.clear()
	section_kinds.clear()
	section_ids.clear()
	highest = -INF


func rebuild(plan: City.Plan, mask: int, city: City = null, history: History = null,
		level := -1, shown: Array[bool] = [], ground := true) -> void:
	clear()
	var v := plan.volume
	var industry := bool(mask & (1<<City.Plan.INDUSTRY)) and (shown.is_empty() or shown[City.WORKS])
	for lot in v.factories.lots:
		if level!=-1 and (not lot.deck or lot.y!=level): continue
		if not lot.deck and not ground: continue
		if lot.airport:
			if not (mask & (1<<City.Plan.INDUSTRY)) or (not shown.is_empty() and not shown[City.SUBSTATION if lot.airport is Station else City.STATION]): continue
			for bay: Vector2i in lot.airport.pieces:
				if not WINDOW.has_point(bay): continue
				var key := Vector3i(bay.x,int(lot.y),bay.y)
				if history and history.fallen.has(key): continue
				var form := Terrace.new(city,key,history) if history else null
				_parts(lot.airport.standing(bay,form,true),"%s  ·  Y %d m"%["受電變電站" if lot.airport is Station else "機場",lot.y],lot.y)
		elif industry:
			var label := "自律工廠  ·  %s  ·  Y %d m  ·  高 %.0f m"%[Form.NAMES[lot.style],lot.y,lot.height]
			for bay: Vector2i in lot.pieces:
				if not WINDOW.has_point(bay): continue
				for part: Form.Part in lot.pieces[bay]:
					if part.coarse: _add(part.t,part.drum,part.ink,label,lot.y)
	if ground and level==-1 and (mask & (1<<City.Plan.UTILITY)) and (shown.is_empty() or shown[City.PLANT]):
		for yard in v.routes.works.yards:
			if yard.unit and WINDOW.has_point(yard.cell):
				_parts(Yard.new(yard,yard.unit.level,history!=null,false).parts,"地面處理廠  ·  "+Sewage.NAMES[yard.unit.step],yard.unit.level)
		for plant in v.routes.works.sewage.plants:
			for pipe in plant.conduits:
				if WINDOW.has_point(pipe.cell): _parts(Sewage.conduit(pipe,false),"地面處理廠  ·  汙水主管",v.bottom)
	if city:
		for key in city.special:
			if level!=-1 and key.y!=level: continue
			if history and history.fallen.has(key): continue
			if not (mask & (1<<plan.parcels[key].primary)): continue
			var stress := history.decks[key].stress if history else 0.
			for lot: City.Special.Lot in city.special[key]:
				var kind: int = [City.PLANT,City.GREENHOUSE,City.WORKS,City.WORKS,City.WORKS,City.GREENHOUSE][lot.kind]
				if not shown.is_empty() and not shown[kind]: continue
				_parts(Special.new(lot,stress,history!=null,false).parts,City.Special.NAMES[lot.kind]+"  ·  Y %d m"%key.y,key.y)
		for key in city.quarantine.faces:
			if level!=-1 and key.y!=level: continue
			if history and history.fallen.has(key): continue
			if not (mask & (1<<plan.parcels[key].primary)): continue
			_parts(city.quarantine.standing(key,Terrace.new(city,key,history),history!=null,true),"隔離封鎖區  ·  Y %d m"%key.y,key.y)
	boxes.multimesh = _batch(box_ids,false)
	drums.multimesh = _batch(round_ids,true)


func section(axis: int, offset: float) -> void:
	section_kinds.clear()
	section_ids.clear()
	for i in bounds.size():
		var box := bounds[i]
		if offset<box.position[axis] or offset>=box.end[axis]: continue
		section_ids.append(i)
		var kind := labels[i].get_slice("  ·  ",0)
		if not section_kinds.has(kind): section_kinds.append(kind)


func draw_cut(canvas: Control, axis: int, base: Vector2, scale_m: float, hover: Vector2) -> String:
	var info := ""
	var along := 2-axis
	for i in section_ids:
		var box := bounds[i]
		var rect := Rect2(base+Vector2(box.position[along],-box.end.y)*scale_m,Vector2(box.size[along],box.size.y)*scale_m)
		canvas.draw_rect(rect,colors[i])
		if rect.has_point(hover): info = labels[i]
	return info
