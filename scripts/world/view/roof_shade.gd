extends RefCounted
## Vertical shadow map for everything beyond the engine's cascades.
## Rasterize each merged plan once on the skyline worker. The noon star never
## leaves the zenith, so time of day only scales the result.
const CELL := 8.
const SIZE := 512
const WRAP := 8 # Toroidal layers. The skyline keeps at most 7 x 7 plans.
const EMPTY := -1000.
var layers := Texture2DArray.new()
var owners := {}
var heights: Dictionary[Vector2i,Image] = {} # CPU copies from the worker. No GPU readback for metering.
var revision := 0
var base := Vector2i.ZERO
var blank := Image.create_empty(SIZE,SIZE,false,Image.FORMAT_RH)
var materials: Array[ShaderMaterial] = []


func _init() -> void:
	blank.fill(Color(EMPTY,0,0))
	var images: Array[Image] = []
	images.resize(WRAP*WRAP)
	images.fill(blank)
	layers.create_from_images(images)


# Heights are interpolated on each triangle, keeping sloped roofs self-lit.
static func rasterize(vertices: PackedVector3Array, indices: PackedInt32Array, surfaces: PackedVector2Array, forest = null, start := 0, skips := PackedInt32Array(), bounds := PackedVector2Array()) -> Image:
	var top := PackedFloat32Array()
	top.resize(SIZE*SIZE)
	top.fill(EMPTY)
	# Level roofs by height, with the place of their first index.
	var level := PackedVector2Array()
	var sloped := PackedInt32Array()
	_collect(level,sloped,vertices,indices,surfaces,start,skips)
	level.sort()
	_flatten(top,level,vertices,indices)
	_cover(top,vertices,indices,sloped)
	if forest: _cover(top,forest.vertices,forest.coarse,range(0,forest.coarse.size(),3))
	if not bounds.is_empty(): _sun_floors(top,bounds)
	var image := Image.create_from_data(SIZE,SIZE,false,Image.FORMAT_RF,top.to_byte_array())
	image.convert(Image.FORMAT_RH)
	return image


# A conservative limit for rejecting whole views below solid decks. Compute
# it on the worker while the raster is still a packed array, before upload.
static func _sun_floors(top: PackedFloat32Array, bounds: PackedVector2Array) -> void:
	var side := roundi(sqrt(bounds.size()))
	var stride := SIZE/side
	for i in bounds.size():
		var first := (i/side*SIZE+i%side)*stride
		var low := INF
		for row in range(first,first+stride*SIZE,SIZE):
			for x in range(row,row+stride):
				low = minf(low,top[x])
			if low==EMPTY: break
		# Half-float roof heights round down by up to a few metres.
		bounds[i] = Vector2(low-4.,bounds[i].y)


# Nine tenths of a city are walls, slivers and undersides.
static func _collect(level: PackedVector2Array, sloped: PackedInt32Array, vertices: PackedVector3Array, indices: PackedInt32Array, surfaces: PackedVector2Array, start: int, skips: PackedInt32Array) -> void:
	var end := indices.size()
	var skip := 0
	var last := skips.size()
	var i := start
	while i<end:
		if skip<last and i==skips[skip]:
			i = skips[skip+1]
			skip += 2
			continue
		var first := indices[i]
		var a := vertices[first]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		if (b.x-a.x)*(c.z-a.z)-(b.z-a.z)*(c.x-a.x)>=8. and surfaces[first].x>=-1.5: # Terrain only receives shade.
			if a.y==b.y and a.y==c.y: level.append(Vector2(a.y,i))
			else: sloped.append(i)
		i += 3


static var FREE := _cells()


static func _cells() -> PackedInt32Array:
	var cells := PackedInt32Array()
	cells.resize((SIZE+1)*SIZE)
	for i in cells.size(): cells[i] = i
	return cells


# From the highest roof down, so whatever is filled stays. `free` leads from
# each cell to the next open one of its row, and `gaps` counts the open cells
# of each block. Together they skip hidden floors.
static func _flatten(top: PackedFloat32Array, level: PackedVector2Array, vertices: PackedVector3Array, indices: PackedInt32Array) -> void:
	if level.is_empty(): return
	const ROW := SIZE+1
	const SIDE := SIZE>>3
	var gaps := PackedInt32Array()
	gaps.resize(SIDE*SIDE)
	gaps.fill(64)
	var free := FREE.duplicate()
	for n in range(level.size()-1,-1,-1):
		var i := int(level[n].y)
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		var x0 := maxi(0,ceili(minf(a.x,minf(b.x,c.x))/CELL-.5))
		var x1 := mini(SIZE-1,floori(maxf(a.x,maxf(b.x,c.x))/CELL-.5))
		if x0>x1: continue
		var z0 := maxi(0,ceili(minf(a.z,minf(b.z,c.z))/CELL-.5))
		var z1 := mini(SIZE-1,floori(maxf(a.z,maxf(b.z,c.z))/CELL-.5))
		var hidden := true
		for z in range(z0>>3,(z1>>3)+1):
			for x in range(z*SIDE+(x0>>3),z*SIDE+(x1>>3)+1):
				if gaps[x]:
					hidden = false
					break
			if not hidden: break
		if hidden: continue
		var ux := b.x-a.x
		var uz := b.z-a.z
		var vx := c.x-a.x
		var vz := c.z-a.z
		var area := ux*vz-uz*vx
		var h := a.y
		# One line per edge bounds the cells of a row. All of them give way by a
		# ten-thousandth, as in _cover, so that no seam opens between neighbours.
		var slack := area*.0001
		var wz := uz-vz
		for z in range(z0,z1+1):
			var pz := (z+.5)*CELL-a.z
			var from := -INF
			var to := INF
			var row := z*ROW
			var first := pz*vx-slack
			if vz>0.: from = maxf(from,first/vz)
			elif vz<0.: to = minf(to,first/vz)
			elif first>0.: continue
			first = -pz*ux-slack
			if uz<0.: from = maxf(from,first/-uz)
			elif uz>0.: to = minf(to,first/-uz)
			elif first>0.: continue
			first = pz*(ux-vx)-area-slack
			if wz>0.: from = maxf(from,first/wz)
			elif wz<0.: to = minf(to,first/wz)
			elif first>0.: continue
			var at := row+maxi(x0,ceili((from+a.x)/CELL-.5))
			var end := row+mini(x1,floori((to+a.x)/CELL-.5))
			if at>end: continue
			while true:
				while free[at]!=at:
					free[at] = free[free[at]]
					at = free[at]
				if at>end: break
				top[at-z] = h
				free[at] = at+1
				gaps[(z>>3)*SIDE+((at-row)>>3)] -= 1
				at += 1


static func _cover(top: PackedFloat32Array, vertices: PackedVector3Array, indices: PackedInt32Array, starts: PackedInt32Array) -> void:
	for i in starts:
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		var ux := b.x-a.x
		var uz := b.z-a.z
		var vx := c.x-a.x
		var vz := c.z-a.z
		var area := ux*vz-uz*vx
		if area<8.: continue
		var x0 := maxi(0,ceili(minf(a.x,minf(b.x,c.x))/CELL-.5))
		var x1 := mini(SIZE-1,floori(maxf(a.x,maxf(b.x,c.x))/CELL-.5))
		if x0>x1: continue
		var z0 := maxi(0,ceili(minf(a.z,minf(b.z,c.z))/CELL-.5))
		var z1 := mini(SIZE-1,floori(maxf(a.z,maxf(b.z,c.z))/CELL-.5))
		var uy := b.y-a.y
		var vy := c.y-a.y
		var peak := maxf(a.y,maxf(b.y,c.y))
		for z in range(z0,z1+1):
			var pz := (z+.5)*CELL-a.z
			for x in range(x0,x1+1):
				var at := z*SIZE+x
				if top[at]>=peak: continue
				var px := (x+.5)*CELL-a.x
				var u := (px*vz-pz*vx)/area
				var v := (ux*pz-uz*px)/area
				if u< -.0001 or v< -.0001 or u+v>1.0001: continue
				var h := a.y+u*uy+v*vy
				if h>top[at]: top[at] = h


static func layer(id: Vector2i) -> int:
	return posmod(id.y,WRAP)*WRAP+posmod(id.x,WRAP)


func bind(material: ShaderMaterial) -> void:
	material.set_shader_parameter("roof_map",layers)
	material.set_shader_parameter("roof_base",_wrapped())
	materials.append(material)


func release(material: ShaderMaterial) -> void:
	materials.erase(material)


func install(id: Vector2i, image: Image) -> void:
	if owners.has(layer(id)): heights.erase(owners[layer(id)])
	owners[layer(id)] = id
	heights[id] = image
	revision += 1
	layers.update_layer(image,layer(id))


func remove(id: Vector2i) -> void:
	# A newer plan may already occupy the same wrapped layer.
	if owners.get(layer(id))!=id: return
	owners.erase(layer(id))
	heights.erase(id)
	revision += 1
	layers.update_layer(blank,layer(id))


func relocate(origin: Vector2i) -> void:
	if base==origin: return
	base = origin
	for material in materials: material.set_shader_parameter("roof_base",_wrapped())


func _wrapped() -> Vector2i:
	return Vector2i(posmod(base.x,WRAP),posmod(base.y,WRAP))


func _height(x: int,z: int) -> float:
	var key := base+Vector2i(x>>9,z>>9)
	if not heights.has(key): return INF
	return heights[key].get_pixel(x&(SIZE-1),z&(SIZE-1)).r


# A small metering field around the eyes. The centre distinguishes standing
# under a canopy from looking into it. Side probes keep doorways intermediate.
# Missing neighbours borrow the centre until the worker publishes a new page.
func sky_at(p: Vector3) -> float:
	var x := floori(p.x/CELL)
	var z := floori(p.z/CELL)
	var h := _height(x,z)
	if not is_finite(h): return INF
	var overhead := smoothstep(1.,5.,h-p.y)
	if overhead==0.: return 1.
	var side := 0.
	for d: Vector2i in [Vector2i(2,0),Vector2i(0,2),Vector2i(-2,0),Vector2i(0,-2),
			Vector2i(9,9),Vector2i(-9,9),Vector2i(-9,-9),Vector2i(9,-9)]:
		var top := _height(x+d.x,z+d.y)
		if not is_finite(top): top = h
		side += exp(-maxf(0.,top-p.y-4.)/185.)
	return lerpf(1.,.64*pow(side*.125,1.5),overhead)
