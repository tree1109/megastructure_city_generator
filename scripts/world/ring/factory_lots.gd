extends RefCounted
## Sites of automated factories, two to eight street blocks each. Every 2048 m
## survey tile of the world lattice holds at most one, chosen from the seed
## and global bays alone, so all windows agree on it. On a deck the works fills
## the blocks between bay centres and keeps the streets around it. In open
## country it takes whole bays beside a highway.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Form := preload("res://scripts/world/ring/autofactory.gd")
const Pools := preload("res://scripts/assets/asset_pools.gd")
var _pools: Pools = Pools.snapshot()
const Viaducts := preload("res://scripts/world/ring/viaducts.gd")
const Runways := preload("res://scripts/world/ring/airport_plan.gd")
const Airport := preload("res://scripts/world/ring/airport.gd")
const Receiving := preload("res://scripts/world/ring/receiving_plan.gd")
const Station := preload("res://scripts/world/ring/receiving_station.gd")
const TILE := 8
const BAY := V.BAY
const CHANNEL := 977231
const SHAPES := [Vector2i(2,1),Vector2i(2,1),Vector2i(3,1),Vector2i(2,2),Vector2i(2,2),Vector2i(4,1),Vector2i(3,2),Vector2i(3,2),Vector2i(4,2),Vector2i(4,2)]
const PLINTH := 14. # A country works stands this far above its highest corner.
const SERVED := 900. # Longest way to a highway.


class Lot:
	var cell: Vector2i # Low bay in the window.
	var blocks: Vector2i # Street blocks along X and Z.
	var deck: bool
	var airport: Airport # On a runway or a receiving substation. All others are works.
	var y: float # Street level of the works.
	var low: float # Lowest ground under it.
	var style: int
	var id: int
	var rect: Rect2 # Whole blocks in plan metres.
	var pieces: Dictionary[Vector2i,Array] = {}
	var lamps: Array[Transform3D] = []
	var plumes := PackedVector4Array()
	var beacons := PackedVector3Array()
	var marks: Array[Form.Mark] = []
	var height := 0.
	var burnt := Vector2.ZERO # Way to the front that gutted it, if one did.

	# Bays touched, including the ones that only carry a surrounding street.
	func bays() -> Rect2i: return Rect2i(cell,blocks+(Vector2i.ONE if deck else Vector2i.ZERO))

	func body() -> Rect2: return rect.grow(-Form.MARGIN)

	func build() -> void:
		var turned := blocks.y>blocks.x
		var form := Form.new(blocks,style,id,28. if deck else y-low+30.)
		var base := Transform3D(Basis(Vector3.UP,PI*.5 if turned else 0.),Vector3(rect.get_center().x,y,rect.get_center().y))
		height = form.top
		if burnt: form.gut(burnt.rotated(PI*.5 if turned else 0.))
		for lamp in form.lamps: lamps.append(base*lamp)
		for p in form.plumes:
			var at := base*Vector3(p.x,p.y,p.z)
			plumes.append(Vector4(at.x,at.y,at.z,p.w))
		for p in form.beacons: beacons.append(base*p)
		for mark in form.marks:
			mark.t = base*mark.t
			marks.append(mark)
		if not deck:
			var yard := rect.size-Vector2.ONE*8.
			form._add(base.affine_inverse()*Transform3D(Basis.from_scale(Vector3(yard.x,y-low+30.,yard.y)),Vector3(base.origin.x,(y+low-30.)*.5,base.origin.z)),"7d7f79",Form.STONE,true,true)
		for part in form.parts:
			part.t = base*part.t
			_cut(part)

	# Every bay draws and collides with its own share. Cuts follow the bay
	# lines exactly, so two closed halves meet face to face.
	func _cut(part: Form.Part) -> void:
		var b := part.t.basis
		var s := Vector3(absf(b.x.x)+absf(b.y.x)+absf(b.z.x),0,absf(b.x.z)+absf(b.y.z)+absf(b.z.z))
		var at := part.t.origin
		var first := Vector2i(floori((at.x-s.x*.5)/BAY),floori((at.z-s.z*.5)/BAY))
		var last := Vector2i(ceili((at.x+s.x*.5)/BAY)-1,ceili((at.z+s.z*.5)/BAY)-1)
		var u := b.x.normalized()
		var straight := not part.drum and absf(u.x*u.z)<.001 and absf(u.y)<.001 and absf(b.y.normalized().y)>.999
		if first==last or not straight or maxf(s.x,s.z)<40.:
			_own(Vector2i(floori(at.x/BAY),floori(at.z/BAY)),part)
			return
		var tall := b.y.length()
		for k in range(first.y,last.y+1):
			for i in range(first.x,last.x+1):
				var lo := Vector2(maxf(at.x-s.x*.5,i*BAY),maxf(at.z-s.z*.5,k*BAY))
				var hi := Vector2(minf(at.x+s.x*.5,(i+1)*BAY),minf(at.z+s.z*.5,(k+1)*BAY))
				var share := Form.Part.new()
				share.t = Transform3D(Basis.from_scale(Vector3(hi.x-lo.x,tall,hi.y-lo.y)),Vector3((lo.x+hi.x)*.5,at.y,(lo.y+hi.y)*.5))
				share.ink = part.ink
				share.finish = part.finish
				share.solid = part.solid
				share.coarse = part.coarse
				_own(Vector2i(i,k),share)

	func _own(bay: Vector2i,part: Form.Part) -> void:
		if not pieces.has(bay): pieces[bay] = []
		pieces[bay].append(part)


var lots: Array[Lot] = []
# The volume holds its factories, so they only know it weakly. With a strong
# reference neither would ever be freed. A scout belongs to its survey.
var _owner: WeakRef
var _scout # As much of a StructureVolume as surveys need.
var _volume: get = _whose
var _origin: Vector2i
var _cells := {}
var _blocks: Dictionary[Vector3i,Lot] = {} # Street blocks taken on decks.
var _nodes: Dictionary[Vector3i,int] = {} # 1 beside a works, 2 underneath it.
var _yards: Dictionary[Vector2i,Lot] = {}
var _air: Dictionary[Vector3i,Lot] = {} # Bays of an airport or a substation.
var _low: Array = [] # Airspace of the runways, bays and level.
var _mains: Array = [] # Structures of the window with their substations.
var _bearings: Dictionary[Vector2i,bool] = {}


func _init(volume: V) -> void:
	if not volume: return
	_owner = weakref(volume)
	_origin = Vector2i((volume.x>>8)-(V.SIDE>>1),(volume.z>>8)-(V.SIDE>>1))
	var window := Rect2i(-1,-1,V.SIDE+2,V.SIDE+2)
	_runways(window)
	_stations(window)
	for tz in range((_origin.y-1)>>3,((_origin.y+V.SIDE)>>3)+1):
		for tx in range((_origin.x-1)>>3,((_origin.x+V.SIDE)>>3)+1):
			var lot := _survey(Vector2i(tx,tz))
			if lot and lot.bays().intersects(window): lots.append(lot)
	_cells.clear()


func _whose(): return _scout if _scout else _owner.get_ref()


# Runways came before the works. They take their place like one, between the
# centres of the bays they touch.
func _runways(window: Rect2i) -> void:
	for found: Array in Runways.near(_volume.routes.region,Rect2i(window.position+_origin,window.size)):
		var strip: Runways.Strip = found[0]
		var from: Vector2i = found[1]-_origin
		var air := strip.airspace()
		_low.append([Rect2i(air.position+from,air.size),strip.y])
		var lot := Lot.new()
		lot.deck = true
		lot.cell = strip.spot+from
		lot.blocks = strip.blocks
		lot.y = strip.y
		lot.low = strip.y
		lot.id = strip.id
		lot.rect = Rect2(Vector2(lot.cell)*BAY+Vector2.ONE*BAY*.5,Vector2(strip.blocks)*BAY)
		if not lot.bays().intersects(window): continue
		lot.airport = Airport.new(lot.rect,lot.y,lot.id)
		lots.append(lot)


# Substations were part of the first drawings as well.
func _stations(window: Rect2i) -> void:
	for found: Array in Receiving.near(_volume.routes.region,Rect2i(window.position+_origin,window.size)):
		var site: Receiving.Site = found[0]
		var lot := Lot.new()
		lot.deck = true
		lot.cell = site.spot+found[1]-_origin
		lot.blocks = site.blocks
		lot.y = site.y
		lot.low = site.y
		lot.id = site.id
		lot.rect = Rect2(Vector2(lot.cell)*BAY+Vector2.ONE*BAY*.5,Vector2(site.blocks)*BAY)
		lot.airport = Station.new(lot.rect,lot.y,site)
		lots.append(lot)
	_mains = Receiving.feeding(_volume.routes.region,Rect2i(window.position+_origin,window.size))


# Substations whose cables reach a corner of the lattice.
func supplies(corner: Vector2i) -> Array[Receiving.Site]:
	var result: Array[Receiving.Site] = []
	for entry: Array in _mains:
		var p := Vector2(corner+_origin-entry[2])
		var served := false
		for storey in entry[0].storeys:
			for d: Vector2 in [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)]:
				if not served: served = storey.contains(p+d)
		if served and entry[1] not in result: result.append(entry[1])
	return result


# The substation whose current lights the streets of a storey.
func feeding(key: Vector3i) -> Receiving.Site:
	var pick: Receiving.Site
	for entry: Array in _mains:
		if entry[1].state==Receiving.DARK or (pick and pick.id<=entry[1].id): continue
		var p := Vector2(Vector2i(key.x,key.z)+_origin-entry[2])+Vector2(.5,.5)
		for storey in entry[0].storeys:
			if storey.y==key.y and storey.contains(p):
				pick = entry[1]
				break
	return pick


# Nothing tall may stand in the airspace of a runway. `level` is -1 on open
# ground. The bays are global, and may lie outside the window.
func reserved(bays: Rect2i,level: int) -> bool:
	for found: Array in Runways.near(_volume.routes.region,bays):
		if level<0 or level>=found[0].y: return true
	for found: Array in Receiving.near(_volume.routes.region,bays): if level==found[0].y: return true
	return false


# Highest roof over one deck, in metres.
func headroom(key: Vector3i) -> float:
	for air: Array in _low:
		if key.y>=air[1] and air[0].has_point(Vector2i(key.x,key.z)): return Runways.CEILING
	return INF


# Highest point of a column on a corner of the lattice, in world metres.
func summit(corner: Vector2i) -> float:
	var level := INF
	for air: Array in _low:
		var touched: Rect2i = air[0].grow_individual(0,0,1,1)
		if touched.has_point(corner): level = minf(level,air[1]+Runways.CEILING)
	return level


## The deck a works would like in one survey tile, for whoever plans before any
## window exists. Not all of them were built. The bays are global.
static func wishes(tile: Vector2i,scout) -> Lot:
	var finder := new(null)
	finder._scout = scout
	finder._origin = Vector2i(0,1<<28) # Nothing is planned already.
	var lot := finder._survey(tile)
	if not lot or not lot.deck: return null
	lot.cell += finder._origin
	return lot


func _survey(tile: Vector2i) -> Lot:
	var v = _volume
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector3i(posmod(tile.x,V.PERIOD>>3),tile.y,v.data.sub_seed(CHANNEL,TILE*BAY)))
	if rng.randf()>.5: return null
	var id := absi(int(rng.seed))
	var wish: Vector2i = SHAPES[rng.randi_range(0,SHAPES.size()-1)]
	for attempt in 18:
		# Look for the planned size first, then settle for the smallest line.
		var deck := attempt<12
		var shape := wish if attempt<8 or attempt>=12 else Vector2i(2,1)
		if rng.randi()&1: shape = Vector2i(shape.y,shape.x)
		var room := Vector2i.ONE*TILE-shape-(Vector2i.ONE if deck else Vector2i.ZERO)
		var spot := tile*TILE+Vector2i(rng.randi_range(0,room.x),rng.randi_range(0,room.y))
		var style := _pools.pick("factory",rng)
		var lot := _on_deck(spot,shape) if deck else _on_land(spot,shape)
		if not lot: continue
		lot.id = id
		lot.style = style
		lot.blocks = shape
		lot.cell = spot-_origin
		lot.rect = Rect2(Vector2(lot.cell)*BAY+(Vector2.ONE*BAY*.5 if deck else Vector2.ZERO),Vector2(shape)*BAY)
		return lot
	return null


# Bays are global here. Those of the window are planned already.
func _cell(at: Vector2i) -> V.Cell:
	var p := at-_origin
	if p.x>=-1 and p.y>=-1 and p.x<=V.SIDE and p.y<=V.SIDE: return _volume.surrounding_cell(p.x,p.y)
	if not _cells.has(at): _cells[at] = _volume.sampler.cell_at(at.x,at.y,true)
	return _cells[at]


func _on_deck(spot: Vector2i,shape: Vector2i) -> Lot:
	var level := -1
	# No lift, utility well or ramp barrel may end inside the walls.
	for dz in range(1,shape.y+1):
		for dx in range(1,shape.x+1):
			var c := spot+Vector2i(dx,dz)
			if _volume.sampler._corner(c.x,0,c.y,V.PERIOD,225)>.87: return null
			if posmod(c.y,4)==2 and posmod(c.x,4)==2+((c.y>>2)&1): return null
	for dz in shape.y+1:
		for dx in shape.x+1:
			var cell := _cell(spot+Vector2i(dx,dz))
			if cell.floors.is_empty(): return null
			var y := cell.floors[-1]
			if level<0: level = y
			if y!=level or cell.shapes.has(y) or y-cell.terrain<150.: return null
	if reserved(Rect2i(spot,shape+Vector2i.ONE),level): return null
	var lot := Lot.new()
	lot.deck = true
	lot.y = level
	lot.low = level
	return lot


func _on_land(spot: Vector2i,shape: Vector2i) -> Lot:
	var data: V.Ring = _volume.data
	var middle: PackedFloat32Array = data.sample_at((spot.x*2+shape.x)*BAY/2,(spot.y*2+shape.y)*BAY/2)
	if middle[0]<22. or middle[4]<42.: return null
	if absi(spot.y*BAY)>V.Ring.HALF-2048 or absi((spot.y+shape.y)*BAY)>V.Ring.HALF-2048: return null
	if absi(V.Ring.wall_offset(spot.x*BAY))<2048: return null
	var low := INF
	var high := -INF
	for dz in shape.y+1:
		for dx in shape.x+1:
			var h: float = data.height_at((spot.x+dx)*BAY,(spot.y+dz)*BAY)
			low = minf(low,h)
			high = maxf(high,h)
	if low<16. or high-low>34.: return null
	for dz in range(-1,shape.y+1):
		for dx in range(-1,shape.x+1):
			if not _cell(spot+Vector2i(dx,dz)).floors.is_empty(): return null
	if reserved(Rect2i(spot,shape),-1): return null
	if data.land:
		for i in shape.x*shape.y:
			@warning_ignore("integer_division")
			if data.land.flows((spot.x+i%shape.x)*BAY,(spot.y+i/shape.x)*BAY): return null
	var lot := Lot.new()
	lot.y = ceilf(high+PLINTH)
	lot.low = floorf(low)
	return lot


# A works in range of an old front stands empty. Points to the thick of it.
func _fought(front, lot: Lot) -> Vector2:
	var corner: Vector2i = front.shift(_volume.x-V.HALF,_volume.z-V.HALF)
	var middle := Vector2(corner)+lot.rect.get_center()
	var way := Vector2.ZERO
	for n in 16:
		var out := Vector2.from_angle(n*TAU/16.)
		way += out*front.heat(middle.x+out.x*1100.,middle.y+out.y*1100.)
	return way.normalized()


# A hydrogen bomb reached those on the decks as well.
func _seared(front, lot: Lot) -> bool:
	if not front.crater: return false
	var p := Vector2(front.shift(_volume.x-V.HALF,_volume.z-V.HALF))+lot.rect.get_center()
	return front.blown(p.x,p.y)<front.SKELETONS


# Roads were drawn first. A works that would stand on one was never built.
func settle(network: V.Routes,works) -> void:
	var overhead: Viaducts
	for lot in lots.duplicate():
		if lot.airport: continue
		var keep := true
		if lot.deck:
			if not overhead: overhead = Viaducts.new(_volume)
			keep = overhead.ceiling(lot.rect,int(lot.y),false)==INF and not overhead.ways.covers(lot.body(),int(lot.y)) and not _volume.trunks.blocks(lot.rect,int(lot.y))
		else:
			keep = V.Routes.within(network.highways,lot.rect,44.).is_empty() and V.Routes.within(network.lanes,lot.rect,40.).is_empty() \
				and V.Routes.within(works.lines,lot.rect,40.).is_empty() and not V.Routes.within(network.highways,lot.rect.grow(SERVED),0.).is_empty()
		if not lot.deck: keep = keep and not _volume.trunks.crosses(lot.rect,30.) and V.Routes.within(_volume.trunks.paths,lot.rect,12.).is_empty()
		keep = keep and _spared(lot,works.get(&"sewage"))
		if not keep: lots.erase(lot)
	var front = network.front(Rect2(0,0,V.SPAN,V.SPAN))
	for lot in lots:
		if front and (not lot.deck or _seared(front,lot)): lot.burnt = _fought(front,lot)
		if not lot.airport: lot.build()
		if not lot.deck:
			for k in lot.blocks.y:
				for i in lot.blocks.x: _yards[lot.cell+Vector2i(i,k)] = lot
			continue
		for k in lot.blocks.y+1:
			for i in lot.blocks.x+1:
				var inside := i>0 and k>0 and i<lot.blocks.x and k<lot.blocks.y
				_nodes[Vector3i(lot.cell.x+i,int(lot.y),lot.cell.y+k)] = 2 if inside else 1
				if lot.airport: _air[Vector3i(lot.cell.x+i,int(lot.y),lot.cell.y+k)] = lot
				if i<lot.blocks.x and k<lot.blocks.y: _blocks[Vector3i(lot.cell.x+i,int(lot.y),lot.cell.y+k)] = lot
				if i>0 and k>0 and not lot.airport: _bearings[lot.cell+Vector2i(i,k)] = true


# Treatment plants chose their ground first. Plant and works both stay inside
# one 16 bay block of the world, so every window that sees the works knows it.
static func _spared(lot: Lot,sewage) -> bool:
	if not sewage: return true
	var bays := lot.bays()
	for plant in sewage.plants:
		for cell: Vector2i in plant.cells: if bays.has_point(cell): return false
		for pipe in plant.conduits: if bays.has_point(pipe.cell): return false
	return true


# The bays under a works or an airport belong to it.
func holds(key: Vector3i) -> bool: return _nodes.has(key)


# Machines still maintain the works and the substations, not the runways.
func tends(key: Vector3i) -> bool: return _nodes.has(key) and (not _air.has(key) or _air[key].airport is Station)


func airport(key: Vector3i) -> Airport: return _air[key].airport if _air.has(key) else null


# The substation around a bay, if there is one.
func station(key: Vector3i) -> Station: return airport(key) as Station


# Corners of the lattice inside a runway, where no lift may come up.
func paved(corner: Vector2i) -> bool:
	for lot in lots:
		if lot.airport and Rect2i(lot.cell+Vector2i.ONE,lot.blocks).has_point(corner): return true
	return false


func covers(key: Vector3i) -> bool: return _nodes.get(key,0)==2


# The street block on one diagonal of a bay centre.
func quarter(key: Vector3i,d: Vector3i) -> Lot:
	return _blocks.get(Vector3i(key.x-int(d.x<0),key.y,key.z-int(d.z<0)))


# A street between two bay centres disappears if works stand on both sides.
func closes(key: Vector3i,d: Vector3i) -> bool:
	if d.y or not _nodes.has(key) or not _nodes.has(key+d): return false
	var side := Vector3i(d.z,0,d.x)
	var lot := quarter(key,d+side)
	return lot!=null and lot==quarter(key,d-side)


func yard(bay: Vector2i) -> Lot: return _yards.get(bay)


func bears(corner: Vector2i) -> bool: return _bearings.has(corner)


func parts_in(bay: Vector2i) -> Array:
	var result := []
	for lot in lots: result.append_array(lot.pieces.get(bay,[]))
	return result
