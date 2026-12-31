extends SceneTree
## Craters of the old fronts: one ground for eyes, feet and distance, the same on
## both sides of every plan, and never on a road or below a column.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const Ground := preload("res://scripts/viewer/structure/deck_ground.gd")
const Stage := preload("res://scripts/world/view/ring_stream.gd")
const Volume := Terrain.Volume
const Ring := Terrain.Ring
const Field := Terrain.Field
const SEED := Ring.DEFAULT_SEED
const SPAN := Volume.SPAN
var failures := 0
var front: Dictionary = Field.FRONTS[0]


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",label)


func _plan(i: int, k: int) -> Terrain:
	var v := Volume.new(Ring.new(SEED),front.x+i*SPAN+Volume.HALF,front.z+k*SPAN+Volume.HALF)
	volumes[Vector2i(i,k)] = v
	return Terrain.new(v,Terrain.sample_corners(v))


var volumes := {}


func _initialize() -> void: run.call_deferred()


func run() -> void:
	_places()
	var west := _plan(2,3)
	var east := _plan(3,3)
	var north := _plan(2,2)
	_borders(west,east,north)
	_walking(west)
	_sizes(west)
	_far(west)
	_threads(east)
	var crossed := _plan(4,3)
	_roads(crossed)
	_green(west,volumes[Vector2i(2,3)])
	_green(crossed,volumes[Vector2i(4,3)])
	_towns(west,crossed)
	await _landing()
	await _houses(crossed)
	print("battlefield: ","ok" if failures==0 else "%d failures"%failures)
	quit(mini(failures,1))


# One seed has this front. Everywhere else the ground stays as it was.
func _places() -> void:
	var at := Vector2i(front.x+2*SPAN,front.z+3*SPAN)
	check(Field.reaching(Ring.new(SEED),at.x,at.y,SPAN)!=null,"A front between the realms")
	check(Field.reaching(Ring.new(SEED+1),at.x,at.y,SPAN)==null,"No front in another world")
	check(Field.reaching(Ring.new(SEED|Ring.TRIAL),at.x,at.y,SPAN)==null,"No front in the trial land")
	check(Field.reaching(Ring.new(SEED),2704000,-67200,SPAN)==null,"No front at the quick start")
	var v := Volume.new(Ring.new(SEED),2704000,-67200)
	check(not Terrain.new(v,Terrain.sample_corners(v)).field,"Plain ground at the quick start")


func _borders(west: Terrain, east: Terrain, north: Terrain) -> void:
	var worst := 0.
	var rough := 0.
	var turned := 0.
	for bay in Volume.SIDE:
		var a := west.broken(Vector2i(Volume.SIDE-1,bay))
		var b := east.broken(Vector2i(0,bay))
		var c := west.broken(Vector2i(bay,0))
		var d := north.broken(Vector2i(bay,Volume.SIDE-1))
		check(a.heights.is_empty()==b.heights.is_empty() and c.heights.is_empty()==d.heights.is_empty(),"Neighbours agree where the front lies")
		if a.heights.is_empty(): continue
		const W := Terrain.ACROSS+1
		for n in W:
			worst = maxf(worst,absf(a.heights[n*W+W-1]-b.heights[n*W]))
			turned = maxf(turned,a.normals[n*W+W-1].distance_to(b.normals[n*W]))
			if n: rough = maxf(rough,absf(a.heights[n*W+W-1]-a.heights[(n-1)*W+W-1]))
			if not c.heights.is_empty(): worst = maxf(worst,absf(c.heights[n]-d.heights[(W-1)*W+n]))
	print("borders %.5f m apart, normals %.4f, steps up to %.2f m"%[worst,turned,rough])
	check(worst<.002,"No step between two plans")
	check(turned<.01,"No seam in the light between two plans")
	check(rough>.4,"Craters lie on the border as well")


# What is drawn is what is walked on.
func _walking(plan: Terrain) -> void:
	var bay := Vector2i(8,7)
	var region := Rect2(Vector2(bay)*Volume.BAY,Vector2.ONE*Volume.BAY)
	var ground := Ground.new()
	ground.update_patch(plan,region)
	check(ground.scarred and ground.faces.size()==Terrain.ACROSS*Terrain.ACROSS*6,"Fine ground near the traveller")
	var worst := 0.
	for n in range(0,ground.faces.size(),3*41):
		var p := (ground.faces[n]*.2+ground.faces[n+1]*.5+ground.faces[n+2]*.3)+ground.position
		worst = maxf(worst,absf(plan.height(p.x,p.z)-p.y))
	check(worst<.003,"Feet on the drawn triangles, %.4f m"%worst)
	var middle := Ground.new()
	middle.update_patch(plan,region,2)
	check(middle.faces.is_empty() and middle.mesh.get_aabb().size.x==Volume.BAY,"Middle bays without collision")
	ground.free()
	middle.free()


func _sizes(plan: Terrain) -> void:
	var great: Vector2 = front.great[0]-Vector2(plan._origin)
	check(not plan._site.blocked(great,Field.RADIUS[Field.GREAT].x*Field.REACH[Field.GREAT],true),"Free ground for the largest crater")
	var rim := 0.
	for n in 16:
		var p := great+Vector2.from_angle(n*TAU/16.)*Field.RADIUS[Field.GREAT].x
		rim += plan.height(p.x,p.y)/16.
	var deep := rim-plan.height(great.x+12.,great.y+20.)
	check(deep>60. and deep<125.,"Depth of the largest crater, %.1f m"%deep)
	var counts := [0,0,0,0,0]
	var area := Rect2(Vector2(plan._origin)+Vector2(1536,768),Vector2(1024,512))
	for c in plan.field.craters(area,plan._origin,plan._site):
		if not area.has_point(Vector2(c.x,c.z)): continue
		counts[c.kind] += 1
		check(c.radius>=Field.RADIUS[c.kind].x and c.radius<=Field.RADIUS[c.kind].y,"Width of "+Field.TITLES[c.kind])
		check(c.depth>=Field.DEPTH[c.kind].x and c.depth<=Field.DEPTH[c.kind].y,"Depth of "+Field.TITLES[c.kind])
	var dense: float = (counts[0]+counts[1])/.524288
	print("craters at the front ",counts,", %d per km2"%dense)
	check(dense>3000. and dense<6000.,"Density at the front")
	check(plan.field.heat(10240.,2000.)==0.,"The front ends")


# Pages without the exact plan show the largest craters in the same place.
func _far(plan: Terrain) -> void:
	var v: Volume = volumes[Vector2i(2,3)]
	var page := Page.new()
	page.shore = Page.Shore.new(v.data,v.x-Volume.HALF,v.z-Volume.HALF,v.height_at,Terrain.DIV,v)
	var great: Vector2 = front.great[0]-Vector2(plan._origin)
	var bay := Vector2i(great)/Volume.BAY
	check(page.shore.bays.has(bay),"A distant page with the largest crater")
	var worst := 0.
	for n in 40:
		var p := (great/32.).round()*32.+Vector2(n%8-4,n/8-2)*32.
		var i := plan.index(int(p.x)/32,int(p.y)/32)
		var exact := plan.points[i].y-plan._plain[i]
		var u := p/Volume.BAY-(p/Volume.BAY).floor()
		var q := Vector2i((p/Volume.BAY).floor())
		var base := lerpf(lerpf(v.height_at(q.x,q.y),v.height_at(q.x+1,q.y),u.x),lerpf(v.height_at(q.x,q.y+1),v.height_at(q.x+1,q.y+1),u.x),u.y)
		worst = maxf(worst,absf(page._altitude(v,{},p)-base-exact))
	check(worst<.01,"Same crater near and far, %.3f m"%worst)
	check(plan.broad(great.x,great.y)<plan._plain[plan.index(int(great.x)/32,int(great.y)/32)]-50.,"Exact pages show it as well")


# The builder, a page and the traveller may all be the first to ask.
func _threads(plan: Terrain) -> void:
	var found := []
	found.resize(6)
	var task := WorkerThreadPool.add_group_task(func(n: int) -> void: found[n] = plan.broken(Vector2i(5,5)),6)
	WorkerThreadPool.wait_for_group_task_completion(task)
	check(found.all(func(b) -> bool: return b==found[0] and not b.heights.is_empty()),"One ground for all threads")


func _roads(plan: Terrain) -> void:
	var v: Volume = volumes[Vector2i(4,3)]
	var worst := 0.
	var seen := 0
	for run in v.routes.highways:
		var a := Vector2(run.x,run.y)
		var b := Vector2(run.z,run.w)
		var side := (b-a).normalized().orthogonal()
		for s in range(0,int(a.distance_to(b)),7):
			for across: float in [-19.,-9.,0.,9.,19.]:
				var p := a.move_toward(b,s)+side*across
				if not Rect2(0,0,SPAN,SPAN).has_point(p): continue
				var n := plan.index(floori(p.x/32),floori(p.y/32))
				var u := p.x/32-floorf(p.x/32)
				var w := p.y/32-floorf(p.y/32)
				var c := plan._plain
				var was := c[n]*(1.-u-w)+c[n+1]*u+c[n+Terrain.STRIDE]*w if u+w<=1. else c[n+Terrain.STRIDE+1]*(u+w-1.)+c[n+1]*(1.-w)+c[n+Terrain.STRIDE]*(1.-u)
				worst = maxf(worst,plan.height(p.x,p.y)-was)
				if across==0.: worst = maxf(worst,absf(plan.height(p.x,p.y)-was))
				seen += 1
	print("%d points of highways, the ground moved %.3f m"%[seen,worst])
	check(seen>2000,"A highway across the front")
	check(worst<.1,"Roads stay clear of craters and clods") # Asphalt lies .14 m above the ground.
	for c in plan.field.craters(Rect2(plan._origin,Vector2.ONE*SPAN),plan._origin,plan._site,Field.BUSTER):
		var p := Vector2(c.x-plan._origin.x,c.z-plan._origin.y)
		for post in v.posts: check(Vector2(post*Volume.BAY).distance_to(p)>c.reach,"No large crater below a column")


# Plants came back, thickest in the bowls, and never on a road.
func _green(plan: Terrain, v: Volume) -> void:
	var all := Rect2(plan._origin,Vector2.ONE*SPAN)
	var roads: Array = Array(v.routes.highways)+Array(v.routes.lanes)
	for trees: bool in [false,true]:
		var parts := 0
		var close := 1e9
		for k in Volume.SIDE:
			for i in Volume.SIDE:
				var area := Rect2(plan._origin+Vector2i(i,k)*Volume.BAY,Vector2.ONE*Volume.BAY)
				for plant in plan.field.regrowth(area,plan._origin,plan._site,trees):
					parts += 1
					var p := Vector2(plant.x,plant.y)
					for run: Vector4 in roads: close = minf(close,Geometry2D.get_closest_point_to_segment(p,Vector2(run.x,run.y),Vector2(run.z,run.w)).distance_to(p))
		var whole := plan.field.regrowth(all,plan._origin,plan._site,trees).size()
		print("%s: %d, the nearest %.1f m from a road"%["trees" if trees else "bushes",parts,close])
		check(parts==whole,"Every plant belongs to one bay, %d of %d"%[parts,whole])
		check(parts>(800 if trees else 20000),"An old front is green")
		if not roads.is_empty(): check(close>(14. if trees else 12.),"No plants on a road")
	var standing := 0
	for cell in v.bays: if cell and cell.growth: standing += cell.growth.trees.size()
	check(standing>500,"Near stands and distant pages know the young trees, %d"%standing)


# Less is left of the towns the closer they lie to the largest crater. None of
# their houses stands on a road or in a crater, and none has glass or lamps.
func _towns(plan: Terrain, crossed: Terrain) -> void:
	const Ruins := Terrain.Ruins
	var great: Vector2 = front.great[0]-Vector2(plan._origin)
	var near := [0,0,0]
	var all := 0
	for terrain: Terrain in [plan,crossed]:
		var v: Volume = volumes[Vector2i(2 if terrain==plan else 4,3)]
		for k in Volume.SIDE:
			for i in Volume.SIDE:
				for r: Ruins.Ruin in terrain.ruins(Vector2i(i,k)):
					all += 1
					var far: float = r.at.distance_to(great)/Field.RADIUS[Field.GREAT].x
					if terrain==plan and far<2.4: near[r.left] += 1
					for run in v.routes.highways:
						var close := Geometry2D.get_closest_point_to_segment(r.at,Vector2(run.x,run.y),Vector2(run.z,run.w))
						check(r.distance(close)>18.,"No house on a highway")
					check(terrain._site.housed(r.at,.1),"Craters know every house")
					for part in Ruins.new(r,func(_p: Vector2) -> float: return 100.).parts:
						check(part.finish in [Ruins.STONE,Ruins.STEEL],"Bare concrete and steel")
						check(part.t.origin.is_finite() and absf(part.t.basis.determinant())>0.,"Sound bodies")
		var under := 0
		for c in terrain.field.craters(Rect2(terrain._origin,Vector2.ONE*SPAN),terrain._origin,terrain._site):
			var p := Vector2(c.x-terrain._origin.x,c.z-terrain._origin.y)
			if terrain._site.housed(p,c.radius): under += 1
		check(under==0,"No crater below a house, %d"%under)
	print("%d ruins, next to the largest crater "%all,near)
	check(all>300,"Towns on the front")
	check(near[Ruins.SHELL]==0 and near[Ruins.FRAME]==0,"Only footings next to the largest crater")
	for lot in volumes[Vector2i(4,3)].factories.lots+Volume.new(Ring.new(SEED),front.x+4*SPAN+Volume.HALF,front.z+2*SPAN+Volume.HALF).factories.lots:
		check(lot.burnt!=Vector2.ZERO and lot.lamps.is_empty() and lot.marks.is_empty(),"Works at the front stand empty")


# In through the door and up the first stairs, without a bump.
func _houses(plan: Terrain) -> void:
	const Ruins := Terrain.Ruins
	var v: Volume = volumes[Vector2i(4,3)]
	var cell := Vector2i(6,8)
	var patch := Stage.Grid.Arrival.generate(SEED,v.x,v.z)
	var bay: Stage.Bay = Stage.Bay.new()
	bay.ground_material.shader = preload("res://shaders/viewer/ring_ground.gdshader")
	var before := Time.get_ticks_msec()
	Stage._construct(bay,cell,{"terrain":patch.terrain,"history":patch.history},Stage.Routes.new(Stage.Space.new(patch.history,Vector3i(cell.x,0,cell.y))),true,0)
	print("a bay with a town in %d ms, %d shapes"%[Time.get_ticks_msec()-before,bay.shapes()])
	root.add_child(bay)
	await physics_frame
	await physics_frame
	var space := bay.get_world_3d().direct_space_state
	var body := CapsuleShape3D.new()
	body.radius = .28
	body.height = 1.7
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = body
	var walked := 0
	var bumps := 0
	var held := 0
	for r: Ruins.Ruin in plan.ruins(cell):
		if r.kind!=Ruins.HOUSE or r.left==Ruins.STUMP or r.size.y<10.: continue
		var ruin := Ruins.new(r,func(p: Vector2) -> float: return plan.height(p.x,p.y))
		for flight in ruin.flights.slice(0,2):
			walked += 1
			for n in range(1,10):
				var p: Vector3 = flight[0].lerp(flight[1],n/10.)
				query.transform = Transform3D(Basis.IDENTITY,p+Vector3.UP*1.12)
				if not space.intersect_shape(query,1).is_empty(): bumps += 1
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP,p-Vector3.UP*.6)).is_empty(): held += 1
	print("%d flights of stairs, %d bumps, %d holes"%[walked,bumps,held])
	check(walked>4 and bumps<=walked/3 and held==0,"Stairs to walk up")
	bay.queue_free()
	await process_frame


# A traveller falls onto the same ground that everything else asks for.
func _landing() -> void:
	var patch := Stage.Grid.Arrival.generate(SEED,front.x+2*SPAN+Volume.HALF,front.z+3*SPAN+Volume.HALF)
	var plan: Terrain = patch.terrain
	var bay: Stage.Bay = Stage.Bay.new()
	bay.ground_material.shader = preload("res://shaders/viewer/ring_ground.gdshader")
	var cell := Vector2i(8,7)
	Stage._construct(bay,cell,{"terrain":plan,"history":patch.history},Stage.Routes.new(Stage.Space.new(patch.history,Vector3i(cell.x,0,cell.y))),true,0)
	root.add_child(bay)
	await physics_frame
	await physics_frame
	var space := bay.get_world_3d().direct_space_state
	var worst := 0.
	var missed := 0
	var trunks := 0
	for n in 400:
		var p := (Vector2(cell)+Vector2(fposmod(n*.618,1.),fposmod(n*.7548,1.)))*Volume.BAY
		var h := plan.height(p.x,p.y)
		var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x,h+1.,p.y),Vector3(p.x,h-3.,p.y))
		var hit := space.intersect_ray(ray)
		# Dead trunks stand in the way of a few.
		if hit.is_empty(): missed += 1
		elif hit.position.y>h+.3: trunks += 1
		else: worst = maxf(worst,absf(hit.position.y-h))
	print("landing %.3f m off, %d missed"%[worst,missed])
	check(missed==0 and trunks<8 and worst<.02,"Solid ground in the craters")
	bay.queue_free()
	await process_frame
