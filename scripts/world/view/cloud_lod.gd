extends RefCounted
## Three overlapping windows beyond CloudView's near volumes. Each worker
## owns its climate caches. Only the main thread touches GPU resources.
const Region := preload("res://scripts/world/climate/cloud_region.gd")
const Ring := Region.Ring
const PITCH := [8192,32768,262144]
const INTERVAL := [600.,1800.,5400.]
const SIDE := 48
# The last level spans both walls. Spend its samples along the ring instead
# of repeatedly clamping most of a square texture to the two edges.
const BELT := 2
const BELT_SIZE := Vector2i(192,(Ring.WIDTH/PITCH[BELT])+1)
const TOWER_SIDE := 256
const CACHE_SIZE := 4
const BLEND := .48
var layers: Array[Layer] = []
var phase := Vector2.ZERO
var drift := Vector2.ZERO
var belt_drift := Vector2.ZERO


class Page:
	var x: int
	var z: int
	var seconds: float
	var span: int
	var weather: Image
	var towers: Image
	var sheet: ImageTexture
	var heads: ImageTexture

	func offset(px: int, pz: int) -> Vector2:
		return Vector2(Ring.along(px-x),pz-z)

	func frame(px: int, pz: int) -> Vector4:
		var uv := offset(px,pz)/float(span)+Vector2(.5,.5)
		return Vector4(uv.x,uv.y,1000./span,1.)

	func upload() -> void:
		if sheet: return
		sheet = ImageTexture.create_from_image(weather)
		weather = null
		if towers:
			heads = ImageTexture.create_from_image(towers)
			towers = null


class Layer:
	var index: int
	var pitch: int
	var source: Region
	var active: Page
	var last: Page
	var cache: Array[Page] = []
	var blend := 0.
	var task := -1
	var pending: Page
	var launched := 0
	var hits := 0

	func _init(i: int, provider: Region) -> void:
		index = i
		pitch = PITCH[i]
		source = provider

	# A height field of the rising heads and the wider, wind-blown anvils.
	# Heights are premultiplied so bilinear filtering doesn't lower the rims.
	func _towers(page: Page) -> Image:
		var result := Image.create_empty(TOWER_SIDE,TOWER_SIDE,false,Image.FORMAT_RGBAH)
		result.fill(Color(0,0,0,0))
		var step := float(page.span)/TOWER_SIDE
		var center := Vector2.ONE*(TOWER_SIDE*.5-.5)
		var wind := source.wind(page.x,page.z)
		if wind==Vector2.ZERO: wind = Vector2.RIGHT
		var across := wind.orthogonal()
		for storm in source.storms(page.seconds,page.x,page.z,173000.):
			var pos := center+storm.offset(page.x,page.z)/step
			var r := storm.radius/step
			var size := ceili(5.*r)+1
			var strength := smoothstep(.015,.4,storm.strength)
			var cap := smoothstep(.25,.65,storm.strength)
			for j in range(maxi(0,floori(pos.y)-size),mini(TOWER_SIDE,floori(pos.y)+size+1)):
				for i in range(maxi(0,floori(pos.x)-size),mini(TOWER_SIDE,floori(pos.x)+size+1)):
					var q := (Vector2(i,j)-pos)/r
					var dome := strength*(1.-smoothstep(.45,1.44,q.length()))
					var anvil := cap*(1.-smoothstep(.45,1.,Vector2((q.dot(wind)-1.3)/3.5,q.dot(across)/2.3).length()))
					var weight := maxf(dome,anvil)
					if weight<=0.: continue
					var old := result.get_pixel(i,j)
					# A neighbouring anvil can overlap but cannot erase a stem.
					var w := maxf(old.r,old.b)
					var top := storm.top*.001
					var base := storm.base*.001
					if w>=weight:
						top = old.g/(old.r+old.b)
						base = old.a/(old.r+old.b)
					var core := maxf(old.r,dome)
					var lid := maxf(old.b,anvil)
					# The sum survives both bilinear and temporal interpolation.
					result.set_pixel(i,j,Color(core,top*(core+lid),lid,base*(core+lid)))
		return result

	func _sample(page: Page) -> void:
		var size := BELT_SIZE if index==BELT else Vector2i(SIDE,SIDE)
		var pixels := Image.create_empty(size.x,size.y,false,Image.FORMAT_RGBAH)
		for j in size.y:
			var pz := Ring.across(page.z+(j-(size.y>>1))*pitch)
			for i in size.x:
				var px := Ring.along(page.x+(i-(size.x>>1))*pitch)
				pixels.set_pixel(i,j,source.column(page.seconds,px,pz,pitch))
		page.weather = pixels
		if index==0: page.towers = _towers(page)

	func _show(page: Page) -> void:
		cache.erase(page)
		cache.append(page)
		if cache.size()>CACHE_SIZE: cache.pop_front()
		last = active
		active = page
		blend = 0.
		page.upload()

	func _request(x: int, z: int, seconds: float) -> void:
		var step := pitch*8
		var cx := Ring.along(roundi(float(x)/step)*step)
		var cz := 0 if index==BELT else roundi(float(z)/step)*step
		for i in range(cache.size()-1,-1,-1):
			var found := cache[i]
			if found.x==cx and found.z==cz and absf(seconds-found.seconds)<INTERVAL[index]:
				hits += 1
				_show(found)
				return
		pending = Page.new()
		pending.x = cx
		pending.z = cz
		pending.seconds = seconds
		pending.span = pitch*(BELT_SIZE.x if index==BELT else SIDE)
		launched += 1
		task = WorkerThreadPool.add_task(_sample.bind(pending),false,"Cloud LOD %d"%(index+2))

	func track(x: int, z: int, seconds: float, delta: float) -> void:
		if index==BELT: z = 0
		blend = minf(1.,blend+delta/BLEND)
		if blend>=1.: last = null
		if task>=0:
			if not WorkerThreadPool.is_task_completed(task): return
			WorkerThreadPool.wait_for_task_completion(task)
			task = -1
			var gap := pending.offset(x,z).abs()
			var lag := absf(seconds-pending.seconds)
			# Reject late jobs after reversing a seek. At extreme time rates
			# a newer map can already be old, but still advances the sky.
			if maxf(gap.x,gap.y)<pitch*12 and (not active or lag<INTERVAL[index] or lag<absf(seconds-active.seconds)):
				_show(pending)
			pending = null
		if active:
			var gap := active.offset(x,z).abs()
			var away := maxf(gap.x,gap.y)
			if away<pitch*5 and absf(seconds-active.seconds)<INTERVAL[index]: return
			if blend<1. and away<pitch*10: return
		_request(x,z,seconds)

	func close() -> void:
		if task>=0: WorkerThreadPool.wait_for_task_completion(task)
		task = -1
		pending = null


func _init(world_seed: int, make_region := Callable()) -> void:
	for i in PITCH.size():
		var provider: Region = make_region.call(world_seed,i) if make_region.is_valid() else Region.new(world_seed)
		layers.append(Layer.new(i,provider))
	var h := hash(Vector2i(world_seed,8137))
	phase = Vector2(h&1023,(h>>10)&1023)


func close() -> void:
	for layer in layers: layer.close()


func track(x: int, z: int, seconds: float, delta: float) -> void:
	# Slow advection of unresolved detail. Keep it independent of the
	# near camera's floating origin and active even above the volume pass.
	var elapsed := seconds/Region.Storms.Clock.RATE
	drift = Vector2(fposmod(elapsed*7.,33554432.),fposmod(elapsed*2.,33554432.))
	belt_drift = Vector2(fposmod(elapsed*7./1048576.,1024.),fposmod(elapsed*2./1048576.,1024.))
	for layer in layers: layer.track(x,z,seconds,delta)


func bind(sky: ShaderMaterial, x: int, z: int) -> void:
	var windows := PackedVector4Array()
	for layer in layers:
		var page := layer.active
		var old := layer.last
		if not page:
			windows.append(Vector4.ZERO)
			windows.append(Vector4.ZERO)
			continue
		var frame := page.frame(x,z)
		frame.w = layer.blend
		windows.append(frame)
		windows.append(old.frame(x,z) if old else Vector4.ZERO)
		sky.set_shader_parameter("weather_%d"%layer.index,page.sheet)
		sky.set_shader_parameter("previous_%d"%layer.index,old.sheet if old else page.sheet)
		if layer.index==0:
			sky.set_shader_parameter("tower_map",page.heads)
			sky.set_shader_parameter("tower_old",old.heads if old else page.heads)
	sky.set_shader_parameter("weather_window",windows)
	# The coarsest noise repeats every 1024 x 32768 m. Reduce before casting.
	sky.set_shader_parameter("weather_origin",(Vector2(posmod(x,33554432),posmod(z,33554432))-drift)*.001+phase*2.048)
	# 1024-cell noise lattice, reduced before converting the ring's X to float.
	sky.set_shader_parameter("belt_origin",Vector2(posmod(x,1073741824),z)/1048576.-belt_drift+phase)
	sky.set_shader_parameter("weather_z",float(z)*.001)
	sky.set_shader_parameter("weather_on",true)
