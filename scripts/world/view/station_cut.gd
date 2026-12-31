extends RefCounted
## Room for the lifts in the parts of a viaduct station from trunk_view.gd:
## hollow shafts from the platforms down into the ground, with a door at both
## ends. Works on any part with a transform, an ink, a finish and `solid`.
const Service := preload("res://scripts/world/ring/express_service.gd")
const TOP := 1.1 # Platforms above the rails.
const SHAFT := 8. # Middle of the shafts, on both sides of the line.
const HOLE := Vector2(2.7,3.7)
const HEAD := 4.8 # Height of a shaft above its platform.
const DOOR := Vector2(1.9,2.4)
const GLASS := "2b3438" # Ink of the sealed head,
const WINDOW := 3 # and the finish of trunk_view.gd for it.


## The parts of a viaduct with room for the lifts. `at` is the frame on the
## rails between them, and `low` the depth of the ground below.
static func fit(parts: Array,at: Transform3D,low: float) -> Array:
	var holes: Array[AABB] = []
	var back := at.affine_inverse()
	for side: float in [-1.,1.]:
		holes.append(_block(Vector3(side*SHAFT-HOLE.x*.5,-low-60.,-HOLE.y*.5),Vector3(HOLE.x,low+60.+TOP+HEAD,HOLE.y)))
		var from := side*(SHAFT+HOLE.x*.5-.02)
		var to := side*(SHAFT+3.6)
		holes.append(_block(Vector3(minf(from,to),-low,-DOOR.x*.5),Vector3(absf(to-from),DOOR.y,DOOR.x)))
	var kept := []
	for part in parts:
		var p: Vector3 = back*part.t.origin
		# Nothing of the rest of a bay comes near.
		if maxf(absf(p.x),absf(p.z))>SHAFT*2.+part.t.basis.get_scale().length()*.5:
			kept.append(part)
			continue
		# The sealed head of the shaft gives way to one with a door.
		if absf(absf(p.x)-SHAFT)<.1 and absf(p.z)<.1 and absf(p.y-TOP-2.3)<.2 and part.ink==GLASS: continue
		var pieces := [part]
		for hole in holes:
			var next := []
			# Glass strips in the piers stay a little behind the concrete.
			for piece in pieces: next.append_array(_carve(piece,at,back,hole.grow(.03) if part.finish==WINDOW else hole))
			pieces = next
		kept.append_array(pieces)
	return kept


## The parts without the kerb between the tracks where trains cross over. `at`
## is the frame of a last stop, and `ahead` points from it to the line.
static func open_kerb(parts: Array,at: Transform3D,ahead: int) -> Array:
	var back := at.affine_inverse()
	return parts.filter(func(part) -> bool:
		var size: Vector3 = part.t.basis.get_scale()
		if absf(size.x-1.1)>.01 or absf(size.y-.5)>.01: return true
		var p: Vector3 = back*part.t.origin
		return absf(p.x)>.5 or -p.z*ahead<Service.SWITCH.x-size.z*.5 or -p.z*ahead>Service.SWITCH.y+size.z*.5)


static func _block(from: Vector3,size: Vector3) -> AABB: return AABB(from,size)


# A box less a hole, as up to six boxes. Only what stands square to the station.
static func _carve(part,at: Transform3D,back: Transform3D,hole: AABB) -> Array:
	var t: Transform3D = back*part.t
	for axis in 3:
		var v := t.basis[axis].abs()
		if v.length()-maxf(v.x,maxf(v.y,v.z))>.001: return [part]
	var box := t*AABB(-Vector3.ONE*.5,Vector3.ONE)
	if not box.grow(-.001).intersects(hole): return [part]
	var left := []
	for axis in 3:
		for side in 2:
			var piece := box
			if side==0:
				piece.size[axis] = hole.position[axis]-box.position[axis]
			else:
				piece.position[axis] = hole.end[axis]
				piece.size[axis] = box.end[axis]-hole.end[axis]
			if piece.size[axis]<=.01: continue
			var other = part.get_script().new()
			other.t = at*Transform3D(Basis.from_scale(piece.size),piece.get_center())
			other.ink = part.ink
			other.finish = part.finish
			other.solid = part.solid
			left.append(other)
		# The rest of this axis is what the hole takes.
		var low := maxf(box.position[axis],hole.position[axis])
		var high := minf(box.end[axis],hole.end[axis])
		box.position[axis] = low
		box.size[axis] = high-low
	return left
