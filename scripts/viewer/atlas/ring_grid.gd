extends RefCounted
## CPU-only snapshot. No scene, camera or renderer access on the worker.
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const N := 128
const SIDE := N+1
const SIZE := 10.
const VERTICAL := .00017
var data: Ring
var chunk: Ring.Chunk
var x: int
var z: int
var span: int
var resolution := N # Temporary views keep at least one cell across the tile.
var arrays := []
var points := PackedVector3Array()
var _progress_lock := Mutex.new()
var _sampled_rows := 0
var _geometry_ready := false


func _init(value: int, along: int, across: int, extent: int) -> void:
	data = Ring.new(value)
	span = extent
	chunk = Ring.Chunk.new(value,along,across,span)
	x = chunk.center_x()
	z = chunk.center_z()


# Take the short way across the ring seam before converting to local floats.
func local_xz(world_x: int, world_z: int) -> Vector2:
	var dx := posmod(world_x-x+(Ring.LENGTH>>1),Ring.LENGTH)-(Ring.LENGTH>>1)
	return Vector2(dx,world_z-z)*(SIZE/span)


# Read only the counters while workers own the arrays. Reserve the final
# four percent for assembling this tile's CPU geometry.
func progress() -> float:
	_progress_lock.lock()
	var value := 1. if _geometry_ready else .96*_sampled_rows/SIDE
	_progress_lock.unlock()
	return value


func _sample_row(j: int, rows: Array[PackedFloat32Array]) -> void:
	var step := span>>7
	var row := PackedFloat32Array()
	for i in SIDE:
		row.append_array(data.sample_at(x+(i-64)*step,z+(j-64)*step))
	rows[j] = row
	_progress_lock.lock()
	_sampled_rows += 1
	_progress_lock.unlock()


func _queued_row(j: int, rows: Array[PackedFloat32Array], stop: Semaphore) -> void:
	if stop.try_wait():
		stop.post()
		return
	_sample_row(j,rows)


func build(stop: Semaphore = null, priority := false) -> void:
	if stop and stop.try_wait():
		stop.post()
		return
	# Workers fill disjoint, preallocated rows. Mesh order remains deterministic.
	var rows: Array[PackedFloat32Array] = []
	rows.resize(SIDE)
	var sample := _queued_row.bind(rows,stop) if stop else _sample_row.bind(rows)
	var task := WorkerThreadPool.add_group_task(sample,SIDE,6,priority)
	WorkerThreadPool.wait_for_group_task_completion(task)
	# A superseded zoom yields after the rows already in flight. Never turn
	# an incomplete buffer into a mesh, even on quick reversal.
	if stop and stop.try_wait():
		stop.post()
		return
	var uv := PackedVector2Array()
	var fields := PackedColorArray()
	for j in SIDE:
		var row := rows[j]
		for i in SIDE:
			var t := i*Ring.FIELDS.size()
			points.append(Vector3((i-64)*SIZE/N,row[t]*VERTICAL,(j-64)*SIZE/N))
			uv.append(Vector2((row[t]+3000.)/8000.,(row[t+1]+40.)/80.))
			fields.append(Color(row[t+2]*.01,row[t+3]*.01,row[t+4]*.01,row[t+5]*.01))
	_finish(uv,fields)


# All dyadic views use the same triangulation. Build it once, then share the
# immutable index buffers across the main thread and sampling jobs.
static var _triangles := _index_table()


static func _index_table() -> Dictionary[int,PackedInt32Array]:
	var result: Dictionary[int,PackedInt32Array] = {}
	var cells := N
	while cells>0:
		var indices := PackedInt32Array()
		var stride := cells+1
		for j in cells:
			for i in cells:
				var k := j*stride+i
				indices.append_array(PackedInt32Array([k,k+1,k+stride,k+1,k+stride+1,k+stride]))
		result[cells] = indices
		cells >>= 1
	return result


func _finish(uv: PackedVector2Array, fields: PackedColorArray) -> void:
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_COLOR] = fields
	arrays[Mesh.ARRAY_INDEX] = _triangles[resolution]
	_progress_lock.lock()
	_geometry_ready = true
	_progress_lock.unlock()


# Display and pointer picking only. A preview is not a completed world sample
# for gameplay, urban classification or the terrain cache. The real child
# may be under construction, so only touch its immutable chunk identity.
func preview_tile(child: RefCounted) -> RefCounted:
	if not child or progress()<1.: return null
	var target: Ring.Chunk = child.chunk
	if target.seed_value!=chunk.seed_value or target.span>=span: return null
	var dx := target.start_x-chunk.start_x
	var dz := target.start_z-chunk.start_z
	if dx<0 or dz<0 or dx+target.span>span or dz+target.span>span: return null
	var cells := resolution>>(target.level-chunk.level)
	var stride := resolution+1
	if points.size()!=stride*stride or arrays.size()!=Mesh.ARRAY_MAX: return null
	var parent_uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var parent_fields: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	if parent_uv.size()!=points.size() or parent_fields.size()!=points.size(): return null
	var left := float(dx)*resolution/span
	var top := float(dz)*resolution/span
	var view = new(target.seed_value,target.center_x(),target.center_z(),target.span)
	view.resolution = maxi(1,cells)
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	var fields := PackedColorArray()
	# With a jump from L0 to L8 the target covers half a source cell per
	# axis. Dyadic alignment means its diagonal either coincides with the
	# parent's or lies wholly on one plane. Preserve the two planar faces.
	if cells==0:
		var extent := float(target.span)*resolution/span
		var base := floori(top)*stride+floori(left)
		var b := base+1
		var c := base+stride
		for j in 2:
			for i in 2:
				var u := left-floori(left)+i*extent
				var v := top-floori(top)+j*extent
				var a := base if u+v<=1. else c+1
				var wa := absf(1.-u-v)
				var wb := minf(u,1.-v)
				var wc := minf(v,1.-u)
				var h := points[a].y*wa+points[b].y*wb+points[c].y*wc
				vertices.append(Vector3((i-.5)*SIZE,h,(j-.5)*SIZE))
				uv.append(parent_uv[a]*wa+parent_uv[b]*wb+parent_uv[c]*wc)
				fields.append(parent_fields[a]*wa+parent_fields[b]*wb+parent_fields[c]*wc)
		view.points = vertices
		view._finish(uv,fields)
		return view
	var step := SIZE/cells
	for j in cells+1:
		var start := (int(top)+j)*stride+int(left)
		uv.append_array(parent_uv.slice(start,start+cells+1))
		fields.append_array(parent_fields.slice(start,start+cells+1))
		for i in cells+1:
			vertices.append(Vector3(i*step-SIZE*.5,points[start+i].y,j*step-SIZE*.5))
	view.points = vertices
	view._finish(uv,fields)
	return view


# Interpolate the same two triangles as RingGrid, including points on the seam.
func height_at(p: Vector2) -> float:
	var cell := (p/SIZE+Vector2.ONE*.5)*resolution
	var i := clampi(floori(cell.x),0,resolution-1)
	var j := clampi(floori(cell.y),0,resolution-1)
	var u := cell.x-i
	var v := cell.y-j
	var stride := resolution+1
	var n := j*stride+i
	var b := points[n+1].y
	var c := points[n+stride].y
	return points[n].y*(1.-u-v)+b*u+c*v if u+v<=1. else points[n+stride+1].y*(u+v-1.)+b*(1.-v)+c*(1.-u)


# Intersect the exact displayed triangles, independent of the gameplay physics space.
func pick(origin: Vector3, ray: Vector3, relief: float) -> Variant:
	origin.y /= relief
	ray.y /= relief
	# Start near the surface to avoid losing precision at shared vertices.
	if ray.y<0. and origin.y>5000.*VERTICAL+.02:
		origin += ray*((5000.*VERTICAL+.02-origin.y)/ray.y)
	var nearest = null
	var distance := INF
	# Reject 8x8 groups before testing the actual triangles under the cursor.
	var tile := mini(8,resolution)
	var width := tile*SIZE/resolution
	var box := AABB(Vector3.ZERO,Vector3(width,8000.*VERTICAL+.02,width))
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for j in range(0,resolution,tile):
		for i in range(0,resolution,tile):
			box.position = Vector3(points[i].x,-3000.*VERTICAL-.01,points[j*(resolution+1)].z)
			if box.intersects_ray(origin,ray)==null: continue
			for k in range(j,j+tile):
				var start := (k*resolution+i)*6
				for n in range(start,start+tile*6,3):
					var a := points[indices[n]]
					var b := points[indices[n+1]]
					var c := points[indices[n+2]]
					var center := (a+b+c)/3.
					# Tiny overlap closes numerical cracks at exactly aligned zoom anchors.
					var hit = Geometry3D.ray_intersects_triangle(origin,ray,a+(a-center)*.00002,b+(b-center)*.00002,c+(c-center)*.00002)
					if hit!=null and origin.distance_squared_to(hit)<distance:
						distance = origin.distance_squared_to(hit)
						nearest = hit
	return nearest
