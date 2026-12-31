extends SceneTree
const Ring := preload("res://scripts/world/ring/ring_world.gd")
const Volume := preload("res://scripts/world/ring/structure_volume.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1


func support_map(volume: Volume) -> Dictionary:
	var posts := {}
	for corner in volume.cores: posts[corner] = volume.cores[corner].box
	for part in volume.pieces:
		if part.kind<Volume.SECONDARY: continue
		var p := part.box.get_center()
		posts[Vector2i(roundi(p.x/Volume.BAY),roundi(p.z/Volume.BAY))] = part.box
	return posts


func validate_volume(volume: Volume) -> void:
	var posts := support_map(volume)
	for k in Volume.SIDE:
		for i in Volume.SIDE:
			var cell := volume.cell_at(i,k)
			for j in cell.levels.size():
				var y: int = cell.levels[j]
				check(cell.floors.has(y)==(cell.density[j]>0.),"Coverage matches the drawing")
				if cell.shapes.has(y): check(absf(Volume.Plate.area(cell.shapes[y])/(Volume.BAY*Volume.BAY)-cell.density[j])<.001,"Partial coverage")
				elif cell.floors.has(y): check(is_equal_approx(cell.density[j],1.),"Whole bay")
			if cell.floors.is_empty() or cell.shapes.size()==cell.floors.size(): continue
			# Cut bays only load the corners inside their contour.
			var highest := 0
			for y in cell.floors:
				if not cell.shapes.has(y): highest = y
			var bearing := []
			for corner in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
				var p: Vector2i = Vector2i(i,k)+corner
				if posts.has(p):
					bearing.append(corner)
					var box: AABB = posts[p]
					check(box.position.y<volume.height_at(p.x,p.y) and box.end.y>=highest-18,"Continuous load path")
			var diagonal := (Vector2i.ZERO in bearing and Vector2i.ONE in bearing) or (Vector2i.RIGHT in bearing and Vector2i.DOWN in bearing)
			if diagonal: continue
			# Floors span highways. Only a road may displace a column.
			var displaced := 0
			for corner in [Vector2i.ZERO,Vector2i.RIGHT,Vector2i.DOWN,Vector2i.ONE]:
				if not volume._road_clear(Vector2i(i,k)+corner): displaced += 1
			check(displaced>0 and bearing.size()+displaced>=2,"Diagonal load path")
			check(not bearing.is_empty(),"Road span keeps a bearing at %d %d"%[i,k])
	for clear in volume.voids:
		for part in volume.pieces:
			if part.box.intersects(clear.box):
				check(false,"Member in reserved air")
				return
	for axis in [0,2]:
		for offset in [0,128,2048,4095]:
			for member in volume.intersect_slice(axis,offset):
				check(member.box.position[axis]<=offset and member.box.end[axis]>offset,"Cut bounds")


func check_border(left: Volume, right: Volume) -> void:
	var a := support_map(left)
	var b := support_map(right)
	for k in Volume.SIDE+1:
		var p := Vector2i(Volume.SIDE,k)
		var q := Vector2i(0,k)
		check(left.height_at(p.x,k)==right.height_at(0,k),"Continuous terrain")
		check(a.has(p)==b.has(q),"Support at shared edge")
		if a.has(p) and b.has(q):
			check(a[p].size==b[q].size and a[p].position.y==b[q].position.y,"Shared support dimensions")


# A shifted window must cut the same macro edges into the same pieces, and
# neighbouring pieces must meet at one point on the surveyed line.
func check_edges(volume: Volume,other: Volume) -> void:
	var segments := 0
	for key: Vector3i in volume.perimeters:
		if key.x==0: continue
		var shifted := key-Vector3i.RIGHT
		check(volume.outline_at(key)==other.outline_at(shifted),"Same cut after streaming")
		check(volume.perimeters[key]==other.perimeters.get(shifted),"Same edges after streaming")
		for side in 4:
			var next: Vector3i = key+Volume.SIDES[side]
			if not volume.perimeters.has(next): continue
			var a := volume.face_span(key,side)
			var b := volume.face_span(next,(side+2)%4)
			if volume.is_partial(key) and volume.is_partial(next) and a==b and a!=Vector2.ZERO and a!=Vector2(0,Volume.BAY): segments += 1
			check(a==b or volume.is_partial(key) or volume.is_partial(next),"Joined floor has no step")
	check(segments>0,"Sample includes a straight edge across several bays")


func _initialize() -> void:
	var data := Ring.new(61223)
	var grid := preload("res://scripts/viewer/atlas/ring_grid.gd").new(61223,0,0,Ring.WIDTH)
	grid.build()
	var best := 0
	var score := -1.
	var wet := 0
	for i in grid.points.size():
		var c: Color = grid.arrays[Mesh.ARRAY_COLOR][i]
		var value := c.g-.12*Vector2(grid.points[i].x,grid.points[i].z).length()
		if value>score:
			score = value
			best = i
		if grid.points[i].y<grid.points[wet].y: wet = i
	for i in [best,wet]:
		var pos: Vector3 = grid.points[i]*grid.span/grid.SIZE
		var begin := Time.get_ticks_msec()
		var volume := Volume.new(data,grid.x+roundi(pos.x),grid.z+roundi(pos.z))
		print("Site ",volume.x," ",volume.z," / ",volume.deck_count," decks ",volume.pier_count," supports ",volume.shaft_count," shafts ",volume.cavity_count," atria ",Time.get_ticks_msec()-begin,"ms")
		if i==wet:
			check(volume.deck_count==0 and volume.pier_count==0,"Open ocean")
			continue
		check(volume.deck_count>0 and volume.cavity_count>0,"Active site")
		validate_volume(volume)
		check_border(volume,Volume.new(data,volume.x+Volume.SPAN,volume.z))
		var other := Volume.new(data,volume.x+Volume.BAY,volume.z)
		check_edges(volume,other)
		for k in Volume.SIDE:
			for j in range(1,Volume.SIDE):
				check(volume.cell_at(j,k).density==other.cell_at(j-1,k).density,"Window stability")
				var a_core := volume.corner_core(Vector2i(j,k))
				var b_core := other.corner_core(Vector2i(j-1,k))
				check((a_core!=null)==(b_core!=null),"Core identity at shifted window")
				if a_core and b_core:
					check(a_core.center==b_core.center+Vector3.RIGHT*Volume.BAY and a_core.stops==b_core.stops,"Same corner and elevations")
		for part in volume.pieces:
			check(part.box.has_volume(),"Positive geometry")
	var a := Volume.new(data,-256,0)
	var b := Volume.new(data,Ring.LENGTH-256,0)
	check(a.x==b.x and a.ground==b.ground,"Coordinate wrap")
	for seed_value in [0,61223,2147483647]:
		var ring := Ring.new(seed_value)
		var z := 0
		for j in range(-1200000,1200000,32000):
			if ring.sample_at(0,j)[3]>70.:
				z = j
				break
		var left := Volume.new(ring,-Volume.HALF,z)
		var right := Volume.new(ring,Volume.HALF,z)
		check_border(left,right)
		validate_volume(right)
	check(Volume.new(data,0,Ring.HALF).z==Ring.HALF-Volume.HALF,"Clamp edge")
	print("Volume failures: ",failures)
	quit(failures)
