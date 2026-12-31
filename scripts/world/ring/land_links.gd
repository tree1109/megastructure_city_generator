extends RefCounted
## Country roads that keep every settlement of a landmass on one network.
## Land is a lattice of 8,192 m cells. Each settlement claims the cells nearest
## to it by land, so two claims that touch are neighbours with a dry way between
## them, and all claims on a landmass hang together. Ways that existing roads or
## shorter ways already replace are left out, which never parts the network.
## Every answer follows from the seed and the place alone. A search widens until
## nothing outside it could change the result.
const Urban := preload("res://scripts/world/ring/urban_region.gd")
const Ring := Urban.Ring
const CELL := 8192
const SHIFT := 13
const SIDE := 2 # Cells along one regional tile.
const BLOCK := 16 # Cells whose ways are chosen together.
const RING := 8 # Cells round a block whose ways can stand in for one inside.
const MARGINS := [8,20,48,104,216] # Cells searched beyond those.
const WALL := (Ring.LENGTH/CELL)>>1 # The cell just past the dividing wall.
const RIM := Ring.HALF/CELL
# A way is spared when others take at most this many times its length, and a
# while more. Towns close together share their roads.
const DETOUR := 2.4
const PATIENCE := 24000
const SAFE := 150. # No water between two adjacent cells this high.
const CLIMB := 8 # Metres of road one metre of height is worth.
const STRIDE := 2 # Cells one straight may span.
const BUCKET := 4096
const FAR := 1<<40
const AROUND: Array[Vector2i] = [Vector2i(-1,-1),Vector2i(0,-1),Vector2i(1,-1),Vector2i(-1,0),Vector2i(1,0),Vector2i(-1,1),Vector2i(0,1),Vector2i(1,1)]
const NONE := Vector2i(2147483647,2147483647)


# One landing on the lattice.
class Cell:
	var x: int
	var z: int
	var height: float
	var home := false # A settlement stands here.
	var steps := PackedInt32Array([-1,-1,-1,-1]) # To the neighbours ahead.


# Claimed land, by cell.
class Claim:
	var owner := NONE # Cell of the settlement.
	var cost := 0 # Weighted metres to it.
	var next := NONE # Neighbour on the way there.


class Way:
	var from: Vector2i
	var to: Vector2i
	var a: Vector2i # Settlements at both ends.
	var b: Vector2i
	var cost: int


# Plans are small and cost far more to find than to keep, so all workers of one
# world share them.
static var _worlds := {}
static var _gate := Mutex.new()
var _lock := Mutex.new()
var _cells := {}
var _claims := {}
var _patches := {}
var _ways := {} # Chosen ways of a block, by cell at either end.
var _used := {}
var _tiles := {}


static func shared(world: Ring) -> RefCounted:
	_gate.lock()
	var plan = _worlds.get(world.world_seed)
	if not plan:
		if _worlds.size()>=4: _worlds.clear()
		plan = new()
		_worlds[world.world_seed] = plan
	_gate.unlock()
	return plan


# Courses that begin on one regional tile, as arrays of three points in metres
# from its corner and a number. None is longer than a tile.
func courses(roads, key: Vector2i) -> Array:
	_lock.lock()
	if not _tiles.has(key):
		if _claims.size()>64000: _forget()
		_tiles[key] = _plan(roads,key)
	var result: Array = _tiles[key]
	_lock.unlock()
	return result


func _forget() -> void:
	for store: Dictionary in [_cells,_claims,_patches,_ways,_used,_tiles]: store.clear()


func _cell(region: Urban, c: Vector2i) -> Cell:
	if _cells.has(c): return _cells[c]
	var cell: Cell
	if c.y>=-RIM and c.y<RIM:
		cell = Cell.new()
		var site := region.site(c.x>>1,c.y>>1)
		cell.home = site.tier!=Urban.WILD and site.x>>SHIFT==c.x and site.z>>SHIFT==c.y
		if cell.home:
			cell.x = site.x
			cell.z = site.z
		else:
			var h := hash(Vector3i(posmod(c.x,WALL*2),c.y,region.road_salt^733))
			cell.x = c.x*CELL+(CELL>>1)+(h&4095)-2048
			cell.z = c.y*CELL+(CELL>>1)+((h>>12)&4095)-2048
		cell.height = region.world.height_at(Ring.along(cell.x),cell.z)
		if cell.height<=0.: cell = null
	_cells[c] = cell
	return cell


# Weighted metres between two adjacent cells, or zero where no road can go.
# Directions follow AROUND, so opposite ones add up to seven.
func _step(region: Urban, c: Vector2i, turn: int, a: Cell, b: Cell) -> int:
	if turn<4: return _step(region,c+AROUND[turn],7-turn,b,a)
	var cost := a.steps[turn-4]
	if cost>=0: return cost
	cost = 0
	if b and not _walled(c.x,c.x+AROUND[turn].x) and (minf(a.height,b.height)>SAFE or _dry(region,a.x,a.z,b.x,b.z)):
		cost = roundi(Vector2(b.x-a.x,b.z-a.z).length())+int(absf(b.height-a.height))*CLIMB+1
	a.steps[turn-4] = cost
	return cost


static func _walled(a: int, b: int) -> bool:
	return a!=b and posmod(maxi(a,b),WALL*2)==WALL


static func _dry(region: Urban, ax: int, az: int, bx: int, bz: int) -> bool:
	var way := Vector2(bx-ax,bz-az)
	var n := ceili(way.length()/1000.)
	for k in n+1:
		if not region.dry(Ring.along(ax+roundi(way.x*k/n)),az+roundi(way.y*k/n)): return false
	return true


func _claim(region: Urban, c: Vector2i) -> Claim:
	if not _claims.has(c): _spread(region,Vector2i(c.x>>4,c.y>>4))
	return _claims[c]


func _spread(region: Urban, block: Vector2i) -> void:
	if _patches.has(block): return
	_patches[block] = true
	for margin: int in MARGINS:
		if _settle(region,Rect2i(block*BLOCK,Vector2i.ONE*BLOCK).grow(RING),margin,margin==MARGINS[-1]): break


# Spread from all settlements at once. Returns false when a claim could still
# change with more land in view.
func _settle(region: Urban, part: Rect2i, margin: int, final: bool) -> bool:
	var view := part.grow(margin)
	var width := view.size.x
	var cells: Array[Cell] = []
	var found: Array[Claim] = []
	var queue: Array[PackedInt32Array] = [PackedInt32Array()]
	cells.resize(width*view.size.y)
	found.resize(cells.size())
	for n in cells.size():
		var c := view.position+Vector2i(n%width,n/width)
		var cell := _cell(region,c)
		cells[n] = cell
		if not cell or not cell.home: continue
		found[n] = Claim.new()
		found[n].owner = c
		queue[0].append(n)
	var at := 0
	while at<queue.size():
		var n := 0
		while n<queue[at].size():
			var i := queue[at][n]
			n += 1
			var claim := found[i]
			if claim.cost/BUCKET!=at: continue
			var c := view.position+Vector2i(i%width,i/width)
			for turn in 8:
				var other := c+AROUND[turn]
				if not view.has_point(other): continue
				var k := i+AROUND[turn].x+AROUND[turn].y*width
				if not cells[k]: continue
				var held := found[k]
				if held and held.cost<=claim.cost: continue
				var step := _step(region,c,turn,cells[i],cells[k])
				if not step: continue
				var cost := claim.cost+step
				if held:
					if cost>held.cost: continue
					if cost==held.cost and not (claim.owner<held.owner or (claim.owner==held.owner and c<held.next)): continue
				else:
					held = Claim.new()
					found[k] = held
				held.owner = claim.owner
				held.cost = cost
				held.next = c
				var slot := cost/BUCKET
				while queue.size()<=slot: queue.append(PackedInt32Array())
				queue[slot].append(k)
		at += 1
	var loose := {}
	for j in part.size.y:
		for i in part.size.x:
			var c := part.position+Vector2i(i,j)
			var n := (j+margin)*width+i+margin
			if found[n]:
				if not final and not _enclosed(view,c,found[n].cost): return false
			# Unclaimed land may belong to a settlement out of view, unless it
			# is an island that ends inside.
			elif not final and cells[n] and not loose.has(c) and _escapes(region,view,c,loose): return false
	for j in part.size.y:
		for i in part.size.x: _claims[part.position+Vector2i(i,j)] = found[(j+margin)*width+i+margin]
	return true


# Nothing comes in past the rims.
static func _enclosed(view: Rect2i, c: Vector2i, cost: int) -> bool:
	var room := mini(c.x-view.position.x,view.end.x-1-c.x)
	if view.position.y>-RIM: room = mini(room,c.y-view.position.y)
	if view.end.y<RIM: room = mini(room,view.end.y-1-c.y)
	return cost<=(room-2)*CELL


func _escapes(region: Urban, view: Rect2i, start: Vector2i, seen: Dictionary) -> bool:
	var line: Array[Vector2i] = [start]
	seen[start] = true
	while not line.is_empty():
		var c: Vector2i = line.pop_back()
		for turn in 8:
			var other := c+AROUND[turn]
			if seen.has(other): continue
			var cell := _cell(region,other)
			if not cell or not _step(region,c,turn,_cells[c],cell): continue
			if not view.has_point(other): return true
			seen[other] = true
			line.append(other)
	return false


# Ways worth building whose middle lies in one block. Candidates join two claims
# where they touch. Taken from the shortest up, one is dropped only for a path
# of roads and shorter ways, so no landmass can come apart.
func _choose(roads, block: Vector2i) -> Dictionary:
	if _ways.has(block): return _ways[block]
	var region: Urban = roads.region
	var chosen := {}
	_ways[block] = chosen
	var home := Rect2i(block*BLOCK,Vector2i.ONE*BLOCK)
	var view := home.grow(RING)
	_spread(region,block)
	var net := {}
	for j in range(view.position.y>>1,view.end.y>>1):
		for i in range(view.position.x>>1,view.end.x>>1):
			var key := Vector2i(i,j)
			for t in roads._trunks(i,j)+roads._lifeline(key):
				var a := region.site(key.x+floori(t.a.x/Urban.TILE),key.y+floori(t.a.y/Urban.TILE))
				var b := region.site(key.x+floori(t.b.x/Urban.TILE),key.y+floori(t.b.y/Urban.TILE))
				_tie(net,Vector2i(a.x>>SHIFT,a.z>>SHIFT),Vector2i(b.x>>SHIFT,b.z>>SHIFT),roundi(t.a.distance_to(t.mid)+t.mid.distance_to(t.b)))
	var claims: Array[Claim] = []
	for j in range(view.position.y,view.end.y):
		for i in range(view.position.x,view.end.x): claims.append(_claims[Vector2i(i,j)])
	var best := {}
	for n in claims.size():
		var claim := claims[n]
		if not claim: continue
		var c := view.position+Vector2i(n%view.size.x,n/view.size.x)
		for turn in range(4,8):
			var other := c+AROUND[turn]
			if not view.has_point(other): continue
			var far := claims[n+AROUND[turn].x+AROUND[turn].y*view.size.x]
			if not far or far.owner==claim.owner: continue
			var pair := Vector4i(claim.owner.x,claim.owner.y,far.owner.x,far.owner.y) if claim.owner<far.owner \
				else Vector4i(far.owner.x,far.owner.y,claim.owner.x,claim.owner.y)
			if net.has(claim.owner) and net[claim.owner].has(far.owner): continue
			var cost := claim.cost+far.cost
			var held: Way = best.get(pair)
			if held and held.cost<=cost: continue
			var step := _step(region,c,turn,_cells[c],_cells[other])
			if not step: continue
			cost += step
			if held and held.cost<=cost: continue
			var way := Way.new()
			way.from = c
			way.to = other
			way.a = claim.owner
			way.b = far.owner
			way.cost = cost
			best[pair] = way
	var ways: Array = best.values().filter(func(w): return home.has_point(w.from))
	if ways.is_empty(): return chosen
	ways = best.values()
	ways.sort_custom(func(p,q): return p.cost<q.cost if p.cost!=q.cost else p.from<q.from if p.from!=q.from else p.to<q.to)
	for way: Way in ways:
		if _linked(net,way.a,way.b,int(way.cost*DETOUR)+PATIENCE): continue
		_tie(net,way.a,way.b,way.cost)
		if not home.has_point(way.from): continue
		for end: Array in [[way.from,way.to],[way.to,way.from]]:
			if not chosen.has(end[0]): chosen[end[0]] = []
			chosen[end[0]].append(end[1])
	return chosen


static func _tie(net: Dictionary, a: Vector2i, b: Vector2i, length: int) -> void:
	for end: Array in [[a,b],[b,a]]:
		if not net.has(end[0]): net[end[0]] = {}
		net[end[0]][end[1]] = mini(length,net[end[0]].get(end[1],FAR))


static func _linked(net: Dictionary, a: Vector2i, b: Vector2i, limit: int) -> bool:
	if not net.has(a) or not net.has(b): return false
	var cost := {a:0}
	var open := {a:0}
	while not open.is_empty():
		var at := a
		var least := FAR
		for key: Vector2i in open:
			if open[key]<least:
				least = open[key]
				at = key
		if at==b: return true
		open.erase(at)
		for other: Vector2i in net[at]:
			var total: int = least+net[at][other]
			# Never look further than a way through could still be short enough.
			if total+int(Vector2(other-b).length()*CELL*.7)>limit or total>=cost.get(other,FAR): continue
			cost[other] = total
			open[other] = total
	return false


# Cells joined to this one by a chosen way or by the road home from one.
func _arms(roads, c: Vector2i) -> Array:
	var claim := _claim(roads.region,c)
	if not claim: return []
	var arms := _met(roads,c)
	for d in AROUND:
		var other := _claim(roads.region,c+d)
		if other and other.next==c and _busy(roads,c+d) and not arms.has(c+d): arms.append(c+d)
	if claim.next!=NONE and not arms.is_empty() and not arms.has(claim.next): arms.append(claim.next)
	return arms


# Far ends of the ways that begin or end here. They belong to the block of
# their first cell, which can be next door.
func _met(roads, c: Vector2i) -> Array:
	var arms := []
	var blocks := {}
	for d: Vector2i in [Vector2i.ZERO]+AROUND: blocks[Vector2i((c.x+d.x)>>4,(c.y+d.y)>>4)] = true
	for block: Vector2i in blocks:
		for other: Vector2i in _choose(roads,block).get(c,[]):
			if not arms.has(other): arms.append(other)
	return arms


# Whether a road leads home from here. The land behind it decides.
func _busy(roads, start: Vector2i) -> bool:
	if _used.has(start): return _used[start]
	var line: Array[Vector2i] = [start]
	var seen: Array[Vector2i] = []
	var result := false
	while not line.is_empty():
		var c: Vector2i = line.pop_back()
		if _used.get(c,false) or not _met(roads,c).is_empty():
			result = true
			_used[c] = true
			break
		seen.append(c)
		for d in AROUND:
			var other := _claim(roads.region,c+d)
			if other and other.next==c and _used.get(c+d,true): line.append(c+d)
	if not result:
		for c in seen: _used[c] = false
	_used[start] = result
	return result


func _plan(roads, key: Vector2i) -> Array:
	var result := []
	var area := Rect2i(key*SIDE,Vector2i.ONE*SIDE)
	var done := {}
	for j in SIDE:
		for i in SIDE:
			var c := area.position+Vector2i(i,j)
			for arm: Vector2i in _arms(roads,c):
				if done.has([c,arm]): continue
				var line := _walk(roads,c,arm)
				for n in range(1,line.size()):
					done[[line[n-1],line[n]]] = true
					done[[line[n],line[n-1]]] = true
				_survey(roads.region,line,area,key.x*Urban.TILE,key.y*Urban.TILE,result)
	return result


# The whole road through one step, between forks and settlements.
func _walk(roads, c: Vector2i, arm: Vector2i) -> Array[Vector2i]:
	var line: Array[Vector2i] = [c,arm]
	for turn in 2:
		while true:
			var end := line[-1]
			if _cells[end].home: break
			var arms := _arms(roads,end)
			if arms.size()!=2: break
			var next: Vector2i = arms[0] if arms[1]==line[-2] else arms[1]
			if next==line[0]: break
			line.append(next)
		line.reverse()
	if line[-1]<line[0]: line.reverse()
	return line


# Draw the road with as few bends as the land allows.
func _survey(region: Urban, line: Array[Vector2i], area: Rect2i, ox: int, oz: int, result: Array) -> void:
	var stops: Array[Cell] = [_cells[line[0]]]
	var marks: Array[Vector2i] = [line[0]]
	var at := 0
	while at<line.size()-1:
		var next := at+1
		for n in range(mini(line.size()-1,at+STRIDE),at+1,-1):
			if _straight(region,line,at,n):
				next = n
				break
		at = next
		stops.append(_cells[line[at]])
		marks.append(line[at])
	for n in range(1,stops.size()):
		if not area.has_point(marks[n-1]): continue
		var a := stops[n-1]
		var b := stops[n]
		var from := Vector2(a.x-ox,a.z-oz)
		var to := Vector2(b.x-ox,b.z-oz)
		var before := from-_offset(stops[n-2],a) if n>1 else from
		var after := to+_offset(b,stops[n+1]) if n<stops.size()-1 else to
		# Lean into the bends at both ends.
		var mid := ((from+to)*.5+((from-before).normalized()-(after-to).normalized())*from.distance_to(to)*.1).round()
		if not _dry(region,a.x,a.z,ox+int(mid.x),oz+int(mid.y)) or not _dry(region,ox+int(mid.x),oz+int(mid.y),b.x,b.z):
			mid = ((from+to)*.5).round()
		var first := marks[n-1]
		result.append([from,mid,to,hash(Vector3i(posmod(first.x,WALL*2),first.y,hash(marks[n]-first)))])


static func _offset(a: Cell, b: Cell) -> Vector2:
	return Vector2(b.x-a.x,b.z-a.z)


func _straight(region: Urban, line: Array[Vector2i], from: int, to: int) -> bool:
	var a: Cell = _cells[line[from]]
	var b: Cell = _cells[line[to]]
	var way := _offset(a,b)
	for n in range(from+1,to):
		var c: Cell = _cells[line[n]]
		var p := _offset(a,c)
		var foot := clampf(p.dot(way)/way.length_squared(),0.,1.)
		if p.distance_to(way*foot)>4600. or absf(c.height-lerpf(a.height,b.height,foot))>400.: return false
	return _dry(region,a.x,a.z,b.x,b.z)
