extends RefCounted
## A vertical network link is a physical run between two slab service levels.
## Only its surveyed bends in this well can feed the associated slab branches.
const Net := preload("res://scripts/world/ring/infrastructure.gd")
const V := Net.Volume
const UP := Vector3.UP
const WELL_RADIUS := 30.
const MAIN := "426985"
const CABLE := "292c30"


static func build(frame, post: V.Core, fallen: Dictionary, graphs: Dictionary, ramp: V.Ramp, stops: Array[Vector3i]) -> void:
	for kind in [Net.WATER,Net.POWER]:
		var net: Net = graphs.get(kind)
		if not net: continue
		# services[kind][deck] counts incident vertical links, even at a
		# shared landing where only one branch should be drawn.
		var taps: Dictionary[Vector3i,int] = {}
		for edge in net.edges:
			if edge.a.y==edge.b.y or edge.points.size()!=4: continue
			if not post.seats.has(edge.a) or not post.seats.has(edge.b): continue
			if fallen.has(edge.a) or fallen.has(edge.b): continue
			var a := edge.points[1]
			var b := edge.points[2]
			if a.x!=b.x or a.z!=b.z: continue
			if Vector2(a.x-post.center.x,a.z-post.center.z).length_squared()>WELL_RADIUS*WELL_RADIUS: continue
			var along := (edge.points[0]-a).normalized()
			var side := UP.cross(along)
			# A shaft is shared by the two networks. Separate parallel racks
			# tangentially so each branch passes beside the R39 support.
			var water: bool = kind==Net.WATER
			var offset := side*(7.2 if water else -6.4)
			a.y = _branch_y(a.y,along,ramp,stops)
			b.y = _branch_y(b.y,along,ramp,stops)
			var start := a+offset
			var end := b+offset
			_bundle(frame,start,end,side,water,true)
			var reach := V.Core.RADIUS+8.-(a-post.center).dot(along)
			for key: Vector3i in [edge.a,edge.b]:
				if not taps.has(key):
					var point := start if key==edge.a else end
					_bundle(frame,point,point+along*reach,side,water,false)
				taps[key] = taps.get(key,0)+1
		if not taps.is_empty(): frame.services[kind] = taps


static func _branch_y(deck: float, along: Vector3, ramp: V.Ramp, stops: Array[Vector3i]) -> float:
	# The network alone chooses where to branch. A helical road crossing
	# this quadrant only affects the hanger depth, never connectivity.
	if stops.is_empty(): return deck-12.
	var angle := ramp.radial(ramp.path[0]).signed_angle_to(along,UP)
	var first := posmod(roundi(angle*V.Ramp.STEPS/TAU),V.Ramp.STEPS)
	var best := 0.
	var height := deck-12.
	for drop: float in [12.,6.,18.,24.]:
		var clearance := INF
		for i in range(first,ramp.stations[stops[-1]]+1,V.Ramp.STEPS):
			var dy := deck-drop-ramp.path[i].y
			# Allow for the underside of the carriageway or vehicle clearance.
			clearance = minf(clearance,absf(dy)-(5. if dy>0. else 2.4))
		if clearance>best:
			height = deck-drop
			best = clearance
		if best>4.: break
	return height


static func _bundle(frame, a: Vector3, b: Vector3, side: Vector3, water: bool, vertical: bool) -> void:
	var axis := a.direction_to(b)
	var basis := Basis(side,axis,side.cross(axis))
	var length := a.distance_to(b)
	var size := 4.2 if water else .96
	for i in (1 if water else 3):
		var offset := Vector3.ZERO if water else side*(i-1)*1.25
		frame._part((a+b)*.5+offset,Vector3(size,length,size),MAIN if water else CABLE,basis,vertical,true)
	# Flanged collars and cable saddles. No branch or hardware collision
	# beyond the utility well where the maintenance paths and traffic run.
	for n in range(6,int(length)-3,28):
		var at := a+axis*n
		if water:
			frame._part(at,Vector3(5.,.85,5.),frame.STEEL,basis,false,true)
			frame._part(at,Vector3(5.1,.19,5.1),"ac713f",basis,false,true)
		else:
			frame._part(at,Vector3(4.1,.75,1.28),frame.CAR,basis,false)
