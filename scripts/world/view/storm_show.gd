extends Node3D
## Lightning and thunder for one observer. StormField decides when and where.
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const Stream := preload("res://scripts/world/view/ring_stream.gd")
const Volume := Stream.Grid.Volume
const Ring := Storms.Ring
const SOUND := 343.
const AUDIBLE := 14000.
const LOOKAHEAD := 1800.
# Real seconds. At most one soft flash in this interval, even while the
# clock is running fast.
const GAP := 1.8
const ATTACK := .08
const FADE := .34
const BOLT_TIME := .42
const RATE := 22050
const Mix := preload("res://scripts/audio/sound_mix.gd")
const VOICES := 3
signal struck(strike: Dictionary)
signal thundered(strike: Dictionary, distance: float)

var at := Vector3.ZERO # Current flash in stage coordinates.
var glow := 0.
var ambient := 0.
var changed := false
var bolt := MeshInstance3D.new()
var bolt_material := ShaderMaterial.new()
var queue: Array[Dictionary] = []
var pending: Array[Dictionary] = []
var cursor := -1.
var previous := -1.
var quiet := GAP
var age := INF
var current := {}
var voices: Array[Array] = []
var used := 0
static var _sounds: Array[AudioStreamWAV] = []
static var _synthesis := -1
var _cores := {}
var _worker := Thread.new()
var _key := ""


static func delay(distance: float) -> float:
	return distance/SOUND


# How much of the sharp crack is lost to distance and to the decks above.
static func dullness(distance: float, depth: float) -> float:
	return 1.-(1.-.96*smoothstep(900.,8000.,distance))*(1.-clampf(depth,0.,1.))


static func envelope(t: float) -> float:
	return t/ATTACK if t<ATTACK else exp((ATTACK-t)/FADE)


func _ready() -> void:
	Mix.ensure()
	bolt_material.shader = preload("res://shaders/world/lightning.gdshader")
	bolt.material_override = bolt_material
	bolt.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bolt.hide()
	add_child(bolt)
	for i in VOICES:
		var pair := []
		for j in 2:
			var player := AudioStreamPlayer3D.new()
			# Level and tone follow the simulated distance, only panning is spatial.
			player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
			player.attenuation_filter_cutoff_hz = 20500.
			player.panning_strength = .6
			player.bus = Mix.OUTSIDE
			add_child(player)
			pair.append(player)
		voices.append(pair)
	if _sounds.is_empty() and _synthesis<0: _synthesis = WorkerThreadPool.add_task(_synthesize)


# Filtered noise with a few delayed echoes. Index 0 is the open-air crack,
# index 1 the low rumble that still reaches enclosed decks.
static func _synthesize() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7411
	var count := RATE*7
	var bright := PackedFloat32Array()
	var deep := PackedFloat32Array()
	bright.resize(count)
	deep.resize(count)
	var bursts := []
	for i in 9: bursts.append([.06+rng.randf()*(.12+i*.42),rng.randf_range(.3,1.)*exp(-i*.16),rng.randf_range(1.2,3.6)])
	var roll := PackedFloat32Array()
	for step in 141:
		var t := step*.05
		var level := 0.
		for b in bursts:
			if t>=b[0]: level += b[1]*minf(1.,(t-b[0])/.09)*exp((b[0]-t)*b[2])
		roll.append(level*(1.-smoothstep(5.2,7.,t)))
	var a := 0.
	var b1 := 0.
	var b2 := 0.
	var dc := 0.
	var peaks := [0.001,.001]
	for i in count:
		var white := rng.randf()*2.-1.
		a += (white-a)*.22
		b1 += (white-b1)*.021
		b2 += (b1-b2)*.021
		dc += (b2-dc)*.0025
		var t := float(i)/RATE
		var at_step := t*20.
		var k := int(at_step)
		var level := lerpf(roll[k],roll[k+1],at_step-k)
		bright[i] = a*(level*.5*exp(-t*1.1)+exp(-t*13.)*minf(1.,t*180.))
		deep[i] = (b2-dc)*level
		peaks[0] = maxf(peaks[0],absf(bright[i]))
		peaks[1] = maxf(peaks[1],absf(deep[i]))
	var result: Array[AudioStreamWAV] = []
	for j in 2:
		var source := bright if j==0 else deep
		var bytes := PackedByteArray()
		bytes.resize(count*2)
		for i in count: bytes.encode_s16(i*2,roundi(source[i]/peaks[j]*25000.))
		var sound := AudioStreamWAV.new()
		sound.format = AudioStreamWAV.FORMAT_16_BITS
		sound.mix_rate = RATE
		sound.data = bytes
		result.append(sound)
	_sounds = result


static func sounds() -> Array[AudioStreamWAV]:
	if _synthesis>=0 and WorkerThreadPool.is_task_completed(_synthesis):
		WorkerThreadPool.wait_for_task_completion(_synthesis)
		_synthesis = -1
	return _sounds if _synthesis<0 else []


func reset() -> void:
	queue.clear()
	pending.clear()
	cursor = -1.
	previous = -1.
	age = INF
	current = {}
	bolt.hide()


# `depth` is 0 under open sky and 1 below closed decks.
func tick(delta: float, seconds: float, field: Storms, stream: Stream, eye: Vector3, depth: float) -> void:
	var before := glow
	quiet += delta
	if not field:
		if cursor>=0.: reset()
	else:
		var x := stream.grid.world_x(eye)
		var z := stream.grid.world_z(eye)
		# A seek or a loaded clock starts a new schedule without a burst.
		if previous<0. or seconds<previous or seconds-previous>7200.:
			reset()
			cursor = seconds
		if cursor<seconds+LOOKAHEAD*.5:
			var next := seconds+LOOKAHEAD
			queue.append_array(field.strikes(cursor,next,x,z))
			cursor = next
		_prepare(field,stream)
		_release(seconds,field,stream,eye)
		previous = seconds
	_advance(delta,stream,eye,depth)
	changed = glow!=before


func _place(stream: Stream, p: Dictionary) -> Vector3:
	return Vector3(Ring.along(p.x-stream.grid.world_x(Vector3.ZERO)),p.y,p.z-stream.grid.world_z(Vector3.ZERO))


func _chunk(field: Storms, strike: Dictionary) -> Ring.Chunk:
	return Ring.Chunk.new(field.world_seed,strike.x,strike.z,Volume.SPAN)


# Read the generated corner columns. A streamed plan and one built here come
# from the same seed and coordinates, therefore they hold identical columns.
static func _columns(volume: Volume) -> Array[Vector3]:
	var found: Array[Vector3] = []
	for core in volume.cores.values(): found.append(Vector3(core.center.x,core.box.end.y,core.center.z))
	return found


static func _build(chunk: Ring.Chunk) -> Array[Vector3]:
	return _columns(Volume.new(Ring.new(chunk.seed_value),chunk.center_x(),chunk.center_z()))


func _prepare(field: Storms, stream: Stream) -> void:
	if _worker.is_started():
		if _worker.is_alive(): return
		_cores[_key] = _worker.wait_to_finish()
	if _cores.size()>96: _cores.clear()
	for strike in queue:
		if not strike.ground: continue
		var chunk := _chunk(field,strike)
		if _cores.has(chunk.key): continue
		for plan in stream.grid.plans.values():
			var volume: Volume = plan.history.city.plan.volume
			if volume.x-Volume.HALF==chunk.start_x and volume.z-Volume.HALF==chunk.start_z and volume.data.world_seed==field.world_seed:
				_cores[chunk.key] = _columns(volume)
				break
		if _cores.has(chunk.key): continue
		_key = chunk.key
		if _worker.start(_build.bind(chunk),Thread.PRIORITY_LOW)!=OK: _cores[_key] = _build(chunk)
		return


func _release(seconds: float, field: Storms, stream: Stream, eye: Vector3) -> void:
	var nearest := {}
	var best := INF
	while not queue.is_empty() and queue[0].time<=seconds:
		var strike: Dictionary = queue.pop_front()
		var d := eye.distance_to(_place(stream,strike))
		if d<best:
			best = d
			nearest = strike
	if nearest.is_empty() or quiet<GAP: return
	quiet = 0.
	age = 0.
	current = nearest
	bolt.hide()
	var source := _place(stream,nearest)
	if nearest.ground:
		var chunk := _chunk(field,nearest)
		if _cores.has(chunk.key):
			current.target = field.strike_target(nearest,chunk,_cores[chunk.key])
			var end := _place(stream,current.target)
			bolt.mesh = _channel(end-source,nearest.seed)
			bolt.show()
			best = minf(best,eye.distance_to(end))
	if best<AUDIBLE: pending.append({"wait":delay(best),"strike":current,"distance":best})
	struck.emit(current)


func _advance(delta: float, stream: Stream, eye: Vector3, depth: float) -> void:
	age += delta
	glow = 0.
	ambient = 0.
	if not current.is_empty():
		at = _place(stream,current)
		glow = envelope(age)*current.power if age<2.4 else 0.
		ambient = glow*exp(-eye.distance_to(at)/3500.)
		bolt.position = at
		bolt.visible = bolt.visible and age<BOLT_TIME
		bolt_material.set_shader_parameter("width",(1.-age/BOLT_TIME)*maxf(1.1,eye.distance_to(at)*.0022))
	for sound in pending.duplicate():
		sound.wait -= delta
		if sound.wait>0.: continue
		pending.erase(sound)
		_play(sound,stream,eye)
	for pair in voices:
		if pair[1].playing: _mix(pair,depth)


func _play(sound: Dictionary, stream: Stream, eye: Vector3) -> void:
	thundered.emit(sound.strike,sound.distance)
	var clips := sounds()
	if clips.is_empty(): return
	var pair: Array = voices[used]
	used = (used+1)%VOICES
	for j in 2:
		var player: AudioStreamPlayer3D = pair[j]
		player.stream = clips[j]
		player.pitch_scale = lerpf(.82,1.12,(int(sound.strike.seed)&255)/255.)
		player.global_position = eye+(_place(stream,sound.strike)-eye).normalized()*20.
		player.set_meta("distance",sound.distance)
	_mix(pair,0.)
	for player in pair: player.play()


# Tone keeps following the listener while a long rumble is playing.
func _mix(pair: Array, depth: float) -> void:
	var d: float = pair[0].get_meta("distance")
	var level := linear_to_db(1100./(1100.+d))-3.
	pair[0].volume_db = level+linear_to_db(maxf(.0001,1.-dullness(d,depth)))
	pair[1].volume_db = level-7.*depth


# Jagged channel with short side branches, in metres from the cloud source.
static func _channel(end: Vector3, key: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = key
	var trunk := _path(Vector3.ZERO,end,rng,5)
	var paths := [[trunk,1.]]
	for i in 3:
		var n := rng.randi_range(5,trunk.size()-8)
		var away := Vector3(rng.randf_range(-1.,1.),-.9,rng.randf_range(-1.,1.)).normalized()
		paths.append([_path(trunk[n],trunk[n]+away*end.length()*rng.randf_range(.1,.24),rng,3),.45])
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for entry in paths:
		var line: PackedVector3Array = entry[0]
		for i in line.size():
			var taper: float = entry[1]*lerpf(1.,.35,float(i)/line.size())
			for side in 3:
				points.append(line[i])
				normals.append(Vector3.RIGHT.rotated(Vector3.UP,side*TAU/3.)*taper)
			if i==0: continue
			var b := points.size()-3
			for side in 3:
				var next := (side+1)%3
				indices.append_array(PackedInt32Array([b-3+side,b+side,b-3+next,b-3+next,b+side,b+next]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	# Widths are not unit length, so keep them out of the packed normals.
	var widths := PackedFloat32Array()
	for n in normals: widths.append_array(PackedFloat32Array([n.x,n.y,n.z]))
	arrays[Mesh.ARRAY_CUSTOM0] = widths
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},Mesh.ARRAY_CUSTOM_RGB_FLOAT<<Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	mesh.custom_aabb = mesh.get_aabb().grow(40.)
	return mesh


static func _path(a: Vector3, b: Vector3, rng: RandomNumberGenerator, depth: int) -> PackedVector3Array:
	var line := PackedVector3Array([a,b])
	var sway := a.distance_to(b)*.13
	for level in depth:
		var next := PackedVector3Array()
		for i in line.size()-1:
			next.append(line[i])
			next.append((line[i]+line[i+1])*.5+Vector3(rng.randf_range(-1.,1.),rng.randf_range(-.3,.3),rng.randf_range(-1.,1.))*sway)
		next.append(line[-1])
		line = next
		sway *= .54
	return line


func _exit_tree() -> void:
	if _worker.is_started(): _worker.wait_to_finish()
	if _synthesis>=0:
		WorkerThreadPool.wait_for_task_completion(_synthesis)
		_synthesis = -1
