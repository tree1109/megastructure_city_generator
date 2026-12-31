extends "res://scripts/world/ring/trunk_network.gd"
## Plan of the great freight maglev, a network of its own beside the trunk roads
## and railways. One main line follows the ring from great city to great city,
## keeps away from the others and sends spurs to great cities beside it. It knows
## where the trunks are and stays clear of them. They never know about it.
const Trunks := preload("res://scripts/world/ring/trunk_network.gd")
const LEAD := 350000. # A great city leads this far around it,
const LEAST := 3000. # and is at least this large.
const SPUR := 1500. # Cost of the longest spur.
const GUST := 40 # Rounds of smoothing. Sections beside this one show 80 columns, or 40 links.
const SHORT := 4.5 # Cells between two divisions of a long way, at least
const LONG := 12. # and at most.
const TWICE := 40. # Cells within which two ways to one place are one too many.
const DOWN := 18. # Cells that a fork may move to where the main line turns back,
const APART := 7. # until its two ways are this far apart.
const CLOSE := 4.5 # Cells between a fork and the next meeting point, at least.


class Stage extends Section:
	var hubs: Dictionary[Vector2i,float] = {} # Great cities on the network, to their size.


class Track extends Line:
	var hubs := [false,false] # Is there a freight hub at the first and at the last point?


var trunks: Trunks


func _init(source: Urban) -> void:
	super(source)
	mark = "freight "
	stretch = LONG+2.
	trunks = Trunks.new(source)


# Freight hubs of one section: world position and size of the city.
func hubs(index: int) -> Array:
	index = posmod(index+(PERIOD>>1),PERIOD)-(PERIOD>>1)
	var stage: Stage = section(index)
	return stage.hubs.keys().map(func(cell): return [Ring.along((index*COLUMNS+cell.x)*CELL+(CELL>>1)),cell.y*CELL+(CELL>>1),stage.hubs[cell]])


# Sections on both sides see the same towns, as they look from the border itself.
func _border(border: int) -> Vector2i:
	var towns := trunks._towns(border,-19,20,LEAD,LEAST)
	if towns.is_empty(): towns = trunks._towns(border,-19,20,110000.,300.)
	return trunks._gates(border,0,towns,[0.],700.)[0]


func _plan(index: int) -> Section:
	var result := Stage.new()
	result.index = index
	var origin := index*SECTION
	var survey := Survey.new()
	survey.height = _heights(index)
	var great := {}
	var towns := trunks._towns(index,-EXTRA-14,COLUMNS+EXTRA+15,LEAD,LEAST)
	for town in towns: great[town[1]] = town[0]
	_prices(survey,towns,true)
	var raise := func(cell: Vector2i,times: float,more: float) -> void:
		if cell.x< -EXTRA or cell.x>=SPAN-EXTRA or absi(cell.y)>=ACROSS>>1: return
		survey.price[Survey.id(cell)] = survey.price[Survey.id(cell)]*times+more
	# Other cities are passed at a distance.
	for town in trunks._towns(index,-EXTRA-3,COLUMNS+EXTRA+4,110000.,300.):
		if great.has(town[1]): continue
		for dj in range(-3,4):
			for di in range(-3,4): if di*di+dj*dj<10: raise.call(town[1]+Vector2i(di,dj),1.,1.6)
	# There is no room for a third line beside a road and a railway.
	var beside := {}
	for d in [-1,0,1]:
		for link in trunks.section(index+d).links:
			for cell in [Vector2i(link.x+d*COLUMNS,link.y),Vector2i(link.z+d*COLUMNS,link.w)]:
				for dj in range(-1,2):
					for di in range(-1,2): beside[cell+Vector2i(di,dj)] = true
	for cell: Vector2i in beside: if great.keys().all(func(hub): return Vector2(cell-hub).length()>=4.): raise.call(cell,1.8,0.)
	survey.set_out(1.5)
	var from := _border(index)
	var to := _border(index+1)+Vector2i(COLUMNS,0)
	trunks._lanes(survey,[from],[to])
	for link: Vector2i in survey.links: _add(result,link.x,link.y,ROAD)
	result.gates = {from:true,to:true}
	# Spurs, the cheapest first. Later ones may start from an earlier one.
	for n: int in survey.root: survey.star.set_point_weight_scale(n,1.)
	var built := survey.root.duplicate()
	var goal: int = built.keys()[0]
	var open := great.keys().filter(func(cell): return cell.x>=0 and cell.x<COLUMNS and not built.has(Survey.id(cell)))
	while not open.is_empty():
		var best := []
		for cell: Vector2i in open:
			var way := []
			var cost := 0.
			for n in survey.path(Survey.id(cell),goal):
				if not way.is_empty(): cost += survey.price[n]*survey.star.get_point_position(n).distance_to(survey.star.get_point_position(way[-1]))
				way.append(n)
				if built.has(n): break
			if best.is_empty() or cost<best[0]: best = [cost,cell,way]
		if best[0]>SPUR: break
		open.erase(best[1])
		for k in range(1,best[2].size()): _add(result,best[2][k-1],best[2][k],BRANCH)
		for n: int in best[2]: built[n] = n
	for cell: Vector2i in great: if cell.x>=0 and cell.x<COLUMNS and built.has(Survey.id(cell)): result.hubs[cell] = great[cell]
	return result


# As the trunks, but hubs stay where they are, curves are wider, and long ways
# are divided in open country instead of at the edges of squares.
func _draw(index: int) -> Array[Line]:
	var beside: Dictionary[Vector2i,Dictionary] = {}
	var gates := {}
	var hubs := {}
	for d in [-1,0,1]:
		var part: Stage = section(index+d)
		var shift := Vector2i(d*COLUMNS,0)
		for cell in part.gates: gates[cell+shift] = true
		for cell in part.hubs: hubs[cell+shift] = true
		for link in part.links:
			var a := Vector2i(link.x,link.y)+shift
			var b := Vector2i(link.z,link.w)+shift
			for pair in [[a,b],[b,a]]:
				if not beside.has(pair[0]): beside[pair[0]] = {}
				beside[pair[0]][pair[1]] = beside[pair[0]].get(pair[1],0)|part.links[link]
	var sites := beside.keys()
	sites.sort()
	_loosen(beside,sites)
	_shorten(beside,hubs,gates,sites)
	_unite(beside,sites)
	_shorten(beside,hubs,gates,sites)
	_contract(beside,hubs,gates,sites)
	_shorten(beside,hubs,gates,sites)
	_cut(beside,hubs,gates,sites)
	for cell in sites: if beside[cell].is_empty(): beside.erase(cell)
	# Every point moves between its neighbours, save the hubs.
	var place := {}
	for cell in beside: place[cell] = Vector2(cell)+Vector2(.5,.5)
	var loose := beside.keys().filter(func(cell): return not hubs.has(cell) and beside[cell].size()>1)
	for turn in GUST:
		var next := {}
		for cell in loose:
			var sum := Vector2.ZERO
			for other in beside[cell]: sum += place[other]
			next[cell] = place[cell].lerp(sum/beside[cell].size(),.5)
		place.merge(next,true)
	# Lines also end at the border between two sections, so that both divide them
	# alike. Another meeting point close by will do for that.
	var fixed := hubs.duplicate()
	for gate: Vector2i in gates:
		if beside.has(gate) and beside[gate].size()==2 and beside[gate].keys().all(func(arm): return _follow(beside,hubs,gate,arm,SHORT)[0]>=SHORT): fixed[gate] = true
	var stop := func(cell: Vector2i) -> bool: return fixed.has(cell) or beside[cell].size()!=2 or beside[cell].values()[0]!=beside[cell].values()[1]
	var result: Array[Line] = []
	var done := {}
	for a: Vector2i in beside:
		if not stop.call(a): continue
		for b: Vector2i in beside[a]:
			if done.has([a,b]): continue
			var cells: Array[Vector2i] = [a,b]
			while not stop.call(cells[-1]):
				for other: Vector2i in beside[cells[-1]]:
					if other!=cells[-2]:
						cells.append(other)
						break
			done[[a,b]] = true
			done[[cells[-1],cells[-2]]] = true
			if cells[-1]<cells[0]: cells.reverse()
			var from := 0
			for to in _divide(index,cells,place):
				var piece := cells.slice(from,to+1)
				from = to
				if piece[-1]<piece[0]: piece.reverse()
				if piece[0].x<0 or piece[0].x>=COLUMNS: continue
				var line := Track.new()
				line.kind = RAIL if beside[a][b]&ROAD else BRANCH
				line.gates = [fixed.has(piece[0]),fixed.has(piece[-1])]
				line.hubs = [hubs.has(piece[0]),hubs.has(piece[-1])]
				_run(line,index,piece,beside,place)
				result.append(line)
	return result


# From a fork along one of its arms to the next meeting point, with the length in cells.
static func _follow(beside: Dictionary,fixed: Dictionary,fork: Vector2i,arm: Vector2i,most: float) -> Array:
	var way := [fork,arm]
	var length := Vector2(arm-fork).length()
	while length<most and not fixed.has(way[-1]) and beside[way[-1]].size()==2:
		for other: Vector2i in beside[way[-1]]:
			if other!=way[-2]:
				length += Vector2(other-way[-1]).length()
				way.append(other)
				break
	return [length,way]


# Only hubs end the network. A main line to nowhere else is a spur. Where the
# border between two sections lay on such an end, it moves along.
static func _shorten(beside: Dictionary,hubs: Dictionary,gates: Dictionary,cells: Array) -> void:
	for tip: Vector2i in cells:
		if tip.x<-30 or tip.x>=COLUMNS+30: continue
		var at := tip
		while beside[at].size()==1 and not hubs.has(at):
			var next: Vector2i = beside[at].keys()[0]
			_mark(beside,at,next,0)
			if gates.erase(at): gates[next] = true
			at = next
		at = tip
		while true:
			var on: Array = beside[at].keys().filter(func(other): return beside[at][other]&ROAD)
			if on.size()!=1: break
			_mark(beside,at,on[0],BRANCH)
			at = on[0]


# Two ways from a fork to one place become one.
static func _single(beside: Dictionary,fixed: Dictionary,cells: Array) -> void:
	for fork: Vector2i in cells:
		if beside[fork].size()<3: continue
		var known := {}
		var arms: Array = beside[fork].keys()
		arms.sort()
		for arm: Vector2i in arms:
			var found := _follow(beside,fixed,fork,arm,TWICE)
			if found[0]>=TWICE or found[1][-1]==fork: continue
			var goal: Vector2i = found[1][-1]
			if not known.has(goal):
				known[goal] = found
				continue
			var spare: Array = found if found[0]>=known[goal][0] else known[goal]
			var kept: Array = known[goal] if spare==found else found
			known[goal] = kept
			var kind: int = beside[fork][spare[1][1]]
			for k in range(1,spare[1].size()): _mark(beside,spare[1][k-1],spare[1][k],0)
			for k in range(1,kept[1].size()): if kind&ROAD: _mark(beside,kept[1][k-1],kept[1][k],ROAD)


# A fork close to a hub or to another fork leaves no room for the curves between
# them. Its ways go there instead.
static func _contract(beside: Dictionary,fixed: Dictionary,gates: Dictionary,cells: Array) -> void:
	_single(beside,fixed,cells)
	for fork: Vector2i in cells:
		if fixed.has(fork) or beside[fork].size()<3: continue
		var best := [CLOSE]
		var arms: Array = beside[fork].keys()
		arms.sort()
		for arm: Vector2i in arms:
			var found := _follow(beside,fixed,fork,arm,CLOSE)
			if found[0]<best[0] and found[1][-1]!=fork: best = found
		if best.size()<2: continue
		var goal: Vector2i = best[1][-1]
		for k in range(1,best[1].size()): _mark(beside,best[1][k-1],best[1][k],0)
		for arm: Vector2i in beside[fork].keys():
			var kind: int = beside[fork][arm]
			_mark(beside,fork,arm,0)
			if arm!=goal: _mark(beside,goal,arm,beside[goal].get(arm,0)|kind)
		for k in best[1].size()-1: if gates.erase(best[1][k]): gates[goal] = true
	_single(beside,fixed,cells)


# Where the main line comes up to a fork and turns back beside itself, the fork
# moves down between the two until they are well apart.
static func _cut(beside: Dictionary,hubs: Dictionary,gates: Dictionary,cells: Array) -> void:
	for fork: Vector2i in cells:
		if hubs.has(fork) or beside[fork].size()<3: continue
		var on: Array = beside[fork].keys().filter(func(arm): return beside[fork][arm]&ROAD)
		if on.size()!=2: continue
		on.sort()
		var a: Array = _follow(beside,hubs,fork,on[0],DOWN)[1]
		var b: Array = _follow(beside,hubs,fork,on[1],DOWN)[1]
		var most := mini(a.size(),b.size())-2
		if most<2: continue
		var k := mini(4,most)
		if Vector2(a[k]-fork).normalized().dot(Vector2(b[k]-fork).normalized())<.4: continue
		k = 2
		while k<most and Vector2(a[k]-b[k]).length()<APART: k += 1
		for n in k:
			_mark(beside,a[n],a[n+1],BRANCH)
			_mark(beside,b[n],b[n+1],0)
			if n and gates.erase(b[n]): gates[a[k]] = true
		_mark(beside,a[k],b[k],ROAD)


# Cells that end each part of a long way, as far from any town as may be.
func _divide(index: int,cells: Array[Vector2i],place: Dictionary) -> Array[int]:
	var along := PackedFloat32Array([0.])
	for k in range(1,cells.size()): along.append(along[-1]+place[cells[k]].distance_to(place[cells[k-1]]))
	var found: Array[int] = []
	var from := 0.
	while along[-1]-from>LONG:
		var best := -INF
		var at := -1
		for k in cells.size():
			if along[k]<from+SHORT or along[k]>from+LONG or along[k]>along[-1]-SHORT: continue
			var value := _open(index,cells[k])
			if value>best:
				best = value
				at = k
		if at<0: break
		found.append(at)
		from = along[at]
	found.append(cells.size()-1)
	return found


# Kilometres from the edge of the nearest town, up to thirty.
func _open(index: int,cell: Vector2i) -> float:
	var x := (index*COLUMNS+cell.x)*CELL+(CELL>>1)
	var z := cell.y*CELL+(CELL>>1)
	var at := Vector2i(floori(float(x)/Urban.TILE),floori(float(z)/Urban.TILE))
	var best := 30.
	for b in range(at.y-3,at.y+4):
		for a in range(at.x-3,at.x+4):
			var town := _site(a,b)
			if town.tier: best = minf(best,(town.local(x,z).length()-town.radius)*.001)
	return best
