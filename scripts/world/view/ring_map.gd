extends Node
## Keeps the nested maps of the distant ground around an observer. A worker
## collects lattices and outlines, the GPU draws them into textures. The old
## map of a level stays on screen until the new one is complete.
const Chart := preload("res://scripts/world/ring/ring_chart.gd")
const Palette := preload("res://scripts/world/view/flora_palette.gd")
const Flora := Chart.Flora
const Ring := Chart.Ring
const FRAMES := 2 # Until a requested viewport has drawn.
const FADE := .35
# Levels that place something at every distance come first.
const ORDER := [4,5,6,7,3,2,1,0]
const REGIONS := 60000
const CROWN := .62 # Light on a crown against level ground.
const TURN := .12 # Change of season that calls for new colours.
var season := Vector2.ZERO
var _woods: Image
var _woods_season := Vector2.INF
var levels: Array[Level] = []
var sheet := SubViewport.new() # Outlines, shared by all levels.
var plans := Plans.new()
var world: Ring
var region: Chart.Urban
var worker := Thread.new()
var job: Chart
var state := IDLE
var wait := 0
var place := PackedVector4Array()
var ready_share := PackedFloat32Array()
var changed := true # Textures differ from those last bound.
var baked := 0
var longest := 0. # Slowest worker job, milliseconds.
enum { IDLE, COLLECT, OUTLINE, DRAW }


class Plans extends Node2D:
	var chart: Chart
	func _draw() -> void:
		if not chart or not chart.detailed: return
		var unit := Vector2(Chart.SIZE[chart.level])/Vector2(Chart.SPAN[chart.level])
		var texel := 1./unit.x
		for road in chart.roads:
			# Narrower than a texel a road covers only part of it.
			draw_line(Vector2(road.x,road.y)*unit,Vector2(road.z,road.w)*unit,Color(0,0,1,minf(1.,26./texel*1.5)),1.,true)
		for i in chart.shapes.size():
			var tone := chart.tones[i]
			var shape := Transform2D(0.,unit,0.,Vector2.ZERO)*chart.shapes[i]
			draw_colored_polygon(shape,Color(1,maxf(.12,tone),0))


class Level:
	var charts: Array[Chart] = [null,null]
	var views: Array[SubViewport] = []
	var paints: Array[ShaderMaterial] = []
	var front := 0
	var share := 0.

	func chart() -> Chart:
		return charts[front]


func setup(value: int) -> void:
	world = Ring.new(value)
	region = Chart.Urban.new(world)
	place.resize(Chart.TIERS)
	ready_share.resize(Chart.TIERS)
	sheet.size = Chart.SIZE[0]
	sheet.disable_3d = true
	sheet.msaa_2d = Viewport.MSAA_4X
	sheet.render_target_update_mode = SubViewport.UPDATE_DISABLED
	sheet.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	var ground := ColorRect.new()
	ground.color = Color.BLACK
	ground.size = sheet.size
	sheet.add_child(ground)
	sheet.add_child(plans)
	add_child(sheet)
	for i in Chart.TIERS:
		var level := Level.new()
		levels.append(level)
		for n in 2:
			var view := SubViewport.new()
			view.size = Chart.SIZE[i]
			view.disable_3d = true
			view.use_hdr_2d = true
			view.transparent_bg = true
			view.render_target_update_mode = SubViewport.UPDATE_DISABLED
			var paint := ShaderMaterial.new()
			paint.shader = preload("res://shaders/world/ring_map_bake.gdshader")
			Palette.bind(paint)
			paint.set_shader_parameter("plans",sheet.get_texture())
			paint.set_shader_parameter("span",Vector2(Chart.SPAN[i]))
			paint.set_shader_parameter("texel",Vector2(Chart.SPAN[i])/Vector2(Chart.SIZE[i]))
			paint.set_shader_parameter("wooded",i==0)
			if world.land:
				paint.set_shader_parameter("land_height",world.land.textures()[0])
				paint.set_shader_parameter("land_ground",world.land.textures()[1])
				paint.set_shader_parameter("land_settle",world.land.textures()[2])
				paint.set_shader_parameter("land_water",world.land.textures()[3])
				paint.set_shader_parameter("land_on",true)
			var rect := ColorRect.new()
			rect.size = view.size
			rect.material = paint
			view.add_child(rect)
			add_child(view)
			level.views.append(view)
			level.paints.append(paint)


# Mean colour of closed forest seen from above, weighted by its share. Runs on
# the worker. Same seasons as leaf_season.gdshaderinc, averaged over trees.
static func canopy(season: Vector2) -> Image:
	var image := Image.create_empty(Palette.SIZE.x,Palette.SIZE.y,false,Image.FORMAT_RGBAH)
	var tint := {}
	for area: int in Flora.CANOPY:
		var kind := Flora.kind_in(area)
		var leaf := Flora.LEAF[kind].srgb_to_linear() as Color
		var ink := Vector3(leaf.r,leaf.g,leaf.b)
		var shine := ink.dot(Vector3(.3,.6,.1))
		var sum := Vector3.ZERO
		for i in 8:
			var own := (i+.5)/8.
			var mixed := ink
			if Flora.HABIT[kind]==Flora.DRY:
				mixed = ink.lerp(Vector3(1.6,1.12,.42).lerp(Vector3(1.35,1.1,.36),own)*shine*1.1,season.y*(.55+.4*own))
			elif Flora.HABIT[kind]==Flora.AUTUMN:
				var turned := season.x*smoothstep(0.,.25,own+season.x-1.15)
				mixed = ink.lerp(Vector3(2.1,.95,.22).lerp(Vector3(1.75,.55,.24),own)*shine*1.25,turned*.88)
			sum += mixed/8.
		# Crowns shade each other. The gain follows the distant pages.
		tint[area] = sum*Vector3(1.42,1.37,1.12)*Flora.GAIN[kind]*CROWN
	for y in Palette.SIZE.y:
		for x in Palette.SIZE.x:
			var share := Flora.weights(lerpf(-40.,40.,x/(Palette.SIZE.x-1.)),100.*y/(Palette.SIZE.y-1.))
			var sum := Color(0,0,0,0)
			for area: int in Flora.CANOPY:
				var part: float = share[area]*Flora.CANOPY[area]
				var v: Vector3 = tint[area]*part
				sum += Color(v.x,v.y,v.z,part)
			image.set_pixel(x,y,sum)
	return image


# Share of the window's half still ahead of the observer. 1 in the middle.
func margin(level: int, x: int, z: int) -> float:
	var chart := levels[level].chart()
	if not chart: return -1.
	var at := chart.offset(x,z)/Vector2(Chart.SPAN[level])
	var away := absf(at.x)
	if Chart.SPAN[level].y<Chart.WIDE:
		# Do not chase a middle that lies beyond the wall.
		away = maxf(away,absf(at.y))
	return 1.-away*2.


# Next level to renew, or -1. Missing ground first, then detail, then drift.
func choose(x: int, z: int, above: float) -> int:
	var finest := 0
	while finest<Chart.TIERS-1 and above*.0011>Chart.SPAN[finest+1].x/Chart.SIZE[finest+1].x*1.6: finest += 1
	for i: int in ORDER:
		if i>=finest and margin(i,x,z)<.12: return i
	for i in range(finest,Chart.DRAWN):
		if not levels[i].chart().detailed: return i
	for i in range(finest,Chart.TIERS):
		if margin(i,x,z)<.62: return i
	for i in range(finest,Chart.TIERS):
		if levels[i].chart().season.distance_to(season)>TURN: return i
	return -1


func _collect(chart: Chart, with_details: bool) -> float:
	var start := Time.get_ticks_usec()
	if region.sites.size()>REGIONS: region = Chart.Urban.new(world)
	if _woods_season!=chart.season:
		_woods = canopy(chart.season)
		_woods_season = chart.season
	chart.woods = _woods
	chart.build(world,region,with_details)
	return (Time.get_ticks_usec()-start)*.001


## Call once per frame with the observer's world position. `lead` is the
## distance travelled in the time one level takes.
func track(x: int, z: int, above: float, lead: Vector2, delta: float) -> void:
	match state:
		IDLE:
			var next := choose(x,z,above)
			if next>=0:
				# A place without any map gets the bare ground first.
				var bare := margin(next,x,z)<.12
				var ahead := lead.limit_length(Chart.SPAN[next].x*.14)
				var to_z := clampi(z+roundi(ahead.y),-Ring.HALF,Ring.HALF)
				job = Chart.new(next,Ring.along(x+roundi(ahead.x)),to_z)
				job.season = season
				if worker.start(_collect.bind(job,not bare),Thread.PRIORITY_LOW)!=OK: job = null
				else: state = COLLECT
		COLLECT:
			if not worker.is_alive():
				longest = maxf(longest,worker.wait_to_finish())
				if job.detailed:
					plans.chart = job
					plans.queue_redraw()
					sheet.render_target_update_mode = SubViewport.UPDATE_ONCE
					wait = FRAMES
					state = OUTLINE
				else: _draw_level()
		OUTLINE:
			wait -= 1
			if wait<=0: _draw_level()
		DRAW:
			wait -= 1
			if wait<=0: _install(x,z)
	for i in Chart.TIERS:
		var level := levels[i]
		var chart := level.chart()
		if not chart: continue
		level.share = minf(1.,level.share+delta/FADE)
		ready_share[i] = level.share
		var at := chart.offset(x,z)
		place[i] = Vector4(at.x,at.y,Chart.SPAN[i].x,Chart.SPAN[i].y)


func _draw_level() -> void:
	var level := levels[job.level]
	var back := 1-level.front
	var paint := level.paints[back]
	paint.set_shader_parameter("table",ImageTexture.create_from_image(job.table))
	paint.set_shader_parameter("canopy_tones",ImageTexture.create_from_image(job.woods))
	paint.set_shader_parameter("phase",job.phase)
	paint.set_shader_parameter("place",job.place)
	paint.set_shader_parameter("low_z",float(job.z))
	if world.land: paint.set_shader_parameter("land_offset",Vector2(Ring.along(job.x-world.land.X),job.z-world.land.Z))
	paint.set_shader_parameter("corner",Vector2i((job.x>>8)&524287,(job.z>>8)&524287))
	paint.set_shader_parameter("drawn",job.detailed)
	level.views[back].render_target_update_mode = SubViewport.UPDATE_ONCE
	wait = FRAMES
	state = DRAW


func _install(x: int, z: int) -> void:
	var level := levels[job.level]
	# New ground fades in over the coarser level. A drifted window shows the
	# same ground as before and replaces it at once.
	if margin(job.level,x,z)<.12: level.share = 0.
	level.front = 1-level.front
	level.charts[level.front] = job
	changed = true
	baked += 1
	job = null
	plans.chart = null
	state = IDLE


# True once every distance shows real ground.
func complete() -> bool:
	for i in range(4,Chart.TIERS):
		if levels[i].share<1.: return false
	return true


func texture(level: int) -> Texture2D:
	return levels[level].views[levels[level].front].get_texture()


func bind(material: ShaderMaterial) -> void:
	if changed:
		for i in Chart.TIERS:
			if levels[i].chart(): material.set_shader_parameter("map_%d"%i,texture(i))
	material.set_shader_parameter("map_place",place)
	material.set_shader_parameter("map_ready",ready_share)


func _exit_tree() -> void:
	if worker.is_started(): worker.wait_to_finish()
