extends RefCounted
## Feeds the sky and the distant pages with the state of a voyage.
const Voyage := preload("res://scripts/viewer/structure/voyage.gd")
const Band := preload("res://scripts/world/ring/ring_band.gd")
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Air := preload("res://scripts/viewer/structure/deck_atmosphere.gd")
const R := Voyage.R
const AIR_DEPTH := 8000.
const HAZE_DEPTH := 1100.
const FAREWELL := Vector2(3000.,14000.) # Ground sky gives way to space.
const PAGES := Vector2(14000.,22000.) # Finish before sky clouds take over at 28 km.
const NEARBY := Vector2(1500.,6000.) # From here pages blend into the map around them.
const FAR := Air.FAR
const Map := preload("res://scripts/world/view/ring_map.gd")
const WEATHER_TOP := 45000. # Local volume only. The regional sky continues above this.
static var _bands := {}
var air: Air
var image: Image
var _baker: Band
var _task := -1
var amount := 0.
var map := Map.new()
var _last := Vector3.INF
var _drift := Vector2.ZERO


func _init(source: Air, value: int) -> void:
	air = source
	var paint := air.sky_material
	image = _bands.get(value)
	if not image:
		_baker = Band.new(value)
		_task = WorkerThreadPool.add_task(_bake)
		var plain := Image.create_empty(1,1,false,Image.FORMAT_RGBAF)
		plain.set_pixel(0,0,Color(.11,.13,.07))
		paint.set_shader_parameter("band",ImageTexture.create_from_image(plain))
	else: paint.set_shader_parameter("band",ImageTexture.create_from_image(image))


func _bake() -> void:
	_bands[_baker.world.world_seed] = _baker.bake()


func close() -> void:
	if _task>=0: WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1


# Mean pigment of the ring at this distance from its middle.
func pigment(z: float) -> Vector3:
	var c := Color(.11,.13,.07)
	if image: c = image.get_pixel(clampi(floori((z/Voyage.Ring.WIDTH+.5)*image.get_width()),0,image.get_width()-1),0)
	return Vector3(c.r,c.g,c.b)


# Follow the observer with the maps. Pages take them in local metres.
func _chart(stage, at: Vector3, above: float, delta: float) -> void:
	var x: int = stage.grid.world_x(at)
	var z: int = stage.grid.world_z(at)
	if not map.is_inside_tree():
		stage.add_child(map)
		map.setup(stage.grid.origin.seed_value)
	if _last.is_finite() and delta>0.:
		var step := Vector2(Voyage.Ring.along(x-roundi(_last.x)),z-_last.z)/delta
		# A jump back to the chosen deck is no speed.
		if step.length()*delta>maxf(20000.,above*.5): step = Vector2.ZERO
		_drift = _drift.lerp(step,minf(1.,delta*4.))
	_last = Vector3(x,0,z)
	map.season = Air.Flora.season(air.seconds)
	map.track(x,z,above,_drift,delta)
	map.bind(air.sky_material)
	var melted := {&"map_on":true}
	if map.changed:
		for i in 3:
			if map.levels[i].chart(): melted[StringName("map_%d"%i)] = map.texture(i)
	var places := PackedVector4Array()
	var shares := map.ready_share.duplicate()
	var origin_x: int = stage.grid.world_x(Vector3.ZERO)
	var origin_z: int = stage.grid.world_z(Vector3.ZERO)
	for i in map.levels.size():
		var chart = map.levels[i].chart()
		var middle: Vector2 = chart.offset(origin_x,origin_z) if chart else Vector2.ZERO
		places.append(Vector4(middle.x,middle.y,Map.Chart.SPAN[i].x,Map.Chart.SPAN[i].y))
		# Pages reach a few kilometres. Three levels cover every gap.
		if i>=3: shares[i] = 0.
	melted[&"map_place"] = places
	melted[&"map_ready"] = shares
	stage.skyline.melt(melted)
	map.changed = false


func _cloudy() -> float:
	return clampf(air.coverage,0.,1.)


func sync(voyage: Voyage, at: Vector3, ground: float, clock: Clock, stage, delta: float) -> void:
	var z := float(stage.grid.world_z(at))
	var skyline = stage.skyline
	if _task>=0 and WorkerThreadPool.is_task_completed(_task):
		close()
		image = _bands[_baker.world.world_seed]
		air.sky_material.set_shader_parameter("band",ImageTexture.create_from_image(image))
	var above := maxf(0.,voyage.height-ground)
	amount = smoothstep(FAREWELL.x,FAREWELL.y,above)
	var haze := HAZE_DEPTH/maxf(above,1.)*(1.-exp(-above/HAZE_DEPTH))
	air.ascend(lerpf(1.,haze,smoothstep(2500.,6000.,above)),amount,above<WEATHER_TOP)
	# The band carries the walls once the camera node stops rising.
	stage.rim.visible = voyage.height<Voyage.PARK
	var thin := exp(-maxf(0.,voyage.height)/AIR_DEPTH)
	skyline.thin = air.thin
	_chart(stage,at,above,delta)
	var melted := {&"lift_ink":pigment(z),&"lift_air":1.-thin,&"lift_day":clock.daylight,&"cloudy":_cloudy()}
	melted[&"lift"] = amount
	melted[&"lift_edge"] = 1.-smoothstep(PAGES.x,PAGES.y,maxf(above,voyage.height-5000.))
	melted[&"lift_rim"] = smoothstep(NEARBY.x,NEARBY.y,above)
	skyline.melt(melted)
	# Pages stay sharp from well above the clouds.
	var lens: Camera3D = stage.get_viewport().get_camera_3d()
	if lens: lens.far = maxf(FAR,minf(above,PAGES.y)*1.35+4000.)
	var paint := air.sky_material
	var fog := air.env.fog_light_color.srgb_to_linear()*air.env.fog_light_energy
	paint.set_shader_parameter("map_on",true)
	paint.set_shader_parameter("fog_ink",Vector4(fog.r,fog.g,fog.b,air.env.fog_density))
	paint.set_shader_parameter("over",maxf(2.,above)/R)
	paint.set_shader_parameter("climb",voyage.height/R)
	paint.set_shader_parameter("aside",z/R)
	paint.set_shader_parameter("cloudy",_cloudy())
	paint.set_shader_parameter("space",amount)
	if amount<=0.: return
	var reach := voyage.reach()
	var away := Vector2(reach,z)
	var model := clock.array_model
	paint.set_shader_parameter("thin_air",thin)
	# Sum of squares less one, in 64 bits.
	var squared := (reach*reach+z*z)/(Voyage.STAR*Voyage.STAR)
	paint.set_shader_parameter("star_far",Vector2(sqrt(squared),squared-1.))
	paint.set_shader_parameter("star_way",Vector3(0.,reach/sqrt(reach*reach+z*z),-z/sqrt(reach*reach+z*z)))
	var ends := Voyage.shade_ends(model,clock.seconds,clock.local_seconds)
	paint.set_shader_parameter("shade_radius",model.radius/R)
	paint.set_shader_parameter("shade_pitch",model.pitch/R)
	paint.set_shader_parameter("shade_half",model.width*.5/R)
	paint.set_shader_parameter("shade_gap",(reach-model.radius)/R)
	paint.set_shader_parameter("shade_span",Vector2(ends[0]/R,ends[1]/R))
	paint.set_shader_parameter("star_turn",fposmod(model.spin*clock.seconds+TAU*clock.x/Voyage.Ring.LENGTH,TAU))
	paint.set_shader_parameter("day_clock",Vector4(clock.local_seconds/Clock.DAY,fposmod(clock.seconds/Clock.DAY,Clock.DAYS_PER_YEAR),model.sectors,model.transit/(2.*Clock.DAY)))
	paint.set_shader_parameter("day_length",Vector3(model.winter,model.summer,Clock.DAYS_PER_YEAR))
	paint.set_shader_parameter("midwinter",Voyage.Daylight.WINTER_MID)
