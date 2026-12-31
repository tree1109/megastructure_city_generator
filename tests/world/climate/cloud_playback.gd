extends SceneTree
## Summer day 16, 06:41:24 at ring origin. A stormy site with overlapping anvils.
const View := preload("res://scripts/world/view/cloud_view.gd")
const X := 2014701
const Z := -490500
const START := 75.*86400.+6.*3600.+41.*60.+24.
var failed := 0


func check(condition: bool, message: String) -> void:
	if not condition:
		failed += 1
		push_error(message)


func _initialize() -> void:
	var view := View.new(114514)
	view.follow(0.,START,X,Z)
	check(view.storms.size()==24,"There should be more overlapping storms than the old ray limit")
	var texture := view.texture_a
	var peak := 0
	var updates := 0
	var seconds := START
	for i in 151:
		seconds = START+i*60.
		var last := view.mapped
		var before := Time.get_ticks_usec()
		view.follow(1./60.,seconds,X,Z)
		peak = maxi(peak,Time.get_ticks_usec()-before)
		if view.mapped!=last:
			updates += 1
			check(view.mapped>last and view.mapped<seconds,"Publish previous worker result without a synchronous catch-up")
		OS.delay_msec(16)
	print("x3600 peak follow %.3f ms, %d maps published"%[peak*.001,updates])
	check(updates>0 and view.texture_a==texture,"Update the same weather textures during playback")
	view.finish()
	# A time jump must enqueue a single job even when several days are skipped.
	var far := seconds+86400.*10.
	view.follow(.016,far,X,Z)
	check(view._task>=0 and view.mapped!=far,"Seeking must not wait on the render thread")
	view.finish()
	check(view.mapped==far,"Paused clock settles on the requested time")
	view.follow(.016,far,X+30000,Z)
	check(view._task>=0,"Travel requests a fresh map in the background")
	view.finish()
	check(View._distance(view.corner,X+30000,Z)<View.CELL,"Map follows the latest position")
	print("Cloud playback failures: ",failed)
	quit(failed)
