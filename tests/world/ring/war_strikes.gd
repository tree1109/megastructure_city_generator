extends SceneTree
## Decks that were bombed: the same on both sides of every plan, holes that keep
## clear of whatever still carries traffic, and pits that one can walk out of.
## The number of a raid as an argument looks at that one alone.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Infill := preload("res://scripts/world/ring/street_infill.gd")
const History := Arrival.History
const Strikes := History.Strikes
const Volume := Arrival.Volume
const Ring := Volume.Ring
const SEED := Ring.DEFAULT_SEED
const SPAN := Volume.SPAN
const BAY := Volume.BAY
var failures := 0
var corner: Vector2i # Of the grid, below the largest bomb.


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",label)


func _initialize() -> void: run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	for n in Strikes.RAIDS.size():
		if not args.is_empty() and int(args[0])!=n: continue
		print(Strikes.RAIDS[n].title)
		corner = Strikes.RAIDS[n].great[0]
		await _raid(n==0)
	print("war_strikes: ","ok" if failures==0 else "%d failures"%failures)
	quit(mini(failures,1))


func _raid(first: bool) -> void:
	var x := floori(corner.x*BAY/float(SPAN))*SPAN+Volume.HALF
	var z := floori(corner.y*BAY/float(SPAN))*SPAN+Volume.HALF
	var west: History = Arrival.generate(SEED,x,z).history
	var east: History = Arrival.generate(SEED,x+SPAN,z).history
	_reach(x,z)
	_borders(west,east)
	_great(west)
	_holes(west)
	if first: _holes(east)
	await _climb(west)


func _reach(x: int, z: int) -> void:
	var low := Vector2i(x-Volume.HALF,z-Volume.HALF)/BAY
	check(Strikes.over(Ring.new(SEED),low,Volume.SIDE)!=null,"A raid behind the front")
	check(Strikes.over(Ring.new(SEED+1),low,Volume.SIDE)==null,"None in another world")
	check(Strikes.over(Ring.new(SEED),low+Vector2i(200,0),Volume.SIDE)==null,"None further away")
	check(Strikes.over(Ring.new(SEED),Vector2i(2704000-Volume.HALF,-67200-Volume.HALF)/BAY,Volume.SIDE)==null,"None at the quick start")


# Bays beyond the border roll the same bombs from either side.
func _borders(west: History, east: History) -> void:
	var same := true
	for k in Volume.SIDE:
		for i in range(-2,3):
			var a := west.strikes.hits(Volume.SIDE+i,k)
			var b := east.strikes.hits(i,k)
			same = same and a.size()==b.size() and is_equal_approx(west.strikes.away(Volume.SIDE+i,k),east.strikes.away(i,k))
			for n in mini(a.size(),b.size()): same = same and a[n].salt==b[n].salt and a[n].at()==b[n].at() and a[n].kind==b[n].kind
	check(same,"Both plans agree about every bomb")
	# And both know which decks along the border came down.
	for key: Vector3i in west.fallen:
		if key.x<Volume.SIDE-1: continue
		var twin := key-Vector3i(Volume.SIDE,0,0)
		if key.z>=0 and key.z<Volume.SIDE: check(east.fallen.has(twin),"Deck %s fell on both sides"%key)
	for h: History in [west,east]:
		for row: Array in h.holes.values()+h.pits.values():
			for hit: Strikes.Hit in row: check(hit.radius>0.,"A radius")


# Two by two bays came down, and nothing the trunk line stands on.
func _great(h: History) -> void:
	var v := h.city.plan.volume
	var at := corner-Vector2i(v.x-Volume.HALF,v.z-Volume.HALF)/BAY
	var gone := 0
	var all := 0
	for k in [at.y-1,at.y]:
		for i in [at.x-1,at.x]:
			for y in v.cell_at(i,k).floors:
				var key := Vector3i(i,y,k)
				check(h.fallen.has(key) or v.trunks.carried(key),"Deck %s fell"%key)
				gone += int(h.fallen.has(key))
				all += 1
	check(all>=8 and gone>=all-1,"A gap through all storeys")
	check(h.cores.has(at) and h.columns[at].grade==History.Damage.BROKEN if h.columns.has(at) else h.cores.has(at),"The core broke")
	for key: Vector3i in h.fallen: check(not v.trunks.carried(key) or h.strikes.away(key.x,key.z)>3.,"Deck %s below the trunk line stands"%key)
	print("fell: ",h.fallen.size(),", gutted ",h.gutted.size())
	check(h.gutted.size()>20,"Tall buildings burnt out")


func _holes(h: History) -> void:
	var city := h.city
	var kinds := [0,0,0]
	for bombs: Dictionary in [h.holes,h.pits]:
		for key: Vector3i in bombs:
			var form := Terrace.new(city,key,h,false)
			var row: Array = bombs[key]
			check((form.craters.size() if bombs==h.holes else form.pits.size())==row.size(),"Every hole of %s opened"%key)
			check(form.basin<0 and not h.fallen.has(key),"Pavement at %s"%key)
			# The cap covers the outline and nothing of the hole.
			var area := 0.
			for i in range(0,form.indices.size(),3):
				var a := form.vertices[form.indices[i]]
				var b := form.vertices[form.indices[i+1]]
				var c := form.vertices[form.indices[i+2]]
				if a.y==key.y and b.y==key.y and c.y==key.y: area += absf((c-a).cross(b-a).y)*.5
			var whole := 0.
			for i in form.plan.size(): whole += form.plan[i-1].cross(form.plan[i])*.5
			check(absf(absf(whole)-area)<2.,"Deck %s has a cap of %.0f for %.0f m2"%[key,area,absf(whole)])
			var c := Vector2(city.built_networks[city.Net.ROAD].position(key).x,city.built_networks[city.Net.ROAD].position(key).z)
			for hit: Strikes.Hit in row:
				kinds[hit.kind] += 1
				var p := Vector2(key.x,key.z)*BAY+hit.at()
				for d: Vector3i in city.street_arms.get(key,[]):
					var half: float = city.built_networks[city.Net.ROAD].half_width(key,d)
					check(Geometry2D.get_closest_point_to_segment(p,c,c+Vector2(d.x,d.z)*BAY*.5).distance_to(p)>half+hit.radius,"Hole of %s off the street"%key)
				var room := Rect2(p,Vector2.ZERO).grow(hit.radius)
				check(not city.viaducts.on_pier(room,key.y) and not city.plan.volume.trunks.carried(key),"Hole of %s clear of piers"%key)
				for r: Rect2 in city.viaducts.metro.holes(key)+city.viaducts.metro.huts(key): check(not r.intersects(room),"Hole of %s clear of the metro"%key)
				check(not city.special.has(key) and not city.plan.volume.is_partial(key),"Hole of %s in a plain bay"%key)
	print("pits %d, through %d, large %d"%kinds)
	check(kinds[0]>20 and kinds[1]>4 and kinds[2]>1,"Bombs of every size")


# Someone who fell in walks out over the slab, and no lane hangs over the pit.
func _climb(h: History) -> void:
	var stage_bay: Stage.Bay
	var walked := 0
	for key: Vector3i in h.pits:
		if walked>=3: break
		walked += 1
		var bay := Stage.Bay.new()
		bay.ground_material.shader = preload("res://shaders/viewer/ring_ground.gdshader")
		Stage._construct(bay,Vector2i(key.x,key.z),{"terrain":Arrival.generate(SEED,h.city.plan.volume.x,h.city.plan.volume.z).terrain,"history":h},Stage.Routes.new(Stage.Space.new(h,key)),true,key.y)
		root.add_child(bay)
		await physics_frame
		await physics_frame
		var space := bay.get_world_3d().direct_space_state
		var body := CapsuleShape3D.new()
		body.radius = .28
		body.height = 1.7
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = body
		for pit in Terrace.new(h.city,key,h).pits:
			var last := NAN
			var worst := 0.
			var bumps := [0,0,0]
			var s: float = pit.top-2.
			while s<pit.foot-.6:
				var p: Vector2 = pit.at(s,0.)
				var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x,key.y+pit.slope(s)+1.2,p.y),Vector3(p.x,key.y-16.,p.y))
				var hit := space.intersect_ray(ray)
				check(not hit.is_empty(),"Something to stand on in %s"%key)
				if hit.is_empty(): break
				if not is_nan(last) and absf(hit.position.y-last)>.32: print("step at %.2f from %.2f to %.2f, top %.2f"%[s,last-key.y,hit.position.y-key.y,pit.top])
				if not is_nan(last): worst = maxf(worst,absf(hit.position.y-last))
				last = hit.position.y
				# Litter by the way leaves one side of it free.
				for n in 3:
					var side: Vector2 = pit.at(s,[0.,-2.,2.][n])
					query.transform = Transform3D(Basis.IDENTITY,Vector3(side.x,hit.position.y+1.2,side.y))
					bumps[n] += int(not space.intersect_shape(query,1).is_empty())
				s += .25
			check(worst<.32,"A slope without a step in %s: %.2f"%[key,worst])
			check(0 in bumps,"Room for the head in %s: %s"%[key,bumps])
			check(absf(last-(key.y-14.))<.7,"Down to the floor of %s: %.2f"%[key,last-key.y])
			# From above one sees the slab or the floor, not a street.
			var high := 0
			for p: Vector2 in pit.ring:
				var q: Vector2 = pit.center.lerp(p,.86)
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(q.x,key.y+1.5,q.y),Vector3(q.x,key.y-16.,q.y)))
				high += int(not hit.is_empty() and hit.position.y>key.y-.25)
			check(high<=2,"Nothing over the pit of %s: %d"%[key,high])
		bay.queue_free()
		await process_frame
	print("climbed out of the pits of %d bays"%walked)
