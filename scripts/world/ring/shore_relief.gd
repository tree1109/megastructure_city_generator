extends RefCounted
## Local relief of the bays that the waterline or a river can cross, for pages without
## their exact terrain. The bays share their corners with the coarse grid. The
## bumps vanish there, so that grid alone draws a coast without a single bay.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Volume := Terrain.Volume
const Ring := Terrain.Ring
const BAY := Volume.BAY
const SIDE := Volume.SIDE
# Ground this far from sea level keeps its coarse shape. Below RELIEF nothing
# is held back, so land and water agree with the exact terrain.
const FADE := 30.
var steps: int # Cells along a bay.
var step: int
var front: Terrain.Field # Old front with craters large enough to show.
var bays := {} # Heights of (steps+1)^2 points by bay.


static func wet(a: float, b: float, c: float, d: float) -> bool:
	return minf(minf(a,b),minf(c,d))<FADE and maxf(maxf(a,b),maxf(c,d))>-FADE


# `corner` returns the coarse height of a bay corner. Only a page with its
# `volume` knows the roadbeds and yards that lie flat.
func _init(world: Ring, start_x: int, start_z: int, corner: Callable, cells: int, volume: Volume = null) -> void:
	assert(not volume or cells==Terrain.DIV)
	steps = cells
	step = BAY/cells
	var key := Terrain.relief_key(world)
	var wide := SIDE*steps+1
	var low := PackedFloat32Array() # Of those craters, on the same points.
	if volume:
		front = Terrain.Field.reaching(world,start_x,start_z,SIDE*BAY)
		if front: low = Terrain.large(front,volume.standing(front),front.shift(start_x,start_z),Vector2i.ZERO,step,wide,wide*wide)
	var known := PackedFloat32Array() # Neighbours share the points between them.
	var grading := PackedFloat32Array()
	var levelled := PackedFloat32Array()
	for z in SIDE:
		for x in SIDE:
			var a: float = corner.call(x,z)
			var b: float = corner.call(x+1,z)
			var c: float = corner.call(x,z+1)
			var d: float = corner.call(x+1,z+1)
			var river := world.land!=null and world.land.flows(Ring.along(start_x+x*BAY),start_z+z*BAY)
			var pitted := false
			if front:
				for j in steps+1: for i in steps+1: if low[(z*steps+j)*wide+x*steps+i]!=0.: pitted = true
			if not river and not pitted and not wet(a,b,c,d): continue
			if known.is_empty():
				known.resize(wide*wide)
				known.fill(NAN)
				if volume: grading = Terrain.grades(volume,Vector2i.ZERO,Vector2i.ONE*(wide-1))
				if volume and world.land: levelled = Terrain.lots(volume,Vector2i.ZERO,Vector2i.ONE*(wide-1))
			var out := PackedFloat32Array()
			for j in steps+1:
				for i in steps+1:
					var at := (z*steps+j)*wide+x*steps+i
					if is_nan(known[at]):
						var u := float(i)/steps
						var base := lerpf(lerpf(a,b,u),lerpf(c,d,u),float(j)/steps)
						var share := 1.-smoothstep(Volume.RELIEF,FADE,absf(base))
						var h := base
						if share>0.:
							var graded := grading[at] if volume else 1.
							if graded>0.: h += graded*Terrain.bumps(world,Ring.along(start_x+x*BAY+i*step),start_z+z*BAY+j*step+Ring.HALF,key)
							if volume: h = _pad(volume,Vector2i(x*steps+i,z*steps+j),h)
							h = lerpf(base,h,share)
						if river: h = Terrain.dig(world,Ring.along(start_x+x*BAY+i*step),start_z+z*BAY+j*step,h,levelled[at] if volume else 1.)
						if volume: h = volume.trunks.level(Vector2(x*steps+i,z*steps+j)*step,h)
						known[at] = h+low[at] if front else h
					out.append(known[at])
			bays[Vector2i(x,z)] = out


func _pad(volume: Volume, at: Vector2i, h: float) -> float:
	var corner := Vector2i((Vector2(at)/steps).round())
	if not volume.pads.has(corner): return h
	return lerpf(volume.pads[corner],h,smoothstep(100.,128.,Vector2(at-corner*steps).length()*step))


# Same diagonal as the drawn triangles.
func height(bay: Vector2i, p: Vector2) -> float:
	var h: PackedFloat32Array = bays[bay]
	var q := (p-Vector2(bay*BAY))/step
	var i := clampi(int(q.x),0,steps-1)
	var j := clampi(int(q.y),0,steps-1)
	var u := q.x-i
	var v := q.y-j
	var n := j*(steps+1)+i
	if u+v<=1.: return h[n]*(1.-u-v)+h[n+1]*u+h[n+steps+1]*v
	return h[n+steps+2]*(u+v-1.)+h[n+1]*(1.-v)+h[n+steps+1]*(1.-u)
