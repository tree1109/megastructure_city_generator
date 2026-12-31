extends RefCounted
## L0/L1. Metres stay in signed 64-bit integers until converted to a cell-local fraction.
const VERSION := 3
const DEFAULT_SEED := 114514
const NOISE_VERSION := 1
const WIDTH := 1<<22
const HALF := WIDTH>>1
const LENGTH := 1073741824000
const SECTIONS := LENGTH/WIDTH
const X_LIMIT := LENGTH>>1
const FIELDS := ["地表高程","年均溫度","濕潤度","巨構覆蓋潛勢","文明發展潛勢","歷史破壞潛勢"]
const UNITS := ["m","°C","%","%","%","%"]
const LOW := [-3000.,-40.,0.,0.,0.,0.]
const HIGH := [5000.,40.,100.,100.,100.,100.]
const GRAD := [Vector2.RIGHT,Vector2.LEFT,Vector2.UP,Vector2.DOWN,
	Vector2(.7071,.7071),Vector2(-.7071,.7071),Vector2(.7071,-.7071),Vector2(-.7071,-.7071)]
const OCTAVES := [1.,.48,.22]
const SWAY := 650.*1.7*1.42 # All octaves at the length of a diagonal.
const Trial := preload("res://scripts/world/ring/trial_land.gd")
# Marks the world with the trial land. Lattices only read the low 32 bits of a
# seed, so all their noise stays, while everything kept by seed is kept apart.
# hash([seed,…]) reads the mark too: names and landmarks take plain() instead,
# small street details may differ from the real world.
const TRIAL := 1<<32
var world_seed: int
var _grad := PackedVector2Array(GRAD) # Without a Variant for each.
var land: Trial # Surveyed ground of the trial region, null in the real world.


func _init(value: int) -> void:
	assert(plain(value)>=0 and plain(value)<=2147483647 and value>>33==0)
	world_seed = value
	if value & TRIAL: land = Trial.shared()


# The seed as people know it.
static func plain(value: int) -> int:
	return value & ~TRIAL


static func caption(value: int) -> String:
	return "%d · 新地形試走區"%plain(value) if value & TRIAL else str(value)


static func along(x: int) -> int:
	var u := posmod(x,LENGTH)
	return u-LENGTH if u>=X_LIMIT else u


# Signed metres from a coordinate to the one physical dividing wall.
static func wall_offset(x: int) -> int:
	return along(-X_LIMIT-along(x))


# Stable spatial identity for preview, prefetch and future streaming. Coordinates
# are integer metres. Never store an absolute X or a fine index in Vector2i.
class Chunk:
	var seed_value: int
	var span: int
	var level := 0
	var ix: int
	var iz: int
	var start_x: int
	var start_z: int
	var key: String

	@warning_ignore("integer_division")
	func _init(value: int, world_x: int, world_z: int, metres: int) -> void:
		assert(metres>0 and metres<=WIDTH and (metres & (metres-1))==0)
		while WIDTH>>level>metres: level += 1
		span = metres
		seed_value = value
		var x := posmod(world_x,LENGTH)
		if x>=X_LIMIT: x -= LENGTH
		var z := clampi(world_z,-HALF,HALF-1)+HALF
		start_x = x-posmod(x,span)
		# Z IDs count from the lower wall. Child IDs are always 2*i or 2*i+1.
		start_z = z-posmod(z,span)-HALF
		ix = start_x/span
		iz = z/span
		key = "%d/%d/%d/%d/%d"%[VERSION,value,level,ix,iz]

	func center_x() -> int:
		return start_x+(span>>1)

	func center_z() -> int:
		return start_z+(span>>1)

	func neighbour(d: Vector2i) -> Chunk:
		var z := start_z+d.y*span
		if z>=HALF or z+span<=-HALF: return null
		return Chunk.new(seed_value,start_x+d.x*span,z,span)

	func parent() -> Chunk:
		if level==0: return null
		return Chunk.new(seed_value,start_x,start_z,span<<1)

	func children() -> Array[Chunk]:
		var result: Array[Chunk] = []
		if span>1:
			var half := span>>1
			for dz in 2:
				for dx in 2:
					result.append(Chunk.new(seed_value,start_x+dx*half,start_z+dz*half,half))
		return result


static func across(z: int) -> int:
	return clampi(z,-HALF,HALF)


# Stable, independent streams for each purpose and octave. Only cell indices
# enter Vector3i. Even the finest octave fits in a signed 32-bit component.
func sub_seed(channel: int, cell_m: int) -> int:
	return hash(Vector3i(world_seed,channel ^ ((NOISE_VERSION-1)<<16),cell_m)) & 0x7fffffff


@warning_ignore("integer_division")
func _noise(x: int, z: int, cell: int, channel: int) -> float:
	# Lattice hashes and fractions must remain nonnegative for negative X.
	x = posmod(x,LENGTH)
	var ix := x/cell
	var iz := (z-posmod(z,cell))/cell
	var nx := (ix+1)%(LENGTH/cell)
	var key := sub_seed(channel,cell)
	var u := float(x%cell)/cell
	var v := float(posmod(z,cell))/cell
	var low: Vector2 = GRAD[hash(Vector3i(ix,iz,key)) & 7]
	var low_next: Vector2 = GRAD[hash(Vector3i(nx,iz,key)) & 7]
	var high: Vector2 = GRAD[hash(Vector3i(ix,iz+1,key)) & 7]
	var high_next: Vector2 = GRAD[hash(Vector3i(nx,iz+1,key)) & 7]
	var a := u*u*u*(u*(u*6.-15.)+10.)
	var b := v*v*v*(v*(v*6.-15.)+10.)
	return lerpf(
		lerpf(low.dot(Vector2(u,v)),low_next.dot(Vector2(u-1.,v)),a),
		lerpf(high.dot(Vector2(u,v-1.)),high_next.dot(Vector2(u-1.,v-1.)),a),b)


# Three octaves, as _noise would give them. Every page and plan waits for this
# sum, so the lattice and the mixing are written out in place.
@warning_ignore("integer_division")
func _field(x: int, z: int, cell: int, channel: int) -> float:
	# Phase offsets avoid synchronised zeroes on the grid across channels.
	var phase := sub_seed(channel,0)
	x = posmod(along(x+phase%cell),LENGTH)
	# Keep the existing seed's terrain anchored while extending both rims.
	z += 2048000+((phase>>8)%cell)
	var stream := channel ^ ((NOISE_VERSION-1)<<16)
	var grad := _grad
	var sum := 0.
	for share: float in OCTAVES:
		var key := hash(Vector3i(world_seed,stream,cell)) & 0x7fffffff
		var left := posmod(z,cell)
		var ix := x/cell
		var iz := (z-left)/cell
		var nx := (ix+1)%(LENGTH/cell)
		var u := float(x%cell)/cell
		var v := float(left)/cell
		var a := u*u*u*(u*(u*6.-15.)+10.)
		var low := grad[hash(Vector3i(ix,iz,key)) & 7].dot(Vector2(u,v))
		low += (grad[hash(Vector3i(nx,iz,key)) & 7].dot(Vector2(u-1.,v))-low)*a
		var high := grad[hash(Vector3i(ix,iz+1,key)) & 7].dot(Vector2(u,v-1.))
		high += (grad[hash(Vector3i(nx,iz+1,key)) & 7].dot(Vector2(u-1.,v-1.))-high)*a
		sum += share*(low+(high-low)*(v*v*v*(v*(v*6.-15.)+10.)))
		cell >>= 1
	return sum


func height_at(x: int, z: int) -> float:
	if land and land.covers(x,z): return land.height_at(x,z)
	return _relief(x,z,_field(x,z,1024000,1))


func _relief(x: int, z: int, land: float) -> float:
	# Ridges only rise from land. The deep sea goes without looking for them.
	var ridge := 0. if land<=-.1 else maxf(0.,.45-absf(_field(x,z,256000,2)))*3400.*smoothstep(-.1,.4,land)
	return clampf(350.+land*5300.+ridge+_field(x,z,128000,3)*650.,-3000.,5000.)


## Whether height_at is above the sea. Mostly the first field settles it: the
## last one moves the ground by less than SWAY either way.
func rises(x: int, z: int) -> bool:
	if land and land.covers(x,z): return land.height_at(x,z)>0.
	var land := _field(x,z,1024000,1)
	var ground := 350.+land*5300.
	if ground>SWAY: return true
	if land<=-.1 and ground< -SWAY: return false
	return _relief(x,z,land)>0.


# The first value of sample_at alone, in the same single precision.
func ground_at(x_m: int, z_m: int) -> float:
	return Vector2(height_at(along(x_m),across(z_m)),0.).x


## How far a place was settled, from the fourth and fifth value of sample_at in
## the same precision, or -1 where the first one is below `least`.
func development_at(x_m: int, z_m: int, least: float) -> float:
	var x := along(x_m)
	var z := across(z_m)
	var height := height_at(x,z)
	if Vector2(height,0.).x<least: return -1.
	var latitude := absf(float(z)/HALF)
	var temp := clampf(31.-49.*latitude*latitude-.0055*maxf(height,0.)+_field(x,z,512000,4)*19.,-40.,40.)
	var wet := clampf(.52+_field(x,z,512000,5)*.96-height*.000065,0.,1.)
	var m := _settled(x,z,height,temp,wet)
	return (m.x*.48+m.y*.52)*.01


# Cover and development in percent.
func _settled(x: int, z: int, height: float, temp: float, wet: float) -> Vector2:
	var habitable := (1.-smoothstep(5.,39.,absf(temp-16.)))*smoothstep(.04,.45,wet)
	var land_factor := smoothstep(-300.,120.,height)
	# Nobody builds a city across the high ranges of the trial land.
	if land: land_factor *= land.settled(x,z)
	var civ := land_factor*clampf(.25+habitable*.50+_field(x,z,512000,6)*.85,0.,1.)
	var cover := land_factor*smoothstep(.22,.94,civ+_field(x,z,256000,7)*.62)
	return Vector2(cover*100.,civ*100.)


func sample_at(x_m: int, z_m: int) -> PackedFloat32Array:
	var x := along(x_m)
	var z := across(z_m)
	var latitude := absf(float(z)/HALF)
	var height := height_at(x,z)
	var temp := clampf(31.-49.*latitude*latitude-.0055*maxf(height,0.)+_field(x,z,512000,4)*19.,-40.,40.)
	var wet := clampf(.52+_field(x,z,512000,5)*.96-height*.000065,0.,1.)
	var built := _settled(x,z,height,temp,wet)
	var damage := clampf(.19+wet*.30+_field(x,z,256000,8)*.93,0.,1.)
	return PackedFloat32Array([height,temp,wet*100.,built.x,built.y,damage*100.])
