extends RefCounted
## Regional settlement decisions, independent of the loaded window. Coordinates
## remain int64 metres until subtracted. A region belongs to one worker.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Plate := preload("res://scripts/world/ring/plate_plan.gd")
const STEP := 4096
const TILE := STEP*4
const PERIOD := Ring.LENGTH/TILE
const NAMES := ["荒野","小型都市","一般都市","大型都市","超大型都市圈"]
const WILD := 0
const SMALL := 1
const TOWN := 2
const CITY := 3
const METRO := 4
var world: Ring
var salt: int
var road_salt: int
var sites: Dictionary[Vector2i,Site] = {}
var land := {}
# Regional roads by owning tile, planned on demand by Ground Routes.
var trunks := {}
var partners := {}
var regional := {}
var feeders := {}
var rings := {}
var arterials := {}
var shores := {}
var relief := {}
var ranks := {}
var spines := {}
var _blocks := {}


class Site:
	var x: int
	var z: int
	var tier := WILD
	var radius := 0.
	var dense := false
	var id: int
	var axis := Vector2.RIGHT
	var aspect := 1.
	var bevel := .3
	var extension := Vector2.ZERO
	var structures: Array[Plate.Structure] = []
	var planned := false

	func local(ox: int,oz: int) -> Vector2:
		return Vector2(x-ox,z-oz)

	# Intersection of four orthogonal half-planes and two diagonal cuts.
	# Plot the original engineered perimeter independently of later loss.
	func footprint(delta: Vector2) -> float:
		var u := delta.dot(axis)/radius
		var v := delta.dot(axis.orthogonal())/(radius*aspect)
		var edge := maxf(absf(u),absf(v))
		var body := maxf(edge,maxf((u+v)/(2.-bevel),(v-u)/(1.83+bevel*.2)))
		# An offset rectangular addition shares part of an original edge.
		if extension!=Vector2.ZERO:
			var wing := maxf(absf(u-extension.x)/.52,absf(v-extension.y)/.54)
			body = minf(body,wing)
		return body


# Plans carry over from one window to the next on the same thread. Everything
# in a region follows from the seed alone, so old entries never go stale.
# Every job of a streaming queue runs on a new thread. Queues run one job at a
# time, so a job adopts the region its predecessor left.
static var _kept := {}
static var _queues := {}
static var _gate := Mutex.new()

static func join(queue: StringName) -> void:
	_gate.lock()
	_queues[OS.get_thread_caller_id()] = queue
	_gate.unlock()


static func leave() -> void:
	_gate.lock()
	_queues.erase(OS.get_thread_caller_id())
	_gate.unlock()


static func shared(source: Ring) -> RefCounted:
	_gate.lock()
	var id := OS.get_thread_caller_id()
	var key := [_queues.get(id,id),source.world_seed]
	var region = _kept.get(key)
	if region==null or region.sites.size()>2500:
		if _kept.size()>=12: _kept.clear()
		region = new(source)
		_kept[key] = region
	_gate.unlock()
	return region


func _init(source: Ring) -> void:
	world = source
	salt = world.sub_seed(442,TILE)
	road_salt = world.sub_seed(441,STEP)


# Choose city gates on the same integer lattice as the urban distributor roads.
func junction(i: int,j: int,south: int,ox: int,oz: int) -> Vector2:
	var h := hash(Vector3i(posmod(i,Ring.LENGTH/STEP),j,road_salt+south))
	return Vector2(i*STEP-ox+2048+2048*(j&1)+(h%947)-473,j*STEP-oz+994+south*1472+((h>>12)%673)-336)


static func development(m: PackedFloat32Array) -> float:
	return (m[3]*.48+m[4]*.52)*.01


func site(i: int,j: int) -> Site:
	var key := Vector2i(i,j)
	if sites.has(key): return sites[key]
	var s := Site.new()
	sites[key] = s
	s.id = hash(Vector3i(posmod(i,PERIOD),j,salt))
	var row := (s.id>>2)%4
	var p := junction(i*4+(s.id%(4-(row&1))),j*4+row,0,i*TILE,j*TILE)
	s.x = i*TILE+roundi(p.x)
	s.z = j*TILE+roundi(p.y)
	if abs(s.z)>=Ring.HALF: return s
	var dev := world.development_at(s.x,s.z,24.)
	if dev<0.: return s
	var roll := float((s.id>>2)&1023)/1024.
	if roll>=smoothstep(.16,.77,dev): return s
	var size := float((s.id>>12)&1023)/1024.
	var u := float((s.id>>22)&1023)/1024.
	s.dense = dev>=.85
	s.axis = Vector2.RIGHT.rotated((int(s.id%7)-3)*PI/12.)
	s.aspect = lerpf(.57,.94,float((s.id>>4)&15)/15.)
	s.bevel = lerpf(.23,.66,float((s.id>>8)&15)/15.)
	if dev>=.735:
		# Overlapping construction phases form a continuous urban belt.
		s.tier = METRO
		s.radius = lerpf(13200.,17400.,u)
		s.aspect = .88
	elif size<.40:
		s.tier = SMALL
		s.radius = lerpf(500.,2000.,u)
	elif size<.83:
		s.tier = TOWN
		s.radius = lerpf(2000.,6000.,u)
	else:
		s.tier = CITY
		s.radius = lerpf(6000.,16384.,u)
	if s.tier in [TOWN,CITY] and size<.96:
		s.extension = Vector2(.71 if s.id&8 else -.71,.79 if s.id&16 else -.79)
	return s


# Survey line shared by four by four tiles.
func survey(i: int,j: int) -> Vector2:
	return Vector2.RIGHT.rotated((hash(Vector3i(posmod(i,PERIOD)>>2,j>>2,salt^607))%7-3)*PI/12.)


# Projects belonging to one city, largest first. A metropolis is one giant
# body; overlapping neighbours in the belt fuse wherever their storeys share
# an elevation. Other cities keep open land between separate projects.
func structures(i: int,j: int) -> Array[Plate.Structure]:
	var s := site(i,j)
	if s.planned: return s.structures
	s.planned = true
	if s.tier==WILD: return s.structures
	var center := Vector2i(roundi(s.x/float(Plate.BAY)),roundi(s.z/float(Plate.BAY)))
	var across := 2.*s.radius/Plate.BAY
	var roll := (hash(Vector2i(s.id,601)) & 65535)/65536.
	var heading := s.axis
	if s.tier==METRO:
		# Neighbouring giants follow one regional survey line.
		heading = survey(i,j)
	var diameter := 0.
	var kind := Plate.SMALL
	match s.tier:
		METRO:
			# Alternate tiles hold a giant. The large projects between them
			# reach its edges, leaving some joints fused and others apart.
			var giant := posmod(i+j,2)==0
			kind = Plate.GIANT if giant else Plate.LARGE
			diameter = lerpf(64.,100.,roll) if giant else lerpf(28.,50.,roll)
		CITY:
			kind = Plate.LARGE
			diameter = clampf(across*lerpf(.55,.70,roll),24.,62.)
		TOWN:
			kind = Plate.MEDIUM
			diameter = clampf(across*lerpf(.60,.78,roll),8.,23.)
		SMALL: diameter = clampf(across*lerpf(.62,.85,roll),2.,8.)
	var axis := _survey_axis(heading,diameter)
	var body := Plate.Structure.new(s.id,kind,center,axis,diameter,maxf(s.aspect,.62))
	s.structures.append(body)
	if s.tier not in [TOWN,CITY]: return s.structures
	# Later projects line up with the first one across a strip of open land.
	var unit := body.module_length()
	for n in 1+int(s.tier==CITY)*2:
		var id := hash(Vector2i(s.id,611+n))
		if id%100>=(78 if s.tier==CITY else 46): continue
		var side := ((s.id>>5)+n)%4
		var large := s.tier==CITY and (id>>8)%3>0
		var width := lerpf(8.,16.,((id>>10)&255)/255.) if large else lerpf(2.,6.,((id>>10)&255)/255.)
		var half := body.size[side&1]*unit*.5
		var gap := 4.+(id>>18)%5+body._wing_depth()*unit
		var offset := half+gap+width*.75
		if offset+width*.5>across*.5: continue
		var run := Vector2(axis if side&1==0 else body.cross)/unit*(-1. if side&2 else 1.)
		var shift := run.orthogonal()*body.size[1-(side&1)]*unit*(((id>>4)&15)/15.-.5)*.5
		s.structures.append(Plate.Structure.new(id,Plate.MEDIUM if large else Plate.SMALL,center+Vector2i((run*offset+shift).round()),
			_survey_axis(heading,width),width,lerpf(.6,1.,((id>>14)&15)/15.)))
	return s.structures


static func _survey_axis(heading: Vector2,diameter: float) -> Vector2i:
	var best := Vector2i.RIGHT
	var score := -1.
	for candidate: Vector2i in Plate.AXES:
		var length := Vector2(candidate).length()
		if diameter<length*3. and candidate!=Vector2i.RIGHT: continue
		var fit := absf(heading.dot(Vector2(candidate)/length))
		if fit>score:
			score = fit
			best = candidate
	return best


# Every storey drawing touching one 8 x 8 bay block, in a fixed project
# order. Indices are world bays, wrapped onto the signed ring coordinate.
func block(i: int,k: int) -> Array:
	var key := Vector2i(i>>3,k>>3)
	if _blocks.has(key): return _blocks[key]
	var result := []
	_blocks[key] = result
	var low := key*Plate.BLOCK
	var cells := Rect2i(low,Vector2i.ONE*Plate.BLOCK)
	var x := low.x*Plate.BAY
	var z := low.y*Plate.BAY
	for b in range((z-29000)>>14,((z+31048)>>14)+1):
		for a in range((x-29000)>>14,((x+31048)>>14)+1):
			var s := site(a,b)
			if s.tier==WILD or absi(s.x)>Ring.X_LIMIT: continue
			for plan in structures(a,b):
				if not Rect2i(plan.anchor+plan.reach.position,plan.reach.size).intersects(cells): continue
				plan.engineer(world)
				var patches := plan.patches(low-plan.anchor)
				if not patches.is_empty(): result.append({"plan":plan,"patches":patches})
	return result


# X = build intensity, Y = settlement class, Z = later loss. Max over
# overlapping phases prevents spurious cuts down the middle of a district.
func sample(x: int,z: int,m: PackedFloat32Array) -> Vector3:
	if m[0]<=0.: return Vector3.ZERO
	x = Ring.along(x)
	var edge := 1.
	var tier := WILD
	# A rotated parcel can extend beyond a neighbouring 16 km tile.
	for j in range((z-29000)>>14,((z+29000)>>14)+1):
		for i in range((x-29000)>>14,((x+29000)>>14)+1):
			var s := site(i,j)
			if s.tier==WILD or abs(s.x)>Ring.X_LIMIT or abs(s.z-z)>s.radius*1.76 or abs(s.x-x)>s.radius*1.76: continue
			var distance := s.footprint(s.local(x,z))
			if distance<edge:
				edge = distance
				tier = s.tier
	if not tier: return Vector3.ZERO
	# Shift the damage field off exact kilometre-grid nodes. Otherwise
	# samples at 4096 m intervals all land on zeroes of the gradient noise.
	var worn := world._field(x,z,4096,450)
	var exposure := m[5]*.002
	var notch := edge>.68 and worn+exposure>.31+1.38*(1.-edge)
	var breach := worn+exposure>.73
	var intensity := 1.-.39*smoothstep(.68,1.,edge)
	return Vector3(intensity,tier,float(notch or breach))


func dry(x: int,z: int) -> bool:
	if abs(z)>=Ring.HALF or x< -Ring.X_LIMIT or x>=Ring.X_LIMIT: return false
	var k := Vector2i(x>>10,z>>10)
	if not land.has(k):
		land[k] = world.rises(k.x*1024+512,k.y*1024+512) \
			and not (world.land and world.land.drowned(k.x*1024+512,k.y*1024+512))
	return land[k]
