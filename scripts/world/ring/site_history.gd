extends RefCounted
## An independent history over the city as built. Never mutate its parcels or networks.
const Plan := preload("res://scripts/world/ring/district_plan.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const City := preload("res://scripts/world/ring/city_blocks.gd")
const VERSION := 2
const PRESENT := 600
const DECAY := 300
const WAR := 306 # The raids.
const CHIP := .58 # Local spalling along an outer edge.
const WORN := .745 # Old enough to lose the skins of an open edge block.
var city: City
var built_roads: Net
var decks: Dictionary[Vector3i,Record] = {}
var fallen: Dictionary[Vector3i,bool] = {} # Includes the halo, for cross-border links.
const Damage := preload("res://scripts/world/ring/column_damage.gd")
var columns: Dictionary[Vector2i,Damage] = {}
var stumps := {} # Corners whose shaft broke.
const Strikes := preload("res://scripts/world/ring/war_strikes.gd")
var strikes: Strikes # Of the war, if it came here.
var holes := {} # Bombs that went through a deck, see war_strikes.gd.
var pits := {} # Those that only broke its upper skin.
var gutted := {} # Sites that burnt out, with what is left of them.
var cores: Dictionary[Vector2i,float] = {} # Elevation where one broke.
var rubble: Dictionary[Vector2i,int] = {} # Storeys lying on the terrain.
var networks: Dictionary[int,Net] = {}
var severed := PackedInt32Array()
var lost_sites := 0
var breaches := 0
var exposed := 0
var fracture_losses := 0
var _columns: Dictionary[Vector2i,Volume.Cell] = {}


class Surface:
	var depth := 0. # Approximate metres to sky via this or an adjacent bay.
	var light := 0.
	var rain := 0.
	var leak := 0.
	var wear := 0.
	var green := 0.


class Record:
	var built: int
	var retired: int
	var broken := 0
	var debris := 0
	var under := Vector2i.ZERO # Quarter that most of it fell on, if one did.
	var maintenance: float
	var stress: float
	var opening := 1 # EdgeTruss style left today.
	var core_supported := false
	var before := Surface.new()
	var after := Surface.new()
	var events: Array[Dictionary] = []

	func note(year: int, cause: String, result: String) -> void:
		events.append({"year":year,"cause":cause,"result":result})


func _init(blocks: City, original: Dictionary) -> void:
	city = blocks
	built_roads = original[Net.ROAD]
	var plan := city.plan
	var volume := plan.volume
	strikes = Strikes.over(volume.data,Vector2i(volume.x-Volume.HALF,volume.z-Volume.HALF)/Volume.BAY,Volume.SIDE)
	for k in range(-1,Volume.SIDE+1):
		for i in range(-1,Volume.SIDE+1):
			var cell := volume.surrounding_cell(i,k)
			_columns[Vector2i(i,k)] = cell
			_age_column(i,k,cell)
	city.viaducts.ways.fallen = fallen # A road is lost with the deck below it.
	city.viaducts.metro.fallen = fallen
	for corner in volume.posts:
		columns[corner] = Damage.new(volume,corner,fallen,strikes.blast(corner) if strikes else 0.)
		if columns[corner].grade==Damage.BROKEN: stumps[corner] = true
	if strikes:
		for corner in volume.cores: if strikes.broke(corner): _behead(volume.cores[corner])
		strikes.survey(self)
		gutted = strikes.gut(self)
	for p in plan.parcels:
		var record := decks[p]
		_exposure(p,record.before,DECAY)
		if record.broken:
			breaches += 1
			continue
		_exposure(p,record.after,PRESENT)
		if record.after.depth==0. and record.before.depth>0.: exposed += 1
		_weather(p,record)
	_columns.clear()
	for site in blocks.sites:
		if fallen.has(site.key): lost_sites += 1
	for kind in 4:
		var net: Net = original[kind]
		var current := Net.new(plan,kind,net,fallen)
		networks[kind] = current
		severed.append(net.edges.size()-current.edges.size())
	preload("res://scripts/world/ring/park_survey.gd").open(self)


# Evaluate columns independently, including one extra ring. A failed roof can
# overload the next surviving slab below it, even in a neighbouring preview.
func _age_column(i: int, k: int, cell: Volume.Cell) -> void:
	var plan := city.plan
	var volume := plan.volume
	var impact := 0
	var impact_year := 0
	# A continuous fault follows the same load path across several storeys.
	# Evaluate it in the halo too so cuts match when the window moves.
	var fault := absf(volume.district_field(i,0,k,853)-.5)
	var fracture := 1.-smoothstep(.012,.072,fault)
	for n in range(cell.floors.size()-1,-1,-1):
		var p := Vector3i(i,cell.floors[n],k)
		var lot := plan.parcels[p] if plan.parcels.has(p) else plan.rim[p]
		var age := volume.district_field(i,0,k,806)
		var neglect := volume.district_field(i,p.y,k,811)
		var strain := volume.district_field(i,p.y,k,817)
		# Defects follow casting campaigns of about a kilometre. A small local
		# share frays their borders without peppering a plate with single holes.
		var campaign := clampf((volume.district_field(i,p.y,k,831)-.5)*1.55+.5,0.,1.)
		var flaw := .74*campaign+.26*volume.sampler._corner((volume.x>>8)+i-(Volume.SIDE>>1),p.y,(volume.z>>8)+k-(Volume.SIDE>>1),Volume.PERIOD,829)
		var record := Record.new()
		decks[p] = record
		record.built = roundi(20.+145.*age+85.*n/maxi(1,lot.floors-1))
		record.maintenance = clampf(.20+.54*(1.-neglect)+.16*float(lot.core)-.32*cell.environment[5]*.01,0.,1.)
		record.retired = DECAY+roundi(155.*record.maintenance)
		record.note(record.built,"初建" if n==0 else "增建","樓板啟用")
		record.note(record.retired,"維護縮減","排水老化")
		var wet := lot.moisture*.01*(.18+.82*lot.light)
		# Service risers provide local support. A deep transfer girder
		# carries an additional share even on floors without roads.
		record.core_supported = volume.bearing_at(p)!=null
		var support := .55*float(lot.core)+.45*lot.links/4.
		if record.core_supported: support += .65*(1.-support)
		var stress := .19*cell.environment[5]*.01+.24*strain+.24*(1.-record.maintenance)
		stress += .14*wet+.12*(1.-support)+.09*(1.-record.built/260.)+.30*flaw
		stress += minf(.22,.14*impact)
		if cell.breached:
			stress = maxf(stress,.80+.12*flaw)
			record.note(record.retired,"區域斷裂","承托面缺損")
		# An automated works still repairs the deck it stands on.
		var tended := volume.factories.tends(p) or volume.trunks.carried(p)
		# Runways were laid on reinforced slabs and stayed in use the longest.
		if volume.factories.airport(p) and not tended: stress *= .88
		if tended: stress = .62*(1.-exp(-1.6*stress)) # Stays below any threshold for collapse.
		var prior := stress
		# Only floors bearing upper storeys accumulate this extra shear load.
		var overburden := mini(2,cell.floors.size()-1-n)*.5
		stress += .19*overburden*fracture*(1.-.66*support)*smoothstep(.3,.65,strain)*float(not tended)
		# Whatever the trunk line stands on was held up after the war.
		var struck := strikes!=null and not volume.trunks.carried(p)
		if struck: stress = maxf(stress,minf(.78,stress+strikes.shock(i,k)))
		struck = struck and strikes.brings_down(i,p.y,k,cell.floors.size()-1-n)
		if struck: stress = maxf(stress,.92)
		record.stress = stress
		# Tired slabs shed their skins and keep the frame.
		record.opening = lot.opening
		if stress>WORN and lot.opening!=Plan.Truss.FRAME: record.opening = Plan.Truss.TORN if lot.opening!=Plan.Truss.SKINS else Plan.Truss.FRAME
		if stress>.785:
			if prior<=.785 and not struck:
				if plan.parcels.has(p): fracture_losses += 1
				record.note(record.retired,"結構應力集中","連續斷裂")
			record.broken = maxi(impact_year,record.retired+roundi(30.+125.*(1.-flaw)))
			if struck: record.broken = WAR
			var cause := "戰時轟炸" if struck else "上層衝擊" if impact else ("滲水失修" if wet>.42 else "支撐劣化")
			record.note(record.broken,"區域斷裂" if cell.breached else cause,"樓板坍塌")
			fallen[p] = true
			impact_year = record.broken
			impact += 1
		else:
			if impact:
				record.debris = impact
				record.note(impact_year,"上層坍塌","落石堆積")
			impact = 0
			impact_year = 0
	# The lowest floors went all the way down to the terrain.
	if impact: rubble[Vector2i(i,k)] = impact


# Nothing rests on a core any more where the largest bomb went down beside it.
func _behead(post: Volume.Core) -> void:
	var top := post.stops.size()
	for y in post.stops:
		for key in post.seats: if key.y==y and not fallen.has(key): return
	var low := post.stops[mini(1,top-1)]
	var high := post.stops[mini(2,top-1)] if top>2 else low+Volume.UNDERSIDE+90
	cores[post.cell] = lerpf(low+20.,high-Volume.UNDERSIDE,.45)


func _roof(q: Vector2i, year: int) -> float:
	var cell := _columns[q]
	if cell.environment.is_empty(): return INF
	for n in range(cell.floors.size()-1,-1,-1):
		var y := cell.floors[n]
		var failure := decks[Vector3i(q.x,y,q.y)].broken
		if not failure or failure>year: return y
	return cell.terrain


func _exposure(p: Vector3i, s: Surface, year: int) -> void:
	var q := Vector2i(p.x,p.z)
	var cell := _columns[q]
	var lot := city.plan.parcels[p]
	var rain := lot.moisture*.01
	var depth := _roof(q,year)-p.y
	if depth<=0.:
		s.light = 1.
		s.rain = rain
		return
	var sides := 0
	for direction in Plan.CARDINAL:
		var roof := _roof(q+direction,year)
		if roof<=p.y: sides += 1
		depth = minf(depth,Volume.BAY+maxf(0.,roof-p.y))
	s.depth = depth
	var attenuation := exp(-depth/320.)
	s.light = minf(.88,attenuation*(.50+.42*sides))
	if s.light<.065: s.light = 0.
	s.rain = rain*attenuation*.27*sides
	# Seepage follows surviving slabs. Water may be present without sunlight.
	var covers := 0
	for y in cell.floors:
		if y<=p.y: continue
		var failure := decks[Vector3i(p.x,y,p.z)].broken
		if not failure or failure>year: covers += 1
	var upkeep := decks[p].maintenance if year>DECAY else 1.
	s.leak = rain*pow(.61,covers)*(.05+.74*(1.-upkeep))


func _weather(p: Vector3i, r: Record) -> void:
	var lot := city.plan.parcels[p]
	var s := r.after
	var liquid := minf(1.,s.rain+s.leak)
	var freeze := 1.-smoothstep(0.,15.,absf(lot.temperature))
	var years := float(PRESENT-r.retired)/(PRESENT-DECAY)
	# A newly opened shaft has had less time to weather than a permanent roof.
	var sun := s.light
	var water := liquid
	for y in _columns[Vector2i(p.x,p.z)].floors:
		if y<=p.y: continue
		var loss := decks[Vector3i(p.x,y,p.z)].broken
		if loss>r.retired:
			var fraction := float(loss-r.retired)/(PRESENT-r.retired)
			sun = minf(sun,lerpf(s.light,r.before.light,fraction))
			water = minf(water,lerpf(liquid,r.before.rain+r.before.leak,fraction))
	var material := 1.14 if lot.kind==Plan.INDUSTRY else .95
	s.wear = clampf(.09*r.stress+.07*r.debris+years*material*(.19*sun+water*(.74+.33*freeze)+.12*exp(-s.depth/260.)),0.,1.)
	# Local sediment retention determines where a roof can carry soil.
	var sediment := city.plan.volume.district_field(p.x,p.y,p.z,857)
	var soil := clampf(.06+.60*smoothstep(.23,.79,sediment)+.18*s.wear+.21*minf(1.,r.debris)+.35*float(lot.kind==Plan.NATURE),0.,1.)
	var warmth := 1.-smoothstep(10.,34.,absf(lot.temperature-16.))
	s.green = soil*warmth*smoothstep(.025,.66,sun)*smoothstep(.025,.55,water)*smoothstep(.12,.65,years)
	# Dust and rubble of the war hold more soil than paving that nobody broke.
	if strikes and strikes.open(self,p): s.green = maxf(s.green,.62*warmth*strikes.heat(p.x,p.z))
	if s.green>.08: r.note(PRESENT,"光照與水分","植被回歸")
	elif s.wear>.30: r.note(PRESENT,"乾濕循環","表面風化")
