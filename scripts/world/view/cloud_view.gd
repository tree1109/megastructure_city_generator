extends RefCounted
## Turns CloudField and StormField into what the shaders read: a small weather
## map around the observer, wrapped pattern offsets and the storms in sight.
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const Ring := Storms.Ring
const Clock := Storms.Clock
const Pass := preload("res://scripts/world/view/cloud_pass.gd")
const CELL := 2048
const SIDE := 48
const SPAN := float(CELL*SIDE)
const REACH := 40000. # Clouds fade out before the edge of the map.
const STORM_REACH := 42000.
const MAX_STORMS := 24
# Real seconds between two maps. Regional masses live for hours of the world.
const REFRESH := 1.5
const MAP_STEP := 600. # World seconds. At ×3600 request the next map early.
const SEEK := 2400. # Limit extrapolation while waiting after a clock edit.
# Winds differ between places, so an endless drift would stretch the clouds
# without limit. Each pattern lives one period and fades into the next.
const CYCLE := 6.*3600.
const CYCLE_FADE := 1200.
# Pattern sizes and turns of cloud_shape.gdshaderinc.
const CELLS := [3100.,1210.,470.,2500.,8900.,6300.,1650.,560.]
const TURN := [[.9553,.2955],[.4536,.8912],[-.4161,.9093],[1.,0.],[1.,0.],[1.,0.],[.4536,.8912],[.8253,.5646]]
const STREET_LENGTH := 16500.
const LENS := 4300. # Spacing of the lens clouds, which stand still over their slope.
const BILLOW := 3000. # Match BIG in cloud_march.glsl.

var pass_effect: Pass
var texture_a: ImageTexture
var texture_b: ImageTexture
var texture_c: ImageTexture
var corner := Origin.new()
var level := Vector2(400.,4000.) # Lowest base and highest low top.
var storms: Array[Dictionary] = []
var floors := Vector2(0.,1.) # Lowest and highest reach of the fog on the map.
var mapped := -INF # World seconds of the map in use.
var phase := PackedVector2Array()
var other := PackedVector2Array()
var fade := 0.
var drift := Vector2.ZERO
var cover := 0. # At the observer.
var high := 0.
var _world: Storms # Owned by the worker, never read elsewhere.
var _task := -1
var _made := {}
var _wait := 0.


func _init(world_seed: int) -> void:
	_world = Storms.new(world_seed)
	if RenderingServer.get_current_rendering_method()=="forward_plus": pass_effect = Pass.new()


func expect_wave(start: float) -> void:
	_world.fronts.wave = start


func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE and _task>=0: WorkerThreadPool.wait_for_task_completion(_task)


# World metres exceed Vector2i's 32-bit range away from the centre.
class Origin:
	var x: int
	var y: int

	func _init(px := 0, pz := 0) -> void:
		x = (floori(float(Ring.along(px))/CELL)-(SIDE>>1))*CELL
		y = (floori(float(Ring.across(pz))/CELL)-(SIDE>>1))*CELL


static func build(world: Storms, seconds: float, x: int, z: int) -> Dictionary:
	var at := Origin.new(x,z)
	var a := PackedFloat32Array()
	var b := PackedFloat32Array()
	a.resize(SIDE*SIDE*4)
	b.resize(SIDE*SIDE*4)
	var c := PackedFloat32Array()
	c.resize(SIDE*SIDE*4)
	var floors := Vector2(INF,-INF)
	var low := INF
	var top := 0.
	var i := 0
	for iz in SIDE:
		for ix in SIDE:
			var r := world.clouds.sample(seconds,at.x+ix*CELL,at.y+iz*CELL,CELL)
			a[i] = r.low
			a[i+1] = r.form
			a[i+2] = r.street
			a[i+3] = r.open
			b[i] = r.base
			b[i+1] = r.depth
			b[i+2] = r.mid
			b[i+3] = r.wave
			var m := world.mist.sample(seconds,at.x+ix*CELL,at.y+iz*CELL,r)
			c[i] = m.steady
			c[i+1] = m.dawn
			c[i+2] = m.floor_y
			c[i+3] = m.depth
			floors = Vector2(minf(floors.x,m.floor_y),maxf(floors.y,m.floor_y+4.*m.depth))
			if r.low>.02:
				low = minf(low,r.base)
				top = maxf(top,r.peak())
			i += 4
	var list: Array[Dictionary] = []
	for s in world.storms(seconds,x,z,STORM_REACH):
		var d := s.offset(x,z).length()
		list.append({"x":s.x,"z":s.z,"f":Vector2(s.fx,s.fz),"v":Vector2(s.storm.vx,s.storm.vz),"radius":s.radius,"strength":s.strength,
			"base":s.base,"top":s.top,"rain":s.rain,"mark":float(s.storm.seed_value%628)*.01,"size":s.radius*s.strength/maxf(3000.,d)})
	list.sort_custom(func(p,q): return p.size>q.size)
	return {"seconds":seconds,"corner":at,"level":Vector2(low,top+500.) if top>0. else Vector2(0.,1.),"storms":list.slice(0,MAX_STORMS),"floors":floors,
		"c":Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RGBAF,c.to_byte_array()),
		"a":Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RGBAF,a.to_byte_array()),
		"b":Image.create_from_data(SIDE,SIDE,false,Image.FORMAT_RGBAF,b.to_byte_array())}


func _build(seconds: float, x: int, z: int) -> void:
	_made = build(_world,seconds,x,z)


func _use(made: Dictionary) -> void:
	mapped = made.seconds
	corner = made.corner
	level = made.level
	storms = made.storms
	floors = made.floors
	if texture_a:
		texture_a.update(made.a)
		texture_b.update(made.b)
		texture_c.update(made.c)
	else:
		texture_a = ImageTexture.create_from_image(made.a)
		texture_b = ImageTexture.create_from_image(made.b)
		texture_c = ImageTexture.create_from_image(made.c)


func _take() -> Dictionary:
	WorkerThreadPool.wait_for_task_completion(_task)
	_task = -1
	var result := _made
	_made = {}
	return result


func finish() -> void:
	# Explicit barrier for offline captures. Playback never waits for a job.
	if _task>=0: _use(_take())


static func _distance(at: Origin, x: int, z: int) -> int:
	var half := SIDE*CELL>>1
	return maxi(absi(Ring.along(x-at.x-half)),absi(z-at.y-half))


# Only the first frame needs a synchronous map. During playback keep drifting
# the current sky while one worker samples. Coalesce edits to the latest target.
func follow(delta: float, seconds: float, x: int, z: int) -> void:
	if not texture_a:
		_use(build(_world,seconds,x,z))
		_wait = REFRESH
		return
	_wait -= delta
	if _task>=0:
		if not WorkerThreadPool.is_task_completed(_task): return
		var ready := _take()
		# At ×86400 even one build can span hours. Accept progress toward
		# the clock, but not a late result from a scrub or teleport away.
		var lag := absf(ready.seconds-seconds)
		var distance := _distance(ready.corner,x,z)
		var wrong_time := lag>SEEK and lag>=absf(seconds-mapped)
		var wrong_place := distance>3*CELL and distance>=_distance(corner,x,z)
		if not wrong_time and not wrong_place:
			_use(ready)
		else:
			_wait = 0.
	var away := _distance(corner,x,z)
	var age := absf(seconds-mapped)
	if age>=MAP_STEP or away>2*CELL or ((_wait<=0. or delta==0.) and (age>0. or away>=CELL)):
		_wait = REFRESH
		_task = WorkerThreadPool.add_task(_build.bind(seconds,x,z))


# Lattice offsets of one cloud period. Subtract in double precision and wrap
# before the values enter 32-bit vectors.
func _phases(world_seed: int, turn: int, seconds: float, ox: int, oz: int, low: Vector2) -> PackedVector2Array:
	var t := (seconds-turn*CYCLE)/Clock.RATE
	var mark := hash(Vector3i(world_seed,turn,7411))
	var skip := Vector2(mark&1023,(mark>>10)&1023)
	var px := ox-low.x*t
	var pz := oz-low.y*t
	var list := PackedVector2Array()
	for i in CELLS.size():
		var c: float = TURN[i][0]
		var s: float = TURN[i][1]
		var u: float = (c*px-s*pz)/CELLS[i]
		var v: float = (s*px+c*pz)/(STREET_LENGTH if i==3 else CELLS[i])
		list.append(Vector2(fposmod(u+skip.x+7.37*i,1024.),fposmod(v+skip.y+3.71*i,1024.)))
	# Billows repeat after three tiles in every scale used by the march.
	list.append(Vector2(fposmod(px/BILLOW+skip.x*.37,3.),fposmod(pz/BILLOW+skip.y*.37,3.)))
	return list


func locate(field: Storms, seconds: float, ox: int, oz: int, x: int, z: int) -> void:
	var low := field.winds.low_cloud(x,z)
	var turn := floori(seconds/CYCLE+.5)
	var into := seconds-(turn-.5)*CYCLE
	var next := turn
	fade = 0.
	if into<CYCLE_FADE*.5:
		next = turn-1
		fade = .5-into/CYCLE_FADE
	elif into>CYCLE-CYCLE_FADE*.5:
		next = turn+1
		fade = .5-(CYCLE-into)/CYCLE_FADE
	drift = low*((seconds-turn*CYCLE)/Clock.RATE)
	phase = _phases(field.world_seed,turn,seconds,ox,oz,low)
	other = _phases(field.world_seed,next,seconds,ox,oz,low) if next!=turn else phase


# Local origin of the map and one over its span, half a texel included.
func frame(ox: int, oz: int) -> Vector3:
	return Vector3(float(Ring.along(corner.x-ox))-CELL*.5,float(corner.y-oz)-CELL*.5,1./SPAN)


func storm_position(s: Dictionary, seconds: float, ox: int, oz: int) -> Vector2:
	# Scrubbing across seasons must not fling the previous storm across the sky.
	return Vector2(float(Ring.along(s.x-ox)),float(s.z-oz))+s.f+s.v*clampf(seconds-mapped,-SEEK,SEEK)


# Values of one frame in the order of cloud_block.glslinc, after the camera.
func submit(field: Storms, seconds: float, ox: int, oz: int, x: int, z: int, look: Dictionary) -> void:
	if not pass_effect or not texture_a: return
	var f := frame(ox,oz)
	var wind := field.winds.high_cloud(x,z).normalized()
	if wind==Vector2.ZERO: wind = Vector2.RIGHT
	var flash: Vector4 = look.get("flash",Vector4.ZERO)
	var tint: Color = look.horizon
	var edges: Vector2 = look.edges
	var list := PackedFloat32Array([
		look.daylight,look.haze,REACH,0.,
		edges.x,edges.y,level.x,level.y,
		f.x,f.y,f.z,look.get("extra",0.),
		0.,0.,Pass.COLUMN_TEXEL,Pass.COLUMN,
		fade,storms.size(),maxf(Storms.Clouds.MID_BASE,field.ground(x,z)+1800.),Storms.Clouds.MID_DEPTH,
		phase[8].x,phase[8].y,other[8].x,other[8].y,
		wind.x,wind.y,fposmod(ox/LENS,1024.),fposmod(oz/LENS,1024.),
		flash.x,flash.y,flash.z,flash.w,
		tint.r,tint.g,tint.b,look.get("thin",1.),
		look.get("exposure",1.),look.get("morning",0.),floors.x,floors.y,
		Storms.Mist.DENSEST,3./Storms.Mist.MIN_VIEW,Storms.Mist.MOST,look.get("mist",1.)])
	for i in 8: list.append_array([phase[i].x,phase[i].y,other[i].x,other[i].y])
	for s in storms:
		var at := storm_position(s,seconds,ox,oz)
		list.append_array([at.x,at.y,s.radius,s.strength,s.base,s.top,s.mark,0.])
	list.resize((11+8+MAX_STORMS*2)*4)
	var roof: Texture2DArray = look.get("roof")
	var page: Vector2i = look.get("roof_base",Vector2i.ZERO)
	var room: Transform3D = look.get("room",Transform3D.IDENTITY)
	var half: Vector3 = look.get("room_size",Vector3.ZERO)*.5
	list.append_array([page.x,page.y,half.y,1.+Storms.PARTING if roof else 0.,
		room.origin.x,room.origin.y,room.origin.z,look.get("room_clear",0.),
		room.basis.x.x,room.basis.x.z,half.x,half.z])
	# The anchor only has to stay the same while the stage moves near it.
	pass_effect.set_values(list,Vector2(float(posmod(ox,1<<20)),float(oz)),texture_a,texture_b,texture_c,seconds,mapped,look.planes,roof)
