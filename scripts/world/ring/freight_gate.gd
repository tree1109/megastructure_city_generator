extends RefCounted
## A column of a city above the great freight line. The line was there first, so
## a column that would stand in its way ends on a portal over both tracks. Only
## the lowest storey of the column is different. What it carries is not.
const Lane := preload("res://scripts/world/ring/freight_lane.gd")
const V := preload("res://scripts/world/ring/structure_volume.gd")
const HALF := 20.5 # Kept free on both sides of the axis,
const OVER := 19. # and above the rail.
const FOOT := 26. # Of a column in the ground.
var post: V.Member # Without what the portal replaces,
var boxes: Array[Transform3D] = [] # and the portal: a girder and its legs.
var hoist: V.Member # The same for the hoist that climbs on the column.


## Everything that stands in the way in this plan, by corner.
static func corners(volume: V) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for corner: Vector2i in volume.posts: if over(volume,corner,volume.posts[corner]): found.append(corner)
	return found


## The portal at a corner, or null.
static func over(volume: V,corner: Vector2i,member: V.Member):
	var at := Vector2(corner*V.BAY)
	var x0 := volume.x-V.HALF
	var z0 := volume.z-V.HALF
	var half := member.box.size.x*.5
	var hit := Lane.beside(volume.data.world_seed,x0+roundi(at.x),z0+roundi(at.y))
	if hit.is_empty(): return null
	var way: Vector2 = hit.way
	var out := Vector2(-way.y,way.x)
	# The outline is a square along the grid, seen at an angle.
	var wide := half*(absf(out.x)+absf(out.y))
	var rail: float = hit.high
	var deep := member.box.position.y+FOOT
	if rail-deep<8. or rail+OVER+30.>member.box.end.y: return null
	var off: float = hit.off # Of the column, along `out`.
	var lifted: float = off+Vector2(member.lift_face.x,member.lift_face.z).dot(out)*member.lift_reach
	var blocked := absf(off)<HALF+wide
	var climbs := member.lift_face!=Vector3.ZERO and absf(lifted)<HALF+9.
	if not blocked and not climbs: return null
	var made = new()
	made.post = member
	made.hoist = raised(member,rail+OVER)
	if not blocked: return made
	made.post = made.hoist
	var tall := 14. if half<16. else 18.
	var thick := 12. if half<16. else 20. # Of a leg, across the line,
	var long := half*1.7 # and along it.
	var middle := at-out*off
	var low := member.box.position.y
	var turn := Basis(Vector3(out.x,0.,out.y),Vector3.UP,Vector3(way.x,0.,way.y)) # Mirrored for a box makes no difference,
	if turn.determinant()<0.: turn.z = -turn.z # but for its faces.
	var ends := [off-wide,off+wide]
	for i in 2:
		var side := i*2.-1.
		for more: float in [0.,6.,12.,20.,30.]:
			var c := side*(HALF+thick*.5+more)
			var foot := middle+out*c
			if not _free(volume,foot,thick*.5,deep): continue
			ends[i] = maxf(ends[i]*side,absf(c)+thick*.5+1.)*side
			var top := rail+OVER+.5
			made.boxes.append(Transform3D(turn.scaled_local(Vector3(thick,top-low,long)),Vector3(foot.x,(top+low)*.5,foot.y)))
			break
	var c: Vector2 = middle+out*(ends[0]+ends[1])*.5
	made.boxes.append(Transform3D(turn.scaled_local(Vector3(ends[1]-ends[0],tall,long+4.)),Vector3(c.x,rail+OVER+tall*.5,c.y)))
	return made


# The same column from a height on.
static func raised(member: V.Member,high: float) -> V.Member:
	var up := V.Member.new(member.kind,AABB(Vector3(member.box.position.x,high,member.box.position.z),Vector3(member.box.size.x,member.box.end.y-high,member.box.size.z)))
	for name: String in ["stops","primary_stops","lift_face","lift_reach","loads","style"]: up.set(name,member.get(name))
	return up


# Not on a road, nor on what the trunk roads stand on.
static func _free(volume: V,p: Vector2,half: float,ground: float) -> bool:
	var routes := volume.routes
	if routes.distance_sq(p,routes.highways)<pow(13.+half,2.) or routes.distance_sq(p,routes.lanes)<pow(7.+half,2.): return false
	return not volume.trunks.on_post(Rect2(p,Vector2.ZERO).grow(half),ground)


## A pier of a trunk road, with its legs astride of the freight line where they
## would stand on it, or null where they cannot. The girder goes on to the next
## pier there.
static func pier(volume: V,post):
	if not barred(volume,post): return post
	for wide: float in [25.,33.,42.,52.]:
		var other = post.get_script().new()
		for name: String in ["section","span","s","p","way","road","foot","deck"]: other.set(name,post.get(name))
		other.wide = wide
		if barred(volume,other) or not _under(volume,other): continue
		if other.legs().all(func(offset: float) -> bool: return _free(volume,other.side(offset),3.,INF)): return other
	return null


# Room for a train below the beam between the legs.
static func _under(volume: V,post) -> bool:
	var hit := _by(volume,post.p)
	return hit.is_empty() or post.road-post.section.line.depth()-4.>hit.high+17.


static func barred(volume: V,post) -> bool:
	for offset: float in post.legs():
		var hit := _by(volume,post.side(offset))
		if not hit.is_empty() and absf(hit.off)<HALF+4. and post.road>hit.high and post.foot<hit.high+OVER: return true
	return false


static func _by(volume: V,p: Vector2) -> Dictionary: return Lane.beside(volume.data.world_seed,volume.x-V.HALF+roundi(p.x),volume.z-V.HALF+roundi(p.y))
