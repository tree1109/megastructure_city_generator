extends SceneTree
## The numbers of a line that goes back and forth: supply, brakes, doors, curves.
const Run := preload("res://scripts/world/ring/shuttle_run.gd")
const Guide := preload("res://scripts/world/ring/guideway.gd")
const DT := 1./60.
var failures := 0


func _initialize() -> void:
	_supply()
	_trip()
	_cut()
	_doorway()
	_shut()
	_guide()
	print("Shuttle run failures: ",failures)
	quit(failures)


func check(ok: bool,label: String) -> void:
	if ok: return
	failures += 1
	printerr(label)


func line() -> Run:
	var run := Run.new()
	run.stops = PackedFloat32Array([1000.,12000.])
	run.top = 139.
	run.rated = 139.
	run.dwell = 5.
	run.start(0)
	return run


func _supply() -> void:
	var run := line()
	check(is_equal_approx(run.draw(139.),600.),"Full speed takes the rated power")
	run.set_supply(true,900.)
	check(run.limit()==139.,"Enough supply allows the full speed")
	run.set_supply(true,450.)
	check(run.limit()>100. and run.limit()<139. and run.draw(run.limit())<=450.01,"Half supply slows it, but does not stop it")
	run.set_supply(false,900.)
	check(run.limit()==0.,"No supply, no speed")


func _trip() -> void:
	var run := line()
	var told := INF
	var gone := 0.
	var last := 0.
	var peak := 0.
	for i in 60*600:
		run.step(DT)
		peak = maxf(peak,run.speed)
		check(run.speed-last<=run.push*DT+.0001 and last-run.speed<run.brake*DT*1.6+(.01 if run.speed>0. else .08),"Gentle at %.1f m/s"%run.speed)
		last = run.speed
		if run.phase==Run.RUNNING:
			check(run.open==0.,"Doors stay shut on the way")
			if told==INF: told = run.arrival()
			gone += DT
		if run.stopped()==1: break
	check(run.stopped()==1 and run.place==12000.,"It calls at the other stop exactly")
	check(absf(told-gone)<2.,"The board tells the truth: %.1f of %.1f s"%[told,gone])
	check(peak>70. and peak<139.,"Peak between stops %.1f"%peak)
	for i in 60*30: run.step(DT)
	check(run.phase==Run.RUNNING and run.goal==0 and run.place<12000.,"And back")


func _cut() -> void:
	var run := line()
	run.depart()
	for i in 60*80: run.step(DT)
	check(run.speed>30.,"Under way")
	run.set_supply(false,0.)
	for i in 60*150: run.step(DT)
	check(run.phase==Run.STRANDED and run.speed==0. and run.lifted==0.,"Without current it comes to rest on its wheels")
	var stood := run.place
	run.open = 1.
	run.set_supply(true,900.)
	run.kept = true
	for i in 600: run.step(DT)
	check(run.place==stood and run.open==1.,"Nobody is caught in a door pushed open")
	run.kept = false
	for i in 60*300: if run.stopped()<0: run.step(DT)
	check(run.stopped()==1 and run.place==12000.,"With current it goes on to its stop")


func _doorway() -> void:
	var run := line()
	run.kept = true
	for i in 60*30: run.step(DT)
	check(run.stopped()==0 and run.open==1.,"It waits for whoever stands in the door")
	run.kept = false
	run.set_supply(false,0.)
	for i in 60*30: run.step(DT)
	check(run.stopped()==0 and run.open==1.,"Without current it stays at the stop, open")
	run.set_supply(true,900.)
	for i in 60*12: run.step(DT)
	check(run.phase==Run.RUNNING,"And leaves when it returns")


func _shut() -> void:
	var run := line()
	run.open = 0.
	run.sealed = true
	for i in 60*30: run.step(DT)
	check(run.stopped()==0 and run.open==0.,"With nothing outside the doors stay shut")
	run.kept = true
	run.depart()
	for i in 60*2: run.step(DT)
	check(run.stopped()==0 and run.open==0.,"and nobody opens them by standing there")
	run.kept = false
	for i in 60*2: run.step(DT)
	check(run.phase==Run.RUNNING and run.goal==1,"Told to, it goes on to the next stop")


func _guide() -> void:
	var k := 1./7800.
	var guide := Guide.new([[1000.,0.],[600.,k],[2600.,k],[600.,0.],[1000.,0.]],Vector3(0.,30.,0.),0.,139.)
	check(absf(guide.length-5800.)<16.,"Length of the pieces")
	var worst := 0.
	var sharp := 0.
	for n in 579:
		var a := guide.place(n*10.)
		var b := guide.place((n+1)*10.)
		worst = maxf(worst,absf(a.distance_to(b)-10.))
		sharp = maxf(sharp,absf(wrapf(guide.heading((n+1)*10.)-guide.heading(n*10.),-PI,PI))/10.)
	check(worst<.01,"Metres along are metres: %.4f"%worst)
	check(sharp<k*1.01,"No bend is tighter than asked")
	check(guide.place(5800.).x<-100.,"A left bend goes to the left")
	check(guide.lean(0.)==0. and absf(guide.lean(2500.))>.05,"It leans in bends only")
