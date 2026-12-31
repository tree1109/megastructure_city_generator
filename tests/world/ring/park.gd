extends SceneTree
## The park beside automated factory 72: one drawing from every side of a
## joint and in every order, water that runs downhill inside its banks, ways
## gentle enough to walk, and a site that still matches the city around it.
const Arrival := preload("res://scripts/world/ring/arrival.gd")
const Plan := preload("res://scripts/world/ring/park_plan.gd")
const Terrace := preload("res://scripts/world/ring/terrace.gd")
const Site := Plan.Site
const V := Arrival.Volume
const N := Plan.Ground.N
var failures := 0


class Sheet: # Just enough of a plan to find a site in it.
	const SIDE := 16
	var x: int
	var z: int
	var data := {"world_seed":114514}
	var parks := {}


func check(ok: bool, label: String) -> void:
	if ok: return
	if failures<12: push_error(label)
	failures += 1


func _initialize() -> void:
	var plan: Plan = Plan.of(0)
	_joints(plan)
	_water(plan)
	_ways(plan)
	_order(plan)
	_windows()
	_city(plan)
	print("PARK ","FAIL %d"%failures if failures else "OK")
	quit(1 if failures else 0)


func title(plan: Plan, stream: String) -> String: return "%s, %s"%[plan.site.name,stream]


func _joints(plan: Plan) -> void:
	for c in plan.cells:
		var a := plan.ground(c)
		if plan.cells.has(c+Vector2i.RIGHT):
			var b := plan.ground(c+Vector2i.RIGHT)
			for j in N:
				# The edge and the row beyond it, which gives the normals.
				for k: Vector2i in [Vector2i(129,1),Vector2i(130,2),Vector2i(128,0)]: check(absf(a.h[j*N+k.x]-b.h[j*N+k.y])<.0005,"Joint east of %s at %d: %f %f"%[c,j,a.h[j*N+k.x],b.h[j*N+k.y]])
			for j in 257: check(a.mask.get_pixel(256,j).is_equal_approx(b.mask.get_pixel(0,j)),"Mask east of %s at %d"%[c,j])
		if plan.cells.has(c+Vector2i.DOWN):
			var b := plan.ground(c+Vector2i.DOWN)
			for i in N:
				for k: Vector2i in [Vector2i(129,1),Vector2i(130,2),Vector2i(128,0)]: check(absf(a.h[k.x*N+i]-b.h[k.y*N+i])<.0005,"Joint south of %s at %d"%[c,i])
			for i in 257: check(a.mask.get_pixel(i,256).is_equal_approx(b.mask.get_pixel(i,0)),"Mask south of %s at %d"%[c,i])


func _water(plan: Plan) -> void:
	for s in plan.streams:
		for i in range(1,s.p.size()): check(s.level[i]<=s.level[i-1]+.0001,"%s runs uphill at %d m"%[title(plan,s.name),i*2])
		for i in s.p.size():
			var p := s.p[i]
			var c := plan.bay_at(p)
			check(plan.cells.has(c),"%s leaves the park"%title(plan,s.name))
			if not plan.cells.has(c): continue
			var g := plan.ground(c)
			if g.read(g.core,p)<Plan.FALL+4. or plan.pumps.any(func(q: Plan.Pump) -> bool: return p.distance_to(q.core)<Plan.COLLAR+Plan.FALL+4.): continue
			check(g.height(p)<s.level[i]-.1,"%s is dry at %d m: %.2f over %.2f"%[title(plan,s.name),i*2,g.height(p),s.level[i]])
			if i==0 or i==s.p.size()-1: continue
			var o := (s.p[i+1]-s.p[i-1]).normalized().orthogonal()
			for side: float in [-1.,1.]:
				var q := p+o*side*(s.width[i]+4.5)
				if not plan.cells.has(plan.bay_at(q)): continue
				var b := plan.ground(plan.bay_at(q))
				if b.read(b.lake,q)<4. or b.read(b.wet,q)<3.5: continue
				check(b.height(q)>s.level[i]-.02,"%s overflows at %d m by %.2f"%[title(plan,s.name),i*2,s.level[i]-b.height(q)])
	var low := INF
	for c in plan.cells:
		var g := plan.ground(c)
		for i in g.h.size():
			var p := Vector2(c)*256.+Vector2(i%N-1,i/N-1)*2.
			if g.h[i]<low and not Plan.Wounds.hurt(plan.wounds.get(c,[]),p): low = g.h[i]
			check(g.h[i]>-Site.DEPTH,"Soil of %s under its trough"%plan.site.name)
	check(low>-Site.DEPTH+1.,"The soil of %s is thinner than a metre: %.1f"%[plan.site.name,low])


func _ways(plan: Plan) -> void:
	check(plan.lost==0,"%s: %d ways found no route"%[plan.site.name,plan.lost])
	var steep := 0
	var steps := 0
	for way in plan.ways:
		for i in range(1,way.y.size()):
			var grade := absf(way.y[i]-way.y[i-1])/maxf(.5,way.p[i].distance_to(way.p[i-1]))
			steps += 1
			if grade>(.062 if way.kind==Plan.ROAD else .085): steep += 1
			check(grade<(.13 if way.kind==Plan.ROAD else .18),"%s: a way as steep as %.3f at %s"%[plan.site.name,grade,way.p[i]])
	check(steep<steps*.02,"%s: %d of %d steps are steep"%[plan.site.name,steep,steps])
	for gate in plan.gates:
		check(plan.ways.any(func(w: Plan.Way) -> bool: return minf(w.p[0].distance_to(gate.at),w.p[-1].distance_to(gate.at))<14.),"%s: no way from the gate at %s"%[plan.site.name,gate.at])
		var inside := gate.at+gate.dir*.5
		check(absf(plan.ground(plan.bay_at(inside)).height(inside))<.3,"%s: a step of %.2f at the gate %s"%[plan.site.name,plan.ground(plan.bay_at(inside)).height(inside),gate.at])


# Asking for the bays in another order gives the same park.
func _order(plan: Plan) -> void:
	var first := {}
	for c: Vector2i in [Vector2i(3,11),Vector2i(2,9),Vector2i(5,12)]: first[c] = plan.ground(c)
	var trees := plan.trees(Vector2i(3,12))
	Plan.forget()
	var again: Plan = Plan.of(0)
	check(again!=plan,"A new plan")
	check(str(again.trees(Vector2i(3,12)))==str(trees),"Other trees")
	for c: Vector2i in [Vector2i(5,12),Vector2i(2,9),Vector2i(3,11)]:
		check(again.ground(c).h==first[c].h,"Other ground %s"%c)
		check(again.ground(c).mask.get_data()==first[c].mask.get_data(),"Other mask %s"%c)
	# The distant pages leave trees out but never add or move one.
	var all := {}
	for tree in trees: all[Vector2(tree[0],tree[1])] = tree[2]
	var kept := 0
	for tree in again.trees(Vector2i(3,12),true):
		kept += 1
		var at := Vector2(tree[0],tree[1])
		check(all.has(at),"A distant tree of its own at %s"%at)
		if all.has(at): check(absf(all[at]-tree[2])<1.5,"A distant tree %.1f m off the soil"%(all[at]-tree[2]))
	check(kept>all.size()*.3,"Only %d of %d trees far off"%[kept,all.size()])


# A plan with another centre finds the same bays of the site.
func _windows() -> void:
	for shift: Vector2i in [Vector2i.ZERO,Vector2i(1024,-768),Vector2i(-2048,512)]:
		var sheet := Sheet.new()
		sheet.x = -96256+shift.x
		sheet.z = 59392+shift.y
		var found := 0
		for z in 16:
			for x in 16:
				var key := Vector3i(x,1536,z)
				if Site.at(sheet,key)<0: continue
				found += 1
				check(Site.cell(sheet,key,0)==Vector2i(x,z)+shift/256,"Bay %s of the window %s"%[key,shift])
		check(found>0,"No park in the window %s"%shift)
	var other := Sheet.new()
	other.x = -96256
	other.z = 59392
	other.data = {"world_seed":7}
	check(Site.at(other,Vector3i(3,1536,11))<0,"A park in another world")
	check(Site.at(other,Vector3i(3,1360,11))<0,"A park on another storey")


func _city(plan: Plan) -> void:
	var h: Arrival.History = Arrival.generate(114514,-96256,59392).history
	var city := h.city
	var v := city.plan.volume
	for c in plan.cells:
		var key := Vector3i(c.x,1536,c.y)
		check(Site.at(v,key)==0,"The site is not found at %s"%key)
		check(city.plan.parcels[key].kind==city.Plan.NATURE,"%s is no park"%key)
		check(not h.fallen.has(key) and not v.is_partial(key),"%s has no whole slab"%key)
		check(not city.street_arms.has(key),"A street crosses %s"%key)
		var form := Terrace.new(city,key,h)
		check(form.basin==0 and form.openings.is_empty() and not form.broken,"%s is no trough"%key)
		for q in form.vertices: check(q.y<=1536.,"A trough with a lid")
	for s in plan.sides:
		if s.shelf: continue
		var key := Vector3i(s.cell.x-int(s.inward.x),1536,s.cell.y-int(s.inward.y))
		check(v.outline_at(key).size()>0,"Open air beyond %s"%key)
		if s.is_gate(): check(not v.is_partial(key) and not h.fallen.has(key),"No pavement at %s"%key)
	for door: Array in plan.site.doors:
		var core := Vector2i(door[0]/256.)
		var access := preload("res://scripts/world/ring/core_access.gd").new(v.cores[core],h.fallen,city.ramps.get(core),city.ramps[core].active(city,h.fallen))
		check(access.portals.has(1536) and access.portals[1536].dot(Vector3(door[1].x,0,door[1].y))>.99,"The core opens elsewhere")
	# Nothing of a column shows above the soil.
	for c in plan.cells:
		for d: Vector2i in V.CORNERS:
			var post: V.Member = v.posts.get(c+d)
			if post: check(post.stops[-1]<=1536,"A column rises through the park at %s"%(c+d))
