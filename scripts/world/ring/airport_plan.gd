extends RefCounted
## Sites of the runways. A large megastructure has at most one airport, on the
## highest deck with room for it. The decision reads the construction drawings
## and the seed only, so every window finds the same strip. Units are bays.
const Plate := preload("res://scripts/world/ring/plate_plan.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const PERIOD := Ring.LENGTH/Plate.BAY
const LENGTH := 12 # Street blocks along the runway.
const WIDTH := 2
const APPROACH := 3 # Bays kept low beyond both ends,
const BESIDE := 1 # and along the sides.
const CEILING := 45 # Tallest building there, in metres.
const CHANNEL := 700 # Random stream of the structure.


class Strip:
	var spot: Vector2i # Low bay, relative to the anchor of its structure.
	var blocks: Vector2i
	var y: int
	var id: int

	# Bays touched, including the ones that only carry a surrounding street.
	func bays() -> Rect2i: return Rect2i(spot,blocks+Vector2i.ONE)

	# No tall building and no higher deck inside.
	func airspace() -> Rect2i:
		var margin := Vector2i(APPROACH,BESIDE) if blocks.x>blocks.y else Vector2i(BESIDE,APPROACH)
		return Rect2i(bays().position-margin,bays().size+margin*2)


# The airport of one structure, or null. Decided once and kept with its plan.
static func of(plan: Plate.Structure,region) -> Strip:
	if plan.scale<Plate.LARGE: return null
	if not plan.airport_known:
		plan.airport = _choose(plan,region)
		plan.airport_known = true
	return plan.airport


# Strips with airspace over an area of global bays, as pairs of strip and the
# global position of its anchor beside that area.
static func near(region,area: Rect2i) -> Array:
	var found := []
	for plan in structures(region,area.grow(APPROACH)):
		var strip := of(plan,region)
		if not strip: continue
		var anchor := Vector2i(area.position.x+_signed(plan.anchor.x-area.position.x),plan.anchor.y)
		var air := strip.airspace()
		if Rect2i(air.position+anchor,air.size).intersects(area): found.append([strip,anchor])
	return found


# Everything drawn over an area of global bays, in a fixed order.
static func structures(region,area: Rect2i) -> Array[Plate.Structure]:
	var found: Array[Plate.Structure] = []
	var seen := {}
	for k in range(area.position.y>>3,((area.end.y-1)>>3)+1):
		for i in range(area.position.x>>3,((area.end.x-1)>>3)+1):
			for entry in region.block(_signed(i<<3),k<<3):
				if not seen.has(entry.plan): found.append(entry.plan)
				seen[entry.plan] = true
	return found


static func _signed(i: int) -> int: return posmod(i+(PERIOD>>1),PERIOD)-(PERIOD>>1)


static func _choose(plan: Plate.Structure,region) -> Strip:
	if plan.scale==Plate.LARGE and plan._roll(CHANNEL)>.7: return null
	for n in range(plan.storeys.size()-1,-1,-1):
		var storey := plan.storeys[n]
		var spots := _spots(plan,storey)
		# A runway that ends at the edge of its deck is seen from afar.
		for edge in [true,false]:
			for spot: Array in spots:
				var strip: Strip = spot[1]
				if edge!=_at_edge(storey,strip) or not _whole(storey,strip.bays()): continue
				if _open_sky(plan,storey,strip,region): return strip
	return null


# Columns of cores stand on every fourth survey line. The strip lies between.
static func _spots(plan: Plate.Structure,storey: Plate.Storey) -> Array:
	var result := []
	for upright: bool in [false,true]:
		var blocks := Vector2i(WIDTH,LENGTH) if upright else Vector2i(LENGTH,WIDTH)
		var last := storey.bounds.end-blocks-Vector2i.ONE
		for k in range(storey.bounds.position.y,last.y+1):
			var line := posmod(plan.anchor.y+k,4)
			if not upright and line<2: continue
			for i in range(storey.bounds.position.x,last.x+1):
				if upright and posmod(plan.anchor.x+i,4)!=3: continue
				var strip := Strip.new()
				strip.spot = Vector2i(i,k)
				strip.blocks = blocks
				strip.y = storey.y
				strip.id = hash(Vector4i(plan.id,i,k,int(upright)))
				result.append([strip.id,strip])
	result.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0])
	return result


static func _at_edge(storey: Plate.Storey,strip: Strip) -> bool:
	var r := strip.bays()
	var along := Vector2(2,0) if strip.blocks.x>strip.blocks.y else Vector2(0,2)
	var middle := Vector2(r.position)+Vector2(r.size)*.5
	var half := Vector2(r.size)*.5*along.normalized()
	return not storey.contains(middle-half-along) or not storey.contains(middle+half+along)


static func _whole(storey: Plate.Storey,r: Rect2i) -> bool:
	return storey.contains(Vector2(r.position)+Vector2(r.size)*.5) and not _cut(storey,r)


# Does any drawn edge pass through the inside of the rectangle?
static func _cut(storey: Plate.Storey,r: Rect2i) -> bool:
	var low := Vector2(r.position)
	var high := Vector2(r.end)
	for loop in storey.loops:
		var a := loop[-1]
		for b in loop:
			if maxf(a.x,b.x)>low.x and minf(a.x,b.x)<high.x and maxf(a.y,b.y)>low.y and minf(a.y,b.y)<high.y:
				var d := b-a
				var least := INF
				var most := -INF
				for c: Vector2 in [low,high,Vector2(low.x,high.y),Vector2(high.x,low.y)]:
					var side := d.cross(c-a)
					least = minf(least,side)
					most = maxf(most,side)
				if least<0. and most>0.: return true
			a = b
	return false


static func _open_sky(plan: Plate.Structure,storey: Plate.Storey,strip: Strip,region) -> bool:
	var air := strip.airspace()
	var world := Rect2i(air.position+plan.anchor,air.size)
	if absi(world.position.y*Plate.BAY)>Ring.HALF-2048 or absi(world.end.y*Plate.BAY)>Ring.HALF-2048: return false
	# Clear of the dividing walls.
	for i in [world.position.x,world.end.x]:
		if absi(Ring.wall_offset(Ring.along(i*Plate.BAY)))<2048+LENGTH*Plate.BAY: return false
	var seen := {}
	for k in range(world.position.y>>3,((world.end.y-1)>>3)+1):
		for i in range(world.position.x>>3,((world.end.x-1)>>3)+1):
			for entry in region.block(_signed(i<<3),k<<3):
				var other: Plate.Structure = entry.plan
				if seen.has(other): continue
				seen[other] = true
				var area := Rect2i(Vector2i(_signed(world.position.x-other.anchor.x),world.position.y-other.anchor.y),world.size)
				for s in other.storeys:
					if s.y>storey.y and (_cut(s,area) or s.contains(Vector2(area.position)+Vector2(area.size)*.5)): return false
	return true
