extends PanelContainer
## Reuse the selected terrain, but keep a separate camera and elevation palette.
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const LOCAL_SPAN := 32768
const GOLD := Color("#ffcf77")
var original: Grid
var grid: Grid
var local_grid: Grid
var overview: Grid
var pending: Grid
var worker := Thread.new()
var site: Volume
var relief := 1.
var camera := Camera3D.new()
var terrain := MeshInstance3D.new()
var viewport := SubViewport.new()
var canvas := SubViewportContainer.new()
var marker := Control.new()
var zoom := Button.new()
var heading := Label.new()
var status := Label.new()
var center := Vector2.ZERO
var footprint := PackedVector3Array()
var visible_area := PackedVector2Array()
var cut_line := PackedVector2Array()


func setup(data: Grid, mesh: Mesh, ramp: Gradient, exaggeration: float) -> void:
	original = data
	overview = data
	relief = exaggeration
	add_theme_stylebox_override("panel",Hud.style(Color("#0e222ed9"),10,9))
	mouse_filter = MOUSE_FILTER_STOP
	var stack := VBoxContainer.new()
	add_child(stack)
	var row := HBoxContainer.new()
	stack.add_child(row)
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.modulate = GOLD
	row.add_child(heading)
	zoom.toggle_mode = true
	zoom.text = "近區"
	zoom.toggled.connect(func(on):
		zoom.text = "全圖" if on else "近區"
		_select_grid())
	row.add_child(zoom)
	stack.add_child(canvas)
	canvas.stretch = true
	canvas.custom_minimum_size.y = 180
	canvas.mouse_filter = MOUSE_FILTER_IGNORE
	canvas.add_child(viewport)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.add_child(camera)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/viewer/macro_atlas.gdshader")
	var palette := GradientTexture1D.new()
	palette.gradient = ramp
	material.set_shader_parameter("palette",palette)
	material.set_shader_parameter("relief",relief)
	material.set_shader_parameter("layer",0)
	terrain.material_override = material
	viewport.add_child(terrain)
	canvas.add_child(marker)
	marker.mouse_filter = MOUSE_FILTER_IGNORE
	marker.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	marker.draw.connect(_draw_marker)
	canvas.resized.connect(_fit)
	status.add_theme_font_size_override("font_size",13)
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.modulate = Color("#cae1e5")
	stack.add_child(status)
	grid = data
	terrain.mesh = mesh
	set_process(false)


# A city first opened with the button can later be reused over a different
# atlas scale. Reuse its active terrain mesh instead of sampling it again.
func rebase(data: Grid, mesh: Mesh, exaggeration: float) -> void:
	if original==data and relief==exaggeration: return
	original = data
	overview = data
	relief = exaggeration
	terrain.material_override.set_shader_parameter("relief",relief)
	if not zoom.button_pressed and _covers(data):
		grid = data
		terrain.mesh = mesh
	_select_grid()


func sync(view: Camera3D, current: Volume, level: int, mode: int, axis: int, cut: float) -> void:
	if camera.basis!=view.basis:
		camera.basis = view.basis
		_fit()
	if site!=current:
		site = current
		_select_grid()
	update_bounds(view,current,level,mode,axis,cut)
	marker.queue_redraw()


# Project the main orthographic frustum onto a horizontal reference plane.
# Coordinates stay in site metres until the terrain has finished sampling.
func update_bounds(view: Camera3D, current: Volume, level: int, mode: int, axis: int, cut: float) -> void:
	visible_area.clear()
	cut_line.clear()
	var extent := Vector2.ONE*Volume.SPAN
	if mode!=0:
		extent[0 if axis==0 else 1] = cut
		cut_line.append(Vector2(cut,0) if axis==0 else Vector2(0,cut))
		cut_line.append(extent)
	if mode==2 or extent.x<=0. or extent.y<=0.: return
	var window := view.get_viewport().get_visible_rect().size
	if window.y<=0.: return
	var plane := Plane(Vector3.UP,float(level) if level!=-1 else (current.top+current.bottom)*.5)
	var quad := PackedVector2Array()
	for corner in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]:
		var at: Vector2 = window*corner
		var hit = plane.intersects_ray(view.project_ray_origin(at),view.project_ray_normal(at))
		if hit==null: return
		quad.append(Vector2(hit.x,hit.z))
	var bounds := PackedVector2Array([Vector2.ZERO,Vector2(extent.x,0),extent,Vector2(0,extent.y)])
	var parts := Geometry2D.intersect_polygons(quad,bounds)
	if not parts.is_empty(): visible_area = parts[0]


func _fit() -> void:
	if canvas.size.x<1. or canvas.size.y<1.: return
	# The complete map stays in frame regardless of the main camera zoom.
	var extents := Vector3(Grid.SIZE,2.*relief,Grid.SIZE)
	camera.size = 1.1*maxf(camera.basis.y.abs().dot(extents),
		camera.basis.x.abs().dot(extents)*canvas.size.y/canvas.size.x)
	camera.position = camera.basis.z*24.
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	marker.queue_redraw()


func _dx(map: Grid) -> int:
	return posmod(site.x-map.x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)


func _covers(map: Grid) -> bool:
	return map and maxi(absi(_dx(map)),absi(site.z-map.z))+Volume.HALF<=(map.span>>1)


func _select_grid() -> void:
	var close := zoom.button_pressed
	var span := LOCAL_SPAN if close else original.span
	var wanted := local_grid if close else (original if _covers(original) else overview)
	heading.text = ("近區  " if close else "地形概覽  ")+"%.3f km"%(span*.001)
	if not _covers(wanted) or wanted.span!=span:
		footprint.clear()
		canvas.modulate.a = .15
		marker.queue_redraw()
		status.text = "正在取樣地形…"
		if pending: return
		pending = Grid.new(site.data.world_seed,site.x,site.z,span)
		if worker.start(pending.build)==OK:
			set_process(true)
		else:
			pending.build()
			_publish()
		return
	if grid!=wanted:
		grid = wanted
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,grid.arrays)
		terrain.mesh = mesh
	canvas.modulate.a = 1.
	var metres_to_local := Grid.SIZE/float(grid.span)
	center = Vector2(_dx(grid),site.z-grid.z)*metres_to_local
	footprint.clear()
	for corner in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		footprint.append(_surface(center+corner*Volume.HALF*metres_to_local))
	status.text = "巨構範圍   4.096 × 4.096 km"
	tooltip_text = "金色框標示生成區，近區白線表示水平視野，珊瑚色線表示切面。"
	_fit()


func _process(_delta: float) -> void:
	if not worker.is_alive():
		worker.wait_to_finish()
		_publish()


func _publish() -> void:
	set_process(false)
	if pending.span==LOCAL_SPAN: local_grid = pending
	else: overview = pending
	pending = null
	_select_grid()


func _exit_tree() -> void:
	if worker.is_started(): worker.wait_to_finish()


func _surface(p: Vector2) -> Vector3:
	return Vector3(p.x,grid.height_at(p)*relief,p.y)


func _project(site_point: Vector2) -> Vector2:
	var p := center+(site_point-Vector2.ONE*Volume.HALF)*(Grid.SIZE/float(grid.span))
	return camera.unproject_position(_surface(p))


func _draw_marker() -> void:
	if footprint.is_empty(): return
	var projected := PackedVector2Array()
	for p in footprint: projected.append(camera.unproject_position(p))
	projected.append(projected[0])
	marker.draw_polyline(projected,Color("#091526"),4.,true)
	marker.draw_polyline(projected,GOLD,2.,true)
	var pos := camera.unproject_position(_surface(center))
	if grid.span<=LOCAL_SPAN*2:
		var path := PackedVector2Array()
		for p in visible_area: path.append(_project(p))
		if path.size()>=3:
			path.append(path[0])
			marker.draw_polyline(path,Color("#fff9de"),1.,true)
		if cut_line.size()==2:
			marker.draw_line(_project(cut_line[0]),_project(cut_line[1]),Color("#ff9681"),2.,true)
	else:
		marker.draw_arc(pos,8.,0,TAU,32,Color("#0b1825"),3.,true)
		marker.draw_arc(pos,8.,0,TAU,32,GOLD,1.5,true)
		marker.draw_circle(pos,4.,Color("#152331"))
		marker.draw_circle(pos,2.5,GOLD)
		for d in [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT]:
			marker.draw_line(pos+d*6.,pos+d*15.,Color("#0c1724"),4.,true)
			marker.draw_line(pos+d*6.,pos+d*15.,GOLD,2.,true)
