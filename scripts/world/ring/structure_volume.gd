extends RefCounted
## L1 -> structural bays. Local X/Z metres start at the low corner of the
## window, Y is absolute elevation. No renderer or gameplay nodes here.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Ramp := preload("res://scripts/world/ring/core_ramp.gd")
var pads: Dictionary[Vector2i,float] = {}
const Plate := preload("res://scripts/world/ring/plate_plan.gd")
const VERSION := 1
const BAY := 256
const SIDE := 16
const MARGIN := 4  # Additional terrain bays around the planning window.
const SPAN := SIDE*BAY
const HALF := SPAN>>1
const PERIOD := Ring.LENGTH>>8
const EDGE := Ring.HALF>>8
const DECK := 0
const GIRDER := 1
const SECONDARY := 2
const PRIMARY := 3
const CORE := 4
const DECK_DEPTH := 18.
const UNDERSIDE := 42
const RELIEF := 23. # Local terrain stays inside the 26 m pier embedment.
const ATRIUM_HEIGHT := 300
const VOID := 5
const SHAFT := 6
# Column families. A construction district casts all its columns alike.
enum { ROUND, SOFT_SQUARE, OCTAGON, BUNDLE }
const COLUMN_STYLES := ["圓柱","圓弧矩形","八角柱","束柱"]
const LAYER_OFFSETS := [0,32,-16,16]
var data: Ring
var x: int
var wall_x: int  # Local metres, can be outside the window.
var z: int
var ground := PackedFloat32Array()
var bays: Array[Cell] = []
var pieces: Array[Member] = []
# Each bit identifies an as-built exterior face, clockwise from north.
# Opposing faces on a shared span always disappear together.
const SIDES := [Vector3i.FORWARD,Vector3i.RIGHT,Vector3i.BACK,Vector3i.LEFT]
var perimeters: Dictionary[Vector3i,int] = {}
# Turning points of the original drawings, in local corners and elevation.
var anchors: Dictionary[Vector3i,bool] = {}
var _halo: Dictionary[Vector2i,Cell] = {}
var posts: Dictionary[Vector2i,Member] = {}
# Cylinders are hollow members, never rasterize their bounding box as a solid.
var cores: Dictionary[Vector2i,Core] = {}
var voids: Array[Member] = []
# Deck keys whose airspace is reserved. A missing storey alone is not a zoning ban.
var atria: Dictionary[Vector3i,bool] = {}
var bottom := INF
var top := -INF
var deck_count := 0
var pier_count := 0
var covered_count := 0
var shaft_count := 0
var cavity_count := 0
var sampler: Sampler
var routes: Routes
const Factories := preload("res://scripts/world/ring/factory_lots.gd")
var factories: Factories
const Lane := preload("res://scripts/world/ring/freight_lane.gd")
const Trunks := preload("res://scripts/world/ring/trunk_site.gd")
var trunks: Trunks
var parks: Dictionary[Vector3i,int] = {} # Those of park_survey.gd, by deck.


class Cell:
	var environment := PackedFloat32Array()
	var terrain: float
	var potential: float
	var breached := false
	var highway_distance := INF
	var growth := Routes.Flora.Growth.new()
	var shaft := false
	var levels := PackedInt32Array()
	# Share of the bay covered on each surveyed level, zero over openings.
	var density := PackedFloat32Array()
	var floors := PackedInt32Array()
	# Plate polygon of every bay crossed by a macro edge. Others are whole.
	var shapes: Dictionary[int,PackedVector2Array] = {}


class Member:
	var kind: int
	var box: AABB
	var stops := PackedInt32Array()
	# A shaft takes the greatest demand of any storey, including lost floors.
	var primary_stops := PackedInt32Array()
	# Zero on the many columns without an external lift. The hoist climbs on
	# the diagonal, between the two girder lines.
	var lift_face := Vector3.ZERO
	var lift_reach := 0.
	# Quadrants with a floor on each level: 1 towards +X +Z, 2 towards -X +Z,
	# 4 towards +X -Z and 8 towards -X -Z.
	var loads := {}
	var style := ROUND

	func _init(category: int, bounds: AABB) -> void:
		kind = category
		box = bounds


class Core extends Member:
	enum Crown { FLAT, TOWER, UNFINISHED, OPEN }
	const CROWN_NAMES := ["平頂封閉型","延伸塔型","未完成擴建型","開放井口型"]
	const OUTER := 70.
	const THICKNESS := 4.5
	const RADIUS := OUTER-THICKNESS*.5
	const QUARTER := 8
	var cell: Vector2i
	var center: Vector3
	var seats: Dictionary[Vector3i,AABB] = {}
	var access := false
	var service_axes := Vector2i.ZERO
	var crown := Crown.OPEN
	var projection := 18
	var shell_top: float

	# This reservation belongs to the surveyed corner, before seats are
	# culled to a window. A missing deck never shortens a completed column.
	func plan_crown(seed_value: int, world_x: int, world_z: int) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash([Ring.plain(seed_value),Ring.along(world_x),world_z,"core_crown"])
		var roll := rng.randi_range(0,99)
		if roll<30:
			crown = Crown.FLAT
			projection = 4*rng.randi_range(5,8)
		elif roll<75:
			crown = Crown.TOWER
			projection = 8*rng.randi_range(8,24)
		elif roll<90:
			crown = Crown.UNFINISHED
			projection = 32*rng.randi_range(4,16)
		else:
			crown = Crown.OPEN
			projection = 2*rng.randi_range(9,12)

	# Beside a runway the column keeps a low closed roof.
	func keep_below(level: float) -> void:
		if stops[-1]+projection<=level: return
		crown = Crown.FLAT
		projection = 24

	func crown_info() -> String:
		return "核心柱  ·  %s  ·  最高承托面 %d m  ·  突出 %d m  ·  柱頂 %d m"%[CROWN_NAMES[crown],stops[-1],projection,stops[-1]+projection]

	func _init(c: Vector2i, height: float) -> void:
		super(CORE,AABB())
		cell = c
		center = Vector3(c.x*BAY,height,c.y*BAY)

	# One quarter of the barrel, from the incoming edge to the outgoing edge.
	# Use exact endpoints so neighbouring slabs meet at the grid lines.
	static func rim_offset(corner: int, step: int) -> Vector3:
		var face := Vector3(SIDES[corner])
		var along := face.cross(Vector3.UP)
		if step==0: return -face*RADIUS
		if step==QUARTER: return along*RADIUS
		var angle := PI*.5*step/QUARTER
		return (along*sin(angle)-face*cos(angle))*RADIUS

	func direction(key: Vector3i) -> Vector3:
		return Vector3(key.x-cell.x+.5,0,key.z-cell.y+.5).normalized()

	func connect_floor(key: Vector3i) -> void:
		# Bearing block under the slab, just outside the clear ramp bore.
		var at := center+direction(key)*79.
		at.y = key.y-10.
		seats[key] = AABB(at-Vector3(10,10,10),Vector3(20,20,20))
		if not stops.has(key.y): stops.append(key.y)

	func finish() -> void:
		stops.sort()
		var peak := float(stops[-1]+projection)
		match crown:
			Crown.FLAT: shell_top = peak-4.
			Crown.TOWER: shell_top = peak-16.
			Crown.UNFINISHED: shell_top = stops[-1]+48.
			Crown.OPEN: shell_top = peak-1.5
		box = AABB(center-Vector3(OUTER,26.,OUTER),Vector3(OUTER*2.,peak-center.y+26.,OUTER*2.))


func _init(world: Ring, cx: int, cz: int) -> void:
	data = world
	x = (Ring.along(cx+(BAY>>1))>>8)*BAY
	wall_x = Ring.wall_offset(x)+HALF
	z = clampi(((Ring.across(cz)+(BAY>>1))>>8)*BAY,-Ring.HALF+HALF,Ring.HALF-HALF)
	# The factories ask about these roads after everything below, so they are
	# looked for meanwhile. Whoever comes first, they are the same.
	var ahead := Thread.new()
	ahead.start(Factories.Viaducts.survey.bind(world,Vector2i((x>>8)-(SIDE>>1),(z>>8)-(SIDE>>1))))
	routes = Routes.new(data,x-HALF,z-HALF,true,false,Routes.Urban.shared(world))
	trunks = Trunks.new(self,x-HALF,z-HALF,SPAN)
	routes.lanes.append_array(trunks.streets)
	routes.paths = trunks.paths
	sampler = Sampler.new(world,routes,x-HALF,z-HALF)
	_build()
	ahead.wait_to_finish()


# The atlas samples individual bays without constructing a 4 km volume.
class Sampler:
	var data: Ring
	var _salt: int
	var _roads: Routes
	var _x: int
	var _z: int
	var _atlas := false
	var region: Routes.Urban

	func _init(world: Ring, network: Routes = null, start_x := 0, start_z := 0) -> void:
		data = world
		_salt = world.sub_seed(240+VERSION,BAY)
		_roads = network
		region = network.region if network else Routes.Urban.new(world)
		_atlas = network==null
		_x = start_x
		_z = start_z


	func _road_distance(x: int, z: int) -> float:
		if _atlas and (not _roads or x<_x or x>=_x+SPAN or z<_z or z>=_z+SPAN):
			_x = x-posmod(x,SPAN)
			_z = z-posmod(z,SPAN)
			_roads = Routes.new(data,_x,_z,false,false,region)
		return sqrt(_roads.near_distance(Vector2(x-_x,z-_z)))

	# Periodic value noise on the integer bay lattice. Wrapping the lattice
	# before hashing keeps even the very last bay next to the first.
	func _corner(i: int, j: int, k: int, period: int, stream: int) -> float:
		return (hash(Vector3i(posmod(i,period),j^_salt,k^stream)) & 65535)/65535.


	func _field(i: int, y: int, k: int, shift: int, rise: int, stream: int) -> float:
		var width := 1<<shift
		var period := PERIOD>>shift
		var a := i>>shift
		var b := floori(float(y)/rise)
		var c := k>>shift
		var u := smoothstep(0.,width,posmod(i,width)+.5)
		var v := smoothstep(0.,rise,posmod(y,rise))
		var w := smoothstep(0.,width,posmod(k,width)+.5)
		var result := 0.
		for dz in 2:
			var lo := lerpf(_corner(a,b,c+dz,period,stream),_corner(a+1,b,c+dz,period,stream),u)
			var hi := lerpf(_corner(a,b+1,c+dz,period,stream),_corner(a+1,b+1,c+dz,period,stream),u)
			result += lerpf(lo,hi,v)*(w if dz else 1.-w)
		return result


	# Cut the finished drawings of every project over one bay. The lattice
	# never adds or removes floor area.
	func cell_at(i: int, k: int, floors_only := false) -> Cell:
		var cell := storeys_at(i,k)
		if k < -EDGE or k>=EDGE: return cell
		if floors_only and cell.levels.is_empty():
			cell.shaft = false # Only a full survey tells an empty shaft.
			return cell
		i = posmod(i+(PERIOD>>1),PERIOD)-(PERIOD>>1)
		var macro := data.sample_at(i*BAY+128,k*BAY+128)
		cell.environment = macro
		cell.terrain = macro[0]
		if floors_only: return cell
		var city := region.sample(i*BAY+128,k*BAY+128,macro)
		cell.potential = city.x*maxf(macro[3]*.01,.69)
		cell.breached = city.z>0.
		cell.highway_distance = _road_distance(i*BAY+128,k*BAY+128)
		return cell


	# The decks alone, for whoever has no use for the ground and the climate.
	func storeys_at(i: int, k: int) -> Cell:
		var cell := Cell.new()
		if k < -EDGE or k>=EDGE: return cell
		i = posmod(i+(PERIOD>>1),PERIOD)-(PERIOD>>1)
		var plates: Dictionary[int,PackedVector2Array] = {}
		var open := false
		for entry in region.block(i,k):
			var plan: Plate.Structure = entry.plan
			var at := Vector2i(i,k)-plan.anchor
			for patch: Plate.Patch in entry.patches:
				var shape := Plate.piece(patch,at)
				var y := patch.storey.y
				plates[y] = Plate.merge(plates[y],shape) if plates.has(y) else shape
			if plan.in_shaft(Vector2(at)+Vector2.ONE*.5): open = true
		var order := plates.keys()
		order.sort()
		var whole := PackedVector2Array(Plate.FULL)
		for y: int in order:
			var shape := plates[y]
			cell.levels.append(y)
			cell.density.append(Plate.area(shape)/(BAY*BAY) if not shape.is_empty() else 0.)
			if shape.is_empty(): continue
			cell.floors.append(y)
			if shape!=whole: cell.shapes[y] = shape
		cell.shaft = open and cell.floors.is_empty()
		return cell


func crosses_wall(a: int, b: int) -> bool:
	return (a*BAY+(BAY>>1)<wall_x)!=(b*BAY+(BAY>>1)<wall_x)


func height_at(i: int, k: int) -> float:
	return ground[k*(SIDE+1)+i]


func cell_at(i: int, k: int) -> Cell:
	return bays[k*SIDE+i]


# District planning also needs the structure just outside the displayed window.
func surrounding_cell(i: int, k: int) -> Cell:
	if i>=0 and i<SIDE and k>=0 and k<SIDE: return cell_at(i,k)
	var p := Vector2i(i,k)
	if not _halo.has(p): _halo[p] = sampler.cell_at((x>>8)-(SIDE>>1)+i,(z>>8)-(SIDE>>1)+k)
	return _halo[p]


func has_riser(i: int, k: int) -> bool:
	return sampler._corner((x>>8)-(SIDE>>1)+i,0,(z>>8)-(SIDE>>1)+k,PERIOD,225)>.87


const CORNERS := [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.ONE,Vector2i.DOWN]


func corner_core(bay: Vector2i) -> Core:
	for d: Vector2i in CORNERS:
		var post: Core = cores.get(bay+d)
		if post: return post
	return null


func bearing_at(key: Vector3i) -> Core:
	# The post is the single owner of its seats. Removing it also removes
	# the support, without relying on a second index or a road graph.
	var post := corner_core(Vector2i(key.x,key.z))
	return post if post and post.seats.has(key) else null


func is_partial(key: Vector3i) -> bool:
	return surrounding_cell(key.x,key.z).shapes.has(key.y)


# The surveyed plate of one bay in metres from its low corner.
func outline_at(key: Vector3i) -> PackedVector2Array:
	var cell := surrounding_cell(key.x,key.z)
	if not cell.floors.has(key.y): return PackedVector2Array()
	return cell.shapes.get(key.y,PackedVector2Array(Plate.FULL))


# Keep the surveyed footprint intact for road planning and structural loads.
# The visible surface also has a quarter-circle notch at a core bearing.
func has_cutout(key: Vector3i) -> bool:
	return is_partial(key) or bearing_at(key)!=null


func deck_outline(key: Vector3i) -> PackedVector2Array:
	var core := bearing_at(key)
	if not core: return outline_at(key)
	# _build_cores only seats whole bays with a single shared corner.
	var corner := CORNERS.find(core.cell-Vector2i(key.x,key.z))
	var result := PackedVector2Array()
	for i in 4:
		var p: Vector2 = Plate.FULL[i]
		if i==corner:
			for step in Core.QUARTER+1:
				var d := Core.rim_offset(i,step)
				result.append(p+Vector2(d.x,d.z))
		else: result.append(p)
	return result


func contains_deck_xz(key: Vector3i, at: Vector3) -> bool:
	var local := Vector2(at.x,at.z)-Vector2(key.x,key.z)*BAY
	return Geometry2D.is_point_in_polygon(local,deck_outline(key))


# Length of the plate touching one bay face, as positions along X or Z.
func face_span(key: Vector3i,side: int) -> Vector2:
	var axis := side&1 # North and south faces run along X.
	var level := float(BAY) if side in [1,2] else 0.
	var span := Vector2(INF,-INF)
	for p in outline_at(key):
		if p[1-axis]!=level: continue
		span = Vector2(minf(span.x,p[axis]),maxf(span.y,p[axis]))
	return span if span.y>span.x else Vector2.ZERO


# Stretch of floor cut by a vertical section, for schematic views.
func section_span(key: Vector3i,axis: int,offset: float) -> Vector2:
	var cut := offset-key[axis]*BAY
	var other := 0 if axis==2 else 1
	var span := Vector2(INF,-INF)
	var shape := deck_outline(key)
	for i in shape.size():
		var a := shape[i-1]
		var b := shape[i]
		var u := a[1-other]
		var w := b[1-other]
		if minf(u,w)>cut or maxf(u,w)<cut: continue
		for p: float in ([a[other],b[other]] if u==w else [lerpf(a[other],b[other],(cut-u)/(w-u))]):
			span = Vector2(minf(span.x,p),maxf(span.y,p))
	if span.y<=span.x: return Vector2.ZERO
	return span+Vector2.ONE*(key[2-axis]*BAY)


# Columns keep clear of carriageways. Decks above simply span the road.
## Yards that were built. One in the way of the freight line is known only
## once the line is surveyed, so its ground stays level and paved.
func yards() -> Array: return routes.works.yards.filter(func(yard) -> bool: return not Lane.takes(data.world_seed,x-HALF+yard.cell.x*BAY+152,z-HALF+yard.cell.y*BAY+152))


func _road_clear(corner: Vector2i,margin := 0.) -> bool:
	var p := Vector2(corner*BAY)
	if routes.near_distance(p)<(56.+margin)*(56.+margin): return false
	# Trunk roads were laid out clear of every core already.
	if margin==0. and trunks.displaces(corner): return false
	return Routes.distance_sq(p,routes.lanes)>=(46.+margin)*(46.+margin)


func district_field(i: int, y: int, k: int, channel: int) -> float:
	return sampler._field((x>>8)-(SIDE>>1)+i,y,(z>>8)-(SIDE>>1)+k,2,640,channel)


# The strongest of four slow fields. Families meet along one irregular
# border instead of alternating between neighbouring columns.
func column_style(i: int, k: int) -> int:
	var best := 0
	var rank := -1.
	for n in 4:
		var value := sampler._field((x>>8)-(SIDE>>1)+i,0,(z>>8)-(SIDE>>1)+k,3,640,941+n)
		if value<=rank: continue
		rank = value
		best = n
	return best


# A freight hoist needs a pipe riser and serves its whole neighbourhood, so
# only the leading riser within three bays carries one.
func _place_lift(post: Member, i: int, k: int) -> void:
	if post.stops.size()<2 or factories.paved(Vector2i(i,k)): return
	var here := Vector2i((x>>8)-(SIDE>>1)+i,(z>>8)-(SIDE>>1)+k)
	var rank := sampler._corner(here.x,0,here.y,PERIOD,225)
	for dz in range(-3,4):
		for dx in range(-3,4):
			if (dx or dz) and sampler._corner(here.x+dx,0,here.y+dz,PERIOD,225)>=rank: return
	# The corner with the fewest decks has the clearest climb.
	var best := 0
	var fewest := 99
	for n in 4:
		var covered := 0
		for y in post.stops: covered += int(post.loads[y])>>n & 1
		if covered>=fewest: continue
		fewest = covered
		best = n
	post.lift_face = Vector3(-1 if best&1 else 1,0,-1 if best&2 else 1).normalized()
	# Clear of the 16 m girders on both grid lines.
	post.lift_reach = maxf(post.box.size.x*.5*1.25+1.5,30.)


func _build() -> void:
	var ix := (x>>8)-(SIDE>>1)
	var iz := (z>>8)-(SIDE>>1)
	# One-bay halo makes shared corner loads independent of window placement.
	# A drawing edge crossing a bay loads only the corners it encloses.
	var loads := {}
	var rims := {}
	for k in range(-1,SIDE+1):
		for i in range(-1,SIDE+1):
			var cell := sampler.cell_at(ix+i,iz+k)
			if i>=0 and i<SIDE and k>=0 and k<SIDE:
				bays.append(cell)
				if cell.shaft: shaft_count += 1
				if not cell.floors.is_empty(): covered_count += 1
				for y in cell.floors:
					_floor(i,y,k)
			else:
				_halo[Vector2i(i,k)] = cell
			for dz in 2:
				for dx in 2:
					if i+dx<0 or i+dx>SIDE or k+dz<0 or k+dz>SIDE: continue
					var corner := Vector2i(i+dx,k+dz)
					for y in cell.floors:
						var partial := cell.shapes.has(y)
						if partial and not cell.shapes[y].has(Vector2(dx,dz)*BAY): continue
						if not loads.has(corner): loads[corner] = {}
						var quadrants: Dictionary = loads[corner]
						quadrants[y] = int(quadrants.get(y,0)) | (1<<(dx+2*dz))
						if partial: rims[Vector3i(corner.x,y,corner.y)] = true
	for key in perimeters:
		var mask := 0
		for side in 4:
			var span := face_span(key,side)
			if span==Vector2.ZERO: continue
			# A shared face is covered from both sides by the same cut.
			var other := face_span(key+SIDES[side],(side+2)%4)
			if other.x>span.x or other.y<span.y or other==Vector2.ZERO: mask |= 1<<side
		perimeters[key] = mask
	_survey(ix,iz)
	factories = Factories.new(self)
	for k in SIDE+1:
		for i in SIDE+1:
			var h := data.ground_at((ix+i)*BAY,(iz+k)*BAY)
			bottom = minf(bottom,h)
			top = maxf(top,h)
			ground.append(h)
			var corner := Vector2i(i,k)
			if not loads.has(corner): continue
			# Main columns stand under the turning points of the drawing and
			# around service risers. Secondary columns follow its edges and
			# a diagonal pattern under the interior.
			var riser := has_riser(i,k)
			var stops := PackedInt32Array(loads[corner].keys())
			stops.sort()
			var turns := PackedInt32Array()
			var edge := false
			var diagonal := ((ix+i+iz+k)&1)==0
			for y in stops:
				if loads[corner][y]!=15 or rims.has(Vector3i(i,y,k)): edge = true
				# Two projects sharing a datum can also form a turn between them.
				var joint: bool = loads[corner][y] in [6,7,9,11,13,14] and not rims.has(Vector3i(i,y,k))
				if riser or joint or anchors.has(Vector3i(i,y,k)): turns.append(y)
			if not _road_clear(corner): continue
			# Where a road displaces a post, its four neighbours take over the
			# opposite diagonal of the affected bays.
			for d: Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
				if not _road_clear(corner+d): edge = true
			if not edge and not diagonal and turns.is_empty(): continue
			var main := not turns.is_empty()
			var roof := stops[-1]
			if roof<=h: continue
			var factor := mini(2,stops.size()/4)
			var w := 64. if riser else (48.+8.*factor if main else 20.+4.*factor)
			var low := h-26.
			var pier := AABB(Vector3(i*BAY-w*.5,low,k*BAY-w*.5),Vector3(w,roof-low-4.,w))
			var post := Member.new(PRIMARY if main else SECONDARY,pier)
			post.stops = stops
			post.primary_stops = turns
			posts[corner] = post
			post.loads = loads[corner]
			post.style = column_style(i,k)
			if riser: _place_lift(post,i,k)
			pieces.append(post)
			pier_count += 1
			top = maxf(top,roof)
	bottom = floorf(bottom/100.)*100.-64.
	top = ceilf(maxf(0.,top)/100.)*100.+64.
	var wide := Routes.new(data,x-HALF,z-HALF,true,true,routes.region)
	routes.works = Routes.Works.new(self,wide,Sampler.new(data,wide,x-HALF,z-HALF))
	for index in range(routes.houses.size()-1,-1,-1):
		if Routes.distance_sq(routes.houses[index].point,routes.works.lines)<26.*26.:
			routes.houses.remove_at(index)
	factories.settle(routes,routes.works)
	_reinforce()
	_build_cores(ix,iz)
	for index in range(routes.houses.size()-1,-1,-1):
		var house := routes.houses[index]
		var corner := Vector2i((house.point/BAY).round())
		if not posts.has(corner): continue
		var room := posts[corner].box.size.x*.5+maxf(house.size.x,house.size.z)*.75+3.
		var away := (house.point-Vector2(corner*BAY)).abs()
		if maxf(away.x,away.y)<room: routes.houses.remove_at(index)
	for index in range(routes.houses.size()-1,-1,-1):
		if factories.yard(Vector2i((routes.houses[index].point/BAY).floor())): routes.houses.remove_at(index)
	var low := trunks.low()
	for index in range(routes.houses.size()-1,-1,-1):
		var p := routes.houses[index].point
		if Routes.distance_sq(p,trunks.streets)<900. or Array(low).any(func(o: Vector3) -> bool: return Vector2(o.x,o.y).distance_squared_to(p)<900.): routes.houses.remove_at(index)
	for post in trunks.posts():
		if post.deck>=0: continue
		for index in range(routes.houses.size()-1,-1,-1):
			if routes.houses[index].point.distance_to(post.p)<34.: routes.houses.remove_at(index)
	for index in range(routes.houses.size()-1,-1,-1):
		var house := routes.houses[index]
		if trunks.treads(house.point,maxf(house.size.x,house.size.z)*.75+3.): routes.houses.remove_at(index)
	_find_voids()
	for yard in routes.works.yards.duplicate():
		if corner_core(yard.cell) or not Routes.within(trunks.streets,Rect2(Vector2(yard.cell)*BAY,Vector2.ONE*BAY),40.).is_empty() \
				or not Routes.within(trunks.paths,Rect2(Vector2(yard.cell)*BAY+Vector2.ONE*70.,Vector2.ONE*164.),Trunks.Ways.WIDE).is_empty() or trunks.fills(Rect2(Vector2(yard.cell)*BAY+Vector2.ONE*152.,Vector2.ZERO).grow(82.),-INF,height_at(yard.cell.x,yard.cell.y)+110.):
			routes.works.yards.erase(yard)
			routes.works.paved[yard.cell.y*SIDE+yard.cell.x] = 0.
	var front: Routes.Field = routes.front(Rect2(0,0,SPAN,SPAN))
	var site: Routes.Field.Site = standing(front) if front else null
	for k in SIDE:
		for i in SIDE:
			var cell := cell_at(i,k)
			if cell.floors.is_empty() and not corner_core(Vector2i(i,k)) and not factories.yard(Vector2i(i,k)):
				var seed_id := sampler._corner(ix+i,0,iz+k,PERIOD,448)
				var columns := PackedVector3Array()
				for d: Vector2i in CORNERS:
					var post: Member = posts.get(Vector2i(i,k)+d)
					if post: columns.append(Vector3((i+d.x)*BAY,(k+d.y)*BAY,post.box.size.x*.71+6.))
				var lot := Rect2(i*BAY,k*BAY,BAY,BAY).grow(20.)
				for pier in trunks.posts():
					if pier.deck<0 and lot.has_point(pier.p): columns.append(Vector3(pier.p.x,pier.p.y,19.))
				for spot in low: if lot.has_point(Vector2(spot.x,spot.y)): columns.append(spot)
				for stand in trunks.stands(): if not stand.hall and lot.grow(20.).has_point(stand.lifts()): columns.append(Vector3(stand.lifts().x,stand.lifts().y,32.))
				cell.growth = routes.grove(Vector2i(i,k),cell.environment,roundi(seed_id*65535.),columns)
				if front: _regrow(front,site,Vector2i(i,k),cell)


# What the craters of an old front leave alone. Pages, bays and the plan all ask.
var _standing: Routes.Field.Site
func standing(front: Routes.Field) -> Routes.Field.Site:
	if not _standing:
		var site := Routes.Field.keep_out(self)
		if front.crater: site.lines.append(trunks.courses())
		site.settle(front,front.shift(x-HALF,z-HALF))
		_standing = site
	return _standing


# Young trees in the craters of an old front.
func _regrow(front: Routes.Field, site: Routes.Field.Site, bay: Vector2i, cell: Cell) -> void:
	var macro := cell.environment
	if macro[0]<26. or macro[1]<-8.: return
	var origin := front.shift(x-HALF,z-HALF)
	for tree in front.regrowth(Rect2(origin+bay*BAY,Vector2.ONE*BAY),origin,site,true):
		cell.growth.trees.append(Vector3(tree.x,tree.z,tree.y))
		# Few of them turn in autumn, so the green stays all year.
		var kind := Routes.Flora.CONIFER if fposmod(tree.x*.37+tree.y*.61,1.)<.7 else Routes.Flora.BROADLEAF
		if macro[1]<6.: kind = Routes.Flora.CONIFER
		elif macro[1]>15. and tree.w>.5: kind = Routes.Flora.UMBRELLA
		cell.growth.kinds.append(kind)
	if front.wet: _drown(front.craters(Rect2(origin+bay*BAY,Vector2.ONE*BAY).grow(20.),origin,site,Routes.Field.NUKE),cell.growth,Vector2(origin),front)


# No trees where the lakes of the large craters are.
static func _drown(craters: Array, growth: Routes.Flora.Growth, origin: Vector2, front: Routes.Field) -> void:
	for c in craters:
		var middle := Vector2(c.x,c.z)-origin
		var most := func(p: Vector2) -> float: return front.shore((p-middle).angle())+4. if c.kind==Routes.Field.HYDROGEN else c.radius*.64
		for n in range(growth.trees.size()-1,-1,-1):
			var p := Vector2(growth.trees[n].x,growth.trees[n].z)
			if p.distance_to(middle)>most.call(p): continue
			growth.trees.remove_at(n)
			growth.kinds.remove_at(n)
		for n in range(growth.canopy.size()-1,-1,-1):
			var p := Vector2(growth.canopy[n].x,growth.canopy[n].y)
			if p.distance_to(middle)<most.call(p): growth.canopy.remove_at(n)


# Works on a deck stand on main columns at every corner below their walls.
func _reinforce() -> void:
	for corner in posts:
		var post := posts[corner]
		if post.kind!=SECONDARY or not factories.bears(corner): continue
		post.kind = PRIMARY
		post.primary_stops = post.stops
		var w := 48.+8.*mini(2,post.stops.size()/4)
		var mid := post.box.get_center()
		post.box = AABB(Vector3(mid.x-w*.5,post.box.position.y,mid.z-w*.5),Vector3(w,post.box.size.y,w))


# Collect the vertices of all drawings crossing the window.
func _survey(ix: int,iz: int) -> void:
	var seen := {}
	# Start one bay outside so both sides of a window border know its joints.
	for k: int in [-1,7,15,16]:
		for i: int in [-1,7,15,16]:
			var column := posmod(ix+i+(PERIOD>>1),PERIOD)-(PERIOD>>1)
			for entry in routes.region.block(column,iz+k):
				var plan: Plate.Structure = entry.plan
				if seen.has(plan): continue
				seen[plan] = true
				var offset := Vector2i(posmod(plan.anchor.x-ix+(PERIOD>>1),PERIOD)-(PERIOD>>1),plan.anchor.y-iz)
				for storey in plan.storeys:
					for loop in storey.loops:
						for p in loop:
							var at := Vector2i(p)+offset
							if at.x>=0 and at.y>=0 and at.x<=SIDE and at.y<=SIDE: anchors[Vector3i(at.x,storey.y,at.y)] = true


func _build_cores(ix: int, iz: int) -> void:
	# One survey line every four spans, with alternating stagger. Anchors
	# are fixed in world coordinates so changing windows cannot re-rank them.
	for k in SIDE+1:
		if posmod(iz+k,4)!=2: continue
		for i in SIDE+1:
			var phase := 2+(((iz+k)>>2)&1)
			if posmod(ix+i,4)!=phase: continue
			var c := Vector2i(i,k)
			var h := height_at(i,k)
			if h<16. or crosses_wall(i-1,i) or not _road_clear(c,90.): continue
			var post := Core.new(c,h)
			post.plan_crown(data.world_seed,(ix+i)*BAY,(iz+k)*BAY)
			var valid := true
			var occupied := 0
			for d: Vector2i in CORNERS:
				var q := c-d
				var bay := surrounding_cell(q.x,q.y)
				# A barrel carries whole quarters, never the tip of a macro edge.
				if bay.environment.is_empty() or bay.shaft or not bay.shapes.is_empty() or absf(bay.terrain-h)>12.:
					valid = false
					break
				if not bay.floors.is_empty(): occupied += 1
				for y in bay.floors: post.connect_floor(Vector3i(q.x,y,q.y))
			if not valid or occupied<2 or post.stops.size()<2: continue
			# Halo floors contribute loads to the same surveyed corner. Only
			# the local plates own visible bearings and history records.
			for key in post.seats.keys():
				if not perimeters.has(key): post.seats.erase(key)
			if post.seats.is_empty(): continue
			var gate := Vector2(c*BAY)+Vector2.ONE*Routes.Works.OFFSET
			post.access = Routes.distance_sq(gate,routes.works.lines)<.01
			var origin := Vector2(c*BAY)
			var streets := routes.works.lines
			post.service_axes = Vector2i(
				int(Routes.distance_sq(origin+Vector2(Routes.Works.OFFSET,0),streets)<.01),
				int(Routes.distance_sq(origin+Vector2(0,Routes.Works.OFFSET),streets)<.01))
			post.keep_below(factories.summit(c))
			post.finish()
			if posts.has(c):
				pieces.erase(posts[c])
				posts.erase(c)
			else: pier_count += 1
			cores[c] = post
			pads[c] = h
			top = maxf(top,post.box.end.y)
	# The plain structure view uses these members directly. Terminate the
	# two girders meeting each socket at the same radius as the detailed deck.
	if cores.is_empty(): return
	for part in pieces:
		if part.kind!=GIRDER: continue
		var box := part.box
		var mid := box.get_center()
		var core := corner_core(Vector2i(floori(mid.x/BAY),floori(mid.z/BAY)))
		if not core: continue
		var axis := box.size.max_axis_index()
		if absf(mid[2-axis]-core.center[2-axis])>Core.RADIUS: continue
		if mid[axis]>core.center[axis]:
			var start := core.center[axis]+Core.RADIUS
			box.size[axis] = box.end[axis]-start
			box.position[axis] = start
		else:
			box.size[axis] = core.center[axis]-Core.RADIUS-box.position[axis]
		part.box = box


# Leave a one-by-two court within the central four bays of each 4x4 block.
# World alignment keeps the pair stable across shifted sampling windows.
func _court(key: Vector3i) -> bool:
	var i := (x>>8)-(SIDE>>1)+key.x
	var k := (z>>8)-(SIDE>>1)+key.z
	var u := posmod(i,4)
	var v := posmod(k,4)
	if u==0 or u==3 or v==0 or v==3: return false
	if factories.holds(key) or corner_core(Vector2i(key.x,key.z)): return false
	var side := sampler._corner(i>>2,key.y,k>>2,PERIOD>>2,1013)
	if side<.5: return u==(1 if side<.25 else 2)
	return v==(1 if side<.75 else 2)


func _find_voids() -> void:
	for k in SIDE:
		for i in SIDE:
			var cell := cell_at(i,k)
			var base := maxf(maxf(height_at(i,k),height_at(i+1,k)),maxf(height_at(i,k+1),height_at(i+1,k+1)))
			var margin := 72 if corner_core(Vector2i(i,k)) else 32
			var p := Vector3(i*BAY+margin,base+RELIEF,k*BAY+margin)
			if cell.shaft:
				voids.append(Member.new(SHAFT,AABB(p,Vector3(BAY-2*margin,top-p.y,BAY-2*margin))))
			var ground_gap := true
			for y in cell.floors:
				var clearance := y-UNDERSIDE-p.y
				var key := Vector3i(i,int(p.y),k)
				if clearance>=ATRIUM_HEIGHT and (ground_gap or _court(key)):
					if not ground_gap: atria[key] = true
					voids.append(Member.new(VOID,AABB(p,Vector3(BAY-2*margin,clearance,BAY-2*margin))))
					cavity_count += 1
				p.y = y
				ground_gap = false


func _floor(i: int, y: int, k: int) -> void:
	var at := Vector3(i*BAY,y,k*BAY)
	perimeters[Vector3i(i,y,k)] = 0
	deck_count += 1
	pieces.append(Member.new(DECK,AABB(at-Vector3.UP*DECK_DEPTH,Vector3(BAY,DECK_DEPTH,BAY))))
	# Beams of a cut bay follow its actual outline, see Terrace.
	if is_partial(Vector3i(i,y,k)): return
	# One girder on each side, inset to share the pier with adjacent bays.
	for edge in [0.,BAY-16.]:
		pieces.append(Member.new(GIRDER,AABB(at+Vector3(edge,-UNDERSIDE,0),Vector3(16,24,BAY))))
		pieces.append(Member.new(GIRDER,AABB(at+Vector3(16,-UNDERSIDE,edge),Vector3(BAY-32,24,16))))


func intersect_slice(axis: int, offset: float) -> Array[Member]:
	var result: Array[Member] = []
	for part in pieces:
		if part.box.position[axis]<=offset and offset<part.box.end[axis]: result.append(part)
	return result
