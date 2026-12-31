extends RefCounted
## Moving thunderstorms in world coordinates. Every answer is a pure function
## of seed, clock seconds and integer metres. No nodes, no frame state.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Weather := preload("res://scripts/world/climate/world_weather.gd")
const Wind := preload("res://scripts/world/climate/wind_field.gd")
const Clouds := preload("res://scripts/world/climate/cloud_field.gd")
const Mist := preload("res://scripts/world/climate/mist_field.gd")
const LATTICE := 8192
const EPOCH := Weather.FRONT_SECONDS
const LIFE_MIN := 6.*3600.
const LIFE_MAX := 10.*3600.
# The clock runs RATE times faster than the screen. Steering is specified in
# metres per second as seen by the player, then converted to world seconds.
# The wind at cloud level sets the heading of every storm.
const STEERING := 13.
const SPREAD := 1.22
const REACH := 15000.
const MAX_RADIUS := 4200.
# Heights above the smooth regional terrain.
const FAIR_BASE := Clouds.FAIR_BASE
const LOW_BASE := 900.
const SEVERE_BASE := 500.
const DECK_DEPTH := 220.
const PARTING := .9 # Share of the cloud that keeps off inhabited decks.
const STORM_DEPTH := 11000. # Mature towers pass ten kilometres.
# Clear of the corner core shell (StructureVolume.Core).
const CORE_RADIUS := 72.
# Weather ends at the inner face of the side walls. The renderer clips every
# cloud layer at the same line and fades over the last few metres inside it.
const RIM := Ring.HALF
const RIM_INSET := 0
const RIM_FADE := 24.
# Lightning opportunities, at most one per ten seconds of play and storm.
const SLOT := 10.*Clock.RATE
enum Stage { GROWING, MATURE, FADING }
const STAGES := ["成長","成熟","消散"]

var world_seed: int
var ring: Ring
var fronts := Weather.new()
var winds: Wind
var clouds: Clouds
var mist: Mist
var _cells := {}
var _blocks := {}
var _states := {}
var _states_at := INF
var _plane_key: Array = []
var _plane: Vector3
var _last_key: Array = []
var _last: Dictionary


class Storm:
	var id: Vector3i
	var seed_value: int
	var birth: float
	var life: float
	var x: int
	var z: int
	var vx: float # Metres per world second.
	var vz: float
	var radius: float
	var peak: float
	var severe: bool


# One storm at one moment. World metres stay integral, the remainder is kept
# separately so distant sections lose no precision.
class State:
	var storm: Storm
	var x: int
	var z: int
	var fx: float
	var fz: float
	var age: float
	var stage: Stage
	var strength: float
	var rain: float
	var radius: float
	var base: float
	var top: float

	func offset(qx: int, qz: int) -> Vector2:
		return Vector2(float(Ring.along(x-qx))+fx,float(z-qz)+fz)

	func cloud_at(d: float) -> float:
		return strength*(1.-smoothstep(.72*radius,1.25*radius,d))

	func rain_at(d: float) -> float:
		return rain*(1.-smoothstep(.55*radius,.95*radius,d))


func _init(value: int) -> void:
	world_seed = value
	ring = Ring.new(value)
	winds = Wind.new(ring)
	clouds = Clouds.new(ring,winds,fronts)
	mist = Mist.new(ring,clouds)


static func inside_rim(z: int) -> float:
	return smoothstep(0.,RIM_FADE,float(RIM-RIM_INSET-absi(z)))


func ground(x: int, z: int) -> float:
	return maxf(0.,ring.height_at(Ring.along(x),Ring.across(z)))


@warning_ignore("integer_division")
func _spawn(ix: int, iz: int, epoch: int) -> Storm:
	# Wrap the lattice before hashing. Both sides of the X seam agree.
	ix = posmod(ix,Ring.LENGTH/LATTICE)
	var id := Vector3i(ix,iz,epoch)
	if _cells.has(id): return _cells[id]
	if _cells.size()>2048: _cells.clear()
	var storm: Storm = null
	if iz>=-Ring.HALF/LATTICE and iz<Ring.HALF/LATTICE and epoch>=0:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([world_seed & 0xffffffff,7307,id])
		var chance := rng.randf()
		var birth := (epoch+rng.randf())*EPOCH
		var front := fronts.front_at(birth)
		var odds := .06+.78*float(front[4])
		var x := Ring.along(ix*LATTICE+rng.randi_range(0,LATTICE-1))
		var z := iz*LATTICE+rng.randi_range(0,LATTICE-1)
		if chance<odds*4.6:
			# Storms gather where regional cloud masses meet the warm belt.
			odds *= lerpf(.3,1.9,smoothstep(-.7,.9,clouds.mass(birth,x,z,8101,LATTICE)))*lerpf(.45,1.5,clouds.place(x,z).belt)
			# A strong front arranges them in long lines with gaps between.
			odds *= lerpf(1.,1.4*clouds.squall(birth,x,z)+.12,smoothstep(10.,13.,float(front[2])))
			# Concentrate new convection in moist air. A mature storm can
			# still cross the edge of a clearing and finish its life there.
			odds *= 1.22*(1.-smoothstep(.26,.97,clouds.clearing(birth,x,z)))
			var wet := ring.sample_at(x,z)[2]*.01
			if chance<odds*lerpf(.12,1.15,smoothstep(.18,.62,wet)):
				storm = Storm.new()
				storm.id = id
				storm.seed_value = rng.randi()
				storm.birth = birth
				storm.life = rng.randf_range(LIFE_MIN,LIFE_MAX)
				storm.x = x
				storm.z = z
				var turn := winds.storm_heading(x,z)+rng.randf_range(-.3,.3)
				var speed := STEERING/Clock.RATE*rng.randf_range(.8,SPREAD)
				storm.vx = sin(turn)*speed
				storm.vz = cos(turn)*speed
				storm.severe = rng.randf()<.16
				storm.peak = rng.randf_range(.9,1.) if storm.severe else rng.randf_range(.5,.86)
				storm.radius = rng.randf_range(3000.,MAX_RADIUS) if storm.severe else rng.randf_range(1900.,3300.)
	_cells[id] = storm
	return storm


func _state(storm: Storm, seconds: float) -> State:
	if _states_at!=seconds:
		_states.clear()
		_states_at = seconds
	if _states.has(storm.id): return _states[storm.id]
	var s := State.new()
	s.storm = storm
	var age := seconds-storm.birth
	var u := age/storm.life
	s.age = u
	s.stage = Stage.GROWING if u<.3 else (Stage.MATURE if u<.7 else Stage.FADING)
	var dx := storm.vx*age
	var dz := storm.vz*age
	s.x = Ring.along(storm.x+floori(dx))
	s.z = storm.z+floori(dz)
	s.fx = dx-floorf(dx)
	s.fz = dz-floorf(dz)
	s.radius = storm.radius*lerpf(.5,1.,smoothstep(0.,.35,u))
	s.strength = storm.peak*smoothstep(0.,.3,u)*(1.-smoothstep(.7,1.,u))
	# The side walls block the flow. A storm weakens as its core leaves.
	s.strength *= 1.-smoothstep(0.,s.radius,float(absi(s.z)-Ring.HALF))
	s.rain = s.strength*smoothstep(.12,.32,u)
	var h := ground(s.x,s.z)
	var low := SEVERE_BASE if storm.severe else LOW_BASE
	s.base = h+lerpf(FAIR_BASE,low,smoothstep(.1,.85*storm.peak,s.strength))
	s.top = h+FAIR_BASE+DECK_DEPTH+STORM_DEPTH*smoothstep(.0,.35,u)*lerpf(.6,1.,storm.peak)
	_states[storm.id] = s
	return s


# Storms born in a block of lattice cells. The block of a slowly moving
# observer stays the same for many frames.
func _block(x0: int, z0: int, x1: int, z1: int, epoch: int) -> Array[Storm]:
	var key := [x0,z0,x1,z1,epoch]
	if _blocks.has(key): return _blocks[key]
	if _blocks.size()>64: _blocks.clear()
	var list: Array[Storm] = []
	for iz in range(z0,z1+1):
		for ix in range(x0,x1+1):
			var storm := _spawn(ix,iz,epoch)
			if storm: list.append(storm)
	_blocks[key] = list
	return list


# Living storms whose centre lies within reach, nearest first.
@warning_ignore("integer_division")
func storms(seconds: float, x: int, z: int, reach := REACH) -> Array[State]:
	var found: Array[State] = []
	x = Ring.along(x)
	z = Ring.across(z)
	var epoch := floori(seconds/EPOCH)
	for n in range(epoch-ceili(LIFE_MAX/EPOCH),epoch+1):
		# Headings differ from place to place, so search every direction as
		# far as the fastest storm of this epoch can have travelled.
		var young := maxf(0.,seconds-(n+1)*EPOCH)
		var old := minf(LIFE_MAX,seconds-n*EPOCH)
		if old<=0. or young>=LIFE_MAX: continue
		var r := ceili(reach+STEERING/Clock.RATE*SPREAD*old)
		for storm in _block(floori(float(x-r)/LATTICE),floori(float(z-r)/LATTICE),floori(float(x+r)/LATTICE),floori(float(z+r)/LATTICE),n):
			if seconds<storm.birth or seconds>=storm.birth+storm.life: continue
			# Distant storms need no terrain height.
			var age := seconds-storm.birth
			var px := float(Ring.along(storm.x-x))+storm.vx*age
			var pz := float(storm.z-z)+storm.vz*age
			if px*px+pz*pz>(reach+2.)*(reach+2.): continue
			var s := _state(storm,seconds)
			if s.strength>.01 and s.offset(x,z).length()<reach: found.append(s)
	found.sort_custom(func(a: State,b: State) -> bool:
		var da := a.offset(x,z).length_squared()
		var db := b.offset(x,z).length_squared()
		return da<db if da!=db else a.storm.id<b.storm.id)
	return found


# Tangent plane of the fair-weather base: slope X, slope Z, height at (x, z).
func plane(x: int, z: int) -> Vector3:
	x = Ring.along(x)
	z = Ring.across(z)
	var key := [x>>6,z>>6]
	if key!=_plane_key:
		_plane_key = key
		var qx := (x>>6)*64
		var qz := (z>>6)*64
		_plane = Vector3((ground(qx+1024,qz)-ground(qx-1024,qz))/2048.,
			(ground(qx,qz+1024)-ground(qx,qz-1024))/2048.,ground(qx,qz)+FAIR_BASE)
	return Vector3(_plane.x,_plane.y,_plane.z+_plane.x*(x&63)+_plane.y*(z&63))


# Add local storms to the regional reading. Existing keys keep their meaning,
# so clothing and body temperature need no separate weather path.
# `site` describes the structure around the reader, null in open country.
func apply(air: Dictionary, clock: Clock, x: int, z: int, y: float, site: Wind.Site = null) -> Dictionary:
	var key := [clock.seconds,x,z,y,air,[site.pass_through,site.cover,site.well,site.brink,site.city] if site else []]
	if key==_last_key: return _last.duplicate()
	x = Ring.along(x)
	z = Ring.across(z)
	var result := air.duplicate()
	var rim := inside_rim(z)
	var sky := clouds.sample(clock.seconds,x,z)
	var deck := sky.base
	var lid := sky.top()
	# A caller may ask for more cloud than the front brings, as the rain
	# preview does. Drizzle falls only where cloud stands overhead.
	var cover := clampf(sky.low+maxf(0.,float(air.cloud)-clouds.front_cover(clock.seconds)),0.,1.)
	# Widespread front cloud only drizzles. Heavy rain needs a storm above.
	var drizzle := minf(.3,float(air.precipitation)*.35)*smoothstep(.2,.65,cover)*rim
	var overcast := cover*rim
	var above := smoothstep(deck,lid,y)
	result.overcast = overcast
	result.extra = maxf(0.,float(air.cloud)-clouds.front_cover(clock.seconds))
	result.drizzle = drizzle
	result.cloud = overcast*(1.-above)
	result.precipitation = drizzle*(1.-above)
	result.cloud_base = deck
	result.storm = 0.
	result.stage = ""
	result.immersion = overcast*smoothstep(deck-20.,deck+50.,y)*(1.-smoothstep(lid-60.,lid,y))
	var chill := 0.
	var gust := Vector2.ZERO
	var burst := 0.
	for s in storms(clock.seconds,x,z,MAX_RADIUS*2.):
		var away := s.offset(x,z)
		var d := away.length()
		var mass := s.cloud_at(d)*rim
		var under := 1.-smoothstep(s.top-300.,s.top,y)
		if mass>result.storm:
			result.storm = mass
			result.stage = STAGES[s.stage]
		result.cloud_base = minf(result.cloud_base,lerpf(deck,s.base,smoothstep(0.,.5,mass)))
		result.cloud = lerpf(result.cloud,1.,minf(1.,mass*1.4)*under)
		result.precipitation = 1.-(1.-result.precipitation)*(1.-s.rain_at(d)*rim*under)
		result.immersion = maxf(result.immersion,minf(1.,mass*2.)*smoothstep(s.base-20.,s.base+80.,y)*under)
		chill = maxf(chill,mass)
		# Cold outflow spreads from the rain core and is strongest at its rim.
		var flow := s.strength*smoothstep(0.,.5*s.radius,d)*(1.-smoothstep(s.radius,1.9*s.radius,d))
		burst = maxf(burst,flow)
		if d>1.: gust -= away/d*flow*Wind.OUTFLOW
	if site: result.immersion *= 1.-PARTING*smoothstep(.15,.75,site.city)
	var blow := winds.reading(clock,x,z,y,air,gust,burst,site)
	result.wind = blow.wind
	result.draft = blow.draft
	# Thickness at the reader. `morning` scales the dawn part everywhere else.
	result.morning = Mist.morning(clock)
	result.fog = mist.sample(clock.seconds,x,z,sky).at(y,result.morning)*rim
	result.temperature = float(air.temperature)-4.*chill
	result.humidity = lerpf(air.humidity,1.,maxf(result.immersion,.85*maxf(chill,result.precipitation)))
	classify(result)
	_last_key = key
	_last = result
	return result.duplicate()


static func classify(air: Dictionary) -> void:
	if air.precipitation>.06:
		if air.temperature>.5: air.kind = "rain"
		elif air.precipitation>=.6 and air.wind.length()>=11.: air.kind = "blizzard"
		else: air.kind = "snow"
	else:
		air.precipitation = 0.
		air.kind = "clear" if air.cloud<.43 else "cloudy"


# Lightning in the half-open interval [from, to). Each storm owns fixed slots
# counted from its birth, so query windows never change the result.
func strikes(from: float, to: float, x: int, z: int, reach := REACH) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	if to<=from: return found
	var seen := {}
	var t := from
	while true:
		for s in storms(t,x,z,reach+MAX_RADIUS): seen[s.storm.id] = s.storm
		if t>=to: break
		t = minf(to,t+SLOT)
	for storm: Storm in seen.values():
		for slot in range(maxi(0,floori((from-storm.birth)/SLOT)),floori((to-storm.birth)/SLOT)+1):
			var rng := RandomNumberGenerator.new()
			rng.seed = hash([storm.seed_value,slot])
			var at := storm.birth+(slot+rng.randf())*SLOT
			if at<from or at>=to or at>=storm.birth+storm.life: continue
			var s := _state(storm,at)
			if rng.randf()>s.rain*.85: continue
			var p := Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*s.radius*.62
			var sx := Ring.along(s.x+roundi(p.x))
			var sz := s.z+roundi(p.y)
			var grounded := rng.randf()<.42 and absi(sz)<Ring.HALF
			if absi(sz)>=RIM-RIM_INSET: continue
			if Vector2(float(Ring.along(sx-x)),float(sz-z)).length()>=reach: continue
			found.append({"time":at,"x":sx,"z":sz,"y":s.base+rng.randf_range(150.,900.),"base":s.base,
				"ground":grounded,"power":s.strength,"seed":rng.randi(),"storm":storm.id,"slot":slot})
	found.sort_custom(func(a: Dictionary,b: Dictionary) -> bool:
		return a.time<b.time if a.time!=b.time else a.seed<b.seed)
	return found


# End of a ground strike. `cores` holds [plan-local x, z, roof height] of the
# structure plan containing the strike. Tall columns win over nearer low ones.
func strike_target(strike: Dictionary, chunk: Ring.Chunk, cores: Array[Vector3]) -> Dictionary:
	var local := Vector2(float(strike.x-chunk.start_x),float(strike.z-chunk.start_z))
	var best := -INF
	var hit := Vector3.INF
	for core in cores:
		var d := local.distance_to(Vector2(core.x,core.z))
		if d>1400.: continue
		# A column inside the cloud is struck on the part below the base.
		var y := minf(core.y,float(strike.get("base",INF))-260.)
		if y<ground(chunk.start_x+roundi(core.x),chunk.start_z+roundi(core.z)): continue
		var score := y-.4*d
		if score>best:
			best = score
			hit = Vector3(core.x,y,core.z)
	if hit.is_finite():
		# Attach to the outer face, on the side the channel comes from.
		var side := (local-Vector2(hit.x,hit.z)).normalized()*CORE_RADIUS
		hit += Vector3(side.x,0.,side.y)
		return {"x":chunk.start_x+roundi(hit.x),"z":chunk.start_z+roundi(hit.z),"y":hit.y,"core":true}
	return {"x":strike.x,"z":strike.z,"y":ground(strike.x,strike.z),"core":false}
