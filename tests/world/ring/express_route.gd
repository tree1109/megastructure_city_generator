extends SceneTree
## Trains that run on through the lines of the world: no jumps where two lines
## meet, the same places as trunk_train.gd elsewhere, turning back at the ends,
## and the same trains after a new route is laid around another place.
const Route := preload("res://scripts/world/ring/express_route.gd")
const Trunk := Route.Trunk
const Plan := Route.Plan
const Ring := Plan.Ring
const SEED := 114514
var failures := 0
var plan: Plan


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void:
	plan = Plan.new(Plan.Urban.new(Ring.new(SEED)))
	var args := OS.get_cmdline_user_args()
	# The quick start, and a section whose trains turn back.
	for spot: Array in [[4,Vector4i(329,-8,2,-1)],[int(args[0]) if args else 7,Vector4i.ZERO]]: _around(spot[0],spot[1])
	print("Express route failures: ",failures)
	quit(int(failures>0))


func _around(index: int,key: Vector4i) -> void:
	plan.net._prepare(index-1,index+1)
	var start: Plan.Net.Line = null
	for plain in plan.net.lines(index):
		if not plain.kind&Plan.Net.RAIL or (key!=Vector4i.ZERO and plain.key!=key): continue
		var line := plan.trunk(plain)
		if line.alive and (key!=Vector4i.ZERO or line.ends!=Vector2i.ZERO):
			start = plain
			break
	if not start: return check(false,"A line in section %d"%index)
	var line := plan.trunk(start)
	var middle := line.at(line.length*.5)
	var since := Time.get_ticks_msec()
	var route := Route.new()
	check(route.build(plan,start,Ring.along(line.x+roundi(middle.x)),line.z+roundi(middle.z)),"A route")
	print("Section %d: %d lines, %.0f km, %d stops, ends %s, in %d ms"%[index,route.parts.size(),route.track.length/1000.,route.halts.size(),route.ends,Time.get_ticks_msec()-since])
	for stop in route.halts: print("  %d  %.1f km%s%s"%[stop.number,stop.x/1000.,"  shed" if stop.shed else "","  hall" if stop.hall>=0 else ""])
	_shape(route)
	_stops(route)
	_run(route)
	_agree(route)
	_again(route)


func _shape(route: Route) -> void:
	var points := route.track.points
	var most := 0.
	for n in range(1,points.size()): most = maxf(most,absf(points[n].distance_to(points[n-1])-Plan.STEP))
	check(most<4.,"Points are 32 m apart: %.2f"%most)
	for part in route.parts:
		check(part.east==(part.line.pace>0.),"Trains go east by the clock")
		for s in range(50,int(part.line.length),1777): check(absf(route.ways.place(part.way_at(s))-part.at(s))<.05,"Metres of a line from its way")
		check(absf(part.line.place_of(part.line.way_to(4321.))-4321.)<.05,"There and back")
	for n in range(1,route.parts.size()):
		var a := route.parts[n-1]
		var b := route.parts[n]
		check(absf(a.x+a.line.length-b.x)<.001 and absf(a.u+a.way()-b.u)<1.,"Lines meet")
		check(absf(a.line.tempo_at(a.line.length if a.east else 0.)-b.line.tempo_at(0. if b.east else b.line.length))<.01,"One speed where lines meet")
		var before := route.track.at(b.x-20.)
		var there := route.track.at(b.x)
		var beyond := route.track.at(b.x+20.)
		check((there-before).angle_to(beyond-there)<.03,"No kink")


func _stops(route: Route) -> void:
	for stop in route.halts:
		check(absf(route.ways.place(stop.u)-stop.x)<.01,"Stop %d where the line has it"%stop.number)
		var p := stop.line.at(stop.s)
		var shift := Vector3(Ring.along(stop.line.x-route.anchor.x),-stop.line.drop(),stop.line.z-route.anchor.y)
		check(route.track.at(stop.x).distance_to(p+shift)<.3,"Stop %d lies on the track"%stop.number)


# Follow trains for hours, through every stop and both ends.
func _run(route: Route) -> void:
	var ids := {}
	var last := {}
	var most := 0.
	var hard := 0.
	var turns := 0
	var calls := 0
	for tick in 5400:
		route.now = tick*2.
		if tick==0: for n in route.near(route.track.length*.5,INF): ids[n] = true
		var places := []
		for n: int in ids.keys():
			var one := route.train(n)
			ids.erase(n)
			if not one: continue
			if one.n!=n: turns += 1
			ids[one.n] = true
			var s := one.middle()
			var pace := one.pace()
			check(s>=0. and s<=route.track.length,"On the track")
			if last.has(n):
				most = maxf(most,absf(s-last[n][0]))
				check(absf(absf(s-last[n][0])-(pace+last[n][1]))<4.,"Moves as fast as it says: %.1f, %.1f at %.0f"%[absf(s-last[n][0]),pace+last[n][1],s])
				hard = maxf(hard,absf(pace-last[n][1])*.5)
				if n==one.n and last[n][2]<0. and one.stood()>=0.:
					calls += 1
					var stop := route.stop(one.leg.to)
					check(absf(s-stop.x)<.5,"Comes to rest at the stop")
					check(one.dwell>=Route.LEAST-.1 and one.dwell<=Route.MOST+.1,"Stays %.0f s"%one.dwell)
			last[one.n] = [s,pace,one.stood()]
			if one.n!=n: last.erase(n)
			places.append([one.leg.lane(s),s,one])
		for i in places.size(): for k in i:
			if signf(places[i][0])==signf(places[k][0]) and absf(places[i][0]-places[k][0])<3.: check(absf(places[i][1]-places[k][1])>Route.HALF*2.+40.,"Trains apart: %.0f m at %.0f"%[absf(places[i][1]-places[k][1]),places[i][1]])
		if tick%40==0:
			var seen := route.near(route.track.length*.5,INF)
			for n in seen: check(route.train(n) and route.train(n).n==n or route.train(n)==null,"Listed by its present number")
			for n in seen: if route.train(n): ids[n] = true
			for n: int in ids: check(seen.has(n),"Every train is listed")
	print("  %d trains, %d calls, %d turned back, fastest %.0f km/h, %.2f m/s2"%[ids.size(),calls,turns,most*1.8,hard])
	check(calls>20,"Trains call at stops")
	check(hard<1.6,"Comfortable")
	if route.ends!=Vector2i.ZERO: check(turns>0,"Trains turn back")


# Away from the ends trunk_train.gd has the same trains.
func _agree(route: Route) -> void:
	var compared := 0
	for time in [0.,777.,12345.6]:
		route.now = time
		for part in route.parts:
			for forward: bool in [true,false]:
				var own := []
				for n in route.near(route.track.length*.5,INF):
					var one := route.train(n)
					if one and (one.leg.way>0)==forward: own.append(one.middle())
				for s in Trunk.places(part.line,forward,time):
					var x := part.at(s)
					if s<9000. or s>part.line.length-9000. or x<route.halts[0].x+100. or x>route.halts[-1].x-100.: continue
					var leg: Route.Run = null
					for run in route.east: if x>=run.a and x<=run.b: leg = run
					if route.stop(leg.from).shed or route.stop(leg.to).shed: continue
					var near := INF
					for q: float in own: near = minf(near,absf(q-x))
					compared += 1
					check(near<8.,"The same train: %.1f m off at %.1f km"%[near,x/1000.])
	print("  %d places compared"%compared)
	check(compared>10,"Places to compare")


# The next route knows the same trains and stops.
func _again(route: Route) -> void:
	var part := route.parts[route.parts.size()/2+1]
	var middle := part.line.at(part.line.length*.5)
	var next := Route.new()
	check(next.build(plan,part.plain,Ring.along(part.line.x+roundi(middle.x)),part.line.z+roundi(middle.z),route),"The next route")
	route.now = 4321.
	next.now = 4321.
	var both := 0
	var shift := Vector3(Ring.along(next.anchor.x-route.anchor.x),0,next.anchor.y-route.anchor.y)
	for n in next.near(next.track.length*.5,INF):
		var a := route.train(n)
		var b := next.train(n)
		if not a or not b: continue
		# Beyond a stop that one of them does not know there may be an end.
		both += 1
		check(route.track.at(a.middle()).distance_to(next.track.at(b.middle())+shift)<.3,"Train %d in its place"%n)
	for stop in next.halts:
		var old := route.stop(stop.number)
		if old: check(old.line.key==stop.line.key and old.s==stop.s,"Stop %d keeps its number"%stop.number)
	print("  %d trains go on"%both)
	check(both>5,"Trains go on")
