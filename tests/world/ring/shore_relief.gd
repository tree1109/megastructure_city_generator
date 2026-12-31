extends SceneTree
## Distant pages draw the coast that a walker finds on arrival: same water,
## same yards, no gaps between bays, pages and tiers.
const Page := preload("res://scripts/world/ring/skyline_page.gd")
const Horizon := preload("res://scripts/world/ring/horizon_page.gd")
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Volume := Terrain.Volume
const Ring := Terrain.Ring
const Shore := Page.Shore
const SEED := 114514
const GRID := 128 # Samples across a plan.
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",label)


func _plan(at: Vector2i) -> Dictionary:
	var chunk := Ring.Chunk.new(SEED,at.x,at.y,Volume.SPAN)
	var v := Volume.new(Ring.new(SEED),chunk.center_x(),chunk.center_z())
	var page := Page.new()
	page.shore = Shore.new(v.data,chunk.start_x,chunk.start_z,v.height_at,Terrain.DIV,v)
	return {"chunk":chunk,"volume":v,"terrain":Terrain.new(v,Terrain.sample_corners(v)),"page":page}


func _same_water(plan: Dictionary) -> void:
	var v: Volume = plan.volume
	var plain := Page.new()
	plain.shore = Shore.new(v.data,0,0,func(_x: int, _z: int) -> float: return 1000.,Terrain.DIV)
	var smooth := 0
	var wrong := 0
	var worst := 0.
	for j in GRID:
		for i in GRID:
			var p := (Vector2(i,j)+Vector2.ONE*.5)*Volume.SPAN/GRID
			var h: float = plan.terrain.height(p.x,p.y)
			var coarse := plain._altitude(v,{},p)
			var far: float = plan.page._altitude(v,{},p)
			smooth += int((coarse>0.)!=(h>0.))
			wrong += int((far>0.)!=(h>0.))
			if absf(coarse)<Volume.RELIEF-3.: worst = maxf(worst,absf(far-h))
	print("%s wrong water: %.2f %% of a smooth page, %.3f %% now, %.3f m off"%[plan.chunk.key,100.*smooth/GRID/GRID,100.*wrong/GRID/GRID,worst])
	check(smooth>GRID*GRID/100,"A plan with a coast")
	check(wrong==0,"Same water near and far")
	check(worst<.01,"Same ground at the waterline")


# Works yards stay level, and so does the ground around a core.
func _level_yards(plan: Dictionary) -> void:
	var v: Volume = plan.volume
	var yards := 0
	var cores := 0
	var worst := 0.
	for yard in v.routes.works.yards:
		if not plan.page.shore.bays.has(yard.cell): continue
		yards += 1
		for d: Vector2 in [Vector2(152,152),Vector2(100,152),Vector2(204,180)]:
			var p := Vector2(yard.cell*Volume.BAY)+d
			worst = maxf(worst,absf(plan.page._altitude(v,{},p)-plan.terrain.height(p.x,p.y)))
	for c: Vector2i in v.pads:
		var p := Vector2(c*Volume.BAY)+Vector2(64,64)
		var bay := Vector2i(p/Volume.BAY)
		if v.pads[c]>Volume.RELIEF or not plan.page.shore.bays.has(bay): continue
		cores += 1
		worst = maxf(worst,absf(plan.page._altitude(v,{},p)-plan.terrain.height(p.x,p.y)))
	print("%s yards %d, cores %d, %.3f m off"%[plan.chunk.key,yards,cores,worst])
	check(yards>0,"A coast with yards")
	check(worst<.5,"Level yards")


# Heights along the border of a bay, whether it was refined or not.
static func _edge(shore: Shore, corner: Callable, bay: Vector2i, along: Vector2i, side: Vector2i) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	for i in shore.steps+1:
		if shore.bays.has(bay):
			var at := side*shore.steps+along*i
			out.append(shore.bays[bay][at.y*(shore.steps+1)+at.x])
		else: out.append(lerpf(corner.call(bay.x+side.x,bay.y+side.y),corner.call(bay.x+side.x+along.x,bay.y+side.y+along.y),float(i)/shore.steps))
	return out


func _no_gaps(shore: Shore, corner: Callable) -> void:
	var worst := 0.
	var seams := 0
	for z in Volume.SIDE:
		for x in Volume.SIDE:
			for d: Vector2i in [Vector2i.RIGHT,Vector2i.DOWN]:
				var a := Vector2i(x,z)
				var b := a+d
				if b.x>=Volume.SIDE or b.y>=Volume.SIDE: continue
				if shore.bays.has(a)!=shore.bays.has(b): seams += 1
				var along := Vector2i(d.y,d.x)
				var p := _edge(shore,corner,a,along,d)
				var q := _edge(shore,corner,b,along,Vector2i.ZERO)
				for i in p.size(): worst = maxf(worst,absf(p[i]-q[i]))
	print("Bays %d, %d borders to plain ones, widest gap %.5f m"%[shore.bays.size(),seams,worst])
	check(worst<.001,"No gap between bays")


func _horizon(at: Vector2i) -> void:
	var survey := Volume.Sampler.new(Ring.new(SEED))
	var chunk := Ring.Chunk.new(SEED,at.x,at.y,Volume.SPAN)
	var rims: Array[Dictionary] = []
	for n in 2:
		var page := Horizon.new()
		page.build(chunk.neighbour(Vector2i(n,0)),survey,false)
		var lowest := INF
		var rim := {}
		for i in page.vertices.size():
			var p := page.vertices[i]
			if page.colors[i].a==.48 or p.y>60.: continue
			lowest = minf(lowest,p.y)
			if p.x==(Volume.SPAN if n==0 else 0): rim[p.z] = p.y
		check(page.water==(lowest<0.),"A page with ponds asks for the sea")
		rims.append(rim)
	var worst := 0.
	for z: float in rims[0]: if rims[1].has(z): worst = maxf(worst,absf(rims[0][z]-rims[1][z]))
	print("Horizon seam of %d points, widest gap %.5f m"%[rims[0].size(),worst])
	check(rims[0].size()>=17 and worst<.001,"Horizon pages meet")


func _initialize() -> void:
	for at: Vector2i in [Vector2i(1992104,-515959),Vector2i(1992104,-511863)]:
		var plan := _plan(at)
		_same_water(plan)
		_no_gaps(plan.page.shore,plan.volume.height_at)
	var works := _plan(Vector2i(2205696,-321536))
	_level_yards(works)
	_no_gaps(works.page.shore,works.volume.height_at)
	_horizon(Vector2i(1992104,-515959))
	print("Shore relief failures: ",failures)
	quit(failures)
