extends Node3D
## Full-resolution neighbours use the same world lattice as the active tile.
const Grid := preload("res://scripts/viewer/atlas/ring_grid.gd")
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const RADIUS := 2
const INNER := [Vector2i.ZERO,Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN,
	Vector2i(-1,-1),Vector2i(1,-1),Vector2i(-1,1),Vector2i(1,1)]

var sides: Dictionary[Vector2i,MeshInstance3D] = {}
var fragments: Dictionary[Grid,MeshInstance3D] = {}
var walls: Dictionary[int,MeshInstance3D] = {}
var seam := MeshInstance3D.new()
var shade := ShaderMaterial.new()


# Main-thread only. Store individual finished tiles, never their owning band
# (which would pin an entire halo and the mutable sampling requests).
class Resident:
	var grid: Grid
	var mesh: ArrayMesh

	func _init(tile: Grid, surface: ArrayMesh) -> void:
		grid = tile
		mesh = surface


class Recent:
	const LIMIT := 128
	var entries: Dictionary[String,Resident] = {}
	var seed_value := -1

	func select_seed(value: int) -> void:
		if value!=seed_value:
			entries.clear()
			seed_value = value

	func remember(band: Band) -> void:
		if band.center.data.world_seed!=seed_value: return
		for d in band.meshes:
			var tile := band.maps[d]
			if tile.resolution!=Grid.N or tile.progress()<1.: continue
			var key := tile.chunk.key
			entries.erase(key)
			entries[key] = Resident.new(tile,band.meshes[d])
		while entries.size()>LIMIT:
			entries.erase(entries.keys()[0])

	func get_tile(key: String) -> Resident:
		var saved: Resident = entries.get(key)
		if saved:
			entries.erase(key)
			entries[key] = saved
		return saved

	func estimated_bytes(seen := {}) -> int:
		var bytes := 0
		for item in entries.values(): bytes += measure(item.grid,item.mesh,seen)
		return bytes

	# CPU float XYZ + UV + RGBA, shared 32-bit index table per resolution.
	# GPU XYZ + UV + packed RGBA8, with 16-bit indices for these small meshes.
	static func measure(tile: Grid, surface: ArrayMesh, seen: Dictionary) -> int:
		var vertices := (tile.resolution+1)*(tile.resolution+1)
		var indices := tile.resolution*tile.resolution*6
		var bytes := 0
		if not seen.has(tile):
			seen[tile] = true
			bytes += vertices*36
		if not seen.has(tile.resolution):
			seen[tile.resolution] = true
			bytes += indices*4
		if surface and not seen.has(surface):
			seen[surface] = true
			bytes += vertices*24+indices*2
		return bytes


class Band:
	# A speculative zoom needs just the centre. Fill each ring nearest first.
	static func offsets(radius: int) -> Array:
		if radius==0: return [Vector2i.ZERO]
		var ordered := INNER.duplicate()
		for r in range(2,radius+1):
			var ring: Array[Vector2i] = []
			for z in range(-r,r+1):
				for x in range(-r,r+1):
					if maxi(absi(x),absi(z))==r: ring.append(Vector2i(x,z))
			ring.sort_custom(func(a: Vector2i, b: Vector2i): return a.length_squared()<b.length_squared())
			ordered.append_array(ring)
		return ordered

	var center: Grid
	var recent: Recent
	var maps: Dictionary[Vector2i,Grid] = {}
	var meshes: Dictionary[Vector2i,ArrayMesh] = {}

	var radius: int
	var previews: Dictionary[Vector2i,Grid] = {}
	var preview_meshes: Dictionary[Vector2i,ArrayMesh] = {}
	# Zooming out can leave only part of a parent tile covered. Keep the
	# actual child meshes, never stretch them over unobserved terrain.
	var fragments: Dictionary[Grid,ArrayMesh] = {}

	func _init(active: Grid, previous: Band, rings := 1) -> void:
		radius = rings
		var reuse := previous!=null and previous.center.data.world_seed==active.data.world_seed and previous.center.span==active.span
		var saved := {}
		if reuse:
			for index in previous.meshes:
				var old := previous.maps[index]
				saved[old.chunk.key] = index
		# A target-only job inherits any exact matches, including the outer
		# ring, without adding missing neighbours to its work queue.
		for d: Vector2i in offsets(RADIUS if rings==0 and reuse else rings):
			var tile := active.chunk.neighbour(d)
			if not tile: continue
			if saved.has(tile.key):
				var index: Vector2i = saved[tile.key]
				maps[d] = previous.maps[index]
				meshes[d] = previous.meshes[index]
			elif rings!=0 or d==Vector2i.ZERO:
				maps[d] = active if d==Vector2i.ZERO else Grid.new(active.data.world_seed,tile.center_x(),tile.center_z(),active.span)
		center = maps[Vector2i.ZERO]

	# Resolve cache hits before handing the immutable map list to the worker.
	func restore(pool: Recent) -> void:
		recent = pool
		for d in maps:
			if meshes.has(d): continue
			var saved := pool.get_tile(maps[d].chunk.key)
			if saved:
				maps[d] = saved.grid
				meshes[d] = saved.mesh
		center = maps[Vector2i.ZERO]

	func estimated_bytes(seen: Dictionary) -> int:
		var bytes := 0
		for d in meshes: bytes += Recent.measure(maps[d],meshes[d],seen)
		for d in preview_meshes: bytes += Recent.measure(previews[d],preview_meshes[d],seen)
		for tile in fragments: bytes += Recent.measure(tile,fragments[tile],seen)
		return bytes

	# Only immutable, finished tiles enter the bounded per-scale cache.
	func snapshot() -> Band:
		return Band.new(center,self,0)

	func offset_of(tile: Grid) -> Vector2i:
		return Vector2i((center.local_xz(tile.x,tile.z)/Grid.SIZE+Vector2.ONE*.5).floor())

	# Process finer sources largest first. Dyadic alignment guarantees that
	# smaller overlapping rectangles are entirely inside a retained patch.
	func retain_children(source: Band) -> void:
		if not source or source.center.span>=center.span or source.center.data.world_seed!=center.data.world_seed: return
		for index in source.meshes:
			_retain(source.maps[index],source.meshes[index])

	func _retain(tile: Grid, mesh: ArrayMesh) -> void:
		var d := offset_of(tile)
		if not maps.has(d) or visible_grid(d) or fragments.has(tile): return
		for prior in fragments:
			var p := prior.local_xz(tile.x,tile.z)
			if maxf(absf(p.x),absf(p.y))<Grid.SIZE*.5: return
		fragments[tile] = mesh

	func cover_gaps(levels: Dictionary, last_level: int) -> void:
		if meshes.size()==maps.size(): return
		var level := center.chunk.level
		for i in range(level-1,-1,-1):
			var span := Ring.WIDTH>>i
			cover_from(levels.get(span),span)
		if meshes.size()+previews.size()==maps.size(): return
		var candidates := recent.entries.values() if recent and recent.seed_value==center.data.world_seed else []
		for i in range(level+1,last_level+1):
			var span := Ring.WIDTH>>i
			retain_children(levels.get(span))
			for item: Resident in candidates:
				if item.grid.span==span: _retain(item.grid,item.mesh)

	# Only completed grids are shared between threads. The temporary mesh
	# is a separate cropped copy, never part of the resident tile cache.
	func cover_from(parent: Band, span := 0) -> void:
		if parent and parent.center.data.world_seed!=center.data.world_seed: parent = null
		if parent: span = parent.center.span
		if span<=center.span: return
		for d in maps:
			if meshes.has(d) or previews.has(d): continue
			var tile := maps[d]
			var source := parent.visible_grid(parent.offset_of(tile)) if parent else null
			if not source and recent:
				var ancestor := Ring.Chunk.new(tile.data.world_seed,tile.x,tile.z,span)
				var saved := recent.get_tile(ancestor.key)
				if saved: source = saved.grid
			if not source: continue
			var cropped: Grid = source.preview_tile(tile)
			if not cropped: continue
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,cropped.arrays)
			previews[d] = cropped
			preview_meshes[d] = mesh

	func visible_grid(d: Vector2i) -> Grid:
		return maps[d] if meshes.has(d) else previews.get(d)

	func build(stop: Semaphore) -> void:
		for map in maps.values():
			if stop.try_wait(): return
			if map.points.is_empty(): map.build(stop,radius==0)

	# Mesh uploads stay on the main thread, one per frame before activation.
	func upload_next() -> bool:
		for d in maps:
			# The progress mutex is released after the last CPU array write.
			if meshes.has(d) or maps[d].progress()<1.: continue
			var mesh := ArrayMesh.new()
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,maps[d].arrays)
			meshes[d] = mesh
			previews.erase(d)
			preview_meshes.erase(d)
			for child: Grid in fragments.keys():
				if offset_of(child)==d: fragments.erase(child)
			break
		return meshes.size()==maps.size()


func _ready() -> void:
	shade.shader = preload("res://shaders/viewer/macro_atlas.gdshader")
	for d: Vector2i in Band.offsets(RADIUS):
		if d==Vector2i.ZERO: continue
		var side := MeshInstance3D.new()
		side.position = Vector3(d.x,0,d.y)*Grid.SIZE
		side.material_override = shade
		sides[d] = side
		add_child(side)
	var rim := _wall_mesh()
	seam.mesh = rim
	seam.rotation.y = PI*.5
	seam.hide()
	add_child(seam)
	for d in [-1,1]:
		var wall := MeshInstance3D.new()
		wall.mesh = rim
		wall.hide()
		walls[d] = wall
		add_child(wall)


func display(band: Band) -> void:
	# Both extreme X chunks reference one wall, including in the halo.
	var delta := Ring.wall_offset(band.center.x)
	seam.visible = absi(delta)<=band.center.span*(band.radius+.5)
	if seam.visible:
		seam.position.x = float(delta)*Grid.SIZE/band.center.span
		var north := mini(band.radius,band.center.chunk.iz)
		var south := mini(band.radius,(Ring.WIDTH/band.center.span)-1-band.center.chunk.iz)
		seam.scale.x = (1.+north+south)/3.
		seam.position.z = (south-north)*Grid.SIZE*.5
	for d in sides:
		sides[d].mesh = band.meshes.get(d,band.preview_meshes.get(d))
		sides[d].visible = sides[d].mesh!=null
	for tile: Grid in fragments.keys():
		if band.fragments.has(tile): continue
		fragments[tile].queue_free()
		fragments.erase(tile)
	for tile in band.fragments:
		if not fragments.has(tile):
			var patch := MeshInstance3D.new()
			patch.material_override = shade
			patch.mesh = band.fragments[tile]
			fragments[tile] = patch
			add_child(patch)
		var p := band.center.local_xz(tile.x,tile.z)
		var ratio := float(tile.span)/band.center.span
		fragments[tile].position = Vector3(p.x,0.,p.y)
		fragments[tile].scale = Vector3(ratio,1.,ratio)
	for d in walls:
		var gap := Ring.HALF-d*band.center.z-(band.center.span>>1)
		walls[d].scale.x = (2.*band.radius+1.)/3.
		walls[d].visible = gap<=band.center.span*band.radius
		walls[d].position.z = d*(Grid.SIZE*(.5+float(gap)/band.center.span)+.065)


func set_relief(value: float) -> void:
	shade.set_shader_parameter("relief",value)
	seam.scale.y = maxf(1.,value*.85)
	for wall in walls.values(): wall.scale.y = maxf(1.,value*.85)


# A plain silhouette with a narrow, lighter top face at each physical rim.
func _wall_mesh() -> ArrayMesh:
	var wall := BoxMesh.new()
	wall.size = Vector3(Grid.SIZE*3.,2.18,.13)
	var faces := wall.get_mesh_arrays()
	var colors := PackedColorArray()
	for normal: Vector3 in faces[Mesh.ARRAY_NORMAL]:
		colors.append(Color("#86979d") if normal.y>0. else Color("#425561"))
	faces[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,faces)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mesh.surface_set_material(0,mat)
	return mesh
