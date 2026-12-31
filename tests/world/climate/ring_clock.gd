extends SceneTree

const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Light := preload("res://scripts/world/climate/ring_daylight.gd")
const Ring := Light.Ring
const Weather := preload("res://scripts/world/climate/world_weather.gd")
const SECTOR := Ring.LENGTH/10
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		if failures<20: printerr(label)
		failures += 1


func _initialize() -> void:
	var clock = Clock.new()
	if not clock.has_method("set_ring_position"):
		check(false,"World clock cannot follow a ring location")
	else:
		_locations(clock)
		_year(clock)
		_climate(clock)
	print("Ring clock failures: ",failures)
	quit(failures)


func _locations(clock) -> void:
	clock.seconds = 15*Clock.DAY+43200.
	for x in [0, SECTOR/4, -SECTOR/4, SECTOR/2]:
		clock.set_ring_position(x,0)
		check(clock.sun_direction==Vector3.UP,"Circumferential movement does not move the star")
		check(clock.day==16 and clock.seconds==15*Clock.DAY+43200.,"Travel never advances world history")
		match x:
			0: check(clock.display_time()=="12:00" and clock.daylight==1.,"Local noon")
			SECTOR/4: check(clock.display_time()=="18:00" and clock.daylight==0.,"Local evening")
			-SECTOR/4: check(clock.display_time()=="06:00" and clock.daylight==0.,"Local morning")
			_: check(clock.display_time()=="00:00" and clock.daylight==0.,"Opposite aperture")
	for x in [435123456789,-435123456789, Ring.X_LIMIT-1,-Ring.X_LIMIT,0]:
		clock.set_ring_position(x,Ring.HALF)
		var local: float = clock.local_seconds
		check(clock.sun_direction.z<0. and clock.sun_direction.y>.999999,"Star tilts toward the axis")
		clock.set_ring_position(x+SECTOR,-Ring.HALF)
		check(absf(clock.local_seconds-local)<.0000001,"Identical sector phase")
		clock.set_ring_position(x+1,0)
		check(absf(fposmod(clock.local_seconds-local,Clock.DAY)-Clock.DAY/SECTOR)<1.e-10,"Signed metre precision through seam")
	clock.set_ring_position(SECTOR/4,0)
	clock.seconds = 18.*3600.-1.
	check(clock.display_time()=="23:59","Before local midnight")
	clock.advance(1./Clock.RATE)
	check(clock.display_time()=="00:00" and clock.day==1,"Local midnight leaves global date intact")
	clock.advance(1.,true)
	check(clock.display_time()=="01:00","Accelerated clock preserves longitude offset")
	for x in [1234567891,-12897056101,SECTOR/2+1,1,-1]:
		clock.set_ring_position(x,0)
		clock.seconds = 75.*Clock.DAY-clock.array_model.phase_seconds(x)
		check(clock.local_seconds==0.,"Exact local midnight for arbitrary offsets")
		var h: float = clock.illumination.day_h
		clock.seconds += Clock.DAY-1.e-5
		check(clock.illumination.day_h==h,"Same opening across global midnight")


func _year(clock) -> void:
	clock.set_ring_position(0,0)
	var model := Light.new()
	for day in Clock.DAYS_PER_YEAR:
		clock.seconds = day*Clock.DAY+43200.
		var h := model.hours_at(day)
		check(absf(clock.sunset-clock.sunrise-h)<1.e-8,"Day length follows array schedule")
		for sign_ in [-1.,1.]:
			var middle: float = day*Clock.DAY+43200.+sign_*h*1800.
			clock.seconds = middle
			check(absf(clock.daylight-.5)<1.e-7,"Half of star visible at scheduled edge")
			check(clock.period()==("漸亮" if sign_<0. else "漸暗"),"Opening and closing have distinct labels")
			clock.seconds = middle+sign_*model.transit*.51
			check(clock.daylight==0.,"Full shade")
			clock.seconds = middle-sign_*model.transit*.51
			check(clock.daylight==1. and clock.sun_direction==Vector3.UP,"Full light")
	clock.seconds = (15.+Clock.DAYS_PER_YEAR)*Clock.DAY+43200.
	check(clock.year==2 and clock.sunrise==8. and clock.sunset==16.,"Winter solstice repeats")
	clock.seconds = 75.*Clock.DAY+43200.
	check(clock.sunrise==4. and clock.sunset==20.,"Summer solstice")


func _climate(clock) -> void:
	var weather := Weather.new()
	clock.seconds = 45.*Clock.DAY+14.5*3600.
	clock.set_ring_position(0,0)
	var warm := weather.sample(clock)
	clock.set_ring_position(-SECTOR/4,0)
	var cool := weather.sample(clock)
	check(warm.temperature>cool.temperature,"Daily temperature follows local time")
	check(warm.wind==cool.wind and warm.cloud==cool.cloud,"Weather front follows the same elapsed time")
	clock.set_ring_position(SECTOR/4,0)
	var last: float = clock.temperature
	for sec in range(0,86401,30):
		clock.seconds = 45.*Clock.DAY+14.5*3600.+sec
		check(absf(clock.temperature-last)<.05,"Midnight and artificial dusk do not jump temperature")
		last = clock.temperature
