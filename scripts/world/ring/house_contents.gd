extends "res://scripts/world/ring/furnishing_plan.gd"
## What stands in a small house. Its rooms have no aisle in the middle, so
## everything has its back to a side wall or to the stair. Rooms that are wider
## than usual get rows across the middle as well.
const House := preload("res://scripts/world/ring/house_plan.gd")
# The pieces that make the room come first.
const LIVING := [[TABLE,SOFA,SHELF],[SOFA,TABLE,LOCKER],[TABLE,LOCKER,SHELF]]
const SLEEPING := [[BED,LOCKER,SHELF],[BED,TABLE,SHELF],[BED,BED,LOCKER]]
const REAR := [[TABLE,SHELF,LOCKER],[LOCKER,SOFA],[SHELF,TABLE]]
const SHOP := [[KIOSK,SHELF,SHELF,SHELF],[SHELF,TABLE,SHELF,KIOSK],[SHELF,KIOSK,TABLE,SHELF]]
const STORE := [[SHELF,LOCKER,SHELF],[LOCKER,BENCH,SHELF],[SHELF,PALLET,TABLE]]
# The halls behind a gate, by use.
const HALLS := {
	City.WORKS:[[BENCH,RACK,PRESS,PALLET],[PRESS,BENCH,LOCKER,SPOOL],[RACK,PIPE_BANK,BENCH,PALLET]],
	City.WORKSHOP:[[BENCH,LOCKER,RACK,SPOOL],[BENCH,BENCH,LOCKER,PALLET],[RACK,BENCH,LOCKER,BENCH]],
	City.WAREHOUSE:[[RACK,RACK,PALLET,PALLET],[RACK,PALLET,LOCKER,RACK],[PALLET,RACK,RACK,SPOOL]],
}
const STORES := [LOCKER,SHELF,RACK] # Somebody can search these.
const ENOUGH := 4 # Of them in one room.
const REACH := 6.4 # Width that the walls alone can furnish.
const LANE := 1.15 # Between the rows.
const SHOULDER := 2.95 # From a wall to the first row, with a way past the deepest piece.


func _init(level: Plan, record: Plan.Space.History.Record, after: bool) -> void:
	_level = level
	if after: wear = decay(record)
	var shop := level.plot.site.kind==City.MARKET and level.index==0
	for i in level.rooms.size():
		var room := level.rooms[i]
		_begin(i,room.area.grow(-.1))
		_reserved.append_array(level.clear)
		# The leaves of the doors slide along the wall.
		if room.width>0.: _reserved.append(Rect2(room.door.x-room.width*.5-.16,room.area.position.y,room.width+.32,1.25))
		var sets: Array = SHOP if shop else (SLEEPING if level.index else LIVING)
		if i: sets = STORE if shop else REAR
		if level.hangar: sets = HALLS[level.plot.site.kind]
		if level.plain: for kind: int in sets[_rng.randi_range(0,2)]: _stand(kind)
		else: _furnish(sets)
		if after: _litter(room.kind)


# Somewhere along the walls, or not at all.
func _stand(kind: int) -> bool:
	var size: Vector3 = SIZES[kind]
	var room := _area.size.y-size.z
	if room<=0.: return false
	var stair := _level.floor_data.shaft
	var begin := _rng.randf()
	var side: int = SIDES[_rng.randi()%2]
	for turn in 2:
		var spots := [_area.position.x+size.x*.5] if side<0 else [_area.end.x-size.x*.5]
		if side>0 and stair.has_area() and _level.foot!=House.Foot.SIDE: spots.append(stair.position.x-.1-size.x*.5)
		for i in 10:
			var z := _area.position.y+room*fposmod(begin+i*.1,1.)+size.z*.5
			for x: float in spots:
				# In front of the stair it would shut off the corner behind it.
				if not _level.plain and x==spots[-1] and spots.size()>1 and z-size.z*.5<stair.position.y-.05: continue
				if _place(kind,Vector2(x,z),-side): return true
		side = -side
	return false


# Something to search first, as the rest may take all the room there is. Long
# and wide rooms get more than the usual handful.
func _furnish(sets: Array) -> void:
	var usual: Array = sets[_rng.randi_range(0,2)]
	for kind: int in usual.filter(func(kind): return kind in STORES)+[LOCKER,SHELF]: if _stores()==0: _stand(kind)
	var begun := items.size()>_start
	for kind: int in usual:
		if begun and items[_start].kind==kind: begun = false
		else: _stand(kind)
	if _area.size.x>REACH: _rows(sets[_rng.randi_range(0,2)])
	for turn in clampi(floori(_area.get_area()/26.),0,3):
		for kind: int in sets[_rng.randi_range(0,2)]:
			if not kind in STORES or _stores()<ENOUGH: _stand(kind)


func _stores() -> int:
	var count := 0
	for i in range(_start,items.size()): if items[i].kind in STORES: count += 1
	return count


# Back to back across the room, from one end to the other as far as the ways
# through the house allow.
func _rows(kinds: Array) -> void:
	var stair := _level.floor_data.shaft
	var from := _area.position.x+SHOULDER
	var to := (stair.position.x if stair.intersects(_area) and _level.foot!=House.Foot.SIDE else _area.end.x)-SHOULDER
	var x := from
	var row := 0
	while x<to:
		var kind: int = kinds[row%kinds.size()]
		var size: Vector3 = SIZES[kind]
		row += 1
		var pair := size.x*2.+.08
		if x+pair>to:
			pair = size.x
			if x+pair>to: break
		var placed := false
		var z := _area.position.y+LANE
		while z+size.z<=_area.end.y-LANE*.5:
			if kind in STORES and _stores()>=ENOUGH: break
			var some := _place(kind,Vector2(x+size.x*.5,z+size.z*.5),-1)
			if pair>size.x and not (kind in STORES and _stores()>=ENOUGH): some = _place(kind,Vector2(x+pair-size.x*.5,z+size.z*.5),1) or some
			placed = placed or some
			z += size.z+.1 if some else .3
			if some and row%2: z += .9
		x += pair+LANE if placed else .4
