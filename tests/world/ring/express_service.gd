extends SceneTree
## The timetable of the high-speed trains: they keep to the speed and the
## interval of those in the world, call at every stop, turn back at both ends
## and never come close to each other.
const Service := preload("res://scripts/world/ring/express_service.gd")
const Trunk := Service.Trunk
var failures := 0


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	if failures<25: printerr("FAIL: ",label)


func _initialize() -> void:
	# A bend of 6 km radius that climbs a little.
	var points := PackedVector3Array()
	var at := Vector3(0,76,0)
	for n in 1630:
		points.append(at)
		var way := .3*sin(n*32./6000.)
		at += Vector3(sin(way),.002*sin(n*.01),-cos(way)).normalized()*32.
	var track := Service.Track.new(points,32.)
	_smooth(track)
	var stops := PackedFloat32Array([400.,26000.,51600.])
	var plan := Service.new(track,stops,PackedStringArray(["A","B","C"]))
	check(plan.legs.size()==4 and plan.count==7,"Seven trains on four ways: %d on %d"%[plan.count,plan.legs.size()])
	check(is_equal_approx(plan.round_trip,plan.count*Trunk.EVERY) and plan.dwell>=Service.LEAST,"A round of whole intervals, %.1f s at each stop"%plan.dwell)
	_ways(plan)
	_day(plan)
	_boards(plan)
	# A short way never reaches the full speed.
	var short := Service.new(track,PackedFloat32Array([400.,3400.]),PackedStringArray(["A","B"]))
	check(short.legs[0].pace(short.legs[0].run*.5)<Service.SPEED*.6 and absf(short.legs[0].made(short.legs[0].run)-3000.)<.01,"A short way")
	# However far apart two stops are, nobody meets another train where it changes track.
	for far: float in [3000.,5600.,6000.,9000.,12800.,15500.,16000.,25600.]:
		var line := Service.new(track,PackedFloat32Array([400.,400.+far]),PackedStringArray(["A","B"]))
		check(line.dwell>=Service.LEAST and line.dwell<=Service.MOST+.01 and absf(line.legs[0].made(line.legs[0].run*.99999)-far)<.1,"%.0f m: %.0f s at each stop"%[far,line.dwell])
		check(is_equal_approx((line.legs[0].run+line.dwell)*2.,line.round_trip),"%.0f m: whole intervals"%far)
		_apart(line,"%.0f m"%far)
	_apart(plan,"three stops")
	print("express service: ",failures," failures")
	quit(int(failures>0))


func _smooth(track: Service.Track) -> void:
	var worst := 0.
	var last := track.along(3000.)
	for i in 400:
		var way := track.along(3000.+(i+1)*2.)
		worst = maxf(worst,last.angle_to(way))
		last = way
	check(worst<.0012,"The way bends without a kink: %.5f"%worst)
	for s: float in [500.,7777.,20003.]:
		var p := track.at(s,3.)+Vector3.UP*1.5
		var found := track.find(p)
		check(absf(found.x-s)<.1 and absf(found.y-3.)<.02 and absf(found.z-1.5)<.02,"A point is found again: %s for %.0f"%[found,s])
		var from := Vector3(4096,0,-8192)
		check(track.at(s,3.,from).distance_to(track.at(s,3.)-from)<.01,"The same place from elsewhere")


func _ways(plan: Service) -> void:
	for leg in plan.legs:
		var before := 0.
		for i in 400:
			var t := leg.run*i/399.
			var made := leg.made(t)
			check(made>=before-1e-6,"Trains only go ahead")
			before = made
			if i>0 and i<399: check(absf((leg.made(t+.01)-leg.made(t-.01))/.02-leg.pace(t))<.01,"Pace and way agree at %.1f"%t)
		check(absf(before-leg.reach())<.01 and leg.pace(leg.run*.5)==Service.SPEED,"Full speed between the stations")
		# After turning back a train leaves on the track it came by.
		check(leg.lane(leg.a)==(-leg.way if leg.turned else leg.way)*Service.LANE and leg.lane(leg.a+leg.way*500.)==leg.way*Service.LANE,"Right-hand running")
		check(leg.turned or leg.lane(leg.a+leg.way*300.)==leg.way*Service.LANE,"No change of track on the way")


# A whole round in steps of a tenth of a second for one train, with all others beside it.
func _day(plan: Service) -> void:
	var before := plan.frame(plan.train(0),0)
	var old := plan.train(0)
	var visits := []
	var near := INF
	for i in range(1,int(plan.round_trip*10.)+1):
		plan.now = i*.1
		var one := plan.train(0)
		var at := plan.frame(one,0)
		check(at.origin.distance_to(before.origin)<=Service.SPEED*.1+.4,"No jump at %.1f"%plan.now)
		check(at.basis.z.angle_to(before.basis.z)<.02,"No sudden turn at %.1f"%plan.now)
		before = at
		if one.stood()>=0. and old.stood()<0.:
			visits.append(one.leg.to)
			check(absf(one.middle()-plan.stops[one.leg.to])<.01,"It stops in the middle of the platforms")
		check(one.doors()==0. or one.pace()==0.,"Doors stay shut on the way")
		check(one.stood()<5. or one.left()<7. or one.doors()==1.,"Doors are open at a platform")
		old = one
		if i%10: continue
		var others := plan.trains()
		for a in others: for b in others:
			if a.n>=b.n: continue
			var d := absf(a.middle()-b.middle())
			var beside: float = absf(a.leg.lane(a.middle())-b.leg.lane(b.middle()))
			if beside<Service.LANE*2.-.01: near = minf(near,d-Service.HALF*2.)
	plan.now = 0.
	check(visits.size()==4 and visits.count(1)==2 and visits.count(0)==1 and visits.count(2)==1,"Every stop in turn: %s"%[visits])
	check(near>1000.,"Trains on one track stay %.0f m apart"%near)


# No two cars side by side on tracks that are not a whole track apart.
func _apart(plan: Service,label: String) -> void:
	var hits := 0
	for i in int(plan.round_trip):
		plan.now = i
		var all := plan.trains()
		for a in all: for b in all:
			if a.n>=b.n or absf(a.middle()-b.middle())>Service.HALF*2.+4.: continue
			for k in Service.CARS: for m in Service.CARS:
				var p := a.place(k)
				var q := b.place(m)
				if absf(p-q)<Service.CAR+2. and absf(a.leg.lane(p)-b.leg.lane(q))<3.8: hits += 1
	plan.now = 0.
	check(hits==0,"Trains keep clear of each other with %s: %d"%[label,hits])


func _boards(plan: Service) -> void:
	for stop in 3:
		for side: int in [-1,1]:
			var due := plan.arrivals(stop,side)
			if stop==0 and side>0 or stop==2 and side<0:
				check(due.is_empty(),"Only one platform at a last stop")
				continue
			check(due.size()==plan.count,"Every train calls at %d"%stop)
			for k in due.size()-1: check(absf(due[k+1][0]-due[k][0]-Trunk.EVERY)<.01,"One train in every interval")
			var one := plan.train(due[1][2],due[1][0]+1.)
			check(one.leg.to==stop and one.side()==side and absf(one.stood()-1.)<.01,"The board is right about stop %d"%stop)
	plan.expect(1,1,30.)
	check(plan.arrivals(1,1).any(func(one: Array) -> bool: return absf(one[0]-30.)<.01),"The clock can be set to a train")
	check(plan.bound(plan.legs[0])==2 and plan.after(plan.legs[1])==plan.legs[2] and plan.after(plan.legs[3])==plan.legs[0],"Ways follow each other")
