extends RefCounted
## Rain that stands in the craters of an old front where the land is wet. The
## smaller bowls have silted up. In the lakes of the large ones the bed that carries
## a traveller stays within wading depth, as in the parks.
const Field := preload("res://scripts/world/ring/battlefield.gd")
const WADE := 1.15 # Deepest place to stand, below the water.
const DEPTH := [0.,.55,.85,2.6,6.] # In the middle, by kind of crater.
const DAMP := Vector2(40.,62.) # Moisture of the land from which some and all of them hold water.
const FROST := 1. # Mean temperature below which there is snow in them instead.
const REACH := .62 # Radii of the crater within which its shore lies.


# One sheet of water, in the metres of the plan.
class Pond:
	var at: Vector2
	var level: float
	var kind: int
	var shore := PackedFloat32Array() # Way from the middle to the shore, all round.

	func edge(turn: float) -> float:
		var u := fposmod(turn/TAU,1.)*shore.size()
		var n := int(u)
		return lerpf(shore[n%shore.size()],shore[(n+1)%shore.size()],u-n)

	func outline() -> PackedVector2Array:
		var ring := PackedVector2Array()
		for n in shore.size(): ring.append(at+Vector2.from_angle(n*TAU/shore.size())*shore[n])
		return ring

	# The part of a wide one in a bay, as convex or nearly convex pieces.
	func within(bay: Vector2i, side := 256) -> Array[PackedVector2Array]:
		var a := Vector2(bay*side)
		var square := PackedVector2Array([a,a+Vector2(side,0),a+Vector2.ONE*side,a+Vector2(0,side)])
		return Geometry2D.intersect_polygons(square,outline())

	# Triangles of such a piece that face the sky.
	static func faces(piece: PackedVector2Array) -> PackedInt32Array:
		var found := Geometry2D.triangulate_polygon(piece)
		for n in range(0,found.size(),3):
			if (piece[found[n+1]]-piece[found[n]]).cross(piece[found[n+2]]-piece[found[n]])>0.: continue
			var other := found[n+1]
			found[n+1] = found[n+2]
			found[n+2] = other
		return found

	func holds(p: Vector2) -> bool:
		var d := p-at
		return d.length()<edge(d.angle())


## Water with its middle in one bay. `terrain` is the ground of the plan.
static func find(terrain, bay: Vector2i) -> Array[Pond]:
	const BAY := 256
	var found: Array[Pond] = []
	if not terrain.field.wet or not terrain.scarred(bay): return found
	var climate: PackedFloat32Array = terrain.climate(bay)
	var share := smoothstep(DAMP.x,DAMP.y,climate[2])
	if share<=0. or climate[1]<FROST: return found
	var area := Rect2(Vector2(terrain._origin+bay*BAY),Vector2.ONE*BAY)
	var craters: Array[Field.Crater] = terrain.field.craters(area,terrain._origin,terrain._site,Field.BOMB)
	for c in craters:
		if c.kind==Field.HYDROGEN or not area.has_point(Vector2(c.x,c.z)) or fposmod(c.id*.00137,1.)>=share: continue
		# None on the steep sides of a larger one.
		if craters.any(func(o: Field.Crater) -> bool: return o.kind>=Field.NUKE and o.kind>c.kind and Vector2(o.x-c.x,o.z-c.z).length()<o.radius*1.1): continue
		var pond := Pond.new()
		pond.at = Vector2(c.x-terrain._origin.x,c.z-terrain._origin.y)
		pond.kind = c.kind
		var most: float = c.radius*REACH
		# The ground of a neighbouring plan is not known here.
		if not Rect2(Vector2.ZERO,Vector2.ONE*4096.).grow(-most-2.).has_point(pond.at): continue
		pond.level = terrain.height(pond.at.x,pond.at.y)+DEPTH[c.kind]
		if c.kind>=Field.NUKE: _sink(pond,c.radius,terrain)
		if pond.level<2.: continue
		var rays := [0,12,20,28,56][c.kind] as int
		var step := maxf(.5,c.radius*.02)
		var low := INF
		var open := 0 # Rays without a shore.
		for n in rays:
			var way := Vector2.from_angle(n*TAU/rays)
			var r := step
			while r<most and terrain.height(pond.at.x+way.x*r,pond.at.y+way.y*r)<pond.level: r += step
			# Churned mud of the wide ones may stand out as an island.
			if c.kind>=Field.NUKE:
				for m in range(int(r/step),int(most/step)+1):
					var h: float = terrain.height(pond.at.x+way.x*m*step,pond.at.y+way.y*m*step)
					if h>pond.level+.7: break
					if h<pond.level: r = maxf(r,m*step+step)
			if r>=most: open += 1
			pond.shore.append(minf(r,most))
			low = minf(low,r)
		# A later crater next to this one broke its bowl open.
		if low<c.radius*.08 or low>=most or open>(rays/8 if c.kind>=Field.NUKE else 0): continue
		found.append(pond)
	return found


## The lake of a hydrogen crater. It lies across many bays, and all of them know it.
static func basin(field: Field, middle: Vector2) -> Pond:
	var pond := Pond.new()
	pond.at = middle
	pond.level = field.lake()
	pond.kind = Field.HYDROGEN
	for n in 144: pond.shore.append(field.shore(n*TAU/144.))
	return pond


# The land below a wide crater was never level. Its lake lies at the lowest place.
static func _sink(pond: Pond, radius: float, terrain) -> void:
	var middle := pond.at
	var least := INF
	for j in range(-8,9):
		for i in range(-8,9):
			var p := middle+Vector2(i,j)*radius*.06
			if p.distance_to(middle)>radius*.5: continue
			var sum := 0.
			for d: Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN]: sum += terrain.height(p.x+d.x*radius*.06,p.y+d.y*radius*.06)
			if sum>=least: continue
			least = sum
			pond.at = p
	pond.level = least/5.+DEPTH[pond.kind]


## Lifts the ground that carries a traveller. `corner` is that of the bay in the plan.
static func shallow(ponds: Array, faces: PackedVector3Array, corner: Vector2) -> void:
	for pond in ponds:
		if pond.kind<Field.NUKE: continue
		var low: float = pond.level-WADE
		for i in faces.size():
			if faces[i].y<low and pond.holds(corner+Vector2(faces[i].x,faces[i].z)): faces[i].y = low


## Triangles of a sheet: a middle, a ring half way and the shore. COLOR.r is
## the depth over 5 m, as park_water.gdshader wants it.
static func lay(pond: Pond, terrain, bay: Vector2i, v: PackedVector3Array, ink: PackedColorArray, index: PackedInt32Array) -> void:
	if pond.kind==Field.HYDROGEN:
		for j in 4:
			for i in 4:
				for piece in pond.within(bay*4+Vector2i(i,j),64):
					var from := v.size()
					for p in piece:
						v.append(Vector3(p.x,pond.level,p.y))
						ink.append(Color(clampf((pond.level-terrain.height(p.x,p.y))/5.,0.,1.),0.,0.,1.))
					for n in Pond.faces(piece): index.append(from+n)
		return
	var first := v.size()
	var rays := pond.shore.size()
	for ring: float in [0.,.55,1.]:
		for n in (1 if ring==0. else rays):
			var p := pond.at+Vector2.from_angle(n*TAU/rays)*pond.shore[n]*ring
			v.append(Vector3(p.x,pond.level,p.y))
			ink.append(Color(clampf((pond.level-terrain.height(p.x,p.y))/5.,0.,1.) if ring<1. else 0.,0.,0.,1.))
	for n in rays:
		var a := first+1+n
		var b := first+1+(n+1)%rays
		index.append_array(PackedInt32Array([first,a,b,a,a+rays,b,b,a+rays,b+rays]))
