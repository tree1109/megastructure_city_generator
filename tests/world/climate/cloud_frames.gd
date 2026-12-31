extends SceneTree
## Forward+ integration check for the full-screen cloud pass. No city stream required.
const View := preload("res://scripts/world/view/cloud_view.gd")
const X := 2014701
const Z := -490500
const START := 75.*86400.+6.*3600.+41.*60.+24.
var failures := 0
var screen := SubViewport.new()
var veil := ShaderMaterial.new()


func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)


func _initialize() -> void:
	_run()


func _draw(frames: int) -> void:
	for i in frames: await RenderingServer.frame_post_draw


func _solid(size: int, color: Color) -> ImageTexture:
	var image := Image.create_empty(size,size,false,Image.FORMAT_RGBAF)
	image.fill(color)
	return ImageTexture.create_from_image(image)


func _probe(light: Color, width: int) -> bool:
	veil.set_shader_parameter("cloud_light",_solid(8,light))
	veil.set_shader_parameter("cloud_range",_solid(width,Color(2000.,1e6,0.,0.)))
	await _draw(2)
	var pixel := screen.get_texture().get_image().get_pixel(12,12)
	return pixel.r>pixel.g+.2 and pixel.b>pixel.g+.2


func _run() -> void:
	await process_frame
	var view := View.new(114514)
	var effect := view.pass_effect
	if not effect or not RenderingServer.get_rendering_device():
		print("Cloud frames require Forward+")
		screen.free()
		quit()
		return
	screen.size = Vector2i(256,144)
	screen.msaa_3d = Viewport.MSAA_4X
	screen.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	screen.own_world_3d = true
	root.add_child(screen)
	var camera := Camera3D.new()
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color(.08,.08,.08)
	camera.far = 60000.
	screen.add_child(camera)
	var quad := MeshInstance3D.new()
	quad.mesh = QuadMesh.new()
	quad.mesh.size = Vector2(2,2)
	quad.position.z = -1.
	veil.shader = preload("res://shaders/world/storm_clouds.gdshader")
	veil.set_shader_parameter("cloud_volume",true)
	quad.material_override = veil
	screen.add_child(quad)
	# Magenta makes an unexpected contribution easy to spot after tonemapping.
	check(await _probe(Color(1,0,1,1),8),"Valid cloud samples should reach the screen")
	check(not await _probe(Color(1,0,1,1),4),"Ignore a mismatched light and depth pair")
	check(not await _probe(Color(1,0,1,2),8),"Ignore corrupt cloud opacity")

	var field := View.Storms.new(114514)
	camera.compositor = Compositor.new()
	camera.compositor.compositor_effects = [effect]
	veil.set_shader_parameter("cloud_light",effect.light)
	veil.set_shader_parameter("cloud_range",effect.range_map)
	view.follow(0.,START,X,Z)
	view.locate(field,START,X,Z,X,Z)
	var look := {"daylight":1.,"haze":.3,"planes":Vector2(camera.near,camera.far),
		"edges":Vector2(-2097152.-Z,2097152.-Z),"horizon":Color(.27,.46,.64)}
	view.submit(field,START,X,Z,X,Z,look)
	await _draw(5)
	var previous := effect.light.texture_rd_rid
	var previous_range := effect.range_map.texture_rd_rid
	check(effect.light.get_width()==128,"Initial half-resolution target")
	# Simulate a weather map not yet available during a render-size change.
	effect._lock.lock()
	effect.map_b = RID()
	effect._lock.unlock()
	screen.size = Vector2i(321,173)
	await _draw(3)
	check(effect.light.texture_rd_rid==previous and effect.range_map.texture_rd_rid==previous_range,"Keep the last complete frame while waiting on weather")
	view.submit(field,START,X,Z,X,Z,look)
	await _draw(4)
	check(effect.light.get_size()==Vector2(161,87) and effect.range_map.get_size()==effect.light.get_size(),"Recover both textures at odd dimensions")
	for i in 12:
		camera.rotate_y(.21)
		screen.size = Vector2i(258+i,144+i)
		await _draw(1)
	await _draw(3)
	check(effect.light.get_size()==Vector2(135,78) and effect.range_map.get_size()==effect.light.get_size(),"Rapid resize settles on the latest pair")
	# Leave the material alive while the camera and its effect go away.
	var light := effect.light
	var distances := effect.range_map
	var owner: WeakRef = weakref(effect)
	# Check the material-facing handles. A detached wrapper creates a placeholder on demand.
	var old_light := light.get_rid()
	var old_range := distances.get_rid()
	camera.compositor.compositor_effects = []
	screen.queue_free()
	view.pass_effect = null
	effect = null
	await _draw(8)
	check(owner.get_ref()==null and light.get_rid()!=old_light and distances.get_rid()!=old_range,"Detach the material before releasing GPU textures")
	print("Cloud frame failures: ",failures)
	quit(failures)
