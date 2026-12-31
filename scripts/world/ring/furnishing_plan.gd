extends "res://scripts/assets/furniture.gd"
## Plot-local metres. A fixture faces +X in its own frame, with its base at Y=0.
## No mesh, camera, streaming order or process-global randomness in this layout.
const Plan := preload("res://scripts/world/ring/interior_plan.gd")
const City := Plan.City
const Pools := preload("res://scripts/assets/asset_pools.gd")
var _pools: Pools = Pools.snapshot()
const AISLE := 1.9
const SIDES := [-1,1]

class Item:
	var kind: int
	var center: Vector2
	var facing: int
	var footprint: Rect2
	var room: int
	var variant: int
	var spot: Dictionary

var items: Array[Item] = []
var wear := 0.
var _level: Plan
var _rng := RandomNumberGenerator.new()
var _room := -1
var _area: Rect2
var _reserved: Array[Rect2] = []
var _start := 0


func _init(level: Plan, record: Plan.Space.History.Record, after: bool) -> void:
	_level = level
	if after: wear = decay(record)
	for i in level.rooms.size():
		var room := level.rooms[i]
		_begin(i,room.area.grow(-.23))
		var center := room.door.x
		_reserved.append(Rect2(center-AISLE*.5,_area.position.y,AISLE,_area.size.y))
		_reserved.append(Rect2(center-room.width*.5-.16,_area.position.y,room.width+.32,1.25))
		_fit_room(room)
		if after: _litter(room.kind)
	_service_bay(after)


static func decay(record: Plan.Space.History.Record) -> float:
	return clampf(.17+.45*(1.-record.maintenance)+.72*record.after.wear+.12*record.debris,0.,1.)


# Roll separately so changing a pickup cannot reshuffle neighbouring furniture.
func loose_supply(id: String) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([id,"loose"])
	var key: String = Pools.SUPPLY[_level.plot.site.kind].loose
	var kind := _pools.pick(key,rng)
	return "" if kind==Pools.NONE else Pools.Stock.KEYS[kind]


func _begin(number: int, area: Rect2) -> void:
	_room = number
	_area = area
	_start = items.size()
	_reserved.clear()
	_rng.seed = hash([_level.plot.id,_level.index,number])


func _place(kind: int, c: Vector2, facing: int) -> bool:
	var size: Vector3 = SIZES[kind]
	if size.y>_level.floor_data.clearance-.09: return false
	var span := Vector2(size.x,size.z)
	var r := Rect2(c-span*.5,span)
	if not _area.encloses(r): return false
	for blocked in _reserved:
		if r.intersects(blocked): return false
	for j in range(_start,items.size()):
		if r.grow(.065).intersects(items[j].footprint): return false
	var piece := Item.new()
	piece.kind = kind
	piece.center = c
	piece.facing = facing
	piece.footprint = r
	piece.room = _room
	piece.variant = _pools.pick("tint",_rng)
	items.append(piece)
	return true


func _fit_room(room: Plan.Room) -> void:
	var style := _rng.randi_range(0,2)
	var left: Array
	var right: Array
	var use := _level.plot.site.kind
	match use:
		City.MARKET:
			left = [KIOSK,SHELF,TABLE]
			right = [SHELF,SHELF,KIOSK]
		City.CIVIC:
			left = [SEATS,SEATS,TABLE]
			right = [TABLE,LOCKER,SHELF]
		City.WORKSHOP:
			left = [BENCH,SPOOL,BENCH]
			right = [RACK,BENCH,LOCKER]
		City.WAREHOUSE:
			left = [RACK,PALLET,RACK]
			right = [PALLET,RACK,PALLET]
		City.PLANT:
			left = [TRANSFORMER,BOARD,SPOOL]
			right = [BOARD,PIPE_BANK,BOARD]
		City.GREENHOUSE:
			left = [SHELF,SHELF,TANK]
			right = [PIPE_BANK,SHELF,SHELF]
		City.HOUSING:
			left = [[LOCKER,BED,SHELF],[SOFA,TABLE,SHELF],[SHELF,BED,LOCKER]][style]
			right = [[SHELF,TABLE,SOFA],[LOCKER,SHELF,SOFA],[LOCKER,TABLE,BED]][style]
		City.WORKS:
			left = [RACK,BENCH,PALLET] if style==1 else [PRESS,BENCH,PRESS]
			right = [BENCH,PRESS,RACK] if style==1 else [RACK,PALLET,BENCH]
		City.STATION:
			left = [SEATS,SEATS,SEATS]
			right = [TICKETS,KIOSK,SEATS] if style else [KIOSK,TICKETS,SEATS]
		City.PUMP:
			left = [PUMP,PUMP,TANK]
			right = [TANK,PIPE_BANK,PUMP] if style else [PIPE_BANK,TANK,TANK]
		City.SUBSTATION:
			left = [TRANSFORMER,BOARD,SPOOL]
			right = [BOARD,BOARD,TRANSFORMER] if style else [SPOOL,BOARD,BOARD]
	if _rng.randi()%2:
		var swap := left
		left = right
		right = swap
	var half := (_area.size.x-AISLE)*.5
	for k: int in SIDES:
		var line := left if k<0 else right
		var two := half>=4.94 and room.kind!=City.HOUSING
		var space := 2.46 if two else half
		_row(line,k,space,AISLE*.5,false)
		if two:
			var stock := [RACK,PALLET] if room.kind==City.WORKS else [BOARD,SPOOL]
			if room.kind==City.STATION: stock = [SEATS,SEATS]
			if room.kind==City.PUMP: stock = [PIPE_BANK,TANK]
			if _level.plot.site.low_rise(): stock = line
			_row(stock,k,half-3.56,AISLE*.5+3.56,true)
	# Narrow upper storeys get a shallow shelf rather than an empty room.
	if items.size()==_start:
		_place(SHELF,Vector2(_area.position.x+.29,_area.get_center().y),1)


func _row(types: Array, k: int, space: float, offset: float, outer: bool) -> void:
	var z := _area.position.y+_rng.randf_range(.22,.66)
	var slot := 0
	while z<_area.end.y:
		var placed := false
		for n in types.size():
			var kind: int = types[(slot+n)%types.size()]
			var size: Vector3 = SIZES[kind]
			if size.x>space-.04: continue
			var inset := minf(.53,(space-size.x)*.5)
			if outer or kind in [SHELF,LOCKER,BOARD,RACK,PIPE_BANK]: inset = space-size.x-.025
			var x := _area.get_center().x+k*(offset+size.x*.5+inset)
			var start := z
			if absf(x-_area.get_center().x)-size.x*.5<_reserved[1].size.x*.5:
				start = maxf(start,_reserved[1].end.y+.02)
			if not _place(kind,Vector2(x,start+size.z*.5),-k): continue
			placed = true
			z = start+size.z+(.25 if kind==BOARD else _rng.randf_range(.48,1.12))
			if slot%2==1: z += .85
			slot += 1
			break
		if not placed: break


func _litter(kind: int) -> void:
	# Independent stream: changing decay cannot move the original fixtures.
	_rng.seed = hash([_level.plot.id,_level.index,_room,"abandoned"])
	var pool := "domestic" if kind in [City.HOUSING,City.STATION] else "industrial"
	var count := clampi(ceili(_area.get_area()*(.009+.03*wear)),1,12)
	for i in count:
		for attempt in 9:
			var p := _area.position+_area.size*Vector2(_rng.randf(),_rng.randf())
			if _place(_pools.pick(pool,_rng),p,1 if _rng.randi()%2 else -1): break


func _service_bay(after: bool) -> void:
	var f := _level.floor_data
	var r := _level.local
	_begin(-1,Rect2(r.position+Vector2(.55,1.22),Vector2(r.size.x-1.1,_level.cross.position.y-r.position.y-1.62)))
	if not _area.has_area(): return
	for obstacle: Rect2 in [f.shaft,f.equipment,f.routes[2]]:
		var d := obstacle.position-_level.plot.entrance
		var a := _level.plot.across
		var b := _level.plot.direction
		_reserved.append(Rect2(d.dot(a),d.dot(b),obstacle.size.dot(a),obstacle.size.dot(b)).abs().grow(.95))
	for e: Plan.Vertical.Link in _level.climbs+_level.wells:
		var c := e.well.get_center()-_level.plot.entrance
		var span := Vector2(e.well.size.dot(_level.plot.across),e.well.size.dot(_level.plot.direction)).abs()
		var near := Vector2(c.dot(_level.plot.across),c.dot(_level.plot.direction))
		_reserved.append(Rect2(near-span*.5,span).grow(.8))
	var stock: Array = [[LOCKER,SHELF],[RACK,PALLET],[TICKETS,SEATS],[PIPE_BANK,PUMP],[BOARD,SPOOL]][f.kind]
	for k: int in SIDES:
		for j in mini(5,floori(_area.size.y/4.)):
			var x := _area.get_center().x+k*(_area.size.x*.5-1.15)
			_place(stock[j%2],Vector2(x,_area.end.y-2.-4.*j),-k)
	if after: _litter(f.kind)
