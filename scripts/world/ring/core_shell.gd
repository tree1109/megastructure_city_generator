extends RefCounted
## The shaft wall, bearing shoe and road underpasses share one envelope in the
## streamed scene and the skyline. Local axes of each panel are tangent, up, out.
const UP := Vector3.UP
const GATE := Vector3(.70710678,0.,.70710678)
const VEHICLE_HEAD := 13.
const WALK_HEAD := 6.5
const SHOE := 18.


static func build(frame, post, stops, portals: Dictionary, detailed: bool) -> void:
	var base: Vector3 = post.center
	var high: float = post.shell_top
	var traffic := {}
	for key in stops: traffic[key.y] = true
	var axes: Vector2i = post.service_axes
	var step := TAU/float(frame.SIDES)
	for i: int in frame.SIDES:
		var n := Vector3.BACK.rotated(UP,(i+.5)*step)
		var b := Basis.looking_at(-n,UP)
		var axis: Vector3 = base+n*frame.RADIUS
		var gate := n.dot(GATE)>.98
		var underpass := (axes.x!=0 and n.x>.707) or (axes.y!=0 and n.z>.707)
		if not gate and not underpass:
			_foot(frame,base,b,detailed)
		else:
			# A continuous deep header bears the shell above the tunnels.
			frame._part(base+n*70.+UP*15.55,Vector3(14.9,5.1,8.8),frame.CONCRETE,b)
		var low := base.y+SHOE
		# Recessed slots let daylight into the well. Close them at ALL deck
		# levels, including floors which have no service or road exit.
		var slot := i%8==2
		var last := low
		for y in post.stops:
			if slot:
				_slot(frame,axis,b,low,y-10.)
				low = y+8.
				_wall(frame,axis,b,y-10.,low)
			elif portals.has(y) and n.dot(portals[y])>.98:
				_wall(frame,axis,b,low,y-.35)
				low = y+(VEHICLE_HEAD if traffic.has(y) else WALK_HEAD)
			var collar := axis
			collar.y = y-6.
			frame._part(collar,Vector3(14.15,8.,6.75),frame.RUST_DARK,b)
			if detailed:
				frame._part(collar-UP*3.65,Vector3(14.3,.7,7.6),frame.STEEL,b,false)
				# Confinement bands subdivide the tall cladding bays, clear
				# of the road portals and the much heavier floor collars.
				var bands := mini(2,floori((y-last)/64.))
				for j in bands:
					var at := axis+n*2.24
					at.y = lerpf(last,y,(j+1.)/(bands+1.))
					frame._part(at,Vector3(14.1,1.5,1.55),frame.RUST_DARK,b,false)
			last = y
		# End the cladding below the coping to avoid overlapping top faces.
		var cap := high-2. if detailed else high
		_wall(frame,axis,b,low,cap)
		if detailed:
			var edge := base+Vector3.BACK.rotated(UP,i*step)*70.26
			# Do not hang a stiffener through the centre of a portal.
			if i%8!=4:
				edge.y = (base.y+SHOE+cap)*.5
				frame._part(edge,Vector3(.72,cap-base.y-SHOE,.75),frame.RUST_DARK,Basis(UP,i*step),false)
			frame._part(base+n*68.+UP*(SHOE+.65),Vector3(14.3,1.3,6.4),frame.RUST_DARK,b,false)
			frame._part(Vector3(axis.x,high-1.,axis.z),Vector3(14.02,2.,6.6),frame.RUST_DARK,b)
	for normal: Vector3 in [Vector3.RIGHT,Vector3.BACK]:
		if (axes.x if normal.x else axes.y)!=0:
			_underpass(frame,base,normal,detailed)
	_portal(frame,base,GATE,not stops.is_empty(),true,detailed,axes)
	for y in portals:
		_portal(frame,Vector3(base.x,y,base.z),portals[y],traffic.has(y),false,detailed,axes)
	_risers(frame,post,detailed)
	preload("res://scripts/world/ring/core_crown.gd").build(frame,post,detailed)


# Mains that climb the outside of the shell in four groups, in the narrow strip
# between the grid girders and the twin girders of the bearings. The same ones
# show from afar. Angle from the grid line, reach, diameter and ink.
const RISERS := [[14.6,71.6,1.,"8f978f"],[16.2,72.,2.2,"75503f"],[18.4,72.1,2.6,"9c998d"],[20.4,71.7,1.4,"4b6673"],[21.8,71.4,.8,"8f978f"]]


static func _risers(frame, post, detailed: bool) -> void:
	var base: Vector3 = post.center
	var foot := base.y+SHOE+5.
	for side in 4:
		var line := Vector3.BACK.rotated(UP,side*PI*.5)
		for i: int in RISERS.size():
			var row: Array = RISERS[i]
			if not detailed and row[2]<1.2: continue
			var n := line.rotated(UP,-deg_to_rad(row[0]))
			var b := Basis.looking_at(-n,UP)
			# Each ends below another storey, or runs to the top.
			var top: float = post.stops[-1]+9. if (side+i)%3 else post.stops[-1-(side+i)%post.stops.size()]-46.
			if top-foot<40.: top = post.stops[-1]+9.
			var p: Vector3 = Vector3(base.x,(foot+top)*.5,base.z)+n*row[1]
			frame._part(p,Vector3(row[2],top-foot,row[2]),row[3],b,true,true)
			for y: float in [foot,top]:
				frame._part(Vector3(base.x,y,base.z)+n*(row[1]-1.),Vector3(row[2]*1.15,row[2]*1.15,row[2]+2.),row[3],b,false)
			if not detailed: continue
			for y in range(int(foot)+12,int(top)-6,24):
				frame._part(Vector3(p.x,y,p.z),Vector3(row[2]+.4,.36,row[2]+.4),frame.STEEL,b,false,true)
		if not detailed: continue
		var mid := line.rotated(UP,-deg_to_rad(18.2))
		var face := Basis.looking_at(-mid,UP)
		for y in range(int(foot)+6,int(post.stops[-1])+6,12):
			frame._part(Vector3(base.x,y,base.z)+mid*70.7,Vector3(10.4,.5,1.),frame.STEEL,face,false)
		# A kerb where they pass through a floor.
		for y in post.stops: frame._part(Vector3(base.x,y+.35,base.z)+mid*71.7,Vector3(11.6,.9,4.6),frame.CONCRETE,face)


static func _wall(frame, axis: Vector3, b: Basis, low: float, high: float) -> void:
	if high<=low: return
	axis.y = (low+high)*.5
	frame._part(axis,Vector3(13.86,high-low,frame.THICKNESS),frame.RUST,b)


static func _slot(frame, axis: Vector3, b: Basis, low: float, high: float) -> void:
	if high<=low: return
	axis.y = (low+high)*.5
	for side: float in [-1.,1.]:
		frame._part(axis+b.x*4.45*side,Vector3(4.96,high-low,frame.THICKNESS),frame.RUST_DARK,b)


static func _foot(frame, base: Vector3, b: Basis, detailed: bool) -> void:
	# Concrete steps spread the bearing to a 154 m footprint. Even the
	# widest step clears the edge of the adjacent 14 m service lane.
	var n := b.z
	frame._part(base+n*71.25-UP*10.,Vector3(15.4,32.,11.5),frame.CONCRETE,b)
	frame._part(base+n*70.+UP*9.,Vector3(14.9,6.,9.),frame.CONCRETE,b)
	frame._part(base+n*68.75+UP*15.,Vector3(14.4,6.,6.5),frame.CONCRETE,b)
	if detailed:
		frame._part(base+n*75.75+UP*5.8,Vector3(15.45,.48,3.),frame.DARK,b,false)
		frame._part(base+n*73.5+UP*11.8,Vector3(14.95,.48,2.5),frame.DARK,b,false)


static func _underpass(frame, base: Vector3, n: Vector3, detailed: bool) -> void:
	# A collector follows a chord 64 m off centre. Keep a tunnel over that
	# chord, with a grounded outer spine and end piers beside the road.
	var b := Basis.looking_at(-n,UP)
	var axis := base+n*64.
	frame._part(axis+n*12.-UP*7.,Vector3(69.,38.,7.5),frame.CONCRETE,b)
	frame._part(axis+n*7.5+UP*14.,Vector3(70.,4.,16.5),frame.CONCRETE,b)
	# Terrace the outside of each wing. The kerbs and carriageway on its
	# inner side remain completely clear across all three steps.
	frame._part(axis+n*17.-UP*8.5,Vector3(71.,35.,3.5),frame.CONCRETE,b)
	frame._part(axis+n*20.-UP*10.75,Vector3(74.,30.5,3.5),frame.CONCRETE,b)
	if detailed:
		frame._part(axis+n*17.9+UP*8.65,Vector3(71.25,.6,2.25),frame.DARK,b,false)
		frame._part(axis+n*21.+UP*4.15,Vector3(74.25,.6,2.),frame.DARK,b,false)
	for s: float in [-1.,1.]:
		var p := axis+b.x*s*36.
		var face := Basis.looking_at(-b.x*s,UP)
		for edge: float in [-1.,1.]:
			var depth := 7. if edge>0. else 5.
			frame._part(p+n*10.*edge-UP*7.,Vector3(3.6,38.,depth),frame.CONCRETE,face)
		# Close the far shoulder back into the circular foundation. The
		# opposite shoulder is shared with the diagonal entry jamb.
		if (b.x*s).dot(GATE)<0.:
			frame._part(p+b.x*s*8.-n*12.-UP*6.,Vector3(7.6,40.,11.4),frame.CONCRETE,face)
		frame._part(p+UP*13.5,Vector3(24.,4.,7.2),frame.CONCRETE,face)
		if detailed:
			_arch(frame,p,face,8.2,11.5,7.6,frame.RUST_DARK)
			frame._part(axis+b.x*s*18.+n*15.5+UP*11.,Vector3(4.,10.,2.8),frame.DARK,b)


static func _portal(frame, foot: Vector3, n: Vector3, vehicle: bool, ground: bool, detailed: bool, axes: Vector2i) -> void:
	var b := Basis.looking_at(-n,UP)
	var half := 9.3 if vehicle else 4.2
	var head := VEHICLE_HEAD if vehicle else WALK_HEAD
	var ink: String = frame.CONCRETE if ground else frame.RUST_DARK
	var low := -26. if ground else -.35
	for side: float in [-1.,1.]:
		# Narrow the outer corners of the gate where a tangential collector
		# shares this jamb. Its road reserve starts at X or Z = 56 m.
		var tight := ground and ((axes.x!=0 and b.x.x*side>0.) or (axes.y!=0 and b.x.z*side>0.))
		var outer := 12.7 if tight else 14.55
		var depth := 4. if tight else (9. if ground else 6.)
		var reach := 64.5 if tight else (69.5 if ground else 68.)
		var p := foot+n*reach+b.x*side*(half+outer)*.5
		frame._part(p+UP*(low+head)*.5,Vector3(outer-half,head-low,depth),ink,b)
		if detailed:
			var trim := foot+n*(reach+depth*.5+.08)+b.x*(half+.34)*side
			frame._part(trim+UP*head*.43,Vector3(.68,head*.86,.18),frame.STEEL,b,false)
			frame._part(trim+n*.12+UP*2.25,Vector3(.65,4.5,.14),frame.CAR,b,false)
	var face := foot+n*(70. if ground else 68.)
	var top := VEHICLE_HEAD+2.2 if ground else head+2.2
	frame._part(face+UP*((head+top)*.5),Vector3(29.6,top-head,9.6 if ground else 6.4),ink,b)
	if detailed:
		_arch(frame,face,b,half,head,10. if ground else 6.8,frame.RUST_DARK if ground else frame.STEEL)


static func _arch(frame, at: Vector3, b: Basis, half: float, head: float, depth: float, ink: String) -> void:
	# Five short arch stones enclose the shallow curve over the clear opening.
	var a := Vector2(-half,head-half*.20)
	for i in range(1,6):
		var x := half*(i*.4-1.)
		var z := Vector2(x,head-.20*x*x/half)
		var p := (a+z)*.5
		# Close the spandrel behind the outer two ends of the arch.
		if i==1 or i==5:
			frame._part(at+b.x*p.x+UP*((p.y+head)*.5),Vector3(z.x-a.x,head-p.y,depth-.45),ink,b)
		frame._part(at+b.x*p.x+UP*p.y,Vector3(a.distance_to(z)+.18,.94,depth),ink,b*Basis(Vector3.BACK,(z-a).angle()))
		a = z
