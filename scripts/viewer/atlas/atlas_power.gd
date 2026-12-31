extends "res://scripts/viewer/atlas/atlas_trunks.gd"
## Ancient power grid over the terrain map: substations in the walls, lines to
## the great cities, a tie between the sides, and feeders to the other towns.
## It waits until the roads and the freight line are drawn. Off at first.
const Power := preload("res://scripts/world/ring/power_network.gd")
const Trunks := preload("res://scripts/viewer/atlas/atlas_trunks.gd")
const LINE := Color("#ff8fe0")
const EDGE := Color("#1b0f22ed")
const FEEDERS := Vector2(9000.,6000.) # Metres per pixel between which they fade in.
const PLACES := Vector2(3400.,2400.)
const DASH := 9.
# From the middle of a marker, one unit to its edge.
const BOLT: PackedVector2Array = [Vector2(.2,-.72),Vector2(-.5,.12),Vector2(-.06,.12),Vector2(-.2,.72),Vector2(.5,-.12),Vector2(.06,-.12)]
var after: Array[Trunks] = [] # Layers that go first.


func _init() -> void:
	_crew = Team.new()
	_before = 2.*Power.STEP


func setup(panel: Container, info: VBoxContainer) -> void:
	super(panel,info)
	button.text = "輸電網路"
	button.tooltip_text = "環壁上的遠古變電站、超高壓幹線與高壓線的規劃路線。目前只有路線，地面上還沒有鐵塔。"
	button.button_pressed = false


func _describe() -> void:
	var ink := LINE.to_html(false)
	var keys := PackedStringArray([
		"[color=#%s]━━[/color] 超高壓幹線     [color=#%s]╍╍[/color] 聯絡線"%[ink,ink],
		"[color=#%s]■[/color] 牆上變電站     [color=#%s]▣[/color] 受電變電站"%[ink,ink]])
	if metres<FEEDERS.y: keys.append("[color=#%s]──[/color] 高壓線"%ink+("     [color=#%s]●[/color] 受電城市"%ink if metres<PLACES.y else ""))
	if _wish and button.button_pressed:
		var total := _wish.last-_wish.first+1
		var ready := drawn.ready if drawn and drawn.area.same(_wish) else 0
		if ready<total: keys.append("[color=#aac6cc]正在規劃輸電網路  %d / %d 段[/color]"%[ready,total])
	var text := "\n".join(keys)
	if text!=_shown:
		_shown = text
		_legend.text = text


func _paint() -> void:
	if not drawn or not _wish or drawn.area.world_seed!=_wish.world_seed: return
	var near := 1.-smoothstep(150.,3500.,metres)
	var fine := lerpf(1.,.6,smoothstep(6000.,20000.,metres))
	var main := lerpf(3.,4.6,near)*fine
	var feeder := lerpf(1.3,2.2,near)*fine
	var minor := seen(FEEDERS,metres)
	var frame := Rect2(Vector2.ZERO,size).grow(MARGIN+30.)
	var strokes := [[],[],[]] # Feeders, main lines, ties.
	for route in drawn.routes:
		var layer := 0 if route.kind==Power.FEEDER else 2 if route.kind==Power.TIE else 1
		if layer==0 and minor<=0.: continue
		var run := PackedVector2Array()
		var before := _screen(route.points[0])
		for n in range(1,route.points.size()):
			var spot := route.points[n]
			var p := _screen(spot)
			if before.distance_squared_to(p)<.01: continue
			if spot.x>_edge.x and spot.x<_edge.y and Rect2(before,Vector2.ZERO).expand(p).grow(.1).intersects(frame):
				if run.is_empty(): run.append(before)
				run.append(p)
			elif not run.is_empty():
				strokes[layer].append(run)
				run = PackedVector2Array()
			before = p
		if not run.is_empty(): strokes[layer].append(run)
	var ties := []
	for run: PackedVector2Array in strokes[2]: ties.append_array(dashes(run,DASH*fine))
	strokes[2] = ties
	for layer in 3:
		var shown := minor if layer==0 else 1.
		_ink(strokes[layer],[feeder,main,main][layer]+2.2*fine,Color(EDGE,EDGE.a*shown))
	for layer in 3: _ink(strokes[layer],[feeder,main,main][layer],Color(LINE,minor*.85 if layer==0 else 1.))
	for kind: int in [Power.TOWN,Power.RECEIVING,Power.WALL]:
		var shown := seen(PLACES,metres) if kind==Power.TOWN else 1.
		if shown<=0.: continue
		for mark in drawn.cities:
			if mark[1]!=kind or mark[0].x<_edge.x or mark[0].x>_edge.y: continue
			var at := _screen(mark[0])
			if not frame.has_point(at): continue
			if kind==Power.TOWN:
				sheet.draw_circle(at,4.6,Color(EDGE,EDGE.a*shown),true,-1.,true)
				sheet.draw_circle(at,3.,Color(LINE,shown),true,-1.,true)
				continue
			var r := (lerpf(7.,9.,near) if kind==Power.RECEIVING else lerpf(11.,14.,near))*lerpf(1.,.75,smoothstep(6000.,20000.,metres))
			for ring in [[r+1.8,EDGE],[r,LINE]]: sheet.draw_rect(Rect2(at-Vector2.ONE*ring[0],Vector2.ONE*ring[0]*2.),ring[1])
			# A wall substation is solid, a receiving station a frame.
			if kind==Power.RECEIVING: sheet.draw_rect(Rect2(at-Vector2.ONE*(r-2.),Vector2.ONE*(r-2.)*2.),EDGE)
			var bolt := PackedVector2Array()
			for p in BOLT: bolt.append(at+p*r)
			sheet.draw_colored_polygon(bolt,EDGE if kind==Power.WALL else LINE)


# A run in strokes with gaps of the same length.
static func dashes(run: PackedVector2Array,length: float) -> Array[PackedVector2Array]:
	var found: Array[PackedVector2Array] = []
	var on := true
	var left := length
	var stroke := PackedVector2Array([run[0]])
	for n in range(1,run.size()):
		var a := run[n-1]
		var b := run[n]
		while a!=b and a.distance_to(b)>=left:
			a = a.move_toward(b,left)
			if on:
				stroke.append(a)
				found.append(stroke)
			stroke = PackedVector2Array([a])
			on = not on
			left = length
		left -= a.distance_to(b)
		if on: stroke.append(b)
	if on and stroke.size()>1: found.append(stroke)
	return found


func _start() -> void:
	for layer in after: if layer._job or (layer.button.button_pressed and layer._wish and not (layer.drawn and layer.drawn.area.same(layer._wish))): return
	super()


func _process(delta: float) -> void:
	super(delta)
	# Still to come, as soon as the other layers are done.
	if not _job and _wish and (not drawn or not drawn.area.same(_wish) or drawn.ready<=_wish.last-_wish.first):
		_start()
		set_process(true)


class Team extends Trunks.Crew:
	func network(region: Net.Urban) -> Net: return Power.new(region)

	func places(net: Net,s: int) -> Array: return (net as Power).marks(s).map(func(mark): return [mark.x,mark.z,mark.kind])
