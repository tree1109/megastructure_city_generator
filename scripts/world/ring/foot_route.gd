extends RefCounted
## Short walks on one structural deck. Only query the live physics space on
## the main thread. The grid proposes turns, sweeps and foot probes decide.
const STEP := 2.
const MARGIN := 36.
const LIMIT := 512.
const UP := Vector3.UP
var space: PhysicsDirectSpaceState3D
var body := PhysicsShapeQueryParameters3D.new()
var support := PhysicsRayQueryParameters3D.new()


func _init(state: PhysicsDirectSpaceState3D, exclude: Array[RID] = []) -> void:
	space = state
	var clearance := BoxShape3D.new()
	clearance.size = Vector3(1.4,1.9,1.4)
	body.shape = clearance
	body.exclude = exclude
	body.collision_mask = 1 | 8
	support.exclude = exclude
	support.collision_mask = 1


func _ground(p: Vector3) -> bool:
	support.from = p+UP*.28
	support.to = p-UP*.20
	var hit := space.intersect_ray(support)
	return not hit.is_empty() and hit.normal.y>=.75


func clear(p: Vector3) -> bool:
	body.transform.origin = p+UP*1.06
	body.motion = Vector3.ZERO
	return _ground(p) and space.intersect_shape(body,1).is_empty()


func walkable(a: Vector3, b: Vector3) -> bool:
	if absf(a.y-b.y)>.15 or not clear(a) or not clear(b): return false
	body.transform.origin = a+UP*1.06
	body.motion = b-a
	if space.cast_motion(body)[0]<1.: return false
	# A sweep alone can pass over a missing plate or trim across a corner.
	var edge := UP.cross(b-a).normalized()*.36
	var steps := maxi(1,ceili(a.distance_to(b)/.55))
	for i in steps+1:
		var foot := a.lerp(b,float(i)/steps)
		if not _ground(foot) or not _ground(foot-edge) or not _ground(foot+edge): return false
	return true


func find(start: Vector3, goal: Vector3) -> PackedVector3Array:
	if start.distance_to(goal)>LIMIT or absf(start.y-goal.y)>.15: return []
	start.y = goal.y
	if walkable(start,goal): return [start,goal]
	if not clear(start) or not clear(goal): return []
	var grid := AStarGrid2D.new()
	var end := Vector2i((Vector2(goal.x-start.x,goal.z-start.z)/STEP).round())
	var pad := Vector2i.ONE*int(MARGIN/STEP)
	grid.region = Rect2i(end.min(Vector2i.ZERO)-pad,end.abs()+pad*2+Vector2i.ONE)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	for x in range(grid.region.position.x,grid.region.end.x):
		for z in range(grid.region.position.y,grid.region.end.y):
			var id := Vector2i(x,z)
			if id!=end and not clear(start+Vector3(x,0,z)*STEP): grid.set_point_solid(id)
	# A thin rail can separate two clear samples. Retry around that edge
	# without rebuilding the grid or allowing an unchecked final segment.
	for attempt in 8:
		var path := grid.get_id_path(Vector2i.ZERO,end)
		if path.size()<2: return []
		var result := PackedVector3Array([start])
		var i := 0
		while i<path.size()-1:
			var j := path.size()-1
			while j>i:
				var p := goal if j==path.size()-1 else start+Vector3(path[j].x,0,path[j].y)*STEP
				if walkable(result[-1],p):
					result.append(p)
					break
				j -= 1
			if j==i:
				if path.size()==2: return []
				grid.set_point_solid(path[i+1] if i+1<path.size()-1 else path[i])
				break
			i = j
		if i==path.size()-1: return result
	return []


static func metres(path: PackedVector3Array) -> float:
	var total := 0.
	for i in range(1,path.size()): total += path[i-1].distance_to(path[i])
	return total
