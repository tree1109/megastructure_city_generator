extends Node3D
## Each stage owns a sky and its matching cloud shadows. No global shader state.
const Works := preload("res://scripts/world/ring/core_works.gd")
const Parks := preload("res://scripts/world/ring/park_site.gd")
const Deck := preload("res://scripts/viewer/structure/deck_patch.gd")
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const Climate := preload("res://scripts/world/ring/room_climate.gd")
const View := preload("res://scripts/world/view/cloud_view.gd")
const MAX_LIGHTS := 18
const MAX_STORMS := View.MAX_STORMS # Match ring_clouds.gdshaderinc.
# Thread patterns of the high ice cloud in ring_sky.gdshader, in metres.
const VEIL := [Vector2(23000.,15000.),Vector2(26000.,11000.),Vector2(21000.,3400.)]
const REACH := 95.
# Ends of the first three shadow cascades in metres. The first one covers what
# stands around the traveller, with texels of about 2 cm.
const CASCADES := [14.,50.,160.]
const SHADOW_REACH := 440.
const SHADOW_EDGE := 1.4 # Softness, in texels of the largest atlas.
# The nearest lamps throw shadows. Each fades out before another takes over.
const LAMP_SHADOWS := 3
const LAMP_SHADOW_REACH := 36.
const HALO := .07 # Glow of the fog around the star, in the open.
# Daylight from every gate and gap, thrown back and forth in the well of a core.
const WELL_ENERGY := .6
const WELL_REACH := 130.
const FAR := 30000. # Full horizon plus elevation and a margin beyond its fade.
const BASE_EXPOSURE := .95
# Calibrate AgX once, before either eye adaptation or the star filter.
const AGX_COMPENSATION_EV := .8
const SCENE_EXPOSURE := BASE_EXPOSURE*pow(2.,AGX_COMPENSATION_EV)
const DARK_SECONDS := 7.5 # Time to cover 95% of the change in stops.
const LIGHT_SECONDS := 1.8
const MAX_STOPS := 2.25
var stream: Stage
var seen := -1
var dusk := 0. # Of the street lamps, as last placed.
var history: Deck.History
var after: bool
var env := Environment.new()
const Flora := preload("res://scripts/world/ring/flora.gd")
var sun := DirectionalLight3D.new()
var lamps := PackedVector3Array()
var pool: Array[OmniLight3D] = []
var lamp_shadows := LAMP_SHADOWS # As many as the player wants, up to that.
var brightness := 1. # Of the whole picture, on top of what the eyes do.
var well := OmniLight3D.new()
var core := Vector3.INF # Axis of the one around the camera, with its top.
var last := Vector3.INF
var seen_roofs := -1
# Sky access drives local mist and weather. Only eye_stops drives adaptation.
var exposure := 0.
var target := 0.
var eye_stops := 0.
var extra_stops := 0. # Asked for by the viewer, to see into dark storeys.
var star_filter := false
var horizon := 0.
var horizon_target := 0.
var sky_material := ShaderMaterial.new()
var surfaces: ShaderMaterial
var soil: ShaderMaterial
var clouds := MeshInstance3D.new()
var cloud_material := ShaderMaterial.new()
var shafts := preload("res://scripts/world/view/sun_shafts.gd").new()
var show := preload("res://scripts/world/view/storm_show.gd").new()
var field: Storms
var view: View
const CloudLOD := preload("res://scripts/world/view/cloud_lod.gd")
var distant: CloudLOD
var map_frame := Vector3.INF
var map_time := INF
const DOOR := 14. # Metres outside a building at which its storeys are known.
var room := Transform3D.IDENTITY
var room_size := Vector3.ZERO
var room_clear := 0.
var _room_at := Vector3.INF
var _room_seen := -1
var planes := Vector2(.09,FAR) # Near and far of the camera in use.
var extra := 0. # Cloud asked for beyond what the front brings.
var seconds := 0.
# Cloud travel within one kilometre lattice period, for diagnostics.
var drift := Vector2.ZERO
# Local Z of both weather limits, from the faces of the side walls.
var edges := Vector2(-INF,INF)
var outside := FogVolume.new()
var cover := .52
var coverage := .52
var drizzle := 0.
var morning := 0.
var immersion := 0.
var haze := .35
var precipitation := 0.
var daylight := 1.
var live := false
# High above the ground: share of haze left in the line of sight, and how far
# the sky has turned into space. Only a voyage changes these.
var thin := 1.
var aloft := 0.
var gathered := false # SDFGI supplies the ambient light.
var weather := true


func setup(source: Deck.History, evolved: bool, camera: Camera3D, stage: Stage) -> void:
	history = source
	after = evolved
	stream = stage
	surfaces = stage.surfaces_material
	soil = stage.ground_material
	field = Storms.new(history.city.plan.volume.data.world_seed)
	view = View.new(field.world_seed)
	distant = CloudLOD.new(field.world_seed)
	if view.pass_effect:
		var compositor := Compositor.new()
		compositor.compositor_effects = [view.pass_effect]
		camera.compositor = compositor
	camera.near = .09
	camera.far = FAR
	camera.fov = 69
	camera.environment = env
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.process_mode = Sky.PROCESS_MODE_REALTIME
	env.sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky_material.shader = preload("res://shaders/viewer/ring_sky.gdshader")
	env.sky.sky_material = sky_material
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#a3bed6")
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = SCENE_EXPOSURE
	env.fog_enabled = true
	env.fog_sky_affect = .015
	env.glow_enabled = true
	# Concentrate glow at the opening. Broad levels otherwise wash out the
	# silhouettes of beams and pillars when the eye has adapted to shade.
	env.glow_intensity = .30
	env.glow_hdr_threshold = 1.8
	env.glow_hdr_luminance_cap = 8.
	env.set_glow_level(0,.18)
	env.set_glow_level(1,.70)
	env.set_glow_level(2,.24)
	env.set_glow_level(3,.04)
	if RenderingServer.get_current_rendering_method()=="forward_plus":
		env.ssao_enabled = true
		env.ssao_radius = 1.2
		env.ssao_intensity = 5.
		env.ssao_detail = 1.
		env.ssao_light_affect = .35 # See _share_ambient() for its switch.
		env.ssil_enabled = true
		env.ssil_radius = 3.
		env.ssil_intensity = .66
		env.ssr_enabled = true
		env.ssr_max_steps = 48
		env.volumetric_fog_enabled = true
		env.volumetric_fog_sky_affect = .035
		env.volumetric_fog_length = 158.
		env.volumetric_fog_ambient_inject = .16
		env.volumetric_fog_albedo = Color("#b7d4ed")
		env.volumetric_fog_anisotropy = .48
		env.volumetric_fog_temporal_reprojection_amount = .82
	# A vertical star cannot use UP as the look-at reference axis.
	sun.basis = Basis.looking_at(Vector3.DOWN,Vector3.FORWARD)
	sun.light_color = Color("#ffedd5")
	sun.light_volumetric_fog_energy = .85
	var disk := Clock.Daylight.STAR/Clock.Daylight.R
	# Contact hardening mistakes a slab hundreds of metres above for open sky
	# and lets half the sun through every roof. Filter at a fixed width instead.
	sun.light_angular_distance = 0.
	sun.shadow_blur = SHADOW_EDGE
	sky_material.set_shader_parameter("disk_radius",disk)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = SHADOW_REACH
	sun.directional_shadow_split_1 = CASCADES[0]/SHADOW_REACH
	sun.directional_shadow_split_2 = CASCADES[1]/SHADOW_REACH
	sun.directional_shadow_split_3 = CASCADES[2]/SHADOW_REACH
	sun.directional_shadow_blend_splits = true
	add_child(sun)
	add_child(shafts)
	shafts.setup(stream.skyline)
	_shared("solar",sun.basis.z)
	cloud_material.shader = preload("res://shaders/world/storm_clouds.gdshader")
	if view.pass_effect:
		cloud_material.set_shader_parameter("cloud_light",view.pass_effect.light)
		cloud_material.set_shader_parameter("cloud_range",view.pass_effect.range_map)
		cloud_material.set_shader_parameter("cloud_volume",true)
	# Fog and cloud sit behind transparent details close to the observer.
	cloud_material.render_priority = -100
	var screen := QuadMesh.new()
	screen.size = Vector2.ONE*2.
	clouds.mesh = screen
	clouds.material_override = cloud_material
	clouds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	clouds.custom_aabb = AABB(Vector3.ONE*-60000.,Vector3.ONE*120000.)
	add_child(clouds)
	add_child(show)
	# Volumetric fog follows the camera, so remove its part behind a side wall.
	outside.size = Vector3(400.,600.,400.)
	outside.material = FogMaterial.new()
	outside.hide()
	add_child(outside)
	for i in MAX_LIGHTS:
		var light := OmniLight3D.new()
		light.light_color = Color("#ffac54")
		light.omni_range = 12.
		light.light_volumetric_fog_energy = 2.1
		light.layers |= 1 << 16 # LAYER of mirror_view.gd.
		if i<LAMP_SHADOWS:
			light.shadow_blur = 1.6
		light.hide()
		add_child(light)
		pool.append(light)
	# No single lamp: it neither shines on polish nor shows in the dust.
	well.name = "Well"
	well.light_color = Color("#a9c3d6")
	well.light_specular = 0.
	well.light_volumetric_fog_energy = 0.
	well.omni_range = WELL_REACH
	well.omni_attenuation = .6
	well.hide()
	add_child(well)
	_sample(camera.global_position)
	_share_clouds(camera.global_position,0.)
	exposure = target
	horizon = horizon_target
	_share_ambient()
	_grade()


# World-anchored cloud positions. Wrap 64-bit offsets before they enter
# shader vectors, so neither distance nor elapsed time costs precision.
func _share_clouds(p: Vector3, delta: float) -> void:
	var ox := stream.grid.world_x(Vector3.ZERO)
	var oz := stream.grid.world_z(Vector3.ZERO)
	var x := ox+floori(p.x+.5)
	var z := oz+floori(p.z+.5)
	view.follow(delta,seconds,x,z)
	edges = stream.rim.faces()+Vector2(Storms.RIM_INSET,-Storms.RIM_INSET)
	_shared("ring_edge",edges)
	show.bolt_material.set_shader_parameter("ring_edge",edges)
	outside.visible = minf(p.z-edges.x,edges.y-p.z)<200.
	if outside.visible:
		var south := edges.y-p.z<p.z-edges.x
		outside.position = Vector3(p.x,p.y,edges.y+200. if south else edges.x-200.)
		(outside.material as FogMaterial).density = -env.volumetric_fog_density
	var rim := Storms.inside_rim(z)
	view.locate(field,seconds,ox,oz,x,z)
	drift = view.drift
	_shared("deck_phase",view.phase.slice(0,8))
	_shared("deck_other",view.other.slice(0,8))
	_shared("deck_fade",view.fade)
	var frame := view.frame(ox,oz)
	if frame!=map_frame or view.mapped!=map_time:
		map_frame = frame
		map_time = view.mapped
		_shared("cloud_map_a",view.texture_a)
		_shared("cloud_map_b",view.texture_b)
		_shared("cloud_frame",frame)
	_share_veil(x,z)
	# A shaft falls out of the moving cloud into slower air and trails behind.
	var lean := field.winds.steering(x,z).normalized()*.19
	_shared("rain_lean",lean)
	_shared("frame_offset",Vector2(stream.grid.base)*Stage.Grid.Volume.SPAN)
	cloud_material.set_shader_parameter("valley_floor",field.ground(x,z))
	var discs := PackedVector4Array()
	var bodies := PackedVector4Array()
	# A dry preview still draws the cloud volumes. Project their exact
	# selection and extrapolated positions, leaving precipitation optional.
	for s in view.storms:
		var at := view.storm_position(s,seconds,ox,oz)
		discs.append(Vector4(at.x,at.y,s.radius,s.strength))
		bodies.append(Vector4(s.base,s.top,s.rain if live else 0.,s.mark))
	_shared("anvil_wind",field.winds.high_cloud(x,z).normalized())
	_shared("storm_count",discs.size())
	discs.resize(MAX_STORMS)
	bodies.resize(MAX_STORMS)
	_shared("storm_disc",discs)
	_shared("storm_body",bodies)
	# Sunlight at the observer uses the same clouds as the ground shaders.
	var sky := field.clouds.sample(seconds,x,z,4096)
	var above := smoothstep(sky.base,sky.top(),p.y)
	sky_material.set_shader_parameter("veil_cover",sky.high)
	coverage = clampf(sky.low+extra,0.,1.)
	var shade := 0.
	for i in mini(MAX_STORMS,discs.size()):
		if discs[i].w<=0.: break
		var mass := discs[i].w*(1.-smoothstep(.72,1.25,Vector2(p.x-discs[i].x,p.z-discs[i].y).length()/discs[i].z))
		mass *= 1.-smoothstep(bodies[i].y-400.,bodies[i].y,p.y)
		shade = maxf(shade,minf(1.,mass*1.4))
	var next := lerpf(coverage*(1.-above),1.,shade)*rim
	if absf(next-cover)>.0005:
		cover = next
		_grade()
	_find_room(p)
	var indirect := sqrt(daylight)
	view.submit(field,seconds,ox,oz,x,z,{"daylight":daylight,"haze":haze,"edges":edges,"extra":extra,"thin":thin,"exposure":exposure,"morning":morning,
		"planes":planes,"roof":stream.skyline.roof.layers,"roof_base":stream.skyline.roof._wrapped(),"room":room,"room_size":room_size,"room_clear":room_clear,
		"horizon":Color(.024,.042,.084).lerp(Color(.27,.46,.64),indirect),"flash":Vector4(show.at.x,show.at.y,show.at.z,show.glow)})


# Storeys around the camera, whose air keeps the cloud out. A little beyond the
# door they stay in use, so nothing changes on the threshold.
func _find_room(p: Vector3) -> void:
	if _room_seen==stream.revision+stream.houses and _room_at.distance_squared_to(p)<.04: return
	_room_seen = stream.revision+stream.houses
	_room_at = p
	room_clear = 0.
	var best := DOOR
	var center := stream.grid.key_at(p)
	for x in range(center.x-1,center.x+2):
		for z in range(center.y-1,center.y+2):
			var tile: Stage.Bay = stream.tiles.get(Vector2i(x,z))
			if not tile or not tile.visible: continue
			for layer: Node3D in tile.indoors(tile.to_local(p),DOOR):
				if not layer.has_meta(&"climate_zones"): continue
				var zones: Array = layer.get_meta(&"climate_zones")
				var local := layer.to_local(p)
				for zone: Climate.Zone in zones:
					if not zone.passage: continue
					var q := zone.frame.affine_inverse()*local
					var c := zone.area.get_center()
					var gap := Vector3(absf(q.x-c.x)-zone.area.size.x*.5,maxf(-.5-q.y,q.y-zone.height-.5),absf(q.z-c.y)-zone.area.size.y*.5)
					var away := maxf(gap.x,maxf(gap.y,gap.z))
					if away>=best: continue
					best = away
					# The stairwell joins every storey that is built out.
					var low := zone.frame.origin.y-.5
					var high := low+zone.height+1.
					for near: Climate.Zone in zones:
						if not near.passage or not near.frame.basis.is_equal_approx(zone.frame.basis): continue
						if Vector2(near.frame.origin.x-zone.frame.origin.x,near.frame.origin.z-zone.frame.origin.z).length()>.1: continue
						low = minf(low,near.frame.origin.y-.5)
						high = maxf(high,near.frame.origin.y+near.height+.5)
					var middle := zone.frame*Vector3(c.x,0.,c.y)
					middle.y = (low+high)*.5
					room = Transform3D(layer.global_basis*zone.frame.basis,layer.to_global(middle))
					room_size = Vector3(zone.area.size.x,high-low,zone.area.size.y)
					# Storeys without walls let some of it drift through.
					room_clear = 1.-.6*smoothstep(.35,.85,Climate.draught(zone,Vector3.ZERO,false))


# Ice threads drift with the high wind. They stand so far away that moving a
# few kilometres does not change where they are seen.
func _share_veil(x: int, z: int) -> void:
	var high := field.winds.high_cloud(x,z)
	var along := high.normalized() if high!=Vector2.ZERO else Vector2.DOWN
	sky_material.set_shader_parameter("high_wind",along)
	for part in [["veil_phase",0],["veil_other",1]]:
		var turn := floori(seconds/View.CYCLE+.5)
		if part[1]==1 and view.fade>0.: turn += 1 if seconds>turn*View.CYCLE else -1
		var moved := high.length()*(seconds-turn*View.CYCLE)/Clock.RATE
		var mark := hash(Vector3i(field.world_seed,turn,7417))
		var phase := PackedVector2Array()
		for i in 3: phase.append(Vector2(fposmod((mark&1023)-moved/VEIL[i].x+3.7*i,1024.),fposmod(((mark>>10)&1023)+9.1*i,1024.)))
		sky_material.set_shader_parameter(part[0],phase)


func ascend(haze_left: float, space: float, weather_near: bool) -> void:
	if thin==haze_left and aloft==space and weather==weather_near: return
	thin = haze_left
	aloft = space
	weather = weather_near
	clouds.visible = weather
	show.visible = weather
	_grade()


func _daylight(p: Vector3) -> float:
	var volume := history.city.plan.volume
	var x := clampi(floori(p.x/Deck.Volume.BAY),0,Deck.Volume.SIDE-1)
	var z := clampi(floori(p.z/Deck.Volume.BAY),0,Deck.Volume.SIDE-1)
	var light := 1.
	var roof := true
	# Read the floor supporting this camera, even below a broken slab.
	for y in volume.cell_at(x,z).floors:
		var record := history.decks[Vector3i(x,y,z)]
		if after and record.broken: continue
		var s := record.after if after else record.before
		var soil := Parks.DEPTH if Parks.at(volume,Vector3i(x,y,z))>=0 else 0
		if y-soil>p.y+1.:
			if roof: return .06
			break
		roof = false
		light = s.light
	return light


func _sample(p: Vector3) -> void:
	last = p
	seen = stream.revision
	dusk = smoothstep(.35,.05,daylight)
	seen_roofs = stream.skyline.roof.revision
	shafts.locate(p)
	var metered := stream.skyline.roof.sky_at(p)
	lamps = stream.lamps
	var id := Stage.Grid.parent(stream.grid.key_at(p))
	if not stream.grid.plans.has(id):
		# Nothing is above an observer who has left the loaded plans upwards.
		target = metered if is_finite(metered) and aloft<=0. else 1.
		horizon_target = 0.
		for lamp in pool: lamp.hide()
		core = Vector3.INF
		_light_well(p)
		return
	history = stream.grid.plans[id].history
	var local := p-stream.grid.local_offset(id)
	target = metered if is_finite(metered) else _daylight(local)
	var v := history.city.plan.volume
	var x := clampi(floori(local.x/Deck.Volume.BAY),0,Deck.Volume.SIDE-1)
	var z := clampi(floori(local.z/Deck.Volume.BAY),0,Deck.Volume.SIDE-1)
	var cell := v.cell_at(x,z)
	_find_core(local,p-local)
	_light_well(p)
	var moisture := clampf(cell.environment[2]*.01,0.,1.)
	if not live:
		haze = .14+.62*moisture
	horizon_target = smoothstep(220.,620.,p.y-cell.terrain)*smoothstep(.89,1.,target)*(1.-moisture)
	# Lamps burn around whatever is looked from, which may be far ahead of a
	# traveller on a train.
	var lens := get_viewport().get_camera_3d() if is_inside_tree() else null
	if lens and lens.global_position.distance_to(p)<1500.: p = lens.global_position
	var near: Array[Vector3] = []
	for loc in lamps:
		if loc.distance_squared_to(p)<REACH*REACH: near.append(loc)
	near.append_array(stream.freight.lights(p,REACH))
	# The boulevards burn at night, if a substation carries them.
	var streets := {}
	if dusk>0.:
		for loc in stream.street_lamps:
			if loc.distance_squared_to(p)>=REACH*REACH: continue
			near.append(loc)
			streets[loc] = true
	near.sort_custom(func(a: Vector3,b: Vector3): return a.distance_squared_to(p)<b.distance_squared_to(p))
	_throw_shadows(p,near)
	for i in pool.size():
		var lamp := pool[i]
		lamp.visible = i<near.size()
		if lamp.visible:
			lamp.position = near[i]
			lamp.light_energy = 9.*(1.-smoothstep(48.,REACH,p.distance_to(near[i])))*(dusk if streets.has(near[i]) else 1.)


func _find_core(local: Vector3, offset: Vector3) -> void:
	core = Vector3.INF
	var v := history.city.plan.volume
	for c in v.cores:
		var post := v.cores[c]
		if Vector2(local.x-post.center.x,local.z-post.center.z).length()>Works.LINING+4.: continue
		var top := post.shell_top
		if after: top = minf(top,history.cores.get(c,INF))
		core = Vector3(post.center.x,top,post.center.z)+offset
		return


# Hangs above the eyes and to one side, so that beams keep a lit and a dark
# side. Fades out before the wall, below the open top and in the sewer, which
# has lamps of its own.
func _light_well(p: Vector3) -> void:
	var share := 0.
	if core.is_finite():
		var away := Vector2(p.x-core.x,p.z-core.z).length()
		share = smoothstep(Works.LINING+2.,Works.LINING-10.,away)*smoothstep(Works.Sewer.SHELL,Works.Sewer.SHELL+8.,away)
		share *= smoothstep(0.,30.,core.y-p.y)*(1.-exposure)
	well.visible = share>.001
	if not well.visible: return
	var aside := Vector3(p.x-core.x,0.,p.z-core.z).rotated(Vector3.UP,1.)*.6
	well.position = Vector3(core.x,p.y+18.,core.z)+aside
	well.light_energy = WELL_ENERGY*share*lerpf(.1,1.,sqrt(daylight))


# A lamp loses its shadow at the distance where the next one in line gains its
# own, so walking past never switches a shadow on or off.
func _throw_shadows(p: Vector3, near: Array[Vector3]) -> void:
	var limit := LAMP_SHADOW_REACH
	if near.size()>lamp_shadows: limit = minf(limit,p.distance_to(near[lamp_shadows]))
	for i in LAMP_SHADOWS:
		var opacity := smoothstep(0.,8.,limit-p.distance_to(near[i])) if i<mini(near.size(),lamp_shadows) else 0.
		pool[i].shadow_opacity = opacity
		pool[i].shadow_enabled = opacity>0.


func _shared(param: StringName, value: Variant) -> void:
	sky_material.set_shader_parameter(param,value)
	if surfaces.shader: surfaces.set_shader_parameter(param,value)
	soil.set_shader_parameter(param,value)
	stream.foliage_material.set_shader_parameter(param,value)
	for coat: ShaderMaterial in stream.coats.values(): coat.set_shader_parameter(param,value)
	stream.freight.share(param,value)
	shafts.share(param,value)
	cloud_material.set_shader_parameter(param,value)
	if param!=&"daylight": stream.skyline.share(param,value)


# Before the first cloud map is drawn.
func expect_wave(start: float) -> void:
	field.fronts.wave = start
	view.expect_wave(start)
	for layer in distant.layers: layer.source.field.fronts.wave = start


func sync(clock: Clock, weather: Dictionary = {}, source: Storms = null) -> void:
	seconds = clock.seconds
	if source: field = source
	var reading := clock.illumination
	daylight = reading.visible
	var dir: Vector3 = reading.solar
	sun.basis = Basis.looking_at(-dir,Vector3.FORWARD)
	_shared("solar",dir)
	stream.skyline.share("season",Flora.season(seconds))
	sky_material.set_shader_parameter("blade",reading.travel)
	sky_material.set_shader_parameter("opening",reading.opening)
	var was_live := live
	live = not weather.is_empty()
	if live:
		drizzle = weather.get("drizzle",weather.precipitation)
		extra = maxf(0.,float(weather.cloud)-field.clouds.front_cover(seconds)) if not weather.has("overcast") else float(weather.get("extra",0.))
		immersion = weather.get("immersion",0.)
		morning = weather.get("morning",0.)
		# The compatible renderer has no fog map and shows the fog on the spot.
		if not view.pass_effect: cloud_material.set_shader_parameter("valley_fog",weather.get("fog",0.))
		haze = clampf(weather.humidity*.54+weather.precipitation*.46,0.,1.)
		precipitation = weather.precipitation
	elif was_live:
		# Leaving the weather preview must not leave the previous storm in
		# the extinction coefficient or on every surface.
		drizzle = 0.
		precipitation = 0.
		extra = 0.
		immersion = 0.
		morning = 0.
		if not view.pass_effect: cloud_material.set_shader_parameter("valley_fog",0.)
		if last.is_finite(): _sample(last)
	_grade()


func _grade() -> void:
	stream.skyline.light(daylight)
	_shared("cover_extra",extra)
	sky_material.set_shader_parameter("overcast",cover)
	if surfaces.shader: surfaces.set_shader_parameter("rain",precipitation*exposure)
	_shared("daylight",daylight)
	shafts.grade(daylight,drizzle,star_filter or not weather)
	sky_material.set_shader_parameter("haze",haze)
	cloud_material.set_shader_parameter("haze",haze)
	cloud_material.set_shader_parameter("exposure",exposure)
	sky_material.set_shader_parameter("visibility",horizon)
	# The star and the sky stay bright outside even while the camera is under
	# a deck. Surface shaders attenuate skylight without dimming lamps.
	sun.light_energy = 1.8*daylight
	var diffuse := sqrt(daylight)
	env.ambient_light_energy = .62*lerpf(.24,1.,diffuse)+show.ambient*.16
	# Dry air has kilometres of contrast. Rain adds local extinction;
	# under a roof there is less sky to scatter into the line of sight.
	# Storm rain is drawn as a bounded shaft by the cloud pass.
	var wet := drizzle*drizzle
	env.fog_light_color = Color("#4a657c").lerp(Color("#7194b5"),exposure)
	env.fog_light_energy = lerpf(.035,.92,diffuse)*lerpf(.38,1.,exposure)
	# The engine draws this glow in front of everything towards the star, even
	# on the underside of a deck. Where a roof hides the star it must go out.
	env.fog_sun_scatter = HALO*exposure
	env.fog_density = extinction(haze,cover,drizzle)*thin
	env.volumetric_fog_density = (.000025+.00012*haze*haze+.00072*wet)*(.26+.74*exposure)*(1.-aloft)


static func extinction(moisture: float, overcast: float, rain: float) -> float:
	return .000018+.000052*moisture*moisture+.000022*overcast*overcast+.00105*rain*rain


# Under SDFGI the roofs stay in the AO channel, where they always were.
func _share_ambient() -> void:
	gathered = env.sdfgi_enabled
	env.ssao_ao_channel_affect = 0. if gathered else 1.
	_shared("gathered",gathered)


func inspect_star(on: bool) -> void:
	star_filter = on
	env.glow_enabled = not on
	shafts.grade(daylight,drizzle,star_filter or not weather)
	_adapt(0.)


# A maintenance lamp can light the nearby path even under kilometres of
# concrete. Limit the response to its pool of light, especially in front.
func _near_light() -> float:
	var lens := get_viewport().get_camera_3d()
	if not lens: return 0.
	var strongest := 0.
	for lamp in pool:
		if not lamp.visible: continue
		var to_lamp := lamp.position-lens.global_position
		var distance := to_lamp.length()
		if distance>=lamp.omni_range: continue
		var facing := -lens.global_basis.z.dot(to_lamp.normalized())
		var reach := 1.-smoothstep(1.,lamp.omni_range,distance)
		strongest = maxf(strongest,reach*lerpf(.3,1.,smoothstep(-.3,.55,facing)))
	return strongest


# Work in stops so equal intervals have the same apparent rate, independent
# of frame rate and the artificial day clock. Never add light to black pixels.
func _adapt(delta: float) -> void:
	if star_filter:
		env.tonemap_exposure = SCENE_EXPOSURE*.12
		return
	var shelter := 1.-smoothstep(.015,.85,target)
	var desired := lerpf(.35,MAX_STOPS*shelter,sqrt(daylight))*(1.-aloft)
	if desired>0.: desired *= 1.-_near_light()
	var seconds_to_settle := DARK_SECONDS if desired>eye_stops else LIGHT_SECONDS
	eye_stops = lerpf(eye_stops,desired,1.-exp(-3.*delta/seconds_to_settle))
	if absf(eye_stops-desired)<.001: eye_stops = desired
	env.tonemap_exposure = SCENE_EXPOSURE*brightness*pow(2.,eye_stops+extra_stops)


## After a change of preferences, which may come while nothing else moves.
func refresh() -> void:
	_share_ambient()
	if last.is_finite(): _sample(last)
	_grade()
	_adapt(0.)


func _exit_tree() -> void:
	if distant: distant.close()


func _process(delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if not camera: return
	shafts.tick(delta)
	if env.sdfgi_enabled!=gathered: _share_ambient()
	planes = Vector2(camera.near,camera.far)
	var x := stream.grid.world_x(camera.global_position)
	var z := stream.grid.world_z(camera.global_position)
	distant.track(x,z,seconds,delta)
	distant.bind(sky_material,x,z)
	sky_material.set_shader_parameter("belt_front",field.clouds.front_cover(seconds))
	if weather: _share_clouds(camera.global_position,delta)
	_light_well(camera.global_position)
	show.tick(delta,seconds,field if live else null,stream,camera.global_position,1.-exposure)
	cloud_material.set_shader_parameter("flash",Vector4(show.at.x,show.at.y,show.at.z,show.glow))
	if show.changed: _grade()
	if absf(dusk-smoothstep(.35,.05,daylight))>.02 or seen!=stream.revision or seen_roofs!=stream.skyline.roof.revision or camera.global_position.distance_squared_to(last)>4.:
		_sample(camera.global_position)
		_grade()
	_adapt(delta)
	if is_equal_approx(exposure,target) and is_equal_approx(horizon,horizon_target): return
	horizon = move_toward(horizon,horizon_target,delta*.55)
	exposure = move_toward(exposure,target,delta*.66)
	_grade()
