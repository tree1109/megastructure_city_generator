extends SceneTree
## Every old front lies on the border it is named after, on dry land, away from
## capitals, stations and the great freight line. Rain stands in the craters of
## the wet ones alone.
const Terrain := preload("res://scripts/world/ring/site_terrain.gd")
const Realms := preload("res://scripts/world/ring/realms.gd")
const Freight := preload("res://scripts/world/ring/freight_plan.gd")
const Volume := Terrain.Volume
const Ring := Terrain.Ring
const Field := Terrain.Field
const Ponds := Terrain.Ponds
const SPAN := Volume.SPAN
const QUICK := Vector2i(2704000,-67200)
var failures := 0
var world := Ring.new(Ring.DEFAULT_SEED)


func check(ok: bool, label: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",label)


func _initialize() -> void:
	var urban := Volume.Routes.Urban.shared(world)
	var realms := Realms.new(Realms.Net.new(urban))
	var freight := Freight.new(urban)
	var greats := 0
	var pairs := {}
	for n in Field.FRONTS.size():
		var data: Dictionary = Field.FRONTS[n]
		check(data.x%SPAN==0 and data.z%SPAN==0,"The corner of a plan: "+data.title)
		var field: Field = Field.new(n)
		_place(field,realms,freight,pairs)
		for m in n:
			var other: Dictionary = Field.FRONTS[m]
			check(Vector2(Ring.along(other.x-data.x),other.z-data.z).length()>60000.,"Fronts keep apart: %s, %s"%[data.title,other.title])
		if field.great.is_empty(): continue
		greats += 1
		_great(field,data)
	print("%d fronts between %d pairs of realms, %d large craters"%[Field.FRONTS.size(),pairs.size(),greats])
	check(pairs.size()==12,"Every pair of neighbours with room for one")
	check(greats*3>=Field.FRONTS.size() and greats*3<=Field.FRONTS.size()+2,"One large crater for three fronts")
	_borders()
	print("fronts: ","ok" if failures==0 else "%d failures"%failures)
	quit(mini(failures,1))


func _place(field: Field, realms: Realms, freight: Freight, pairs: Dictionary) -> void:
	var box := field.bounds
	var low := INF
	for j in range(0,int(box.size.y),1536):
		for i in range(0,int(box.size.x),1536):
			var p := box.position+Vector2(i,j)
			if field.heat(p.x,p.y)>0.: low = minf(low,world.ground_at(field.x+int(p.x),field.z+int(p.y)))
	check(low>25.,"Dry land, %.0f m: %s"%[low,field.title])
	var middle := field.line[field.line.size()/2]
	var x := field.x+int(middle.x)
	var z := field.z+int(middle.y)
	# Both realms of the title are close by.
	var held := {}
	for j in range(-4,5):
		for i in range(-4,5):
			var seat = realms.holder(x+i*14000,z+j*14000)
			if seat!=null and realms.realm(seat): held[realms.realm(seat).name] = true
	var named := held.keys().filter(func(name: String) -> bool: return field.title.contains(name))
	check(named.size()==2,"On the border of its title: %s, %s"%[field.title,held.keys()])
	named.sort()
	pairs[named] = true
	var town := INF
	for s in range(Realms.section_of(x)-1,Realms.section_of(x)+2):
		for at: Vector2i in realms.capitals(s): check(Vector2(Ring.along(at.x-x),at.y-z).length()>35000.,"No capital close by: "+field.title)
		for place in realms.net.cities(s):
			var p := Vector2(Ring.along(place[0]-field.x),place[1]-field.z)
			for k in range(1,field.line.size()): town = minf(town,Geometry2D.get_closest_point_to_segment(p,field.line[k-1],field.line[k]).distance_to(p))
	check(town>9000.,"No station of a city, %.1f km: %s"%[town*.001,field.title])
	check(Vector2(Ring.along(QUICK.x-x),QUICK.y-z).length()>60000.,"Not at the quick start: "+field.title)
	var near := INF
	for plain in freight.net.near(field.x+int(box.position.x),field.z+int(box.position.y),box.size,freight.margin*Freight.GRID+1000.):
		var line = freight.trunk(plain)
		for p in line.points:
			var q := Vector2(Ring.along(line.x-field.x)+p.x,line.z-field.z+p.z)
			near = minf(near,q.distance_to(q.clamp(box.position,box.end)))
	check(near>60.,"Piers of the freight line stand outside, %.0f m: %s"%[near,field.title])


func _great(field: Field, data: Dictionary) -> void:
	var cell := Vector2i((field.great[0]/SPAN).floor())
	var v := Volume.new(world,field.x+cell.x*SPAN+Volume.HALF,field.z+cell.y*SPAN+Volume.HALF)
	var plan := Terrain.new(v,Terrain.sample_corners(v))
	var at := field.great[0]-Vector2(cell*SPAN)
	check(not plan._site.blocked(at,Field.RADIUS[Field.GREAT].x*Field.REACH[Field.GREAT],true),"Free ground for the largest crater: "+data.title)
	var bay := Vector2i(at)/Volume.BAY
	var lakes := plan.lakes(bay).filter(func(p) -> bool: return p.kind==Field.GREAT)
	check(lakes.size()==int(field.wet),"A lake where it rains: "+data.title)
	if not field.wet: return
	var lake: Ponds.Pond = lakes[0]
	var wide := 0.
	for r in lake.shore: wide += r*2./lake.shore.size()
	print("%s: a lake %.0f m wide"%[data.title,wide])
	check(wide>90. and wide<260.,"Size of the lake")
	for tree in v.cell_at(bay.x,bay.y).growth.trees:
		check(lake.level-plan.height(tree.x,tree.z)<4.5,"No tree in the deep, %.1f m, %.0f m from the middle"%[lake.level-plan.height(tree.x,tree.z),Vector2(tree.x,tree.z).distance_to(at)])
	var small := 0
	for i in 16:
		for pond in plan.ponds(Vector2i(i,bay.y)):
			small += 1
			# Its shore is where the ground comes up through it.
			if pond.kind>=Field.NUKE: continue
			for n in pond.shore.size():
				var p := pond.at+Vector2.from_angle(n*TAU/pond.shore.size())*(pond.shore[n]+.01)
				check(plan.height(p.x,p.y)>pond.level-.02,"Water stays in its crater, kind %d, %.3f m, way %.2f"%[pond.kind,pond.level-plan.height(p.x,p.y),pond.shore[n]])
	check(small>60,"Puddles in the bomb craters, %d"%small)


# The rule for lakes holds on both sides of a border too.
func _borders() -> void:
	var front: Dictionary = Field.FRONTS[3]
	var plans := []
	for i in [3,4]:
		var v := Volume.new(world,front.x+i*SPAN+Volume.HALF,front.z+Volume.HALF)
		plans.append(Terrain.new(v,Terrain.sample_corners(v)))
	var worst := 0.
	for bay in Volume.SIDE:
		var a: Terrain.Broken = plans[0].broken(Vector2i(Volume.SIDE-1,bay))
		var b: Terrain.Broken = plans[1].broken(Vector2i(0,bay))
		check(a.heights.is_empty()==b.heights.is_empty(),"Neighbours agree where the front lies")
		if a.heights.is_empty(): continue
		const W := Terrain.ACROSS+1
		for n in W: worst = maxf(worst,absf(a.heights[n*W+W-1]-b.heights[n*W]))
	check(worst<.002,"No step between two plans, %.4f m"%worst)
