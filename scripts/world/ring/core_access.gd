extends RefCounted
## One schedule per core. The deck, shaft doors and catwalks all use the same
## surviving quadrant. All points are in plan metres, including ground height.
const V := preload("res://scripts/world/ring/structure_volume.gd")
const UP := Vector3.UP
const ENTRY := Vector3(1,0,1)
const LIFT_X := 38.
const BRIDGE_SIDE := 7.35
const SEGMENTS := 32
const RING := 32.
var center: Vector3
var portals: Dictionary[int,Vector3] = {}
var levels := PackedFloat32Array()
var directions: Array[Vector3] = []
var drive := PackedByteArray()


func _init(post: V.Core, fallen: Dictionary, ramp: V.Ramp, stops: Array[Vector3i]) -> void:
	center = post.center
	_add(center.y,ENTRY.normalized(),not stops.is_empty())
	for y in post.stops:
		var best := -INF
		var axis := Vector3.ZERO
		var road := false
		for corner: Vector2i in V.CORNERS:
			var q := post.cell-corner
			var key := Vector3i(q.x,y,q.y)
			if not post.seats.has(key) or fallen.has(key): continue
			var outward := post.direction(key)
			if key in stops:
				axis = outward
				road = true
				break
			var room := _headroom(y,outward,ramp,stops)
			if room>best:
				best = room
				axis = outward
		if axis==Vector3.ZERO or (not road and best<0.): continue
		portals[y] = axis
		_add(y,axis,road)


func _add(y: float, outward: Vector3, road: bool) -> void:
	levels.append(y+V.Ramp.LIFT)
	directions.append(outward)
	drive.append(int(road))


# A broken street can leave a winding carriageway crossing a non-road stop.
# Pick a clear quadrant, allowing room for the road deck and both travellers.
func _headroom(y: int, d: Vector3, ramp: V.Ramp, stops: Array[Vector3i]) -> float:
	if stops.is_empty() or y>stops[-1].y: return INF
	var margin := INF
	var step := posmod(roundi(ENTRY.normalized().signed_angle_to(d,UP)*SEGMENTS/TAU),SEGMENTS)
	for i in range(step,ramp.stations[stops[-1]]+1,SEGMENTS):
		var dy := ramp.path[i].y-y
		margin = minf(margin,absf(dy)-(7. if dy>0. else 6.))
	return margin


func origin(index: int) -> Vector3:
	return Vector3(center.x,levels[index],center.z)


func title(index: int) -> String:
	return "地面" if index==0 else "%d m"%roundi(levels[index])


func bridge(index: int) -> PackedVector3Array:
	# Pass beside the R39 pier, across the level road turnout. Foot-only
	# bridges turn back onto the portal axis before crossing the shell.
	var d := directions[index]
	var side := UP.cross(d)*BRIDGE_SIDE
	var at := origin(index)
	var path := PackedVector3Array([at+d*31.+side,at+d*(47. if drive[index] else 46.)+side])
	if not drive[index]:
		path.append(at+d*58.)
		path.append(at+d*73.)
	return path


func fit_out(frame, detailed: bool) -> void:
	if levels.size()<2: return
	# Twin guide rails rise in the space between the internal R39 piers.
	var height := levels[-1]-levels[0]+7.
	# Shared piers continue above the last road turn, including in shafts
	# with no ramp. Carry each ring from below, clear of the walking surface.
	for quadrant in 4:
		var d := ENTRY.normalized().rotated(UP,quadrant*PI*.5)
		var b := Basis.looking_at(-d,UP)
		var base := center+d*39.
		frame._part(base+UP*2.,Vector3(10.,9.,10.),frame.CONCRETE,b)
		frame._part(base+UP*(height*.5-6.),Vector3(9.,height-4.,9.),frame.STEEL,b)
		if not detailed: continue
		for i in range(1,levels.size()):
			frame._part(origin(i)+d*34.5-UP*1.6,Vector3(3.,2.6,9.),frame.STEEL,b)
			frame._part(origin(i)+d*39.-UP*2.25,Vector3(9.45,1.2,9.45),frame.RUST_DARK,b,false)
	if not detailed: return
	for side in [-1.,1.]:
		var rail := center+Vector3(LIFT_X+2.5,height*.5,side*3.1)
		frame._part(rail,Vector3(.6,height,.48),frame.STEEL)
		frame._part(rail-Vector3.RIGHT*.32,Vector3(.08,height,.22),frame.CAR,Basis.IDENTITY,false)
		for y in levels:
			frame._part(Vector3(center.x+37.,y-.64,center.z+side*3.22),Vector3(7.6,.72,.46),frame.STEEL)
	frame._part(center+Vector3(LIFT_X+2.5,height-.42,0.),Vector3(1.4,.84,7.2),frame.STEEL)
	for n in levels.size():
		var at := origin(n)
		var path := bridge(n)
		for i in SEGMENTS:
			var d := Vector3.BACK.rotated(UP,(i+.5)*TAU/SEGMENTS)
			var b := Basis.looking_at(-d,UP)
			var p := at+d*RING
			frame._part(p-UP*.24,Vector3(6.75,.48,4.),frame.STEEL,b)
			_rail(frame,p-d*1.92,b,6.05)
			var outer := p+d*1.92
			if d.dot(Vector3.RIGHT)>.94:
				_open_rail(frame,outer,b,at,Vector3.RIGHT,3.12)
			elif d.dot(directions[n])>.84:
				_open_rail(frame,outer,b,path[0],directions[n],1.6)
			else:
				_rail(frame,outer,b,6.76)
		# Level vestibule at the -X face of the lift.
		frame._part(at+Vector3(34.,-.22,0.),Vector3(1.2,.44,6.2),frame.STEEL)
		for i in range(1,path.size()):
			var b := Basis.looking_at(path[i]-path[i-1],UP)
			var length := path[i].distance_to(path[i-1])
			var p := (path[i]+path[i-1])*.5
			frame._part(p-UP*.21,Vector3(3.25,.42,length+.42),frame.STEEL,b)
			for sign_x: float in [-1.,1.]:
				var rail := p+b.x*sign_x*1.53
				if i==1: rail -= b.z*1.02
				_rail(frame,rail,b.rotated(UP,PI*.5),length-2.15 if i==1 else length)


# Cut only the actual entrance out of each tangent segment. A whole
# omitted segment leaves a several-metre gap beside the footbridge.
static func _open_rail(frame, p: Vector3, b: Basis, at: Vector3, axis: Vector3, half: float) -> void:
	var side := UP.cross(axis)
	var x := (p-at).dot(side)
	var scale := b.x.dot(side)
	for sign_x: float in [-1.,1.]:
		var edge := clampf((half-sign_x*x)/scale,-3.38,3.38)
		if edge<3.34:
			_rail(frame,p+b.x*sign_x*(edge+3.38)*.5,b,3.38-edge)


static func _rail(frame, p: Vector3, b: Basis, length: float) -> void:
	frame._part(p+UP*1.16,Vector3(length,.11,.12),frame.CAR,b)
	frame._part(p+UP*.52,Vector3(length,.08,.09),frame.STEEL,b,false)
	frame._part(p+UP*.58,Vector3(.1,1.16,.1),frame.CAR,b,false)
