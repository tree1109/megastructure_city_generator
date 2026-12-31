extends SceneTree
## Nothing on the main buildings may cover a window, stand where a bridge
## ends or reach below the ground. The panels have the same colour up close
## and in the shaders.
const Bay := preload("res://scripts/viewer/structure/walkthrough_mesh.gd")
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Trim := preload("res://scripts/world/view/tower_trim.gd")
const City := Trim.City
const Facade := Trim.Facade
# Things people hung in front of their own window, by greatest width.
const HUNG := .5
var failures := 0


class Canvas:
	const Finish := {STEEL=1}
	var present := true
	var boxes := []

	func _box(p: Vector3, size: Vector3, _ink: String, _solid := false, _glow := false, b := Basis.IDENTITY, _finish := 0, _wall = null) -> void:
		boxes.append([Transform3D(b,p),size])

	func trim(p: Vector3, size: Vector3, _ink: String, b := Basis.IDENTITY, _finish := 0) -> void:
		boxes.append([Transform3D(b,p),size])


func check(ok: bool, message: String) -> void:
	if ok: return
	failures += 1
	if failures<20: printerr(message)


func _initialize() -> void:
	var shader := FileAccess.get_file_as_string("res://shaders/world/facade.gdshaderinc")
	var tones := PackedStringArray()
	for i in 5:
		var a := Color(City.FACADE[i]).srgb_to_linear()
		var b := Color(Facade.PANEL[i]).srgb_to_linear()
		tones.append("vec3(%.2f,%.2f,%.2f)"%[b.r/a.r,b.g/a.g,b.b/a.b])
	check(shader.contains("FACADE_PANEL[5] = {%s};"%",".join(tones)),"Panels differ from the shader: "+",".join(tones))
	var history: Bay.Space.History = Stage.Grid.Arrival.generate(61223,2361344,-129024).history
	var seen := {}
	var windows := 0
	var bridges := 0
	var boxes := 0
	var tried := 0
	for key: Vector3i in history.city.sites_at:
		var net: Bay.Routes
		for site: City.Site in history.city.sites_at[key]:
			if not Facade.USES.has(site.kind) and not site.kind in [City.MARKET,City.CIVIC]: continue
			var id := site.kind*8+site.variant
			if seen.get(id,0)>=2: continue
			seen[id] = seen.get(id,0)+1
			if not net: net = Bay.Routes.new(Bay.Space.new(history,key))
			for i in net.deck.plots.size():
				if net.deck.plots[i].site!=site: continue
				var ways := Trim.doors(net.deck.plots[i],net.bridges,i)
				var canvas := Canvas.new()
				Trim.detail(canvas,site,ways)
				for part in Trim.bodies(site,ways): canvas.boxes.append([Transform3D(part.basis,part.center),part.size])
				tried += 1
				boxes += canvas.boxes.size()
				bridges += ways.size()-1
				windows += _inspect(site,canvas.boxes,ways,"%s kind %d%s"%[key,site.kind,String.chr(65+site.variant)])
	check(windows>5000 and bridges>10,"Too little seen")
	print("Tower trim: %d buildings, %d parts, %d windows, %d bridge doors, failures %d"%[tried,boxes,windows,bridges,failures])
	quit(mini(failures,1))


func _inspect(site: City.Site, boxes: Array, ways: Array[Trim.Door], label: String) -> int:
	var bounds: Array[AABB] = []
	for box in boxes:
		var b: AABB = box[0]*AABB(-box[1]*.5,box[1])
		bounds.append(b)
		check(b.position.y>site.key.y-.35,"Below the ground "+label)
		for way in ways:
			if way.clear.size!=Vector3.ZERO: check(not way.clear.grow(-.02).intersects(b),"In the way of a bridge %s %s"%[label,box[1]])
	var count := 0
	for wall in Trim.walls(site):
		if not wall.look: continue
		var tall := wall.look.head_height()-wall.look.sill_height()
		for storey in wall.look.storeys:
			for bay in wall.bays:
				count += 1
				var pane: AABB = wall.frame*AABB(Vector3(bay.x-bay.y*.5+.04,storey*wall.look.rise+wall.look.sill_height()+.04,0),Vector3(bay.y-.08,tall-.08,.24))
				for i in bounds.size():
					if bounds[i].intersects(pane) and boxes[i][1][boxes[i][1].max_axis_index()]>HUNG:
						check(false,"Window covered by %s %s"%[boxes[i][1],label])
	return count
