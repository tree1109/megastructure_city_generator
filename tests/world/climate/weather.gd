extends SceneTree

const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Weather := preload("res://scripts/world/climate/world_weather.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	if not ok:
		printerr(label)
		failures += 1


func run() -> void:
	var clock := Clock.new()
	var weather := Weather.new()
	check(clock.year==1 and clock.season_name=="冬季" and clock.season_day==1,"Opening calendar")
	check(is_equal_approx(clock.sunrise,6.0) and is_equal_approx(clock.sunset,18.0),"Winter daylight")
	check(weather.sample(clock).kind=="clear","Opening weather")
	clock.seconds = 15.0*3600.0
	check(weather.sample(clock).kind=="rain","First afternoon rain")
	clock.seconds = 18.0*3600.0
	check(weather.sample(clock).kind=="snow","Evening snow")
	clock.seconds = Clock.DAY
	check(weather.sample(clock).kind=="blizzard","Overnight blizzard")
	check(weather.sample(clock,true).kind=="rain","Manual rain still available below freezing")
	clock.seconds = 30.0*Clock.DAY
	check(clock.season_name=="春季" and clock.season_day==1,"Spring rollover")
	clock.seconds = 60.0*Clock.DAY+12.0*3600.0
	check(clock.season_name=="夏季" and clock.sunrise<5.0 and clock.sunset>19.0,"Long summer day")
	check(clock.temperature>15.0,"Warm summer temperature")
	clock.seconds = 120.0*Clock.DAY
	check(clock.year==2 and clock.season_name=="冬季" and clock.season_day==1,"New year")

	var kinds := {}
	var previous: Dictionary
	for hour_index in range(0,24*Clock.DAYS_PER_YEAR):
		clock.seconds = hour_index*3600.0
		var reading := weather.sample(clock)
		kinds[reading.kind] = true
		check(reading.temperature>-20.0 and reading.temperature<30.0,"Temperature range")
		check(reading.humidity>=0.0 and reading.humidity<=1.0,"Humidity range")
		check(reading.precipitation>=0.0 and reading.precipitation<=1.0,"Precipitation range")
		check(reading.cloud>=0.0 and reading.cloud<=1.0,"Cloud range")
		check(reading.wind.is_finite() and reading.wind.y==0.0,"Horizontal wind")
		if not previous.is_empty():
			check(absf(reading.temperature-previous.temperature)<5.0,"Gradual temperature changes")
		previous = reading
	for kind in ["clear","cloudy","rain","snow","blizzard"]:
		check(kinds.has(kind),"Observed "+kind)

	clock.seconds = 17.0*Clock.DAY+15.73*3600.0
	var sample := weather.sample(clock)
	var path := "user://weather-test-%d.cfg" % Time.get_ticks_usec()
	var cfg := ConfigFile.new()
	clock.write(cfg)
	check(cfg.save(path)==OK,"Save absolute time")
	var reloaded := Clock.new()
	reloaded.load_from(path)
	var new_weather := Weather.new()
	check(new_weather.sample(reloaded)==sample,"Restore reproduces weather")
	new_weather.sample(Clock.new(),true)
	check(new_weather.sample(reloaded)==sample,"Sampling order independent")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	print("Weather failures: ",failures)
	quit(failures)
