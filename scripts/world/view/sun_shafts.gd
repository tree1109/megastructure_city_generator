extends Node3D
## The artificial star is vertical. The roof atlas gives the first surface
## it strikes. A coarse envelope limits visible dust to the height of the city.
const Skyline := preload("res://scripts/world/view/ring_skyline.gd")
const Grid := Skyline.Grid
const RADIUS := 4
const WIDTH := RADIUS*2+1
const MOTES := 2048
const REACH := 640.
var shafts := ShaderMaterial.new()
var dust := ShaderMaterial.new()
var beam := MeshInstance3D.new()
var motes := MultiMeshInstance3D.new()
var envelope := Image.create_empty(WIDTH,WIDTH,false,Image.FORMAT_RGBAF)
var texture := ImageTexture.create_from_image(envelope)
var sky: Skyline
var anchor := Vector2i.MAX
var frame := Vector2i.MAX
var revision := -1
var loaded: Array[int] = []
var top := -INF
var bottom := INF
var altitude := INF
var wanted := true # By the player.
var phase := 0.


func setup(source: Skyline) -> void:
	sky = source
	shafts.shader = preload("res://shaders/world/sun_shafts.gdshader")
	dust.shader = preload("res://shaders/world/sun_dust.gdshader")
	# Above cloud and rain, below close transparent objects.
	shafts.render_priority = -95
	dust.render_priority = -94
	for material in [shafts,dust]:
		sky.roof.bind(material)
		material.set_shader_parameter("city_heights",texture)
	shafts.set_shader_parameter("reach",REACH)
	var screen := QuadMesh.new()
	screen.size = Vector2.ONE*2.
	beam.mesh = screen
	beam.material_override = shafts
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = QuadMesh.new()
	batch.instance_count = MOTES
	var rng := RandomNumberGenerator.new()
	rng.seed = 4153
	for i in MOTES:
		batch.set_instance_transform(i,Transform3D.IDENTITY)
		batch.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
	# One small periodic noise table replaces two interpolated hashes at
	# every ray sample. Keep it independent of the simulation's random state.
	const SIZE := 128
	var noise := PackedByteArray()
	noise.resize(SIZE*SIZE)
	for i in noise.size(): noise[i] = rng.randi()&255
	var grain := Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_R8,noise)
	shafts.set_shader_parameter("grain",ImageTexture.create_from_image(grain))
	motes.multimesh = batch
	motes.material_override = dust
	for instance in [beam,motes]:
		instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		instance.custom_aabb = AABB(-Vector3.ONE*60000.,Vector3.ONE*120000.)
		add_child(instance)
	hide()


func _exit_tree() -> void:
	if sky:
		sky.roof.release(shafts)
		sky.roof.release(dust)


func share(param: StringName, value: Variant) -> void:
	shafts.set_shader_parameter(param,value)
	dust.set_shader_parameter(param,value)


func _bounds(key: Vector2i) -> Vector2:
	var id := Grid.parent(key)
	if not sky.roof.heights.has(id) or not sky.pages.has(id): return Vector2(INF,-INF)
	var at := Grid.local(key)
	return sky.pages[id].light_bounds[at.y*Grid.SIDE+at.x]


# Store weighted height so interpolation never drags a lit ledge down to
# sea level. A pit can be open all the way down or end on a lower terrace.
func _rebuild(first: Vector2i) -> void:
	top = -INF
	bottom = INF
	# One extra row for neighbouring ledges. Resolve page ownership once.
	const SIDE := WIDTH+2
	var bounds := PackedVector2Array()
	for j in SIDE:
		for i in SIDE:
			bounds.append(_bounds(first+Vector2i(i-1,j-1)))
	for z in WIDTH:
		for x in WIDTH:
			var k := (z+1)*SIDE+x+1
			var known := is_finite(bounds[k].x)
			var ceiling := bounds[k].y
			var strength := 1.
			if known:
				# The outer row only supplies bilinear interpolation.
				if maxi(absi(x-RADIUS),absi(z-RADIUS))<RADIUS:
					bottom = minf(bottom,bounds[k].x)
				var wall := ceiling
				var count := 0
				for dz in range(-1,2):
					for dx in range(-1,2):
						var neighbor := bounds[k+dz*SIDE+dx].y
						if neighbor<=ceiling: continue
						count += 1
						wall = maxf(wall,neighbor)
				if is_finite(ceiling):
					ceiling = lerpf(ceiling,wall,smoothstep(1.,4.,count))
				else:
					ceiling = wall
					strength = smoothstep(2.,6.,count)
			if not is_finite(ceiling): strength = 0.
			if strength>0.: top = maxf(top,ceiling)
			envelope.set_pixel(x,z,Color(ceiling*strength if strength>0. else 0.,strength,float(known),0.))
	texture.update(envelope)
	if is_finite(top) and is_finite(bottom):
		shafts.set_shader_parameter("limits",Vector2(bottom,top))


func locate(p: Vector3) -> void:
	altitude = p.y
	var origin := sky.roof.base*Grid.SIDE
	var center := Grid.cell(p)+origin
	if center==anchor and origin==frame and revision==sky.roof.revision: return
	revision = sky.roof.revision
	var first := center-Vector2i.ONE*RADIUS
	if frame!=origin or anchor!=center:
		frame = origin
		share("city_origin",Vector2(first-origin)*Grid.BAY)
	# Far skyline arrivals should not invalidate a stationary local field.
	var nearby: Array[int] = []
	var lo := Grid.parent(first-Vector2i.ONE)
	var hi := Grid.parent(first+Vector2i.ONE*WIDTH)
	for z in range(lo.y,hi.y+1):
		for x in range(lo.x,hi.x+1):
			var id := Vector2i(x,z)
			# A provisional page can be replaced at exactly the same address.
			if sky.roof.heights.has(id): nearby.append(sky.roof.heights[id].get_instance_id())
	if anchor!=center or nearby!=loaded:
		anchor = center
		loaded = nearby
		_rebuild(first)


func grade(sun: float, rain: float, filtered: bool) -> void:
	var strength := sun*(1.-smoothstep(.05,.92,rain))
	visible = wanted and not filtered and strength>.001 and altitude<top+REACH and altitude>bottom-REACH
	motes.visible = altitude<top+16. and altitude>bottom-16.
	if visible: share("shaft_energy",strength)


# Gentle real-time drift, independent of accelerated astronomical time.
func tick(delta: float) -> void:
	if not visible: return
	phase = fposmod(phase+delta*TAU/120.,TAU)
	share("dust_phase",phase)
