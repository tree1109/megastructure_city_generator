extends RefCounted
## Positions use the same plate-local metres as the interior collider batch.
## Plot IDs already contain world seed, global bay, elevation and quadrant.
const F := preload("res://scripts/world/ring/furnishing_plan.gd")
const Plan := F.Plan
const City := F.City
# Furnishings that are more than a mere box.
const EQUIPMENT: Array[int] = [F.BED,F.SOFA,F.TABLE,F.LOCKER,F.SHELF,F.PRESS,F.BENCH,F.RACK,F.PALLET,F.SEATS,F.TICKETS,
	F.KIOSK,F.PUMP,F.TANK,F.PIPE_BANK,F.TRANSFORMER,F.BOARD,F.SPOOL]
const STORAGE := {F.LOCKER:"置物櫃",F.SHELF:"收納架",F.RACK:"零件貨架"}
const CRATE := Vector3(.56,.72,.64)
const BOTTLE := Vector3(.19,.36,.19)
const METAL := Vector3(.24,.13,.38)
# The near end of the dining counter is clear of the book, mug and chairs.
const COOKER := Vector3(.385,.31,.505)
const COOKER_BASE := Vector3(-.13,.7875,-.55)
# Outer sizes of the supply models. Items missing here never lie about.
const LOOSE := {"water":BOTTLE,"raw":Vector3(.19,.28,.19),"iron":METAL,"can":Vector3(.09,.11,.09),"wood":Vector3(.2,.17,.5),
	"fiber":Vector3(.14,.15,.44),"charcoal":Vector3(.09,.09,.27),"potato":Vector3(.11,.09,.14),
	"cracker":Vector3(.105,.042,.15),"fruit":Vector3(.104,.036,.136),"motor":Vector3(.18,.168,.24),
	"reel":Vector3(.28,.19,.28),"rope":Vector3(.21,.08,.21)}


static func append(spots: Array, plan: Plan, contents: F, frame: Transform3D) -> void:
	var base := "%s/%d/"%[plan.plot.id,plan.index]
	# Room kind encodes the circulation layout (e.g. a market uses station
	# corridors). Only the original site tells us what was stored here.
	var use := plan.plot.site.kind
	var rooms := {}
	var service := 0
	for piece in contents.items:
		if piece.room<0:
			if piece.kind in EQUIPMENT:
				_equipment(spots,base+"service/"+str(service),piece,use,frame)
				service += 1
			continue
		if not rooms.has(piece.room): rooms[piece.room] = []
		rooms[piece.room].append(piece)
	for number in plan.rooms.size():
		var room := plan.rooms[number]
		var id := base+str(number)
		var tall := door_height(room,plan.floor_data.clearance)
		if room.width>0.:
			var center := Vector3(room.door.x,tall*.5,room.door.y)
			var door_size := Vector3(room.width,tall,.105)
			spots.append(_point(id,"door","滑門",use,frame.translated_local(center),door_size))
		var pieces: Array = rooms.get(number,[])
		var containers := 0
		var fittings := 0
		var add_cooker := use in [City.HOUSING,City.MARKET] and posmod(hash(id+"/cooker"),3)==0
		for piece: F.Item in pieces:
			if add_cooker and piece.kind==F.TABLE:
				var counter := _pose(frame,piece.center,0.,piece.facing)
				var hob := counter.translated_local(COOKER_BASE+Vector3.UP*COOKER.y*.5)
				spots.append(_point(id,"cooker","炊事爐",use,hob,COOKER))
				add_cooker = false
				continue # The cooker and its supporting counter stay together.
			if not STORAGE.has(piece.kind):
				if piece.kind in EQUIPMENT:
					_equipment(spots,id+"/"+str(fittings),piece,use,frame)
					fittings += 1
				continue
			var size: Vector3 = F.SIZES[piece.kind]
			var pose := _pose(frame,piece.center,size.y*.5,piece.facing)
			var key := "%s/%d"%[id,containers]
			var store := _point(key,"cabinet",STORAGE[piece.kind],use,pose,size)
			store.furniture = piece.kind
			piece.spot = store
			spots.append(store)
			containers += 1
		# A small supply box can hold the loose item on its lid. Elsewhere
		# use a clear patch of floor, never the invisible top of a shelf collider.
		var item := contents.loose_supply(id)
		var size: Vector3 = LOOSE.get(item,METAL)
		var needs := CRATE if containers==0 else size
		var p := _available(room,pieces,needs) if plan.clear.is_empty() else _beside(room,pieces,needs,plan.clear)
		var bottom := 0.
		if p!=Vector2.INF and containers==0:
			var pose := _pose(frame,p,CRATE.y*.5,signf(room.door.x-p.x))
			var box := _point(id,"cabinet","補給箱",use,pose,CRATE)
			box.crate = true
			spots.append(box)
			bottom = CRATE.y
		elif p==Vector2.INF:
			continue
		if item=="": continue
		var pose := _pose(frame,p,bottom+size.y*.5,1.)
		var small := _point(id,"loose",F.Pools.Stock.DEFINITIONS[item].title,use,pose,size)
		small.item = item
		spots.append(small)


static func _equipment(spots: Array, key: String, piece: F.Item, use: int, frame: Transform3D) -> void:
	var size: Vector3 = F.SIZES[piece.kind]
	var pose := _pose(frame,piece.center,size.y*.5,piece.facing)
	piece.spot = _point(key,"equipment",F.NAMES[piece.kind],use,pose,size)
	piece.spot.furniture = piece.kind
	spots.append(piece.spot)


static func door_height(room: Plan.Room, clearance: float) -> float:
	if room.tall>0.: return room.tall
	return minf(clearance-.3,2.48 if room.kind==City.HOUSING else 3.35)


static func _point(id: String, kind: String, title: String, zone: int, pose: Transform3D, size: Vector3) -> Dictionary:
	return {"id":id+"/"+kind,"kind":kind,"title":title,"zone":zone,"pose":pose,"size":size,"item":""}


static func _pose(frame: Transform3D, point: Vector2, y: float, facing: float) -> Transform3D:
	return frame*Transform3D(Basis(Vector3.UP,PI if facing<0. else 0.),Vector3(point.x,y,point.y))


static func _available(room: Plan.Room, pieces: Array, size: Vector3) -> Vector2:
	# Search outwards from the doorway on either side of the central aisle.
	# Leave room for the wall, jambs and a traveller approaching from the hall.
	var extent := Vector2(size.x,size.z)
	var low := room.area.position.y+.23+extent.y*.5
	var high := room.area.end.y-.23-extent.y*.5
	var away := F.AISLE*.5+extent.x*.5+.04
	for step in maxi(0,1+floori((high-low)/.32)):
		var z := low+.32*step
		var gap := maxf(away,room.width*.5+.17+extent.x*.5) if z-low<1.25 else away
		if gap+extent.x*.5+.18>room.area.size.x*.5: continue
		for k: int in F.SIDES:
			var p := Vector2(room.door.x+k*gap,z)
			var area := Rect2(p-extent*.5,extent).grow(.06)
			var blocked := false
			for piece: F.Item in pieces:
				if piece.footprint.intersects(area):
					blocked = true
					break
			if not blocked: return p
	return Vector2.INF


# In the small rooms of a house: along one of the side walls.
static func _beside(room: Plan.Room, pieces: Array, size: Vector3, clear: Array[Rect2]) -> Vector2:
	var extent := Vector2(size.x,size.z)
	var inner := room.area.grow(-.12)
	for step in maxi(0,1+floori((inner.size.y-extent.y)/.32)):
		for x: float in [inner.position.x,inner.end.x-extent.x]:
			var area := Rect2(Vector2(x,inner.position.y+.32*step),extent)
			var free := inner.encloses(area)
			for r in clear: free = free and not r.intersects(area)
			for piece: F.Item in pieces: free = free and not piece.footprint.intersects(area.grow(.06))
			if free: return area.get_center()
	return Vector2.INF
