extends SceneTree
## Course of the freight line: clear of cores, slabs and trunk roads, never too
## steep, wide curves, level hubs on straight streets, and lines that meet.
## Args: seed and section, to look at another part of the ring.
const Plan := preload("res://scripts/world/ring/freight_plan.gd")
const SPOTS := [Vector2i(114514,1),Vector2i(7,1)]
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	for spot: Vector2i in ([Vector2i(int(args[0]),int(args[1]))] if args.size()>1 else SPOTS): _section(spot.x,spot.y)
	print("Freight plan failures: ",failures)
	quit(mini(failures,1))


func _section(world_seed: int,s: int) -> void:
	var start := Time.get_ticks_msec()
	var plan := Plan.new(Plan.Urban.new(Plan.Ring.new(world_seed)))
	var total := 0.
	var slow := 0.
	var tight := INF
	var alpine := 0.
	var tall := 0.
	var crossings := 0
	var hubs := 0
	var shared := 0
	var low := INF
	var roof := INF
	for plain: Plan.Freight.Track in plan.net.lines(s):
		var line := plan.trunk(plain)
		total += line.length
		var name := "%s at "%[plain.ends]
		var last := line.points.size()-1
		for n in last+1:
			var p := line.points[n]
			var x := line.x+roundi(p.x)
			var z := line.z+roundi(p.z)
			var here := "%s%.1f km"%[name,n*Plan.STEP*.001]
			check(p.y>maxf(line.ground[n],0.)+Plan.LOWEST-1.,"Too low: "+here)
			low = minf(low,p.y-maxf(line.ground[n],0.))
			if p.y>maxf(line.ground[n],0.)+100.: tall += Plan.STEP
			if n%2==0:
				for slab in plan.slabs(x,z):
					check(p.y<slab[0]-plan.under+1.,"Slab %d: %s"%[slab[0],here])
					roof = minf(roof,slab[0]-p.y)
				if line.cover[n]<INF: check(Plan.core_clear(x,z)>line.half+20.,"Core: "+here)
			if n:
				var grade := absf(p.y-line.points[n-1].y)/Plan.STEP
				check(grade<Plan.ALPINE+.0005,"Too steep: "+here)
				if grade>Plan.STEEPEST+.0005: alpine += Plan.STEP
			if n>7 and n<last-7:
				var u := Vector2(p.x-line.points[n-8].x,p.z-line.points[n-8].z)
				var v := Vector2(line.points[n+8].x-p.x,line.points[n+8].z-p.z)
				var radius := 8.*Plan.STEP/maxf(absf(u.angle_to(v)),.0001)
				if radius<Plan.TIGHT: slow += Plan.STEP
				tight = minf(tight,radius)
		crossings += _trunks(plan,line,name)
		for far in 2:
			var node := plan.node(plain,far)
			var p := line.points[last] if far else line.points[0]
			check(Vector2(Plan.Ring.along(line.x-node.x)+p.x,line.z-node.z+p.z).length()<1.5,name+"ends beside its meeting point")
			check(absf(p.y-plan._level(plain,far))<.1,name+"ends at another height")
			shared += _beside(plan,line,node,node.arm(plain,far),name)
			if not plain.hubs[far]: continue
			# Straight and level, on a street between the cores.
			hubs += 1
			for n in int(1400./Plan.STEP):
				var q := line.points[last-n] if far else line.points[n]
				check(absf(q.y-p.y)<.5,name+"hub not level by %.1f m"%(q.y-p.y))
				var way := node.arm(plain,far).way
				check(absf(Vector2(q.x-p.x,q.z-p.z).cross(way))<1.,name+"hub not straight")
				check(Plan.core_clear(line.x+roundi(q.x),line.z+roundi(q.z))>90.,name+"core in a hub")
	check(tight>2900.,"A curve of %.0f m"%tight)
	check(slow<total*.01,"Curves for less than 400 km/h: %.1f of %.0f km"%[slow*.001,total*.001])
	if Vector2i(world_seed,s) in SPOTS: check(hubs>0 and crossings>0 and shared>0,"Something to look at")
	print(world_seed," section ",s,": ",roundi(total*.001)," km, slow curves ",snappedf(slow*.001,.1)," down to ",roundi(tight)," m, steeper than 1.5 % ",snappedf(alpine*.001,.1),", over 100 m high ",snappedf(tall*.001,.1)," km, at least ",snappedf(low,.1)," m above ground and ",snappedf(roof,.1)," below a slab, crossings ",crossings,", on a shared track ",snappedf(shared*Plan.STEP*.001,.1)," km, streets lost ",plan.lost,", ",Time.get_ticks_msec()-start," ms")


# The main line goes on across a meeting point. Lines that leave it together are
# at one height until there is room between their decks.
func _beside(plan: Plan,line: Plan.Line,node: Plan.Meeting,own: Plan.Arm,name: String) -> int:
	var found := 0
	var on := node.arms.filter(func(arm): return arm.line.kind==Plan.Net.RAIL)
	if on.size()!=2: on = node.arms
	if on.size()==2: check(on[0].way.dot(on[1].way)<-.99,name+"both lines leave on one side")
	for arm in node.arms:
		if arm==own or arm.way.dot(own.way)<.99: continue
		var other := plan.trunk(arm.line)
		var shift := Vector3(Plan.Ring.along(other.x-line.x),0,other.z-line.z)
		for n in mini(line.points.size(),other.points.size()):
			var p := line.points[-1-n] if own.far else line.points[n]
			var q := (other.points[-1-n] if arm.far else other.points[n])+shift
			if Vector2(q.x-p.x,q.z-p.z).length()>Plan.WIDTH: break
			found += 1
			check(absf(q.y-p.y)<.3,"%stwo decks %.1f m apart in height after %.1f km"%[name,absf(q.y-p.y),n*Plan.STEP*.001])
	return found


# Trunk roads and railways go over the line, or the line goes over them. Slip
# roads near a crossing keep out of its way.
func _trunks(plan: Plan,line: Plan.Line,name: String) -> int:
	var found := 0
	var others := plan.trunks.near(line.x+floori(line.bounds.position.x),line.z+floori(line.bounds.position.y),line.bounds.size,60.)
	for other in others:
		var shift := Vector3(Plan.Ring.along(other.x-line.x),0,other.z-line.z)
		var grid := {}
		for p in other.points: grid[Vector2i(floori((p.x+shift.x)/64.),floori((p.z+shift.z)/64.))] = p+shift
		var last := -99
		for n in line.points.size():
			var p := line.points[n]
			var cell := Vector2i(floori(p.x/64.),floori(p.z/64.))
			for dz in range(-1,2):
				for dx in range(-1,2):
					var q = grid.get(cell+Vector2i(dx,dz))
					if q==null or Vector2(q.x-p.x,q.z-p.z).length()>line.half+other.half: continue
					check(q.y-other.depth()-p.y>18. or p.y-q.y>18.,"%s%.1f km: a trunk %.0f m above"%[name,n*Plan.STEP*.001,q.y-p.y])
					if n>last+30:
						found += 1
						_slips(plan,line,n,name)
					last = n
	return found


func _slips(plan: Plan,line: Plan.Line,at: int,name: String) -> void:
	var p := line.points[at]
	var x := line.x+roundi(p.x)-1500
	var z := line.z+roundi(p.z)-1500
	var side := Vector2(3000,3000)
	var slips := Plan.Links.new(plan.trunks).near(x,z,side,0.,plan.trunks.near(x,z,side))
	slips.append_array(Plan.Exits.new(plan.trunks).around(x,z,side,0.))
	for slip in slips:
		var shift := Vector3(Plan.Ring.along(slip.x-line.x),0,slip.z-line.z)
		for q0 in slip.points:
			var q: Vector3 = q0+shift
			if absf(q.x-p.x)>1500. or absf(q.z-p.z)>1500.: continue
			for n in range(maxi(0,at-50),mini(line.points.size(),at+50)):
				var r := line.points[n]
				if q.y<r.y-12. or q.y>r.y+20. or absf(q.x-r.x)>30. or absf(q.z-r.z)>30.: continue
				check(Vector2(q.x-r.x,q.z-r.z).length()>line.half+slip.half,"%s%.1f km: slip road in the way"%[name,n*Plan.STEP*.001])
