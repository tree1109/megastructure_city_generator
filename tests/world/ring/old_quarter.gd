extends SceneTree
## Old streets that grew between the arterials of the plan: nothing changes
## while they are off, the same place always gives the same streets, and every
## door, stair and ramp still has a way to an arterial.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Plan := preload("res://scripts/world/ring/street_infill.gd")
const Things := preload("res://scripts/world/ring/grown_life.gd")
const City := Arrival.Space.City
const Grown := City.Grown
const Weave := Grown.Weave
var failures := 0
var reported := {}
var figures := {}


func check(ok: bool, text: String, detail: Variant = "") -> void:
	if ok: return
	failures += 1
	reported[text] = reported.get(text,0)+1
	if reported[text]<4: printerr(text," ",detail)


func digest(city) -> int:
	var parts := [city.sites.size(),city.streets,city.street_arms,city.galleries,city.counts]
	for site in city.sites: parts.append_array([site.key,site.kind,site.bounds,site.entry,site.tap])
	return hash(parts)


func _initialize() -> void:
	var places := [[114514,2004992,-489472],[61223,2359296,-131072]]
	var args := OS.get_cmdline_user_args()
	if args: places = [places[int(args[0])]]
	for place: Array in places:
		Grown.enable()
		survey(place)
	check(figures.get("lifts_shut",0)<=figures.get("lifts",0)*.02,"Lifts without a street",figures.get("lifts_shut",0))
	for text in reported: print(text,": ",reported[text])
	print(figures)
	Grown.enable()
	print("Old quarter failures: ",failures)
	quit(failures)


func survey(place: Array) -> void:
	check(Grown.enabled(),"On by default")
	Grown.enable(false)
	var off := Arrival.generate.callv(place) as Dictionary
	var plain = off.history.city
	check(plain.grown.fields.is_empty() and plain.grown.planned==plain.street_arms,"Nothing grown while off")
	Grown.enable(true)
	var patch := Arrival.generate.callv(place) as Dictionary
	# What was begun keeps the kind of streets it had.
	Grown.enable(false)
	var history: Arrival.History = patch.history
	var city = history.city
	check(city.grown.fields.size()>5,"Old quarters",city.grown.fields.size())
	check(history.fallen==off.history.fallen,"The same decks have fallen")
	check(city.grown.planned==plain.street_arms,"The plan is remembered")
	unmoved(plain,city)
	quarantined(off.history,history)
	var kinds := Vector3i.ZERO
	for field in city.grown.fields.values(): kinds[field.kind] += 1
	print(place," mixed ",kinds.y," old ",kinds.z)
	# Another copy of the city, worked out backwards and by many threads.
	Grown.enable(true)
	var again := Arrival.generate.callv(place) as Dictionary
	Grown.enable(false)
	check(digest(again.history.city)==digest(city),"Same city twice")
	var keys: Array = city.grown.fields.keys()
	var picked: Array = []
	for i in keys.size(): if i%maxi(1,keys.size()/9)==0: picked.append(keys[i])
	var reversed := picked.duplicate()
	reversed.reverse()
	var group := WorkerThreadPool.add_group_task(func(i: int) -> void:
		again.history.city.grown.weave(again.history.city,again.history.city.grown.fields[reversed[i]]),reversed.size())
	for key: Vector3i in picked: city.grown.weave(city,city.grown.fields[key])
	WorkerThreadPool.wait_for_group_task_completion(group)
	for key: Vector3i in picked:
		var field = city.grown.fields[key]
		check(field.made.digest()==again.history.city.grown.fields[key].made.digest(),"Same streets in any order",key)
		streets(city,field)
		borders(city,field)
	var bays := {}
	for key: Vector3i in picked.slice(0,5):
		for x in 5: for z in 5: bays[key+Vector3i(x,0,z)] = true
	for key: Vector3i in bays: if history.decks.has(key): today(history,key)


# The large buildings that stay are the ones of the plan, where they were.
func unmoved(plain,city) -> void:
	var known := {}
	for site in plain.sites: known[[site.key,site.entry]] = site.bounds
	for site in city.sites: check(known.get([site.key,site.entry])==site.bounds,"Moved building",site.key)
	for key: Vector3i in city.street_arms:
		for d in city.street_arms[key]:
			check(d in plain.street_arms[key],"Street the plan never had",key)
			var other: Vector3i = key+d
			check(not city.street_arms.has(other) or -d in city.street_arms[other],"Street with one end",key)
	for key: Vector3i in plain.street_arms:
		for d in plain.street_arms[key]:
			var ramp = plain.ramp_at(key)
			if city.built_networks[City.Net.ROAD].arterial(key,d) or (ramp and ramp.exits[key]==d): check(d in city.street_arms[key],"Lost arterial or ramp exit",key)


# Behind the walls of a quarantine everything stays as it was planned. Beyond the
# edge of a window only the zone is known, so both windows go by that.
func quarantined(before: Arrival.History,after: Arrival.History) -> void:
	var city = after.city
	var seen := 0
	for key: Vector3i in city.grown.sealed:
		if not after.decks.has(key) or after.fallen.has(key) or seen==12: continue
		var plans := []
		for history: Arrival.History in [before,after]: plans.append(Plan.new(Plan.Routes.new(Plan.Space.new(history,key)),true))
		check(not plans[1].grown and city.grown.around(key).is_empty(),"No old streets behind the walls",key)
		var boxes := plans.map(func(plan: Plan) -> Array: return plan.blocks.map(func(unit) -> AABB: return unit.box))
		check(boxes[0]==boxes[1],"Small buildings behind the walls",[key,boxes[0].size(),boxes[1].size()])
		seen += int(not boxes[0].is_empty())
	figures.quarantined = figures.get("quarantined",0)+seen
	for key: Vector3i in city.grown.planned:
		for d: Vector3i in city.grown.planned[key]:
			if city.grown.planned.has(key+d) or not (City.Quarantine.zoned(city.plan,key) or City.Quarantine.zoned(city.plan,key+d)): continue
			check(d in city.street_arms[key],"Street over the edge into a quarantine",key)


func streets(city,field) -> void:
	var weave: Weave = field.made
	var origin := weave.origin
	var span := Rect2(origin,Vector2.ONE*Weave.SPAN)
	check(weave.served>=weave.demands*.97,"Places without a street",[field.key,weave.served,weave.demands])
	# One network: every end leads to an arterial.
	var links := {}
	for road in weave.roads:
		for pair: Array in [[road.ends.x,road.ends.y],[road.ends.y,road.ends.x]]:
			if not links.has(pair[0]): links[pair[0]] = []
			links[pair[0]].append(pair[1])
	var reached := {}
	var queue := []
	for road in weave.roads:
		if road.rank==Weave.Class.ARTERIAL:
			for n: int in [road.ends.x,road.ends.y]:
				if not reached.has(n):
					reached[n] = true
					queue.append(n)
	while not queue.is_empty():
		for n: int in links[queue.pop_back()]:
			if reached.has(n): continue
			reached[n] = true
			queue.append(n)
	var alone := 0
	for n: int in links: if not reached.has(n): alone += 1
	check(alone<=links.size()*.02,"Streets cut off",[field.key,alone,links.size()])
	landings(city,field)
	# Solid things by a coarse grid.
	var solid := {}
	for z in range(field.key.z,field.key.z+5):
		for x in range(field.key.x,field.key.x+5):
			var key := Vector3i(x,field.key.y,z)
			for site in city.sites_at.get(key,[]):
				for part: AABB in site.parts: _mark(solid,Weave.box(Vector2(part.get_center().x,part.get_center().z),Vector2.RIGHT,Vector2(part.size.x,part.size.z)*.5),1)
	for post: Array in posts(city,field): _mark(solid,post[0],post[1])
	for i in weave.houses.size():
		var ring: PackedVector2Array = weave.houses[i].corners()
		for p in ring: check(span.has_point(p),"House beyond its superblock",field.key)
		for other: Array in _near(solid,ring): check(Weave.apart(ring,other[0],.02),"House in "+["","a building","a house","a column"][other[1]],[field.key,ring[0]])
		_mark(solid,ring,2)
	var paved := 0.
	for road in weave.roads:
		check(road.half>=.99 and road.line.size()>1,"Road without width",field.key)
		if road.given: continue
		for i in range(1,road.line.size()):
			var a: Vector2 = road.line[i-1]
			var b: Vector2 = road.line[i]
			if a.distance_to(b)<.05: continue
			paved += a.distance_to(b)
			var strip := Weave.box((a+b)*.5,(b-a).normalized(),Vector2(a.distance_to(b)*.5,road.half))
			for other: Array in _near(solid,strip): check(Weave.apart(strip,other[0],.02),"Road through "+["","a building","a house","a column"][other[1]],[field.key,a,road.rank])
	for yard in weave.yards:
		var ring: PackedVector2Array = yard.corners()
		for other: Array in _near(solid,ring): check(Weave.apart(ring,other[0],.02),"Square with "+["","a building","a house","a column"][other[1]],field.key)
	var whole := range(25).all(func(i: int) -> bool: return city.grown.planned.has(field.key+Vector3i(i%5,0,i/5)))
	if whole and not field.cut:
		check(not weave.yards.is_empty(),"A small square",field.key)
		var large := 0
		for i in 25: large += city.sites_at.get(field.key+Vector3i(i%5,0,i/5),[]).size()
		check(large>5,"Large buildings that stayed",[field.key,large])
	figures.squares = figures.get("squares",0)+weave.yards.size()
	for pole in weave.poles:
		for other: Array in _near(solid,Weave.box(pole.at,Vector2.RIGHT,Vector2.ONE*.12)): check(Weave.apart(Weave.box(pole.at,Vector2.RIGHT,Vector2.ONE*.12),other[0],0.),"Pole in a wall",field.key)
	figures.houses = figures.get("houses",0)+weave.houses.size()
	figures.lanes = figures.get("lanes",0.)+snappedf(paved*.001,.1)
	figures.fields = figures.get("fields",0)+1


# Whoever drives out of a main lift finds a street wide enough at once.
func landings(city,field) -> void:
	var weave: Weave = field.made
	var span := Rect2(weave.origin,Vector2.ONE*Weave.SPAN)
	for z in range(field.key.z,field.key.z+5):
		for x in range(field.key.x,field.key.x+5):
			var key := Vector3i(x,field.key.y,z)
			if not city.grown.planned.has(key): continue
			for post in city.plan.volume.cores.values():
				if not post.seats.has(key): continue
				var d: Vector3 = post.direction(key)
				var at: Vector2 = Vector2(post.center.x,post.center.z)+Vector2(d.x,d.z)*Weave.LANDING
				if not span.has_point(at): continue
				var found := false
				for road in weave.roads: found = found or road.half>=2.5 and road.line[0].distance_to(at)<.1
				figures.lifts = figures.get("lifts",0)+1
				if not found: figures.lifts_shut = figures.get("lifts_shut",0)+1


# Main columns and the shafts of their stairs.
func posts(city,field) -> Array:
	var found := []
	for z in range(field.key.z,field.key.z+6):
		for x in range(field.key.x,field.key.x+6):
			var volume = city.plan.volume
			var post = volume.posts.get(Vector2i(x,z))
			if post and post.stops[-1]>=field.key.y: found.append([Weave.box(Vector2(x,z)*256.,Vector2.RIGHT,Vector2(post.box.size.x,post.box.size.z)*.5),3])
			post = volume.cores.get(Vector2i(x,z))
			if not post or post.stops[-1]<field.key.y: continue
			var round := PackedVector2Array()
			for i in 16: round.append(Vector2(x,z)*256.+Vector2.from_angle(TAU*i/16.)*70.)
			found.append([round,3])
	return found


func _mark(solid: Dictionary,ring: PackedVector2Array,what: int) -> void:
	for c in Weave._cells(Weave.bounds(ring)):
		if not solid.has(c): solid[c] = []
		solid[c].append([ring,what])


func _near(solid: Dictionary,ring: PackedVector2Array) -> Array:
	var found := []
	for c in Weave._cells(Weave.bounds(ring)): found.append_array(solid.get(c,[]))
	return found


# A road that reaches an arterial goes on beyond it, if the ground there is old.
func borders(city,field) -> void:
	for d: Vector3i in [Vector3i(4,0,0),Vector3i(0,0,4)]:
		var other = city.grown.fields.get(field.key+d)
		if not other: continue
		var weave := city.grown.weave(city,other) as Weave
		var here := _mouths(field.made,d,true)
		var there := _mouths(weave,d,false)
		var met := 0
		for at: Vector2 in here: for to: Vector2 in there: if at.distance_to(to)<9.: met += 1
		figures.crossings = figures.get("crossings",0)+met
		figures.borders = figures.get("borders",0)+1


func _mouths(weave: Weave,d: Vector3i,far: bool) -> Array[Vector2]:
	var found: Array[Vector2] = []
	var axis := 0 if d.x else 1
	var edge: float = weave.origin[axis]+(Weave.SPAN if far else 0.)
	for road in weave.roads:
		if road.given or road.rank>Weave.Class.ALLEY: continue
		for p: Vector2 in [road.line[0],road.line[-1]]: if absf(p[axis]-edge)<.6: found.append(p)
	return found


# What is left of it now, with everything people put along the lanes.
func today(history: Arrival.History,key: Vector3i) -> void:
	var net := Plan.Routes.new(Plan.Space.new(history,key))
	var plan := Plan.new(net,true)
	var bay := Rect2(Vector2(key.x,key.z)*256.,Vector2.ONE*256.)
	if history.decks[key].broken:
		check(plan.homes.is_empty() and plan.poles.is_empty(),"Houses on a fallen deck",key)
		return
	var again := Plan.new(net,true)
	check(again.homes.size()==plan.homes.size(),"Same houses twice",key)
	var life := Things.new(plan,history,true)
	for home in plan.homes:
		check(home.size.y>=3.7 and home.size.y<=plan._height,"Height of a house",[key,home.size.y])
		var box := home.frame*AABB(Vector3(-home.size.x*.5,0,-home.size.z*.5),home.size)
		for other in plan._overhead: check(not other.intersects(box),"House under a bridge",key)
		for block in plan.blocks: check(not Rect2(block.box.position.x,block.box.position.z,block.box.size.x,block.box.size.z).intersects(home.area.grow(-.3)),"Old house in a planned one",key)
	for prop in life.props:
		check(bay.grow(16.).has_point(prop.area.get_center()),"Prop beyond the bay",key)
		for home in plan.homes:
			if not home.area.intersects(prop.area): continue
			var size: Vector3 = Things.SIZES[prop.kind]
			check(Weave.apart(home.corners(),_ring(prop.pose,Vector2(size.x,size.z)*.5),.01),"Prop in a wall",[key,prop.kind])
	figures.homes = figures.get("homes",0)+plan.homes.size()
	figures.props = figures.get("props",0)+life.props.size()
	figures.poles = figures.get("poles",0)+plan.poles.size()
	figures.bays = figures.get("bays",0)+1


func _ring(frame: Transform3D,half: Vector2) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for q: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
		var p := frame*Vector3(q.x*half.x,0,q.y*half.y)
		ring.append(Vector2(p.x,p.z))
	return ring
