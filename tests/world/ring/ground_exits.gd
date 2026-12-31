extends SceneTree
## Ways between a trunk and the ground: every form of interchange, gentle and
## clear of each other, on a highway at the end and alike in every window.
const Exits := preload("res://scripts/world/ring/ground_exits.gd")
const Plan := Exits.Plan
const SEED := 114514
const SPOTS := [[1957240,1094230,Exits.LONG],[1542558,155776,Exits.WOVEN],[1626508,196363,Exits.MIXED]]
const TOWNS := [[1765504,249984],[1617664,-1363840]]
var failures := 0
var ramps := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<30: printerr(label)


func _initialize() -> void:
	var plan := Plan.new(Plan.Urban.shared(Plan.Ring.new(SEED)))
	var exits := Exits.new(plan)
	for spot: Array in SPOTS: _crossing(plan,exits,spot)
	for spot: Array in TOWNS: _town(plan,exits,spot)
	_forgotten(plan,exits,SPOTS[1])
	print("Ground exits failures: ",failures,", ramps ",ramps)
	quit(int(failures>0))


func _crossing(plan: Plan,exits: Exits,spot: Array) -> void:
	var slips := []
	for line in plan.near(spot[0],spot[1],Vector2.ZERO,200.):
		for site in exits._crossings(line):
			if Vector2(line.x+site.p.x-spot[0],line.z+site.p.y-spot[1]).length()>60.: continue
			check(site.kind==spot[2],"Form of the interchange at %s"%[spot])
			slips = exits._interchange(line,site)
			for slip in slips: _clear(line,slip)
	check(slips.size()==4,"Four ways at %s"%[spot])
	for i in slips.size():
		_gentle(slips[i],exits)
		for k in i: check(Exits._apart(slips[i],slips[k]),"Two ways meet at %s"%[spot])
	# Two ways face each other on either side of the trunk.
	for i in slips.size():
		var end: Vector2 = slips[i].at2(slips[i].length)
		var before: Vector2 = slips[i].at2(slips[i].length-40.)
		var facing := slips.filter(func(o) -> bool: return o!=slips[i] and o.at2(o.length).distance_to(end)<1.)
		check(facing.size()==1,"A plain crossroads at %s"%[spot])
		if facing: check((end-before).normalized().dot((facing[0].at2(facing[0].length-40.)-end).normalized())>.99,"Straight across at %s"%[spot])
	# Windows on either side find the same ones.
	var names := []
	for d in [-1500,1500]:
		var seen := []
		for slip in exits.around(spot[0]+d-200,spot[1]-200,Vector2(400,400),0.): seen.append([slip.id,slip.key,slip.length])
		for slip in slips: check([slip.id,slip.key,slip.length] in seen,"A window misses a way at %s"%[spot])


# The memory of all plans may be emptied at any moment, here while one trunk is
# still at hand. It has to know itself again, or it stands in its own way.
func _forgotten(plan: Plan,exits: Exits,spot: Array) -> void:
	for line in plan.near(spot[0],spot[1],Vector2.ZERO,200.):
		for site in exits._crossings(line):
			if Vector2(line.x+site.p.x-spot[0],line.z+site.p.y-spot[1]).length()>60.: continue
			Plan._gate.lock()
			Plan._kept.clear()
			Plan._gate.unlock()
			var again := plan.near(spot[0],spot[1],Vector2.ZERO,200.).filter(func(o: Plan.Line) -> bool: return o.key==line.key)
			check(again.size()==1 and again[0]!=line,"The trunk was made anew at %s"%[spot])
			check(exits._interchange(line,site).size()==4,"Four ways after the plans were forgotten at %s"%[spot])


func _gentle(slip: Exits.Slip,exits: Exits) -> void:
	ramps += 1
	for n in range(1,slip.points.size()):
		var rise := absf(slip.points[n].y-slip.points[n-1].y)/slip.step
		check(rise<(.075 if n*slip.step<slip.foot-160. else .2),"Steep slip road, %.3f at %s"%[rise,slip.points[n]])
	check(slip.foot>0. and slip.foot<slip.length,"It reaches the ground")
	var end := slip.points[-1]
	check(absf(end.y-slip.ground[-1])<1.,"Its end lies on the ground")
	if slip.street.is_empty(): check(_far(exits,slip,Vector2(end.x,end.z))<2.,"Its end lies on a highway")


func _far(exits: Exits,slip: Exits.Slip,p: Vector2) -> float: return sqrt(Exits.Routes.distance_sq(p,exits._roads(slip.x,slip.z,p)))


func _clear(line: Plan.Line,slip: Exits.Slip) -> void:
	for n in range(45,slip.points.size()):
		var p := slip.points[n]
		for k in range(1,line.points.size()):
			var a := line.points[k-1]
			var b := line.points[k]
			if absf(a.x-p.x)>60. or absf(a.z-p.z)>60. or absf(a.y-p.y)>12.: continue
			check(Geometry2D.get_closest_point_to_segment(Vector2(p.x,p.z),Vector2(a.x,a.z),Vector2(b.x,b.z)).distance_to(Vector2(p.x,p.z))>Plan.HALF+Exits.HALF-1.,"Through the trunk at %s"%p)


func _town(plan: Plan,exits: Exits,spot: Array) -> void:
	var links := preload("res://scripts/world/ring/trunk_links.gd").new(plan)
	var streets := 0
	for slip in links.near(spot[0],spot[1],Vector2.ZERO,100.,[]):
		if slip.street.is_empty() or Vector2(slip.x-spot[0],slip.z-spot[1]).length()>10.: continue
		streets += 1
		_gentle(slip,exits)
		var end := slip.points[-1]
		check(slip.street[0].distance_to(Vector2(end.x,end.z))<.1,"The street starts at the ramp")
		check(_far(exits,slip,slip.street[1])<1.,"The street ends on a highway")
	check(streets==2,"Both directions reach a highway at %s"%[spot])
