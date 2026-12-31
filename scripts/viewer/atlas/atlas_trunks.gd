extends Control
## Elevated trunk network over the terrain map. Main roads and high speed rail
## show at every zoom, branches, stations and interchanges while zooming in.
## Lines are drawn over the picture of the terrain, so slopes do not fray them.
signal changed

const Crew := preload("res://scripts/viewer/atlas/atlas_crew.gd")
const Area := Crew.Area
const Chart := Crew.Chart
const Job := Crew.Job
const Net := Crew.Net
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const Edges := preload("res://scripts/viewer/atlas/atlas_edges.gd")
const AtlasCity := preload("res://scripts/viewer/atlas/atlas_city.gd")
const Ring := Grid.Ring
const ROAD := Color("#f7b254")
const RAIL := Color("#60e2ec")
const BRANCH := Color("#f0705c")
const CASE := Color("#101822e6")
const BRIDGE := Color("#ffffffd9")
const CITY := Color("#e2483d")
const MARGIN := 260. # Pixels drawn beyond the frame.
# Metres per pixel between which they fade in.
const BRANCHES := Vector2(4200.,2800.)
const TOWNS := Vector2(2200.,1500.)
const STATIONS := Vector2(1700.,1100.)
const FORKS := Vector2(700.,450.)
var button := CheckBox.new()
var card := PanelContainer.new()
var drawn: Chart
var sheet := Node2D.new() # Moves along with the ground until it needs new lines.
var _painted := [] # What is on it.
var metres := 1. # Per pixel.
var _legend := RichTextLabel.new()
var _shown := ""
var _worker := Thread.new()
var _job: Job
var _wish: Area
var _crew := Crew.new()
var _rest: Crew.Rest # Takes over the worker when the map goes.
var _before := 0. # Metres that a line may reach into the view from the section before.
# From metres on the chart to pixels.
var _origin := Vector2.ZERO
var _edge := Vector2.ZERO # The terrain ends there, along the ring.
var _along := Vector2.ZERO
var _across := Vector2.ZERO
var _up := Vector2.ZERO


func setup(panel: Container, info: VBoxContainer) -> void:
	set_process(false)
	set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	mouse_filter = MOUSE_FILTER_IGNORE
	add_child(sheet)
	sheet.draw.connect(_paint)
	button.text = "高架公路與高鐵"
	button.tooltip_text = "拉遠時顯示環向主幹與大城，拉近依序顯示橫向分支、城鎮、高鐵站與交流道。"
	button.button_pressed = true
	panel.add_child(button)
	info.add_child(card)
	card.add_theme_stylebox_override("panel",preload("res://scripts/viewer/preview_hud.gd").style(Color("#0e222ee6"),12,9))
	_legend.bbcode_enabled = true
	_legend.fit_content = true
	_legend.scroll_active = false
	_legend.add_theme_font_size_override("normal_font_size",15)
	_legend.add_theme_color_override("default_color",Color("#d5e6e8"))
	card.add_child(_legend)
	button.toggled.connect(func(on: bool):
		card.visible = on
		visible = on
		if not on: _halt()
		changed.emit())


static func seen(limits: Vector2,value: float) -> float:
	return 1.-smoothstep(limits.y,limits.x,value)


# Keep up with the camera. The view is the ground in sight, in map units.
func follow(camera: Camera3D, grid: Grid, relief: float, view: Vector2, metres_per_pixel: float) -> void:
	metres = metres_per_pixel
	modulate.a = 1.-AtlasCity.weight(camera.size*grid.span/Grid.SIZE)
	_describe()
	if not button.button_pressed: return
	var scale_xz := float(grid.span)/Grid.SIZE
	var wish := Area.new()
	wish.world_seed = grid.data.world_seed
	var reach := view.length()*.5*scale_xz
	var middle := grid.x+camera.position.x*scale_xz
	# Where the camera's axis meets the ground.
	var ray := -camera.basis.z
	if ray.y<-.01: middle -= camera.position.y*ray.x/ray.y*scale_xz
	var rim := (Edges.RADIUS+.5)*grid.span
	wish.first = floori((maxf(middle-reach,grid.x-rim)-_before)/Net.SECTION)
	wish.last = maxi(wish.first,floori(minf(middle+reach,grid.x+rim)/Net.SECTION))
	wish.level = roundi(log(metres)/log(2.))
	if not wish.same(_wish):
		_wish = wish
		if _job: _job.stop()
		set_process(true)
		if not _job: _start()
	if drawn:
		var dx := posmod(drawn.x-grid.x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
		_edge = Vector2(-rim-dx,rim-dx)
		var corner := Vector3(dx/scale_xz,0.,-grid.z/scale_xz)
		var frame := Vector2(camera.get_viewport().get_visible_rect().size)
		var pixels := frame.y/camera.size
		var place := func(p: Vector3) -> Vector2: return Vector2(p.dot(camera.basis.x),-p.dot(camera.basis.y))*pixels
		_origin = place.call(corner-camera.position)+frame*.5
		_along = place.call(Vector3.RIGHT)/scale_xz
		_across = place.call(Vector3.BACK)/scale_xz
		_up = place.call(Vector3.UP)*Grid.VERTICAL*relief
		var state := [drawn,_edge,_along,_across,_up,frame,wish.world_seed]
		var shift: Vector2 = Vector2.INF if _painted.is_empty() else _origin-_painted[0]
		if _painted.slice(1)==state and maxf(absf(shift.x),absf(shift.y))<MARGIN: sheet.position = shift
		else:
			sheet.position = Vector2.ZERO
			_painted = [_origin]+state
			sheet.queue_redraw()


func _describe() -> void:
	var keys := PackedStringArray([
		"[color=#%s]━━[/color] 高速公路主幹     [color=#%s]━━[/color] 高鐵"%[ROAD.to_html(false),RAIL.to_html(false)],
		"[color=#ffffff]┿┿[/color] 跨海橋段     [color=#%s]●[/color] 主幹大城"%CITY.to_html(false)])
	if metres<BRANCHES.y: keys.append("[color=#%s]━━[/color] 橫向分支"%BRANCH.to_html(false)+("     [color=#ffffff]●[/color] 沿線城鎮" if metres<TOWNS.y else ""))
	if metres<STATIONS.y: keys.append("[color=#%s]◎[/color] 高鐵站"%RAIL.to_html(false)+("     [color=#ffffff]◆[/color] 交流道" if metres<FORKS.y else ""))
	var note := "" if metres<FORKS.y else "拉近看交流道" if metres<STATIONS.y else "拉近看高鐵站與交流道" if metres<BRANCHES.y else "拉近看分支、城鎮與車站"
	if _wish and button.button_pressed:
		var total := _wish.last-_wish.first+1
		var ready := drawn.ready if drawn and drawn.area.same(_wish) else 0
		if _job and ready<total: note = "正在規劃路網  %d / %d 段"%[ready,total]
	if note: keys.append("[color=#aac6cc]%s[/color]"%note)
	var text := "\n".join(keys)
	if text!=_shown:
		_shown = text
		_legend.text = text


# Drawing.
func _screen(p: Vector3) -> Vector2:
	return _origin+_along*p.x+_across*p.z+_up*maxf(p.y,0.)


func _paint() -> void:
	if not drawn or not _wish or drawn.area.world_seed!=_wish.world_seed: return
	var near := 1.-smoothstep(150.,3500.,metres)
	var road := lerpf(2.8,4.6,near)
	var rail := lerpf(1.7,2.7,near)
	var branch := lerpf(1.6,3.,near)
	var side := seen(BRANCHES,metres)
	# On the very widest views everything gets finer.
	var fine := lerpf(1.,.5,smoothstep(6000.,20000.,metres))
	road *= fine
	rail *= fine
	var frame := Rect2(Vector2.ZERO,size).grow(MARGIN+30.)
	# Outlines first, so that lines join without a seam.
	var strokes := [[],[],[],[]] # Branches, roads, rails, rails upon a road.
	var ticks := PackedVector2Array()
	for route in drawn.routes:
		var layer := 1 if route.kind&Net.ROAD else 2 if route.kind&Net.RAIL else 0
		if layer==0 and side<=0.: continue
		var width: float = [branch,road,rail][layer]
		var run := PackedVector2Array()
		var before := _screen(route.points[0])
		var along := 0.
		for n in range(1,route.points.size()):
			var spot := route.points[n]
			var p := _origin+_along*spot.x+_across*spot.z
			if spot.y>0.: p += _up*spot.y
			if before.distance_squared_to(p)<.01: continue
			var inside := spot.x>_edge.x and spot.x<_edge.y
			if inside and Rect2(before,Vector2.ZERO).expand(p).grow(.1).intersects(frame):
				if run.is_empty(): run.append(before)
				run.append(p)
				if spot.y<0. and route.points[n-1].y<0. and layer and metres<9000.:
					var length := before.distance_to(p)
					var step := (p-before)/length
					var at := 9.-along
					while at<length:
						var middle := before+step*at
						if frame.has_point(middle):
							ticks.append(middle+step.orthogonal()*(width*.5+2.))
							ticks.append(middle-step.orthogonal()*(width*.5+2.))
						at += 9.
					along = length-(at-9.)
				else: along = 0.
			elif not run.is_empty():
				strokes[layer].append(run)
				run = PackedVector2Array()
			before = p
		if not run.is_empty():
			strokes[layer].append(run)
			if route.kind&Net.ROAD and route.kind&Net.RAIL: strokes[3].append(run)
	var widths := [branch,road,rail,road*.38]
	var inks := [Color(BRANCH,side),ROAD,RAIL,RAIL]
	for layer in 3:
		_ink(strokes[layer],widths[layer]+2.2*fine,Color(CASE,CASE.a*inks[layer].a))
		if layer==1 and not ticks.is_empty(): sheet.draw_multiline(ticks,BRIDGE,1.2,true)
		_ink(strokes[layer],widths[layer],inks[layer])
		if layer==1: _ink(strokes[3],widths[3],RAIL)
	var forks := seen(FORKS,metres)
	if forks>0.:
		for p in drawn.forks:
			var at := _screen(p)
			if not frame.has_point(at): continue
			for ring in [[6.6,CASE],[4.8,Color.WHITE]]:
				var r: float = ring[0]
				sheet.draw_colored_polygon(PackedVector2Array([at+Vector2(r,0),at+Vector2(0,r),at-Vector2(r,0),at-Vector2(0,r)]),Color(ring[1],ring[1].a*forks))
	for major in [false,true]:
		for city in drawn.cities:
			# Those on a branch come with it.
			var shown := seen(TOWNS,metres) if not major else 1. if city[3] else side
			if city[1]!=major or shown<=0. or city[0].x<_edge.x or city[0].x>_edge.y: continue
			var at := _screen(city[0])
			if not frame.has_point(at): continue
			var r := lerpf(4.6,6.6,near)*fine if major else 3.6
			var stop: float = seen(STATIONS,metres) if city[2] else 0.
			if stop>0.: sheet.draw_circle(at,r+5.,Color(CASE,CASE.a*stop),true,-1.,true)
			if stop>0.: sheet.draw_circle(at,r+3.6,Color(RAIL,stop),true,-1.,true)
			sheet.draw_circle(at,r+1.4*fine,Color(CASE,CASE.a*shown),true,-1.,true)
			sheet.draw_circle(at,r,Color(1.,1.,1.,shown),true,-1.,true)
			if major: sheet.draw_circle(at,r*.55,Color(CITY,shown),true,-1.,true)


func _ink(runs: Array,width: float,ink: Color) -> void:
	for run: PackedVector2Array in runs:
		sheet.draw_polyline(run,ink,width,true)
		if width<3.4 or ink.a<.99: continue
		# Round ends close the gap between three lines at a fork.
		sheet.draw_circle(run[0],width*.5,ink,true,-1.,true)
		sheet.draw_circle(run[-1],width*.5,ink,true,-1.,true)


# Work in the background.
func _start() -> void:
	if not _rest:
		_rest = Crew.Rest.new()
		get_tree().root.add_child.call_deferred(_rest)
	_job = Job.new()
	_job.area = _wish
	if _worker.start(_crew.build.bind(_job),Thread.PRIORITY_LOW)!=OK: _job = null


func _halt() -> void:
	_wish = null
	if _job: _job.stop()


func _process(_delta: float) -> void:
	if _job:
		var done := not _worker.is_alive()
		if done: _worker.wait_to_finish()
		var chart := _job.take()
		var finished := _job.area
		if done: _job = null
		if chart and _wish:
			# A superseded chart still covers most of the view.
			drawn = chart
			changed.emit()
		elif done: changed.emit()
		if not done: return
		if not _job and _wish and not finished.same(_wish): _start()
	if not _job: set_process(false)


func _exit_tree() -> void:
	_halt()
	if not _rest: return
	if _worker.is_started() and _rest.is_inside_tree(): _rest.take(_worker,_crew)
	else:
		if _worker.is_started(): _worker.wait_to_finish()
		_rest.queue_free()
