extends SceneTree
const Routes := preload("res://scripts/world/ring/vertical_routes.gd")
const Space := Routes.Space
const History := Space.History
var failures := 0
var counts := [0,0,0]
var total := 0
var carry := 0
var single := 0
var narrowed := false


func check(ok: bool, why: String) -> void:
	if ok: return
	if failures<8: push_error(why)
	failures += 1


func validate(plot: Space.Plot) -> void:
	var net := Routes.new(plot)
	var top := plot.floors.size()-1
	total += 1
	check(net.links.size()==top,"Missing floor pair")
	if plot.collapsed: check(net.route(0,top,Routes.WALK,true).reason!="","Collapsed tower reported as passable")
	for i in top:
		var lower := plot.floors[i]
		var upper := plot.floors[i+1]
		var occupied: Array[Rect2] = []
		for edge: Routes.Link in net.links[i]:
			counts[edge.kind] += 1
			check(edge.blocked(Routes.WALK,false)=="","%s %d %d %s %.3f"%[plot.id,i,edge.kind,edge.reason,edge.headroom])
			if edge.path.is_empty(): continue
			for r in occupied: check(not r.intersects(edge.well),"Overlap")
			occupied.append(edge.well)
			check(upper.outline.grow(.001).encloses(edge.opening),"Uncontained slot")
			check(absf(edge.path[0].y-lower.y)<.001 and absf(edge.path[-1].y-upper.y)<.001,"Wrong landing height")
			check(edge.path[0].is_equal_approx(edge.points(true)[-1]),"Not reversible")
			check(edge.landings.size()==edge.flights.size()-1,"Missing landing")
			for j in edge.flights.size():
				var f := edge.flights[j]
				var run := Vector2(f.finish.x-f.start.x,f.finish.z-f.start.z).length()
				var rise := f.finish.y-f.start.y
				if edge.kind==Routes.STAIR: check(rise/f.steps<=.1805 and run/f.steps>=.2595,"Invalid tread")
				if edge.kind==Routes.RAMP: check(rise/run<=.2005 and f.steps==0,"Grade")
				if edge.kind==Routes.LADDER: check(run==0 and not edge.blocked(Routes.HAUL,false).is_empty(),"Ladder")
				if j<edge.landings.size():
					var pad := edge.landings[j].grow(.001)
					check(pad.has_point(f.finish) and pad.has_point(edge.flights[j+1].start),"Floating turn")
			if edge.kind==Routes.RAMP:
				check(net.route(i,i+1,Routes.HAUL,false).reason=="","Freight access")
				carry += 1
	if top==0:
		# A single hall has no stairs. Staying on its floor is an empty route.
		var stay := net.route(0,0,Routes.WALK,false)
		check(stay.reason=="" and stay.path.is_empty(),"Single storey needs no route")
		check(net.route(0,1,Routes.WALK,false).reason!="","Invalid storey")
		single += 1
		return
	for profile in [Routes.WALK,Routes.CROUCH,Routes.PACK]:
		var outward := net.route(0,top,profile,false)
		var back := net.route(top,0,profile,false)
		check(outward.reason=="" and back.reason=="","No round trip %s %d %s"%[plot.id,profile,outward.reason])
		if outward.reason=="" and back.reason=="":
			check(outward.path[0]==plot.site.entry,"Not anchored to the entrance")
			back.path.reverse()
			check(outward.path==back.path,"Mismatch on return")
	check(net.route(0,top+1,0,false).reason!="","Invalid storey")
	if not narrowed:
		narrowed = true
		for e in net.links[0]:
			e.headroom = 1.6
		check(net.route(0,1,Routes.WALK,false).reason!="" and net.route(0,1,Routes.CROUCH,false).reason=="","Low clearance")
		for e in net.links[0]: e.damage = true
		check(net.route(0,1,Routes.CROUCH,true).reason!="","Blocked approach")


func _initialize() -> void:
	var plan := History.Plan.new(Space.Volume.new(Space.Volume.Ring.new(61223),96256,-106752))
	var nets := {}
	for i in 4: nets[i] = Space.Net.new(plan,i)
	var history := History.new(Space.City.new(plan,nets),nets)
	for p in plan.parcels:
		var data := Space.new(history,p)
		for plot in data.plots: validate(plot)
	print("Vertical routes: ",total," plots, stairs/ramps/ladders ",counts,", haul pairs ",carry,", single storey ",single,", failures ",failures)
	check(counts.min()>0 and narrowed,"Missing routes")
	quit(int(failures>0))
