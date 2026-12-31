extends SceneTree
## Regional fog: thick in cold, wet hollows, thin on dry ground and crests.
const Storms := preload("res://scripts/world/climate/storm_field.gd")
const View := preload("res://scripts/world/view/cloud_view.gd")
const Mist := Storms.Mist
var failures := 0


func check(ok: bool, what: String) -> void:
	if ok: return
	failures += 1
	printerr("FAIL ",what)


static func mean(list: Array) -> float:
	var sum := 0.
	for v in list: sum += v
	return sum/maxf(1.,list.size())


func _initialize() -> void:
	var field := Storms.new(61223)
	var groups := {"cold":[],"warm":[],"wet":[],"dry":[],"hollow":[],"crest":[],"all":[]}
	var thickest := 0.
	for i in 3000:
		var x := (i*7919)%900*51200
		var z := ((i*104729)%4000-2000)*1040
		var s := field.ring.sample_at(x,z)
		var r := field.mist.sample(200.*3600.,x,z)
		var dawn := r.amount(1.)
		thickest = maxf(thickest,dawn)
		check(r.steady>=0. and dawn<=Mist.MOST and r.depth>=Mist.DEPTH.x and r.depth<=Mist.DEPTH.y,"Fog stays in range")
		check(r.amount(0.)<=dawn,"Morning only adds fog")
		groups.all.append(dawn)
		if s[2]>55.: groups["cold" if s[1]<4. else "warm"].append(dawn)
		if s[2]>65.: groups.wet.append(dawn)
		elif s[2]<30.: groups.dry.append(dawn)
		if s[2]>45. and s[0]>80.:
			var around := (field.ground(x+8192,z)+field.ground(x-8192,z)+field.ground(x,z+8192)+field.ground(x,z-8192))*.25
			if around-s[0]>50.: groups.hollow.append(dawn)
			elif s[0]-around>50.: groups.crest.append(dawn)
	for k in groups: print("%s %.3f over %d places"%[k,mean(groups[k]),groups[k].size()])
	check(mean(groups.cold)>mean(groups.warm)*1.1,"Cold land holds more fog")
	check(mean(groups.wet)>mean(groups.dry)*4.,"Dry land stays clear")
	check(mean(groups.hollow)>mean(groups.crest)*2.,"Hollows gather fog, crests rise above it")
	check(thickest>.7,"Some places fill up")
	# Walk across the borders of the map cells.
	var step := 0.
	for i in 6000:
		var a := field.mist.sample(200.*3600.,2359680+i*8,-130432)
		var b := field.mist.sample(200.*3600.,2359688+i*8,-130432)
		step = maxf(step,absf(a.amount(1.)-b.amount(1.))/8.)
	print("Largest change per metre %.6f, thickest %.2f"%[step,thickest])
	check(step<.001,"No visible border between regions")
	var reading := field.mist.sample(200.*3600.,2359680,-130432)
	check(reading.at(reading.floor_y+400.,1.)<reading.at(reading.floor_y,1.)*.1,"Towers stand above the fog")
	check(3./Mist.extinction(1.)>=Mist.MIN_VIEW-1. and 3./Mist.extinction(9.)>=Mist.MIN_VIEW-1.,"Shortest view is kept")
	var here := field.mist.sample(200.*3600.,Storms.Ring.X_LIMIT-3,5000).amount(1.)
	var there := field.mist.sample(200.*3600.,-Storms.Ring.X_LIMIT+3,5000).amount(1.)
	check(absf(here-there)<.02,"The seam of the ring is continuous")
	# The picture reads what the game reads.
	var made := View.build(field,200.*3600.,2359680,-130432)
	var c: Color = made.c.get_pixel(20,25)
	var same := field.mist.sample(200.*3600.,made.corner.x+20*View.CELL,made.corner.y+25*View.CELL)
	check(absf(c.r-same.steady)<1e-4 and absf(c.g-same.dawn)<1e-4 and absf(c.b-same.floor_y)<.01,"Map matches the field")
	print("Mist failures: ",failures)
	quit(failures)
