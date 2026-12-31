extends RefCounted
## Elevated roads between two megastructures that face each other on the same
## datum. Where the gap is long enough, a few slope to another level instead.
## Some carry houses on both sides. The line is drawn from their construction drawings alone, so every
## window finds the same one. Plan-local metres.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Plate := V.Plate
const Runways := preload("res://scripts/world/ring/airport_plan.gd")
const Receiving := preload("res://scripts/world/ring/receiving_plan.gd")
const HALF := 9.
const LANDING := 26. # Reaches the middle of the perimeter road.
const LONGEST := 2300.
const SHORTEST := 40.
const SPAN := 300. # Largest distance between two piers.
const SHORT_SPAN := 380. # Shorter gaps are crossed by one trussed span.
const LEG := 13. # Pier legs stand outside the carriageway.
const CLEAR := 14. # Roofs below the carriageway stay under this.
const MAST := 64.
const SLOPE := .08
const WIDE := 44. # Half width of a bridge people lived on.
const LEAF := 30. # Its piers stand this far from the axis.

class Viaduct:
	var id: int
	var level: int
	var rise := 0 # From the first landing to the second.
	var homes := false
	var a: Vector2 # Slab edges.
	var b: Vector2
	var length: float
	var along: Vector2
	var short_span := false
	var piers := PackedFloat32Array()
	# Bays the two landings rest on.
	var ends: Array[Vector3i] = []
	var mouths := Vector2(LANDING,LANDING) # Metres of paving inside each slab edge.

	func at(s: float,side := 0.) -> Vector3:
		var p := a+along*s+Vector2(-along.y,along.x)*side
		return Vector3(p.x,level+rise*clampf(s/length,0.,1.),p.y)

	func half() -> float: return WIDE if homes else HALF

	func low() -> int: return mini(level,level+rise)

	func level_of(end: float) -> int: return level if end<=0. else level+rise

	# Part of the road lost after abandonment, never next to a landing.
	func lost(s: float) -> bool:
		if short_span or piers.size()<3: return false
		if (hash(Vector2i(id,71)) & 255)>96: return false
		var gap := 1+absi(hash(Vector2i(id,72)))%(piers.size()-2)
		var middle := lerpf(piers[gap-1],piers[gap],.5)
		return absf(s-middle)<46.+(hash(Vector2i(id,73)) & 31)

const Expressways := preload("res://scripts/world/ring/expressways.gd")
var list: Array[Viaduct] = []
var ways: Expressways # Those above the streets of a deck.
const Metro := preload("res://scripts/world/ring/metro.gd")
var metro: Metro # Below them. Only its entrances take up room.
var _volume: V


## Finds the roads and tunnels of a window before anybody asks for them.
static func survey(world: V.Ring,origin: Vector2i) -> void:
	Expressways.Plan.shared(world).lines(Expressways.window(origin))
	var plan := Metro.Plan.shared(world)
	plan.lines(Metro.window(origin).grow(1))
	plan.stops(Metro.window(origin))


func _init(volume: V) -> void:
	_volume = volume
	if not volume: return
	ways = Expressways.new(volume)
	metro = Metro.new(volume)
	var ix := (volume.x>>8)-(V.SIDE>>1)
	var iz := (volume.z>>8)-(V.SIDE>>1)
	var margin := ceili((LONGEST+LANDING)/V.BAY)
	var plans: Array[Plate.Structure] = []
	var origin := {}
	for k in range((iz-margin)>>3,((iz+V.SIDE+margin)>>3)+1):
		for i in range((ix-margin)>>3,((ix+V.SIDE+margin)>>3)+1):
			var column := posmod((i<<3)+(V.PERIOD>>1),V.PERIOD)-(V.PERIOD>>1)
			for entry in volume.routes.region.block(column,k<<3):
				var plan: Plate.Structure = entry.plan
				if origin.has(plan): continue
				origin[plan] = Vector2(posmod(plan.anchor.x-ix+(V.PERIOD>>1),V.PERIOD)-(V.PERIOD>>1),plan.anchor.y-iz)
				plans.append(plan)
	# Facing edges beyond the search area only matter to other windows.
	var frame := Rect2(0,0,V.SIDE,V.SIDE).grow(.25)
	for plan in plans:
		for other in plans:
			if plan.id<other.id: _pair(plan,other,plans,origin,frame)


func _pair(plan: Plate.Structure,other: Plate.Structure,plans: Array[Plate.Structure],origin: Dictionary,frame: Rect2) -> void:
	var base: Vector2 = origin[plan]
	var shift: Vector2 = origin[other]
	var near := Rect2(Vector2(plan.reach.position)+base,plan.reach.size).grow(LONGEST/V.BAY)
	if not near.intersects(Rect2(Vector2(other.reach.position)+shift,other.reach.size)): return
	var links := []
	for storey in plan.storeys: for target in other.storeys: if target.y==storey.y: links.append([storey,target])
	# One pair in three also has a slope, the gentlest that finds room.
	if links.is_empty() or posmod(hash(Vector2i(plan.id,other.id)),3)==0:
		var slopes := []
		for storey in plan.storeys: for target in other.storeys: if target.y!=storey.y and absi(target.y-storey.y)<=SLOPE*LONGEST: slopes.append([storey,target])
		slopes.sort_custom(func(a,b): return absi(a[0].y-a[1].y)*1e6+a[0].y<absi(b[0].y-b[1].y)*1e6+b[0].y)
		links.append_array(slopes)
	var drawn: Array[Viaduct] = []
	for link in links:
		var storey: Plate.Storey = link[0]
		var target: Plate.Storey = link[1]
		var best := INF
		var found: Viaduct
		var outer := storey.loops[0]
		for n in outer.size():
			var p := outer[n]+base
			var q := outer[(n+1)%outer.size()]+base
			var run := Vector2i((q-p).round())
			var modules := _gcd(absi(run.x),absi(run.y))
			var out := Vector2(q.y-p.y,p.x-q.x).normalized()
			var stride := maxi(1,modules/20)
			# Halfway between two bay corners there is no column on the edge.
			for j in range(1,modules-1,stride):
				var start := p.lerp(q,(j+.5)/modules)
				var hit := _hit(start,out,target.loops[0],shift)
				if hit.is_empty(): continue
				var length: float = hit.distance*V.BAY
				if length<SHORTEST or length>LONGEST or absi(target.y-storey.y)>length*SLOPE: continue
				var rank := length*(1.+.35*((hash(Vector3i(plan.id,storey.y,n*4096+j)) & 255)/255.))
				if rank>=best: continue
				var end := start+out*float(hit.distance)
				if (end-end.round()).length()*V.BAY<44.: continue
				if not _open(start,end,mini(storey.y,target.y),absi(target.y-storey.y),plans,origin): continue
				best = rank
				found = Viaduct.new()
				found.id = hash(Vector3i(plan.id,other.id,storey.y))
				found.level = storey.y
				found.a = start*V.BAY
				found.b = end*V.BAY
				found.along = out
				found.length = length
				found.rise = target.y-storey.y
		if not found: continue
		if found.rise:
			if drawn.any(func(v: Viaduct) -> bool: return _close(v,found)): continue
		elif found.length>420. and found.length<1500. and posmod(found.id,4)==0:
			found.homes = _broad(found,plans,origin)
		var box := Rect2(found.a/V.BAY,Vector2.ZERO).expand(found.b/V.BAY)
		drawn.append(found)
		if box.grow(.2).intersects(frame):
			_stations(found)
			list.append(found)
		if found.rise: break


static func _gcd(a: int,b: int) -> int:
	while b:
		var c := a%b
		a = b
		b = c
	return a


# First edge of another outline met square enough for a landing.
func _hit(start: Vector2,out: Vector2,loop: PackedVector2Array,shift: Vector2) -> Dictionary:
	var best := {}
	var far := start+out*LONGEST/V.BAY
	for i in loop.size():
		var p := loop[i]+shift
		var q := loop[(i+1)%loop.size()]+shift
		var hit = Geometry2D.segment_intersects_segment(start,far,p,q)
		if hit==null: continue
		var distance := start.distance_to(hit)
		if not best.is_empty() and distance>=best.distance: continue
		var normal := Vector2(q.y-p.y,p.x-q.x).normalized()
		best = {"distance":distance,"square":-normal.dot(out)>.6 and hit.distance_to(p)>.45 and hit.distance_to(q)>.45}
	return best if best.get("square",false) else {}


# Nothing on this datum in between, no taller deck, hence no column, above and
# no runway approach below.
func _open(start: Vector2,end: Vector2,level: int,rise: int,plans: Array[Plate.Structure],origin: Dictionary) -> bool:
	var count := maxi(2,ceili(start.distance_to(end)*2.))
	for plan in plans:
		var offset: Vector2 = origin[plan]
		var bounds := Rect2(Vector2(plan.reach.position)+offset,plan.reach.size)
		if not bounds.intersects(Rect2(start,Vector2.ZERO).expand(end).grow(.1)): continue
		for strip: Runways.Strip in [Runways.of(plan,_volume.routes.region),Receiving.of(plan,_volume.routes.region)]:
			if not strip or strip.y>=level: continue
			var air := strip.airspace()
			if _crosses(Rect2(Vector2(air.position)+offset,air.size),start,end): return false
		for storey in plan.storeys:
			if storey.y<level: continue
			for i in range(0,count+1):
				if storey.y<=level+rise and (i==0 or i==count): continue
				if storey.contains(start.lerp(end,float(i)/count)-offset): return false
	for n in ceili(start.distance_to(end)*8.)+1:
		var p := start.lerp(end,minf(1.,n/(start.distance_to(end)*8.)))*V.BAY
		if not _volume.trunks.ceiling(Rect2(p,Vector2.ZERO).grow(HALF),level-30.)>75.: return false
	return absi(roundi((end.x-start.x)*V.BAY))<V.HALF*2


# Slopes stay clear of the other bridges of a pair, whatever their height.
static func _close(v: Viaduct,w: Viaduct) -> bool:
	if Geometry2D.segment_intersects_segment(v.a,v.b,w.a,w.b)!=null: return true
	var points := Geometry2D.get_closest_points_between_segments(v.a,v.b,w.a,w.b)
	return points[0].distance_to(points[1])<2.*WIDE+40.


# Room for houses on both sides: the edges stay outside every slab above.
func _broad(v: Viaduct,plans: Array[Plate.Structure],origin: Dictionary) -> bool:
	for side: float in [-WIDE-6.,WIDE+6.]:
		var across := Vector2(-v.along.y,v.along.x)*side
		if not _open((v.a+across)/V.BAY,(v.b+across)/V.BAY,v.level,0,plans,origin): return false
	return true


static func _crosses(r: Rect2,a: Vector2,b: Vector2) -> bool:
	if r.has_point(a) or r.has_point(b): return true
	for d: Array in [[r.position,r.end],[Vector2(r.position.x,r.end.y),Vector2(r.end.x,r.position.y)]]:
		if Geometry2D.segment_intersects_segment(a,b,d[0],d[1])!=null: return true
	return false


func _stations(v: Viaduct) -> void:
	v.short_span = v.length<SHORT_SPAN
	var legs: Array[float] = [-LEG,LEG]
	if v.homes: legs = [-LEAF,LEAF]
	for s: float in [-8.,v.length+8.]:
		var p := v.at(s)/V.BAY
		v.ends.append(Vector3i(floori(p.x),v.level_of(s),floori(p.z)))
	if v.short_span: return
	var spans := maxi(2,ceili(v.length/SPAN))
	for i in range(1,spans):
		var middle := v.length*i/spans
		var best := NAN
		var room := -100.
		# Legs avoid the street grid of the decks below, and never stand on a
		# trunk. Rather than that a span goes without.
		for n in 49:
			var step := (n+1)/2*(1 if n&1 else -1)
			if n>18 and not is_nan(best): break
			var s := middle+step*7.
			var free := 40.
			for side in legs:
				var p := v.at(s,side)
				for w: float in [p.x,p.z]: free = minf(free,absf(fposmod(w,V.BAY)-V.BAY*.5))
				if _volume.trunks.ceiling(Rect2(Vector2(p.x,p.z),Vector2.ZERO).grow(18. if v.homes else 9.),-1e4)<INF: free = -INF
			free -= absf(step)*.6
			if free<=room: continue
			room = free
			best = s
		if not is_nan(best): v.piers.append(best)


# Outlines of the elevated roads of either kind within an area.
func parts(area: Rect2,low: float,high: float,margin := 1.) -> Array[PackedVector2Array]:
	return _volume.trunks.parts(area,low,high,margin)+ways.parts(area,low,high,margin)+metro.parts(area,low,high,margin)


func fills(area: Rect2,low: float,high: float,margin := 1.) -> bool:
	return _volume.trunks.fills(area,low,high,margin) or not ways.parts(area,low,high,margin).is_empty() or not metro.parts(area,low,high,margin).is_empty()


# Highest roof allowed over part of a lower deck.
func ceiling(area: Rect2,level: int,own := true) -> float:
	var limit := ways.ceiling(area,level) if own else INF
	for v in list:
		if v.low()<=level: continue
		var side := Vector2(-v.along.y,v.along.x)*(WIDE+6. if v.homes else LEG+9.)
		var strip := PackedVector2Array([v.a-side,v.b-side,v.b+side,v.a+side])
		var box := PackedVector2Array([area.position,Vector2(area.end.x,area.position.y),area.end,Vector2(area.position.x,area.end.y)])
		if not Geometry2D.intersect_polygons(strip,box).is_empty(): limit = minf(limit,v.low()-(CLEAR+26. if v.homes else CLEAR)-level)
	return minf(limit,_volume.trunks.ceiling(area,level,false))


func on_pier(area: Rect2,level: int) -> bool:
	if _volume.trunks.on_post(area,level) or ways.on_pier(area,level) or metro.on_stairs(area,level): return true
	for v in list:
		if v.low()<=level: continue
		for s in v.piers:
			for side: float in ([-LEAF,LEAF] if v.homes else [-LEG,LEG]):
				var p := v.at(s,side)
				if area.grow(26. if v.homes else 7.5).has_point(Vector2(p.x,p.z)): return true
	return false


func landing(key: Vector3i,p: Vector2,radius: float) -> bool:
	if _volume.trunks.along(key,p,radius): return true
	for v in list:
		for end: float in [0.,v.length]:
			if v.level_of(end)!=key.y: continue
			var a := v.at(end)
			var b := v.at(end+(-LANDING if end==0. else LANDING))
			if Geometry2D.get_closest_point_to_segment(p,Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(p)<radius+HALF: return true
	return false
