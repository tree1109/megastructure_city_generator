extends SceneTree
const Parks := preload("res://scripts/world/ring/park_site.gd")
const Skyline := preload("res://scripts/world/view/ring_skyline.gd")
const Roof := Skyline.Roof
const Grid := Skyline.Grid
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		printerr(label)


func height(image: Image, x: float, z: float) -> float:
	return image.get_pixel(floori(x/Roof.CELL),floori(z/Roof.CELL)).r


func _initialize() -> void:
	# A sloped quad facing up over ground, with an underside and a wall.
	var points := PackedVector3Array([Vector3(800,100,800),Vector3(1600,300,800),Vector3(800,100,1600),
		Vector3(0,0,0),Vector3(4096,0,0),Vector3(0,0,4096),
		Vector3(800,900,800),Vector3(800,900,1600),Vector3(1600,900,800)])
	var kinds := PackedVector2Array()
	for i in 9: kinds.append(Vector2(-2,0) if i>2 and i<6 else Vector2.ZERO)
	var image := Roof.rasterize(points,PackedInt32Array([0,1,2,3,4,5,6,7,8]),kinds)
	check(absf(height(image,1004,804)-151.)<.6,"Interpolate a sloped roof")
	check(height(image,404,404)==Roof.EMPTY,"Terrain never shades itself")
	check(height(image,1596,1596)==Roof.EMPTY,"Outside the triangle")

	# Every surviving deck of a real plan covers its own column.
	var chunk := Grid.Ring.Chunk.new(61223,2359296+2048,-131072+2048,Grid.Volume.SPAN)
	var data := Grid.Arrival.generate(61223,chunk.center_x(),chunk.center_z())
	var page := Skyline.Page.new()
	var started := Time.get_ticks_msec()
	var baked := Skyline._bake(&"test",page,chunk,data,true)
	print("Bake ",Time.get_ticks_msec()-started," ms  triangles ",page.indices.size()/3)
	var decks := 0
	var open := 0
	for key: Vector3i in data.history.decks:
		if data.history.fallen.has(key) or mini(key.x,key.z)<0 or maxi(key.x,key.z)>=Grid.SIDE: continue
		decks += 1
		# Sample the largest solid triangle of the aged contour. Cut bays may
		# be empty at their centre.
		var form := preload("res://scripts/world/ring/terrace.gd").new(data.history.city,key,data.history,false)
		var plan: PackedVector2Array = form.plan
		var faces := Geometry2D.triangulate_polygon(plan)
		var middle := Vector2.ZERO
		var largest := 0.
		for i in range(0,faces.size(),3):
			var p := plan[faces[i]]
			var q := plan[faces[i+1]]
			var r := plan[faces[i+2]]
			var center := (p+q+r)/3.
			if absf((q-p).cross(r-p))<=largest or not Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.).has_point(center): continue
			largest = absf((q-p).cross(r-p))
			middle = center
		check(largest>0.,"Solid part of deck")
		var h := height(baked,middle.x,middle.y)
		# The soil of a park lies lower than the streets.
		check(h>=key.y-1.-(Parks.DEPTH if form.basin>=0 else 0),"Deck %s missing from roof map (%s)"%[key,h])
	for z in 512:
		for x in 512:
			if baked.get_pixel(x*baked.get_width()/512,z*baked.get_height()/512).r<0.: open += 1
	check(decks>0 and open>0,"Both decks and open sky")
	var strips := 0
	for i in page.vertices.size():
		if page.surfaces[i].x> -2.5: continue
		strips += 1
		var p := page.vertices[i]
		check(p.x==0. or p.z==0. or p.x==Skyline.SPAN or p.z==Skyline.SPAN,"Skirt on plan border")
	check(strips>0,"Border skirts")
	check(page.vertices.size()==page.owners.size() and page.owners.size()==page.colors.size() and page.colors.size()==page.surfaces.size(),"Skirt attributes")

	# Wrapped layers: a late removal must not clear the plan that replaced it.
	var roof := Roof.new()
	check(Roof.layer(Vector2i(-1,-1))==63 and Roof.layer(Vector2i(7,7))==63,"Negative plans wrap")
	roof.install(Vector2i(-1,-1),baked)
	roof.install(Vector2i(7,7),baked)
	roof.remove(Vector2i(-1,-1))
	check(roof.owners[63]==Vector2i(7,7),"Keep the newer plan")
	roof.remove(Vector2i(7,7))
	check(roof.owners.is_empty(),"Release")
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/viewer/ring_skyline.gdshader")
	roof.bind(material)
	roof.relocate(Vector2i(-3,9))
	check(material.get_shader_parameter("roof_base")==Vector2i(5,1),"Follow the floating origin")
	roof.release(material)
	check(roof.materials.is_empty(),"Unbind")
	print("Roof shade failures: ",failures)
	quit(failures)
