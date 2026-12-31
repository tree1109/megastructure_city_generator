extends RefCounted
## A track surveyed from straights and bends. Asked for a distance along it,
## it answers with a frame: the front looks along -Z, X points to the right
## and Y stands on the deck, which leans into the bends.
const UP := Vector3.UP
const STEP := 16.
const GRAVITY := 9.81
var length := 0.
var points := PackedVector3Array()
var turns := PackedFloat32Array() # Heading at every point,
var leans := PackedFloat32Array() # and roll, to the right when negative.


## Pieces are [metres, bend at its end in 1/m], left bends are positive. The
## bend changes evenly along a piece, so a pair of short ones eases in and out.
func _init(pieces: Array,start := Vector3.ZERO,heading := 0.,speed := 0.,most := .175) -> void:
	for piece: Array in pieces: length += piece[0]
	var count := ceili(length/STEP)
	length = count*STEP
	var at := start
	var bend := 0.
	var from := 0.
	var n := 0
	var before := 0.
	for i in count+1:
		points.append(at)
		turns.append(heading)
		leans.append(clampf(atan(speed*speed*bend/GRAVITY),-most,most))
		var s := (i+1)*STEP
		while n<pieces.size()-1 and s>from+pieces[n][0]:
			from += pieces[n][0]
			before = pieces[n][1]
			n += 1
		var next: float = lerpf(before,pieces[n][1],clampf((s-from)/pieces[n][0],0.,1.))
		var turn := (bend+next)*.5*STEP
		at += Basis(UP,heading+turn*.5)*Vector3.FORWARD*STEP
		heading += turn
		bend = next


func heading(s: float) -> float:
	var f := clampf(s/STEP,0.,points.size()-1.001)
	var i := int(f)
	return lerpf(turns[i],turns[i+1],f-i)


func lean(s: float) -> float:
	var f := clampf(s/STEP,0.,points.size()-1.001)
	var i := int(f)
	return lerpf(leans[i],leans[i+1],f-i)


## Beyond its ends the track goes straight on.
func place(s: float) -> Vector3:
	var inside := clampf(s,0.,length)
	var f := minf(inside/STEP,points.size()-1.001)
	var i := int(f)
	var t := f-i
	# The ends of a step share its bend, so the chord is lifted onto the arc.
	var way := points[i+1]-points[i]
	var sag := (turns[i+1]-turns[i])*STEP*.5*t*(1.-t)
	var at := points[i]+way*t+Vector3(-way.z,0.,way.x)/STEP*sag
	return at+Basis(UP,heading(s))*Vector3.FORWARD*(s-inside)


func frame(s: float,side := 0.,high := 0.) -> Transform3D:
	var pose := Transform3D(Basis(UP,heading(s))*Basis(Vector3.BACK,lean(s)),place(s))
	pose.origin = pose*Vector3(side,high,0.)
	return pose


## Something long that touches the track at two points, like a car.
func chord(s: float,reach: float,side := 0.,high := 0.) -> Transform3D:
	var a := frame(s+reach,side,high)
	var b := frame(s-reach,side,high)
	var way := (a.origin-b.origin).normalized()
	var up := (a.basis.y+b.basis.y).normalized()
	return Transform3D(Basis.looking_at(way,up),(a.origin+b.origin)*.5)
