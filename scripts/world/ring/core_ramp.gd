extends RefCounted
## Generated in plan-local metres. One spiral serves several streets on one
## exposed facade. Keep its stations fixed when individual streets collapse.
const BAY := 256
const RADIUS := 54.
const HALF := 7.
const STEPS := 32
const GRADE := .115
const UP := Vector3.UP
const LIFT := .045
const MAX_RISE := 600.
const EXIT := 50. # A street receives the ramp this far from the middle of its bay.
const DOOR := 68. # Outside the core wall the paving of the deck begins, metres from the core,
const DECK := 94. # and here the rails beside it end.
const BEND := 14.
var cell: Vector2i
var center: Vector3
var start: Vector3
var outward: Vector3
var path := PackedVector3Array()
var stations: Dictionary[Vector3i,int] = {}
var arms: Dictionary[Vector3i,PackedVector3Array] = {}
var exits: Dictionary[Vector3i,Vector3i] = {} # Street each branch comes out on.
var _first: Vector3
var floor_datums := PackedInt32Array()


# The structure already owns the site and the levels. This optional road
# may serve a subset of them on one face.


func _init(city, post) -> void:
	cell = post.cell
	var c := cell
	center = post.center+UP*LIFT
	floor_datums = post.stops
	if not post.access: return
	var v = city.plan.volume
	_first = Vector3(1,0,1).normalized()
	start = center+Vector3(64,0,64)
	var best: Array[Vector3i] = []
	for corner: Vector2i in v.CORNERS:
		var q := c-corner
		if not Rect2i(0,0,v.SIDE,v.SIDE).has_point(q): continue
		var stops: Array[Vector3i] = []
		for level in v.cell_at(q.x,q.y).floors:
			var key := Vector3i(q.x,level,q.y)
			if post.seats.has(key) and level-post.center.y<=MAX_RISE and city.street_arms.has(key): stops.append(key)
		if stops.is_empty(): continue
		if stops.size()>best.size() or (stops.size()==best.size() and stops[0].y<best[0].y):
			best = stops
			outward = post.direction(stops[0])
	if best.is_empty(): return
	path.append(center+_first*RADIUS)
	# Calculate slope at the tighter inside edge, not on the centreline.
	# Leave one flat segment either side of every junction.
	var run := 2.*(RADIUS-HALF)*sin(PI/STEPS)
	var offset := posmod(roundi(_first.signed_angle_to(outward,UP)*STEPS/TAU),STEPS)
	for key in best:
		var floor_y := key.y+LIFT
		var a := path[-1]
		var n := offset
		while (n-2)*run*GRADE<floor_y-a.y: n += STEPS
		for i in range(1,n+1):
			var angle := TAU*((path.size())%STEPS)/STEPS
			var p := center+_first.rotated(UP,angle)*RADIUS
			p.y = lerpf(a.y,floor_y,clampf(float(i-1)/(n-2),0.,1.))
			path.append(p)
		stations[key] = path.size()-1
		var end := Vector3(key.x*BAY+128,floor_y,key.z*BAY+128)
		# Align with the reserved street corridor at the bay boundary.
		var base := center*Vector3(1,0,1)+UP*floor_y
		arms[key] = PackedVector3Array([path[-1],base+outward*DOOR,base+outward*DECK])
		# Then turn square to the street beside this corner, the narrower one.
		var toward := Vector3i(-signi(roundi(outward.x*2.)),0,-signi(roundi(outward.z*2.)))
		var road = city.built_networks[city.Net.ROAD]
		var streets: Array = city.street_arms[key]
		var best_half := INF
		for d: Vector3i in [Vector3i(toward.x,0,0),Vector3i(0,0,toward.z)]:
			var half: float = road.half_width(key,d) if d in streets else 100.
			if half>=best_half: continue
			best_half = half
			exits[key] = d
		var exit := end+Vector3(exits[key])*EXIT
		var side := Vector3(toward-exits[key])
		var knee := exit+side*EXIT
		for i in 7: arms[key].append((knee-outward*BEND).lerp(knee,i/6.).lerp(knee.lerp(knee-side*BEND,i/6.),i/6.))
		arms[key].append(exit)
		arms[key].append(end)
		offset = 0


func active(city, fallen: Dictionary) -> Array[Vector3i]:
	var result: Array[Vector3i] = []
	for key in stations:
		if fallen.has(key): continue
		# Old streets that take the place of a planned one still lead here.
		for d: Vector3i in city.grown.planned[key]:
			if not fallen.has(key+d):
				result.append(key)
				break
	return result


func route_to(key: Vector3i) -> PackedVector3Array:
	var route := PackedVector3Array([start])
	route.append_array(path.slice(0,stations[key]+1))
	route.append_array(arms[key].slice(1))
	return route


func radial(p: Vector3) -> Vector3:
	return ((p-center)*Vector3(1,0,1)).normalized()


# The part of a branch that lies on the deck, up to the middle of the street.
func paving(key: Vector3i) -> PackedVector2Array:
	var row := PackedVector2Array()
	for p in arms[key].slice(1,-1): row.append(Vector2(p.x,p.z))
	return row


# Entry and exit extensions keep the full width of the turning area level.
# Branches end with their rails, or on the street.
func runs(keys: Array[Vector3i],whole := false) -> Array[PackedVector3Array]:
	var end := stations[keys[-1]]
	var arc := path.slice(0,end+1)
	arc.insert(0,path[0]+(_first.rotated(UP,-TAU/STEPS)-_first)*RADIUS)
	arc.append(path[end]+(outward.rotated(UP,TAU/STEPS)-outward)*RADIUS)
	var result: Array[PackedVector3Array] = [arc,PackedVector3Array([start,start.lerp(path[0],.68),path[0]])]
	for key in keys: result.append(arms[key].slice(0,-1 if whole else 3))
	return result


func supports(keys: Array[Vector3i]) -> Array[Transform3D]:
	var beams: Array[Transform3D] = []
	var end := stations[keys[-1]]
	for i in range(0,STEPS,8):
		var axis := radial(path[i])
		var last := end-posmod(end-i,STEPS)
		var h := path[last].y-center.y-3.
		var b := Basis.looking_at(axis,UP)
		# Horizontal ties stay below both adjacent ramp landings.
		var next := axis.rotated(UP,PI*.5)
		var peak := mini(floori(h),floori(path[end-posmod(end-i-8,STEPS)].y-center.y-3.))
		for y in range(8,peak-2,52):
			# Avoid cross-bracing through a personnel gallery.
			var occupied := false
			for deck in floor_datums:
				if absf(center.y+y-deck-1.5)<5.: occupied = true
			if occupied: continue
			var p := center+axis*39.+UP*y
			var q := center+next*39.+UP*y
			var tie := Basis.looking_at(q-p,UP)*Basis.from_scale(Vector3(4,4,p.distance_to(q)))
			beams.append(Transform3D(tie,(p+q)*.5))
		for j in range(i,last+1,STEPS):
			var p := path[j]
			beams.append(Transform3D(b*Basis.from_scale(Vector3(6,3.4,26)),p-axis*6.-UP*4.))
	return beams
