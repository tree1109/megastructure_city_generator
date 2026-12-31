extends SceneTree
## Macro drawing first, load bays second, age last. Independent of rendering.
const History := preload("res://scripts/world/ring/site_history.gd")
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const Terrace := Page.Terrace
const V := History.Volume
const Plate := V.Plate
const Urban := V.Routes.Urban
const Ring := V.Ring
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<8: push_error(label)
	failures += 1


func _initialize() -> void:
	var ring := Ring.new(61223)
	var region := Urban.new(ring)
	var samples := _drawings(ring,region)
	for scale in 4: check(samples.has(scale),"Missing scale "+Plate.NAMES[scale])
	for scale in samples: _cut(samples[scale])
	_merge()
	_giant(ring,region)
	_repeat(ring)
	_age(ring)
	_isolated(ring,samples)
	print("Megastructure failures: ",failures)
	quit(int(failures>0))


# Shape, scale and inheritance of whole projects, before any bay exists.
func _drawings(ring: Ring,region: Urban) -> Dictionary:
	var samples := {}
	var count := 0
	var notches := 0
	var shared := Vector2i.ZERO
	var twin := Urban.new(Ring.new(61223))
	for j in range(-12,12):
		for i in range(130,160):
			var plans := region.structures(i,j)
			var copies := twin.structures(i,j)
			for n in plans.size():
				var s := plans[n]
				s.engineer(ring)
				if s.storeys.is_empty(): continue
				count += 1
				copies[n].engineer(ring)
				var limits: Vector2i = Plate.STOREYS[s.scale]
				check(s.storeys.size()<=limits.y,"Storey range")
				var diameter := maxi(s.size.x,s.size.y)*s.module_length()*V.BAY
				var span: Vector2 = [Vector2(512,2304),Vector2(2000,6000),Vector2(6000,16400),Vector2(16000,64000)][s.scale]
				check(diameter>=span.x-1. and diameter<=span.y,"%s diameter %.0f"%[Plate.NAMES[s.scale],diameter])
				for level in s.storeys.size():
					var storey := s.storeys[level]
					check(storey.loops==copies[n].storeys[level].loops,"Same seed gives the same drawing")
					check(level==0 or storey.y>s.storeys[level-1].y,"Ascending levels")
					check(not Geometry2D.triangulate_polygon(storey.loops[0]).is_empty(),"Simple closed contour")
					check(Plate.area(storey.loops[0])>0.,"Winding")
					for loop in storey.loops:
						for v in loop.size():
							# Turns sit on bay corners, every edge on the project axes
							# or a survey diagonal between them.
							var edge := loop[v]-loop[v-1]
							var p := edge.dot(Vector2(s.axis))/s.axis.length_squared()
							var q := edge.dot(Vector2(s.cross))/s.axis.length_squared()
							check(p==roundf(p) and q==roundf(q),"Vertex off the engineering axes")
							check(p==0. or q==0. or absf(p)==absf(q) or absf(p)==2.*absf(q) or absf(q)==2.*absf(p),"Unplanned slope")
					for h in range(1,storey.loops.size()): check(Plate.area(storey.loops[h])<0.,"Opening is a reversed loop")
					notches += storey.loops.size()-1
					if level>s.principal:
						var a := storey.rect
						var b := s.storeys[level-1].rect
						check(b.encloses(a),"Upper body stays inside the lines below")
						var same := int(a.position.x==b.position.x)+int(a.position.y==b.position.y)+int(a.end.x==b.end.x)+int(a.end.y==b.end.y)
						shared += Vector2i(same,4)
				if not samples.has(s.scale) or s.storeys[s.principal].loops.size()>samples[s.scale].storeys[samples[s.scale].principal].loops.size(): samples[s.scale] = s
	print("Projects ",count," openings ",notches," sides inherited ",shared.x," / ",shared.y)
	check(count>100 and notches>100 and shared.x*2>shared.y,"Coverage and inherited sides")
	return samples


# The lattice partitions a drawing without gaining or losing floor area.
func _cut(s: Plate.Structure) -> void:
	var storey := s.storeys[s.principal]
	var expected := 0.
	for loop in storey.loops: expected += Plate.area(loop)*V.BAY*V.BAY
	var total := 0.
	var whole := 0
	var parts := 0
	var full := PackedVector2Array(Plate.FULL)
	var low := Vector2i((Vector2(storey.bounds.position)/8.).floor())
	var high := Vector2i((Vector2(storey.bounds.end)/8.).ceil())
	for k in range(low.y,high.y):
		for i in range(low.x,high.x):
			for patch in s.patches(Vector2i(i,k)*8):
				if patch.storey!=storey: continue
				for z in 8:
					for x in 8:
						var shape := Plate.piece(patch,Vector2i(i*8+x,k*8+z))
						if shape.is_empty(): continue
						var size := Plate.area(shape)
						check(size>900.,"Sliver of %.0f m2"%size)
						total += size
						if shape==full: whole += 1
						else: parts += 1
	print(Plate.NAMES[s.scale]," ",whole," whole bays ",parts," cut bays, storeys ",s.storeys.size(),", area error ",absf(total-expected))
	check(absf(total-expected)<(parts+1)*40.,"Bays add up to the drawing")


func _merge() -> void:
	var west := PackedVector2Array([Vector2(0,0),Vector2(128,0),Vector2(128,256),Vector2(0,256)])
	var east := PackedVector2Array([Vector2(128,0),Vector2(256,0),Vector2(256,256),Vector2(128,256)])
	check(Plate.merge(west,east)==PackedVector2Array(Plate.FULL),"Joint disappears")
	check(Plate.merge(west,PackedVector2Array())==west,"Open air adds nothing")
	var corner := PackedVector2Array([Vector2(0,0),Vector2(256,0),Vector2(0,256)])
	var joined := Plate.merge(corner,west)
	check(joined.size()==5 or joined.size()==4,"Union keeps one contour")
	check(Plate.area(joined)>Plate.area(corner),"Union grows")


# One storey of one giant fills the whole 4.096 km preview.
func _giant(ring: Ring,region: Urban) -> void:
	var checked := 0
	for j in range(-10,4):
		for i in range(130,160):
			if checked>=3: return
			for s in region.structures(i,j):
				if s.scale!=Plate.GIANT or s.storeys.is_empty(): continue
				var storey := s.storeys[s.principal]
				var middle := Vector2i((Vector2(storey.bounds.get_center())/16.).round())*16
				for shift: Vector2i in [Vector2i.ZERO,Vector2i(16,0),Vector2i(-16,0),Vector2i(0,16),Vector2i(0,-16),Vector2i(8,8),Vector2i(-8,-8)]:
					var area := 0.
					for z in 2:
						for x in 2:
							for patch in s.patches(middle+shift+Vector2i(x-1,z-1)*8):
								if patch.storey==storey and patch.solid and patch.edges.is_empty(): area += .25
					if area<1.: continue
					var at := (s.anchor+middle+shift)*V.BAY
					if absi(at.y)>Ring.HALF-V.HALF: continue
					var v := V.new(ring,at.x,at.y)
					var filled := 0
					for cell in v.bays:
						if cell.floors.has(storey.y) and not cell.shapes.has(storey.y): filled += 1
					check(filled==256,"Giant plate covers 256 bays, got %d"%filled)
					for z in 16:
						for x in 16: check(v.perimeters[Vector3i(x,storey.y,z)]==0,"No plate edge at the preview border")
					print("Uncut 4.096 km window at ",at," Y ",storey.y)
					checked += 1
					break
	check(checked>0,"No giant fills the preview")


func _generate(v: V) -> History:
	var plan := History.Plan.new(v)
	var nets := {}
	for i in 4: nets[i] = History.Net.new(plan,i)
	return History.new(History.City.new(plan,nets),nets)


# Shift the streaming window, wrap the ring, and compare both sides of a seam.
func _repeat(ring: Ring) -> void:
	var shafts := 0
	for site: Vector2i in [Vector2i(2361344,-129024),Vector2i(2461696,-155904),Vector2i(58368,-94464)]:
		var a := V.new(ring,site.x,site.y)
		var b := V.new(ring,site.x+V.BAY*3,site.y-V.BAY*2)
		var wrapped := V.new(ring,site.x+Ring.LENGTH,site.y)
		check(a.perimeters==wrapped.perimeters and a.anchors==wrapped.anchors,"Full revolution")
		var cuts := 0
		shafts += a.shaft_count
		for z in 14:
			for x in range(3,16):
				var here := a.cell_at(x,z)
				var there := b.cell_at(x-3,z+2)
				check(here.floors==there.floors and here.shapes==there.shapes and here.density==there.density,"Window independent plates")
				cuts += here.shapes.size()
				for y in here.floors:
					var key := Vector3i(x,y,z)
					check(a.perimeters[key]==b.perimeters[key+Vector3i(-3,0,2)],"Window independent edges")
					check(y-here.terrain>=100.,"Ground clearance")
		for corner in a.posts:
			var other := Vector2i(corner)+Vector2i(-3,2)
			if other.x<0 or other.y>16: continue
			check(b.posts.has(other),"Same column after panning")
			if not b.posts.has(other): continue
			check(a.posts[corner].kind==b.posts[other].kind and a.posts[corner].stops==b.posts[other].stops,"Same column duty")
		var next := V.new(ring,site.x+V.SPAN,site.y)
		for z in 16:
			for y in a.cell_at(15,z).floors:
				var left := a.face_span(Vector3i(15,y,z),1)
				if a.perimeters[Vector3i(15,y,z)] & 2: continue
				if left!=Vector2.ZERO: check(next.face_span(Vector3i(0,y,z),3)==left,"Plate continues across the page seam")
		print("Seam and shifts at ",site," cut bays ",cuts," shaft bays ",a.shaft_count)
	check(shafts>0,"Planned shafts reach the bays")


# Losses subtract from a frozen drawing. Columns, outline and schematic area
# stay, and damage forms connected areas.
func _age(ring: Ring) -> void:
	var lost := 0
	var single := 0
	var cuts := 0
	for site: Vector2i in [Vector2i(2361344,-129024),Vector2i(58368,-94464)]:
		var v := V.new(ring,site.x,site.y)
		var outline := {}
		for key in v.perimeters: outline[key] = v.outline_at(key)
		var posts := {}
		for corner in v.posts:
			posts[corner] = v.posts[corner].stops.duplicate()
			for y in v.posts[corner].stops:
				if v.anchors.has(Vector3i(corner.x,y,corner.y)): check(v.posts[corner].kind==V.PRIMARY,"Main column below a macro corner")
		var h := _generate(v)
		for key in outline:
			check(v.outline_at(key)==outline[key],"History changed the drawing")
			var before := Terrace.new(h.city,key,null,false)
			if v.is_partial(key):
				cuts += 1
				# Corner bearings may project beyond the survey. Check the entire
				# original footprint independently of the added slab shoulders.
				var survey: PackedVector2Array = outline[key].duplicate()
				for i in survey.size(): survey[i] += Vector2(key.x,key.z)*V.BAY
				var inside := Geometry2D.intersect_polygons(before.plan,survey)
				check(before.partial and inside.size()==1 and absf(Plate.area(inside[0])+before.openings.reduce(func(sum,hole): return sum+hole.area(),0.)-Plate.area(outline[key]))<2.,"Solid plate equals the drawing")
				check(h.city.plan.parcels[key].kind==History.Plan.RESERVE and not h.city.street_arms.has(key),"No street on a cut bay")
			var after := Terrace.new(h.city,key,h,false)
			if h.fallen.has(key):
				check(after.indices.is_empty(),"Collapsed plate has no geometry")
				lost += 1
				var alone := true
				for d in V.SIDES:
					if h.fallen.has(key+d): alone = false
				if alone: single += 1
			else: check(Geometry2D.clip_polygons(after.plan,before.plan).is_empty(),"Age only removes floor")
		for corner in posts: check(v.posts[corner].stops==posts[corner],"Columns stay after collapse")
	print("Cut plates ",cuts," lost ",lost," isolated ",single)
	check(cuts>20 and lost>20 and single*5<lost,"Connected collapse")


# A small project is readable as a whole island with land around it.
func _isolated(ring: Ring,samples: Dictionary) -> void:
	var s: Plate.Structure = samples[Plate.SMALL]
	var at := (s.anchor+s.storeys[s.principal].bounds.get_center())*V.BAY
	var v := V.new(ring,at.x,at.y)
	var on := 0
	for cell in v.bays: on += int(not cell.floors.is_empty())
	check(on>0 and on<128,"Small structure with surrounding land")
	print("Small project covers ",on," / 256 bays at ",at)
