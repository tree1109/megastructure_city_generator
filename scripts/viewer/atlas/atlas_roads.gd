extends RefCounted
## Tile-local vector lines grouped into small lookup bins for the terrain shader.
## Segments stay in metres until packing. Zoom and tilt require no new raster.
const Routes := preload("res://scripts/world/ring/ground_routes.gd")
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const MAX_SPAN := 1048576
const LOCAL_SPAN := 262144
const BINS := 64
const WIDTH := 512
const GRADES := 5
var segments: Array[PackedVector4Array] = [PackedVector4Array(),PackedVector4Array(),PackedVector4Array(),PackedVector4Array(),PackedVector4Array()]
var count := 0
var table: Image
var texture: ImageTexture


func build(grid: Grid, region: Routes.Urban, stop: Semaphore) -> void:
	var span := grid.span
	var origin := grid.chunk
	var network := Routes.new(grid.data,origin.start_x,origin.start_z,false,false,region,span,span>LOCAL_SPAN,stop.try_wait)
	if network.interrupted or stop.try_wait(): return
	var low := Vector2i(origin.start_x>>14,origin.start_z>>14)
	var axes := network.spines(low,low+Vector2i.ONE*(span>>14))
	if stop.try_wait(): return
	# All grades are subsets of highways. Keep just the highest class
	# for each half-link, including where a main axis uses a city road.
	var used := {}
	var sources := [axes,network.intercity,network.minor[0],network.minor[1]]
	var grades := [0,1,3,4]
	var bounds := Rect2(0,0,span,span).grow(span*.01)
	for i in sources.size():
		for edge: Vector4 in sources[i]:
			if not used.has(edge): used[edge] = grades[i]
	for edge in network.highways:
		if not bounds.intersects(Rect2(Vector2(edge.x,edge.y),Vector2.ZERO).expand(Vector2(edge.z,edge.w)),true): continue
		var grade: int = used.get(edge,2)
		segments[grade].append(edge)
		count += 1
	_pack(span)


func _pack(span: int) -> void:
	# Each bin has six offsets (two RGBA texels) into a shared array.
	# The padding includes strokes centred just over a bin boundary.
	var data := PackedVector4Array()
	data.resize(BINS*BINS*2)
	var bins: Array[PackedVector4Array] = []
	bins.resize(BINS*BINS)
	var ends := PackedInt32Array()
	ends.resize(BINS*BINS*GRADES)
	for grade in GRADES:
		for line in segments[grade]:
			var uv := line/float(span)
			var a := Vector2(uv.x,uv.y)*BINS
			var b := Vector2(uv.z,uv.w)*BINS
			var lo := Vector2i((a.min(b)-Vector2.ONE*.75).floor()).maxi(0)
			var hi := Vector2i((a.max(b)+Vector2.ONE*.75).floor()).mini(BINS-1)
			for j in range(lo.y,hi.y+1):
				for i in range(lo.x,hi.x+1): bins[j*BINS+i].append(uv)
		for i in bins.size(): ends[i*GRADES+grade] = bins[i].size()
	for i in bins.size():
		var base := data.size()
		var n := i*GRADES
		data[i*2] = Vector4(base,base+ends[n],base+ends[n+1],base+ends[n+2])
		data[i*2+1] = Vector4(base+ends[n+3],base+ends[n+4],0,0)
		data.append_array(bins[i])
	var rows := ceili(float(data.size())/WIDTH)
	data.resize(rows*WIDTH)
	table = Image.create_from_data(WIDTH,rows,false,Image.FORMAT_RGBAF,data.to_byte_array())


func upload() -> void:
	if not texture: texture = ImageTexture.create_from_image(table)
