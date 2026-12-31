extends RefCounted
## Resolve once at drag start, in the same local metres as the orthographic camera.
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
var origin: Vector3
var ray: Vector3
var best := INF
var axis: int
var limit: float
var ceiling: float
var shell_distance := INF
var facility := ""
var deck_key := Vector3i(-1,-1,-1)
var deck_offset := Vector2i.ZERO
var _deck_distance := INF
const UNIT := AABB(-Vector3.ONE*.5,Vector3.ONE)


func _box(box: AABB) -> void:
	if box.position.y>=ceiling or box.position[axis]>=limit: return
	box.size[axis] = minf(box.size[axis],limit-box.position[axis])
	box.size.y = minf(box.size.y,ceiling-box.position.y)
	var hit = box.intersects_ray(origin,ray)
	if hit!=null: best = minf(best,origin.distance_squared_to(hit))


func _record_deck(key: Vector3i, previous: float) -> void:
	if best<previous:
		deck_key = key
		_deck_distance = best


func _slabs(view) -> void:
	for box in view.frame_boxes: _box(box)
	# Pick actual panels, lids and trusses so an open well stays selectable
	# through its empty centre. Other geometry may still occlude this hit.
	var previous := best
	for t in view.shells: _member(t)
	if best<previous: shell_distance = best
	var historic: bool = view.history.visible
	var boxes: Array[AABB] = view.history.boxes if historic else view.deck_boxes
	for i in boxes.size():
		var box := boxes[i]
		if box.position.y>ceiling or box.position[axis]>=limit: continue
		var key: Vector3i = view.history.keys[i] if historic else view.deck_keys[i]
		var before := best
		if historic and (key==view.history.NONE or view.history.owners.has(i)):
			_box(box)
			if key!=view.history.NONE: _record_deck(key,before)
			continue
		var form = view.history.forms.get(i) if historic else (null if view.plate_forms.is_empty() else view.plate_forms[i])
		if form:
			# Allow the full cantilever reach before the triangle test.
			if box.grow(128.).intersects_ray(origin,ray)==null: continue
			var distance: float = form.hits(origin,ray)
			if distance<best and (origin+ray*sqrt(distance))[axis]<=limit: best = distance
		elif view.volume.has_cutout(key):
			if box.intersects_ray(origin,ray)!=null:
				_cut_plate(view.volume.deck_outline(key),box)
		else:
			_box(box)
		_record_deck(key,before)


func _cut_plate(shape: PackedVector2Array, box: AABB) -> void:
	var at := origin+ray*((box.end.y-origin.y)/ray.y)
	if at[axis]<=limit and Geometry2D.is_point_in_polygon(Vector2(at.x-box.position.x,at.z-box.position.z),shape):
		best = minf(best,origin.distance_squared_to(at))
	# The visible side of a notched or slanted slab can be nearer than its top.
	var up := Vector3.UP*box.size.y
	var a := box.position+Vector3(shape[-1].x,0,shape[-1].y)
	for p in shape:
		var b := box.position+Vector3(p.x,0,p.y)
		for hit in [Geometry3D.ray_intersects_triangle(origin,ray,a,b,a+up),
				Geometry3D.ray_intersects_triangle(origin,ray,b,b+up,a+up)]:
			if hit!=null and hit[axis]<=limit: best = minf(best,origin.distance_squared_to(hit))
		a = b


func _member(t: Transform3D, base_y := INF) -> void:
	if absf(t.basis.determinant())<.00001: return
	var bounds := t*UNIT
	if bounds.intersects_ray(origin,ray)==null: return
	var local := t.affine_inverse()
	var hit = UNIT.intersects_ray(local*origin,local.basis*ray)
	if hit==null: return
	var world: Vector3 = t*hit
	if world[axis]<=limit and (base_y if is_finite(base_y) else world.y)<=ceiling:
		best = minf(best,origin.distance_squared_to(world))


func _batch(node: MultiMeshInstance3D) -> void:
	var batch := node.multimesh
	if not node.visible or not batch: return
	var count := batch.visible_instance_count
	if count<0: count = batch.instance_count
	for i in count: _member(batch.get_instance_transform(i))


func _details(view) -> void:
	if view.blocks.visible:
		for i in view.blocks.boxes.size():
			var before := best
			_box(view.blocks.boxes[i])
			if view.blocks.owners[i]: _record_deck(view.blocks.owners[i].key,before)
	elif view.nearby.skyline.multimesh:
		for site in view.blocks.data.sites:
			if not view.nearby._plates.has(site.key): continue
			var before := best
			for part in site.parts: _box(part)
			_record_deck(site.key,before)
	for cell in view.nearby.cells.values():
		if cell.active.deck.key.y>ceiling: continue
		# Include infill and bridge decks, not just the primary plots.
		_batch(cell)
	_batch(view.nearby.tower_mesh)
	if view.routes.visible:
		_batch(view.routes.pipes)


func _terrain(view) -> void:
	var terrain = view.overlay.landform
	var bounds: AABB = view.surface.mesh.get_aabb().grow(.1)
	# Include the dim margin. Only test triangles in bays crossed by the ray.
	bounds.size.x = Volume.BAY
	bounds.size.z = Volume.BAY
	for z in range(terrain.first_row/terrain.DIV,terrain.last_row/terrain.DIV):
		bounds.position.z = z*Volume.BAY
		for x in range(-Volume.MARGIN,Volume.SIDE+Volume.MARGIN):
			bounds.position.x = x*Volume.BAY
			var hit = bounds.intersects_ray(origin,ray)
			if hit!=null and origin.distance_squared_to(hit)<best:
				best = terrain.pick_bay(origin,ray,Vector2i(x,z),best)


# Neighbour previews use local metres and may have different zone filters
# while recolouring. Test only the loaded, visible volumes crossed by this ray.
func _neighbours(view) -> void:
	var local_origin := origin
	for tile in view.stream.get_children():
		if not tile.visible or not tile.frame.visible: continue
		var v: Volume = tile.entry.volume
		if v.deck_count==0: continue
		origin = local_origin-tile.position
		var bounds := AABB(Vector3(0,v.bottom,0),Vector3(Volume.SPAN,v.top-v.bottom+view.Overlay.BAND,Volume.SPAN))
		var hit = bounds.intersects_ray(origin,ray)
		if hit==null or origin.distance_squared_to(hit)>=best: continue
		for part in v.pieces:
			if part.kind!=Volume.DECK or part.box.position.y>=ceiling: continue
			var box := part.box
			var key := Vector3i(roundi(box.position.x/Volume.BAY),roundi(box.end.y),roundi(box.position.z/Volume.BAY))
			if tile.mask!=view.Stream.STRUCTURAL:
				var lot = tile.entry.plan.on_deck(box)
				if not (tile.mask & (1<<lot.primary)): continue
				if not lot.automatic: box.size.y += view.Overlay.BAND
			if box.intersects_ray(origin,ray)==null: continue
			var before := best
			if v.has_cutout(key): _cut_plate(v.deck_outline(key),box)
			else: _box(box)
			if best<before:
				_record_deck(key,before)
				deck_offset = Vector2i(roundi(tile.position.x/Volume.SPAN),roundi(tile.position.z/Volume.SPAN))
	origin = local_origin


func point(view, pixel: Vector2, pick_neighbours := false) -> Vector3:
	best = INF
	_deck_distance = INF
	deck_key = view.nearby.NONE
	deck_offset = Vector2i.ZERO
	shell_distance = INF
	var camera: Camera3D = view.camera
	origin = camera.project_ray_origin(pixel)
	ray = camera.project_ray_normal(pixel)
	axis = view.axis
	limit = view.slider.value+.25 if view.mode==1 else INF
	ceiling = view.nearby._ceiling
	if view.frame.visible: _slabs(view)
	_details(view)
	if view.surface.visible: _terrain(view)
	facility = ""
	if view.frame.visible:
		var items = view.facilities
		for i in items.transforms.size():
			var before := best
			_member(items.transforms[i],items.levels[i])
			if best<before: facility = items.labels[i]
	if pick_neighbours and view.stream.visible: _neighbours(view)
	if best!=_deck_distance: deck_key = view.nearby.NONE
	elif deck_offset!=Vector2i.ZERO: facility = ""
	if is_finite(best): return origin+ray*sqrt(best)
	# Empty space still orbits around the pointer on the current focus plane.
	return camera.project_position(pixel,12000.)
