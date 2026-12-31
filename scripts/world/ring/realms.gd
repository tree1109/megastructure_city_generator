extends RefCounted
## The old realms, their districts and the names of towns. All of it follows
## from the seed and the place, a few trunk sections at a time, in any order.
## Leading towns are the capitals of districts, neighbouring districts form a
## realm, and land belongs to the capital that is easiest to reach from there.
const Net := preload("res://scripts/world/ring/trunk_network.gd")
const Pools := preload("res://scripts/world/ring/name_pools.gd")
const Charter := preload("res://scripts/world/ring/realm_charter.gd")
const Ring := Net.Ring
const CELL := 2*Net.CELL # Metres to a side of a square of land.
@warning_ignore("integer_division")
const COLUMNS := Net.SECTION/CELL
@warning_ignore("integer_division")
const ROWS := Ring.WIDTH/CELL
const BLOCK := 4 # Sections of land shared out at once.
const MARGIN := 2 # Sections looked at beyond either end.
const LIMIT := 7000. # Longest way to a capital, in kilometres of easy land.
const RIM := 1780000 # The Ring Office runs the land between here and the wall.
const PATCH := 2 # Sections with room for a realm in each of three rows.
const LANES := 3
const EMPTY := .15 # Share of patches without a realm of their own.
const REACH := 2300. # Kilometres from the seat of a realm to its farthest district.
const TURNS := 4 # A name comes back after this many sections at the earliest.
const NOBODY := -1
const STEPS := [Vector2i(1,0),Vector2i(-1,0),Vector2i(0,1),Vector2i(0,-1),Vector2i(1,1),Vector2i(-1,1),Vector2i(1,-1),Vector2i(-1,-1)]


class Realm:
	var key: Vector2i # Place of its seat. Rows of the charter have no seat.
	var name: String
	var pool: Pools.Pool
	var color: Color
	var x := 0 # Middle of its capitals.
	var z := 0


class District:
	var x: int # Its capital, as in Net.cities().
	var z: int
	var name: String
	var capital: String
	var code: String
	var realm: Realm


class Town:
	var x: int
	var z: int
	var name: String
	var major: bool
	var district: District # That it is the capital of.


# Who holds the land. One column more than the sections it covers.
class Land:
	var capitals: Array[Vector2i] = []
	var holder: PackedInt32Array # Number of a capital, by row and column.
	var height: PackedFloat32Array


static var _kept := {}
static var _making := {}
static var _gate := Mutex.new()
var net: Net
var world: Ring


func _init(source: Net) -> void:
	net = source
	world = net.region.world


static func section_of(x: int) -> int:
	return floori(float(Ring.along(x))/Net.SECTION)


static func canonical(index: int) -> int:
	@warning_ignore("integer_division")
	return posmod(index+Net.PERIOD/2,Net.PERIOD)-Net.PERIOD/2


# Nothing reaches through the wall where both ends of the ring meet.
static func _exists(index: int) -> bool:
	@warning_ignore("integer_division")
	return index>=-Net.PERIOD/2 and index<Net.PERIOD/2


func _once(token: Array,make: Callable) -> Variant:
	token.append(world.world_seed)
	while true:
		_gate.lock()
		var known = _kept.get(token)
		var busy := known==null and _making.has(token)
		if known==null and not busy: _making[token] = true
		_gate.unlock()
		if known!=null: return known
		if not busy: break
		# Another thread is at it.
		OS.delay_msec(4)
	var made = make.call()
	_gate.lock()
	if _kept.size()>900: _kept.clear()
	_kept[token] = made
	_making.erase(token)
	_gate.unlock()
	return made


# A number from 0 to 1 that belongs to a place.
func _roll(at: Vector2i,purpose: int,turn := 0) -> float:
	return float(hash([world.plain(world.world_seed),at,purpose,turn])%100003)/100003.


# Capitals of a section, by place. The value is the row of the charter, or null.
func capitals(index: int) -> Dictionary:
	return _once(["K",canonical(index)],_capitals.bind(canonical(index)))


func _capitals(index: int) -> Dictionary:
	var towns := net.cities(index)
	var known := {}
	if world.plain(world.world_seed)==Charter.SEED:
		for row in Charter.REALMS.size():
			for n in Charter.REALMS[row][3].size():
				var line: Array = Charter.REALMS[row][3][n]
				known[Vector2i(line[3],line[4])] = Vector2i(row,n)
	var found := {}
	var closed: bool = not known.is_empty() and index>=Charter.FIRST and index<=Charter.LAST
	for town in towns:
		var at := Vector2i(town[0],town[1])
		if known.has(at): found[at] = known[at]
		elif at in Charter.NEIGHBOURS if closed else town[2]: found[at] = null
	return found


# Seats of the realms that nobody wrote down, one to a patch at most.
func _seats(patch: int) -> Array:
	return _once(["P",patch],func():
		var found := []
		for lane in LANES:
			if _roll(Vector2i(patch,lane),1)<EMPTY: continue
			var wide := PATCH*Net.SECTION
			var tall := 2.*RIM/LANES
			var x := (patch+lerpf(.2,.8,_roll(Vector2i(patch,lane),2)))*wide
			var z := -RIM+(lane+lerpf(.2,.8,_roll(Vector2i(patch,lane),3)))*tall
			var best := INF
			var seat = null
			for s in PATCH:
				var towns := capitals(patch*PATCH+s)
				for at: Vector2i in towns:
					if towns[at]!=null or absi(at.y)>RIM or floori((at.y+RIM)/tall)!=lane: continue
					var away := Vector2(at.x-x,at.y-z).length()
					if away>=best: continue
					best = away
					seat = at
			if seat!=null: found.append(seat)
		return found)


# Seat of the realm that a capital outside the charter joins, or null.
func _seat_of(at: Vector2i) -> Variant:
	return _once(["J",at],func():
		var patch := floori(float(at.x)/(PATCH*Net.SECTION))
		var best := REACH
		var seat = false
		for p in range(patch-2,patch+3):
			if not _exists(p*PATCH): continue
			for other: Vector2i in _seats(p):
				var way := Vector2(other.x-at.x,other.y-at.y)*.001
				if way.length()>=best: continue
				# The sea counts more than twice.
				var steps := maxi(1,ceili(way.length()/48.))
				var wet := 0
				for n in steps:
					var spot := Vector2(way*(n+.5)/steps)*1000.
					if world.height_at(at.x+roundi(spot.x),at.y+roundi(spot.y))<=0.: wet += 1
				var cost := way.length()*(1.+1.3*wet/steps)
				if cost<best:
					best = cost
					seat = other
		return seat)


# Capitals of a realm by its seat, nearest first.
func _members(seat: Vector2i) -> Array:
	return _once(["M",seat],func():
		var patch := floori(float(seat.x)/(PATCH*Net.SECTION))
		var found := []
		for s in range((patch-2)*PATCH,(patch+3)*PATCH):
			if not _exists(s): continue
			var towns := capitals(s)
			for at: Vector2i in towns:
				if towns[at]==null and absi(at.y)<=RIM and _seat_of(at) is Vector2i and _seat_of(at)==seat: found.append([Vector2(at.x-seat.x,at.y-seat.y).length(),at])
		found.sort()
		return found.map(func(entry): return entry[1]))


# The realm of a capital. Null if it stands alone.
func realm(at: Vector2i) -> Realm:
	var row = capitals(section_of(at.x)).get(at)
	if row!=null: return _once(["R",row.x],_chartered.bind(row.x))
	var seat = _seat_of(at)
	return _once(["R",seat],_found.bind(seat)) if seat is Vector2i else null


func _middle(result: Realm,places: Array) -> Realm:
	var sum := Vector2.ZERO
	var from: Vector2i = places[0]
	for at: Vector2i in places: sum += Vector2(at-from)
	result.x = from.x+roundi(sum.x/places.size())
	result.z = from.y+roundi(sum.y/places.size())
	return result


func _chartered(row: int) -> Realm:
	var line: Array = Charter.REALMS[row]
	var result := Realm.new()
	result.key = Vector2i(row,0)
	result.name = line[0]
	result.pool = Pools.named(line[1])
	result.color = Color(line[2])
	return _middle(result,line[3].map(func(entry): return Vector2i(entry[3],entry[4])))


func _found(seat: Vector2i) -> Realm:
	var result := Realm.new()
	result.key = seat
	result.pool = Pools.choose(Pools.flavour(world,seat.x,seat.y),_roll(seat,4))
	var patch := floori(float(seat.x)/(PATCH*Net.SECTION))
	var lane := _seats(patch).find(seat)
	# Neighbours differ in hue.
	result.color = Color.from_hsv(fposmod((posmod(patch,64)*LANES+floori((seat.y+RIM)*LANES/(2.*RIM)))*.381966,1.),.52,.86)
	# First parts are dealt out to patches in turn, and within one to its rows.
	var parts := Array(result.pool.realms).filter(func(part): return _free(part,true))
	var known := world.plain(world.world_seed)
	parts.sort_custom(func(a,b): return hash([known,a])<hash([known,b]))
	var part: String = parts[(posmod(patch,5)*LANES+lane)%parts.size()]
	result.name = part+result.pool.orders[floori(_roll(seat,5)*result.pool.orders.size())]
	return _middle(result,_members(seat))


# The charter keeps its own names.
func _free(name: String,first_part := false) -> bool:
	if world.plain(world.world_seed)!=Charter.SEED: return true
	for row in Charter.REALMS:
		if first_part:
			if row[0].begins_with(name): return false
		elif row[3].any(func(line): return name==line[0] or name==line[1]): return false
	return true


# May a section use this name? Its neighbours never do.
static func _turn(name: String,index: int) -> bool:
	return hash(name)%TURNS==posmod(index,TURNS)


# Capitals of a section with their districts, by place.
func districts(index: int) -> Dictionary:
	return _once(["D",canonical(index)],_districts.bind(canonical(index)))


# Names away from the capitals of realms are like those around.
func _speech(at: Vector2i) -> Pools.Pool:
	var home = holder(at.x,at.y)
	var state: Realm = realm(home) if home is Vector2i else null
	return state.pool if state else Pools.choose(Pools.flavour(world,at.x,at.y),_roll(at,4))


func _name_town(at: Vector2i,pool: Pools.Pool,index: int,used: Dictionary) -> String:
	var low := INF
	for d in [Vector2i.ZERO,Vector2i(24000,0),Vector2i(-24000,0),Vector2i(0,24000),Vector2i(0,-24000)]: low = minf(low,world.height_at(at.x+d.x,at.y+d.y))
	var ends := pool.ends[Pools.SEA if low<0. else Pools.HILLS if low>1300. else Pools.PLAIN]
	for turn in 1200:
		var stem := pool.stems[floori(_roll(at,6,turn)*pool.stems.size())]
		var name := stem+ends[floori(_roll(at,7,turn)*ends.size())]
		# Different beginnings as long as there are any.
		if used.has(name) or (turn<300 and used.has(stem)): continue
		if not _turn(name,index) or not Pools.sound(name) or not _free(name): continue
		used[name] = true
		used[stem] = true
		return name
	return "新"+pool.stems[floori(_roll(at,6)*pool.stems.size())]


func _districts(index: int) -> Dictionary:
	var towns := capitals(index)
	var found := {}
	var used := {}
	for at: Vector2i in towns:
		var result := District.new()
		result.x = at.x
		result.z = at.y
		found[at] = result
		if absi(at.y)>RIM:
			result.capital = _name_town(at,_speech(at),index,used)
			result.name = "壁下直轄帶"
			continue
		result.realm = realm(at)
		if towns[at]!=null:
			var line: Array = Charter.REALMS[towns[at].x][3][towns[at].y]
			result.name = line[0]
			result.capital = line[1]
			result.code = line[2]
			continue
		var pool := result.realm.pool if result.realm else _speech(at)
		result.capital = _name_town(at,pool,index,used)
		result.name = _name_district(result,pool,index,used)
	return found


func _name_district(district: District,pool: Pools.Pool,index: int,used: Dictionary) -> String:
	var at := Vector2i(district.x,district.z)
	if pool.directions and district.realm:
		# The first district in every direction from the seat gets its name.
		var taken := {}
		for other: Vector2i in _members(district.realm.key):
			var way := other-district.realm.key
			var word := "中" if way==Vector2i.ZERO else ("東" if way.x>0 else "西") if absi(way.x)>absi(way.y) else "南" if way.y>0 else "朔"
			if other==at and not taken.has(word): return word+district.realm.name[0]
			taken[word] = true
	for land in pool.lands:
		for stem in pool.stems:
			var name := stem+land.strip_edges()
			if not district.capital.begins_with(stem) or name==district.capital or used.has(name): continue
			if not _turn(name,index) or not Pools.sound(name) or not _free(name): continue
			used[name] = true
			return name
	return district.capital+pool.lands[0] if pool.lands[0] else district.capital


# Number of a district: its ring section, then its place counted from the
# middle of the ring outwards. Numbers of the charter come first.
func code(at: Vector2i) -> String:
	var known: District = districts(section_of(at.x)).get(at)
	if not known: return ""
	if known.code: return known.code
	var part := floori(float(at.x)/Ring.WIDTH)
	if absi(at.y)>RIM: return office(part,at.y)
	var order: Array = _once(["N",part],func():
		var found := []
		for s in range(floori(float(part)*Ring.WIDTH/Net.SECTION),ceili(float(part+1)*Ring.WIDTH/Net.SECTION)):
			if not _exists(s): continue
			var towns := capitals(s)
			for other: Vector2i in towns:
				if absi(other.y)<=RIM and floori(float(other.x)/Ring.WIDTH)==part: found.append([int(towns[other]==null),absi(other.x),other])
		found.sort()
		return found.map(func(entry): return entry[2]))
	return "%s-%02d"%[ring_part(part),order.find(at)+1]


static func ring_part(part: int) -> String:
	return "K%d"%part if part>=0 else "N%d"%-part


# Number of the strip below a wall.
static func office(part: int,z: int) -> String:
	return "%s-W%d"%[ring_part(part),1 if z<0 else 2]


# All towns of a section that Net.cities() has, with their names.
func towns(index: int) -> Array:
	return _once(["T",canonical(index)],_towns.bind(canonical(index)))


func _towns(index: int) -> Array:
	var leading := districts(index)
	var used := {}
	for at in leading:
		var district: District = leading[at]
		used[district.capital] = true
		used[district.name] = true
		for pool in Pools.all:
			for stem in pool.stems: if district.capital.begins_with(stem): used[stem] = true
	var found := []
	for city in net.cities(index):
		var town := Town.new()
		town.x = city[0]
		town.z = city[1]
		town.major = city[2]
		var at := Vector2i(town.x,town.z)
		town.district = leading.get(at)
		if town.district: town.name = town.district.capital
		else:
			town.name = _name_town(at,_speech(at),index,used)
		found.append(town)
	return found


# The nearest capital by land and sea, or null where all are too far. It has
# no say below the walls, but people there speak alike.
func holder(x: int,z: int) -> Variant:
	var s := section_of(x)
	var home := land(s)
	var n := home.holder[cell(x,z)]
	return home.capitals[n] if n>=0 else null


# Number of a place in the arrays of the land around it.
static func cell(x: int,z: int) -> int:
	x = Ring.along(x)
	var start := floori(float(section_of(x))/BLOCK)*BLOCK*Net.SECTION
	@warning_ignore("integer_division")
	return clampi((z+Ring.HALF)/CELL,0,ROWS-1)*(BLOCK*COLUMNS+1)+(x-start)/CELL


func land(index: int) -> Land:
	var block := floori(float(canonical(index))/BLOCK)
	return _once(["G",block],_share.bind(block))


func _heights(index: int) -> PackedFloat32Array:
	return _once(["H",index],func():
		var found := PackedFloat32Array()
		found.resize(COLUMNS*ROWS)
		@warning_ignore("integer_division")
		for j in ROWS:
			for i in COLUMNS: found[j*COLUMNS+i] = world.height_at(index*Net.SECTION+i*CELL+CELL/2,j*CELL-Ring.HALF+CELL/2)
		return found)


# Hand out the land from all capitals at once. Hills, slopes and water slow it
# down. Every block looks far enough to find what its neighbours find.
func _share(block: int) -> Land:
	var first := block*BLOCK-MARGIN
	var last := block*BLOCK+BLOCK+MARGIN
	while not _exists(first): first += 1
	while not _exists(last-1): last -= 1
	var wide := (last-first)*COLUMNS
	var height := PackedFloat32Array()
	height.resize(wide*ROWS)
	for s in range(first,last):
		var part := _heights(s)
		for j in ROWS:
			var from := j*COLUMNS
			var to := j*wide+(s-first)*COLUMNS
			for i in COLUMNS: height[to+i] = part[from+i]
	var price := PackedFloat32Array()
	price.resize(wide*ROWS)
	for j in ROWS:
		for i in wide:
			var n := j*wide+i
			var h := height[n]
			if h<=0.: price[n] = 9. if h<Net.DEEP else 3.2
			else:
				var a := height[n-1 if i else n]-height[n+1 if i<wide-1 else n]
				var b := height[n-wide if j else n]-height[n+wide if j<ROWS-1 else n]
				price[n] = 1.+maxf(h-900.,0.)/260.+maxf(sqrt(a*a+b*b)/(2.*CELL)-.003,0.)*200.
	var result := Land.new()
	var cost := PackedFloat32Array()
	cost.resize(wide*ROWS)
	cost.fill(INF)
	# A sum has to be rounded like the costs it is held against. Otherwise level
	# land, where every way costs the same, queues its cells again without end.
	var single := PackedFloat32Array([0.])
	var owner := PackedInt32Array()
	owner.resize(wide*ROWS)
	owner.fill(NOBODY)
	# No step is shorter than a ring of cells, so each ring is final in turn.
	var ring := CELL*.001
	var rings: Array[PackedInt32Array] = []
	for n in ceili(LIMIT/ring)+1: rings.append(PackedInt32Array())
	for s in range(first,last):
		for at: Vector2i in capitals(s):
			if absi(at.y)>RIM: continue
			@warning_ignore("integer_division")
			var n := (at.y+Ring.HALF)/CELL*wide+(at.x-first*Net.SECTION)/CELL
			cost[n] = 0.
			owner[n] = result.capitals.size()
			result.capitals.append(at)
			rings[0].append(n)
	for k in rings.size():
		for n in rings[k]:
			var own := cost[n]
			if own<k*ring: continue
			var i := n%wide
			@warning_ignore("integer_division")
			var j := n/wide
			for d: Vector2i in STEPS:
				if i+d.x<0 or i+d.x>=wide or j+d.y<0 or j+d.y>=ROWS: continue
				var m := n+d.y*wide+d.x
				if cost[m]<=own: continue
				var sum := own+(price[n]+price[m])*.5*ring*(1.41421356 if d.x and d.y else 1.)
				if world.land:
					single[0] = sum
					sum = single[0]
				if sum>=cost[m] or sum>=LIMIT: continue
				cost[m] = sum
				owner[m] = owner[n]
				rings[int(sum/ring)].append(m)
	var out := BLOCK*COLUMNS+1
	var skip := (block*BLOCK-first)*COLUMNS
	result.holder.resize(out*ROWS)
	result.height.resize(out*ROWS)
	for j in ROWS:
		for i in out:
			var n := j*wide+mini(skip+i,wide-1)
			result.holder[j*out+i] = owner[n]
			result.height[j*out+i] = height[n]
	return result
