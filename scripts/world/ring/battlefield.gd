extends RefCounted
## Old fronts between the realms. Everything here follows from the place alone:
## two plans that share a border find the same craters on both sides of it.
## Metres count from the corner of the front, so they stay exact.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const SPAN := 4096
const STEP := 2 # Metres between two points of the broken ground.
# Half the width of the front itself, and where the last crater lies.
const CORE := 650.
const OUTER := 3000.
enum { SHELL, BOMB, BUSTER, NUKE, GREAT, HYDROGEN }
const TITLES := ["砲彈坑","炸彈坑","重型鑽地彈坑","小型核彈坑","大型核彈坑","氫彈坑"]
# Side of the square that holds one crater at most, and how many of them do.
const CELL := [14.,44.,160.,1800.]
const SHARE := [.92,.85,.7,.6]
const RADIUS := [Vector2(1.9,3.1),Vector2(5.,7.5),Vector2(15.,20.),Vector2(41.,48.),Vector2(195.,195.),Vector2(1000.,1000.)]
const DEPTH := [Vector2(.8,1.5),Vector2(3.,5.),Vector2(9.,12.),Vector2(23.,27.),Vector2(75.,75.),Vector2(60.,60.)]
const REACH := [2.1,2.3,2.4,2.5,2.6,2.5] # End of the thrown soil, in radii.
const RIM := .1 # Height of the rim, in radii.
const FROM_AFAR := NUKE # Smallest that the 32 m grid and distant pages show.
# Free ground on both sides of roads, streets, trunk lines and service roads.
const CLEAR := [27.,44.,28.,24.,30.]
const LOT := 32
const NEVER := Vector2(-1e6,-1e6) # Stands for the largest crater where there is none.
# One or two on the border of every pair of the seven realms. Their number is part
# of every roll, so new ones go last. The great freight line stays outside of the
# bounds of all of them, as its piers know nothing about craters.
const FRONTS := [{
	"title":"維拉諾諸港和蒼國的舊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":2318336,"z":-106496, # Corner of a plan.
	"line":[Vector2(1920,10560),Vector2(8000,12800),Vector2(13760,15040),Vector2(20480,13760),Vector2(25600,10560)],
	"great":[Vector2(10372,14236)],
},{
	"title":"千瀨連和維拉諾諸港的西邊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":1687552,"z":389120,
	"line":[Vector2(2048,18112),Vector2(6208,11648),Vector2(11136,6912),Vector2(16896,5376),Vector2(23488,3456)],
	"great":[Vector2(5168,13264)],
},{
	"title":"千瀨連和維拉諾諸港的東邊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":1839104,"z":299008,
	"line":[Vector2(4160,8192),Vector2(7040,4480),Vector2(12288,2048),Vector2(16640,1984),Vector2(21120,2048)],
	"great":[],
},{
	"title":"岑國和維拉諾諸港的雨地前線",
	"seed":Ring.DEFAULT_SEED,
	"wet":true, # Rain stands in its craters, see war_pond.gd.
	"x":892928,"z":-581632,
	"line":[Vector2(4416,2688),Vector2(11264,3072),Vector2(15616,2752),Vector2(21696,3072),Vector2(28416,2368)],
	"great":[Vector2(16944,2800)],
},{
	"title":"岑國和維拉諾諸港的東邊前線",
	"seed":Ring.DEFAULT_SEED,
	"wet":true,
	"x":1097728,"z":-794624,
	"line":[Vector2(4096,19776),Vector2(9344,17408),Vector2(12608,13056),Vector2(14976,9280),Vector2(16128,3840)],
	"great":[],
},{
	"title":"維拉諾諸港和隴國的舊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":1261568,"z":626688,
	"line":[Vector2(3712,3264),Vector2(8704,5056),Vector2(13696,7296),Vector2(18112,11840),Vector2(21184,16704)],
	"great":[],
},{
	"title":"千瀨連和蒼國的舊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":2818048,"z":536576,
	"line":[Vector2(1792,11584),Vector2(7616,8384),Vector2(14464,5760),Vector2(21824,4480),Vector2(28736,3712)],
	"great":[Vector2(4995,9824)],
},{
	"title":"岑國和隴國的舊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":-8192,"z":483328,
	"line":[Vector2(4160,3712),Vector2(10688,1600),Vector2(16128,1664),Vector2(21568,2240),Vector2(28096,2432)],
	"great":[],
},{
	"title":"維拉諾諸港和雪野國的東邊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":2056192,"z":-991232,
	"line":[Vector2(4288,15296),Vector2(10304,11584),Vector2(15360,7872),Vector2(21888,5056),Vector2(29312,2624)],
	"great":[Vector2(8800,12848)],
},{
	"title":"維拉諾諸港和雪野國的西邊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":1568768,"z":-770048,
	"line":[Vector2(4416,6656),Vector2(9344,6336),Vector2(13696,6912),Vector2(17280,5248),Vector2(22208,4032)],
	"great":[],
},{
	"title":"千瀨連和蘇拉揚聯邦的舊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":3522560,"z":925696,
	"line":[Vector2(3584,3200),Vector2(3840,8448),Vector2(6400,15296),Vector2(7104,20672),Vector2(8640,26688)],
	"great":[],
},{
	"title":"岑國和雪野國的舊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":1064960,"z":-1368064,
	"line":[Vector2(4288,5312),Vector2(4032,10304),Vector2(4544,15168),Vector2(6976,20800),Vector2(7808,24960)],
	"great":[],
},{
	"title":"蒼國和蘇拉揚聯邦的北邊前線",
	"seed":Ring.DEFAULT_SEED,
	"wet":true,
	"x":4210688,"z":-282624,
	"line":[Vector2(2880,25280),Vector2(3776,19776),Vector2(5184,13312),Vector2(5888,8320),Vector2(9664,2240)],
	"great":[],
},{
	"title":"蒼國和蘇拉揚聯邦的南邊前線",
	"seed":Ring.DEFAULT_SEED,
	"wet":true,
	"x":3706880,"z":303104,
	"line":[Vector2(2816,25536),Vector2(8448,21568),Vector2(12864,16832),Vector2(15680,11904),Vector2(18816,5056)],
	"great":[Vector2(16944,9507)],
},{
	"title":"千瀨連和隴國的舊前線",
	"seed":Ring.DEFAULT_SEED,
	"wet":true,
	"x":1511424,"z":966656,
	"line":[Vector2(1600,3904),Vector2(4416,7360),Vector2(8064,12224),Vector2(11648,15616),Vector2(14592,19136)],
	"great":[],
},{
	"title":"蒼國和雪野國的南邊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":2650112,"z":-1056768,
	"line":[Vector2(2304,2688),Vector2(5248,7296),Vector2(9088,13376),Vector2(11968,16896),Vector2(17216,21568)],
	"great":[],
},{
	"title":"蒼國和雪野國的北邊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":2678784,"z":-1228800,
	"line":[Vector2(1984,14848),Vector2(3584,10624),Vector2(6720,7424),Vector2(11584,5120),Vector2(15296,2688)],
	"great":[],
},{
	"title":"維拉諾諸港和蒼國的西邊前線",
	"seed":Ring.DEFAULT_SEED,
	"x":2088960,"z":0,
	"line":[Vector2(4992,5760),Vector2(11072,4928),Vector2(16192,6912),Vector2(21760,7040),Vector2(26944,7296)],
	"great":[],
}]
static var _fields := {}
static var _door := Mutex.new() # Pages and bays ask from several threads.
var title: String
var x: int
var z: int
var line := PackedVector2Array()
var great := PackedVector2Array()
var bounds: Rect2
var wet: bool
var crater: Crater # Of a hydrogen bomb, and its middle.
var zero: Vector2
var _world: Ring
var salt: int # Of every roll. The shader of distant pages makes the same ones.


## Hydrogen bombs, one crater each. What they threw out broke the ground far beyond
## it. No road, pier or deck stands within the reach of the crater itself. Their
## numbers count from BLAST, so that new fronts change nothing here.
const BLAST := 1000
const FAR := 20000. # Metres from the middle to the last broken ground,
const NOTHING := 2500. # and up to where nothing,
const FOOTINGS := 6000. # only footings
const SKELETONS := 12000. # and only skeletons are left. Bare shells beyond.
const LAKE := 22. # Depth of the rain in the middle of a wet one.
const BLASTS := [{
	"title":"維拉諾諸港的氫彈坑",
	"seed":Ring.DEFAULT_SEED,
	"x":2347008,"z":-270336,
	"zero":Vector2(1034,1241), # On the shore. The sea came in through the low side of the rim.
},{
	"title":"蒼國的氫彈坑",
	"seed":Ring.DEFAULT_SEED,
	"wet":true,
	"x":3997696,"z":-229376,
	"zero":Vector2(2461,1788),
}]


class Crater:
	var kind: int
	var x: float
	var z: float
	var radius: float
	var depth: float
	var rim: float
	var reach: float # Metres.
	var turn: float
	var bare: float # Older ones have grown over.
	var id: int
	var level := 0. # Height of the land in the middle of a hydrogen crater,
	var tilt := Vector2.ZERO # and how it falls away.


# What keeps craters away in one plan, in the metres of the plan.
class Site:
	var lines: Array[PackedVector4Array] = []
	var lots: Array[Rect2] = [] # Yards and factories, known to their own plan alone.
	var posts := PackedVector3Array() # Columns and pads, with a radius.
	# Ruined houses of the plan and its hem, by squares of LOT metres.
	var ruins := {}

	func settle(field, origin: Vector2i) -> void:
		var Ruins = load("res://scripts/world/ring/war_ruins.gd")
		for r in Ruins.find(field,Rect2(Vector2(origin),Vector2.ONE*SPAN).grow(60.),origin,self):
			var box := Rect2(r.at,Vector2.ZERO)
			for p in r.corners(): box = box.expand(p)
			var low := Vector2i((box.position/LOT).floor())
			var high := Vector2i((box.end/LOT).floor())
			for j in range(low.y,high.y+1):
				for i in range(low.x,high.x+1):
					if not ruins.has(Vector2i(i,j)): ruins[Vector2i(i,j)] = []
					ruins[Vector2i(i,j)].append(r)

	func housed(p: Vector2, reach: float) -> bool:
		if ruins.is_empty(): return false
		var low := Vector2i(((p-Vector2.ONE*reach)/LOT).floor())
		var high := Vector2i(((p+Vector2.ONE*reach)/LOT).floor())
		for j in range(low.y,high.y+1):
			for i in range(low.x,high.x+1):
				for r in ruins.get(Vector2i(i,j),[]): if r.distance(p)<reach: return true
		return false

	func blocked(p: Vector2, reach: float, heavy: bool) -> bool:
		for i in lines.size():
			var room: float = CLEAR[i]+reach
			for run in lines[i]:
				var a := Vector2(run.x,run.y)
				var d := Vector2(run.z,run.w)-a
				var r := p-a
				if (r-d*clampf(r.dot(d)/maxf(1.,d.length_squared()),0.,1.)).length_squared()<room*room: return true
		# Neighbours cannot see these, so they give way to a crater on the border.
		if Rect2(0,0,SPAN,SPAN).grow(-reach).has_point(p):
			for lot in lots: if lot.grow(reach).has_point(p): return true
		elif heavy: return true
		if heavy:
			for post in posts: if Vector2(post.x,post.y).distance_to(p)<post.z+reach: return true
		return false


# Craters leave roads, piers, yards and columns alone. Lines reach beyond the plan,
# so neighbours agree about every crater on their border.
static func keep_out(volume) -> Site:
	const BAY := 256
	var site := Site.new()
	site.lines = [volume.routes.highways,volume.routes.lanes,volume.trunks.beds(),volume.routes.works.lines]
	for yard in volume.routes.works.yards: site.lots.append(Rect2(yard.cell*BAY,Vector2.ONE*BAY))
	site.lots.append_array(volume.trunks.level_spots())
	for lot in volume.factories.lots: if not lot.deck: site.lots.append(Rect2(lot.cell*BAY,lot.blocks*BAY))
	for corner: Vector2i in volume.posts:
		var size: Vector3 = volume.posts[corner].box.size
		site.posts.append(Vector3(corner.x*BAY,corner.y*BAY,maxf(size.x,size.z)*.71))
	for corner: Vector2i in volume.cores: site.posts.append(Vector3(corner.x*BAY,corner.y*BAY,70.))
	for corner: Vector2i in volume.pads: site.posts.append(Vector3(corner.x*BAY,corner.y*BAY,100.))
	return site


# The front or the blast that reaches this window, if any.
static func reaching(world: Ring, x0: int, z0: int, span: int):
	for n in FRONTS.size()+BLASTS.size():
		var blast := n>=FRONTS.size()
		var data: Dictionary = BLASTS[n-FRONTS.size()] if blast else FRONTS[n]
		if data.seed!=world.world_seed: continue
		var id := BLAST+n-FRONTS.size() if blast else n
		_door.lock()
		if not _fields.has(id): _fields[id] = load("res://scripts/world/ring/battlefield.gd").new(id,world)
		var field = _fields[id]
		_door.unlock()
		if field.bounds.intersects(Rect2(Ring.along(x0-field.x),z0-field.z,span,span)): return field
	return null


func _init(n: int, world: Ring = null) -> void:
	var data: Dictionary = BLASTS[n-BLAST] if n>=BLAST else FRONTS[n]
	title = data.title
	x = data.x
	z = data.z
	wet = data.get("wet",false)
	salt = data.seed*31+n*7919
	if n>=BLAST:
		zero = data.zero
		_world = world if world else Ring.new(data.seed)
		crater = _make(HYDROGEN,zero.x,zero.y,0,0)
		crater.rim = 20.
		crater.bare = .5
		crater.level = land(zero)
		const WIDE := 1024.
		crater.tilt = Vector2(land(zero+Vector2(WIDE,0))-land(zero-Vector2(WIDE,0)),land(zero+Vector2(0,WIDE))-land(zero-Vector2(0,WIDE)))/(2.*WIDE)
		bounds = Rect2(zero,Vector2.ZERO).grow(FAR+500.)
		return
	line = PackedVector2Array(data.line)
	great = PackedVector2Array(data.great)
	bounds = Rect2(line[0],Vector2.ZERO)
	for p in line: bounds = bounds.expand(p)
	bounds = bounds.grow(OUTER+500.)


# The land at a place of the field, before the war.
func land(p: Vector2) -> float: return _world.ground_at(Ring.along(x+roundi(p.x)),z+roundi(p.y))


## Metres from the middle of the hydrogen bomb.
func blown(px: float, pz: float) -> float: return zero.distance_to(Vector2(px,pz))


## Its crater at any place of the world, for ground drawn too coarsely for press():
## metres above the old land, and the level of its lake or NAN.
static func sunken(world: Ring, x0: int, z0: int) -> Vector2:
	for n in BLASTS.size():
		var data: Dictionary = BLASTS[n]
		if data.seed!=world.world_seed: continue
		var p := Vector2(Ring.along(x0-data.x),z0-data.z)
		if absf(p.y-data.zero.y)>2700. or absf(p.x-data.zero.x)>2700.: continue
		var field = reaching(world,x0,z0,1)
		var low := PackedFloat32Array([0.])
		_press(field.crater,Vector2i(p),1,1,low,PackedFloat32Array([0.]),PackedFloat32Array([0.]),PackedFloat32Array([0.]))
		var level: float = field.lake()
		return Vector2(low[0],level if p.distance_to(field.zero)<field.shore((p-field.zero).angle()) else NAN)
	return Vector2(0.,NAN)


## Level of the lake in it, or NAN.
func lake() -> float: return crater.level-crater.depth+LAKE if crater and wet else NAN


## Way from its middle to the shore of the lake.
func shore(turn: float) -> float:
	var low := 0.
	var high := 1.
	for n in 14:
		var t := (low+high)*.5
		if _bowl(crater,t,crater.rim)<LAKE-crater.depth: low = t
		else: high = t
	return low*crater.radius*_round(crater,turn)


# Metres of this field from local metres of a plan.
func shift(world_x: int, world_z: int) -> Vector2i:
	return Vector2i(Ring.along(world_x-x),world_z-z)


# How fierce the fighting was, from 0 to 1.
func heat(px: float, pz: float) -> float:
	var p := Vector2(px,pz)
	if crater: # What fell back from the sky, thinner with every kilometre.
		var d := zero.distance_to(p)
		if d>FAR: return 0.
		d += 900.*sin(px*.00061+1.7*sin(pz*.00043))*smoothstep(3000.,9000.,d)
		return .42*(1.-smoothstep(2200.,6000.,d))+.13*(1.-smoothstep(4000.,12500.,d))+.05*(1.-smoothstep(12000.,FAR-2000.,d)) # Short of the freight line.
	var best := INF
	for i in range(1,line.size()):
		var a := line[i-1]
		var d := line[i]-a
		best = minf(best,(p-a-d*clampf((p-a).dot(d)/d.length_squared(),0.,1.)).length_squared())
	var away := sqrt(best)
	if away>OUTER+500.: return 0.
	away += 330.*sin(px*.0021+1.7*sin(pz*.0013))+170.*sin(pz*.0057+px*.0031)
	var t := 1.-smoothstep(CORE,OUTER,away)
	return t*t


func _roll(i: int, j: int, k: int) -> int:
	var h := (i*73856093 ^ j*19349663 ^ k*83492791 ^ salt) & 0xffffffff
	h = ((h ^ (h>>16))*0x45d9f3b) & 0xffffffff
	h = ((h ^ (h>>16))*0x45d9f3b) & 0xffffffff
	return h ^ (h>>16)


func _part(i: int, j: int, k: int) -> float: return _roll(i,j,k)/4294967296.


func _make(kind: int, px: float, pz: float, i: int, j: int) -> Crater:
	var c := Crater.new()
	c.kind = kind
	c.x = px
	c.z = pz
	var size := _part(i,j,kind*16+4)
	c.radius = lerpf(RADIUS[kind].x,RADIUS[kind].y,size)
	c.depth = lerpf(DEPTH[kind].x,DEPTH[kind].y,lerpf(size,_part(i,j,kind*16+5),.5))
	c.rim = c.radius*RIM
	c.reach = c.radius*REACH[kind]
	c.turn = _part(i,j,kind*16+6)*TAU
	c.bare = lerpf(.45,1.,_part(i,j,kind*16+7))
	c.id = _roll(i,j,kind*16+8)
	return c


# Craters that touch a rectangle of field metres, in the order they fell: small
# ones lie on top. `origin` is the corner of the plan that `site` belongs to.
func craters(area: Rect2, origin: Vector2i, site: Site, first := SHELL) -> Array[Crater]:
	var found: Array[Crater] = []
	if crater and area.grow(crater.reach).has_point(zero): found.append(crater)
	for n in great.size():
		var c := _make(GREAT,great[n].x,great[n].y,n,0)
		if area.grow(c.reach).has_point(great[n]): found.append(c)
	for kind in range(BUSTER if crater else NUKE,first-1,-1):
		var side: float = CELL[kind]
		var room: float = RADIUS[kind].y*REACH[kind]
		var low := ((area.position-Vector2.ONE*room)/side).floor()
		var high := ((area.end+Vector2.ONE*room)/side).floor()
		var row: Array[Crater] = []
		for j in range(int(low.y),int(high.y)+1):
			for i in range(int(low.x),int(high.x)+1):
				var chance := _part(i,j,kind*16+1)
				if chance>=SHARE[kind]: continue
				var px := (i+_part(i,j,kind*16+2))*side
				var pz := (j+_part(i,j,kind*16+3))*side
				if kind==SHELL: # Too small to fall between two points.
					px = roundf(px/STEP)*STEP
					pz = roundf(pz/STEP)*STEP
				if chance>=SHARE[kind]*heat(px,pz): continue
				if crater and zero.distance_to(Vector2(px,pz))<crater.radius*1.12: continue
				var c := _make(kind,px,pz,i,j)
				if not area.grow(c.reach).has_point(Vector2(px,pz)): continue
				# A second bomb of this size never falls into the largest crater.
				if kind==NUKE and Array(great).any(func(g: Vector2) -> bool: return g.distance_to(Vector2(px,pz))<700.): continue
				# What fell into the mud at the bottom of a lake has silted up.
				if wet and kind<NUKE and _sunk(found,px,pz): continue
				var spot := Vector2(px-origin.x,pz-origin.y)
				if site.blocked(spot,c.reach,kind>=BUSTER): continue
				# Houses hide what fell on them, the walls show it instead.
				if kind<=BUSTER and site.housed(spot,c.radius*1.25): continue
				row.append(c)
		row.sort_custom(func(a: Crater,b: Crater) -> bool: return a.id<b.id)
		found.append_array(row)
	return found


static func _sunk(found: Array[Crater], px: float, pz: float) -> bool:
	for c in found:
		if c.kind<NUKE: return false
		if Vector2(c.x-px,c.z-pz).length()<c.radius*.5: return true
	return false


## Press craters in the order of craters() into one grid, see _press().
static func press(row: Array[Crater], at: Vector2i, step: int, wide: int, low: PackedFloat32Array, bare: PackedFloat32Array, silt: PackedFloat32Array) -> void:
	var under: PackedFloat32Array
	var kind := -1
	for c in row:
		if c.kind!=kind: under = low.duplicate()
		kind = c.kind
		_press(c,at,step,wide,low,under,bare,silt)


# No crater is quite round.
static func _round(c: Crater, a: float) -> float: return 1.+.045*sin(3.*a+c.turn)+.03*sin(5.*a-2.*c.turn)+.015*sin(11.*a+3.*c.turn)


# Way up the side of a crater, from the edge of its floor of settled soil.
static func _slope(c: Crater, t: float) -> float:
	var flat := .2 if c.kind>=NUKE else .06
	return maxf(0.,(t-flat)/(1.-flat))


static func _bowl(c: Crater, t: float, rim: float) -> float:
	var s := _slope(c,t)
	return -c.depth+(c.depth+rim)*s*s*(1.6-.6*s*s)


# One crater in a grid of `wide` columns. `low` holds metres above the
# old surface, `under` the same before any crater of this size, `bare` the share of open soil, `silt` what was washed in.
static func _press(c: Crater, at: Vector2i, step: int, wide: int, low: PackedFloat32Array, under: PackedFloat32Array, bare: PackedFloat32Array, silt: PackedFloat32Array) -> void:
	var tall := low.size()/wide
	var i0 := maxi(0,ceili((c.x-c.reach-at.x)/step))
	var i1 := mini(wide-1,floori((c.x+c.reach-at.x)/step))
	var j0 := maxi(0,ceili((c.z-c.reach-at.y)/step))
	var j1 := mini(tall-1,floori((c.z+c.reach-at.y)/step))
	var end: float = REACH[c.kind]
	var rough := c.kind>=BOMB
	for j in range(j0,j1+1):
		var dz := at.y+j*step-c.z
		for i in range(i0,i1+1):
			var dx := at.x+i*step-c.x
			var t := sqrt(dx*dx+dz*dz)/c.radius
			var ray := 1.
			if rough:
				var a := atan2(dz,dx)
				t /= _round(c,a)
				ray = .62+.38*sin(7.*a+c.turn)*sin(17.*a-c.turn)
			if t>=end: continue
			var n := j*wide+i
			var y: float
			var soil: float
			var rim := c.rim
			var lift := 0.
			if c.kind==HYDROGEN: # The bowl is level whatever the land was. Waves took the rim below the sea.
				lift = c.tilt.x*dx+c.tilt.y*dz
				rim *= smoothstep(-2.,6.,c.level+lift)
				var sea := 1.-smoothstep(-2.,2.,c.level+lift) # Where the bay opens it keeps no bar.
				lift *= -(1.-smoothstep(lerpf(.8,.5,sea),lerpf(1.5,1.,sea),t))
			if t<1.:
				var s := _slope(c,t)
				y = _bowl(c,t,rim)
				soil = c.bare*(.45+.55*s)
				silt[n] = maxf(silt[n],1.-smoothstep(.1,.55,t))
			else:
				var q := (end-t)/(end-1.)
				y = rim*q*q
				soil = c.bare*q*lerpf(ray,1.,q)
			# A new crater wipes out its equals, never the bowl of a larger one.
			if c.kind==HYDROGEN: # Its sides slid down in steps, and the soil flew out in rays.
				if t>.62 and t<1.15:
					var a := atan2(dz,dx)
					var torn := clampf(.55+.9*sin(4.*a+c.turn)*sin(9.*a-2.*c.turn+t*9.),0.,1.)*rim/c.rim
					y += 2.6*torn*sin(t*58.+2.4*sin(3.*a+c.turn)+1.3*sin(8.*a))*smoothstep(.62,.72,t)*(1.-smoothstep(.96,1.15,t))
				elif t>=1.15: y += rim*.7*(ray-.62)*smoothstep(1.15,1.45,t)*(1.-smoothstep(1.6,end,t))
			y += lift
			var hold := 1.-smoothstep(.75,1.2,t)
			low[n] = lerpf(low[n],under[n],hold)+y
			bare[n] = maxf(bare[n]*(1.-hold*.7),soil)


# Churned ground between the craters, in metres, on the grid of press().
func furrows(at: Vector2i, step: int, wide: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(wide*wide)
	for layer: Vector2 in [Vector2(17,.75),Vector2(6,.42)]:
		var side := int(layer.x)
		var first := Vector2i(floori(float(at.x)/side),floori(float(at.y)/side))
		var cells := (wide-1)*step/side+3
		var knots := PackedFloat32Array()
		for j in cells: for i in cells: knots.append((_part(first.x+i,first.y+j,920+side)-.5)*layer.y)
		var along := PackedInt32Array() # The same steps serve both ways.
		var ease := PackedFloat32Array()
		var down := PackedInt32Array()
		var fall := PackedFloat32Array()
		for i in wide:
			var u := float(at.x+i*step)/side-first.x
			along.append(int(u))
			ease.append(smoothstep(0.,1.,u-int(u)))
			var v := float(at.y+i*step)/side-first.y
			down.append(int(v))
			fall.append(smoothstep(0.,1.,v-int(v)))
		for j in wide:
			var row := down[j]*cells
			var f := fall[j]
			for i in wide:
				var k := row+along[i]
				var e := ease[i]
				out[j*wide+i] += lerpf(lerpf(knots[k],knots[k+1],e),lerpf(knots[k+cells],knots[k+cells+1],e),f)
	return out


# Does a tree at this place still stand?
func spared(px: float, pz: float) -> bool:
	var h := heat(px,pz)
	if crater and blown(px,pz)<crater.radius*1.25: return _part(floori(px),floori(pz),901)>.95
	return h<=0. or _part(floori(px),floori(pz),901)>minf(.8,h*2.)


# Rain gathers in the craters and washes soil into them, so plants came back there
# first: a bush in a shell hole, a small wood in the largest bowl. Returns plan X,
# plan Z, height and kind. `trees` for those that distant pages draw too.
func regrowth(area: Rect2, origin: Vector2i, site: Site, trees: bool) -> PackedVector4Array:
	const TREES := [0.,.6,3.4,16.,170.]
	const BUSHES := [.6,4.6,14.,55.,700.]
	var found := PackedVector4Array()
	var shift := Vector2(origin)
	for c in craters(area,origin,site,BOMB if trees else SHELL):
		if c.kind==HYDROGEN: continue # As open as the land around it.
		var count: float = (TREES if trees else BUSHES)[c.kind]
		var base := 1000 if trees else 5000
		for n in ceili(count):
			var at := Vector2i(c.id,n)
			if _part(at.x,at.y,base)>=count/ceilf(count): continue
			# Most of them low in the bowl, a few up on the rim.
			var t := 1.08*pow(_part(at.x,at.y,base+1),.72)
			if wet and c.kind>=NUKE: t = lerpf(.6,1.08,t/1.08) # Round the lake.
			var p := Vector2(c.x,c.z)+Vector2.from_angle(_part(at.x,at.y,base+2)*TAU)*t*c.radius
			if not area.has_point(p): continue
			var roll := _part(at.x,at.y,base+3)
			var kind := int(_part(at.x,at.y,base+4)>=.62)
			var high: float
			if trees: high = lerpf(2.6,[0.,4.2,6.5,8.5,10.][c.kind],roll*roll)*lerpf(1.,.6,minf(t,1.))
			else: high = lerpf(.55,1.9 if c.kind>SHELL else 1.1,roll*roll)*lerpf(1.15,.75,minf(t,1.))
			found.append(Vector4(p.x-shift.x,p.y-shift.y,high,kind))
	# Loose ones between the craters.
	var side := 38. if trees else 7.5
	var low := (area.position/side).floor()
	var high := (area.end/side).floor()
	var base := 1010 if trees else 5010
	for j in range(int(low.y),int(high.y)+1):
		for i in range(int(low.x),int(high.x)+1):
			var p := Vector2(i+_part(i,j,base),j+_part(i,j,base+1))*side
			if not area.has_point(p): continue
			# In drifts, with open ground between them.
			var drift := .5+.5*sin(p.x*.043+1.9*sin(p.y*.027))*sin(p.y*.051+1.3*sin(p.x*.019))
			if _part(i,j,base+2)>=drift*(.55 if trees else .7)*smoothstep(0.,.12,heat(p.x,p.y)): continue
			if crater:
				var t := p.distance_to(zero)/crater.radius
				if wet and t<.7 and t*crater.radius<shore((p-zero).angle())+3.: continue
				# A belt of trees round the bottom, open slopes and a bare rim above it.
				if trees and _part(i,j,base+5)<smoothstep(.62,.74,t)*(1.-smoothstep(1.1,1.7,t))*.85: continue
			if site.blocked(p-shift,1.5 if trees else .5,trees) or site.housed(p-shift,2.5 if trees else .2): continue
			var roll := _part(i,j,base+3)
			found.append(Vector4(p.x-shift.x,p.y-shift.y,lerpf(2.4,5.5,roll*roll) if trees else lerpf(.4,1.3,roll*roll),int(_part(i,j,base+4)>=.45)))
	return found


# Dead trunks: field X, height, field Z.
func snags(area: Rect2) -> PackedVector3Array:
	const SIDE := 34.
	var found := PackedVector3Array()
	var low := (area.position/SIDE).floor()
	var high := (area.end/SIDE).floor()
	for j in range(int(low.y),int(high.y)+1):
		for i in range(int(low.x),int(high.x)+1):
			var p := Vector2(i+_part(i,j,911),j+_part(i,j,912))*SIDE
			if not area.has_point(p): continue
			var h := heat(p.x,p.y)
			if _part(i,j,913)>=.13*smoothstep(.02,.3,h): continue
			found.append(Vector3(p.x,lerpf(1.6,7.5,pow(_part(i,j,914),1.6)),p.y))
	return found
