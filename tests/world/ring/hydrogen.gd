extends SceneTree
## The craters of the hydrogen bombs: one shape for eyes, feet and distance, clear
## of every road, pier and deck, a bay of the sea and a lake, and cities that lie
## in ruins by their distance. The number of a bomb as an argument looks at that
## one alone.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Terrain := Arrival.Terrain
const Volume := Arrival.Volume
const Ring := Volume.Ring
const Field := Terrain.Field
const Ponds := Terrain.Ponds
const Ruins := Terrain.Ruins
const Strikes := Arrival.History.Strikes
const Trunk := preload("res://scripts/world/ring/trunk_plan.gd")
const Freight := preload("res://scripts/world/ring/freight_plan.gd")
const SEED := Ring.DEFAULT_SEED
const SPAN := Volume.SPAN
const CITY := [Vector2i(-2,0),Vector2i(0,-2)] # A plan with decks beside each of them.
var failures := 0
var world := Ring.new(SEED)
var field: Field


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",label)


func _initialize() -> void: run.call_deferred()


func run() -> void:
	var args := OS.get_cmdline_user_args()
	for n in Field.BLASTS.size():
		if not args.is_empty() and int(args[0])!=n: continue
		var data: Dictionary = Field.BLASTS[n]
		field = Field.reaching(world,data.x,data.z,SPAN)
		check(field!=null and field.crater!=null and field.title==data.title,"The bomb of "+data.title)
		check(Field.reaching(Ring.new(SEED+1),data.x,data.z,SPAN)==null,"None in another world")
		for front in Field.FRONTS: check(Vector2(Ring.along(front.x-data.x),front.z-data.z).length()>60000.,"Away from "+front.title)
		var plan := _plan(0,0)
		var next := _plan(0 if n==0 else 1,-1 if n==0 else 0)
		_clear(plan)
		_shape(plan)
		_borders(plan,next,Vector2i(0,-1) if n==0 else Vector2i(1,0))
		if field.wet: _lake(plan)
		else: _bay()
		_towns()
		_city(CITY[n])
	print("hydrogen: ","ok" if failures==0 else "%d failures"%failures)
	quit(mini(failures,1))


func _plan(i: int, k: int) -> Terrain:
	var v := Volume.new(world,field.x+i*SPAN+Volume.HALF,field.z+k*SPAN+Volume.HALF)
	return Terrain.new(v,Terrain.sample_corners(v))


# Nothing that has to last stands where the ground was thrown about.
func _clear(plan: Terrain) -> void:
	var reach := field.crater.reach
	for lines in plan._site.lines:
		for run in lines:
			var p := Geometry2D.get_closest_point_to_segment(field.zero,Vector2(run.x,run.y),Vector2(run.z,run.w))
			check(p.distance_to(field.zero)>reach,"A road %.0f m from the middle"%p.distance_to(field.zero))
	var sampler := Volume.Sampler.new(world)
	var near := INF
	for j in range(-26,27):
		for i in range(-26,27):
			var at := Vector2i(field.x+int(field.zero.x),field.z+int(field.zero.y))/256+Vector2i(i,j)
			if sampler.storeys_at(at.x,at.y).floors.size(): near = minf(near,Vector2(i,j).length()*256.)
	check(near>reach+400.,"Decks from %.0f m"%near)
	var urban := Volume.Routes.Urban.shared(world)
	var low := Vector2i(field.x+int(field.bounds.position.x),field.z+int(field.bounds.position.y))
	for line in Trunk.new(urban).near(low.x,low.y,field.bounds.size,1000.):
		for p in line.points:
			var q := Vector2(Ring.along(line.x-field.x)+p.x,line.z-field.z+p.z)
			check(q.distance_to(field.zero)>reach+500.,"The piers of an elevated line")
	# The freight line is surveyed too late to keep craters away.
	var freight := Freight.new(urban)
	var worst := 0.
	for plain in freight.net.near(low.x,low.y,field.bounds.size,freight.margin*Freight.GRID+1000.):
		var line = freight.trunk(plain)
		for p in line.points: worst = maxf(worst,field.heat(Ring.along(line.x-field.x)+p.x,line.z-field.z+p.z))
	check(worst==0.,"No broken ground on the freight line, %.3f"%worst)
	# Small craters keep away from the piers of the others.
	var site := plan._site
	for c in field.craters(Rect2(0,0,1024,1024),plan._origin,site,Field.BOMB):
		if c.kind<Field.HYDROGEN: check(field.blown(c.x,c.z)>field.crater.radius,"None in the large bowl")


func _shape(plan: Terrain) -> void:
	var c := field.crater
	var floor_ := plan.height(field.zero.x,field.zero.y)
	check(absf(floor_-(c.level-60.))<1.,"60 m deep, %.1f"%(floor_-c.level))
	var steep := 0.
	var top := 0.
	var seen := 0
	for n in 24:
		var way := Vector2.from_angle(n*TAU/24.)
		var last := NAN
		for r in range(0,2400,4):
			var p := field.zero+way*r
			if not Rect2(1,1,SPAN-2,SPAN-2).has_point(p): break
			var h := plan.height(p.x,p.y)
			if r<1050 and not is_nan(last): steep = maxf(steep,absf(h-last)/4.)
			last = h
			if r==1000: seen += 1
			if r>900 and r<1100: top = maxf(top,h-c.level)
			if r%64==0 and r<1000:
				var pit := Field.sunken(world,plan._corner.x+int(p.x),plan._corner.y+int(p.y))
				var far := world.ground_at(plan._corner.x+int(p.x),plan._corner.y+int(p.y))+pit.x
				check(absf(far-h)<4.,"The horizon shows the same bowl, %.1f m at %d"%[far-h,r])
				check(absf(plan.broad(p.x,p.y)-h)<2.5,"So do the pages, %.1f m at %d"%[plan.broad(p.x,p.y)-h,r])
	check(seen>10,"Most of the rim in one plan")
	check(steep<.6,"One can walk down everywhere, %.2f"%steep)
	check(top>14. and top<45.,"A rim, %.0f m"%top)
	print("%s: floor %.1f m, rim %.0f m, slope %.2f"%[field.title,floor_,top,steep])


func _borders(a: Terrain, b: Terrain, way: Vector2i) -> void:
	var worst := 0.
	for n in range(0,SPAN+1,2):
		var p := Vector2(SPAN if way.x else n,0. if way.y else n)
		var q := p-Vector2(way)*SPAN
		worst = maxf(worst,absf(a.height(p.x,p.y)-b.height(q.x,q.y)))
	check(worst<.002,"No step between two plans, %.4f m"%worst)


# From the middle one can sail out.
func _bay() -> void:
	var out := -field.crater.tilt.normalized() # Down the old land.
	var free := 0
	for n in range(-6,7):
		var shut := false
		for r in range(0,2000,16):
			var p := field.zero+out.rotated(n*.06)*r
			var low := PackedFloat32Array([0.])
			Field._press(field.crater,Vector2i(p),1,1,low,PackedFloat32Array([0.]),PackedFloat32Array([0.]),PackedFloat32Array([0.]))
			if field.land(p)+low[0]>-.5: shut = true
		free += int(not shut)
	check(free>4,"Open to the sea, %d of 13 ways"%free)


func _lake(plan: Terrain) -> void:
	var bay := Vector2i(field.zero)/Volume.BAY
	var pond: Ponds.Pond = plan.ponds(bay)[0]
	check(pond.kind==Field.HYDROGEN and plan.lakes(bay)==[pond],"The lake")
	var wide := 0.
	for n in pond.shore.size():
		var p := pond.at+Vector2.from_angle(n*TAU/pond.shore.size())*pond.shore[n]
		wide = maxf(wide,pond.shore[n]*2.)
		check(absf(plan.height(p.x,p.y)-pond.level)<1.,"The shore lies at the water, %.2f"%(plan.height(p.x,p.y)-pond.level))
		check(pond in plan.ponds(Vector2i((p/Volume.BAY).floor())),"Every bay of the shore knows it")
	check(wide>900. and wide<1400.,"%.0f m wide"%wide)
	var v := Volume.new(world,plan._corner.x+Volume.HALF,plan._corner.y+Volume.HALF)
	for k in range(-2,3):
		for i in range(-2,3):
			for tree in v.cell_at(bay.x+i,bay.y+k).growth.trees: check(not pond.holds(Vector2(tree.x,tree.z)),"No tree in the lake")
	# Its sheets cover all of it, once.
	var whole := 0.
	for n in pond.shore.size(): whole += pond.shore[n]*pond.shore[(n+1)%pond.shore.size()]*sin(TAU/pond.shore.size())*.5
	var area := 0.
	for k in 16:
		for i in 16:
			var at := PackedVector3Array()
			var ink := PackedColorArray()
			var index := PackedInt32Array()
			if pond in plan.ponds(Vector2i(i,k)): Ponds.lay(pond,plan,Vector2i(i,k),at,ink,index)
			for n in range(0,index.size(),3):
				var up := (at[index[n+2]]-at[index[n]]).cross(at[index[n+1]]-at[index[n]]).y*.5
				check(up>=0.,"Water faces the sky")
				area += up
	check(absf(area-whole)<whole*.001,"%.0f of %.0f m2 of water"%[area,whole])


func _towns() -> void:
	var left := [0,0,0]
	for town in Ruins.towns(field,field.bounds): check(field.blown(town.x,town.y)>Field.NOTHING,"Nothing left in the middle")
	for ring: Array in [[2600.,5000.,Ruins.STUMP],[7200.,10500.,Ruins.FRAME]]:
		for town in Ruins.towns(field,field.bounds):
			var p := Vector2(town.x,town.y)
			if left[ring[2]]>120 or field.blown(p.x,p.y)<ring[0] or field.blown(p.x,p.y)>ring[1]: continue
			for r in Ruins.find(field,Rect2(p-Vector2.ONE*200.,Vector2.ONE*400.),Vector2i(p)-Vector2i.ONE*Volume.HALF,Field.Site.new()):
				check(r.left<=ring[2],"%s at %.0f m"%[Ruins.LEFT[r.left],field.blown(p.x,p.y)])
				check(r.away.dot((p-field.zero).normalized())>.99,"It fell away from the bomb")
				left[r.left] += 1
	check(left[Ruins.STUMP]>60 and left[Ruins.FRAME]>60 and left[Ruins.SHELL]==0,"Ruins by distance %s"%[left])


func _city(at: Vector2i) -> void:
	var x := field.x+at.x*SPAN+Volume.HALF
	var z := field.z+at.y*SPAN+Volume.HALF
	var h: Arrival.History = Arrival.generate(SEED,x,z).history
	var origin := Vector2i(x-Volume.HALF,z-Volume.HALF)/Volume.BAY
	var next: Strikes = Strikes.over(world,origin+Vector2i(Volume.SIDE,0),Volume.SIDE)
	check(h.strikes!=null and h.strikes.zero.is_finite(),"The city knows the bomb")
	var fell := [0,0]
	var all := [0,0]
	for key: Vector3i in h.decks:
		var far := h.strikes.blown(Vector2(key.x+.5,key.z+.5))
		check(next.brings_down(key.x-Volume.SIDE,key.y,key.z,0)==h.strikes.brings_down(key.x,key.y,key.z,0),"Both plans agree about %s"%key)
		if h.strikes.brings_down(key.x,key.y,key.z,0) and not h.city.plan.volume.trunks.carried(key): check(h.fallen.has(key),"Deck %s fell"%key)
		var band := int(far>8500.)
		all[band] += 1
		fell[band] += int(h.fallen.has(key))
	check(all[0]*fell[1]<all[1]*fell[0],"More fell close by: %s of %s"%[fell,all])
	# No tower with a front and windows.
	for site in h.city.sites:
		if h.fallen.has(site.key) or h.strikes.blown(Vector2(site.key.x,site.key.z))>19000.: continue
		check(h.gutted.has(site),"The tower at %s burnt out"%site.key)
	for lot in h.city.plan.volume.factories.lots:
		if lot.airport: continue
		var p: Vector2 = lot.rect.get_center()+Vector2(at*SPAN)
		if field.blown(p.x,p.y)<Field.SKELETONS: check(lot.burnt!=Vector2.ZERO,"The works at %s stopped"%lot.cell)
	for data: Dictionary in Strikes.RAIDS: for corner: Vector2i in data.great: check(Strikes.over(world,corner,1).great.size()>0,"Raids stay what they were")
	print("fallen %s of %s, gutted %d of %d"%[fell,all,h.gutted.size(),h.city.sites.size()])
