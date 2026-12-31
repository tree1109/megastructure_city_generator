extends RefCounted
## Surveyed ground of the trial region: heights and materials every 256 m, worked
## out beforehand for seed 114514. It meets the formula of the ring at its rim.
## Read only once loaded, so all threads share one copy.
const SEED := 114514
const STEP := 256
const CELLS := 1280
const ROW := CELLS+1
const SPAN := CELLS*STEP
const WIDE := 4096 # Metres between two samples of the room for cities.
const X := -2244608 # World metres of the low corner.
const Z := -1318912
const LENGTH := 1073741824000 # Of the ring, as in ring_world.gd.
# Numbers of a piece of river: from, to, levels, half widths, ways, seconds since
# the spring modulo an hour, metres per second.
const RUN := 16
const FALL := 12. # Water this fast drops over an edge.
const CLEAR := 5.5 # Least height of a road over water,
const RISE := .045 # and how steeply it comes up to that.
const BANK := 96. # Metres from the water to ground that no river shapes.
const PAGE := 4096
const HEARD := 256. # A river carries this far,
const ROAR := 1800. # a waterfall much farther.
const COLD := -20. # Temperatures at sea level are stored from here
const WARMTH := 60. # over this range.
const LAPSE := .0055 # Degrees per metre, as in RingWorld.sample_at().
const SAND := Color(.43,.35,.225) # Linear.
const ROCK := Color(.088,.082,.076)
const SNOW := Color(.74,.79,.84)
# Places worth a visit: name, X, Z, yaw, pitch, metres above the ground.
const SPOTS := [
	["高山",-1955968,-1203840,-1.57,0.,45.],
	["河谷",-1960320,-1225600,-1.96,-.12,200.],
	["大河",-2096240,-1162841,2.2,-.15,300.],
	["瀑布",-1968734,-1203808,-1.96,-.02,50.],
	["湖",-2005504,-1127424,-2.36,-.1,60.],
	["丘陵",-2015616,-1199488,-1.96,-.1,200.],
	["沙灘",-2134656,-1053568,1.9,-.2,150.],
	["破碎海岸",-2196608,-1226880,-2.36,-.18,350.],
]
static var _shared: RefCounted
static var _gate := Mutex.new()
var heights: PackedFloat32Array
var ground: PackedByteArray # Sand, local relief, warmth and rock by corner.
var height_image: Image
var ground_image: Image
var settle: PackedByteArray # Room for cities, every 4096 m.
var settle_image: Image
var water_image: Image # Share of the ground under rivers.
var runs: PackedFloat32Array # Pieces of river. Metres count from the low corner.
var lakes: Dictionary[int,float] = {} # Levels by bay, wherever a lake touches one.
var falls := PackedInt32Array() # Pieces that drop.
var _bays := {} # Pieces that shape a bay, by row and column.
var _pages := {} # Pieces that start on a page of 4096 m.
var _textures: Array[Texture2D] = []


static func shared() -> RefCounted:
	_gate.lock()
	if not _shared:
		var made := new()
		made.height_image = load("res://assets/world/trial_land_height.res")
		made.ground_image = load("res://assets/world/trial_land_ground.res")
		made.settle_image = load("res://assets/world/trial_land_settle.res")
		made.settle = made.settle_image.get_data()
		made.heights = made.height_image.get_data().to_float32_array()
		made.ground = made.ground_image.get_data()
		made.water_image = load("res://assets/world/trial_land_water.res")
		made.runs = (load("res://assets/world/trial_land_rivers.res") as Image).get_data().to_float32_array()
		made._sort_runs()
		var pools := (load("res://assets/world/trial_land_lakes.res") as Image).get_data().to_float32_array()
		for n in range(0,pools.size(),3): made.lakes[int(pools[n+1])*CELLS+int(pools[n])] = pools[n+2]
		_shared = made
	_gate.unlock()
	return _shared


func covers(x: int, z: int) -> bool:
	return z>=Z and z<Z+SPAN and posmod(x-X,LENGTH)<SPAN


# Exact on every bay corner and straight between them, like the bays themselves.
@warning_ignore("integer_division")
func height_at(x: int, z: int) -> float:
	x = posmod(x-X,LENGTH)
	z -= Z
	var n := z/STEP*ROW+x/STEP
	var u := float(x%STEP)/STEP
	return lerpf(lerpf(heights[n],heights[n+1],u),lerpf(heights[n+ROW],heights[n+ROW+1],u),float(z%STEP)/STEP)


# One material channel from 0 to 1.
@warning_ignore("integer_division")
func _channel(x: int, z: int, channel: int) -> float:
	x = posmod(x-X,LENGTH)
	z -= Z
	var n := (z/STEP*ROW+x/STEP)*4+channel
	var u := float(x%STEP)/STEP
	return lerpf(lerpf(ground[n],ground[n+4],u),lerpf(ground[n+ROW*4],ground[n+ROW*4+4],u),float(z%STEP)/STEP)/255.


# Share of the local relief.
func rolling(x: int, z: int) -> float:
	return _channel(x,z,1) if covers(x,z) else 1.


@warning_ignore("integer_division")
func settled(x: int, z: int) -> float:
	if not covers(x,z): return 1.
	x = posmod(x-X,LENGTH)
	z -= Z
	var n := z/WIDE*(SPAN/WIDE+1)+x/WIDE
	var u := float(x%WIDE)/WIDE
	var row := SPAN/WIDE+1
	return lerpf(lerpf(settle[n],settle[n+1],u),lerpf(settle[n+row],settle[n+row+1],u),float(z%WIDE)/WIDE)/255.


# Every point a piece can shape lies in one of its bays, so rivers never reach
# the border of a bay without any.
func _sort_runs() -> void:
	for n in range(0,runs.size(),RUN):
		if runs[n+14]>FALL: falls.append(n)
		var reach := maxf(runs[n+6],runs[n+7])+BANK
		var a := Vector2(minf(runs[n],runs[n+2]),minf(runs[n+1],runs[n+3]))-Vector2.ONE*reach
		var b := Vector2(maxf(runs[n],runs[n+2]),maxf(runs[n+1],runs[n+3]))+Vector2.ONE*reach
		for j in range(maxi(0,floori(a.y/STEP)),mini(CELLS-1,floori(b.y/STEP))+1):
			for i in range(maxi(0,floori(a.x/STEP)),mini(CELLS-1,floori(b.x/STEP))+1):
				var key := j*CELLS+i
				if not _bays.has(key): _bays[key] = PackedInt32Array()
				_bays[key].append(n)
		var page := Vector2i(floori(runs[n]/PAGE),floori(runs[n+1]/PAGE))
		if not _pages.has(page): _pages[page] = PackedInt32Array()
		_pages[page].append(n)


# Does a river or a lake shape the bay with this point?
@warning_ignore("integer_division")
func flows(x: int, z: int) -> bool:
	if not covers(x,z): return false
	var bay := (z-Z)/STEP*CELLS+posmod(x-X,LENGTH)/STEP
	return _bays.has(bay) or lakes.has(bay)


# Level of the lake in this bay, far below everything without one.
@warning_ignore("integer_division")
func lake(x: int, z: int) -> float:
	return lakes.get((z-Z)/STEP*CELLS+posmod(x-X,LENGTH)/STEP,-INF) if covers(x,z) else -INF


# Is this place in a lake or closer than `room` to a river?
func drowned(x: int, z: int, room := 0.) -> bool:
	return covers(x,z) and (height_at(x,z)<lake(x,z)+minf(room,3.) or river(x,z).x<room)


# The nearest river: metres to its water, negative inside, its level and half width.
# `part` is what the whole metres leave out.
@warning_ignore("integer_division")
func river(x: int, z: int, part := Vector2.ZERO) -> Vector3:
	var best := Vector3(INF,0.,1.)
	if not covers(x,z): return best
	x = posmod(x-X,LENGTH)
	z -= Z
	var near = _bays.get(z/STEP*CELLS+x/STEP)
	if near==null: return best
	for n: int in near:
		var t := _foot(n,x+part.x,z+part.y)
		var half := lerpf(runs[n+6],runs[n+7],t)
		var gap := Vector2(x+part.x-lerpf(runs[n],runs[n+2],t),z+part.y-lerpf(runs[n+1],runs[n+3],t)).length()-half
		if gap>=best.x: continue
		# The rock beside a waterfall is as high as its edge.
		best = Vector3(gap,lerpf(runs[n+4],runs[n+5],0. if gap>0. and runs[n+14]>FALL else t),half)
	return best


# Share of the way along a piece that is closest to a point of the region.
func _foot(n: int, x: float, z: float) -> float:
	var dx := runs[n+2]-runs[n]
	var dz := runs[n+3]-runs[n+1]
	return clampf(((x-runs[n])*dx+(z-runs[n+1])*dz)/maxf(dx*dx+dz*dz,1.),0.,1.)


# What to hear here: closeness of a river from 0 to 1, its speed, and closeness of
# a waterfall. `y` is the height of the listener.
@warning_ignore("integer_division")
func murmur(x: int, y: float, z: int) -> Vector3:
	var heard := Vector3.ZERO
	if not covers(x,z): return heard
	x = posmod(x-X,LENGTH)
	z -= Z
	for n: int in _around(x,z):
		var t := _foot(n,x,z)
		var flat := maxf(0.,Vector2(x-lerpf(runs[n],runs[n+2],t),z-lerpf(runs[n+1],runs[n+3],t)).length()-lerpf(runs[n+6],runs[n+7],t))
		var gap := Vector2(flat,maxf(0.,y-lerpf(runs[n+4],runs[n+5],t))).length()
		var near := 40./(40.+gap)*(1.-smoothstep(150.,HEARD,gap))
		if near>heard.x:
			heard.x = near
			heard.y = lerpf(runs[n+14],runs[n+15],t)
	for n in falls:
		if absf(runs[n]-x)>ROAR or absf(runs[n+1]-z)>ROAR: continue
		var t := _foot(n,x,z)
		var gap := Vector3(x-lerpf(runs[n],runs[n+2],t),y-clampf(y,runs[n+5],runs[n+4]),z-lerpf(runs[n+1],runs[n+3],t)).length()-runs[n+6]
		heard.z = maxf(heard.z,150./(150.+maxf(gap,0.))*(1.-smoothstep(ROAR*.5,ROAR,gap)))
	return heard


# Pieces of the bays around a point of the region.
@warning_ignore("integer_division")
func _around(x: int, z: int) -> Dictionary:
	var found := {}
	for j in range(maxi(0,z/STEP-1),mini(CELLS-1,z/STEP+1)+1):
		for i in range(maxi(0,x/STEP-1),mini(CELLS-1,x/STEP+1)+1):
			for n: int in _bays.get(j*CELLS+i,[]): found[n] = true
	return found


# Ground with its river beds and banks.
func dig(h: float, x: int, z: int) -> float:
	var r := river(x,z)
	if r.x>=BANK: return h
	if r.x<0.:
		var off := 1.+r.x/r.z
		return minf(h,r.y-clampf(r.z*.05,2.5,9.)*(1.-off*off))
	if h<maxf(0.,lake(x,z)): return h
	return lerpf(r.y+1.2*minf(1.,r.x/24.),h,smoothstep(0.,BANK,r.x))


# Least height of a road here, so that it crosses water on a bridge.
func deck(x: int, z: int, part := Vector2.ZERO) -> float:
	var r := river(x,z,part)
	return maxf(r.y+CLEAR-RISE*maxf(r.x,0.) if r.x<BANK else -INF,lake(x,z)+CLEAR)


# Water of one page, or null. Metres count from the corner `x`, `z` of the page.
# UV holds seconds on the way and metres off the middle, UV2 the speed. Lakes stand
# still. `ground` returns the drawn height at a point of the page, for the falls.
@warning_ignore("integer_division")
func water_mesh(x: int, z: int, ground := Callable()) -> ArrayMesh:
	if not covers(x,z): return null
	var corner := Vector2i(posmod(x-X,LENGTH),z-Z)
	var sheet := Sheet.new()
	for n: int in _pages.get(corner/PAGE,[]):
		var from := Vector2(runs[n],runs[n+1])-Vector2(corner)
		var to := Vector2(runs[n+2],runs[n+3])-Vector2(corner)
		# A little under the banks, so no gap shows at the waterline.
		var a := Vector2(runs[n+8],runs[n+9]).orthogonal()*(runs[n+6]+16.)
		var b := Vector2(runs[n+10],runs[n+11]).orthogonal()*(runs[n+7]+16.)
		if runs[n+14]>FALL and ground.is_valid():
			_fall(sheet,n,from,to,a,b,ground)
			continue
		var first := sheet.points.size()
		sheet.row(from,a,runs[n+4],runs[n+12],runs[n+14])
		sheet.row(to,b,runs[n+5],runs[n+13],runs[n+15])
		sheet.indices.append_array(PackedInt32Array([first,first+2,first+1,first+1,first+2,first+3]))
	for j in PAGE/STEP:
		for i in PAGE/STEP:
			var bay := (corner.y/STEP+j)*CELLS+corner.x/STEP+i
			if not lakes.has(bay): continue
			var first := sheet.points.size()
			# A finger lower than the river that leaves it.
			for k in 4: sheet.add(Vector3((i+k%2)*STEP,lakes[bay]-.04,(j+k/2)*STEP),Vector2.ZERO,0.)
			sheet.indices.append_array(PackedInt32Array([first,first+1,first+2,first+1,first+3,first+2]))
	return sheet.mesh() if not sheet.indices.is_empty() else null


# Surfaces of one page while they grow.
class Sheet:
	var points := PackedVector3Array()
	var flow := PackedVector2Array()
	var state := PackedVector2Array()
	var indices := PackedInt32Array()

	func add(p: Vector3, course: Vector2, speed: float) -> void:
		points.append(p)
		flow.append(course)
		state.append(Vector2(speed,0.))

	func row(p: Vector2, side: Vector2, y: float, time: float, speed: float) -> void:
		for s: float in [1.,-1.]: add(Vector3(p.x+side.x*s,y,p.y+side.y*s),Vector2(time,side.length()*s),speed)

	func mesh() -> ArrayMesh:
		var normals := PackedVector3Array()
		normals.resize(points.size())
		normals.fill(Vector3.UP)
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = flow
		arrays[Mesh.ARRAY_TEX_UV2] = state
		arrays[Mesh.ARRAY_INDEX] = indices
		var made := ArrayMesh.new()
		made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		return made


# A sheet that shoots over the edge and then follows whatever rock is in its way.
func _fall(sheet: Sheet, n: int, from: Vector2, to: Vector2, a: Vector2, b: Vector2, ground: Callable) -> void:
	const ACROSS := 16
	var way := (to-from).normalized()
	var drop := runs[n+4]-runs[n+5]
	# Drawn a little further, as the rock can reach out below the edge.
	var span := from.distance_to(to)+40.
	var rows := ceili(span/5.)
	var first := sheet.points.size()
	for j in rows+1:
		var s := span*j/rows
		var share := s/from.distance_to(to)
		var level := runs[n+4]-drop*minf(1.,pow(share,1.6))
		var time := lerpf(runs[n+12],runs[n+13],share)
		for i in ACROSS+1:
			var off := 1.-2.*i/ACROSS
			var side := a.lerp(b,minf(share,1.))*off
			var p := from+way*s+side
			# Boulders under the edge part the water, see ring_sea.gdshader.
			var y := level+minf(drop*.05,2.2)*sin(side.length()*signf(off)*.21+n)*smoothstep(0.,.25,share)*(1.-smoothstep(.6,1.,share))
			# The thin edges run out below the banks.
			if absf(off)<.98: y = maxf(level,minf(ground.call(p)+.7-1.4*smoothstep(.75,.95,absf(off)),runs[n+4]))
			sheet.add(Vector3(p.x,y,p.y),Vector2(time,side.length()*signf(off)),14. if s<span-1. else 9.)
			if i==ACROSS or j==rows: continue
			var k := first+j*(ACROSS+1)+i
			sheet.indices.append_array(PackedInt32Array([k,k+ACROSS+1,k+1,k+1,k+ACROSS+1,k+ACROSS+2]))


# Feet of the waterfalls that start on a page, with half their width, and their height.
@warning_ignore("integer_division")
func plunges(x: int, z: int) -> Array[Transform3D]:
	var found: Array[Transform3D] = []
	if not covers(x,z): return found
	var corner := Vector2i(posmod(x-X,LENGTH),z-Z)
	for n: int in _pages.get(corner/PAGE,[]):
		if runs[n+14]<=FALL: continue
		var side := Vector2(runs[n+8],runs[n+9]).orthogonal()*runs[n+6]
		found.append(Transform3D(Basis(Vector3(side.x,0,side.y),Vector3(0,runs[n+4]-runs[n+5],0),Vector3(runs[n+8],0,runs[n+9])),
			Vector3(runs[n+2]-corner.x,runs[n+5],runs[n+3]-corner.y)))
	return found


# Too little soil for grass and trees, from 0 to 1.
func barren(x: int, z: int) -> float:
	if not covers(x,z): return 0.
	var h := height_at(x,z)
	var cold := COLD+WARMTH*_channel(x,z,2)-LAPSE*maxf(h,0.)
	return maxf(maxf(_channel(x,z,0),_channel(x,z,3)),1.-smoothstep(-6.,-3.,cold))


# Textures for the shaders. Call from the main thread.
func textures() -> Array[Texture2D]:
	if _textures.is_empty():
		for image: Image in [height_image,ground_image,settle_image,water_image]:
			var copy := image.duplicate() as Image
			copy.generate_mipmaps()
			_textures.append(ImageTexture.create_from_image(copy))
	return _textures


# `x` and `z` are the world metres at the origin of the material's frame.
func bind(material: ShaderMaterial, x: int, z: int) -> void:
	material.set_shader_parameter("land_ground",textures()[1])
	material.set_shader_parameter("land_corner",Vector2(posmod(X-x+(LENGTH>>1),LENGTH)-(LENGTH>>1),Z-z))
	material.set_shader_parameter("land_on",true)


# Same order of materials as trial_land.gdshaderinc. `ink` is linear.
func tint(ink: Color, x: int, z: int, height: float) -> Color:
	if not covers(x,z): return ink
	var cold := COLD+WARMTH*_channel(x,z,2)-LAPSE*maxf(height,0.)
	var rock := smoothstep(.1,.45,_channel(x,z,3))
	var made := ink.lerp(SAND,smoothstep(.3,.7,_channel(x,z,0))).lerp(ROCK,rock)
	made = made.lerp(SNOW,(1.-smoothstep(-7.,-3.,cold))*(1.-.95*rock))
	made.a = ink.a
	return made
