extends RefCounted
## Roads serve selected centres in three grades: links between settlements,
## ring roads with spokes round every large centre, and feeders to districts
## that neither reaches. The open country has no background grid.
## All route endpoints snap to integer world metres before window clipping.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Urban := preload("res://scripts/world/ring/urban_region.gd")
const Flora := preload("res://scripts/world/ring/flora.gd")
const Land := preload("res://scripts/world/ring/land_links.gd")
const Field := preload("res://scripts/world/ring/battlefield.gd")
var region: Urban
var interrupted := false
var intercity := PackedVector4Array()
var minor: Array[PackedVector4Array] = [PackedVector4Array(),PackedVector4Array()] # Streets and access roads, left out of wide maps.
var _x: int
var _z: int
const STEP := 4096
const PERIOD := Ring.LENGTH/STEP
const ROOFS := ["884936","506268","755f48","555045"]
const Pools := preload("res://scripts/assets/asset_pools.gd")
# A road is due wherever part of a project, about 7 km across, has none
# within this many metres of its centre.
const SERVED := 2600.
const ARM := 1700.
const SECTOR := 28. # Bays.
enum { LINK, ARTERIAL, STREET, ACCESS }
# Ring radii by rank of the centre, at most. Rank zero has none.
const RINGS := [[],[5200.],[9800.,4200.]]
const REACH := [0.,13000.,25000.] # Streets thin out up to this distance.
const WIDEST := 10800.
const SPACING := 3000.
const SPINE := 8 # Farthest pair of cores joined by a main axis, in tiles.
const COAST := 2048
const SHORE := 60. # Contour followed by coast and lakeside roads.
const EXTENT := Rect2(-1536,-1536,7168,7168)
const Works := preload("res://scripts/world/ring/service_district.gd")
var works: Works
var _extent := EXTENT
var _nearby := {}
var highways := PackedVector4Array()
var lanes := PackedVector4Array()
var paths := PackedVector4Array() # On foot to the stations, see station_ways.gd. No column gives way to one.
var towns: Array[Town] = []
var houses: Array[House] = []
var _salt: int
var climate := PackedVector4Array() # Corner temperatures, corner moistures.


class Town:
	var turn: Vector2
	var axis: Vector2
	var seed_value: int
	var length: float


# One road between two places, bent once. Points are metres from the corner of
# the owning tile or window.
class Trunk:
	var a: Vector2
	var mid: Vector2
	var b: Vector2
	var id: int
	var end: Vector2i # Regional tile at the far end.
	var towns := false
	var grade := LINK

	func _init(from: Vector2,to: Vector2,value: int,regional := true) -> void:
		a = from
		b = to
		id = value
		var side := (b-a).normalized().orthogonal()
		var bend := (id%345-172)*minf(9.,a.distance_to(b)/2500.) if regional else float(id%345-172)
		# Round offsets, never local positions. The same bend can be 260 km
		# from an atlas origin but only a few metres from a loaded chunk.
		mid = a+((b-a)*.5+side*bend).round()


class House:
	var point: Vector2
	var basis: Basis
	var size: Vector3
	var style: int
	var tower: bool


func _init(world: Ring, x: int, z: int, with_towns := true, wide := false, shared: Urban = null, span := STEP,
		regional_only := false, should_stop := Callable()) -> void:
	region = shared if shared else Urban.new(world)
	_salt = region.road_salt
	_x = x
	_z = z
	# A district can reach a highway outside the rendered plan. Include all
	# competing exits even if only the tip of one enters this window.
	var extra := 2 if wide else 0
	_extent = Rect2(0,0,span,span).grow(1536+extra*STEP)
	_links(with_towns,regional_only,should_stop)
	if interrupted or regional_only or not with_towns: return
	if not wide: climate = Flora.corners(world,x,z,span)
	if wide:
		for line in highways:
			var a := Vector2(line.x,line.y)/1024.
			var b := Vector2(line.z,line.w)/1024.
			var lo := (a.min(b)-Vector2.ONE).floor()
			var hi := (a.max(b)+Vector2.ONE).floor()
			for j in range(int(lo.y),int(hi.y)+1):
				for i in range(int(lo.x),int(hi.x)+1):
					var tile := Vector2(i,j)
					if not _nearby.has(tile): _nearby[tile] = PackedVector4Array()
					_nearby[tile].append(line)
	# Only build on land. Keep the turn and the entire lane together at seams.
	var profile: Pools = Pools.snapshot()
	for i in range(towns.size()-1,-1,-1):
		var t := towns[i]
		var end := t.turn+t.axis*t.length
		var sample := world.sample_at(x+roundi(end.x),z+roundi(end.y))
		var wall := Ring.wall_offset(x)
		if sample[0]<24. or sample[4]<18. or absf(z+end.y)>Ring.HALF-100. or absf(z+t.turn.y)>Ring.HALF-100. \
				or absf(end.x-wall)<260. or absf(t.turn.x-wall)<260. or not _secluded(t) \
				or world.land and world.land.drowned(x+roundi(end.x),z+roundi(end.y)):
			towns.remove_at(i)
		else:
			lanes.append(Vector4(t.turn.x,t.turn.y,end.x,end.y))
			if not wide: _lots(t,profile)


func start() -> Vector2i: return Vector2i(_x,_z)


# Old front that reaches this part of the plan, or null.
func front(bounds: Rect2) -> Field: return Field.reaching(region.world,_x+int(bounds.position.x),_z+int(bounds.position.y),int(bounds.size.x))


func near_distance(p: Vector2) -> float:
	# The extended road map covers several plans. Cache the small subset
	# relevant to each group of four by four structural bays.
	if _nearby.is_empty(): return distance_sq(p,highways,1048576.)
	var tile := (p/1024.).floor()
	if not _nearby.has(tile): return 1048576.
	return distance_sq(p,_nearby[tile],1048576.)


func _lots(t: Town, profile: Pools) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = t.seed_value
	for side in [-1.,1.]:
		var front := t.axis.orthogonal()*float(side)
		for i in range(37,int(t.length),29):
			var h := House.new()
			h.tower = i==37 and side>0.
			h.size = Vector3(rng.randi_range(14,24),rng.randi_range(1,3)*4+2,rng.randi_range(12,21))
			if h.tower: h.size.y = 25.
			h.style = profile.pick("house.tower" if h.tower else "house.home",rng)
			h.point = t.turn+t.axis*(i+rng.randf_range(-1.,1.))+front*(h.size.z*.5+rng.randf_range(10.,16.))
			h.basis = Basis.looking_at(-Vector3(front.x,0,front.y),Vector3.UP)
			if region.world.land and region.world.land.drowned(_x+roundi(h.point.x),_z+roundi(h.point.y),h.size.x*.5+12.): continue
			if distance_sq(h.point,highways)>34.*34.: houses.append(h)


# Loose trees and closed canopy of one open bay, leaving carriageways, yards
# and columns clear. Obstacles hold local X, local Z and a radius.
func grove(cell: Vector2i, macro: PackedFloat32Array, salt: int, obstacles: PackedVector3Array) -> Flora.Growth:
	var growth := Flora.Growth.new()
	if macro[0]<26.: return growth
	var land := region.world.land
	if land and land.barren(_x+cell.x*256+128,_z+cell.y*256+128)>.5: return growth
	var wet := land!=null and land.flows(_x+cell.x*256,_z+cell.y*256)
	var old := front(Rect2(0,0,STEP,STEP))
	var shift := old.shift(_x,_z) if old else Vector2i.ZERO
	var share := Flora.weights(macro[1],macro[2])
	var origin := Vector2(cell*256)
	var bounds := Rect2(origin,Vector2(256,256))
	var main := within(highways,bounds,52.)
	var local := within(lanes,bounds,78.)
	var service := within(works.lines,bounds,46.)+within(paths,bounds,46.)
	var rng := RandomNumberGenerator.new()
	rng.seed = salt
	_canopy(growth,share,origin,main,local,service,rng,obstacles)
	var vitality := smoothstep(14.,72.,macro[2])*(1.-smoothstep(12.,32.,absf(macro[1]-14.)))
	for j in rng.randi_range(1,4):
		var center := origin+Vector2(rng.randf_range(30.,226.),rng.randf_range(30.,226.))
		var h := rng.randf_range(7.,28.)
		var area := Flora.pick(share,rng.randf())
		if area in Flora.TREELESS or rng.randf()>Flora.LONE.get(area,1.): continue
		var kind := Flora.kind_in(area)
		var spread := 43.
		var count := roundi(vitality*rng.randf_range(4.,13.))
		if kind==Flora.UMBRELLA:
			# Single trees stand far apart, each with its own shade.
			spread = 120.
			count = rng.randi_range(2,4)
			h = rng.randf_range(8.,13.)
		elif kind in [Flora.CONIFER,Flora.EMERGENT]: h = rng.randf_range(15.,28.)
		elif kind==Flora.DRYLEAF: h = rng.randf_range(9.,17.)
		elif vitality<.1: continue
		for i in count:
			var p := center+Vector2.from_angle(rng.randf()*TAU)*rng.randf_range(3.,spread)
			var tall := h*rng.randf_range(.52,1.22)
			if not bounds.has_point(p): continue
			if minf(absf(p.x-bounds.get_center().x),absf(p.y-bounds.get_center().y))>93.: continue
			if distance_sq(p,main)<26.*26. or distance_sq(p,local)<52.*52.: continue
			if distance_sq(p,service)<20.*20.: continue
			if Array(obstacles).any(func(o: Vector3) -> bool: return Vector2(o.x,o.y).distance_squared_to(p)<o.z*o.z): continue
			if wet and land.river(_x+int(p.x),_z+int(p.y)).x<14. or wet and land.drowned(_x+int(p.x),_z+int(p.y),3.): continue
			if old and not old.spared(shift.x+p.x,shift.y+p.y): continue
			growth.trees.append(Vector3(p.x,tall,p.y))
			growth.kinds.append(kind)
	return growth


func _canopy(growth: Flora.Growth, share: PackedFloat32Array, origin: Vector2, main: PackedVector4Array, local: PackedVector4Array,
		service: PackedVector4Array, rng: RandomNumberGenerator, obstacles: PackedVector3Array) -> void:
	var old := front(Rect2(0,0,STEP,STEP))
	var shift := old.shift(_x,_z) if old else Vector2i.ZERO
	var cover := 0.
	for area: int in Flora.CANOPY: cover += share[area]*Flora.CANOPY[area]
	if cover<.05: return
	const EDGE := Flora.TILE*.7072 # Reach of a tile corner.
	for k in Flora.STEP:
		for i in Flora.STEP:
			var p := origin+Vector2(i+.5,k+.5)*Flora.TILE
			var tall := rng.randf_range(.82,1.18)
			var choice := rng.randf()*cover
			var area := Flora.TAIGA
			for option: int in Flora.CANOPY:
				if share[option]<.001: continue
				area = option
				choice -= share[option]*Flora.CANOPY[option]
				if choice<0.: break
			if region.world.land and region.world.land.drowned(_x+int(p.x),_z+int(p.y),30.): continue
			var depth := Flora.thicket(region.world,_x+int(p.x),_z+int(p.y),cover)
			if depth<0.: continue
			if distance_sq(p,main)<pow(26.+EDGE,2.) or distance_sq(p,local)<pow(52.+EDGE,2.) or distance_sq(p,service)<pow(20.+EDGE,2.): continue
			var free := true
			for o in obstacles:
				if p.distance_to(Vector2(o.x,o.y))<o.z+EDGE: free = false
			if not free: continue
			# Edges of a stand are younger than its heart.
			var h: float = Flora.STOREY[area]*tall*lerpf(.62,1.,smoothstep(0.,.16,depth))
			if old and not old.spared(shift.x+p.x,shift.y+p.y): continue
			growth.canopy.append(Vector4(p.x,p.y,h,Flora.kind_in(area)))


func _detour(a: Urban.Site,b: Urban.Site,idx: Vector2i,d: Vector2i) -> bool:
	var direct := b.local(a.x,a.z).length()
	for k in range(maxi(-1,d.y-1),mini(1,d.y+1)+1):
		for i in range(maxi(-1,d.x-1),mini(1,d.x+1)+1):
			var other := region.site(idx.x+i,idx.y+k)
			if other==a or other==b or other.tier<Urban.TOWN: continue
			var first := other.local(a.x,a.z).length()
			var second := other.local(b.x,b.z).length()
			# Retain the shorter edges of a local triangle. Strictly
			# decreasing length avoids circular decisions between links.
			if maxf(first,second)<direct and first+second<direct*1.54: return true
	return false


# Regional roads touching this window, owned by tiles up to two away.
func _links(populate: bool,regional_only: bool,should_stop: Callable) -> void:
	var pad := 1536+roundi(-_extent.position.x)
	for j in range(((_z-pad)>>14)-2,((_z+roundi(_extent.end.y)+pad)>>14)+3):
		for i in range(((_x-pad)>>14)-2,((_x+roundi(_extent.end.x)+pad)>>14)+3):
			if should_stop.is_valid() and should_stop.call():
				interrupted = true
				return
			var shift := Vector2(i*Urban.TILE-_x,j*Urban.TILE-_z)
			var roads := _regional(Vector2i(i,j))
			# A wide atlas needs the same intercity geometry and clipping, but
			# no construction plans, local streets or roadside settlement lots.
			if regional_only:
				for t: Trunk in roads: _road(t,shift,false)
				continue
			# Planning feeders is slow. Skip cities too far off to matter.
			var site := region.site(i,j)
			var hub := site.local(_x,_z)
			if site.tier>=Urban.TOWN and _extent.grow(2.*_spread(i,j)+1548.).has_point(hub): roads += _feeders(i,j)
			var land := Rect2(shift,Vector2.ONE*Urban.TILE)
			if site.tier>=Urban.CITY and _extent.grow(WIDEST+16000.).has_point(hub): roads += _rings(Vector2i(i,j))
			# A street belongs to the tile below its middle.
			if _extent.grow(8200.).intersects(land): roads += _arterials(Vector2i(i,j))
			if _extent.grow(400.).intersects(land): roads += _shore(Vector2i(i,j))
			for t: Trunk in roads: _road(t,shift,populate and t.towns)


# Links between neighbouring settlements, owned by their west or north end.
func _trunks(i: int,j: int) -> Array[Trunk]:
	var key := Vector2i(i,j)
	if region.trunks.has(key): return region.trunks[key]
	var result: Array[Trunk] = []
	region.trunks[key] = result
	var a := region.site(i,j)
	if not a.tier: return result
	for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE,Vector2i(-1,1)]:
		var b := region.site(i+d.x,j+d.y)
		if not b.tier: continue
		if a.tier==Urban.SMALL and b.tier==Urban.SMALL: continue
		if _detour(a,b,key,d): continue
		if d.x and d.y and region.site(i+d.x,j).tier and region.site(i,j+1).tier:
			var other := region.site(i+d.x,j)
			if region.site(i,j+1).local(other.x,other.z).length_squared()<b.local(a.x,a.z).length_squared(): continue
		_keep(result,_join(key,key,key+d,true))
	# A regional centre can cross a vacant district without filling it
	# with junctions.
	if a.tier<Urban.TOWN: return result
	for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
		if region.site(i+d.x,j+d.y).tier: continue
		var b := region.site(i+d.x*2,j+d.y*2)
		if b.tier>=Urban.TOWN and maxi(a.tier,b.tier)==Urban.CITY: _keep(result,_join(key,key,key+d*2,false))
	return result


func _keep(list: Array[Trunk],t: Trunk) -> void:
	if t: list.append(t)


# A pair of carriageways between two sites, unless water or the dividing
# wall is in the way. Measured from the tile that owns the road.
func _join(owner: Vector2i,key: Vector2i,other: Vector2i,with_towns: bool) -> Trunk:
	var ox := owner.x*Urban.TILE
	var oz := owner.y*Urban.TILE
	var a := region.site(key.x,key.y)
	var b := region.site(other.x,other.y)
	var t := Trunk.new(a.local(ox,oz),b.local(ox,oz),a.id^b.id)
	t.end = other
	t.towns = with_towns
	return t if _open(ox,oz,t) else null


func _connected(key: Vector2i) -> bool:
	if not _trunks(key.x,key.y).is_empty(): return true
	for d: Vector2i in [Vector2i.LEFT,Vector2i.UP,-Vector2i.ONE,Vector2i(1,-1),Vector2i(-2,0),Vector2i(0,-2)]:
		for t in _trunks(key.x+d.x,key.y+d.y):
			if t.end==key: return true
	return false


# A settlement left out by the regional rules picks one other within two
# tiles. A place already on the network may lie twice as far.
func _partner(key: Vector2i) -> Vector2i:
	if region.partners.has(key): return region.partners[key]
	region.partners[key] = key
	var home := region.site(key.x,key.y)
	if not home.tier or _connected(key): return key
	var options := []
	for dz in range(-2,3):
		for dx in range(-2,3):
			var other := key+Vector2i(dx,dz)
			var s := region.site(other.x,other.y)
			if s==home or not s.tier: continue
			options.append([s.local(home.x,home.z).length()*(1. if _connected(other) else 2.),other])
	options.sort()
	for option in options:
		var other: Vector2i = option[1]
		if not _join(key,key if key<other else other,other if key<other else key,false): continue
		region.partners[key] = other
		break
	return region.partners[key]


# The road chosen above. When two places pick each other, one of them owns it.
func _lifeline(key: Vector2i) -> Array[Trunk]:
	var other := _partner(key)
	if other==key or (other<key and _partner(other)==key): return []
	return [_join(key,key if key<other else other,other if key<other else key,false)]


# All roads between places owned by one tile, with the country roads that keep
# a landmass on one network. Those carry no villages.
func _regional(key: Vector2i) -> Array[Trunk]:
	if region.regional.has(key): return region.regional[key]
	var result := _trunks(key.x,key.y)+_lifeline(key)
	for course: Array in Land.shared(region.world).courses(self,key):
		var t := Trunk.new(course[0],course[2],course[3],false)
		t.mid = course[1]
		result.append(t)
	region.regional[key] = result
	return result


# Distance from the centre of a city to the farthest corner of its projects.
func _spread(i: int,j: int) -> float:
	var hub := region.site(i,j).local(i*Urban.TILE,j*Urban.TILE)
	var far := 0.
	for plan in region.structures(i,j):
		for corner: Vector2i in [Vector2i.ZERO,Vector2i(plan.size.x,0),plan.size,Vector2i(0,plan.size.y)]:
			var p := Vector2(plan.anchor-Vector2i(i,j)*64+plan.bay(corner))*Urban.Plate.BAY
			far = maxf(far,p.distance_to(hub))
	return far


# Roads to places that the regional network would miss: projects standing
# apart from their own city, and the far flanks of the largest bodies.
func _feeders(i: int,j: int) -> Array[Trunk]:
	var key := Vector2i(i,j)
	if region.feeders.has(key): return region.feeders[key]
	var result: Array[Trunk] = []
	region.feeders[key] = result
	var home := region.site(i,j)
	var hub := home.local(i*Urban.TILE,j*Urban.TILE)
	var roads := _surroundings(key)
	for plan in region.structures(i,j):
		# A metropolis has freight everywhere, so its districts are smaller.
		var sector := 12. if home.tier==Urban.METRO else SECTOR
		# Wings reach past the main body.
		var wing := Vector2.ONE*(plan._wing_depth() if home.tier==Urban.METRO else 0)
		var whole := Vector2(plan.size)+wing*2.
		var parts := Vector2i((whole*plan.module_length()/sector).ceil())
		for n in parts.x*parts.y:
			@warning_ignore("integer_division")
			var at := (Vector2(n%parts.x,n/parts.x)+Vector2.ONE*.5)/Vector2(parts)*whole-wing
			var middle := plan.anchor+Vector2i((Vector2(plan.axis)*at.x+Vector2(plan.cross)*at.y).round())
			# Bays relative to this tile. World metres exceed 32 bits.
			middle -= key*64
			var center := Vector2(middle)*Urban.Plate.BAY
			var target := hub
			var near := INF
			for line in roads:
				var foot := Geometry2D.get_closest_point_to_segment(center,Vector2(line.x,line.y),Vector2(line.z,line.w)).round()
				if foot.distance_to(center)<near:
					near = foot.distance_to(center)
					target = foot
			if home.tier==Urban.METRO:
				# Freight leaves a district along the axes of the column grid.
				if near<600. or _crossed(center,roads): continue
			elif near<SERVED: continue
			# Never reach past the city's own centre, so that a window knows
			# every tile whose roads can enter it.
			if near>center.distance_to(hub): target = hub
			for goal: Vector2 in [target,hub]:
				if goal.distance_to(center)<1024. or not _room(goal,(center-goal).normalized(),roads): continue
				var t := Trunk.new(center,goal,plan.id+n)
				if not _open(i*Urban.TILE,j*Urban.TILE,t): continue
				t.grade = ACCESS
				t.towns = region.site(i,j).dense
				result.append(t)
				roads.append(Vector4(t.a.x,t.a.y,t.mid.x,t.mid.y))
				roads.append(Vector4(t.mid.x,t.mid.y,t.b.x,t.b.y))
				break
	# Go on past the far end to the next road, so that the ends close up into
	# blocks. A few stay dead ends.
	for n in result.size():
		var dead := result[n]
		if (dead.id>>5)%8==0: continue
		var back := (dead.mid-dead.a).normalized()
		var axis := Vector2(region.structures(i,j)[0].axis).normalized()
		var best := 4200.
		var goal := Vector2.INF
		for along: Vector2 in [axis,-axis,axis.orthogonal(),-axis.orthogonal()]:
			if along.dot(back)>.45: continue
			for line in roads:
				var hit = Geometry2D.segment_intersects_segment(dead.a+along*350.,dead.a+along*best,Vector2(line.x,line.y),Vector2(line.z,line.w))
				if hit==null: continue
				best = dead.a.distance_to(hit)
				goal = hit
		if not goal.is_finite(): continue
		var away := (dead.a-goal).normalized()
		if not _room(goal,away,roads) or not _room(dead.a,-away,roads): continue
		var t := Trunk.new(dead.a,goal.round(),dead.id^90731,false)
		if not _open(i*Urban.TILE,j*Urban.TILE,t): continue
		t.grade = ACCESS
		t.towns = region.site(i,j).dense
		result.append(t)
		roads.append(Vector4(t.a.x,t.a.y,t.mid.x,t.mid.y))
		roads.append(Vector4(t.mid.x,t.mid.y,t.b.x,t.b.y))
	return result


# Links on the shortest way between neighbouring metropolitan cores, for wide
# maps. Every pair is searched inside its own frame, whatever the window.
func spines(low: Vector2i,high: Vector2i) -> PackedVector4Array:
	var cores: Array[Vector2i] = []
	for j in range(low.y-SPINE,high.y+SPINE+1):
		for i in range(low.x-SPINE,high.x+SPINE+1):
			if _rank(Vector2i(i,j))==2: cores.append(Vector2i(i,j))
	var chosen := {}
	for a in cores:
		for b in cores:
			if b<=a or maxi(absi(a.x-b.x),absi(a.y-b.y))>SPINE: continue
			var span := _between(a,b)
			# The longest side of a triangle of cores is no axis.
			if cores.any(func(c): return c!=a and c!=b and maxf(_between(a,c),_between(c,b))<span): continue
			for t in _course(a,b): chosen[t] = true
	return PackedVector4Array(chosen.keys())


func _between(a: Vector2i,b: Vector2i) -> float:
	var s := region.site(a.x,a.y)
	return region.site(b.x,b.y).local(s.x,s.z).length()


# Halves of the links on the way, in metres from the window corner.
func _course(a: Vector2i,b: Vector2i) -> Array[Vector4]:
	var low := a.min(b)-Vector2i.ONE*2
	var high := a.max(b)+Vector2i.ONE*2
	var net := {}
	for j in range(low.y,high.y+1):
		for i in range(low.x,high.x+1):
			var key := Vector2i(i,j)
			for t: Trunk in _trunks(i,j)+_lifeline(key):
				var from := _home(t.a,key)
				var to := _home(t.b,key)
				if from==to: continue
				for pair in [[from,to],[to,from]]:
					if not net.has(pair[0]): net[pair[0]] = []
					net[pair[0]].append([pair[1],t,key])
	var cost := {a:0.}
	var via := {}
	var open := {a:true}
	while not open.is_empty():
		var at: Vector2i
		var least := INF
		for key in open:
			if cost[key]<least:
				least = cost[key]
				at = key
		open.erase(at)
		if at==b: break
		for step in net.get(at,[]):
			var t: Trunk = step[1]
			var total: float = least+t.a.distance_to(t.mid)+t.mid.distance_to(t.b)
			if total>=cost.get(step[0],INF): continue
			cost[step[0]] = total
			via[step[0]] = [at,t,step[2]]
			open[step[0]] = true
	var result: Array[Vector4] = []
	var at := b
	while via.has(at) and at!=a:
		var t: Trunk = via[at][1]
		var shift := Vector2(via[at][2].x*Urban.TILE-_x,via[at][2].y*Urban.TILE-_z)
		var mid := t.mid+shift
		result.append(Vector4(t.a.x+shift.x,t.a.y+shift.y,mid.x,mid.y))
		result.append(Vector4(mid.x,mid.y,t.b.x+shift.x,t.b.y+shift.y))
		at = via[at][0]
	return result


# Tile of the centre at one end of a link.
func _home(p: Vector2,key: Vector2i) -> Vector2i:
	return key+Vector2i((p/Urban.TILE).floor())


func _crossed(center: Vector2,roads: Array[Vector4]) -> bool:
	for arm: Vector2 in [Vector2(ARM,0),Vector2(0,ARM)]:
		for line in roads:
			if Geometry2D.segment_intersects_segment(center-arm,center+arm,Vector2(line.x,line.y),Vector2(line.z,line.w))!=null: return true
	return false


# Tiles are planned in four turns, so that neighbours know each other's roads
# without waiting in a circle.
static func _turn(key: Vector2i) -> int:
	return (key.x&1)+2*(key.y&1)


# Another road may join only where few meet and none leaves the same way.
static func _room(at: Vector2,away: Vector2,roads: Array[Vector4]) -> bool:
	var meeting := 0
	for line in roads:
		var a := Vector2(line.x,line.y)
		var b := Vector2(line.z,line.w)
		var foot := Geometry2D.get_closest_point_to_segment(at,a,b)
		if foot.distance_squared_to(at)>90000.: continue
		meeting += 1
		var d := (b-a).normalized()
		if foot.distance_squared_to(b)>foot.distance_squared_to(a):
			if d.dot(away)>.94: return false
		elif d.dot(away)<-.94: return false
	return meeting<5


# Regional roads around one tile, measured from its corner.
func _surroundings(key: Vector2i) -> Array[Vector4]:
	var lines: Array[Vector4] = []
	for dz in range(-2,3):
		for dx in range(-2,3):
			var shift := Vector2(dx,dz)*Urban.TILE
			var roads := _regional(key+Vector2i(dx,dz))
			if maxi(absi(dx),absi(dz))<2: roads += _rings(key+Vector2i(dx,dz))+_arterials(key+Vector2i(dx,dz))+_shore(key+Vector2i(dx,dz))
			if maxi(absi(dx),absi(dz))==1 and _turn(key+Vector2i(dx,dz))<_turn(key): roads += _feeders(key.x+dx,key.y+dz)
			for t: Trunk in roads:
				var mid := t.mid+shift
				for p: Vector2 in [t.a+shift,t.b+shift]: lines.append(Vector4(p.x,p.y,mid.x,mid.y))
	return lines


# Directions of the links leaving one centre, in its own tile frame.
func _radials(key: Vector2i) -> PackedVector2Array:
	var hub := region.site(key.x,key.y).local(key.x*Urban.TILE,key.y*Urban.TILE)
	var found := PackedVector2Array()
	for dz in range(-2,3):
		for dx in range(-2,3):
			var shift := Vector2(dx,dz)*Urban.TILE
			for t: Trunk in _regional(key+Vector2i(dx,dz)):
				if hub!=t.a+shift and hub!=t.b+shift: continue
				found.append(t.mid+shift-hub)
	return found


# Rings follow the land a centre serves, half way to its neighbours at most.
# Corners without a link stand on the engineering axes of the main structure,
# and carry a spoke between the two rings.
func _rings(key: Vector2i) -> Array[Trunk]:
	if region.rings.has(key): return region.rings[key]
	var result: Array[Trunk] = []
	region.rings[key] = result
	var home := region.site(key.x,key.y)
	var rank := _rank(key)
	if not rank: return result
	var hub := home.local(key.x*Urban.TILE,key.y*Urban.TILE)
	var others := PackedVector2Array()
	for dz in range(-2,3):
		for dx in range(-2,3):
			var s := region.site(key.x+dx,key.y+dz)
			if s.tier>=Urban.CITY and s!=home and s.local(home.x,home.z).length()>9000.: others.append(s.local(home.x,home.z))
	var corners := [] # Angle, distance to the bend, linked.
	for p in _radials(key): corners.append([p.angle(),p.length(),true])
	var axis := Vector2(region.structures(key.x,key.y)[0].axis).angle()
	# No two centres share a size, a number of corners or a set of rings.
	var scale := lerpf(.72,1.3 if rank==1 else 1.05,((home.id>>9)&255)/255.)
	var sides := 5+(home.id>>17)%4
	var links := corners.size()
	for k in sides:
		var angle := wrapf(axis+k*TAU/sides+(((home.id>>(k*3))&7)-3.5)*.035,-PI,PI)
		var room := PI
		for n in corners.size(): room = minf(room,absf(angle_difference(angle,corners[n][0])))
		if room>.62: corners.append([angle,INF,false])
	corners.sort()
	var lines := []
	for level in RINGS[rank].size():
		var line := PackedVector2Array()
		for corner in corners: line.append(Vector2.from_angle(corner[0])*minf(corner[1],_radius(corner[0],others,rank,level,scale)))
		lines.append(line)
	var count := corners.size()
	var whole := PackedByteArray()
	whole.resize(count*3)
	for level in lines.size():
		var line: PackedVector2Array = lines[level]
		# Start at a link. An arc that meets water disappears up to its links.
		var first := 0
		while links and not corners[first][2]: first += 1
		var arc: Array[Trunk] = []
		var clear := true
		var from := 0
		for n in count:
			var i := (first+n)%count
			var j := (i+1)%count
			var turn := fposmod(float(corners[j][0])-float(corners[i][0]),TAU) if count>1 else TAU
			var t := Trunk.new((hub+line[i]).round(),(hub+line[j]).round(),hash(Vector3i(home.id,level,i)),false)
			var middle: float = corners[i][0]+turn*.5
			t.mid = (hub+Vector2.from_angle(middle)*maxf((line[i].length()+line[j].length())*.5,_radius(middle,others,rank,level,scale)*.94)).round()
			t.grade = ARTERIAL
			t.towns = true
			arc.append(t)
			clear = clear and t.a.distance_to(t.b)>400. and _open(key.x*Urban.TILE,key.y*Urban.TILE,t)
			if links and not corners[j][2] and n<count-1: continue
			# Most centres keep only part of a ring. The links do the rest.
			var kept: bool = hash(Vector3i(home.id,31+level,first+from))%100<([0,38,74][rank] if level<RINGS[rank].size()-1 or rank==1 else 100)
			if clear and kept:
				result.append_array(arc)
				for m in range(from,n+1): whole[level*count+(first+m)%count] = 1
			arc = []
			clear = true
			from = n+1
	# Corners without a link send a spoke out to the next one.
	var links_near := _links_near(key)
	for i in count:
		if corners[i][2] or not whole[i] or (rank==1 and i%2==0): continue
		var inner: Vector2 = (hub+lines[-1][i]).round() if lines.size()>1 else hub
		var edge: Vector2 = (hub+lines[0][i]).round()
		var parts := [[inner,edge]]
		if rank==2:
			var out := Vector2.from_angle(corners[i][0])
			var best := INF
			for line in links_near:
				var hit = Geometry2D.segment_intersects_segment(edge+out*900.,edge+out*15000.,Vector2(line.x,line.y),Vector2(line.z,line.w))
				if hit!=null: best = minf(best,edge.distance_to(hit))
			if best<INF: parts.append([edge,(edge+out*best).round()])
		for part in parts:
			if part[0].distance_to(part[1])<400.: continue
			var t := Trunk.new(part[0],part[1],hash(Vector3i(home.id,7,i)),false)
			if not _open(key.x*Urban.TILE,key.y*Urban.TILE,t): break
			t.grade = ARTERIAL
			result.append(t)
	return result


# The greatest centre within about 55 km is a metropolitan core, a local
# leader is a subcentre. The rest have no rings of their own.
func _rank(key: Vector2i) -> int:
	if region.ranks.has(key): return region.ranks[key]
	var home := region.site(key.x,key.y)
	var rank := 0
	if home.tier==Urban.METRO:
		rank = 2
		for dz in range(-3,4):
			for dx in range(-3,4):
				var other := region.site(key.x+dx,key.y+dz)
				if other.tier!=Urban.METRO or hash(other.id)<=hash(home.id): continue
				rank = mini(rank,0 if maxi(absi(dx),absi(dz))<3 else 1)
				if not rank: break
	region.ranks[key] = rank
	return rank


# Links and shore roads around one tile, measured from its corner.
func _links_near(key: Vector2i) -> PackedVector4Array:
	var links := PackedVector4Array()
	for dz in range(-2,3):
		for dx in range(-2,3):
			var shift := Vector2(dx,dz)*Urban.TILE
			var near := key+Vector2i(dx,dz)
			var roads := _regional(near)
			if maxi(absi(dx),absi(dz))<2: roads += _shore(near)
			for t: Trunk in roads:
				for p: Vector2 in [t.a+shift,t.b+shift]: links.append(Vector4(p.x,p.y,t.mid.x+shift.x,t.mid.y+shift.y))
	return links


# Coast and lakeside road through built-up land, one contour of the terrain.
func _shore(key: Vector2i) -> Array[Trunk]:
	if region.shores.has(key): return region.shores[key]
	var result: Array[Trunk] = []
	region.shores[key] = result
	const N := Urban.TILE/COAST
	var centres := []
	for dz in range(-1,2):
		for dx in range(-1,2):
			var s := region.site(key.x+dx,key.y+dz)
			if s.tier==Urban.METRO: centres.append(s.local(key.x*Urban.TILE,key.y*Urban.TILE))
	if centres.is_empty(): return result
	# Whole tiles far above or below the contour are common.
	var least := INF
	var most := -INF
	for j in range(0,N+1,N>>1):
		for i in range(0,N+1,N>>1):
			var y := _relief(key*N+Vector2i(i,j))
			least = minf(least,y)
			most = maxf(most,y)
	if least>SHORE+240. or most<SHORE-240.: return result
	var skip := PackedByteArray()
	for j in range(0,N,2):
		for i in range(0,N,2):
			# Look closely only where the coarse terrain comes near the contour.
			var low := INF
			var high := -INF
			for d: Vector2i in [Vector2i.ZERO,Vector2i(2,0),Vector2i(2,2),Vector2i(0,2)]:
				var y := _relief(key*N+Vector2i(i,j)+d)
				low = minf(low,y)
				high = maxf(high,y)
			skip.append(int(low>SHORE+90. or high<SHORE-90.))
	for j in N:
		for i in N:
			if skip[(j>>1)*(N>>1)+(i>>1)]: continue
			var cell := key*N+Vector2i(i,j)
			var h := PackedFloat32Array()
			for d: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN]: h.append(_relief(cell+d))
			var cuts := PackedVector2Array()
			for n in 4:
				var p := Vector2([Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN][n]+Vector2i(i,j))*COAST
				var q := Vector2([Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN][(n+1)&3]+Vector2i(i,j))*COAST
				if (h[n]<SHORE)==(h[(n+1)&3]<SHORE): continue
				cuts.append(p.lerp(q,clampf(inverse_lerp(h[n],h[(n+1)&3],SHORE),.04,.96)).round())
			if cuts.size()<2: continue
			var here := (Vector2(i,j)+Vector2.ONE*.5)*COAST
			if not centres.any(func(p): return p.distance_to(here)<14000.): continue
			for n in range(0,cuts.size(),2):
				var t := Trunk.new(cuts[n],cuts[n+1],hash(Vector3i(posmod(cell.x,Urban.PERIOD*N),cell.y,_salt+n)),false)
				t.mid = ((t.a+t.b)*.5).round()
				t.grade = ARTERIAL
				# The contour keeps to dry land by itself.
				var wall := Ring.wall_offset(key.x*Urban.TILE)
				if (t.a.x<wall)==(t.b.x<wall): result.append(t)
	return result


func _relief(corner: Vector2i) -> float:
	if not region.relief.has(corner): region.relief[corner] = region.world.height_at(Ring.along(corner.x*COAST),clampi(corner.y*COAST,-Ring.HALF,Ring.HALF))
	return region.relief[corner]


# Arterials follow the survey axes shared by four by four tiles, the same as
# the structures. Each runs from one link to the next and shares its line with
# no other, so their spacing varies and every one is connected at both ends.
func _arterials(key: Vector2i) -> Array[Trunk]:
	if region.arterials.has(key): return region.arterials[key]
	var result: Array[Trunk] = []
	region.arterials[key] = result
	if region.site(key.x,key.y).tier<Urban.CITY: return result
	var belt := Vector2i(posmod(key.x,Urban.PERIOD)>>2,key.y>>2)
	var seed_value := hash(Vector3i(belt.x,belt.y,_salt^2917))
	var heading := region.survey(key.x,key.y)
	# Positions inside one belt. Its lines continue across the inner tiles.
	var corner := Vector2(posmod(key.x,4),posmod(key.y,4))*Urban.TILE
	var links := _links_near(key)
	for i in links.size(): links[i] += Vector4(corner.x,corner.y,corner.x,corner.y)
	var cores := []
	for dz in range(-2,3):
		for dx in range(-2,3):
			var rank := _rank(key+Vector2i(dx,dz))
			if rank: cores.append([region.site(key.x+dx,key.y+dz).local(key.x*Urban.TILE,key.y*Urban.TILE),REACH[rank]])
	var middle := corner+Vector2.ONE*Urban.TILE*.5
	for family in 2:
		var along := heading if family==0 else heading.orthogonal()
		var side := along.orthogonal()
		var center := roundi(middle.dot(side)/SPACING)
		for n in range(center-4,center+5):
			var mark := hash(Vector3i(seed_value,family,n))
			var offset := (n+((mark&1023)/1023.-.5)*.72)*SPACING
			var from := side*offset+along*(middle.dot(along)-26000.)
			var to := from+along*52000.
			var stops := PackedFloat32Array()
			for line in links:
				var hit = Geometry2D.segment_intersects_segment(from,to,Vector2(line.x,line.y),Vector2(line.z,line.w))
				if hit!=null: stops.append(from.distance_to(hit))
			stops.sort()
			for i in range(1,stops.size()):
				var length := stops[i]-stops[i-1]
				if length<1700. or length>15000.: continue
				var center_point := from+along*(stops[i]+stops[i-1])*.5-corner
				if not Rect2(0,0,Urban.TILE,Urban.TILE).has_point(center_point): continue
				var id := hash(Vector3i(mark,roundi(center_point.x),roundi(center_point.y)))
				# Streets are close together round a core. Further out only a
				# few cross the widest blocks.
				var pull := 0.
				var inside := false
				for core in cores:
					var away := center_point.distance_to(core[0])
					pull = maxf(pull,1.-away/core[1])
					inside = inside or away<5200.
				if inside: continue
				if ((id>>8)&1023)/1023.>lerpf(.07+.16*smoothstep(4000.,11000.,length),1.,smoothstep(.05,.62,pull)): continue
				var t := Trunk.new((from+along*stops[i-1]-corner).round(),(from+along*stops[i]-corner).round(),id)
				if not _open(key.x*Urban.TILE,key.y*Urban.TILE,t): continue
				t.grade = STREET
				t.towns = true
				result.append(t)
	return result


# A ring gives way to a neighbouring centre without losing its place.
func _radius(angle: float,others: PackedVector2Array,rank: int,level: int,scale: float) -> float:
	var out := Vector2.from_angle(angle)
	var full: float = float(RINGS[rank][0])*scale
	var far := full
	for p in others:
		var toward := p.normalized().dot(out)
		if toward>.05: far = minf(far,p.length()*.62/toward)
	return maxf(far,full*.55)*float(RINGS[rank][level])/float(RINGS[rank][0])


func _open(ox: int,oz: int,t: Trunk) -> bool:
	var wall := Ring.wall_offset(ox)
	if (t.a.x<wall)!=(t.b.x<wall) or (t.a.x<wall)!=(t.mid.x<wall): return false
	for start: Vector2 in [t.a,t.b]:
		var n := ceili(start.distance_to(t.mid)/1400.)
		for k in n+1:
			var p := start+((t.mid-start)*(float(k)/n)).round()
			if not region.dry(Ring.along(ox+roundi(p.x)),oz+roundi(p.y)): return false
	return true


func _road(course: Trunk, shift: Vector2, populate: bool) -> void:
	var a := course.a+shift
	var b := course.b+shift
	var mid := course.mid+shift
	var id := course.id
	if not Rect2(a,Vector2.ZERO).expand(b).expand(mid).grow(340.).intersects(_extent): return
	highways.append(Vector4(a.x,a.y,mid.x,mid.y))
	highways.append(Vector4(mid.x,mid.y,b.x,b.y))
	if course.grade>=STREET:
		minor[course.grade-STREET].append(highways[-2])
		minor[course.grade-STREET].append(highways[-1])
	if course.grade==LINK:
		intercity.append(highways[-2])
		intercity.append(highways[-1])
		if id%4!=0: return
	if not populate or id%5==0: return
	# City streets are shorter than the regional roads, and a long one can
	# serve a village on either half.
	if a.distance_to(b)<(1700. if course.grade==LINK else 900.): return
	for half in 2 if course.grade!=LINK and a.distance_to(b)>2900. else 1:
		var town := Town.new()
		var start := a if (id&1)!=half else b
		town.turn = start+((mid-start)*.56).round()
		town.axis = (mid-start).normalized().orthogonal()*(1. if (id>>(1+half))&1 else -1.)
		town.length = 132.+((id>>(9+half*3))%80)
		town.seed_value = id+half*7919
		if _extent.has_point(town.turn): towns.append(town)


# A village lane ends in open ground, clear of every other road.
func _secluded(t: Town) -> bool:
	for k in range(60,int(t.length)+30,30):
		if distance_sq(t.turn+t.axis*k,highways)<minf(k*.9,64.)*minf(k*.9,64.): return false
	return true


static func distance_sq(p: Vector2, lines: PackedVector4Array, limit := INF) -> float:
	var best := limit
	for line in lines:
		var a := Vector2(line.x,line.y)
		var d := Vector2(line.z,line.w)-a
		var v := p-a
		best = minf(best,(v-d*clampf(v.dot(d)/d.length_squared(),0.,1.)).length_squared())
	return best


static func within(lines: PackedVector4Array, bounds: Rect2, padding: float) -> PackedVector4Array:
	var result := PackedVector4Array()
	for line in lines:
		var a := Vector2(line.x,line.y)
		var b := Vector2(line.z,line.w)
		var d := b-a
		var n := d.normalized().orthogonal()
		if Rect2(a,Vector2.ZERO).expand(b).grow(padding).intersects(bounds) and \
				absf((bounds.get_center()-a).dot(n))<=padding+bounds.size.dot(n.abs())*.5:
			result.append(line)
	return result
