extends "res://scripts/world/ring/trunk_network.gd"
## Plan of the ancient power grid. Every square of the ring as long as it is wide
## has a substation in the foot of either wall. Extra high voltage lines lead from
## there to its great cities, each side to those it reaches more easily. A tie joins
## the two sides. High voltage lines go on to the other towns. Nothing crosses from
## one square to the next but the bus inside the wall, so a square needs no other.
const Trunks := preload("res://scripts/world/ring/trunk_network.gd")
const STEP := 16384
const ROW := Ring.WIDTH/STEP # Cells to a side of a square.
const PARTS := Ring.SECTIONS
const LEAD := 350000. # Great cities, the same that the freight line serves.
const LEAST := 3000.
const LOW := 1 # Extra high voltage from the wall of negative Z,
const HIGH := 2 # and from the other one.
const FEEDER := 4 # High voltage.
const TIE := 8 # Extra high voltage between the two sides, open as a rule.
# What a marker stands for.
const WALL := 0
const RECEIVING := 1
const TOWN := 2
const KEEN := .45 # Price along a line that is there already.
const FREE_WAY := 2.5 # Keeps that above the straight distance.
const SLACK := .7 # Cells a line may leave its survey to run straight.
const CHOICES := 3 # Places on the grid that a town compares.


class Mark:
	var kind: int
	var x: int
	var z: int
	var side: int # LOW or HIGH. Towns do not say.
	var cell: Vector2i


class Part:
	var index: int
	var marks: Array[Mark] = []
	var lines: Array[Line] = []


# Work on one part. Cells count from its low corner in X and Z.
class Draft:
	var star := AStar2D.new()
	var price := PackedFloat32Array()
	var height := PackedFloat32Array()
	var place: Dictionary[int,Vector2] = {} # In cells, where a line leaves the middle of one.

	static func id(c: Vector2i) -> int: return c.y*ROW+c.x

	@warning_ignore("integer_division")
	static func cell(n: int) -> Vector2i: return Vector2i(n%ROW,n/ROW)

	func set_out() -> void:
		star.reserve_space(ROW*ROW)
		for n in ROW*ROW: star.add_point(n,Vector2(cell(n)),price[n]*FREE_WAY)
		for j in ROW:
			for i in ROW:
				var n := j*ROW+i
				if i+1<ROW: star.connect_points(n,n+1)
				if j+1==ROW: continue
				star.connect_points(n,n+ROW)
				if i+1<ROW: star.connect_points(n,n+ROW+1)
				if i: star.connect_points(n,n+ROW-1)

	func weigh(cells: Dictionary,times: float) -> void:
		for n: int in cells: star.set_point_weight_scale(n,price[n]*FREE_WAY*times)

	func cost(way: PackedInt64Array) -> float:
		var sum := 0.
		for k in range(1,way.size()): sum += star.get_point_weight_scale(way[k])*star.get_point_position(way[k]).distance_to(star.get_point_position(way[k-1]))
		return sum


func _init(source: Urban) -> void:
	super(source)
	mark = "power "


static func canonical(index: int) -> int:
	return posmod(index+(PARTS>>1),PARTS)-(PARTS>>1)


static func part_of(x: int) -> int:
	return floori(float(Ring.along(x))/Ring.WIDTH)


func part(index: int) -> Part:
	index = canonical(index)
	return _remember([region.world.world_seed,mark+"P",index],_lay_out.bind(index))


# Lines come in pieces that belong to the sections of the map.
func lines(index: int) -> Array[Line]:
	index = posmod(index+(PERIOD>>1),PERIOD)-(PERIOD>>1)
	var found: Array[Line] = []
	for p in _parts(index):
		for line in part(p).lines: if floori(float(line.x)/SECTION)==index: found.append(line)
	return found


func marks(index: int) -> Array[Mark]:
	index = posmod(index+(PERIOD>>1),PERIOD)-(PERIOD>>1)
	var found: Array[Mark] = []
	for p in _parts(index):
		for spot in part(p).marks: if floori(float(spot.x)/SECTION)==index: found.append(spot)
	return found


# A section lies in one part or two. The last one runs up to the dividing wall.
static func _parts(index: int) -> Array:
	var first := floori(float(index*SECTION)/Ring.WIDTH)
	var last := floori(float((index+1)*SECTION-1)/Ring.WIDTH)
	return range(maxi(first,-(PARTS>>1)),mini(last,(PARTS>>1)-1)+1)


func _lay_out(index: int) -> Part:
	var result := Part.new()
	result.index = index
	var west := index*Ring.WIDTH
	var draft := Draft.new()
	for j in ROW:
		for i in ROW: draft.height.append(region.world.height_at(west+i*STEP+(STEP>>1),j*STEP+(STEP>>1)-Ring.HALF))
	for j in ROW:
		for i in ROW:
			var h := draft.height[j*ROW+i]
			# Towers wade through shallow water. Cables lie below the deep.
			var price := 4. if h<=DEEP else 2.2 if h<=0. else 1.+smoothstep(2500.,5000.,h)*1.5
			if h>0. and i and j: price += minf(1.,maxf(absf(h-draft.height[j*ROW+i-1]),absf(h-draft.height[j*ROW-ROW+i]))/1000.)
			draft.price.append(price)
	draft.set_out()
	var roots := []
	var built := [{},{},{}] # Cells on the lines of either side, and on feeders.
	var beside := [{},{},{}] # Cells next to each other on them.
	for side in 2:
		var row := side*(ROW-1)
		var column := ROW>>1
		# On dry land, if there is any at the foot of the wall.
		for away in ROW>>1:
			var dry := [(ROW>>1)+away,(ROW>>1)-away].filter(func(i): return draft.height[row*ROW+i]>0.)
			if dry.is_empty(): continue
			column = dry[0]
			break
		var n := Draft.id(Vector2i(column,row))
		roots.append(n)
		built[side][n] = true
		draft.place[n] = Vector2(column+.5,side*ROW)
		_note(result,WALL,column*STEP+(STEP>>1),(2*side-1)*Ring.HALF,1<<side,n)
	var great := {}
	var towns := {}
	for s in range(floori(float(west)/SECTION),floori(float(west+Ring.WIDTH-1)/SECTION)+1):
		for town in _towns(s,0,COLUMNS,LEAD,LEAST): _enter(great,draft,west,(s*COLUMNS+town[1].x)*CELL+(CELL>>1),town[1].y*CELL+(CELL>>1))
		# Plans of the trunk roads know them already.
		for town in cities(s): _enter(towns,draft,west,town[0],town[1])
	# Great cities, the closest to a wall first.
	var order := []
	for n: int in great:
		var costs := roots.map(func(root): return draft.cost(draft.star.get_id_path(n,root)))
		var side := int(costs[1]<costs[0])
		order.append([costs[side],n,side])
	order.sort()
	for entry in order:
		var n: int = entry[1]
		var side: int = entry[2]
		_note(result,RECEIVING,great[n].x,great[n].y,1<<side,n)
		towns.erase(n)
		if built[side].has(n): continue
		draft.weigh(built[1-side],3.)
		draft.weigh(built[side],KEEN)
		_build(beside[side],built[side],draft.star.get_id_path(n,roots[side]),built[side])
	draft.weigh(built[0],1.)
	draft.weigh(built[1],1.)
	# The tie, between two cities that are close.
	var pairs := []
	for a in order:
		for b in order: if a[2]==0 and b[2]==1: pairs.append([Vector2(Draft.cell(a[1])).distance_to(Vector2(Draft.cell(b[1]))),a[1],b[1]])
	pairs.sort()
	var tie := PackedInt64Array()
	for pair in pairs.slice(0,4):
		var way := draft.star.get_id_path(pair[1],pair[2])
		var from := 0
		for k in way.size(): if built[0].has(way[k]): from = k
		var to := from
		while not built[1].has(way[to]): to += 1
		way = way.slice(from,to+1)
		if tie.is_empty() or draft.cost(way)<draft.cost(tie): tie = way
	var hubs := {roots[0]:true,roots[1]:true}
	for entry in order: hubs[entry[1]] = true
	for side in 2: _string(result,draft,beside[side],hubs,1<<side)
	if tie.size()>1:
		var way := {}
		_build(way,{},tie,{})
		_string(result,draft,way,{},TIE)
	# Other towns, from the closest place on what there is.
	var grid := {}
	grid.merge(built[0])
	grid.merge(built[1])
	var rest := []
	for n: int in towns:
		_note(result,TOWN,towns[n].x,towns[n].y,0,n)
		if not grid.has(n): rest.append([_closest(grid,n,1)[0][0],n])
	rest.sort()
	for entry in rest:
		var n: int = entry[1]
		if grid.has(n): continue
		var best := PackedInt64Array()
		var least := INF
		for spot in _closest(grid,n,CHOICES):
			var way := draft.star.get_id_path(n,spot[1])
			for k in way.size():
				if grid.has(way[k]):
					way = way.slice(0,k+1)
					break
			var cost := draft.cost(way)
			if cost<least:
				least = cost
				best = way
		_build(beside[2],built[2],best,{})
		grid.merge(built[2])
	_string(result,draft,beside[2],towns,FEEDER)
	return result


func _note(result: Part,kind: int,x: int,z: int,side: int,n: int) -> void:
	var spot := Mark.new()
	spot.kind = kind
	spot.x = result.index*Ring.WIDTH+x
	spot.z = z
	spot.side = side
	spot.cell = Draft.cell(n)
	result.marks.append(spot)


# Two towns in one cell share a line.
static func _enter(found: Dictionary,draft: Draft,west: int,x: int,z: int) -> void:
	x = west+posmod(x-west,Ring.LENGTH)
	if x>=west+Ring.WIDTH: return
	@warning_ignore("integer_division")
	var n := Draft.id(Vector2i((x-west)/STEP,(z+Ring.HALF)/STEP))
	if found.has(n): return
	found[n] = Vector2i(x-west,z)
	if not draft.place.has(n): draft.place[n] = Vector2(x-west,z+Ring.HALF)/STEP


# Cells of a grid that are close to one, some way from each other.
static func _closest(grid: Dictionary,n: int,count: int) -> Array:
	var home := Draft.cell(n)
	var all := []
	for other: int in grid: all.append([(Draft.cell(other)-home).length_squared(),other])
	all.sort()
	var found := []
	for entry in all:
		if found.any(func(known): return (Draft.cell(known[1])-Draft.cell(entry[1])).length_squared()<36): continue
		found.append(entry)
		if found.size()==count: break
	return found


# Up to the first cell that the line meets.
static func _build(beside: Dictionary,built: Dictionary,way: PackedInt64Array,until: Dictionary) -> void:
	for k in range(1,way.size()):
		var a := way[k-1]
		var b := way[k]
		var ends := until.has(b)
		for pair in [[a,b],[b,a]]:
			if not beside.has(pair[0]): beside[pair[0]] = {}
			beside[pair[0]][pair[1]] = true
		built[a] = true
		built[b] = true
		if ends: break


# Lines of one kind from fork to fork, straight where the survey allows, in
# pieces that end where a section of the map does.
static func _string(result: Part,draft: Draft,beside: Dictionary,fixed: Dictionary,kind: int) -> void:
	var stop := func(n: int) -> bool: return fixed.has(n) or beside[n].size()!=2
	var done := {}
	for a: int in beside:
		if not stop.call(a): continue
		for b: int in beside[a]:
			if done.has([a,b]): continue
			var run: Array[int] = [a,b]
			while not stop.call(run[-1]):
				for other: int in beside[run[-1]]:
					if other!=run[-2]:
						run.append(other)
						break
			done[[a,b]] = true
			done[[run[-1],run[-2]]] = true
			var points := _straighten(draft,run)
			for k in range(1,run.size()-1): draft.place[run[k]] = points[k]
			var west := result.index*Ring.WIDTH
			var from := 0
			for k in range(1,run.size()):
				var here := floori((west+roundi(points[k].x*STEP))/float(SECTION))
				if k<run.size()-1 and here==floori((west+roundi(points[k-1].x*STEP))/float(SECTION)): continue
				var line := Line.new()
				line.kind = kind
				line.x = west+roundi(points[from].x*STEP)
				line.z = roundi(points[from].y*STEP)-Ring.HALF
				for n in range(from,k+1): line.points.append(Vector2(west+roundi(points[n].x*STEP)-line.x,roundi(points[n].y*STEP)-Ring.HALF-line.z))
				for far in 2:
					var c := Draft.cell(run[k if far else from])
					line.ends[far] = Vector2i((result.index*ROW+c.x)*16+kind,c.y)
				line.key = Vector4i(line.ends[0].x,line.ends[0].y,line.ends[1].x,line.ends[1].y)
				result.lines.append(line)
				from = k


static func _straighten(draft: Draft,run: Array[int]) -> PackedVector2Array:
	var points := PackedVector2Array()
	for n in run: points.append(draft.place.get(n,Vector2(Draft.cell(n))+Vector2(.5,.5)))
	var open := [Vector2i(0,run.size()-1)]
	while not open.is_empty():
		var span: Vector2i = open.pop_back()
		var a := points[span.x]
		var b := points[span.y]
		var worst := SLACK
		var at := -1
		for k in range(span.x+1,span.y):
			var away := Geometry2D.get_closest_point_to_segment(points[k],a,b).distance_to(points[k])
			if away>worst:
				worst = away
				at = k
		if at>=0:
			open.append(Vector2i(span.x,at))
			open.append(Vector2i(at,span.y))
		else: for k in range(span.x+1,span.y): points[k] = a.lerp(b,float(k-span.x)/(span.y-span.x))
	return points
