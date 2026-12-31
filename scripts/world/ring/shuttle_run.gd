extends RefCounted
## One train on its track: it calls at its stops back and forth, or runs round
## without any. Only numbers, no picture. The track feeds it. With less than it
## needs it gets slower, with nothing it brakes, settles and waits.
enum { WAITING, RUNNING, STRANDED }
var stops := PackedFloat32Array() # Metres along the track, none for a round.
var length := 0. # Of the round, 0 for a way that goes on.
var top := 80.
var push := .55
var brake := .55
var harsh := .9 # Without current.
var dwell := 30. # Seconds with open doors,
var doors_take := 2.5 # and to move them.
var rated := 80. # The speed on the level
var need := 600. # that takes this many megawatts.
var store := .2 # Share of the pull that the line gives from what it has stored, however weak the supply.
var air := .56 # Share of it lost to the air, the rest grows evenly with speed.
var place := 0. # Middle of the train.
var speed := 0.
var way := 1
var goal := 0
var phase := WAITING
var left := 0. # Seconds until the doors close.
var open := 0. # How far the doors are.
var lifted := 1. # 1 floats, 0 stands on its wheels.
var kept := false # Somebody is in the doorway or the train is told to wait.
var called := false # Told to leave now.
var sealed := false # The doors stay as they are, since there is nothing outside yet.
var powered := true
var feed := 900.
var bounds := Callable() # Metres along the track, to the most speed there.


func set_supply(on: bool,megawatts: float) -> void:
	powered = on and megawatts>0.
	feed = megawatts if powered else 0.


## What is there of what is needed, at most all.
func strength() -> float: return clampf(feed/need,0.,1.) if powered else 0.


## Megawatts drawn to hold a speed.
func draw(v: float) -> float:
	var x := v/rated
	return need*(air*x*x*x+(1.-air)*x)


## The fastest that the supply allows.
func limit() -> float:
	if not powered: return 0.
	if draw(top)<=feed: return top
	var low := 0.
	var high := top
	for i in 24:
		var middle := (low+high)*.5
		if draw(middle)<=feed: low = middle
		else: high = middle
	return low


func start(at_stop: int) -> void:
	goal = at_stop
	place = stops[at_stop]
	phase = WAITING
	left = dwell
	speed = 0.
	open = 1.


func standing() -> bool: return speed==0.


## The stop it stands at, or -1.
func stopped() -> int: return goal if phase==WAITING else -1


func depart() -> void:
	if phase==WAITING: called = true


func remaining() -> float: return absf(stops[goal]-place) if not stops.is_empty() else INF


## Metres gone in this step, with the sign of the way.
func step(dt: float) -> float:
	var old := place
	lifted = move_toward(lifted,1. if powered else 0.,dt/3.) if speed<12. or powered else lifted
	match phase:
		WAITING: _wait(dt)
		RUNNING: _run(dt)
		STRANDED:
			# Doors opened by hand stay open until the current is back.
			if powered: open = move_toward(open,1. if kept and open>0. else 0.,dt/doors_take)
			if powered and lifted==1. and open==0. and not kept: phase = RUNNING
	return place-old


func _wait(dt: float) -> void:
	# Whoever asks for it can still go on to the next stop.
	if sealed and not (called and powered and not kept): return
	if left>0. and not called:
		open = move_toward(open,1.,dt/doors_take)
		# Without current it stays, with the doors open.
		if powered and open==1.: left -= dt
		return
	if kept or not powered:
		open = move_toward(open,1.,dt/doors_take)
		return
	open = move_toward(open,0.,dt/doors_take)
	if open>0. or lifted<1.: return
	called = false
	phase = RUNNING
	if stops.size()>1:
		if goal+way<0 or goal+way>=stops.size(): way = -way
		goal += way


func _run(dt: float) -> void:
	if not powered:
		speed = maxf(0.,speed-harsh*dt)
		if speed==0.: phase = STRANDED
	else:
		var most := limit()
		if bounds.is_valid(): most = minf(most,bounds.call(place))
		if speed<most: speed = minf(most,speed+push*maxf(store,strength())*dt)
		else: speed = maxf(most,speed-brake*dt)
	if stops.is_empty():
		place += speed*way*dt
		if length>0.: place = fposmod(place,length)
		return
	var ahead := remaining()
	speed = minf(speed,sqrt(2.*brake*ahead))
	if speed*dt>=ahead or ahead<.004:
		place = stops[goal]
		speed = 0.
		phase = WAITING
		left = dwell
		return
	place += way_to_goal()*speed*dt


func way_to_goal() -> float: return signf(stops[goal]-place)


## Seconds to the next stop at the present supply, for the board.
func arrival() -> float:
	if phase!=RUNNING or not powered or stops.is_empty(): return INF
	var d := remaining()
	var most := maxf(limit(),speed)
	var pull := push*maxf(store,strength())
	var peak := minf(most,sqrt((2.*pull*brake*d+brake*speed*speed)/(pull+brake)))
	peak = maxf(peak,speed)
	var used := (peak*peak-speed*speed)/(2.*pull)+peak*peak/(2.*brake)
	return (peak-speed)/pull+peak/brake+maxf(0.,d-used)/maxf(peak,.1)
