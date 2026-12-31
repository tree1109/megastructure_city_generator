extends Control
## Realms, districts and place names over the terrain map. Wide views show the
## realms and their capitals, closer ones the districts, then every city.
signal changed

const Realms := preload("res://scripts/world/ring/realms.gd")
const Trunks := preload("res://scripts/viewer/atlas/atlas_trunks.gd")
const Tint := preload("res://shaders/viewer/realm_tint.gdshader")
const Field := preload("res://scripts/world/ring/battlefield.gd")
const Net := Realms.Net
const Grid := Trunks.Grid
const Ring := Trunks.Ring
const MARGIN := Trunks.MARGIN
const CASE := Color("#0b141ce0")
const INK := Color("#fff6e2")
const OFFICE := Color("#c3ccd4")
const WAR := Color("#ff9a62") # Old fronts.
# Metres per pixel between which they fade in.
const DISTRICTS := Vector2(3200.,2700.)
const TOWNS := Vector2(1500.,1200.)
const CITIES := Vector2(2700.,2300.) # The larger ones.
# And between which they make room for the ground itself.
const REALMS := Vector2(1300.,1100.)
const TINTS := Vector2(1700.,500.)
const FRONTS := Vector2(9000.,7000.) # Marks of the old fronts,
const TALES := Vector2(1900.,1500.) # their names,
const BANDS := Vector2(700.,450.) # and the ground that they broke.
const MOST := 40 # Names at once.
const FRESH := 30 # New lines of text a frame may set.
var button := CheckBox.new()
var card := PanelContainer.new()
var labels := Control.new() # Above the roads.
var drawn: Chart
var metres := 1.
var written: Dictionary[String,Rect2] = {} # Names on the map.
var _set := {} # Lines of text ready to draw.
var _fresh := 0 # How many of them this frame has set.
var _legend := RichTextLabel.new()
var _shown := ""
var _trunks: Trunks
var _ruler: Control # Names keep off its figures and off the panels.
var _kept_off: Array[Rect2] = []
var _tints := Node2D.new()
var _shade := ShaderMaterial.new()
var _lines := Node2D.new() # Moves along until it needs painting again.
var _names := Node2D.new() # Painted for every view, to keep off what stands still.
var _names_at := Vector2.ZERO
var _painted := []
var _middle := Vector2.ZERO # Of the view, in metres on the chart.
# From metres on the chart to pixels.
var _origin := Vector2.ZERO
var _along := Vector2.ZERO
var _across := Vector2.ZERO
var _up := Vector2.ZERO
var _edge := Rect2() # Where there is terrain.
# Shared with the workers, see _lock.
var _workers: Array[Thread] = []
var _lock := Mutex.new()
var _wish: Area
var _strips: Dictionary[int,Strip] = {}
var _busy := {}
var _ready_chart: Chart


# Sections in view and how closely.
class Area:
	var world_seed: int
	var first: int
	var last: int
	var level: int # Doublings of the metres per pixel.

	func same(other: Area) -> bool:
		return other!=null and world_seed==other.world_seed and first==other.first and last==other.last and level==other.level


# What a worker finds out about one section.
class Strip:
	var land: Realms.Land
	var from: int # Its first column there.
	var holders := [] # Realm, district and its number, by capital of the land.
	var towns := [] # Town, height, number of its district.
	var edges := [] # Two corners of cells, and the cells on the left and right of the way from one to the other.


class Border:
	var points: PackedVector3Array # Metres from the chart's corner.
	var sides: Array[Color] = [] # Left and right. None between districts.


# Where names and dots already are, by squares of the screen.
class Room:
	const SIDE := 64.
	var taken := {}

	func clear(box: Rect2,but: Rect2) -> bool:
		for j in range(floori(box.position.y/SIDE),floori(box.end.y/SIDE)+1):
			for i in range(floori(box.position.x/SIDE),floori(box.end.x/SIDE)+1):
				for other: Rect2 in taken.get(Vector2i(i,j),[]): if other!=but and other.intersects(box): return false
		return true

	func take(box: Rect2) -> void:
		for j in range(floori(box.position.y/SIDE),floori(box.end.y/SIDE)+1):
			for i in range(floori(box.position.x/SIDE),floori(box.end.x/SIDE)+1):
				var at := Vector2i(i,j)
				if taken.has(at): taken[at].append(box)
				else: taken[at] = [box]


class Mark:
	var text: String
	var note := ""
	var at: Vector3
	var place: Vector2i
	var realm = null # Key of the realm that a capital belongs to.


class Chart:
	var area: Area
	var x: int
	var ready := 0 # Sections in it.
	var borders: Array[Border] = []
	var tints := [] # Arrays of a mesh for every section.
	var realms := {} # Label and colour by key of the realm.
	var districts: Array[Mark] = []
	var capitals: Array[Mark] = []
	var cities := [] # Label, major.
	var office: Array[Mark] = []
	var fronts: Array[Front] = []


# An old front between two realms, see battlefield.gd.
class Front:
	var label: Mark
	var line := PackedVector3Array()
	var great := PackedVector3Array()
	var blast := false # Of one hydrogen bomb.


func setup(panel: Container,info: VBoxContainer,trunks: Trunks,ruler: Control) -> void:
	_trunks = trunks
	_ruler = ruler
	ruler.draw.connect(func(): if ruler.labels!=_kept_off: _names.queue_redraw.call_deferred())
	set_process(false)
	for layer: Control in [self,labels]:
		layer.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		layer.mouse_filter = MOUSE_FILTER_IGNORE
	_shade.shader = Tint
	_shade.set_shader_parameter("rim",float(Realms.RIM))
	add_child(_tints)
	add_child(_lines)
	labels.add_child(_names)
	_lines.draw.connect(_paint_borders)
	_names.draw.connect(_paint_names)
	button.text = "國界與地名"
	button.tooltip_text = "拉遠時顯示舊國與首府，拉近依序顯示大管區、編號與各大城的名稱，還有舊戰場和氫彈坑。"
	panel.add_child(button)
	info.add_child(card)
	card.add_theme_stylebox_override("panel",preload("res://scripts/viewer/preview_hud.gd").style(Color("#0e222ee6"),12,9))
	_legend.bbcode_enabled = true
	_legend.fit_content = true
	_legend.scroll_active = false
	_legend.add_theme_font_size_override("normal_font_size",15)
	_legend.add_theme_color_override("default_color",Color("#d5e6e8"))
	card.add_child(_legend)
	_show_layer(button.button_pressed)
	button.toggled.connect(func(on: bool):
		_show_layer(on)
		if not on: _wish_for(null)
		changed.emit())


func _show_layer(on: bool) -> void:
	card.visible = on
	visible = on
	labels.visible = on


# Keep up with the camera. The view is the ground in sight, in map units.
func follow(camera: Camera3D,grid: Grid,relief: float,view: Vector2,metres_per_pixel: float) -> void:
	metres = metres_per_pixel
	modulate.a = _trunks.modulate.a
	labels.modulate.a = modulate.a
	if not button.button_pressed: return
	var scale_xz := float(grid.span)/Grid.SIZE
	var reach := view.length()*.5*scale_xz
	var middle := Vector2(camera.position.x,camera.position.z)
	# Where the camera's axis meets the ground.
	var ray := -camera.basis.z
	if ray.y<-.01: middle -= Vector2(ray.x,ray.z)*camera.position.y/ray.y
	middle *= scale_xz
	var rim := (Trunks.Edges.RADIUS+.5)*grid.span
	var wish := Area.new()
	wish.world_seed = grid.data.world_seed
	wish.first = floori((grid.x+maxf(middle.x-reach,-rim))/Net.SECTION)
	wish.last = maxi(wish.first,floori((grid.x+minf(middle.x+reach,rim))/Net.SECTION))
	wish.level = roundi(log(metres)/log(2.))
	if not wish.same(_wish): _wish_for(wish)
	if drawn:
		var dx := posmod(drawn.x-grid.x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
		_middle = middle-Vector2(dx,-grid.z)
		_edge = Rect2(-rim-dx,maxf(-rim+grid.z,-Ring.HALF),2.*rim,0.)
		_edge.end.y = minf(rim+grid.z,Ring.HALF)
		var corner := Vector3(dx/scale_xz,0.,-grid.z/scale_xz)
		var frame := Vector2(camera.get_viewport().get_visible_rect().size)
		var pixels := frame.y/camera.size
		var place := func(p: Vector3) -> Vector2: return Vector2(p.dot(camera.basis.x),-p.dot(camera.basis.y))*pixels
		_origin = place.call(corner-camera.position)+frame*.5
		_along = place.call(Vector3.RIGHT)/scale_xz
		_across = place.call(Vector3.BACK)/scale_xz
		_up = place.call(Vector3.UP)*Grid.VERTICAL*relief
		_shade.set_shader_parameter("origin",_origin)
		_shade.set_shader_parameter("along",_along)
		_shade.set_shader_parameter("across",_across)
		_shade.set_shader_parameter("up",_up)
		_shade.set_shader_parameter("edge",Vector4(_edge.position.x,_edge.end.x,_edge.position.y,_edge.end.y))
		_shade.set_shader_parameter("strength",lerpf(.2,0.,Trunks.seen(TINTS,metres)))
		# Names stand at the dots of the roads as long as these show.
		var state := [drawn,_edge,_along,_across,_up,frame,_trunks.drawn if _trunks.button.button_pressed else null]
		var shift: Vector2 = Vector2.INF if _painted.is_empty() else _origin-_painted[0]
		if not _painted or _painted.slice(1)!=state or shift!=_names_at: _names.queue_redraw()
		_names_at = shift
		if _painted.slice(1)!=state or maxf(absf(shift.x),absf(shift.y))>=MARGIN:
			shift = Vector2.ZERO
			_names_at = shift
			_painted = [_origin]+state
			_lines.queue_redraw()
		_lines.position = shift
	_describe()


func _describe() -> void:
	var text := "[color=#ffffff]━━[/color] 國界"
	if metres<DISTRICTS.y: text += "     [color=#e6dcc6]┅┅[/color] 大管區界"
	text += "\n[color=#fff6e2]■[/color] 大管區首府     [color=#c3ccd4]■[/color] 壁下直轄帶"
	if metres<FRONTS.x: text += "     [color=#%s]✕[/color] 舊戰場     [color=#%s]◎[/color] 氫彈坑"%[WAR.to_html(false),WAR.to_html(false)]
	var here := where(_middle)
	if here: text += "\n[color=#aac6cc]畫面中心[/color]  "+here
	if _wish:
		var total := _wish.last-_wish.first+1
		var ready := drawn.ready if drawn and drawn.area.same(_wish) else 0
		if ready<total: text += "\n[color=#aac6cc]正在查對舊國界  %d / %d 段[/color]"%[ready,total]
	if text!=_shown:
		_shown = text
		_legend.text = text


# Realm, district and number of a place on the chart.
func where(at: Vector2) -> String:
	if not drawn or absf(at.y)>=Ring.HALF: return ""
	var x := drawn.x+roundi(at.x)
	if absf(at.y)>Realms.RIM: return "壁下直轄帶 "+Realms.office(floori(float(Ring.along(x))/Ring.WIDTH),roundi(at.y))
	_lock.lock()
	var strip: Strip = _strips.get(floori(float(x)/Net.SECTION))
	_lock.unlock()
	if not strip or drawn.area.world_seed!=(_wish.world_seed if _wish else -1): return ""
	var n := Realms.cell(x,roundi(at.y))
	if strip.land.height[n]<=0.: return "海域"
	if strip.land.holder[n]<0: return "無主地"
	var holder: Array = strip.holders[strip.land.holder[n]]
	return ("%s・%s %s"%[holder[0].name,holder[1].name,holder[2]]) if holder[0] else "%s %s"%[holder[1].name,holder[2]]


# Drawing.
func _screen(p: Vector3) -> Vector2:
	return _origin+_along*p.x+_across*p.z+_up*maxf(p.y,0.)


func _inside(p: Vector3) -> bool:
	return _edge.has_point(Vector2(p.x,p.z))


func _paint_borders() -> void:
	if not drawn: return
	var frame := Rect2(Vector2.ZERO,size).grow(MARGIN+30.)
	var broken := Trunks.seen(BANDS,metres)
	if broken>0.:
		for front in drawn.fronts:
			if front.blast and _inside(front.label.at):
				var zero := _screen(front.label.at)
				for wide: float in [Field.FAR,Field.SKELETONS,Field.FOOTINGS]: _lines.draw_circle(zero,wide/metres,Color(WAR,.13*broken),true,-1.,true)
				_lines.draw_circle(zero,maxf(3.,1000./metres),Color(CASE,.8*broken),true,-1.,true)
				_lines.draw_arc(zero,maxf(3.,1000./metres),0.,TAU,32,Color(WAR,broken),1.6,true)
			var run := PackedVector2Array()
			for p in front.line: if _inside(p): run.append(_screen(p))
			if run.size()<2 or not _touches(run,frame.grow(3000./metres)): continue
			# Two strengths: some hits far out, most of them along the middle.
			for wide: float in [2.*Field.OUTER,3.*Field.CORE]: _lines.draw_polyline(run,Color(WAR,.2*broken),wide/metres,true)
			for p in front.great:
				_lines.draw_circle(_screen(p),maxf(3.,195./metres),Color(CASE,.8*broken),true,-1.,true)
				_lines.draw_arc(_screen(p),maxf(3.,195./metres),0.,TAU,24,Color(WAR,broken),1.4,true)
	var fine := lerpf(1.,.6,smoothstep(6000.,20000.,metres))
	var side := Trunks.seen(DISTRICTS,metres)
	for major in [false,true]:
		if not major and side<=0.: continue
		for border in drawn.borders:
			if border.sides.is_empty()==major: continue
			var run := PackedVector2Array()
			for n in border.points.size()+1:
				if n<border.points.size() and _inside(border.points[n]):
					var p := _screen(border.points[n])
					if run.is_empty() or run[-1].distance_squared_to(p)>.2: run.append(p)
					continue
				if run.size()>1 and _touches(run,frame):
					if major: _realm_line(run,border.sides,fine)
					else: _dashes(run,side)
				run = PackedVector2Array()


static func _touches(run: PackedVector2Array,frame: Rect2) -> bool:
	var box := Rect2(run[0],Vector2.ZERO)
	for p in run: box = box.expand(p)
	return box.grow(.1).intersects(frame)


# A thin line with a band of the realm's colour on its own side.
func _realm_line(run: PackedVector2Array,sides: Array[Color],fine: float) -> void:
	for side in 2:
		var band := PackedVector2Array()
		for n in run.size():
			var way := (run[mini(n+1,run.size()-1)]-run[maxi(n-1,0)]).normalized()
			band.append(run[n]+way.orthogonal()*(2.6 if side==0 else -2.6)*fine)
		_lines.draw_polyline(band,Color(sides[side],.85),4.2*fine,true)
	_lines.draw_polyline(run,Color("#1a1420"),2.6*fine,true)
	_lines.draw_polyline(run,Color("#fffaf0"),1.1*fine,true)


func _dashes(run: PackedVector2Array,shown: float) -> void:
	var dashes := PackedVector2Array()
	var along := 0.
	for n in range(1,run.size()):
		var a := run[n-1]
		var length := a.distance_to(run[n])
		var at := 0.
		while at<length:
			var phase := fposmod(along+at,11.)
			var step := minf((7. if phase<7. else 11.)-phase+.001,length-at)
			if phase<7.:
				dashes.append(a.lerp(run[n],at/length))
				dashes.append(a.lerp(run[n],(at+step)/length))
			at += step
		along += length
	if dashes.is_empty(): return
	_lines.draw_multiline(dashes,Color(CASE,CASE.a*.6*shown),2.8,true)
	_lines.draw_multiline(dashes,Color("#f3ead6",.9*shown),1.2,true)


func _paint_names() -> void:
	written.clear()
	_fresh = 0
	if not drawn: return
	var room := Room.new()
	_kept_off = _ruler.labels.duplicate()
	for box in _kept_off: room.take(box)
	var dots := {} # Where they stand on their road.
	var marked := {} # Those that the roads draw at this zoom.
	if _trunks.button.button_pressed and _trunks.drawn and _trunks.drawn.area.world_seed==drawn.area.world_seed:
		for city in _trunks.drawn.cities:
			var shift := posmod(_trunks.drawn.x-drawn.x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
			dots[city[4]] = city[0]+Vector3(shift,0.,0.)
			if metres<Trunks.TOWNS.y or city[1] and (city[3] or metres<Trunks.BRANCHES.y): marked[city[4]] = true
	var side := Trunks.seen(DISTRICTS,metres)
	var close := Trunks.seen(TOWNS,metres)
	var wide := 1.-Trunks.seen(REALMS,metres)
	var spots := []
	for major in [true,false]:
		for label in drawn.capitals if major else drawn.cities.map(func(city): return city[0]):
			spots.append([label,major,_screen(dots.get(label.place,label.at))])
	# Dots keep clear of all names.
	for spot in spots:
		if metres<5000.: room.take(Rect2(spot[2]-Vector2.ONE*4.,Vector2.ONE*8.))
	# Realms first. The others get what is left, with space around them.
	var air := Vector2(22.,12.) if metres>5000. else Vector2(9.,5.)
	if wide>0.:
		var tall := roundi(lerpf(26.,14.,smoothstep(3500.,16000.,metres)))
		for key in drawn.realms:
			var entry: Array = drawn.realms[key]
			_write(entry[0].text," ".join(entry[0].text.split("")),_screen(entry[0].at),tall,Color(entry[1].lightened(.62),wide),room,true,entry[0].at)
	var told := {} # How many capitals of a realm have their name.
	for spot in spots:
		var label: Mark = spot[0]
		if not spot[1] or not _inside(label.at) or metres>15000.: continue
		var at: Vector2 = spot[2]
		if not Rect2(Vector2.ZERO,size).grow(30.).has_point(at): continue
		# On wide views a realm shows two of them at most, and the rest wait.
		var count: int = told.get(label.realm,0)
		var few := metres>5000.
		if few and count>=2: continue
		if _write(label.text,label.text,at,16 if metres<5000. else 14,INK,room,false,label.at,air): told[label.realm] = count+1
		elif few: continue
		for box in [[6.2,CASE],[4.8,INK],[2.6,Color("#b3312c")]]:
			_names.draw_rect(Rect2(at-Vector2.ONE*box[0],Vector2.ONE*2.*box[0]),box[1])
	if side>0.:
		for n in drawn.districts.size():
			var label := drawn.districts[n]
			if written.has(drawn.capitals[n].text): _write(label.text+" "+label.note,label.text+"  "+label.note,_screen(dots.get(label.place,label.at))+Vector2(0.,22.),15,Color("#ffe3a6",side),room,true,label.at)
	var fought := Trunks.seen(FRONTS,metres)
	if fought>0.:
		for front in drawn.fronts:
			if not _inside(front.label.at): continue
			var at := _screen(front.label.at)
			if not Rect2(Vector2.ZERO,size).grow(30.).has_point(at): continue
			# Two crossed strokes, larger where a great crater lies.
			var r := (6.2 if front.great.size() else 4.8)*lerpf(1.,.7,smoothstep(2500.,7000.,metres))
			for stroke: Array in [[5.,CASE],[2.2,WAR]]:
				var ink := Color(stroke[1],stroke[1].a*fought)
				if front.blast:
					_names.draw_arc(at,r*1.25,0.,TAU,28,ink,stroke[0],true)
					_names.draw_circle(at,r*.3+stroke[0]*.4,ink,true,-1.,true)
					continue
				_names.draw_line(at-Vector2(r,r),at+Vector2(r,r),ink,stroke[0],true)
				_names.draw_line(at+Vector2(-r,r),at+Vector2(r,-r),ink,stroke[0],true)
			var told_of := Trunks.seen(TALES,metres)
			if told_of>0.: _write(front.label.text,front.label.text,at,14,Color(WAR.lightened(.25),told_of),room,false,front.label.at,air)
			room.take(Rect2(at-Vector2.ONE*(r+1.),Vector2.ONE*2.*(r+1.)))
	for label in drawn.office: _write(label.note,label.text+"  "+label.note,_screen(label.at),14,Color(OFFICE,.95),room,true,label.at)
	for major in [true,false]:
		var shown := Trunks.seen(CITIES,metres) if major else close
		if shown<=0.: continue
		for city in drawn.cities:
			var label: Mark = city[0]
			if city[1]!=major or not _inside(label.at): continue
			var at := _screen(dots.get(label.place,label.at))
			if not marked.has(label.place):
				_names.draw_circle(at,4.6,Color(CASE,CASE.a*shown),true,-1.,true)
				_names.draw_circle(at,3.2,Color(INK,shown),true,-1.,true)
			_write(label.text,label.text,at,14 if major else 13,Color(Color.WHITE,shown*.96),room,false,label.at,air)
	if _fresh>=FRESH: _names.queue_redraw.call_deferred()


# Beside its dot or right on the spot, unless other names are in the way.
func _write(key: String,text: String,at: Vector2,tall: int,ink: Color,room: Room,centred: bool,ground: Vector3,air := Vector2.ZERO) -> bool:
	if written.size()>=MOST or not _inside(ground) or not Rect2(Vector2.ZERO,size).grow(30.).has_point(at): return false
	# Shaping takes longest, so it is kept.
	var token := [text,tall]
	var line: TextLine = _set.get(token)
	if not line:
		if _fresh>=FRESH: return false # The next frame goes on.
		_fresh += 1
		if _set.size()>1500: _set.clear()
		line = TextLine.new()
		line.add_string(text,get_theme_default_font(),tall)
		_set[token] = line
	var box := Vector2(line.get_size().x,tall*1.15)
	var tries: Array[Vector2] = []
	if centred: for n: float in [0.,-.6,.6,-1.2,1.2,-1.8,1.8]: tries.append(at-box*.5+Vector2(0.,n*box.y))
	else: tries = [at+Vector2(9.,-box.y*.5),at+Vector2(-box.x-9.,-box.y*.5),at+Vector2(-box.x*.5,-box.y-9.),at+Vector2(-box.x*.5,9.)]
	var own := Rect2(at-Vector2.ONE*4.,Vector2.ONE*8.) # Its own dot may be close.
	for corner in tries:
		var place := Rect2(corner,box)
		if not room.clear(place.grow_individual(air.x,air.y,air.x,air.y),own): continue
		room.take(place.grow(1.))
		written[key] = place
		var top := corner+Vector2(0.,tall*.94-line.get_line_ascent())
		line.draw_outline(_names.get_canvas_item(),top,5,Color(CASE,CASE.a*ink.a))
		line.draw(_names.get_canvas_item(),top,ink)
		return true
	return false


# Work in the background.
func _wish_for(area: Area) -> void:
	_lock.lock()
	if area and _wish and area.world_seed!=_wish.world_seed: _strips.clear()
	_wish = area
	_lock.unlock()
	if not area: return
	set_process(true)
	_tidy()
	for n in clampi(OS.get_processor_count()>>2,1,3)-_workers.size():
		_workers.append(Thread.new())
		_workers[-1].start(_work,Thread.PRIORITY_LOW)


func _tidy() -> void:
	for worker in _workers.duplicate():
		if worker.is_alive(): continue
		worker.wait_to_finish()
		_workers.erase(worker)


func _process(_delta: float) -> void:
	_lock.lock()
	var chart := _ready_chart
	_ready_chart = null
	_lock.unlock()
	if chart and _wish and chart.area.world_seed==_wish.world_seed:
		drawn = chart
		for child in _tints.get_children(): child.queue_free()
		for arrays in chart.tints:
			if arrays[Mesh.ARRAY_INDEX].is_empty(): continue
			var tint := MeshInstance2D.new()
			tint.mesh = ArrayMesh.new()
			tint.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			tint.material = _shade
			# The shader moves it, so its own bounds mean nothing.
			RenderingServer.canvas_item_set_custom_rect(tint.get_canvas_item(),true,Rect2(-1e7,-1e7,2e7,2e7))
			_tints.add_child(tint)
		changed.emit()
	_tidy()
	if _workers.is_empty() and not _ready_chart:
		set_process(false)
		# A wish may have come in just as the last one left.
		if _wish and not (drawn and drawn.area.same(_wish)): _wish_for(_wish)


# True while names are still on their way.
func busy() -> bool:
	return is_processing()


func _exit_tree() -> void:
	_wish_for(null)
	for worker in _workers: worker.wait_to_finish()
	_workers.clear()


# Everything below runs on workers.
func _work() -> void:
	var realms: Realms
	while true:
		_lock.lock()
		var area := _wish
		var next = null
		if area:
			var middle := (area.first+area.last)*.5
			for s in range(area.first,area.last+1):
				if not _strips.has(s) and not _busy.has([area.world_seed,s]) and (next==null or absf(s-middle)<absf(next-middle)): next = s
			if next!=null: _busy[[area.world_seed,next]] = true
		_lock.unlock()
		if not area: return
		if next!=null:
			if not realms or realms.world.world_seed!=area.world_seed: realms = Realms.new(Net.new(Net.Urban.new(Ring.new(area.world_seed))))
			var strip := _survey(realms,next)
			_lock.lock()
			_busy.erase([area.world_seed,next])
			if _wish and _wish.world_seed==area.world_seed:
				if _strips.size()>160: _strips.clear()
				_strips[next] = strip
			_lock.unlock()
		_lock.lock()
		area = _wish
		var strips := {}
		if area:
			for s in range(area.first,area.last+1): if _strips.has(s): strips[s] = _strips[s]
		_lock.unlock()
		if not area: return
		if not strips.is_empty():
			var chart := _assemble(area,strips)
			_lock.lock()
			# Another worker may have more by now.
			if area==_wish and (not _ready_chart or _ready_chart.area!=area or _ready_chart.ready<chart.ready): _ready_chart = chart
			var same := area==_wish
			_lock.unlock()
			if next==null and same: return
		elif next==null: return


static func _survey(realms: Realms,s: int) -> Strip:
	var strip := Strip.new()
	strip.land = realms.land(s)
	strip.from = posmod(Realms.canonical(s),Realms.BLOCK)*Realms.COLUMNS
	for at in strip.land.capitals: strip.holders.append([realms.realm(at),realms.districts(Realms.section_of(at.x))[at],realms.code(at)])
	for town: Realms.Town in realms.towns(s):
		strip.towns.append([town,realms.world.height_at(town.x,town.z),realms.code(Vector2i(town.x,town.z)) if town.district else ""])
	# Sides of cells between two holders, on land.
	var wide := Realms.BLOCK*Realms.COLUMNS+1
	@warning_ignore("integer_division")
	var office := (Ring.HALF-Realms.RIM)/Realms.CELL
	for j in range(office,Realms.ROWS-office):
		for i in Realms.COLUMNS:
			var n := j*wide+strip.from+i
			if strip.land.height[n]<=0.: continue
			for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
				var m := n+d.x+d.y*wide
				if strip.land.holder[n]==strip.land.holder[m] or strip.land.height[m]<=0.: continue
				var a := Vector2i(s*Realms.COLUMNS+i,j)+d
				var b := Vector2i(s*Realms.COLUMNS+i,j)+Vector2i.ONE
				strip.edges.append([a,b,m,n] if d.x else [a,b,n,m])
	return strip


static func _assemble(area: Area,strips: Dictionary) -> Chart:
	var chart := Chart.new()
	chart.area = area
	chart.ready = strips.size()
	@warning_ignore("integer_division")
	chart.x = (area.first+area.last)/2*Net.SECTION
	var pixel := pow(2.,area.level)
	var fine := 4 if pixel>12000. else 2 if pixel>3500. else 1
	# Realm borders run on where only the districts change.
	for major in [true,false]:
		if not major and pixel>2.*DISTRICTS.x: continue
		var edges := []
		for s in strips:
			var strip: Strip = strips[s]
			for edge in strip.edges:
				var sides := []
				for n in [edge[2],edge[3]]:
					var holder := strip.land.holder[n]
					var realm: Realms.Realm = strip.holders[holder][0] if holder>=0 else null
					sides.append((realm.key if realm else null) if major else holder if holder<0 else strip.land.capitals[holder])
					sides.append((realm.color if realm else Color("#8d8d8d")) if major else realm.key if realm else null)
				if major and sides[0]!=sides[2]: edges.append([edge[0],edge[1],[sides[0],sides[2]],[sides[1],sides[3]]])
				if not major and sides[1]==sides[3]: edges.append([edge[0],edge[1],[sides[0],sides[2]],[]])
		for run in _runs(edges):
			var line: PackedVector2Array = run[0]
			for turn in 5: line = _rounded(line)
			var points := PackedVector3Array()
			for p in _halved(line):
				var spot := Vector2(p.x*Realms.CELL-chart.x,p.y*Realms.CELL-Ring.HALF)
				points.append(Vector3(spot.x,maxf(_height(strips,chart.x,spot),.01),spot.y))
			var border := Border.new()
			border.points = Trunks.Crew.simplify(Trunks.Crew.steady(points,pixel*9.),pixel*.4,pixel*.0096)
			border.sides.assign(run[1])
			chart.borders.append(border)
	for data: Dictionary in Field.FRONTS:
		if data.seed!=area.world_seed: continue
		var middle: Vector2 = data.line[data.line.size()/2]
		if data.great.size(): middle = data.great[0]
		if not strips.has(Realms.section_of(data.x+roundi(middle.x))): continue
		var front := Front.new()
		front.label = _label(strips,chart.x,data.title,data.x+roundi(middle.x),data.z+roundi(middle.y))
		for p: Vector2 in data.line: front.line.append(_label(strips,chart.x,"",data.x+roundi(p.x),data.z+roundi(p.y)).at)
		for p: Vector2 in data.great: front.great.append(_label(strips,chart.x,"",data.x+roundi(p.x),data.z+roundi(p.y)).at)
		chart.fronts.append(front)
	for data: Dictionary in Field.BLASTS:
		var at := Vector2i(data.x,data.z)+Vector2i(data.zero)
		if data.seed!=area.world_seed or not strips.has(Realms.section_of(at.x)): continue
		var front := Front.new()
		front.blast = true
		front.label = _label(strips,chart.x,data.title,at.x,at.y)
		chart.fronts.append(front)
	for s in strips:
		var strip: Strip = strips[s]
		chart.tints.append(_tint(strip,s,chart.x,fine))
		for holder in strip.holders:
			var realm: Realms.Realm = holder[0]
			if not realm or chart.realms.has(realm.key): continue
			chart.realms[realm.key] = [_label(strips,chart.x,realm.name,realm.x,realm.z),realm.color]
		for entry in strip.towns:
			var town: Realms.Town = entry[0]
			var label := _label(strips,chart.x,town.name,town.x,town.z)
			label.at.y = maxf(entry[1],.01)
			if town.district and absi(town.z)<=Realms.RIM:
				if town.district.realm: label.realm = town.district.realm.key
				chart.capitals.append(label)
				var home := _label(strips,chart.x,town.district.name,town.x,town.z)
				home.at.y = label.at.y
				home.note = entry[2]
				chart.districts.append(home)
			else: chart.cities.append([label,town.major])
		if posmod(s,4)!=1 or pixel>6000.: continue
		for z: int in [-1,1]:
			@warning_ignore("integer_division")
			var label := _label(strips,chart.x,"壁下直轄帶",s*Net.SECTION+Net.SECTION/2,z*(Realms.RIM+Ring.HALF)/2)
			label.note = Realms.office(floori(float(Ring.along(s*Net.SECTION))/Ring.WIDTH),z)
			chart.office.append(label)
	return chart


static func _label(strips: Dictionary,from: int,text: String,x: int,z: int) -> Mark:
	var label := Mark.new()
	label.text = text
	label.place = Vector2i(x,z)
	var dx := posmod(x-from+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
	label.at = Vector3(dx,maxf(_height(strips,from,Vector2(dx,z)),.01),z)
	return label


# Between the middles of four cells.
static func _height(strips: Dictionary,from: int,at: Vector2) -> float:
	var u := (at.x+from)/Realms.CELL-.5
	var v := (at.y+Ring.HALF)/Realms.CELL-.5
	var i := floori(u)
	var j := clampi(floori(v),0,Realms.ROWS-2)
	var s := floori(float(i)/Realms.COLUMNS)
	if not strips.has(s): return 0.
	var strip: Strip = strips[s]
	var wide := Realms.BLOCK*Realms.COLUMNS+1
	var n := j*wide+strip.from+i-s*Realms.COLUMNS
	var height := strip.land.height
	return lerpf(lerpf(height[n],height[n+1],u-i),lerpf(height[n+wide],height[n+wide+1],u-i),clampf(v-j,0.,1.))


# Join sides of cells into long lines, each with the same two neighbours.
static func _runs(edges: Array) -> Array:
	var tips := {}
	for n in edges.size():
		for far in 2:
			if not tips.has(edges[n][far]): tips[edges[n][far]] = []
			tips[edges[n][far]].append(n)
	var found := []
	var used := {}
	var walk := func(n: int,far: int) -> void:
		var first: Array = edges[n]
		var line := PackedVector2Array([first[1-far]])
		while true:
			used[n] = true
			var tip: Vector2i = edges[n][far]
			line.append(tip)
			var others: Array = tips[tip]
			if others.size()!=2: break
			var next: int = others[1] if others[0]==n else others[0]
			if used.has(next): break
			far = 1 if edges[next][0]==tip else 0
			n = next
		if first[1]!=Vector2i(line[1]): line.reverse()
		found.append([line,first[3]])
	# From open ends and forks first. What remains goes round in circles.
	for n in edges.size():
		for far in 2: if not used.has(n) and tips[edges[n][1-far]].size()!=2: walk.call(n,far)
	for n in edges.size(): if not used.has(n): walk.call(n,1)
	return found


static func _rounded(line: PackedVector2Array) -> PackedVector2Array:
	var result := line.duplicate()
	for n in range(1,line.size()-1): result[n] = (line[n-1]+2.*line[n]+line[n+1])*.25
	if line.size()>4 and line[0]==line[-1]:
		result[0] = (line[-2]+2.*line[0]+line[1])*.25
		result[-1] = result[0]
	return result


# Cut every corner.
static func _halved(line: PackedVector2Array) -> PackedVector2Array:
	var result := PackedVector2Array([line[0]])
	for n in range(1,line.size()):
		result.append(line[n-1].lerp(line[n],.25))
		result.append(line[n-1].lerp(line[n],.75))
	result.append(line[-1])
	return result


# Arrays of a mesh with the colour of its realm at every cell.
static func _tint(strip: Strip,s: int,from: int,step: int) -> Array:
	var places := PackedVector2Array()
	var heights := PackedVector2Array()
	var colors := PackedColorArray()
	var order := PackedInt32Array()
	var wide := Realms.BLOCK*Realms.COLUMNS+1
	var rows := range(0,Realms.ROWS,step)
	if rows[-1]<Realms.ROWS-1: rows.append(Realms.ROWS-1)
	var inks := strip.holders.map(func(holder): return holder[0].color if holder[0] else Color(0.,0.,0.,0.))
	@warning_ignore("integer_division")
	var across := Realms.COLUMNS/step+1
	for j: int in rows:
		var z := -Ring.HALF if j==0 else Ring.HALF if j==Realms.ROWS-1 else j*Realms.CELL-Ring.HALF+(Realms.CELL>>1)
		for i in range(0,Realms.COLUMNS+1,step):
			var n := j*wide+strip.from+i
			places.append(Vector2(s*Net.SECTION-from+i*Realms.CELL+(Realms.CELL>>1),z))
			heights.append(Vector2(strip.land.height[n],0.))
			var holder := strip.land.holder[n]
			colors.append(inks[holder] if holder>=0 else Color(0.,0.,0.,0.))
	for j in rows.size()-1:
		for i in across-1:
			var n := j*across+i
			if maxf(maxf(heights[n].x,heights[n+1].x),maxf(heights[n+across].x,heights[n+across+1].x))<=-40.: continue
			order.append_array([n,n+1,n+across,n+1,n+across+1,n+across])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = places
	arrays[Mesh.ARRAY_TEX_UV] = heights
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = order
	return arrays
