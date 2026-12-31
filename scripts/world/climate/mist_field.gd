extends RefCounted
## Fog near the ground by region. Every answer is a pure function of seed,
## clock and integer metres, so the picture and the game read the same fog.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Clouds := preload("res://scripts/world/climate/cloud_field.gd")
const CELL := 2048 # Match CloudView.CELL, so the map samples whole corners.
const NEAR := 4*CELL # Hollows are measured against ground this far away.
# Tuning. Amount 1 is thick fog. DENSEST is its extinction per metre.
const DENSEST := .0054
const MOST := 1.
const STEADY := .20 # Share that outlasts the morning.
# Nobody loses the way: fog alone never hides ground nearer than this.
const MIN_VIEW := 480.
const DEPTH := Vector2(30.,82.) # Height over which fog thins to a third.

var ring: Ring
var clouds: Clouds
var _corners := {}


# What never changes about one place.
class Place:
	var floor_y: float # Ground or water that carries the fog.
	var pool: float # Tendency to gather fog, 0 to 1.
	var depth: float
	var open: float # Share left where the regional wind stirs the air.


# Fog at one place and moment.
class Reading:
	var steady: float
	var dawn: float # Added at full morning.
	var floor_y: float
	var depth: float

	func amount(morning: float) -> float:
		return minf(MOST,steady+dawn*morning)

	# Thickness at a height, 0 to 1.
	func at(y: float, morning: float) -> float:
		return amount(morning)*exp(-maxf(0.,y-floor_y)/depth)


func _init(world: Ring, sky: Clouds) -> void:
	ring = world
	clouds = sky


# Fog gathers before sunrise and lifts by late morning.
static func morning(clock: Clock) -> float:
	var h := fposmod(clock.hour-clock.sunrise+12.,24.)-12.
	return smoothstep(-4.5,-1.,h)*(1.-smoothstep(1.2,3.8,h))


@warning_ignore("integer_division")
func _corner(ix: int, iz: int) -> Place:
	ix = posmod(ix,Ring.LENGTH/CELL)
	var key := Vector2i(ix,iz)
	if _corners.has(key): return _corners[key]
	if _corners.size()>16384: _corners.clear()
	var x := Ring.along(ix*CELL)
	var z := Ring.across(iz*CELL)
	var s := ring.sample_at(x,z)
	var p := Place.new()
	p.floor_y = maxf(0.,s[0])
	var around := 0.
	for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
		around += maxf(0.,ring.height_at(Ring.along(x+d.x*NEAR),Ring.across(z+d.y*NEAR)))*.25
	var hollow := smoothstep(4.,60.,around-p.floor_y)
	var crest := smoothstep(10.,110.,p.floor_y-around)
	if ring.land and ring.land.covers(x,z):
		# Valleys hundreds of metres deep drain and mix. Not each of them brims with fog.
		hollow = .5*smoothstep(60.,700.,around-p.floor_y)
		crest = smoothstep(20.,300.,p.floor_y-around)
	var wet := smoothstep(.22,.8,s[2]*.01)
	var cold := 1.-smoothstep(3.,16.,s[1])
	var water := 1.-smoothstep(-10.,40.,s[0])
	# Deep under wide decks the air stays damp and still.
	var roofed := smoothstep(.42,.75,s[3]*.01)
	p.pool = wet*clampf(.16+.52*hollow+.27*water+.30*cold+.26*roofed-.30*crest,0.,1.)
	p.depth = lerpf(DEPTH.x,DEPTH.y,clampf(.25+.55*hollow+.35*roofed-.25*water,0.,1.))
	var air := clouds.winds.place(x,z)
	p.open = 1.-.65*smoothstep(4.,11.,Vector2(air.region.x,air.region.y+air.cross).length())
	_corners[key] = p
	return p


# Bilinear between corners, like the texture the picture is drawn from.
func place(x: int, z: int) -> Place:
	x = Ring.along(x)
	z = Ring.across(z)
	var ix := floori(float(x)/CELL)
	var iz := floori(float(z)/CELL)
	var u := float(x-ix*CELL)/CELL
	var v := float(z-iz*CELL)/CELL
	var a := _corner(ix,iz)
	if u==0. and v==0.: return a
	var b := _corner(ix+1,iz)
	var c := _corner(ix,iz+1)
	var d := _corner(ix+1,iz+1)
	var p := Place.new()
	for key in ["floor_y","pool","depth","open"]:
		p[key] = lerpf(lerpf(a[key],b[key],u),lerpf(c[key],d[key],u),v)
	return p


func sample(seconds: float, x: int, z: int, sky: Clouds.Reading = null) -> Reading:
	var p := place(x,z)
	if not sky: sky = clouds.sample(seconds,x,z,CELL)
	var r := Reading.new()
	r.floor_y = p.floor_y
	r.depth = p.depth
	# Low grey cloud and long rain keep the air near saturation all day.
	var dull := sky.stratus*sky.low*.30+.26*smoothstep(.55,.95,sky.low)*smoothstep(.4,.9,clouds.front_cover(seconds))
	r.steady = (p.pool*STEADY+dull*(.35+.65*p.pool))*p.open
	# A clear night cools the ground fastest.
	r.dawn = p.pool*(1.-.45*sky.low)*p.open
	return r


# Extinction per metre at an amount, capped by the shortest allowed view.
static func extinction(amount: float) -> float:
	return minf(amount*DENSEST,3./MIN_VIEW)
