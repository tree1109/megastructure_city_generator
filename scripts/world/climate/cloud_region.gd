extends RefCounted
## Weather input for one background level. An atmospheric simulation can
## supply the same columns and storm states from an immutable time slice.
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const Ring := Storms.Ring
var field: Storms


func _init(world_seed: int) -> void:
	field = Storms.new(world_seed)


# Low cover, base and thickness in km, middle cover. At regional scales
# average out local terrain and individual clouds, keeping the same fronts.
func column(seconds: float, x: int, z: int, cell: int) -> Color:
	var clouds := field.clouds
	if cell<=8192:
		var r := clouds.sample(seconds,x,z,cell)
		return Color(r.low,r.base*.001,r.depth*.001,r.mid)
	var front := clouds.front_cover(seconds)
	var mass := clouds.mass(seconds,x,z,8101,cell)
	var mid := clouds.mass(seconds,x,z,8103,cell)
	var belt := 1.-smoothstep(0.,.55,absf(float(z))/Ring.HALF)
	var wet := field.ring._noise(x,z,512000,8102)
	var cover := clouds.spread(front+.09*(belt-.5)+wet*.1,mass)
	# Carry the same storm belts as StormField._spawn into the coarse
	# high cloud cover without enumerating storms across the ring.
	var weather := field.fronts.front_at(seconds)
	var uplift := smoothstep(.26,.88,cover)*belt*smoothstep(.0,.48,float(weather[4]))
	if cell<128000:
		uplift *= lerpf(1.,clouds.squall(seconds,x,z),smoothstep(10.,13.,float(weather[2])))
	var ahead := float(field.fronts.front_at(seconds+clouds.AHEAD)[0])
	var upper := clouds.spread(.06+.54*maxf(front*.8,ahead),mid)
	var moist := 1.-clouds.clearing(seconds,x,z)
	return Color(cover*moist,1.1+.38*belt,.48+uplift*.95,lerpf(upper,1.,.66*uplift)*moist)


func storms(seconds: float, x: int, z: int, reach: float) -> Array[Storms.State]:
	return field.storms(seconds,x,z,reach)


func wind(x: int, z: int) -> Vector2:
	return field.winds.high_cloud(x,z).normalized()
