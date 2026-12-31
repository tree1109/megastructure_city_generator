extends RefCounted
## Which clouds stand over a place. A pure function of seed, clock seconds and
## integer metres, shared by weather, the volume pass and distant views.
## Low cloud runs from flat stratus over stratocumulus to cumulus, decided by
## temperature, moisture, sea, terrain and wind. No nodes, no frame state.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Weather := preload("res://scripts/world/climate/world_weather.gd")
const Wind := preload("res://scripts/world/climate/wind_field.gd")
const FAIR_BASE := 1480. # Cumulus base above the regional ground.
const FLAT_BASE := 640. # Stratus base above the regional ground.
const MID_BASE := 4600.
const MID_DEPTH := 380.
const HIGH_BASE := 9400.
const HIGH_DEPTH := 500.
# Sizes of the regional cloud masses. Ratios near three keep them from lining
# up, and each divides the ring exactly.
const SCALES := [512000,128000,40960,12800]
const SHARES := [.85,.70,.50,.36]
# Masses change shape in place. Smaller ones live shorter.
const LIVES := [40.*3600.,18.*3600.,9.*3600.,5.*3600.]
# Climate changes slowly over distance, so it is kept on a lattice.
const LATTICE := 8192
const AHEAD := 5.*3600. # High cloud announces a front this early.

var ring: Ring
var winds: Wind
var fronts: Weather
var _places := {}
var _front_at := INF
var _front: Array
var _later: Array
var _daylight := Clock.Daylight.new()
var _hours := 12. # Length of the day.
var _warmth := 0. # -1 in midwinter, 1 in midsummer.


## Average cloud over one square. Covers are fractions from 0 to 1, heights
## are metres on the world's own scale.
class Reading:
	var low := 0. # Cover of the low family.
	var mid := 0. # Altocumulus.
	var high := 0. # Cirrus.
	# Shares of the low cover. They add up to one.
	var stratus := 0.
	var stratocumulus := 0.
	var cumulus := 0.
	var form := 0. # 0 flat stratus, .5 stratocumulus, 1 cumulus.
	var street := 0. # Cumulus arranged in rows along the wind.
	var open := 0. # Sea cells: 0 cloud with clear seams, 1 rings of cloud.
	var wave := 0. # Lens cloud above a ridge in the wind.
	var base := 0.
	var depth := 0. # Tallest low cloud above the base.
	var mid_base := MID_BASE
	var high_base := HIGH_BASE

	# Mean height of the low cloud top, and the highest single top.
	func top() -> float: return base+depth*lerpf(.9,.55,form)
	func peak() -> float: return base+depth


# Everything about one place that never changes with time.
class Place:
	var ground: float
	var temperature: float
	var wet: float
	var sea: float
	var street: float
	var belt: float # 1 along the warm centreline, 0 at the side walls.
	var lift: float # Moist air pushed up a slope.


func _init(world: Ring, wind: Wind, weather: Weather) -> void:
	ring = world
	winds = wind
	fronts = weather


@warning_ignore("integer_division")
func _corner(ix: int, iz: int) -> Place:
	ix = posmod(ix,Ring.LENGTH/LATTICE)
	var key := Vector2i(ix,iz)
	if _places.has(key): return _places[key]
	if _places.size()>8192: _places.clear()
	var x := Ring.along(ix*LATTICE)
	var z := Ring.across(iz*LATTICE)
	var p := Place.new()
	var s := ring.sample_at(x,z)
	p.ground = maxf(0.,s[0])
	p.temperature = s[1]
	p.wet = s[2]*.01
	p.sea = 1.-smoothstep(-120.,60.,s[0])
	var air := winds.place(x,z)
	var flow := air.region+Vector2(0.,air.cross)
	# Rows need a steady wind. Those along the ring stay short, see the shader.
	p.street = smoothstep(4.,7.,flow.length())*smoothstep(.55,.9,absf(flow.y)/maxf(.1,flow.length()))
	p.belt = 1.-smoothstep(.0,.55,absf(float(z))/Ring.HALF)
	p.lift = smoothstep(.004,.03,flow.dot(air.uphill)*air.slope*.01)
	_places[key] = p
	return p


# Bilinear climate between lattice corners, continuous everywhere.
func place(x: int, z: int) -> Place:
	x = Ring.along(x)
	z = Ring.across(z)
	var ix := floori(float(x)/LATTICE)
	var iz := floori(float(z)/LATTICE)
	var u := float(x-ix*LATTICE)/LATTICE
	var v := float(z-iz*LATTICE)/LATTICE
	var a := _corner(ix,iz)
	var b := _corner(ix+1,iz)
	var c := _corner(ix,iz+1)
	var d := _corner(ix+1,iz+1)
	var p := Place.new()
	for key in ["ground","temperature","wet","sea","street","belt","lift"]:
		p[key] = lerpf(lerpf(a[key],b[key],u),lerpf(c[key],d[key],u),v)
	return p


# One regional pattern near -1 to 1 with a mean of zero. Each lifetime has its
# own pattern and blends into the next. Structure below the square averages out.
func mass(seconds: float, x: int, z: int, channel: int, cell: int) -> float:
	var sum := 0.
	for i in SCALES.size():
		var size: int = SCALES[i]
		var keep := 1.-smoothstep(.3,1.2,float(cell)/size)
		if keep<=0.: continue
		var turn: float = seconds/LIVES[i]+.37*i
		var k := floori(turn)
		var t := smoothstep(0.,1.,turn-k)
		var a := ring._noise(x,z,size,channel+(k&1023)*16)
		var b := ring._noise(x,z,size,channel+((k+1)&1023)*16)
		# Keep the contrast of two independent patterns while they blend.
		sum += SHARES[i]*keep*lerpf(a,b,t)/sqrt(t*t+(1.-t)*(1.-t))
	return clampf(sum*1.9,-1.4,1.4)


# Ground heat from -1 before dawn to 1 in the afternoon. The whole view shares
# almost the same local hour, which shifts only over thousands of kilometres.
func heat(seconds: float, x: int) -> float:
	var h := fposmod(seconds+_daylight.phase_seconds(x),Clock.DAY)/3600.-12.
	return smoothstep(.9-_hours*.5,2.,h)*(1.-smoothstep(_hours*.5-1.,_hours*.5+4.,h))*2.-1.


# Push a mean cover up or down by a pattern without leaving 0 to 1.
static func spread(mean: float, by: float) -> float:
	return clampf(mean+by*lerpf(.62,.46,absf(2.*mean-1.)),0.,1.)


# Narrow winding bands, hundreds of kilometres long, where a strong front
# raises its storms.
func squall(seconds: float, x: int, z: int) -> float:
	var k := floori(seconds/LIVES[1])
	var n := ring._noise(Ring.along(x),Ring.across(z),256000,8105+(k&1023)*16)
	return 1.-smoothstep(.03,.10,absf(n))


func _advance(seconds: float) -> void:
	if seconds==_front_at: return
	_front_at = seconds
	_front = fronts.front_at(seconds)
	_later = fronts.front_at(seconds+AHEAD)
	_hours = _daylight.hours_at(seconds/Clock.DAY-.5)
	_warmth = inverse_lerp(_daylight.winter,_daylight.summer,_hours)*2.-1.


func front_cover(seconds: float) -> float:
	_advance(seconds)
	return _front[0]


# Subsiding dry air clears the whole column together. Keep these long
# wavelengths identical at every resolution, including the satellite view.
func clearing(seconds: float, x: int, z: int) -> float:
	x = Ring.along(x)
	z = Ring.across(z)
	var time := seconds/(64.*3600.)
	var k := floori(time)
	var f := smoothstep(0.,1.,time-k)
	var a := ring._field(x,z,1024000,8106+(k&1023)*16)
	var b := ring._field(x,z,1024000,8106+((k+1)&1023)*16)
	var dry := lerpf(a,b,f)/sqrt(f*f+(1.-f)*(1.-f))
	# Moisture shared with the storm generator breaks up the edges.
	dry -= .42*mass(seconds,x,z,8101,196608)
	dry += .32*(.5-front_cover(seconds))
	# An active rain front supplies moisture even inside a broad dry belt.
	dry -= .40*float(_front[4])
	return smoothstep(-.02,.36,dry)


# Values at the centre of a square of `cell` metres. Larger squares return
# broader averages, so a map may use any spacing from 32 m to 16 km.
func sample(seconds: float, x: int, z: int, cell := 32) -> Reading:
	_advance(seconds)
	x = Ring.along(x)
	z = Ring.across(z)
	var p := place(x,z)
	var r := Reading.new()
	var cover := float(_front[0])
	var wide := smoothstep(.55,.95,cover)
	var m := mass(seconds,x,z,8101,cell)
	var kind := mass(seconds,x,z,8102,cell)
	# Warm ground lets air rise in separate towers. Cold air and widespread
	# fronts keep it in flat layers.
	var sun := heat(seconds,x)*lerpf(1.,-.15,p.sea)
	var rising := p.temperature+7.*kind-14.*wide+5.*_warmth+5.*sun
	r.form = smoothstep(-8.,30.,rising)
	r.stratus = 1.-smoothstep(-3.,11.,rising)
	r.cumulus = smoothstep(11.,24.,rising)
	r.stratocumulus = maxf(0.,1.-r.stratus-r.cumulus)
	var total := r.stratus+r.cumulus+r.stratocumulus
	r.stratus /= total
	r.cumulus /= total
	r.stratocumulus /= total
	var mean := cover+(p.wet-.5)*.42+.10*p.sea*r.stratocumulus+.08*p.lift
	# Layers fill the sky, separate towers leave room between them.
	mean += .10*r.stratus-.10*r.cumulus*(1.-wide)
	r.low = spread(clampf(mean,.02,1.),m)
	r.street = p.street*smoothstep(.25,.5,r.form)*(1.-smoothstep(.72,.95,r.form))*(1.-wide)
	# Cold air over warmer water opens the cells of a sea layer.
	r.open = p.sea*smoothstep(.34,.6,r.form)*(1.-r.street)
	r.wave = p.lift*smoothstep(.3,.7,p.wet)
	r.base = p.ground+lerpf(FLAT_BASE,FAIR_BASE,smoothstep(.12,.72,r.form))-140.*(p.wet-.5)*r.form
	var towers := smoothstep(.55,1.,r.form)*clampf(.42+.5*m+.2*sun,0.,1.)*lerpf(.6,1.2,p.wet)
	r.depth = lerpf(210.,560.,smoothstep(.1,.5,r.form))+1900.*towers+260.*wide
	# Higher layers lead the front and flow outward from the storm belt.
	var coming := maxf(cover*.8,float(_later[0]))
	r.mid = spread(clampf(.05+.55*smoothstep(.3,.95,coming)*lerpf(.7,1.15,p.wet)-.12*wide,0.,1.),mass(seconds,x,z,8103,cell))
	r.high = spread(clampf(.14+.42*smoothstep(.2,.9,coming)+.22*p.belt*p.wet,0.,1.),mass(seconds,x,z,8104,cell))
	var open_sky := clearing(seconds,x,z)
	r.low *= 1.-open_sky
	r.wave *= 1.-open_sky
	r.mid *= 1.-open_sky
	r.high *= 1.-open_sky*open_sky
	r.mid_base = maxf(MID_BASE,p.ground+1800.)
	return r
