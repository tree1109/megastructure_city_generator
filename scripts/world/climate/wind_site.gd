extends RefCounted
## How the megastructure around one position changes the wind. Reads finished
## plans only and never generates or changes them.
const BAY := 256.
const SIDE := 16
const RAYS := 4 # Bays searched towards the open air.
const DIRECTIONS := [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]

var pass_through := Vector2.ONE # Share of the X and Z wind that remains.
var cover := 0. # 1 below a slab.
var city := 0. # 1 close above a slab or below one. Cloud keeps off here.
var well := 0. # 1 in a gap open to the sky between tall slabs.
var brink := Vector4.ZERO # Nearness of a drop towards -X, +X, -Z, +Z.


# Extra speed where the wind arrives over a slab edge.
func edge(v: Vector2) -> float:
	if v.length()<.01: return 0.
	var from := -v.normalized()
	return clampf(maxf(0.,-from.x)*brink.x+maxf(0.,from.x)*brink.y+maxf(0.,-from.y)*brink.z+maxf(0.,from.y)*brink.w,0.,1.)


## Reader for one finished plan. Keep it while the observer stays in the plan.
class Survey:
	var history
	var _slabs := {}


	func _init(plan) -> void:
		history = plan


	# Surviving slab heights, lowest first. Beyond the known margin of a plan
	# its last column continues, so loaded neighbours never change the answer.
	func slabs(i: int, k: int) -> PackedInt32Array:
		var key := Vector2i(clampi(i,-1,SIDE),clampi(k,-1,SIDE))
		if _slabs.has(key): return _slabs[key]
		var result := PackedInt32Array()
		for y in history.city.plan.volume.surrounding_cell(key.x,key.y).floors:
			if not history.fallen.has(Vector3i(key.x,y,key.y)): result.append(y)
		_slabs[key] = result
		return result


	# First slab above eye level, or INF below the open sky.
	func roof(i: int, k: int, y: float) -> float:
		for f in slabs(i,k):
			if f-y>1.: return f
		return INF


	func floor_below(i: int, k: int, y: float) -> float:
		var best := -INF
		for f in slabs(i,k):
			if f-y<=1.: best = f
		return best


	# Values at a bay centre: X share, Z share, cover, well.
	func _bay(i: int, k: int, y: float) -> Vector4:
		var over := roof(i,k,y)
		if over==INF:
			var walls := 0.
			for d: Vector2i in DIRECTIONS:
				if roof(i+d.x,k+d.y,y)<INF: walls += .25
			var closed := smoothstep(.45,1.,walls)
			var share := lerpf(1.,.35,closed)
			return Vector4(share,share,0.,closed)
		var terrain: float = history.city.plan.volume.surrounding_cell(clampi(i,-1,SIDE),clampi(k,-1,SIDE)).terrain
		# High ceilings let the wind reach deeper.
		var reach := clampf((over-maxf(floor_below(i,k,y),terrain))*2.5,160.,700.)
		var ends := []
		for d: Vector2i in DIRECTIONS:
			var n := 1
			while n<=RAYS and roof(i+d.x*n,k+d.y*n,y)<INF: n += 1
			ends.append(exp(-(n-.75)*BAY/reach))
		return Vector4(_duct(ends[0],ends[1]),_duct(ends[2],ends[3]),1.,0.)


	# Both ends open form a duct. A single open end only breathes.
	static func _duct(a: float, b: float) -> float:
		return .05+1.1*minf(a,b)+.3*absf(a-b)


	# A drop beside the slab that carries a bay.
	func _drop(i: int, k: int, y: float, d: Vector2i) -> float:
		var stand := floor_below(i,k,y)
		return float(stand>-INF and roof(i,k,y)==INF and roof(i+d.x,k+d.y,y)==INF and floor_below(i+d.x,k+d.y,y)<stand-40.)


	# The same band above the ground as in cloud_march.glsl.
	func _inhabited(i: int, k: int, y: float) -> float:
		if roof(i,k,y)<INF: return 1.
		return 1.-smoothstep(30.,190.,y-floor_below(i,k,y))


	# `p` is local to the 4096 m plan. Bay values blend between their centres,
	# so walking or flying past slabs never meets a sudden change.
	func at(p: Vector3):
		var site = new_site()
		var u := Vector2(p.x,p.z)/BAY-Vector2(.5,.5)
		var c := Vector2i(floori(u.x),floori(u.y))
		var t := u-Vector2(c)
		var sum := _bay(c.x,c.y,p.y).lerp(_bay(c.x+1,c.y,p.y),t.x).lerp(_bay(c.x,c.y+1,p.y).lerp(_bay(c.x+1,c.y+1,p.y),t.x),t.y)
		site.pass_through = Vector2(sum.x,sum.y)
		site.cover = sum.z
		site.well = sum.w
		site.city = lerpf(lerpf(_inhabited(c.x,c.y,p.y),_inhabited(c.x+1,c.y,p.y),t.x),lerpf(_inhabited(c.x,c.y+1,p.y),_inhabited(c.x+1,c.y+1,p.y),t.x),t.y)
		var i := floori(p.x/BAY)
		var k := floori(p.z/BAY)
		var face := [p.x-i*BAY,(i+1)*BAY-p.x,p.z-k*BAY,(k+1)*BAY-p.z]
		for n in 4:
			if face[n]>56.: continue
			var d: Vector2i = DIRECTIONS[n]
			var drop := lerpf(_drop(i,c.y,p.y,d),_drop(i,c.y+1,p.y,d),t.y) if n<2 else lerpf(_drop(c.x,k,p.y,d),_drop(c.x+1,k,p.y,d),t.x)
			site.brink[n] = drop*(1.-smoothstep(8.,56.,face[n]))
		return site


	static func new_site():
		return load("res://scripts/world/climate/wind_site.gd").new()
