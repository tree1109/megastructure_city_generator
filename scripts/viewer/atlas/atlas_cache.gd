extends RefCounted
## One renderable band per scale, plus a tile LRU shared by zoom and pan.
const Edges := preload("res://scripts/viewer/atlas/atlas_edges.gd")
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
var ready: Dictionary[int,Edges.Band] = {}
var recent := Edges.Recent.new()
var requested: Edges.Band
var _running: Edges.Band
var _worker := Thread.new()
var _stop := Semaphore.new()
var _uploading := false


# At an exact boundary only the tile starting there owns the point.
func find(next: Grid) -> Edges.Band:
	for candidate: Edges.Band in [ready.get(next.span),requested]:
		if not candidate: continue
		if candidate.center.chunk.key==next.chunk.key: return candidate
	return null


func forget_scale(span: int) -> void:
	if requested and requested.center.span==span: cancel()
	ready.erase(span)
	for key: String in recent.entries.keys():
		if recent.entries[key].grid.span==span: recent.entries.erase(key)


func request(next: Edges.Band) -> void:
	if requested==next: return
	cancel()
	recent.select_seed(next.center.data.world_seed)
	next.restore(recent)
	requested = next
	if not _running: _start()


func cancel() -> void:
	if _running and requested==_running: _stop.post()
	if requested: recent.remember(requested)
	requested = null
	_uploading = false


func _start() -> void:
	if requested.meshes.size()==requested.maps.size():
		_uploading = true
		return
	_running = requested
	_stop = Semaphore.new()
	if _worker.start(_running.build.bind(_stop),Thread.PRIORITY_LOW)!=OK:
		# No unbounded synchronous fallback in the input callback.
		_running = null
		requested = null
		push_error("Could not start terrain worker")


func poll() -> Edges.Band:
	if _running:
		if _worker.is_alive():
			# Upload finished tiles while the next CPU tile is sampling.
			if _running==requested: requested.upload_next()
			return null
		_worker.wait_to_finish()
		_uploading = _running==requested
		_running = null
		if _uploading:
			# An interrupted job cannot finish an upload after its worker exits.
			for tile in requested.maps.values():
				if tile.progress()<1.:
					cancel()
					return null
		elif requested: _start()
	if not _uploading or not requested.upload_next(): return null
	var result := requested
	recent.remember(result)
	ready[result.center.span] = result
	requested = null
	_uploading = false
	return result


# No GPU readback. A tile can be in a live view, a saved scale, and both
# requests at once. Count its CPU buffers and mesh only once by identity.
func estimated_bytes(active: Edges.Band = null, streaming: Edges.Band = null, seen := {}) -> int:
	var bytes := recent.estimated_bytes(seen)
	for band in ready.values(): bytes += band.estimated_bytes(seen)
	for band: Edges.Band in [active,streaming,requested]:
		if band: bytes += band.estimated_bytes(seen)
	return bytes


func close() -> void:
	cancel()
	if _worker.is_started(): _worker.wait_to_finish()
	_running = null
	ready.clear()
	recent.entries.clear()
