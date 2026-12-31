extends Control
## X points right, Z down. Colour reflects installed geometry, not the target LOD.
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Hud := preload("res://scripts/viewer/preview_hud.gd")
const R := Stage.Grid.RADIUS
const PITCH := 18.
const START := Vector2(14,44)
const INK := [Color("#63dec8"),Color("#548dbc"),Color("#355269")]
const TEXT := Color("#c3d7e0")
var stream: Stage
var observer: Vector3
var heading: Vector2
var panel := Hud.style(Color("#091e2cec"),0,8)


func _ready() -> void:
	size = Vector2(190,310)
	position = Vector2(14,118)
	mouse_filter = MOUSE_FILTER_IGNORE


func update_view(p: Vector3, camera: Camera3D) -> void:
	if not visible: return
	observer = p
	var f := -camera.global_basis.z
	heading = Vector2(f.x,f.z).normalized()
	queue_redraw()


func _draw() -> void:
	if not stream or stream.grid.center==Vector2i.MAX: return
	draw_style_box(panel,Rect2(Vector2.ZERO,size))
	var font := get_theme_default_font()
	draw_string(font,Vector2(14,26),"區塊 LOD",HORIZONTAL_ALIGNMENT_LEFT,-1,15,TEXT)
	draw_string(font,Vector2(96,26),"256 m / 格",HORIZONTAL_ALIGNMENT_RIGHT,80,13,TEXT)
	var first := stream.grid.center-Vector2i.ONE*R
	var totals := Vector3i.ZERO
	for z in 2*R+1:
		for x in 2*R+1:
			var k := first+Vector2i(x,z)
			var at := START+Vector2(x,z)*PITCH
			var ink := Color("#192e3a")
			var tile := stream.tiles.get(k) as Stage.Bay
			if tile:
				totals[tile.detail] += 1
				ink = INK[tile.detail]
			elif not stream.grid.valid(k): ink = Color("#553d43")
			draw_rect(Rect2(at,Vector2.ONE*(PITCH-2.)),ink)
			if posmod(k.x,Stage.Grid.SIDE)==0:
				draw_line(at-Vector2.RIGHT,at-Vector2.RIGHT+Vector2.DOWN*PITCH,Color("#f2bb74"))
			if posmod(k.y,Stage.Grid.SIDE)==0:
				draw_line(at-Vector2.DOWN,at-Vector2.DOWN+Vector2.RIGHT*PITCH,Color("#f2bb74"))
	var point := START+(Vector2(observer.x,observer.z)/Stage.BAY-Vector2(first-stream.grid.base*Stage.Grid.SIDE))*PITCH-Vector2.ONE
	draw_circle(point,5.,Color("#102631"),true,-1.,true)
	draw_line(point,point+heading*12.,Color.WHITE,2.,true)
	draw_circle(point,3.,Color.WHITE,true,-1.,true)
	for i in 3:
		var at := Vector2(14+57*i,222)
		draw_rect(Rect2(at-Vector2(0,9),Vector2(8,8)),INK[i])
		draw_string(font,at+Vector2(12,1),"%s %d"%[["近","中","遠"][i],totals[i]],HORIZONTAL_ALIGNMENT_LEFT,-1,13,TEXT)
	var floors := stream.floor_counts
	draw_string(font,Vector2(14,272),"樓層    近 %d   中 %d   遠 %d"%[floors.x,floors.y,floors.z],HORIZONTAL_ALIGNMENT_LEFT,-1,13,TEXT)
	var skyline := stream.skyline
	var outer := skyline.horizon.pages.size() if skyline.horizon.visible else 0
	draw_string(font,Vector2(14,295),"遠景 %d  外圈 %d  移原點 %d"%[skyline.pages.size(),outer,stream.shifts],HORIZONTAL_ALIGNMENT_LEFT,-1,12,TEXT)
	var status := "生成中" if stream.grid.worker.is_started() else "快取 %d"%stream.grid.plans.size()
	draw_string(font,Vector2(14,248),"分區 %s    +X →  +Z ↓"%status,HORIZONTAL_ALIGNMENT_LEFT,-1,13,TEXT)
