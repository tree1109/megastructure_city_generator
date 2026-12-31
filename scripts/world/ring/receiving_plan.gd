extends RefCounted
## Sites of the receiving substations. The trunk line from the ancient station
## in the ring wall ends at one of them on every large megastructure. It stands
## on the lowest terrace with open sky, close to the edge where the line comes
## in and across a street from a main column, which takes the cables on. Only
## the drawings and the seed decide, as for an airport. Units are bays.
const Runways := preload("res://scripts/world/ring/airport_plan.gd")
const Plate := Runways.Plate
const Ring := Runways.Ring
const BLOCKS := 2 # Street blocks along each side.
const REACH := 6 # Longest way to the edge that still counts as beside it.
const CHANNEL := 720 # Random stream of the structure.
enum { LIVE, FAULT, DARK } # In service, broken here, or nothing arrives.


class Site extends Runways.Strip:
	var north: bool # The line comes in over the side of low Z.
	var core: Vector2i # Corner of the column that takes the cables.
	var state: int

	# Masts stand here, so nothing passes over them.
	func airspace() -> Rect2i: return bays()


# The station of one structure, or null. Decided once and kept with its plan.
static func of(plan: Plate.Structure,region) -> Site:
	if plan.scale<Plate.LARGE: return null
	if not plan.receiving_known:
		plan.engineer(region.world)
		plan.receiving = _choose(plan,region)
		plan.receiving_known = true
	return plan.receiving


# Stations on an area of global bays, as pairs of site and the global position
# of its anchor beside that area. Of two that overlap the lower number stays.
static func near(region,area: Rect2i) -> Array:
	var found := []
	for plan in Runways.structures(region,area.grow(BLOCKS+1)):
		var site := of(plan,region)
		if not site: continue
		var anchor := Vector2i(area.position.x+Runways._signed(plan.anchor.x-area.position.x),plan.anchor.y)
		found.append([site,anchor])
	return found.filter(func(a: Array) -> bool:
		var r := _placed(a)
		if not r.intersects(area): return false
		return not found.any(func(b: Array) -> bool: return b[0].y==a[0].y and b[0].id<a[0].id and _placed(b).intersects(r)))


# Pairs of a structure over an area and the site that feeds it. Structures whose
# stations would overlap share the one that was built.
static func feeding(region,area: Rect2i) -> Array:
	var found := []
	for plan in Runways.structures(region,area):
		var own := of(plan,region)
		if not own: continue
		var r := Rect2i(own.spot+plan.anchor,own.bays().size)
		for other in Runways.structures(region,r):
			var rival := of(other,region)
			if not rival or rival.y!=own.y or rival.id>=own.id: continue
			var at := Vector2i(r.position.x+Runways._signed(other.anchor.x-r.position.x),other.anchor.y)
			if _placed([rival,at]).intersects(r): own = rival
		found.append([plan,own,Vector2i(area.position.x+Runways._signed(plan.anchor.x-area.position.x),plan.anchor.y)])
	return found


static func _placed(found: Array) -> Rect2i:
	var r: Rect2i = found[0].bays()
	return Rect2i(r.position+found[1],r.size)


static func _choose(plan: Plate.Structure,region) -> Site:
	for storey in plan.storeys:
		var sites := _spots(plan,storey)
		for site: Array in sites:
			if _free(plan,storey,site[2],region): return site[2]
	return null


# Columns stand on every fourth survey line, staggered by two. A station lies
# between two of these lines, against one of them.
static func _spots(plan: Plate.Structure,storey: Plate.Storey) -> Array:
	var result := []
	var last := storey.bounds.end-Vector2i.ONE*(BLOCKS+1)
	for k in range(storey.bounds.position.y,last.y+1):
		var line := posmod(plan.anchor.y+k,4)
		if line<2: continue
		var row := k if line==2 else k+BLOCKS+1
		var phase := 2+(((plan.anchor.y+row)>>2)&1)
		for i in range(storey.bounds.position.x,last.x+1):
			var middle := Vector2(i,k)+Vector2.ONE*(BLOCKS+1)*.5
			if not storey.contains(middle): continue
			var out := 1. if line==2 else -1.
			var away := 0
			while away<=REACH and storey.contains(middle+Vector2(0,out*((BLOCKS+1)*.5+.5+away))): away += 1
			if away>REACH: continue
			var site := Site.new()
			site.spot = Vector2i(i,k)
			site.blocks = Vector2i.ONE*BLOCKS
			site.y = storey.y
			site.id = hash(Vector4i(plan.id,i,k,CHANNEL))
			site.north = line==3
			site.core = Vector2i(i+posmod(phase-plan.anchor.x-i,4),row)
			var roll := (hash(Vector2i(site.id,CHANNEL)) & 65535)/65536.
			site.state = LIVE if roll<.4 else (FAULT if roll<.8 else DARK)
			var cost := away+absi(site.core.x*2-i*2-BLOCKS-1)
			result.append([cost,site.id,site])
	result.sort_custom(func(a: Array,b: Array) -> bool: return a[0]<b[0] if a[0]!=b[0] else a[1]<b[1])
	return result


static func _free(plan: Plate.Structure,storey: Plate.Storey,site: Site,region) -> bool:
	if not Runways._whole(storey,site.bays()): return false
	# The column needs whole bays around it and another storey to serve.
	var around := Rect2i(site.core-Vector2i.ONE,Vector2i.ONE*2)
	if not Runways._whole(storey,around): return false
	var served := false
	for other in plan.storeys:
		if other==storey: continue
		if Runways._cut(other,around): return false
		for p: Vector2 in [Vector2(-.5,-.5),Vector2(.5,-.5),Vector2(.5,.5),Vector2(-.5,.5)]:
			if other.contains(Vector2(site.core)+p): served = true
	if not served or not Runways._open_sky(plan,storey,site,region): return false
	var world := Rect2i(site.spot+plan.anchor,site.bays().size)
	for found: Array in Runways.near(region,world): if site.y>=found[0].y: return false
	return true
