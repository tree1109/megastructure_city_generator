extends RefCounted
## Finds where somebody built a plank out over the drop to look down: at the
## open edge of a deck, both the outer edge and where a neighbour came down.
## There has to be nothing below and beyond it, and room behind it.
##
## Follows from the seed, the place and the outline of the slab. At most one on
## a bay. All sizes in metres of the plan.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const Weave := preload("res://scripts/world/ring/street_weave.gd")
const BAY := float(V.BAY)
const TIP := 3.2 # From the edge to the end of the plank.
const NET := Vector2(7.8,2.9) # Reach of the net below, from the edge, and half its width.
const BACK := 6.5 # Free behind the edge,
const WIDE := 3.6 # on either side.
const STEP := 7. # Between two points to look at.
const STRAIGHT := 7.6 # Of the edge it hangs on.
const BEYOND := [2.,6.,11.,20.,40.,70.] # Nothing stands there.
const ODDS := 42 # Percent of the bays with an outer edge. Where a deck fell, all.
const BELOW := 6.
const ABOVE := 9.

class Place:
	var at: Vector2 # On the edge.
	var out: Vector2
	var name: int
	var torn := false

	## Z leads out over the drop.
	func frame(height: float) -> Transform3D:
		var z := Vector3(out.x,0.,out.y)
		return Transform3D(Basis(Vector3.UP.cross(z),Vector3.UP,z),Vector3(at.x,height,at.y))


## `infill` and `quarter` tell what stands on the bay, either may be null.
static func of(history,key: Vector3i,form,infill,quarter) -> Place:
	var city = history.city
	var volume = city.plan.volume
	if form.plan.size()<3 or form.basin>=0 or history.fallen.has(key): return null
	if city.quarantine.faces.has(key) or volume.factories.airport(key) or city.special.has(key): return null
	var fell := false
	for way: Vector3i in V.SIDES: fell = fell or history.fallen.has(key+way)
	var id: int = hash([volume.data.world_seed,city.built_networks[city.Net.ROAD].global_key(key),"overhang"])
	if not fell and posmod(id,100)>=ODDS: return null
	var spots: Array[Place] = []
	var ring: PackedVector2Array = form.plan
	var turn := 1. if _area(ring)>0. else -1.
	for i in ring.size():
		var a := ring[i-1]
		var b := ring[i]
		var long := a.distance_to(b)
		if long<STRAIGHT: continue
		var way := (b-a)/long
		var count := maxi(1,floori((long-STRAIGHT)/STEP)+1)
		for k in count:
			var place := Place.new()
			place.at = a+way*(long*.5+(k-(count-1)*.5)*STEP)
			place.out = Vector2(way.y,-way.x)*turn
			place.torn = fell and not _outer(history,key,place)
			spots.append(place)
	var rng := RandomNumberGenerator.new()
	rng.seed = id
	for i in range(spots.size()-1,0,-1):
		var j := rng.randi_range(0,i)
		var one := spots[i]
		spots[i] = spots[j]
		spots[j] = one
	# Where the neighbour came down there is more to see.
	if fell: spots = spots.filter(func(p: Place) -> bool: return p.torn)+spots.filter(func(p: Place) -> bool: return not p.torn)
	var solid := _solid(form,infill,quarter)
	for place in spots:
		if not _open(history,key,ring,place) or not _room(history,key,form,infill,solid,place): continue
		place.name = hash([id,"place"])
		return place
	return null


static func _area(ring: PackedVector2Array) -> float:
	var twice := 0.
	for i in ring.size(): twice += ring[i-1].cross(ring[i])
	return twice


# Whether the drawing ended here from the start.
static func _outer(history,key: Vector3i,place: Place) -> bool:
	var p := place.at+place.out*60.
	return not history.fallen.has(Vector3i(floori(p.x/BAY),key.y,floori(p.y/BAY)))


static func _open(history,key: Vector3i,ring: PackedVector2Array,place: Place) -> bool:
	var side := place.out.orthogonal()
	for s: float in BEYOND:
		for v: float in [-1.,0.,1.]:
			var p := place.at+place.out*s+side*v*(NET.y+1.+s*.15)
			var bay := Vector3i(floori(p.x/BAY),key.y,floori(p.y/BAY))
			if bay==key:
				if Geometry2D.is_point_in_polygon(p,ring): return false
				continue
			# Nobody knows what is there.
			if bay.x<0 or bay.z<0 or bay.x>=V.SIDE or bay.z>=V.SIDE: return false
			if history.decks.has(bay) and not history.fallen.has(bay) or _reaches(history,bay,p): return false
	return true


# A deck that was only drawn, of which nothing is known.
static func _reaches(history,bay: Vector3i,p: Vector2) -> bool:
	if history.fallen.has(bay): return false
	var shape: PackedVector2Array = history.city.plan.volume.outline_at(bay)
	return not shape.is_empty() and Geometry2D.is_point_in_polygon(p-Vector2(bay.x,bay.z)*BAY,shape)


static func _solid(form,infill,quarter) -> Array[Rect2]:
	var list: Array[Rect2] = []
	if quarter: for lot in quarter.lots: list.append(lot_area(lot))
	for tree: Transform3D in form.trunks: list.append(Rect2(tree.origin.x,tree.origin.z,0.,0.).grow(1.4))
	for pit in form.pits: list.append(pit.area(1.5))
	if not infill: return list
	for block in infill.blocks: list.append(Rect2(block.box.position.x,block.box.position.z,block.box.size.x,block.box.size.z).grow(.6))
	for home in infill.homes: list.append(home.area.grow(.6))
	for lot in infill.lots: list.append(Weave.bounds(lot.ring(1.)))
	for lane in infill.streets: list.append(lane.bounds())
	if infill.breaks: for hole in infill.breaks.holes(): list.append(hole.grow(3.))
	for tree in infill.courts: list.append(Rect2(tree.x,tree.z,0.,0.).grow(1.))
	return list


static func lot_area(lot) -> Rect2:
	var box: AABB = lot.frame*AABB(-lot.size*.5,lot.size)
	return Rect2(box.position.x,box.position.z,box.size.x,box.size.z).grow(1.)


static func _room(history,key: Vector3i,form,infill,solid: Array[Rect2],place: Place) -> bool:
	var ground := Weave.box(place.at-place.out*(BACK*.5+.05),place.out,Vector2(BACK*.5-.05,WIDE))
	for p in ground: if not Geometry2D.is_point_in_polygon(p,form.plan): return false
	var area := Weave.bounds(ground)
	var air := Weave.bounds(Weave.box(place.at+place.out*NET.x*.5,place.out,Vector2(NET.x*.5,NET.y)))
	for one in solid: if one.intersects(area): return false
	for hole in form.openings:
		for p in ground:
			if hole.contains(Vector3(p.x,key.y,p.y),4.): return false
	var city = history.city
	if city.edge_roads.crosses(key,area): return false
	for one in city.edge_roads.near(key): if one.out!=Vector3.ZERO and area.grow(one.half+1.2).intersects(Rect2(one.a.x,one.a.z,0.,0.).expand(Vector2(one.b.x,one.b.z))) and _near_line(place,one): return false
	for corner: Vector2i in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
		var post = city.plan.volume.posts.get(Vector2i(key.x,key.z)+corner)
		if post and Rect2(post.box.position.x,post.box.position.z,post.box.size.x,post.box.size.z).grow(8.).intersects(area.merge(air)): return false
	for one: Rect2 in [area,air]: if city.viaducts.fills(one,key.y-BELOW,key.y+ABOVE,2.): return false
	if infill and (infill._covered(area,ABOVE) or infill._covered(air,ABOVE)): return false
	return true


# The road along the edge keeps its own wall.
static func _near_line(place: Place,one) -> bool:
	var a := Vector2(one.a.x,one.a.z)
	var b := Vector2(one.b.x,one.b.z)
	for s: float in [0.,BACK*.5,BACK]:
		for v: float in [-WIDE,WIDE]:
			var p := place.at-place.out*s+place.out.orthogonal()*v
			if p.distance_to(Geometry2D.get_closest_point_to_segment(p,a,b))<one.half+1.2: return true
	return false
