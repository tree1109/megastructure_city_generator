extends SceneTree
## Cloud kinds, covers and heights as data. Rendering reads the same answers.
const Clouds := preload("res://scripts/world/climate/cloud_field.gd")
const Ring := Clouds.Ring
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
	_seams()
	_scales()
	_kinds()
	_variety()
	_setting()
	print("Cloud failures: ",failures)
	quit(failures)


func _field(value := 61223) -> Clouds:
	var ring := Ring.new(value)
	return Clouds.new(ring,Clouds.Wind.new(ring),Clouds.Weather.new())


func _list(r: Clouds.Reading) -> Array:
	return [r.low,r.mid,r.high,r.stratus,r.stratocumulus,r.cumulus,r.form,r.street,r.base,r.depth,r.mid_base]


func _repeatable() -> void:
	var a := _field()
	var b := _field()
	var other := _field(61224)
	var first := []
	for i in 200: first.append(_list(a.sample(i*4111.,X+i*3000,Z+i*777)))
	var differ := 0
	for n in 200:
		var i := 199-n
		b.sample(i*17.,X-90000,Z)
		check(_list(b.sample(i*4111.,X+i*3000,Z+i*777))==first[i],"Same place and moment in any order")
		if _list(other.sample(i*4111.,X+i*3000,Z+i*777))!=first[i]: differ += 1
	check(differ>190,"Seeds change the clouds")


func _seams() -> void:
	var f := _field()
	for i in 200:
		var z := (i-100)*20000
		var a := _list(f.sample(i*H,Ring.X_LIMIT-1,z))
		var b := _list(f.sample(i*H,-Ring.X_LIMIT,z))
		for k in a.size(): check(absf(a[k]-b[k])<(.01 if k<8 else 5.),"Clouds are continuous across the X seam")
		# Small steps in space and time stay small.
		var c := f.sample(i*H,X+i*5000,z)
		var d := f.sample(i*H,X+i*5000+64,z)
		var e := f.sample(i*H+60.,X+i*5000,z)
		check(absf(c.low-d.low)<.06 and absf(c.base-d.base)<40.,"No step between neighbours")
		check(absf(c.low-e.low)<.03 and absf(c.base-e.base)<20.,"No step within one second of play")
		check(_list(f.sample(i*H,X,Ring.HALF+9000))==_list(f.sample(i*H,X,Ring.HALF)),"Beyond a wall clamps to it")


# A coarse square must describe what stands inside it.
func _scales() -> void:
	var f := _field()
	for cell in [2048,16384]:
		var worst := 0.
		var error := 0.
		for i in 24:
			var x := X+i*1700000
			var z := Z+((i%5)-2)*600000
			var t := i*9.*H
			var fine := 0.
			for u in 16:
				for v in 16: fine += f.sample(t,x+((2*u-15)*cell)/32,z+((2*v-15)*cell)/32,cell/16).low
			var gap := absf(fine/256.-f.sample(t,x,z,cell).low)
			error += gap/24.
			worst = maxf(worst,gap)
		print("Cell ",cell," mean error %.3f worst %.3f"%[error,worst])
		check(error<.05 and worst<.17,"Coarse cover matches its parts")


func _kinds() -> void:
	var f := _field()
	var cold := 0.
	var warm := 0.
	var flat := 0.
	var tall := 0.
	for i in 600:
		var x := X+i*1300000
		var t := (12.+48.*(i%40))*H
		var edge := f.sample(t,x,Ring.HALF-60000)
		var mid := f.sample(t,x,0)
		cold += edge.stratus/600.
		warm += mid.stratus/600.
		flat += edge.depth/600.
		tall += mid.depth/600.
		for r in [edge,mid]:
			check(absf(r.stratus+r.stratocumulus+r.cumulus-1.)<.001,"Shares add up to one")
			for v in [r.low,r.mid,r.high,r.form,r.street]: check(v>=0. and v<=1.,"Covers in range")
			check(r.depth>150. and r.depth<3200. and r.base>300. and r.top()<=r.peak(),"Credible heights")
	print("Stratus at the wall %.2f, on the centreline %.2f. Depth %.0f and %.0f m"%[cold,warm,flat,tall])
	check(cold>warm+.3 and tall>flat*1.5,"Flat cloud at cold walls, towers over warm land")


# The complaint this field answers: one kind and one cover for the whole view.
func _variety() -> void:
	var f := _field()
	var mixed := 0
	var spread := 0.
	for i in 60:
		var t := (7.+i*7.)*H
		var least := 1.
		var most := 0.
		var kinds := {}
		for u in 9:
			for v in 9:
				var r := f.sample(t,X+(u-4)*16000,Z+(v-4)*16000,2048)
				least = minf(least,r.low)
				most = maxf(most,r.low)
				kinds["st" if r.stratus>.5 else ("cu" if r.cumulus>.5 else "sc")] = true
		if kinds.size()>1: mixed += 1
		spread += (most-least)/60.
	print("Within 64 km: %d of 60 moments mix kinds, cover range %.2f"%[mixed,spread])
	check(mixed>15 and spread>.3,"Cover and kind change within one view")
	# Similarity with a shifted copy shows a repeating pattern.
	var line := PackedFloat32Array()
	for i in 1024: line.append(f.mass(11.*H,X+i*4096,Z,8101,4096))
	var norm := 0.
	for v in line: norm += v*v
	var peak := 0.
	for lag in range(130,512):
		var sum := 0.
		for i in 512: sum += line[i]*line[i+lag]
		peak = maxf(peak,absf(sum/(norm*.5)))
	print("Largest similarity beyond 530 km: %.2f"%peak)
	check(peak<.6,"No repetition along the ring")


# The written setting: more rain on the centreline and storm tops above 10 km.
func _setting() -> void:
	var s := preload("res://scripts/world/climate/storm_field.gd").new(61223)
	var centre := 0
	var walls := 0
	var tops := []
	var waves := 0
	var cells := Vector2i.ZERO
	for i in 1500:
		var x := X+i*700000
		var t := (6.+(i%60)*13.)*H
		for storm in s.storms(t,x,0,20000.):
			centre += 1
			if storm.stage==1: tops.append(storm.top-s.ground(storm.x,storm.z))
		walls += s.storms(t,x,(1 if i%2 else -1)*1800000,20000.).size()
		var r := s.clouds.sample(t,x,((i%21)-10)*190000)
		if r.wave>.3: waves += 1
		if r.stratocumulus>.4 and r.low>.2:
			if r.open>.6: cells.x += 1
			elif r.open<.2: cells.y += 1
	tops.sort()
	print("Storms: centreline %d, near the walls %d. Mature tops %.0f to %.0f m. Lens %d, open cells %d, closed %d of 1500"%[centre,walls,tops[0],tops[-1],waves,cells.x,cells.y])
	check(centre>walls*2,"The centreline is the rainy belt")
	check(tops[0]>10000. and tops[-1]<13500.,"Mature storms pass ten kilometres")
	check(waves>10 and cells.x>5 and cells.y>5,"Every written kind occurs")
