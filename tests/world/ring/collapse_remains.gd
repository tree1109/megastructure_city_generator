extends SceneTree
## Columns, decks and ruins are closed solids, and ruins respect the city.
const Remains := preload("res://scripts/world/ring/collapse_remains.gd")
const Column := preload("res://scripts/world/ring/column_form.gd")
const Damage := Column.Damage
const Terrace := Remains.Terrace
const History := Terrace.History
const V := Terrace.V
const Net := History.Net
var failures := 0


func check(value: bool,message: String) -> void:
	if value: return
	failures += 1
	if failures<30: push_error("FAILED "+message)


# Every directed edge needs its opposite once vertices are welded.
static func gaps(points: PackedVector3Array,indices: PackedInt32Array) -> int:
	var ids := {}
	var weld := PackedInt32Array()
	for p in points:
		var at := Vector3i((p*512.).round())
		if not ids.has(at): ids[at] = ids.size()
		weld.append(ids[at])
	var edges := {}
	for i in range(0,indices.size(),3):
		for j in 3:
			var a := weld[indices[i+j]]
			var b := weld[indices[i+(j+1)%3]]
			if a==b: continue
			var id := Vector2i(mini(a,b),maxi(a,b))
			edges[id] = edges.get(id,0)+(1 if a<b else -1)
	var open := 0
	for n in edges.values(): if n: open += 1
	return open


func volume_of(points: PackedVector3Array,indices: PackedInt32Array) -> float:
	var sum := 0.
	var o := points[0]
	for i in range(0,indices.size(),3):
		sum -= (points[indices[i]]-o).dot((points[indices[i+1]]-o).cross(points[indices[i+2]]-o))/6.
	return sum


func _initialize() -> void:
	var count := {}
	for at: Array in [[-3034224529,90923],[2359680,-130432],[2447486,-762160],[505600,98304]]:
		var v := V.new(V.Ring.new(61223),at[0],at[1])
		var plan := History.Plan.new(v)
		var nets := {}
		for i in 4: nets[i] = Net.new(plan,i)
		var city := History.City.new(plan,nets)
		var history := History.new(city,nets)
		_columns(v,history,count)
		_decks(v,city,history,count)
	print(count," failures ",failures)
	quit(1 if failures else 0)


func _columns(v: V,history: History,count: Dictionary) -> void:
	var seen := {}
	for corner in v.posts:
		var post := v.posts[corner]
		var damage := history.columns[corner]
		count[Damage.TITLES[damage.grade]] = count.get(Damage.TITLES[damage.grade],0)+1
		for y in post.stops:
			var held := int(post.loads.get(y,0))&~int(damage.lost.get(y,0))
			check(not held or damage.cut>y+9.,"Broken column still carries a floor")
		var remains := Remains.new(v,corner.x%2==0)
		remains.around(post,corner,damage)
		if remains.vertices.size(): check(gaps(remains.vertices,remains.indices)==0,"Open slab remnant")
		count.remnants = count.get("remnants",0)+int(remains.vertices.size()>0)
		var id := [post.style,damage.grade,post.lift_face!=Vector3.ZERO,post.kind]
		if seen.has(id): continue
		seen[id] = true
		var style := post.style
		for kind in 4:
			post.style = kind
			for grade in 3:
				var state := Damage.new()
				state.salt = damage.salt+kind
				state.grade = grade
				if grade: for y in post.stops: state.lost[y] = post.loads.get(y,0)
				if grade==Damage.BROKEN: state.snap(post,post.box.position.y+26.,.6)
				for fine: Array in [[true,false,true],[true,false,false],[false,false,true],[false,true,true]]:
					var form := Column.new(post,fine[0],state,fine[1],0,fine[2])
					var open := gaps(form.vertices,form.indices)
					check(open==0,"%d open edges: style %d grade %d fine %s"%[open,kind,grade,fine])
					check(volume_of(form.vertices,form.indices)>0.,"Column faces point inwards")
					if state.cut<INF: for p in form.vertices: if p.y>state.cut+.1: check(false,"Shaft above its break"); break
		post.style = style


func _decks(v: V,city: History.City,history: History,count: Dictionary) -> void:
	for key: Vector3i in city.plan.parcels:
		for present in [null,history]:
			if present and history.fallen.has(key): continue
			var form := Terrace.new(city,key,present,false)
			var open := gaps(form.vertices,form.indices)
			if form.basin<0: check(open==0,"Deck %s has %d open edges"%[key,open]) # Soil closes a trough.
			if not present or not history.decks[key].debris: continue
			count.buried = count.get("buried",0)+1
			var heap := Remains.new(v,key.x%2==0)
			heap.on_deck(city,history,key,form)
			count.piles = count.get("piles",0)+heap.piles.size()
			if heap.piles.is_empty(): continue
			check(gaps(heap.vertices,heap.indices)==0,"Open rubble")
			check(volume_of(heap.vertices,heap.indices)>0.,"Rubble faces point inwards")
			var center := Vector2(key.x,key.z)*V.BAY+Vector2.ONE*128.
			for p in heap.vertices:
				var q := Vector2(p.x,p.z)
				if not form.plan.is_empty(): check(Geometry2D.is_point_in_polygon(q,form.plan),"Rubble past the edge")
				check(not city.edge_roads.hits(key,q,1.),"Rubble on a perimeter road")
				for d: Vector3i in city.street_arms.get(key,[]):
					var way := Vector2(d.x,d.z)
					if (q-center).dot(way)>0.: check(absf((q-center).dot(way.orthogonal()))>Net.ARTERIAL+4.,"Rubble in a street")
				for site in city.sites_at.get(key,[]):
					check(not Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z).has_point(q),"Rubble in a building")
	for cell: Vector2i in history.rubble:
		if not Rect2i(0,0,V.SIDE,V.SIDE).has_point(cell): continue
		count.ground = count.get("ground",0)+1
		var heap := Remains.new(v,cell.x%2==0)
		if not heap.lean: heap.close = cell.y%2==0
		heap.snapped_posts = history.stumps
		heap.on_ground(cell,history.rubble,func(_p: Vector2) -> float: return v.cell_at(cell.x,cell.y).terrain)
		count.ground_piles = count.get("ground_piles",0)+heap.piles.size()
		if heap.piles.is_empty(): continue
		check(gaps(heap.vertices,heap.indices)==0,"Open rubble on the ground")
		for p in heap.vertices:
			# The foot of the field is sunk into the terrain.
			if p.y<v.cell_at(cell.x,cell.y).terrain: continue
			check(V.Routes.distance_sq(Vector2(p.x,p.z),v.routes.highways)>24.*24.,"Rubble on a highway")
			check(V.Routes.distance_sq(Vector2(p.x,p.z),v.routes.works.lines)>10.*10.,"Rubble on a works road")
