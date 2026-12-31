extends RefCounted
## The ground, water, ways and trees of one park in a soil trough. Everything
## is a function of the place in the site, so a joint between two bays has the
## same height from either side and the order of loading never shows.
const Site := preload("res://scripts/world/ring/park_site.gd")
const Wounds := preload("res://scripts/world/ring/park_wounds.gd")
const BAY := 256.
const FAR := 1000.
const CELL := 8. # Metres between the places a way can turn.
const RUN := 2. # Metres between the points of a stream or way.
const RIM := 100. # Nothing about the rim matters further in.
const STRIP := 3. # Least pavement along the rim.
const BANK := 160. # Nor about a stream or the lake further out.
const COLLAR := 76. # Paved ring around a core.
const PAVED := -9. # Instead of a wood, where the deck is whole.
const FALL := 12. # The pump wall stands this far outside the collar.
enum { PATH, ROAD }

class Border:
	var cell: Vector2i
	var dir: Vector2i
	var kind: int
	var wall: float # 1 a retaining wall, 0 a bank of grass.
	var a: Vector2
	var along: Vector2 # Unit from `a`.
	var inward: Vector2
	var long: float
	var shelf := false # Cuts off a corner for the road along the outer edge.
	var deep := 1. # Share of the pavement it may keep, less in a narrow park.
	var line := 0 # Sides in one straight line share a number.

	func is_gate() -> bool: return kind==Site.CITY


class Stream:
	var name: String
	var half: float
	var p: PackedVector2Array
	var level: PackedFloat32Array
	var width: PackedFloat32Array
	var weirs := PackedFloat32Array() # Distance from the source.
	var curve := Curve2D.new()
	var bounds: Rect2
	var core := -1
	var outlet := false # Leaves a lake.
	var arrives := true # Ends in one.


class Way:
	var p: PackedVector2Array
	var y: PackedFloat32Array
	var kind: int
	var half: float
	var spans: Array[Vector2i] = [] # First and last point of every bridge.


class Pump:
	var core: Vector2
	var dir: Vector2


class Place:
	var kind: String
	var at: Vector2
	var clear: float
	var y := 0.
	var way: Vector2
	var turn := 0.


class Gate:
	var at: Vector2
	var dir: Vector2
	var plain := false # Only a path across a lawn.
	var foot: Vector2 # Where its way begins, inside.
	var street: Vector2 # Its place on the rim.


# A piece of the ordinary deck that nobody dug out.
class Plate:
	var at: Vector2
	var half: Vector2
	var turn: float
	var reach: float
	var inside := false # Has no contact with the rim.

	func to(p: Vector2) -> float:
		var q := (p-at).rotated(-turn).abs()-half+Vector2.ONE*5.
		return q.max(Vector2.ZERO).length()+minf(maxf(q.x,q.y),0.)-5.


# What a worker needs of the surroundings, and the results of one point.
class Local:
	var sides: Array[Border] = []
	var streams: Array[Stream] = []
	var far := PackedFloat32Array() # To every side, for the last point.
	# The sides once more without their objects, as every point asks for them.
	var _starts := PackedVector2Array()
	var _alongs := PackedVector2Array()
	var _inwards := PackedVector2Array()
	var _longs := PackedFloat64Array()
	var _shelves := PackedByteArray()
	var plates: Array[Plate] = []
	var open := PackedVector3Array()
	var gates: Array[Gate] = []
	var lake := false
	var rim := 0. # To the next deck.
	var d := 0. # To the edge of the soil, negative on the pavement.
	var wall := 0.
	var core := 0. # To the nearest collar.
	var wet := 0. # To the nearest water, negative inside.
	var water := NAN
	var lake_sd := 0.

	func _lay_sides() -> void:
		far.resize(sides.size())
		for s in sides:
			_starts.append(s.a)
			_alongs.append(s.along)
			_inwards.append(s.inward)
			_longs.append(s.long)
			_shelves.append(int(s.shelf))


## Finished ground of a bay, two metres apart, with one row beyond its edges.
class Ground:
	const N := 131
	var cell: Vector2i
	var h := PackedFloat32Array()
	var d := PackedFloat32Array()
	var wall := PackedFloat32Array()
	var core := PackedFloat32Array()
	var wet := PackedFloat32Array()
	var lake := PackedFloat32Array()
	var path := PackedFloat32Array() # Distance to the edge of a path.
	var road := PackedFloat32Array()
	var paving: Dictionary # These three once the bay is about to be shown.
	var grove: Array[PackedFloat32Array]
	var stands: Array[Vector4]
	var whole := false
	var mask: Image # One texel per metre: path, road, water, wood.

	func read(f: PackedFloat32Array, p: Vector2) -> float:
		var u := clampf((p.x-cell.x*256.)*.5+1.,0.,N-1.001)
		var v := clampf((p.y-cell.y*256.)*.5+1.,0.,N-1.001)
		var i := int(u)
		var k := int(v)*N+i
		u -= i
		v -= int(v)
		return lerpf(lerpf(f[k],f[k+1],u),lerpf(f[k+N],f[k+N+1],u),v)

	func height(p: Vector2) -> float: return read(h,p)


# Slopes, water and the rim make a step dearer, a trodden step cheaper.
class Walk extends AStar2D:
	var at: PackedVector2Array
	var h: PackedFloat32Array
	var tax: PackedFloat32Array
	var trodden: PackedFloat32Array
	var steep := 9.

	func _compute_cost(a: int, b: int) -> float:
		var run := at[a].distance_to(at[b])
		var grade := (h[a]-h[b])/run*steep
		return run*maxf(.2,1.+grade*grade+tax[b])*trodden[b]

	func _estimate_cost(a: int, b: int) -> float:
		return at[a].distance_to(at[b])*.4


const KEPT := 24 # Plans in memory, the ones asked for last. Bays hold on to their own.
static var _plans: Dictionary[int,RefCounted] = {}
static var _making: Dictionary[int,Mutex] = {}
static var _gate := Mutex.new()
static var _tasks: Dictionary[Vector3i,int] = {} # Of the main thread, by site and bay.
static var _leaving := false
var _lock := Mutex.new()
var site: Dictionary
var wounds: Dictionary[Vector2i,Array] = {} # By bay, see park_wounds.gd.
var index: int
var salt: int
var cells: Dictionary[Vector2i,bool] = {}
var sides: Array[Border] = []
var gates: Array[Gate] = []
var plates: Array[Plate] = []
var _open := PackedVector3Array() # Places that keep their soil, with a radius.
var streams: Array[Stream] = []
var pumps: Array[Pump] = []
var posts: Array[Vector4] = [] # Box of every pump beside a path: place, height and turn.
var ways: Array[Way] = []
var _worn := {} # Points of finished ways by squares of 16 m: place, height, half width.
var places: Array[Place] = []
var knolls: Array[Dictionary] = []
var _rises := PackedVector2Array() # The knolls again, for the points of the ground.
var _turns := PackedFloat64Array()
var _scales := PackedVector2Array()
var _tops := PackedFloat64Array()
var _reaches := PackedFloat64Array()
var _cores := PackedVector2Array()
var pads: Array[Vector4] = [] # Middle, radius and height.
var area: Rect2
var level: float # Of the lake.
var _share := 1. # Of the pavement that would like to stay.
var lost := 0 # Ways that found no route.
var spent := 0 # Milliseconds.
var _noise := {}
var _lobes: PackedVector3Array
var _isle: Vector3
var _locals: Dictionary[Vector2i,Local] = {}
var _grounds: Dictionary[Vector2i,Ground] = {}
var _shaping: Dictionary[Vector2i,Mutex] = {}
var _beside := {}
var _n230: FastNoiseLite
var _n92: FastNoiseLite
var _n34: FastNoiseLite
var _n75: FastNoiseLite
var _n80: FastNoiseLite
var _n50: FastNoiseLite
var _shore70: FastNoiseLite
var _shore24: FastNoiseLite
var _isle14: FastNoiseLite
var _wood150: FastNoiseLite
var _wood48: FastNoiseLite
var _edge150: FastNoiseLite
var _edge38: FastNoiseLite
var _wall130: FastNoiseLite


## Shared by the bays around the traveller and the distant pages. The first
## one to ask makes the plan, on its own thread, and only those who need the
## same one wait for it.
static func of(i: int) -> RefCounted:
	return _made(i,i)


## The park before anything around it fell.
static func whole(i: int) -> RefCounted:
	return _made(i,-1-i) if Site.of(i).has("wounds") else of(i)


static func _made(site_id: int, i: int) -> RefCounted:
	_gate.lock()
	var plan: RefCounted = _plans.get(i)
	if plan and _plans.size()>=KEPT:
		_plans.erase(i)
		_plans[i] = plan
	var making: Mutex = _making.get_or_add(i,Mutex.new())
	_gate.unlock()
	if plan: return plan
	making.lock()
	_gate.lock()
	plan = _plans.get(i)
	_gate.unlock()
	if not plan:
		plan = load("res://scripts/world/ring/park_plan.gd").new(site_id,i<0)
		_gate.lock()
		_plans[i] = plan
		if _plans.size()>KEPT: _plans.erase(_plans.keys()[0])
		_gate.unlock()
	making.unlock()
	return plan


## Whether the parks on all storeys of a bay can be shown at once. Workers take
## up what is missing, so whoever asks tries again later, unless it only looks.
## Main thread only.
static func ready(volume, at: Vector2i, urgent := false, look := false) -> bool:
	for name in _tasks.keys():
		if not WorkerThreadPool.is_task_completed(_tasks[name]): continue
		WorkerThreadPool.wait_for_task_completion(_tasks[name])
		_tasks.erase(name)
	var all := true
	for y: int in volume.cell_at(at.x,at.y).floors:
		var key := Vector3i(at.x,y,at.y)
		var i := Site.at(volume,key)
		if i>=0 and not _bay_ready(i,Site.cell(volume,key,i),urgent,look): all = false
	return all


## The same for several bays, which are then worked out side by side.
static func all_ready(volume, keys: Array, urgent := false) -> bool:
	var all := true
	for key: Vector3i in keys: if not ready(volume,Vector2i(key.x,key.z),urgent): all = false
	return all


static func _bay_ready(i: int, c: Vector2i, urgent: bool, look: bool) -> bool:
	_gate.lock()
	var known := _plans.has(i)
	_gate.unlock()
	# The plan first, by one worker, then every bay by its own.
	var name := Vector3i(i,c.x,c.y) if known else Vector3i(i,1<<20,0)
	if known:
		var plan := of(i)
		plan._lock.lock()
		var g: Ground = plan._grounds.get(c)
		var whole := g!=null and g.whole
		plan._lock.unlock()
		if whole: return true
	if not look and not _tasks.has(name):
		_tasks[name] = WorkerThreadPool.add_task(func() -> void:
			if _leaving: return
			var plan := of(i)
			if known: plan.finished(c),urgent,"Park")
	return false


## Waits for the workers, when the game ends.
static func leave_all() -> void:
	_leaving = true
	for id in _tasks.values(): WorkerThreadPool.wait_for_task_completion(id)
	_tasks.clear()
	_leaving = false


## Height to stand on a deck, which in a park is its soil or the way over it.
## NAN on the water.
static func floor_at(volume, key: Vector3i, p: Vector3) -> float:
	var i := Site.at(volume,key)
	if i<0: return key.y
	var plan := of(i)
	var cell := Site.cell(volume,key,i)
	var at := Vector2(p.x-key.x*BAY,p.z-key.z*BAY)+Vector2(cell)*BAY
	var g: Ground = plan.ground(cell)
	for w: Dictionary in plan.wounds.get(cell,[]): if Wounds.share(w,at)<.35: return NAN
	if g.read(g.core,at)>1. and g.read(g.d,at)<-1.: return key.y
	if g.read(g.wet,at)<1. or g.read(g.core,at)<1. or g.read(g.d,at)<1.: return NAN
	return key.y+g.height(at)


static func forget() -> void:
	_gate.lock()
	_plans.clear()
	_gate.unlock()


func _init(i: int, unhurt := false) -> void:
	var start := Time.get_ticks_msec()
	index = i
	site = Site.of(i)
	salt = site.get("salt",hash(Vector3i(site.seed,site.level,711)))
	for run: Array in site.cells:
		for z in range(run[1],run[2]+1): cells[Vector2i(run[0],z)] = true
	if not unhurt: for w: Dictionary in site.get("wounds",[]): wounds.get_or_add(w.cell,[]).append(w)
	for c in cells:
		var box := Rect2(Vector2(c)*BAY,Vector2.ONE*BAY)
		area = area.merge(box) if area.has_area() else box
	for core: Vector2 in site.cores: _cores.append(core)
	_open_noise()
	level = -6.
	if site.has("lake"):
		level = site.lake.level
		_lobes = PackedVector3Array([Vector3(site.lake.at.x,site.lake.at.y,site.lake.r)])
		for lobe: Vector3 in site.lake.lobes: _lobes.append(lobe)
		_isle = site.lake.isle
	for flow: Dictionary in site.flows: _flow(flow)
	for share: float in [1.,.5,0.]:
		_share = share
		_lay_out()
		if lost==0: break # Else the pavement parts the soil, and less of it stays.
	_settle_posts()
	spent = Time.get_ticks_msec()-start


# Everything that depends on how much of the deck stays.
func _lay_out() -> void:
	for list: Array in [sides,gates,plates,ways,places,knolls,pads]: list.clear()
	for list in [_rises,_turns,_scales,_tops,_reaches]: list.clear()
	_open.clear()
	_locals.clear()
	_worn.clear()
	_beside.clear()
	lost = 0
	_survey()
	_leave()
	for c in cells: _locals[c] = _around(c)
	for gate in gates: _enter(gate)
	_raise()
	_settle_places()
	_ways()


func _open_noise() -> void:
	_n230 = noise(230.,1)
	_n92 = noise(92.,2)
	_n34 = noise(34.,3)
	_n75 = noise(75.,9)
	_n80 = noise(80.,10)
	_n50 = noise(50.,11)
	_shore70 = noise(70.,301)
	_shore24 = noise(24.,302)
	_isle14 = noise(14.,303)
	_wood150 = noise(150.,61)
	_wood48 = noise(48.,62)
	_edge150 = noise(150.,71)
	_edge38 = noise(38.,72)
	_wall130 = noise(130.,73)


## Smooth value noise between -1 and 1 that belongs to the site.
func noise(size: float, n: int) -> FastNoiseLite:
	var f := FastNoiseLite.new()
	f.noise_type = FastNoiseLite.TYPE_VALUE
	f.fractal_type = FastNoiseLite.FRACTAL_NONE
	f.frequency = 1./size
	f.seed = hash(Vector2i(salt,n))&0x7ffffff
	return f


## A fixed number between 0 and 1.
func unit(a: int, b := 0, c := 0) -> float:
	return (hash(Vector4i(salt,a,b,c))&0xffffff)/16777216.


func _survey() -> void:
	var known := {}
	for kind: int in site.rim:
		for entry: Array in site.rim[kind]: known[[Vector2i(entry[0],entry[1]),entry[2]]] = kind
	for c in cells:
		for dir: Vector2i in [Site.RIGHT,Site.LEFT,Site.DOWN,Site.UP]:
			if cells.has(c+dir): continue
			var s := Border.new()
			s.cell = c
			s.dir = dir
			s.kind = known.get([c,dir],Site.CUT)
			s.a = Vector2(c+dir.max(Vector2i.ZERO))*BAY
			s.along = Vector2(dir.abs().y,dir.abs().x)
			s.inward = -Vector2(dir)
			s.long = BAY
			s.wall = .85
			if not cells.has(c-dir): s.deep = .4
			s.line = hash(Vector4i(dir.x,dir.y,int(s.a.x)*absi(dir.x),int(s.a.y)*absi(dir.y)))
			if s.is_gate():
				s.wall = .4
				var gate := Gate.new()
				gate.at = (Vector2(c)+Vector2.ONE*.5+Vector2(dir)*.5)*BAY
				gate.dir = -Vector2(dir)
				gates.append(gate)
			elif s.kind==Site.LAWN:
				s.wall = 0.
				# The park of the next plan has to agree about the path.
				var edge: Vector2i = (site.corner+c)*2+dir
				if (hash(Vector4i(edge.x,site.level,edge.y,site.seed))&1023)<500:
					var gate := Gate.new()
					gate.at = (Vector2(c)+Vector2.ONE*.5+Vector2(dir)*.5)*BAY
					gate.dir = -Vector2(dir)
					gate.plain = true
					gates.append(gate)
			sides.append(s)
	for cut: Array in site.shelves:
		var s := Border.new()
		s.cell = Vector2i(cut[0],cut[1])
		s.kind = Site.CUT
		s.a = cut[2]
		s.long = s.a.distance_to(cut[3])
		s.along = (cut[3]-s.a)/s.long
		s.inward = Vector2(cut[4])
		s.wall = .85
		s.shelf = true
		s.line = hash(s.a)
		sides.append(s)


func _around(c: Vector2i) -> Local:
	var l := Local.new()
	var box := Rect2(Vector2(c)*BAY,Vector2.ONE*BAY).grow(8.)
	for s in sides:
		if box.grow(RIM+130.).intersects(Rect2(s.a,Vector2.ZERO).expand(s.a+s.along*s.long),true): l.sides.append(s)
	l.sides.sort_custom(func(a: Border, b: Border) -> bool: return a.line<b.line if a.line!=b.line else a.a<b.a)
	l._lay_sides()
	for q in plates:
		if box.grow(RIM+20.+q.reach).has_point(q.at): l.plates.append(q)
	for q in _open:
		if box.grow(q.z).has_point(Vector2(q.x,q.y)): l.open.append(q)
	for q in gates:
		if box.grow(200.).has_point(q.at): l.gates.append(q)
	for s in streams:
		if s.bounds.intersects(box): l.streams.append(s)
	for lobe in _lobes:
		if box.grow(lobe.z+BANK+20.).has_point(Vector2(lobe.x,lobe.y)): l.lake = true
	return l


static func _smin(a: float, b: float, k: float) -> float:
	var t := clampf(.5+.5*(b-a)/k,0.,1.)
	return b*(1.-t)+a*t-k*t*(1.-t)


## Distance to the shore of the lake, negative on the water.
func lake_at(x: float, z: float) -> float:
	var sd := INF
	for lobe in _lobes:
		var q := Vector2(x-lobe.x,z-lobe.y).length()-lobe.z
		sd = q if sd==INF else _smin(sd,q,40.)
	if sd>BANK+20.: return sd
	sd += 11.*_shore70.get_noise_2d(x,z)+4.*_shore24.get_noise_2d(x,z)
	if _isle.z>0.: sd = maxf(sd,_isle.z-Vector2(x-_isle.x,z-_isle.y).length()+2.*_isle14.get_noise_2d(x,z))
	return sd


# Soil before anything digs into it, from the rim to the hills.
func _base(x: float, z: float, l: Local) -> float:
	var h := -2.4+5.2*_n230.get_noise_2d(x,z)+2.3*_n92.get_noise_2d(x,z)+.6*_n34.get_noise_2d(x,z)
	h = -_smin(-h,6.2,2.) # A shallow trough is 8 m deep. Only water digs deeper.
	for n in _tops.size():
		var at := _rises[n]
		var far := _reaches[n]
		if absf(x-at.x)>far or absf(z-at.y)>far: continue
		var r := (Vector2(x-at.x,z-at.y).rotated(_turns[n])*_scales[n]).length_squared()
		if r<6.25: h += _tops[n]*exp(-2.1*r)
	_edge(x,z,l)
	var near := maxf(l.d,0.)
	if near<RIM:
		var bank := clampf(h,-.05-near*.30,.05+near*.22)
		var foot := clampf(h,-3.4-near*.26,-3.+near*.17)
		h = lerpf(bank,foot,l.wall)
		if l.d<0.: h = minf(h,-.05)-.6*smoothstep(1.,5.,-l.d) # Under the pavement.
	l.core = FAR
	for c in _cores: l.core = minf(l.core,Vector2(x-c.x,z-c.y).length()-COLLAR)
	if l.core<90.:
		var c := maxf(l.core,0.)
		h = clampf(h,-3.8-c*.3,-2.6+c*.16)
	return h


# How far the soil of a place lies from the pavement. The deck stays whole in a
# strip of changing width along the rim, in rounded corners and under a few
# larger plates. Water, houses and roads keep the soil they need.
func _edge(x: float, z: float, l: Local) -> void:
	var count := l.sides.size()
	var rim := FAR
	for n in count: # _to_side(), written out.
		var a := l._starts[n]
		var v := Vector2(x-a.x,z-a.y)
		var run := v.dot(l._alongs[n])
		var off := v.dot(l._inwards[n])
		var long := l._longs[n]
		var behind := off<0. and l._shelves[n]
		var d := off
		if not behind and run>=0. and run<=long: d = absf(off)
		elif not behind or run<=-60. or run>=long+60.: d = Vector2(off,run if run<0. else run-long).length()
		l.far[n] = d
		if d<rim: rim = d
	if rim>=RIM+130. and l.plates.is_empty(): # Far from anything paved.
		l.d = rim
		l.rim = rim
		l.wall = 0.
		return
	var wall := 0.
	var lawn := 0.
	var deep := 0.
	var weight := 0.
	for n in count:
		var w := 1.-(l.far[n]-rim)*.025
		if w<=0.: continue
		var s := l.sides[n]
		w *= w
		if s.kind==Site.LAWN: lawn += w
		else: wall += w*s.wall
		deep += w*s.deep
		weight += w
	if weight>0.:
		wall /= weight
		lawn /= weight
		deep /= weight
	var d := rim
	if rim<RIM+130.:
		var bend := -28.
		# The closest of all sides in one line, which stand together.
		var n := 0
		while n<count:
			var line := l.sides[n].line
			var close := l.far[n]
			n += 1
			while n<count and l.sides[n].line==line:
				if l.far[n]<close: close = l.far[n]
				n += 1
			if close-rim>=110.: continue
			var t := 1.-(close-rim)/110.
			bend += 28.*t*t
		var wide := smoothstep(-.3,.75,_edge150.get_noise_2d(x,z))*64.+(1.+_edge38.get_noise_2d(x,z))*5.
		d = rim-(1.-lawn)*(STRIP+_share*deep*(wide+minf(bend,40.)))
	var inner := false
	for q in l.plates:
		var far := q.to(Vector2(x,z))
		if q.inside and far<d+30.: inner = true
		d = minf(d,far)
	var most := rim-(1.-lawn)*STRIP
	if d<most:
		for q in l.open: d = maxf(d,minf(most,q.z-Vector2(x-q.x,z-q.y).length()))
	l.d = d
	l.rim = rim
	l.wall = 0.
	if d>=RIM or inner: return
	l.wall = (1.-lawn)*smoothstep(-.22,.22,_wall130.get_noise_2d(x,z)+(wall-.5)*1.1)
	for gate in l.gates: l.wall = minf(l.wall,smoothstep(26.,50.,Vector2(x,z).distance_to(gate.at)))


# Chooses the plates that stay, and the places that must not.
func _leave() -> void:
	for s in streams: for i in range(0,s.p.size(),8): _open.append(Vector3(s.p[i].x,s.p[i].y,s.half+36.))
	for lobe in _lobes: _open.append(Vector3(lobe.x,lobe.y,lobe.z+40.))
	for pump in pumps:
		var p := pump.core+pump.dir*(COLLAR+FALL+3.)
		_open.append(Vector3(p.x,p.y,48.))
	for place: Dictionary in site.places: _open.append(Vector3(place.at.x,place.at.y,size_of(place.kind)+16.))
	for door: Array in site.doors:
		var p: Vector2 = door[0]+door[1]*(COLLAR+8.)
		_open.append(Vector3(p.x,p.y,36.))
	for ends: Array in site.roads: for p: Vector2 in ends: _open.append(Vector3(p.x,p.y,56.))
	if _share<.4: return
	for s in sides:
		if s.shelf or s.kind==Site.LAWN or unit(101,s.cell.x*2+s.dir.x,s.cell.y*2+s.dir.y)>.5*_share: continue
		if not cells.has(s.cell-s.dir): continue # Too narrow.
		var a := unit(102,s.cell.x*2+s.dir.x,s.cell.y*2+s.dir.y)
		var b := unit(103,s.cell.x*2+s.dir.x,s.cell.y*2+s.dir.y)
		var q := Plate.new()
		q.at = s.a+s.along*lerpf(40.,216.,a)+s.inward*lerpf(0.,34.,b)
		q.half = Vector2(lerpf(44.,104.,unit(111,s.cell.x*2+s.dir.x,s.cell.y*2+s.dir.y)),lerpf(48.,88.,unit(112,s.cell.x*2+s.dir.x,s.cell.y*2+s.dir.y)))
		q.turn = s.along.angle()+(.12+.5*unit(104,s.cell.x,s.cell.y))*(1. if a<b else -1.)
		if _clear(q,0.,.5): _keep(q)
	for c in cells:
		if unit(105,c.x,c.y)>.24: continue
		var q := Plate.new()
		q.at = (Vector2(c)+Vector2(.5,.5)+Vector2(unit(106,c.x,c.y)-.5,unit(107,c.x,c.y)-.5)*.5)*BAY
		q.half = Vector2(lerpf(20.,46.,unit(108,c.x,c.y)),lerpf(16.,30.,unit(109,c.x,c.y)))
		q.turn = unit(110,c.x,c.y)*PI
		q.inside = true
		var free := FAR
		for s in sides: free = minf(free,_to_side(s,q.at.x,q.at.y))
		if free>q.half.length()+60. and _clear(q,14.): _keep(q)


# Whether a plate stays off everything that needs its soil.
func _clear(q: Plate, by: float, share := 1.) -> bool:
	for p in _open: if q.to(Vector2(p.x,p.y))<p.z*share+by: return false
	if share<1.: return true
	for core: Vector2 in site.cores: if q.to(core)<COLLAR+30.: return false
	return true


func _keep(q: Plate) -> void:
	q.reach = q.half.length()
	plates.append(q)


# A gate stands where the soil begins, however wide the pavement is there.
func _enter(gate: Gate) -> void:
	gate.street = gate.at
	var side := func(p: Vector2) -> float:
		var l := _local(p)
		_edge(p.x,p.y,l)
		return l.d
	for k in 280:
		var p := gate.street+gate.dir*k*.5
		if side.call(p)<0.: continue
		gate.at = p
		break
	# It faces the edge of the soil, but a road runs straight through.
	var inward := Vector2(side.call(gate.at+Vector2(3,0))-side.call(gate.at-Vector2(3,0)),side.call(gate.at+Vector2(0,3))-side.call(gate.at-Vector2(0,3)))
	if not gate.plain and inward.length()>2. and inward.normalized().dot(gate.dir)>.1 and not _driven(gate): gate.dir = inward.normalized()
	for k in range(20,28):
		gate.foot = gate.at+gate.dir*k*.5
		if side.call(gate.foot)>=8.: break


# Negative on a shelf, so that nothing grows or digs there.
static func _to_side(s: Border, x: float, z: float) -> float:
	var v := Vector2(x-s.a.x,z-s.a.y)
	var run := v.dot(s.along)
	var off := v.dot(s.inward)
	if s.shelf and off<0. and run>-60. and run<s.long+60.: return off
	if run>=0. and run<=s.long: return absf(off)
	return Vector2(off,run if run<0. else run-s.long).length()


## Height of the soil with its water, before the ways are laid.
func raw(x: float, z: float, l: Local) -> float:
	var h := _base(x,z,l)
	l.wet = FAR
	l.water = NAN
	l.lake_sd = FAR
	var edge := smoothstep(2.,26.,l.d) # Nothing is carved out of the rim itself.
	var at := Vector2(x,z)
	for s in l.streams:
		if not s.bounds.has_point(at): continue
		var run := s.curve.get_closest_offset(at)
		var dist := s.curve.sample_baked(run).distance_to(at)
		if dist>BANK: continue
		var last := s.p.size()-1.001
		var u := clampf(run/s.curve.get_baked_length()*(s.p.size()-1.),0.,last)
		var i := int(u)
		u -= i
		var top := lerpf(s.level[i],s.level[i+1],u)
		var wide := lerpf(s.width[i],s.width[i+1],u)
		var out := dist-wide
		var was := h
		var slope := (.15 if s.half>6. else .2)*(1.+.5*_n75.get_noise_2d(x,z))
		var roof := top+.55+maxf(out-1.5,0.)*slope+smoothstep(80.,150.,out)*24.
		var sill := top+.35+smoothstep(1.,9.,out)*.5
		var g: float
		var bed := top-minf(2.6,.45+s.half*.16)*sqrt(clampf(1.-dist*dist/(wide*wide),0.,1.))-.05
		if out<0.: g = bed
		else:
			var land := maxf(minf(h,_smin(h,roof,1.5)),sill-14.*smoothstep(14.,90.,out))
			g = lerpf(bed,land,smoothstep(-.6,3.4,out))
		h = lerpf(h,g,edge)
		if out>0.: h = maxf(h,lerpf(bed,sill,smoothstep(-.6,3.4,out))-14.*smoothstep(9.,60.,out)) # Also beside a rim wall.
		# A second stream may not bank up the first.
		if h>was and out>-1.: h = lerpf(h,was,smoothstep(9.,1.,l.wet))
		if out<l.wet:
			l.wet = out
			if out<3.: l.water = top
	if l.lake:
		var sd := lake_at(x,z)
		l.lake_sd = sd
		if sd<BANK and (l.wet>0. or sd<0.):
			if sd<0.:
				h = minf(h,level-minf(site.lake.depth,-sd*(.10+.06*_n50.get_noise_2d(x,z)))-.05)
			else:
				var roof := level+.5+maxf(sd-2.,0.)*(.13+.05*_n80.get_noise_2d(x,z))+smoothstep(80.,150.,sd)*24.
				var land := maxf(minf(h,_smin(h,roof,1.5)),level+.4+smoothstep(1.,12.,sd)*.6-14.*smoothstep(20.,110.,sd))
				h = lerpf(h,lerpf(level-.05,land,smoothstep(-.6,4.4,sd)),edge) # The rim stays level.
		if sd<3.: l.water = level
		l.wet = minf(l.wet,sd)
	return h


# --- Water -----------------------------------------------------------------

func _flow(flow: Dictionary) -> void:
	var s := Stream.new()
	s.name = flow.name
	s.half = flow.half
	var via: Array[Vector2i] = []
	for c: Array in flow.via: via.append(Vector2i(c[0],c[1]))
	var from: Vector2 = flow.get("from",site.lake.at if site.has("lake") else Vector2.ZERO)
	var to: Vector2 = flow.get("to",site.lake.at if site.has("lake") else Vector2.ZERO)
	if flow.has("core") or flow.has("pump"):
		var pump := Pump.new()
		pump.core = flow.pump if flow.has("pump") else site.cores[flow.core]
		pump.dir = flow.get("head",((Vector2(via[0])+Vector2.ONE*.5)*BAY-pump.core).normalized())
		pumps.append(pump)
		from = pump.core+pump.dir*(COLLAR+4.)
	else:
		s.outlet = true
		to = flow.get("out",to)
	var p := _course(from,via,to)
	# Start and end at the shore.
	var arrives := false # Also where an island stands in the middle.
	for lobe in _lobes: if Vector2(lobe.x,lobe.y).distance_to(to)<lobe.z: arrives = true
	s.arrives = arrives
	if s.outlet:
		var first := 0
		for i in p.size():
			if lake_at(p[i].x,p[i].y)<-5.: first = i
			elif arrives and i>first+20: break # On the way to another lake.
		p = p.slice(first)
	if arrives and site.has("ponds"): p = _arrive(p,20 if s.outlet else 0)
	elif arrives:
		for i in range(20 if s.outlet else 0,p.size()):
			if lake_at(p[i].x,p[i].y)>=-5.: continue
			p = p.slice(0,i+1)
			break
	var n := p.size()
	var total := (n-1)*RUN
	var fall: float = flow.levels.x-flow.levels.y
	var drop := minf(.7,fall*.8/maxi(1,flow.weirs))
	for k: int in flow.weirs: s.weirs.append(total*(k+1)/(flow.weirs+1.))
	var broad := noise(60.,12)
	for i in n:
		var run := i*RUN
		var y: float = flow.levels.x-(fall-drop*flow.weirs)*run/total
		for w in s.weirs: y -= drop*smoothstep(w-1.5,w+1.5,run)
		# The banks of the lake are too low for a stream that comes in high.
		if arrives: y = minf(y,maxf(level,minf(flow.levels.x,flow.levels.y))+.05+.05*maxf(0.,lake_at(p[i].x,p[i].y)-6.))
		if i: y = minf(y,s.level[-1])
		s.level.append(y)
		var t := run/total
		var grow := lerpf(.75,.9,t/.12) if t<.12 else lerpf(.9,1.1,(t-.12)/.88)
		s.width.append(s.half*(1.+.22*broad.get_noise_2d(p[i].x,p[i].y))*grow)
	s.p = p
	s.curve.bake_interval = RUN
	for q in p: s.curve.add_point(q)
	s.curve.get_baked_length() # Bakes, so that several workers may read it.
	s.bounds = Rect2(p[0],Vector2.ZERO)
	for q in p: s.bounds = s.bounds.expand(q)
	s.bounds = s.bounds.grow(BANK)
	streams.append(s)


# Turns to the shore where a stream first comes close to one.
func _arrive(p: PackedVector2Array, from: int) -> PackedVector2Array:
	for i in range(maxi(from,1),p.size()):
		if lake_at(p[i].x,p[i].y)>=30.: continue
		var way := (p[i]-p[i-1]).normalized()
		p = p.slice(0,i+1)
		for k in 80:
			var q := p[-1]
			if lake_at(q.x,q.y)<-5.: break
			var down := Vector2(lake_at(q.x-3.,q.y)-lake_at(q.x+3.,q.y),lake_at(q.x,q.y-3.)-lake_at(q.x,q.y+3.)).normalized()
			way = way.lerp(down,.16+.01*k).normalized()
			p.append(q+way*RUN)
		break
	return p


# A curve that meets every joint in its port, square to the joint.
func _course(from: Vector2, via: Array[Vector2i], to: Vector2) -> PackedVector2Array:
	var knots := PackedVector2Array([from])
	var pins := PackedVector2Array()
	for i in via.size():
		var c := via[i]
		if i:
			var p := Site.port(salt,via[i-1],c)
			var n := Vector2(c-via[i-1])
			knots.append_array(PackedVector2Array([p-n*26.,p,p+n*26.]))
			pins.append(p)
		if i<via.size()-1 and (i or from.distance_to((Vector2(c)+Vector2.ONE*.5)*BAY)>120.):
			knots.append((Vector2(c)+Vector2.ONE*.5)*BAY+Vector2(unit(70,c.x,c.y)-.5,unit(71,c.x,c.y)-.5)*84.)
	knots.append(to)
	var p := resample(_spline(knots),RUN)
	# Meanders fade out near a port, so a joint never moves.
	var wide := noise(46.,97)
	var small := noise(23.,98)
	var total := (p.size()-1)*RUN
	var q := PackedVector2Array()
	for i in p.size():
		var t := (p[mini(i+1,p.size()-1)]-p[maxi(i-1,0)]).normalized()
		var joint := minf(absf(p[i].x/BAY-roundf(p[i].x/BAY)),absf(p[i].y/BAY-roundf(p[i].y/BAY)))*BAY
		var calm := smoothstep(10.,48.,joint)*smoothstep(0.,60.,i*RUN)*smoothstep(0.,60.,total-i*RUN)
		q.append(p[i]+Vector2(-t.y,t.x)*30.*calm*(wide.get_noise_2d(p[i].x,p[i].y)+.35*small.get_noise_2d(p[i].x,p[i].y)))
	var r := _relax(q,7.)
	for pin in pins:
		var k := _nearest(q,pin)
		var off := pin-r[k]
		for i in r.size():
			var far := (i-k)*RUN/26.
			if absf(far)<5.: r[i] += off*exp(-.5*far*far)
	return resample(r,RUN)


static func _nearest(p: PackedVector2Array, at: Vector2) -> int:
	var best := 0
	for i in p.size(): if p[i].distance_squared_to(at)<p[best].distance_squared_to(at): best = i
	return best


# Centripetal Catmull-Rom through every point.
static func _spline(k: PackedVector2Array) -> PackedVector2Array:
	var q := PackedVector2Array([k[0]*2.-k[1]])
	q.append_array(k)
	q.append(k[-1]*2.-k[-2])
	var out := PackedVector2Array()
	for i in range(1,q.size()-2):
		var a := q[i-1]
		var b := q[i]
		var c := q[i+1]
		var d := q[i+2]
		var t1 := sqrt(maxf(.001,a.distance_to(b)))
		var t2 := t1+sqrt(maxf(.001,b.distance_to(c)))
		var t3 := t2+sqrt(maxf(.001,c.distance_to(d)))
		var n := maxi(2,int(b.distance_to(c)*.5))
		for j in n:
			var t := lerpf(t1,t2,float(j)/n)
			var a1 := a*((t1-t)/t1)+b*(t/t1)
			var a2 := b*((t2-t)/(t2-t1))+c*((t-t1)/(t2-t1))
			var a3 := c*((t3-t)/(t3-t2))+d*((t-t2)/(t3-t2))
			var b1 := a1*((t2-t)/t2)+a2*(t/t2)
			var b2 := a2*((t3-t)/(t3-t1))+a3*((t-t1)/(t3-t1))
			out.append(b1*((t2-t)/(t2-t1))+b2*((t-t1)/(t2-t1)))
	out.append(k[-1])
	return out


static func resample(p: PackedVector2Array, step: float) -> PackedVector2Array:
	var total := 0.
	for i in range(1,p.size()): total += p[i].distance_to(p[i-1])
	var n := maxi(1,roundi(total/step))
	var out := PackedVector2Array([p[0]])
	var gone := 0.
	var k := 1
	for i in range(1,n):
		var want := total*i/n
		while k<p.size()-1 and gone+p[k].distance_to(p[k-1])<want:
			gone += p[k].distance_to(p[k-1])
			k += 1
		out.append(p[k-1].lerp(p[k],clampf((want-gone)/maxf(1e-6,p[k].distance_to(p[k-1])),0.,1.)))
	out.append(p[-1])
	return out


# Smooths a line but keeps its ends.
static func _relax(p: PackedVector2Array, sigma: float) -> PackedVector2Array:
	var kernel := _bell(sigma)
	var r := kernel.size()-1
	var last := p.size()-1
	var out := PackedVector2Array()
	for i in p.size():
		var q := p[i]*kernel[0]
		for k in range(1,r+1): q += (p[maxi(0,i-k)]+p[mini(last,i+k)])*kernel[k]
		out.append(q.lerp(p[i],exp(-mini(i,last-i)/maxf(1.,sigma))))
	return out


static func _even(p: PackedFloat32Array, sigma: float) -> PackedFloat32Array:
	var kernel := _bell(sigma)
	var r := kernel.size()-1
	var last := p.size()-1
	var out := PackedFloat32Array()
	for i in p.size():
		var q := p[i]*kernel[0]
		for k in range(1,r+1): q += (p[maxi(0,i-k)]+p[mini(last,i+k)])*kernel[k]
		out.append(q)
	return out


static func _bell(sigma: float) -> PackedFloat32Array:
	var kernel := PackedFloat32Array()
	var sum := 0.
	for k in ceili(sigma*3.)+1:
		kernel.append(exp(-.5*k*k/(sigma*sigma)))
		sum += kernel[-1]*(2. if k else 1.)
	for k in kernel.size(): kernel[k] /= sum
	return kernel


# Hills keep clear of the water and the rim.
func _raise() -> void:
	for c in cells:
		if unit(81,c.x,c.y)>site.hills: continue
		var p := (Vector2(c)+Vector2.ONE*.5)*BAY+Vector2(unit(82,c.x,c.y)-.5,unit(83,c.x,c.y)-.5)*120.
		var wide := 54.+42.*unit(85,c.x,c.y)
		var near := lake_at(p.x,p.y)
		for s in streams: near = minf(near,s.curve.get_closest_point(p).distance_to(p)-s.half)
		if near<wide*.8: continue
		var rim := FAR
		for s in sides: rim = minf(rim,_to_side(s,p.x,p.y))
		if rim<70.: continue
		knolls.append({"at":p,"top":7.+7.*unit(84,c.x,c.y),"turn":unit(86,c.x,c.y)*PI,"scale":Vector2(1./(wide*1.35),1./wide)})
	for k in knolls:
		_rises.append(k.at)
		_turns.append(-k.turn)
		_scales.append(k.scale)
		_tops.append(k.top)
		_reaches.append(2.6/k.scale.x) # It ends at 2.5.


# --- Ways ------------------------------------------------------------------

func bay_at(p: Vector2) -> Vector2i:
	return Vector2i((p/BAY).floor())


func _local(p: Vector2) -> Local:
	var c := bay_at(p)
	if _locals.has(c): return _locals[c]
	# Points on the outer line belong to the bay inside.
	return _locals.get(bay_at(p-Vector2(.01,.01)),_locals[cells.keys()[0]])


func _settle_places() -> void:
	for entry: Dictionary in site.places:
		var place := Place.new()
		place.kind = entry.kind
		place.at = entry.at
		place.clear = entry.clear
		place.way = entry.get("way",entry.at)
		if place.kind=="dock":
			# On the shore, looking over the lake.
			var in_lake: Vector2 = (site.lake.at-place.at).normalized()
			var p := place.at-in_lake*60.
			while lake_at(p.x,p.y)>1. and p.distance_to(site.lake.at)>4.: p += in_lake
			place.at = p
			place.way = p-in_lake*12.
			place.turn = in_lake.angle()
		elif place.kind not in ["drain","pump"]:
			# Moves to the nearest dry ground.
			for i in 60:
				var p := place.at+Vector2.from_angle(i*2.4)*i*2.
				if not _locals.has(bay_at(p)): continue
				var l := _local(p)
				raw(p.x,p.y,l)
				if l.wet<size_of(place.kind)+6. or l.d<size_of(place.kind)+6. or l.core<10.: continue
				place.at = p
				place.way = p+_front(place.kind)
				break
		if not _dry(place.way,5.):
			for i in range(1,90):
				var p := place.way+Vector2.from_angle(i*2.4)*sqrt(i)*3.
				if not cells.has(bay_at(p)) or not _dry(p,5.): continue
				place.way = p
				break
		places.append(place)


static func size_of(kind: String) -> float:
	return {"plaza":31.,"play":13.,"stage":13.,"toilet":8.,"pavilion":6.,"lookout":6.,"garden":17.}.get(kind,0.)


# Where a way to it ends, from the middle: the side with the door or the seats.
static func _front(kind: String) -> Vector2:
	return {"play":Vector2(0,-9),"stage":Vector2(12.5,3),"toilet":Vector2(0,6),"garden":Vector2(0,10.5)}.get(kind,Vector2.ZERO)


## The points of the walk in a square around a place. They stay in the order
## they have in the walk, as removing them in another order could turn a way.
func _near(walk: Walk, at: Vector2, reach: float) -> PackedInt64Array:
	var nx := int(area.size.x/CELL)
	var nz := int(area.size.y/CELL)
	var low := (at-area.position-Vector2.ONE*reach)/CELL
	var high := (at-area.position+Vector2.ONE*reach)/CELL
	var ids := walk.get_point_ids()
	var spots := PackedInt64Array()
	for z in range(maxi(0,floori(low.y)),mini(nz-1,ceili(high.y))+1):
		for x in range(maxi(0,floori(low.x)),mini(nx-1,ceili(high.x))+1):
			if walk.has_point(z*nx+x): spots.append(ids.find(z*nx+x))
	spots.sort()
	for n in spots.size(): spots[n] = ids[spots[n]]
	return spots


func _ways() -> void:
	var nx := int(area.size.x/CELL)
	var nz := int(area.size.y/CELL)
	var walk := Walk.new()
	walk.reserve_space(nx*nz)
	walk.at.resize(nx*nz)
	walk.h.resize(nx*nz)
	walk.trodden.resize(nx*nz)
	walk.trodden.fill(1.)
	var tax: Array[PackedFloat32Array] = [PackedFloat32Array(),PackedFloat32Array()]
	for t in tax: t.resize(nx*nz)
	var wild := noise(58.,51)
	for z in nz:
		for x in nx:
			var p := area.position+Vector2(x+.5,z+.5)*CELL
			var c := bay_at(p)
			if not cells.has(c): continue
			var l := _locals[c]
			var i := z*nx+x
			walk.h[i] = raw(p.x,p.y,l)
			if (l.core<=10. and not _on_landing(p)) or l.d<4. or hurt(p,CELL): continue
			walk.at[i] = p
			walk.add_point(i,p)
			var w := wild.get_noise_2d(p.x,p.y)
			tax[PATH][i] = 1.5*w+(40. if l.lake_sd<4. else -.45*smoothstep(60.,10.,l.lake_sd))+(2.6 if l.wet<3. else 0.)+(1. if l.d<14. else 0.)
			tax[ROAD][i] = .25*w+(5. if l.lake_sd<14. else 0.)+(3. if l.wet<6. else 0.)+(1.2 if l.d<24. else 0.)
	for door: Array in site.doors:
		var p: Vector2 = door[0]+door[1]*(COLLAR+5.)
		pads.append(Vector4(p.x,p.y,9.,0.))
	_sills()
	# The core carries every slab on a block at its corner. The soil covers it.
	for core: Vector2 in site.cores:
		for corner: Vector2 in [Vector2(1,1),Vector2(1,-1),Vector2(-1,1),Vector2(-1,-1)]:
			var out := corner.normalized()
			if not cells.has(bay_at(core+corner*8.)) or pumps.any(func(q: Pump) -> bool: return q.core==core and q.dir.dot(out)>.9): continue
			var p := core+out*84.
			pads.append(Vector4(p.x,p.y,12.,.1))
	# No road through a pavilion, and no path through a wall.
	for place in places:
		var r := size_of(place.kind)
		if r==0.: continue
		var low := (place.at-area.position-Vector2.ONE*(r+8.))/CELL
		var high := (place.at-area.position+Vector2.ONE*(r+8.))/CELL
		for z in range(maxi(0,floori(low.y)),mini(nz-1,ceili(high.y))+1):
			for x in range(maxi(0,floori(low.x)),mini(nx-1,ceili(high.x))+1):
				var away := place.at.distance_to(area.position+Vector2(x+.5,z+.5)*CELL)
				if away<r+8.: tax[ROAD][z*nx+x] += 60.
				if away<r and _front(place.kind)!=Vector2.ZERO: tax[PATH][z*nx+x] += 12.
	for pump in pumps:
		var foot := pump.core+pump.dir*(COLLAR+FALL+3.)
		for i in _near(walk,foot,24.):
			if walk.at[i].distance_to(foot)<24.: walk.remove_point(i)
	# The posts of a gate stand beside its way, not in it.
	for gate in gates:
		if gate.plain: continue
		for i in _near(walk,gate.at,19.):
			var q := walk.at[i]-gate.at
			if q.dot(gate.dir)<9. and q.dot(gate.dir)>-9. and absf(absf(q.dot(gate.dir.orthogonal()))-10.)<6.: walk.remove_point(i)
	# Nor through the house or over the grating. The listed parks keep their ways.
	var tight := Rect2(-13.,-12.,26.,21.) if index>=Site.LIST.size() else Rect2(-8.,-5.,16.,10.)
	for place in places:
		if place.kind not in ["toilet","drain"]: continue
		for i in _near(walk,place.at,19.):
			var q := walk.at[i]-place.at
			if q.length()<9. if place.kind=="drain" else tight.has_point(q): walk.remove_point(i)
	for i in walk.get_point_ids():
		for step: Vector2i in [Vector2i(1,0),Vector2i(0,1),Vector2i(1,1),Vector2i(1,-1),Vector2i(2,1),Vector2i(1,2),Vector2i(2,-1),Vector2i(1,-2)]:
			var at := Vector2i(i%nx,i/nx)+step
			if at.x>=nx or at.y<0 or at.y>=nz: continue
			var j := at.y*nx+at.x
			if walk.has_point(j): walk.connect_points(i,j)
	walk.tax = tax[ROAD]
	walk.steep = 16.
	for ends: Array in site.roads: _lay(walk,ends[0],ends[1],18.,ROAD,4.1)
	walk.tax = tax[PATH]
	walk.steep = 9.
	# A walk around the lake first, then a way from every gate and place to it.
	var ring := PackedVector2Array()
	for pond: Vector3 in site.get("ponds",[Vector3(site.lake.at.x,site.lake.at.y,160.)] if site.has("lake") else []):
		var middle := Vector2(pond.x,pond.y)
		var first := ring.size()
		for k in 10:
			# Not where a stream comes in.
			var way := Vector2.from_angle(k*TAU/10.)
			for turn: float in [0.,.12,-.12,.24,-.24,.36,-.36]:
				way = Vector2.from_angle(k*TAU/10.+turn)
				var q := _shore(middle,way,pond.z*2.63)
				if _dry(q,5.): break
			ring.append(_shore(middle,way,pond.z*2.63))
		for k in 10: _lay(walk,ring[first+k],ring[first+(k+1)%10],10.,PATH,1.7)
	if ring.is_empty(): ring = _round(walk)
	var ends := PackedVector2Array()
	for gate in gates: ends.append(gate.foot)
	for door: Array in site.doors: ends.append(door[0]+door[1]*(COLLAR+8.))
	for place in places: ends.append(place.way)
	var done := PackedVector2Array()
	for k in range(0,ring.size(),2): done.append(ring[k])
	var order := range(ends.size())
	var reach := func(p: Vector2) -> float: return p.distance_to(done[_nearest(done,p)])
	var far := {}
	for i in order: far[i] = reach.call(ends[i])
	order.sort_custom(func(a: int, b: int) -> bool: return far[a]<far[b] or (far[a]==far[b] and a<b))
	for i: int in order:
		var half := 1.25 if unit(92,i)<.4 else 1.7
		var k := _nearest(done,ends[i])
		_lay(walk,ends[i],done[k],10.,PATH,half)
		if unit(91,i)<.55 and done.size()>1:
			var rest := done.duplicate()
			rest.remove_at(k)
			_lay(walk,ends[i],rest[_nearest(rest,ends[i])],10.,PATH,half)
		done.append(ends[i])
	for way in ways:
		_profile(way)
		# Squares of 4 m that no distant tree may stand in.
		for p in way.p:
			for z in range(floori((p.y-way.half-4.)*.25),floori((p.y+way.half+4.)*.25)+1):
				for x in range(floori((p.x-way.half-4.)*.25),floori((p.x+way.half+4.)*.25)+1): _beside[Vector2i(x,z)] = true
	for place in places:
		# An open side towards whoever arrives.
		if place.kind not in ["pavilion","lookout"]: continue
		for way in ways:
			var out := way.p[-1].distance_to(place.at)<way.p[0].distance_to(place.at)
			var i := 0
			while i<way.p.size() and way.p[-1-i if out else i].distance_to(place.at)<4.: i += 1
			if i==0 or i==way.p.size(): continue
			place.turn = (way.p[-1-i if out else i]-place.at).angle()
			break
	for place in places:
		var r := size_of(place.kind)
		if r==0.: continue
		var sum := 0.
		for k in 16:
			var q := place.at+Vector2.from_angle(k*TAU/16.)*r*.6
			sum += raw(q.x,q.y,_local(q))
		place.y = sum/16.
		if place.kind=="plaza": place.y = minf(place.y,-1.4)
		pads.append(Vector4(place.at.x,place.at.y,r,place.y))
	_sills() # A plaza close by does not undermine a gate.


func _driven(gate: Gate) -> bool: return site.roads.any(func(e: Array) -> bool: return e.has(gate.street))


# Level ground under the slab of a gate and where its way begins.
func _sills() -> void:
	for gate in gates:
		if gate.plain or _driven(gate): continue
		pads.append(Vector4(gate.at.x+gate.dir.x*4.,gate.at.y+gate.dir.y*4.,14.,-.05))
		pads.append(Vector4(gate.foot.x,gate.foot.y,5.,-.05))


# On the walk around the lake, in a direction from its middle.
func _shore(middle: Vector2, way: Vector2, most: float) -> Vector2:
	var far := 10.
	for t in range(10,int(most),2):
		var q := middle+way*t
		if lake_at(q.x,q.y)<0.: far = t
	return middle+way*(far+18.)


# Without a lake a loop leads through the middle of the soil.
func _round(walk: Walk) -> PackedVector2Array:
	var heart := area.get_center()
	var free := 0.
	for c in cells:
		for k: Vector2 in [Vector2(.5,.5),Vector2(.25,.5),Vector2(.75,.5),Vector2(.5,.25),Vector2(.5,.75),Vector2.ONE,Vector2.RIGHT,Vector2.DOWN]:
			var p := (Vector2(c)+k)*BAY
			if not cells.has(bay_at(p)): continue
			var l := _local(p)
			raw(p.x,p.y,l)
			var room := minf(l.d,l.core)+20.*unit(93,int(p.x),int(p.y))
			if room>free:
				free = room
				heart = p
	var ring := PackedVector2Array()
	var wide := clampf(free*.62,30.,150.)
	for k in 6:
		var p := heart+Vector2.from_angle((k+unit(94,k)*.5)*TAU/6.)*wide*(.7+.45*unit(95,k))
		if not cells.has(bay_at(p)) or not _dry(p,5.): continue
		var l := _local(p)
		if l.d>12. and l.core>12.: ring.append(p)
	if ring.is_empty(): ring.append(heart)
	for k in ring.size() if ring.size()>2 else 0: _lay(walk,ring[k],ring[(k+1)%ring.size()],10.,PATH,1.7)
	return ring


func _dry(p: Vector2, by: float) -> bool:
	var l := _local(p)
	raw(p.x,p.y,l)
	return l.wet>by


func _on_landing(p: Vector2) -> bool:
	return site.doors.any(func(door: Array) -> bool: return p.distance_to(door[0]+door[1]*(COLLAR+8.))<12.)


func _lay(walk: Walk, a: Vector2, b: Vector2, sigma: float, kind: int, half: float) -> void:
	var from := walk.get_closest_point(a)
	var to := walk.get_closest_point(b)
	if from==to: return
	var ids := walk.get_id_path(from,to)
	if ids.is_empty():
		lost += 1
		return
	var p := PackedVector2Array([a])
	for gate in gates: if kind==ROAD and gate.street==a: p.append(a+gate.dir*22.)
	for i in ids:
		var q := walk.at[i]
		walk.trodden[i] = .5
		# Straight through a gate, whatever the grid says.
		if kind==ROAD and (q.distance_to(a)<34. or q.distance_to(b)<34.): continue
		# The square next to an end may lie behind it and would leave a hook.
		if q.distance_to(a)<CELL*1.3 or q.distance_to(b)<CELL*1.3: continue
		p.append(q)
	for gate in gates: if kind==ROAD and gate.street==b: p.append(b+gate.dir*22.)
	p.append(b)
	var way := Way.new()
	way.p = resample(_relax(resample(p,RUN),sigma),RUN)
	way.kind = kind
	way.half = half
	ways.append(way)


# The ground as the landings and the earlier ways leave it.
func _lie(p: Vector2, half: float, l: Local) -> float:
	var h := raw(p.x,p.y,l)
	for pad in pads:
		var away := p.distance_to(Vector2(pad.x,pad.y))
		if away<pad.z+11.: h = lerpf(h,pad.w,smoothstep(pad.z+11.,pad.z,away))
	var best := 0.
	var worn := 0.
	var c := Vector2i((p/16.).floor())
	for z in 3:
		for x in 3:
			for q: Vector4 in _worn.get(c+Vector2i(x-1,z-1),[]):
				var w := smoothstep(q.w+half+8.,q.w+half+1.,p.distance_to(Vector2(q.x,q.y)))
				if w>best:
					best = w
					worn = q.z
	return lerpf(h,worn,best)


# The highest soil under the edges of a deck.
func _shoulder(p: PackedVector2Array, k: int, half: float) -> float:
	var out := (p[mini(k+1,p.size()-1)]-p[maxi(k-1,0)]).normalized().orthogonal()*(half+.8)
	return maxf(_lie(p[k]+out,half,_local(p[k]+out)),_lie(p[k]-out,half,_local(p[k]-out)))


func _taken(p: Vector2, half: float) -> bool:
	var c := Vector2i((p/16.).floor())
	for z in 3:
		for x in 3:
			for q: Vector4 in _worn.get(c+Vector2i(x-1,z-1),[]):
				if p.distance_to(Vector2(q.x,q.y))<q.w+half+1.2: return true
	return false


# Smooth along the way, on a deck over water, level with the pavement at its end.
func _profile(way: Way) -> void:
	var p := way.p
	var n := p.size()
	var road := way.kind==ROAD
	var y := PackedFloat32Array()
	var pinned := PackedByteArray()
	pinned.resize(n)
	var over := PackedByteArray()
	var top := PackedFloat32Array()
	var edge := PackedFloat32Array()
	var ends := PackedFloat32Array([0,0])
	for i in n:
		var l := _local(p[i])
		y.append(_lie(p[i],way.half,l))
		over.append(int(l.wet<1.5))
		edge.append(l.d)
		top.append(l.water if not is_nan(l.water) else -99.)
		if i==0: ends[0] = l.d if l.core>12. else 0.
		if i==n-1: ends[1] = l.d if l.core>12. else 0.
	var i := 0
	while i<n:
		if not over[i]:
			i += 1
			continue
		var a := i
		var high := -99.
		while i<n and over[i]:
			high = maxf(high,top[i])
			i += 1
		var from := maxi(0,a-3)
		var to := mini(n-1,i+2)
		# The deck starts later where it would stand on an earlier way.
		while from<a-1 and _taken(p[from],way.half): from += 1
		while to>i and _taken(p[to],way.half): to -= 1
		high += 2.6 if road else 1.5
		high = maxf(high,(y[from]+y[to])*.5) if road else maxf(high,maxf(y[from],y[to]))
		for k in range(from,to+1): if not over[k]: high = maxf(high,_shoulder(p,k,way.half)+.05)
		# Two spans that touch share their height.
		if not way.spans.is_empty() and from<=way.spans[-1].y:
			from = way.spans[-1].x
			high = maxf(high,y[from])
			way.spans.pop_back()
		# Decks of two ways that meet over the water are one deck.
		for other in ways:
			if other==way or other.y.is_empty(): continue
			for s in other.spans:
				for k in range(s.x,s.y+1):
					for m in range(from,to+1):
						if other.p[k].distance_squared_to(p[m])<(other.half+way.half)*(other.half+way.half): high = maxf(high,other.y[k]) if absf(high-other.y[k])>1. else other.y[k]
		way.spans.append(Vector2i(from,to))
		for k in range(from,to+1):
			y[k] = high
			pinned[k] = 1
	for k in 2:
		if ends[k]>=16.: continue
		y[-k] = 0.
		pinned[-k] = 1
	# A road stays level until it has left the pavement.
	for k in n:
		if not road or edge[k]>1. or pinned[k]: continue
		y[k] = 0.
		pinned[k] = 1
	var lim := .06 if road else .08
	var soft := _even(y,9. if road else 5.)
	var last := -1
	for k in n:
		if not pinned[k]:
			y[k] = soft[k]
			continue
		# Steep enough to join the fixed points, never flatter than the rule.
		if last>=0 and k-last>1: lim = maxf(lim,absf(y[k]-y[last])/((k-last)*RUN))
		last = k
	var fixed := PackedInt32Array()
	for k in n: if pinned[k] and (k==0 or k==n-1 or not pinned[k-1] or not pinned[k+1]): fixed.append(k)
	for k in n:
		if pinned[k]: continue
		var low := -INF
		var high := INF
		for f in fixed:
			var slack := lim*absi(k-f)*RUN
			low = maxf(low,y[f]-slack)
			high = minf(high,y[f]+slack)
		y[k] = minf(maxf(y[k],low),high)
	var up := y.duplicate()
	var down := y.duplicate()
	for k in range(1,n):
		up[k] = maxf(up[k],up[k-1]-lim*RUN)
		down[k] = minf(down[k],down[k-1]+lim*RUN)
	for k in range(n-2,-1,-1):
		up[k] = maxf(up[k],up[k+1]-lim*RUN)
		down[k] = minf(down[k],down[k+1]+lim*RUN)
	for k in n:
		y[k] = (up[k]+down[k])*.5
		var c := Vector2i((p[k]/16.).floor())
		if not _worn.has(c): _worn[c] = []
		_worn[c].append(Vector4(p[k].x,p[k].y,y[k],way.half))
	way.y = y


# --- Finished bays ---------------------------------------------------------

func ground(c: Vector2i) -> Ground:
	_lock.lock()
	var g: Ground = _grounds.get(c)
	var shaping: Mutex = _shaping.get_or_add(c,Mutex.new())
	_lock.unlock()
	if g: return g
	shaping.lock()
	_lock.lock()
	g = _grounds.get(c)
	_lock.unlock()
	if not g:
		g = _shape(c)
		_lock.lock()
		_grounds[c] = g
		_lock.unlock()
	shaping.unlock()
	return g


## The same with everything else that takes long to find out.
func finished(c: Vector2i) -> Ground:
	var g := ground(c)
	_lock.lock()
	var whole := g.whole
	_lock.unlock()
	if whole: return g
	var paving := pavement(c,4.)
	var grove := trees(c)
	var stands := street(c)
	_lock.lock()
	if not g.whole:
		g.paving = paving
		g.grove = grove
		g.stands = stands
		g.whole = true
	_lock.unlock()
	return g


func _shape(c: Vector2i) -> Ground:
	const N := Ground.N
	var g := Ground.new()
	g.cell = c
	var l := _around(c) # Its own results, so that nobody else writes into them.
	var low := Vector2(c)*BAY-Vector2(2.,2.)
	for f: PackedFloat32Array in [g.h,g.d,g.wall,g.core,g.wet,g.lake,g.path,g.road]: f.resize(N*N)
	g.path.fill(FAR)
	g.road.fill(FAR)
	# Every other point first, with those around the bay. Open lawn between four
	# of them is a mean, from either side of a joint. The rest is worked out.
	const H := 67
	var some: Array[PackedFloat32Array] = []
	for n in 6:
		some.append(PackedFloat32Array())
		some[n].resize(H*H)
	var calm := PackedByteArray()
	calm.resize(H*H)
	for j in H:
		for i in H:
			var k := j*H+i
			some[0][k] = raw(low.x+i*4.-2.,low.y+j*4.-2.,l)
			some[1][k] = l.d
			some[2][k] = l.wall
			some[3][k] = l.core
			some[4][k] = l.wet
			some[5][k] = l.lake_sd
			calm[k] = int(l.wet>16. and l.d>10. and l.core>10.)
	for j in N:
		var v := (j+1)>>1
		var down := (j+1)&1
		for i in N:
			var k := j*N+i
			var p := v*H+((i+1)>>1)
			var q := p+((i+1)&1)
			var r := p+down*H
			var t := q+down*H
			if p==t or calm[p]&calm[q]&calm[r]&calm[t]:
				g.h[k] = (some[0][p]+some[0][q]+some[0][r]+some[0][t])*.25
				g.d[k] = (some[1][p]+some[1][q]+some[1][r]+some[1][t])*.25
				g.wall[k] = (some[2][p]+some[2][q]+some[2][r]+some[2][t])*.25
				g.core[k] = (some[3][p]+some[3][q]+some[3][r]+some[3][t])*.25
				g.wet[k] = (some[4][p]+some[4][q]+some[4][r]+some[4][t])*.25
				g.lake[k] = (some[5][p]+some[5][q]+some[5][r]+some[5][t])*.25
				continue
			g.h[k] = raw(low.x+i*2.,low.y+j*2.,l)
			g.d[k] = l.d
			g.wall[k] = l.wall
			g.core[k] = l.core
			g.wet[k] = l.wet
			g.lake[k] = l.lake_sd
	var sum := PackedFloat32Array()
	var weight := PackedFloat32Array()
	sum.resize(N*N)
	weight.resize(N*N)
	const M := 257
	var fine: Array[PackedFloat32Array] = [PackedFloat32Array(),PackedFloat32Array()]
	for f in fine:
		f.resize(M*M)
		f.fill(FAR)
	for way in ways:
		var reach := way.half+(9. if way.kind==ROAD else 5.)
		var touched := _stamp(way,low,2.,N,reach)
		var edge := g.road if way.kind==ROAD else g.path
		for k: int in touched:
			var hit: Vector3 = touched[k] # Distance, height, on the ground.
			edge[k] = minf(edge[k],hit.x-way.half)
			var w := smoothstep(reach,way.half+.6,hit.x)*hit.z*smoothstep(.2,1.4,g.wet[k])*(30. if way.kind==ROAD else 1.)
			sum[k] += w*hit.y
			weight[k] += w
		var close := _stamp(way,low+Vector2(2.,2.),1.,M,way.half+4.)
		for k: int in close: if close[k].z>.5: fine[way.kind][k] = minf(fine[way.kind][k],close[k].x-way.half)
	for k in N*N:
		if weight[k]>0.: g.h[k] = lerpf(g.h[k],sum[k]/weight[k],minf(weight[k],1.))
	for pad in pads:
		var r := pad.z+11.
		var at := (Vector2(pad.x,pad.y)-low)*.5
		for j in range(maxi(0,ceili(at.y-r*.5)),mini(N-1,floori(at.y+r*.5))+1):
			for i in range(maxi(0,ceili(at.x-r*.5)),mini(N-1,floori(at.x+r*.5))+1):
				var k := j*N+i
				var q := smoothstep(r,pad.z,Vector2(i-at.x,j-at.y).length()*2.)*smoothstep(.2,1.5,g.wet[k])*(1. if is_equal_approx(pad.w,-.05) else smoothstep(0.,8.,g.d[k]))
				g.h[k] = lerpf(g.h[k],pad.w,q)
	if wounds.has(c): Wounds.carve(wounds[c],g,fine)
	# The mask reads the same texels on both sides of a joint.
	var bytes := PackedByteArray()
	bytes.resize(M*M*4)
	var low_wood := PackedFloat32Array()
	low_wood.resize(N*N)
	for j in N:
		for i in N: low_wood[j*N+i] = wood(low.x+i*2.,low.y+j*2.,g.h[j*N+i])
	for j in M:
		var row := (j>>1)*N+N+1
		var odd := j&1
		for i in M:
			var k := row+(i>>1)
			var wet := g.wet[k]
			var tree := low_wood[k]
			if odd or i&1:
				var a := k+(i&1)
				var b := k+odd*N
				var e := a+odd*N
				wet = (wet+g.wet[a]+g.wet[b]+g.wet[e])*.25
				tree = (tree+low_wood[a]+low_wood[b]+low_wood[e])*.25
			var o := (j*M+i)*4
			bytes[o] = clampi(int(127.5+fine[PATH][j*M+i]*16.),0,255)
			bytes[o+1] = clampi(int(127.5+fine[ROAD][j*M+i]*16.),0,255)
			bytes[o+2] = clampi(int(127.5+wet*12.),0,255)
			bytes[o+3] = clampi(int(127.5+(tree-.05)*240.),0,255)
	g.mask = Image.create_from_data(M,M,false,Image.FORMAT_RGBA8,bytes)
	return g


## Whether something of radius `r` would stand where the ground gave way.
func hurt(p: Vector2, r := 0.) -> bool:
	return not wounds.is_empty() and Wounds.hurt(wounds.get(bay_at(p),[]),p,r)


## Above .12 stands the wood.
func wood(x: float, z: float, h: float) -> float:
	return _wood150.get_noise_2d(x,z)+.45*_wood48.get_noise_2d(x,z)+clampf(h+1.,-2.,6.)*.07+site.woods


# Nearest point of a way for every place of a grid it passes.
func _stamp(way: Way, low: Vector2, step: float, n: int, reach: float) -> Dictionary:
	var found := {}
	var box := Rect2(low,Vector2.ONE*(n-1)*step).grow(reach+RUN*1.5)
	var held := way.spans
	for s in range(1,way.p.size()):
		var a := way.p[s-1]
		if not box.has_point(a): continue
		var b := way.p[s]
		var along := b-a
		var long := maxf(1e-6,along.length_squared())
		var on := 1.
		for span in held: if s-1>=span.x+2 and s-1<span.y-1: on = 0.
		for j in range(maxi(0,ceili((minf(a.y,b.y)-reach-low.y)/step)),mini(n-1,floori((maxf(a.y,b.y)+reach-low.y)/step))+1):
			for i in range(maxi(0,ceili((minf(a.x,b.x)-reach-low.x)/step)),mini(n-1,floori((maxf(a.x,b.x)+reach-low.x)/step))+1):
				var q := low+Vector2(i,j)*step-a
				var t := clampf(q.dot(along)/long,0.,1.)
				var d := (q-along*t).length()
				if d>reach: continue
				var k := j*n+i
				if found.has(k) and found[k].x<=d: continue
				found[k] = Vector3(d,lerpf(way.y[s-1],way.y[s],t),on)
	return found


# --- Plants ----------------------------------------------------------------

## Trees of a bay: place, height above the pavement, own height and kind. For
## the distant pages `sparse` leaves out every other one and asks the plan
## alone, which takes no finished ground.
func trees(c: Vector2i, sparse := false) -> Array[PackedFloat32Array]:
	const STEP := 5.2
	var g := null if sparse else ground(c)
	var l := _around(c)
	var out: Array[PackedFloat32Array] = []
	var low := Vector2(c)*BAY
	for kz in range(floori(low.y/STEP),ceili((low.y+BAY)/STEP)+1):
		for kx in range(floori(low.x/STEP),ceili((low.x+BAY)/STEP)+1):
			var roll := hash(Vector3i(salt,kx,kz))
			var p := Vector2(kx+.5+((roll&255)/255.-.5)*.9,kz+.5+((roll>>8&255)/255.-.5)*.9)*STEP
			if p.x<low.x or p.y<low.y or p.x>=low.x+BAY or p.y>=low.y+BAY: continue
			if (roll>>16&1023)>634 or (sparse and roll>>26&1): continue
			var y: float
			var wet: float
			var d: float
			var core: float
			if sparse:
				if _beside.has(Vector2i((p*.25).floor())): continue
				y = raw(p.x,p.y,l)
				wet = l.wet
				d = l.d
				core = l.core
			else:
				if g.read(g.path,p)<=1.6 or g.read(g.road,p)<=3.2: continue
				y = g.height(p)
				wet = g.read(g.wet,p)
				d = g.read(g.d,p)
				core = g.read(g.core,p)
			if wet<=2.2 or d<=3.2 or core<=5.: continue
			var thick := wood(p.x,p.y,y)
			var dense := .62 if thick>.12 else (.16 if thick>-.05 else .022)
			if wet<16. and thick<.12: dense = maxf(dense,.16)
			if d<14.: dense = maxf(dense,.10)
			if (roll>>16&1023)/1024.>=dense or _kept_clear(p): continue
			var more := hash(Vector3i(roll,kx,kz))
			var table: Dictionary = site.flora.shore if wet<16. else (site.flora.wood if thick>.12 else site.flora.open)
			var kind := _pick(table,(more&1023)/1024.)
			var tall: float = site.flora.tall.get(kind,12.)*(.62+.55*(more>>10&1023)/1024.)*(1. if thick>.12 else .86)
			if hurt(p):
				# Some still stand on the slope, leaning the way it slid.
				var fate := Wounds.tree(wounds[c],p,y,(more>>20&1023)/1024.,tall)
				if sparse or fate.is_empty(): continue
				out.append(PackedFloat32Array([p.x,p.y,fate[0],tall,kind,fate[1],fate[2]]))
				continue
			out.append(PackedFloat32Array([p.x,p.y,y,tall,kind]))
	return out


static func _pick(table: Dictionary, value: float) -> int:
	var sum := 0.
	for kind in table: sum += table[kind]
	value *= sum
	for kind: int in table:
		value -= table[kind]
		if value<0.: return kind
	return table.keys()[0]


func _kept_clear(p: Vector2) -> bool:
	for pump in pumps:
		var v := p-pump.core-pump.dir*(COLLAR+4.)
		if v.dot(pump.dir)<46. and absf(v.dot(pump.dir.orthogonal()))<17. and v.length()<60.: return true
	for place in places:
		if p.distance_to(place.at)<place.clear: return true
	for door: Array in site.doors:
		var v: Vector2 = p-door[0]
		if v.dot(door[1])>0. and v.length()<COLLAR+34. and absf(v.dot(door[1].orthogonal()))<14.: return true
	for gate in gates:
		var v := p-gate.at
		if v.dot(gate.dir)<34. and absf(v.dot(gate.dir.orthogonal()))<22.: return true
	return false


## What stands on the pavement of a bay as on any other deck: place, turn and
## kind, which is 0 for a planter, 1 for a lamp and more for a small house.
func street(c: Vector2i) -> Array[Vector4]:
	const STEP := 17.
	var l := _around(c)
	var low := Vector2(c)*BAY
	var out: Array[Vector4] = []
	for kz in range(floori(low.y/STEP),ceili((low.y+BAY)/STEP)+1):
		for kx in range(floori(low.x/STEP),ceili((low.x+BAY)/STEP)+1):
			var p := Vector2(kx+.5+(unit(121,kx,kz)-.5)*.4,kz+.5+(unit(122,kx,kz)-.5)*.4)*STEP
			if bay_at(p)!=c: continue
			_edge(p.x,p.y,l)
			if l.d>-5. or l.rim<7. or hurt(p,6.): continue
			if site.cores.any(func(q: Vector2) -> bool: return q.distance_to(p)<COLLAR+9.): continue
			if gates.any(func(g: Gate) -> bool: return Geometry2D.get_closest_point_to_segment(p,g.street,g.at).distance_to(p)<15.): continue
			var roll := unit(123,kx,kz)
			if roll>.88: continue
			var kind := 0 if roll<.2 else (1 if roll<.28 else 2+int(roll*97.)%4)
			if kind>1 and (l.d>-9. or l.rim<10.): kind = 0
			out.append(Vector4(p.x,p.y,(roundi(unit(124,kx,kz)*8.)*.25+unit(125,kx/6,kz/6)*.5)*PI,kind))
	return out


## The pavement of a bay by marching squares: convex plates, and the edge of the
## soil in pieces that have the soil on their right.
func pavement(c: Vector2i, step: float) -> Dictionary:
	var n := int(BAY/step)+1
	var f := PackedFloat32Array()
	f.resize(n*n)
	var low := Vector2(c)*BAY
	if step==4.:
		# The ground has asked for these points already.
		var g := ground(c)
		for j in n: for i in n: f[j*n+i] = g.d[(j*2+1)*Ground.N+i*2+1]+.02
	else:
		var l := _around(c)
		for j in n:
			for i in n:
				_edge(low.x+i*step,low.y+j*step,l)
				f[j*n+i] = l.d+.02
				if hurt(low+Vector2(i,j)*step): f[j*n+i] = maxf(f[j*n+i],2.)
	var found: Array[PackedVector2Array] = []
	var edge := PackedVector2Array()
	for j in n-1:
		var from := -1 # Whole squares in a row make one plate.
		for i in n:
			var whole := false
			if i<n-1:
				var v := [f[j*n+i],f[j*n+i+1],f[(j+1)*n+i+1],f[(j+1)*n+i]]
				var dry := 0
				for q: float in v: dry += int(q<0.)
				whole = dry==4
				if dry and not whole:
					var shape := PackedVector2Array()
					var cut := PackedVector2Array()
					for k in 4:
						var a := low+Vector2(i+[0,1,1,0][k],j+[0,0,1,1][k])*step
						var b := low+Vector2(i+[1,1,0,0][k],j+[0,1,1,0][k])*step
						if v[k]<0.: shape.append(a)
						if (v[k]<0.)==(v[(k+1)%4]<0.): continue
						var p := a.lerp(b,v[k]/(v[k]-v[(k+1)%4]))
						shape.append(p)
						if v[k]<0.: cut.append(p)
						else: cut.insert(maxi(0,cut.size()-1) if cut.size()%2 else cut.size(),p)
					found.append(shape)
					for k in range(0,cut.size()-1,2): edge.append_array([cut[k],cut[k+1]])
			if whole and from<0: from = i
			if not whole and from>=0:
				var a := low+Vector2(from,j)*step
				var b := low+Vector2(i,j+1)*step
				found.append(PackedVector2Array([a,Vector2(b.x,a.y),b,Vector2(a.x,b.y)]))
				from = -1
	return {"plates":found,"edge":edge}


## Heights of a bay on a coarse grid for the distant pages, and what covers them.
func outline(c: Vector2i, step: float) -> PackedVector3Array:
	var l := _around(c)
	var out := PackedVector3Array()
	for z in int(BAY/step)+1:
		for x in int(BAY/step)+1:
			var p := Vector2(c)*BAY+Vector2(x,z)*step
			var y := raw(p.x,p.y,l)
			var spot := Vector3(y if l.wet>0. else l.water,l.wet,wood(p.x,p.y,y)) if l.d>=0. else Vector3(0.,FAR,PAVED)
			for w: Dictionary in wounds.get(c,[]):
				var k := Wounds.share(w,p)
				if k<=0. and w.kind!=Wounds.SINK: spot = Vector3(Wounds.FLOOR,FAR,Wounds.GONE)
				elif k<1. and (l.d>0. or w.kind!=Wounds.SINK): spot = Vector3(Wounds.slope(w,p,k,spot.x),1.,-.2)
			out.append(spot)
	return out


# The nearest dry and level place beside a way, a step from its edge.
func _settle_posts() -> void:
	for pump in pumps:
		var foot := pump.core+pump.dir*(COLLAR+FALL+3.)
		var spots := []
		for way in ways:
			for i in range(3,way.p.size()-3):
				if way.spans.any(func(s: Vector2i) -> bool: return i>=s.x-3 and i<=s.y+3): continue
				spots.append([way.p[i].distance_squared_to(foot),way,i])
		spots.sort_custom(func(a: Array, b: Array) -> bool: return a[0]<b[0])
		for spot: Array in spots:
			var way: Way = spot[1]
			var i: int = spot[2]
			var out := (way.p[i+1]-way.p[i-1]).normalized().orthogonal()
			if out.dot(foot-way.p[i])<0.: out = -out
			var found := false
			for side: Vector2 in [out,-out]:
				var p := way.p[i]+side*(way.half+1.1)
				if not cells.has(bay_at(p)) or not _dry(p,1.8) or _taken(p,-.9): continue
				var l := _local(p)
				if l.d<3. or l.core<3. or places.any(func(q: Place) -> bool: return q.at.distance_to(p)<size_of(q.kind)+2.): continue
				posts.append(Vector4(p.x,p.y,way.y[i],atan2(-side.x,-side.y)))
				found = true
				break
			if found: break
		if posts.size()<pumps.find(pump)+1: posts.append(Vector4(pump.core.x+pump.dir.x*120.,pump.core.y+pump.dir.y*120.,0.,0.))


## Level of the water over a point, or NAN on land.
func water_at(p: Vector2) -> float:
	if not cells.has(bay_at(p)): return NAN
	var l := _around(bay_at(p))
	raw(p.x,p.y,l)
	return l.water if l.wet<0. else NAN
