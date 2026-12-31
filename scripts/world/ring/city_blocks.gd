extends "res://scripts/assets/environment_assets.gd".Building
const Pools := preload("res://scripts/assets/asset_pools.gd")
## Street-facing plots. All coordinates are local metres, with absolute deck Y.
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
# IDs match planning uses except 3/4. Only a network source can build those.
const HALF := Volume.BAY>>1
const SETBACK := 36
const ACCESS := 18
const WATER := 1<<Net.WATER
const POWER := 1<<Net.POWER
const FREIGHT := 1<<Net.FREIGHT
const ROAD := 1<<Net.ROAD
var plan: Plan
var built_networks: Dictionary
var sites: Array[Site] = []
var sites_at := {}
var counts := PackedInt32Array()
var pools: int # Stamp of the asset weights its buildings came from.
var streets: Array[AABB] = []
var street_arms := {}
# Junctions of two arterials turn round an island. A plaza keeps one quarter
# of an important crossing free of buildings, stored as its diagonal.
const CIRCLE := 22.
const ISLAND := 10.
var roundabouts: Dictionary[Vector3i,bool] = {}
const EdgeRoads := preload("res://scripts/world/ring/edge_roads.gd")
var edge_roads: EdgeRoads
const Viaducts := preload("res://scripts/world/ring/viaducts.gd")
var viaducts: Viaducts
var plazas: Dictionary[Vector3i,Vector3i] = {}
var ramps: Dictionary[Vector2i,Volume.Ramp] = {}
const Sewer := preload("res://scripts/world/ring/sewer_plan.gd")
var sewer: Sewer
const Special := preload("res://scripts/world/ring/special_deck.gd")
var special: Dictionary[Vector3i,Array] = {} # Lots of a bay given to one use.
const Quarantine := preload("res://scripts/world/ring/quarantine.gd")
var quarantine: Quarantine
const Grown := preload("res://scripts/world/ring/grown_streets.gd")
var grown: Grown # Superblocks whose plan gave way to old quarters.
# Enclosed overhead service ducts, not walkable links.
var galleries := {}
var wings := 0
const FACADE := ["a69f92","969c9a","a4a59c","908b80","858c8b"]
var levels: Array[int] = []
var top: float
var _salt: int


class Site:
	var key: Vector3i
	var kind: int
	var services: int
	var frontage: int
	var entry: Vector3
	var tap: Vector3
	var bounds: AABB
	var parts: Array[AABB] = []
	# The main stack contains the entrance and shared stair shaft. Later
	# volumes are independent closed wings, plant rooms or roof structures.
	var main_count: int
	var variant: int

	func low_rise() -> bool:
		return kind>=MARKET

	# Reuse circulation and door clearances without losing the actual use.
	func profile() -> int:
		if kind in [MARKET,CIVIC]: return STATION
		return WORKS if low_rise() else kind

	# A works has a street-facing hall and a rear process yard. The round
	# vessels have bounding boxes for planning, never habitable floors.
	func interior_count() -> int:
		return 1 if kind==WORKS else main_count

	func stack(index: int) -> bool:
		return kind==WORKS and index>0 and (variant==4 or (variant==3 and index==2))


class Junction:
	var arms := {}
	var reserved := {}
	var services := 0
	var sources := 0

	func connect_arm(direction: Vector3i, flag: int) -> void:
		services |= flag
		if direction.x and direction.z:
			reserved[direction] = true
		else:
			arms[direction] = arms.get(direction,0) | flag


func _init(zones: Plan, graphs: Dictionary) -> void:
	var profile: Pools = Pools.snapshot()
	pools = profile.stamp()
	plan = zones
	counts.resize(Plan.USES)
	built_networks = graphs
	top = plan.volume.top
	_salt = plan.volume.data.sub_seed(270,Volume.BAY)
	viaducts = Viaducts.new(plan.volume)
	var nodes: Dictionary[Vector3i,Junction] = {}
	var road: Net = graphs[Net.ROAD]
	for p in road.adjacency: nodes[p] = Junction.new()
	for i in 4:
		var net: Net = graphs[i]
		assert(net.plan==plan and net.kind==i)
		for p in net.sources: nodes[p].sources |= 1<<i
		for edge in net.edges:
			var a := Vector3i((edge.points[1]-edge.points[0]).sign())
			var b := Vector3i((edge.points[-2]-edge.points[-1]).sign())
			nodes[edge.a].connect_arm(a,1<<i)
			nodes[edge.b].connect_arm(b,1<<i)
		# Outside the window a half-edge supplies exactly the same frontage.
		for port in net.ports: nodes[port.a].connect_arm(port.b-port.a,1<<i)
	for p in nodes:
		var node := nodes[p]
		var center := road.position(p)
		for d: Vector3i in node.arms:
			if node.arms[d] & ROAD:
				var end := center+Vector3(d)*HALF
				var side := Vector3(d.z,0,d.x).abs()*(road.half_width(p,d)-7.)
				var strip := AABB(center,Vector3.ZERO).expand(end).grow(7.)
				streets.append(AABB(strip.position-side,strip.size+side*2.))
				if not street_arms.has(p): street_arms[p] = []
				street_arms[p].append(d)
		if _crosses(road,p): roundabouts[p] = true
		var room := _headroom(p)
		if room<24: continue
		var id := road.global_key(p)
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(id)^_salt
		var sources := node.sources
		var cluster: Array[Site] = []
		var assigned := PackedByteArray()
		var lot := plan.parcels[p]
		assigned.resize(lot.uses.size())
		var allocated := 0
		var height_field := plan.volume.district_field(p.x,p.y,p.z,923)
		var crown := plan.volume.cell_at(p.x,p.z).floors[-1]==p.y
		var square := _square(road,p,node,room)
		if square!=Vector3i.ZERO: plazas[p] = square
		var use := Special.kind_at(plan,p) if not sources and not roundabouts.has(p) else -1
		if use>=0: special[p] = []
		for index in 4:
			var dx := Vector3i.RIGHT if index&1 else Vector3i.LEFT
			var dz := Vector3i.BACK if index&2 else Vector3i.FORWARD
			if dx+dz==square or plan.volume.factories.quarter(p,dx+dz): continue
			if node.reserved.has(dx+dz): continue
			# Keep the barrel and its diagonal street exit free on all levels.
			var corner := Vector2i(p.x+int(dx.x>0),p.z+int(dz.z>0))
			if plan.volume.cores.has(corner): continue
			var slot := next_use(lot,assigned,allocated)
			var zone := int(lot.uses[slot])
			var sx := _front_score(node.arms.get(dx,0),zone)
			var sz := _front_score(node.arms.get(dz,0),zone)
			if maxi(sx,sz)==0: continue
			if use>=0:
				var place := Special.quadrant(plan,p,use,center,Vector2(dx.x,dz.z),room,hash([id,index,"special"]))
				if place and not plan.volume.trunks.blocks(place.area,p.y) and not viaducts.on_pier(place.area,p.y) and viaducts.ceiling(place.area,p.y)>place.height: special[p].append(place)
				continue
			var along := dx if sx>sz or (sx==sz and rng.randi()%2==0) else dz
			var inward := dz if along==dx else dx
			var site := Site.new()
			site.key = p
			site.services = node.services | node.sources
			site.frontage = node.arms[along]
			if sources & WATER:
				site.kind = PUMP
			elif sources & POWER:
				site.kind = SUBSTATION
			else:
				site.kind = zone
			var style := RandomNumberGenerator.new()
			style.seed = hash(id)^_salt^(index+1)*73939
			site.variant = profile.pick(IDS[site.kind],style)
			var limit := room if not crown else mini(216+roundi(144.*height_field),int(minf(plan.volume.factories.headroom(p),9999.)))
			var quarter := Rect2(center.x,center.z,0,0).expand(Vector2(center.x+dx.x*HALF,center.z+dz.z*HALF))
			limit = mini(limit,int(minf(viaducts.ceiling(quarter,p.y,false),9999.)))
			if limit<36: continue
			wings += shape_site(site,center,Vector3(along),Vector3(inward),limit,rng,style,height_field,crown)
			var ground := Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z)
			var dug := viaducts.metro.on_stairs(ground,p.y)
			if not dug and viaducts.on_pier(ground,p.y): continue
			if dug or viaducts.ways.covers(ground.grow(3.),p.y):
				# It went when the road or the station came. The others stay what they were.
				if site.kind==zone:
					assigned[slot] += 1
					allocated += 1
				continue
			if plan.volume.trunks.blocks(Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z),p.y): continue
			cluster.append(site)
			if site.kind==PUMP: sources &= ~WATER
			elif site.kind==SUBSTATION: sources &= ~POWER
			else:
				assigned[slot] += 1
				allocated += 1
			sites.append(site)
			if not sites_at.has(p): sites_at[p] = []
			sites_at[p].append(site)
			counts[site.kind] += 1
			top = maxf(top,site.bounds.end.y+24.)
			if not levels.has(p.y): levels.append(p.y)
		_conduits(p,cluster,hash(id)^_salt)
	_gardens(road)
	# Facilities reserve blocks instead of creating ordinary street-facing sites.
	for lot in plan.volume.factories.lots:
		if lot.deck and lot.bays().intersects(Rect2i(0,0,Volume.SIDE,Volume.SIDE)) and not levels.has(int(lot.y)):
			levels.append(int(lot.y))
	for key in special:
		if not special[key].is_empty() and not levels.has(key.y): levels.append(key.y)
	levels.sort()
	for post in plan.volume.cores.values():
		var ramp := Volume.Ramp.new(self,post)
		if not ramp.stations.is_empty(): ramps[post.cell] = ramp
	sewer = Sewer.new(self)
	edge_roads = EdgeRoads.new(self)
	grown = Grown.new(self)
	quarantine = Quarantine.new(self)


# Memorial gardens lie in the green belt, which no street reaches.
func _gardens(road: Net) -> void:
	for p in plan.parcels:
		if plan.parcels[p].kind!=Plan.NATURE or Special.kind_at(plan,p)!=Special.MEMORIAL: continue
		var room := _headroom(p)
		var center := road.position(p)
		var lots := []
		for index in 4:
			var corner := Vector2(1 if index&1 else -1,1 if index&2 else -1)
			var place := Special.quadrant(plan,p,Special.MEMORIAL,center,corner,room,hash([road.global_key(p),index,"special"]))
			if not place or plan.volume.trunks.blocks(place.area,p.y) or viaducts.on_pier(place.area,p.y) or viaducts.ceiling(place.area,p.y)<=place.height: continue
			var middle := place.area.get_center()
			if not viaducts.landing(p,middle,place.area.size.length()*.5): lots.append(place)
		if not lots.is_empty(): special[p] = lots


# The spiral that serves this deck, if any.
func ramp_at(key: Vector3i) -> Volume.Ramp:
	for corner: Vector2i in Volume.CORNERS:
		var ramp: Volume.Ramp = ramps.get(Vector2i(key.x,key.z)+corner)
		if ramp and ramp.stations.has(key): return ramp
	return null


# Ramps and transfer stairs need the middle of their own junction.
func _crosses(road: Net, p: Vector3i) -> bool:
	var arms: Array = street_arms.get(p,[])
	if arms.size()<3 or plan.parcels[p].core or plan.volume.corner_core(Vector2i(p.x,p.z)): return false
	return road.arterial(p,Vector3i.RIGHT) and road.arterial(p,Vector3i.BACK)


func _square(road: Net, p: Vector3i, node: Junction, room: int) -> Vector3i:
	if room<40 or node.sources & (WATER|POWER): return Vector3i.ZERO
	if plan.parcels[p].kind!=Plan.HUB and not roundabouts.has(p): return Vector3i.ZERO
	var first := absi(hash(road.global_key(p)))
	for n in 4:
		var turn := (first+n)%4
		var d := Vector3i(1 if turn&1 else -1,0,1 if turn&2 else -1)
		if node.reserved.has(d) or plan.volume.factories.quarter(p,d): continue
		var corner := Vector2i(p.x+int(d.x>0),p.z+int(d.z>0))
		if plan.volume.cores.has(corner) or plan.volume.has_riser(corner.x,corner.y): continue
		if (node.arms.get(Vector3i(d.x,0,0),0) & ROAD) and (node.arms.get(Vector3i(0,0,d.z),0) & ROAD): return d
	return Vector3i.ZERO


func _headroom(p: Vector3i) -> int:
	var cell := plan.volume.cell_at(p.x,p.z)
	var terrain := maxf(maxf(plan.volume.height_at(p.x,p.z),plan.volume.height_at(p.x+1,p.z)),
		maxf(plan.volume.height_at(p.x,p.z+1),plan.volume.height_at(p.x+1,p.z+1)))
	if p.y<=terrain or cell.shaft or plan.volume.atria.has(p): return 0
	var limit := mini(192,int(minf(plan.volume.factories.headroom(p),192.)))
	for y in cell.floors:
		if y<=p.y: continue
		return mini(y-p.y-Volume.UNDERSIDE-8,limit)
	return limit


# Give the next feasible plot to the largest outstanding quota. Ties
# follow the planner's stable priority order. Rejected plots cost nothing.
static func next_use(lot: Plan.Parcel, assigned: PackedByteArray, allocated: int) -> int:
	var best := 0
	var score := -100000
	for i in lot.uses.size():
		var deficit := (allocated+1)*lot.shares[i]-100*assigned[i]
		if deficit>score:
			best = i
			score = deficit
	return best


func _front_score(mask: int, zone: int) -> int:
	if (mask & ROAD)==0: return 0
	var score := 1
	if mask & POWER: score += 2
	if mask & WATER: score += 2
	if zone in [WORKS,STATION,WAREHOUSE,WORKSHOP,PLANT] and mask & FREIGHT: score += 6
	return score


static func shape_site(site: Site, center: Vector3, along: Vector3, inward: Vector3, room: int, rng: RandomNumberGenerator, style: RandomNumberGenerator, density: float, crown: bool) -> int:
	var rear_wings := 0
	var serviced := (site.services & (WATER|POWER))==(WATER|POWER)
	var loading := (site.frontage & FREIGHT)!=0
	var width := rng.randi_range(46,70)
	var depth := rng.randi_range(30,48)
	var height := rng.randi_range(10,40)*4 if serviced else 32
	match site.kind:
		WORKS:
			width = 74 if loading else 66
			depth = rng.randi_range(66,74)
			height = rng.randi_range(48,80) if serviced else 36
		STATION:
			width = 74
			depth = 64 if loading else 46
			height = rng.randi_range(56,100)
		PUMP, SUBSTATION:
			width = 44
			depth = 48
			height = 42 if site.kind==PUMP else 82
		MARKET, CIVIC:
			width = style.randi_range(56,72)
			depth = style.randi_range(36,48)
			height = 6*style.randi_range(3,5)
		WORKSHOP, WAREHOUSE, PLANT, GREENHOUSE:
			width = style.randi_range(66,74) if site.kind==WAREHOUSE else style.randi_range(48,62)
			depth = style.randi_range(56,72) if site.kind==WAREHOUSE else style.randi_range(38,54)
			height = 9*style.randi_range(2,3) if site.kind in [WAREHOUSE,PLANT] else 12+site.variant
	# Isolate architectural randomness from frontage selection in later plots.
	if site.kind==HOUSING:
		var scale_h := lerpf(.65,1.32,density)
		if crown:
			height = roundi(style.randf_range(52.,190.)*scale_h)
			if site.variant==4 and style.randf()<.48: height = room-10
		else:
			height = maxi(height,roundi(style.randf_range(38.,112.)*scale_h))
	elif site.kind==STATION and crown:
		height = style.randi_range(108,175)
	height = mini(room,height)
	var start := rng.randi_range(ACCESS,HALF-SETBACK-width)
	site.tap = center+along*(start+width*.5)
	site.entry = site.tap+inward*ACCESS
	var origin := site.entry-along*(width*.5)
	site.bounds = AABB(origin,Vector3.ZERO).expand(origin+along*width+inward*depth+Vector3.UP*height)
	# Local footprint coordinates run along the road and away from it.
	var podium := 12.
	match site.kind:
		MARKET, CIVIC, WORKSHOP, WAREHOUSE, PLANT, GREENHOUSE:
			_part(site,along,inward,0,0,0,width,depth,height)
		HOUSING:
			_part(site,along,inward,0,0,0,width,depth,podium)
			var span := rng.randi_range(24,width-6)
			_part(site,along,inward,3,4,podium,span,depth-8,height-podium)
		WORKS:
			var hall := clampf(floorf(height*.5),18.,32.)
			var yard: int = [28,23,30,28,18][site.variant]
			_part(site,along,inward,0,0,0,width,depth-yard,hall)
			var n := 3 if site.variant==1 else 2
			for j in n:
				var chimney := site.stack(j+1)
				var diameter := 9 if chimney else yard-5
				# Keep thirds on the same half-metre grid across chunk origins.
				var axis := snappedf(width*(j+.5)/n,.5)
				var rise := height
				if not chimney:
					rise = mini(height,diameter*2 if site.variant!=1 else 64)
					if j==1 and site.variant==0: rise = roundi(rise*.72)
				_part(site,along,inward,axis-diameter*.5,depth-(yard+diameter)*.5,0,diameter,diameter,rise)
			site.bounds.size.y = 0.
			for part in site.parts: site.bounds.size.y = maxf(site.bounds.size.y,part.size.y)
		STATION:
			_part(site,along,inward,0,0,0,width,depth,24)
			_part(site,along,inward,6,8,24,width-12,depth-16,12)
			_part(site,along,inward,44,14,36,18,depth-28,height-36)
		PUMP, SUBSTATION:
			_part(site,along,inward,0,0,0,width,depth,16)
			_part(site,along,inward,8,10,16,28,28,height-16)
	site.main_count = site.parts.size()
	var cap := site.parts[-1]
	# Closed plant rooms only on buildings that need them.
	if height+6<=room and site.kind in [PUMP,SUBSTATION,STATION]:
		var rise := floorf(minf(room-height,style.randf_range(7.,26.)))
		var size := Vector3(cap.size.x*.57,rise,cap.size.z*.62)
		if site.variant==1: size.x *= .43
		size = size.round()
		site.parts.append(AABB(cap.get_center()+Vector3(-size.x*.5,cap.size.y*.5,-size.z*.5),size))
	# Rear strip inside the same quadrant. Leave the street frontage,
	# pier setback, road, vertical core and atrium reservations untouched.
	var strip := HALF-SETBACK-ACCESS-depth-3
	if strip>=14 and style.randf()<.65+density*.42:
		var n := 2 if site.variant in [0,3] and width>=50 else 1
		var span := (width-4.*(n-1))/n
		for i in n:
			var rise := floorf(minf(room,style.randf_range(.36,.91)*height+12.))
			if site.low_rise(): rise = minf(rise,floorf(height*.66))
			var w := floorf(span*style.randf_range(.65,.99))
			var x := i*(span+4.)+floorf((span-w)*.5)
			_part(site,along,inward,x,depth+3,0,w,strip,rise)
			rear_wings += 1
	for i in range(site.main_count,site.parts.size()):
		site.bounds = site.bounds.merge(site.parts[i])
	return rear_wings


func _conduits(p: Vector3i, cluster: Array[Site], salt: int) -> void:
	# Connect parallel faces in adjacent quadrants above the street.
	# Only a clear run between the two exteriors may span the gap.
	var links: Array[AABB] = []
	for i in cluster.size():
		for j in range(i+1,cluster.size()):
			if (salt+i*13+j*7)%3==0: continue
			# A suspended gallery must end on a wall, not a tank's bounding box.
			var a := cluster[i].parts[0 if cluster[i].interior_count()==1 else 1]
			var b := cluster[j].parts[0 if cluster[j].interior_count()==1 else 1]
			var high := minf(a.end.y,b.end.y)-7.
			var low := maxf(p.y+26.,maxf(a.position.y,b.position.y)+3.)
			if high<low: continue
			for axis in [0,2]:
				var side: int = 2-axis
				var begin := maxf(a.position[side],b.position[side])
				var end := minf(a.end[side],b.end[side])
				if end-begin<9.: continue
				var origin := Vector3(0,floorf(lerpf(low,high,.6)),0)
				origin[axis] = minf(a.end[axis],b.end[axis])
				origin[side] = (begin+end)*.5-4.
				var size := Vector3(8,5,8)
				size[axis] = maxf(a.position[axis],b.position[axis])-origin[axis]
				if size[axis]<20. or size[axis]>147.: continue
				var link := AABB(origin,size)
				if plan.volume.trunks.fills(Rect2(origin.x,origin.z,size.x,size.z),origin.y,link.end.y): continue
				if viaducts.ways.covers(Rect2(origin.x,origin.z,size.x,size.z),p.y): continue
				if _clear_run(link,cluster,links): links.append(link)
	if not links.is_empty(): galleries[p] = links


func _clear_run(link: AABB, cluster: Array[Site], links: Array[AABB]) -> bool:
	for building in cluster:
		for part in building.parts:
			if link.intersects(part): return false
	for prior in links:
		if prior.intersects(link): return false
	return true


static func _part(site: Site, along: Vector3, inward: Vector3, x: float, z: float, y: float, width: float, depth: float, height: float) -> void:
	var origin := site.entry+along*(x-site.bounds.size.dot(along.abs())*.5)+inward*z+Vector3.UP*y
	site.parts.append(AABB(origin,Vector3.ZERO).expand(origin+along*width+inward*depth+Vector3.UP*height))
