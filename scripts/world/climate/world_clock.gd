extends "res://scripts/world/climate/world_calendar.gd"

# All time values are in world seconds. The first season is winter.
const Daylight := preload("res://scripts/world/climate/ring_daylight.gd")
# A full day takes 60 minutes of play.
const RATE := 24.0
# Survival systems count game minutes. Bodies, fires and laundry all scale by this.
const MINUTES := RATE/60.0
# Holding the preview key passes one hour per second.
const PREVIEW_RATE := 3600.0/RATE
const LOW_HOUR := 5.5
const HIGH_HOUR := 14.5
const LOW_C := -12.0
const HIGH_C := 2.0

# Legacy regional fixtures retain their moving sun until located on the ring.
var array_model: Daylight
var _x := 0
var _z := 0
var x: int:
	get: return _x
var z: int:
	get: return _z
var _reading := {}
var _sampled_at := INF
var illumination: Dictionary:
	get:
		if array_model and _sampled_at!=seconds:
			_reading = array_model.sample(seconds,_x,_z)
			_sampled_at = seconds
		return _reading
var local_seconds: float:
	get: return illumination.local_s if array_model else fposmod(seconds,DAY)
var hour: float:
	get: return local_seconds/3600.0
var seasonal_warmth: float:
	get:
		if array_model:
			# The envelope stays continuous when the shade schedule switches at midnight.
			var hours := array_model.hours_at(seconds/DAY-.5)
			return inverse_lerp(array_model.winter,array_model.summer,hours) if array_model.winter!=array_model.summer else .5
		var phase := TAU * fmod(seconds / DAY, DAYS_PER_YEAR) / DAYS_PER_YEAR
		return smoothstep(.003,.997,0.5 - 0.5 * cos(phase))
var sunrise: float:
	get: return 12.-illumination.day_h*.5 if array_model else 6.0 - 2.0 * seasonal_warmth
var sunset: float:
	get: return 12.+illumination.day_h*.5 if array_model else 18.0 + 2.0 * seasonal_warmth
var temperature: float:
	get:
		# Ground continues releasing stored heat after the sun peaks.
		var thermal_dawn := 12.-array_model.hours_at(seconds/DAY-.5)*.5 if array_model else sunrise
		var dawn_low := LOW_HOUR + thermal_dawn - 6.0
		var span := HIGH_HOUR-dawn_low
		var since_low := fposmod(hour-dawn_low,24.0)
		var phase := since_low/span if since_low<span else (24.0-since_low)/(24.0-span)
		var warmth := seasonal_warmth
		return lerpf(LOW_C+20.0*warmth,HIGH_C+21.0*warmth,.5-.5*cos(PI*phase))
var daily_mean: float:
	get: return (LOW_C+HIGH_C)*.5+20.5*seasonal_warmth
var sun_direction: Vector3:
	get:
		if array_model: return illumination.solar
		var day_length := sunset - sunrise
		var elapsed := fposmod(hour - sunrise,24.0)
		var angle := PI * elapsed / day_length
		if elapsed >= day_length:
			angle = PI + PI * (elapsed - day_length) / (24.0 - day_length)
		var solar_height := lerpf(.76,.94,seasonal_warmth)
		return Vector3(-cos(angle),solar_height*sin(angle),-.65*sin(angle)).normalized().rotated(Vector3.UP,-.68)
var night: bool:
	get: return hour<sunrise or hour>=sunset
var daylight: float:
	get: return illumination.visible if array_model else smoothstep(-.16,.38,sun_direction.y)


func set_ring_position(x_m: int, z_m: int) -> void:
	if array_model and x_m==_x and z_m==_z: return
	if not array_model: array_model = Daylight.new()
	_x = x_m
	_z = z_m
	_sampled_at = INF


func advance(delta: float, preview := false) -> void:
	if delta>0 and is_finite(delta):
		seconds += delta*RATE*(PREVIEW_RATE if preview else 1.0)


func display_time() -> String:
	return format_time(local_seconds)


static func format_time(time_s: float, show_seconds := false) -> String:
	# Fractional phase may place an exact clock boundary nanoseconds early.
	var s := floori(fposmod(time_s+1.e-7,DAY))
	var text := "%02d:%02d" % [s/3600,s/60%60]
	return text+":%02d"%(s%60) if show_seconds else text


func daylight_window() -> String:
	return "%s – %s"%[format_time(round(sunrise*60.)*60.),format_time(round(sunset*60.)*60.)]


func period() -> String:
	if array_model:
		if illumination.edge<=-1.: return "全遮"
		if illumination.edge>=1.: return "全開"
		return "漸亮" if illumination.opening else "漸暗"
	if hour<sunrise-1.0 or hour>=sunset+3.0: return "深夜"
	if hour<sunrise+1.0: return "黎明"
	if hour<11: return "上午"
	if hour<13: return "正午"
	if hour<sunset-1.0: return "午後"
	if hour<sunset+1.0: return "黃昏"
	return "入夜"


func load_from(path: String) -> void:
	var cfg := ConfigFile.new()
	seconds = START
	if cfg.load(path)==OK:
		var saved = cfg.get_value("world","seconds",START)
		if (saved is float or saved is int) and is_finite(saved) and saved>=0 and saved<DAY*10000000:
			seconds = saved


func write(cfg: ConfigFile) -> void:
	cfg.set_value("world","seconds",seconds)
