extends RefCounted
## Shared box geometry in surveyed metres. Both LODs use the same roof,
## openings and skyline. Only the streamed close mesh needs small fittings.
const Core := preload("res://scripts/world/ring/structure_volume.gd").Core
const UP := Vector3.UP
const FADED := "c0b7a0"
const VENT := "252f34"
const GUARD := "d5a44f"


static func build(frame, post: Core, detailed: bool) -> void:
	var top := post.center
	top.y = post.shell_top
	var peak := float(post.stops[-1]+post.projection)
	var seat := post.center
	seat.y = post.stops[-1]-4.
	_ring(frame,seat,71.,7.,5.,frame.CONCRETE,true)
	match post.crown:
		Core.Crown.FLAT:
			_lid(frame,top)
			frame._part(top+UP*1.9,Vector3(44,4.2,25),frame.STEEL)
			for k in [-1,1]:
				frame._part(top+Vector3(0,1.5,k*24.),Vector3(32,3.4,10),frame.DARK)
				if detailed: _grille(frame,top+Vector3(0,3.2,k*24.))
		Core.Crown.TOWER:
			_lid(frame,top)
			_tower(frame,top,top.y-post.stops[-1],detailed)
		Core.Crown.UNFINISHED:
			_skeleton(frame,top,peak-top.y,detailed)
		Core.Crown.OPEN:
			# No deck across the bore. The road and landings are owned by the ramp.
			# Lift the coping clear of the steel wall to prevent flicker at distance.
			_ring(frame,top-UP*1.1,67.,2.5,9.,frame.CONCRETE,true)
			_rail(frame,top,64.,detailed)


static func _ring(frame, center: Vector3, radius: float, height: float, depth: float, ink: String, solid := false, sides := 32) -> void:
	var size := Vector3(2.*(radius+depth*.5)*tan(PI/sides)+.03,height,depth)
	for i in sides:
		var b := Basis(UP,TAU*(i+.5)/sides)
		frame._part(center+b.z*radius,size,ink,b,solid)


static func _rail(frame, top: Vector3, radius: float, detailed: bool) -> void:
	var height := .3 if detailed else .7
	_ring(frame,top+UP*(1.5-height*.5),radius,height,.36,GUARD)
	for i in range(0,32,1 if detailed else 4):
		var n := Vector3.BACK.rotated(UP,TAU*i/32.)
		frame._part(top+n*(radius/cos(PI/32.))+UP*.7,Vector3(.28,1.4,.28),frame.STEEL)


static func _lid(frame, top: Vector3) -> void:
	# Chords meet the inner wall, with a small overlap below the coping.
	# No square corners overhang the outside of the circular shaft.
	for i in 32:
		var z := (i-15.5)*4.125
		var half := sqrt(66.*66.-pow(absf(z)-2.0625,2.))
		frame._part(top+Vector3(0,-1.65,z),Vector3(half*2.,3.,4.125),frame.DARK)


static func _grille(frame, at: Vector3) -> void:
	for i in 7:
		frame._part(at+Vector3((i-3)*4.,.1,0),Vector3(2.,.22,8.),VENT,Basis.IDENTITY,false)


static func _tower(frame, top: Vector3, rise: float, detailed: bool) -> void:
	var belt := top-UP*(rise*.54)
	_ring(frame,belt,70.8,12.,2.4,VENT)
	_ring(frame,top-UP*(rise*.25),70.6,clampf(rise*.075,4.,11.),1.6,FADED)
	if detailed:
		for j in range(-2,3):
			_ring(frame,belt+UP*(2.35*j),72.15,.48,1.1,frame.STEEL)
		_rail(frame,top,68.,true)
	for side in [-1,1]:
		var hub := top+Vector3(side*21.,0,7.)
		frame._part(hub+UP*2.85,Vector3(33,6,33),frame.STEEL)
		frame._part(hub+UP*6.,Vector3(25,.4,25),VENT,Basis.IDENTITY,false)
		_ring(frame,hub+UP*6.4,13.,1.6,1.8,frame.DARK,false,12)
		if detailed:
			for i in 4:
				frame._part(hub+UP*6.45,Vector3(23,.5,2.3),frame.CONCRETE,Basis(UP,i*PI*.25),false)
			frame._part(hub+UP*6.8,Vector3(5,1.4,5),frame.STEEL)
		frame._part(top+Vector3(side*44.,7.9,-29.),Vector3(1.1,16.2,1.1),frame.STEEL)
	frame._part(top+Vector3(0,2.,-31.),Vector3(54,4.3,15),frame.DARK)
	if detailed: _grille(frame,top+Vector3(0,4.15,-31.))


static func _skeleton(frame, top: Vector3, rise: float, detailed: bool) -> void:
	# Radial posts rest on the shell, not on a fictitious new storey.
	const N := 12
	var height := rise-26.
	var tiers := maxi(1,roundi(height/54.))
	var step := height/tiers
	for tier in range(tiers+1):
		_ring(frame,top+UP*(step*tier),65.,3.6,5.,frame.RUST_DARK,true,N)
	for i in N:
		var b := Basis(UP,TAU*i/N)
		var a := top+b.z*67.3
		var next := top+Vector3.BACK.rotated(UP,TAU*(i+1)/N)*67.3
		frame._part(a+UP*(height*.5),Vector3(4.8,height,4.8),frame.RUST,b)
		for j in tiers:
			var left := a+UP*(step*j)
			var right := next+UP*(step*j)
			if (i+j)%2: frame._beam(left,right+UP*step,2.,2.,frame.STEEL)
			else: frame._beam(right,left+UP*step,2.,2.,frame.STEEL)
		if detailed and i%3==0:
			frame._part(a-b.z*3.5+UP*(height*.42),Vector3(1.8,height*.84,1.8),GUARD,b,false)
	var crane := top+UP*height
	frame._part(crane+Vector3(0,13,66),Vector3(5,26,5),frame.CAR)
	frame._part(crane+Vector3(0,19,14),Vector3(4,4,110),frame.CAR)
	frame._part(crane+Vector3(0,14,60),Vector3(7,6,8),frame.DARK)
	if detailed:
		frame._part(crane+Vector3(0,4,-37),Vector3(.42,28,.42),frame.STEEL,Basis.IDENTITY,false)
		frame._part(crane+Vector3(0,-10,-37),Vector3(3,3,3),GUARD)

