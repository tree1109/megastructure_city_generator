extends SceneTree
## Thunderstorm data only. Rendering reads the same answers.
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const Clock := Storms.Clock
const Ring := Storms.Ring
const Weather := Storms.Weather
const X := 2359680
const Z := -130432
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		if failures<30: printerr(label)
		failures += 1


func _initialize() -> void:
	_repeatable()
	_motion()
	_seams()
	_rim()
	_weather()
	_height()
	_lightning()
	_statistics()
	print("Storm failures: ",failures)
	quit(failures)


func describe(list: Array[Storms.State], x: int, z: int) -> Array:
	return list.map(func(s): return [s.storm.id,s.offset(x,z),s.strength,s.rain,s.radius,s.base,s.top,s.stage])


func _clock(seconds: float, x := X, z := Z) -> Clock:
	var clock := Clock.new()
	clock.seconds = seconds
	clock.set_ring_position(x,z)
	return clock


func _air(clock: Clock) -> Dictionary:
	return Weather.new().sample(clock)


# First moment with this much cloud mass above the usual starting point.
func _moment(field: Storms, severe := false) -> float:
	for i in 12000:
		var t := i*900.
		for s in field.storms(t,X,Z,2600.):
			if s.rain_at(s.offset(X,Z).length())>.45 and (not severe or (s.storm.severe and s.strength>.8)): return t
	return -1.


func _repeatable() -> void:
	var a := Storms.new(61223)
	var times := []
	for i in 160: times.append(i*4111.+.37)
	var first := {}
	for t in times: first[t] = describe(a.storms(t,X,Z),X,Z)
	# A fresh instance, opposite order and unrelated queries in between.
	var b := Storms.new(61223)
	times.reverse()
	var count := 0
	for t in times:
		b.storms(t*.5,X+900000,Z+40000)
		check(describe(b.storms(t,X,Z),X,Z)==first[t],"Order independent storms")
		count += first[t].size()
	check(count>50,"Storms occur near the start")
	var other := Storms.new(61224)
	var same := 0
	for t in times:
		if describe(other.storms(t,X,Z),X,Z)==first[t] and not first[t].is_empty(): same += 1
	check(same==0,"Seeds change the storms")
	# Neighbouring observers agree on the absolute storm position.
	for t in times.slice(0,60):
		for s in a.storms(t,X,Z,9000.):
			var found := false
			for q in b.storms(t,X+4096,Z-4096,16000.):
				if q.storm.id!=s.storm.id: continue
				found = q.x==s.x and q.z==s.z and q.base==s.base and q.strength==s.strength
				check(s.offset(X,Z).distance_to(q.offset(X+4096,Z-4096)+Vector2(4096,-4096))<.01,"Frame shift preserves position")
			check(found,"Observers share storms")


func _motion() -> void:
	var field := Storms.new(61223)
	var t := _moment(field)
	check(t>0.,"Rain core reaches the start")
	var before := {}
	for s in field.storms(t,X,Z): before[s.storm.id] = s.offset(X,Z)
	# One second of play equals sixty world seconds.
	for s in field.storms(t+Clock.RATE,X,Z):
		if not before.has(s.storm.id): continue
		var v: float = before[s.storm.id].distance_to(s.offset(X,Z))
		check(v>9. and v<17.,"Storms cross the view at a credible speed: %.1f m/s"%v)
	var ages := {}
	for i in range(-80,80):
		for s in field.storms(t+i*600.,X,Z):
			if ages.has(s.storm.id): check(s.age>ages[s.storm.id],"Age increases")
			ages[s.storm.id] = s.age
			check(s.strength<=1. and s.top>s.base+150.,"Valid cloud volume")


func _seams() -> void:
	var field := Storms.new(61223)
	var near := 0
	for i in 300:
		var t := i*5400.
		var west := field.storms(t,Ring.X_LIMIT-1,0)
		var east := field.storms(t,-Ring.X_LIMIT,0)
		var ids := {}
		for s in west: ids[s.storm.id] = s.offset(Ring.X_LIMIT-1,0)
		for s in east:
			if not ids.has(s.storm.id): continue
			near += 1
			check(ids[s.storm.id].distance_to(s.offset(-Ring.X_LIMIT,0)+Vector2.RIGHT)<.01,"Storm continues across the X seam")
		var clock := _clock(t,Ring.X_LIMIT-1,0)
		var air := _air(clock)
		var a := field.apply(air,clock,Ring.X_LIMIT-1,0,0.)
		var b := field.apply(air,clock,-Ring.X_LIMIT,0,0.)
		check(absf(a.precipitation-b.precipitation)<.01 and absf(a.cloud_base-b.cloud_base)<5.,"Weather is continuous at the seam")
		for z in [-Ring.HALF,Ring.HALF]:
			var rim := field.apply(air,clock,X,z,0.)
			check(is_finite(rim.precipitation) and rim.wind.is_finite(),"Finite weather at the side walls")
			check(field.apply(air,clock,X,z+signi(z)*5000,0.)==rim,"Positions beyond a side wall clamp to it")
			for s in field.storms(t,X,z):
				check(absi(s.storm.z)<=Ring.HALF,"Storms begin between the side walls")
				if absi(s.z)-Ring.HALF>s.radius: check(s.strength<.01,"Blocked storms fade")
	check(near>10,"Observe storms on the X seam")


# Storm bodies may reach past a side wall, their weather may not.
func _rim() -> void:
	var field := Storms.new(61223)
	check(Storms.inside_rim(0)==1. and Storms.inside_rim(X)<=1.,"Full weather inside the ring")
	var others := [field,Storms.new(2),Storms.new(3),Storms.new(5)]
	var overlaps := 0
	var bolts := 0
	for side in [-1,1]:
		var edge: int = side*(Storms.RIM-Storms.RIM_INSET)
		check(Storms.inside_rim(edge)==0. and Storms.inside_rim(edge+side*1000)==0.,"No weather at or beyond the wall")
		check(Storms.inside_rim(edge-side*ceili(Storms.RIM_FADE))==1.,"Weather is complete just inside the wall")
		for i in 400:
			for s in others[i%4].storms(i*7200.,X,edge,3000.):
				if absi(s.z)+s.radius>Storms.RIM: overlaps += 1
		for i in 60:
			var t := i*7200.
			var clock := _clock(t,X,edge)
			var air := field.apply(_air(clock),clock,X,edge,field.ground(X,edge)+300.)
			check(air.precipitation==0. and air.cloud==0. and air.storm==0. and air.fog==0. and air.immersion==0.,"Dry clear air on the wall plane")
			for bolt in field.strikes(t,t+7200.,X,edge):
				bolts += 1
				check(absi(bolt.z)<Storms.RIM-Storms.RIM_INSET,"Lightning stays between the side walls")
	print("Rim: storms ",overlaps,", lightning ",bolts)
	check(overlaps>3 and bolts>10,"Storms touch both side walls")


func _weather() -> void:
	var field := Storms.new(61223)
	var clear := _clock(9.*3600.)
	var air := _air(clear)
	for key in ["kind","temperature","humidity","wind","precipitation","cloud"]:
		check(field.apply(air,clear,X,Z,300.).has(key),"Keep weather field "+key)
	var t := _moment(field)
	var clock := _clock(t)
	air = _air(clock)
	var here := field.apply(air,clock,X,Z,300.)
	check(here.precipitation>.4 and here.storm>.4 and here.kind in ["rain","snow","blizzard"],"Rain below the storm")
	check(here.temperature<air.temperature and here.humidity>=air.humidity,"Storm cools and dampens the air")
	check(here.cloud_base<field.ground(X,Z)+Storms.FAIR_BASE-150.,"Storm lowers the cloud base")
	# Rain falls only inside a core. Walk outwards from the nearest storm.
	var s := field.storms(t,X,Z)[0]
	var previous := 2.
	for d in [0.,.5,.75,1.]:
		var wet := s.rain_at(s.radius*d)
		check(wet<=previous,"Rain weakens outwards")
		previous = wet
		check(s.cloud_at(s.radius*d)>=wet,"Cloud covers the rain")
	check(previous==0.,"Dry beyond the storm")
	var dry := 0
	for i in 200:
		var c := _clock(i*3700.)
		var w := field.apply(_air(c),c,X,Z,300.)
		check(w.precipitation>=0. and w.precipitation<=1. and w.humidity>=0. and w.humidity<=1. and w.cloud<=1.,"Weather range")
		if w.precipitation<=.3: dry += 1
		check(w.storm>.02 or w.precipitation<=.33,"Heavy rain always has a storm")
	check(dry>100,"Most hours stay free of heavy rain")
	var original := air.duplicate()
	field.apply(air,clock,X,Z,300.)
	check(air==original,"Regional reading is not modified")


func _height() -> void:
	var field := Storms.new(61223)
	var ground := field.ground(X,Z)
	var t := _moment(field)
	var clock := _clock(t)
	var air := _air(clock)
	var s := field.storms(t,X,Z)[0]
	check(field.apply(air,clock,X,Z,s.base-150.).immersion<.05,"Below the cloud")
	check(field.apply(air,clock,X,Z,s.base+300.).immersion>.6,"Inside the storm")
	var site := Storms.Wind.Site.new()
	check(field.apply(air,clock,X,Z,s.base+300.,site).immersion>.6,"Cloud fills the open air between cities")
	site.city = 1.
	check(field.apply(air,clock,X,Z,s.base+300.,site).immersion<.15,"Cloud keeps off inhabited decks")
	check(field.apply(air,clock,X,Z,s.top+50.).precipitation<.01,"No rain above the cloud")
	air.cloud = .8
	air.precipitation = .5
	for i in 60:
		clock = _clock(i*3600.)
		if not field.storms(clock.seconds,X,Z,9000.).is_empty(): continue
		var sky := field.clouds.sample(clock.seconds,X,Z)
		var over := field.apply(air,clock,X,Z,sky.top()+10.)
		check(over.cloud==0. and over.precipitation==0. and over.kind=="clear","Clear sky above the deck")
		var under := field.apply(air,clock,X,Z,ground+400.)
		check((under.precipitation>.1 or sky.low<.55) and under.precipitation<=.3 and under.storm==0.,"Drizzle below widespread cloud")
	var deep := _moment(field,true)
	check(deep>0.,"Severe storms reach the start")
	if deep>0.:
		s = field.storms(deep,X,Z)[0]
		check(s.base-field.ground(s.x,s.z)<700.,"Severe base reaches middle decks")
	var h := field.plane(X,Z)
	check(absf(h.z-ground-Storms.FAIR_BASE)<1.,"Deck plane touches the base")
	check(absf(h.z+h.x*3000.-field.ground(X+3000,Z)-Storms.FAIR_BASE)<20.,"Deck plane follows terrain")
	var fog := _clock(6.*3600.+20.*60.)
	check(Storms.Mist.morning(fog)>.9,"Fog gathers around dawn")
	fog.seconds = 13.*3600.
	check(Storms.Mist.morning(fog)==0.,"Fog lifts by noon")


func _lightning() -> void:
	var field := Storms.new(61223)
	var t := _moment(field)
	var all := field.strikes(t,t+7200.,X,Z)
	check(all.size()>2,"Storm produces lightning")
	var parts: Array[Dictionary] = []
	var other := Storms.new(61223)
	var at := t
	while at<t+7200.:
		parts.append_array(other.strikes(at,minf(at+137.,t+7200.),X,Z))
		at += 137.
	if parts!=all:
		print(parts.size()," vs ",all.size())
		for i in mini(parts.size(),all.size()):
			if parts[i]!=all[i]:
				print(parts[i],"\n",all[i])
				break
	check(parts==all,"Strike times do not depend on frame rate")
	var grounded := 0
	var core := [Vector3(500,0,500)]
	for bolt in all:
		check(bolt.y>bolt.base,"Flash begins in the cloud")
		if bolt.ground: grounded += 1
	print("Lightning ",all.size()," in two hours, grounded ",grounded)
	var chunk := Ring.Chunk.new(61223,X,Z,4096)
	var bolt := {"x":chunk.start_x+1000,"z":chunk.start_z+1000}
	var hit := field.strike_target(bolt,chunk,[Vector3(900,700,1000),Vector3(1500,1900,1200),Vector3(4000,2500,4000)])
	check(hit.core and absi(hit.x-chunk.start_x-1500)<=Storms.CORE_RADIUS and hit.y==1900.,"Prefer the taller nearby core")
	hit = field.strike_target(bolt,chunk,[])
	check(not hit.core and is_equal_approx(hit.y,field.ground(bolt.x,bolt.z)),"Open country strike reaches the ground")


func _statistics() -> void:
	# One place sees few storms, so average the same days over several worlds.
	var worlds := [61223,2,3,5].map(func(s): return Storms.new(s))
	var field: Storms = worlds[0]
	var under := 0
	var mid := 0
	var visible := 0
	var most := 0
	var n := 1920
	for i in n:
		var list: Array = worlds[i%4].storms(i*900.,X,Z)
		most = maxi(most,list.size())
		if not list.is_empty(): visible += 1
		for s in list:
			if s.rain_at(s.offset(X,Z).length())>.3:
				under += 1
				if s.storm.severe: mid += 1
				break
	print("20 days: overhead %.1f%%, severe %.1f%%, in view %.1f%%, max %d"%[100.*under/n,100.*mid/n,100.*visible/n,most])
	check(under>n*.03 and under<n*.3,"Storms are occasional")
	check(mid<under*.5,"Severe storms are the minority")
	var start := Time.get_ticks_usec()
	for i in 200:
		var c := _clock(500000.+i)
		field.apply(_air(c),c,X,Z,300.)
	print("Weather query %.0f us"%((Time.get_ticks_usec()-start)/200.))
	if "--events" in OS.get_cmdline_user_args():
		for i in 1000:
			var t := i*1800.
			var row := []
			for s in field.storms(t,X,Z).slice(0,4):
				row.append("%s d%.1f r%.1f p%.2f b%d%s %s"%[Storms.STAGES[s.stage],s.offset(X,Z).length()/1000.,s.radius/1000.,s.rain,s.base,"!" if s.storm.severe else "",s.offset(X,Z).round()])
			if t<4*86400. or row.any(func(q): return q.contains("!")): print("D%d %05.2f "%[int(t/86400.)+1,fmod(t/3600.,24.)],row)
