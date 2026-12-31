extends RefCounted
## L2 planning data. One designation per supported deck or exposed land cell.
## All decisions use world-anchored fields and finite neighbourhoods.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Truss := preload("res://scripts/world/ring/edge_truss.gd")
const SIDE := Volume.SIDE
const BAY := Volume.BAY
const CARDINAL := [Vector2i.RIGHT,Vector2i.DOWN,Vector2i.LEFT,Vector2i.UP]
enum { HOME, INDUSTRY, HUB, NATURE, RESERVE }
# The first five use IDs also identify the original infrastructure classes.
const TRADE := 5
const CIVIC := 6
const LIGHT := 7
const LOGISTICS := 8
const UTILITY := 9
const FARM := 10
const USES := 11
# How much of a deck was left open to its trusses: a block on the edge, most
# of a cut bay, or the whole bay between its bearings.
enum Frame { BLOCK, PART, WHOLE }
var volume: Volume
var parcels: Dictionary[Vector3i,Parcel] = {}
var rim: Dictionary[Vector3i,Parcel] = {}
var land: Dictionary[Vector2i,Parcel] = {}
var counts := PackedInt32Array([0,0,0,0,0])
var use_counts := PackedInt32Array()
var _cells: Dictionary[Vector2i,Volume.Cell] = {}
var _candidates: Dictionary[Vector2i,Parcel] = {}


class Parcel:
	var kind := RESERVE
	var primary := RESERVE
	# Top three planning shares, in descending order. Only the first use
	# contributes to map counts. Secondary uses do not create extra decks.
	var uses := PackedByteArray()
	var shares := PackedByteArray()
	var jobs := 0.
	var residents := 0.
	var transfer := 0.
	var automatic := false
	var y: float
	var temperature: float
	var moisture: float
	var light: float
	var links := 0
	var floors := 0
	var core := false
	var rank := -1.
	var reason := ""
	var opening := 1 # EdgeTruss style as built, where the plate leaves room.
	var frame := Frame.BLOCK

	func designate(use: int) -> void:
		primary = use
		uses = PackedByteArray([use])
		shares = PackedByteArray([100])


func _init(site: Volume) -> void:
	volume = site
	# Keep one ring of fully classified lots for shared infrastructure ports.
	# Two more rings are needed for competing hubs and their neighbours.
	for k in range(-3,SIDE+3):
		for i in range(-3,SIDE+3):
			_cells[Vector2i(i,k)] = volume.surrounding_cell(i,k)
	for k in range(-2,SIDE+2):
		for i in range(-2,SIDE+2):
			_plan_column(Vector2i(i,k))
	for p in _candidates:
		if not _inside(p,1): continue
		var candidate := _candidates[p]
		if _wins(p,candidate.rank):
			candidate.kind = HUB
			candidate.reason = "核心筒交會"
	use_counts.resize(USES)
	for key in parcels:
		var lot := parcels[key]
		_allocate(key,lot)
		use_counts[lot.primary] += 1
	for key in volume.atria:
		parcels[key].reason += " · 保留中庭"
	for parcel in parcels.values(): counts[parcel.kind] += 1
	counts[NATURE] += land.size()
	use_counts[NATURE] += land.size()
	_cells.clear()
	_candidates.clear()


func _inside(p: Vector2i, margin := 0) -> bool:
	return p.x>=-margin and p.y>=-margin and p.x<SIDE+margin and p.y<SIDE+margin


func _wins(p: Vector2i, rank: float) -> bool:
	for dk in range(-1,2):
		for di in range(-1,2):
			var q := p+Vector2i(di,dk)
			if not _candidates.has(q): continue
			var score := _candidates[q].rank
			if score>rank or (score==rank and q<p): return false
	return true


func _plan_column(p: Vector2i) -> void:
	var cell := _cells[p]
	if cell.environment.is_empty(): return
	if cell.floors.is_empty():
		# Shaft bottoms remain open. No zoning of the water column or the air above.
		if cell.terrain>0. and _inside(p):
			var ground := Parcel.new()
			ground.y = cell.terrain
			ground.kind = NATURE
			ground.designate(NATURE)
			ground.light = 1.
			ground.temperature = cell.environment[1]
			ground.moisture = cell.environment[2]
			ground.reason = "井底露地" if cell.shaft else "未開發地表"
			land[p] = ground
		return
	var core := false
	for corner in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		if volume.has_riser(p.x+corner.x,p.y+corner.y): core = true
	for index in cell.floors.size():
		var y := cell.floors[index]
		var lot := Parcel.new()
		lot.y = y
		lot.core = core
		lot.floors = cell.floors.size()
		var open_sides := 0
		for direction in CARDINAL:
			if volume.crosses_wall(p.x,p.x+direction.x): continue
			var adjacent := _cells[p+direction]
			if adjacent.environment.is_empty(): continue
			if adjacent.floors.has(y): lot.links += 1
			if adjacent.floors.is_empty() or adjacent.floors[-1]<y: open_sides += 1
		var overhead := lot.floors-index-1
		lot.light = 1. if overhead==0 else clampf(.22*open_sides+.32/overhead,0.,.9)
		lot.temperature = cell.environment[1]-.0055*(y-cell.terrain)
		lot.moisture = cell.environment[2]
		var whole := not cell.shapes.has(y)
		if core and whole and lot.links>=3 and lot.floors>=3:
			var vertical := index>0 and overhead>0
			lot.rank = lot.links+.15*lot.floors+(.55 if vertical else 0.)+volume.district_field(p.x,y,p.y,511)
			if not _candidates.has(p) or lot.rank>_candidates[p].rank:
				_candidates[p] = lot
		if _inside(p,1):
			# Slivers along a macro edge carry beams and service walks only.
			if whole: _designate(lot,p,cell,index)
			else: lot.reason = "樓板外緣"
			if volume.factories.holds(Vector3i(p.x,y,p.y)):
				lot.kind = INDUSTRY
				lot.automatic = true
				lot.jobs = 1.
				lot.residents = 0.
				lot.reason = "受電變電站" if volume.factories.station(Vector3i(p.x,y,p.y)) else ("自律工廠" if volume.factories.tends(Vector3i(p.x,y,p.y)) else "機場")
				_candidates.erase(p)
			var choice := volume.sampler._corner((volume.x>>8)-(SIDE>>1)+p.x,y,(volume.z>>8)-(SIDE>>1)+p.y,Volume.PERIOD,977)
			lot.opening = Truss.ROOFED if choice<.42 else (Truss.SKINS if choice<.76 else Truss.GRATED)
			_frame(lot,p,y)
			var dest := parcels if _inside(p) else rim
			dest[Vector3i(p.x,y,p.y)] = lot


# Open bays come in groups of up to two by two, so their frames join up. Only
# bays without streets qualify. The rest of the green belt stays planted.
func _frame(lot: Parcel, p: Vector2i, y: int) -> void:
	if lot.kind not in [NATURE,RESERVE]: return
	var i := (volume.x>>8)-(SIDE>>1)+p.x
	var k := (volume.z>>8)-(SIDE>>1)+p.y
	var group := volume.sampler._corner(i>>1,y,k>>1,Volume.PERIOD>>1,983)
	if lot.kind==RESERVE:
		if group<.62: lot.frame = Frame.PART
		return
	if group>.66: return
	lot.frame = Frame.WHOLE
	# A complete skin would hide the frame from every side.
	var choice := volume.sampler._corner(i,y,k,Volume.PERIOD,991)
	lot.opening = Truss.FRAME if choice<.38 else (Truss.GRATED if choice<.68 else (Truss.TORN if choice<.84 else Truss.ROOFED))


# Side of a whole open bay that faces the other half of its pair.
func frame_side(p: Vector3i) -> int:
	var i := (volume.x>>8)-(SIDE>>1)+p.x
	var k := (volume.z>>8)-(SIDE>>1)+p.z
	if volume.sampler._corner(i>>1,p.y,k>>1,Volume.PERIOD>>1,997)<.5: return 3 if i&1 else 1
	return 0 if k&1 else 2


func _designate(lot: Parcel, p: Vector2i, cell: Volume.Cell, index: int) -> void:
	# Regional fields span four bays horizontally. Climate modulates suitability;
	# a high-scoring region still cannot use isolated or unlit decks as housing.
	var y := cell.floors[index]
	var water := smoothstep(8.,65.,lot.moisture)
	var comfort := 1.-smoothstep(6.,35.,absf(lot.temperature-17.))
	var demand := cell.environment[4]*.01
	var park := volume.district_field(p.x,0,p.y,607)
	if lot.light>=.75 and (lot.links<=1 or park+.26*water+.18*(1.-demand)>.90):
		lot.kind = NATURE
		lot.reason = "露天綠帶" if water>.35 else "開放荒地"
		return
	if lot.links==0 or (lot.links==1 and not lot.core):
		lot.reason = "連通不足"
		return
	var district := volume.district_field(p.x,y,p.y,701)
	var housing := .54*lot.light+.23*comfort+.17*water+.16*demand+.42*district
	var industry := .26*(1.-lot.light)+.16*lot.links/4.+.18*(1.-float(index)/lot.floors)+.39*(1.-district)+.11
	lot.residents = smoothstep(-.22,.42,housing-industry) if lot.light>=.28 else 0.
	lot.jobs = clampf(.78*industry+.22*demand,.0,1.)*(1.-.8*lot.residents)
	if lot.light>=.28 and housing>industry:
		lot.kind = HOME
		lot.reason = "外層採光" if lot.light==1. else "側向採光"
	else:
		lot.kind = INDUSTRY
		lot.reason = "深層廠區" if lot.light<.4 else "連片生產平台"


# Only read the immutable first pass here, including the one-bay halo.
# X/Y/Z carry production, residential demand and transfer access.
func _supply(lot: Parcel) -> Vector3:
	if not lot or lot.kind in [RESERVE,NATURE]: return Vector3.ZERO
	return Vector3(lot.jobs,lot.residents,float(lot.kind==HUB))


func _allocate(key: Vector3i, lot: Parcel) -> void:
	if lot.kind in [NATURE,RESERVE] or lot.automatic:
		lot.designate(lot.kind)
		return
	var cell := volume.cell_at(key.x,key.z)
	var index := cell.floors.find(key.y)
	var supply := _supply(lot)*2.
	var weight := 2.
	for d in Volume.SIDES:
		var q: Vector3i = key+d
		if volume.crosses_wall(key.x,q.x) or volume.factories.closes(key,d): continue
		var neighbour := _supply(parcels.get(q,rim.get(q)))
		if neighbour==Vector3.ZERO: continue
		supply += neighbour
		weight += 1.
	# A lift/riser is needed to count jobs directly above or below.
	if lot.core:
		for j in [index-1,index+1]:
			if j<0 or j>=cell.floors.size(): continue
			var adjacent := _supply(parcels[Vector3i(key.x,cell.floors[j],key.z)])
			if adjacent==Vector3.ZERO: continue
			supply += adjacent*.65
			weight += .65
	var jobs := supply.x/weight
	var homes := supply.y/weight
	lot.transfer = minf(1.,supply.z)
	var access := .15*lot.links+.14*float(lot.core)+.26*lot.transfer
	var depth := 1.-lot.light
	var field := volume.district_field(key.x,key.y,key.z,1193)
	var scores := PackedFloat32Array()
	scores.resize(USES)
	if lot.kind==HUB:
		scores[HUB] = 1.75
		scores[TRADE] = .2+homes
		scores[LOGISTICS] = .2+jobs
	else:
		# Housing and jobs create demand for services. Freight competes for
		# well-connected industrial fronts, workshops for mixed edges.
		var contact := minf(jobs,homes)*2.
		if lot.light>=.28:
			scores[HOME] = .67*lot.residents+.41*homes+.22*jobs+.12*lot.light
			scores[TRADE] = (.32+homes)*(.84*access+.36*lot.transfer+.39*field)
			scores[CIVIC] = homes*(.48+.38*access+.82*(1.-field))
			var irrigation := smoothstep(15.,70.,lot.moisture)
			scores[FARM] = irrigation*lot.light*(.6+.93*field+.24*(1.-access))
		scores[INDUSTRY] = .76*lot.jobs+.47*jobs+.16*depth
		scores[LIGHT] = .28*jobs+.17*lot.jobs+contact*1.08
		scores[LOGISTICS] = jobs*(.28+.68*access+.64*lot.transfer+.32*field)
		if lot.core:
			scores[UTILITY] = (.34+.45*depth+.49*(1.-field))*(.32+jobs)
	_mix(lot,scores)
	match lot.primary:
		HOME: lot.reason = "外層採光" if lot.light==1. else "側向採光"
		INDUSTRY: lot.reason = "深層廠區" if lot.light<.4 else "連片生產平台"
		TRADE: lot.reason = "轉乘人流" if lot.transfer>0. else "沿街客源"
		CIVIC: lot.reason = "住宅服務需求"
		LIGHT: lot.reason = "住工交界"
		LOGISTICS: lot.reason = "生產與轉運"
		UTILITY: lot.reason = "豎井與工業負荷"
		FARM: lot.reason = "水源與採光"


func _mix(lot: Parcel, scores: PackedFloat32Array) -> void:
	# Keep the leading uses. A power curve leaves a clear centre in the
	# interior of a district while preserving ties on its boundary.
	var total := 0.
	var weights := PackedFloat32Array()
	for i in 3:
		var use := 0
		for j in range(1,USES):
			if scores[j]>scores[use]: use = j
		if scores[use]<=0.: break
		lot.uses.append(use)
		var w := pow(scores[use],4.)
		total += w
		weights.append(w)
		scores[use] = 0.
	lot.primary = lot.uses[0]
	lot.shares.append(100)
	for i in range(1,weights.size()):
		var percent := floori(100.*weights[i]/total)
		if percent==0:
			lot.uses.resize(i)
			break
		lot.shares.append(percent)
		lot.shares[0] -= percent


func on_deck(box: AABB) -> Parcel:
	return parcels[Vector3i(roundi(box.position.x/BAY),roundi(box.end.y),roundi(box.position.z/BAY))]
