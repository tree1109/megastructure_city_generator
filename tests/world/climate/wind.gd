extends SceneTree
## Ring wind: repeatable, continuous, physical directions and bounded speed.
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const Wind := Storms.Wind
const Site := Wind.Site
const Clock := Storms.Clock
const Ring := Storms.Ring
const X := 2359680
const Z := -130432
const H := 3600.
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		if failures<30: printerr(label)
		failures += 1


func _initialize() -> void:
	_repeatable()
	_edges()
	_circulation()
	_pressure()
	_daily()
	_limits()
	_gust()
	_clouds()
	_sites()
	_structures()
	print("Wind failures: ",failures)
	quit(failures)


func _clock(seconds: float, x := X, z := Z) -> Clock:
	var clock := Clock.new()
	clock.seconds = seconds
	clock.set_ring_position(x,z)
	return clock


func _air(speed := 4., cloud := .2) -> Dictionary:
	return {"wind":Vector3(0,0,speed),"cloud":cloud}


func _read(w: Wind, seconds: float, x: int, z: int, up: float, air := {}) -> Vector3:
	return w.reading(_clock(seconds,x,z),x,z,maxf(0.,w.place(x,z).height)+up,_air() if air.is_empty() else air).wind


func _repeatable() -> void:
	var a := Wind.new(Ring.new(61223))
	var b := Wind.new(Ring.new(61223))
	var c := Wind.new(Ring.new(61224))
	var points := []
	var rng := RandomNumberGenerator.new()
	rng.seed = 12
	for i in 200: points.append([rng.randf()*9.e6,rng.randi_range(-1000000000,1000000000)*500,rng.randi_range(-Ring.HALF,Ring.HALF),rng.randf()*1500.])
	var first := points.map(func(p): return _read(a,p[0],p[1],p[2],p[3]))
	var differ := 0
	for i in range(points.size()-1,-1,-1):
		var p: Array = points[i]
		b.steering(p[1]+777777,p[2])
		check(_read(b,p[0],p[1],p[2],p[3])==first[i],"Same place and moment give the same wind in any order")
		if _read(c,p[0],p[1],p[2],p[3])!=first[i]: differ += 1
	check(differ>190,"Seeds change the wind")
	# Arriving in steps, jumping or loading a clock reads one answer.
	var stepped := _clock(5.*H)
	for i in 600: stepped.advance(1./60.)
	var jumped := _clock(stepped.seconds)
	check(a.reading(stepped,X,Z,900.,_air())==b.reading(jumped,X,Z,900.,_air()),"No step integration")


func _edges() -> void:
	var w := Wind.new(Ring.new(61223))
	for z in [-1500000,0,40000,1900000]:
		for h in [2.,300.,1500.]:
			var jump := _read(w,9.*H,Ring.X_LIMIT-1,z,h).distance_to(_read(w,9.*H,-Ring.X_LIMIT,z,h))
			check(jump<.05,"Wind is continuous across the X seam: %.3f"%jump)
		check(w.low_cloud(Ring.X_LIMIT-1,z).distance_to(w.low_cloud(-Ring.X_LIMIT,z))<.05,"Cloud drift crosses the X seam")
	for side in [-1,1]:
		for i in 60:
			var x := i*7000001
			for h in [2.,300.,1500.]:
				var at := _read(w,i*5.*H,x,side*Ring.HALF,h)
				check(at.is_finite() and at.z*side<=.001,"No wind through a side wall")
				check(_read(w,i*5.*H,x,side*(Ring.HALF+4000),h)==at,"Beyond a wall clamps to it")
				for gap in [100,2000,15000]:
					check(absf(_read(w,i*5.*H,x,side*(Ring.HALF-gap),h).z)<Wind.LIMIT_DECK+.01,"Bounded beside the wall")
			check(w.steering(x,side*Ring.HALF).y*side<=.001 and w.low_cloud(x,side*Ring.HALF).y*side<=.001 and w.high_cloud(x,side*Ring.HALF).y*side<=.001,"Clouds stop at the wall")
			# Cold air pours into the ring at the foot, day and night.
			for hour in [2.,13.]:
				var calm := w.open_wind(_clock((i*24.+hour)*H,x,side*(Ring.HALF-3000)),x,side*(Ring.HALF-3000),2.,2.,0.)
				check(calm.y*side<0.,"Cold air leaves the foot of the wall")


func _circulation() -> void:
	for value in [61223,7,99]:
		var w := Wind.new(Ring.new(value))
		var inward := 0
		var outward := 0
		var n := 0
		var rng := RandomNumberGenerator.new()
		rng.seed = 5
		for i in 3000:
			var x := rng.randi_range(-1000000000,1000000000)*500
			var z := rng.randi_range(320000,1950000)*(1 if i%2 else -1)
			n += 1
			if w.low_cloud(x,z).y*z<0.: inward += 1
			if w.high_cloud(x,z).y*z>0.: outward += 1
		check(inward>n*.95 and outward>n*.95,"Low cloud runs inward and high cloud outward: %d %d of %d"%[inward,outward,n])
		check(w.place(X,0).cross==0.,"No cross flow on the centreline")


func _pressure() -> void:
	var ring := Ring.new(61223)
	var w := Wind.new(ring)
	for i in 300:
		var x := i*9000011
		var z := (i%7-3)*400000
		var v := w.place(x,z).region
		if v.length()<1.: continue
		var step := v.normalized()*20000.
		var warm := ring._field(Ring.along(x+roundi(step.x)),z+roundi(step.y),512000,4)
		var cold := ring._field(Ring.along(x-roundi(step.x)),z-roundi(step.y),512000,4)
		check(warm>cold,"Surface pressure wind blows from cold to warm")


func _daily() -> void:
	var ring := Ring.new(61223)
	var w := Wind.new(ring)
	var coast := Vector2i.ZERO
	var hill := Vector2i.ZERO
	for i in 6000:
		var x := i*20011
		var p := w.place(x,Z)
		if coast==Vector2i.ZERO and p.coast>.9 and p.height>0. and p.height<60.: coast = Vector2i(x,Z)
		if hill==Vector2i.ZERO and p.slope>.8 and p.coast<.05: hill = Vector2i(x,Z)
		if coast!=Vector2i.ZERO and hill!=Vector2i.ZERO: break
	check(coast!=Vector2i.ZERO and hill!=Vector2i.ZERO,"Find a coast and a slope")
	print("Coast X %d, slope X %d, Z %d"%[coast.x,hill.x,Z])
	for at: Vector2i in [coast,hill]:
		var p := w.place(at.x,at.y)
		var day := _clock(39.*H,at.x,at.y)
		var rise := day.sunrise
		var fall := day.sunset
		# Remove the prevailing wind with the same hour on level ground.
		var local := func(hour: float) -> float:
			var clock := _clock((24.+hour)*H,at.x,at.y)
			var other := p.uphill
			p.uphill = Vector2.ZERO
			var plain := w.open_wind(clock,at.x,at.y,2.,2.,0.)
			p.uphill = other
			return (w.open_wind(clock,at.x,at.y,2.,2.,0.)-plain).dot(other)
		check(local.call(13.)>1.5 and local.call(2.)< -.9,"Sea and valley winds reverse between day and night")
		check(local.call(rise+.5)<0. and local.call(rise+3.5)>0.,"Night flow lingers after dawn")
		check(local.call(fall+.5)>0. and local.call(fall+3.5)<0.,"Day flow lingers after dusk")
	check(Wind.mixing(_clock((24.+_clock(39.*H).sunrise+2.)*H),0.)>1.15 and Wind.mixing(_clock(26.*H),0.)<=.51,"Morning wind after a calm night")
	var before := _read(w,0.,X,Z,2.)
	for i in range(1,14*24*30):
		var now := _read(w,i*120.,X,Z,2.)
		check(now.distance_to(before)<.35,"No sudden change through the day")
		before = now


func _limits() -> void:
	var w := Wind.new(Ring.new(61223))
	check(Wind.cap(Vector2(3,4),16.)==Vector2(3,4),"Light wind is unchanged")
	var strong := Wind.cap(Vector2(60,80),16.)
	check(strong.length()<=16. and absf(strong.angle()-Vector2(60,80).angle())<.0001,"Limits keep the direction")
	var rng := RandomNumberGenerator.new()
	rng.seed = 8
	var top := 0
	for i in 3000:
		var x := rng.randi_range(-1000000000,1000000000)*500
		var z := rng.randi_range(-Ring.HALF,Ring.HALF)
		var t := rng.randf()*9.e6
		var air := _air(rng.randf()*19.,rng.randf())
		var low := _read(w,t,x,z,2.,air)
		var high := _read(w,t,x,z,1000.,air)
		check(low.length()<=Wind.LIMIT_GROUND+.001 and high.length()<=Wind.LIMIT_DECK+.001 and low.y==0.,"Speed limits")
		check(w.low_cloud(x,z).length()<=Wind.CLOUD_LIMIT+.001 and w.high_cloud(x,z).length()<=Wind.CLOUD_LIMIT+.001,"Cloud speed limits")
		var gust := w.reading(_clock(t,x,z),x,z,1000.,air,Vector2(30,0),1.).wind as Vector3
		check(gust.length()<=Wind.LIMIT_GUST+.001,"Gust limit")
		if high.length()>low.length(): top += 1
	check(top>2400,"Top decks are windier than the ground: %d of 3000"%top)


# The outflow turns and strengthens the wind before the first rain.
func _gust() -> void:
	var field := Storms.new(61223)
	var seen := 0
	for i in 4000:
		if seen>=12: break
		var t := i*1800.
		for s in field.storms(t,X,Z,9000.):
			if s.strength<.7 or s.offset(X,Z).length()<s.radius*1.1: continue
			# Stand ahead of the storm, outside its rain.
			var way := Vector2(s.storm.vx,s.storm.vz).normalized()
			var x := s.x+roundi(way.x*s.radius*1.1)
			var z := s.z+roundi(way.y*s.radius*1.1)
			if field.storms(t,x,z,8500.).size()>1: continue
			var clock := _clock(t,x,z)
			var air := {"kind":"clear","temperature":10.,"humidity":.6,"wind":Vector3(0,0,3),"precipitation":0.,"cloud":.1}
			var y := field.ground(x,z)+2.
			var now := field.apply(air,clock,x,z,y)
			var calm := field.winds.reading(clock,x,z,y,air).wind as Vector3
			var push := (now.wind as Vector3)-calm
			check(Vector2(push.x,push.z).dot(way)>1. and s.rain_at(s.offset(x,z).length())==0.,"Outflow arrives before the rain")
			seen += 1
	check(seen>=12,"Observe approaching storms")


func _clouds() -> void:
	var field := Storms.new(61223)
	var w := field.winds
	var n := 0
	for i in 60:
		for s in field.storms(i*20000.,X,Z):
			var v := w.steering(s.storm.x,s.storm.z)
			if v.length()<1.: continue
			n += 1
			check(absf(angle_difference(atan2(s.storm.vx,s.storm.vz),atan2(v.x,v.y)))<.301,"Storms follow the wind at cloud level")
	check(n>20,"Observe steered storms")
	for z in range(-2000000,2000001,50000):
		check(w.low_cloud(X,z).length()>=1. or Ring.HALF-absi(z)<Wind.WALL_REACH,"Clouds always drift")


func _sites() -> void:
	var w := Wind.new(Ring.new(61223))
	var clock := _clock(13.*H)
	var still := Site.new()
	still.cover = 1.
	still.pass_through = Vector2.ONE*.1
	var y := w.place(X,Z).height+900.
	var open := w.reading(clock,X,Z,y,_air())
	var deep := w.reading(clock,X,Z,y,_air(),Vector2.ZERO,0.,still)
	check(deep.wind.length()<open.wind.length()*.2,"Deep decks are nearly calm")
	var rim := Site.new()
	var from := -Vector2(open.wind.x,open.wind.z)
	rim.brink = Vector4(float(from.x<0.),float(from.x>0.),float(from.y<0.),float(from.y>0.))
	var edge := w.reading(clock,X,Z,y,_air(),Vector2.ZERO,0.,rim)
	check(edge.wind.length()>open.wind.length()*1.1 and edge.wind.length()<=Wind.LIMIT_EDGE,"Upwind edges are stronger")
	var well := Site.new()
	well.well = 1.
	check(w.reading(clock,X,Z,y,_air(),Vector2.ZERO,0.,well).draft>1. and w.reading(_clock(26.*H),X,Z,y,_air(),Vector2.ZERO,0.,well).draft< -1.,"Open wells rise by day and sink by night")
	check(edge.wind.y==0.,"Draft stays out of the horizontal wind")


# Walk the real slabs of one plan.
func _structures() -> void:
	const Arrival := preload("res://scripts/world/ring/arrival.gd")
	var history: Arrival.History = Arrival.new(61223,X,Z).history
	var volume := history.city.plan.volume
	var survey := Site.Survey.new(history)
	var least := INF
	var most := 0.
	var tops := 0
	var covered := 0
	var wells := 0
	for key: Vector3i in history.decks:
		if history.fallen.has(key) or key.x<0 or key.x>15 or key.z<0 or key.z>15: continue
		var p := Vector3(key.x*256+128,key.y+1.7,key.z*256+128)
		if volume.is_partial(key): continue
		var site: Site = survey.at(p)
		check(site.pass_through.is_finite() and site.pass_through.x>=.04 and site.pass_through.y>=.04 and site.pass_through.x<=1.16 and site.pass_through.y<=1.16,"Site factors in range")
		check(site.city>=0. and site.city<=1. and site.city>=site.cover-.001,"Every covered bay is part of the city")
		if site.cover>.99:
			covered += 1
			least = minf(least,maxf(site.pass_through.x,site.pass_through.y))
			most = maxf(most,maxf(site.pass_through.x,site.pass_through.y))
		elif site.cover<.01: tops += 1
		if site.well>.5: wells += 1
	print("Decks: open %d, covered %d, factor %.2f to %.2f, wells %d"%[tops,covered,least,most,wells])
	check(tops>10 and covered>10 and least<.2 and most>.35,"Open tops, ducts and deep decks occur")
	# A walk along a floor meets no sudden wall of wind.
	var worst := 0.
	var began := Time.get_ticks_usec()
	var steps := 0
	for z in range(128,4096,768):
		for y in [volume.top*.5,volume.top*.75]:
			var before: Site = null
			for x in range(1,4095):
				var site: Site = survey.at(Vector3(x,y,z))
				if before: worst = maxf(worst,(site.pass_through-before.pass_through).length())
				before = site
				steps += 1
	print("Largest change per metre %.3f, %.0f us per position"%[worst,float(Time.get_ticks_usec()-began)/steps])
	check(worst<.02,"Wind changes gradually under slabs")
