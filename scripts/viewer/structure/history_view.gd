extends VBoxContainer
## Common inspection geometry and palette for the solid, cutaway and section.
const History := preload("res://scripts/world/ring/site_history.gd")
const Slabs := preload("res://scripts/world/view/deck_surface_batch.gd")
var forms: Dictionary[int,Slabs.Terrace] = {}
const Volume := History.Volume
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
enum { CITY, DAMAGE, LIGHT, RAIN, DEPTH, WEAR, GREEN }
const LABELS := ["都市全貌","坍塌與落石","日照","雨水與滲漏","距外層","風化","植被覆蓋"]
const LOW := Color("#425769")
const HIGH := [Color("#97d683"),Color("#fa7464"),Color("#ffde80"),Color("#57daff"),Color("#d7abff"),Color("#ff9252"),Color("#91ef72")]
const NONE := Vector3i(-1,-1,-1)
var data: History
var era: Array[Button] = []
var channel := OptionButton.new()
var legend := Label.new()
var summary := Label.new()
var jump := Button.new()
var details := Label.new()
var after := true
var boxes: Array[AABB] = []
var colors := PackedColorArray()
var keys: Array[Vector3i] = []
var owners: Dictionary[int,History.City.Site] = {}
var examples: Array[Vector3i] = []
var index := 0
var selected := NONE
signal changed
signal focused(key: Vector3i)


func _ready() -> void:
	var row := HBoxContainer.new()
	add_child(row)
	for i in 2:
		var b := Button.new()
		b.text = "演化前" if i==0 else "演化後"
		b.size_flags_horizontal = SIZE_EXPAND_FILL
		b.toggle_mode = true
		b.pressed.connect(_compare.bind(i==1))
		era.append(b)
		row.add_child(b)
	for title in LABELS: channel.add_item(title)
	add_child(channel)
	channel.item_selected.connect(func(_id): changed.emit())
	for label in [legend,summary,details]:
		label.add_theme_font_size_override("font_size",14)
		label.modulate = Color("#bcd3d8")
		add_child(label)
	jump.text = "定位下一處破口"
	jump.pressed.connect(_jump)
	add_child(jump)
	move_child(details,-1)


func load_city(city: History.City, nets: Dictionary, prepared: History = null) -> void:
	if data and data.city==city: return
	data = prepared if prepared else History.new(city,nets)
	index = 0
	examples.clear()
	selected = NONE
	for p in city.plan.parcels:
		var r := data.decks[p]
		if r.before.depth>0. and r.after.depth==0. and not r.broken: examples.append(p)
	for p in city.plan.parcels:
		if data.fallen.has(p): examples.append(p)
	jump.disabled = examples.is_empty()


func _jump() -> void:
	var p := examples[index%examples.size()]
	index += 1
	describe(p)
	focused.emit(p)


func _compare(current: bool) -> void:
	after = current
	changed.emit()


func _color(r: History.Record) -> Color:
	var s := r.after if after else r.before
	var intensity := 0.
	match channel.selected:
		CITY:
			var base := Color("#8aabb9").lerp(Color("#cf804d"),s.wear)
			return base.lerp(Color("#87c983"),smoothstep(.10,.75,s.green))
		DAMAGE:
			if not after: return Color("#93aab7")
			return Color("#ffc570") if r.debris else LOW.lerp(Color("#cb8864"),r.stress*.5)
		LIGHT: intensity = s.light
		RAIN: intensity = s.rain+s.leak
		DEPTH: intensity = s.depth/1000.
		WEAR: intensity = s.wear
		GREEN: intensity = s.green
	return LOW.lerp(HIGH[channel.selected],clampf(intensity,0.,1.))


func _add(box: AABB, color: Color, p: Vector3i) -> void:
	boxes.append(box)
	colors.append(color)
	keys.append(p)


const UNIT := AABB(-Vector3.ONE*.5,Vector3.ONE)


# The section shader needs the leading corner in plan metres, including
# rotation. A zero here squashes whole towers behind the cut onto its face.
static func append_cores(mesh: MultiMesh, start: int, shells: Array[Transform3D], inks: PackedColorArray) -> void:
	for i in shells.size():
		var t := shells[i]
		var low := (t*UNIT).position
		mesh.set_instance_transform(start+i,t)
		mesh.set_instance_color(start+i,inks[i])
		mesh.set_instance_custom_data(start+i,Color(Volume.CORE,low.x,low.z,0.))
	mesh.visible_instance_count = start+shells.size()


func rebuild(shells: Array[Transform3D], batch: Slabs, inks: PackedColorArray) -> MultiMesh:
	forms.clear()
	var drawn := {}
	boxes.clear()
	colors.clear()
	keys.clear()
	owners.clear()
	var city := data.city
	for i in 2:
		era[i].set_pressed_no_signal(after==(i==1))
		era[i].modulate = Color("#ffcf85") if after==(i==1) else Color("#b0cad4")
	legend.modulate = HIGH[channel.selected]
	legend.text = "灰藍  原貌   橙  風化   綠  植被" if channel.selected==CITY else "深灰  0%   →   亮色  100%"
	if channel.selected==DEPTH: legend.text = "外露  0 m   →   深層  1 km+"
	if channel.selected==DAMAGE: legend.text = "紅框  坍塌   金色  落石"
	var severed := data.severed
	summary.text = "第 %d 年   ·   樓板 %d 片\n建築 %d 棟"%[
		History.PRESENT if after else History.DECAY,city.plan.parcels.size()-(data.breaches if after else 0),
		city.sites.size()-(data.lost_sites if after else 0)]
	if after:
		summary.text += "\n坍塌 %d 片   新露天 %d 片\n中斷  道路 %d   運輸 %d\n          供水 %d   供電 %d"%[
			data.breaches,data.exposed,severed[0],severed[1],severed[2],severed[3]]
	if selected!=NONE: describe(selected)
	else: details.text = ""
	for part in city.plan.volume.pieces:
		if part.kind>=Volume.SECONDARY:
			if channel.selected==CITY: _add(part.box,Color("#4b6877"),NONE)
			continue
		if part.kind!=Volume.DECK: continue
		var box := part.box
		var p := Vector3i(roundi(box.position.x/Volume.BAY),roundi(box.end.y),roundi(box.position.z/Volume.BAY))
		var r := data.decks[p]
		if after and r.broken:
			if channel.selected in [DAMAGE,CITY] and not city.plan.volume.has_cutout(p):
				# Mark the former footprint, leaving the actual hole open.
				for edge in [0.,Volume.BAY-10.]:
					_add(AABB(box.position+Vector3(edge,0,0),Vector3(10,18,Volume.BAY)),HIGH[DAMAGE],p)
					_add(AABB(box.position+Vector3(10,0,edge),Vector3(Volume.BAY-20,18,10)),HIGH[DAMAGE],p)
			continue
		if batch and channel.selected==CITY:
			var form := Slabs.Terrace.new(city,p,data if after else null,false)
			forms[boxes.size()] = form
			batch.append(form,_color(r))
		elif batch and city.plan.volume.has_cutout(p):
			# Thematic layers show the surveyed plate, not its lattice bay.
			drawn[boxes.size()] = true
			batch.append_plate(city.plan.volume.deck_outline(p),_band_box(box),_color(r))
		_add(box if channel.selected==CITY else _band_box(box),_color(r),p)
	if channel.selected==CITY:
		for site in city.sites:
			var r := data.decks[site.key]
			if after and r.broken: continue
			var tint := Color("#afbfca")
			if after:
				tint = tint.lerp(Color("#bf825c"),r.after.wear).lerp(Color("#7ea479"),r.after.green*.6)
			for box in site.parts:
				owners[boxes.size()] = site
				_add(box,tint,site.key)
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = BoxMesh.new()
	mesh.instance_count = boxes.size()+shells.size()
	var count := 0
	for i in boxes.size():
		# Preserve the original indices for the section and object picker.
		if forms.has(i) or drawn.has(i): continue
		var b := boxes[i]
		mesh.set_instance_transform(count,Transform3D(Basis.from_scale(b.size),b.get_center()))
		mesh.set_instance_color(count,colors[i])
		mesh.set_instance_custom_data(count,Color(0,b.position.x,b.position.z,0))
		count += 1
	append_cores(mesh,count,shells,inks)
	return mesh


func _band_box(box: AABB) -> AABB:
	return AABB(box.position,box.size+Vector3.UP*Overlay.BAND)


func describe(p: Vector3i) -> String:
	selected = p
	var r := data.decks[p]
	var s := r.after if after else r.before
	var name: String = Overlay.NAMES[data.city.plan.parcels[p].primary]
	details.text = "%s   ·   Y %d m"%[name,p.y]
	if r.core_supported: details.text += "   ·   核心柱承托"
	for event in r.events:
		if after or event.year<=History.DECAY:
			details.text += "\n%d  %s · %s"%[event.year,event.cause,event.result]
	if after and r.broken: return "%s    Y %d m    ·    第 %d 年坍塌    ·    建築與路段已失去支撐"%[name,p.y,r.broken]
	var values := "日照 %.0f%%   雨水 %.0f%%   滲漏 %.0f%%\n風化 %.0f%%   植被 %.0f%%"%[s.light*100.,s.rain*100.,s.leak*100.,s.wear*100.,s.green*100.]
	details.text += "\n距外層 %.0f m\n"%s.depth+values
	return "%s   Y %d m   ·   "%[name,p.y]+values.replace("\n","   ")


func inspect(origin: Vector3, direction: Vector3, axis: int, limit: float) -> String:
	var distance := INF
	var picked := NONE
	for i in boxes.size():
		var b := boxes[i]
		if b.position[axis]>=limit or keys[i]==NONE: continue
		b.size[axis] = minf(b.size[axis],limit-b.position[axis])
		var hit = b.intersects_ray(origin,direction)
		if hit!=null and origin.distance_squared_to(hit)<distance:
			var key := keys[i]
			if not owners.has(i) and data.city.plan.volume.has_cutout(key):
				if not data.city.plan.volume.contains_deck_xz(key,hit): continue
			distance = origin.distance_squared_to(hit)
			picked = key
	return describe(picked) if picked!=NONE else ""


func draw_slice(view: Control, axis: int, offset: float, base: Vector2, ratio: float, hover: Vector2, ghost: bool) -> String:
	var along := 0 if axis==2 else 2
	var picked := NONE
	for i in boxes.size():
		var b := boxes[i]
		if b.position[axis]>offset or b.end[axis]<=offset: continue
		if keys[i]!=NONE and not owners.has(i) and b.size[along]==Volume.BAY:
			var span := data.city.plan.volume.section_span(keys[i],axis,offset)
			if span==Vector2.ZERO: continue
			b.position[along] = span.x
			b.size[along] = span.y-span.x
		var rect := Rect2(base+Vector2(b.position[along],-b.end.y)*ratio,Vector2(b.size[along],b.size.y)*ratio)
		view.draw_rect(rect,Color(colors[i],.36) if ghost else colors[i])
		if rect.has_point(hover) and keys[i]!=NONE: picked = keys[i]
	if selected!=NONE and floori(offset/Volume.BAY)==selected[axis]:
		var at := base+Vector2(selected[along]*Volume.BAY,-selected.y)*ratio
		view.draw_rect(Rect2(at-Vector2(1,5),Vector2(Volume.BAY*ratio+2,10)),Color("#ffefb5"),false,1.5)
	return describe(picked) if picked!=NONE else ""
