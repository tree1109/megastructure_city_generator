extends RefCounted
## Air raids on the megastructures behind the fronts of battlefield.gd. All of it
## follows from the place alone: two plans that share a border agree about every
## hit on both sides of it. Bays count in the numbers of the whole ring.
##
## The largest bombs brought down everything round one column, see brings_down().
## Smaller ones went through the deck that lay open to the sky, see hits(). They
## struck between the streets of the plan, where the hole leaves the giant beams
## along the grid alone. The smallest broke the upper skin and stopped in the
## rooms below it, see bomb_pit.gd.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Field := preload("res://scripts/world/ring/battlefield.gd")
const BAY := 256
const PERIOD := Ring.LENGTH>>8
enum { BOMB, BUSTER, NUKE }
const RADIUS := [Vector2(6.2,8.2),Vector2(16.,19.),Vector2(41.,45.)]
# Bays across the square that holds one candidate, and how many of them fell.
const CELL := [1,2,4]
const SHARE := [1.,.62,1.]
const THROUGH := [0.,.4,.8] # Odds that the next deck below was hit too.
const CLOSE := 2.6 # Bays from the middle, up to where it was at its worst,
const FAR := 13. # and where the last bomb fell.
const RAIDS := [{
	"title":"蒼國南緣的巨構",
	"seed":Ring.DEFAULT_SEED,
	"great":[Vector2i(9118,-390)], # Corners of the grid.
},{
	"title":"千瀨連和維拉諾諸港西邊前線旁的巨構",
	"seed":Ring.DEFAULT_SEED,
	"great":[Vector2i(6615,1558)],
},{
	"title":"維拉諾諸港和雪野國東邊前線旁的巨構",
	"seed":Ring.DEFAULT_SEED,
	"great":[Vector2i(8090,-3830)],
},{
	"title":"千瀨連和隴國前線旁的巨構",
	"seed":Ring.DEFAULT_SEED,
	"great":[Vector2i(5930,3818)],
}]


class Hit:
	var kind: int
	var quarter: Vector2i # Seen from the middle of the bay.
	var offset: Vector2 # From the middle of that quarter, in metres.
	var radius: float
	var salt: int

	func at() -> Vector2: return Vector2.ONE*BAY*.5+Vector2(quarter)*BAY*.25+offset


var great: Array[Vector2i] = []
var zero := Vector2.INF # Bays to the middle of a hydrogen bomb on the ground, if one fell in reach.
var _origin: Vector2i
var _salt: int


## The raids that reach a plan, or nothing. `origin` is its first bay.
static func over(world: Ring, origin: Vector2i, side: int):
	for raid: Dictionary in RAIDS:
		if raid.seed!=world.world_seed: continue
		var found := new()
		found._origin = origin
		found._salt = world.world_seed*37+4801
		for corner: Vector2i in raid.great:
			var p := Vector2i(posmod(corner.x-origin.x+PERIOD/2,PERIOD)-PERIOD/2,corner.y-origin.y)
			if Rect2(Vector2.ZERO,Vector2.ONE*side).grow(FAR+3.).has_point(p): found.great.append(p)
		if not found.great.is_empty(): return found
	for data: Dictionary in Field.BLASTS:
		if data.seed!=world.world_seed: continue
		var p: Vector2 = Vector2(Ring.along(data.x-origin.x*BAY),data.z-origin.y*BAY)/BAY+data.zero/BAY
		if not Rect2(Vector2.ZERO,Vector2.ONE*side).grow(Field.FAR/BAY+2.).has_point(p): continue
		var found := new()
		found._origin = origin
		found._salt = world.world_seed*37+4801
		found.zero = p
		return found
	return null


## Metres from a hydrogen bomb to a place, in bays of the plan.
func blown(at: Vector2) -> float: return zero.distance_to(at)*BAY if zero.is_finite() else INF


func _roll(i: int, y: int, k: int, stream: int) -> float:
	return (hash([posmod(i+_origin.x,PERIOD),y,k+_origin.y,_salt+stream])&0xffffff)/16777216.


## Bays from the middle of a bay to the nearest of the largest bombs.
func away(i: int, k: int) -> float:
	var best := INF
	for p in great: best = minf(best,Vector2(p).distance_to(Vector2(i+.5,k+.5)))
	return best


func heat(i: int, k: int) -> float:
	if zero.is_finite(): return .6*(1.-smoothstep(5000.,Field.FAR,blown(Vector2(i+.5,k+.5))))
	return 1.-smoothstep(CLOSE,FAR,away(i,k))


## Whether this deck fell, given how many others were above it. The hole gets
## narrower on its way down.
func brings_down(i: int, y: int, k: int, above: int) -> bool:
	if zero.is_finite(): # The wave came from the side and took whole stacks near it, single decks beyond.
		var far := blown(Vector2(i+.5,k+.5))
		var odds := lerpf(.85,.32,smoothstep(4500.,6500.,far))*(1.-smoothstep(6500.,11500.,far))
		return _roll(i,0,k,3)*.7+_roll(i,y,k,1)*.3<odds
	var d := away(i,k)
	if d<1.: return true
	if d<1.7: return _roll(i,y,k,1)<1.-above*.3
	if d<2.3: return _roll(i,y,k,1)<.45-above*.25
	return d<2.7 and above==0 and _roll(i,y,k,1)<.2


## What the shock added to the strain on the decks that held.
func shock(i: int, k: int) -> float:
	if zero.is_finite(): return .3*(1.-smoothstep(5000.,13000.,blown(Vector2(i+.5,k+.5))))
	return .34*exp(-maxf(0.,away(i,k)-1.)/2.4)


## Whether the shaft of a core broke.
func broke(corner: Vector2i) -> bool:
	if blown(Vector2(corner))<7500.: return true
	return corner in great


## How much of a column or beam the shock took, by a corner of the grid. Above 1
## nothing withstood it.
func blast(at: Vector2) -> float:
	if zero.is_finite(): return 1.2*(1.-smoothstep(5000.,11000.,blown(at)))
	var best := INF
	for p in great: best = minf(best,Vector2(p).distance_to(at))
	return 1.3*(1.-smoothstep(1.2,2.6,best))


## Holes in the open deck of a bay, at most one for each quarter.
func hits(i: int, k: int) -> Array[Hit]:
	var found: Array[Hit] = []
	var warm := heat(i,k)
	if warm<=0. or away(i,k)<1.: return found
	var taken := {}
	for kind: int in [NUKE,BUSTER,BOMB]:
		var side: int = CELL[kind]
		var gx := posmod(i+_origin.x,PERIOD)
		var cell := Vector2i(floori(float(gx)/side),floori(float(k+_origin.y)/side))
		var roll := func(n: int) -> float: return (hash([cell,kind,_salt,n])&0xffffff)/16777216.
		for n in (3 if kind==BOMB else 1):
			if roll.call(n*8)>=SHARE[kind]*warm: continue
			var bay := cell*side+Vector2i(int(roll.call(n*8+1)*side),int(roll.call(n*8+2)*side))
			if bay!=Vector2i(gx,k+_origin.y): continue
			var hit := Hit.new()
			hit.kind = kind
			hit.quarter = Vector2i(1 if roll.call(n*8+3)<.5 else -1,1 if roll.call(n*8+4)<.5 else -1)
			if taken.has(hit.quarter): continue
			taken[hit.quarter] = true
			hit.radius = lerpf(RADIUS[kind].x,RADIUS[kind].y,roll.call(n*8+5))
			# The rooms along an open edge of the deck end before those of a pit.
			var room := maxf(0.,46.-hit.radius) if kind!=BOMB else 26.
			hit.offset = Vector2(roll.call(n*8+6)-.5,roll.call(n*8+7)-.5)*2.*room
			hit.salt = hash([gx,k+_origin.y,kind,n,_salt])
			found.append(hit)
	return found


## Whether rain and light reach a deck, so that something grows there.
func open(history, key: Vector3i) -> bool:
	if away(key.x,key.z)<2.6: return true
	for y in history.city.plan.volume.cell_at(key.x,key.z).floors:
		if y>key.y and not history.fallen.has(Vector3i(key.x,y,key.z)): return false
	return true


# --- What they hit ------------------------------------------------------------

## Puts the holes of a plan into `history`, by deck, once it is known what fell.
## Marks the decks below that caught the rubble.
func survey(history) -> void:
	var found: Dictionary = history.holes
	var v = history.city.plan.volume
	for k in v.SIDE:
		for i in v.SIDE:
			for hit in hits(i,k):
				var shell: Hit = hit
				var floors: PackedInt32Array = v.cell_at(i,k).floors
				if hit.kind==BOMB:
					for n in range(floors.size()-1,-1,-1):
						var key := Vector3i(i,floors[n],k)
						if history.fallen.has(key): continue
						if found.get(key,[]).all(func(other: Hit) -> bool: return other.at().distance_to(hit.at())>other.radius+42.) and _free(history,key,hit): _opens(history,history.pits,key,hit)
						break
					continue
				for n in range(floors.size()-1,-1,-1):
					var key := Vector3i(i,floors[n],k)
					if history.fallen.has(key): continue
					var taken: Array = found.get(key,[]).map(func(other: Hit) -> Vector2i: return other.quarter)
					if n==floors.size()-1 or shell==hit:
						# The next quarter that has room for it.
						for turn in 4:
							if not shell.quarter in taken and _free(history,key,shell): break
							shell.quarter = Vector2i(-shell.quarter.y,shell.quarter.x)
					if shell.quarter in taken or not _free(history,key,shell): break
					if not _opens(history,found,key,shell) or n==0: break
					var low := Vector3i(i,floors[n-1],k)
					if history.fallen.has(low): break
					if _roll(i,floors[n],k,50+shell.salt%97)>=THROUGH[shell.kind]:
						_strew(history,low,shell)
						break
					# What got through one deck was spent on the next.
					var next := Hit.new()
					next.kind = BUSTER
					next.quarter = shell.quarter
					next.offset = shell.offset*.8
					next.radius = lerpf(14.,18.,_roll(i,floors[n],k,60))
					next.salt = hash([shell.salt,n])
					if not _free(history,low,next):
						_strew(history,low,shell)
						break
					shell = next


# Adds a hole, unless what is left of the deck has no room for it.
func _opens(history, holes: Dictionary, key: Vector3i, hit: Hit) -> bool:
	var row: Array = holes.get_or_add(key,[])
	row.append(hit)
	var form = load("res://scripts/world/ring/terrace.gd").new(history.city,key,history,false)
	if row.size()==(form.pits if hit.kind==BOMB else form.craters).size(): return true
	row.pop_back()
	if row.is_empty(): holes.erase(key)
	return false


func _strew(history, key: Vector3i, hit: Hit) -> void:
	var record = history.decks[key]
	record.debris = maxi(record.debris,1)
	record.under = hit.quarter


# Not where a street of the plan, a tunnel, a pier, a tall building or a plant
# is in the way, and only where the deck is whole.
func _free(history, key: Vector3i, hit: Hit) -> bool:
	var city = history.city
	var v = city.plan.volume
	if v.is_partial(key) or city.special.has(key) or v.parks.has(key) or v.factories.airport(key) or v.factories.covers(key): return false
	if city.quarantine.faces.has(key) or city.ramp_at(key) or city.edge_roads.pieces.has(key) or v.trunks.carried(key): return false
	# Another plan does not know what happened here, so nothing reaches over the border.
	if not Rect2(Vector2.ZERO,Vector2.ONE*v.SPAN).grow(-hit.radius*HARM[hit.kind][-1]*1.25).has_point(Vector2(key.x,key.z)*BAY+hit.at()): return false
	var q := hit.quarter
	if v.factories.quarter(key,Vector3i(q.x,0,q.y)) or city.plazas.get(key,Vector3i.ZERO)==Vector3i(q.x,0,q.y): return false
	if v.cores.has(Vector2i(key.x+int(q.x>0),key.z+int(q.y>0))): return false
	if hit.kind==NUKE and city.roundabouts.has(key): return false
	for site in city.sites_at.get(key,[]):
		var box: AABB = site.bounds
		if Rect2(box.position.x,box.position.z,box.size.x,box.size.z).grow(hit.radius+3.).has_point(Vector2(key.x,key.z)*BAY+hit.at()): return false
	var area := Rect2(Vector2(key.x,key.z)*BAY+hit.at(),Vector2.ZERO).grow(hit.radius+6. if hit.kind!=BOMB else 19.)
	if city.viaducts.fills(area,key.y-46.,key.y+4.) or city.viaducts.on_pier(area,key.y) or city.viaducts.landing(key,area.get_center(),hit.radius+12.): return false
	for r: Rect2 in city.viaducts.metro.holes(key)+city.viaducts.metro.huts(key): if r.intersects(area): return false
	return true


# --- What it did to the houses ------------------------------------------------

enum Harm { GONE, STUMP, FRAME, SHELL, NONE }
# Where each of them ends, in radii of the hole. Small bombs did not burn as far.
const HARM := [[1.5,2.1,3.1,4.2],[1.25,1.8,2.7,3.7],[1.12,1.7,2.9,4.1]]
const AROUND := [0.,1.5,2.9,4.3] # The same round the largest bombs, in bays.


## What was left of a building at a place of the plan, and the way from the blast.
## `luck` from 0 to 1 blurs the borders.
func harm(history, key: Vector3i, p: Vector2, luck: float) -> Array:
	var worst: int = Harm.NONE
	var away := Vector2.RIGHT
	var jitter := .8+.4*luck
	if zero.is_finite():
		var far := blown(p/BAY)*(.88+.24*luck)
		return [Harm.STUMP if far<Field.FOOTINGS else Harm.FRAME if far<Field.SKELETONS else Harm.SHELL if far<Field.FAR else Harm.NONE,(p/BAY-zero).normalized()]
	for corner in great:
		var d := p/BAY-Vector2(corner)
		for n in AROUND.size():
			if d.length()*jitter>=AROUND[n] or n>=worst: continue
			worst = n
			away = d.normalized()
	for k in range(-1,2):
		for i in range(-1,2):
			var bay := key+Vector3i(i,0,k)
			for hit: Hit in history.holes.get(bay,[])+history.pits.get(bay,[]):
				var d := p-Vector2(bay.x,bay.z)*BAY-hit.at()
				var limits: Array = HARM[hit.kind]
				for n in limits.size():
					if d.length()/hit.radius*(jitter if n else 1.)>=limits[n] or n>=worst: continue
					worst = n
					away = d.normalized()
	return [worst,away]


## The tall buildings that burnt out, as ruins of war_ruins.gd.
func gut(history) -> Dictionary:
	const Ruins := preload("res://scripts/world/ring/war_ruins.gd")
	var found := {}
	for site in history.city.sites:
		if history.fallen.has(site.key) or not zero.is_finite() and away(site.key.x,site.key.z)>AROUND[3]+1. and not _near_hole(history,site.key): continue
		var box: AABB = site.parts[0]
		for n in range(1,site.main_count): box = box.merge(site.parts[n])
		var middle := box.get_center()
		var p := Vector2(middle.x,middle.z)
		var world := Vector2i(posmod(roundi(p.x)+_origin.x*BAY,Ring.LENGTH),roundi(p.y)+_origin.y*BAY)
		var id: int = hash([world,site.key.y,_salt])&0xffffff
		var blow := harm(history,site.key,p,(id%997)/997.)
		if blow[0]==Harm.NONE: continue
		var r := Ruins.Ruin.new()
		r.kind = Ruins.TOWER
		r.at = p
		r.size = Vector2(box.size.x,box.size.z)
		r.storeys = maxi(1,roundi(box.size.y/Ruins.STOREY))
		# Large frames of concrete stood where small houses were blown away.
		r.left = Ruins.FRAME if blow[0]<=Harm.FRAME else Ruins.SHELL
		r.away = blow[1]
		r.id = id
		for n in site.parts.size(): if minf(site.parts[n].size.x,site.parts[n].size.z)>6. and site.parts[n].size.y>5.: r.bodies.append(site.parts[n])
		if r.bodies.is_empty(): r.bodies.append(box)
		found[site] = r
	return found


func _near_hole(history, key: Vector3i) -> bool:
	for k in range(-1,2): for i in range(-1,2): if history.holes.has(key+Vector3i(i,0,k)): return true
	return false
