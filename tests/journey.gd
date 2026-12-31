extends SceneTree
## From the ring to the street and back, without a window:
##     godot --headless --script res://tests/journey.gd -- [number in spots.gd]
var failed := 0


func _init() -> void: run.call_deferred()


func check(good: bool, what: String) -> void:
	print("  ok    " if good else "  FAIL  ",what)
	if not good: failed += 1


func until(done: Callable, seconds := 240.) -> bool:
	var end := Time.get_ticks_msec()+int(seconds*1000.)
	while not done.call():
		if Time.get_ticks_msec()>end: return false
		await process_frame
	return true


func press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	root.push_input(event)


# Only the buttons stop the time, space is for jumping.
func check_clock(overview: Control, where: String) -> void:
	overview.playing = true
	press(KEY_SPACE)
	check(overview.playing,"Space leaves the time alone "+where)
	overview.play.pressed.emit()
	check(not overview.playing,"The button stops the time "+where)


func run() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await process_frame
	var overview = main.overview
	check_clock(overview,"above the ring")
	var args := OS.get_cmdline_user_args()
	var spots: Array = overview.Spots.LIST
	if not args.is_empty(): spots = [spots[int(args[0])]]
	for spot: Dictionary in spots:
		print(spot.title)
		overview.visit(spot)
		if not await until(func(): return overview.atlas and overview.atlas.structure and overview.atlas.structure.walkthrough):
			check(false,"The live view opens")
			break
		var tour = overview.atlas.structure.walkthrough
		check(tour.volume.data.world_seed==spot.seed,"The world of the spot")
		check(tour.stage.grid.world_x(tour.fly.position)==spot.x and tour.stage.grid.world_z(tour.fly.position)==spot.z,"The place of the spot")
		check(absf(tour.walker.clock.hour-overview.Spots.HOUR)<.1,"In the morning")
		var start: Vector3 = tour.fly.position
		Input.action_press("move_forward")
		for i in 30: await physics_frame
		Input.action_release("move_forward")
		check(tour.fly.position.distance_to(start)>5.,"Flies")
		tour._reset()
		tour._toggle()
		check(await until(func(): return tour.walking),"Lands: "+tour.message.text)
		if tour.walking:
			for i in 40: await physics_frame
			check(tour.walker.is_on_floor(),"Stands on the ground")
			start = tour.walker.position
			Input.action_press("move_forward")
			Input.action_press("sprint")
			for i in 90: await physics_frame
			Input.action_release("move_forward")
			Input.action_release("sprint")
			check(tour.walker.position.distance_to(start)>1.,"Walks %.1f m"%tour.walker.position.distance_to(start))
			tour._use()
		check_clock(overview,"in the street")
		overview.back()
		await process_frame
		check(overview.atlas.structure!=null and overview.atlas.structure.walkthrough==null,"Back to the city")
		overview.back()
		await process_frame
		check(overview.atlas.structure==null,"Back to the map")
		overview.back()
		await process_frame
		check(overview.atlas==null and overview.visible,"Back to the ring")
	print("FAILED %d"%failed if failed else "PASSED")
	main.queue_free()
	await process_frame
	quit(mini(failed,1))
