extends "res://scripts/assets/environment_assets.gd".Infill
## Secondary streets follow the actual occupied frontage of a 256 m bay.
## Local X runs along its avenue, local Z into the block. All public output
## uses the same plan-local metres as the parent deck.
const Routes := preload("res://scripts/world/ring/deck_routes.gd")
const Pools := preload("res://scripts/assets/asset_pools.gd")
var _pools: Pools = Pools.snapshot()
const Space := Routes.Space
const Breaks := preload("res://scripts/world/ring/street_breaks.gd")
const Ways := preload("res://scripts/world/ring/deck_graph.gd")
const Zones := Space.History.Plan
const City := Space.City
const HALF := float(City.HALF)
const WALK := 2.6
const LANE := 5.8
const ACCESS := 8.2
const INSET := 5. # From the kerb of the avenue to the first facade.
const DOOR := Vector2(1.34,2.2) # Of a small house.
const WALKWAY := 2.5 # From the front of an arcade to its shops.

class Block:
	var use_id: int
	var box: AABB
	var front: Vector3
	var style: int
	var floors: int
	var variant: int
	var name: int
	var home: Home # The same building as something one can enter.

class Street:
	var a: Vector3
	var b: Vector3
	var width: float
	var port := ""

	func bounds() -> Rect2:
		var start := Vector2(a.x,a.z)
		var span := Vector2(b.x-a.x,b.z-a.z)
		var half := span.normalized().orthogonal().abs()*(width*.5)
		return Rect2(start,span).abs().grow_individual(half.x,half.y,half.x,half.y)

# A small house at any angle.
class Home:
	var frame: Transform3D # The front faces +Z.
	var size: Vector3
	var style: int
	var floors: int
	var variant: int
	var row: int
	var rank: int # Of its street.
	var name: int
	var area: Rect2
	var planned := false # It stands along a street of the plan.
	var early := false # Open before every house was, see house_plan.gd.
	var ways := 0 # Sides with room for a door, see street_weave.gd.
	var base := 0. # Of its ground floor above the deck.
	var step := 0. # From its front to what carries a raised street.
	var level := true # Whether that street is as high all along.
	var door := NAN # Of a house that can be entered, from the middle of its wall.
	var turn := 0 # Quarter turns from the front to that wall, over +X.
	var recess := 0. # How far the ground floor stays behind the front.

	func enters() -> bool: return not is_nan(door)

	# A single tall room behind a gate.
	func hall() -> bool: return style in [SHED,GARAGE,DEPOT]

	# Width of the wall with the door, and the depth behind it.
	func span() -> Vector2: return Vector2(size.z,size.x) if turn&1 else Vector2(size.x,size.z)

	# On the doorstep, looking out.
	func gate() -> Transform3D:
		return frame*Transform3D(Basis(Vector3.UP,turn*PI*.5),Vector3.ZERO)*Transform3D(Basis.IDENTITY,Vector3(door,0,span().y*.5-recess))

	# From the doorstep into the house.
	func inside() -> Transform3D: return gate()*Transform3D(Basis(Vector3.UP,PI),Vector3.ZERO)

	# Ground that has to stay free in front of the door.
	func doorstep(deep := 1.3, wide := .75) -> PackedVector2Array:
		var out := gate()
		var ring := PackedVector2Array()
		for q: Vector2 in [Vector2(-wide,.05),Vector2(wide,.05),Vector2(wide,deep),Vector2(-wide,deep)]:
			var p := out*Vector3(q.x,0,q.y)
			ring.append(Vector2(p.x,p.z))
		return ring

	func away(p: Vector3) -> float:
		var q := (p-frame.origin)*frame.basis
		var half := size*.5
		return q.distance_to(q.clamp(Vector3(-half.x,0,-half.z),Vector3(half.x,size.y,half.z)))

	func corners() -> PackedVector2Array:
		var a := frame.basis.x*size.x*.5
		var b := frame.basis.z*size.z*.5
		var ring := PackedVector2Array()
		for p: Vector3 in [-a-b,a-b,a+b,b-a]: ring.append(Vector2(frame.origin.x+p.x,frame.origin.z+p.z))
		return ring

var blocks: Array[Block] = []
var streets: Array[Street] = []
var homes: Array[Home] = []
var grown: City.Grown.Slice # Old streets that cross this bay.
var wrecks: Array = [] # Of the houses that a bomb destroyed, see war_ruins.gd.
var pits: Array[PackedVector2Array] = [] # Where bombs broke the skin of the deck.
var mouths: Array[Rect2] = [] # Where they leave a street of the plan.
var ground := PackedVector2Array() # What an old quarter may still stand on.
var whole := true # Or it is the outline of a broken deck.
var poles: Array[City.Grown.Weave.Pole] = []
var loose := {} # Poles whose wire has come down.
var courts: Array[Vector3] = [] # Trees behind the houses.
var lots: Array = [] # Places of back_lots.gd that are still there, and of plan_lots.gd.
var _rubble: Array[Rect2] = []
var density := 0.
var ways: Ways # Streets and junctions as they stand.
var breaks: Breaks # Where they gave way since.
var _center: Vector3
var _halves := {}
var _edge: City.EdgeRoads
var _key: Vector3i
var _circle := false
var _along: Vector3
var _back: Vector3
var _rng := RandomNumberGenerator.new()
var _zone: int
var _lot: Zones.Parcel
var _phase: int
var _corner: Vector2i
var _lines: int # Rows of buildings begun on this corner.
var _height: float
var _overhead: Array[AABB] = []
var _trees: Array[Vector3] = []


# Half width of every avenue, by the way it leaves the middle.
func halves() -> Dictionary: return _halves


static func demand(development: float, access: float, hub: bool) -> float:
	var score := .07+.44*development+.46*access+.16*float(hub)
	return lerpf(.05,.98,smoothstep(.44,.93,score))


# Without `lanes` the old quarters stay empty. Those take long to work out.
func _init(net: Routes, after: bool, lanes := true) -> void:
	var data := net.deck
	var city := data.history.city
	var k := data.key
	var old := not city.grown.around(k).is_empty()
	if not data.record or (after and data.record.broken) or (data.roads.is_empty() and not old): return
	if not city.plan.parcels.has(k): return # Beyond the window.
	ways = Ways.bay(city,k,data.history.fallen if after else {})
	if after: breaks = Breaks.new(data.history,k)
	if breaks and not breaks.stubs.is_empty():
		ground = preload("res://scripts/world/ring/terrace.gd").new(city,k,data.history).plan
		breaks.trim(ground)
	var lot := city.plan.parcels[k]
	_zone = lot.kind
	_lot = lot
	# Reserve includes partial polygons along the engineered perimeter.
	if _zone==Zones.NATURE or _zone==Zones.RESERVE: return
	var vol := city.plan.volume
	var cell := vol.cell_at(k.x,k.z)
	_height = city._headroom(k)
	_center = data.history.built_roads.position(k)
	for d in Space.Net.DIR: _halves[Vector3(d)] = data.history.built_roads.half_width(k,d)
	_edge = city.edge_roads
	_key = k
	_circle = city.roundabouts.has(k)
	for bridge in net.bridges:
		_overhead.append(AABB(bridge.a.door,Vector3.ZERO).expand(bridge.b.door).grow(3.))
	for duct: AABB in city.galleries.get(k,[]): _overhead.append(duct.grow(1.))
	if old and lanes: _settle(data,after)
	if after and data.history.pits.has(k): for pit in preload("res://scripts/world/ring/terrace.gd").new(city,k,data.history).pits: pits.append(pit.ring)
	# A special bay has no small buildings, but the lanes still pass by.
	if _height<12. or city.special.has(k):
		_connect(data,after)
		return
	var freight := false
	var transfers := {}
	var sites := {}
	for plot in data.plots:
		var delta := plot.site.entry-_center
		sites[Vector2i(signi(roundi(delta.x)),signi(roundi(delta.z)))] = plot
		if plot.site.frontage & City.FREIGHT: freight = true
	for tower in net.towers:
		var delta := tower.center-_center
		transfers[Vector2i(signi(roundi(delta.x)),signi(roundi(delta.z)))] = true
	var arms := {}
	for road in data.roads: arms[road.direction] = true
	var access := .16*arms.size()+.15*float(freight)+.13*float(lot.core)+.08*lot.links/4.
	var development := clampf(.5*cell.potential+.32*cell.environment[4]*.01+.18*vol.district_field(k.x,k.y,k.z,173),0.,1.)
	density = demand(development,access,_zone==Zones.HUB)
	# Keep a deep setback beside a possible later fracture. Respect the
	# original corner core footprint and its diagonal access at every level.
	var form := preload("res://scripts/world/ring/terrace.gd").new(city,k,data.history if after else null)
	for t in form.trunks: _trees.append(t.origin)
	# Rubble buried whatever stood on that corner.
	var ruined := {}
	if after and data.record.debris:
		var remains := preload("res://scripts/world/ring/collapse_remains.gd").new(vol)
		remains.survey(city,data.history,k,form)
		for pile in remains.piles: ruined[pile.quarter] = true
	for hulk in data.hulks: ruined[Vector2i(signi(roundi(hulk.at.x-_center.x)),signi(roundi(hulk.at.y-_center.z)))] = true
	for crater in form.craters: ruined[crater.hit.quarter] = true
	var limit := 93. if form.broken else 112.
	var quarters := []
	for q: Vector2i in [Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(1,1)]:
		var corner := Vector2i(k.x+int(q.x>0),k.z+int(q.y>0))
		if vol.factories.quarter(k,Vector3i(q.x,0,q.y)) or city.grown.field_at(k,q): continue
		if ruined.has(q) or vol.cores.has(corner) or city.plazas.get(k,Vector3i.ZERO)==Vector3i(q.x,0,q.y): continue
		var dx := Vector3i(q.x,0,0)
		var dz := Vector3i(0,0,q.y)
		if not arms.has(dx) and not arms.has(dz): continue
		_rng.seed = hash([data.id,q,"frontage"])
		_corner = q
		_lines = 0
		_phase = posmod(hash([data.id,q,"uses"]),100)
		var plot: Space.Plot = sites.get(q)
		if transfers.has(q):
			if not plot:
				if arms.has(dx): _forecourt(Vector3(dx),Vector3(dz),limit)
				if arms.has(dz): _forecourt(Vector3(dz),Vector3(dx),limit)
			continue
		var east := arms.has(dx) and (not arms.has(dz) or _rng.randf()<.5)
		if plot: east = absf(plot.direction.y)>.5
		_along = Vector3(dx if east else dz)
		_back = Vector3(dz if east else dx)
		var first := Vector2i(blocks.size(),streets.size())
		_quarter(plot,limit)
		quarters.append(q)
		var post: Zones.Volume.Member = vol.posts.get(corner)
		if post and k.y<=post.stops[-1] and signf(post.lift_face.x)==-q.x and signf(post.lift_face.z)==-q.y: _clear_hoist(post,first)
	# Nothing small stood up to a panel of the quarantine wall.
	if after:
		for area: Rect2 in city.quarantine.rubble(k)+form.pits.map(func(pit) -> Rect2: return pit.area(3.)):
			blocks = blocks.filter(func(b): return not area.intersects(Rect2(b.box.position.x,b.box.position.z,b.box.size.x,b.box.size.z)))
	# Nor does one share its rooms with a column.
	for c: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		var post: Zones.Volume.Member = vol.posts.get(Vector2i(k.x,k.z)+c)
		if post and k.y<=post.stops[-1]: blocks = blocks.filter(func(b): return not _shared(b,post))
	_connect(data,after,limit)
	_doors(data)
	if after and not blocks.is_empty(): lots.append_array(load("res://scripts/world/ring/plan_lots.gd").new(self,data,quarters,form).found)


static func _shared(block: Block,post: Zones.Volume.Member) -> bool:
	var b := block.box
	if not b.intersects(AABB(Vector3(post.box.position.x,b.position.y,post.box.position.z),Vector3(post.box.size.x,b.size.y,post.box.size.z))): return false
	var middle := post.box.get_center()
	var shaft := Transform2D(0.,Vector2.ONE*post.box.size.x*.5,0.,Vector2(middle.x,middle.z))*preload("res://scripts/world/ring/column_form.gd").section(post.style,false)
	var ring := PackedVector2Array([Vector2(b.position.x,b.position.z),Vector2(b.end.x,b.position.z),Vector2(b.end.x,b.end.z),Vector2(b.position.x,b.end.z)])
	return not Geometry2D.intersect_polygons(shaft,ring).is_empty()


# --- Old quarters ---------------------------------------------------------

# Streets that grew here, and the houses that still stand along them.
func _settle(data: Space,after: bool) -> void:
	var city := data.history.city
	grown = city.grown.slice(city,_key)
	var bay := Rect2(_center.x,_center.z,0,0).grow(HALF)
	var form := preload("res://scripts/world/ring/terrace.gd").new(city,_key,data.history if after else null)
	whole = not form.broken
	ground = form.plan if form.broken else PackedVector2Array([bay.position,Vector2(bay.end.x,bay.position.y),bay.end,Vector2(bay.position.x,bay.end.y)])
	for pit in form.pits:
		ground = pit.pierce(ground,pit.ring)
		whole = false
	var crossing := _crossing()
	for road in grown.roads: if not road.given: _mouth(road,crossing)
	if _height<4.8: return
	if after and data.record.debris:
		var remains := preload("res://scripts/world/ring/collapse_remains.gd").new(city.plan.volume)
		remains.survey(city,data.history,_key,form)
		for pile in remains.piles: _rubble.append(Rect2(pile.center.x,pile.center.z,0,0).grow(pile.radius*.8))
	for trunk in form.trunks: _rubble.append(Rect2(trunk.origin.x,trunk.origin.z,0,0).grow(1.5))
	for pit in form.pits: _rubble.append(pit.area(1.2))
	for house in grown.houses:
		var corners := house.corners()
		var area := City.Grown.Weave.bounds(corners)
		if after and not stands(corners,area,data.history): continue
		var home := _home(house,area)
		if home and after and data.history.strikes and _wrecked(home,data.history): continue
		if home: homes.append(home)
	for pole in grown.poles:
		var area := Rect2(pole.at,Vector2.ZERO).grow(.3)
		if (after and not stands(PackedVector2Array([pole.at]),area,data.history)) or _covered(area,pole.base+pole.tall+.5): continue
		poles.append(pole)
		if not after or not pole.next.is_finite(): continue
		var next := Vector3i(floori(pole.next.x/City.Volume.BAY),_key.y,floori(pole.next.y/City.Volume.BAY))
		if data.history.fallen.has(next) or (data.history.decks.has(next) and data.history.decks[next].broken) or posmod(pole.name>>12,100)<16: loose[pole] = true
		elif _covered(Rect2(pole.at,Vector2.ZERO).expand(pole.next).grow(.2),pole.base+pole.tall+.5): loose[pole] = true
	for tree in grown.trees:
		var area := Rect2(tree.x,tree.z,0,0).grow(1.6)
		if (after and not stands(PackedVector2Array([Vector2(tree.x,tree.z)]),area,data.history)) or _covered(area,tree.y+2.): continue
		courts.append(tree)
	for home in homes: _open(home,data.history if after else null)
	if after: for lot in grown.lots: if _keeps(lot,data.history): lots.append(lot)


# Whether the ground and both walls are still as they were when somebody made
# use of them, and no door opens into it.
func _keeps(lot,history: Space.History) -> bool:
	var ring: PackedVector2Array = lot.ring()
	var area := City.Grown.Weave.bounds(ring)
	if not stands(ring,area,history) or _covered(area,8.): return false
	if not whole:
		# A hole may reach in between two corners.
		var bay := Rect2(Vector2(_key.x,_key.z)*City.Volume.BAY,Vector2.ONE*City.Volume.BAY)
		var here := PackedVector2Array([bay.position,Vector2(bay.end.x,bay.position.y),bay.end,Vector2(bay.position.x,bay.end.y)])
		for part in Geometry2D.intersect_polygons(lot.ring(1.),here):
			for rest in Geometry2D.clip_polygons(part,ground): if absf(_size(rest))>.05: return false
	var walls := 0
	for home in homes:
		if home.name in lot.walls:
			if home.recess>0.: return false # Its ground floor is open there.
			walls += 1
		if home.enters() and home.recess==0. and not Geometry2D.intersect_polygons(ring,home.doorstep(1.2)).is_empty(): return false
	return walls==lot.walls.size()


static func _size(ring: PackedVector2Array) -> float:
	var twice := 0.
	for i in ring.size(): twice += ring[i-1].cross(ring[i])
	return twice*.5


# What a bomb left of a house takes its place.
func _wrecked(home: Home,history: Space.History) -> bool:
	var at := Vector2(home.frame.origin.x,home.frame.origin.z)
	var blow: Array = history.strikes.harm(history,_key,at,(posmod(home.name,991))/991.)
	if blow[0]==history.strikes.Harm.NONE: return false
	if blow[0]==history.strikes.Harm.GONE: return true
	const Ruins := preload("res://scripts/world/ring/war_ruins.gd")
	var r := Ruins.Ruin.new()
	r.at = at
	# Their street side is their Z axis.
	r.turn = atan2(home.frame.basis.x.z,home.frame.basis.x.x)
	r.size = Vector2(home.size.x,home.size.z)
	r.storeys = maxi(1,roundi(home.size.y/Ruins.RISE))
	r.left = [0,Ruins.STUMP,Ruins.FRAME,Ruins.SHELL][blow[0]]
	r.away = blow[1]
	r.id = home.name&0xffffff
	r.base = home.frame.origin.y
	wrecks.append(r)
	return true


# Every house can be entered: from the front if somebody can stand there, else
# from the side or the rear. Along a raised street the door rather moves aside
# for a pole.
func _open(home: Home,history: Space.History) -> void:
	for tight in 2:
		for side: int in [0,1,3,2]:
			if not (home.ways>>(side+4*tight))&1: continue
			home.turn = side
			home.door = City.Grown.Weave.door(home.span().x)
			if not _reached(home,.95 if tight else 1.3,history): continue
			home.early = home.early and side==0 and tight==0
			return
	home.turn = 0
	home.early = false
	if home.ways&1:
		for shift: float in [-.6,.6,-1.1,1.1,-1.7]:
			home.door = minf(City.Grown.Weave.door(home.size.x)+shift,home.size.x*.5-1.2)
			if home.door>3.1-home.size.x*.5 and _reached(home,1.3,history): return
		# Then wherever there is room to squeeze past.
		for deep: float in [1.3,.95,.7]:
			home.door = home.size.x*.5-1.2
			while home.door>3.1-home.size.x*.5:
				if _reached(home,deep,history): return
				home.door -= .1
	home.door = NAN


func _reached(home: Home,deep: float,history: Space.History) -> bool:
	if home.recess>0.: return true # Under its own upper storeys.
	var ring := home.doorstep(deep)
	var area := City.Grown.Weave.bounds(ring)
	for pole in poles: if area.grow(.2).has_point(pole.at): return false
	for tree in courts: if area.grow(.3).has_point(Vector2(tree.x,tree.z)): return false
	return not history or stands(ring,area,history)


## Whether a bomb left nothing to stand on here.
func over_pit(area: Rect2) -> bool:
	for ring in pits: if City.Grown.Weave.bounds(ring).intersects(area): return true
	return false


# Rubble, trees and holes in the deck took some of what stood here.
func stands(corners: PackedVector2Array,area: Rect2,history: Space.History) -> bool:
	for p in corners:
		var at := Vector3i(floori(p.x/City.Volume.BAY),_key.y,floori(p.y/City.Volume.BAY))
		if at!=_key and history.fallen.has(at): return false
		if at==_key and not whole and not Geometry2D.is_point_in_polygon(p,ground): return false
	for r in _rubble: if r.intersects(area): return false
	return true


func _covered(area: Rect2,tall: float) -> bool:
	var bounds := AABB(Vector3(area.position.x,_key.y,area.position.y),Vector3(area.size.x,tall,area.size.y))
	for overhead in _overhead: if overhead.intersects(bounds): return true
	return false


# Uses follow the shares of the bay, ground floors along a lane are shops.
func _home(house: City.Grown.Weave.House,area: Rect2) -> Home:
	_rng.seed = house.name
	var use := _lot.primary
	var ticket := posmod(house.name,100)
	for i in _lot.uses.size():
		ticket -= _lot.shares[i]
		if ticket<0:
			use = _lot.uses[i]
			break
	# Those who worked here also lived here, away from the wide streets.
	var industrial := use in [Zones.INDUSTRY,Zones.LIGHT,Zones.LOGISTICS,Zones.UTILITY,Zones.FARM]
	if industrial and posmod(house.name>>8,100)<[0,30,62,78,88,88][house.rank]+15*house.row:
		use = Zones.TRADE if house.row==0 and posmod(house.name>>16,100)<35 else Zones.HOME
		industrial = false
	var floors := house.floors
	if industrial: floors = mini(floors,2)
	var bounds := AABB(Vector3(area.position.x,_key.y,area.position.y),Vector3(area.size.x,house.base+floors*3.8,area.size.y))
	for overhead in _overhead:
		if overhead.intersects(bounds): floors = mini(floors,floori((overhead.position.y-_key.y-house.base-.55)/3.8))
	if floors<1: return null
	var home := Home.new()
	var front := Vector3(house.front.x,0,house.front.y)
	home.size = Vector3(house.half.x*2.,floors*3.8,house.half.y*2.)
	home.frame = Transform3D(Basis(Vector3.UP.cross(front),Vector3.UP,front),Vector3(house.center.x,_key.y+house.base,house.center.y))
	home.base = house.base
	home.step = house.step
	home.level = house.level
	home.floors = floors
	home.row = house.row
	home.rank = house.rank
	home.name = house.name
	home.ways = house.ways
	home.early = house.free and posmod(hash([house.name,"door"]),100)<58
	home.area = area
	home.variant = _rng.randi_range(0,4) if industrial else _pools.pick("housing" if use==Zones.HOME else "retail",_rng)
	match use:
		Zones.LIGHT: home.style = GARAGE
		Zones.LOGISTICS: home.style = DEPOT if home.size.x>9. else GARAGE
		Zones.HOME: home.style = FLATS
		Zones.INDUSTRY, Zones.UTILITY, Zones.FARM: home.style = SHED
		_: home.style = ARCADE if home.size.x>7. and home.size.z>6. and floors>1 and home.variant==1 else SHOP
	if home.style==ARCADE and home.row==0:
		home.recess = WALKWAY
		home.ways |= 1
	return home


# The buildings along the streets of the plan. Each of them looks at a street.
func _doors(data: Space) -> void:
	for block in blocks:
		var home := Home.new()
		home.planned = true
		home.frame = Transform3D(Basis(Vector3.UP.cross(block.front),Vector3.UP,block.front),block.box.get_center()-Vector3.UP*block.box.size.y*.5)
		home.size = Vector3(absf(block.box.size.dot(home.frame.basis.x)),block.box.size.y,absf(block.box.size.dot(block.front)))
		home.style = block.style
		home.floors = block.floors
		home.variant = block.variant
		home.name = block.name
		home.area = Rect2(block.box.position.x,block.box.position.z,block.box.size.x,block.box.size.z)
		if home.style==ARCADE: home.recess = WALKWAY
		block.home = home
	for block in blocks:
		var home := block.home
		for side: int in [0,1,3,2]:
			home.turn = side
			home.door = City.Grown.Weave.door(home.span().x)
			var ring := home.doorstep()
			var area := City.Grown.Weave.bounds(ring)
			var free := not over_pit(area)
			if home.recess==0.:
				for other in blocks: free = free and (other==block or not other.home.area.intersects(area))
				for plot in data.plots: free = free and not Rect2(plot.site.bounds.position.x,plot.site.bounds.position.z,plot.site.bounds.size.x,plot.site.bounds.size.z).intersects(area)
				for tree in _trees: free = free and not area.grow(1.).has_point(Vector2(tree.x,tree.z))
			if free: break
			home.door = NAN


# Strips along the kerbs of the crossing in the middle and of the exit of a
# spiral, one row for each corner or side.
func _crossing() -> Array:
	var kerbs: Array[PackedVector2Array] = []
	for node in [ways.hub,ways.tee]: if node: kerbs.append_array(ways.outline(node))
	for edge in ways.edges:
		if edge.kind!=Ways.SPIRAL: continue
		var parts := Ways.between(edge.points,edge.cuts.x,edge.length-edge.cuts.y)
		for side: float in [-1.,1.]:
			var kerb := PackedVector2Array()
			for i in parts[0].size(): kerb.append(parts[0][i]+parts[1][i]*side*edge.half())
			kerbs.append(kerb)
	var rows := []
	for kerb in kerbs:
		if kerb.is_empty(): continue
		var bands: Array[PackedVector2Array] = []
		var area := Rect2(kerb[0],Vector2.ZERO)
		for i in range(1,kerb.size()):
			area = area.expand(kerb[i])
			if kerb[i].distance_to(kerb[i-1])<.02: continue
			var d := (kerb[i]-kerb[i-1]).normalized()
			bands.append(City.Grown.Weave.box((kerb[i]+kerb[i-1])*.5,d,Vector2(kerb[i].distance_to(kerb[i-1])*.5+.1,1.)))
		rows.append([area.grow(1.5),bands])
	return rows


# The kerb of a street is lowered wherever an old one leaves it.
func _mouth(road: City.Grown.Weave.Road,crossing: Array) -> void:
	var middle := Vector2(_center.x,_center.z)
	# It may also begin on the closed side of a crossing that lost an arm.
	for row: Array in crossing:
		if not row[0].intersects(road.area): continue
		var gap := Rect2()
		for band: PackedVector2Array in row[1]:
			var reach := City.Grown.Weave.bounds(band)
			if not reach.intersects(road.area): continue
			for i in range(1,road.line.size()):
				var a := road.line[i-1]
				var b := road.line[i]
				if a.distance_squared_to(b)<1e-4 or not reach.intersects(Rect2(a,Vector2.ZERO).expand(b).grow(road.half+.1)): continue
				for cut in Geometry2D.intersect_polygons(band,City.Grown.Weave.box((a+b)*.5,(b-a).normalized(),Vector2(a.distance_to(b)*.5,road.half))):
					var r := City.Grown.Weave.bounds(cut)
					gap = gap.merge(r) if gap.has_area() else r
		if gap.has_area(): mouths.append(gap.grow(.3))
	for d: Vector3 in _halves:
		if not ways.reach.has(Vector3i(d)): continue
		var way := Vector2(d.x,d.z)
		for side: float in [-1.,1.]:
			var across := way.orthogonal()*side
			var from := middle+across*(float(_halves[d])-1.)
			var band := PackedVector2Array([from,from+way*HALF,from+way*HALF+across*2.2,from+across*2.2])
			var reach := City.Grown.Weave.bounds(band)
			if not reach.intersects(road.area): continue
			for i in range(1,road.line.size()):
				var a := road.line[i-1]
				var b := road.line[i]
				if a.distance_squared_to(b)<1e-4 or not reach.intersects(Rect2(a,Vector2.ZERO).expand(b).grow(road.half+.1)): continue
				var strip := City.Grown.Weave.box((a+b)*.5,(b-a).normalized(),Vector2(a.distance_to(b)*.5,road.half))
				for cut in Geometry2D.intersect_polygons(band,strip):
					var r := City.Grown.Weave.bounds(cut)
					mouths.append(r.grow_individual(absf(way.x)*1.2,absf(way.y)*1.2,absf(way.x)*1.2,absf(way.y)*1.2))


# The freight hoist outside a column needs its landing kept open. Runs after
# the rows are laid out, so that everything else stays where it was.
func _clear_hoist(post: Zones.Volume.Member,first: Vector2i) -> void:
	var foot := Vector2(post.box.get_center().x,post.box.get_center().z)
	var d := Vector2(post.lift_face.x,post.lift_face.z)
	var s := d.orthogonal()*8.
	var near := foot+d*(post.lift_reach-1.5)
	var far := foot+d*(post.lift_reach+11.)
	var yard := PackedVector2Array([near-s,far-s,far+s,near+s])
	for i in range(blocks.size()-1,first.x-1,-1):
		var b := blocks[i].box
		if _overlap(yard,Rect2(b.position.x,b.position.z,b.size.x,b.size.z)): blocks.remove_at(i)
	# Lanes start at the avenue. They now end in front of the landing.
	for i in range(streets.size()-1,first.y-1,-1):
		var lane := streets[i]
		var way := (lane.b-lane.a).normalized()
		var stop := lane.a.distance_to(lane.b)
		for piece in _overlap(yard,lane.bounds()):
			for p in piece: stop = minf(stop,Vector2(p.x-lane.a.x,p.y-lane.a.z).dot(Vector2(way.x,way.z))-1.)
		if stop<8.: streets.remove_at(i)
		else: lane.b = lane.a+way*stop


static func _overlap(yard: PackedVector2Array,r: Rect2) -> Array[PackedVector2Array]:
	return Geometry2D.intersect_polygons(yard,PackedVector2Array([r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)]))


# Adjacent bays share the road ID even across the streaming halo. The
# lateral axis is positive world X or Z on BOTH sides of the seam.
func _connect(data: Space, after: bool, limit := 112.) -> void:
	var count := streets.size()
	for road in data.roads:
		if after and road.broken: continue
		var dir := Vector3(road.direction)
		var tangent := Vector3(dir.z,0,dir.x).abs()
		var other := data.history.built_roads._lot(data.key+road.direction)
		if not other or other.kind in [Zones.NATURE,Zones.RESERVE]: continue
		var hub := _zone==Zones.HUB or other.kind==Zones.HUB
		var salt := hash([road.id,"rear street"])
		for sign_v: int in [-1,1]:
			if not hub and (salt%2==0)==(sign_v<0): continue
			var side: Vector3i = road.direction+Vector3i(tangent*sign_v)
			if data.history.city.plan.volume.factories.quarter(data.key,side): continue
			# A back lane needs both of its halves.
			var over: Vector3i = side-road.direction*2
			if data.history.city.grown.field_at(data.key,Vector2i(side.x,side.z)) or data.history.city.grown.field_at(data.key+road.direction,Vector2i(over.x,over.z)): continue
			_along = dir
			_back = tangent*sign_v
			var v := float(21+((salt>>4)%10))
			var width := LANE if hub or (salt&4) else WALK
			# The 16 m perimeter setback is outside every building envelope.
			# Tie the perimeter to an existing side street or the avenue.
			var u := HALF-9.
			var join := _point(u,_halves[_along])
			var best := INF
			for i in count:
				var s := streets[i]
				var edge := s.b-_center
				var at := edge.dot(_back)
				if at<14. or at>90. or edge.dot(dir)<limit-.01: continue
				if (s.b-s.a).dot(dir)<=0.: continue
				var score := absf(v-at)
				if score>=best or not _clear_turn(s.b,_point(u,at),_point(u,v)): continue
				best = score
				join = s.b
			var cross := _point(u,(join-_center).dot(_back))
			_street(join,cross,width)
			_street(cross,_point(u,v),width)
			_street(_point(u,v),_point(HALF,v),width)
			streets[-1].port = "%s/%d"%[road.id,sign_v]
	_give_way(data.history.city.viaducts)


# Nothing small stands in the way of an elevated road. Lanes end in front of its piers
# and ramps, and go on behind them.
func _give_way(roads: City.Viaducts) -> void:
	var area := Rect2(_center.x,_center.z,0,0).grow(HALF)
	if not roads.fills(area,_key.y,_key.y+_height): return
	blocks = blocks.filter(func(b: Block) -> bool:
		return not roads.fills(Rect2(b.box.position.x,b.box.position.z,b.box.size.x,b.box.size.z),b.box.position.y,b.box.end.y))
	var whole := streets
	streets = []
	for lane in whole:
		var parts := roads.parts(lane.bounds(),_key.y-.5,_key.y+5.,.6)
		if parts.is_empty():
			streets.append(lane)
			continue
		var count := ceili(lane.a.distance_to(lane.b))
		var from := -1
		for n in count+2:
			var p := lane.a.lerp(lane.b,minf(float(n)/count,1.))
			var spot := Rect2(p.x,p.z,0,0).grow(lane.width*.5)
			var free := n<=count
			for part in parts:
				if free and not Geometry2D.intersect_polygons(part,PackedVector2Array([spot.position,Vector2(spot.end.x,spot.position.y),spot.end,Vector2(spot.position.x,spot.end.y)])).is_empty(): free = false
			if free and from<0: from = n
			elif not free and from>=0:
				if n-1-from>=8:
					_street(lane.a.lerp(lane.b,float(from)/count),lane.a.lerp(lane.b,float(n-1)/count),lane.width)
					if n>count: streets[-1].port = lane.port
				from = -1


func _clear_turn(a: Vector3,b: Vector3,c: Vector3) -> bool:
	for trunk in _trees:
		var root := Vector3(trunk.x,a.y,trunk.z)
		if Geometry3D.get_closest_point_to_segment(root,a,b).distance_to(root)<4.5: return false
		if Geometry3D.get_closest_point_to_segment(root,b,c).distance_to(root)<4.5: return false
	return true


# First building line beside an avenue, clear of a turning circle.
func _setback(avenue: Vector3) -> float:
	return maxf(_halves[avenue]+INSET,19. if _circle else 0.)


func _point(u: float,v: float) -> Vector3:
	return _center+_along*u+_back*v


func _street(a: Vector3,b: Vector3,width: float) -> void:
	if a.distance_squared_to(b)<4.: return
	var s := Street.new()
	s.a = a
	s.b = b
	s.width = width
	streets.append(s)


func _forecourt(avenue: Vector3, inward: Vector3, limit: float) -> void:
	# The transfer tower only needs its diagonal approach and corner.
	# Fold two rows around a side street on each side of the approach.
	_along = avenue
	_back = inward
	var start := blocks.size()
	_row(_point(0.,26.),avenue,inward,46.,limit,14.)
	_row(_point(0.,34.),avenue,-inward,66.,limit,17.)
	if blocks.size()==start: return
	_street(_point(40.,_halves[avenue]),_point(40.,30.),LANE)
	_street(_point(40.,30.),_point(limit,30.),LANE)
	_street(_point(60.,30.),_point(60.,60.),WALK)


func _quarter(plot: Space.Plot, limit: float) -> void:
	var front_u := _setback(_back)
	var front_v := _setback(_along)
	var left := _rng.randf_range(35.,44.)
	var right := left+_rng.randf_range(26.,33.)
	var rear := _rng.randf_range(48.,67.)
	var gap := LANE if _zone!=Zones.HUB else ACCESS
	if plot:
		var bounds := plot.site.bounds
		var mid := bounds.get_center()-_center
		var span := absf(bounds.size.dot(_along))
		left = mid.dot(_along)-span*.5
		right = left+span
		rear = mid.dot(_back)+absf(bounds.size.dot(_back))*.5
	elif _rng.randf()>density: return
	var start := blocks.size()
	var before := streets.size()
	var back_lane := rear+gap*.5+1.4
	var back_edge := back_lane+gap*.5+1.
	var depth := limit-back_edge
	var junctions: Array[float] = []
	# A lane from the avenue on either free flank. Even a 3 m service
	# alley reaches the rear row when there is no room to build beside it.
	for side: float in [-1.,1.]:
		var edge := left if side<0 else right
		var available := (left-front_u if side<0 else limit-right)
		if available<WALK+1.4: continue
		var width := gap if available>gap+3. else WALK
		var u := edge+side*(1.+width*.5)
		junctions.append(u)
		var end := minf(limit,back_lane)
		_street(_point(u,_halves[_along]),_point(u,end),width)
		var front := _point(u+side*(width*.5+.65),0.)
		_row(front,_back,-_along*side,front_v,end-gap*.5-.55,available-width-1.75)
	if junctions.is_empty(): return
	if depth>1.:
		_street(_point(front_u,back_lane),_point(limit,back_lane),gap)
		_row(_point(0.,back_edge),_along,-_back,front_u,limit,depth)
	if not plot:
		_row(_point(0.,front_v),_along,-_back,left,right,(rear-front_v)*.48)
		_row(_point(0.,rear),_along,_back,left,right,(rear-front_v)*.44)
	if blocks.size()==start:
		streets.resize(before)


func _row(origin: Vector3, along: Vector3, normal: Vector3, start: float, end: float, depth: float) -> void:
	_lines += 1
	if depth<5.2 or end-start<6.: return
	# Sample a stretch of adjacent doors as one use. Advance around the
	# percentage scale independently of rejected buildings and facade RNG.
	var use := _lot.primary
	var cursor := start+.3
	var modules := 0
	while cursor<end-5.8:
		if modules%3==0:
			var ticket := _phase
			_phase = (_phase+37)%100
			for i in _lot.uses.size():
				ticket -= _lot.shares[i]
				if ticket<0:
					use = _lot.uses[i]
					break
		var industrial := use in [Zones.INDUSTRY,Zones.LIGHT,Zones.LOGISTICS,Zones.UTILITY,Zones.FARM]
		var width := _rng.randf_range(9.,17.) if industrial else _rng.randf_range(6.,12.)
		width = minf(end-cursor,width*lerpf(1.3,.91,density))
		var d := minf(depth,_rng.randf_range(9.,21.) if industrial else _rng.randf_range(7.,16.))
		var pos := origin+along*(cursor+width*.5)-normal*d*.5
		cursor += width
		modules += 1
		cursor += _rng.randf_range(2.5,4.4) if modules%3==0 else _rng.randf_range(.28,1.15)
		if _rng.randf()>density: continue
		var span := along.abs()*width+normal.abs()*d
		var height := minf(_height-1.,3.8*_rng.randi_range(1,2+roundi(density*6.)))
		if industrial: height = minf(height,11.4)
		elif use!=Zones.HOME: height = minf(height,15.2)
		var bounds := AABB(pos-span*.5,span+Vector3.UP*height)
		for overhead in _overhead:
			if overhead.intersects(bounds): height = minf(height,overhead.position.y-pos.y-.55)
		if height<3.8: continue
		if _edge.crosses(_key,Rect2(bounds.position.x,bounds.position.z,bounds.size.x,bounds.size.z).grow(1.)): continue
		var tree := false
		for trunk in _trees:
			if bounds.grow(1.5).has_point(Vector3(trunk.x,pos.y,trunk.z)): tree = true
		if tree: continue
		var building := Block.new()
		building.front = normal
		building.name = hash([_corner,_lines,modules,"block"]) # By its place, so that it lasts.
		# Industrial facades follow their use. Keep their original draw.
		building.variant = _rng.randi_range(0,4) if industrial else _pools.pick("housing" if use==Zones.HOME else "retail",_rng)
		building.floors = floori(height/3.8+.001)
		bounds.size.y = building.floors*3.8
		building.box = bounds
		building.use_id = use
		match use:
			Zones.LIGHT: building.style = GARAGE
			Zones.LOGISTICS: building.style = DEPOT
			Zones.HOME: building.style = FLATS
			Zones.INDUSTRY, Zones.UTILITY, Zones.FARM: building.style = SHED
			_: building.style = ARCADE if width>7. and building.variant==1 else SHOP
		blocks.append(building)
