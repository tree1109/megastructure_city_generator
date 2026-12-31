extends RefCounted
## Wind over the ring as a pure function of seed, clock and integer metres.
## No nodes, frame state or step integration, so loading a save or jumping in
## time reads the same air. Vectors are (X, Z) in metres per second as seen by
## the player. Physics sets every direction, one gain sets the game's strength.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Site := preload("res://scripts/world/climate/wind_site.gd")
const GAIN := 1.5
const CROSS := 5.5 # Low air from the side walls towards the centreline.
const RETURN := 1.2 # High air flows back outwards.
const REGIONAL := 5.
const PRESSURE := 40000. # m/s per K/m of the regional temperature field.
const OUTFLOW := 6. # Cold air leaving a rain core.
# Soft limits for ground, top decks and ducts, upwind edges, storm gusts.
const LIMIT_GROUND := 16.
const LIMIT_DECK := 20.
const LIMIT_EDGE := 22.
const LIMIT_GUST := 25.
const CLOUD_LIMIT := 20.
const CLOUD_FLOOR := 3.
const CLOUD_LEVEL := 1500.
const HIGH_LEVEL := 9000.
const WALL_REACH := 30000. # Outward flow stops within this distance.
const COLD_REACH := 60000.
# Positions share a value within 64 m, far below any wind feature.
const SHIFT := 6

var ring: Ring
var bearing: float # Seeded heading for places without a prevailing wind.
var _places := {}


# Everything about one place that never changes with time.
class Place:
	var region: Vector2
	var cross: float
	var height: float
	var uphill := Vector2.ZERO # Unit vector, also points from sea to land.
	var coast := 0.
	var slope := 0.
	var gap: float # Metres to the nearer side wall.
	var inward: float


func _init(world: Ring) -> void:
	ring = world
	bearing = (hash(Vector3i(world.world_seed,0,7301))&65535)/65536.*TAU


static func cap(v: Vector2, most: float) -> Vector2:
	var speed := v.length()
	var knee := most*.7
	if speed<=knee: return v
	return v*((knee+(most-knee)*(1.-exp(-(speed-knee)/(most-knee))))/speed)


func place(x: int, z: int) -> Place:
	var key := Vector2i(Ring.along(x)>>SHIFT,Ring.across(z)>>SHIFT)
	if _places.has(key): return _places[key]
	if _places.size()>4096: _places.clear()
	var p := Place.new()
	x = Ring.along(x)
	z = Ring.across(z)
	x -= posmod(x,1<<SHIFT)
	z -= posmod(z,1<<SHIFT)
	p.region = _regional(x,z)
	p.gap = float(Ring.HALF-absi(z))
	p.inward = -signf(z)
	var s := 1.-p.gap/Ring.HALF
	p.cross = p.inward*CROSS*smoothstep(0.,.15,s)*(1.-smoothstep(.96,1.,s))
	_terrain(p,x,z)
	_places[key] = p
	return p


# Without a Coriolis turn, surface air runs straight from cold, dense regions
# to warm ones.
func _regional(x: int, z: int) -> Vector2:
	const D := 32768
	var g := Vector2(ring._field(Ring.along(x+D),z,512000,4)-ring._field(Ring.along(x-D),z,512000,4),
		ring._field(x,z+D,512000,4)-ring._field(x,z-D,512000,4))*19./(2.*D)
	return cap(g*PRESSURE,REGIONAL)


func _terrain(p: Place, x: int, z: int) -> void:
	const D := 1024
	p.height = ring.height_at(x,z)
	var g := Vector2(ring.height_at(Ring.along(x+D),z)-ring.height_at(Ring.along(x-D),z),
		ring.height_at(x,z+D)-ring.height_at(x,z-D))/(2.*D)
	var steep := g.length()
	if steep<.0001: return
	p.uphill = g/steep
	# Distance to the shoreline along the slope.
	p.coast = (1.-smoothstep(3000.,16000.,absf(p.height)/steep))*smoothstep(.0001,.002,steep)
	p.slope = smoothstep(.006,.045,steep)*smoothstep(0.,40.,p.height)


# Remove flow into a side wall. The wall stops it, the rest slides along.
static func _block(v: Vector2, p: Place) -> Vector2:
	if v.y*p.inward<0.: v.y *= smoothstep(0.,WALL_REACH,p.gap)
	return v


# Mean wind over the depth of a thunderstorm. Constant in time, so each storm
# keeps one velocity for life and its position needs no integration.
func steering(x: int, z: int) -> Vector2:
	var p := place(x,z)
	return _block(p.region*1.2+Vector2(0.,p.cross*.6),p)


# Heading of new storms. Weak steering fades into the seeded heading.
func storm_heading(x: int, z: int) -> float:
	var v := steering(x,z)
	return lerp_angle(bearing,atan2(v.x,v.y),smoothstep(.2,1.,v.length()))


# Drift of the low deck and of thin high cloud, constant in time.
func low_cloud(x: int, z: int) -> Vector2:
	return _cloud(place(x,z),1.)


func high_cloud(x: int, z: int) -> Vector2:
	return _cloud(place(x,z),-1.)


func _cloud(p: Place, way: float) -> Vector2:
	var v := p.region+Vector2(0.,p.cross) if way>0. else p.region*.8-Vector2(0.,p.cross*RETURN)
	v *= GAIN*rise(CLOUD_LEVEL)
	# Keep a readable drift where the winds cancel.
	v += Vector2(sin(bearing),cos(bearing))*maxf(0.,CLOUD_FLOOR-v.length())*.99
	return _block(cap(v,CLOUD_LIMIT),p)


# Open wind grows with height above the ground up to two kilometres.
static func rise(h: float) -> float:
	return pow(clampf(h,10.,2000.)/10.,.14)


# Sea and slope winds. +1 is full day flow, -1 full night flow. Heat stored in
# water and rock delays both reversals by two hours.
static func thermal(clock: Clock) -> float:
	var day := clock.sunset-clock.sunrise
	var h := fposmod(clock.hour-clock.sunrise,24.)
	return 2.*smoothstep(.5,3.5,h)*(1.-smoothstep(day+.5,day+3.5,h))-1.


# Share of the upper wind that reaches the ground. The first sunlight breaks
# the calm layer of the night and brings the morning wind.
static func mixing(clock: Clock, cloud: float) -> float:
	var day := clock.sunset-clock.sunrise
	var h := fposmod(clock.hour-clock.sunrise,24.)
	var morning := smoothstep(.3,1.3,h)*(1.-smoothstep(2.7,5.,h))
	var m := lerpf(.5,1.,smoothstep(0.,2.,h))+.25*morning*(1.-.7*cloud)
	return lerpf(m,.5,smoothstep(day-1.,day+2.,h))


# Wind before the gain, without structures. `front` is the wind speed of the
# regional front, which only sets how strongly the pressure flow blows.
func open_wind(clock: Clock, x: int, z: int, h: float, front: float, cloud: float) -> Vector2:
	var p := place(x,z)
	var strong := smoothstep(5.,15.,front)
	var low := (p.region*lerpf(.6,2.4,strong)+Vector2(0.,p.cross))*lerpf(.75,1.2,strong)
	var high := p.region*.8-Vector2(0.,p.cross*RETURN)
	var v := low.lerp(high,smoothstep(4500.,HIGH_LEVEL*.9,h))*rise(h)
	# Strong fronts stir the night air as well.
	var mixed := lerpf(mixing(clock,cloud),1.1,strong)
	v *= lerpf(mixed,1.,smoothstep(60.,400.,h))
	var near := 1.-smoothstep(150.,500.,h)
	if near>0.:
		var t := thermal(clock)
		var sun := 1.-.6*cloud
		var speed := maxf(p.coast*3.5,p.slope*3.)*t*sun if t>0. else maxf(p.coast*2.,p.slope*2.4)*t
		var local := p.uphill*speed
		v = _block(v+local*near,p)
		# Air chilled by the wall sinks and spreads into the ring all day.
		var cold := (1.-smoothstep(8000.,COLD_REACH,p.gap))*smoothstep(0.,400.,p.gap)
		v.y += p.inward*3.6*cold*lerpf(1.5,1.,.5+.5*t)*near
	return _block(v,p)


# Final reading at one height. `gust` is storm outflow before the gain and
# `storm` its strength from 0 to 1. A missing site means open country.
func reading(clock: Clock, x: int, z: int, y: float, air: Dictionary, gust := Vector2.ZERO, storm := 0., site: Site = null) -> Dictionary:
	var p := place(x,z)
	var h := maxf(0.,y-maxf(0.,p.height))
	var cloud := clampf(air.get("cloud",0.),0.,1.)
	var front: float = (air.wind as Vector3).length()
	var v := open_wind(clock,x,z,h,front,cloud)+gust
	v = _block(v,p)
	var most := lerpf(LIMIT_GROUND,LIMIT_DECK,smoothstep(100.,600.,h))
	var draft := 0.
	if site:
		var edge := site.edge(v)
		v *= site.pass_through*(1.+.3*edge)
		most = lerpf(lerpf(most,LIMIT_DECK,site.cover),LIMIT_EDGE,edge)
		draft = site.well*thermal(clock)*lerpf(1.,3.5,1.-.6*cloud)
	most = lerpf(most,LIMIT_GUST,storm)
	v = cap(v*GAIN,most)
	return {"wind":Vector3(v.x,0.,v.y),"draft":draft}
