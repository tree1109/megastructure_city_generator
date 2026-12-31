extends SceneTree
## Flash schedule, thunder timing and synthesized sound. No image is needed.
const Show := preload("res://scripts/world/view/storm_show.gd")
const Storms := Show.Storms
const Grid := Show.Stream.Grid
const X := 2359680
const Z := -130432
var failures := 0
var struck: Array[Dictionary] = []
var heard: Array[Dictionary] = []


func check(ok: bool, label: String) -> void:
	if not ok:
		if failures<20: printerr(label)
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func _play(stage: Show.Stream, field: Storms, start: float, step: float, count: int, rate: float) -> Show:
	struck.clear()
	heard.clear()
	var show := Show.new()
	root.add_child(show)
	var real := [0.]
	show.struck.connect(func(s): struck.append({"at":real[0],"strike":s}))
	show.thundered.connect(func(s,d): heard.append({"at":real[0],"strike":s,"distance":d}))
	var peak := 0.
	var eye := Vector3(384,600,640)
	for i in count:
		# Give the column worker time without tying game time to it.
		if show._worker.is_started(): OS.delay_msec(2)
		show.tick(step,start+i*step*rate,field,stage,eye,0.)
		peak = maxf(peak,show.glow)
		real[0] += step
	check(peak>0. and peak<=1.05,"Soft flash peak %.2f"%peak)
	return show


func run() -> void:
	var stage := Show.Stream.new()
	# This fixture skips build_patch, which normally owns both preview nodes.
	stage.add_child(stage.skyline)
	stage.add_child(stage.rim)
	var arrival := Grid.Arrival.new(61223,X,Z)
	stage.grid = Grid.new(arrival.history,arrival.terrain)
	var field := Storms.new(61223)
	# Play under the busiest storm of the first days.
	var start := 0.
	var most := 0
	for hour in range(20,120):
		var count := field.strikes(hour*3600.,(hour+.6)*3600.,X,Z,3000.).filter(func(s): return s.ground).size()
		if count<=most: continue
		most = count
		start = hour*3600.
	var first := _play(stage,field,start,1./30.,2700,Storms.Clock.RATE)
	check(struck.size()>3,"Lightning above the start")
	check(heard.size()>2,"Thunder follows")
	print("90 s: flashes ",struck.size(),", thunder ",heard.size(),", columns ",first._cores.size())
	for i in range(1,struck.size()):
		check(struck[i].at-struck[i-1].at>=Show.GAP-.001,"Flashes never strobe")
	var known := field.strikes(start,start+90.*Storms.Clock.RATE,X,Z,Storms.REACH+3000.).map(func(s): return s.seed)
	for flash in struck: check(flash.strike.seed in known,"Every flash exists in the data")
	for sound in heard:
		for flash in struck:
			if flash.strike.seed!=sound.strike.seed: continue
			check(absf(sound.at-flash.at-sound.distance/343.)<.08,"Thunder travels at the speed of sound")
	var cores := 0
	for flash in struck:
		if not flash.strike.has("target") or not flash.strike.target.core: continue
		cores += 1
		var t: Dictionary = flash.strike.target
		var chunk := Storms.Ring.Chunk.new(61223,flash.strike.x,flash.strike.z,4096)
		var near := false
		for core: Vector3 in Show._build(chunk):
			near = near or Vector2(core.x-t.x+chunk.start_x,core.z-t.z+chunk.start_z).length()<=Storms.CORE_RADIUS+1.
		check(near and t.y<flash.strike.base,"Bolt touches a generated corner core below the cloud")
	check(cores>0,"Ground strikes use corner cores")
	first.free()
	# Sixty times faster, as while holding G. Still no strobing.
	var fast := _play(stage,field,start-20.*3600.,1./30.,600,3600.)
	for i in range(1,struck.size()):
		check(struck[i].at-struck[i-1].at>=Show.GAP-.001,"No strobing while time runs fast")
	var before := struck.size()
	fast.tick(.03,start+90.*3600.,field,stage,Vector3(384,600,640),0.)
	check(struck.size()==before and fast.pending.is_empty(),"A clock jump releases no burst")
	fast.free()
	check(is_equal_approx(Show.delay(3430.),10.),"Ten seconds for 3.4 km")
	check(Show.dullness(500.,0.)<.05 and Show.dullness(9000.,0.)>.9 and Show.dullness(500.,1.)==1.,"Distance and decks muffle the crack")
	check(Show.envelope(0.)==0. and Show.envelope(Show.ATTACK)==1. and Show.envelope(1.6)<.02,"Single soft pulse")
	var began := Time.get_ticks_msec()
	while Show.sounds().is_empty() and Time.get_ticks_msec()-began<15000: await process_frame
	var clips := Show.sounds()
	check(clips.size()==2,"Two thunder layers")
	if clips.size()==2:
		var changes := []
		for clip in clips:
			check(clip.get_length()>6. and clip.get_length()<8.,"Long rumble")
			var turns := 0
			var peak := 0
			var last := 0
			for i in range(0,clip.data.size(),2):
				var v: int = clip.data.decode_s16(i)
				peak = maxi(peak,absi(v))
				if (v<0)!=(last<0): turns += 1
				last = v
			check(peak>20000 and peak<32000,"No clipping")
			check(absi(last)<900,"Ends in silence")
			changes.append(turns)
		check(changes[1]*4<changes[0],"The deep layer is lower")
	stage.grid.close()
	stage.free()
	for i in 3: await process_frame
	print("Lightning failures: ",failures)
	quit(failures)
