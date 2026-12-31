extends RefCounted
## Plan of the elevated trunk network. Main roads follow the ring in two lanes,
## part around seas and mountains and join again. The ring is planned in
## sections. Neighbouring sections meet in the same towns, and whatever would
## stay cut off gets the cheapest link, over the sea if need be. So the trunk
## never ends anywhere, and any place finds its lines from a few sections.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Urban := preload("res://scripts/world/ring/urban_region.gd")
const CELL := 8192
const ACROSS := Ring.WIDTH/CELL
const COLUMNS := 80
const SECTION := COLUMNS*CELL
const PERIOD := Ring.LENGTH/SECTION
const EXTRA := 21 # Columns a road may stray past either end of its section.
const SPAN := COLUMNS+2*EXTRA+1
const LANES := [-950.,950.] # Main roads, kilometres from the middle.
const RAILS := [0.]
const ROAD := 1
const RAIL := 2
const BRANCH := 4
const DEEP := -170.
const LONGEST := 70. # Kilometres of sea a lane crosses if land would do.
const SIDE := 620. # Cost of the longest branch.
const EASE := 20 # Rounds of smoothing, each reaching one cell farther.
const GLIDE := 60 # The same for rails on their own.
const TILE := 5 # Cells to one side of the squares that divide lines.
const BLOCK := 8 # Settlement tiles in a block of the town survey.
const FREE := 6. # Keeps every price above the straight distance.
const AROUND := [Vector2i(1,0),Vector2i(0,1),Vector2i(1,1),Vector2i(-1,1),Vector2i(2,1),Vector2i(1,2),Vector2i(-1,2),Vector2i(-2,1)]


class Section:
	var index: int
	var links: Dictionary[Vector4i,int] = {} # Cells from its west end, to kind.
	var gates: Dictionary[Vector2i,bool] = {}
	var rails: Array[Vector2i] = [] # Where high speed rail enters and leaves.


# One stretch between two cells or forks, within one square of TILE cells.
class Line:
	var key: Vector4i # First two cells. Unique on the whole ring.
	var kind: int
	var x: int # World metres of the first point.
	var z: int
	var points := PackedVector2Array() # Metres from there.
	var ends: Array[Vector2i] = [Vector2i.ZERO,Vector2i.ZERO] # World cells. Lines meet where they share one.
	var gates := [false,false] # Is that the town between two sections?


# Where lines meet, end, change kind or enter a city between two sections.
class Joint:
	var cell: Vector2i
	var x: int
	var z: int
	var gate := false
	var arms := [] # Line, which end of it (0 or 1), heading away from here.

	func kinds() -> int:
		var all := 0
		for arm in arms: all |= arm[0].kind
		return all


static var _kept := {}
static var _making := {}
static var _gate := Mutex.new()
var region: Urban
var hurry := false # Plan several sections at once, on threads of their own.
var mark := "" # Keeps what another kind of network remembers apart.
var stretch := 12. # Cells a line may reach past the ends of its section.
var _score := {}
var _blocks := {}
var _tops := {}
var _seas := {}


func _init(source: Urban) -> void:
	region = source


# Lines near an area given in world metres.
func near(x: int,z: int,size: Vector2,reach := 0.) -> Array[Line]:
	var found: Array[Line] = []
	var area := Rect2(Vector2.ZERO,size).grow(reach)
	var first := floori((x-reach-stretch*CELL)/SECTION)
	var last := floori((x+size.x+reach+stretch*CELL)/SECTION)
	if hurry: _prepare(first-1,last+1)
	for s in range(first,last+1):
		for line: Line in lines(s):
			# The short way round the ring.
			var dx := posmod(line.x-x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
			var box := Rect2(line.points[0],Vector2.ZERO)
			for p in line.points: box = box.expand(p)
			box.position += Vector2(dx,line.z-z)
			if box.grow(1.).intersects(area): found.append(line)
	return found


# Leading towns of one section: world position of the cell, and whether each
# leads a whole region. Most of them lie on a line, the others off the network.
func cities(index: int) -> Array:
	index = posmod(index+(PERIOD>>1),PERIOD)-(PERIOD>>1)
	return _remember([region.world.world_seed,"C",index],_cities.bind(index))


func _cities(index: int) -> Array:
	var major := {}
	for town in _towns(index,0,COLUMNS,260000.,1500.): major[town[1]] = true
	return _towns(index,0,COLUMNS,110000.,300.).map(func(town):
		var at: Vector2i = town[1]+Vector2i(index*COLUMNS,0)
		return [Ring.along(at.x*CELL+(CELL>>1)),at.y*CELL+(CELL>>1),major.has(town[1])])


# Meeting points among lines. Pass lines gathered with a reach of 60 km or more,
# for every arm to be known. Plain divisions of one long line are left out.
static func joints(among: Array[Line]) -> Array[Joint]:
	var found := {}
	for line in among:
		for far in 2:
			var cell := line.ends[far]
			if not found.has(cell):
				var joint := Joint.new()
				joint.cell = cell
				var p := line.points[-1] if far else line.points[0]
				joint.x = Ring.along(line.x+roundi(p.x))
				joint.z = line.z+roundi(p.y)
				found[cell] = joint
			var away := line.points[-2]-line.points[-1] if far else line.points[1]-line.points[0]
			found[cell].arms.append([line,far,away.normalized()])
			if line.gates[far]: found[cell].gate = true
	var result: Array[Joint] = []
	for joint: Joint in found.values():
		if joint.gate or joint.arms.size()!=2 or joint.arms[0][0].kind!=joint.arms[1][0].kind: result.append(joint)
	return result


static func _remember(token: Array,make: Callable) -> Variant:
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
	if _kept.size()>480: _kept.clear()
	_kept[token] = made
	_making.erase(token)
	_gate.unlock()
	return made


func _prepare(first: int,last: int) -> void:
	var open := []
	_gate.lock()
	for s in range(first,last+1):
		if not _kept.has([region.world.world_seed,mark+"S",posmod(s+(PERIOD>>1),PERIOD)-(PERIOD>>1)]): open.append(s)
	_gate.unlock()
	var threads: Array[Thread] = []
	var nets := [] # A thread does not keep its object.
	for s: int in open.slice(1):
		# Surveys fill caches as they go, so each needs its own.
		var net = get_script().new(Urban.new(Ring.new(region.world.world_seed)))
		nets.append(net)
		threads.append(Thread.new())
		threads[-1].start(net.section.bind(s))
	if open: section(open[0])
	for thread in threads: thread.wait_to_finish()


func section(index: int) -> Section:
	index = posmod(index+(PERIOD>>1),PERIOD)-(PERIOD>>1)
	return _remember([region.world.world_seed,mark+"S",index],_plan.bind(index))


func lines(index: int) -> Array[Line]:
	index = posmod(index+(PERIOD>>1),PERIOD)-(PERIOD>>1)
	return _remember([region.world.world_seed,mark+"L",index],_draw.bind(index))


# Towns. Built area within 40 km ranks a site; the leading ones within some
# distance of each other are found without looking any farther.
func _site(i: int,j: int) -> Urban.Site:
	return region.site(i,j)


func _weight(i: int,j: int) -> float:
	var key := Vector2i(i,j)
	if _score.has(key): return _score[key]
	var home := _site(i,j)
	var sum := 0.
	if home.tier>=Urban.TOWN:
		var known := region.sites
		for b in range(j-3,j+4):
			for a in range(i-3,i+4):
				var s: Urban.Site = known.get(Vector2i(a,b))
				if not s: s = region.site(a,b)
				if not s.tier or Vector2(s.x-home.x,s.z-home.z).length_squared()>1.6e9: continue
				sum += s.radius*s.radius*1.e-6*(1. if s.tier>=Urban.CITY else .6)
		sum += home.id%1000*.001
	_score[key] = sum
	return sum


func _block(a: int,b: int) -> Array:
	var key := Vector2i(a,b)
	if _blocks.has(key): return _blocks[key]
	var found := []
	for j in range(b*BLOCK,(b+1)*BLOCK):
		if absi(j*2+1)*Urban.TILE>=Ring.WIDTH: continue
		for i in range(a*BLOCK,(a+1)*BLOCK):
			if _site(i,j).tier>=Urban.TOWN: found.append([_weight(i,j),Vector2i(i,j)])
	found.sort()
	found.reverse()
	_blocks[key] = found
	return found


func _leading(tile: Vector2i,own: float,reach: float) -> bool:
	var s := _site(tile.x,tile.y)
	var r := ceili(reach/(BLOCK*Urban.TILE))
	var home := Vector2i(floori(float(tile.x)/BLOCK),floori(float(tile.y)/BLOCK))
	for b in range(home.y-r,home.y+r+1):
		for a in range(home.x-r,home.x+r+1):
			for other in _block(a,b):
				if other[0]<=own: break
				if _site(other[1].x,other[1].y).local(s.x,s.z).length()<=reach: return false
	return true


# Leading towns with their place in cells from the west end of a section.
func _towns(index: int,from: int,to: int,reach: float,least: float) -> Array:
	var found := []
	var origin := index*SECTION
	var wide := BLOCK*Urban.TILE
	for b in range(-(Ring.HALF/wide)-1,Ring.HALF/wide+1):
		for a in range(floori(float(origin+from*CELL)/wide),floori(float(origin+to*CELL)/wide)+1):
			var rows := _block(a,b)
			for row in rows:
				if row[0]<=least: break
				var token := [row[1],reach]
				if not _tops.has(token): _tops[token] = _leading(row[1],row[0],reach)
				if not _tops[token]: continue
				var s := _site(row[1].x,row[1].y)
				var cell := Vector2i(floori(float(s.x-origin)/CELL),floori(float(s.z)/CELL))
				if cell.x>=from and cell.x<to and absi(s.z)<2040000: found.append([row[0],cell])
	return found


# Towns where the lanes pass from one section to the next.
func _gates(index: int,at: int,towns: Array,lanes: Array,reach: float) -> Array:
	var found := []
	for lane: float in lanes:
		var best := -INF
		var where = null
		for width: float in [reach,reach*2.,INF]:
			for town in towns:
				var dx := absf(town[1].x-at)*CELL*.001
				var dz := absf(town[1].y*CELL*.001-lane)
				if dx>=150. or dz>=width: continue
				var value := minf(town[0],5200.)-9.*dx-5.*dz-_shut(index,town[1])
				if value>best:
					best = value
					where = town[1]
			if where!=null: break
		if where==null:
			# Nobody lives here. Land close to the lane will do.
			for j in range(6,ACROSS-6):
				var row := j-(ACROSS>>1)
				var h := region.world.height_at((index*COLUMNS+at)*CELL+(CELL>>1),row*CELL+(CELL>>1))
				var value := -absf(row*CELL*.001-lane)-(4000. if h<=0. else 0.)-(8000. if h<DEEP else 0.)
				if value>best:
					best = value
					where = Vector2i(at,row)
		found.append(where)
	return found


# A town with water on either side of it along the ring makes a poor gate.
func _shut(index: int,cell: Vector2i) -> float:
	var token := [index*COLUMNS+cell.x,cell.y]
	if not _seas.has(token):
		var worst := 0
		for side: int in [-1,1]:
			var wet := 0
			for n in range(1,31):
				if not region.world.rises((index*COLUMNS+cell.x+side*n)*CELL+(CELL>>1),cell.y*CELL+(CELL>>1)): wet += 1
			worst = maxi(worst,wet)
		_seas[token] = worst*110.
	return _seas[token]


# Prices on a grid of one section, and the paths found on it.
class Survey:
	var star := AStar2D.new()
	var price := PackedFloat32Array()
	var height := PackedFloat32Array()
	var links: Dictionary[Vector2i,bool] = {}
	var beside: Dictionary[int,PackedInt32Array] = {}
	var root := {}

	static func id(cell: Vector2i) -> int:
		return (cell.y+(ACROSS>>1))*SPAN+cell.x+EXTRA

	static func cell_of(n: int) -> Vector2i:
		@warning_ignore("integer_division")
		return Vector2i(n%SPAN-EXTRA,n/SPAN-(ACROSS>>1))

	func lead(n: int) -> int:
		while root[n]!=n: n = root[n]
		return n

	func set_out(aniso: float) -> void:
		star.reserve_space(SPAN*ACROSS)
		for j in ACROSS:
			for i in SPAN: star.add_point(j*SPAN+i,Vector2(i,j*aniso)*CELL*.001,price[j*SPAN+i]*FREE)
		for j in ACROSS:
			for i in SPAN:
				for d: Vector2i in AROUND:
					if j+d.y<ACROSS and i+d.x>=0 and i+d.x<SPAN: star.connect_points(j*SPAN+i,(j+d.y)*SPAN+i+d.x)

	# The same graph again for another kind of line.
	func take(other: Survey,aniso: float) -> void:
		star = other.star
		for n in price.size():
			star.set_point_position(n,Vector2(n%SPAN,(n/SPAN)*aniso)*CELL*.001)
			star.set_point_weight_scale(n,price[n]*FREE)

	func path(from: int,to: int) -> PackedInt64Array:
		return star.get_id_path(from,to)

	func close(a: int,b: int) -> Array:
		# The way along built links, if it is only a few steps.
		var via := {a:-1}
		var edge := [a]
		for step in 5:
			var next := []
			for n: int in edge:
				for m in beside.get(n,PackedInt32Array()):
					if via.has(m): continue
					via[m] = n
					if m==b:
						var way := [b]
						while way[-1]!=a: way.append(via[way[-1]])
						return way
					next.append(m)
			edge = next
		return []

	func lay(way: Array,discount: float) -> void:
		for n: int in way: if not root.has(n): root[n] = n
		for k in range(1,way.size()):
			var a: int = way[k-1]
			var b: int = way[k]
			if beside.has(a) and beside.has(b) and not close(a,b).is_empty(): continue
			links[Vector2i(mini(a,b),maxi(a,b))] = true
			for pair in [[a,b],[b,a]]:
				var list: PackedInt32Array = beside.get(pair[0],PackedInt32Array())
				list.append(pair[1])
				beside[pair[0]] = list
			root[lead(a)] = lead(b)
		for n: int in way: star.set_point_weight_scale(n,price[n]*FREE*discount)

	# Cheapest links until all of it hangs together.
	func join(discount: float) -> void:
		while true:
			var parts := {}
			for n: int in root:
				var r := lead(n)
				if not parts.has(r): parts[r] = []
				parts[r].append(n)
			if parts.size()<2: return
			var least: Array = []
			var names := parts.keys()
			names.sort_custom(func(a,b): return a<b if parts[a].size()==parts[b].size() else parts[a].size()<parts[b].size())
			for n: int in root: star.set_point_weight_scale(n,1.)
			var best := INF
			for other in names.slice(1):
				var way := path(parts[names[0]][0],parts[other][0])
				# Only the open stretch between two parts is new.
				var last := 0
				for k in way.size(): if root.has(way[k]) and lead(way[k])==names[0]: last = k
				var end := last+1
				while end<way.size()-1 and not root.has(way[end]): end += 1
				var cost := 0.
				for k in range(last+1,end+1): cost += price[way[k]]*star.get_point_position(way[k]).distance_to(star.get_point_position(way[k-1]))
				if cost<best:
					best = cost
					least = Array(way.slice(last,end+1))
			for n: int in root: star.set_point_weight_scale(n,price[n]*FREE*discount)
			lay(least,discount)


# Ground under the cells of one section. Roads, rails and freight all read it.
func _heights(index: int) -> PackedFloat32Array:
	return _remember([region.world.world_seed,"H",index],func() -> PackedFloat32Array:
		var found := PackedFloat32Array()
		var origin := index*SECTION
		for j in ACROSS:
			for i in SPAN: found.append(region.world.height_at(origin+(i-EXTRA)*CELL+(CELL>>1),(j-(ACROSS>>1))*CELL+(CELL>>1)))
		return found)


func _plan(index: int) -> Section:
	var result := Section.new()
	result.index = index
	var road := Survey.new()
	road.height = _heights(index)
	var towns := _towns(index,-EXTRA,COLUMNS+EXTRA+1,110000.,300.)
	var cities := _towns(index,-EXTRA-14,COLUMNS+EXTRA+15,260000.,1500.)
	_prices(road,cities,false)
	road.set_out(1.7)
	var starts := _gates(index,0,towns,LANES,520.)
	var ends := _gates(index,COLUMNS,towns,LANES,520.)
	_lanes(road,starts,ends)
	for cell in starts+ends: result.gates[cell] = true
	# Branches from the cities that the main roads miss.
	for n: int in road.root: road.star.set_point_weight_scale(n,1.)
	var built := road.root.duplicate()
	var hub: int = built.keys()[0]
	var apart := []
	for city in cities:
		var cell: Vector2i = city[1]
		if cell.x<0 or cell.x>=COLUMNS or built.has(Survey.id(cell)): continue
		var way := []
		var cost := 0.
		for n in road.path(Survey.id(cell),hub):
			if not way.is_empty(): cost += road.price[n]*road.star.get_point_position(n).distance_to(road.star.get_point_position(way[-1]))
			way.append(n)
			if built.has(n): break
		if cost<SIDE: apart.append([cost,cell,way])
	apart.sort()
	var spurs := {}
	for item in apart:
		var way: Array = item[2]
		for k in range(1,way.size()):
			spurs[Vector2i(mini(way[k-1],way[k]),maxi(way[k-1],way[k]))] = true
			if built.has(way[k]): break
		for n: int in way: built[n] = n
	# Rails keep their own way, but share the bridges and the entry to a city.
	var hubs := _towns(index,-EXTRA-14,COLUMNS+EXTRA+15,350000.,3000.)
	var rail := Survey.new()
	rail.height = road.height
	_prices(rail,hubs,true)
	var urban := {}
	for city in cities:
		for dj in range(-4,5):
			for di in range(-4,5): if di*di+dj*dj<24: urban[city[1]+Vector2i(di,dj)] = true
	var beside := {}
	for n: int in road.root:
		var cell := Survey.cell_of(n)
		for dj in range(-3,4):
			for di in range(-3,4): if di*di+dj*dj<16: beside[cell+Vector2i(di,dj)] = true
	for cell: Vector2i in beside:
		if cell.x< -EXTRA or cell.x>=SPAN-EXTRA or absi(cell.y)>=ACROSS>>1 or urban.has(cell): continue
		if rail.height[Survey.id(cell)]>0.: rail.price[Survey.id(cell)] *= 1.6
	for n: int in road.root:
		if rail.height[n]<=0. or urban.has(Survey.cell_of(n)): rail.price[n] *= .45
	rail.take(road,1.5)
	starts = _gates(index,0,towns,RAILS,450.)
	ends = _gates(index,COLUMNS,towns,RAILS,450.)
	_lanes(rail,starts,ends)
	result.rails = [starts[0],ends[0]]
	for cell in starts+ends: result.gates[cell] = true
	for link: Vector2i in road.links: _add(result,link.x,link.y,ROAD)
	for link: Vector2i in spurs: if not road.links.has(link): _add(result,link.x,link.y,BRANCH)
	for link: Vector2i in rail.links:
		# Next to a road already: use its very course.
		var way := road.close(link.x,link.y) if road.root.has(link.x) and road.root.has(link.y) else []
		if way.is_empty(): way = [link.x,link.y]
		for k in range(1,way.size()): _add(result,way[k-1],way[k],RAIL)
	return result


static func _add(result: Section,a: int,b: int,kind: int) -> void:
	var p := Survey.cell_of(mini(a,b))
	var q := Survey.cell_of(maxi(a,b))
	var key := Vector4i(p.x,p.y,q.x,q.y)
	result.links[key] = result.links.get(key,0)|kind


func _lanes(survey: Survey,starts: Array,ends: Array) -> void:
	for k in starts.size():
		var a := Survey.id(starts[k])
		var b := Survey.id(ends[k])
		var way := survey.path(a,b)
		var sea := 0
		var most := 0
		for n in way:
			sea = sea+1 if survey.height[n]<0. else 0
			most = maxi(most,sea)
		if most*CELL*.001<LONGEST: survey.lay(Array(way),.35)
		for n: int in [a,b]: if not survey.root.has(n): survey.root[n] = n
	survey.join(.35)


# Slopes, heights and water. Towns draw a line towards them.
func _prices(survey: Survey,towns: Array,rail: bool) -> void:
	var h := survey.height
	for j in ACROSS:
		for i in SPAN:
			var n := j*SPAN+i
			var y := h[n]
			var cost := 1.
			if y>0.:
				var slope := Vector2(h[n+int(i<SPAN-1)]-h[n-int(i>0)],h[n+SPAN*int(j<ACROSS-1)]-h[n-SPAN*int(j>0)]).length()/(2.*CELL)
				cost += maxf(0.,slope-.006)*(70. if rail else 130.)+maxf(0.,y-1500.)/(500. if rail else 350.)
			elif y<DEEP: cost = 27.5+(DEEP-y)/500.
			else: cost = 5.6
			if absi(j-(ACROSS>>1))>ACROSS/2-8: cost = 400.
			survey.price.append(cost)
	for town in towns:
		var at: Vector2i = town[1]
		for dj in range(-13,14):
			for di in range(-13,14):
				var cell := at+Vector2i(di,dj)
				var away := Vector2(di,dj).length()*CELL*.001
				if away>=110. or cell.x< -EXTRA or cell.x>=SPAN-EXTRA or absi(cell.y)>=ACROSS>>1: continue
				survey.price[Survey.id(cell)] *= 1.-.5*exp(-pow(away/45.,2.))


# Round off the grid. Every cell gets one place and one heading, whichever
# line or section asks, so lines always meet end to end.
func _draw(index: int) -> Array[Line]:
	var beside: Dictionary[Vector2i,Dictionary] = {}
	var fixed := {}
	for d in [-1,0,1]:
		var part := section(index+d)
		var shift := Vector2i(d*COLUMNS,0)
		for cell in part.gates: fixed[cell+shift] = true
		for link in part.links:
			var a := Vector2i(link.x,link.y)+shift
			var b := Vector2i(link.z,link.w)+shift
			for pair in [[a,b],[b,a]]:
				if not beside.has(pair[0]): beside[pair[0]] = {}
				beside[pair[0]][pair[1]] = beside[pair[0]].get(pair[1],0)|part.links[link]
	_tidy(beside,fixed)
	var place := {}
	for cell in beside: place[cell] = Vector2(cell)+Vector2(.5,.5)
	var glide := beside.keys().filter(func(cell): return beside[cell].values().all(func(kind): return kind==RAIL))
	for turn in GLIDE:
		var next := {}
		for cell in (beside.keys() if turn<EASE else glide):
			var p: Vector2 = place[cell]
			var sum := Vector2.ZERO
			for other in beside[cell]: sum += place[other]
			next[cell] = p if beside[cell].size()==1 else p.lerp(sum/beside[cell].size(),.5)
		place.merge(next,true)
	var result: Array[Line] = []
	var done := {}
	# Start from forks, changes of kind and the edges of squares.
	for a: Vector2i in beside:
		for b: Vector2i in beside[a]:
			var kind: int = beside[a][b]
			if done.has(Vector4i(a.x,a.y,b.x,b.y)) or not (fixed.has(a) or _ends(beside,a)): continue
			var cells: Array[Vector2i] = [a,b]
			while not (fixed.has(cells[-1]) or _ends(beside,cells[-1])):
				for other: Vector2i in beside[cells[-1]]:
					if other!=cells[-2]:
						cells.append(other)
						break
			for k in range(1,cells.size()):
				done[Vector4i(cells[k-1].x,cells[k-1].y,cells[k].x,cells[k].y)] = true
				done[Vector4i(cells[k].x,cells[k].y,cells[k-1].x,cells[k-1].y)] = true
			# From the smaller end. The section that has it keeps the line.
			if cells[-1]<cells[0]: cells.reverse()
			if cells[0].x<0 or cells[0].x>=COLUMNS: continue
			var line := Line.new()
			line.kind = kind
			line.gates = [fixed.has(cells[0]),fixed.has(cells[-1])]
			_run(line,index,cells,beside,place)
			result.append(line)
	return result


# Fill in where a line is, from its cells and their places.
func _run(line: Line,index: int,cells: Array[Vector2i],beside: Dictionary,place: Dictionary) -> void:
	var world := posmod(index*COLUMNS+cells[0].x+PERIOD*COLUMNS/2,PERIOD*COLUMNS)-PERIOD*COLUMNS/2
	line.key = Vector4i(world,cells[0].y,cells[1].x-cells[0].x,cells[1].y-cells[0].y)
	line.ends = [Vector2i(world,cells[0].y),Vector2i(posmod(world+cells[-1].x-cells[0].x+PERIOD*COLUMNS/2,PERIOD*COLUMNS)-PERIOD*COLUMNS/2,cells[-1].y)]
	var start: Vector2 = place[cells[0]]
	var corner := Vector2(roundf(start.x*CELL),roundf(start.y*CELL))
	line.x = Ring.along(index*SECTION+int(corner.x))
	line.z = int(corner.y)
	for k in range(1,cells.size()):
		var p: Vector2 = place[cells[k-1]]
		var q: Vector2 = place[cells[k]]
		var reach := p.distance_to(q)
		var u := _heading(beside,place,cells[k-1],cells[k])*reach
		var v := -_heading(beside,place,cells[k],cells[k-1])*reach
		for n in range(0 if k==1 else 1,9):
			var t := n/8.
			var s := 1.-t
			line.points.append((p*(s*s*(1.+2.*t))+u*(s*s*t)+q*(t*t*(3.-2.*t))-v*(t*t*s))*CELL-corner)


# Sections put together leave small loops, and roads that turn round in a town.
# Loops open up. A main road to nowhere else is a branch, and rails
# do without.
static func _tidy(beside: Dictionary,fixed: Dictionary) -> void:
	var cells := beside.keys()
	cells.sort()
	_loosen(beside,cells)
	for main: int in [ROAD,RAIL]:
		for tip: Vector2i in cells:
			if tip.x<-30 or tip.x>=COLUMNS+30: continue
			var at := tip
			for step in 40:
				var on: Array = beside[at].keys().filter(func(other): return beside[at][other]&main)
				if on.size()!=1: break
				var kind: int = beside[at][on[0]]&~main
				if main==ROAD and fixed.has(tip): kind |= BRANCH
				_mark(beside,at,on[0],kind)
				at = on[0]
	_unite(beside,cells)
	for cell in cells: if beside[cell].is_empty(): beside.erase(cell)


static func _loosen(beside: Dictionary,cells: Array) -> void:
	for a: Vector2i in cells:
		for b: Vector2i in beside[a]: if beside[a][b]&ROAD: beside[a][b] &= ~BRANCH
	# Longest links first. One that a few others go round gives them its traffic.
	var links := []
	for a: Vector2i in cells:
		for b: Vector2i in beside[a]: if a<b: links.append([-(a-b).length_squared(),a,b])
	links.sort()
	for link in links:
		var kind: int = beside[link[1]][link[2]]
		_mark(beside,link[1],link[2],0)
		var way := _around(beside,link[1],link[2])
		if way.is_empty(): _mark(beside,link[1],link[2],kind)
		for k in range(1,way.size()):
			var both: int = beside[way[k-1]][way[k]]|kind
			_mark(beside,way[k-1],way[k],both&~BRANCH if both&ROAD else both)


# Both ways into a town from the same side: they meet before it.
static func _unite(beside: Dictionary,cells: Array) -> void:
	for tip: Vector2i in cells:
		if beside[tip].size()!=2: continue
		var arms: Array = beside[tip].keys()
		arms.sort()
		var kind: int = beside[tip][arms[0]]
		if kind==BRANCH or kind!=beside[tip][arms[1]]: continue
		var at := tip
		var p: Vector2i = arms[0]
		var q: Vector2i = arms[1]
		for step in 24:
			var met: bool = beside[p].has(q)
			if not met and Vector2(p-at).normalized().dot(Vector2(q-at).normalized())<.35: break
			# The nearer one goes on to the other, and leaves a branch behind.
			if (q-at).length_squared()<(p-at).length_squared():
				var other := p
				p = q
				q = other
			_mark(beside,at,q,0)
			_mark(beside,at,p,BRANCH if kind&ROAD else 0)
			_mark(beside,p,q,beside[p].get(q,0)|kind)
			if met: break
			var on: Array = beside[p].keys().filter(func(other): return other!=at and other!=q)
			if on.size()!=1 or beside[p][on[0]]!=kind: break
			at = p
			p = on[0]


# The way from one cell to another in at most four links.
static func _around(beside: Dictionary,a: Vector2i,b: Vector2i) -> Array:
	var via := {a:a}
	var edge := [a]
	for step in 4:
		var next := []
		for cell: Vector2i in edge:
			var others: Array = beside[cell].keys()
			others.sort()
			for other: Vector2i in others:
				if via.has(other): continue
				via[other] = cell
				if other==b:
					var way := [b]
					while way[-1]!=a: way.append(via[way[-1]])
					return way
				next.append(other)
		edge = next
	return []


static func _mark(beside: Dictionary,a: Vector2i,b: Vector2i,kind: int) -> void:
	if kind:
		beside[a][b] = kind
		beside[b][a] = kind
	else:
		beside[a].erase(b)
		beside[b].erase(a)


static func _ends(beside: Dictionary,cell: Vector2i) -> bool:
	var others: Dictionary = beside[cell]
	if others.size()!=2: return true
	var kinds := others.values()
	if kinds[0]!=kinds[1]: return true
	var keys := others.keys()
	return Vector2i((Vector2(keys[0]+cell)*.5/TILE).floor())!=Vector2i((Vector2(keys[1]+cell)*.5/TILE).floor())


# Direction in which a line leaves a cell. It passes straight through towards
# the neighbour most nearly opposite, and joins a fork the same way.
static func _heading(beside: Dictionary,place: Dictionary,from: Vector2i,to: Vector2i) -> Vector2:
	var here: Vector2 = place[from]
	var ahead := (place[to]-here as Vector2).normalized()
	var best := -.2
	var back := Vector2.ZERO
	for other in beside[from]:
		if other==to: continue
		var way := (here-place[other] as Vector2).normalized()
		if way.dot(ahead)>best:
			best = way.dot(ahead)
			back = way
	return (ahead+back).normalized()
