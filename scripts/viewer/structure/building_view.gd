extends MultiMeshInstance3D
## One set of boxes for instancing, hit testing and exact vertical sections.
const Buildings := preload("res://scripts/world/ring/city_blocks.gd")
const Overlay := preload("res://scripts/viewer/structure/district_overlay.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const NAMES := Buildings.NAMES
const COLORS := [Color("#76ccff"),Color("#ffab59"),Color("#fc87ca"),Color("#4ff1b1"),Color("#ffe764"),
	Overlay.COLORS[5],Overlay.COLORS[6],Overlay.COLORS[7],Overlay.COLORS[8],Overlay.COLORS[9],Overlay.COLORS[10]]
const STREET := Color("#b4c9ce")
var data: Buildings
var shown: Array[bool] = []
var level := -1
var boxes: Array[AABB] = []
var owners: Array[Buildings.Site] = []
var section_ids := PackedInt32Array()
var section_count := 0
var selected: Array[Buildings.Site] = []
var material := ShaderMaterial.new()
var axis := 2
var limit := 0.


func _init() -> void:
	shown.resize(NAMES.size())
	shown.fill(true)


func _ready() -> void:
	material.shader = preload("res://shaders/viewer/structure_frame.gdshader")
	material_override = material


func _add(box: AABB, site: Buildings.Site = null) -> void:
	boxes.append(box)
	owners.append(site)


func rebuild() -> void:
	boxes.clear()
	owners.clear()
	selected.clear()
	for road in data.streets:
		if level!=-1 and road.get_center().y!=level: continue
		road.position.y += 7.
		road.size.y = 2.
		_add(road)
	for site in data.sites:
		if not shown[site.kind] or (level!=-1 and site.key.y!=level): continue
		selected.append(site)
		var drive := AABB(site.entry,Vector3.ZERO).expand(site.tap).grow(3.)
		drive.position.y += 3.
		drive.size.y = 1.5
		_add(drive)
		for part in site.parts: _add(part,site)
	var mesh := MultiMesh.new()
	mesh.transform_format = MultiMesh.TRANSFORM_3D
	mesh.use_colors = true
	mesh.use_custom_data = true
	mesh.mesh = BoxMesh.new()
	mesh.instance_count = boxes.size()
	for i in boxes.size():
		var box := boxes[i]
		mesh.set_instance_transform(i,Transform3D(Basis.from_scale(box.size),box.get_center()))
		mesh.set_instance_color(i,COLORS[owners[i].kind] if owners[i] else STREET)
		mesh.set_instance_custom_data(i,Color(0,box.position.x,box.position.z,0))
	multimesh = mesh
	var bottom := data.plan.volume.bottom
	material.set_shader_parameter("min_y",bottom)
	material.set_shader_parameter("range_m",data.top-bottom)


func section(mode: int, cut_axis: int, distance: float) -> void:
	axis = cut_axis
	limit = distance+.25 if mode==1 else float(Volume.SPAN)
	material.set_shader_parameter("axis",axis)
	material.set_shader_parameter("cut",mode==1)
	material.set_shader_parameter("offset_m",limit)
	section_ids.clear()
	section_count = 0
	if mode!=2: return
	var last: Buildings.Site
	for i in boxes.size():
		var box := boxes[i]
		if distance<box.position[axis] or distance>=box.end[axis]: continue
		section_ids.append(i)
		if owners[i] and owners[i]!=last:
			section_count += 1
			last = owners[i]


func describe(site: Buildings.Site) -> String:
	var lot := data.plan.parcels[site.key]
	var district: String = Overlay.NAMES[lot.primary]
	var slot := lot.uses.find(site.kind)
	if slot>=0 and lot.uses.size()>1:
		district += " · 本用途 %d%%"%lot.shares[slot]
	var connections := PackedStringArray(["道路"])
	if site.frontage & Buildings.FREIGHT: connections.append("貨運")
	if site.frontage & Buildings.WATER: connections.append("水管")
	if site.frontage & Buildings.POWER: connections.append("電網")
	var dims := site.bounds.size
	return "%s  /  %s    ·    Y %d m    ·    占地 %d × %d m    高 %d m    ·    臨接 %s"%[
		NAMES[site.kind],district,site.key.y,dims.x,dims.z,dims.y,"、".join(connections)]


func _hit_distance(box: AABB, origin: Vector3, direction: Vector3) -> float:
	if box.position[axis]>=limit: return INF
	box.size[axis] = minf(box.size[axis],limit-box.position[axis])
	var hit = box.intersects_ray(origin,direction)
	return origin.distance_squared_to(hit) if hit!=null else INF


func pick(camera: Camera3D, point: Vector2, opaque := true) -> String:
	var site := pick_site(camera,point,opaque)
	return describe(site) if site else ""


func pick_site(camera: Camera3D, point: Vector2, opaque := true) -> Buildings.Site:
	var origin := camera.project_ray_origin(point)
	var direction := camera.project_ray_normal(point)
	var best := INF
	var result: Buildings.Site
	for i in boxes.size():
		if not owners[i]: continue
		var distance := _hit_distance(boxes[i],origin,direction)
		if distance<best:
			best = distance
			result = owners[i]
	if opaque and result:
		for part in data.plan.volume.pieces:
			if level!=-1 and (part.kind!=Volume.DECK or part.box.end.y!=level): continue
			if _hit_distance(part.box,origin,direction)<best: return null
	return result


func draw_slice(canvas: Control, base: Vector2, ratio: float, hover: Vector2) -> String:
	var along := 0 if axis==2 else 2
	var info := ""
	for i in section_ids:
		var box := boxes[i]
		var p := base+Vector2(box.position[along],-box.end.y)*ratio
		var rect := Rect2(p,Vector2(box.size[along]*ratio,maxf(1.,box.size.y*ratio)))
		var site := owners[i]
		if not site:
			canvas.draw_rect(rect,STREET)
			continue
		var color: Color = COLORS[site.kind]
		canvas.draw_rect(rect,color)
		canvas.draw_rect(rect,color.darkened(.48),false,1.)
		if rect.has_point(hover):
			info = describe(site)
			canvas.draw_rect(rect,Color.WHITE,false,1.5)
	return info
