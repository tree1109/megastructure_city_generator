extends SceneTree

const Light := preload("res://scripts/world/climate/ring_daylight.gd")
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		printerr(label)
		failures += 1


func _initialize() -> void:
	var model := Light.new()
	check(model.error=="" and absf(model.control_acceleration())<1.e-10,"Unforced reference orbit")
	check(absf((model.spin-model.omega)*model.sectors*Light.DAY-TAU)<1.e-10,"One day per sector")
	check(absf(model.spin*model.spin*Light.R-Light.MU/(Light.R*Light.R)-Light.GROUND_G)<1.e-9,"Net gravity")
	check(absf(model.radius*.001-112608632.61)<1. and absf(model.transit-579.48)<.1,"Orbit and penumbra")
	check(model.width>Light.Ring.WIDTH and model.width<4.9e8,"Axial shadow envelope")
	check(Light.new(0).error!="" and Light.new(10,16.,8.).error!="" and Light.new(10,8.,16.,1.).error!="","Invalid geometry")
	check(Light.new(1000,8.,16.,.1).error!="" and Light.new(10,8.,16.,.9).control_acceleration()>0.,"Overlap and active station keeping")
	check(model.hours_at(15.)==8. and model.hours_at(75.)==16. and is_equal_approx(model.hours_at(105.),12.),"Solstices and equinox")
	for day in Light.YEAR_DAYS:
		var h := model.hours_at(day)
		check(is_equal_approx(h,model.sample(day*Light.DAY+43200.,0).day_h),"Local schedule")
		var d := model.dimensions(h)
		check(is_equal_approx(d.shade_m+d.gap_m,model.pitch),"Pitch conservation")
		check(is_equal_approx(d.full_dark_s+d.full_light_s+2.*d.transition_s,Light.DAY),"Duration conservation")
		check(absf(model.transmission(d.dawn_h*3600.,h)-.5)<1.e-9 and absf(model.transmission(d.dusk_h*3600.,h)-.5)<1.e-9,"Half light")
		var energy := 0.
		for minute in 1440: energy += model.transmission(minute*60.+30.,h)
		check(absf(energy*60.-3600.*h)<1.,"Daily integrated irradiance")
	for x in [-536870912000,-231112330875,0,536870911999]:
		var start := model.sample(43200.,x)
		check(start==model.sample(43200.,x+Light.Ring.LENGTH),"Ring seam")
		check(is_equal_approx(start.local_h,model.sample(43200.,x+Light.Ring.LENGTH/10).local_h),"Repeated sector")
	check(model.sample(43200.,0).visible==1. and model.sample(43200.,Light.Ring.LENGTH/20).visible==0.,"Local noon and midnight")
	check(model.sample(43200.,0,Light.Ring.HALF).solar.z<0.,"Light points toward centre")
	print("Ring daylight failures: ",failures,"  radius km ",model.radius*.001,"  width km ",model.width*.001,"  transition s ",model.transit)
	quit(failures)
