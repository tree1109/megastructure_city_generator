extends "res://scripts/viewer/atlas/atlas_trunks.gd"
## Planned network of the great freight maglev over the terrain map, a layer of
## its own below the trunk roads. It waits until those are drawn.
const Freight := preload("res://scripts/world/ring/freight_network.gd")
const Trunks := preload("res://scripts/viewer/atlas/atlas_trunks.gd")
const LINE := Color("#c3f25a")
const EDGE := Color("#091720ed")
const TRACKS := Vector2(6000.,4000.)
var after: Trunks # Layer that goes first.


func _init() -> void:
	_crew = Team.new()
	_before = (Freight.LONG+1.)*Net.CELL


func setup(panel: Container, info: VBoxContainer) -> void:
	super(panel,info)
	button.text = "巨構幹線"
	button.tooltip_text = "大型磁浮貨運的規劃路線，主線沿環串連超大城市。目前只有路線，地面上還沒有橋和列車。"


func _describe() -> void:
	var keys := PackedStringArray([
		"[color=#%s]═══[/color] 巨構幹線     [color=#%s]━━[/color] 支線"%[LINE.to_html(false),LINE.to_html(false)],
		"[color=#%s]▣[/color] 貨運樞紐"%LINE.to_html(false)])
	if _wish and button.button_pressed:
		var total := _wish.last-_wish.first+1
		var ready := drawn.ready if drawn and drawn.area.same(_wish) else 0
		if ready<total: keys.append("[color=#aac6cc]正在規劃巨構幹線  %d / %d 段[/color]"%[ready,total])
	var text := "\n".join(keys)
	if text!=_shown:
		_shown = text
		_legend.text = text


func _paint() -> void:
	if not drawn or not _wish or drawn.area.world_seed!=_wish.world_seed: return
	var near := 1.-smoothstep(150.,3500.,metres)
	var fine := lerpf(1.,.6,smoothstep(6000.,20000.,metres))
	var main := lerpf(4.4,7.,near)*fine
	var spur := lerpf(1.8,3.,near)*fine
	var frame := Rect2(Vector2.ZERO,size).grow(MARGIN+30.)
	var strokes := [[],[]]
	for route in drawn.routes:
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
				strokes[int(route.kind==Net.RAIL)].append(run)
				run = PackedVector2Array()
			before = p
		if not run.is_empty(): strokes[int(route.kind==Net.RAIL)].append(run)
	for layer in 2: _ink(strokes[layer],[spur,main][layer]+2.4*fine,EDGE)
	for layer in 2: _ink(strokes[layer],[spur,main][layer],LINE)
	# Closer in, the main line shows both of its tracks.
	var tracks := seen(TRACKS,metres)
	if tracks>0.: _ink(strokes[1],main*.34,Color(EDGE,EDGE.a*tracks))
	for hub in drawn.cities:
		if hub[0].x<_edge.x or hub[0].x>_edge.y: continue
		var at := _screen(hub[0])
		if not frame.has_point(at): continue
		# A frame with room for the marker of the city itself.
		var r := lerpf(9.,12.,near)*lerpf(1.,.75,smoothstep(6000.,20000.,metres))
		for ring in [[r+1.6,EDGE],[r,LINE],[r-2.6,EDGE]]: sheet.draw_rect(Rect2(at-Vector2.ONE*ring[0],Vector2.ONE*ring[0]*2.),ring[1])


func _start() -> void:
	if after._job==null: super()


func _process(delta: float) -> void:
	super(delta)
	# Still to come, as soon as the other layer is done.
	if not _job and _wish and (not drawn or not drawn.area.same(_wish) or drawn.ready<=_wish.last-_wish.first):
		_start()
		set_process(true)


class Team extends Trunks.Crew:
	func network(region: Net.Urban) -> Net: return Freight.new(region)

	func places(net: Net,s: int) -> Array: return (net as Freight).hubs(s).map(func(hub): return [hub[0],hub[1],true])
