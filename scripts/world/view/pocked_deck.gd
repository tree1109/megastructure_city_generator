extends RefCounted
## The paving round the holes that bombs left, see war_strikes.gd: marks of
## shells, cracks that run away from every hole, and the soil that has gathered
## since, with whatever took root in it. Only on decks that lie open to the sky.
const Strikes := preload("res://scripts/world/ring/war_strikes.gd")
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Paving := preload("res://scripts/world/view/deck_carpet.gd")
const Quarter := preload("res://scripts/world/view/grown_street_view.gd")
const Broken := preload("res://scripts/world/view/street_break_view.gd")
const Scrub := preload("res://scripts/world/view/scrub.gd")
const SOIL := ["4e5138","55553c","484f33","524c37"]
# Not so green that the shader takes it for a planted deck.
const MOSS := ["4a5230","535c36","434b2c"]
const SCAR := "5d615d" # Fresh concrete under the paving,
const CHAR := "4b4d49" # and the middle of a mark.
# Above the paint of the carpet, one over the other.
const DIRT := .057
const MARK := .063
const DEEP := .069
const PATCHES := 40 # Of each at the most, in one bay.
const SHELLS := 34


static func draw(target, carpet: Paving, plan: Plan, deck: Plan.Space) -> void:
	var history := deck.history
	var strikes: Strikes = history.strikes
	var key := deck.key
	var heat := strikes.heat(key.x,key.z)
	if heat<=.04 or not strikes.open(history,key): return
	var near: bool = target.detail==target.Detail.NEAR
	var c: Vector3 = history.built_roads.position(key)
	var bay := Rect2(c.x,c.z,0,0).grow(Plan.HALF)
	var ground := plan.ground if not plan.ground.is_empty() else Broken._corners(bay)
	var taken := _standing(plan,deck)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([deck.id,"pocked"])
	var green: Array[Array] = [[],[]]
	var lay := func(ring: PackedVector2Array,lift: float,ink: String) -> void: Quarter._lay(carpet,ring,bay,ground,plan.whole,lift,Color(ink),Paving.STONE)
	var grow := func(p: Vector2,high: float,kind: int) -> void:
		if not bay.grow(-.5).has_point(p) or not plan.whole and not Geometry2D.is_point_in_polygon(p,ground): return
		for r: Rect2 in taken: if r.has_point(p): return
		for ring in plan.pits: if Geometry2D.is_point_in_polygon(p,ring): return
		green[kind].append(Transform3D(Basis(Vector3.UP,rng.randf()*TAU)*Basis.from_scale(Vector3(high*1.3,high,high*1.3)),Vector3(p.x,key.y-.04,p.y)))
	var firm: int = carpet.faces.size()
	# Every roll happens, so that both levels of detail agree.
	for i in roundi(PATCHES*sqrt(heat)):
		var p := bay.position+Vector2(rng.randf(),rng.randf())*Plan.HALF*2.
		var wide := rng.randf_range(1.6,6.)
		var turn := rng.randf()*PI
		var slim := rng.randf_range(.45,.95)
		for n in 6: # Several small ones make an outline that is not round.
			var q := p+(Vector2.from_angle((n+rng.randf()*.6)*TAU/5.)*wide*(.42 if n<5 else 0.)*Vector2(1.,slim)).rotated(turn)
			lay.call(_blot(rng,q,wide*rng.randf_range(.5,.75),slim,rng.randf()*PI,9),DIRT,SOIL[i%SOIL.size()])
			if n<3: lay.call(_blot(rng,q.lerp(p,.5),wide*rng.randf_range(.24,.42),slim,rng.randf()*PI,8),DIRT+.003,MOSS[i%MOSS.size()])
		for n in 3+int(wide*1.3):
			var q := p+(Vector2.from_angle(rng.randf()*TAU)*sqrt(rng.randf())*wide*Vector2(1.,slim)).rotated(turn)
			var kind := int(rng.randf()<.45)
			grow.call(q,rng.randf_range(.45,1.1) if n%4 else rng.randf_range(1.1,2.4),kind)
	for i in roundi(SHELLS*heat):
		var p := bay.position+Vector2(rng.randf(),rng.randf())*Plan.HALF*2.
		var wide := rng.randf_range(.8,2.6)
		lay.call(_blot(rng,p,wide,.9,0.,10),MARK,SCAR)
		lay.call(_blot(rng,p,wide*.6,.9,0.,8),DEEP,CHAR)
		# Splinters flew away from it all round.
		for n in 7:
			var way := Vector2.from_angle((n+rng.randf())*TAU/7.)
			var from := p+way*wide*rng.randf_range(1.,1.7)
			var chip := wide*rng.randf_range(.05,.13)
			if near: lay.call(PackedVector2Array([from-way.orthogonal()*chip,from+way*chip*rng.randf_range(1.5,4.),from+way.orthogonal()*chip]),MARK,CHAR if n%3==0 else SCAR)
		if rng.randf()<.4: grow.call(p,rng.randf_range(.5,1.2),1)
	for hole in _holes(history,key):
		var count := 7 if hole[1]>30. else 5
		for n in count:
			var angle := (n+rng.randf_range(.1,.9))*TAU/count
			var way := Vector2.from_angle(angle)
			var p: Vector2 = hole[0]+way*hole[1]*.85
			var wide: float = rng.randf_range(.16,.4)*(1.4 if hole[1]>12. else 1.)
			var steps := rng.randi_range(5,8)
			for s in steps:
				var bend := way.rotated(rng.randf_range(-.55,.55))
				var q: Vector2 = p+bend*hole[1]*rng.randf_range(.16,.34)
				var slim := wide*(1.-float(s+1)/steps)
				var out := bend.orthogonal()
				lay.call(PackedVector2Array([p-out*wide,q-out*slim,q+out*slim,p+out*wide]),DEEP,CHAR)
				var bush := rng.randf()
				if bush<.75: grow.call(p.lerp(q,rng.randf()),rng.randf_range(.4,.8) if bush<.5 else rng.randf_range(.9,1.8),int(bush<.4))
				p = q
				wide = slim
	carpet.faces.resize(firm) # Feet stay on the deck itself.
	for kind in 2:
		var rows: Array[Transform3D] = []
		rows.assign(green[kind])
		Scrub.climbers(target,rows,near,kind)


# Where no bush can stand: under a roof, and on what is left of a street of the plan.
static func _standing(plan: Plan, deck: Plan.Space) -> Array[Rect2]:
	var found: Array[Rect2] = []
	for home in plan.homes: found.append(home.area.grow(.5))
	for block in plan.blocks: found.append(Rect2(block.box.position.x,block.box.position.z,block.box.size.x,block.box.size.z).grow(.5))
	for site in deck.history.city.sites_at.get(deck.key,[]):
		if not deck.history.gutted.has(site): found.append(Rect2(site.bounds.position.x,site.bounds.position.z,site.bounds.size.x,site.bounds.size.z).grow(1.))
	var c: Vector3 = deck.history.built_roads.position(deck.key)
	for road in deck.roads:
		var half: float = deck.history.built_roads.half_width(deck.key,road.direction)-1.5
		var way := Vector2(road.direction.x,road.direction.z)
		found.append(Rect2(c.x,c.z,0,0).expand(Vector2(c.x,c.z)+way*Plan.HALF).grow(half))
	return found


# Middle and radius of every hole in this deck and in those beside it.
static func _holes(history: Plan.Space.History, key: Vector3i) -> Array[Array]:
	var found: Array[Array] = []
	for k in range(-1,2):
		for i in range(-1,2):
			var bay := key+Vector3i(i,0,k)
			for hit in history.holes.get(bay,[])+history.pits.get(bay,[]):
				var p: Vector2 = Vector2(bay.x,bay.z)*Plan.HALF*2.+hit.at()
				if bay==key or Rect2(key.x*Plan.HALF*2.,key.z*Plan.HALF*2.,Plan.HALF*2.,Plan.HALF*2.).grow(hit.radius*3.).has_point(p): found.append([p,hit.radius])
	return found


# A patch without a straight side, always convex.
static func _blot(rng: RandomNumberGenerator, p: Vector2, wide: float, slim: float, turn: float, n: int) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i in n: points.append(p+(Vector2.from_angle((i+rng.randf_range(-.35,.35))*TAU/n)*wide*rng.randf_range(.72,1.1)*Vector2(1.,slim)).rotated(turn))
	var ring := Geometry2D.convex_hull(points)
	ring.remove_at(ring.size()-1)
	return ring
