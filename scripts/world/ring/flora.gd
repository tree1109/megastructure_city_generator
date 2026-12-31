extends "res://scripts/assets/environment_assets.gd".Trees
## Climate to vegetation, shared by generation, near bays and distant pages.
## Only annual mean temperature and moisture decide a zone. Seasons and snow
## belong to the weather.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Pools := preload("res://scripts/assets/asset_pools.gd")
const TITLES := ["冰原","苔原","針葉林","寒草原","溫帶林","溫帶草原","雨林","季風林","稀樹草原","荒漠"]
enum { EVERGREEN, AUTUMN, DRY } # How the season changes the leaves.
# Share of open ground under a closed canopy. Other zones keep loose stands.
const CANOPY := {TAIGA:.72,TEMPERATE:.62,RAINFOREST:.86,MONSOON:.52}
# Height of the main storey.
const STOREY := {TAIGA:24.,TEMPERATE:19.,RAINFOREST:34.,MONSOON:16.}
# Share of loose stands that survives on open grassland.
const LONE := {COLD_STEPPE:.12,GRASSLAND:.3}
const MEADOW := {COLD_STEPPE:1.,GRASSLAND:1.,SAVANNA:.8,TEMPERATE:.16,MONSOON:.25}
const TREELESS := [ICE,TUNDRA,DESERT]
const TILE := 32 # Metres per side of one canopy tile.
const STEP := 256/TILE


static func tile_at(p: Vector2) -> Vector2i:
	return Vector2i((p/TILE).floor())


# Distance at which a tile passes from streamed trees to the skyline. Middle
# bays reach at least 512 m, so all of these lie inside. Match leaf_reach.
static func reach(tile: Vector2i) -> float:
	return 400.+(tile.x*73+tile.y*151)%97


# Average leaf pigment as seen from afar, in sRGB.
const LEAF := [Color("#526c3b"),Color("#31493b"),Color("#3d6330"),Color("#4f7f35"),Color("#7a7a35"),Color("#5f7a34"),Color("#6d8a3c")]
const BARK := [Color("#544238"),Color("#4d3b31"),Color("#75695a"),Color("#5b4c3a"),Color("#6b5140"),Color("#7a6a55"),Color("#7d8a45")]
# Simple distant crowns leave out small bright and dark parts.
const GAIN := [1.1,.95,1.7,1.2,1.1,1.05,1.1]
const HABIT := [AUTUMN,EVERGREEN,EVERGREEN,EVERGREEN,EVERGREEN,DRY,EVERGREEN]


# Trees of one bay. Canopy tiles stay whole for distant pages and only become
# separate trees next to the observer.
class Growth:
	var trees := PackedVector3Array() # Local X, height, local Z.
	var kinds := PackedByteArray()
	var canopy := PackedVector4Array() # Local X, local Z, height, kind.


static func _above(value: float, edge: float, soft: float) -> float:
	return smoothstep(edge-soft,edge+soft,value)


# Blended shares that always sum to one.
static func weights(temp: float, wet: float) -> PackedFloat32Array:
	var a := _above(temp,-12.,1.5)
	var b := _above(temp,-3.,1.5)
	var c := _above(temp,6.,1.5)
	var d := _above(temp,18.,1.5)
	var moist := _above(wet,45.,4.)
	var dry := _above(wet,28.,4.)
	var damp := _above(wet,48.,4.)
	var soaked := _above(wet,68.,4.)
	return PackedFloat32Array([1.-a,a-b,(b-c)*moist,(b-c)*(1.-moist),(c-d)*moist,(c-d)*(1.-moist),
		d*soaked,d*(damp-soaked),d*(dry-damp),d*(1.-dry)])


static func zone(temp: float, wet: float) -> int:
	var w := weights(temp,wet)
	var best := 0
	for i in w.size():
		if w[i]>w[best]: best = i
	return best


# A bay close to a border mixes the plants of both sides.
static func pick(w: PackedFloat32Array, value: float) -> int:
	for i in w.size():
		value -= w[i]
		if value<0.: return i
	return zone_of(w)


static func zone_of(w: PackedFloat32Array) -> int:
	var best := 0
	for i in w.size():
		if w[i]>w[best]: best = i
	return best


static func kind_in(area: int) -> int:
	match area:
		TAIGA: return CONIFER
		RAINFOREST: return EMERGENT
		SAVANNA: return UMBRELLA
		MONSOON: return DRYLEAF
	return BROADLEAF


# Autumn colour and dry-season colour from 0 to 1. Year and seasons start in
# winter, when both still linger.
static func season(seconds: float) -> Vector2:
	const Calendar := preload("res://scripts/world/climate/world_calendar.gd")
	var p := fposmod(seconds/Calendar.DAY,Calendar.DAYS_PER_YEAR)/Calendar.DAYS_PER_SEASON
	return Vector2(maxf(smoothstep(2.9,3.4,p),1.-smoothstep(.7,1.2,p)),maxf(smoothstep(3.2,3.8,p),1.-smoothstep(1.,1.7,p)))


# Positive inside a closed stand. World noise keeps stands continuous across
# bays and plans, with clearings and ragged edges.
static func thicket(world: Ring, x: int, z: int, share: float) -> float:
	var key := world.sub_seed(905,512)
	var n := world._noise(x,z,512,key)+.45*world._noise(x,z,128,key+1)
	return n-lerpf(.52,-.52,share)


# Animal trails wind through every forest and never close at a border.
static func on_trail(world: Ring, x: int, z: int) -> bool:
	return absf(world._noise(x,z,256,world.sub_seed(906,256)))<.016


# Separate trees of one canopy tile. `origin` holds the world metres of the plan.
static func expand(world: Ring, tile: Vector4, x: int, z: int) -> Growth:
	var result := Growth.new()
	var kind := int(tile.w)
	var profile: Pools = Pools.snapshot() if kind==DRYLEAF else null
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(posmod(x+int(tile.x),Ring.LENGTH)>>4,(z+int(tile.y))>>4,world.sub_seed(907,TILE)))
	var side := Vector2i(4,3) if kind==CONIFER else Vector2i(3,3)
	for k in side.y:
		for i in side.x:
			var p := Vector2(tile.x,tile.y)+(Vector2(i,k)+Vector2(rng.randf_range(.12,.88),rng.randf_range(.12,.88))-Vector2(side)*.5)*TILE/Vector2(side)
			var h := tile.z*rng.randf_range(.68,1.12)
			var form := kind
			# Four tall trees over a lower second storey.
			if kind==EMERGENT and (i+k)%2:
				form = UNDERSTORY
				h *= .46
			# Bamboo fills the gaps below monsoon trees.
			if kind==DRYLEAF and profile.pick("monsoon",rng)==BAMBOO:
				form = BAMBOO
				h *= .8
			if on_trail(world,x+roundi(p.x),z+roundi(p.y)): continue
			result.trees.append(Vector3(p.x,h,p.y))
			result.kinds.append(form)
	return result


# Linear ground colours: low growth, dry growth, bare soil. Alpha of the first
# raises or lowers the share of bare soil.
const GROUND := [
	[Color(.40,.48,.54,0.),Color(.68,.75,.80),Color(.27,.29,.31)],
	[Color(.125,.062,.034,.05),Color(.225,.20,.072),Color(.20,.19,.165)],
	[Color(.028,.052,.034,0.),Color(.092,.105,.05),Color(.15,.125,.09)],
	[Color(.17,.15,.075,.04),Color(.36,.31,.15),Color(.26,.23,.17)],
	[Color(.045,.092,.035,0.),Color(.15,.19,.07),Color(.21,.175,.12)],
	[Color(.115,.14,.05,.02),Color(.29,.265,.105),Color(.25,.21,.14)],
	[Color(.018,.06,.02,-.1),Color(.06,.135,.032),Color(.17,.09,.05)],
	[Color(.055,.105,.03,0.),Color(.20,.21,.065),Color(.24,.15,.085)],
	[Color(.23,.175,.06,.04),Color(.45,.345,.125),Color(.34,.19,.10)],
	[Color(.40,.23,.115,.28),Color(.52,.33,.18),Color(.36,.17,.085)]
]


static func ground(temp: float, wet: float) -> Array[Color]:
	var w := weights(temp,wet)
	var result: Array[Color] = [Color(0,0,0,0),Color(0,0,0,0),Color(0,0,0,0)]
	for i in w.size():
		for j in 3: result[j] += GROUND[i][j]*w[i]
	return result


# Temperature and moisture at the four corners of a square, ordered by Z, X.
static func corners(world: Ring, x: int, z: int, span: int) -> PackedVector4Array:
	var t := Vector4.ZERO
	var m := Vector4.ZERO
	for i in 4:
		var s := world.sample_at(x+(i&1)*span,z+(i>>1)*span)
		t[i] = s[1]
		m[i] = s[2]
	return PackedVector4Array([t,m])
