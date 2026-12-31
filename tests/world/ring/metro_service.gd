extends SceneTree
## The timetable alone: trains keep to the tracks, never meet on one, and turn
## back where the way is lost. The same from every window.
const Service := preload("res://scripts/world/ring/metro_service.gd")
const Metro := Service.Metro
const V := Metro.V
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void:
	for place: Array in [[114514,2004992,-489472],[61223,2359296,-131072],[114514,2004992,-495616]]:
		var v := V.new(V.Ring.new(place[0]),place[1],place[2])
		var origin := Vector2i((v.x>>8)-(V.SIDE>>1),(v.z>>8)-(V.SIDE>>1))
		var plan := Service.new(Service.Plan.shared(v.data))
		var hops := plan.survey(Rect2i(origin,Vector2i.ONE*V.SIDE))
		check(hops.size()>5,"A network at %s"%[place])
		plan.adopt(hops)
		_times(hops)
		_tracks(hops,Metro.new(v),origin)
		var other := Service.new(Service.Plan.shared(v.data))
		var known := 0
		for hop: Service.Hop in other.survey(Rect2i(origin+Vector2i(5,-3),Vector2i.ONE*V.SIDE)):
			if not plan.hops.has(hop.id): continue
			known += 1
			var one := plan.hops[hop.id]
			check(one.slot==hop.slot and is_equal_approx(one.length,hop.length) and one.names==hop.names,"The same hop from the next window")
		check(known>0,"Hops in common")
		# All tracks whole, and then about a third of them lost.
		for part: float in [0.,.33]:
			var lost := 0
			for hop: Service.Hop in hops:
				hop.state = Service.LOST if (absi(hop.id)%100)*.01<part else Service.OPEN
				lost += int(hop.state==Service.LOST)
			_meet(plan,hops,origin)
			_follow(plan,hops)
			_boards(plan,hops)
			print(place," hops ",hops.size()," lost ",lost)
	print("Metro service failures: ",failures)
	quit(int(failures>0))


func _times(hops: Array) -> void:
	for hop: Service.Hop in hops:
		check(hop.slot>=0,"A hop without a turn")
		check(hop.speed>3. and hop.speed<=Service.FASTEST,"Speed %.1f"%hop.speed)
		check(is_zero_approx(hop.way(0.)) and absf(hop.way(hop.run())-hop.length)<.01,"From stop to stop")
		var last := 0.
		for n in range(1,ceili(hop.run()*4.)+1):
			var s := hop.way(n*.25)
			check(s>=last-.001 and s-last<=hop.speed*.25+.01,"A jump on the way")
			check(absf((s-last)*4.-hop.pace((n-.5)*.25))<.3,"Speed and way agree")
			last = s
	check(Service.doors(0.)==0. and Service.doors(5.)==1. and Service.doors(Service.DWELL-1.)==0.,"Doors")


# The course of a hop is that of the rails in the ground.
func _tracks(hops: Array,metro: Metro,origin: Vector2i) -> void:
	var places := 0
	for hop: Service.Hop in hops:
		var bay := Service.Towns._step(origin,hop.bays[0])
		var base := Vector3(bay.x+.5,0.,bay.y+.5)*V.BAY+Vector3.UP*hop.level
		var s := 0.
		while s<hop.length:
			var p := hop.at(s)+base
			s += 7.
			if p.x<1. or p.z<1. or p.x>V.SPAN-1. or p.z>V.SPAN-1.: continue
			places += 1
			var best := INF
			for piece: Metro.Piece in metro._near.get(Metro._bay(p),[]):
				if piece.level==hop.level: best = minf(best,Geometry3D.get_closest_point_to_segment(p,piece.a,piece.b).distance_to(p))
			check(best<.06,"%.2f m off the rails at %s"%[best,p])
	check(places>200,"Tracks to compare")


# Cars of two trains, wherever they are.
func _meet(plan: Service,hops: Array,origin: Vector2i) -> void:
	var pairs := 0
	for tick in 120:
		plan.now = 3600.+tick*2.
		var cars := {}
		for hop: Service.Hop in hops:
			var bay := Service.Towns._step(origin,hop.bays[0])
			var base := Vector3(bay.x,0.,bay.y)*V.BAY+Vector3.UP*hop.level
			for t in plan.trains(hop):
				for n in Service.CARS:
					var car := t.car(n)
					car.origin += base
					var k := Vector2i(floori(car.origin.x/64.),floori(car.origin.z/64.))
					for i in range(-1,2): for j in range(-1,2):
						for other: Array in cars.get(k+Vector2i(i,j),[]):
							if other[0]==t: continue
							var gap: Vector3 = car.affine_inverse()*other[1].origin
							if absf(gap.y)>4. or gap.length()>40.: continue
							pairs += 1
							check(absf(gap.x)>2.9 or absf(gap.z)>Service.CAR-1.,"Trains %d and %d meet at %.0f s"%[t.hop.id,other[0].hop.id,plan.now])
					cars.get_or_add(k,[]).append([t,car])
	check(pairs>0,"Trains that pass each other")


func _follow(plan: Service,hops: Array) -> void:
	plan.now = 1000.
	for hop: Service.Hop in hops:
		var list := plan.trains(hop)
		if list.is_empty(): continue
		var t := list[0]
		var origin := hop.bays[0]
		var was := []
		var flipped := false
		var turns := 0
		for tick in 1600:
			plan.now = 1000.+tick*.5
			var old := t
			t = plan.follow(t)
			check(t.age>=0. and t.age<t.hop.intervals*Service.EVERY,"A train without a time")
			check(t.hop.state==Service.OPEN,"A train on a lost track")
			if t.hop==old.hop and t.way!=old.way:
				flipped = not flipped
				turns += 1
			var bay := Service.Towns._step(origin,t.hop.bays[0])
			var cars := []
			for n in Service.CARS: cars.append(t.car(Service.CARS-1-n if flipped else n).origin+Vector3(bay.x,0.,bay.y)*V.BAY)
			if not was.is_empty(): for n in Service.CARS: check(was[n].distance_to(cars[n])<Service.FASTEST*.5+.2,"A car jumps by %.1f m"%was[n].distance_to(cars[n]))
			was = cars
		plan.now = 1000.


func _boards(plan: Service,hops: Array) -> void:
	plan.now = 5000.
	for station: int in plan.at_station:
		for way: int in [-1,1]:
			var list := plan.arrivals(station,way)
			if list.is_empty(): continue
			check(list[0][0]<=Service.EVERY*2.,"A long wait")
			for one: Array in list:
				var t: Service.Train = one[1]
				check(t.hop.names[t.goal()]==station,"A train for another station")
				var stops := plan.bound(t)
				check(stops.size()==2,"Where it goes")
