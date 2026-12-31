extends SceneTree
## Pumps of the parks: which stand still, how the water comes back, and that a
## traveller reaches every box from the way beside it.
const Pumps := preload("res://scripts/world/ring/park_pumps.gd")
const Plan := Pumps.Plan
const Arrival := preload("res://scripts/world/ring/arrival.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if ok: return
	push_error(label)
	failures += 1


func _initialize() -> void:
	_first()
	var still := 0
	var count := 0
	for w: Array in [[114514,-96256,59392],[61223,2358656,-131200],[114514,2004992,-489472]]:
		var chunk := Arrival.Ring.Chunk.new(w[0],w[1],w[2],4096)
		var v = Arrival.generate(w[0],chunk.center_x(),chunk.center_z()).history.city.plan.volume
		var sites := {}
		for key in v.parks: sites[v.parks[key]] = true
		if w[1]==-96256: sites[0] = true
		for i: int in sites:
			var plan: Plan = Plan.of(i)
			_boxes(plan)
			_dead(plan)
			for n in plan.pumps.size():
				count += 1
				still += int(Pumps.faults(plan,n)!=0)
	check(count>8 and still>2 and still<count,"%d of %d pumps stand still"%[still,count])
	print("PARK PUMPS ","FAIL %d"%failures if failures else "OK"," %d of %d still"%[still,count])
	quit(1 if failures else 0)


# The first park: the main stream runs, the western one waits for a hand.
func _first() -> void:
	var plan: Plan = Plan.of(0)
	var pumps := Pumps.new()
	check(Pumps.faults(plan,0)==0 and Pumps.faults(plan,1)!=0,"The western stream alone is dry")
	check(pumps.front(plan,0)==INF and pumps.front(plan,1)<0. and pumps.front(plan,2)==INF,"Water in the wrong beds")
	check(pumps.ebb(plan)==0.,"One pump keeps the lake full")
	pumps.now = 100.
	var jobs := Pumps.JOBS.keys().filter(func(job: int) -> bool: return Pumps.faults(plan,1) & job)
	for k in jobs.size():
		check(pumps.front(plan,1)<0. and not pumps.moving(),"No water before the last job")
		pumps.mend(plan,1,jobs[k])
	check(pumps.left(plan,1)==0 and pumps.moving(),"It runs")
	pumps.now = 110.
	check(is_equal_approx(pumps.front(plan,1),10.*Pumps.PACE),"The water comes down the bed step by step")
	pumps.mend(plan,1,jobs[0])
	check(is_equal_approx(pumps.front(plan,1),10.*Pumps.PACE),"Mending twice does not start again")
	pumps.now = 10000.
	check(not pumps.moving() and pumps.front(plan,1)>plan.streams[1].p.size()*Plan.RUN,"It arrives")


# With nothing running, the lake falls and its outlet is dry until it is full.
func _dead(plan: Plan) -> void:
	var pumps := Pumps.new()
	var all := range(plan.pumps.size())
	if all.is_empty():
		check(pumps.ebb(plan)==0.,"%s: a pond without a pump stays as it is"%plan.site.name)
		return
	if all.any(func(n: int) -> bool: return Pumps.faults(plan,n)==0): return
	var out := -1
	for i in plan.streams.size(): if plan.streams[i].outlet and not plan.streams[i].arrives: out = i
	check(pumps.ebb(plan)>.5 and (out<0 or pumps.front(plan,out)<0.),"%s: dead, but wet"%plan.site.name)
	for job: int in Pumps.JOBS: pumps.mend(plan,0,job)
	var last := pumps.ebb(plan)
	var ran := false
	for t in range(0,1200,5):
		pumps.now = t
		var ebb := pumps.ebb(plan)
		check(ebb<=last,"%s: the lake falls again"%plan.site.name)
		if out>=0 and pumps.front(plan,out)>0.:
			ran = true
			check(ebb==0.,"%s: it runs over before it is full"%plan.site.name)
		if not pumps.moving(): break
		last = ebb
	check(pumps.ebb(plan)==0. and (out<0 or ran) and not pumps.moving(),"%s: never full"%plan.site.name)
	for i in plan.streams.size(): if Pumps.source(plan,i)>0: check(pumps.front(plan,i)<0.,"%s: another pump started by itself"%plan.site.name)


func _boxes(plan: Plan) -> void:
	check(plan.posts.size()==plan.pumps.size(),"%s: %d boxes"%[plan.site.name,plan.posts.size()])
	for n in plan.posts.size():
		var post := plan.posts[n]
		var p := Vector2(post.x,post.y)
		var ground := plan.ground(plan.bay_at(p))
		var foot := plan.pumps[n].core+plan.pumps[n].dir*91.
		check(p.distance_to(foot)<90.,"%s: box %d stands %.0f m from its pump"%[plan.site.name,n,p.distance_to(foot)])
		check(ground.read(ground.wet,p)>1.5,"%s: box %d in the water"%[plan.site.name,n])
		var edge := minf(ground.read(ground.path,p),ground.read(ground.road,p))
		check(edge>.5 and edge<1.8,"%s: box %d stands %.1f m from a way"%[plan.site.name,n,edge])
		var before := p+Vector2(sin(post.w),cos(post.w))*1.4
		check(absf(ground.height(before)-ground.height(p))<.5,"%s: a step in front of box %d"%[plan.site.name,n])
