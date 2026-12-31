extends RefCounted

# Six-hour fronts have smoothly blended weather characteristics between anchors.
# The absolute clock seconds determine both anchors, so loading a saved clock
# or advancing at a different frame rate reproduces the same weather.
const Clock := preload("res://scripts/world/climate/world_clock.gd")
const Wave := preload("res://scripts/world/climate/cold_wave.gd")
const FRONT_HOURS := 6.0
const FRONT_SECONDS := FRONT_HOURS * 3600.0

var wave := Wave.NEVER # Seconds at which a cold wave begins.

# Cloud fraction, relative humidity, wind m/s, bearing, precipitation intensity,
# and temperature adjustment in degrees Celsius.
const OPENING_FRONTS := [
	[.08, .65, 2.2, -.9, 0.0, 0.0],
	[.12, .67, 2.8, -.7, 0.0, 0.0],
	[.16, .58, 3.4, -.4, 0.0, 0.0],
	[.88, .94, 9.0, .2, .82, -1.8],
	[.98, .97, 16.5, .55, .95, -3.0],
	[.90, .92, 6.8, .95, .65, -2.0],
	[.58, .81, 4.8, 1.3, 0.0, -.7],
	[.15, .65, 2.6, 1.1, 0.0, 0.0]
]


# Weather the Debug menu can call up. Cloud, humidity, precipitation and the
# least or most wind. Snow also needs frost.
const STAGED := {
	"clear":{"title":"晴","cloud":0.,"humidity":.5,"precipitation":0.,"wind":[0.,4.]},
	"cloudy":{"title":"多雲","cloud":.8,"humidity":.75,"precipitation":0.,"wind":[1.,7.]},
	"rain":{"title":"雨","cloud":.9,"humidity":.94,"precipitation":1.,"wind":[3.,10.]},
	"snow":{"title":"雪","cloud":.85,"humidity":.88,"precipitation":.65,"wind":[1.,6.],"most":-2.},
	"blizzard":{"title":"暴風雪","cloud":1.,"humidity":.96,"precipitation":.95,"wind":[17.,24.],"most":-8.},
}


# Same keys as `sample`. A clear sky also thins out the drawn cloud.
static func stage(kind: String, air: Dictionary) -> Dictionary:
	var plan: Dictionary = STAGED[kind]
	var wind: Vector3 = air.wind if air.wind.length()>.1 else Vector3.BACK
	var result := {
		"kind":kind,"cloud":plan.cloud,"humidity":plan.humidity,"precipitation":plan.precipitation,
		"temperature":minf(air.temperature,plan.get("most",INF)),
		"wind":wind.normalized()*clampf(wind.length(),plan.wind[0],plan.wind[1]),
	}
	if kind=="clear": result.merge({"overcast":0.,"extra":-1.,"drizzle":0.})
	return result


func sample(clock: Clock, manual_rain: bool = false) -> Dictionary:
	var front := front_at(clock.seconds)
	var cloud: float = front[0]
	var humidity: float = front[1]
	var speed: float = front[2]
	var bearing: float = front[3]
	var precipitation: float = front[4]
	var temperature: float = lerpf(clock.temperature+front[5],Wave.celsius(clock),Wave.strength(clock.seconds,wave))
	var wind := Vector3(sin(bearing),0.0,cos(bearing))*speed
	var kind := "clear" if cloud<.43 else "cloudy"
	if manual_rain:
		# The rain preview bypasses freezing so clothes can be tested on cold days.
		kind = "rain"
		cloud = maxf(cloud,.78)
		humidity = maxf(humidity,.88)
		precipitation = 1.0
	elif precipitation>.06:
		if temperature>0.5:
			kind = "rain"
		elif precipitation>=.6 and speed>=11.0:
			kind = "blizzard"
		else:
			kind = "snow"
	else:
		precipitation = 0.0
	return {
		"kind":kind,
		"temperature":temperature,
		"humidity":humidity,
		"wind":wind,
		"precipitation":precipitation,
		"cloud":cloud
	}


# Blended front values at any moment, without needing a clock.
func front_at(seconds: float) -> Array:
	var progress := maxf(seconds,0.0)/FRONT_SECONDS
	var index := floori(progress)
	var fraction := smoothstep(0.0,1.0,progress-index)
	var current := _front(index)
	var following := _front(index+1)
	var blend := []
	for i in 6:
		blend.append(lerp_angle(current[i],following[i],fraction) if i==3 else lerpf(current[i],following[i],fraction))
	return Wave.over(blend,seconds,wave)


func _front(index: int) -> Array:
	if index<OPENING_FRONTS.size():
		return OPENING_FRONTS[index]
	# Each anchor has its own deterministic seed. No shared random sequence is
	# consumed by sampling, so previewing future conditions is safe.
	var rng := RandomNumberGenerator.new()
	rng.seed = 61223 + index*982451653
	var state := rng.randf()
	var bearing := rng.randf_range(-PI,PI)
	if state<.32:
		return [rng.randf_range(.04,.28),rng.randf_range(.42,.70),rng.randf_range(.8,4.0),bearing,0.0,rng.randf_range(-.4,.9)]
	if state<.58:
		return [rng.randf_range(.45,.74),rng.randf_range(.62,.86),rng.randf_range(2.0,6.0),bearing,0.0,rng.randf_range(-1.1,0.0)]
	if state<.87:
		return [rng.randf_range(.72,.94),rng.randf_range(.84,.99),rng.randf_range(4.0,10.0),bearing,rng.randf_range(.4,.85),rng.randf_range(-2.0,-.6)]
	return [rng.randf_range(.9,1.0),rng.randf_range(.90,1.0),rng.randf_range(12.0,19.0),bearing,rng.randf_range(.72,1.0),rng.randf_range(-3.5,-1.7)]
