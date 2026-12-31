extends RefCounted
## Parks that lie in a soil trough. A site is written in bays of the world, so
## every 4,096 m plan that shows it reads the same drawing. Positions are
## metres from `corner`, heights are metres above the pavement around it.
const BAY := 256
const DEPTH := 14 # From the pavement to the floor of a trough.
const RIGHT := Vector2i.RIGHT
const LEFT := Vector2i.LEFT
const DOWN := Vector2i.DOWN
const UP := Vector2i.UP
## What stands across the rim. Beside CITY the lawn meets the pavement, beside
## LAWN the older lawn of a flat deck or the park of the next plan.
enum { CITY, WORKS, CUT, LAWN }
# Kinds of flora.gd with their shares: the wood, the open lawn, the shore.
const MONSOON := {"wood":{5:.62,0:.2,6:.13,3:.05},"open":{5:.45,0:.4,4:.15},"shore":{6:.42,0:.3,5:.28},
	"tall":{0:15.,5:16.,6:11.,3:9.,4:12.}}
const LIST := [
	{
		"name":"七十二號公園", # Beside automated factory 72.
		"seed":114514,"level":1536,"corner":Vector2i(-384,224),
		"cells":[[2,9,14],[3,10,14],[4,10,14],[5,10,12]], # Column, first and last row.
		"rim":{ # Everything that is not listed is a CUT plate.
			CITY:[[2,9,LEFT],[2,10,LEFT],[2,11,LEFT],[2,12,LEFT],[2,13,LEFT],[2,14,LEFT],[2,9,UP],[5,10,RIGHT]],
			WORKS:[[2,9,RIGHT],[3,10,UP],[4,10,UP],[5,10,UP]]},
		# Corners that the road along the outer edge of the storey crosses: bay, both
		# ends of the cut and its inward normal.
		"shelves":[[4,14,Vector2(1280,3748),Vector2(1180,3840),Vector2(-.67703,-.73595)],[5,12,Vector2(1536,3244),Vector2(1480,3328),Vector2(-.83205,-.5547)]],
		"cores":[Vector2(512,2560),Vector2(1536,2560)],
		"doors":[[Vector2(512,2560),Vector2(.70710678,.70710678)]], # Core exits on this storey.
		"hills":.62,"woods":.02,"flora":MONSOON,
		"lake":{"at":Vector2(985,2975),"r":92.,"level":-6.,"depth":5.5,"lobes":[Vector3(1085,3040,70),Vector3(900,3050,56)],"isle":Vector3(1010,3000,17)},
		"flows":[
			{"name":"主溪","core":1,"still":false,"via":[[5,10],[5,11],[4,11],[3,11]],"half":4.6,"levels":Vector2(-2.6,-5.95),"weirs":3},
			{"name":"西溪","core":0,"still":true,"via":[[2,9],[2,10],[2,11],[3,11]],"half":2.2,"levels":Vector2(-2.4,-5.95),"weirs":2},
			{"name":"出水溪","out":Vector2(1010,3752),"via":[[3,12],[3,13],[3,14]],"half":3.6,"levels":Vector2(-6.05,-7.6),"weirs":1}],
		"roads":[[Vector2(512,3200),Vector2(1536,2688)]],
		"places":[
			{"kind":"plaza","at":Vector2(566,2944),"clear":48.},{"kind":"pavilion","at":Vector2(1225,2800),"clear":16.},
			{"kind":"dock","at":Vector2(858,2962),"clear":14.},{"kind":"play","at":Vector2(680,3330),"clear":26.},
			{"kind":"drain","at":Vector2(1010,3752),"way":Vector2(1036,3746),"clear":20.},{"kind":"pump","at":Vector2(1470,2625),"way":Vector2(1432,2652),"clear":20.},
			{"kind":"toilet","at":Vector2(640,2870),"clear":16.},{"kind":"lookout","at":Vector2(1330,3250),"clear":14.},
			{"kind":"stage","at":Vector2(1190,3420),"clear":30.},{"kind":"pavilion","at":Vector2(1420,2960),"clear":12.},
			{"kind":"garden","at":Vector2(840,2660),"clear":26.},{"kind":"lookout","at":Vector2(1130,2690),"clear":10.}],
	},
]
static var _cells: Dictionary[Vector3i,int] = {} # World bay and storey to the site.
static var _ready := _index()
static var _drawn: Array[Dictionary] = [] # By park_survey.gd, after those of the list.
static var _known := {}
static var _lock := Mutex.new()


static func _index() -> bool:
	for i in LIST.size():
		var corner: Vector2i = LIST[i].corner
		for run: Array in LIST[i].cells:
			for z in range(run[1],run[2]+1): _cells[Vector3i(corner.x+run[0],LIST[i].level,corner.y+z)] = i
	return true


## The drawing of a site.
static func of(i: int) -> Dictionary:
	if i<LIST.size(): return LIST[i]
	_lock.lock()
	var site := _drawn[i-LIST.size()]
	_lock.unlock()
	return site


## A number for a site, the same one whenever its plan is opened again.
static func register(site: Dictionary) -> int:
	var key := [site.seed,site.corner,site.level,site.bays[0]]
	_lock.lock()
	if not _known.has(key):
		_known[key] = LIST.size()+_drawn.size()
		_drawn.append(site)
	var i: int = _known[key]
	_lock.unlock()
	return i


## Where something crosses the joint of two bays.
static func port(salt: int, a: Vector2i, b: Vector2i) -> Vector2:
	var first := a if a<b else b
	var t := .5+.44*((hash(Vector4i(salt,31,first.x*2+absi(b.x-a.x),first.y))&0xffffff)/16777216.-.5)
	var high := a.max(b)
	return Vector2(high.x,first.y+t)*BAY if a.x!=b.x else Vector2(first.x+t,high.y)*BAY


## World bay at the origin of a plan.
static func low(volume) -> Vector2i:
	return Vector2i((volume.x>>8)-(volume.SIDE>>1),(volume.z>>8)-(volume.SIDE>>1))


## Site under a deck of a plan, or -1.
static func at(volume, key: Vector3i) -> int:
	var i := listed(volume,key)
	return i if i>=0 else volume.parks.get(key,-1)


## The same for the list alone.
static func listed(volume, key: Vector3i) -> int:
	var origin := low(volume)
	var i: int = _cells.get(Vector3i(origin.x+key.x,key.y,origin.y+key.z),-1)
	return i if i>=0 and volume.data.world_seed==LIST[i].seed else -1


## The same bay in the drawing of its site.
static func cell(volume, key: Vector3i, site: int) -> Vector2i:
	return low(volume)+Vector2i(key.x,key.z)-of(site).corner


## Whether the soil of a park covers the head of a column.
static func buries(volume, corner: Vector2i, y: int) -> bool:
	for d: Vector2i in [Vector2i.ZERO,LEFT,UP,LEFT+UP]:
		if at(volume,Vector3i(corner.x+d.x,y,corner.y+d.y))>=0: return true
	return false
